# godot-era

基于 **Godot 4.8** 与 **纯 GDScript** 的通用 Era 游戏制作框架（`addons/era`）与官方游戏模板（`templates/`）。

- **主产品**：创作者使用 GDScript、Godot 场景（`.tscn`）与 Resource（`.tres`）编写新的 Era 游戏。框架本身可在**官方原版 Godot 4.8** 上直接运行。
- **模板**：内置通用起步模板与经典回合制养成/SLG 模板，开箱即用。
- **ERB 过渡**：Legacy ERB 兼容通过 Rust 内核（Rusera）薄桥运行，仅作旧作迁移与过渡用途。

## 仓库布局

```text
addons/era/        纯 GDScript 核心框架（本仓规范源，含编辑器口上试跑 Dock、SKILL.md 与 era check CLI）
templates/         独立可打开的 Godot 游戏模板工程
modules/era/       可选 C++ 轻模块：EraErbSession（Legacy ERB 桥）与 EraModSandbox（L2 WASM 沙箱）
bridge/era-bridge/ Rust 静态库桥（C ABI，直链 Rusera SessionBootSpec 与 rusera-mod-wasm ModRuntime）
registry/          官方 Mod 索引包源与工具生成的 index.json（含逐文件 sha256 与兼容版本区间）
tools/             数据代码生成、模板同步、Registry 生成/校验、Legacy 编译脚本、VS Code 语法包
```

## Mod 生态与 L2 WASM 沙箱（M4）

- **三层 Mod 模型**：L1 JSON 数据合并与 L3 GDScript `mod_init(api)` 在官方原版 Godot 直接可用；L2 WASM 沙箱只在含 `EraModSandbox` 的自定义 Godot 上启用，原版自动跳过并记入 `load_notes`，其余层级不受影响。
- **L2 沙箱安全边界**：直接桥接 Rusera `rusera-mod-wasm`（`wasmi` 解释器）——确定性执行配置、每次调用 fuel 配额、内存配额与 `enforced_limits(strict)`、能力白名单二次校验、命令缓冲整批事务（失败/trap 整批丢弃、致命 trap 毒化实例、未声明 hook 等非致命错误不毒化）。
- **Mod 声明**：在 `era.mod.json` 写 `"wasm": "mod.wasm"` 与嵌套 `"wasm_manifest": { "id", "version", "abi_version": 1, "state_schema": 1, "capabilities": [...], "hooks": [...] }`（嵌套字段避免与 L1/L3 顶层 `version`/`entry` 冲突）。未写 `wasm_manifest` 时可由顶层字段合成（`wasm_hooks` / `wasm_capabilities`）。
- **调用与存档**：`EraModManager.call_mod_hook(mod_id, hook, payload)` 返回 `{ok, output, error, fuel_used}`；`export_wasm_states()` 导出各 Mod 的私有状态快照（base64），`restore_wasm_state(mod_id, b64)` 原子恢复（失败用旧快照回滚原实例）。
- **官方 Mod 索引**：包源放 `registry/packages/<id>/<version>/`（`era.mod.json` + `package.json` 发布元数据），用 `tools/registry_tool.gd` 生成/校验 `registry/index.json`。客户端 `EraModRegistry`（原版 Godot 可用）提供兼容版本筛选 `find_latest` / `list_available`、按逐文件 sha256 的 `install_package_dir`、以及带整包 sha256 校验和 zip-slip 防护的 `install_zip`。
- **模板分发**：GitHub Release `v0.1.0` 直接提供 `godot-era-template-starter.zip`、`godot-era-template-classic-slg.zip`（解压后直接用官方 Godot 4.8 导入）与 L2 示例 Mod 包 `godot-era-wasm-hello-mod.zip`，附 `SHA256SUMS.txt`。

```powershell
# 生成 / 校验官方 Mod 索引（原版 Godot 即可）
& $godot --headless --path . -s res://tools/registry_tool.gd -- --action=generate
& $godot --headless --path . -s res://tools/registry_tool.gd -- --action=verify
# L2 沙箱冒烟：自定义二进制验证 14 项沙箱断言；原版二进制验证 4 项干净回退断言
& $custom --headless --path . -s res://tests/l2_wasm_smoke.gd
& $godot --headless --path . -s res://tests/l2_wasm_smoke.gd
```


## 创作工具与 Legacy ERB 桥

- **编辑器「口上」Dock**：启用 `era` 插件后自动挂载到编辑器右侧，支持选择 `.erakojo`、带语法高亮的编辑与保存、按任意 `@label` 和初始变量 JSON 脱离剧情流程直接试跑。
- **口上静态校验 CLI（Agent 友好）**：`-- --dir res://data/kojo --json` 输出机器可读错误列表（行号 + 原因），负例退出码 1、路径错误退出码 2。
- **Legacy ERB 兼容桥（可选）**：`bridge/era-bridge` 直链 Rusera `SessionBootSpec` 导出纯 C ABI；`modules/era` 通过 `custom_modules` 外挂编译注册 `EraErbSession`，无需修改 Godot 源码。官方原版 Godot 上主产品与模板完全不依赖该模块，Legacy 接口干净返回 `ERR_UNAVAILABLE`。

### 编译带 Legacy 能力的自定义 Godot 4.8

需要本机 MSVC 2022 BuildTools、Rust（`cargo`）、Python 3.12 隔离环境（装 `scons` 与 `zstandard`）以及同级目录的 `D:\DSH\rusera-work`（或调整 `bridge/era-bridge/Cargo.toml` 路径依赖）：

