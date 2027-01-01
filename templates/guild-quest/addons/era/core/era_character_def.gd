class_name EraCharacterDef
extends Resource

## 只读角色原型（.tres）。运行态请用 EraCharacter.from_def() 深拷贝生成。

@export var id: StringName = &""
@export var name: String = ""
@export var call_name: String = ""
@export var title: String = ""
## 初始字段桶：{ "base": {"LVL": 1}, "abl": {"话术": 1}, "param": {"体力": 100} }
@export var base_fields: Dictionary = {}
@export var talents: PackedStringArray = []
@export var tags: PackedStringArray = []
@export var portrait: String = ""
## 静态设定资料（简介、喜好等）
@export var profile: Dictionary = {}
## 作者自定义附加静态字段
@export var extra: Dictionary = {}


func resolved_call_name() -> String:
	return call_name if not call_name.is_empty() else name
