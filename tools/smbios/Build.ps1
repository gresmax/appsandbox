# Compile the standalone x64 guest application. This script does not install it.
[CmdletBinding()]
param(
    [Parameter(Mandatory)][string]$Edk2,
    [Parameter(Mandatory)][string]$Thumbprint,
    [string]$Output = "$PSScriptRoot\..\..\out\smbios",
    [string]$SignTool = 'signtool.exe'
)
$ErrorActionPreference = 'Stop'
$include = Join-Path (Resolve-Path $Edk2) 'MdePkg\Include'
if (!(Test-Path "$include\Protocol\Smbios.h")) { throw 'EDK II MdePkg headers missing.' }
$null = New-Item -ItemType Directory -Force -Path $Output
$object = Join-Path $Output 'model.obj'
$image = Join-Path $Output 'model.efi'
& clang-cl.exe /nologo /c /GS- /Zl /O1 /clang:-ffreestanding /W4 /WX "/I$include\X64" "/I$include" "/Fo$object" "$PSScriptRoot\model.c"
if ($LASTEXITCODE) { throw 'UEFI compilation failed.' }
& lld-link.exe /nodefaultlib /subsystem:efi_application /entry:EfiMain /machine:x64 "/out:$image" $object
if ($LASTEXITCODE) { throw 'UEFI link failed.' }
& $SignTool sign /sha1 $Thumbprint /fd SHA256 $image
if ($LASTEXITCODE) { throw 'Local signing failed.' }
Get-FileHash $image
