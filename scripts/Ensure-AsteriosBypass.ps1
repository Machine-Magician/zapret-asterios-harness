[CmdletBinding()]
param(
    [string]$Root = (Split-Path -Parent $PSScriptRoot),
    [switch]$ForceProxy,
    [int]$Retries = 1,
    [int]$RetryDelaySeconds = 12
)

$ErrorActionPreference = 'Continue'
$root = (Resolve-Path -LiteralPath $Root).Path
$scriptsDir = Join-Path $root 'scripts'
$stateFile = Join-Path $root 'bin\configs\state'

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

function Get-RedirectState {
    foreach ($line in (Get-Content -LiteralPath $stateFile -Encoding UTF8 -ErrorAction SilentlyContinue)) {
        if ($line -match '^REDIRECT_RUNNING=(.+)$') { return ($Matches[1].Trim() -eq '1') }
    }
    return $false
}

if (-not $ForceProxy -and (Get-RedirectState)) { $ForceProxy = $true }
$expected = if ($ForceProxy) { 2 } else { 1 }

for ($attempt = 0; $attempt -le $Retries; $attempt++) {
    $winCount = @(Get-Process -Name winws2 -ErrorAction SilentlyContinue).Count
    if ($winCount -ge $expected -and (Test-Site)) {
        Write-Host 'Обход активен.'
        exit 0
    }
    Write-Host 'Обход не активен или сайт не открывается. Запускаю автовыбор...'
    $args = @('-NoProfile', '-ExecutionPolicy', 'Bypass', '-File', (Join-Path $scriptsDir 'Auto-Select.ps1'), '-Root', $root)
    if ($ForceProxy) { $args += '-ForceProxy' }
    & powershell.exe @args
    $rc = $LASTEXITCODE
    $winCount = @(Get-Process -Name winws2 -ErrorAction SilentlyContinue).Count
    if ($rc -eq 0 -and $winCount -ge $expected -and (Test-Site)) {
        Write-Host 'Обход восстановлен.'
        exit 0
    }
    if ($attempt -lt $Retries) {
        Write-Host ("Повторю попытку через {0} секунд..." -f $RetryDelaySeconds)
        Start-Sleep -Seconds $RetryDelaySeconds
    }
}

Write-Host 'Не удалось восстановить обход. Запустите zapret-asterios-auto.cmd и проверьте auto.log.'
exit 1
