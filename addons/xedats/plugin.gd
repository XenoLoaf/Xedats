@tool
extends EditorPlugin

var _inspector_plugin: EditorInspectorPlugin = null
var _midi_inspector_plugin: EditorInspectorPlugin = null
var _baking_dock: Control = null
var _midi_device_dock: Control = null
var _gltf_extension: GLTFDocumentExtension = null
var _generation: int = 0
var _startup_started: bool = false


func _enter_tree() -> void:
	_initialize_editor_features.call_deferred(_generation)


## Builds the editor integration after the script-class and resource caches settle.
func _initialize_editor_features(generation: int = _generation) -> void:
	if _startup_started or not _is_current_entry(generation):
		return
	_startup_started = true
	for frame: int in range(2):
		await get_tree().process_frame
		if not _is_current_entry(generation):
			return
	_register_gltf_extension()
	_load_gltf_distance_band_inspector()
	_load_gltf_propagation_baking_panel()
	_load_midi_note_map_inspector()
	_load_midi_device_panel()


func _is_current_entry(generation: int) -> bool:
	return generation == _generation and is_inside_tree() and not is_queued_for_deletion()


# Cached scripts and global classes can outlive optional source files in the editor.
func _script_exists(script_path: String) -> bool:
	return FileAccess.file_exists(script_path)


func _has_gltf_sources() -> bool:
	return _script_exists(XedatsModuleLoader.GLTF_EXTENSION_SCRIPT_PATH) \
		and _script_exists(XedatsModuleLoader.GLTF_CONFIG_SCRIPT_PATH)


func _exit_tree() -> void:
	# Invalidate both deferred calls and coroutines waiting on a previous entry.
	_generation += 1
	_startup_started = false
	_unregister_gltf_extension()

	if _inspector_plugin != null:
		remove_inspector_plugin(_inspector_plugin)
		_inspector_plugin = null

	if _midi_inspector_plugin != null:
		_midi_inspector_plugin.call(&"close_editors")
		remove_inspector_plugin(_midi_inspector_plugin)
		_midi_inspector_plugin = null

	if _baking_dock != null:
		remove_control_from_docks(_baking_dock)
		_baking_dock.queue_free()
		_baking_dock = null

	if _midi_device_dock != null:
		remove_control_from_bottom_panel(_midi_device_dock)
		_midi_device_dock.queue_free()
		_midi_device_dock = null


func _load_gltf_distance_band_inspector() -> void:
	if not _has_gltf_sources():
		return
	if not _script_exists("res://addons/xedats/GLTF/xedats_distance_band_profile.gd"):
		return
	if not _script_exists("res://addons/xedats/editor/distance_band_profile_preview.gd"):
		return
	var script_path: String = "res://addons/xedats/editor/distance_band_profile_inspector_plugin.gd"
	if not _script_exists(script_path):
		return
	var script: Script = load(script_path) as Script
	if script == null or not script.can_instantiate():
		return
	_inspector_plugin = script.new() as EditorInspectorPlugin
	if _inspector_plugin != null:
		add_inspector_plugin(_inspector_plugin)


func _load_gltf_propagation_baking_panel() -> void:
	if not _has_gltf_sources():
		return
	if not _script_exists("res://addons/xedats/GLTF/xedats_precomputed_propagation_profile.gd"):
		return
	var script_path: String = "res://addons/xedats/editor/propagation_baking_panel.gd"
	if not _script_exists(script_path):
		return
	var script: Script = load(script_path) as Script
	if script == null or not script.can_instantiate():
		return
	_baking_dock = script.new() as Control
	if _baking_dock != null:
		_baking_dock.name = "Propagation Baker"
		add_control_to_dock(DOCK_SLOT_RIGHT_UL, _baking_dock)


func _load_midi_note_map_inspector() -> void:
	if not _script_exists(XedatsModuleLoader.MIDI_SEQUENCE_SCRIPT_PATH):
		return
	if not _script_exists("res://addons/xedats/MIDI/MidiNoteMap.gd"):
		return
	if not _script_exists("res://addons/xedats/editor/midi_note_map_visual_editor.gd"):
		return
	var script_path: String = "res://addons/xedats/editor/midi_note_map_inspector_plugin.gd"
	if not _script_exists(script_path):
		return
	var script: Script = load(script_path) as Script
	if script == null or not script.can_instantiate():
		return
	_midi_inspector_plugin = script.new() as EditorInspectorPlugin
	if _midi_inspector_plugin != null:
		add_inspector_plugin(_midi_inspector_plugin)


func _load_midi_device_panel() -> void:
	if not _script_exists(XedatsModuleLoader.MIDI_SEQUENCE_SCRIPT_PATH):
		return
	var script_path: String = "res://addons/xedats/editor/midi_device_panel.gd"
	if not _script_exists(script_path):
		return
	var script: Script = load(script_path) as Script
	if script == null or not script.can_instantiate():
		return
	_midi_device_dock = script.new() as Control
	if _midi_device_dock != null:
		_midi_device_dock.name = "MIDI Manager"
		add_control_to_bottom_panel(_midi_device_dock, "MIDI Manager")


## Registers the optional glTF import extension with the editor session.
func _register_gltf_extension() -> void:
	if _gltf_extension != null:
		return
	if not _has_gltf_sources():
		return
	var script_path: String = XedatsModuleLoader.GLTF_EXTENSION_SCRIPT_PATH
	var script: Script = load(script_path) as Script
	if script == null or not script.can_instantiate():
		return
	var extension: GLTFDocumentExtension = script.new() as GLTFDocumentExtension
	if extension == null:
		return
	GLTFDocument.register_gltf_document_extension(extension)
	_gltf_extension = extension


## Unregisters the optional glTF import extension.
func _unregister_gltf_extension() -> void:
	if _gltf_extension == null:
		return
	GLTFDocument.unregister_gltf_document_extension(_gltf_extension)
	_gltf_extension = null
