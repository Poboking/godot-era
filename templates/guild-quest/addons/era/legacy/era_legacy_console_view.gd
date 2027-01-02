class_name EraLegacyConsoleView
extends VBoxContainer

## Legacy ERB 控制台界面：把 Rusera 控制台渲染成带颜色/粗体/对齐与内联可点击按钮的文本流。
## 支持文本/数值输入、任意键确认、内存快照槽位与重开；未挂接内核模块时按钮安全禁用。

signal frame_rendered(frame: Dictionary)

var provider: EraRuseraProvider = null
var title_label: Label = null
var status_label: Label = null
var console_label: RichTextLabel = null
var island_label: RichTextLabel = null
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
var _stage_host: Control = null
var _bg_img_layer: Control = null
var _gfx_layer: Control = null
var _native_scroll: ScrollContainer = null
var _native_flow: HFlowContainer = null
var _bg_box: StyleBoxFlat = null
var _last_gfx_sig: String = ""
var _island_sig: int = -1
var _cbg_buttons: Array = []
var _gfx_tex_cache: Dictionary = {}
var _img_tex_cache: Dictionary = {}
var _white_tex: ImageTexture = null
var _blank_tex: ImageTexture = null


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

	_stage_host = Control.new()
	_stage_host.size_flags_vertical = Control.SIZE_EXPAND_FILL
	_stage_host.custom_minimum_size = Vector2(0, 320)
	add_child(_stage_host)

	_bg_img_layer = Control.new()
	_bg_img_layer.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_stage_host.add_child(_bg_img_layer)
	_bg_img_layer.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)

	_gfx_layer = Control.new()
	_gfx_layer.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_stage_host.add_child(_gfx_layer)
	_gfx_layer.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)

	console_label = RichTextLabel.new()
	console_label.bbcode_enabled = true
	console_label.selection_enabled = true
	console_label.scroll_following = true
	console_label.add_theme_color_override("default_color", Color(0.92, 0.92, 0.92))
	_bg_box = StyleBoxFlat.new()
	_bg_box.bg_color = Color(0.11, 0.11, 0.12, 1.0)
	_bg_box.content_margin_left = 10.0
	_bg_box.content_margin_right = 10.0
	_bg_box.content_margin_top = 8.0
	_bg_box.content_margin_bottom = 8.0
	_bg_box.set_corner_radius_all(4)
	console_label.add_theme_stylebox_override("normal", _bg_box)
	console_label.size_flags_vertical = Control.SIZE_EXPAND_FILL
	console_label.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	console_label.meta_clicked.connect(_on_meta_clicked)
	console_label.meta_hover_started.connect(func(_m: Variant) -> void: console_label.mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND)
	console_label.meta_hover_ended.connect(func(_m: Variant) -> void: console_label.mouse_default_cursor_shape = Control.CURSOR_ARROW)
	console_label.gui_input.connect(_on_console_gui_input)
	_stage_host.add_child(console_label)
	console_label.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)

	island_label = RichTextLabel.new()
	island_label.bbcode_enabled = true
	island_label.scroll_active = true
	island_label.visible = false
	island_label.mouse_filter = Control.MOUSE_FILTER_STOP
	island_label.add_theme_color_override("default_color", Color(0.92, 0.92, 0.92))
	var isl_bg := StyleBoxFlat.new()
	isl_bg.bg_color = Color(0.08, 0.09, 0.12, 0.92)
	isl_bg.content_margin_left = 8.0
	isl_bg.content_margin_right = 8.0
	isl_bg.content_margin_top = 6.0
	isl_bg.content_margin_bottom = 6.0
	isl_bg.set_corner_radius_all(4)
	island_label.add_theme_stylebox_override("normal", isl_bg)
	island_label.anchor_left = 1.0
	island_label.anchor_right = 1.0
	island_label.offset_left = -428.0
	island_label.offset_right = -12.0
	island_label.offset_top = 12.0
	island_label.offset_bottom = 196.0
	island_label.meta_clicked.connect(_on_meta_clicked)
	_stage_host.add_child(island_label)

	_native_scroll = ScrollContainer.new()
	_native_scroll.visible = false
	_native_scroll.custom_minimum_size = Vector2(0, 108)
	_native_scroll.vertical_scroll_mode = ScrollContainer.SCROLL_MODE_AUTO
	_native_flow = HFlowContainer.new()
	_native_flow.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_native_flow.add_theme_constant_override("h_separation", 4)
	_native_flow.add_theme_constant_override("v_separation", 4)
	_native_scroll.add_child(_native_flow)
	add_child(_native_scroll)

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
	_last_gfx_sig = ""
	_island_sig = -1
	_cbg_buttons.clear()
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

	var tail_hash := 0
	for i in range(maxi(0, lines.size() - 10), lines.size()):
		tail_hash = tail_hash * 31 + str(lines[i]).hash()
	var gfx_sig := str(frame.get("gfx_sig", ""))
	var sig := "%s:%s:%s:%s:%s:%s" % [
		str(frame.get("revision", 0)),
		str(frame.get("wait_gen", 0)),
		str(lines.size()),
		str(btns.size()),
		str(tail_hash),
		gfx_sig,
	]
	var wg := int(frame.get("wait_gen", 0))
	if wg != _last_wait_gen:
		_last_wait_gen = wg
		_sync_input_defaults(frame)

	var theme: Dictionary = frame.get("theme", {}) if frame.get("theme", {}) is Dictionary else {}
	_apply_theme(theme)
	if force_bbcode or _force_refresh or gfx_sig != _last_gfx_sig:
		_last_gfx_sig = gfx_sig
		_refresh_gfx(frame.get("gfx", []) if frame.get("gfx", []) is Array else [], frame.get("stage_extras", {}) if frame.get("stage_extras", {}) is Dictionary else {})

	if force_bbcode or _force_refresh or sig != _last_sig:
		_last_sig = sig
		_force_refresh = false
		_redraw_console(lines, theme)

	var isl: Array = frame.get("islands", []) if frame.get("islands", []) is Array else []
	var isl_sig := 0
	if not isl.is_empty():
		isl_sig = str(isl).hash()
	if isl.is_empty():
		island_label.visible = false
	else:
		island_label.visible = true
		if isl_sig != _island_sig or force_bbcode:
			_island_sig = isl_sig
			_render_lines_into(island_label, isl, theme)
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


