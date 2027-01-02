# AGENTS.md — godot-era（公开生产仓）

本仓只落**生产代码与必要说明**。调研、任务看板、波次计划、内部决策记录一律放私仓 `Poboking/godot-era-workspace`（本地 `D:\DSH\godot-era-workspace`），不进本仓。

## 目录与职责

- `addons/era/`：纯 GDScript 框架源（唯一权威）。可在官方原版 Godot 4.8 运行，禁止依赖 `modules/era` 才能启动原生游戏。
- `templates/<name>/`：完整独立 Godot 工程，内置同步好的 `addons/era` 副本，clone 后可直接双击打开。
- `modules/era/`：可选 C++ 模块（`custom_modules` 外挂，不改 Godot 源码），通过 `bridge_abi.h` 链接 Rust 静态库并注册 `EraErbSession`（Legacy ERB 桥）与 `EraModSandbox`（L2 WASM Mod 沙箱，桥接 Rusera `rusera-mod-wasm` `ModRuntime`）。主产品在原版 Godot 上零依赖、干净回退。
- `bridge/era-bridge/`：Rust `staticlib`（C ABI），直链 Rusera `SessionBootSpec`（`rusera-vm-session`）与 `ModRuntime`（`rusera-mod-wasm`），暴露开档/tick/输入/快照字节接口与 WASM 沙箱 load/hook/snapshot/restore C ABI。本地需 `D:\DSH\rusera-work` 同级布局（或改 `Cargo.toml` path）。
- `registry/`：官方 Mod 索引。包源在 `registry/packages/<id>/<version>/`（`era.mod.json` + `package.json` 发布元数据 + 载荷），`registry/index.json` 只许用 `tools/registry_tool.gd -- --action=generate` 生成、`--action=verify` 校验（禁手改，内嵌逐文件 sha256）。客户端安装器为 `EraModRegistry`（原版 Godot 可测）。
- `tools/`：GDScript / PowerShell 工具（本机 `python` 是商店占位符，仓内自研工具禁止建在 Python 上；Godot C++ 引擎编译用官方 SCons，解释器在隔离 venv `D:\DSH\oss\godot-build-venv`）。`tools/vscode-erakojo/` 为 `.erakojo` 的 VS Code TextMate 语法包（MIT 自研）。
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
- 模板/解压包冷启动验证：用 `& tools/import_and_smoke.ps1 -ProjectPath <工程或解压目录> -Godot <godot_console.exe>`（内部走官方 `--headless --import` + `.import` 目标落盘核验，再跑冒烟）。冷启动 `--quit-after 180/240` 可能因初始终端扫描未完成而漏导 `.erakojo`，`--editor --quit-after 900` 在非 `cmdline_tool` 模式下可能长时间不退，禁止再用固定帧数当冷导入判据。
- 口上 CLI 校验：`& <godot_console.exe> --headless --path <工程> -s res://addons/era/tools/era_check.gd -- --dir res://data/kojo --json`（exit 0 通过 / 1 语法错误 / 2 路径无效）。编辑器侧口上 Dock 与 `EraKojoDryRun` 代码规范见 `addons/era/SKILL.md`。
- 改根 `addons/era` 后必须运行 `sync_templates.ps1` 同步到两套模板的副本，并确认 `-Check` 通过。
- 新增 `class_name` 后先跑一次 `--editor --headless --path . --quit-after 120` 刷新全局类缓存（`.godot/global_script_class_cache.cfg`），否则命令行 `-s` 脚本可能找不到新标识符。
- Legacy 桥构建：`& tools/build_legacy_bridge.ps1`（产出 `bridge/era-bridge/target/release/era_bridge.lib`；`-Test` 跑 Rust 测试），再 `& tools/build_legacy_godot.ps1`（`custom_modules` 编 Godot 4.8 `template_debug` + `disable_path_overrides=no`，日志在 `$env:TEMP/godot-era-m2-build/`，分离进程后台编译）。`bridge/` 下已放 `.gdignore`，Godot 编辑器不会导入其中的 Rust 源码/夹具/target。
- Legacy ERB 的磁盘约束：Rusera 用 `std::fs` 直接读 `.erbc`/`CSV` 真实磁盘文件，因此 ① 自定义调试二进制必须带 `disable_path_overrides=no` 才能 `--path <工程目录>` 直接加载未打包工程；② 将来导出含 Legacy 的游戏时，`.erbc`/`CSV` 必须放在安装包外的真实磁盘目录（或启动时先解到 `user://` 再传目录给 `open_project`），不能只封进 `.pck`。
- Legacy 端到端冒烟（自定义二进制）：`& <custom_console.exe> --headless --path <仓库根> -s res://tests/legacy_bridge_smoke.gd`（预期 `failures=0`，exit 0）。原版二进制跑同一脚本预期干净退出码 1（无 `EraErbSession` 回退）。
- CRT 对齐：`bridge/era-bridge/.cargo/config.toml` 已固定 `+crt-static`，与 Godot Windows `/MT`（`use_static_cpp=yes`）一致；去掉它会导致 `LNK4098(MSVCRT)` 与 `__imp_strspn`/`__imp__localtime64_s` 链接失败。

## Godot 4.8 已实证的坑（勿重蹈）

