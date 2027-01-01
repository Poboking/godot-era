extends EraPhase

## 测试用阶段：验证 args 之外自定义字段的可序列化恢复与 on_action。

func build_view_model() -> Dictionary:
	return {"title": "test:" + phase_id, "blocks": []}


func get_phase_state() -> Dictionary:
	var d := super.get_phase_state()
	d["marker"] = args.get("page", 0) * 10
	return d


func on_action(action_id: Variant) -> void:
	if str(action_id) == "page_up":
		args["page"] = int(args.get("page", 0)) + 1
