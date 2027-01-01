extends EraPhase

var last_feedback: String = ""


func build_view_model() -> Dictionary:
	var blocks: Array = []
	for i in range(1, 4):
		blocks.append({
			"type": "row",
			"items": [
				{"type": "button", "id": "save:" + str(i), "content": "保存到 %d 号档" % i},
				{"type": "button", "id": "load:" + str(i), "content": "读取 %d 号档" % i},
			],
		})
	blocks.append({"type": "button", "id": "back", "content": "返回"})
	var txt := "存读档保留：角色数值、全局经费、日期时段、RNG 随机种子状态、当前所有子界面（含商店页码）以及正在播放的口上游标。"
	if not last_feedback.is_empty():
		txt += "\n" + last_feedback
	return {"title": "存档 / 读档", "text": txt, "blocks": blocks}


func on_action(action_id: Variant) -> void:
	var id_s := str(action_id)
	if id_s == "back":
		ctx.phases.pop()
		return
	if id_s.begins_with("save:"):
		var slot := id_s.substr(5)
		if ctx.services.get("save_game") is Callable:
			var cb: Callable = ctx.services["save_game"]
			last_feedback = "已写入 %s 号存档。" % slot if bool(cb.call(slot)) else "存档失败。"
		refresh()
	elif id_s.begins_with("load:"):
		var slot := id_s.substr(5)
		if ctx.services.get("load_game") is Callable:
			var cb: Callable = ctx.services["load_game"]
			if not bool(cb.call(slot)):
				last_feedback = "未找到 %s 号存档，或存档损坏。" % slot
				refresh()
