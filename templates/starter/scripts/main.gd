extends Control

## Starter 主入口：场景内已摆好 EraApp 与完整 UI 节点树，_ready 中把逻辑与场景节点绑定起来。

const HomePhase = preload("res://scripts/phases/home_phase.gd")

var app: EraApp

@onready var _stats_label: Label = $UI/RootVBox/BodySplit/SidePanel/SideMargin/SideVBox/StatsLabel


func _ready() -> void:
	app = $EraApp as EraApp
	app.bind_root_ui($UI)
	app.view_rendered.connect(_refresh_side_panel)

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
	_refresh_side_panel()
	app.start_phase("home")

	var opening := EraKojoCompiler.load_compiled("res://data/kojo/opening.erakojo", "opening")
	if opening != null:
		app.play_kojo(opening, "start", func() -> void: app.start_phase("home"))


func _refresh_side_panel() -> void:
	if _stats_label != null and app != null:
		_stats_label.text = "金币：%d\n好感度：%d\n天数：第 %d 天（Turn %d）" % [
			int(app.ctx.game.num_var("money")),
			int(app.ctx.game.num_var("bond")),
			app.ctx.game.get_day(),
			app.ctx.game.get_turn(),
		]
