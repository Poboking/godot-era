class_name ClubDb
extends RefCounted

## 模板数据访问层：直接复用 tools/gen_era_data.gd 从 CSV 生成的强类型常量表。

const Gen = preload("res://scripts/generated/club_gen_data.gd")


static func list_characters() -> Array:
	var out: Array = []
	for cid in Gen.CHARACTERS_ORDER:
		out.append(Gen.CHARACTERS[cid])
	return out


static func character_row(cid: String) -> Dictionary:
	return Gen.row("CHARACTERS", cid)


static func list_actions() -> Array:
	var out: Array = []
	for aid in Gen.ACTIONS_ORDER:
		out.append(Gen.ACTIONS[aid])
	return out


static func action_row(aid: String) -> Dictionary:
	return Gen.row("ACTIONS", aid)


static func list_items() -> Array:
	var out: Array = []
	for iid in Gen.ITEMS_ORDER:
		out.append(Gen.ITEMS[iid])
	return out


static func item_row(iid: String) -> Dictionary:
	return Gen.row("ITEMS", iid)


static func make_char_def(row: Dictionary) -> EraCharacterDef:
	var d := EraCharacterDef.new()
	d.id = StringName(str(row["id"]))
	d.name = str(row["name"])
	d.title = str(row["title"])
	d.profile = {"desc": str(row["desc"])}
	d.base_fields = {
		"base": {"level": int(row["level"]), "juel": int(row["juel"])},
		"param": {
			"energy": int(row["energy"]),
			"max_energy": int(row["max_energy"]),
			"affection": int(row["affection"]),
			"mood": int(row["mood"]),
		},
		"abl": {
			"学习": int(row["abl_study"]),
			"运动": int(row["abl_sport"]),
			"料理": int(row["abl_cook"]),
		},
		"exp": {"学习": 0, "运动": 0, "料理": 0},
	}
	return d
