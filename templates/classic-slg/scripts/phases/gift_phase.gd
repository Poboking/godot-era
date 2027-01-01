extends EraPhase

var last_feedback: String = ""


func build_view_model() -> Dictionary:
	var ch: EraCharacter = ctx.game.get_char(str(args.get("char_id", "")))
	var bag: Dictionary = ctx.game.vars.get("bag", {})
	var buttons: Array = []
	var info: Array = []
	for row in ClubDb.list_items():
		var iid := str(row["id"])
		var count := int(bag.get(iid, 0))
		if count > 0:
			buttons.append({"type": "button", "id": "give:" + iid, "content": "赠送 %s ×%d" % [str(row["name"]), count]})
		info.append("%s：%d 个（单价 %d G）" % [str(row["name"]), count, int(row["price"])])
	buttons.append({"type": "button", "id": "shop", "content": "去商店采购"})
	buttons.append({"type": "button", "id": "back", "content": "返回"})
	var txt := "背包：\n" + "\n".join(info)
	if not last_feedback.is_empty():
		txt += "\n" + last_feedback
	return {"title": "赠送礼物给 " + (ch.name if ch != null else ""), "text": txt, "blocks": buttons}


func on_action(action_id: Variant) -> void:
	var id_s := str(action_id)
	if id_s == "back":
		ctx.phases.pop()
		return
	if id_s == "shop":
		ctx.phases.push("shop", {"page": 0})
		return
	if not id_s.begins_with("give:"):
		return
	var iid := id_s.substr(5)
	var bag: Dictionary = ctx.game.vars.get("bag", {})
	if int(bag.get(iid, 0)) <= 0:
		last_feedback = "背包里没有这个道具了。"
		refresh()
		return
	bag[iid] = int(bag[iid]) - 1
	ctx.game.set_var("bag", bag)
	var item := ClubDb.item_row(iid)
	var ch: EraCharacter = ctx.game.get_char(str(args.get("char_id", "")))
	if ch != null and not item.is_empty():
		ch.add_field("param", "affection", int(item["affection_effect"]), 0)
		ch.add_field("param", "energy", int(item["energy_effect"]), 0, ch.num("param", "max_energy"))
		last_feedback = "送给了 %s 一份「%s」，对方看起来很开心！好感 +%d。" % [ch.name, str(item["name"]), int(item["affection_effect"])]
	refresh()
