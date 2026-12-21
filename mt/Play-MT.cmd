@echo off
setlocal
cd /d "%~dp0Game\bin" || exit /b 1
start "Squad3 develop-mt" "AnomalyDX11AVX.exe" -nointro
