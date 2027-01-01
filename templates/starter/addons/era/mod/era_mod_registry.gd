class_name EraModRegistry
extends RefCounted

## Mod 官方索引读取与安装器（纯 GDScript，原版 Godot 4.8 可用）。
## 职责边界：只负责本地已下载索引/包/zip 的校验、版本兼容筛选与安全安装；网络下载交给带场景树的宿主。

const INDEX_SCHEMA := 1
const FRAMEWORK_VERSION := "0.1.0"


static func validate_index(data: Variant) -> Dictionary:
	if not (data is Dictionary):
		return {"ok": false, "errors": ["索引根节点必须是对象"], "entries": []}
	var root: Dictionary = data
	var errors: Array = []
	if int(root.get("schema", -1)) != INDEX_SCHEMA:
		errors.append("不支持的索引 schema：%s" % str(root.get("schema", null)))
	var mods = root.get("mods", null)
	if not (mods is Array):
		errors.append("索引缺少 mods 数组")
		return {"ok": false, "errors": errors, "entries": []}
	var out: Array = []
	var seen := {}
	for i in mods.size():
		var item = mods[i]
		if not (item is Dictionary):
			errors.append("mods[%d] 不是对象" % i)
			continue
		var e: Dictionary = (item as Dictionary).duplicate(true)
		var id_s := str(e.get("id", ""))
		if not _is_safe_id(id_s):
			errors.append("mods[%d] id 不合法：%s" % [i, id_s])
		if _parse_semver(str(e.get("version", ""))).is_empty():
			errors.append("mods[%d] version 非 x.y.z：%s" % [i, str(e.get("version", ""))])
		if str(e.get("license", "")).strip_edges().is_empty():
			errors.append("mods[%d] 缺少 license" % i)
		var fmap = e.get("files", null)
		if not (fmap is Dictionary) or (fmap as Dictionary).is_empty():
			errors.append("mods[%d] 缺少 files 哈希表" % i)
		else:
			for rel_path in (fmap as Dictionary).keys():
				if not _is_safe_rel_path(str(rel_path)) or not _is_sha256(str((fmap as Dictionary)[rel_path])):
					errors.append("mods[%d] 文件哈希或路径不合法：%s" % [i, str(rel_path)])
		var dup_key := id_s + "@" + str(e.get("version", ""))
		if seen.has(dup_key):
			errors.append("重复条目：" + dup_key)
		seen[dup_key] = true
		out.append(e)
	if not errors.is_empty():
		return {"ok": false, "errors": errors, "entries": []}
	out.sort_custom(func(a: Dictionary, b: Dictionary) -> bool:
		var ida := str(a.get("id", ""))
		var idb := str(b.get("id", ""))
		if ida != idb:
			return ida < idb
		return _cmp_semver(_parse_semver(str(a["version"])), _parse_semver(str(b["version"]))) > 0
	)
	return {"ok": true, "errors": [], "entries": out}


var entries: Array = []


func load_from_file(path: String) -> Dictionary:
	if not FileAccess.file_exists(path):
		return {"ok": false, "errors": ["索引文件不存在：" + path], "entries": []}
	var parsed = JSON.parse_string(FileAccess.get_file_as_string(path))
	return load_index_dict(parsed)


func load_index_dict(data: Variant) -> Dictionary:
	var res := validate_index(data)
	entries = res["entries"] if bool(res["ok"]) else []
	return res


## 列出与框架版本兼容的 Mod（每个 id 只取最高兼容版本）。
func list_available(era_version: String = FRAMEWORK_VERSION) -> Array:
	var latest := {}
	for e in entries:
		var d: Dictionary = e
		var id_s := str(d.get("id", ""))
		if not is_compatible(d, era_version):
			continue
		if not latest.has(id_s) or _cmp_semver(_parse_semver(str(d["version"])), _parse_semver(str(latest[id_s]["version"]))) > 0:
			latest[id_s] = d
	var ids := latest.keys()
	ids.sort()
	var out: Array = []
	for id_s in ids:
		out.append(latest[id_s])
	return out


