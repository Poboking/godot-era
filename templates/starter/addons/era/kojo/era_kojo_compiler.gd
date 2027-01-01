@tool
class_name EraKojoCompiler
extends RefCounted

## .erakojo 编译器：文本 -> EraKojoResource（lines 字典 + labels 寻址表）。
## 语法（井号开头为整行注释）：
##   @label start
##   蕾米莉亚(微笑)：早上好，钱还剩 {{ money }}。   # 支持中英文冒号；括号表情可省
##   （旁白）：今天是个好日子。                     # 或省略角色名直接写旁白
##   @choice "去训练" -> train
##   @choice "送她礼物" -> gift if money >= 100
##   @set money = money - 50     @add money, -10     @let step = step + 1
##   @if money >= 0 -> rich | poor
##   @call func_name, 参数1, "参数2"
##   @bg room_day    @bgm morning    @se click      # 表现层状态，随游标一起存档
##   @jump start     @end


static func compile_string(text: String, script_id: String = "") -> Dictionary:
	var errors: Array = []
	var entries: Array = []  # {raw:String, line_no:int}
	var pending_labels: Array = []  # {name:String, entry_index:int}
	var labels: Dictionary = {}
	var script_meta: Dictionary = {}
	var raw_lines := text.replace("\r\n", "\n").replace("\r", "\n").split("\n")

	for i in raw_lines.size():
		var raw := (raw_lines[i] as String).strip_edges()
		var line_no := i + 1
		if raw.is_empty() or raw.begins_with("#"):
			continue
		if raw.begins_with("@"):
			var cmd := raw.substr(1)
			if cmd == "meta" or cmd.begins_with("meta "):
				var body := cmd.substr(4).strip_edges()
				var eq := body.find("=")
				if eq > 0:
					script_meta[body.substr(0, eq).strip_edges()] = body.substr(eq + 1).strip_edges().trim_prefix("\"").trim_suffix("\"")
				continue
			if cmd == "label" or cmd.begins_with("label ") or cmd.begins_with("label\t"):
				var lname := cmd.substr(5).strip_edges()
				if lname.is_empty():
					errors.append("第 %d 行：@label 缺少名称" % line_no)
					continue
				if labels.has(lname) or _has_pending(pending_labels, lname):
					errors.append("第 %d 行：标签重复定义 '%s'" % [line_no, lname])
					continue
				pending_labels.append({"name": lname, "entry_index": entries.size()})
				continue
		entries.append({"raw": raw, "line_no": line_no})

	# 建立标签到行 ID 的映射（每个 entry 对应 L1..Ln，末尾标签映射到 ""）
	for pl in pending_labels:
		var idx: int = pl["entry_index"]
		labels[pl["name"]] = ("L%d" % (idx + 1)) if idx < entries.size() else ""

	var res := EraKojoResource.new()
	res.script_id = script_id
	res.labels = labels
	res.script_meta = script_meta
	res.lines = {}

	for i in entries.size():
		var lid := "L%d" % (i + 1)
		if i == 0:
			res.first_line = lid
		var next_id := ("L%d" % (i + 2)) if (i + 1) < entries.size() else ""
		var raw: String = entries[i]["raw"]
		var line_no: int = entries[i]["line_no"]
		var parsed := _compile_entry(raw, next_id, line_no)
		if parsed.has("error"):
			errors.append("第 %d 行：%s" % [line_no, parsed["error"]])
			# 仍占位一条安全结束行，保证游标链不断裂
			parsed = {"kind": "end", "next": ""}
		res.lines[lid] = parsed

	# 编译期检查所有跳转目标必须存在（closed-world 标签检查）
	for lid in res.lines.keys():
		var line: Dictionary = res.lines[lid]
		match str(line.get("kind", "")):
			"jump":
				_check_target(str(line["to"]), labels, res.lines, errors, "跳转目标")
			"branch":
				_check_target(str(line["to_true"]), labels, res.lines, errors, "分支目标")
				_check_target(str(line["to_false"]), labels, res.lines, errors, "分支目标")
			"choice":
				for opt in line["options"]:
					_check_target(str(opt["to"]), labels, res.lines, errors, "选项跳转目标")

	merge_consecutive_choices(res)
	return {"ok": errors.is_empty(), "resource": res, "errors": errors}


