@tool
class_name EraKojoImporter
extends EditorImportPlugin

## Godot 编辑器导入器：把工程里的 *.erakojo 文件编译成 EraKojoResource（.tres），
## 导入后可直接用 ResourceLoader.load("res://xxx.erakojo") 或 preload 获取。


func _get_importer_name() -> String:
	return "godot_era.kojo"


func _get_visible_name() -> String:
	return "Era Kojo Script (.erakojo)"


func _get_recognized_extensions() -> PackedStringArray:
	return PackedStringArray(["erakojo"])


func _get_save_extension() -> String:
	return "tres"


func _get_resource_type() -> String:
	return "Resource"


func _get_preset_count() -> int:
	return 1


func _get_preset_name(preset_index: int) -> String:
	return "Default"


func _get_priority() -> float:
	return 1.0


func _get_import_order() -> int:
	return 0


func _get_import_options(path: String, preset_index: int) -> Array[Dictionary]:
	return []


func _get_option_visibility(path: String, option_name: StringName, options: Dictionary) -> bool:
	return true


func _import(source_file: String, save_path: String, options: Dictionary, platform_variants: Array[String], gen_files: Array[String]) -> Error:
	if not FileAccess.file_exists(source_file):
		return ERR_FILE_CANT_OPEN
	var text := FileAccess.get_file_as_string(source_file)
	var base_name := source_file.get_file().get_basename()
	var result := EraKojoCompiler.compile_string(text, base_name)
	var errs: Array = result["errors"]
	if not errs.is_empty():
		for e in errs:
			push_error("[EraKojo] %s (%s)" % [str(e), source_file])
		return ERR_PARSE_ERROR
	EraKojoCompiler.merge_consecutive_choices(result["resource"])
	return ResourceSaver.save(result["resource"], save_path + "." + _get_save_extension())
