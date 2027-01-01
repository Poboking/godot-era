class_name EraModManager
extends RefCounted

## Mod 管理器：
## - L1 数据覆盖（Mod 目录下 data/*.json 或 .csv 注册表，按 priority 合并）
## - L2 WASM 宿主接口（若存在自定义模块 EraModSandbox 则挂载，否则干净跳过）
## - L3 GDScript Mod（目录形式含 era.mod.json，显式授权后加载入口脚本调用 mod_init(api)）
## - Mod Profile（命名预设组合：一组启用 Mod + 各自 config，一键切换整合包）

const MANIFEST_FILE := "era.mod.json"

var mods_dir: String = "user://mods"
## 额外扫描目录（如开发期工程内 res://mods 或模板附带的示例 Mod 目录）
var extra_mod_dirs: Array = []
var profile_dir: String = "user://mod_profiles"

## 允许从 Mod 目录加载 GDScript 代码（安全默认：本地开发 true，外部来源由用户显式开启）
var allow_gdscript_mods: bool = false

## 用户持久化启用状态：enabled: Array[String]，configs: Dictionary，active_profile: String
var enabled_ids: Array = []
var configs: Dictionary = {}

var loaded_mods: Dictionary = {}
var load_notes: Array = []
var _l1_tables: Dictionary = {}
var _ctx = null


func set_enabled(mod_id: String, on: bool) -> void:
	enabled_ids.erase(mod_id)
	if on:
		enabled_ids.append(mod_id)


func is_enabled(mod_id: String) -> bool:
	return enabled_ids.has(mod_id)


func get_mod_config(mod_id: String) -> Dictionary:
	return (configs.get(mod_id, {}) as Dictionary).duplicate(true)


func set_mod_config(mod_id: String, data: Dictionary) -> void:
	configs[mod_id] = data.duplicate(true)


func scan_mods() -> Array:
	var found: Dictionary = {}
	for root_dir in _all_scan_dirs():
		if not DirAccess.dir_exists_absolute(root_dir):
			continue
		var dir := DirAccess.open(root_dir)
		if dir == null:
			continue
		for sub in dir.get_directories():
			var mod_path := str(root_dir).path_join(sub)
			var mp := mod_path.path_join(MANIFEST_FILE)
			if not FileAccess.file_exists(mp):
				continue
			var m := _parse_json_file(mp)
			if m.is_empty():
				continue
			var id_s := str(m.get("id", sub))
			m["id"] = id_s
			m["name"] = str(m.get("name", id_s))
			m["priority"] = int(m.get("priority", 100))
			if not m.has("_path"):
				m["_path"] = mod_path
			# 后扫描的额外目录覆盖同名 ID（开发者本地覆盖优先级最高）
			found[id_s] = m
	var list: Array = found.values()
	list.sort_custom(func(a: Dictionary, b: Dictionary) -> bool:
		if int(a.get("priority", 100)) != int(b.get("priority", 100)):
			return int(a.get("priority", 100)) < int(b.get("priority", 100))
		return str(a["id"]) < str(b["id"])
	)
	return list


func load_enabled(ctx, enabled_override: Variant = null) -> void:
	unload_all(ctx)
	_ctx = ctx
	var active_ids: Array = enabled_override if enabled_override is Array else enabled_ids
	var all_mods := scan_mods()
	# 按 priority 顺序装载激活的 Mod
	for m in all_mods:
		var id_s := str(m["id"])
		if not active_ids.has(id_s):
			continue
		_load_single(ctx, m)


