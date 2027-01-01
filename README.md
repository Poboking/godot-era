# godot-era

基于 **Godot 4.8** 与 **纯 GDScript** 的通用 Era 游戏制作框架（`addons/era`）与官方游戏模板（`templates/`）。

- **主产品**：创作者使用 GDScript、Godot 场景（`.tscn`）与 Resource（`.tres`）编写新的 Era 游戏。框架本身可在**官方原版 Godot 4.8** 上直接运行。
- **模板**：内置通用起步模板与经典回合制养成/SLG 模板，开箱即用。
- **ERB 过渡**：Legacy ERB 兼容通过 Rust 内核（Rusera）薄桥运行，仅作旧作迁移与过渡用途。

## 仓库布局

```text
addons/era/        纯 GDScript 核心框架（本仓规范源）
templates/         独立可打开的 Godot 游戏模板工程
modules/era/       可选轻模块：ERB Legacy 兼容桥（配合 Godot custom_modules）
tools/             数据代码生成、模板同步、静态检查工具（均用 GDScript/PowerShell 编写）
```

## 模板

- **`templates/starter`**：最小起步工程（`EraApp` 默认 UI、`.erakojo` 开场剧情与选项、存读档）。
- **`templates/classic-slg`**：经典回合制社团经营 SLG（角色培养、好感事件、能力升级、商店分页、礼物背包、Mod 注入活动与价格钩子、跨口上/跨子界面游标级存读档）。

模板是完整独立工程，克隆后直接用 Godot 4.8 打开对应子目录即可运行（`addons/era` 已内置同步）。

## 本地验证（PowerShell 7）

```powershell
$godot = "path/to/Godot_v4.8-stable_win64_console.exe"
# 核心定向测试（42 项断言组）
& $godot --headless --path . -s res://tests/run_tests.gd
# 同步 addons/era 到模板 / 检查同步一致性 / 打 zip 到 dist/templates
& tools/sync_templates.ps1
& tools/sync_templates.ps1 -Check
& tools/sync_templates.ps1 -PackZip
# 模板口上资源导入与端到端冒烟
foreach ($tpl in @("starter", "classic-slg")) {
  & $godot --editor --headless --path "templates/$tpl" --quit-after 240
  & $godot --headless --path "templates/$tpl" -s res://scripts/dev/smoke_test.gd
}
# CSV -> 强类型 GDScript 生成与新鲜度检查
& $godot --headless --path . -s res://tools/gen_era_data.gd -- --src templates/classic-slg/data/csv --out templates/classic-slg/scripts/generated/club_gen_data.gd
```

## 许可证

MIT，见 [LICENSE](LICENSE)。
