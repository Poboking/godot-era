@tool
extends EditorPlugin

var _kojo_importer: EraKojoImporter


func _enter_tree() -> void:
	_kojo_importer = EraKojoImporter.new()
	add_import_plugin(_kojo_importer)


func _exit_tree() -> void:
	if _kojo_importer != null:
		remove_import_plugin(_kojo_importer)
		_kojo_importer = null
