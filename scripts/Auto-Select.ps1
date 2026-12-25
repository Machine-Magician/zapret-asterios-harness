[CmdletBinding()]
param(
    [string]$Root = (Split-Path -Parent $PSScriptRoot),
    [switch]$DryRun,
    [switch]$ForceProxy,
    [int]$WaitSeconds = 3
)

$ErrorActionPreference = 'Continue'
$root = (Resolve-Path -LiteralPath $Root).Path
$binDir = Join-Path $root 'bin'
$configsDir = Join-Path $binDir 'configs'
$listsDir = Join-Path $root 'lists'
$presetsDir = Join-Path $root 'presets'
$exe = Join-Path $binDir 'winws2.exe'
$logFile = Join-Path $configsDir 'auto.log'
$stateFile = Join-Path $configsDir 'state'
$resultFile = Join-Path $configsDir 'auto-result.txt'

function Write-Log([string]$Message) {
    $line = ('[{0}] {1}' -f (Get-Date -Format 'yyyy-MM-dd HH:mm:ss'), $Message)
    try { Add-Content -LiteralPath $logFile -Value $line -Encoding UTF8 } catch { }
    Write-Host $line
}

function Test-Admin {
    $id = [Security.Principal.WindowsIdentity]::GetCurrent()
    $p = New-Object Security.Principal.WindowsPrincipal($id)
    return $p.IsInRole([Security.Principal.WindowsBuiltInRole]::Administrator)
}

function Stop-Winws {
    Get-Process -Name winws2, winws -ErrorAction SilentlyContinue | ForEach-Object {
        try { $_.Kill() } catch { }
    }
    Start-Sleep -Milliseconds 700
}

function Get-PresetName([string]$File) {
    $path = Join-Path $presetsDir $File
    if (Test-Path -LiteralPath $path) {
        foreach ($line in (Get-Content -LiteralPath $path -Encoding UTF8 -ErrorAction SilentlyContinue)) {
            if ($line -match '^#\s*Name\s*:\s*(.+)$') { return $Matches[1].Trim() }
        }
    }
    return $File
}

