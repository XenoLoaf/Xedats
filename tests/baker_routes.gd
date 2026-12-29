## Installed only inside the disposable editor project.
@tool
extends EditorPlugin

const Baker = preload("res://addons/xedats/editor/propagation_baking_panel.gd")
const DIR: String = "user://baker"
var _checks: int = 0
var _failed: int = 0


func _enter_tree() -> void:
	_run.call_deferred()


func _check(result: bool, message: String) -> void:
	_checks += 1
	if not result:
		_failed += 1
		printerr("FAIL: ", message)


func _select(panel: Baker, id: String) -> void:
	for index: int in panel._file_list.item_count:
		if panel._file_list.get_item_text(index) == id:
			panel._file_list.select(index)
			panel._file_list.item_selected.emit(index)
			return
	_check(false, "missing profile " + id)


func _edit_text(field: LineEdit, value: String) -> void:
	field.text = value
	field.text_changed.emit(value)


func _run() -> void:
	var dir: DirAccess = DirAccess.open("user://")
	if dir.make_dir("baker") != OK:
		printerr("FAIL: requires a fresh user directory")
		return
	for id: String in ["one", "two"]:
		var profile: XedatsPrecomputedPropagationProfile = XedatsPrecomputedPropagationProfile.new()
		profile.propagation_id = "fallback" if id == "two" else id
		profile.reverb_room_size = 0.555
		profile.gain_multiplier = 1.5
		profile.lowpass_cutoff_hz = 1200
		profile.override_enable_occlusion = true
		profile.override_enable_distance_filtering = true
		_check(ResourceSaver.save(profile, DIR.path_join(id + ".tres")) == OK, "save fixture")
	var panel: Baker = Baker.new()
	add_child(panel)
	panel._on_browse_selected(DIR)
	_select(panel, "one")
	_check(not panel._dirty, "loading profile stays clean")
	_check(panel._lowpass_spin.value == 1200, "cutoff survives form load")
	_edit_text(panel._target_bus_edit, "Music")
	_check(panel._dirty, "text signal marks dirty")
	_edit_text(panel._target_bus_edit, "")
	_check(not panel._dirty, "revert text restores clean state")
	panel._enable_occ_cb.button_pressed = false
	_check(panel._dirty, "occlusion toggle marks dirty")
	panel._enable_occ_cb.button_pressed = true
	panel._enable_df_cb.button_pressed = false
	_check(panel._dirty, "distance toggle marks dirty")
	panel._enable_df_cb.button_pressed = true
	panel._lowpass_spin.value = 800
	_check(panel._dirty, "spin signal marks dirty")
	panel._gain_mult_slider.value = 1.2
	_select(panel, "two")
	_check(panel._selected_path == DIR + "/one.tres" and panel._gain_mult_slider.value == 1.2, "switch preserves draft")
	panel._refresh_list()
	_check(panel._save_button.visible and panel._dirty, "refresh preserves draft")
	panel._on_create_new()
	_check(panel._propagation_id_edit.text == "one", "create preserves draft")
	panel._on_browse_selected("user://")
	_check(panel._profile_dir == DIR and panel._dir_edit.text == DIR, "browse preserves active directory")
	_check(panel._discard_button.visible and not panel._status.text.is_empty(), "unsaved indicator")
	panel._on_delete()
	_check(FileAccess.file_exists(DIR + "/one.tres") and panel._dirty, "dirty delete blocked")
	panel._discard_button.pressed.emit()
	_check(not panel._dirty and panel._gain_mult_slider.value == 1.5 and panel._lowpass_spin.value == 1200, "discard restores loaded values")
	_check(not panel._discard_button.visible and panel._status.text.is_empty(), "clean status after discard")
	_select(panel, "two")
	_check(not panel._dirty and panel._propagation_id_edit.text == "fallback", "clean switch to another profile")
	_edit_text(panel._probe_region_id_edit, "west")
	_check(panel._dirty, "region changes tracked")
	_edit_text(panel._target_bus_edit, "Music")
	panel._highpass_spin.value = 180
	panel._enable_df_cb.button_pressed = false
	panel._save_button.pressed.emit()
	_check(not panel._dirty and panel._selected_path == DIR + "/two.tres", "save reselects original file")
	_check(not FileAccess.file_exists(DIR + "/fallback.tres"), "different internal ID does not fork a file")
	var saved: XedatsPrecomputedPropagationProfile = ResourceLoader.load(DIR + "/two.tres", "", ResourceLoader.CACHE_MODE_IGNORE)
	_check(saved.target_bus_name == "Music" and saved.probe_region_id == "west", "text fields persisted")
	_check(not saved.enable_distance_filtering and saved.highpass_cutoff_hz == 180, "toggle and cutoff persisted")
	_check(is_equal_approx(saved.reverb_room_size, 0.555), "unmodified slider retains precision")
	_edit_text(panel._propagation_id_edit, "one")
	panel._on_save()
	_check(panel._dirty and panel._selected_path == DIR + "/two.tres", "collision leaves draft open")
	var first: XedatsPrecomputedPropagationProfile = ResourceLoader.load(DIR + "/one.tres", "", ResourceLoader.CACHE_MODE_IGNORE)
	_check(first.target_bus_name.is_empty(), "collision leaves other profile unchanged")
	panel._discard_changes()
	panel._on_create_new()
	_check(panel._dirty and panel._file_list.get_selected_items().is_empty(), "new draft clears selection")
	panel._on_save()
	_check(panel._dirty and panel._selected_path.is_empty(), "blank ID does not save")
	_edit_text(panel._propagation_id_edit, "sub/invalid")
	panel._on_save()
	_check(panel._dirty and panel._status.text.contains("valid"), "path separators rejected")
	panel._discard_changes()
	_check(not panel._dirty and not panel._save_button.visible, "discard new draft hides form")
	panel._on_create_new()
	_edit_text(panel._propagation_id_edit, "three")
	panel._dir_edit.text = "user://"
	panel._on_save()
	_check(panel._dirty and panel._dir_edit.text == DIR and not FileAccess.file_exists("user://three.tres"), "pending directory cannot redirect save")
	panel._on_save()
	_check(not panel._dirty and panel._selected_path == DIR + "/three.tres", "new profile saved and selected")
	panel._on_browse_selected(DIR + "/missing")
	_check(panel._profile_dir == DIR and panel._file_list.item_count == 3, "invalid directory preserves list")
	panel._dir_edit.text = "user://"
	panel._on_delete()
	_check(FileAccess.file_exists(DIR + "/three.tres") and panel._dir_edit.text == DIR, "pending directory blocks deletion")
	_edit_text(panel._propagation_id_edit, "copy")
	panel._on_save()
	_check(panel._selected_path == DIR + "/copy.tres" and FileAccess.file_exists(DIR + "/three.tres"), "explicit ID change saves a copy")
	_test_files(panel)
	panel.free()
	print("Baker routes full: %d checks, %d failures" % [_checks, _failed])


