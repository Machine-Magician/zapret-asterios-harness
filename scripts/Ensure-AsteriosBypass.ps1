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
    if ($winCount -ge $expected) {
        Write-Host 'Обход активен.'
        exit 0
    }
    Write-Host 'Обход не активен. Запускаю автовыбор...'
    $args = @('-NoProfile', '-ExecutionPolicy', 'Bypass', '-File', (Join-Path $scriptsDir 'Auto-Select.ps1'), '-Root', $root)
    if ($ForceProxy) { $args += '-ForceProxy' }
    & powershell.exe @args
    $winCount = @(Get-Process -Name winws2 -ErrorAction SilentlyContinue).Count
    if ($winCount -ge $expected) {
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