function Test-TcpPort([string]$Ip, [int]$Port, [int]$TimeoutMs = 600) {
    $client = New-Object System.Net.Sockets.TcpClient
    try {
        $iar = $client.BeginConnect($Ip, $Port, $null, $null)
        if (-not $iar.AsyncWaitHandle.WaitOne($TimeoutMs, $false)) { return $false }
        $client.EndConnect($iar)
        return $true
    } catch {
        return $false
    } finally {
        try { $client.Close() } catch { }
    }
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

function Get-ProxyIp {
    $serversPath = Join-Path $configsDir 'servers'
    foreach ($line in (Get-Content -LiteralPath $serversPath -Encoding UTF8 -ErrorAction SilentlyContinue)) {
        $trim = $line.Trim()
        if ($trim -eq '' -or $trim.StartsWith('#')) { continue }
        $parts = $trim -split '\|'
        if ($parts.Count -lt 2) { continue }
        if ($parts[1].Trim() -match 'Прокси|Proxy') { return $parts[0].Trim() }
    }
    return '178.57.220.85'
}

function Get-GameTargets([string]$ProxyIp) {
    $ips = New-Object System.Collections.Generic.List[string]
    $healthPath = Join-Path $configsDir 'health.json'
    if (Test-Path -LiteralPath $healthPath) {
        try {
            $health = Get-Content -LiteralPath $healthPath -Raw -Encoding UTF8 | ConvertFrom-Json
            foreach ($item in @($health)) {
                if ($item.status -eq 'OK' -and $item.ip -ne $ProxyIp -and $item.type -notmatch 'Прокси|Proxy') {
                    $ips.Add([string]$item.ip)
                }
            }
        } catch { }
    }
    if ($ips.Count -eq 0) {
        $ipset = Join-Path $listsDir 'ipset-asteriosgame.txt'
        foreach ($line in (Get-Content -LiteralPath $ipset -Encoding UTF8 -ErrorAction SilentlyContinue)) {
            $ip = $line.Trim()
            if ($ip -match '^\d{1,3}(\.\d{1,3}){3}$' -and $ip -ne $ProxyIp) { $ips.Add($ip) }
        }
    }
    return @($ips | Select-Object -Unique)
}

function Test-Game([string[]]$Targets) {
    foreach ($ip in $Targets) {
        if (Test-TcpPort $ip 2100 600) { return $true }
        if (Test-TcpPort $ip 2110 400) { return $true }
    }
    return $false
}

function Start-WinwsPreset([string]$PresetFile, [string]$PidName) {
    $presetPath = Join-Path $presetsDir $PresetFile
    if (-not (Test-Path -LiteralPath $presetPath)) { return $false }
    $pidPath = Join-Path $configsDir $PidName
    if (Test-Path -LiteralPath $pidPath) { Remove-Item -LiteralPath $pidPath -Force -ErrorAction SilentlyContinue }
    # Start through the bundled Cygwin launcher (same way menu.sh does).
    # This detaches winws2 from the console, so services survive closing the cmd window.
    $bash = Join-Path $binDir 'bash.exe'
    if (Test-Path -LiteralPath $bash) {
        $drive = $root.Substring(0, 1).ToLowerInvariant()
        $rest = $root.Substring(3) -replace '\\', '/'
        $cygRoot = "/cygdrive/$drive/$rest"
        $cmd = "cd '$cygRoot' && ./bin/cygstart.exe --hide ./bin/winws2.exe --daemon --pidfile=./bin/configs/$PidName @./presets/$PresetFile"
        Start-Process -FilePath $bash -ArgumentList @('--login', '-c', $cmd) -WorkingDirectory $root -WindowStyle Hidden | Out-Null
        Start-Sleep -Seconds $WaitSeconds
    }
    if (@(Get-Process -Name winws2 -ErrorAction SilentlyContinue).Count -gt 0) { return $true }
    # Fallback: direct start.
    $args = @('--daemon', "--pidfile=$pidPath", "@$presetPath")
    Start-Process -FilePath $exe -ArgumentList $args -WorkingDirectory $root -WindowStyle Hidden | Out-Null
    Start-Sleep -Seconds $WaitSeconds
    return (@(Get-Process -Name winws2 -ErrorAction SilentlyContinue).Count -gt 0)
}

function Save-State([string]$PresetName, [string]$PresetFile, [bool]$Redirect) {
    $values = @{}
    foreach ($line in (Get-Content -LiteralPath $stateFile -Encoding UTF8 -ErrorAction SilentlyContinue)) {
        if ($line -match '^([^=]+)=(.*)$') { $values[$Matches[1].Trim()] = $Matches[2] }
    }
    $values['CURRENT_PRESET_NAME'] = $PresetName
    $values['CURRENT_PRESET_FILE'] = $PresetFile
    $values['BYPASS_RUNNING'] = '1'
    $values['REDIRECT_RUNNING'] = if ($Redirect) { '1' } else { '0' }
    $values['DNS_RUNNING'] = '0'
    $order = @('CURRENT_PRESET_NAME','CURRENT_PRESET_FILE','CURRENT_SERVER','CURRENT_DNS','BYPASS_RUNNING','REDIRECT_RUNNING','DNS_RUNNING')
    $lines = New-Object System.Collections.Generic.List[string]
    foreach ($k in $order) {
        if ($values.ContainsKey($k)) { $lines.Add("$k=$($values[$k])") }
    }
    $enc = New-Object System.Text.UTF8Encoding($false)
    [System.IO.File]::WriteAllText($stateFile, (($lines -join "`r`n") + "`r`n"), $enc)
}

if (-not (Test-Path -LiteralPath $exe)) {
    Write-Host "winws2.exe not found: $exe"
    exit 1
}

$candidates = @(
    'asterios-4.txt',
    'all-2.txt',
    'asterios-1.txt',
    'asterios-2.txt',
    'asterios-3.txt',
    'all-1.txt',
    'all-3.txt',
    'asteriosgame-1.txt',
    'asteriosgame-2.txt',
    'asteriosgame-3.txt'
)
$proxyIp = Get-ProxyIp
$gameTargets = Get-GameTargets $proxyIp

# Remember the currently selected preset in case all new trials fail.
$previousFile = $null
$previousName = $null
$previousRedirect = $false
foreach ($line in (Get-Content -LiteralPath $stateFile -Encoding UTF8 -ErrorAction SilentlyContinue)) {
    if ($line -match '^CURRENT_PRESET_FILE=(.+)$') { $previousFile = $Matches[1].Trim() }
    elseif ($line -match '^CURRENT_PRESET_NAME=(.+)$') { $previousName = $Matches[1].Trim() }
    elseif ($line -match '^REDIRECT_RUNNING=(.+)$') { $previousRedirect = ($Matches[1].Trim() -eq '1') }
}
if (-not $previousName -and $previousFile) { $previousName = Get-PresetName $previousFile }
if ($previousFile) {
    $candidates = @($previousFile) + @($candidates | Where-Object { $_ -ne $previousFile })
}

if ($DryRun) {
    Write-Host "Dry run. Proxy: $proxyIp"
    Write-Host ("Game targets: " + ($gameTargets -join ', '))
    foreach ($f in $candidates) {
        $p = Join-Path $presetsDir $f
        if (Test-Path -LiteralPath $p) { Write-Host ("Candidate: {0} ({1})" -f $f, (Get-PresetName $f)) }
    }
    exit 0
}

if (-not (Test-Admin)) {
    Write-Host "Run Auto-Select.ps1 as administrator: WinDivert requires elevation."
    exit 1
}

# Do not run two Auto-Select instances at the same time: they stop each other's
# winws2 and all site tests start failing.
try {
    $otherAuto = Get-CimInstance Win32_Process -Filter "Name='powershell.exe'" -ErrorAction SilentlyContinue |
        Where-Object { $_.ProcessId -ne $PID -and $_.CommandLine -and $_.CommandLine -match 'Auto-Select\.ps1' }
    if (@($otherAuto).Count -gt 0) {
        Write-Log 'Another Auto-Select is already running; skipping this run.'
        exit 2
    }
} catch { }

# If the current preset is working, do not restart it just because the user reran
# the launcher. This avoids killing a working bypass during a short site outage.
if (-not $ForceProxy -and $previousFile -and (Test-Path -LiteralPath (Join-Path $presetsDir $previousFile))) {
    $currentCount = @(Get-Process -Name winws2 -ErrorAction SilentlyContinue).Count
    if ($currentCount -gt 0 -and (Test-Site) -and (Test-Game $gameTargets)) {
        Write-Log ("Current preset works, keeping: {0} ({1})" -f $previousName, $previousFile)
        Save-State $previousName $previousFile $previousRedirect
        $msg = ("Auto-selected preset: {0} ({1}); redirect={2}; proxy={3}" -f $previousName, $previousFile, $previousRedirect, $proxyIp)
        [System.IO.File]::WriteAllText($resultFile, $msg + "`r`n", (New-Object System.Text.UTF8Encoding($false)))
        Write-Host $msg
        Write-Host ''
        Write-Host '============================================'
        Write-Host '  ОБХОД УЖЕ РАБОТАЕТ'
        Write-Host '============================================'
        exit 0
    }
}

Stop-Winws
$selectedFile = $null
$selectedName = $null
$redirectUsed = $false

foreach ($file in $candidates) {
    $presetPath = Join-Path $presetsDir $file
    if (-not (Test-Path -LiteralPath $presetPath)) { continue }
    $name = Get-PresetName $file
    Write-Log "Trying preset: $name ($file)"
    Stop-Winws
    if (-not (Start-WinwsPreset $file 'bypass.pid')) {
        Write-Log "Preset did not start: $name"
        continue
    }
    $siteOk = Test-Site
    $gameOk = Test-Game $gameTargets
    Write-Log ("Preset {0}: site={1} gameTcp={2}" -f $name, $siteOk, $gameOk)
    if (-not $siteOk) {
        Stop-Winws
        continue
    }
    if (-not $gameOk -or $ForceProxy) {
        Write-Log "Starting redirect through proxy $proxyIp"
        $redirectPath = Join-Path $configsDir 'redirect'
        [System.IO.File]::WriteAllText($redirectPath, ($proxyIp + "`r`n"), (New-Object System.Text.UTF8Encoding($false)))
        if (Start-WinwsPreset '.custom-redirect.txt' 'redirect.pid') {
            $gameOk2 = Test-Game $gameTargets
            Write-Log ("Redirect: gameTcp={0}" -f $gameOk2)
            if ($gameOk2) { $redirectUsed = $true }
        }
    }
    if ($gameOk -or $redirectUsed) {
        $selectedFile = $file
        $selectedName = $name
        break
    }
    Stop-Winws
}

if (-not $selectedFile) {
    Stop-Winws
    $restored = $false
    if ($previousFile -and (Test-Path -LiteralPath (Join-Path $presetsDir $previousFile))) {
        if (Start-WinwsPreset $previousFile 'bypass.pid') {
            $restored = $true
            if ($previousRedirect) {
                try {
                    $redirectPath = Join-Path $configsDir 'redirect'
                    [System.IO.File]::WriteAllText($redirectPath, ($proxyIp + "`r`n"), (New-Object System.Text.UTF8Encoding($false)))
                    Start-WinwsPreset '.custom-redirect.txt' 'redirect.pid' | Out-Null
                } catch { }
            }
            Save-State $previousName $previousFile $previousRedirect
            Write-Log ("Restored previous preset: {0} ({1})" -f $previousName, $previousFile)
        }
    }
    if ($restored) {
        $msg = 'No new working preset found. Previous preset restored.'
    } else {
        $msg = 'No working preset found. Services stopped.'
    }
    Write-Log $msg
    [System.IO.File]::WriteAllText($resultFile, $msg + "`r`n", (New-Object System.Text.UTF8Encoding($false)))
    Write-Host $msg
    exit 1
}

Save-State $selectedName $selectedFile $redirectUsed
$msg = ("Auto-selected preset: {0} ({1}); redirect={2}; proxy={3}" -f $selectedName, $selectedFile, $redirectUsed, $proxyIp)
Write-Log $msg
[System.IO.File]::WriteAllText($resultFile, $msg + "`r`n", (New-Object System.Text.UTF8Encoding($false)))
Write-Host $msg
Write-Host ''
Write-Host '============================================'
Write-Host '  ЗАПУСКАЙ ИГРУ'
Write-Host '============================================'
Write-Host ("Пресет: {0}; редирект через прокси: {1}" -f $selectedName, $redirectUsed)
Write-Host ''
exit 0
