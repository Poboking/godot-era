class_name EraLegacyConsoleView
extends VBoxContainer

## Legacy ERB 控制台界面：承载 EraRuseraProvider 的文本流、文本/整数输入与 0-9 快捷菜单键。
## 纯界面节点：不持有游戏逻辑，可在原版 Godot 挂载（此时显示提示，输入按钮禁用）。

var provider: EraRuseraProvider = null
var console_label: RichTextLabel = null
var line_edit: LineEdit = null
var send_button: Button = null
var status_label: Label = null

var max_buffer_chars: int = 200000
var _buffer: String = ""


func _ready() -> void:
	_ensure_built()
	_set_input_enabled(provider != null and provider.is_running())
	_refresh_status()


func _ensure_built() -> void:
	if console_label != null:
		return
	status_label = Label.new()
	status_label.text = "Legacy ERB"
	add_child(status_label)

	console_label = RichTextLabel.new()
	console_label.bbcode_enabled = false
	console_label.size_flags_vertical = Control.SIZE_EXPAND_FILL
	console_label.custom_minimum_size = Vector2(0, 320)
	console_label.scroll_following = true
	add_child(console_label)

	var input_row := HBoxContainer.new()
	add_child(input_row)
	line_edit = LineEdit.new()
	line_edit.placeholder_text = "输入数值或文本后回车提交…"
	line_edit.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	input_row.add_child(line_edit)
	line_edit.text_submitted.connect(func(_t: String) -> void: _submit_from_edit())

	send_button = Button.new()
	send_button.text = "发送"
	input_row.add_child(send_button)
	send_button.pressed.connect(_submit_from_edit)

	var quick_row := HBoxContainer.new()
	add_child(quick_row)
	for i in range(10):
		var btn := Button.new()
		btn.text = str(i)
		var n := i
		btn.pressed.connect(func() -> void:
			if provider != null:
				provider.submit_input(n)
		)
		quick_row.add_child(btn)


func bind_provider(p_provider: EraRuseraProvider) -> void:
	provider = p_provider
	_ensure_built()
	if provider != null and not provider.error_reported.is_connected(_on_provider_error):
		provider.error_reported.connect(_on_provider_error)
	_set_input_enabled(provider != null and provider.is_running())
	_refresh_status()


func _process(delta: float) -> void:
	if provider == null or not provider.is_running():
		return
	provider.tick(delta)
	var txt := provider.take_console_text()
	if not txt.is_empty():
		_buffer += txt
		if _buffer.length() > max_buffer_chars:
			_buffer = _buffer.substr(_buffer.length() - max_buffer_chars)
		if console_label != null:
			console_label.text = _buffer
	_refresh_status()


func _submit_from_edit() -> void:
	if line_edit == null:
		return
	var s := line_edit.text.strip_edges()
	if s.is_empty():
		return
	if submit_line(s) == OK:
		line_edit.text = ""


func submit_line(text: String) -> Error:
	if provider == null or not provider.is_running():
		return ERR_UNCONFIGURED
	return provider.submit_input(text)


func _set_input_enabled(on: bool) -> void:
	_ensure_built()
	line_edit.editable = on
	send_button.disabled = not on


func _refresh_status() -> void:
	if status_label == null or provider == null:
		return
	var d := provider.get_diagnostics()
	var session: Dictionary = d.get("session", {}) if d.get("session", {}) is Dictionary else {}
	status_label.text = "Legacy ERB · state=%s · waiting=%s" % [str(session.get("state", "-")), str(session.get("waiting_code", "-"))]


func _on_provider_error(msg: String) -> void:
	_buffer += "\n[Error] " + msg + "\n"
	if console_label != null:
		console_label.text = _buffer
