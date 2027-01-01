class_name EraKojoPlayer
extends RefCounted

## 游标式口上播放器：非交互指令（赋值/调用/跳转/分支/表现状态）在步进间隙同步执行，
## 停在 say 或 choice 行并把 cursor 指向该行。存档只需保存 cursor + locals + presentation，
## 读档直接重现该行而不重放任何 @set / @call 副作用，实现任意一行精确恢复。

signal say_requested(line: Dictionary)
signal choices_requested(options: Array)
signal presentation_updated(presentation: Dictionary)
signal script_finished
signal error_occurred(message: String, cursor: String)

const MAX_INTERNAL_STEPS := 5000

var res: EraKojoResource = null
var ctx = null
## 口上局部变量（local.xxx），随存档保存
var locals: Dictionary = {}
## 表现层快照（bg / bgm / speaker / face / stage），随存档保存
var presentation: Dictionary = {}
## 当前交互游标（"" 表示脚本已结束）
var cursor: String = ""
## 外部可调用的口上函数表：函数名(String) -> Callable
var functions: Dictionary = {}

var _active_options: Array = []
var _running: bool = false
## 可选外部常量/变量绑定（在表达式中直接以键名引用）
var extra_bindings: Dictionary = {}


func _init(p_ctx = null) -> void:
	ctx = p_ctx


func register_function(fn_name: String, cb: Callable) -> void:
	functions[fn_name] = cb


func is_running() -> bool:
	return _running


func is_waiting_choice() -> bool:
	return not _active_options.is_empty()


func start(p_res: EraKojoResource, entry_label: String = "") -> bool:
	if p_res == null:
		error_occurred.emit("start: EraKojoResource 为空", "")
		return false
	res = p_res
	locals = {}
	presentation = {}
	_active_options = []
	_running = true
	var start_id := str(res.labels.get(entry_label, "")) if not entry_label.is_empty() else res.first_line
	if start_id.is_empty():
		finish()
		return true
	_run_to_interactive(start_id)
	return true


func start_label(label_name: String) -> bool:
	if res == null:
		return false
	if not res.labels.has(label_name):
		error_occurred.emit("口上标签不存在：%s" % label_name, cursor)
		return false
	_active_options = []
	_running = true
	_run_to_interactive(str(res.labels[label_name]))
	return true


func advance() -> bool:
	if not _running or res == null or cursor.is_empty():
		return false
	var line: Dictionary = res.lines.get(cursor, {})
	if str(line.get("kind", "")) != "say":
		return false
	var next_id := str(line.get("next", ""))
	_active_options = []
	_run_to_interactive(next_id)
	return true


func choose(option_index: int) -> bool:
	if not _running or res == null or cursor.is_empty():
		return false
	if option_index < 0 or option_index >= _active_options.size():
		return false
	var opt: Dictionary = _active_options[option_index]
	_active_options = []
	var to_target := str(opt.get("to", ""))
	_run_to_interactive(EraKojoCompiler.resolve_label(res, to_target))
	return true


## 静默复位（读档/切场景用）：不触发 script_finished，避免误执行正常结束回调
func reset() -> void:
	_running = false
	_active_options = []
	cursor = ""
	presentation = {}
	locals = {}


func finish() -> void:
	_running = false
	_active_options = []
	cursor = ""
	script_finished.emit()


