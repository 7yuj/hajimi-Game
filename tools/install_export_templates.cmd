@echo off
setlocal
set SRC=%~dp0..\build\export_templates\4.7.2.stable
set DST=%APPDATA%\Godot\export_templates\4.7.2.stable
if not exist "%SRC%" (
  echo Missing templates folder: %SRC%
  exit /b 1
)
mkdir "%DST%" 2>nul
robocopy "%SRC%" "%DST%" /E /NFL /NDL /NJH /NJS >nul
if errorlevel 8 exit /b %errorlevel%
echo Installed Godot 4.7.2.stable export templates to %DST%
