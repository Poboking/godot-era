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

## 许可证

MIT，见 [LICENSE](LICENSE)。
