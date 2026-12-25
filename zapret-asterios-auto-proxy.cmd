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
title zapret-asterios-harness auto + proxy
powershell.exe -NoProfile -ExecutionPolicy Bypass -File "%ROOT%scripts\Setup-Asterios.ps1" -Root "%ROOT%."
if errorlevel 1 goto :END
powershell.exe -NoProfile -ExecutionPolicy Bypass -File "%ROOT%scripts\Update-AsteriosLists.ps1" -Root "%ROOT%."
powershell.exe -NoProfile -ExecutionPolicy Bypass -File "%ROOT%scripts\Health-Check.ps1" -Root "%ROOT%."
powershell.exe -NoProfile -ExecutionPolicy Bypass -File "%ROOT%scripts\Run-AsteriosAuto.ps1" -Root "%ROOT%." -Instances 2 -ForceProxy
:END
echo.
pause
