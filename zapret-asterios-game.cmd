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
title zapret-asterios-harness game
powershell.exe -NoProfile -ExecutionPolicy Bypass -File "%ROOT%scripts\Launch-AsteriosGame.ps1" -GameRoot "C:\Asterios" -Instances 2
echo.
pause