- `--import`（`godot --headless --path <工程> --import`）在 4.8 stable（源码 `main/main.cpp` 中 `arg == "--import"` 设置 `editor = true; cmdline_tool = true; wait_for_import = true; quit_after = 1`，`Main::iteration` 里 `doing_first_scan()` 期间不退出）会加载 `EditorPlugin` 的 `EditorImportPlugin` 并完成 `.erakojo` 导入，冷启动实测约 11 秒确定性退出 0。早期「`--import` 不加载 `EditorPlugin`」的旧结论在 4.8 stable 已不成立，CI/冒烟冷导入一律用 `--import` 而非 `--editor --quit-after N`。
- `@tool`：`EditorImportPlugin` 及它直接 `new()` 的资源/编译器类（`EraKojoImporter`/`EraKojoResource`/`EraKojoCompiler`）必须标 `@tool`。口上脚本后缀 `.erakojo` 避开 GitGud 生态的 `.kojo`。
- BBCode 转义：`String` 没有 `escape_bbcode()`，字面量左方括号替换为 `[lb]`（统一走 `EraConsoleView.esc_bbcode`）。`EraApp` 是 `Node`，Theme 挂在 `root_ui` 上。
- 类型推断：对未定型 `ctx`（`EraPhase.ctx` 故意不写死类型）的方法返回值、Variant 下标用 `:=` 会报 `Cannot infer the type`，改用 `var x: int = ...` / `var ch: EraCharacter = ...`。
- Lambda 按值捕获局部变量：回调里给外部数组传结果必须原地改引用（`arr.clear(); arr.append_array(opts)`），写 `arr = opts` 只改闭包内副本。
- 64 位整数：`RNG.state`/`seed` 是 64 位整数，过 JSON 会变 double 截断精度，存字典前 `str()` 转字符串，读回 `to_int()`。
- `CodeEdit` 行号属性是 `gutters_draw_line_numbers`（不是 Godot 3 的 `line_numbers_drawn`）；`CodeHighlighter` 继承 `Resource`，禁止对其调用 `.free()`；关键字色表直接赋 `keyword_colors: Dictionary` 属性，注释用 `add_color_region("#", "", color, true)`（第 4 参是 `line_only`）。
- Godot C++ `JSON::parse_string` 把所有数字解析为 `double`（`1` 变 `1.0`），若再 `JSON::stringify` 传给 Rust serde 的 `u32/u64` 会报 `invalid type: floating point`——`EraModSandbox` 内统一先过 `_intify_numbers` 再序列化。
- Rusera 仓库 `rusera-mod-wasm/tests/fixtures/hello_guest.wasm` 是宿主模块名改回 `"rusera"` 之前预编译的陈旧产物（内部 import `"eratw"`），不能直接拿来当 L2 夹具。本仓夹具是从 `rusera-mod-sdk/guests/hello-guest` 用 `cargo build --release --target wasm32-unknown-unknown --target-dir <临时目录>` 重编的（`--target-dir` 放 `$env:TEMP`，绝不往 `rusera-work` 写构建产物）。
- C++ `FileAccess::file_exists` 是非静态成员函数，静态判存在用 `FileAccess::exists(path)`；PowerShell 脚本循环变量禁止命名 `$pid`（与只读自动变量冲突）；GDScript `_init` 内抛脚本错误会中断脚本且不会 `quit()` 导致进程空转，测试脚本写链式取值前必须先判键存在。
- `ModRuntime.load_mod_with_restore` 遇到同 id 已装载返回 `AlreadyLoaded`：恢复快照到已运行沙箱走 `EraModSandbox.restore_from_dir`（先留旧快照卸载、失败用旧快照回滚）。
- L2 冒烟：`tests/l2_wasm_smoke.gd` 在自定义二进制跑预期 14 项 `failures=0` exit 0，在原版二进制跑预期 4 项回退 `failures=0` exit 0（与 Legacy 冒烟原版 exit 1 口径不同，注意区分）。
- Legacy 交互运行场景 `res://addons/era/legacy/era_legacy_player.tscn`：`EraErbSession` 除 mini 接口外提供 `get_frame`/`submit_button_int`/`submit_button_str`/`submit_any_key`/`call_function`（`open_project(project_dir, profile, erbc_dir, write_root)` 四参）。推进循环必须把 `state==1(Initialize)` 和 `state==2(Running)` 都视为活动态继续 tick，否则会在标题点击后停在初始化态；HTML 行必须用 `rusera_vm_host::host_logic::html_print::project_html_line` 投影出 `visible` 文本再铺按钮区间（标签内 `<shape>` 会让 label 与可见文本空格数不一致，用容空白匹配）。真实游戏冒烟：`tests/legacy_game_boot_smoke.gd`（参数 `--game-root`/`--legacy-erbc`/`--write-root`/`--click-label`/`--click2-label` 分号链），UI 点击冒烟：`tests/legacy_player_ui_smoke.gd`（另支持 `--click-chain`/`--shot-out`），均预期 `failures=0` exit 0。
- Legacy 富媒体舞台：`get_frame` 除 `lines`/`buttons` 外另含 `nodes`（行内 text/img/space 节点）、`islands`（`HTML_PRINT_ISLAND` 悬浮岛）、`theme`（字号/行高/前景背景色）、`gfx` 与 `gfx_sig`（CBG 图层摘要与十六进制哈希，仅 `gfx_sig` 变化时调 `get_gfx_bytes()` 拉取二进制像素包重建贴图，离屏草稿缓冲已按 CBG 引用过滤）；`submit_cbg_click(value, x, y, client_h)` 处理 CBG 图层按钮点击并回退普通数值提交。富媒体冒烟：`tests/legacy_rich_media_smoke.gd`（参数 `--game-root`/`--legacy-erbc`/`--write-root`/`--shot-prefix`/`--click-chain`，支持 `<anykey>` 令牌，预期 `RICH_SMOKE_DONE failures=0`）。
