@echo off
setlocal
cd /d "%~dp0" || exit /b 1
set "ui=%~dp0Launcher.ps1"
if exist "%~dp0.squad3\ui\Launcher.ps1" set "ui=%~dp0.squad3\ui\Launcher.ps1"
powershell.exe -NoProfile -STA -ExecutionPolicy Bypass -WindowStyle Hidden -File "%ui%"
if errorlevel 1 pause