func _run_to_interactive(start_id: String) -> void:
	var cur := start_id
	var steps := 0
	while true:
		steps += 1
		if steps > MAX_INTERNAL_STEPS:
			_running = false
			_active_options = []
			error_occurred.emit("非交互指令循环超限（疑似死循环跳转），已安全终止脚本", cursor)
			return
		if cur.is_empty() or not res.lines.has(cur):
			finish()
			return
		cursor = cur
		var line: Dictionary = res.lines[cur]
		var kind := str(line.get("kind", ""))
		match kind:
			"say":
				presentation["speaker"] = line.get("speaker", "")
				presentation["face"] = line.get("face", "")
				_active_options = []
				var payload := {
					"cursor": cur,
					"speaker": str(line.get("speaker", "")),
					"face": str(line.get("face", "")),
					"raw_text": str(line.get("text", "")),
					"text": EraExpression.interpolate(str(line.get("text", "")), _bindings()),
				}
				say_requested.emit(payload)
				presentation_updated.emit(presentation.duplicate(true))
				return
			"choice":
				_active_options = _filter_options(line["options"])
				if _active_options.is_empty():
					# 所有选项都不满足条件时按后备 next 继续，避免卡死在空菜单
					cur = str(line.get("next", ""))
					continue
				_emit_choices()
				return
			"branch":
				var ok := EraExpression.eval_bool(str(line["cond"]), _bindings())
				if ok:
					cur = EraKojoCompiler.resolve_label(res, str(line["to_true"]))
				else:
					cur = EraKojoCompiler.resolve_label(res, str(line["to_false"]))
			"jump":
				cur = EraKojoCompiler.resolve_label(res, str(line["to"]))
			"set":
				_apply_value(str(line["target"]), EraExpression.eval_code(str(line["expr"]), _bindings()))
				cur = str(line.get("next", ""))
			"add":
				_apply_add(str(line["target"]), float(EraExpression.eval_code(str(line["expr"]), _bindings())))
				cur = str(line.get("next", ""))
			"call":
				_do_call(str(line["fn"]), line["args"])
				cur = str(line.get("next", ""))
			"bg", "bgm", "se":
				presentation[kind] = line["value"]
				presentation_updated.emit(presentation.duplicate(true))
				cur = str(line.get("next", ""))
			"stage":
				presentation["stage"] = EraExpression.interpolate(str(line["value"]), _bindings())
				presentation_updated.emit(presentation.duplicate(true))
				cur = str(line.get("next", ""))
			_:
				finish()
				return


func _filter_options(opts_in: Array) -> Array:
	var out: Array = []
	for o in opts_in:
		var opt: Dictionary = o
		if opt.has("cond"):
			if not EraExpression.eval_bool(str(opt["cond"]), _bindings()):
				continue
		var txt := EraExpression.interpolate(str(opt["text"]), _bindings())
		out.append({"text": txt, "to": str(opt["to"]), "raw_to": str(opt["to"])})
	return out


func _emit_choices() -> void:
	choices_requested.emit(_active_options.duplicate(true))


func _bindings() -> Dictionary:
	var b: Dictionary = {
		"ctx": ctx,
		"state": ctx.game if ctx != null else null,
		"target": target_char,
		"local": locals,
	}
	# 把合法标识符形式的全局变量直接注入为表达式变量名（如 money >= 100）
	if ctx != null:
		for k in ctx.game.vars.keys():
			var key_s := str(k)
			if _is_identifier(key_s):
				b[key_s] = ctx.game.vars[k]
	# 当前互动角色（target_char）的 param 桶数值可直接在表达式里按字段名引用，如 affection >= 30
	if target_char is EraCharacter:
		var param_dict: Dictionary = (target_char as EraCharacter).fields.get("param", {})
		for pk in param_dict.keys():
			if _is_identifier(str(pk)) and not b.has(str(pk)):
				b[str(pk)] = param_dict[pk]
	# 也允许表达式中通过 current 访问互动对象
	b["current"] = b.get("target", current_char)
	for k in extra_bindings.keys():
		if _is_identifier(str(k)):
			b[str(k)] = extra_bindings[k]
	return b


var target_char = null  # EraCharacter：剧情里「当前说话/互动对象」的默认绑定
var current_char = null # EraCharacter：场景主视角角色（可选）


static func _is_identifier(s: String) -> bool:
	if s.is_empty():
		return false
	var first_code := s.unicode_at(0)
	if not (s[0] == "_" or (first_code >= 65 and first_code <= 90) or (first_code >= 97 and first_code <= 122) or first_code > 0x2e80):
		return false
	for i in range(1, s.length()):
		var code := s.unicode_at(i)
		if s[i] == "_":
			continue
		if code >= 48 and code <= 57:
			continue
		if code >= 65 and code <= 90:
			continue
		if code >= 97 and code <= 122:
			continue
		if code > 0x2e80:
			continue
		return false
	return true


func _apply_value(target_path: String, value: Variant) -> void:
	if target_path.begins_with("local."):
		locals[target_path.substr(6)] = value
		return
	if target_path.begins_with("var."):
		if ctx != null:
			ctx.game.set_var(target_path.substr(4), value)
		return
	if target_path.begins_with("clock."):
		if ctx != null:
			ctx.game.clock[target_path.substr(6)] = int(value)
			ctx.game.changed.emit()
		return
	if target_path.begins_with("target."):
		_set_char_field(target_char, target_path.substr(7), value)
		return
	if target_path.begins_with("char:"):
		var rest := target_path.substr(5)
		var dot := rest.find(".")
		if dot > 0 and ctx != null:
			var cid := rest.substr(0, dot)
			var ch = ctx.game.get_char(cid)
			_set_char_field(ch, rest.substr(dot + 1), value)
		return
	# 裸键名默认写全局变量
	if ctx != null:
		ctx.game.set_var(target_path, value)


