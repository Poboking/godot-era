class_name EraBlockRenderer
extends Control

## 声明式 UI 数据块渲染器：把简单 Dictionary 数组渲染为 Godot 原生控件（Label/Button/HSeparator 等）。
## 支持按钮 accelerator（数字键或字母快捷键），无需手写 InputEvent 绑定。

signal block_action(action_id: Variant)

var show_accelerator_prefix: bool = true
var column_count: int = 2

var _vbox: VBoxContainer
var _grid: GridContainer
var _buttons_by_accel: Dictionary = {}
var _built: bool = false


func _ensure_built() -> void:
	if _built:
		return
	_built = true
	_vbox = VBoxContainer.new()
	_vbox.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	add_child(_vbox)


func clear_blocks() -> void:
	_ensure_built()
	_buttons_by_accel.clear()
	for c in get_children():
		remove_child(c)
		c.queue_free()
	# 重新挂载容器引用
	_vbox = VBoxContainer.new()
	_vbox.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	add_child(_vbox)
	_grid = null


func render_blocks(blocks: Array) -> void:
	clear_blocks()
	_grid = null
	for b_v in blocks:
		_emit_block(b_v, _vbox)


func _emit_block(b: Dictionary, parent: Container) -> void:
	var kind := str(b.get("type", "text"))
	match kind:
		"text":
			var l := Label.new()
			l.text = str(b.get("content", ""))
			l.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
			l.size_flags_horizontal = Control.SIZE_EXPAND_FILL
			var align := str(b.get("align", "left"))
			l.horizontal_alignment = HorizontalAlignment.HORIZONTAL_ALIGNMENT_CENTER if align == "center" else (HorizontalAlignment.HORIZONTAL_ALIGNMENT_RIGHT if align == "right" else HorizontalAlignment.HORIZONTAL_ALIGNMENT_LEFT)
			if b.has("color"):
				l.add_theme_color_override("font_color", Color(str(b["color"])))
			parent.add_child(l)
		"button":
			var btn := _make_button(b)
			parent.add_child(btn)
		"row":
			var hb := HBoxContainer.new()
			hb.size_flags_horizontal = Control.SIZE_EXPAND_FILL
			hb.add_theme_constant_override("separation", 6)
			parent.add_child(hb)
			var items: Array = b.get("items", [])
			for item_v in items:
				var item: Dictionary = item_v
				var w := float(item.get("weight", 1.0))
				if str(item.get("type", "button")) == "button":
					var row_btn := _make_button(item)
					row_btn.size_flags_horizontal = Control.SIZE_EXPAND_FILL
					row_btn.size_flags_stretch_ratio = w
					hb.add_child(row_btn)
				elif str(item.get("type", "text")) == "text":
					var rl := Label.new()
					rl.text = str(item.get("content", ""))
					rl.size_flags_horizontal = Control.SIZE_EXPAND_FILL
					rl.size_flags_stretch_ratio = w
					hb.add_child(rl)
		"divider":
			var sep := HSeparator.new()
			parent.add_child(sep)
			if b.has("label") and not str(b["label"]).is_empty():
				var sl := Label.new()
				sl.text = str(b["label"])
				sl.horizontal_alignment = HorizontalAlignment.HORIZONTAL_ALIGNMENT_CENTER
				parent.add_child(sl)
		"spacer":
			var sp := Control.new()
			sp.custom_minimum_size = Vector2(0, float(b.get("height", 8)))
			parent.add_child(sp)
		"progress":
			var pc := VBoxContainer.new()
			var pv := ProgressBar.new()
			pv.max_value = float(b.get("max", 100))
			pv.value = float(b.get("value", 0))
			pv.show_percentage = bool(b.get("show_percentage", true))
			pv.custom_minimum_size = Vector2(0, 20)
			if b.has("label"):
				var pl := Label.new()
				pl.text = str(b["label"])
				pc.add_child(pl)
			pc.add_child(pv)
			parent.add_child(pc)


func _make_button(b: Dictionary) -> Button:
	var btn := Button.new()
	var text := str(b.get("content", ""))
	var accel := str(b.get("accelerator", ""))
	if accel.is_empty() and b.has("id"):
		# 若未显式指定快捷键且 id 为 0..99 整数，自动以数字作快捷键
		var idv = b.get("id")
		if (idv is int or (idv is float and is_equal_approx(idv, round(idv)))) and int(idv) >= 0 and int(idv) <= 99:
			accel = str(int(idv))
	btn.text = text
	btn.custom_minimum_size = Vector2(0, 42)
	btn.disabled = bool(b.get("disabled", false))
	if b.has("tooltip"):
		btn.tooltip_text = str(b["tooltip"])
	if not accel.is_empty():
		_buttons_by_accel[accel.to_lower()] = btn
		btn.tooltip_text = ("快捷键: %s  " % accel) + btn.tooltip_text
	var id_val = b.get("id", null)
	btn.pressed.connect(func() -> void: block_action.emit(id_val))
	return btn


func trigger_accelerator(key_text: String) -> bool:
	var k := key_text.strip_edges().to_lower()
	if not _buttons_by_accel.has(k):
		return false
	var btn: Button = _buttons_by_accel[k]
	if btn == null or btn.disabled or not btn.is_inside_tree():
		# 脱离场景树的单测也允许直接触发信号逻辑
		if btn != null and not btn.disabled:
			btn.pressed.emit()
			return true
		return false
	btn.pressed.emit()
	return true


func _unhandled_key_input(event: InputEvent) -> void:
	var k := event as InputEventKey
	if k == null or not k.pressed or k.echo:
		return
	var key_str := ""
	match k.keycode:
		KEY_0, KEY_KP_0: key_str = "0"
		KEY_1, KEY_KP_1: key_str = "1"
		KEY_2, KEY_KP_2: key_str = "2"
		KEY_3, KEY_KP_3: key_str = "3"
		KEY_4, KEY_KP_4: key_str = "4"
		KEY_5, KEY_KP_5: key_str = "5"
		KEY_6, KEY_KP_6: key_str = "6"
		KEY_7, KEY_KP_7: key_str = "7"
		KEY_8, KEY_KP_8: key_str = "8"
		KEY_9, KEY_KP_9: key_str = "9"
		_:
			if k.keycode >= KEY_A and k.keycode <= KEY_Z:
				key_str = OS.get_keycode_string(k.keycode).to_lower()
	if not key_str.is_empty() and trigger_accelerator(key_str):
		get_viewport().set_input_as_handled()