func find_latest(mod_id: String, era_version: String = FRAMEWORK_VERSION) -> Dictionary:
	for e in list_available(era_version):
		if str(e["id"]) == mod_id:
			return e
	return {}


static func is_compatible(entry: Dictionary, era_version: String) -> bool:
	var cur := _parse_semver(era_version)
	if cur.is_empty():
		return false
	var mn := str(entry.get("era_min", ""))
	if not mn.is_empty():
		var min_v := _parse_semver(mn)
		if min_v.is_empty() or _cmp_semver(cur, min_v) < 0:
			return false
	var mx := str(entry.get("era_max", ""))
	if not mx.is_empty():
		var max_v := _parse_semver(mx)
		if max_v.is_empty() or _cmp_semver(cur, max_v) > 0:
			return false
	return true


## 从本地包目录安装到 dest_root/<id>（可选按 index entry 的 files 表逐文件核验 sha256）。
func install_package_dir(src_dir: String, entry: Dictionary, dest_root: String) -> Dictionary:
	var m := _parse_json_file(src_dir.path_join("era.mod.json"))
	if m.is_empty():
		return _err("包目录缺少有效 era.mod.json")
	var mod_id := str(m.get("id", ""))
	if not _is_safe_id(mod_id):
		return _err("包内 mod id 不合法：" + mod_id)
	var files_map: Dictionary = entry.get("files", {"era.mod.json": ""}) if entry.has("files") else {}
	if files_map.is_empty():
		files_map = {"era.mod.json": ""}
	for rel_path in files_map.keys():
		var rel := str(rel_path)
		if not _is_safe_rel_path(rel):
			return _err("不安全的相对路径：" + rel)
		var full := src_dir.path_join(rel)
		if not FileAccess.file_exists(full):
			return _err("包内缺少声明文件：" + rel)
		var expect_hash := str(files_map[rel_path])
		if not expect_hash.is_empty() and FileAccess.get_sha256(full).to_lower() != expect_hash.to_lower():
			return _err("文件 sha256 不匹配：" + rel)

	DirAccess.make_dir_recursive_absolute(dest_root)
	var staging := dest_root.path_join(".staging_%s_%d" % [mod_id, Time.get_ticks_usec()])
	DirAccess.make_dir_recursive_absolute(staging)
	for rel_path in files_map.keys():
		var rel := str(rel_path)
		var dst_file := staging.path_join(rel)
		DirAccess.make_dir_recursive_absolute(dst_file.get_base_dir())
		DirAccess.copy_absolute(src_dir.path_join(rel), dst_file)
	var final_dir := dest_root.path_join(mod_id)
	_remove_dir_recursive(final_dir)
	var err_code := DirAccess.rename_absolute(staging, final_dir)
	if err_code != OK:
		_remove_dir_recursive(staging)
		return _err("安装目录落位失败：%s" % error_string(err_code))
	return {"ok": true, "mod_id": mod_id, "path": final_dir, "error": ""}


