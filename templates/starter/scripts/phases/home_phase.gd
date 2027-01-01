extends EraPhase

## Starter 主页阶段：纯事件驱动菜单。页码、选项或局部参数放进 args，读档时原样恢复。

const PhaseLabels := ["清晨", "午后", "黄昏"]


func build_view_model() -> Dictionary:
	var day: int = ctx.game.get_day()
	var turn: int = ctx.game.get_turn()
	var label := str(PhaseLabels[(turn - 1) % PhaseLabels.size()])
	var bond := int(ctx.game.num_var("bond"))
	var msg := "第 %d 天 · %s。你与引导员的好感度（bond）为 %d。" % [day, label, bond]
	if ctx.game.vars.get("greeting_done", false):
		msg += "\n开场剧情已完成，随时可以存档/读档验证状态恢复。"
	var blocks: Array = [
		{"type": "button", "id": "chat", "content": "和引导员聊天（口上）", "accelerator": "1"},
		{"type": "button", "id": "next_turn", "content": "度过当前时段", "accelerator": "2"},
		{"type": "divider"},
		{
			"type": "row",
			"items": [
				{"type": "button", "id": "save", "content": "保存到 1 号档", "accelerator": "s"},
				{"type": "button", "id": "load", "content": "读取 1 号档", "accelerator": "l"},
			],
		},
	]
	return {"title": "主页 · %s" % label, "text": msg, "blocks": blocks}


func on_action(action_id: Variant) -> void:
	match str(action_id):
		"chat":
			var res := EraKojoCompiler.load_compiled("res://data/kojo/opening.erakojo", "opening")
			if ctx.services.get("play_kojo") is Callable:
				var cb: Callable = ctx.services["play_kojo"]
				cb.call(res)
		"next_turn":
			ctx.game.advance_turn(3)
			refresh()
		"save":
			if ctx.services.get("save_game") is Callable:
				var cb: Callable = ctx.services["save_game"]
				cb.call("1")
		"load":
			if ctx.services.get("load_game") is Callable:
				var cb: Callable = ctx.services["load_game"]
				cb.call("1")
