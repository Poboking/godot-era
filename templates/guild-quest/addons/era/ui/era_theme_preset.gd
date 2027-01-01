class_name EraThemePreset
extends Resource

## 皮肤预设资源：配色、字号、圆角与间距，可保存为 .tres 一键切换。

@export var bg_color: Color = Color("1e1f29")
@export var panel_color: Color = Color("2a2c3d")
@export var accent_color: Color = Color("7aa2f7")
@export var text_color: Color = Color("e6e8ef")
@export var button_color: Color = Color("333750")
@export var button_hover_color: Color = Color("42486a")
@export var font_size: int = 18
@export var button_min_height: float = 44.0
@export var corner_radius: int = 8
@export var padding: int = 12


func make_font() -> Font:
	var sf := SystemFont.new()
	sf.font_names = PackedStringArray(["Microsoft YaHei", "PingFang SC", "Noto Sans CJK SC", "WenQuanYi Micro Hei"])
	sf.allow_system_fallback = true
	return sf


func _stylebox(color: Color) -> StyleBoxFlat:
	var sb := StyleBoxFlat.new()
	sb.bg_color = color
	sb.set_corner_radius_all(corner_radius)
	sb.set_content_margin_all(padding)
	return sb


func build_theme() -> Theme:
	var t := Theme.new()
	t.default_font = make_font()
	t.default_font_size = font_size

	var sb_btn := _stylebox(button_color)
	var sb_hov := _stylebox(button_hover_color)
	var sb_press := _stylebox(accent_color)
	var sb_dis := _stylebox(button_color.darkened(0.4))
	t.set_stylebox("normal", "Button", sb_btn)
	t.set_stylebox("hover", "Button", sb_hov)
	t.set_stylebox("pressed", "Button", sb_press)
	t.set_stylebox("focus", "Button", sb_hov)
	t.set_stylebox("disabled", "Button", sb_dis)
	t.set_color("font_color", "Button", text_color)
	t.set_color("font_hover_color", "Button", text_color)
	t.set_color("font_pressed_color", "Button", bg_color)
	t.set_color("font_disabled_color", "Button", Color(text_color, 0.4))

	t.set_color("font_color", "Label", text_color)
	t.set_stylebox("panel", "PanelContainer", _stylebox(panel_color))
	return t
