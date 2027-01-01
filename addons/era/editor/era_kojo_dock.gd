@tool
class_name EraKojoDock
extends VBoxContainer

## Godot 编辑器右侧「口上」Dock：.erakojo 文件浏览、带高亮的编辑、指定标签 + 初始变量试跑。
## 所有试跑执行都走纯 RefCounted 的 EraKojoDryRun，本类只做控件装配与展示。

var file_option: OptionButton
var label_option: OptionButton
var vars_edit: LineEdit
var code_edit: CodeEdit
var output_label: RichTextLabel
var action_row: HFlowContainer
var status_label: Label

var _dry: EraKojoDryRun
var _files: Array[String] = []


func _init() -> void:
	name = "口上"
	custom_minimum_size = Vector2(360, 480)
	_dry = EraKojoDryRun.new()
	_dry.changed.connect(_refresh_output)
	_build_ui()
	rescan_files()


func _build_ui() -> void:
	if file_option != null:
		return
	var top_row := HBoxContainer.new()
	add_child(top_row)
	file_option = OptionButton.new()
	file_option.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	file_option.item_selected.connect(func(_i: int) -> void: _load_selected_file())
	top_row.add_child(file_option)
	var refresh_btn := Button.new()
	refresh_btn.text = "刷新"
	refresh_btn.pressed.connect(rescan_files)
	top_row.add_child(refresh_btn)

	code_edit = CodeEdit.new()
	code_edit.syntax_highlighter = EraKojoCodeHighlighter.new()
	code_edit.size_flags_vertical = Control.SIZE_EXPAND_FILL
	code_edit.custom_minimum_size = Vector2(0, 180)
	code_edit.gutters_draw_line_numbers = true
	add_child(code_edit)

	var save_row := HBoxContainer.new()
	add_child(save_row)
	var save_btn := Button.new()
	save_btn.text = "保存"
	save_btn.pressed.connect(save_current_file)
	save_row.add_child(save_btn)
	var compile_btn := Button.new()
	compile_btn.text = "校验当前文本"
	compile_btn.pressed.connect(_validate_buffer)
	save_row.add_child(compile_btn)

	var run_row := HBoxContainer.new()
	add_child(run_row)
	label_option = OptionButton.new()
	label_option.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	run_row.add_child(label_option)
	var run_btn := Button.new()
	run_btn.text = "试跑"
	run_btn.pressed.connect(run_dry_from_ui)
	run_row.add_child(run_btn)

	var vars_row := HBoxContainer.new()
	add_child(vars_row)
	var vars_hint := Label.new()
	vars_hint.text = "初始变量JSON:"
	vars_row.add_child(vars_hint)
	vars_edit = LineEdit.new()
	vars_edit.placeholder_text = "{\"money\": 100}"
	vars_edit.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	vars_row.add_child(vars_edit)

	status_label = Label.new()
	status_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	add_child(status_label)

	output_label = RichTextLabel.new()
	output_label.bbcode_enabled = true
	output_label.scroll_following = true
	output_label.custom_minimum_size = Vector2(0, 160)
	output_label.size_flags_vertical = Control.SIZE_EXPAND_FILL
	add_child(output_label)

	action_row = HFlowContainer.new()
	add_child(action_row)


func rescan_files() -> void:
	_files.clear()
	_scan_erakojo("res://", _files)
	_files.sort()
	if file_option == null:
		return
	file_option.clear()
	for f in _files:
		file_option.add_item(f, file_option.item_count)
	if not _files.is_empty():
		_load_selected_file()


func save_current_file() -> Error:
	var path := _current_path()
	if path.is_empty():
		return ERR_FILE_NOT_FOUND
	var f := FileAccess.open(path, FileAccess.WRITE)
	if f == null:
		status_label.text = "保存失败：" + error_string(FileAccess.get_open_error())
		return FileAccess.get_open_error()
	f.store_string(code_edit.text)
	f.close()
	status_label.text = "已保存 " + path
	return OK


