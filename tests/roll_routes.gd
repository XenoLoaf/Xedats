## Installed as a temporary editor plugin only by the disposable test runner.
@tool
extends EditorPlugin

var _checks: int = 0
var _failed: int = 0
var _changes: int = 0


func _enter_tree() -> void:
	_run.call_deferred()


func _check(result: bool, message: String) -> void:
	_checks += 1
	if not result:
		_failed += 1
		printerr("FAIL: ", message)


func _run() -> void:
	var mapping: MidiNoteMap = MidiNoteMap.new()
	var clip: AudioArrayContainer = AudioArrayContainer.new()
	clip.container_name = "Kick"
	clip.StreamContainer = [AudioStreamWAV.new()]
	mapping.note_events = {36: "kick", 38: "snare"}
	mapping.note_containers = {36: clip, 37: clip}
	mapping.note_pitch_offsets = {36: 1.5}
	mapping.changed.connect(func() -> void: _changes += 1)
	var window: MidiNoteMapEditor = MidiNoteMapEditor.new()
	window.note_map = mapping
	EditorInterface.get_base_control().add_child(window)
	var manager: EditorUndoRedoManager = get_undo_redo()
	var id: int = manager.get_object_history_id(mapping)
	_check(window._status_label.text == "3 notes mapped", "each pitch counted once")
	window._clear_note(36)
	_check(not mapping.note_events.has(36) and not mapping.note_containers.has(36), "clear both fields")
	_check(_changes == 1, "clear notifies resource")
	var history: UndoRedo = manager.get_history_undo_redo(id)
	_check(history != null and history.has_undo(), "clear creates editor action")
	if history != null and history.has_undo():
		_check(history.undo(), "undo clear")
		_check(mapping.note_events.get(36) == "kick" and mapping.note_containers.get(36) == clip, "event and same clip restored")
		_check(_changes == 2 and window._status_label.text == "3 notes mapped", "undo refreshes UI")
		_check(history.redo() and not mapping.note_containers.has(36), "redo clear")
		_check(history.undo(), "restore before range")
		var version: int = history.get_version()
		window._select_range(38, 36)
		window._clear_range()
		_check(mapping.note_events.is_empty() and mapping.note_containers.is_empty(), "range clears both dictionaries")
		_check(history.get_version() == version + 1, "range is a single action")
		_check(mapping.note_pitch_offsets.get(36) == 1.5, "clear preserves pitch metadata")
		_check(history.undo() and mapping.note_events.size() == 2 and mapping.note_containers.size() == 2, "undo full range")
		_check(mapping.note_containers.get(37) == clip, "container-only note restored")
		version = history.get_version()
		var before: int = _changes
		window._clear_note(90)
		window._select_range(90, 92)
		window._clear_range()
		_check(history.get_version() == version and _changes == before and history.has_redo(), "empty clears preserve redo")
		window._drag_origin = 38
		window._drag_end = 37
		window._commit_range_paint()
		_check(mapping.note_events.get(37) == "snare" and mapping.note_containers.get(37) == clip, "adjacent downward paint preserves clip")
		_check(not history.has_redo(), "new edit branches history")
		_check(history.undo() and not mapping.note_events.has(37), "undo paint")
		_check(history.redo() and mapping.note_events.get(37) == "snare", "redo paint")
		window._select_single(36)
		window._inline_edit.text_submitted.emit("  boom  ")
		_check(mapping.note_events.get(36) == "boom" and mapping.note_containers.get(36) == clip, "inline rename preserves clip")
		window._select_single(36)
		window._inline_edit.text_submitted.emit("  ")
		_check(not mapping.note_events.has(36) and mapping.note_containers.get(36) == clip, "empty inline submission clears only event")
		_check(history.undo() and mapping.note_events.get(36) == "boom", "undo inline removal")
		window.free()
		_check(history.undo() and mapping.note_events.get(36) == "kick", "undo after closing window")
		_check(history.redo() and mapping.note_events.get(36) == "boom", "redo after closing window")
		var path: String = "user://roll_test.tres"
		_check(ResourceSaver.save(mapping, path) == OK, "save edited map")
		var restored: MidiNoteMap = ResourceLoader.load(path, "", ResourceLoader.CACHE_MODE_IGNORE) as MidiNoteMap
		_check(restored != null and restored.note_events == mapping.note_events, "reload edited names")
		_check(restored != null and restored.note_containers.size() == 2 and restored.note_containers[36].container_name == "Kick", "reload clip")
		_check(restored != null and restored.note_containers[36] == restored.note_containers[37], "shared clip remains shared")
	else:
		window.free()
	_test_input()
	await _test_inspector()
	print("Roll routes full: %d checks, %d failures" % [_checks, _failed])