func _load_single(ctx, m: Dictionary) -> void:
	var id_s := str(m["id"])
	var path := str(m["_path"])
	var api := EraModApi.new(id_s, ctx, self)
	_l1_tables.clear()
	var entry_info := {"manifest": m, "path": path, "api": api, "instance": null}

	# L1 数据覆盖
	_merge_mod_data_dir(path.path_join("data"), id_s)

	# L2 WASM（可选 C++ 模块宿主；能力配额/燃料/事务由 Rusera ModRuntime 裁决）
	var wasm_rel := str(m.get("wasm", ""))
	if not wasm_rel.is_empty() or m.get("wasm_manifest", null) is Dictionary:
		if ClassDB.class_exists("EraModSandbox"):
			var sandbox = ClassDB.instantiate("EraModSandbox")
			var gen: int = sandbox.load_from_dir(path)
			if gen > 0:
				entry_info["wasm_sandbox"] = sandbox
				load_notes.append("[%s] L2 WASM 已装载（代际 %d）" % [id_s, gen])
			else:
				load_notes.append("[%s] L2 WASM 装载失败（其余层级继续）：%s" % [id_s, str(sandbox.get_last_error())])
				sandbox.close()
		else:
			load_notes.append("[%s] 声明了 wasm 沙箱但未启用 godot-era C++ 模块，已跳过沙箱" % id_s)

	# L3 GDScript 代码
	var entry_rel := str(m.get("entry", ""))
	if not entry_rel.is_empty() or m.get("load_gdscript", false) == true:
		if not allow_gdscript_mods:
			load_notes.append("[%s] 请求加载 GDScript 但 allow_gdscript_mods 为 false，仅应用 L1 数据" % id_s)
		else:
			var script_path := path.path_join(entry_rel if not entry_rel.is_empty() else "mod_main.gd")
			if FileAccess.file_exists(script_path):
				var sc := load(script_path)
				if sc is Script:
					var inst = sc.new()
					entry_info["instance"] = inst
					if inst.has_method("mod_init"):
						inst.mod_init(api)
					else:
						load_notes.append("[%s] 入口脚本缺少 mod_init(api) 方法" % id_s)
			else:
				load_notes.append("[%s] 找不到入口脚本 %s" % [id_s, script_path])

	loaded_mods[id_s] = entry_info
	ctx.hooks.emit_event("mod_loaded", {"mod_id": id_s, "api": api})


func unload_all(ctx) -> void:
	if ctx == null:
		ctx = _ctx
	for id_s in loaded_mods.keys():
		var info: Dictionary = loaded_mods[id_s]
		var inst = info.get("instance", null)
		if inst != null and inst.has_method("mod_unload"):
			inst.mod_unload()
		var sandbox = info.get("wasm_sandbox", null)
		if sandbox != null and sandbox.has_method("close"):
			sandbox.close()
		if ctx != null:
			ctx.hooks.unregister_source(str(id_s))
			ctx.hooks.emit_event("mod_unloaded", {"mod_id": str(id_s)})
	loaded_mods.clear()
	_l1_tables.clear()


## 调用已装载 Mod 的 L2 WASM 钩子。返回 {ok, output, error, fuel_used}。
func call_mod_hook(mod_id: String, hook: String, payload: String = "") -> Dictionary:
	if not loaded_mods.has(mod_id):
		return {"ok": false, "output": "", "error": "Mod 未装载：" + mod_id, "fuel_used": 0}
	var sandbox = loaded_mods[mod_id].get("wasm_sandbox", null)
	if sandbox == null:
		return {"ok": false, "output": "", "error": "该 Mod 无 L2 WASM 沙箱：" + mod_id, "fuel_used": 0}
	var output: String = sandbox.call_hook_text(mod_id, hook, payload)
	var ok := bool(sandbox.is_last_call_ok())
	return {
		"ok": ok,
		"output": output if ok else "",
		"error": "" if ok else str(sandbox.get_last_error()),
		"fuel_used": int(sandbox.get_last_fuel_used()),
	}


## 导出所有已装载 L2 WASM Mod 的私有状态快照（base64），供写入存档分片。
func export_wasm_states() -> Dictionary:
	var out := {}
	for id_s in loaded_mods.keys():
		var sandbox = loaded_mods[id_s].get("wasm_sandbox", null)
		if sandbox != null and bool(sandbox.is_loaded(str(id_s))):
			out[str(id_s)] = Marshalls.raw_to_base64(sandbox.snapshot_payload(str(id_s)))
	return out


## 从 base64 快照恢复指定 Mod 的 WASM 私有状态（原子恢复，失败保留原实例）。
func restore_wasm_state(mod_id: String, payload_b64: String) -> Dictionary:
	if not loaded_mods.has(mod_id):
		return {"ok": false, "error": "Mod 未装载：" + mod_id}
	var info: Dictionary = loaded_mods[mod_id]
	var sandbox = info.get("wasm_sandbox", null)
	if sandbox == null:
		return {"ok": false, "error": "该 Mod 无 L2 WASM 沙箱：" + mod_id}
	var gen: int = sandbox.restore_from_dir(str(info["path"]), Marshalls.base64_to_raw(payload_b64))
	return {"ok": gen > 0, "generation": gen, "error": "" if gen > 0 else str(sandbox.get_last_error())}


