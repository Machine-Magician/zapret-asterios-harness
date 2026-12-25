[CmdletBinding()]
param(
    [string]$Root = (Split-Path -Parent $PSScriptRoot),
    [string]$GameRoot = '',
    [switch]$Reconfigure,
    [switch]$NonInteractive
)

$ErrorActionPreference = 'Continue'
$root = (Resolve-Path -LiteralPath $Root).Path
$configDir = Join-Path $root 'bin\configs'
$configFile = Join-Path $configDir 'game-root.txt'
$defaultRoot = 'C:\Asterios'

New-Item -ItemType Directory -Force -Path $configDir | Out-Null

function Resolve-GameRoot([string]$InputPath) {
    if ([string]::IsNullOrWhiteSpace($InputPath)) { return $null }
    $p = $InputPath.Trim().Trim('"').Trim("'")
    if ([string]::IsNullOrWhiteSpace($p)) { return $null }
    if (-not [System.IO.Path]::IsPathRooted($p)) { return $null }
    if (Test-Path -LiteralPath $p -PathType Leaf) {
        $name = [System.IO.Path]::GetFileName($p)
        if ($name -ieq 'AsteriosGame.exe') {
            return (Split-Path -Parent (Split-Path -Parent $p))
        }
        if ($name -ieq 'Asterios.exe') {
            return (Split-Path -Parent $p)
        }
        return $null
    }
    if (Test-Path -LiteralPath $p -PathType Container) {
        if (Test-Path -LiteralPath (Join-Path $p 'asterios\AsteriosGame.exe')) { return $p }
        if (Test-Path -LiteralPath (Join-Path $p 'AsteriosGame.exe')) { return (Split-Path -Parent $p) }
    }
    return $null
}

function Test-GameRoot([string]$Path) {
    if ([string]::IsNullOrWhiteSpace($Path)) { return $false }
    return (Test-Path -LiteralPath (Join-Path $Path 'asterios\AsteriosGame.exe'))
}

# Read saved path unless -Reconfigure/-GameRoot was given.
$candidate = ''
if (-not [string]::IsNullOrWhiteSpace($GameRoot)) {
    $candidate = $GameRoot
} elseif (-not $Reconfigure -and (Test-Path -LiteralPath $configFile)) {
    $candidate = (Get-Content -LiteralPath $configFile -Encoding UTF8 -ErrorAction SilentlyContinue | Select-Object -First 1)
}
$resolved = Resolve-GameRoot $candidate
if (-not $resolved -and $Reconfigure -and -not [string]::IsNullOrWhiteSpace($GameRoot)) {
    $resolved = Resolve-GameRoot $GameRoot
}

if (-not $resolved) {
    if ($NonInteractive) {
        if (Test-GameRoot $defaultRoot) { $resolved = $defaultRoot }
    } else {
        Write-Host ''
        Write-Host 'Укажите, где лежит игра Asterios.'
        Write-Host 'Можно ввести папку с Asterios.exe и папкой asterios, или путь к AsteriosGame.exe.'
        for ($i = 0; $i -lt 3 -and -not $resolved; $i++) {
            $answer = Read-Host "Папка игры [$defaultRoot]"
            if ([string]::IsNullOrWhiteSpace($answer)) { $answer = $defaultRoot }
            $resolved = Resolve-GameRoot $answer
            if (-not $resolved) {
                Write-Host 'Не нашёл в этой папке asterios\AsteriosGame.exe. Попробуйте ещё раз.'
            }
        }
    }
}

if (-not $resolved -or -not (Test-Path -LiteralPath (Join-Path $resolved 'asterios\AsteriosGame.exe'))) {
    Write-Host 'Путь к игре не найден. Укажите папку, где лежит Asterios.exe и подпапка asterios.'
    exit 1
}

$resolved = (Resolve-Path -LiteralPath $resolved).Path
$enc = New-Object System.Text.UTF8Encoding($false)
[System.IO.File]::WriteAllText($configFile, $resolved + "`r`n", $enc)

Write-Host ("Путь к игре сохранён: {0}" -f $resolved)

# Add the game executables to Controlled Folder Access allowed apps.
$gamePaths = @(
    (Join-Path $resolved 'Asterios.exe'),
    (Join-Path $resolved 'asterios\AsteriosGame.exe'),
    (Join-Path $resolved 'asterios\AwesomiumProcess.exe')
)
try {
    $pref = Get-MpPreference -ErrorAction Stop
    $allowed = @($pref.ControlledFolderAccessAllowedApplications)
    $added = 0
    foreach ($path in $gamePaths) {
        if (-not (Test-Path -LiteralPath $path)) { continue }
        $exists = $false
        foreach ($a in $allowed) { if ($a -ieq $path) { $exists = $true; break } }
        if (-not $exists) {
            try {
                Add-MpPreference -ControlledFolderAccessAllowedApplications $path -ErrorAction Stop
                $added++
                Write-Host ("Defender: разрешено приложение {0}" -f $path)
            } catch {
                Write-Host ("Defender: не удалось добавить {0}: {1}" -f $path, $_.Exception.Message)
            }
        }
    }
    if ($added -eq 0) { Write-Host 'Defender: нужные приложения уже в разрешённом списке.' }
} catch {
    Write-Host ("Defender: не удалось проверить Controlled Folder Access: {0}" -f $_.Exception.Message)
}
exit 0