static func load_compiled(path: String, script_id: String = "") -> EraKojoResource:
	# 优先走 Godot 导入管线生成的资源；未跑编辑器导入或无 .import 映射时直接读文本编译
	if ResourceLoader.exists(path):
		var loaded := ResourceLoader.load(path)
		if loaded is EraKojoResource:
			return loaded
	if FileAccess.file_exists(path):
		var text := FileAccess.get_file_as_string(path)
		var sid := script_id if not script_id.is_empty() else path.get_file().get_basename()
		var result := compile_string(text, sid)
		if result["ok"]:
			return result["resource"]
		push_error("加载口上脚本失败 %s: %s" % [path, str(result["errors"])])
	return null


static func _has_pending(list: Array, name_s: String) -> bool:
	for item in list:
		if item["name"] == name_s:
			return true
	return false


static func _check_target(target: String, labels: Dictionary, lines: Dictionary, errors: Array, label_cn: String) -> void:
	if target.is_empty():
		errors.append("%s 为空（目标标签解析异常）" % label_cn)
		return
	if labels.has(target) or lines.has(target):
		return
	errors.append("%s不存在：'%s'（可选写法 -> 标签名）" % [label_cn, target])


static func resolve_label(res: EraKojoResource, target: String) -> String:
	if target.is_empty():
		return ""
	if res.labels.has(target):
		return str(res.labels[target])
	if res.lines.has(target):
		return target
	return ""


static func _compile_entry(raw: String, next_id: String, line_no: int) -> Dictionary:
	if not raw.begins_with("@"):
		return _compile_dialogue(raw, next_id)

	var sp := raw.find(" ")
	var tab_sp := raw.find("\t")
	if sp < 0 or (tab_sp >= 0 and tab_sp < sp):
		sp = tab_sp
	var head := raw.substr(1) if sp < 0 else raw.substr(1, sp - 1)
	var rest := "" if sp < 0 else raw.substr(sp + 1).strip_edges()
	head = head.to_lower()

	match head:
		"end":
			return {"kind": "end", "next": ""}
		"jump":
			if rest.is_empty():
				return {"error": "@jump 后必须跟目标标签"}
			return {"kind": "jump", "to": rest, "next": next_id}
		"branch", "if":
			var arrow := rest.find("->")
			if arrow < 0:
				return {"error": "@%s 语法应为 @%s 条件 -> 真标签 | 假标签" % [head, head]}
			var cond := rest.substr(0, arrow).strip_edges()
			var branches := rest.substr(arrow + 2).split("|")
			if cond.is_empty() or branches.size() != 2:
				return {"error": "@%s 必须提供条件以及 '|' 分隔的真/假两个标签" % head}
			var t_true := branches[0].strip_edges()
			var t_false := branches[1].strip_edges()
			if t_true.is_empty() or t_false.is_empty():
				return {"error": "@%s 的真/假目标标签不能为空（如不需要假分支可跳到汇合标签）" % head}
			return {"kind": "branch", "cond": cond, "to_true": t_true, "to_false": t_false, "next": next_id}
		"choice":
			return _compile_choice(rest, next_id)
		"set", "let":
			var eq := _find_top_level_char(rest, "=")
			if eq <= 0:
				return {"error": "@%s 语法应为 @%s 目标 = 表达式" % [head, head]}
			var key := rest.substr(0, eq).strip_edges()
			var expr_s := rest.substr(eq + 1).strip_edges()
			if key.is_empty() or expr_s.is_empty():
				return {"error": "@%s 的目标或表达式不能为空" % head}
			if head == "let" and not key.begins_with("local."):
				key = "local." + key
			return {"kind": "set", "target": key, "expr": expr_s, "next": next_id}
		"add":
			var parts := split_top_level(rest, ",")
			if parts.size() != 2:
				return {"error": "@add 语法应为 @add 目标, 数值表达式"}
			var t_key := str(parts[0]).strip_edges()
			var delta_s := str(parts[1]).strip_edges()
			if t_key.is_empty() or delta_s.is_empty():
				return {"error": "@add 的目标或数值不能为空"}
			return {"kind": "add", "target": t_key, "expr": delta_s, "next": next_id}
		"call":
			var parts_c := split_top_level(rest, ",")
			if parts_c.is_empty() or parts_c[0].strip_edges().is_empty():
				return {"error": "@call 缺少函数名"}
			var fn_name := str(parts_c[0]).strip_edges()
			var arg_exprs: Array = []
			for j in range(1, parts_c.size()):
				var a := str(parts_c[j]).strip_edges()
				if not a.is_empty():
					arg_exprs.append(a)
			return {"kind": "call", "fn": fn_name, "args": arg_exprs, "next": next_id}
		"bg", "bgm", "se":
			if rest.is_empty():
				return {"error": "@%s 参数不能为空" % head}
			return {"kind": head, "value": _unquote(rest), "next": next_id}
		"expr", "stage":
			if rest.is_empty():
				return {"error": "@%s 参数不能为空" % head}
			return {"kind": "stage", "value": rest, "next": next_id}
		_:
			return {"error": "未知指令 @%s" % head}


