# 兼容度与差异说明

godot-era 的产品主线是 **GDScript 原生创作 + 官方原版 Godot 4.8 直接运行导出**。ERB / `.kojo` 相关能力分两条不同路径，请勿混为一谈：

1. **`.erakojo`（推荐）**：框架自研的轻量口上 DSL（后缀刻意区别于 EraElectron 的 `.kojo`），编译为 `EraKojoResource`，纯 GDScript 播放、任意行游标存档。
2. **Legacy ERB（过渡/旧作迁移）**：通过可选自定义模块 `EraErbSession` 桥接 Rusera VM 运行 `.erbc` 编译产物，官方原版 Godot 上干净回退。

## 1. 运行环境矩阵

| 能力 | 官方原版 Godot 4.8 | 含 `modules/era` 的自定义 Godot 4.8 |
|---|---|---|
| `EraApp` / 阶段栈 / 声明式块 / `EraScreenPage` / 存档 / 主题 | 完整支持 | 完整支持 |
| `.erakojo` 口上（含编辑器「口上」Dock 脱机试跑） | 完整支持 | 完整支持 |
| Mod L1（JSON 数据合并） | 支持 | 支持 |
| Mod L3（GDScript `mod_init(api)`，需显式开启 `allow_gdscript_mods`） | 支持（显式授权后） | 支持（显式授权后） |
| Mod L2（WASM `EraModSandbox`） | 自动跳过沙箱并记入 `load_notes` | 支持（fuel/内存/能力白名单/事务沙箱） |
| Legacy ERB（`EraRuseraProvider` / `EraErbSession`） | 不可用（`is_available() == false` 干净回退） | 支持（需真实磁盘目录提供 `.erbc`/`CSV`） |

## 2. `.erakojo` 支持指令（`era_kojo_compiler.gd` 真源）

- 结构：`@label`、`@meta`、`@end`、`@jump`、`@if 条件 -> 真标签 | 假标签`（别名 `@branch`）。
- 选项：`@choice "文本" -> 目标标签` 或 `@choice "文本" -> 目标标签 if 条件`（连续多行合并为一个选项菜单）。
- 变量与流程：`@set`（别名 `@let`）赋值、`@add 目标, 增量`、`@call 函数名, 参数...`（仅调用宿主经 `EraKojoPlayer.register_function` 显式注册的函数，闭世界安全）。
- 演出状态（记入 `presentation` 随存档恢复）：`@bg`、`@bgm`、`@se`、`@stage`。
- 插值：台词支持 `{{ var }}` / `{{ local.x }}`；标签跳转在编译期闭世界检查（`era_check` 拒绝不存在标签）。

**不直接支持**：原生 ERB 的 `PRINTFORM`/`CALL`/`JUMP`/`UPCHECK`/`STR` 等宏与指令、任意文件系统/反射调用、非 `EraHookBus` 注册的隐式全局函数。原生 ERB 逻辑需要迁移时用原生 GDScript 重写，或走 Legacy 桥过渡运行。

## 3. Legacy ERB 桥的边界

- 编译产物：Legacy 桥读取 Rusera `.erbc`（编译好的 ERB 字节码容器）与对应 CSV，而不是在运行时直接解释 `.erb` 源码。旧作迁移流程为：先在 PC 侧用 Rusera/Kotlin `erbcc` 工具链把 ERB 编成 `.erbc`，再随游戏外置磁盘目录分发。
- 路径约束：Rusera 通过系统文件 API 读取 `.erbc`/`CSV`，路径必须指向真实磁盘目录（`res://` 开发期可用，正式导出包应放在安装目录外置文件夹或首次启动解压到 `user://`），不能只封装在 `.pck` 内。
- 快照语义：Rusera 内存快照保存 VM 变量面与执行位置（PC）；恢复到同一 live 会话后回到存档点等待态并可继续提交输入推进。宿主控制台滚动历史（`LineBufferConsole`）是追加式日志，不随快照回滚。跨全新实例的完整调用栈恢复不作为承诺面，复杂旧作迁移推荐重写为原生 `EraPhase` + `.erakojo`。
- 可点击 Legacy 控制台：内置场景 `res://addons/era/legacy/era_legacy_player.tscn`（纯 `RichTextLabel` BBCode 渲染颜色/粗体/斜体/对齐与 `[url=btn:N]` 内联按钮，附文本/数值输入、任意键继续、快照槽位存读与重开）。在含 `modules/era` 的自定义 Godot 下运行：
  ```powershell
  & $customGodot --path <仓库根> res://addons/era/legacy/era_legacy_player.tscn -- --legacy-root=<游戏根目录> --legacy-erbc=<erbc.v1目录> --legacy-write-root=<隔离可写目录>
  ```
  - `game_root` 只读（CSV/插件/SQL 种子库），存档与 SQL 库写入 `write_root`（缺省落 `user://legacy_erb/...`）；隔离写根下桥接自动把 `plugins/` 缺失普通文件复制到写根（不建目录联接，避免写穿原游戏目录）。
  - 已在本机用真实大型语料（EAGLOV3 与 4.981 蛇版 4.981-20261230）验证：strict `.erbc` 三件套开档约 2–3 秒，标题菜单 → START → 开局设定 → 完整角色创建页可连续点击推进，内存快照约 25–70 MB 可在 0.1–0.5 秒级存取并继续游玩。
  - 当前边界：`<img>` 以 `[图片: 名称]` 占位（图像帧尚未接渲染）；依赖 Windows 原生 DLL（`CALLSHARP` / C# 插件）的扩展不支持；含第三方原生插件或特殊内联 `@"..."` 语句形态的补丁需在 `erbcc` 编译侧按上游支持口径处理（蛇版默认需禁用 `DLC/AI对话补丁/`）。

## 4. 与常见生态项目的定位差异

| 生态方向 | 与本项目关系 |
|---|---|
| Godot ERB 移植尝试（多为早期实验、GPL 或无许可） | 许可证不兼容或覆盖不全；本项目框架 MIT、口上 DSL 与 GDScript 游戏循环完全自研，不复制其代码。 |
| EraElectron（`.kojo` → JS，GPL-2.0） | 后缀与思路不同；`.erakojo` 编译为 Godot 资源而非 JS，运行时不嵌 Web 引擎。 |
| Emuera / erars / Rusera（ERB VM 解释器） | 原生 ERB 兼容由底层解释器承担（Legacy 桥直链 Rusera 生产会话）；godot-era 主产品不绑定 ERB VM。 |

详细生态调研（60 仓许可与活跃度核查）由项目私仓工作区维护；本文件只描述公开仓代码已验证的能力边界。
