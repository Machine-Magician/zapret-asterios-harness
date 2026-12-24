[CmdletBinding()]
param(
    [string]$Root = (Split-Path -Parent $PSScriptRoot),
    [switch]$Quiet
)

$ErrorActionPreference = 'Continue'
$root = (Resolve-Path -LiteralPath $Root).Path
$configsDir = Join-Path $root 'bin\configs'
$serversPath = Join-Path $configsDir 'servers'
$healthTxt = Join-Path $configsDir 'health.txt'
$healthJson = Join-Path $configsDir 'health.json'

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

$ports = @(2100, 2105, 2110, 8800)
$results = New-Object System.Collections.Generic.List[object]
$txt = New-Object System.Collections.Generic.List[string]
$lines = Get-Content -LiteralPath $serversPath -Encoding UTF8 -ErrorAction SilentlyContinue
$txt.Add(('Asterios health-check {0}' -f (Get-Date -Format 'yyyy-MM-dd HH:mm:ss')))
$txt.Add('IP|Type|City|Open ports')
foreach ($line in $lines) {
    $trim = $line.Trim()
    if ($trim -eq '' -or $trim.StartsWith('#')) { continue }
    $parts = $trim -split '\|'
    if ($parts.Count -lt 2) { continue }
    $ip = $parts[0].Trim()
    $type = $parts[1].Trim()
    $city = if ($parts.Count -ge 3) { $parts[2].Trim() } else { '' }
    $open = @()
    foreach ($port in $ports) {
        if (Test-TcpPort $ip $port 600) { $open += $port }
    }
    $status = if ($open.Count -gt 0) { 'OK' } else { 'FAIL' }
    $result = [pscustomobject]@{
        ip = $ip
        type = $type
        city = $city
        status = $status
        openPorts = @($open)
    }
    $results.Add($result)
    $txt.Add(('{0}|{1}|{2}|{3}' -f $ip, $type, $city, (($open -join ',') -replace '^$', 'none')))
    if (-not $Quiet) { Write-Host ("{0} {1} {2}: {3} {4}" -f $ip, $type, $city, $status, ($open -join ',')) }
}
$txt.Add('')
$txt.Add('Proxy is checked like other servers on ports 2100,2105,2110,8800.')
[System.IO.File]::WriteAllLines($healthTxt, $txt.ToArray(), (New-Object System.Text.UTF8Encoding($false)))
$json = $results | ConvertTo-Json -Depth 4
[System.IO.File]::WriteAllText($healthJson, $json, (New-Object System.Text.UTF8Encoding($false)))
exit 0
