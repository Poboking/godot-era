extends EraScreenPage

## 账簿页：示范 EraScreenPage 契约（configure 先于 _ready，关闭发 finished(result)，不直接切场景）。

var _text_label: RichTextLabel


func _on_configure(_data: Dictionary) -> void:
	# configure 阶段数据已就绪，UI 控件在 _ready 统一创建
	pass


func _ready() -> void:
	var bg := PanelContainer.new()
	bg.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	add_child(bg)
	var margin := MarginContainer.new()
	margin.add_theme_constant_override("margin_left", 32)
	margin.add_theme_constant_override("margin_right", 32)
	margin.add_theme_constant_override("margin_top", 24)
	margin.add_theme_constant_override("margin_bottom", 24)
	bg.add_child(margin)

	var vbox := VBoxContainer.new()
	vbox.add_theme_constant_override("separation", 16)
	margin.add_child(vbox)

	var title := Label.new()
	var lines: Array = page_args.get("ledger", []) as Array
	title.text = "公会委托账簿（记录 %d 条）" % lines.size()
	vbox.add_child(title)

	_text_label = RichTextLabel.new()
	_text_label.size_flags_vertical = Control.SIZE_EXPAND_FILL
	_text_label.text = "\n".join(lines) if not lines.is_empty() else "尚无委托结算记录，回大厅接取你的第一份委托吧。"
	vbox.add_child(_text_label)

	var close_btn := Button.new()
	close_btn.text = "返回公会大厅"
	close_btn.pressed.connect(func() -> void: close({"closed": true}))
	vbox.add_child(close_btn)