```powershell
& tools/build_legacy_bridge.ps1            # 编译 era_bridge.lib（加 -Test 同时跑 Rust 测试）
& tools/build_legacy_godot.ps1             # 默认源码目录 D:\DSH\oss\godot，可用 -GodotSource 指定
# 编译完成后（日志在 $env:TEMP/godot-era-m2-build/scons-out.log）：
$custom = "D:/DSH/oss/godot/bin/godot.windows.template_debug.x86_64.console.exe"
& $custom --headless --path (Get-Location).Path -s res://tests/legacy_bridge_smoke.gd
```

## 模板

- **`templates/starter`**：最小起步工程。主界面是可直接在编辑器里拖动修改的 `scenes/main.tscn` 原生节点树（左侧引导员档案看板 + 右侧文本流与按钮），配 `.erakojo` 开场剧情与存读档。
- **`templates/classic-slg`**：经典回合制社团经营 SLG（角色培养、好感事件、能力升级、商店分页、礼物背包、Mod 注入活动与价格钩子、跨口上/跨子界面游标级存读档）。左侧名册使用 `EraCharacterCard` 角色卡组件，顶栏「存档管理」打开由 3 个 `EraSaveSlotRow` 组件拼成的 `scenes/save_load_page.tscn`。
- **`templates/guild-quest`**：非 18+ 奇幻冒险公会经营模板（奇幻委托板、疲劳与战力纯规则函数、`.tres` 委托与 `EraCharacterDef` 队员原型、内置 L1 示例 Mod 委托注入、条件分支口上）。左侧队伍栏在 `main.tscn` 内直接编辑，账簿页 `scenes/ledger_page.tscn` 全部为场景内节点。

### 可视化界面与组件用法

模板主场景不再由代码拼 UI：`main.tscn` 里摆好真实节点，`EraApp`（场景树中的节点，`auto_build_default_ui = false`）通过 `app.bind_root_ui($UI)` 接管绑定：

- 按节点名识别 `StatusLabel`（`Label`）、`ConsoleView`（`EraConsoleView`）、`PhaseTitle`（`Label`）、`BlockRenderer`（`EraBlockRenderer`），位置与外观完全由 `.tscn` 决定，改名或换类型不存在的节点不影响其余绑定。
- 若想让 `EraApp` 自动生成界面：保持 `auto_build_default_ui = true`，它会实例化 `ui_scene`（默认 `res://addons/era/ui/scenes/era_default_ui.tscn`，也可在检查器换成你自己的 `.tscn`）。
- 自定义侧边栏/状态栏：在 `.tscn` 里加 `Label` 等节点，监听 `app.view_rendered` 信号刷新文本（模板左侧看板即此写法）。
- 可拖拽复用的组件场景（位于 `res://addons/era/ui/components/`）：
  - `era_character_card.tscn`（`EraCharacterCard`）：角色卡，拖进任意容器后调 `bind_character(ch)` 或 `bind_text(title, body)`，按钮信号 `action_pressed(char_id)`；`button_text` / `show_button` 可在检查器配置。
  - `era_save_slot_row.tscn`（`EraSaveSlotRow`）：存读档行，检查器填 `slot`，脚本里调 `bind_app(app, caption)` 即自动读写档，也可只监听 `save_requested` / `load_requested` 信号。
- 自定义弹页：根节点脚本继承 `EraScreenPage`，在 `.tscn` 里摆好控件并连接按钮到 `close(...)`，数据在 `_ready` 里从 `page_args` 读取；用 `app.open_screen_page(场景, 参数)` 打开（参考 `guild-quest` 账簿页与 `classic-slg` 存档页）。

### 运行旧 ERB 游戏（Legacy 过渡）

使用已链接 `modules/era` 的自定义 Godot 4.8 打开内置运行场景，可直接游玩已用 Rusera `erbcc`（strict）编译出 `program.erbc` / `program.meta` / `program.stmt.idx` 三件套的旧 Era 游戏：

```powershell
& $customGodot --path (Get-Location).Path res://addons/era/legacy/era_legacy_player.tscn -- --legacy-root=<游戏根目录> --legacy-erbc=<erbc.v1目录> --legacy-write-root=<存档隔离目录>
```

界面为可点击 BBCode 控制台（颜色/按钮直点、文本/数值输入、任意键继续、快照存读、重开），原游戏目录只读不写。详情与已验证边界见 [docs/compatibility.md](docs/compatibility.md)。

兼容度、`.erakojo` 指令全集与 Legacy ERB 桥边界见 [docs/compatibility.md](docs/compatibility.md)。模板 zip 可从 GitHub Releases 下载，解压后用官方 Godot 4.8 导入 `project.godot` 即可。

## 本地验证（PowerShell 7）

```powershell
$godot = "path/to/Godot_v4.8-stable_win64_console.exe"
# 核心定向测试
& $godot --headless --path . -s res://tests/run_tests.gd
# 同步 addons/era 到模板 / 检查同步一致性 / 打 zip 到 dist/templates
& tools/sync_templates.ps1
& tools/sync_templates.ps1 -Check
& tools/sync_templates.ps1 -PackZip
# 模板口上资源冷导入与端到端冒烟（自动确认 .godot/imported 产物落盘后再跑冒烟）
foreach ($tpl in @("starter", "classic-slg", "guild-quest")) {
  & tools/import_and_smoke.ps1 -ProjectPath "templates/$tpl" -Godot $godot
}
# CSV -> 强类型 GDScript 生成与新鲜度检查
& $godot --headless --path . -s res://tools/gen_era_data.gd -- --src templates/classic-slg/data/csv --out templates/classic-slg/scripts/generated/club_gen_data.gd
```

## 许可证

MIT，见 [LICENSE](LICENSE)。