func run_dry_from_ui() -> void:
	var init_vars: Dictionary = {}
	var raw_vars := vars_edit.text.strip_edges()
	if not raw_vars.is_empty():
		var parsed = JSON.parse_string(raw_vars)
		if parsed is Dictionary:
			init_vars = parsed
		else:
			status_label.text = "初始变量 JSON 解析失败，已忽略并使用空变量"
	var lbl := ""
	if label_option.selected > 0:
		lbl = str(label_option.get_item_metadata(label_option.selected))
	_dry.load_text(code_edit.text, _current_path().get_file().get_basename())
	if not _dry.compile_errors.is_empty():
		status_label.text = "编译失败：%s" % str(_dry.compile_errors)
		return
	_refresh_labels()
	_dry.start(lbl, init_vars)


func _validate_buffer() -> void:
	_dry.load_text(code_edit.text, "check")
	if _dry.compile_errors.is_empty():
		status_label.text = "语法校验通过（labels=%d）" % _dry.labels.size()
		_refresh_labels()
	else:
		status_label.text = "编译错误：%s" % "\n".join(_dry.compile_errors)


func _load_selected_file() -> void:
	var path := _current_path()
	if path.is_empty() or not FileAccess.file_exists(path):
		return
	code_edit.text = FileAccess.get_file_as_string(path)
	_dry.load_text(code_edit.text, path.get_file().get_basename())
	_refresh_labels()
	status_label.text = "已载入 " + path


func _refresh_labels() -> void:
	if label_option == null:
		return
	label_option.clear()
	label_option.add_item("从头开始")
	label_option.set_item_metadata(0, "")
	for l in _dry.labels:
		label_option.add_item("@" + l)
		label_option.set_item_metadata(label_option.item_count - 1, l)
	label_option.selected = 0


func _refresh_output() -> void:
	if output_label == null:
		return
	var lines: PackedStringArray = []
	for entry in _dry.transcript:
		var kind := str(entry.get("kind", ""))
		match kind:
			"say":
				var sp := str(entry.get("speaker", ""))
				if not sp.is_empty():
					lines.append("[b]%s[/b]：%s" % [_esc(sp), _esc(str(entry.get("text", "")))])
				else:
					lines.append(_esc(str(entry.get("text", ""))))
			"choice":
				lines.append("[color=#7aa2f7]%s[/color]" % _esc(str(entry.get("text", ""))))
				var opts: Array = entry.get("options", [])
				for idx in opts.size():
					lines.append("  %d. %s" % [idx, _esc(str(opts[idx].get("text", "")))])
			"info":
				lines.append("[color=#888888]%s[/color]" % _esc(str(entry.get("text", ""))))
			"warn":
				lines.append("[color=#e0af68]! %s[/color]" % _esc(str(entry.get("text", ""))))
			"end":
				lines.append("[color=#9ece6a]%s[/color]" % _esc(str(entry.get("text", ""))))
	output_label.text = "\n".join(lines)

	for child in action_row.get_children():
		action_row.remove_child(child)
		child.queue_free()
	if _dry.can_advance():
		var next_btn := Button.new()
		next_btn.text = "继续"
		next_btn.pressed.connect(func() -> void: _dry.advance())
		action_row.add_child(next_btn)
	var pending := _dry.get_pending_options()
	for idx in pending.size():
		var b := Button.new()
		b.text = str(pending[idx].get("text", str(idx)))
		var opt_idx := idx
		b.pressed.connect(func() -> void: _dry.choose(opt_idx))
		action_row.add_child(b)


func _current_path() -> String:
	if file_option == null or file_option.selected < 0 or file_option.selected >= _files.size():
		return ""
	return _files[file_option.selected]


static func _esc(s: String) -> String:
	return s.replace("[", "[lb]")


func _scan_erakojo(dir_path: String, out: Array[String]) -> void:
	var d := DirAccess.open(dir_path)
	if d == null:
		return
	d.list_dir_begin()
	var fname := d.get_next()
	while fname != "":
		if not fname.begins_with("."):
			var full := dir_path.path_join(fname)
			if d.current_is_dir():
				if full != "res://addons":
					_scan_erakojo(full, out)
			elif fname.get_extension().to_lower() == "erakojo":
				out.append(full)
		fname = d.get_next()
	d.list_dir_end()
