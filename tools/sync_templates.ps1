param(
    [switch]$Check,
    [switch]$PackZip
)

# 将公开仓规范源 addons/era 同步到所有模板工程（保持模板开箱即用且副本不漂移）。
# -Check：只比对不写入，发现漂移返回非零退出码。
# -PackZip：同步后把每个模板打成可直接解压打开的 zip 到 dist/templates/（自动排除 .godot 缓存）。

[Console]::OutputEncoding = [System.Text.Encoding]::UTF8
$ErrorActionPreference = 'Stop'

$repoRoot = (Resolve-Path (Join-Path $PSScriptRoot '..')).Path
$srcAddon = Join-Path $repoRoot 'addons\era'
$templatesRoot = Join-Path $repoRoot 'templates'

if (-not (Test-Path -LiteralPath $srcAddon)) {
    throw "找不到规范源目录: $srcAddon"
}

$drift = @()
$srcFiles = Get-ChildItem -LiteralPath $srcAddon -Recurse -File | Where-Object { $_.Extension -ne '.uid' }

foreach ($tplDir in Get-ChildItem -LiteralPath $templatesRoot -Directory -ErrorAction SilentlyContinue) {
    $dstAddon = Join-Path $tplDir.FullName 'addons\era'
    if ($Check) {
        foreach ($sf in $srcFiles) {
            $rel = $sf.FullName.Substring($srcAddon.Length).TrimStart('\')
            $df = Join-Path $dstAddon $rel
            if (-not (Test-Path -LiteralPath $df)) {
                $drift += "缺失: $($tplDir.Name)/addons/era/$rel"
                continue
            }
            $srcText = [System.IO.File]::ReadAllText($sf.FullName) -replace "`r`n", "`n"
            $dstText = [System.IO.File]::ReadAllText($df) -replace "`r`n", "`n"
            if ($srcText -ne $dstText) {
                $drift += "不一致: $($tplDir.Name)/addons/era/$rel"
            }
        }
    } else {
        if (Test-Path -LiteralPath $dstAddon) {
            $dstFiles = Get-ChildItem -LiteralPath $dstAddon -Recurse -File
            foreach ($df in $dstFiles) {
                if ($df.Extension -eq '.uid') { continue }
                $rel = $df.FullName.Substring($dstAddon.Length).TrimStart('\')
                $sf = Join-Path $srcAddon $rel
                if (-not (Test-Path -LiteralPath $sf)) {
                    [System.IO.File]::Delete($df.FullName)
                }
            }
        }
        foreach ($sf in $srcFiles) {
            $rel = $sf.FullName.Substring($srcAddon.Length).TrimStart('\')
            $df = Join-Path $dstAddon $rel
            [System.IO.Directory]::CreateDirectory([System.IO.Path]::GetDirectoryName($df)) | Out-Null
            [System.IO.File]::Copy($sf.FullName, $df, $true)
        }
        Write-Host "已同步 addons/era -> templates/$($tplDir.Name)"
    }

    if ($PackZip -and -not $Check) {
        Add-Type -AssemblyName System.IO.Compression.FileSystem
        $distDir = Join-Path $repoRoot 'dist\templates'
        [System.IO.Directory]::CreateDirectory($distDir) | Out-Null
        $zipPath = Join-Path $distDir ("godot-era-template-" + $tplDir.Name + ".zip")
        if (Test-Path -LiteralPath $zipPath) { [System.IO.File]::Delete($zipPath) }
        $zip = [System.IO.Compression.ZipFile]::Open($zipPath, [System.IO.Compression.ZipArchiveMode]::Create)
        try {
            $baseLen = $tplDir.FullName.TrimEnd('\').Length + 1
            $allFiles = Get-ChildItem -LiteralPath $tplDir.FullName -Recurse -File
            foreach ($f in $allFiles) {
                $relPath = $f.FullName.Substring($baseLen)
                if ($relPath -like '.godot*' -or $relPath -like 'dist/*') { continue }
                $entryName = ($relPath -replace '\\', '/')
                [System.IO.Compression.ZipFileExtensions]::CreateEntryFromFile($zip, $f.FullName, $entryName, [System.IO.Compression.CompressionLevel]::Optimal) | Out-Null
            }
        } finally {
            $zip.Dispose()
        }
        Write-Host "已打包: $zipPath"
    }
}

if ($Check) {
    if ($drift.Count -gt 0) {
        Write-Host "模板 addons/era 存在漂移（请运行 tools/sync_templates.ps1 同步）:" -ForegroundColor Red
        $drift | ForEach-Object { Write-Host "  $_" -ForegroundColor Red }
        exit 1
    }
    Write-Host "模板同步检查通过：所有模板副本与规范源一致。" -ForegroundColor Green
    exit 0
}
