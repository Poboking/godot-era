class_name EraScreenPage
extends Control

## 复杂页面的标准契约：
## 宿主先调用 configure(data, ctx)（此时 page_args 与 ctx 就绪），再 add_child 进入场景树触发 _ready()。
## 页面内不直接切主场景、不读全局单例；完成后发 finished(result) 或调用 close(result)。

signal finished(result: Variant)

var ctx = null
var page_args: Dictionary = {}


func configure(data: Dictionary, p_ctx) -> void:
	ctx = p_ctx
	page_args = data.duplicate(true)
	_on_configure(data)


func _on_configure(_data: Dictionary) -> void:
	pass


func close(result: Variant = null) -> void:
	finished.emit(result)
