# Read-only checks for the App Sandbox model inside a Windows guest.
# Run in elevated guest PowerShell after a cold start.
[CmdletBinding()]
param()
$ErrorActionPreference = 'Stop'
$enabled = Confirm-SecureBootUEFI
$bytes = (Get-CimInstance -Namespace root/wmi -ClassName MSSmBios_RawSMBiosTables).SMBiosData
if (!$bytes) { throw 'No raw SMBIOS table returned.' }
$table = [Text.Encoding]::ASCII.GetString($bytes)
$report = [pscustomobject]@{
    SecureBoot = $enabled
    SystemModel = (Get-CimInstance Win32_ComputerSystem).Model
    BoardProduct = (Get-CimInstance Win32_BaseBoard).Product
    OriginalStringCount = [regex]::Matches($table, 'Virtual Machine', 'IgnoreCase').Count
    ModelStringCount = [regex]::Matches($table, 'App Sandbox x64').Count
}
$report
if (!$enabled -or $report.OriginalStringCount -or
    $report.SystemModel -cne 'App Sandbox x64' -or
    $report.BoardProduct -cne 'App Sandbox x64' -or $report.ModelStringCount -lt 2) {
    throw 'The guest did not pass the Secure Boot and SMBIOS checks.'
}
