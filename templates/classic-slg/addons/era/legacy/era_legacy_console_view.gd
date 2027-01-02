class_name EraLegacyConsoleView
extends VBoxContainer

## Legacy ERB 控制台界面：把 Rusera 控制台渲染成带颜色/粗体/对齐与内联可点击按钮的文本流。
## 支持文本/数值输入、任意键确认、内存快照槽位与重开；未挂接内核模块时按钮安全禁用。

signal frame_rendered(frame: Dictionary)

var provider: EraRuseraProvider = null
var title_label: Label = null
var status_label: Label = null
var console_label: RichTextLabel = null
var line_edit: LineEdit = null
var send_button: Button = null
var anykey_button: Button = null
var save_menu: MenuButton = null
var load_menu: MenuButton = null
var restart_button: Button = null

var max_buffer_chars: int = 200000
var show_quick_digits: bool = false
var refresh_interval_sec: float = 0.12

var _buttons: Array = []
var _last_sig: String = ""
var _last_wait_gen: int = -1
var _refresh_accum: float = 0.0
var _force_refresh: bool = true
var _last_frame: Dictionary = {}
var _last_bbcode: String = ""
var _quick_row: HBoxContainer = null


func _ready() -> void:
	_ensure_built()
	_set_input_enabled(provider != null and provider.is_running())
	_refresh_status()


func _ensure_built() -> void:
	if console_label != null:
		return

	var top_bar := HBoxContainer.new()
	top_bar.add_theme_constant_override("separation", 8)
	add_child(top_bar)

	title_label = Label.new()
	title_label.text = "Legacy ERB"
	title_label.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	top_bar.add_child(title_label)

	status_label = Label.new()
	status_label.text = ""
	top_bar.add_child(status_label)

	save_menu = MenuButton.new()
	save_menu.text = "存档"
	var sm := save_menu.get_popup()
	for n in range(1, 4):
		sm.add_item("槽位 %d" % n, n)
	sm.id_pressed.connect(func(id: int) -> void: save_slot(id))
	top_bar.add_child(save_menu)

	load_menu = MenuButton.new()
	load_menu.text = "读档"
	var lm := load_menu.get_popup()
	for n in range(1, 4):
		lm.add_item("槽位 %d" % n, n)
	lm.id_pressed.connect(func(id: int) -> void: load_slot(id))
	top_bar.add_child(load_menu)

	restart_button = Button.new()
	restart_button.text = "重开"
	restart_button.pressed.connect(restart_game)
	top_bar.add_child(restart_button)

	console_label = RichTextLabel.new()
	console_label.bbcode_enabled = true
	console_label.selection_enabled = true
	console_label.scroll_following = true
	console_label.add_theme_color_override("default_color", Color(0.92, 0.92, 0.92))
	var bg_box := StyleBoxFlat.new()
	bg_box.bg_color = Color(0.11, 0.11, 0.12, 1.0)
	bg_box.content_margin_left = 10.0
	bg_box.content_margin_right = 10.0
	bg_box.content_margin_top = 8.0
	bg_box.content_margin_bottom = 8.0
	bg_box.set_corner_radius_all(4)
	console_label.add_theme_stylebox_override("normal", bg_box)
	console_label.size_flags_vertical = Control.SIZE_EXPAND_FILL
	console_label.custom_minimum_size = Vector2(0, 320)
	console_label.meta_clicked.connect(_on_meta_clicked)
	console_label.meta_hover_started.connect(func(_m: Variant) -> void: console_label.mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND)
	console_label.meta_hover_ended.connect(func(_m: Variant) -> void: console_label.mouse_default_cursor_shape = Control.CURSOR_ARROW)
	add_child(console_label)

	var input_row := HBoxContainer.new()
	add_child(input_row)
	line_edit = LineEdit.new()
	line_edit.placeholder_text = "输入数值或文本"
	line_edit.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	input_row.add_child(line_edit)
	line_edit.text_submitted.connect(func(_t: String) -> void: _submit_from_edit())

	send_button = Button.new()
	send_button.text = "发送"
	input_row.add_child(send_button)
	send_button.pressed.connect(_submit_from_edit)

	anykey_button = Button.new()
	anykey_button.text = "继续"
	input_row.add_child(anykey_button)
	anykey_button.pressed.connect(submit_any_key)

	_quick_row = HBoxContainer.new()
	_quick_row.visible = show_quick_digits
	add_child(_quick_row)
	for i in range(10):
		var btn := Button.new()
		btn.text = str(i)
		var n := i
		btn.pressed.connect(func() -> void:
			if provider != null:
				submit_numeric_choice(n)
		)
		_quick_row.add_child(btn)


