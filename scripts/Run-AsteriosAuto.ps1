[CmdletBinding()]
param(
    [string]$Root = (Split-Path -Parent $PSScriptRoot),
    [switch]$ForceProxy,
    [switch]$NoGameLaunch,
    [int]$IntervalSeconds = 20,
    [int]$SiteFailThreshold = 3,
    [int]$RefreshMinutes = 15,
    [int]$Instances = 2,
    [int]$MaxIterations = 0
)

$ErrorActionPreference = 'Continue'
$root = (Resolve-Path -LiteralPath $Root).Path
$scriptsDir = Join-Path $root 'scripts'
$configsDir = Join-Path $root 'bin\configs'
$watchLog = Join-Path $configsDir 'watch.log'
$autoLog = Join-Path $configsDir 'auto.log'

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

function Test-Site {
    try {
        [Net.ServicePointManager]::SecurityProtocol = [Net.SecurityProtocolType]::Tls12
        $req = [System.Net.HttpWebRequest]::Create('https://asterios.tm/')
        $req.Timeout = 9000
        $req.ReadWriteTimeout = 9000
        $req.UserAgent = 'Mozilla/5.0'
        $req.AllowAutoRedirect = $true
        $resp = $req.GetResponse()
        $code = [int]$resp.StatusCode
        try { $resp.Close() } catch { }
        return ($code -ge 200 -and $code -lt 500)
    } catch [System.Net.WebException] {
        if ($_.Exception.Response) {
            try { $_.Exception.Response.Close() } catch { }
            return $true
        }
        return $false
    } catch {
        return $false
    }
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
    & powershell.exe @args
    return $LASTEXITCODE
}

function Invoke-LaunchGame {
    $args = @('-NoProfile', '-ExecutionPolicy', 'Bypass', '-File', (Join-Path $scriptsDir 'Launch-AsteriosGame.ps1'), '-Instances', $Instances)
    & powershell.exe @args
    return $LASTEXITCODE
}

if (-not (Test-Admin)) {
    Write-Host 'Run-AsteriosAuto.ps1 требует прав администратора (WinDivert).'
    exit 1
}
if ($Instances -lt 1) { $Instances = 2 }

$expectedWinws = if ($ForceProxy) { 2 } else { 1 }
$gameLaunchAttempted = $false
$siteFailures = 0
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
    } else {
        if (Test-Site) {
            $siteFailures = 0
        } else {
            $siteFailures++
            Write-Watch ("Сайт Asterios не открывается ({0}/{1})." -f $siteFailures, $SiteFailThreshold)
            if ($siteFailures -ge $SiteFailThreshold) {
                $needSelect = $true
                $siteFailures = 0
            }
        }
    }

    if ($needSelect) {
        $rc = Invoke-AutoSelect
        if ($rc -eq 0) {
            Write-Watch 'Автовыбор завершён успешно.'
        } else {
            Write-Watch 'Автовыбор не нашёл рабочий пресет; повторю через интервал.'
        }
    }

    $winCount = Get-WinwsCount
    if (-not $NoGameLaunch -and -not $gameLaunchAttempted -and $winCount -ge $expectedWinws -and (Test-Site)) {
        Write-Watch 'Запускаю игру...'
        $gameLaunchAttempted = $true
        $rc = Invoke-LaunchGame
        if ($rc -eq 0) {
            Write-Watch ("Игра запущена (окон: {0})." -f (Get-GameCount))
        } else {
            Write-Watch 'Скрипт запуска игры не увидел окно; смотрите сообщения выше/лог апдейтера.'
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
exit 0
