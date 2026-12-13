@echo off
setlocal EnableExtensions
rem Run once during Windows specialize, inside a fresh x64 guest.
rem With WillReboot=OnRequest 1 requests a restart and 0 continues Setup.
echo Preparing App Sandbox x64
set "entry="
set "esp="
for %%L in (S T U V W X Y Z) do if not defined esp if not exist %%L:\ set "esp=%%L:"
if not defined esp goto failed
mountvol %esp% /s || goto failed
set "dir=%esp%\EFI\AppSandbox"
set "loader=\EFI\AppSandbox\model.efi"
if exist "%dir%" goto unmount
mkdir "%dir%" || goto unmount
copy /b /v "%~dp0model.efi" "%dir%\model.efi" || goto unmount
mountvol %esp% /d || goto failed
rem BCDEdit localizes its output. Extract only the identifier in braces.
for /f "tokens=2 delims={}" %%G in ('bcdedit /copy {bootmgr} /d "App Sandbox x64"') do set "entry={%%G}"
if not defined entry goto failed
if not "%entry:~37%"=="}" goto failed
bcdedit /set %entry% path "%loader%" || goto cleanup
bcdedit /set {fwbootmgr} displayorder %entry% /addfirst || goto cleanup
echo Requesting setup restart for %entry% %loader%
exit /b 1
:cleanup
bcdedit /delete %entry%
goto failed
:unmount
mountvol %esp% /d
:failed
echo Custom SMBIOS setup failed. Continuing with Windows Boot Manager.
exit /b 0