func get_l1_table(table_name: String, default_value: Variant = null) -> Variant:
	return _l1_tables.get(table_name, default_value)


func _merge_mod_data_dir(data_path: String, mod_id: String) -> void:
	if not DirAccess.dir_exists_absolute(data_path):
		return
	var dir := DirAccess.open(data_path)
	if dir == null:
		return
	for fname in dir.get_files():
		var fpath := data_path.path_join(fname)
		if fname.ends_with(".json"):
			var table_name := fname.get_basename()
			var d := _parse_json_file(fpath)
			if d.is_empty():
				continue
			var prev: Dictionary = _l1_tables.get(table_name, {})
			_deep_merge(prev, d)
			_l1_tables[table_name] = prev


static func _deep_merge(dst: Dictionary, src: Dictionary) -> void:
	for k in src.keys():
		var sv = src[k]
		if dst.has(k) and dst[k] is Dictionary and sv is Dictionary:
			_deep_merge(dst[k], sv)
		else:
			dst[k] = sv


func save_profiles_state(path_override: String = "") -> Error:
	var path := path_override if not path_override.is_empty() else profile_dir.path_join("_state.json")
	return _write_json_atomic(path, {"enabled": enabled_ids, "configs": configs})


func load_profiles_state(path_override: String = "") -> void:
	var path := path_override if not path_override.is_empty() else profile_dir.path_join("_state.json")
	var d := _parse_json_file(path)
	if d.has("enabled") and d["enabled"] is Array:
		enabled_ids = d["enabled"].duplicate()
	if d.has("configs") and d["configs"] is Dictionary:
		configs = d["configs"].duplicate(true)


func save_profile(profile_name: String, enabled_set: Array = [], configs_set: Dictionary = {}) -> Error:
	var name_s := _safe_file(profile_name)
	var en := enabled_set if not enabled_set.is_empty() else enabled_ids.duplicate()
	var cf := configs_set if not configs_set.is_empty() else configs.duplicate(true)
	return _write_json_atomic(profile_dir.path_join(name_s + ".json"), {"name": profile_name, "enabled": en, "configs": cf})


func load_profile(profile_name: String) -> bool:
	var path := profile_dir.path_join(_safe_file(profile_name) + ".json")
	var d := _parse_json_file(path)
	if d.is_empty():
		return false
	enabled_ids = (d.get("enabled", []) as Array).duplicate()
	configs = (d.get("configs", {}) as Dictionary).duplicate(true)
	return true


func list_profiles() -> Array:
	var out: Array = []
	if not DirAccess.dir_exists_absolute(profile_dir):
		return out
	var dir := DirAccess.open(profile_dir)
	if dir == null:
		return out
	for fname in dir.get_files():
		if fname.ends_with(".json") and not fname.begins_with("_"):
			var d := _parse_json_file(profile_dir.path_join(fname))
			if not d.is_empty():
				out.append(d)
	return out


func _all_scan_dirs() -> Array:
	var dirs: Array = [mods_dir]
	for d in extra_mod_dirs:
		if not dirs.has(d):
			dirs.append(d)
	return dirs


static func _safe_file(s: String) -> String:
	var out := s.strip_edges()
	for ch in ["/", "\\", ":", "*", "?", "\"", "<", ">", "|", ".."]:
		out = out.replace(ch, "_")
	return out if not out.is_empty() else "default"


static func _parse_json_file(path: String) -> Dictionary:
	if not FileAccess.file_exists(path):
		return {}
	var text := FileAccess.get_file_as_string(path)
	var j := JSON.new()
	if j.parse(text) != OK or not (j.data is Dictionary):
		return {}
	return j.data


static func _write_json_atomic(path: String, data: Dictionary) -> Error:
	var dir_path := path.get_base_dir()
	DirAccess.make_dir_recursive_absolute(dir_path)
	var tmp := path + ".tmp"
	var f := FileAccess.open(tmp, FileAccess.WRITE)
	if f == null:
		return FileAccess.get_open_error()
	f.store_string(JSON.stringify(data, "\t"))
	f.flush()
	f.close()
	if FileAccess.file_exists(path):
		DirAccess.remove_absolute(path)
	return DirAccess.rename_absolute(tmp, path)
