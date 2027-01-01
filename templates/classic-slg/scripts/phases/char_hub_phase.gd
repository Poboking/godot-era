extends EraPhase

## 单角色互动中心：闲聊（Kojo）、社团活动训练、送礼、能力升级（ABLUP）。

var last_feedback: String = ""


func _char() -> EraCharacter:
	return ctx.game.get_char(str(args.get("char_id", "mio")))


func build_view_model() -> Dictionary:
	var ch := _char()
	if ch == null:
		return {"title": "角色不存在", "text": "", "blocks": [{"type": "button", "id": "back", "content": "返回"}]}
	var exp_sum := int(ch.num("exp", "学习") + ch.num("exp", "运动") + ch.num("exp", "料理"))
	var blocks: Array = [
		{
			"type": "row",
			"items": [
				{"type": "button", "id": "talk", "content": "聊天（触发口上）", "accelerator": "1"},
				{"type": "button", "id": "train", "content": "一起社团活动", "accelerator": "2"},
			],
		},
		{
			"type": "row",
			"items": [
				{"type": "button", "id": "gift", "content": "赠送礼物", "accelerator": "3"},
				{"type": "button", "id": "ablup", "content": "能力提升 ABLUP", "accelerator": "4"},
			],
		},
		{"type": "divider"},
		{"type": "button", "id": "back", "content": "返回主页", "accelerator": "5"},
	]
	var txt := "%s（%s）\n好感 %d | 心情 %d | 体力 %d/%d | 能力点 %d | 累计经验 %d\n学习 %d / 运动 %d / 料理 %d" % [
		ch.name, ch.title,
		int(ch.num("param", "affection")),
		int(ch.num("param", "mood")),
		int(ch.num("param", "energy")),
		int(ch.num("param", "max_energy")),
		int(ch.num("base", "juel")),
		exp_sum,
		int(ch.num("abl", "学习")),
		int(ch.num("abl", "运动")),
		int(ch.num("abl", "料理")),
	]
	if not last_feedback.is_empty():
		txt += "\n" + last_feedback
	return {"title": ch.name, "text": txt, "blocks": blocks}


func on_action(action_id: Variant) -> void:
	var id_s := str(action_id)
	var ch := _char()
	match id_s:
		"talk":
			var script_path := "res://data/kojo/mio_talk.erakojo" if ch.def_id == "mio" else "res://data/kojo/sora_talk.erakojo"
			var kres := EraKojoCompiler.load_compiled(script_path)
			if kres != null and ctx.services.get("play_kojo") is Callable:
				var cb: Callable = ctx.services["play_kojo"]
				cb.call(kres, ch)
		"train":
			ctx.phases.push("training", {"char_id": ch.def_id})
		"gift":
			ctx.phases.push("gift", {"char_id": ch.def_id})
		"ablup":
			ctx.phases.push("ablup", {"char_id": ch.def_id})
		"back":
			ctx.phases.pop()