func _point(note: int) -> Vector2:
	return Vector2(90, MidiNoteMapEditor.CANVAS_PAD_TOP + (127 - note) * MidiNoteMapEditor.KEY_HEIGHT + 10)


func _button(window: MidiNoteMapEditor, note: int, down: bool, shift: bool = false, ctrl: bool = false, outside: bool = false) -> void:
	var event: InputEventMouseButton = InputEventMouseButton.new()
	event.button_index = MOUSE_BUTTON_LEFT
	event.position = _point(note)
	if outside:
		event.position.x = -5
	event.pressed = down
	event.shift_pressed = shift
	event.ctrl_pressed = ctrl
	window._piano_area.gui_input.emit(event)


func _move(window: MidiNoteMapEditor, note: int, held: bool = true) -> void:
	var event: InputEventMouseMotion = InputEventMouseMotion.new()
	event.position = _point(note)
	event.button_mask = MOUSE_BUTTON_MASK_LEFT if held else 0
	window._piano_area.gui_input.emit(event)


func _test_input() -> void:
	var mapping: MidiNoteMap = MidiNoteMap.new()
	var clip: AudioArrayContainer = AudioArrayContainer.new()
	clip.container_name = "Bell"
	mapping.note_events = {124: "pluck", 125: "pad"}
	mapping.note_containers = {124: clip}
	var window: MidiNoteMapEditor = MidiNoteMapEditor.new()
	window.note_map = mapping
	EditorInterface.get_base_control().add_child(window)
	var area: Control = window._piano_area
	var scroll: ScrollContainer = area.get_parent() as ScrollContainer
	scroll.size = Vector2(400, 200)
	area.size = Vector2(380, 2568)
	area.position = Vector2.ZERO
	var initial: Dictionary = mapping.note_events.duplicate()
	_move(window, 124, false)
	_check(window._status_label.text.contains("Bell") and window._status_label.text.contains("pluck"), "hover shows clip and overridden event")
	area.mouse_exited.emit()
	_check(window._hovered_note == -1, "mouse exit clears hover")
	_button(window, 124, true)
	_check(window._inline_edit == null, "press waits for click or drag")
	_button(window, 124, false)
	_check(window._inline_note == 124, "click starts inline editing")
	_button(window, 122, true, true)
	_check(window._drag_origin == -1, "shift does not arm paint")
	_move(window, 121)
	_button(window, 121, false)
	_check(window._selected_notes == [122, 123, 124], "shift selects descending range")
	_button(window, 126, true, true)
	_button(window, 126, false)
	_check(window._selected_notes == [124, 125, 126], "shift keeps original anchor")
	_button(window, 125, true, false, true)
	_check(window._drag_origin == -1, "ctrl does not arm paint")
	_move(window, 122)
	_button(window, 122, false)
	_check(window._selected_notes == [124, 126] and mapping.note_events == initial, "toggle and motion preserve mappings")
	_button(window, 123, true, true)
	_button(window, 123, false)
	_check(window._selected_notes == [123, 124], "toggling another key keeps anchor")
	_button(window, 124, true)
	_move(window, 125)
	var canceled: InputEventMouseButton = InputEventMouseButton.new()
	canceled.button_index = MOUSE_BUTTON_LEFT
	canceled.position = _point(125)
	canceled.canceled = true
	area.gui_input.emit(canceled)
	_check(window._drag_origin == -1 and mapping.note_events == initial, "canceled release never paints")
	area.position.y = -400
	_move(window, 104, false)
	_check(window._hovered_note == 104, "visible row after scrolling")
	_move(window, 124, false)
	_check(window._hovered_note == -1, "clipped row after scrolling")
	area.position.y = 0
	_button(window, 124, true)
	_move(window, 125)
	_check(window._dragging, "button mask starts drag")
	_button(window, 125, false, false, false, true)
	_check(mapping.note_events == initial and window._inline_edit == null, "outside release cancels")
	_button(window, 124, true)
	_move(window, 125)
	_button(window, 100, false)
	_check(mapping.note_events == initial and window._drag_origin == -1, "release beyond scroll viewport cancels")
	_button(window, 124, true)
	_move(window, 125)
	window.focus_exited.emit()
	_check(window._drag_origin == -1, "focus loss cancels")
	_button(window, 125, false)
	_button(window, 124, true)
	_move(window, 125)
	var escape: InputEventKey = InputEventKey.new()
	escape.keycode = KEY_ESCAPE
	escape.pressed = true
	window.window_input.emit(escape)
	_check(window._drag_origin == -1, "Escape cancels")
	_button(window, 125, false)
	_button(window, 124, true)
	_move(window, 125)
	_move(window, 126, false)
	_check(window._drag_origin == -1 and mapping.note_events == initial, "lost release cancels")
	_button(window, 124, true)
	_move(window, 125)
	_button(window, 126, false)
	_check(mapping.note_events.get(126) == "pluck" and mapping.note_events.get(125) == "pluck", "paint to actual release key")
	_check(mapping.note_containers.get(124) == clip and window._inline_edit == null, "drag leaves clip and no text field")
	window.free()


