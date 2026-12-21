@echo off
cd /d "%~dp0MO2" || exit /b 1
start "" "ModOrganizer.exe" -p "Squad3" run -e "Anomaly (DX11-AVX)"
