@tool
class_name EraKojoCodeHighlighter
extends CodeHighlighter

## .erakojo 语法高亮（CodeHighlighter）：@指令、井号注释、引号字符串、数值与插值花括号。

const KEYWORDS := [
	"@label", "@meta", "@choice", "@set", "@add", "@let", "@if",
	"@call", "@bg", "@bgm", "@se", "@stage", "@jump", "@end",
]


func _init() -> void:
	var kw := {}
	for k in KEYWORDS:
		kw[k] = Color("7aa2f7")
	keyword_colors = kw
	number_color = Color("e0af68")
	symbol_color = Color("89ddff")
	function_color = Color("7dcfff")
	# 井号到行尾为注释；双引号到下一双引号为字符串
	add_color_region("#", "", Color("565f89"), true)
	add_color_region("\"", "\"", Color("9ece6a"), true)
