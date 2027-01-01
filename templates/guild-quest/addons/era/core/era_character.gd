class_name EraCharacter
extends RefCounted

## 纯数据运行态角色。所有字段桶键使用 String，保证 JSON 序列化往返无损。

signal changed

var def_id: String = ""
var name: String = ""
var call_name: String = ""
var title: String = ""
## { bucket(String): { field(String): int|float|String } }
var fields: Dictionary = {}
## { talent_name(String): bool }
var talents: Dictionary = {}
## { tag_name(String): bool }
var tags: Dictionary = {}
var portrait: String = ""
var profile: Dictionary = {}
## Mod 扩展数据槽（随存档保留）
var meta: Dictionary = {}
## 运行期功能对象（不进存档，由 Mod 在装载后自行重建）
var runtime: Dictionary = {}


static func from_def(d: EraCharacterDef) -> EraCharacter:
	var ch := EraCharacter.new()
	ch.def_id = String(d.id)
	ch.name = d.name
	ch.call_name = d.resolved_call_name()
	ch.title = d.title
	ch.fields = d.base_fields.duplicate(true)
	for t in d.talents:
		ch.talents[str(t)] = true
	for tag_v in d.tags:
		ch.tags[str(tag_v)] = true
	ch.portrait = d.portrait
	ch.profile = d.profile.duplicate(true)
	ch.meta["static_extra"] = d.extra.duplicate(true)
	return ch


func get_field(bucket: String, key: String, default_value: Variant = 0) -> Variant:
	var b: Dictionary = fields.get(bucket, {})
	return b.get(key, default_value)


func num(bucket: String, key: String) -> float:
	var v: Variant = get_field(bucket, key, 0)
	if v is float or v is int:
		return float(v)
	return float(str(v)) if str(v).is_valid_float() else 0.0


func set_field(bucket: String, key: String, value: Variant) -> void:
	if not fields.has(bucket):
		fields[bucket] = {}
	(fields[bucket] as Dictionary)[key] = value
	changed.emit()


func add_field(bucket: String, key: String, delta: float, min_v: float = -INF, max_v: float = INF) -> float:
	var next_v := clampf(num(bucket, key) + delta, min_v, max_v)
	if is_equal_approx(next_v, round(next_v)):
		set_field(bucket, key, int(round(next_v)))
	else:
		set_field(bucket, key, next_v)
	return next_v


func has_talent(talent_name: String) -> bool:
	return bool(talents.get(talent_name, false))


func set_talent(talent_name: String, enabled: bool = true) -> void:
	talents[talent_name] = enabled
	changed.emit()


func has_tag(tag_name: String) -> bool:
	return bool(tags.get(tag_name, false))


func set_tag(tag_name: String, enabled: bool = true) -> void:
	tags[tag_name] = enabled
	changed.emit()


func serialize() -> Dictionary:
	return {
		"def_id": def_id,
		"name": name,
		"call_name": call_name,
		"title": title,
		"fields": fields.duplicate(true),
		"talents": talents.duplicate(true),
		"tags": tags.duplicate(true),
		"portrait": portrait,
		"profile": profile.duplicate(true),
		"meta": meta.duplicate(true),
	}


func deserialize(data: Dictionary) -> void:
	def_id = str(data.get("def_id", ""))
	name = str(data.get("name", ""))
	call_name = str(data.get("call_name", name))
	title = str(data.get("title", ""))
	fields = (data.get("fields", {}) as Dictionary).duplicate(true)
	talents = (data.get("talents", {}) as Dictionary).duplicate(true)
	tags = (data.get("tags", {}) as Dictionary).duplicate(true)
	portrait = str(data.get("portrait", ""))
	profile = (data.get("profile", {}) as Dictionary).duplicate(true)
	meta = (data.get("meta", {}) as Dictionary).duplicate(true)
	changed.emit()


static func from_dict(data: Dictionary) -> EraCharacter:
	var ch := EraCharacter.new()
	ch.deserialize(data)
	return ch
