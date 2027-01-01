extends SceneTree

## CSV -> 强类型 GDScript 常量表生成器（零 Python 依赖，Godot --headless 运行）。
##
## 用法：
##   godot --headless --path <项目目录> -s res://tools/gen_era_data.gd -- --src res://data/csv --out res://scripts/generated/game_data.gd
## 参数：
##   --src <目录>         CSV 所在目录（必填）
##   --out <文件.gd>      输出 GDScript 路径（必填）
##   --class-name <名称>  可选 class_name 声明（默认不加，推荐用 preload 引用避免全局命名污染）
##   --check              只检查产物是否新鲜（不写入）；不一致退出码为 1
##   --manifest <json>    可选表映射配置：{ "ITEM": "items.csv", "ACTION": "actions.csv" }（不指定则所有 *.csv 按文件名大写映射）
##
## 主键约定：若 CSV 含 `id` 列且非空，则每个表生成为 { String(id): {行字典} }（保持行顺序）并附带 `<表名>_ORDER` 顺序数组；
## 若无 `id` 列，生成为行 Dictionary 数组。

const VALUE_RE_INT := "^[+-]?[0-9]+$"
const VALUE_RE_FLOAT := "^[+-]?([0-9]+\\.[0-9]*|\\.[0-9]+)$"


func _initialize() -> void:
	var args := OS.get_cmdline_user_args()
	var src := _arg_value(args, "--src", "")
	var out := _arg_value(args, "--out", "")
	var class_name_opt := _arg_value(args, "--class-name", "")
	var manifest_path := _arg_value(args, "--manifest", "")
	var check_only := args.has("--check")

	if src.is_empty() or out.is_empty():
		print("用法错误：必须提供 --src 与 --out")
		quit(1)
		return

	var mapping: Dictionary = {}
	if not manifest_path.is_empty() and FileAccess.file_exists(manifest_path):
		var j := JSON.new()
		if j.parse(FileAccess.get_file_as_string(manifest_path)) == OK and j.data is Dictionary:
			mapping = j.data
	if mapping.is_empty():
		var dir := DirAccess.open(src)
		if dir == null:
			print("找不到 CSV 源目录：", src)
			quit(1)
			return
		var files := dir.get_files()
		files.sort()
		for f in files:
			var fname := str(f)
			if fname.to_lower().ends_with(".csv"):
				mapping[_ident(fname.get_basename()).to_upper()] = fname

	var tables := {}
	var keys_sorted := mapping.keys()
	keys_sorted.sort()
	for k in keys_sorted:
		var fname := str(mapping[k])
		var full := src.path_join(fname)
		if not FileAccess.file_exists(full):
			print("缺少 CSV 文件：", full)
			quit(1)
			return
		tables[_ident(str(k)).to_upper()] = _parse_table(full)

	var text := _render_gdscript(tables, class_name_opt)
	if check_only:
		if not FileAccess.file_exists(out):
			print("[gen_era_data] CHECK FAIL：产物不存在 -> ", out)
			quit(1)
			return
		var cur := FileAccess.get_file_as_string(out)
		# 忽略换行符差异比较
		if cur.replace("\r\n", "\n") != text.replace("\r\n", "\n"):
			print("[gen_era_data] CHECK FAIL：CSV 已变动，需重新生成 -> ", out)
			quit(1)
			return
		print("[gen_era_data] CHECK OK：", out)
		quit(0)
		return

	DirAccess.make_dir_recursive_absolute(out.get_base_dir())
	var fw := FileAccess.open(out, FileAccess.WRITE)
	if fw == null:
		print("写入失败：", out)
		quit(1)
		return
	fw.store_string(text)
	fw.close()
	print("[gen_era_data] 已生成 ", tables.size(), " 张表 -> ", out)
	quit(0)


static func _arg_value(args: PackedStringArray, flag: String, default_v: String) -> String:
	for i in args.size():
		if args[i] == flag and i + 1 < args.size():
			return args[i + 1]
	return default_v


static func _ident(s: String) -> String:
	var out := ""
	for i in s.length():
		var c := s.unicode_at(i)
		if (c >= 65 and c <= 90) or (c >= 97 and c <= 122) or (c >= 48 and c <= 57 and i > 0) or c == 95 or c > 0x2e80:
			out += s[i]
		else:
			out += "_"
	if out.is_empty():
		out = "T"
	if out[0].unicode_at(0) >= 48 and out[0].unicode_at(0) <= 57:
		out = "T_" + out
	return out


