extends Node

## Guild Quest 主入口：非 18+ 奇幻公会经营模板，官方原版 Godot 4.8 直接运行。
## 示范：EraCharacterDef .tres 静态原型 -> 运行期 JSON 队伍、委托 .tres + Mod L1 合并、EraScreenPage 页面契约、口上插值与分支。

const HomePhase = preload("res://scripts/phases/home_phase.gd")

var app: EraApp


func _ready() -> void:
	app = EraApp.new()
	app.auto_build_default_ui = true
	app.extra_mod_dirs = ["res://data/mods"]
	add_child(app)
	app.mod_mgr.enabled_ids = ["guild.sample_quests"]
	app.mod_mgr.load_enabled(app.ctx, ["guild.sample_quests"])

	app.ctx.phases.register_phase("home", HomePhase)
	app.ctx.services["mod_mgr"] = app.mod_mgr
	app.ctx.services["play_kojo"] = func(res: EraKojoResource, entry: String = "") -> void:
		app.play_kojo(res, entry)
	app.ctx.services["save_game"] = func(slot: String) -> void:
		if app.save_game(slot, "Guild Quest") != OK:
			app.print_line("存档写入失败")
	app.ctx.services["load_game"] = func(slot: String) -> void:
		if not app.load_game(slot):
			app.print_line("没有找到存档：" + slot)

	app.kojo_script_resolver = func(script_id: String) -> EraKojoResource:
		if script_id == "opening" or script_id == "tavern":
			return EraKojoCompiler.load_compiled("res://data/kojo/%s.erakojo" % script_id, script_id)
		return null

	# 从只读 EraCharacterDef .tres 构造初始队伍（不修改 Resource 本体）
	var party: Array = []
	for path in ["res://data/adventurers/lia.tres", "res://data/adventurers/kain.tres", "res://data/adventurers/mia.tres"]:
		var def := ResourceLoader.load(path) as EraCharacterDef
		if def != null:
			party.append({"id": str(def.id), "name": def.name, "power": int(def.extra.get("power", 10)), "fatigue": 0})
	app.ctx.game.set_var("gold", 500)
	app.ctx.game.set_var("renown", 10)
	app.ctx.game.set_var("quests_done", 0)
	app.ctx.game.set_var("party", party)
	app.ctx.game.set_var("ledger", [])
	app.print_line("星灯冒险者公会开张！纯 GDScript 编写，官方 Godot 4.8 直接运行。")
	app.start_phase("home")

	var opening := EraKojoCompiler.load_compiled("res://data/kojo/opening.erakojo", "opening")
	if opening != null:
		app.play_kojo(opening, "start", func() -> void: app.start_phase("home"))
