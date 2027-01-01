extends EraPhase

## 社团活动阶段：动作列表可被 Mod 通过 filter 钩子动态扩展，收益也可被 Mod 修改。

var last_feedback: String = ""


func _char() -> EraCharacter:
	return ctx.game.get_char(str(args.get("char_id", "mio")))


func build_view_model() -> Dictionary:
	var ch := _char()
	var raw_actions := ClubDb.list_actions()
	# Mod 可追加或修改活动列表（例如示例祭典包追加「摊位筹备」）
	var actions: Array = ctx.hooks.filter("training_actions", raw_actions, {"char_id": ch.def_id if ch != null else ""})
	var list: Array = []
	var buttons: Array = []
	var idx := 1
	for a_v in actions:
		var a: Dictionary = a_v
		list.append(a)
		buttons.append({
			"type": "button",
			"id": "act:" + str(a.get("id", "")),
			"content": "%s（体力-%d）" % [str(a["name"]), int(a.get("energy_cost", 10))],
			"accelerator": str(idx),
			"tooltip": str(a.get("desc", "")),
		})
		idx += 1
	buttons.append({"type": "button", "id": "back", "content": "返回", "accelerator": "0"})
	var title_name := ch.name if ch != null else ""
	var body := ""
	if ch != null:
		body = "体力 %d/%d · 好感 %d" % [int(ch.num("param", "energy")), int(ch.num("param", "max_energy")), int(ch.num("param", "affection"))]
	if not last_feedback.is_empty():
		body += "\n" + last_feedback
	return {"title": "社团活动 · " + title_name, "text": body, "blocks": buttons}


func on_action(action_id: Variant) -> void:
	var id_s := str(action_id)
	if id_s == "back":
		ctx.phases.pop()
		return
	if not id_s.begins_with("act:"):
		return
	var action_id_str := id_s.substr(4)
	var actions: Array = ctx.hooks.filter("training_actions", ClubDb.list_actions(), {"char_id": str(args.get("char_id", ""))})
	var chosen: Dictionary = {}
	for a_v in actions:
		if str(a_v.get("id", "")) == action_id_str:
			chosen = a_v
			break
	if chosen.is_empty():
		last_feedback = "该活动当前不可用。"
		refresh()
		return
	var ch := _char()
	if ch == null:
		return
	var cost := int(chosen.get("energy_cost", 10))
	if ch.num("param", "energy") < cost or not ctx.hooks.can_run("can_do_action", {"char": ch, "action": chosen}):
		last_feedback = "体力不足，无法执行「%s」（先结束今天恢复体力吧）。" % str(chosen["name"])
		refresh()
		return

	# 随机浮动来自可序列化 RNG，读档后随机序列不会重放错乱
	var variance: int = int(ctx.game.rng.randi_range(0, 2))
	var result := {
		"affection_gain": int(chosen.get("affection_gain", 5)) + variance,
		"exp_gain": int(chosen.get("exp_gain", 8)),
		"juel_gain": int(chosen.get("juel_gain", 3)),
		"energy_cost": cost,
	}
	result = ctx.hooks.filter("training_result", result, {"char": ch, "action": chosen})

	ch.add_field("param", "energy", -int(result["energy_cost"]), 0)
	ch.add_field("param", "affection", int(result["affection_gain"]), 0, 999)
	ch.add_field("param", "mood", 4, 0, 100)
	ch.add_field("base", "juel", int(result["juel_gain"]), 0)
	ch.add_field("exp", "学习", int(result["exp_gain"]) / 2)
	last_feedback = "%s 和 %s 完成了「%s」：好感 +%d，能力点 +%d（体力 -%d）" % [
		ch.name, ctx.game.meta.get("player_name", "你"), str(chosen["name"]),
		int(result["affection_gain"]), int(result["juel_gain"]), int(result["energy_cost"]),
	]
	ctx.hooks.emit_event("training_done", {"char": ch, "result": result})

	# 好感跨过阈值触发一次性特别口上事件
	if ch.def_id == "mio" and int(ch.num("param", "affection")) >= 30 and not bool(ctx.game.vars.get("event_mio_30_done", false)):
		ctx.game.set_var("event_mio_30_done", true)
		var ev_res := EraKojoCompiler.load_compiled("res://data/kojo/mio_event_30.erakojo", "mio_event_30")
		if ev_res != null and ctx.services.get("play_kojo") is Callable:
			last_feedback += "（触发了特别事件！）"
			var cb: Callable = ctx.services["play_kojo"]
			cb.call(ev_res, ch)
	refresh()
