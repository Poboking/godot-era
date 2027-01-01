extends EraScreenPage

## 账簿页：全部控件在 ledger_page.tscn 中可视化编辑，脚本只做数据填充与关闭信号。

@onready var _title_label: Label = $Panel/Margin/VBox/TitleLabel
@onready var _log_text: RichTextLabel = $Panel/Margin/VBox/LogText


func _ready() -> void:
	var lines: Array = page_args.get("ledger", []) as Array
	_title_label.text = "公会委托账簿（记录 %d 条）" % lines.size()
	_log_text.text = "\n".join(lines) if not lines.is_empty() else "尚无委托结算记录，回大厅接取你的第一份委托吧。"


func _on_close_pressed() -> void:
	close({"closed": true})