func _apply_add(target_path: String, delta: float) -> void:
	if target_path.begins_with("local."):
		var lk := target_path.substr(6)
		locals[lk] = float(locals.get(lk, 0)) + delta
		return
	if target_path.begins_with("var."):
		if ctx != null:
			ctx.game.add_var(target_path.substr(4), delta)
		return
	if target_path.begins_with("target."):
		_add_char_field(target_char, target_path.substr(7), delta)
		return
	if target_path.begins_with("char:"):
		var rest := target_path.substr(5)
		var dot := rest.find(".")
		if dot > 0 and ctx != null:
			_add_char_field(ctx.game.get_char(rest.substr(0, dot)), rest.substr(dot + 1), delta)
		return
	if ctx != null:
		ctx.game.add_var(target_path, delta)


func _set_char_field(ch, bucket_and_key: String, value: Variant) -> void:
	if ch == null:
		return
	var dot := bucket_and_key.find(".")
	if dot < 0:
		# 形如 target.好感 默认写入 stat 桶
		ch.set_field("stat", bucket_and_key, value)
	else:
		ch.set_field(bucket_and_key.substr(0, dot), bucket_and_key.substr(dot + 1), value)


func _add_char_field(ch, bucket_and_key: String, delta: float) -> void:
	if ch == null:
		return
	var dot := bucket_and_key.find(".")
	if dot < 0:
		ch.add_field("stat", bucket_and_key, delta)
	else:
		ch.add_field(bucket_and_key.substr(0, dot), bucket_and_key.substr(dot + 1), delta)


func _do_call(fn_name: String, arg_exprs: Array) -> void:
	if not functions.has(fn_name):
		error_occurred.emit("口上 @call 函数未注册：%s" % fn_name, cursor)
		return
	var cb: Callable = functions[fn_name]
	var args: Array = []
	for a in arg_exprs:
		var s_arg := str(a).strip_edges()
		if s_arg.length() >= 2 and s_arg.left(1) == "\"" and s_arg.right(1) == "\"":
			args.append(EraKojoCompiler._unquote(s_arg))
		elif s_arg.is_valid_int():
			args.append(int(s_arg))
		elif s_arg.is_valid_float():
			args.append(float(s_arg))
		elif s_arg == "true" or s_arg == "false":
			args.append(s_arg == "true")
		else:
			args.append(EraExpression.eval_code(s_arg, _bindings()))
	cb.callv(args)


func save_state() -> Dictionary:
	var t_key := ""
	if target_char != null and ctx != null:
		for ck in ctx.game.characters.keys():
			if ctx.game.characters[ck] == target_char:
				t_key = str(ck)
				break
	return {
		"script_id": (res.script_id if res != null else ""),
		"running": _running,
		"cursor": cursor,
		"target_key": t_key,
		"locals": locals.duplicate(true),
		"presentation": presentation.duplicate(true),
	}


## 从存档游标精确恢复：不重放非交互指令副作用，只把当前停驻行（say 或 choice）重新呈现给 UI。
func restore_state(p_res: EraKojoResource, data: Dictionary) -> bool:
	res = p_res
	locals = (data.get("locals", {}) as Dictionary).duplicate(true)
	presentation = (data.get("presentation", {}) as Dictionary).duplicate(true)
	if ctx != null:
		target_char = ctx.game.get_char(str(data.get("target_key", "")))
	_active_options = []
	var saved_cursor := str(data.get("cursor", ""))
	if saved_cursor.is_empty() or not p_res.lines.has(saved_cursor):
		_running = false
		cursor = ""
		script_finished.emit()
		return true
	var line: Dictionary = p_res.lines[saved_cursor]
	var kind := str(line.get("kind", ""))
	_running = true
	cursor = saved_cursor
	presentation_updated.emit(presentation.duplicate(true))
	if kind == "say":
		say_requested.emit({
			"cursor": cursor,
			"speaker": str(line.get("speaker", "")),
			"face": str(line.get("face", "")),
			"raw_text": str(line.get("text", "")),
			"text": EraExpression.interpolate(str(line.get("text", "")), _bindings()),
		})
		return true
	if kind == "choice":
		_active_options = _filter_options(line["options"])
		_emit_choices()
		return true
	# 若外部快照指向了非交互行，则从该行继续向后步进一次至交互点（不回头重放）
	_run_to_interactive(saved_cursor)
	return true
