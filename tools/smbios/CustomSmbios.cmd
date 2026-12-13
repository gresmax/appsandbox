@echo off
setlocal EnableExtensions
rem Called once by SetupComplete inside a newly provisioned x64 Windows guest.
set "mode=%~1"
if not "%mode%"=="direct" if not "%mode%"=="secure" exit /b 1
echo Preparing App Sandbox x64 (%mode%)
set "entry="
set "esp="
for %%L in (S T U V W X Y Z) do if not defined esp if not exist %%L:\ set "esp=%%L:"
if not defined esp goto failed
mountvol %esp% /s || goto failed
set "dir=%esp%\EFI\AppSandbox"
set "loader=\EFI\AppSandbox\model.efi"
if "%mode%"=="secure" (
    set "dir=%esp%\EFI\AppSandboxSecure"
    set "loader=\EFI\AppSandboxSecure\shimx64.efi"
)
if exist "%dir%" goto unmount
mkdir "%dir%" || goto unmount
if "%mode%"=="secure" (
    copy /b /v "%~dp0shimx64.efi" "%dir%\shimx64.efi" || goto unmount
    copy /b /v "%~dp0mmx64.efi" "%dir%\mmx64.efi" || goto unmount
    copy /b /v "%~dp0model-sbat.efi" "%dir%\grubx64.efi" || goto unmount
) else (
    copy /b /v "%~dp0model-sbat.efi" "%dir%\model.efi" || goto unmount
)
mountvol %esp% /d || goto failed
if "%mode%"=="secure" (
    rem Request Microsoft's signed third-party CA update using Windows servicing.
    rem Leave any unrelated pending updates intact. Never disable verification.
    powershell.exe -NoProfile -NonInteractive -Command "$ErrorActionPreference='Stop'; if (!(Confirm-SecureBootUEFI)) {throw 'Expected Secure Boot'}; $k='HKLM:\SYSTEM\CurrentControlSet\Control\SecureBoot'; $v=[int](Get-ItemProperty $k).AvailableUpdates; if ($v -band 0x4000) {throw 'Existing restricted certificate servicing in progress'}; Set-ItemProperty $k AvailableUpdates -Type DWord -Value ($v -bor 0x1000); Start-ScheduledTask -TaskPath '\Microsoft\Windows\PI\' -TaskName 'Secure-Boot-Update'" || goto failed
)
rem BCDEdit localizes its output. Extract only the identifier in braces.
for /f "tokens=2 delims={}" %%G in ('bcdedit /copy {bootmgr} /d "App Sandbox x64"') do set "entry={%%G}"
if not defined entry goto failed
if "%entry%"=="{bootmgr}" goto failed
bcdedit /set %entry% path "%loader%" || goto cleanup
bcdedit /set {fwbootmgr} displayorder %entry% /addfirst || goto cleanup
echo Ready on next boot: %entry% %loader%
exit /b 0
:cleanup
bcdedit /delete %entry%
goto failed
:unmount
mountvol %esp% /d
:failed
echo Custom SMBIOS setup failed. Check this log and the guest firmware boot order.
exit /b 1
