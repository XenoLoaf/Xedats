@tool
extends EditorInspectorPlugin

# Resource paths are empty for new maps and can change on save.
var _windows: Dictionary = {}
var _shutting_down: bool = false


func _can_handle(object: Object) -> bool:
	return object is MidiNoteMap


func _parse_end(object: Object) -> void:
	var note_map: MidiNoteMap = object as MidiNoteMap
	if note_map == null:
		return

	var sep: HSeparator = HSeparator.new()
	add_custom_control(sep)

	var label: Label = Label.new()
	label.text = "Piano Roll"
	add_custom_control(label)

	var button: Button = Button.new()
	button.text = "Open Piano Roll Editor"
	button.size_flags_horizontal = Control.SIZE_FILL
	button.pressed.connect(_open_editor.bind(note_map))
	add_custom_control(button)

	var sep2: HSeparator = HSeparator.new()
	add_custom_control(sep2)


func _open_editor(note_map: MidiNoteMap) -> void:
	if _shutting_down:
		return
	var id: int = note_map.get_instance_id()
	var editor: MidiNoteMapEditor = _windows.get(id) as MidiNoteMapEditor
	if is_instance_valid(editor) and not editor.is_queued_for_deletion():
		editor.show()
		editor.grab_focus()
		return

	editor = MidiNoteMapEditor.new()
	editor.note_map = note_map
	_windows[id] = editor
	editor.tree_exited.connect(_forget_window.bind(id, editor), CONNECT_ONE_SHOT)
	EditorInterface.get_base_control().add_child(editor)
	editor.popup_centered(Vector2i(460, 620))


func _forget_window(id: int, editor: MidiNoteMapEditor) -> void:
	# A queued window can exit after its replacement has opened.
	if _windows.get(id) == editor:
		_windows.erase(id)


func close_editors() -> void:
	_shutting_down = true
	for editor: MidiNoteMapEditor in _windows.values():
		if is_instance_valid(editor) and not editor.is_queued_for_deletion():
			editor.hide()
			editor.queue_free()
	_windows.clear()
