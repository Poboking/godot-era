@tool
class_name EraCharacterCard
extends PanelContainer

## 角色摘要卡片（.tscn 组件）：可直接拖进任意容器场景，在检查器里改 char_id 或按钮文字。
## 运行时调用 bind_character(ch) 或 bind_text(title, body) 填充数值；点击按钮发出 action_pressed(char_id)。

signal action_pressed(char_id: StringName)

@export var char_id: StringName = &""
@export var button_text: String = "互动": set = set_button_text
@export var show_button: bool = true: set = set_show_button

@onready var _name_label: Label = $Margin/VBox/HeaderRow/NameLabel
@onready var _action_button: Button = $Margin/VBox/HeaderRow/ActionButton
@onready var _stats_label: Label = $Margin/VBox/StatsLabel


func _ready() -> void:
	if not _action_button.pressed.is_connected(_on_button_pressed):
		_action_button.pressed.connect(_on_button_pressed)
	_action_button.text = button_text
	_action_button.visible = show_button


func set_button_text(v: String) -> void:
	button_text = v
	if is_inside_tree() and _action_button != null:
		_action_button.text = v


func set_show_button(v: bool) -> void:
	show_button = v
	if is_inside_tree() and _action_button != null:
		_action_button.visible = v


func bind_text(title_text: String, body_text: String) -> void:
	if not is_inside_tree():
		await ready
	_name_label.text = title_text
	_stats_label.text = body_text


## 默认展示好感/体力/心情；extra_keys 传入 {"字段标签": ["分组", "键"]} 可扩展或覆盖显示项
func bind_character(ch: EraCharacter, extra_keys: Dictionary = {}) -> void:
	if ch == null:
		return
	char_id = ch.def_id
	var title_s := ch.name if ch.title.is_empty() else "%s（%s）" % [ch.name, ch.title]
	var items := {
		"好感": ["param", "affection"],
		"体力": ["param", "energy"],
		"心情": ["param", "mood"],
	}
	for k in extra_keys.keys():
		items[str(k)] = extra_keys[k]
	var parts: PackedStringArray = []
	for label_s in items.keys():
		var pair: Array = items[label_s]
		var group := str(pair[0])
		var key := str(pair[1])
		if ch.fields.has(group) and ch.fields[group].has(key):
			parts.append("%s %d" % [label_s, int(ch.num(group, key))])
	bind_text(title_s, " · ".join(parts))


func _on_button_pressed() -> void:
	action_pressed.emit(char_id)
