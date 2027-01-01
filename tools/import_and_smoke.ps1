param(
    [Parameter(Mandatory = $true)][string]$ProjectPath,
    [Parameter(Mandatory = $true)][string]$Godot,
    [string]$SmokeScript = 'res://scripts/dev/smoke_test.gd'
)

# 冷启动工程导入与冒烟的确定性入口：使用 Godot 官方 --import（等待 EditorFileSystem 首次扫描完成才退出），
# 核验 .import 目标落盘后执行冒烟。Start-Process -Wait 只等主进程句柄、stdout/stderr 落独立文件，
# 配合 --quit-after 兜底帧数，确保脚本异常中断或子进程继承句柄时也不会无限挂起。

$ErrorActionPreference = 'Stop'
$proj = (Resolve-Path -LiteralPath $ProjectPath).Path
$logDir = Join-Path $env:TEMP ("godot-era-smoke-" + [guid]::NewGuid().ToString('N').Substring(0, 8))
[System.IO.Directory]::CreateDirectory($logDir) | Out-Null

function Invoke-Godot([string[]]$extraArgs, [string]$tag) {
    $outLog = Join-Path $logDir "$tag.out.log"
    $errLog = Join-Path $logDir "$tag.err.log"
    $p = Start-Process -FilePath $Godot -ArgumentList $extraArgs -NoNewWindow -PassThru -RedirectStandardOutput $outLog -RedirectStandardError $errLog
    $p.WaitForExit()
    $stdout = if (Test-Path -LiteralPath $outLog) { [System.IO.File]::ReadAllText($outLog) } else { '' }
    $stderr = if (Test-Path -LiteralPath $errLog) { [System.IO.File]::ReadAllText($errLog) } else { '' }
    return @{ ExitCode = $p.ExitCode; StdOut = $stdout; StdErr = $stderr }
}

$imp = Invoke-Godot @('--headless', '--path', $proj, '--import') 'import'
if ($imp.ExitCode -ne 0) {
    Write-Host $imp.StdOut
    Write-Host $imp.StdErr
    throw "Godot --import 失败，退出码 $($imp.ExitCode)"
}
if (-not (Test-Path -LiteralPath (Join-Path $proj '.godot\global_script_class_cache.cfg'))) {
    throw "--import 后未生成全局类缓存 .godot/global_script_class_cache.cfg"
}

$importFiles = Get-ChildItem -LiteralPath $proj -Recurse -File -Filter '*.import' | Where-Object { $_.FullName -notlike '*\.godot\*' }
foreach ($if in $importFiles) {
    $txt = [System.IO.File]::ReadAllText($if.FullName)
    $m = [regex]::Match($txt, 'path="res://\.godot/imported/([^"]+)"')
    if ($m.Success) {
        $target = Join-Path $proj ('.godot\imported\' + $m.Groups[1].Value)
        if (-not (Test-Path -LiteralPath $target)) {
            throw ".import 目标产物未落盘：$target"
        }
    }
}

# --quit-after 1800 仅作异常兜底（正常冒烟 20 帧内自行 quit）；一旦出现 SCRIPT ERROR 或超时非零退出直接报红
$smoke = Invoke-Godot @('--headless', '--path', $proj, '-s', $SmokeScript, '--quit-after', '1800') 'smoke'
$allText = $smoke.StdOut + "`n" + $smoke.StdErr
Write-Host $smoke.StdOut
if ($smoke.StdErr.Trim().Length -gt 0) { Write-Host $smoke.StdErr }
if ($allText -match 'SCRIPT ERROR') {
    throw "冒烟输出包含 SCRIPT ERROR（日志：$logDir）"
}
if ($smoke.ExitCode -ne 0 -or $allText -match 'failures=[1-9]') {
    throw "冒烟未通过（exit=$($smoke.ExitCode)，日志：$logDir）"
}
exit 0
