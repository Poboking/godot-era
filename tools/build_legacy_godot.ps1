[CmdletBinding()]
param(
    [string]$GodotSource = 'D:\DSH\oss\godot',
    [string]$PythonExe = 'D:\DSH\oss\godot-build-venv\Scripts\python.exe',
    [int]$Jobs = 0,
    [switch]$Clean
)

$ErrorActionPreference = "Stop"
$repoRoot = Split-Path -Parent $PSScriptRoot
$customModules = Join-Path $repoRoot 'modules'
if (-not (Test-Path -LiteralPath (Join-Path $GodotSource 'SConstruct'))) {
    throw "Godot source SConstruct not found: $GodotSource"
}
if (-not (Test-Path -LiteralPath $PythonExe)) {
    throw "SCons Python not found: $PythonExe（先用 uv 建 Python 3.12 venv 并安装 scons）"
}

$bridgeLib = Join-Path $repoRoot 'bridge\era-bridge\target\release\era_bridge.lib'
if (-not (Test-Path -LiteralPath $bridgeLib)) {
    throw "era_bridge.lib not built yet. Run tools/build_legacy_bridge.ps1 first."
}

if ($Jobs -le 0) {
    $os = Get-CimInstance Win32_OperatingSystem
    $totalGb = [int]($os.TotalVisibleMemorySize / 1MB)
    $cpuJobs = [Math]::Max(4, [Environment]::ProcessorCount - 8)
    $memJobs = [Math]::Max(4, [int]($totalGb / 2))
    $Jobs = [Math]::Min($cpuJobs, $memJobs)
}

$logDir = Join-Path $env:TEMP 'godot-era-m2-build'
[System.IO.Directory]::CreateDirectory($logDir) | Out-Null
$outLog = Join-Path $logDir 'scons-out.log'
$errLog = Join-Path $logDir 'scons-err.log'
$pidFile = Join-Path $logDir 'scons.pid'

$sconsArgs = @(
    '-u',
    '-m', 'SCons',
    '-j', "$Jobs",
    'platform=windows',
    'target=template_debug',
    'disable_path_overrides=no',
    'arch=x86_64',
    "custom_modules=$customModules",
    'disable_3d=yes',
    'accesskit=no',
    'd3d12=no',
    'angle=no',
    'module_mono_enabled=no',
    'tests=no',
    'debug_symbols=no',
    'optimize=speed'
)
if ($Clean) { $sconsArgs += '-c' }

# 分离进程启动，避免长编被单次命令超时终止
$p = Start-Process -FilePath $PythonExe -ArgumentList $sconsArgs -WorkingDirectory $GodotSource `
    -RedirectStandardOutput $outLog -RedirectStandardError $errLog -PassThru -WindowStyle Hidden
[System.IO.File]::WriteAllText($pidFile, "$($p.Id)")
Write-Output "Godot custom_modules build started: PID=$($p.Id) Jobs=$Jobs"
Write-Output "stdout log: $outLog"
Write-Output "stderr log: $errLog"
