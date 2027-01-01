class_name EraRuseraProvider
extends EraRuntimeProvider

## Rusera Rust 内核的 Legacy 提供器。
## 运行时通过自定义 C++ 模块注册的 EraErbSession 类驱动；官方原版 Godot 下 is_available() 为 false，
## 调用 open_project 干净返回 ERR_UNAVAILABLE，绝不引发脚本崩溃。

var _session = null
var _running: bool = false
var _replay_log: Array = []
const MAX_REPLAY_ENTRIES := 2000


func get_provider_name() -> String:
	return "rusera-erb"


func is_available() -> bool:
	return ClassDB.class_exists("EraErbSession")


func open_project(project_dir: String, profile: String = "") -> Error:
	profile_name = profile
	if not is_available():
		error_reported.emit("当前运行环境未挂载 EraErbSession 模块（可在官方原版 Godot 上玩纯 GDScript 模板；跑 ERB 需编译含 modules/era 的构建）")
		return ERR_UNAVAILABLE
	_session = ClassDB.instantiate("EraErbSession")
	_replay_log.clear()
	_running = false
	if _session == null:
		return ERR_CANT_CREATE
	if _session.has_method("open_project"):
		var err: int = int(_session.call("open_project", project_dir, profile))
		if err != OK:
			return err
		_running = true
		return OK
	return ERR_UNAVAILABLE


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


func submit_input(input_value: Variant) -> Error:
	if _session == null or not _session.has_method("submit_input"):
		return ERR_UNAVAILABLE
	_log_replay("input", input_value)
	return int(_session.call("submit_input", input_value))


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


## 增量取走 Rusera 会话自上次读取后新产生的控制台文本；无模块或未挂载时返回空串。
func take_console_text() -> String:
	if _session != null and _session.has_method("take_console_text"):
		return str(_session.call("take_console_text"))
	return ""


## 增量取走会话事件摘要（每行一条 Debug 摘要），供调试面板展示。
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
