class_name EraHookBus
extends RefCounted

## 钩子总线：Mod 与扩展的统一挂载点。
## - emit_event：纯通知广播
## - filter：链式变换值（价格、收益、动作列表等），回调签名 func(value, context) -> Variant（返回 null 表示不改）
## - can_run：否决权检查，任一回调显式返回 false 即中止并返回 false

var _handlers: Dictionary = {}
var _seq: int = 0


func register_hook(hook_name: String, cb: Callable, priority: int = 0, source: String = "") -> void:
	if not _handlers.has(hook_name):
		_handlers[hook_name] = []
	var list: Array = _handlers[hook_name]
	list.append({"cb": cb, "priority": priority, "order": _seq, "source": source})
	_seq += 1
	list.sort_custom(func(a: Dictionary, b: Dictionary) -> bool:
		if a["priority"] != b["priority"]:
			return int(a["priority"]) > int(b["priority"])
		return int(a["order"]) < int(b["order"])
	)


func unregister_source(source: String) -> int:
	if source.is_empty():
		return 0
	var removed := 0
	for k in _handlers.keys():
		var list: Array = _handlers[k]
		var before := list.size()
		for i in range(list.size() - 1, -1, -1):
			if str(list[i]["source"]) == source:
				list.remove_at(i)
		removed += before - list.size()
	return removed


func has_hook(hook_name: String) -> bool:
	return _handlers.has(hook_name) and not (_handlers[hook_name] as Array).is_empty()


func emit_event(hook_name: String, payload: Dictionary = {}) -> void:
	for h in _handlers.get(hook_name, []):
		var cb: Callable = h["cb"]
		cb.call(payload)


func filter(hook_name: String, value: Variant, context: Dictionary = {}) -> Variant:
	var current := value
	for h in _handlers.get(hook_name, []):
		var cb: Callable = h["cb"]
		var next_v: Variant = cb.call(current, context)
		if next_v != null:
			current = next_v
	return current


func can_run(hook_name: String, payload: Dictionary = {}) -> bool:
	for h in _handlers.get(hook_name, []):
		var cb: Callable = h["cb"]
		var r: Variant = cb.call(payload)
		if r is bool and r == false:
			return false
	return true
