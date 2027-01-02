extends Control

## 旧 Era 游戏运行场景。可通过编辑器导出属性或用户命令行参数指定目录：
## godot --path <proj> res://addons/era/legacy/era_legacy_player.tscn -- --legacy-root=<游戏根> --legacy-erbc=<erbc目录>

@export var game_root: String = ""
@export var erbc_dir: String = ""
@export var write_root: String = ""
@export var auto_open: bool = true

var provider: EraRuseraProvider = null
var console_view: EraLegacyConsoleView = null


func _ready() -> void:
	console_view = find_child("LegacyConsoleView", true, false) as EraLegacyConsoleView
	if console_view == null:
		console_view = EraLegacyConsoleView.new()
		console_view.name = "LegacyConsoleView"
		console_view.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
		add_child(console_view)
	_read_cli_args()
	if auto_open and not game_root.is_empty():
		open_game(game_root, erbc_dir)


func open_game(p_game_root: String, p_erbc_dir: String = "") -> Error:
	game_root = p_game_root
	erbc_dir = p_erbc_dir
	provider = EraRuseraProvider.new()
	var err := provider.open_project(p_game_root, "", p_erbc_dir, write_root)
	console_view.bind_provider(provider)
	if err == OK:
		for _i in range(120):
			var st := provider.tick(0.016)
			if st != 1 and st != 2:
				break
		console_view.refresh_now(true)
	return err


func _read_cli_args() -> void:
	for arg in OS.get_cmdline_user_args():
		if arg.begins_with("--legacy-root="):
			game_root = arg.substr("--legacy-root=".length())
		elif arg.begins_with("--legacy-erbc="):
			erbc_dir = arg.substr("--legacy-erbc=".length())
		elif arg.begins_with("--legacy-write-root="):
			write_root = arg.substr("--legacy-write-root=".length())