## 从已下载的 zip 安装 Mod：先校验整包 sha256，再做 zip-slip 路径穿越防护，支持根目录或单层子目录打包。
func install_zip(zip_path: String, dest_root: String, expected_sha256: String = "") -> Dictionary:
	if not FileAccess.file_exists(zip_path):
		return _err("zip 不存在：" + zip_path)
	if not expected_sha256.is_empty():
		if FileAccess.get_sha256(zip_path).to_lower() != expected_sha256.to_lower():
			return _err("zip 整包 sha256 不匹配")
	var zr := ZIPReader.new()
	if zr.open(zip_path) != OK:
		return _err("无法打开 zip 包")
	var names := zr.get_files()
	var prefix := ""
	var found_manifest := false
	if names.has("era.mod.json"):
		prefix = ""
		found_manifest = true
	else:
		for n in names:
			if String(n).ends_with("/era.mod.json") and String(n).count("/") == 1:
				prefix = String(n).get_base_dir() + "/"
				found_manifest = true
				break
	if not found_manifest:
		zr.close()
		return _err("zip 内找不到 era.mod.json（仅支持根目录或单层子目录）")
	for n in names:
		var s := String(n)
		if not _is_safe_zip_entry(s):
			zr.close()
			return _err("zip 含不安全路径条目（疑似路径穿越）：" + s)
	var manifest_bytes := zr.read_file(prefix + "era.mod.json")
	var m = JSON.parse_string(manifest_bytes.get_string_from_utf8())
	if not (m is Dictionary):
		zr.close()
		return _err("zip 内 era.mod.json 不是合法 JSON 对象")
	var mod_id := str(m.get("id", ""))
	if not _is_safe_id(mod_id):
		zr.close()
		return _err("zip 内 mod id 不合法：" + mod_id)

	DirAccess.make_dir_recursive_absolute(dest_root)
	var staging := dest_root.path_join(".staging_%s_%d" % [mod_id, Time.get_ticks_usec()])
	DirAccess.make_dir_recursive_absolute(staging)
	for n in names:
		var s := String(n)
		if not s.begins_with(prefix) or s.ends_with("/"):
			continue
		var rel := s.substr(prefix.length())
		if rel.is_empty():
			continue
		var out_file := staging.path_join(rel)
		DirAccess.make_dir_recursive_absolute(out_file.get_base_dir())
		var wf := FileAccess.open(out_file, FileAccess.WRITE)
		if wf == null:
			zr.close()
			_remove_dir_recursive(staging)
			return _err("无法写入解压文件：" + rel)
		wf.store_buffer(zr.read_file(s))
		wf.close()
	zr.close()
	var final_dir := dest_root.path_join(mod_id)
	_remove_dir_recursive(final_dir)
	var err_code := DirAccess.rename_absolute(staging, final_dir)
	if err_code != OK:
		_remove_dir_recursive(staging)
		return _err("安装目录落位失败：%s" % error_string(err_code))
	return {"ok": true, "mod_id": mod_id, "path": final_dir, "error": ""}


static func _is_sha256(s: String) -> bool:
	if s.length() != 64:
		return false
	for ch in s.to_lower():
		if not "0123456789abcdef".contains(ch):
			return false
	return true


static func _is_safe_id(s: String) -> bool:
	if s.is_empty() or s.contains("..") or s.length() > 128:
		return false
	for ch in s.to_lower():
		if not "abcdefghijklmnopqrstuvwxyz0123456789_.-".contains(ch):
			return false
	return true


static func _is_safe_rel_path(s: String) -> bool:
	if s.is_empty() or s.begins_with("/") or s.begins_with("\\") or s.contains(":") or s.contains("\\"):
		return false
	for seg in s.split("/"):
		if seg.is_empty() or seg == "..":
			return false
	return true


static func _is_safe_zip_entry(s: String) -> bool:
	if s.is_empty() or s.begins_with("/") or s.begins_with("\\") or s.contains(":") or s.contains("\\"):
		return false
	for seg in s.trim_suffix("/").split("/"):
		if seg == ".." or seg == ".":
			return false
	return true


static func _parse_semver(s: String) -> Array:
	var parts := s.strip_edges().split(".")
	if parts.size() != 3:
		return []
	var out: Array = []
	for p in parts:
		if not String(p).is_valid_int():
			return []
		out.append(int(p))
	return out


static func _cmp_semver(a: Array, b: Array) -> int:
	for i in mini(a.size(), b.size()):
		if int(a[i]) != int(b[i]):
			return int(a[i]) - int(b[i])
	return a.size() - b.size()


static func _parse_json_file(path: String) -> Dictionary:
	if not FileAccess.file_exists(path):
		return {}
	var v = JSON.parse_string(FileAccess.get_file_as_string(path))
	return v if v is Dictionary else {}


static func _remove_dir_recursive(path: String) -> void:
	var d := DirAccess.open(path)
	if d == null:
		return
	d.list_dir_begin()
	var fname := d.get_next()
	while fname != "":
		if fname != "." and fname != "..":
			var sub := path.path_join(fname)
			if d.current_is_dir():
				_remove_dir_recursive(sub)
			else:
				DirAccess.remove_absolute(sub)
		fname = d.get_next()
	d.list_dir_end()
	DirAccess.remove_absolute(path)


static func _err(msg: String) -> Dictionary:
	return {"ok": false, "mod_id": "", "path": "", "error": msg}