# Load only the MIDI inspector so the editor test never opens hardware.
class InspectorHost extends "res://addons/xedats/plugin.gd":
	func _enter_tree() -> void:
		_load_midi_note_map_inspector()


func _windows(mapping: MidiNoteMap) -> Array[MidiNoteMapEditor]:
	var found: Array[MidiNoteMapEditor] = []
	for node: Node in EditorInterface.get_base_control().get_children():
		if node is MidiNoteMapEditor and node.note_map == mapping and not node.is_queued_for_deletion():
			found.append(node)
	return found


func _open_button(inspector: EditorInspector) -> Button:
	for node: Node in inspector.find_children("*", "Button", true, false):
		if node.text == "Open Piano Roll Editor":
			return node as Button
	return null


func _test_inspector() -> void:
	var host: InspectorHost = InspectorHost.new()
	add_child(host)
	var inspector: EditorInspector = EditorInspector.new()
	add_child(inspector)
	var mapping: MidiNoteMap = MidiNoteMap.new()
	mapping.note_events = {60: "first"}
	inspector.edit(mapping)
	await get_tree().process_frame
	var button: Button = _open_button(inspector)
	_check(button != null, "inspector exposes piano roll button")
	if button == null:
		inspector.free()
		host.free()
		return
	button.pressed.emit()
	var windows: Array[MidiNoteMapEditor] = _windows(mapping)
	_check(windows.size() == 1, "first press opens editor")
	if windows.is_empty():
		inspector.free()
		host.free()
		return
	var original: MidiNoteMapEditor = windows[0]
	button.pressed.emit()
	_check(_windows(mapping) == [original], "repeat press reuses same window")
	original._select_single(60)
	original._inline_edit.text = "draft"
	mapping.note_events[61] = "other"
	mapping.emit_changed()
	_check(original._inline_edit != null and original._inline_edit.text == "draft", "other note changes preserve draft")
	mapping.note_events[60] = "changed"
	mapping.emit_changed()
	_check(original._inline_edit == null, "changed note cancels stale field")
	original._on_inline_confirm("stale")
	_check(mapping.note_events.get(60) == "changed", "late submit cannot overwrite new event")
	original._select_single(60)
	mapping.note_events.erase(60)
	original._on_inline_confirm("stale")
	_check(not mapping.note_events.has(60), "silent external removal survives submit")
	original._select_single(60)
	mapping.note_events[60] = "added"
	original._on_inline_confirm("draft")
	_check(mapping.note_events.get(60) == "added", "external creation wins over an empty field")
	original._select_single(60)
	original.close_requested.emit()
	original._on_inline_confirm("closing")
	_check(mapping.note_events.get(60) == "added", "queued window cannot submit an edit")
	button.pressed.emit()
	var reopened: Array[MidiNoteMapEditor] = _windows(mapping)
	_check(reopened.size() == 1 and reopened[0] != original, "immediate reopen replaces queued window")
	await get_tree().process_frame
	_check(not is_instance_valid(original), "closed window freed")
	button = _open_button(inspector)
	_check(button != null, "inspector rebuild restores open button")
	if button != null:
		button.pressed.emit()
	_check(_windows(mapping) == reopened, "old exit does not forget replacement")
	var other: MidiNoteMap = MidiNoteMap.new()
	inspector.edit(other)
	await get_tree().process_frame
	var second: Button = _open_button(inspector)
	if second != null:
		second.pressed.emit()
	_check(_windows(other).size() == 1 and _windows(mapping).size() == 1, "distinct unsaved maps have independent windows")
	var others: Array[MidiNoteMapEditor] = _windows(other)
	var independent: MidiNoteMapEditor = MidiNoteMapEditor.new()
	independent.note_map = mapping
	EditorInterface.get_base_control().add_child(independent)
	host.free()
	if is_instance_valid(second):
		second.pressed.emit()
	await get_tree().process_frame
	_check(is_instance_valid(independent) and not independent.is_queued_for_deletion(), "unowned window survives plugin exit")
	if is_instance_valid(independent):
		independent.free()
	_check(not reopened.is_empty() and not is_instance_valid(reopened[0]), "replacement freed on shutdown")
	_check(not others.is_empty() and not is_instance_valid(others[0]), "second map window freed on shutdown")
	_check(_windows(mapping).is_empty() and _windows(other).is_empty(), "plugin exit closes both editors")
	for window: MidiNoteMapEditor in _windows(mapping) + _windows(other):
		window.free()
	inspector.free()
