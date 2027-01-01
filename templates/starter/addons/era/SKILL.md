# SKILL: godot-era 游戏创作规范（供游戏项目内的编码 Agent 使用）

适用对象：在已启用 `addons/era` 插件的 Godot 4.8 工程里编写口上剧本、阶段菜单、Mod 或调试验证的编码 Agent。
本文件随插件一起分发（每个模板工程的 `addons/era/SKILL.md` 就是最新版）。

## 0. 最短工作回路

1. 改 `.erakojo` 或玩法脚本前，先读本工程已有一个同类型文件，模仿既有字段与命名，不自造 DSL 指令。
2. 每写完一批 `.erakojo`，立刻跑口上静态检查（退出码 0 才算过）：
   `godot --headless --path <工程根> -s res://addons/era/tools/era_check.gd -- --dir res://data/kojo --json`
   - 单文件校验：`-- --file res://data/kojo/opening.erakojo`
   - 返回 JSON 的 `results[].errors` 带「第 N 行 + 原因」，按行号改原文后重跑。
3. 改了 `addons/era` 根仓（框架开发态）才需要跑 `tools/sync_templates.ps1`；在模板工程内做游戏内容时**绝不改 `addons/era`**，游戏自己的逻辑放 `scripts/`、`data/`、`kojo/`。

## 1. `.erakojo` 口上剧本语法（唯一真源）

- 编码 UTF-8；`#` 开头为整行注释；空行忽略。标签用 `@label <名字>`，只允许 `@label` 目标在编译期闭世界解析（`era_check` 会拒绝不存在的标签）。
- 台词：`角色名(表情)：文本`（表情括号可省，冒号中英文皆可）；不写角色名或 `（旁白）：` 就是旁白。文本里 `{{ money }}` / `{{ local.x }}` 插值变量。
- 指令（`@` 开头）：
  - `@choice "选项文字" -> 目标标签` 或 `@choice "选项文字" -> 目标标签 if money >= 100`（连续多个 `@choice` 会自动合并成同一个菜单）
  - `@if 条件 -> 真分支标签 | 假分支标签`、`@jump 标签`、`@end`
  - `@set 变量 = 表达式`（裸键名如 `money` 写入全局 `game.vars`；`local.x` 写入口上局部变量随游标存档；`target.好感` 写入当前互动角色字段）
  - `@add 变量, 数值增量`（如 `@add money, -10`）
  - `@call 函数名, 参数1, "参数2"`：宿主函数必须用 `EraKojoPlayer.register_function("函数名", callable)` 显式注册，未注册会在运行期报错（`EraKojoDryRun` 试跑沙箱只记录提示并继续）
  - `@bg 背景` `@bgm 曲名` `@se 音效` `@stage 站位/演出描述`：记入 `presentation` 状态，随存档恢复。
- 加载方式：编辑器里经 `EraKojoImporter` 编译成 `EraKojoResource`（`.tres`）；代码里用 `EraKojoCompiler.load_compiled(path)`（有导入资源直接读 `.tres`，否则现场 `compile_string`）。

## 2. 存档与执行模型铁律（写游戏脚本时也必须守）

1. **不要 `await` 协程跨存档点**：`EraKojoPlayer` 只停在 `say`/`choice` 行；存档只保存 `cursor + locals + presentation + target_key`，读档重现当前行不重放副作用。自定义菜单逻辑继承 `EraPhase`，可恢复局部状态放 `args` / `get_phase_state()`，跨 `await` 后必须检查 `flow_epoch` 是否仍然匹配（不匹配直接 `return`）。
2. **运行态数据放 `EraGameState`（RefCounted），不挂 Resource**：`.tres`（`EraCharacterDef`、`EraKojoResource`）只放只读定义；角色运行实例从定义深拷贝成 `EraCharacter`。存档字典只放 JSON 可序列化类型，64 位整数（RNG seed/state）用 `str()` 转字符串存。
3. **组合根 `EraApp`**：挂在主场景根节点，非 Autoload 全局单例。子节点/菜单从 `ctx`（`EraContext`）拿 `game`、`phases`、`hooks`、`kojo`、`ui`、`services`。
4. **UI 契约**：页面继承 `EraScreenPage`，`configure(data, ctx)` 在 `_ready()` 前调用，完成后发 `finished(result)`，不直接 `get_tree().change_scene_to_file`；简单菜单返回声明式数据块交给 `EraBlockRenderer` 渲染（带 `accelerator` 支持数字快捷键）。
5. **Mod 写扩展不写覆盖链**：优先 L1 JSON 表覆盖/合并；需要逻辑时用 L3 `mod_init(api)` 注册钩子，所有注册绑定 `source = mod_id`（禁用 Mod 时按 source 精确注销）。存档里已卸载 Mod 的 `mod_data` 分片必须保留。

## 3. 调试工具

- **编辑器「口上」Dock**：启用插件后右侧自动出现。支持选择 `.erakojo` 文件、带高亮编辑、保存、选择 `@label` 与「初始变量 JSON」（如 `{"money": 200}`）试跑，不用从头推剧情就能验证某段分支。
- **Legacy ERB（可选）**：`addons/era/legacy` 下的 `EraRuseraProvider` 在官方原版 Godot 上 `is_available()` 为 `false`，所有 Legacy 功能代码必须先判断 `is_available()`，不要假设自定义模块一定存在。
