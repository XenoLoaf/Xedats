## Temporary editor plugin for the disposable full installation only.
@tool
extends EditorPlugin

const PanelScript = preload("res://addons/xedats/editor/midi_device_panel.gd")
const BakerScript = preload("res://addons/xedats/editor/propagation_baking_panel.gd")
var _checks: int = 0
var _failed: int = 0
var _panels: Array[WeakRef] = []
var _bakers: Array[WeakRef] = []


class FakeDriver:
	func get_name() -> String:
		return "Unsupported"


# Count registration attempts without installing duplicate controls in the editor.
class Probe extends "res://addons/xedats/plugin.gd":
	var attempts: int = 0

	func _register_gltf_extension() -> void:
		attempts += 1

	func _load_gltf_distance_band_inspector() -> void:
		pass

	func _load_gltf_propagation_baking_panel() -> void:
		pass

	func _load_midi_note_map_inspector() -> void:
		pass

	func _load_midi_device_panel() -> void:
		pass


class Partial extends "res://addons/xedats/plugin.gd":
	var missing: Array[String] = []

	func _script_exists(path: String) -> bool:
		return path not in missing and super._script_exists(path)


func _enter_tree() -> void:
	_run.call_deferred()


func _check(result: bool, message: String) -> void:
	_checks += 1
	if not result:
		_failed += 1
		printerr("FAIL: ", message)


func _frames(count: int) -> void:
	for i: int in range(count):
		await get_tree().process_frame


func _added(node: Node) -> void:
	if node.get_script() == PanelScript:
		# SceneTree.node_added runs before Control._ready.
		node._driver = FakeDriver.new()
		_panels.append(weakref(node))
	elif node.get_script() == BakerScript:
		_bakers.append(weakref(node))


func _run() -> void:
	await _frames(4)
	get_tree().node_added.connect(_added)
	var probe: Probe = Probe.new()
	add_child(probe)
	remove_child(probe)
	await _frames(3)
	_check(probe.attempts == 0, "exit before deferred callback")
	add_child(probe)
	await _frames(1)
	remove_child(probe)
	await _frames(3)
	_check(probe.attempts == 0, "exit during frame wait")
	add_child(probe)
	remove_child(probe)
	add_child(probe)
	await _frames(4)
	_check(probe.attempts == 1, "same-frame re-entry registers once")
	var before: int = probe.attempts
	probe._initialize_editor_features()
	probe._initialize_editor_features()
	await _frames(3)
	_check(probe.attempts == before, "repeat initialization ignored")
	remove_child(probe)
	before = probe.attempts
	add_child(probe)
	await _frames(1)
	remove_child(probe)
	add_child(probe)
	await _frames(4)
	_check(probe.attempts == before + 1, "old wait cannot register on next entry")
	probe.free()

	_check(XedatsModuleLoader.is_midi_available() and XedatsModuleLoader.is_gltf_available(), "warm module cache")
	var partial: Partial = Partial.new()
	add_child(partial)
	await _frames(1)
	partial.missing = [XedatsModuleLoader.MIDI_SEQUENCE_SCRIPT_PATH, XedatsModuleLoader.GLTF_CONFIG_SCRIPT_PATH]
	await _frames(3)
	_check(partial._midi_inspector_plugin == null and partial._midi_device_dock == null, "missing MIDI skipped despite cache")
	_check(partial._gltf_extension == null and partial._inspector_plugin == null and partial._baking_dock == null, "missing glTF skipped despite cache")
	remove_child(partial)
	partial.missing = ["res://addons/xedats/editor/midi_note_map_visual_editor.gd",
		"res://addons/xedats/editor/distance_band_profile_preview.gd",
		"res://addons/xedats/GLTF/xedats_precomputed_propagation_profile.gd"]
	add_child(partial)
	await _frames(4)
	_check(partial._midi_inspector_plugin == null and partial._midi_device_dock != null, "missing piano roll preserves device panel")
	_check(partial._gltf_extension != null and partial._inspector_plugin == null and partial._baking_dock == null, "missing helpers preserve extension")
	remove_child(partial)
	partial.missing.clear()
	add_child(partial)
	await _frames(4)
	_check(partial._midi_inspector_plugin != null and partial._midi_device_dock != null, "MIDI restored on next entry")
	_check(partial._gltf_extension != null and partial._inspector_plugin != null and partial._baking_dock != null, "glTF restored on next entry")
	partial.free()
	await _frames(2)
	_panels.clear()
	_bakers.clear()
	EditorInterface.set_plugin_enabled("xedats", true)
	await _frames(5)
	_check(EditorInterface.is_plugin_enabled("xedats"), "editor enables Xedats")
	_check(_panels.size() == 1 and _bakers.size() == 1, "one of each panel installed")
	EditorInterface.set_plugin_enabled("xedats", false)
	await _frames(3)
	_check(not EditorInterface.is_plugin_enabled("xedats"), "editor disables Xedats")
	_check(_panels.size() == 1 and _panels[0].get_ref() == null, "MIDI panel freed")
	_check(_bakers.size() == 1 and _bakers[0].get_ref() == null, "baker freed")
	EditorInterface.set_plugin_enabled("xedats", true)
	EditorInterface.set_plugin_enabled("xedats", false)
	EditorInterface.set_plugin_enabled("xedats", true)
	await _frames(5)
	_check(_panels.size() == 2 and _bakers.size() == 2, "rapid editor toggle installs one new set")
	EditorInterface.set_plugin_enabled("xedats", false)
	await _frames(3)
	_check(_panels.back().get_ref() == null and _bakers.back().get_ref() == null, "rapid toggle cleanup")
	get_tree().node_added.disconnect(_added)
	print("Startup routes full: %d checks, %d failures" % [_checks, _failed])
