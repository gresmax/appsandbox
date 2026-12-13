# App Sandbox x64 guest model

## Automatic installation

For a fresh Windows 11 x64 VM from ISO or a template, select **Custom SMBIOS** and leave
**Secure Boot** checked. The API equivalent is `customSmbios: true` with
Test Mode off. Setup installs the bundled model in the guest EFI partition
and requests its own restart during [specialize](https://learn.microsoft.com/en-us/windows-hardware/customize/desktop/unattend/microsoft-windows-deployment-runsynchronous-runsynchronouscommand-willreboot).
No firmware viewer, third-party UEFI CA update, or MokManager approval is
needed. Windows Boot Manager remains available. Test Mode still requires
guest Secure Boot off.

The setting only applies when creating a VM. The manager leaves existing
guests, the source template and host firmware alone. It never replaces a VM's
existing guest state. Keep the guest state file with the VM when backing it
up, and keep the original EFI file on its disk. Each new build can have a
different digest.

### What the VM trusts

The signed x64 core bundles the local EFI image, its setup script and a
pristine VMGS v3 file. The file contains initial firmware variables only.
Each guest gets its own TPM state and boot entries. The template uses the
public [Microsoft Windows x64 baseline](https://raw.githubusercontent.com/microsoft/openvmm/34104378fa2eafe5d8006d425b54224c1fa1067e/vm/devices/firmware/hyperv_secure_boot_templates/templates/x64/MicrosoftWindows_Template.json)
with its platform key, key exchange keys, Windows certificates and revocation
list. Stage.ps1 checks all four serialized variables against a clean
MicrosoftWindows guest on Windows 11 Pro build 26300. The only addition
to `db` is the Authenticode SHA-256 digest of this
particular model image. This does not grant trust to other files signed
with the same development certificate. HCS still applies the Windows Secure
Boot policy. App Sandbox does not set the SecureBoot variable or disable
signature checks.

This provisioning method depends on the Hyper-V guest state implementation.
Revalidate it on other host builds. Windows servicing can update a guest's
certificates and revocations after installation. Review the pinned baseline
before moving to a new host version. Never replace a newer revocation list
with an older template.

### Verification

Run [Test-SecureModel.ps1](Test-SecureModel.ps1) in an elevated PowerShell
session inside the guest after installation and again after a cold start.
For a new automatic installation, pass `-ExpectedImageDigest` with the EFI
SHA-256 printed by Stage.ps1. This also verifies that the exact image digest
appears once in the guest's allowed SHA-256 signature lists. Omit the option
for older guests that use shim.
Check `C:\Windows\AppSandbox\smbios.log` and `bcdedit /enum firmware` inside
the guest if the model is missing. The setup log only confirms creation of
the boot entry. A normal Windows boot alone does not prove that the EFI
application ran.

On the tested Windows 11 Pro x64 host (build 26300), a clean ISO installation
with the viewer closed reached the desktop with Secure Boot on, SetupMode 0
and a ready vTPM. Both model fields in msinfo32 showed `App Sandbox x64`.
The raw table contained five new strings and no `Virtual Machine` strings.
A cold start preserved the result. In a disposable guest, selecting an
earlier image signed by the same developer certificate but with a different
digest left all five default strings in place. Restoring the approved image
restored the custom model without changing Secure Boot policy.
The same installation test passed with `secureBoot` omitted. A control
installation without `customSmbios` retained all four original trust
databases, the normal boot list and all five default strings.

### What changes in SMBIOS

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

Build this optional x64 EFI application first with LLVM, Windows SDK SignTool and the
headers from [EDK II](https://github.com/tianocore/edk2/tree/d46aa46c8361194521391aa581593e556c707c6e).
Use your local development certificate in CurrentUser\My.

```powershell
git clone --branch edk2-stable202508 --depth 1 --sparse --filter=blob:none https://github.com/tianocore/edk2.git out/edk2
git -C out/edk2 sparse-checkout set MdePkg/Include
./tools/smbios/Build.ps1 -Edk2 out/edk2 -Thumbprint $thumbprint
```

Use PowerShell 7.2 or newer. Set `$modelSha256` to the **whole-file**
SHA-256 printed by the trusted local build above. Stage.ps1 verifies that
file and the two pinned Microsoft dependencies, then uses WinTrust to
derive the separate PE image hash for Secure Boot. Run from the repo root.

```powershell
Invoke-WebRequest https://github.com/microsoft/openvmm/releases/download/vmgstool-v2.1.1/vmgstool-x86_64-pc-windows-msvc.exe -OutFile out/vmgstool.exe
Invoke-WebRequest https://raw.githubusercontent.com/microsoft/openvmm/34104378fa2eafe5d8006d425b54224c1fa1067e/vm/devices/firmware/hyperv_secure_boot_templates/templates/x64/MicrosoftWindows_Template.json -OutFile out/MicrosoftWindows_Template.json
./tools/smbios/Stage.ps1 -Model out/smbios/model.efi -ModelSha256 $modelSha256 -VmgsTool out/vmgstool.exe -WindowsTemplate out/MicrosoftWindows_Template.json
```

Rebuild the complete x64 solution and sign the staged application locally.
The [VMGS tool](https://openvmm.dev/guide/dev_guide/dev_tools/vmgstool.html)
is only required at build time. The serializer follows Microsoft's
[HCL NVRAM layout](https://raw.githubusercontent.com/microsoft/openvmm/34104378fa2eafe5d8006d425b54224c1fa1067e/vm/devices/firmware/hcl_compat_uefi_nvram_storage/src/lib.rs)
and [initial UEFI variable provisioning](https://raw.githubusercontent.com/microsoft/openvmm/34104378fa2eafe5d8006d425b54224c1fa1067e/vm/devices/firmware/firmware_uefi/src/service/nvram/mod.rs).
Without staged resources the manager still builds and rejects Custom SMBIOS requests.

## Secure Boot with signed shim

This section documents older installations using shim. Skip it for new VMs.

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

For an automatically provisioned VM, removing the boot entry stops the
SMBIOS override. Its original guest firmware still trusts that image digest.
Create a standard VM without Custom SMBIOS if you need an unmodified trust
database. Do not copy, reset or delete a working VM's state file.

In the guest, identify the added entry with `bcdedit /enum firmware`.
Verify its path is `\EFI\AppSandbox\model.efi` and delete **only that
entry** with `bcdedit /delete $entry`. Remove that EFI file from the guest
EFI partition. On the next boot the original descriptions return.
For older direct installations with Secure Boot off, stop the guest and exit
the manager before removing the added `DisableSecureBoot=1` line.
Check `Confirm-SecureBootUEFI` in the guest after starting it again.
