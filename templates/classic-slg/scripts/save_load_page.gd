extends EraScreenPage

## 存档管理弹页：在 save_load_page.tscn 里拖入 3 个 EraSaveSlotRow 实例，脚本只负责绑定到当前游戏。

const SLOT_NODES := [
	"Center/Panel/Margin/VBox/Slot1",
	"Center/Panel/Margin/VBox/Slot2",
	"Center/Panel/Margin/VBox/Slot3",
]


func _ready() -> void:
	var app = ctx.ui if ctx != null else null
	if app == null:
		return
	for path in SLOT_NODES:
		var row := get_node(path)
		if row != null and row.has_method("bind_app"):
			row.bind_app(app, "社团经营物语")


func _on_close_pressed() -> void:
	close({"closed": true})
