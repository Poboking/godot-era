class_name EraConsoleView
extends Control

## 经典 Era 滚动文本流视图：支持 BBCode、历史文本读取，以及可点击的文本内动作链接。

signal link_activated(action_id: Variant)

var _rt: RichTextLabel
var _tokens: Dictionary = {}
var _token_seq: int = 0
var _built: bool = false


func _ensure_built() -> void:
	if _built:
		return
	_built = true
	_rt = RichTextLabel.new()
	_rt.bbcode_enabled = true
	_rt.scroll_following = true
	_rt.selection_enabled = true
	_rt.size_flags_vertical = Control.SIZE_EXPAND_FILL
	_rt.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_rt.custom_minimum_size = Vector2(0, 180)
	add_child(_rt)
	_rt.meta_clicked.connect(_on_meta_clicked)


func append_text(bbcode_text: String, newline: bool = true) -> void:
	_ensure_built()
	_rt.append_text(bbcode_text + ("\n" if newline else ""))


static func esc_bbcode(s: String) -> String:
	return s.replace("[", "[lb]")


func append_plain(text_s: String, newline: bool = true) -> void:
	append_text(esc_bbcode(text_s), newline)


func append_action(text_s: String, action_id: Variant) -> void:
	_ensure_built()
	_token_seq += 1
	var tok := "era_tok_%d" % _token_seq
	_tokens[tok] = action_id
	_rt.append_text("[url=%s][%s][/url]\n" % [tok, esc_bbcode(text_s)])


func get_plain_text() -> String:
	_ensure_built()
	return _rt.get_parsed_text()


func clear_log() -> void:
	_ensure_built()
	_rt.clear()


func _on_meta_clicked(meta: Variant) -> void:
	var key := str(meta)
	if _tokens.has(key):
		link_activated.emit(_tokens[key])
	elif key.begins_with("http"):
		OS.shell_open(key)