func _apply_theme(theme: Dictionary) -> void:
	if theme.is_empty() or console_label == null:
		return
	var fs := clampf(float(theme.get("font_size", 18.0)), 11.0, 64.0)
	console_label.add_theme_font_size_override("normal_font_size", int(round(fs)))
	island_label.add_theme_font_size_override("normal_font_size", maxi(12, int(round(fs))))
	var fore := Color(str(theme.get("fore", "#c0c0c0")))
	console_label.add_theme_color_override("default_color", fore)
	var back := Color(str(theme.get("back", "#000000")))
	if _gfx_layer != null and _gfx_layer.get_child_count() > 0:
		back.a = 0.0
	if _bg_box != null:
		_bg_box.bg_color = back


func _redraw_console(lines: Array, theme: Dictionary = {}) -> void:
	if console_label == null:
		return
	_render_lines_into(console_label, lines, theme)
	_last_bbcode = _build_bbcode(lines)


func _build_bbcode(lines: Array) -> String:
	var parts: PackedStringArray = []
	for l in lines:
		if not (l is Dictionary):
			continue
		var line_bb := ""
		var nodes: Array = l.get("nodes", []) if l.get("nodes", []) is Array else []
		var has_rich := false
		for n in nodes:
			if n is Dictionary and str(n.get("k", "text")) != "text":
				has_rich = true
				break
		if has_rich:
			for n in nodes:
				if not (n is Dictionary):
					continue
				var b_idx := int(n.get("btn", -1))
				if str(n.get("k", "text")) == "text":
					var t := str(n.get("t", "")).replace("[", "[lb]")
					if b_idx >= 0:
						line_bb += "[url=btn:%d]" % b_idx + t + "[/url]"
					else:
						line_bb += t
				elif b_idx >= 0:
					line_bb += "[url=btn:%d]·[/url]" % b_idx
		else:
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
		parts.append(line_bb)
	return "\n".join(parts)


func _render_lines_into(rtl: RichTextLabel, lines: Array, _theme: Dictionary) -> void:
	if rtl == null:
		return
	var vbar := rtl.get_v_scroll_bar()
	var follow := vbar == null or (vbar.max_value - vbar.value - vbar.page) <= 24.0
	rtl.clear()
	var first := true
	for l in lines:
		if not (l is Dictionary):
			continue
		if not first:
			rtl.newline()
		first = false
		var nodes: Array = l.get("nodes", []) if l.get("nodes", []) is Array else []
		var has_rich := false
		for n in nodes:
			if n is Dictionary and str(n.get("k", "text")) != "text":
				has_rich = true
				break
		if has_rich:
			_append_nodes_into(rtl, nodes)
		else:
			rtl.append_text(_line_spans_bbcode(l))
	if follow:
		rtl.scroll_to_line(maxi(0, rtl.get_line_count() - 1))


