[CmdletBinding()]
param(
    [switch]$Test,
    [switch]$Online
)

$ErrorActionPreference = "Stop"
$repoRoot = Split-Path -Parent $PSScriptRoot
$bridgeDir = Join-Path $repoRoot "bridge\era-bridge"

[Environment]::SetEnvironmentVariable('NO_PROXY', '', 'Process')
[Environment]::SetEnvironmentVariable('no_proxy', '', 'Process')
if ($Online) {
    $env:HTTP_PROXY = 'http://127.0.0.1:7890'
    $env:HTTPS_PROXY = 'http://127.0.0.1:7890'
    $env:CARGO_HTTP_PROXY = 'http://127.0.0.1:7890'
}

# 默认 release 配置含 thin-lto + codegen-units=1 很慢；桥接静态库用 opt-level 2 / 16 单元即可
$env:CARGO_PROFILE_RELEASE_LTO = 'false'
$env:CARGO_PROFILE_RELEASE_CODEGEN_UNITS = '16'
$env:CARGO_PROFILE_RELEASE_OPT_LEVEL = '2'

Push-Location $bridgeDir
try {
    if ($Test) {
        $env:CARGO_PROFILE_DEV_OPT_LEVEL = '1'
        $env:CARGO_PROFILE_TEST_OPT_LEVEL = '1'
        & cargo test --offline
        if ($LASTEXITCODE -ne 0) { throw "cargo test failed ($LASTEXITCODE)" }
    }
    $buildArgs = @('build', '--release')
    if (-not $Online) { $buildArgs += '--offline' }
    & cargo @buildArgs
    if ($LASTEXITCODE -ne 0) { throw "cargo build --release failed ($LASTEXITCODE)" }
} finally {
    Pop-Location
}

$libPath = Join-Path $bridgeDir 'target\release\era_bridge.lib'
if (-not (Test-Path -LiteralPath $libPath)) {
    $libPath = Join-Path $bridgeDir 'target\release\libera_bridge.a'
}
if (-not (Test-Path -LiteralPath $libPath)) { throw "staticlib not found under $bridgeDir" }
Write-Output "ERA_BRIDGE_LIB=$libPath"
