@echo off
rem CyberLMS offline installer launcher. Right-click this file and choose "Run as administrator".
setlocal
cd /d "%~dp0"
net session >nul 2>&1
if errorlevel 1 (
  echo This installer must run as Administrator: right-click Install-CyberLMS.cmd and choose Run as administrator.
  pause
  exit /b 1
)
if not exist "%~dp0install.settings.psd1" (
  copy "%~dp0install.settings.sample.psd1" "%~dp0install.settings.psd1" >nul
  echo A settings file was created: install.settings.psd1
  echo Fill in the values for this server, save, then run this file again.
  start "" notepad.exe "%~dp0install.settings.psd1"
  pause
  exit /b 1
)
rem Files copied from another computer may carry a download mark; remove it from this package only.
powershell.exe -NoProfile -ExecutionPolicy Bypass -Command "Get-ChildItem -LiteralPath '%~dp0' -Recurse -File | Unblock-File"
powershell.exe -NoProfile -ExecutionPolicy Bypass -File "%~dp0Install-CyberLMS.ps1" -SettingsFile "%~dp0install.settings.psd1" %*
set RC=%ERRORLEVEL%
echo.
if "%RC%"=="0" (echo Installation finished successfully.) else (echo Installation stopped with errors. Read the messages above and the log in C:\ProgramData\CyberLMS\install.)
pause
exit /b %RC%
