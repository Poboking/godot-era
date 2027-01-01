extends EraPhase

## 经典 Era 能力提升（ABLUP）：用角色持有能力点（JUEL 类比）升级能力等级，费用受 Mod 钩子调节。

const ABL_NAMES := ["学习", "运动", "料理"]

var last_feedback: String = ""


func _char() -> EraCharacter:
	return ctx.game.get_char(str(args.get("char_id", "")))


func _cost(level: int) -> int:
	return int(ctx.hooks.filter("ablup_cost", level * 6 + 4, {"char": _char()}))


func build_view_model() -> Dictionary:
	var ch := _char()
	if ch == null:
		return {"title": "角色不存在", "blocks": [{"type": "button", "id": "back", "content": "返回"}]}
	var lines: PackedStringArray = ["持有能力点：%d" % int(ch.num("base", "juel"))]
	var buttons: Array = []
	for name_s in ABL_NAMES:
		var lv := int(ch.num("abl", name_s))
		var cost := _cost(lv)
		lines.append("· %s：Lv.%d（升级需 %d 点）" % [name_s, lv, cost])
		buttons.append({
			"type": "button",
			"id": "up:" + name_s,
			"content": "升级 %s -> Lv.%d（-%d）" % [name_s, lv + 1, cost],
			"disabled": ch.num("base", "juel") < cost,
		})
	buttons.append({"type": "button", "id": "back", "content": "返回"})
	var txt := "\n".join(lines)
	if not last_feedback.is_empty():
		txt += "\n" + last_feedback
	return {"title": "ABLUP · " + ch.name, "text": txt, "blocks": buttons}


func on_action(action_id: Variant) -> void:
	var id_s := str(action_id)
	if id_s == "back":
		ctx.phases.pop()
		return
	if not id_s.begins_with("up:"):
		return
	var name_s := id_s.substr(3)
	var ch := _char()
	if ch == null:
		return
	var lv := int(ch.num("abl", name_s))
	var cost := _cost(lv)
	if ch.num("base", "juel") < cost:
		last_feedback = "能力点不足。"
		refresh()
		return
	ch.add_field("base", "juel", -cost)
	ch.set_field("abl", name_s, lv + 1)
	last_feedback = "能力提升！「%s」升到 Lv.%d。" % [name_s, lv + 1]
	refresh()