func _line_spans_bbcode(l: Dictionary) -> String:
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
	return line_bb


func _append_nodes_into(rtl: RichTextLabel, nodes: Array) -> void:
	for n in nodes:
		if not (n is Dictionary):
			continue
		var k := str(n.get("k", "text"))
		var btn := int(n.get("btn", -1))
		var pushed := 0
		if btn >= 0:
			rtl.push_meta("btn:%d" % btn, RichTextLabel.META_UNDERLINE_ON_HOVER, "")
			pushed += 1
		var col_s := str(n.get("c", ""))
		if not col_s.is_empty():
			rtl.push_color(Color(col_s))
			pushed += 1
		var st := int(n.get("st", 0))
		if (st & 1) != 0:
			rtl.push_bold()
			pushed += 1
		if (st & 2) != 0:
			rtl.push_italics()
			pushed += 1
		if (st & 4) != 0:
			rtl.push_strikethrough()
			pushed += 1
		if (st & 8) != 0:
			rtl.push_underline()
			pushed += 1

		if k == "text":
			var t := str(n.get("t", ""))
			if not t.is_empty():
				rtl.append_text(t.replace("[", "[lb]"))
		elif k == "img":
			var path := str(n.get("path", ""))
			var tex: ImageTexture = _get_image_texture(path) if not path.is_empty() else null
			if tex == null:
				var src_name := str(n.get("src", "图片")).get_file()
				rtl.append_text(("[图:%s]" % src_name).replace("[", "[lb]").replace("]", "[rb]"))
			else:
				var ts := tex.get_size()
				var w := float(n.get("w", 0))
				var h := float(n.get("h", 0))
				if w <= 0.0 and h <= 0.0:
					w = ts.x
					h = ts.y
				elif w <= 0.0:
					w = h * ts.x / maxf(1.0, ts.y)
				elif h <= 0.0:
					h = w * ts.y / maxf(1.0, ts.x)
				var max_w := maxf(320.0, rtl.size.x * 0.92)
				var max_h := maxf(180.0, rtl.size.y * 0.62)
				if w > max_w:
					h = h * max_w / w
					w = max_w
				if h > max_h:
					w = w * max_h / h
					h = max_h
				rtl.add_image(tex, maxf(1.0, w), maxf(1.0, h), Color(1, 1, 1, 1), 5)
		elif k == "space":
			var sw := maxf(1.0, float(n.get("w", 4)))
			rtl.add_image(_get_blank_tex(), sw, 1.0, Color(1, 1, 1, 0), 5)
		elif k == "shape":
			var rw := maxf(1.0, float(n.get("w", 2)))
			var rh := maxf(1.0, float(n.get("h", 2)))
			rtl.add_image(_get_white_tex(), rw, rh, Color(str(n.get("c", "#c0c0c0"))), 5)

		for _i in range(pushed):
			rtl.pop()


func _get_white_tex() -> ImageTexture:
	if _white_tex == null:
		var img := Image.create(1, 1, false, Image.FORMAT_RGBA8)
		img.fill(Color(1, 1, 1, 1))
		_white_tex = ImageTexture.create_from_image(img)
	return _white_tex


func _get_blank_tex() -> ImageTexture:
	if _blank_tex == null:
		var img := Image.create(1, 1, false, Image.FORMAT_RGBA8)
		img.fill(Color(1, 1, 1, 0))
		_blank_tex = ImageTexture.create_from_image(img)
	return _blank_tex


func _get_image_texture(path: String) -> ImageTexture:
	if path.is_empty():
		return null
	if _img_tex_cache.has(path):
		var cached = _img_tex_cache[path]
		return cached if cached is ImageTexture else null
	var img := Image.new()
	var err := img.load(path)
	var tex: ImageTexture = null
	if err == OK and img.get_width() > 0 and img.get_height() > 0:
		tex = ImageTexture.create_from_image(img)
	_img_tex_cache[path] = tex
	return tex


static func _i32_from_u32(v: int) -> int:
	return v - 4294967296 if v >= 2147483648 else v