static func _compile_choice(rest: String, next_id: String) -> Dictionary:
	# 支持：@choice "文本" -> 标签 [if 条件]
	var trimmed := rest.strip_edges()
	if not (trimmed.begins_with("\"") or trimmed.begins_with("'")):
		return {"error": "@choice 选项文本需用英文双引号包裹，如 @choice \"去训练\" -> train"}
	var quote_char := trimmed.left(1)
	var close_idx := -1
	var i := 1
	while i < trimmed.length():
		var ch := trimmed[i]
		if ch == "\\":
			i += 2
			continue
		if ch == quote_char:
			close_idx = i
			break
		i += 1
	if close_idx < 0:
		return {"error": "@choice 选项文本引号未闭合"}
	var text_part := trimmed.substr(0, close_idx + 1)
	var tail := trimmed.substr(close_idx + 1).strip_edges()
	var arrow := tail.find("->")
	if arrow < 0:
		return {"error": "@choice 缺少 '-> 目标标签'"}
	var to_part := tail.substr(arrow + 2).strip_edges()
	var cond_part := ""
	var if_idx := _find_if_keyword(to_part)
	if if_idx >= 0:
		cond_part = to_part.substr(if_idx + 2).strip_edges()
		to_part = to_part.substr(0, if_idx).strip_edges()
	if to_part.is_empty():
		return {"error": "@choice 的目标标签不能为空"}
	var opt := {"text": _unquote(text_part), "to": to_part}
	if not cond_part.is_empty():
		opt["cond"] = cond_part
	return {"kind": "choice", "options": [opt], "merge": true, "next": next_id}


static func _find_if_keyword(s: String) -> int:
	# 查找不在引号内、前面是空白且后随空白或末尾的独立 if
	var in_q := false
	var i := 0
	while i < s.length():
		if s[i] == "\"":
			in_q = not in_q
		if not in_q and i + 2 <= s.length() and s.substr(i, 2) == "if":
			var prev_ok := i == 0 or s[i - 1] == " " or s[i - 1] == "\t"
			var next_ok := i + 2 == s.length() or s[i + 2] == " " or s[i + 2] == "\t"
			if prev_ok and next_ok:
				return i
		i += 1
	return -1


