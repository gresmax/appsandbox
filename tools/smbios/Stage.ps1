#requires -Version 7.2
# Prepare a matched set for the x64 core's resources. Only the build machine
# needs VmgsTool. Never use a running or previously booted VM as an input.
[CmdletBinding()]
param(
    [Parameter(Mandatory)][string]$Model,
    [Parameter(Mandatory)][ValidatePattern('^[0-9A-Fa-f]{64}$')][string]$ModelSha256,
    [Parameter(Mandatory)][string]$VmgsTool,
    [Parameter(Mandatory)][string]$WindowsTemplate
)
$ErrorActionPreference = 'Stop'
$tool = (Resolve-Path -LiteralPath $VmgsTool).Path
$template = (Resolve-Path -LiteralPath $WindowsTemplate).Path
$modelPath = (Resolve-Path -LiteralPath $Model).Path
# Microsoft OpenVMM vmgstool-v2.1.1 x86_64-pc-windows-msvc and the x64
# MicrosoftWindows_Template.json from 34104378fa2eafe5d8006d425b54224c1fa1067e.
if ((Get-FileHash -LiteralPath $tool).Hash -ne 'F2ED1520878FF7421853DD2F56C17DD494DA464AC91D928D523EFFD804CE95F7') {
    throw 'Unexpected VmgsTool. Check the release and architecture.'
}
if ((Get-FileHash -LiteralPath $template).Hash -ne '9B5A493739788C50B5F66C06F894453E1FB17E78322B664A93D7A0D4D64C4A63') {
    throw 'Unexpected MicrosoftWindows template. See tools/smbios/README.md.'
}
if ((Get-FileHash -LiteralPath $modelPath).Hash -ne $ModelSha256 -or
    !(Get-AuthenticodeSignature -LiteralPath $modelPath).SignerCertificate) {
    throw 'Supply a locally signed model.efi and the SHA-256 printed by its trusted build.'
}

# The EFI image digest excludes the PE checksum and certificate table.
# It is different from the whole-file SHA-256 used to select the build.
if (!('Asb.ImageDigest' -as [type])) {
Add-Type -Namespace Asb -Name ImageDigest -MemberDefinition @'
[System.Runtime.InteropServices.DllImport("wintrust.dll",CharSet=System.Runtime.InteropServices.CharSet.Unicode, ExactSpelling=true)]
static extern bool CryptCATAdminAcquireContext2(out IntPtr ctx, IntPtr system, string algorithm, IntPtr policy, int flags);
[System.Runtime.InteropServices.DllImport("wintrust.dll")]
static extern bool CryptCATAdminCalcHashFromFileHandle2(IntPtr ctx, Microsoft.Win32.SafeHandles.SafeFileHandle file, ref int length, byte[] digest, int flags);
[System.Runtime.InteropServices.DllImport("wintrust.dll")]
static extern bool CryptCATAdminReleaseContext(IntPtr ctx, int flags);
public static byte[] SHA256(string file) {
    if (!CryptCATAdminAcquireContext2(out var ctx, IntPtr.Zero, "SHA256", IntPtr.Zero, 0))
        throw new InvalidOperationException("Cannot initialize catalog hashing");
    try {
        using var input = System.IO.File.OpenRead(file);
        var digest = new byte[32];
        int length = digest.Length;
        if (!CryptCATAdminCalcHashFromFileHandle2(ctx, input.SafeFileHandle, ref length, digest, 0) || length != digest.Length)
            throw new InvalidOperationException("Cannot compute the PE image digest");
        return digest;
    } finally { CryptCATAdminReleaseContext(ctx, 0); }
}
'@
}
$digest = [Asb.ImageDigest]::SHA256($modelPath)
Write-Host "App Sandbox x64 EFI image SHA-256 $([Convert]::ToHexString($digest))"

# UEFI EFI_SIGNATURE_LIST and EFI_SIGNATURE_DATA. Match OpenVMM's
# firmware_uefi/service/nvram: each X.509 cert gets its own list, SHA-256
# entries of the same type share a list. Only db receives one extra digest.
$microsoft = [guid]'77fa9abd-0359-4d32-bd60-28f4e78f784b'
$appSandbox = [guid]'1a2b3c4d-5e6f-7890-abcd-111222333444' # AppSandboxCore ProjectGuid
$globalVar = [guid]'8be4df61-93ca-11d2-aa0d-00e098032b8c'
$database = [guid]'d719b2cb-3d3a-4596-a3bc-dad00e67656f'
$cert = [guid]'a5c059a1-94e4-4aa7-87b5-ab155c2bf072'
$sha256 = [guid]'c1c41626-504c-4092-aca9-41f936934328'
function Write-SignatureList([IO.BinaryWriter]$writer, [guid]$type, [string[]]$values,
                             [guid]$owner = $microsoft) {
    $size = 16 + [Convert]::FromBase64String($values[0]).Length
    $writer.Write($type.ToByteArray())
    $writer.Write([int](28 + $size * $values.Length))
    $writer.Write([int]0)
    $writer.Write([int]$size)
    foreach ($value in $values) {
        $writer.Write($owner.ToByteArray())
        $writer.Write([Convert]::FromBase64String($value))
    }
}