func bind_provider(p_provider: EraRuseraProvider) -> void:
	provider = p_provider
	_ensure_built()
	_last_sig = ""
	_force_refresh = true
	_last_wait_gen = -1
	if provider != null and not provider.error_reported.is_connected(_on_provider_error):
		provider.error_reported.connect(_on_provider_error)
	_set_input_enabled(provider != null and provider.is_running())
	refresh_now(true)
	_refresh_status()


func _process(delta: float) -> void:
	if provider == null or not provider.is_running():
		return
	provider.tick(delta)
	_refresh_accum += delta
	if _force_refresh or _refresh_accum >= refresh_interval_sec:
		refresh_now(false)


func refresh_now(force_bbcode: bool = false) -> void:
	_ensure_built()
	_set_input_enabled(provider != null and provider.is_running())
	if provider == null or not provider.is_running():
		return
	var frame := provider.get_frame()
	if frame.is_empty():
		return
	_last_frame = frame
	var lines: Array = frame.get("lines", []) if frame.get("lines", []) is Array else []
	var btns: Array = frame.get("buttons", []) if frame.get("buttons", []) is Array else []
	_buttons = btns

	var sig := "%s:%s:%s:%s" % [
		str(frame.get("revision", 0)),
		str(frame.get("wait_gen", 0)),
		str(lines.size()),
		str(btns.size()),
	]
	var wg := int(frame.get("wait_gen", 0))
	if wg != _last_wait_gen:
		_last_wait_gen = wg
		_sync_input_defaults(frame)

	if force_bbcode or _force_refresh or sig != _last_sig:
		_last_sig = sig
		_force_refresh = false
		_redraw_console(lines)
	frame_rendered.emit(frame)
	_refresh_status()


func _sync_input_defaults(frame: Dictionary) -> void:
	if line_edit == null:
		return
	var spec := str(frame.get("wait_spec", "none"))
	var def_str := str(frame.get("default_str", ""))
	if spec == "text" and not def_str.is_empty():
		line_edit.text = def_str
	elif spec == "number":
		var mn := int(frame.get("min", 0))
		var mx := int(frame.get("max", 0))
		var has_min := mn > -9000000000000000000
		var has_max := mx < 9000000000000000000 and mx > -9000000000000000000
		if has_min and has_max:
			line_edit.placeholder_text = "%d ~ %d" % [mn, mx]
		elif has_min:
			line_edit.placeholder_text = "不小于 %d" % mn
		elif has_max:
			line_edit.placeholder_text = "不大于 %d" % mx
		else:
			line_edit.placeholder_text = "数值输入"
	elif spec == "text":
		line_edit.placeholder_text = "文本输入"
	elif spec in ["anykey", "enterkey", "timed_anykey"]:
		line_edit.placeholder_text = "按回车继续"


func _redraw_console(lines: Array) -> void:
	if console_label == null:
		return
	var vbar := console_label.get_v_scroll_bar()
	var follow := vbar == null or (vbar.max_value - vbar.value - vbar.page) <= 24.0
	var parts: PackedStringArray = []
	for l in lines:
		if not (l is Dictionary):
			continue
		var line_bb := ""
		var spans: Array = l.get("spans", []) if l.get("spans", []) is Array else []
		for s in spans:
			if not (s is Dictionary):
				continue
			var t := str(s.get("t", "")).replace("[", "[lb]")
			var open_tags: Array[String] = []
			var close_tags: Array[String] = []
			var b_idx := int(s.get("btn", -1))
			if b_idx >= 0:
				open_tags.append("[url=btn:%d]" % b_idx)
				close_tags.push_front("[/url]")
			var col := str(s.get("c", ""))
			if not col.is_empty():
				open_tags.append("[color=%s]" % col)
				close_tags.push_front("[/color]")
			var st := int(s.get("st", 0))
			if (st & 1) != 0:
				open_tags.append("[b]")
				close_tags.push_front("[/b]")
			if (st & 2) != 0:
				open_tags.append("[i]")
				close_tags.push_front("[/i]")
			if (st & 4) != 0:
				open_tags.append("[s]")
				close_tags.push_front("[/s]")
			if (st & 8) != 0:
				open_tags.append("[u]")
				close_tags.push_front("[/u]")
			line_bb += "".join(open_tags) + t + "".join(close_tags)
		var align := int(l.get("align", 0))
		if align == 1:
			line_bb = "[center]" + line_bb + "[/center]"
		elif align == 2:
			line_bb = "[right]" + line_bb + "[/right]"
		var bg := str(l.get("bg", ""))
		if not bg.is_empty():
			line_bb = "[bgcolor=%s]" % bg + line_bb + "[/bgcolor]"
		parts.append(line_bb)
	_last_bbcode = "\n".join(parts)
	console_label.clear()
	console_label.append_text(_last_bbcode)
	if follow:
		console_label.scroll_to_line(max(0, console_label.get_line_count() - 1))


