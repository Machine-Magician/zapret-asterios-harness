[CmdletBinding()]
param(
    [string]$GameRoot = 'C:\Asterios',
    [int]$Instances = 2,
    [int]$WaitForUpdaterSeconds = 90
)

$ErrorActionPreference = 'Continue'
$gameRoot = (Resolve-Path -LiteralPath $GameRoot).Path
$updater = Join-Path $gameRoot 'Asterios.exe'
$gameDir = Join-Path $gameRoot 'asterios'
$game = Join-Path $gameDir 'AsteriosGame.exe'

if (-not (Test-Path -LiteralPath $game)) {
    Write-Host "Не найден AsteriosGame.exe: $game"
    exit 1
}
if ($Instances -lt 1) { $Instances = 1 }

function Get-GameCount {
    return @(Get-Process -Name AsteriosGame -ErrorAction SilentlyContinue).Count
}

function Start-GameDirect {
    Start-Process -FilePath $game -WorkingDirectory $gameDir -ErrorAction SilentlyContinue | Out-Null
}

function Start-Updater {
    if (Test-Path -LiteralPath $updater) {
        Start-Process -FilePath $updater -WorkingDirectory $gameRoot -ErrorAction SilentlyContinue | Out-Null
    }
}

$count = Get-GameCount
if ($count -ge $Instances) {
    Write-Host ("Игра уже запущена: окон {0}." -f $count)
    exit 0
}

if ($count -eq 0) {
    Write-Host 'Запускаю Asterios Updater (он проверит файлы и запустит игру)...'
    if (@(Get-Process -Name Asterios -ErrorAction SilentlyContinue).Count -eq 0) {
        Start-Updater
    }
    $deadline = (Get-Date).AddSeconds($WaitForUpdaterSeconds)
    while ((Get-Date) -lt $deadline) {
        Start-Sleep -Seconds 2
        $count = Get-GameCount
        if ($count -gt 0) { break }
    }
}

$count = Get-GameCount
if ($count -eq 0) {
    Write-Host 'Апдейтер не запустил игру за отведённое время. Пробую прямой запуск AsteriosGame.exe...'
    Start-GameDirect
    Start-Sleep -Seconds 8
    $count = Get-GameCount
}

if ($count -eq 0) {
    Write-Host 'Игра не запустилась. Проверьте окно Asterios Updater и лог Auto-Select.'
    exit 1
}

$attempts = 0
while ((Get-GameCount) -lt $Instances -and $attempts -lt 2) {
    $attempts++
    $before = Get-GameCount
    Write-Host ("Запускаю дополнительное окно (сейчас {0}, нужно {1})..." -f $before, $Instances)
    Start-GameDirect
    $waitUntil = (Get-Date).AddSeconds(12)
    while ((Get-Date) -lt $waitUntil) {
        Start-Sleep -Seconds 2
        if ((Get-GameCount) -gt $before) { break }
    }
    if ((Get-GameCount) -le $before -and @(Get-Process -Name Asterios -ErrorAction SilentlyContinue).Count -eq 0) {
        Write-Host 'Прямой запуск не дал окна, запускаю через Asterios Updater...'
        Start-Updater
        $waitUntil = (Get-Date).AddSeconds(45)
        while ((Get-Date) -lt $waitUntil) {
            Start-Sleep -Seconds 2
            if ((Get-GameCount) -gt $before) { break }
        }
    }
}

$count = Get-GameCount
Write-Host ''
Write-Host '============================================'
if ($count -gt 0) {
    Write-Host ("  ИГРА ЗАПУЩЕНА: окон {0}" -f $count)
} else {
    Write-Host '  ИГРА НЕ ЗАПУЩЕНА'
}
Write-Host '============================================'
if ($count -lt $Instances) {
    Write-Host ("Запущено {0} из {1} окон. Если нужно ещё — запустите {2} ещё раз." -f $count, $Instances, $game)
}
if ($count -gt 0) { exit 0 } else { exit 1 }
