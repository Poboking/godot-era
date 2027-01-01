@tool
class_name EraKojoResource
extends Resource

## 由 .erakojo 编译得到的口上脚本资源（行表 + 标签寻址，可按游标恢复任意行）。

@export var script_id: String = ""
@export var first_line: String = ""
## line_id(String) -> 行数据 Dictionary（say / choice / branch / set / add / call / jump / end）
@export var lines: Dictionary = {}
## label 名称 -> line_id（标签位于末尾无后续行时映射为 "" 表示直接结束）
@export var labels: Dictionary = {}
@export var script_meta: Dictionary = {}
