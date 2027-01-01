class_name EraPhase
extends RefCounted

## 玩法/菜单阶段基类。每个阶段都是路由栈上的一个节点，自身状态通过 get_phase_state 导出。
## 菜单与按钮交互优先走 on_action + render_requested（事件驱动、天然可序列化）；
## 如需在 enter 里 await 子交互，await 醒来后必须检查 ctx.phases.is_epoch_valid(my_epoch)。

signal render_requested(view_model: Dictionary)

var phase_id: String = ""
var ctx = null
var args: Dictionary = {}


func enter(p_args: Dictionary = {}) -> void:
	args = p_args.duplicate(true)
	_on_enter()


func _on_enter() -> void:
	pass


func exit_phase() -> void:
	pass


func on_action(action_id: Variant) -> void:
	pass


func refresh() -> void:
	emit_signal("render_requested", build_view_model())


## 返回给 UI 的视图模型：{ "title": String, "text": String, "blocks": Array[Dictionary] }
func build_view_model() -> Dictionary:
	return {"title": phase_id, "text": "", "blocks": []}


func get_phase_state() -> Dictionary:
	return {"args": args.duplicate(true)}


func restore_phase_state(data: Dictionary) -> void:
	args = (data.get("args", {}) as Dictionary).duplicate(true)
	_on_enter()
