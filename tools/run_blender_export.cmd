@echo off
setlocal
powershell -NoProfile -ExecutionPolicy Bypass -File "%~dp0run_blender_export.ps1"
if errorlevel 1 exit /b %errorlevel%
