extends SceneTree

## Starter 独立工程冒烟：加载真实主场景 -> 播放开场口上 -> 进入主页 -> 推进时段 -> 存档/读档。
## 运行：godot --headless --path templates/starter -s res://scripts/dev/smoke_test.gd

var failures: Array = []


func _initialize() -> void:
	call_deferred("_run")


func _assert(cond: bool, msg: String) -> void:
	if not cond:
		failures.append(msg)
		print("  ASSERT FAIL: ", msg)


func _drain_kojo(app: EraApp, max_steps: int = 50) -> void:
	for i in max_steps:
		if not app._kojo_running_ui:
			return
		if app.ctx.kojo.is_waiting_choice():
			app.ctx.kojo.choose(0)
		else:
			app.ctx.kojo.advance()


func _run() -> void:
	var packed: PackedScene = load("res://scenes/main.tscn")
	var node := packed.instantiate()
	root.add_child(node)
	await process_frame

	var app: EraApp = node.get("app")
	_assert(app != null, "EraApp 创建成功")
	_assert(app.root_ui == node.get_node("UI") and app.status_label != null and app.block_renderer != null and app.console_view != null, "EraApp 绑定 main.tscn 内既有场景 UI 节点")
	var side_stats: Label = node.get_node("UI/RootVBox/BodySplit/SidePanel/SideMargin/SideVBox/StatsLabel")
	_assert(side_stats != null and side_stats.text.contains("金币：300"), "main.tscn 侧边状态节点由真实数据驱动")
	var imported_kojo := ResourceLoader.load("res://data/kojo/opening.erakojo")
	_assert(imported_kojo is EraKojoResource and (imported_kojo as EraKojoResource).labels.has("start"), ".erakojo 经插件导入器编译为 EraKojoResource 后可由 ResourceLoader 直接加载")

	# 走到开场第一个 choice
	for i in 5:
		if app.ctx.kojo.is_waiting_choice():
			break
		if app._kojo_running_ui:
			app.ctx.kojo.advance()
	_assert(app.ctx.kojo.is_waiting_choice(), "开场口上停在选项块")

	# 在口上选项行存档 -> 继续选另一项 -> 读档回该选项
	app.save_game("smoke_kojo")
	var bond_after_load_test := int(app.ctx.game.get_var("bond"))
	_drain_kojo(app)
	_assert(int(app.ctx.game.get_var("bond")) != bond_after_load_test, "开场选 praise 后 bond 增加")
	_assert(app.ctx.phases.current() != null and app.ctx.phases.current().phase_id == "home", "口上结束回调进入 home 阶段")

	_assert(app.load_game("smoke_kojo"), "口上选项存档读取成功")
	_assert(app._kojo_running_ui and app.ctx.kojo.is_waiting_choice(), "读档恢复回到口上 choice 行且界面处于口上交互态")

	_drain_kojo(app)
	_assert(app.ctx.phases.current().phase_id == "home", "读档后完成口上回到主页阶段")

	var turn_before := app.ctx.game.get_turn()
	app._on_block_action("next_turn")
	_assert(app.ctx.game.get_turn() != turn_before, "主页按钮 next_turn 触发时段推进")

	var sm := EraSaveManager.new()
	sm.save_dir = "user://saves"
	sm.delete_slot("smoke_kojo")
	node.queue_free()
	await process_frame
	print("[Starter smoke] failures=%d" % failures.size())
	quit(0 if failures.is_empty() else 1)