func _write_external(path: String, bus: String) -> void:
	var profile: XedatsPrecomputedPropagationProfile = XedatsPrecomputedPropagationProfile.new()
	profile.propagation_id = path.get_file().get_basename()
	profile.target_bus_name = bus
	_check(ResourceSaver.save(profile, path) == OK, "external fixture write")


func _test_files(panel: Baker) -> void:
	var path: String = DIR + "/copy.tres"
	_edit_text(panel._target_bus_edit, "Draft")
	_write_external(path, "Other")
	var external: String = FileAccess.get_sha256(path)
	panel._on_save()
	_check(FileAccess.get_sha256(path) == external, "external edit survives save")
	_check(panel._dirty and panel._target_bus_edit.text == "Draft", "save conflict retains draft")
	panel._discard_changes()
	panel._refresh_list()
	_select(panel, "copy")
	_edit_text(panel._target_bus_edit, "Draft")
	panel._file_list.deselect_all()
	var previous: String = FileAccess.get_sha256(path)
	panel._on_save()
	_check(panel._dirty and FileAccess.get_sha256(path) == previous, "stale selection cannot save")
	panel._discard_changes()
	_select(panel, "copy")
	_edit_text(panel._target_bus_edit, "Recovered")
	_check(DirAccess.remove_absolute(path) == OK, "simulate external removal")
	panel._on_save()
	_check(panel._dirty and not FileAccess.file_exists(path), "missing file not silently recreated")
	_edit_text(panel._propagation_id_edit, "recovered")
	panel._on_save()
	_check(not panel._dirty and panel._selected_path == DIR + "/recovered.tres", "save conflict as a new ID")
	path = panel._selected_path
	panel._on_delete()
	_check(FileAccess.file_exists(path), "delete waits for confirmation")
	var dialog: ConfirmationDialog = null
	for node: Node in panel.get_children():
		if node is ConfirmationDialog:
			dialog = node
	_check(dialog != null and dialog.visible and dialog.dialog_text.contains(path), "prompt identifies exact file")
	if dialog == null:
		return
	dialog.get_cancel_button().pressed.emit()
	dialog.confirmed.emit()
	_check(FileAccess.file_exists(path), "cancellation invalidates late confirmation")
	panel._on_delete()
	_write_external(path, "Other")
	external = FileAccess.get_sha256(path)
	dialog.get_ok_button().pressed.emit()
	_check(FileAccess.file_exists(path) and FileAccess.get_sha256(path) == external, "recheck after prompt")
	panel._on_delete()
	_check(not dialog.visible, "changed file cannot prompt for deletion")
	panel._refresh_list()
	_select(panel, "recovered")
	panel._on_delete()
	_select(panel, "one")
	dialog.confirmed.emit()
	_check(FileAccess.file_exists(path) and FileAccess.file_exists(DIR + "/one.tres"), "switch invalidates confirmation")
	_select(panel, "recovered")
	panel._on_delete()
	panel._file_list.deselect_all()
	dialog.get_ok_button().pressed.emit()
	_check(FileAccess.file_exists(path), "missing selection prevents deletion")
	_select(panel, "recovered")
	panel._on_delete()
	panel._dir_edit.text = "user://"
	dialog.get_ok_button().pressed.emit()
	_check(FileAccess.file_exists(path) and panel._dir_edit.text == DIR, "directory changed while confirming")
	panel._on_delete()
	_edit_text(panel._target_bus_edit, "New draft")
	dialog.confirmed.emit()
	_check(panel._dirty and FileAccess.file_exists(path) and not dialog.visible, "editing cancels pending delete")
	panel._discard_changes()
	panel._on_delete()
	panel._refresh_list()
	_select(panel, "recovered")
	dialog.confirmed.emit()
	_check(FileAccess.file_exists(path), "refresh invalidates confirmation even at same path")
	panel._on_delete()
	dialog.get_ok_button().pressed.emit()
	_check(not FileAccess.file_exists(path), "confirmed unchanged profile removed")
	_check(panel._selected_path.is_empty() and not panel._save_button.visible, "deletion resets form")
