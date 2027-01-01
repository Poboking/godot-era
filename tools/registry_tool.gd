extends SceneTree

## 官方 Mod 索引生成与校验工具（纯 GDScript，无需 Python）。
## 用法：
##   godot --headless --path <repo> -s res://tools/registry_tool.gd -- --action=generate
##   godot --headless --path <repo> -s res://tools/registry_tool.gd -- --action=verify
## 包源目录约定：registry/packages/<mod_id>/<version>/era.mod.json + package.json + 载荷文件。
## package.json 字段：license(必填)、author、description、url、era_min、era_max、include(可选，默认 era.mod.json 与 manifest.wasm)。

const PACKAGES_DIR := "res://registry/packages"
const INDEX_PATH := "res://registry/index.json"


func _init() -> void:
	var args := OS.get_cmdline_user_args()
	var action := "generate"
	for a in args:
		if a.begins_with("--action="):
			action = a.trim_prefix("--action=")
	if action == "generate":
		quit(_generate())
	elif action == "verify":
		quit(_verify())
	else:
		printerr("未知 action：", action)
		quit(2)


func _scan_index() -> Dictionary:
	var errors: Array = []
	var mods: Array = []
	if not DirAccess.dir_exists_absolute(PACKAGES_DIR):
		errors.append("缺少目录：" + PACKAGES_DIR)
		return {"errors": errors, "index": {}}
	var root := DirAccess.open(PACKAGES_DIR)
	for id_dir in root.get_directories():
		var id_path := PACKAGES_DIR.path_join(id_dir)
		var id_sub := DirAccess.open(id_path)
		for ver_dir in id_sub.get_directories():
			var pkg_dir := id_path.path_join(ver_dir)
			var m := _read_json(pkg_dir.path_join("era.mod.json"))
			var meta := _read_json(pkg_dir.path_join("package.json"))
			if m.is_empty() or meta.is_empty():
				errors.append("包目录缺少 era.mod.json 或 package.json：" + pkg_dir)
				continue
			var id_s := str(m.get("id", ""))
			var ver := str(m.get("version", ""))
			if id_s != id_dir or ver != ver_dir:
				errors.append("目录名必须与 manifest id/version 一致：%s vs %s/%s" % [pkg_dir, id_s, ver])
			if str(meta.get("license", "")).strip_edges().is_empty():
				errors.append("缺少 license：" + pkg_dir)
			var include: Array = meta.get("include", [])
			if include.is_empty():
				include = ["era.mod.json"]
				var wasm_rel := str(m.get("wasm", ""))
				if not wasm_rel.is_empty() and not include.has(wasm_rel):
					include.append(wasm_rel)
			var files := {}
			for rel_v in include:
				var rel := str(rel_v)
				var full := pkg_dir.path_join(rel)
				if not FileAccess.file_exists(full):
					errors.append("include 声明的文件不存在：" + full)
					continue
				files[rel] = FileAccess.get_sha256(full).to_lower()
			mods.append({
				"id": id_s,
				"name": str(m.get("name", id_s)),
				"version": ver,
				"license": str(meta.get("license", "")),
				"author": str(meta.get("author", "")),
				"description": str(meta.get("description", m.get("name", id_s))),
				"path": ("registry/packages/%s/%s" % [id_dir, ver_dir]),
				"url": str(meta.get("url", "")),
				"era_min": str(meta.get("era_min", "0.1.0")),
				"era_max": str(meta.get("era_max", "")),
				"files": files,
			})
	mods.sort_custom(func(a: Dictionary, b: Dictionary) -> bool:
		if str(a["id"]) != str(b["id"]):
			return str(a["id"]) < str(b["id"])
		return str(a["version"]) < str(b["version"])
	)
	var index := {"schema": 1, "mods": mods}
	# 用与 EraModRegistry 同一套校验函数交叉校验产出
	if not errors.is_empty():
		return {"errors": errors, "index": {}}
	var check := EraModRegistry.validate_index(index)
	if not bool(check["ok"]):
		errors.append_array(check["errors"])
	return {"errors": errors, "index": index}


func _generate() -> int:
	var res := _scan_index()
	if not (res["errors"] as Array).is_empty():
		for e in res["errors"]:
			printerr("[registry] ", e)
		return 1
	DirAccess.make_dir_recursive_absolute("res://registry")
	var f := FileAccess.open(INDEX_PATH, FileAccess.WRITE)
	if f == null:
		printerr("[registry] 无法写入 " + INDEX_PATH)
		return 1
	f.store_string(JSON.stringify(res["index"], "\t") + "\n")
	f.close()
	print("[registry] 已生成 %s（%d 个包版本）" % [INDEX_PATH, (res["index"]["mods"] as Array).size()])
	return 0


func _verify() -> int:
	var res := _scan_index()
	if not (res["errors"] as Array).is_empty():
		for e in res["errors"]:
			printerr("[registry] ", e)
		return 1
	if not FileAccess.file_exists(INDEX_PATH):
		printerr("[registry] 缺少 index.json，请先 --action=generate")
		return 1
	var on_disk_text := FileAccess.get_file_as_string(INDEX_PATH)
	var expected_text := JSON.stringify(res["index"], "\t") + "\n"
	if on_disk_text != expected_text:
		printerr("[registry] index.json 与包源哈希不一致或被手改，请运行 --action=generate")
		return 1
	print("[registry] 校验通过（index.json 与逐文件 sha256 一致）")
	return 0


static func _read_json(path: String) -> Dictionary:
	if not FileAccess.file_exists(path):
		return {}
	var v = JSON.parse_string(FileAccess.get_file_as_string(path))
	return v if v is Dictionary else {}
