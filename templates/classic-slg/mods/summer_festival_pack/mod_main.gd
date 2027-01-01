extends RefCounted

## 示例 L3 Mod（自家本地开发目录默认授权，外部来源默认不开启）。
## 演示两个标准扩展点：扩展活动列表 + 增益结算加成。所有回调通过 api.on 自动登记来源，卸载 Mod 后零残留。

var _api = null


func mod_init(api) -> void:
	_api = api
	api.on("training_actions", _extend_actions)
	api.on("training_result", _boost_rewards, 10)
	if api.ctx != null and api.ctx.game != null:
		var slice: Dictionary = api.ctx.game.get_mod_slice("summer_festival_pack", true)
		slice["loaded_count"] = int(slice.get("loaded_count", 0)) + 1
		slice["fest_note"] = "【祭典】社团正在筹备夏日摊位，练习好感收益提升！新增限定活动！"

func mod_unload() -> void:
	if _api != null and _api.ctx != null and _api.ctx.game != null:
		_api.ctx.game.get_mod_slice("summer_festival_pack", false).erase("fest_note")
	_api = null


func _extend_actions(value: Variant, _context: Dictionary) -> Variant:
	var list: Array = (value as Array).duplicate(true)
	list.append({
		"id": "festival_booth",
		"name": "【祭典】筹备摊位",
		"energy_cost": 16,
		"affection_gain": 12,
		"exp_gain": 15,
		"juel_gain": 8,
		"desc": "夏日祭限定活动：一起布置小摊，感情迅速升温。",
	})
	return list


func _boost_rewards(value: Variant, _context: Dictionary) -> Variant:
	var result: Dictionary = (value as Dictionary).duplicate(true)
	result["affection_gain"] = int(result.get("affection_gain", 0)) + 3
	return result
