extends EraPhase

## 分页商店：页码存于 args.page，因此在第 2 页存档、回标题后读档，会直接回到第 2 页。

const PAGE_SIZE := 2

var last_feedback: String = ""


func _all_items() -> Array:
	return ctx.hooks.filter("shop_items", ClubDb.list_items(), {})


func build_view_model() -> Dictionary:
	var items := _all_items()
	var total_pages := maxi(1, int(ceil(float(items.size()) / float(PAGE_SIZE))))
	var page := clampi(int(args.get("page", 0)), 0, total_pages - 1)
	args["page"] = page
	var money := int(ctx.game.num_var("money"))
	var lines: PackedStringArray = ["社团经费：%d G   （第 %d/%d 页）" % [money, page + 1, total_pages]]
	var buttons: Array = []
	for i in range(page * PAGE_SIZE, mini((page + 1) * PAGE_SIZE, items.size())):
		var row: Dictionary = items[i]
		var price := int(ctx.hooks.filter("item_price", int(row["price"]), {"item": row}))
		lines.append("· %s：%d G —— %s" % [str(row["name"]), price, str(row.get("desc", ""))])
		buttons.append({
			"type": "button",
			"id": "buy:" + str(row["id"]),
			"content": "购买 %s（%d G）" % [str(row["name"]), price],
			"disabled": money < price,
		})
	buttons.append({
		"type": "row",
		"items": [
			{"type": "button", "id": "prev", "content": "上一页", "disabled": page <= 0},
			{"type": "button", "id": "next", "content": "下一页", "disabled": page >= total_pages - 1},
		],
	})
	buttons.append({"type": "button", "id": "save_here", "content": "在当前页直接存档（测试子界面恢复）"})
	buttons.append({"type": "button", "id": "back", "content": "返回上一级"})
	var txt := "\n".join(lines)
	if not last_feedback.is_empty():
		txt += "\n" + last_feedback
	return {"title": "社团采购商店", "text": txt, "blocks": buttons}


func on_action(action_id: Variant) -> void:
	var id_s := str(action_id)
	var items := _all_items()
	var total_pages := maxi(1, int(ceil(float(items.size()) / float(PAGE_SIZE))))
	var page := clampi(int(args.get("page", 0)), 0, total_pages - 1)
	match id_s:
		"prev":
			args["page"] = maxi(0, page - 1)
			refresh()
			return
		"next":
			args["page"] = mini(total_pages - 1, page + 1)
			refresh()
			return
		"back":
			ctx.phases.pop()
			return
		"save_here":
			if ctx.services.get("save_game") is Callable:
				var cb: Callable = ctx.services["save_game"]
				last_feedback = "已保存到 2 号档（记录了商店第 %d 页）。" % (int(args["page"]) + 1) if bool(cb.call("2")) else "存档写入失败。"
			refresh()
			return
	if id_s.begins_with("buy:"):
		var iid := id_s.substr(4)
		for row_v in items:
			var row: Dictionary = row_v
			if str(row["id"]) != iid:
				continue
			var price := int(ctx.hooks.filter("item_price", int(row["price"]), {"item": row}))
			if ctx.game.num_var("money") < price:
				last_feedback = "经费不足，买不了 %s。" % str(row["name"])
				break
			ctx.game.add_var("money", -price)
			var bag: Dictionary = ctx.game.vars.get("bag", {}).duplicate(true)
			bag[iid] = int(bag.get(iid, 0)) + 1
			ctx.game.set_var("bag", bag)
			last_feedback = "购买了 1 份「%s」，已放入背包。" % str(row["name"])
			break
		refresh()
