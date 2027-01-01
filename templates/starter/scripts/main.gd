extends Node

## Starter 主入口：把 EraApp、Phase 与口上脚本装配在一起。

const HomePhase = preload("res://scripts/phases/home_phase.gd")

var app: EraApp


func _ready() -> void:
	app = EraApp.new()
	app.auto_build_default_ui = true
	add_child(app)

	app.ctx.phases.register_phase("home", HomePhase)
	app.ctx.services["play_kojo"] = func(res: EraKojoResource, entry: String = "") -> void:
		app.play_kojo(res, entry)
	app.ctx.services["save_game"] = func(slot: String) -> void:
		var err := app.save_game(slot, "Starter")
		if err != OK:
			app.print_line("存档失败，错误码 %d" % err)
	app.ctx.services["load_game"] = func(slot: String) -> void:
		if not app.load_game(slot):
			app.print_line("没有找到存档：%s" % slot)

	app.kojo_script_resolver = func(script_id: String) -> EraKojoResource:
		if script_id == "opening":
			return EraKojoCompiler.load_compiled("res://data/kojo/opening.erakojo", "opening")
		return null

	app.ctx.game.set_var("money", 300)
	app.ctx.game.set_var("bond", 10)
	app.print_line("godot-era Starter 已启动。官方原版 Godot 4.8 直接运行。")
	app.start_phase("home")

	var opening := EraKojoCompiler.load_compiled("res://data/kojo/opening.erakojo", "opening")
	if opening != null:
		app.play_kojo(opening, "start", func() -> void: app.start_phase("home"))
