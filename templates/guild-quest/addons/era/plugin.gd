@tool
extends EditorPlugin

var _kojo_importer: EraKojoImporter
var _kojo_dock: EraKojoDock


func _enter_tree() -> void:
	_kojo_importer = EraKojoImporter.new()
	add_import_plugin(_kojo_importer)
	_kojo_dock = EraKojoDock.new()
	add_control_to_dock(DOCK_SLOT_RIGHT_UL, _kojo_dock)


func _exit_tree() -> void:
	if _kojo_importer != null:
		remove_import_plugin(_kojo_importer)
		_kojo_importer = null
	if _kojo_dock != null:
		remove_control_from_docks(_kojo_dock)
		_kojo_dock.queue_free()
		_kojo_dock = null
