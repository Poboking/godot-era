class_name EraContext
extends RefCounted

## 游戏上下文：组合根向所有 Phase、Mod、口上脚本传递的唯一上下文对象。

var game: EraGameState
var phases: EraPhaseRouter
var hooks: EraHookBus
var kojo: EraKojoPlayer
## Legacy/原生 VM 提供器（可选，接口见 legacy/era_runtime_provider.gd）
var runtime_provider = null
## 宿主 UI（EraApp 或自定义控制节点；纯核心测试中为 null）
var ui = null
## 领域服务表：作者按名字挂接自定义服务（如 audio、localization、time）
var services: Dictionary = {}


func _init(p_game: EraGameState = null) -> void:
	game = p_game if p_game != null else EraGameState.new()
	phases = EraPhaseRouter.new()
	phases.ctx = self
	hooks = EraHookBus.new()
	kojo = EraKojoPlayer.new(self)
