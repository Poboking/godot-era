def can_build(env, platform):
    # Legacy ERB 桥仅面向桌面自定义构建；纯 GDScript 主产品不依赖本模块
    return platform in ["windows", "linux", "macos"]


def configure(env):
    pass
