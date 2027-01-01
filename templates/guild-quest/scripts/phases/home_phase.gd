extends EraPhase

## 公会大厅主页：展示声明式块委托板。静态委托来自 .tres，Mod L1 的 extra_quests 表实时合并进来。

const QUESTS_DIR := "res://data/quests"
const LedgerPageScene := preload("res://scenes/ledger_page.tscn")


## 汇总委托池：内置 .tres 定义 + Mod L1 extra_quests 覆盖/扩充（相同 id 由 Mod 覆盖）。
func quest_pool() -> Array:
	var by_id := {}
	var dir := DirAccess.open(QUESTS_DIR)
	if dir != null:
		for fname in dir.get_files():
			if fname.ends_with(".tres") or fname.ends_with(".res"):
				var res := ResourceLoader.load(QUESTS_DIR.path_join(fname))
				if res is GuildQuestDef:
					var q := res as GuildQuestDef
					by_id[q.id] = {
						"id": q.id, "title": q.title, "description": q.description,
						"recommended_power": q.recommended_power, "reward_gold": q.reward_gold,
						"renown_gain": q.renown_gain, "fatigue_cost": q.fatigue_cost,
					}
	var mod_mgr = ctx.services.get("mod_mgr", null)
	if mod_mgr != null and mod_mgr.has_method("get_l1_table"):
		var extra: Dictionary = mod_mgr.get_l1_table("extra_quests", {})
		for key in extra.keys():
			var item = extra[key]
			if not (item is Dictionary):
				continue
			var id_s := str((item as Dictionary).get("id", str(key)))
			var base: Dictionary = (by_id.get(id_s, {}) as Dictionary).duplicate(true)
			base.merge(item as Dictionary, true)
			base["id"] = id_s
			by_id[id_s] = base

	var out: Array = []
	for id_s in by_id.keys():
		var qd: Dictionary = by_id[id_s]
		if ctx.hooks.has_method("filter"):
			qd["reward_gold"] = int(ctx.hooks.filter("guild_reward_filter", int(qd.get("reward_gold", 100)), {"quest_id": str(id_s)}))
		out.append(qd)
	out.sort_custom(func(a: Dictionary, b: Dictionary) -> bool:
		return int(a.get("recommended_power", 0)) < int(b.get("recommended_power", 0))
	)
	return out


func find_quest(id_s: String) -> Dictionary:
	for q in quest_pool():
		if str(q["id"]) == id_s:
			return q
	return {}


func build_view_model() -> Dictionary:
	var gold := int(ctx.game.get_var("gold", 0))
	var renown := int(ctx.game.get_var("renown", 0))
	var party: Array = ctx.game.get_var("party", []) as Array
	var done := int(ctx.game.get_var("quests_done", 0))
	var party_desc: Array = []
	for m in party:
		var d: Dictionary = m
		party_desc.append("%s（战力 %d·疲劳 %d）" % [str(d.get("name", "?")), int(d.get("power", 0)), int(d.get("fatigue", 0))])
	var blocks: Array = []
	var idx := 1
	for q in quest_pool():
		var p := GuildRules.preview_quest(party, q)
		blocks.append({
			"type": "button",
			"id": "quest:" + str(q["id"]),
			"content": "%s｜需战力 %d（当前 %d）｜报酬 %dG" % [str(q["title"]), int(q["recommended_power"]), int(p["power"]), int(q["reward_gold"])],
			"accelerator": str(idx),
		})
		idx += 1
	blocks.append({"type": "divider"})
	blocks.append({
		"type": "row",
		"items": [
			{"type": "button", "id": "rest", "content": "休整半日（恢复疲劳）", "accelerator": "r"},
			{"type": "button", "id": "tavern", "content": "酒馆传闻（口上）", "accelerator": "t"},
			{"type": "button", "id": "ledger", "content": "查看账簿", "accelerator": "b"},
		],
	})
	blocks.append({
		"type": "row",
		"items": [
			{"type": "button", "id": "save", "content": "保存 1 号档", "accelerator": "s"},
			{"type": "button", "id": "load", "content": "读取 1 号档", "accelerator": "l"},
		],
	})
	var text_s := "第 %d 天（Turn %d）· 金币 %dG · 声望 %d · 已完成委托 %d\n队伍战力 %d：%s" % [
		ctx.game.get_day(), ctx.game.get_turn(), gold, renown, done,
		GuildRules.effective_power(party), "、".join(party_desc),
	]
	return {"title": "公会大厅 · 委托板", "text": text_s, "blocks": blocks}


func on_action(action_id: Variant) -> void:
	var a := str(action_id)
	if a.begins_with("quest:"):
		var id_s := a.trim_prefix("quest:")
		var q := find_quest(id_s)
		if q.is_empty():
			return
		var party: Array = ctx.game.get_var("party", []) as Array
		var res := GuildRules.settle_quest(party, q, ctx.game)
		ctx.hooks.emit_event("guild_quest_settled", {"quest_id": id_s, "success": bool(res["success"])})
		_log(str(res["text"]))
	elif a == "rest":
		ctx.game.advance_turn(3)
		var party: Array = ctx.game.get_var("party", []) as Array
		for i in party.size():
			var m: Dictionary = party[i].duplicate(true)
			m["fatigue"] = maxi(0, int(m.get("fatigue", 0)) - 25)
			party[i] = m
		ctx.game.set_var("party", party)
		_log("队伍休整完毕，疲劳恢复 25。")
	elif a == "tavern":
		if ctx.services.get("play_kojo") is Callable:
			var cb: Callable = ctx.services["play_kojo"]
			cb.call(EraKojoCompiler.load_compiled("res://data/kojo/tavern.erakojo", "tavern"), "start")
	elif a == "ledger":
		if ctx.ui != null and ctx.ui.has_method("open_screen_page"):
			var page = ctx.ui.open_screen_page(LedgerPageScene, {"ledger": ctx.game.get_var("ledger", [])})
			if page != null:
				page.finished.connect(func(_r: Variant) -> void: page.queue_free(), CONNECT_ONE_SHOT)
	elif a == "save" and ctx.services.get("save_game") is Callable:
		(ctx.services["save_game"] as Callable).call("1")
	elif a == "load" and ctx.services.get("load_game") is Callable:
		(ctx.services["load_game"] as Callable).call("1")


func _log(msg: String) -> void:
	if ctx.ui != null and ctx.ui.has_method("print_line"):
		ctx.ui.print_line(msg)
