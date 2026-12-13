# App Sandbox x64 guest model

## Automatic installation

Before building the manager, build and locally sign the model as described below.
Extract the matching Debian 13 amd64 packages from a verified Debian archive
(`shim-signed` version `1.51~1+deb13u1+16.1-2~deb13u1` and
`shim-helpers-amd64-signed` version `1+16.1+2~deb13u1`). Stage their
signed files and the local model into the release resources from the repo root.

```powershell
./tools/smbios/Stage.ps1 -Model out/smbios/model.efi -ShimDirectory out/secure-deb/usr/lib/shim
```

In the new VM form select **Custom SMBIOS** for a fresh Windows x64 ISO install.
Leave **Secure Boot** selected for signed shim and one-time owner approval
in the guest console. This requests the Microsoft third-party UEFI CA update
inside that VM. Test Mode requires Secure Boot off. With Secure Boot off,
the guest starts the model directly. Neither mode changes host firmware.

Wait for Windows setup to finish, check `C:\Windows\AppSandbox\smbios.log`
inside the guest for `Ready on next boot`, then shut down and start the VM.
For Secure Boot, Windows can start normally while certificate servicing is
pending. Allow the guest's **Secure-Boot-Update** task to run (about five
minutes after startup on the tested ISO). In the guest System log, TPM-WMI
event 1800 requests another restart. Repeat the wait after restarting.
Event 1045 indicates that the third-party CA was added. Check the guest
firmware database if unsure. The setup log only confirms boot entry creation.

On the next startup, open the firmware console. The initial verification
error is expected for a new local build. In MokManager select **Enroll hash
from disk**, then the guest EFI partition, `EFI\AppSandboxSecure\grubx64.efi`
and **View key 0**. Compare all 32 bytes with the SHA-256 image digest
reported by SignTool on the host for the staged model.

```powershell
signtool verify /pa /v .\resources\smbios\model-sbat.efi
```

Only if the digest matches your trusted build, select **Continue**, **Yes**,
then **Reboot**. Keep validation enabled. Run `Test-SecureModel.ps1` inside
the guest to check the result. Skip the manual installation sections below.
Windows Boot Manager remains in the firmware boot list. Existing guests and
template clones do not run this installation step.

This optional application runs in the **guest** before Windows. It uses
`EFI_SMBIOS_PROTOCOL.UpdateString` on the system product and family (type 1),
board product and location (type 2), and enclosure SKU (type 3). It only
replaces exact matches for `Virtual Machine`. The app returns to the firmware
boot list so Windows Boot Manager can start normally. The changes last one
boot. The EFI entry must run on every cold start.

The guest still uses Hyper-V. Its firmware vendor, serial numbers, UUID,
devices and hypervisor remain unchanged. Other software can still identify
the guest as virtualized.

## Firmware console

For an existing Windows guest, shut down the guest and exit the manager.
Back up `%ProgramData%\AppSandbox\vms.cfg` and add `FirmwareConsole=1` to
that guest's `[VM]` section. Restart the GUI manager. Open the viewer during
boot to see the firmware via Hyper-V Basic Session. The named pipe is
restricted to the manager account. Remove the setting when finished.
The option does not change automatic viewer startup or Secure Boot policy.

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

## Secure Boot with signed shim

The direct boot instructions below are for a guest with Secure Boot off.
For Secure Boot keep the MicrosoftWindows template and leave
both `DisableSecureBoot` and `TestMode` unset. Keep the existing Windows
boot entry and VM guest state file. The firmware console is optional.

The test environment uses Microsoft's third-party UEFI CA 2023 in addition
to the existing Windows certificates. Check guest event 1045 and the actual
firmware database before testing. This CA widens the guest's trust to
third-party EFI applications signed by Microsoft. See the
[Microsoft servicing guide](https://support.microsoft.com/en-us/servicing/os/secure-boot/2026/03/secure-boot-troubleshooting-guide).

Debian 13's Microsoft-signed shim 16.1 and matching MokManager were tested
in a separate guest EFI directory. The locally signed model application
occupies shim's default second-stage filename, `grubx64.efi`, in that
directory only. It includes a read-only `.sbat` section for shim's
[revocation checks](https://github.com/rhboot/shim/blob/main/SBAT.md).
The local development certificate is not trusted by the Windows template.
The owner must verify the exact EFI image digest in MokManager before
authorizing that build. The Authenticode SHA-256 digest differs from the
whole-file hash printed by Get-FileHash. Rebuilds can change both.

### Guest setup and validation

1. Check BitLocker recovery options and protection status first. Back up
   the guest, including its firmware state. Keep Windows Boot Manager first
   during setup. Confirm that Windows starts normally and
   `Confirm-SecureBootUEFI` returns `True` before testing a new entry.
2. Obtain matching signed binaries from the Debian 13 packages
   `shim-signed` and `shim-helpers-amd64-signed`. Verify their package
   checksums against the Debian archive. Copy the following files to a
   **new folder on the guest EFI partition**. Never overwrite an existing
   bootloader or the host EFI partition.

   | Source | Destination relative to the guest EFI partition |
   | --- | --- |
   | `shimx64.efi.signed` | `EFI\AppSandboxSecure\shimx64.efi` |
   | `mmx64.efi.signed` | `EFI\AppSandboxSecure\mmx64.efi` |
   | Locally built `model.efi` with SBAT | `EFI\AppSandboxSecure\grubx64.efi` |

3. Use the guest BCDEdit procedure below with a new entry named
   `App Sandbox Secure Boot` and path `\EFI\AppSandboxSecure\shimx64.efi`.
   Set only a one-time boot sequence. Open the firmware console during boot.
4. On first use shim refuses the untrusted second stage. The owner can use
   **Enroll hash from disk** in MokManager and **View key 0** to compare
   the image digest with the Authenticode digest of the local build.
   Stop if the digest differs. Keep validation enabled. Approve only that
   individual file and reboot. The one-time boot selection has now been
   consumed. Select the same entry for one more trial before making it first.
5. After a successful trial, place the verified entry first with BCDEdit
   as in step 5 below. Keep Windows Boot Manager available as a fallback.
   Check the guest again after a second cold start. To undo, put Windows
   Boot Manager first, remove only the added secure entry and its files,
   and review any additional guest trust with the owner.

After a cold boot run [Test-SecureModel.ps1](Test-SecureModel.ps1) in an
elevated PowerShell session inside the guest. It checks firmware Secure Boot
status, both Windows model fields and the raw SMBIOS bytes. Windows merely
starting after a one-time boot selection is insufficient evidence, because
the firmware can fall back to Windows Boot Manager.

On Windows 11 x64, both a fresh guest and an existing GPU-PV guest passed
the one-time trial and a subsequent cold start with the saved boot order.
The existing guest also passed after restarting the manager with the firmware
console disabled. `Confirm-SecureBootUEFI` returned `True`, System Model and
BaseBoard Product showed `App Sandbox x64` in msinfo32, and all five original
descriptions were replaced in the raw table. These results apply to the
tested image. Recheck after rebuilding it or changing firmware policy.

## Configure one guest for direct boot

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
