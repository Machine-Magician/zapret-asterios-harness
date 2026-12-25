@echo off
setlocal EnableExtensions
setlocal DisableDelayedExpansion

set "ROOT=%~dp0"
set "Path=%SystemRoot%\System32;%SystemRoot%\System32\WindowsPowerShell\v1.0\;%ROOT%bin"

if "%~1"=="run" goto :MAIN

set ps_args="""%~f0""" run
set ps_args=%ps_args:'=''%

setlocal EnableDelayedExpansion
"powershell.exe" -NoProfile -Command "Start-Process -FilePath 'cmd.exe' -ArgumentList '/c \"!ps_args!\"' -Verb RunAs"
exit /b

:MAIN
title zapret-asterios-harness fresh game
powershell.exe -NoProfile -ExecutionPolicy Bypass -File "%ROOT%scripts\Setup-Asterios.ps1" -Root "%ROOT%."
if errorlevel 1 goto :END
powershell.exe -NoProfile -ExecutionPolicy Bypass -File "%ROOT%scripts\Restart-AsteriosBypass.ps1" -Root "%ROOT%." -LaunchGame -Instances 2
:END
echo.
pause
