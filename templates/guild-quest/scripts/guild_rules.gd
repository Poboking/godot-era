class_name GuildRules
extends RefCounted

## 公会委托纯规则函数：不依赖场景树、不直接写全局，输入输出可单测且全部为可序列化值。

static func effective_power(party: Array) -> int:
	var total := 0
	for m in party:
		var d: Dictionary = m
		var fatigue := float(d.get("fatigue", 0))
		total += maxi(1, int(d.get("power", 10)) - int(floor(fatigue * 0.5)))
	return total


static func preview_quest(party: Array, quest: Dictionary) -> Dictionary:
	var power := effective_power(party)
	var need := int(quest.get("recommended_power", 20))
	var success := power >= need
	var reward := int(quest.get("reward_gold", 100))
	return {
		"power": power,
		"need": need,
		"success": success,
		"gold_delta": reward if success else int(reward * 0.2),
		"renown_delta": int(quest.get("renown_gain", 2)) if success else -1,
	}


static func settle_quest(party: Array, quest: Dictionary, game: EraGameState) -> Dictionary:
	var p := preview_quest(party, quest)
	var fatigue_cost := int(quest.get("fatigue_cost", 12))
	for i in party.size():
		var m: Dictionary = party[i].duplicate(true)
		m["fatigue"] = mini(100, int(m.get("fatigue", 0)) + fatigue_cost)
		party[i] = m
	game.set_var("party", party)
	game.add_var("gold", float(p["gold_delta"]), 0)
	game.add_var("renown", float(p["renown_delta"]), 0)
	game.set_var("quests_done", int(game.get_var("quests_done", 0)) + (1 if bool(p["success"]) else 0))

	var lines: Array = game.get_var("ledger", []) as Array
	var copy := lines.duplicate(true)
	var title_s := str(quest.get("title", "委托"))
	if bool(p["success"]):
		copy.append("【成功】%s：战力 %d ≥ %d，获得 %dG、声望 +%d。" % [title_s, int(p["power"]), int(p["need"]), int(p["gold_delta"]), int(p["renown_delta"])])
	else:
		copy.append("【失利】%s：战力 %d < %d，仅收回垫付 %dG、声望 %d。" % [title_s, int(p["power"]), int(p["need"]), int(p["gold_delta"]), int(p["renown_delta"])])
	if copy.size() > 60:
		copy = copy.slice(copy.size() - 60)
	game.set_var("ledger", copy)
	p["text"] = str(copy.back())
	return p
