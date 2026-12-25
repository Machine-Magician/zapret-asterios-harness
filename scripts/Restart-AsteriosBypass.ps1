[CmdletBinding()]
param(
    [string]$Root = (Split-Path -Parent $PSScriptRoot),
    [switch]$ForceProxy,
    [switch]$LaunchGame,
    [int]$Instances = 2
)

$ErrorActionPreference = 'Continue'
$root = (Resolve-Path -LiteralPath $Root).Path
$scriptsDir = Join-Path $root 'scripts'
$stateFile = Join-Path $root 'bin\configs\state'

if (@(Get-Process -Name AsteriosGame -ErrorAction SilentlyContinue).Count -gt 0) {
    Write-Host 'Сначала закройте все окна AsteriosGame. Перезапуск обхода при запущенной игре отключит её.'
    exit 1
}

if (-not $ForceProxy -and (Test-Path -LiteralPath $stateFile)) {
    foreach ($line in (Get-Content -LiteralPath $stateFile -Encoding UTF8 -ErrorAction SilentlyContinue)) {
        if ($line -match '^REDIRECT_RUNNING=(.+)$') {
            $ForceProxy = ($Matches[1].Trim() -eq '1')
            break
        }
    }
}
$expected = if ($ForceProxy) { 2 } else { 1 }

Write-Host 'Перезапускаю обход с чистого процесса...'
Get-Process -Name winws2 -ErrorAction SilentlyContinue | ForEach-Object {
    try { $_.Kill() } catch { }
}
Start-Sleep -Milliseconds 1000

$ok = $false
for ($attempt = 0; $attempt -lt 3 -and -not $ok; $attempt++) {
    $args = @('-NoProfile', '-ExecutionPolicy', 'Bypass', '-File', (Join-Path $scriptsDir 'Auto-Select.ps1'), '-Root', $root)
    if ($ForceProxy) { $args += '-ForceProxy' }
    & powershell.exe @args
    Start-Sleep -Seconds 2
    $winCount = @(Get-Process -Name winws2 -ErrorAction SilentlyContinue).Count
    if ($winCount -ge $expected) { $ok = $true }
}

if (-not $ok) {
    Write-Host 'Не удалось поднять обход после перезапуска. Проверьте auto.log.'
    exit 1
}
Write-Host 'Обход перезапущен.'

if ($LaunchGame) {
    Write-Host 'Запускаю игру...'
    & powershell.exe -NoProfile -ExecutionPolicy Bypass -File (Join-Path $scriptsDir 'Launch-AsteriosGame.ps1') -Instances $Instances
    exit $LASTEXITCODE
}
exit 0
