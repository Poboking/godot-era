class_name EraRuseraProvider
extends EraRuntimeProvider

## Rusera Rust 内核的 Legacy 提供器。
## 运行时通过自定义 C++ 模块注册的 EraErbSession 类驱动；官方原版 Godot 下 is_available() 为 false，
## 调用 open_project 干净返回 ERR_UNAVAILABLE，绝不引发脚本崩溃。

var _session = null
var _running: bool = false
var _replay_log: Array = []
var _project_dir: String = ""
var _erbc_dir: String = ""
var _write_root: String = ""
const MAX_REPLAY_ENTRIES := 2000


func get_provider_name() -> String:
	return "rusera-erb"


func is_available() -> bool:
	return ClassDB.class_exists("EraErbSession")


func open_project(project_dir: String, profile: String = "", erbc_dir: String = "", write_root: String = "") -> Error:
	profile_name = profile
	if not is_available():
		error_reported.emit("当前运行环境未挂载 EraErbSession 模块（可在官方原版 Godot 上玩纯 GDScript 模板；跑 ERB 需编译含 modules/era 的构建）")
		return ERR_UNAVAILABLE
	_session = ClassDB.instantiate("EraErbSession")
	_replay_log.clear()
	_running = false
	_project_dir = project_dir
	_erbc_dir = erbc_dir
	_write_root = write_root
	if _session == null:
		return ERR_CANT_CREATE
	if _session.has_method("open_project"):
		var err: int = int(_session.call("open_project", project_dir, profile, erbc_dir, write_root))
		if err != OK:
			error_reported.emit(str(_session.call("get_last_error")))
			return err
		_running = true
		return OK
	return ERR_UNAVAILABLE


func restart_project() -> Error:
	if _project_dir.is_empty():
		return ERR_UNCONFIGURED
	var p := _project_dir
	var pr := profile_name
	var e := _erbc_dir
	var w := _write_root
	close_project()
	return open_project(p, pr, e, w)


func close_project() -> void:
	if _session != null and _session.has_method("close"):
		_session.call("close")
	_running = false


func is_running() -> bool:
	return _running


func tick(delta_sec: float = 0.0) -> int:
	if _session == null or not _session.has_method("tick"):
		return 0
	return int(_session.call("tick", delta_sec))


func pump_until_settled(max_ticks: int = 4, delta_sec: float = 0.016) -> void:
	for _i in range(max_ticks):
		var st := tick(delta_sec)
		if st != 1 and st != 2:
			break


func submit_input(input_value: Variant) -> Error:
	if _session == null or not _session.has_method("submit_input"):
		return ERR_UNAVAILABLE
	_log_replay("input", input_value)
	return int(_session.call("submit_input", input_value))


func submit_button_int(value: int) -> Error:
	if _session == null or not _session.has_method("submit_button_int"):
		return ERR_UNAVAILABLE
	_log_replay("button_int", value)
	return int(_session.call("submit_button_int", value))


func submit_button_str(value: String) -> Error:
	if _session == null or not _session.has_method("submit_button_str"):
		return ERR_UNAVAILABLE
	_log_replay("button_str", value)
	return int(_session.call("submit_button_str", value))


func submit_any_key() -> Error:
	if _session == null or not _session.has_method("submit_any_key"):
		return ERR_UNAVAILABLE
	_log_replay("any_key", 0)
	return int(_session.call("submit_any_key"))


func call_function(function_name: String) -> Error:
	if _session == null or not _session.has_method("call_function"):
		return ERR_UNAVAILABLE
	_log_replay("call_function", function_name)
	return int(_session.call("call_function", function_name))


func get_frame() -> Dictionary:
	if _session != null and _session.has_method("get_frame"):
		var f = _session.call("get_frame")
		if f is Dictionary:
			return f
	return {}


func get_gfx_bytes() -> PackedByteArray:
	if _session != null and _session.has_method("get_gfx_bytes"):
		var b = _session.call("get_gfx_bytes")
		if b is PackedByteArray:
			return b
	return PackedByteArray()


func submit_cbg_click(value: int, x: int, y: int, client_h: int) -> Error:
	if _session == null or not _session.has_method("submit_cbg_click"):
		return ERR_UNAVAILABLE
	_log_replay("cbg_click", "%d@%d,%d" % [value, x, y])
	return int(_session.call("submit_cbg_click", value, x, y, client_h))


func get_slot_dir() -> String:
	var root_name := "legacy"
	var diag := get_diagnostics()
	var sess: Dictionary = diag.get("session", {}) if diag.get("session", {}) is Dictionary else {}
	var gr := str(sess.get("game_root", _project_dir)).rstrip("/\\")
	var base := gr.get_file().validate_filename()
	if not base.is_empty():
		root_name = base
	if not profile_name.is_empty():
		root_name += "_" + profile_name.validate_filename()
	return "user://legacy_erb_snapshots/" + root_name


func save_snapshot_file(path: String) -> Error:
	var bytes := encode_snapshot()
	if bytes.is_empty():
		return ERR_CANT_CREATE
	DirAccess.make_dir_recursive_absolute(path.get_base_dir())
	var f := FileAccess.open(path, FileAccess.WRITE)
	if f == null:
		return FileAccess.get_open_error()
	f.store_buffer(bytes)
	f.close()
	return OK


func load_snapshot_file(path: String) -> Error:
	if not FileAccess.file_exists(path):
		return ERR_FILE_NOT_FOUND
	var f := FileAccess.open(path, FileAccess.READ)
	if f == null:
		return FileAccess.get_open_error()
	var bytes := f.get_buffer(f.get_length())
	f.close()
	return decode_snapshot(bytes)


func encode_snapshot() -> PackedByteArray:
	if _session == null or not _session.has_method("encode_snapshot"):
		return PackedByteArray()
	_log_replay("snapshot", _replay_log.size())
	var bytes: PackedByteArray = _session.call("encode_snapshot")
	return bytes


func decode_snapshot(data: PackedByteArray) -> Error:
	if _session == null or not _session.has_method("decode_snapshot"):
		return ERR_UNAVAILABLE
	return int(_session.call("decode_snapshot", data))


func get_replay_log() -> Array:
	return _replay_log.duplicate(true)


func take_console_text() -> String:
	if _session != null and _session.has_method("take_console_text"):
		return str(_session.call("take_console_text"))
	return ""


func take_events_text() -> String:
	if _session != null and _session.has_method("take_events"):
		return str(_session.call("take_events"))
	return ""


func get_diagnostics() -> Dictionary:
	var base := super.get_diagnostics()
	base["running"] = _running
	base["replay_entries"] = _replay_log.size()
	if _session != null and _session.has_method("get_diagnostics"):
		base["session"] = _session.call("get_diagnostics")
	return base


func _log_replay(kind: String, value: Variant) -> void:
	_replay_log.append({"t": Time.get_ticks_msec(), "kind": kind, "value": str(value)})
	if _replay_log.size() > MAX_REPLAY_ENTRIES:
		_replay_log.pop_front()
