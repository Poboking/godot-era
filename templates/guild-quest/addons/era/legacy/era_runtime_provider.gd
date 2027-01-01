class_name EraRuntimeProvider
extends RefCounted

## Legacy 运行时统一接口（版本化 Provider 契约）。
## 框架原生游戏完全不需要它；旧 ERB 游戏或外部 VM 通过实现本接口接入。

signal text_appended(text: String)
signal presentation_event(event: Dictionary)
signal error_reported(message: String)

const API_VERSION := 1

var profile_name: String = ""


func get_provider_name() -> String:
	return "base"


func is_available() -> bool:
	return false


func open_project(_project_dir: String, profile: String = "") -> Error:
	profile_name = profile
	return ERR_UNAVAILABLE


func close_project() -> void:
	pass


func is_running() -> bool:
	return false


func tick(_delta_sec: float = 0.0) -> int:
	return 0


func submit_input(_input_value: Variant) -> Error:
	return ERR_UNAVAILABLE


func encode_snapshot() -> PackedByteArray:
	return PackedByteArray()


func decode_snapshot(_data: PackedByteArray) -> Error:
	return ERR_UNAVAILABLE


func get_diagnostics() -> Dictionary:
	return {"provider": get_provider_name(), "available": is_available(), "api_version": API_VERSION}
