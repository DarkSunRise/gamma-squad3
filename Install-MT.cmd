@echo off
setlocal
rem Let Windows PowerShell discover its own modules when started from pwsh.
set "PSModulePath="
cd /d "%~dp0" || exit /b 1
powershell.exe -NoProfile -ExecutionPolicy Bypass -File "%~dp0mt\Install-MT.ps1" %*
if errorlevel 1 (
    if "%~1"=="" pause
    exit /b 1
)