func _refresh_gfx(meta_layers: Array, extras: Dictionary = {}) -> void:
	if _bg_img_layer != null:
		for c in _bg_img_layer.get_children():
			_bg_img_layer.remove_child(c)
			c.queue_free()
		var bgs: Array = extras.get("bg_images", []) if extras.get("bg_images", []) is Array else []
		for b in bgs:
			if not (b is Dictionary):
				continue
			var bpath := str(b.get("path", ""))
			if bpath.is_empty():
				continue
			var btex := _get_image_texture(bpath)
			if btex == null:
				continue
			var br := TextureRect.new()
			br.texture = btex
			br.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
			br.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_COVERED
			br.mouse_filter = Control.MOUSE_FILTER_IGNORE
			br.modulate = Color(1, 1, 1, clampf(float(b.get("opacity", 255)) / 255.0, 0.0, 1.0))
			_bg_img_layer.add_child(br)
			br.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)

	if _native_scroll != null and _native_flow != null:
		for c in _native_flow.get_children():
			_native_flow.remove_child(c)
			c.queue_free()
		var nshapes: Array = extras.get("native_shapes", []) if extras.get("native_shapes", []) is Array else []
		var nimgs: Array = extras.get("print_imgs", []) if extras.get("print_imgs", []) is Array else []
		for s in nshapes:
			if not (s is Dictionary):
				continue
			if str(s.get("kind", "")) == "rect":
				var cr := ColorRect.new()
				cr.color = Color(str(s.get("c", "#c0c0c0")))
				cr.custom_minimum_size = Vector2(clampf(float(s.get("w", 10)), 1.0, 420.0), clampf(float(s.get("h", 4)), 2.0, 90.0))
				_native_flow.add_child(cr)
			else:
				var spc := Control.new()
				spc.custom_minimum_size = Vector2(clampf(float(s.get("w", 8)), 1.0, 600.0), 4.0)
				spc.mouse_filter = Control.MOUSE_FILTER_IGNORE
				_native_flow.add_child(spc)
		for im in nimgs:
			if not (im is Dictionary):
				continue
			var ip := str(im.get("path", ""))
			var itex: ImageTexture = _get_image_texture(ip) if not ip.is_empty() else null
			if itex == null:
				continue
			var trn := TextureRect.new()
			trn.texture = itex
			trn.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
			trn.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
			var tsz := itex.get_size()
			var ih := clampf(float(im.get("h", 0)) if float(im.get("h", 0)) > 0.0 else 90.0, 16.0, 96.0)
			var iw := clampf(float(im.get("w", 0)) if float(im.get("w", 0)) > 0.0 else ih * tsz.x / maxf(1.0, tsz.y), 16.0, 260.0)
			trn.custom_minimum_size = Vector2(iw, ih)
			_native_flow.add_child(trn)
		_native_scroll.visible = _native_flow.get_child_count() > 0

	if _gfx_layer == null:
		return
	for c in _gfx_layer.get_children():
		_gfx_layer.remove_child(c)
		c.queue_free()
	_cbg_buttons.clear()
	if meta_layers.is_empty() or provider == null or not provider.has_method("get_gfx_bytes"):
		if _bg_box != null:
			_bg_box.bg_color.a = 1.0
		return
	var bytes: PackedByteArray = provider.get_gfx_bytes()
	if bytes.size() < 4:
		return
	var spb := StreamPeerBuffer.new()
	spb.big_endian = false
	spb.data_array = bytes
	var count := int(spb.get_u32())
	if count > 4096:
		return
	var new_cache: Dictionary = {}
	for _i in range(count):
		if spb.get_position() + 68 > bytes.size():
			break
		var id := int(spb.get_u32())
		var z := _i32_from_u32(int(spb.get_u32()))
		var x := _i32_from_u32(int(spb.get_u32()))
		var y := _i32_from_u32(int(spb.get_u32()))
		var dst_w := _i32_from_u32(int(spb.get_u32()))
		var dst_h := _i32_from_u32(int(spb.get_u32()))
		var w := _i32_from_u32(int(spb.get_u32()))
		var h := _i32_from_u32(int(spb.get_u32()))
		var sx := _i32_from_u32(int(spb.get_u32()))
		var sy := _i32_from_u32(int(spb.get_u32()))
		var sw := _i32_from_u32(int(spb.get_u32()))
		var sh := _i32_from_u32(int(spb.get_u32()))
		var tint := int(spb.get_u32())
		var opacity := int(spb.get_u8())
		var visible_flag := int(spb.get_u8()) != 0
		var is_btn := int(spb.get_u8()) != 0
		spb.get_u8()
		var btn_val := _i32_from_u32(int(spb.get_u32()))
		var tip_len := int(spb.get_u32())
		var tip_res: Array = spb.get_data(mini(tip_len, maxi(0, bytes.size() - spb.get_position())))
		var tip_bytes: PackedByteArray = tip_res[1]
		var tip := tip_bytes.get_string_from_utf8()
		var pix_len := maxi(0, w * h * 4)
		if spb.get_position() + pix_len > bytes.size() or w <= 0 or h <= 0:
			break
		var pix_res: Array = spb.get_data(pix_len)
		var rgba: PackedByteArray = pix_res[1]

		var base_tex: ImageTexture = new_cache.get(id, null)
		if base_tex == null:
			var img := Image.create_from_data(w, h, false, Image.FORMAT_RGBA8, rgba)
			if img == null or img.is_empty():
				continue
			base_tex = ImageTexture.create_from_image(img)
			new_cache[id] = base_tex
		var draw_tex: Texture2D = base_tex
		if sw > 0 and sh > 0:
			var at := AtlasTexture.new()
			at.atlas = base_tex
			at.region = Rect2(float(sx), float(sy), float(sw), float(sh))
			draw_tex = at
		var tr := TextureRect.new()
		tr.texture = draw_tex
		tr.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
		tr.stretch_mode = TextureRect.STRETCH_SCALE
		tr.mouse_filter = Control.MOUSE_FILTER_IGNORE
		var dw := dst_w if dst_w > 0 else (sw if sw > 0 else w)
		var dh := dst_h if dst_h > 0 else (sh if sh > 0 else h)
		tr.position = Vector2(float(x), float(y))
		tr.size = Vector2(float(dw), float(dh))
		tr.visible = visible_flag
		var a := float(opacity) / 255.0
		if tint != 0:
			var tr_col := float((tint >> 16) & 255) / 255.0
			var tg_col := float((tint >> 8) & 255) / 255.0
			var tb_col := float(tint & 255) / 255.0
			tr.modulate = Color(tr_col, tg_col, tb_col, a)
		else:
			tr.modulate = Color(1, 1, 1, a)
		tr.set_meta("z", z)
		tr.set_meta("seq", _i)
		_gfx_layer.add_child(tr)
		if is_btn and dw > 0 and dh > 0:
			_cbg_buttons.append({"rect": Rect2(float(x), float(y), float(dw), float(dh)), "value": btn_val, "tooltip": tip, "z": z, "seq": _i})
	_gfx_tex_cache = new_cache
	var order: Array = _gfx_layer.get_children()
	order.sort_custom(func(a: Node, b: Node) -> bool:
		var za := int(a.get_meta("z", 0))
		var zb := int(b.get_meta("z", 0))
		if za == zb:
			return int(a.get_meta("seq", 0)) < int(b.get_meta("seq", 0))
		return za < zb
	)
	for idx in range(order.size()):
		_gfx_layer.move_child(order[idx], idx)
	_cbg_buttons.sort_custom(func(a: Dictionary, b: Dictionary) -> bool:
		var za := int(a.get("z", 0))
		var zb := int(b.get("z", 0))
		if za == zb:
			return int(a.get("seq", 0)) < int(b.get("seq", 0))
		return za < zb
	)
	if _bg_box != null and _gfx_layer.get_child_count() > 0:
		_bg_box.bg_color.a = 0.0


func _on_console_gui_input(event: InputEvent) -> void:
	if not (event is InputEventMouseButton):
		return
	var mb := event as InputEventMouseButton
	if mb.button_index != MOUSE_BUTTON_LEFT or not mb.pressed:
		return
	if _cbg_buttons.is_empty() or provider == null:
		return
	for i in range(_cbg_buttons.size() - 1, -1, -1):
		var entry: Dictionary = _cbg_buttons[i]
		var r: Rect2 = entry["rect"]
		if r.has_point(mb.position):
			var cx := int(mb.position.x)
			var cy := int(mb.position.y)
			var err := provider.submit_cbg_click(int(entry["value"]), cx, cy, int(console_label.size.y))
			if err == OK:
				_pump_after_input()
				_force_refresh = true
				refresh_now(true)
			accept_event()
			return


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
