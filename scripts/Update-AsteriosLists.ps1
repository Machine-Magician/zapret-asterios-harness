[CmdletBinding()]
param(
    [string]$Root = (Split-Path -Parent $PSScriptRoot),
    [switch]$Quiet
)

$ErrorActionPreference = 'Continue'
$root = (Resolve-Path -LiteralPath $Root).Path
$binDir = Join-Path $root 'bin'
$configsDir = Join-Path $binDir 'configs'
$listsDir = Join-Path $root 'lists'
$backupsDir = Join-Path $root 'backups\auto'
$timestamp = Get-Date -Format 'yyyyMMdd-HHmmss'
$backupRun = Join-Path $backupsDir $timestamp
$logFile = Join-Path $configsDir 'update.log'

function Write-Log([string]$Message) {
    $line = ('[{0}] {1}' -f (Get-Date -Format 'yyyy-MM-dd HH:mm:ss'), $Message)
    try { Add-Content -LiteralPath $logFile -Value $line -Encoding UTF8 } catch { }
    if (-not $Quiet) { Write-Host $line }
}

function Read-Lines([string]$Path) {
    if (Test-Path -LiteralPath $Path) {
        return @(Get-Content -LiteralPath $Path -Encoding UTF8 -ErrorAction SilentlyContinue)
    }
    return @()
}

function Write-Utf8NoBom([string]$Path, [string[]]$Lines) {
    $text = ($Lines -join "`r`n") + "`r`n"
    $encoding = New-Object System.Text.UTF8Encoding($false)
    [System.IO.File]::WriteAllText($Path, $text, $encoding)
}

function Resolve-HostIps([string]$Domain) {
    try {
        return @([System.Net.Dns]::GetHostAddresses($Domain) |
            ForEach-Object { $_.IPAddressToString } |
            Where-Object { $_ -match '^[0-9a-fA-F:\.]+$' } |
            Select-Object -Unique)
    } catch {
        return @()
    }
}

# Domains for site/updater and game authentication.
$siteDomains = @(
    'asterios.tm', 'www.asterios.tm', 'ru.asterios.tm', 'forum.asterios.tm', 'radio.asterios.tm',
    'cdn.asterios.tm', 'asterios.in', 'www.asterios.in', 'forum.asterios.in',
    'asterios-cdn.03012009.xyz', 'asterios-cdn2.66.kiev.ua', 'cloudflare-ech.com'
)
$authDomains = @(
    'asterios-auth.03012009.xyz', 'auth.asterios.in', 'auth.66.kiev.ua', 'authport.asterios.in'
)
$allDomains = @($siteDomains + $authDomains)

New-Item -ItemType Directory -Force -Path $backupsDir | Out-Null
New-Item -ItemType Directory -Force -Path $configsDir | Out-Null
New-Item -ItemType Directory -Force -Path $listsDir | Out-Null
New-Item -ItemType Directory -Force -Path $backupRun | Out-Null

# Backup files we are going to change.
$filesToBackup = @(
    (Join-Path $configsDir 'hosts'),
    (Join-Path $listsDir 'list-asterios.txt'),
    (Join-Path $listsDir 'ipset-asterios.txt'),
    (Join-Path $listsDir 'ipset-asteriosgame.txt'),
    (Join-Path $listsDir 'ipset-asteriosgame-redirect.txt')
)
foreach ($f in $filesToBackup) {
    if (Test-Path -LiteralPath $f) {
        Copy-Item -LiteralPath $f -Destination $backupRun -Force
    }
}

# Resolve all domain addresses via the current system resolver.
$resolved = @{}
foreach ($d in $allDomains) {
    $ips = Resolve-HostIps $d
    $resolved[$d] = @($ips)
    if ($ips.Count -eq 0) { Write-Log "DNS: no addresses for $d" }
}

# --- hosts ---
$hostsPath = Join-Path $configsDir 'hosts'
$oldHosts = Read-Lines $hostsPath
$resolvedDomainSet = @($allDomains | Where-Object { $resolved[$_].Count -gt 0 })
$keptHosts = New-Object System.Collections.Generic.List[string]
foreach ($line in $oldHosts) {
    $trim = $line.Trim()
    if ($trim -eq '' -or $trim.StartsWith('#')) { $keptHosts.Add($line); continue }
    $parts = $trim -split '\s+'
    if ($parts.Count -ge 2 -and ($resolvedDomainSet -contains $parts[1].ToLowerInvariant())) {
        continue
    }
    $keptHosts.Add($line)
}
$newHostLines = New-Object System.Collections.Generic.List[string]
$newHostLines.Add('')
$newHostLines.Add('# Asterios DNS (auto-updated ' + $timestamp + ')')
foreach ($d in $resolvedDomainSet) {
    foreach ($ip in $resolved[$d]) {
        $newHostLines.Add("$ip $d")
    }
}
$hostsOut = @($keptHosts.ToArray() + $newHostLines.ToArray() | Select-Object -Unique)
Write-Utf8NoBom $hostsPath $hostsOut

# --- domain hostlist ---
$listPath = Join-Path $listsDir 'list-asterios.txt'
$oldList = Read-Lines $listPath
$listOut = @($oldList + $allDomains | ForEach-Object { $_.Trim().ToLowerInvariant() } |
    Where-Object { $_ -and -not $_.StartsWith('#') } | Select-Object -Unique | Sort-Object)
Write-Utf8NoBom $listPath $listOut

# --- IPv4 ipsets ---
$siteV4 = @()
$authV4 = @()
foreach ($d in $siteDomains) { $siteV4 += @($resolved[$d] | Where-Object { $_ -match '^\d{1,3}(\.\d{1,3}){3}$' }) }
foreach ($d in $authDomains) { $authV4 += @($resolved[$d] | Where-Object { $_ -match '^\d{1,3}(\.\d{1,3}){3}$' }) }
$siteV4 = @($siteV4 | Select-Object -Unique)
$authV4 = @($authV4 | Select-Object -Unique)

$serverIps = @()
$serversPath = Join-Path $configsDir 'servers'
foreach ($line in (Read-Lines $serversPath)) {
    $trim = $line.Trim()
    if ($trim -eq '' -or $trim.StartsWith('#')) { continue }
    $ip = ($trim -split '\|')[0].Trim()
    if ($ip -match '^\d{1,3}(\.\d{1,3}){3}$') { $serverIps += $ip }
}
$serverIps = @($serverIps | Select-Object -Unique)

function Update-IpSet([string]$Path, [string[]]$ExtraIps) {
    $old = Read-Lines $Path
    $out = @($old + $ExtraIps | ForEach-Object { $_.Trim() } |
        Where-Object { $_ -and -not $_.StartsWith('#') } | Select-Object -Unique)
    Write-Utf8NoBom $Path $out
}

Update-IpSet (Join-Path $listsDir 'ipset-asterios.txt') $siteV4
Update-IpSet (Join-Path $listsDir 'ipset-asteriosgame.txt') @($authV4 + $serverIps)
Update-IpSet (Join-Path $listsDir 'ipset-asteriosgame-redirect.txt') @($authV4 + $serverIps)

Write-Log ("Updated hosts/lists. site IPv4: {0}; auth IPv4: {1}; servers: {2}; backup: {3}" -f $siteV4.Count, $authV4.Count, $serverIps.Count, $backupRun)
# Try to flush Windows DNS cache; ignore errors when not elevated.
try { & ipconfig.exe /flushdns 2>$null | Out-Null } catch { }
exit 0
