class_name EraRng
extends RefCounted

## 可序列化随机数源。存档保存 seed 与内部 state，读档后随机序列严格接续。

var _rng := RandomNumberGenerator.new()


func _init(seed_value: int = -1) -> void:
	if seed_value >= 0:
		_rng.seed = seed_value
	else:
		_rng.randomize()


func set_seed(value: int) -> void:
	_rng.seed = value


func get_seed() -> int:
	return _rng.seed


func randi_range(from_v: int, to_v: int) -> int:
	return _rng.randi_range(from_v, to_v)


func randf_range(from_v: float, to_v: float) -> float:
	return _rng.randf_range(from_v, to_v)


func chance(percent: float) -> bool:
	return _rng.randf() * 100.0 < percent


func pick(arr: Array) -> Variant:
	if arr.is_empty():
		return null
	return arr[_rng.randi_range(0, arr.size() - 1)]


func serialize() -> Dictionary:
	# 64 位整数若以 JSON number 存储会被 double（53 位有效精度）截断，必须存字符串
	return {"seed": str(_rng.seed), "state": str(_rng.state)}


func deserialize(data: Dictionary) -> void:
	_rng.seed = str(data.get("seed", "0")).to_int()
	_rng.state = str(data.get("state", "0")).to_int()
