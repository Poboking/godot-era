extends SceneTree

## Guild Quest 冒烟：开场口上 -> L1 Mod 委托合并 -> 委托结算 -> EraScreenPage 账簿打开/关闭 -> 存档读档往返。
## 运行（推荐）：tools/import_and_smoke.ps1 -ProjectPath <本模板目录> -Godot <官方 godot_console.exe>

var failures: Array = []


func _initialize() -> void:
	call_deferred("_run")


func _assert(cond: bool, msg: String) -> void:
	if not cond:
		failures.append(msg)
		print("  ASSERT FAIL: ", msg)


func _drain_kojo(app: EraApp, max_steps: int = 40) -> void:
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
	await process_frame

	var app: EraApp = node.get("app")
	_assert(app != null and app.root_ui != null, "EraApp 与场景 UI 就绪")
	_assert(app.root_ui == node.get_node("UI") and app.console_view != null, "EraApp 绑定 main.tscn 内既有 UI 节点")
	var party_lbl: Label = node.get_node("UI/RootVBox/BodySplit/PartyPanel/PartyMargin/PartyVBox/PartyLabel")
	_assert(party_lbl != null and party_lbl.text.contains("有效战力"), "main.tscn 队伍面板节点由真实数据驱动")

	var opening := ResourceLoader.load("res://data/kojo/opening.erakojo")
	_assert(opening is EraKojoResource and (opening as EraKojoResource).labels.has("start"), "开场 .erakojo 已导入为 EraKojoResource")

	_drain_kojo(app)
	_assert(not app._kojo_running_ui, "开场口上已结束")
	_assert(app.ctx.phases.current() != null and app.ctx.phases.current().phase_id == "home", "进入 home 公会大厅阶段")
	_assert(int(app.ctx.game.get_var("renown", 0)) >= 12, "开场 bold 分支增加声望（renown=%d）" % int(app.ctx.game.get_var("renown", 0)))

	var extra_l1: Dictionary = app.mod_mgr.get_l1_table("extra_quests", {})
	_assert(extra_l1.has("ancient_tree"), "内置 L1 示例 Mod 的 extra_quests 表已合并")

	var home = app.ctx.phases.current()
	var pool: Array = home.call("quest_pool")
	var ids: Array = []
	for q in pool:
		ids.append(str(q["id"]))
	_assert(ids.has("herb_escort") and ids.has("ancient_tree") and pool.size() == 4, "委托池合并 .tres 与 Mod 委托共 4 项：%s" % ", ".join(ids))

	var gold_before := int(app.ctx.game.get_var("gold", 0))
	app._on_block_action("quest:herb_escort")
	_assert(int(app.ctx.game.get_var("gold", 0)) > gold_before and int(app.ctx.game.get_var("quests_done", 0)) == 1, "接取委托后成功结算金币与完成计数")

	var page_opened: Array = []
	# 触发动作并在 app 子节点里找 EraScreenPage 实例
	app._on_block_action("ledger")
	await process_frame
	var found_page: EraScreenPage = null
	for c in app.get_children():
		if c is EraScreenPage:
			found_page = c
	_assert(found_page != null, "EraScreenPage 账簿页已挂载到场景树")
	if found_page != null:
		found_page.finished.connect(func(_r: Variant) -> void: page_opened.append(true), CONNECT_ONE_SHOT)
		found_page.close({"closed": true})
		_assert(page_opened.size() == 1, "账簿页 close 发出 finished 信号")

	_assert(app.save_game("gq_smoke", "smoke") == OK, "公会存档写入成功")
	app.ctx.game.set_var("gold", 1)
	_assert(app.load_game("gq_smoke") and int(app.ctx.game.get_var("gold", 0)) > 100 and int(app.ctx.game.get_var("quests_done", 0)) == 1, "读档恢复金币与委托计数")
	app.save_mgr.delete_slot("gq_smoke")

	node.queue_free()
	await process_frame
	print("[Guild Quest smoke] failures=%d" % failures.size())
	quit(0 if failures.is_empty() else 1)
