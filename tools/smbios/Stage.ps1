# Stage the local x64 image and a matching Debian 13 shim/MokManager pair.
# Use the existing release/resources copy step in AppSandbox.vcxproj.
[CmdletBinding()]
param(
    [Parameter(Mandatory)][string]$Model,
    [Parameter(Mandatory)][string]$ShimDirectory,
    [string]$Resources = "$PSScriptRoot\..\..\release\resources"
)
$ErrorActionPreference = 'Stop'
$pair = @{
    'shimx64.efi' = 'E103C5D02657879F141B086ED703584D28BB9E2721B423333BE085EE1B4D397B'
    'mmx64.efi' = '30EA13138310F0819C1D875FCF3A6CDCE8A1607CFD7578053A2DF894A41630AE'
}
foreach ($file in $pair.Keys) {
    $src = Join-Path $ShimDirectory "$file.signed"
    if ((Get-FileHash -LiteralPath $src).Hash -ne $pair[$file]) {
        throw "Unexpected $file. Check the Debian package versions and hashes."
    }
}
$modelPath = (Resolve-Path -LiteralPath $Model).Path
if (!(Get-AuthenticodeSignature -LiteralPath $modelPath).SignerCertificate) {
    throw 'Build and locally sign model.efi first.'
}
$dst = Join-Path $Resources 'smbios'
$null = New-Item -ItemType Directory -Force -Path $dst
foreach ($file in $pair.Keys) {
    Copy-Item -LiteralPath (Join-Path $ShimDirectory "$file.signed") -Destination (Join-Path $dst $file) -Force
}
Copy-Item -LiteralPath $modelPath -Destination "$dst\model-sbat.efi" -Force
Copy-Item -LiteralPath "$PSScriptRoot\Test-SecureModel.ps1" -Destination $dst -Force
[IO.File]::WriteAllLines("$dst\CustomSmbios.cmd",
    [IO.File]::ReadAllLines("$PSScriptRoot\CustomSmbios.cmd"), [Text.Encoding]::ASCII)
