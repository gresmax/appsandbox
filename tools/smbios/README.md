# App Sandbox x64 guest model

This optional application runs in the **guest** before Windows. It uses
`EFI_SMBIOS_PROTOCOL.UpdateString` on the system product and family (type 1),
board product and location (type 2), and enclosure SKU (type 3). It only
replaces exact matches for `Virtual Machine`. The app returns to the firmware
boot list so Windows Boot Manager can start normally. The changes last one
boot. The EFI entry must run on every cold start.

The guest still uses Hyper-V. Its firmware vendor, serial numbers, UUID,
devices and hypervisor remain unchanged. Other software can still identify
the guest as virtualized.

## Build on the Windows host

Build the complete App Sandbox solution as usual. This optional x64 EFI
application is built separately with LLVM, Windows SDK SignTool and the
headers from [EDK II](https://github.com/tianocore/edk2/tree/d46aa46c8361194521391aa581593e556c707c6e).
Use your local development certificate in CurrentUser\My.

```powershell
git clone --branch edk2-stable202508 --depth 1 --sparse --filter=blob:none https://github.com/tianocore/edk2.git out/edk2
git -C out/edk2 sparse-checkout set MdePkg/Include
./tools/smbios/Build.ps1 -Edk2 out/edk2 -Thumbprint $thumbprint
```

## Configure one guest

Guest Secure Boot normally rejects locally signed EFI programs. Disabling it
reduces guest boot protection. Check the guest BitLocker status and recovery
options before changing firmware settings. Do not proceed with active
BitLocker protection. Keep the host security settings unchanged.

1. Shut down the guest and exit the manager. Back up
   `%ProgramData%\AppSandbox\vms.cfg`. Add `DisableSecureBoot=1` inside
   the intended Windows guest's `[VM]` section. This changes only the
   firmware setting. Leave Test Mode unchanged.
2. Restart the manager and guest. Copy `out\smbios\model.efi` to the guest.
   Verify its SHA256 against the build output.
3. Run the following in elevated PowerShell **inside that guest only**.
   Use an unused drive letter. Keep the original Windows boot entry intact.
   Stop if any command fails.

```powershell
if (Confirm-SecureBootUEFI) { throw 'Guest Secure Boot is still enabled' }
if ((Get-BitLockerVolume -MountPoint C:).ProtectionStatus -ne 'Off') { throw 'Check BitLocker' }
if (Test-Path S:\) { throw 'Choose an unused drive letter' }
mountvol S: /s
if ($LASTEXITCODE) { throw 'Cannot mount guest EFI partition' }
try {
    New-Item -ItemType Directory S:\EFI\AppSandbox -ErrorAction Stop
    Copy-Item .\model.efi S:\EFI\AppSandbox\model.efi -ErrorAction Stop
} finally {
    mountvol S: /d
}
bcdedit /copy '{bootmgr}' /d 'App Sandbox model'
```

Save the new identifier printed by BCDEdit. Substitute it below including
the braces. Never use `{bootmgr}` as the new identifier.

```powershell
$entry = '{new-guid}'
bcdedit /set $entry path '\EFI\AppSandbox\model.efi'
bcdedit /set '{fwbootmgr}' bootsequence $entry
```

4. Shut down and start the guest. The first boot is a one-time trial.
   Open a fresh `msinfo32` and check System Model and BaseBoard Product.
   Verify the raw table in elevated guest PowerShell.

```powershell
$bytes = (Get-CimInstance -Namespace root/wmi -ClassName MSSmBios_RawSMBiosTables).SMBiosData
if (!$bytes) { throw 'No SMBIOS data' }
$table = [Text.Encoding]::ASCII.GetString($bytes)
[regex]::Matches($table, 'Virtual Machine', 'IgnoreCase').Count
[regex]::Matches($table, 'App Sandbox x64').Count
```

5. On the tested Windows 11 guest, the counts changed from 5 and 0 to 0
   and 5. After verification, set `$entry` again to the saved identifier,
   check `bcdedit /enum $entry` for the expected path, and run
   `bcdedit /set '{fwbootmgr}' displayorder $entry /addfirst`. Repeat the
   cold-start checks. Windows updates can reorder firmware boot entries.

## Undo

In the guest, identify the added entry with `bcdedit /enum firmware`.
Verify its path is `\EFI\AppSandbox\model.efi` and delete **only that
entry** with `bcdedit /delete $entry`. Remove that EFI file from the guest
EFI partition. On the next boot the original descriptions return. With
the guest and manager stopped, remove the added `DisableSecureBoot=1` line
and check `Confirm-SecureBootUEFI` in the guest after starting it again.
