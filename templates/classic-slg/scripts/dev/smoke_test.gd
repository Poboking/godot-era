extends SceneTree

## 经典 SLG 模板独立工程冒烟：
## 真实主场景 + 开场口上选择 + Mod 启用扩展活动 + 训练数值与特别口上事件 +
## 商店第 2 页保存 -> 回标题 -> 读档回到商店第 2 页 + 口上中途存档恢复。
## 运行：godot --headless --path templates/classic-slg -s res://scripts/dev/smoke_test.gd

var failures: Array = []


func _initialize() -> void:
	call_deferred("_run")


func _assert(cond: bool, msg: String) -> void:
	if not cond:
		failures.append(msg)
		print("  ASSERT FAIL: ", msg)


func _drain_kojo(app: EraApp, max_steps: int = 80) -> void:
	for i in max_steps:
		if not app._kojo_running_ui:
			return
		if app.ctx.kojo.is_waiting_choice():
			app.ctx.kojo.choose(0)
		else:
			app.ctx.kojo.advance()


func _run() -> void:
	app_save_dir_cleanup()
	var packed: PackedScene = load("res://scenes/main.tscn")
	var main_node := packed.instantiate()
	root.add_child(main_node)
	await process_frame

	var app: EraApp = main_node.get("app")
	_assert(app != null, "EraApp 已装配")
	_assert(app.root_ui == main_node.get_node("UI") and app.block_renderer != null, "EraApp 绑定 main.tscn 场景 UI")
	_assert((main_node.get("_roster_cards") as Dictionary).size() == 2, "左侧名册由角色卡组件实例填充 2 张")
	# 开场口上：资金 600，选 humble（选项 0）加 100 -> 700
	for i in 5:
		if app.ctx.kojo.is_waiting_choice():
			break
		if app._kojo_running_ui:
			app.ctx.kojo.advance()
	_assert(app.ctx.kojo.is_waiting_choice(), "开场口上进入选项")
	_drain_kojo(app)
	_assert(bool(app.ctx.game.vars.get("intro_done", false)), "开场口上 @call unlock_intro_done 执行")
	_assert(int(app.ctx.game.num_var("money")) == 700, "选项 0 加钱后资金为 700，实际=%s" % str(app.ctx.game.vars.get("money")))
	_assert(app.ctx.phases.current().phase_id == "home", "开场后位于 home 阶段")

	# 检查祭典 Mod 是否默认启用并扩展了活动列表
	app.ctx.phases.push("char_hub", {"char_id": "mio"})
	app.ctx.phases.push("training", {"char_id": "mio"})
	var list_vm: Dictionary = app.ctx.phases.current().build_view_model()
	var has_festival_action := false
	for b in list_vm["blocks"]:
		if str(b.get("id", "")).contains("festival_booth"):
			has_festival_action = true
	_assert(has_festival_action, "默认开启的夏日祭 Mod 向活动列表注入了 festival_booth 活动")

	# 执行一次活动看数值变化（并保存之后特别事件触发）
	app.ctx.phases.current().on_action("act:festival_booth")
	var mio := app.ctx.game.get_char("mio")
	_assert(mio.num("param", "energy") == 84, "活动消耗 16 体力，澪剩余体力应为 84，实际=%s" % str(mio.num("param", "energy")))

	# 能力升级测试
	app.ctx.phases.push("ablup", {"char_id": "mio"})
	var abl_before := int(mio.num("abl", "学习"))
	app.ctx.phases.current().on_action("up:学习")
	_assert(int(mio.num("abl", "学习")) == abl_before + 1, "ABLUP 学习升级成功")

	# 商店第 2 页保存 -> 回主页 -> 读档必须回到商店第 2 页
	app.ctx.phases.push("shop", {"page": 0})
	app.ctx.phases.current().on_action("next")
	_assert(int(app.ctx.phases.current().args.get("page", 0)) == 1, "商店翻到第 2 页（index 1）")
	_assert(app.save_game("deep_ui_slot", "第2页测试") == OK, "深层子界面直接写档成功")

	app.ctx.phases.start("home", {})
	app.ctx.game.set_var("money", 1)
	_assert(app.load_game("deep_ui_slot"), "深层子界面存档读取成功")
	var cur := app.ctx.phases.current()
	_assert(cur.phase_id == "shop" and int(cur.args.get("page", 0)) == 1, "读档直接回到商店栈且仍在第 2 页，cur=%s page=%s" % [cur.phase_id if cur else "null", str(cur.args.get("page")) if cur else "?"])
	_assert(int(app.ctx.game.num_var("money")) > 1, "经费数值随存档恢复")
	_assert(mio.num("param", "affection") > 0, "读档后角色对象从存档重建（旧对象引用不再代表 state 中实例）")
	# 取新 state 中的角色实例验证体力一致
	_assert(int(app.ctx.game.get_char("mio").num("param", "energy")) == 84, "读档后澪的体力值精确恢复")

	# 口上中途（choice 行）存档恢复
	app.ctx.phases.push("char_hub", {"char_id": "sora"})
	var kres := EraKojoCompiler.load_compiled("res://data/kojo/sora_talk.erakojo")
	var ch := app.ctx.game.get_char("sora")
	app.ctx.kojo.target_char = ch
	app.play_kojo(kres, "start")
	while not app.ctx.kojo.is_waiting_choice() and app._kojo_running_ui:
		app.ctx.kojo.advance()
	_assert(app.ctx.kojo.is_waiting_choice(), "空的闲聊口上进入选项")
	var cursor_saved := app.ctx.kojo.cursor
	_assert(app.save_game("kojo_mid_slot") == OK, "口上中途存档成功")
	app.stop_kojo()
	_assert(app.load_game("kojo_mid_slot"), "口上中途读档成功")
	_assert(app._kojo_running_ui and app.ctx.kojo.cursor == cursor_saved and app.ctx.kojo.target_char != null, "读档后精确回到同一条口上选项行且互动角色绑定恢复")
	_drain_kojo(app)

	# 清理测试写入的 user:// 存档槽，避免污染本地游玩槽位
	var sm := EraSaveManager.new()
	sm.save_dir = "user://saves"
	for slot in ["deep_ui_slot", "kojo_mid_slot"]:
		sm.delete_slot(slot)
	sm.save_dir = "user://saves"

	# 顶栏「存档管理」按钮打开 save_load_page.tscn，3 个槽位行组件就绪后关闭
	main_node.call("open_save_load_page")
	await process_frame
	var save_page: EraScreenPage = null
	for c in app.get_children():
		if c is EraScreenPage and c.name == "SaveLoadPage":
			save_page = c
	_assert(save_page != null, "存档管理 .tscn 弹页已挂载")
	if save_page != null:
		var r1 := save_page.get_node("Center/Panel/Margin/VBox/Slot1")
		_assert(r1 != null and str(r1.get("slot")) == "1", "存档页内嵌槽位组件实例属性正确")
		save_page.close({})
		await process_frame

	main_node.queue_free()
	await process_frame
	print("[Classic SLG smoke] failures=%d" % failures.size())
	quit(0 if failures.is_empty() else 1)


func app_save_dir_cleanup() -> void:
	var sm := EraSaveManager.new()
	sm.save_dir = "user://saves"
	for slot in ["deep_ui_slot", "kojo_mid_slot"]:
		sm.delete_slot(slot)