static func _parse_table(csv_path: String) -> Dictionary:
	var text := FileAccess.get_file_as_string(csv_path)
	var rows := parse_csv(text)
	if rows.is_empty():
		return {"has_id": false, "order": [], "data": [], "map": {}}
	var headers: Array = rows[0]
	var has_id := false
	for h in headers:
		if str(h).strip_edges() == "id":
			has_id = true
			break
	var dict_rows: Array = []
	for r in range(1, rows.size()):
		var row: Array = rows[r]
		if row.size() == 0 or (row.size() == 1 and str(row[0]).strip_edges().is_empty()):
			continue
		var d := {}
		for c in headers.size():
			var key := str(headers[c]).strip_edges()
			if key.is_empty():
				continue
			d[key] = parse_value(str(row[c]) if c < row.size() else "")
		dict_rows.append(d)
	return {"has_id": has_id, "rows": dict_rows}


static func _render_gdscript(tables: Dictionary, class_name_opt: String) -> String:
	var lines: PackedStringArray = []
	lines.append("# 由 tools/gen_era_data.gd 自动生成，请勿手改。改数值请编辑 CSV 后重新运行生成命令。")
	if not class_name_opt.is_empty():
		lines.append("class_name " + class_name_opt)
	lines.append("extends RefCounted")
	lines.append("")
	lines.append("static func get_table(table_name: String) -> Variant:")
	lines.append("\tmatch table_name:")
	var tnames := tables.keys()
	tnames.sort()
	for t in tnames:
		lines.append("\t\t\"%s\": return %s" % [str(t), str(t)])
	lines.append("\treturn null")
	lines.append("")
	lines.append("static func row(table_name: String, id: String) -> Dictionary:")
	lines.append("\tvar t: Variant = get_table(table_name)")
	lines.append("\tif t is Dictionary:")
	lines.append("\t\tvar v: Variant = (t as Dictionary).get(id, {})")
	lines.append("\t\treturn v if v is Dictionary else {}")
	lines.append("\treturn {}")
	lines.append("")

	for t in tnames:
		var info: Dictionary = tables[t]
		lines.append("const %s = {" % t)
		var order_ids: Array = []
		if info.get("has_id", false):
			for row_v in info["rows"]:
				var row: Dictionary = row_v
				var key_s := str(row.get("id", "")).json_escape()
				order_ids.append(str(row.get("id", "")))
				lines.append("\t\"%s\": %s," % [key_s, _dict_literal(row)])
		lines.append("}")
		if info.get("has_id", false):
			lines.append("const %s_ORDER := [%s]" % [t, _str_array_literal(order_ids)])
		elif info.get("has_id", false) == false:
			lines.append("const %s_LIST = %s" % [t, _array_literal(info["rows"])])
		lines.append("")
	return "\n".join(lines) + "\n"


static func _dict_literal(d: Dictionary) -> String:
	var parts: PackedStringArray = []
	for k in d.keys():
		parts.append("\"%s\": %s" % [str(k).json_escape(), _value_literal(d[k])])
	return "{ " + ", ".join(parts) + " }"


static func _array_literal(arr: Array) -> String:
	var parts: PackedStringArray = []
	for v in arr:
		parts.append(_value_literal(v))
	return "[" + ", ".join(parts) + "]"


static func _str_array_literal(arr: Array) -> String:
	var parts: PackedStringArray = []
	for v in arr:
		parts.append("\"%s\"" % str(v).json_escape())
	return ", ".join(parts)


static func _value_literal(v: Variant) -> String:
	if v is int:
		return str(v)
	if v is float:
		return str(v)
	if v is bool:
		return "true" if v else "false"
	return "\"%s\"" % str(v).json_escape()


static func parse_value(s: String) -> Variant:
	var t := s.strip_edges()
	if t == "true":
		return true
	if t == "false":
		return false
	var ri := RegEx.new()
	ri.compile(VALUE_RE_INT)
	if ri.search(t) != null:
		return int(t)
	var rf := RegEx.new()
	rf.compile(VALUE_RE_FLOAT)
	if rf.search(t) != null:
		return float(t)
	return t


## 符合 RFC4180 基本约定的 CSV 解析（支持引号内逗号、双引号转义、跨行字段）
static func parse_csv(text: String) -> Array:
	return _parse_csv_indexed(text.replace("\r\n", "\n").replace("\r", "\n"))


static func _parse_csv_indexed(s: String) -> Array:
	var rows: Array = []
	var row: Array = []
	var field := ""
	var in_q := false
	var i := 0
	var n := s.length()
	while i < n:
		var ch := s[i]
		if in_q:
			if ch == "\"":
				if i + 1 < n and s[i + 1] == "\"":
					field += "\""
					i += 2
					continue
				else:
					in_q = false
			else:
				field += ch
		else:
			if ch == "\"" and field.is_empty():
				in_q = true
			elif ch == ",":
				row.append(field)
				field = ""
			elif ch == "\n":
				row.append(field)
				rows.append(row)
				row = []
				field = ""
			else:
				field += ch
		i += 1
	if not field.is_empty() or not row.is_empty():
		row.append(field)
		rows.append(row)
	return rows
