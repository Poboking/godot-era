extends EraPhase

## 社团主页：显示日程、经费与角色状态，是所有子系统的汇合点。

const TURN_NAMES := ["早晨", "午后", "傍晚", "夜晚"]


func build_view_model() -> Dictionary:
	var turn: int = ctx.game.get_turn()
	var turn_name := str(TURN_NAMES[clampi(turn - 1, 0, TURN_NAMES.size() - 1)])
	var money := int(ctx.game.num_var("money"))
	var lines: PackedStringArray = []
	lines.append("社团经费：%d  G" % money)
	for cid_v in ctx.game.order:
		var ch: EraCharacter = ctx.game.get_char(str(cid_v))
		if ch != null:
			lines.append("%s（%s）：好感 %d · 心情 %d · 体力 %d/%d" % [
				ch.name, ch.title,
				int(ch.num("param", "affection")),
				int(ch.num("param", "mood")),
				int(ch.num("param", "energy")),
				int(ch.num("param", "max_energy")),
			])
	if ctx.game.get_mod_slice("summer_festival_pack", false).has("fest_note"):
		lines.append(str(ctx.game.get_mod_slice("summer_festival_pack", false)["fest_note"]))

	var char_buttons: Array = []
	for cid_v in ctx.game.order:
		var ch: EraCharacter = ctx.game.get_char(str(cid_v))
		if ch != null:
			char_buttons.append({"type": "button", "id": "char:" + str(cid_v), "content": "与%s互动 / 能力提升" % ch.name})

	var fest_enabled := ctx.services.get("mod_mgr") is EraModManager and (ctx.services["mod_mgr"] as EraModManager).is_enabled("summer_festival_pack")
	var blocks: Array = [
		{"type": "row", "items": char_buttons},
		{
			"type": "row",
			"items": [
				{"type": "button", "id": "rest", "content": "结束今天（恢复全员体力）", "accelerator": "r"},
				{"type": "button", "id": "save_load", "content": "存档 / 读档", "accelerator": "s"},
			],
		},
		{
			"type": "row",
			"items": [
				{"type": "button", "id": "toggle_mod", "content": ("关闭祭典 Mod" if fest_enabled else "启用祭典 Mod")},
			],
		},
	]
	return {"title": "第 %d 天 · %s" % [ctx.game.get_day(), turn_name], "text": "\n".join(lines), "blocks": blocks}


func on_action(action_id: Variant) -> void:
	var id_s := str(action_id)
	if id_s.begins_with("char:"):
		ctx.phases.push("char_hub", {"char_id": id_s.substr(5)})
		return
	match id_s:
		"rest":
			ctx.game.advance_turn(1)
			for cid_v in ctx.game.order:
				var ch: EraCharacter = ctx.game.get_char(str(cid_v))
				if ch != null:
					ch.add_field("param", "energy", 999, 0, ch.num("param", "max_energy"))
					ch.add_field("param", "mood", 5, 0, 100)
			ctx.hooks.emit_event("day_changed", {"day": ctx.game.get_day()})
		"save_load":
			ctx.phases.push("save_load", {})
		"toggle_mod":
			var mm = ctx.services.get("mod_mgr", null)
			if mm is EraModManager:
				var next_on: bool = not (mm as EraModManager).is_enabled("summer_festival_pack")
				mm.set_enabled("summer_festival_pack", next_on)
				mm.load_enabled(ctx)
				mm.save_profiles_state()
