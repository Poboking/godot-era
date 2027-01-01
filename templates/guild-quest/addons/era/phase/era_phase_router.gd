class_name EraPhaseRouter
extends RefCounted

## 阶段路由栈：负责注册、压栈/弹栈、以及读档时的游标式恢复。
## flow_epoch 是代际令牌：clear_stack / start / restore 会自增它，使所有旧协程自动失效退出。

signal phase_changed(current_phase, depth: int)
signal phase_completed(phase_id: String, result: Variant)

var flow_epoch: int = 1
var ctx = null
var stack: Array = []

var _registry: Dictionary = {}


func register_phase(phase_id: String, script: Script) -> void:
	_registry[phase_id] = script


func unregister_phase(phase_id: String) -> void:
	_registry.erase(phase_id)


func has_phase(phase_id: String) -> bool:
	return _registry.has(phase_id)


func current() -> EraPhase:
	if stack.is_empty():
		return null
	return stack.back() as EraPhase


func depth() -> int:
	return stack.size()


func is_epoch_valid(epoch: int) -> bool:
	return epoch == flow_epoch


func _create(phase_id: String) -> EraPhase:
	if not _registry.has(phase_id):
		push_error("EraPhaseRouter: unregistered phase '%s'" % phase_id)
		return null
	var script: Script = _registry[phase_id]
	var p: EraPhase = script.new()
	p.phase_id = phase_id
	p.ctx = ctx
	return p


func start(phase_id: String, p_args: Dictionary = {}) -> EraPhase:
	clear_stack()
	return push(phase_id, p_args)


func push(phase_id: String, p_args: Dictionary = {}) -> EraPhase:
	var p := _create(phase_id)
	if p == null:
		return null
	stack.append(p)
	p.enter(p_args)
	_emit_change()
	return p


func pop(result: Variant = null) -> bool:
	if stack.is_empty():
		return false
	var top: EraPhase = stack.pop_back()
	top.exit_phase()
	phase_completed.emit(top.phase_id, result)
	_emit_change()
	if current() != null:
		current().refresh()
	return true


func replace(phase_id: String, p_args: Dictionary = {}) -> EraPhase:
	if not stack.is_empty():
		var top: EraPhase = stack.pop_back()
		top.exit_phase()
	_emit_change()
	return push(phase_id, p_args)


func clear_stack() -> void:
	for i in range(stack.size() - 1, -1, -1):
		var p: EraPhase = stack[i]
		p.exit_phase()
	stack.clear()
	flow_epoch += 1
	_emit_change()


func complete(result: Variant = null) -> bool:
	return pop(result)


func serialize() -> Dictionary:
	var items: Array = []
	for p in stack:
		var phase: EraPhase = p
		items.append({"id": phase.phase_id, "state": phase.get_phase_state()})
	return {"stack": items}


## 读档恢复：清空当前栈并自增 flow_epoch（旧协程全部作废），按快照栈顺序重建阶段并恢复状态。
func restore(data: Dictionary) -> bool:
	clear_stack()
	var saved_stack: Array = data.get("stack", [])
	for entry_v in saved_stack:
		var entry: Dictionary = entry_v
		var id_str := str(entry.get("id", ""))
		if not _registry.has(id_str):
			push_warning("EraPhaseRouter: skipping unknown phase '%s' during restore" % id_str)
			continue
		var p := _create(id_str)
		if p == null:
			continue
		stack.append(p)
		p.restore_phase_state(entry.get("state", {}))
	_emit_change()
	return true


func _emit_change() -> void:
	phase_changed.emit(current(), stack.size())
