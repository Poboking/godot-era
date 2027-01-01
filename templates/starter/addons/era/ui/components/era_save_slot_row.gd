@tool
class_name EraSaveSlotRow
extends PanelContainer

## 存档槽位行组件（.tscn）：拖进场景后在检查器填 slot（如 "1"）。
## 默认只发信号（save_requested / load_requested），也可调用 bind_app(app) 直接接管存读档。

signal save_requested(slot: String)
signal load_requested(slot: String)

@export var slot: String = "1": set = set_slot

var _bound_app = null
var _caption: String = ""

@onready var _slot_label: Label = $Row/SlotLabel
@onready var _state_label: Label = $Row/StateLabel
@onready var _save_button: Button = $Row/SaveButton
@onready var _load_button: Button = $Row/LoadButton


func _ready() -> void:
	if not _save_button.pressed.is_connected(_on_save_pressed):
		_save_button.pressed.connect(_on_save_pressed)
	if not _load_button.pressed.is_connected(_on_load_pressed):
		_load_button.pressed.connect(_on_load_pressed)
	_refresh_labels()


func set_slot(v: String) -> void:
	slot = v
	if is_inside_tree():
		_refresh_labels()


func bind_app(app, caption: String = "") -> void:
	_bound_app = app
	_caption = caption
	if not save_requested.is_connected(_on_bound_save):
		save_requested.connect(_on_bound_save)
		load_requested.connect(_on_bound_load)
	refresh_state()


func refresh_state(mgr: EraSaveManager = null) -> void:
	var sm := mgr
	if sm == null and _bound_app != null:
		sm = _bound_app.save_mgr
	if sm == null:
		sm = EraSaveManager.new()
	_state_label.text = "已有存档" if sm.has_slot(slot) else "空槽位"


func _refresh_labels() -> void:
	_slot_label.text = "%s 号槽位" % slot
	if _bound_app != null:
		refresh_state()


func _on_bound_save(s: String) -> void:
	if _bound_app != null:
		_bound_app.save_game(s, _caption)
	refresh_state()


func _on_bound_load(s: String) -> void:
	if _bound_app != null:
		_bound_app.load_game(s)
	refresh_state()


func _on_save_pressed() -> void:
	save_requested.emit(slot)
	refresh_state()


func _on_load_pressed() -> void:
	load_requested.emit(slot)
	refresh_state()
