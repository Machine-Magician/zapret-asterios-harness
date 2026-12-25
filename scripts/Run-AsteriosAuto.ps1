[CmdletBinding()]
param(
    [string]$Root = (Split-Path -Parent $PSScriptRoot),
    [switch]$ForceProxy,
    [switch]$NoGameLaunch,
    [int]$IntervalSeconds = 20,
    [int]$RefreshMinutes = 15,
    [int]$Instances = 2,
    [int]$MaxIterations = 0
)

$ErrorActionPreference = 'Continue'
$root = (Resolve-Path -LiteralPath $Root).Path
$scriptsDir = Join-Path $root 'scripts'
$configsDir = Join-Path $root 'bin\configs'
$watchLog = Join-Path $configsDir 'watch.log'

function Write-Watch([string]$Message) {
    $line = ('[{0}] {1}' -f (Get-Date -Format 'yyyy-MM-dd HH:mm:ss'), $Message)
    try { Add-Content -LiteralPath $watchLog -Value $line -Encoding UTF8 } catch { }
    Write-Host $line
}

function Test-Admin {
    $id = [Security.Principal.WindowsIdentity]::GetCurrent()
    $p = New-Object Security.Principal.WindowsPrincipal($id)
    return $p.IsInRole([Security.Principal.WindowsBuiltInRole]::Administrator)
}

function Get-WinwsCount {
    return @(Get-Process -Name winws2 -ErrorAction SilentlyContinue).Count
}

function Get-GameCount {
    return @(Get-Process -Name AsteriosGame -ErrorAction SilentlyContinue).Count
}

function Invoke-AutoSelect {
    $args = @('-NoProfile', '-ExecutionPolicy', 'Bypass', '-File', (Join-Path $scriptsDir 'Auto-Select.ps1'), '-Root', $root)
    if ($ForceProxy) { $args += '-ForceProxy' }
    $null = & powershell.exe @args
    return $LASTEXITCODE
}

function Invoke-LaunchGame {
    $args = @('-NoProfile', '-ExecutionPolicy', 'Bypass', '-File', (Join-Path $scriptsDir 'Launch-AsteriosGame.ps1'), '-Instances', $Instances)
    $null = & powershell.exe @args
    return $LASTEXITCODE
}

function Stop-OldHarnessProcesses {
    try {
        $others = Get-CimInstance Win32_Process -Filter "Name='powershell.exe'" -ErrorAction SilentlyContinue |
            Where-Object {
                $_.ProcessId -ne $PID -and $_.CommandLine -and
                ($_.CommandLine -match 'Run-AsteriosAuto\.ps1' -or $_.CommandLine -match 'Auto-Select\.ps1')
            }
        foreach ($p in @($others)) {
            try {
                Stop-Process -Id $p.ProcessId -Force -ErrorAction Stop
                Write-Watch ("Остановлен старый процесс наблюдения/автовыбора (PID {0})." -f $p.ProcessId)
            } catch { }
        }
        if (@($others).Count -gt 0) { Start-Sleep -Milliseconds 700 }
    } catch { }
}

if (-not (Test-Admin)) {
    Write-Host 'Run-AsteriosAuto.ps1 требует прав администратора (WinDivert).'
    exit 1
}
if ($Instances -lt 1) { $Instances = 2 }

# Single instance: if another new-style watcher already holds the mutex, do not
# start a second one. Old watchers (without the mutex) are stopped below.
$mutex = New-Object System.Threading.Mutex($false, 'Global\ZapretAsteriosRun')
$hasMutex = $false
try { $hasMutex = $mutex.WaitOne(0) } catch [System.Threading.AbandonedMutexException] { $hasMutex = $true }
if (-not $hasMutex) {
    Write-Host 'Наблюдатель уже запущен в другом окне. Закройте старое окно и запустите auto снова.'
    exit 0
}

Stop-OldHarnessProcesses
Start-Sleep -Milliseconds 500

$expectedWinws = if ($ForceProxy) { 2 } else { 1 }
$gameLaunchAttempted = $false
$iteration = 0
$lastRefresh = Get-Date
if (Get-GameCount -gt 0) { $gameLaunchAttempted = $true }

Write-Watch 'Контроль обхода запущен. Не закрывайте это окно, пока играете (можно свернуть).'

while ($true) {
    $iteration++
    $needSelect = $false
    $winCount = Get-WinwsCount
    if ($winCount -lt $expectedWinws) {
        Write-Watch ("winws2 не запущен ({0}/{1}) — запускаю автовыбор." -f $winCount, $expectedWinws)
        $needSelect = $true
    }

    if ($needSelect) {
        $null = Invoke-AutoSelect
        $winCount = Get-WinwsCount
        if ($winCount -ge $expectedWinws) {
            Write-Watch 'Автовыбор завершён (сервис активен).'
        } else {
            Write-Watch 'Автовыбор не смог поднять сервис; повторю через интервал.'
        }
    }

    $winCount = Get-WinwsCount
    if (-not $NoGameLaunch -and -not $gameLaunchAttempted -and $winCount -ge $expectedWinws) {
        Write-Watch 'Запускаю игру...'
        $gameLaunchAttempted = $true
        $rc = Invoke-LaunchGame
        if ($rc -eq 0) {
            Write-Watch ("Игра запущена (окон: {0})." -f (Get-GameCount))
        } else {
            Write-Watch 'Скрипт запуска пока не увидел окно; если апдейтер ещё работает, игра может появиться позже.'
        }
    }

    if ($RefreshMinutes -gt 0 -and (Get-Date) -ge $lastRefresh.AddMinutes($RefreshMinutes)) {
        Write-Watch 'Обновляю списки/DNS и health-check...'
        & powershell.exe -NoProfile -ExecutionPolicy Bypass -File (Join-Path $scriptsDir 'Update-AsteriosLists.ps1') -Root $root -Quiet
        & powershell.exe -NoProfile -ExecutionPolicy Bypass -File (Join-Path $scriptsDir 'Health-Check.ps1') -Root $root -Quiet
        $lastRefresh = Get-Date
    }

    if ($MaxIterations -gt 0 -and $iteration -ge $MaxIterations) { break }
    Start-Sleep -Seconds $IntervalSeconds
}

Write-Watch 'Завершено по MaxIterations.'
try { $mutex.ReleaseMutex() } catch { }
exit 0