func get_last_bbcode() -> String:
	return _last_bbcode


func _on_meta_clicked(meta: Variant) -> void:
	var ms := str(meta)
	if not ms.begins_with("btn:"):
		return
	var idx := ms.substr(4).to_int()
	if idx < 0 or idx >= _buttons.size() or provider == null:
		return
	var b: Dictionary = _buttons[idx] if _buttons[idx] is Dictionary else {}
	if b.is_empty():
		return
	var err := OK
	if str(b.get("kind", "int")) == "str":
		err = provider.submit_button_str(str(b.get("value", "")))
	else:
		err = provider.submit_button_int(int(b.get("value", 0)))
	if err == OK:
		_pump_after_input()
		_force_refresh = true
		refresh_now(true)


func _pump_after_input(max_ticks: int = 120, max_ms: int = 1500) -> void:
	var t0 := Time.get_ticks_msec()
	for _i in range(max_ticks):
		var st := provider.tick(0.016)
		if st != 1 and st != 2:
			break
		if Time.get_ticks_msec() - t0 >= max_ms:
			break


func submit_numeric_choice(n: int) -> Error:
	if provider == null or not provider.is_running():
		return ERR_UNCONFIGURED
	var frame := _last_frame if not _last_frame.is_empty() else provider.get_frame()
	if bool(frame.get("opening_menu", false)):
		provider.submit_input(n)
	else:
		provider.submit_button_int(n)
	_pump_after_input()
	_force_refresh = true
	refresh_now(true)
	return OK


func _submit_from_edit() -> void:
	if line_edit == null:
		return
	var s := line_edit.text
	if s.is_empty():
		var spec := str(_last_frame.get("wait_spec", ""))
		if spec not in ["number", "text", "anykey"]:
			return
	submit_line(s)


func submit_line(text: String) -> Error:
	if provider == null or not provider.is_running():
		return ERR_UNCONFIGURED
	var err := provider.submit_input(text)
	if err == OK:
		if line_edit != null and text == line_edit.text:
			line_edit.text = ""
		provider.pump_until_settled(60, 0.016)
		_force_refresh = true
		refresh_now(true)
	return err


func submit_any_key() -> Error:
	if provider == null or not provider.is_running():
		return ERR_UNCONFIGURED
	var err := provider.submit_any_key()
	if err == OK:
		provider.pump_until_settled(60, 0.016)
		_force_refresh = true
		refresh_now(true)
	return err


func save_slot(slot: int) -> Error:
	if provider == null or not provider.is_running():
		return ERR_UNCONFIGURED
	var err := provider.save_snapshot_file(provider.get_slot_dir().path_join("slot_%d.snap" % slot))
	_force_refresh = true
	refresh_now(true)
	return err


func load_slot(slot: int) -> Error:
	if provider == null or not provider.is_running():
		return ERR_UNCONFIGURED
	var err := provider.load_snapshot_file(provider.get_slot_dir().path_join("slot_%d.snap" % slot))
	_force_refresh = true
	_last_sig = ""
	refresh_now(true)
	return err


func restart_game() -> Error:
	if provider == null:
		return ERR_UNCONFIGURED
	var err := provider.restart_project()
	_force_refresh = true
	_last_sig = ""
	_last_wait_gen = -1
	refresh_now(true)
	return err


func get_last_frame() -> Dictionary:
	return _last_frame


func click_button_index(index: int) -> Error:
	if provider == null or not provider.is_running():
		return ERR_UNCONFIGURED
	if index < 0 or index >= _buttons.size():
		return ERR_INVALID_PARAMETER
	_on_meta_clicked("btn:%d" % index)
	return OK


func _set_input_enabled(on: bool) -> void:
	_ensure_built()
	line_edit.editable = on
	send_button.disabled = not on
	anykey_button.disabled = not on
	save_menu.disabled = not on
	load_menu.disabled = not on
	restart_button.disabled = not on


func _refresh_status() -> void:
	if status_label == null or provider == null:
		return
	var st_name := "-"
	var spec := "-"
	if not _last_frame.is_empty():
		st_name = str(_last_frame.get("state_name", "-"))
		spec = str(_last_frame.get("wait_spec", "-"))
	status_label.text = "%s · %s" % [st_name, spec]


func _on_provider_error(msg: String) -> void:
	push_warning("Legacy ERB: " + msg)
	if status_label != null:
		status_label.text = "错误"
