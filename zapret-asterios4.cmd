@echo off
setlocal EnableExtensions
setlocal DisableDelayedExpansion

set "Path=%SystemRoot%\System32;%SystemRoot%\System32\WindowsPowerShell\v1.0\;%~dp0bin"

if "%~1"=="run" goto :RUN_MENU

"%~dp0bin\elevator.exe" "%~f0" run
exit /b

:RUN_MENU
"%~dp0bin\bash.exe" --login -i "%~dp0bin\menu.sh"
