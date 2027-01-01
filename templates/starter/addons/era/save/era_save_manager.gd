class_name EraSaveManager
extends RefCounted

## 存档管理器：版本化 JSON 信封 + tmp->bak->rename 原子写 + 损坏自动回退 .bak + 可选迁移函数。
## 存档包体本身由 build_envelope() 组装，保证运行态、阶段栈、口上游标一次写齐。

const FORMAT_TAG := "godot-era-save"
const SAVE_VERSION := 1

var save_dir: String = "user://saves"
var app_version: String = "0.1.0"
## 可选迁移回调：func(envelope: Dictionary, from_version: int) -> Dictionary
var migrate_callable: Callable = Callable()


func make_envelope(state: EraGameState, phases: EraPhaseRouter, kojo: EraKojoPlayer = null, meta_extra: Dictionary = {}) -> Dictionary:
	var meta := {
		"app_version": app_version,
		"timestamp_unix": int(Time.get_unix_time_from_system()),
		"datetime": Time.get_datetime_string_from_system(true),
		"day": state.get_day(),
	}
	for k in meta_extra.keys():
		meta[str(k)] = meta_extra[k]
	var kojo_data := kojo.save_state() if kojo != null else {}
	return {
		"format": FORMAT_TAG,
		"version": SAVE_VERSION,
		"meta": meta,
		"state": state.serialize(),
		"flow": phases.serialize(),
		"kojo": kojo_data,
	}


func slot_path(slot_name: String) -> String:
	return save_dir.path_join(_safe_slot_name(slot_name) + ".json")


func write_slot(slot_name: String, envelope: Dictionary) -> Error:
	var dir_err := DirAccess.make_dir_recursive_absolute(save_dir)
	if dir_err != OK and not DirAccess.dir_exists_absolute(save_dir):
		return dir_err

	var payload := envelope.duplicate(true)
	payload["format"] = FORMAT_TAG
	if not payload.has("version"):
		payload["version"] = SAVE_VERSION
	var meta_d: Dictionary = payload.get("meta", {}).duplicate(true)
	meta_d["slot"] = slot_name
	meta_d["timestamp_unix"] = int(Time.get_unix_time_from_system())
	payload["meta"] = meta_d

	var path := slot_path(slot_name)
	var tmp_path := path + ".tmp"
	var bak_path := path + ".bak"

	var f := FileAccess.open(tmp_path, FileAccess.WRITE)
	if f == null:
		return FileAccess.get_open_error()
	f.store_string(JSON.stringify(payload, "\t"))
	f.flush()
	f.close()

	# 回读校验：宁可报错保留旧档，也不把半截文件写进正式存档
	var text_back := FileAccess.get_file_as_string(tmp_path)
	var j := JSON.new()
	var parse_err := j.parse(text_back)
	if parse_err != OK or not (j.data is Dictionary):
		DirAccess.remove_absolute(tmp_path)
		return ERR_PARSE_ERROR

	# 备份旧档再替换
	if FileAccess.file_exists(path):
		if FileAccess.file_exists(bak_path):
			DirAccess.remove_absolute(bak_path)
		var mv_bak := DirAccess.rename_absolute(path, bak_path)
		if mv_bak != OK:
			DirAccess.remove_absolute(tmp_path)
			return mv_bak

	var mv_new := DirAccess.rename_absolute(tmp_path, path)
	if mv_new != OK:
		if FileAccess.file_exists(bak_path):
			DirAccess.rename_absolute(bak_path, path)
		return mv_new

	if FileAccess.file_exists(bak_path):
		DirAccess.remove_absolute(bak_path)
	return OK


func has_slot(slot_name: String) -> bool:
	return FileAccess.file_exists(slot_path(slot_name))


func read_slot(slot_name: String) -> Dictionary:
	var raw := _read_valid_envelope(slot_path(slot_name))
	if raw.is_empty():
		raw = _read_valid_envelope(slot_path(slot_name) + ".bak")
		if not raw.is_empty():
			raw["_recovered_from_backup"] = true
	if raw.is_empty():
		return {}
	var ver := int(raw.get("version", 0))
	if ver != SAVE_VERSION and migrate_callable.is_valid():
		raw = migrate_callable.call(raw, ver)
	return raw


func _read_valid_envelope(path: String) -> Dictionary:
	if not FileAccess.file_exists(path):
		return {}
	var text := FileAccess.get_file_as_string(path)
	var j := JSON.new()
	if j.parse(text) != OK or not (j.data is Dictionary):
		return {}
	var data: Dictionary = j.data
	if str(data.get("format", "")) != FORMAT_TAG:
		return {}
	return data


func list_slots() -> Array:
	var out: Array = []
	if not DirAccess.dir_exists_absolute(save_dir):
		return out
	var dir := DirAccess.open(save_dir)
	if dir == null:
		return out
	for fname in dir.get_files():
		if not fname.ends_with(".json"):
			continue
		var full := save_dir.path_join(fname)
		var env := _read_valid_envelope(full)
		if env.is_empty():
			continue
		var m: Dictionary = env.get("meta", {}).duplicate(true)
		m["file_name"] = fname
		m["has_flow"] = env.get("flow", {}).get("stack", []).size() > 0
		out.append(m)
	out.sort_custom(func(a: Dictionary, b: Dictionary) -> bool:
		return int(a.get("timestamp_unix", 0)) > int(b.get("timestamp_unix", 0))
	)
	return out


func delete_slot(slot_name: String) -> Error:
	var path := slot_path(slot_name)
	if not FileAccess.file_exists(path):
		return ERR_FILE_NOT_FOUND
	return DirAccess.remove_absolute(path)


static func _safe_slot_name(slot_name: String) -> String:
	var s := slot_name.strip_edges()
	for ch in ["/", "\\", ":", "*", "?", "\"", "<", ">", "|", ".."]:
		s = s.replace(ch, "_")
	if s.is_empty() or s == ".":
		s = "default"
	return s
