@tool
class_name EraKojoDryRun
extends RefCounted

## 口上脱机试跑会话：不依赖编辑器与场景树，可在单测、CLI 与编辑器试跑面板间共用。
## 提供隔离的 EraGameState 沙箱变量桶（initial_vars 作为初始全局变量，@set 只改沙箱不碰真实存档）。

signal changed

class DryRunContext extends RefCounted:
	var game: EraGameState
	func _init(g: EraGameState) -> void:
		game = g

var res: EraKojoResource = null
var player: EraKojoPlayer = null
var game_state: EraGameState = null
var script_id: String = ""
var labels: Array[String] = []
var compile_errors: Array[String] = []
## {kind: "say"|"info"|"choice"|"warn"|"end", speaker:String, text:String, options:Array}
var transcript: Array[Dictionary] = []
var _prev_pres_keys: Dictionary = {}


func load_text(text: String, p_script_id: String = "dry_run") -> bool:
	reset()
	script_id = p_script_id
	var compiled: Dictionary = EraKojoCompiler.compile_string(text, p_script_id)
	if not bool(compiled.get("ok", false)):
		for e in compiled.get("errors", []):
			compile_errors.append(str(e))
		changed.emit()
		return false
	res = compiled["resource"] as EraKojoResource
	for k in res.labels.keys():
		labels.append(str(k))
	changed.emit()
	return true


func load_file(path: String) -> bool:
	if not FileAccess.file_exists(path):
		reset()
		compile_errors.append("文件不存在：%s" % path)
		changed.emit()
		return false
	return load_text(FileAccess.get_file_as_string(path), path.get_file().get_basename())


func start(entry_label: String = "", initial_vars: Dictionary = {}) -> bool:
	if res == null:
		return false
	_teardown_player()
	transcript.clear()
	_prev_pres_keys.clear()
	game_state = EraGameState.new(12345)
	for k in initial_vars.keys():
		game_state.vars[str(k)] = initial_vars[k]
	player = EraKojoPlayer.new(DryRunContext.new(game_state))
	player.say_requested.connect(_on_say)
	player.choices_requested.connect(_on_choices)
	player.presentation_updated.connect(_on_presentation)
	player.script_finished.connect(_on_finished)
	player.error_occurred.connect(_on_error)
	if not entry_label.is_empty() and res.labels.has(entry_label):
		transcript.append({"kind": "info", "speaker": "", "text": "— 从标签 @%s 开始 —" % entry_label, "options": []})
	player.start(res, entry_label)
	changed.emit()
	return true


func can_advance() -> bool:
	return player != null and player.is_running() and not player.is_waiting_choice()


func advance() -> bool:
	if not can_advance():
		return false
	var ok := player.advance()
	changed.emit()
	return ok


func choose(index: int) -> bool:
	if player == null or not player.is_waiting_choice():
		return false
	return player.choose(index)


func get_pending_options() -> Array:
	if player == null or not player.is_waiting_choice():
		return []
	return player._active_options.duplicate(true)


func is_finished() -> bool:
	return player != null and not player.is_running()


func reset() -> void:
	_teardown_player()
	res = null
	labels.clear()
	compile_errors.clear()
	transcript.clear()
	changed.emit()


func _teardown_player() -> void:
	if player != null:
		player.reset()
		player = null


func _on_say(line: Dictionary) -> void:
	transcript.append({
		"kind": "say",
		"speaker": str(line.get("speaker", "")),
		"text": str(line.get("text", "")),
		"options": [],
	})


func _on_choices(opts: Array) -> void:
	transcript.append({"kind": "choice", "speaker": "", "text": "请选择：", "options": opts.duplicate(true)})


func _on_presentation(p: Dictionary) -> void:
	for key in ["bg", "bgm", "se", "stage"]:
		if p.get(key, "") != _prev_pres_keys.get(key, "") and str(p.get(key, "")) != "":
			transcript.append({"kind": "info", "speaker": "", "text": "演出 %s = %s" % [key, str(p[key])], "options": []})
	_prev_pres_keys = p.duplicate(true)


func _on_finished() -> void:
	transcript.append({"kind": "end", "speaker": "", "text": "— 脚本结束 —", "options": []})


func _on_error(msg: String, at_cursor: String) -> void:
	# @call 未注册函数在试跑沙箱里视为提示（记录后继续），其余同样记录不中断游标链
	transcript.append({"kind": "warn", "speaker": "", "text": msg + ((" @ " + at_cursor) if not at_cursor.is_empty() else ""), "options": []})
