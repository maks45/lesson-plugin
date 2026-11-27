@echo off
setlocal
powershell -NoProfile -ExecutionPolicy Bypass -File "%~dp0install-windows.ps1" %*
set installer_exit=%errorlevel%
if "%~1"=="" pause
exit /b %installer_exit%
