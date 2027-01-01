param(
    [Parameter(Mandatory = $true)][string]$ProjectPath,
    [Parameter(Mandatory = $true)][string]$Godot,
    [string]$SmokeScript = 'res://scripts/dev/smoke_test.gd'
)

# 冷启动工程导入与冒烟的确定性入口：不靠固定帧数猜测导入完成时机。
# 每轮编辑器扫描后检查所有 .import 文件指向的 res://.godot/imported/ 产物是否真实落盘，最多 4 轮。

$ErrorActionPreference = 'Stop'
$proj = (Resolve-Path -LiteralPath $ProjectPath).Path

function Test-AllImportTargetsPresent([string]$root) {
    $missing = @()
    $importFiles = Get-ChildItem -LiteralPath $root -Recurse -File -Filter '*.import' | Where-Object { $_.FullName -notlike '*\.godot\*' }
    foreach ($if in $importFiles) {
        $txt = [System.IO.File]::ReadAllText($if.FullName)
        $m = [regex]::Match($txt, 'path="res://\.godot/imported/([^"]+)"')
        if ($m.Success) {
            $target = Join-Path $root ('.godot\imported\' + $m.Groups[1].Value)
            if (-not (Test-Path -LiteralPath $target)) {
                $missing += $target
            }
        }
    }
    return $missing
}

$missing = @(Test-AllImportTargetsPresent $proj)
$pass = 0
while ($missing.Count -gt 0 -and $pass -lt 4) {
    $pass++
    Write-Host "第 $pass 轮编辑器冷导入扫描（待生成 .godot/imported 产物 $($missing.Count) 个）..."
    & $Godot --editor --headless --path $proj --quit-after 900 2>&1 | Out-Null
    if ($LASTEXITCODE -ne 0) {
        throw "Godot 编辑器导入失败，退出码 $LASTEXITCODE"
    }
    $missing = @(Test-AllImportTargetsPresent $proj)
}
if ($missing.Count -gt 0) {
    throw "经 $pass 轮导入后仍有 .godot/imported 产物缺失：$($missing -join ', ')"
}

$out = & $Godot --headless --path $proj -s $SmokeScript 2>&1
$out | ForEach-Object { Write-Host $_ }
if ($LASTEXITCODE -ne 0) { exit $LASTEXITCODE }
if (@($out | Select-String 'SCRIPT ERROR').Count -gt 0) {
    Write-Host '冒烟输出包含 SCRIPT ERROR' -ForegroundColor Red
    exit 1
}
exit 0