static func merge_consecutive_choices(res: EraKojoResource) -> void:
	# 将连续的多行 @choice 合并为一个多选交互块（以最后一行的 next 为后备退出点）
	for lid in res.lines.keys():
		var line: Dictionary = res.lines[lid]
		if str(line.get("kind", "")) == "choice":
			var nxt := str(line.get("next", ""))
			while not nxt.is_empty() and res.lines.has(nxt):
				var nline: Dictionary = res.lines[nxt]
				if str(nline.get("kind", "")) == "choice":
					var nopts: Array = nline["options"]
					for o in nopts:
						(line["options"] as Array).append(o)
					var nn := str(nline.get("next", ""))
					line["next"] = nn
					nxt = nn
				else:
					break


static func _compile_dialogue(raw: String, next_id: String) -> Dictionary:
	var speaker := ""
	var face := ""
	var text_s := raw
	# 纯括号行视为旁白，如 （她点了点头）
	if raw.begins_with("（") or raw.begins_with("("):
		if raw.ends_with("）") or raw.ends_with(")") or raw.find("）") > 0 or raw.find(")") > 0:
			# 仅当没有显式说话人分隔时按纯旁白处理
			var test_colon := raw.find("：")
			var ascii_colon := raw.find(":")
			if test_colon < 0 and ascii_colon < 0:
				return {"kind": "say", "speaker": "", "face": "", "text": raw, "next": next_id}
	var colon_full := raw.find("：")
	var colon_half := raw.find(":")
	var colon := -1
	if colon_full >= 0 and colon_half >= 0:
		colon = mini(colon_full, colon_half)
	else:
		colon = maxi(colon_full, colon_half)
	if colon > 0:
		var head := raw.substr(0, colon).strip_edges()
		# 防止把条件式 URL 之类误判；要求说话人头不含空格过长文本（<= 24 字）
		if head.length() <= 24 and not head.contains(" "):
			var lp := head.find("(")
			var lfp := head.find("（")
			if lp < 0 or (lfp >= 0 and lfp < lp):
				lp = lfp
			if lp >= 0:
				var close_pos := head.find(")", lp)
				if close_pos < 0:
					close_pos = head.find("）", lp)
				if close_pos >= 0:
					face = head.substr(lp + 1, close_pos - lp - 1).strip_edges()
					speaker = head.substr(0, lp).strip_edges()
				else:
					speaker = head
			else:
				speaker = head
			text_s = raw.substr(colon + 1).strip_edges()
	return {"kind": "say", "speaker": speaker, "face": face, "text": text_s, "next": next_id}


static func _unquote(s: String) -> String:
	var t := s.strip_edges()
	if t.length() >= 2:
		var f := t.left(1)
		var l := t.right(1)
		if (f == "\"" and l == "\"") or (f == "'" and l == "'"):
			t = t.substr(1, t.length() - 2)
	return t.replace("\\\"", "\"").replace("\\n", "\n").replace("\\t", "\t")


static func split_top_level(s: String, sep: String) -> Array:
	var out: Array = []
	var buf := ""
	var in_q := ""
	var depth := 0
	for i in s.length():
		var ch := s[i]
		if not in_q.is_empty():
			buf += ch
			if ch == in_q and (i == 0 or s[i - 1] != "\\"):
				in_q = ""
		else:
			if ch == "\"" or ch == "'":
				in_q = ch
				buf += ch
			elif ch == "(" or ch == "[" or ch == "{":
				depth += 1
				buf += ch
			elif ch == ")" or ch == "]" or ch == "}":
				depth = maxi(0, depth - 1)
				buf += ch
			elif ch == sep and depth == 0:
				out.append(buf)
				buf = ""
			else:
				buf += ch
	out.append(buf)
	return out


static func _find_top_level_char(s: String, ch_target: String) -> int:
	var in_q := ""
	for i in s.length():
		var ch := s[i]
		if not in_q.is_empty():
			if ch == in_q and s[i - 1] != "\\":
				in_q = ""
		else:
			if ch == "\"" or ch == "'":
				in_q = ch
			elif ch == ch_target:
				return i
	return -1
