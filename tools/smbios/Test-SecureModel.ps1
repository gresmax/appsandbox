# Read-only checks for the App Sandbox model inside a Windows guest.
# Run in elevated guest PowerShell after a cold start.
[CmdletBinding()]
param(
    # Optional for older guests using signed shim. Use the PE digest printed
    # by Stage.ps1 for new guests, not the whole-file hash of model.efi.
    [ValidatePattern('^[0-9A-Fa-f]{64}$')][string]$ExpectedImageDigest
)
$ErrorActionPreference = 'Stop'
$enabled = Confirm-SecureBootUEFI
$setupMode = (Get-SecureBootUEFI SetupMode).Bytes[0]
$bytes = (Get-CimInstance -Namespace root/wmi -ClassName MSSmBios_RawSMBiosTables).SMBiosData
if (!$bytes) { throw 'No raw SMBIOS table returned.' }
$table = [Text.Encoding]::ASCII.GetString($bytes)
$report = [pscustomobject]@{
    SecureBoot = $enabled
    SetupMode = $setupMode
    SystemModel = (Get-CimInstance Win32_ComputerSystem).Model
    BoardProduct = (Get-CimInstance Win32_BaseBoard).Product
    OriginalStringCount = [regex]::Matches($table, 'Virtual Machine', 'IgnoreCase').Count
    ModelStringCount = [regex]::Matches($table, 'App Sandbox x64').Count
}
if ($ExpectedImageDigest) {
    # Only count actual SHA-256 signature records, never bytes inside a certificate.
    $db = (Get-SecureBootUEFI db).Bytes
    $count = 0
    for ($pos = 0; $pos -lt $db.Length; $pos += $length) {
        if ($pos + 28 -gt $db.Length) { throw 'Truncated EFI signature list.' }
        $type = [guid]::new([byte[]]$db[$pos..($pos+15)])
        $length = [BitConverter]::ToUInt32($db, $pos + 16)
        $header = [BitConverter]::ToUInt32($db, $pos + 20)
        $size = [BitConverter]::ToUInt32($db, $pos + 24)
        if ($pos + $length -gt $db.Length -or $length -lt 28 + $header -or
            $size -le 16 -or ($length - 28 - $header) % $size) { throw 'Invalid EFI signature list.' }
        if ($type -ne [guid]'c1c41626-504c-4092-aca9-41f936934328') { continue }
        if ($size -ne 48) { throw 'Invalid EFI SHA-256 signature size.' }
        for ($entry = $pos + 28 + $header; $entry -lt $pos + $length; $entry += $size) {
            $hash = [BitConverter]::ToString($db, $entry + 16, 32).Replace('-', '')
            if ($hash -eq $ExpectedImageDigest) { $count++ }
        }
    }
    $report | Add-Member -NotePropertyName ImageDigestEntries -NotePropertyValue $count
    if ($count -ne 1) { throw "Expected a single matching EFI image digest, found $count." }
}
$report
if (!$enabled -or $setupMode -ne 0 -or $report.OriginalStringCount -or
    $report.SystemModel -cne 'App Sandbox x64' -or
    $report.BoardProduct -cne 'App Sandbox x64' -or $report.ModelStringCount -lt 2) {
    throw 'The guest did not pass the Secure Boot and SMBIOS checks.'
}
