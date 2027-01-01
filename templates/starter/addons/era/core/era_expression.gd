class_name EraExpression
extends RefCounted

## 基于 Godot 内建 Expression 的缓存求值器（供口上条件、插值、指令表达式使用）。
## bindings 的键会作为输入变量名注入；同时内置注入 state(EraGameState)、target(EraCharacter)、ctx。

static var _cache: Dictionary = {}
static var last_error: String = ""


static func clear_cache() -> void:
	_cache.clear()


static func eval_code(code: String, bindings: Dictionary = {}) -> Variant:
	last_error = ""
	var expr_text := code.strip_edges()
	if expr_text.is_empty():
		return true
	if not _cache.has(expr_text):
		var names := PackedStringArray()
		for k in bindings.keys():
			names.append(str(k))
		var ex := Expression.new()
		var err := ex.parse(expr_text, names)
		if err != OK:
			last_error = "Expression parse error (%d): %s" % [err, ex.get_error_text()]
			_cache[expr_text] = null
			return null
		_cache[expr_text] = {"expr": ex, "names": names}
	elif _cache[expr_text] == null:
		return null

	var cached: Dictionary = _cache[expr_text]
	var ex: Expression = cached["expr"]
	var names: PackedStringArray = cached["names"]
	var args: Array = []
	for n in names:
		args.append(bindings.get(n, null))
	var value: Variant = ex.execute(args, null, false)
	if ex.has_execute_failed():
		last_error = "Expression execute failed: %s" % expr_text
		return null
	return value


static func eval_bool(code: String, bindings: Dictionary = {}) -> bool:
	var v: Variant = eval_code(code, bindings)
	if v == null:
		return false
	return bool(v)


## 替换文本中的 {{ 表达式 }} 插值
static func interpolate(text: String, bindings: Dictionary = {}) -> String:
	if not text.contains("{{"):
		return text
	var out := ""
	var rest := text
	var guard := 0
	while rest.contains("{{") and guard < 64:
		guard += 1
		var start := rest.find("{{")
		var end := rest.find("}}", start + 2)
		if end < 0:
			break
		out += rest.substr(0, start)
		var inner := rest.substr(start + 2, end - start - 2)
		var val: Variant = eval_code(inner, bindings)
		out += str(val) if val != null else ""
		rest = rest.substr(end + 2)
	out += rest
	return out
