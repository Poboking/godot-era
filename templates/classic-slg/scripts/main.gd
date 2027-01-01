extends Node

## 《社团经营物语》—— 经典 Era 结构 SLG 模板主入口。
## 演示：纯 GDScript 规则 + .erakojo 口上游标引擎 + 阶段栈读档恢复 + Mod 钩子扩展 + CSV 生成强类型表。

const HomePhase = preload("res://scripts/phases/home_phase.gd")
const CharHubPhase = preload("res://scripts/phases/char_hub_phase.gd")
const TrainingPhase = preload("res://scripts/phases/training_phase.gd")
const GiftPhase = preload("res://scripts/phases/gift_phase.gd")
const AblupPhase = preload("res://scripts/phases/ablup_phase.gd")
const ShopPhase = preload("res://scripts/phases/shop_phase.gd")
const SaveLoadPhase = preload("res://scripts/phases/save_load_phase.gd")

var app: EraApp


func _ready() -> void:
	bootstrap_app(true)


## 可在模板内部或外部测试脚本中调用，用于干净启动整个游戏上下文
func bootstrap_app(with_intro: bool = true) -> void:
	app = EraApp.new()
	app.auto_build_default_ui = true
	app.allow_gdscript_mods = true
	app.extra_mod_dirs = ["res://mods"]
	app.save_dir = "user://saves"
	add_child(app)

	_register_phases(app.ctx)
	_wire_services(app)
	_init_new_game_data(app.ctx)

	app.mod_mgr.profile_dir = "user://club_mod_profiles"
	app.mod_mgr.load_profiles_state()
	app.mod_mgr.load_enabled(app.ctx)
	# 新档默认开启本地示例祭典 Mod，便于玩家直接看到 Mod 扩展能力；可随时在主页一键关闭
	if app.mod_mgr.enabled_ids.is_empty():
		app.mod_mgr.set_enabled("summer_festival_pack", true)
		app.mod_mgr.load_enabled(app.ctx)

	app.print_line("《社团经营物语》启动完成。按数字键 1-9 或点击按钮操作。")
	app.start_phase("home")
	if with_intro:
		play_intro(app)


func _register_phases(ctx: EraContext) -> void:
	ctx.phases.register_phase("home", HomePhase)
	ctx.phases.register_phase("char_hub", CharHubPhase)
	ctx.phases.register_phase("training", TrainingPhase)
	ctx.phases.register_phase("gift", GiftPhase)
	ctx.phases.register_phase("ablup", AblupPhase)
	ctx.phases.register_phase("shop", ShopPhase)
	ctx.phases.register_phase("save_load", SaveLoadPhase)


func _wire_services(p_app: EraApp) -> void:
	p_app.ctx.services["mod_mgr"] = p_app.mod_mgr
	p_app.ctx.services["play_kojo"] = func(res: EraKojoResource, ch: EraCharacter = null) -> void:
		p_app.ctx.kojo.target_char = ch
		p_app.play_kojo(res, "", func() -> void:
			p_app.ctx.kojo.target_char = null
			p_app._refresh_current_view()
		)
	p_app.ctx.services["save_game"] = func(slot: String) -> bool:
		return p_app.save_game(slot, "社团经营物语") == OK
	p_app.ctx.services["load_game"] = func(slot: String) -> bool:
		var ok := p_app.load_game(slot)
		if ok:
			p_app.print_line("已读取 %s 号存档。" % slot)
		return ok
	p_app.kojo_script_resolver = func(script_id: String) -> EraKojoResource:
		match script_id:
			"intro": return EraKojoCompiler.load_compiled("res://data/kojo/intro.erakojo", "intro")
			"mio_talk": return EraKojoCompiler.load_compiled("res://data/kojo/mio_talk.erakojo", "mio_talk")
			"sora_talk": return EraKojoCompiler.load_compiled("res://data/kojo/sora_talk.erakojo", "sora_talk")
			"mio_event_30": return EraKojoCompiler.load_compiled("res://data/kojo/mio_event_30.erakojo", "mio_event_30")
		return null
	p_app.ctx.kojo.functions["gain_affection"] = func(ch_v: Variant, amount: float) -> void:
		if ch_v is EraCharacter:
			(ch_v as EraCharacter).add_field("param", "affection", amount, 0)
	p_app.ctx.kojo.functions["grant_juel"] = func(ch_v: Variant, amount: float) -> void:
		if ch_v is EraCharacter:
			(ch_v as EraCharacter).add_field("base", "juel", amount, 0)
	p_app.ctx.kojo.functions["recover_energy"] = func(ch_v: Variant, amount: float) -> void:
		if ch_v is EraCharacter:
			var c: EraCharacter = ch_v
			c.add_field("param", "energy", amount, 0, c.num("param", "max_energy"))
	p_app.ctx.kojo.functions["unlock_intro_done"] = func() -> void:
		p_app.ctx.game.set_var("intro_done", true)
	p_app.ctx.kojo.functions["log_note"] = func(text_s: String) -> void:
		p_app.print_line(str(text_s))


func _init_new_game_data(ctx: EraContext) -> void:
	ctx.game.meta["player_name"] = "部长"
	ctx.game.set_var("money", 600)
	ctx.game.set_var("intro_done", false)
	ctx.game.set_var("bag", {"tea": 1})
	ctx.game.rng.set_seed(20270101)
	for row in ClubDb.list_characters():
		var def := ClubDb.make_char_def(row)
		ctx.game.create_character_from_def(def, String(def.id))


func play_intro(p_app: EraApp) -> void:
	var intro := EraKojoCompiler.load_compiled("res://data/kojo/intro.erakojo", "intro")
	if intro != null:
		p_app.play_kojo(intro, "start", func() -> void:
			p_app.ctx.kojo.target_char = null
			p_app.start_phase("home")
		)
