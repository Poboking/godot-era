# AGENTS.md — godot-era（公开生产仓）

本仓只落**生产代码与必要说明**。调研、任务看板、波次计划、内部决策记录一律放私仓 `Poboking/godot-era-workspace`（本地 `D:\DSH\godot-era-workspace`），不进本仓。

## 目录与职责

- `addons/era/`：纯 GDScript 框架源（唯一权威）。可在官方原版 Godot 4.8 运行，禁止依赖 `modules/era` 才能启动原生游戏。
- `templates/<name>/`：完整独立 Godot 工程，内置同步好的 `addons/era` 副本，clone 后可直接双击打开。
- `modules/era/`：可选 C++ 模块（`custom_modules` 外挂），只做 Legacy ERB 兼容桥与 WASM 沙箱宿主。
- `tools/`：GDScript / PowerShell 工具（本机 `python` 是商店占位符，禁止把工具链建在 Python 上）。
- `tests/`：精炼的高价值验证脚本（在精不在多），通过 `godot --headless` 直接跑。

## 架构铁律

1. **运行态不挂 `Resource`**：`.tres` / `Resource` 只放只读静态定义（如 `EraCharacterDef`、`EraKojoResource`）。可变运行态一律 `RefCounted` 纯数据（`EraGameState`、`EraCharacter`），实例化必须从只读原型深拷贝。
2. **Core 可脱离场景树运行**：`core/`、`kojo/`、`phase/`、`hook/`、`save/`、`mod/` 不依赖 `Node` 也能单测，禁止直接读写全局 Autoload 单例；组合根为可实例化的 `EraApp` 节点（`addons/era/era_app.gd`）。
3. **禁止序列化 GDScript 协程栈**：口上剧本由 `EraKojoResource` + 游标（`cursor` 行 ID）驱动，任意行可存档恢复；玩法阶段由 `EraPhase` 路由栈 + `flow_epoch` 代际令牌恢复，协程 `await` 后必须校验 `epoch`。
4. **所有存档数据必须可 `JSON` 序列化**：禁止把 `Node`/`Resource`/`Object` 塞进存档字典；RNG 保存 `seed` 与 `state`；孤儿 Mod 的 `mod_data` 分片保留不删。
5. **文案与界面解耦**：原生 UI 走 `.tscn` 页面契约（`configure(data)` 在 `_ready()` 前执行 + `finished(result)` 信号）或声明式数据块（`EraBlockRenderer`），不堆链式 builder 类。
6. **许可证边界**：本仓为 MIT，严禁复制或改编 GPL/AGPL/无许可证代码进来。

## 常用命令（Windows PowerShell 7，Bash 不可用）

- 禁止嵌套 shell（不写 `powershell -File`/`cmd /c`），当前 shell 直接执行 `& tools/sync_templates.ps1`（可选 `-Check` / `-PackZip`）；禁止 `Remove-Item`（用 `[System.IO.File]::Delete`）。
- 核心测试：`& <godot_console.exe> --headless --path . -s res://tests/run_tests.gd`（退出码 0 且 `failed` 为 0，同时检查 stderr 无 `SCRIPT ERROR`）。
- 模板验证：先 `& <godot_console.exe> --editor --headless --path <模板> --quit-after 240`（触发 `EditorPlugin` 与 `.erakojo` 导入），再 `& <godot_console.exe> --headless --path <模板> -s res://scripts/dev/smoke_test.gd`。
- 改根 `addons/era` 后必须运行 `sync_templates.ps1` 同步到两套模板的副本，并确认 `-Check` 通过。

## Godot 4.8 已实证的坑（勿重蹈）

- 编辑器导入插件基类是 `EditorImportPlugin`，由 `EditorPlugin.add_import_plugin()` 注册；`project.godot` 段名必须是 `[editor_plugins]`。`--import` 不加载 `EditorPlugin`，须用 `--editor --headless --quit-after 240` 跑完整导入扫描。
- `@tool`：`EditorImportPlugin` 及它直接 `new()` 的资源/编译器类（`EraKojoImporter`/`EraKojoResource`/`EraKojoCompiler`）必须标 `@tool`。口上脚本后缀 `.erakojo` 避开 GitGud 生态的 `.kojo`。
- BBCode 转义：`String` 没有 `escape_bbcode()`，字面量左方括号替换为 `[lb]`（统一走 `EraConsoleView.esc_bbcode`）。`EraApp` 是 `Node`，Theme 挂在 `root_ui` 上。
- 类型推断：对未定型 `ctx`（`EraPhase.ctx` 故意不写死类型）的方法返回值、Variant 下标用 `:=` 会报 `Cannot infer the type`，改用 `var x: int = ...` / `var ch: EraCharacter = ...`。
- Lambda 按值捕获局部变量：回调里给外部数组传结果必须原地改引用（`arr.clear(); arr.append_array(opts)`），写 `arr = opts` 只改闭包内副本。
- 64 位整数：`RNG.state`/`seed` 是 64 位整数，过 JSON 会变 double 截断精度，存字典前 `str()` 转字符串，读回 `to_int()`。