# OpenVMM hcl_compat_uefi_nvram_storage::format::NvramVariable.
# Nonvolatile, boot and runtime access, time-based authenticated updates.
function Write-InitialVariable([IO.BinaryWriter]$writer, [guid]$vendor, [string]$name, [byte[]]$data,
                               [int]$attributes = 0x27) {
    $encoded = [Text.Encoding]::Unicode.GetBytes($name + [char]0)
    $writer.Write([int]0)
    $writer.Write([int](48 + $encoded.Length + $data.Length))
    $writer.Write($attributes)
    $writer.Write([byte[]]::new(16)) # initial EFI_TIME
    $writer.Write($vendor.ToByteArray())
    $writer.Write([uint16]$encoded.Length)
    $writer.Write([uint16]$data.Length)
    $writer.Write($encoded)
    $writer.Write($data)
}

# Before adding the model, require byte-for-byte parity with the public
# variables measured in a clean MicrosoftWindows guest (host build 26300).
$baseline = @{
    PK  = '72D3AF9B2B57CFD0C1FCAFC28BABAA2212428C6604C1AC0B624FAFBF28AC88E7'
    KEK = 'CC3A5DBC7B3AEC3B60C0DA33510BF93F402479BBF445DC360E6111AFA70C6342'
    db  = '584FF437815864A48A2E4C1CC13AF8BC19471B140C8085E9DE7C738354A91FDC'
    dbx = '7FBF186E4D045556ED92F449234606943006A105D11D078B9271A794225FD338'
}
$signatures = (Get-Content -LiteralPath $template -Raw | ConvertFrom-Json).properties.uefiSettings.signatures
$nvram = [IO.BinaryWriter]::new([IO.MemoryStream]::new())
Write-InitialVariable $nvram $microsoft CurrentPolicy @(2) # Windows authenticated policy marker
foreach ($name in 'KEK','db','dbx','PK') {
    $data = [IO.BinaryWriter]::new([IO.MemoryStream]::new())
    foreach ($sig in $signatures.$name) {
        if ($sig.type -eq 'x509') {
            foreach ($value in $sig.value) { Write-SignatureList $data $cert @($value) }
        } elseif ($sig.type -eq 'sha256') {
            Write-SignatureList $data $sha256 $sig.value
        } else {
            throw "Unsupported signature type in $name"
        }
    }
    if ([Convert]::ToHexString([Security.Cryptography.SHA256]::HashData($data.BaseStream.ToArray())) -ne $baseline[$name]) {
        throw "Unexpected Windows Secure Boot baseline for $name."
    }
    if ($name -eq 'db') {
        Write-SignatureList $data $sha256 @([Convert]::ToBase64String($digest)) $appSandbox
    }
    $vendor = if ($name -in 'db','dbx') { $database } else { $globalVar }
    Write-InitialVariable $nvram $vendor $name $data.BaseStream.ToArray()
    $data.Dispose()
}
# Mirror OpenVMM's update_setup_mode after PK enrollment. The hypervisor
# supplies the SecureBoot variable from the VM policy at each boot.
Write-InitialVariable $nvram $globalVar SetupMode @(0) 0x07

$dst = [IO.Path]::GetFullPath("$PSScriptRoot\..\..\release\smbios")
$null = New-Item -ItemType Directory -Force -Path $dst
$temp = Join-Path $dst ([IO.Path]::GetRandomFileName())
try {
    [IO.File]::WriteAllBytes("$temp.bin", $nvram.BaseStream.ToArray())
    & $tool create --file-path "$temp.vmgs"
    if ($LASTEXITCODE) { throw 'Failed to create a fresh guest state file.' }
    & $tool write --file-path "$temp.vmgs" --file-id BIOS_NVRAM --data-path "$temp.bin"
    if ($LASTEXITCODE) { throw 'Failed to initialize the guest firmware.' }

    Copy-Item -LiteralPath $modelPath -Destination "$dst\model.efi" -Force
    if ((Get-FileHash -LiteralPath "$dst\model.efi").Hash -ne $ModelSha256) { throw 'Model changed during staging.' }
    [IO.File]::WriteAllLines("$dst\setup-model.cmd",
        [IO.File]::ReadAllLines("$PSScriptRoot\CustomSmbios.cmd"), [Text.Encoding]::ASCII)
    $checks = Join-Path $PSScriptRoot '..\..\release\resources\smbios'
    $null = New-Item -ItemType Directory -Force -Path $checks
    Copy-Item -LiteralPath "$PSScriptRoot\Test-SecureModel.ps1" -Destination $checks -Force
    [IO.File]::Move("$temp.vmgs", "$dst\initial.vmgs", $true)
} finally {
    $nvram.Dispose()
    [IO.File]::Delete("$temp.bin")
    [IO.File]::Delete("$temp.vmgs")
}
