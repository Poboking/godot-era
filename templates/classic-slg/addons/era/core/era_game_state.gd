class_name EraGameState
extends RefCounted

## 全局运行态数据根。纯 RefCounted 纯数据，可脱离场景树独立创建与序列化。

signal changed

var vars: Dictionary = {}
var clock: Dictionary = {"day": 1, "turn": 1}
## char_id(String) -> EraCharacter
var characters: Dictionary = {}
var order: Array = []
var rng: EraRng
## Mod 私有分片：mod_id -> Dictionary。Mod 未装载时也原样保留在存档里。
var mod_data: Dictionary = {}
var meta: Dictionary = {}


func _init(seed_value: int = -1) -> void:
	rng = EraRng.new(seed_value)


func get_var(key: String, default_value: Variant = 0) -> Variant:
	return vars.get(key, default_value)


func num_var(key: String) -> float:
	var v: Variant = vars.get(key, 0)
	if v is float or v is int:
		return float(v)
	return float(str(v)) if str(v).is_valid_float() else 0.0


func set_var(key: String, value: Variant) -> void:
	vars[key] = value
	changed.emit()


func add_var(key: String, delta: float, min_v: float = -INF, max_v: float = INF) -> float:
	var next_v := clampf(num_var(key) + delta, min_v, max_v)
	if is_equal_approx(next_v, round(next_v)):
		set_var(key, int(round(next_v)))
	else:
		set_var(key, next_v)
	return next_v


func get_day() -> int:
	return int(clock.get("day", 1))


func get_turn() -> int:
	return int(clock.get("turn", 1))


func advance_turn(turns_per_day: int = 3) -> void:
	clock["turn"] = get_turn() + 1
	if get_turn() > turns_per_day:
		clock["turn"] = 1
		clock["day"] = get_day() + 1
	changed.emit()


func get_char(char_id: String) -> EraCharacter:
	return characters.get(char_id, null) as EraCharacter


func register_character(ch: EraCharacter, char_id: String = "") -> EraCharacter:
	var key := char_id if not char_id.is_empty() else ch.def_id
	characters[key] = ch
	if not order.has(key):
		order.append(key)
	changed.emit()
	return ch


func create_character_from_def(d: EraCharacterDef, char_id: String = "") -> EraCharacter:
	var ch := EraCharacter.from_def(d)
	return register_character(ch, char_id if not char_id.is_empty() else String(d.id))


func remove_character(char_id: String) -> void:
	characters.erase(char_id)
	order.erase(char_id)
	changed.emit()


func get_mod_slice(mod_id: String, create_if_missing: bool = true) -> Dictionary:
	if create_if_missing and not mod_data.has(mod_id):
		mod_data[mod_id] = {}
	return (mod_data.get(mod_id, {}) as Dictionary)


func serialize() -> Dictionary:
	var chars_out: Dictionary = {}
	for k in characters.keys():
		var ch: EraCharacter = characters[k]
		chars_out[str(k)] = ch.serialize()
	return {
		"vars": vars.duplicate(true),
		"clock": clock.duplicate(true),
		"characters": chars_out,
		"order": order.duplicate(),
		"rng": rng.serialize(),
		"mod_data": mod_data.duplicate(true),
		"meta": meta.duplicate(true),
	}


func deserialize(data: Dictionary) -> void:
	vars = (data.get("vars", {}) as Dictionary).duplicate(true)
	clock = (data.get("clock", {"day": 1, "turn": 1}) as Dictionary).duplicate(true)
	characters.clear()
	order.clear()
	var chars_in: Dictionary = data.get("characters", {})
	for k in chars_in.keys():
		var ch := EraCharacter.from_dict(chars_in[k])
		characters[str(k)] = ch
	var ord_in: Array = data.get("order", [])
	for k in ord_in:
		order.append(str(k))
	# 若老档没有 order 字段则按字典键补齐
	for k in characters.keys():
		if not order.has(k):
			order.append(k)
	rng.deserialize(data.get("rng", {}))
	mod_data = (data.get("mod_data", {}) as Dictionary).duplicate(true)
	meta = (data.get("meta", {}) as Dictionary).duplicate(true)
	changed.emit()
