[CmdletBinding()]
param(
    [string]$GameRoot = '',
    [int]$Instances = 2,
    [int]$WaitForUpdaterSeconds = 180
)

$ErrorActionPreference = 'Continue'
$harnessRoot = Split-Path -Parent $PSScriptRoot
if ([string]::IsNullOrWhiteSpace($GameRoot)) {
    $configFile = Join-Path $harnessRoot 'bin\configs\game-root.txt'
    if (Test-Path -LiteralPath $configFile) {
        $GameRoot = (Get-Content -LiteralPath $configFile -Encoding UTF8 -ErrorAction SilentlyContinue | Select-Object -First 1)
    }
}
if ([string]::IsNullOrWhiteSpace($GameRoot)) {
    $setup = Join-Path $PSScriptRoot 'Setup-Asterios.ps1'
    if (Test-Path -LiteralPath $setup) {
        & $setup -Root $harnessRoot
        if (Test-Path -LiteralPath (Join-Path $harnessRoot 'bin\configs\game-root.txt')) {
            $GameRoot = (Get-Content -LiteralPath (Join-Path $harnessRoot 'bin\configs\game-root.txt') -Encoding UTF8 -ErrorAction SilentlyContinue | Select-Object -First 1)
        }
    }
}
if ([string]::IsNullOrWhiteSpace($GameRoot)) {
    Write-Host 'Путь к игре не задан. Запустите Setup-Asterios.ps1 или zapret-asterios-auto.cmd.'
    exit 1
}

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

function Get-UpdaterCount {
    return @(Get-Process -Name Asterios -ErrorAction SilentlyContinue).Count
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
    if (Get-UpdaterCount -eq 0) {
        Write-Host 'Запускаю Asterios Updater (он проверит файлы и запустит игру)...'
        Start-Updater
    } else {
        Write-Host 'Asterios Updater уже запущен, жду запуска игры...'
    }
    $deadline = (Get-Date).AddSeconds($WaitForUpdaterSeconds)
    while ((Get-Date) -lt $deadline) {
        Start-Sleep -Seconds 2
        if ((Get-GameCount) -gt 0) { break }
        if ((Get-UpdaterCount) -eq 0) { break }
    }
    if ((Get-GameCount) -eq 0 -and (Get-UpdaterCount) -gt 0) {
        Write-Host 'Апдейтер всё ещё проверяет файлы. Второе окно пока не запускаю — дождитесь появления игры.'
        exit 1
    }
}

$count = Get-GameCount
if ($count -eq 0) {
    # Give the updater a short grace period: it may exit right before the game window appears.
    $grace = (Get-Date).AddSeconds(12)
    while ((Get-Date) -lt $grace) {
        Start-Sleep -Seconds 1
        if ((Get-GameCount) -gt 0) { break }
    }
    $count = Get-GameCount
}
if ($count -eq 0) {
    Write-Host 'Апдейтер завершился, но игра не появилась. Пробую прямой запуск AsteriosGame.exe...'
    Start-GameDirect
    $wait = (Get-Date).AddSeconds(15)
    while ((Get-Date) -lt $wait) {
        Start-Sleep -Seconds 1
        if ((Get-GameCount) -gt 0) { break }
    }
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
    if ((Get-UpdaterCount) -eq 0) {
        Start-GameDirect
    }
    $updaterSeen = $false
    $waitUntil = (Get-Date).AddSeconds(45)
    while ((Get-Date) -lt $waitUntil) {
        Start-Sleep -Seconds 2
        if ((Get-GameCount) -gt $before) { break }
        if ((Get-UpdaterCount) -gt 0) { $updaterSeen = $true }
    }
    if ((Get-GameCount) -le $before -and $updaterSeen) {
        Write-Host 'Появился апдейтер дополнительного окна, жду запуска игры...'
        $waitUpdaterUntil = (Get-Date).AddSeconds($WaitForUpdaterSeconds)
        while ((Get-Date) -lt $waitUpdaterUntil) {
            Start-Sleep -Seconds 2
            if ((Get-GameCount) -gt $before) { break }
            if ((Get-UpdaterCount) -eq 0) { break }
        }
    }
    if ((Get-GameCount) -le $before -and (Get-UpdaterCount) -eq 0) {
        Write-Host 'Прямой запуск не дал окна, запускаю через Asterios Updater...'
        Start-Updater
        $waitUpdaterUntil = (Get-Date).AddSeconds($WaitForUpdaterSeconds)
        while ((Get-Date) -lt $waitUpdaterUntil) {
            Start-Sleep -Seconds 2
            if ((Get-GameCount) -gt $before) { break }
            if ((Get-UpdaterCount) -eq 0) { break }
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
