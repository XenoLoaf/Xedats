@tool
extends VBoxContainer

const PROFILE_EXT: String = ".tres"

var _profile_dir: String = ""
var _loaded: XedatsPrecomputedPropagationProfile
var _baseline: Dictionary = {}
var _populating: bool = false
var _status: Label
var _discard_button: Button
var _selected_path: String = ""
var _loaded_hash: String = ""
var _delete_dialog: ConfirmationDialog
var _pending_delete: String = ""
var _dirty: bool = false

# --- UI references ---
var _dir_label: Label
var _dir_edit: LineEdit
var _file_list: ItemList
var _detail_container: VBoxContainer
var _no_selection_label: Label
var _save_button: Button

# Form fields
var _propagation_id_edit: LineEdit
var _probe_region_id_edit: LineEdit
var _gain_mult_slider: HSlider
var _gain_mult_label: Label
var _override_occ_cb: CheckBox
var _enable_occ_cb: CheckBox
var _occ_intensity_slider: HSlider
var _occ_intensity_label: Label
var _override_df_cb: CheckBox
var _enable_df_cb: CheckBox
var _lowpass_spin: SpinBox
var _highpass_spin: SpinBox
var _reverb_wet_slider: HSlider
var _reverb_wet_label: Label
var _reverb_room_slider: HSlider
var _reverb_room_label: Label
var _target_bus_edit: LineEdit


func _ready() -> void:
	if not XedatsModuleLoader.is_gltf_available():
		_config_not_found_ui()
		return

	_profile_dir = XedatsGLTFConfig.precomputed_propagation_root()
	_build_ui()
	_refresh_list()


func _config_not_found_ui() -> void:
	var label: Label = Label.new()
	label.text = "XedatsGLTFConfig not found.\nEnsure Xedats scripts are in the project."
	add_child(label)


func _build_ui() -> void:
	add_theme_constant_override("separation", 4)

	# ── Header ──────────────────────────────────────────────────────
	var header: Label = Label.new()
	header.text = "Propagation Profile Baker"
	header.add_theme_font_size_override("font_size", 14)
	add_child(header)

	# ── Directory bar ────────────────────────────────────────────────
	var dir_hbox: HBoxContainer = HBoxContainer.new()
	add_child(dir_hbox)

	_dir_label = Label.new()
	_dir_label.text = "Dir:"
	_dir_label.custom_minimum_size.x = 28
	dir_hbox.add_child(_dir_label)

	_dir_edit = LineEdit.new()
	_dir_edit.text = _profile_dir
	_dir_edit.tooltip_text = "Profile save directory"
	_dir_edit.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	dir_hbox.add_child(_dir_edit)

	var browse_btn: Button = Button.new()
	browse_btn.text = "..."
	browse_btn.tooltip_text = "Browse profile directory"
	browse_btn.pressed.connect(_on_browse)
	dir_hbox.add_child(browse_btn)

	var refresh_btn: Button = Button.new()
	refresh_btn.text = "Refresh"
	refresh_btn.pressed.connect(_refresh_list)
	dir_hbox.add_child(refresh_btn)

	_status = Label.new()
	_status.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	add_child(_status)
	_discard_button = Button.new()
	_discard_button.text = "Discard Changes"
	_discard_button.pressed.connect(_discard_changes)
	_discard_button.hide()
	add_child(_discard_button)

	# ── Body: split profile list + detail ────────────────────────────
	var split: HSplitContainer = HSplitContainer.new()
	split.size_flags_vertical = Control.SIZE_EXPAND_FILL
	add_child(split)

	# Left: profile list
	var left_vbox: VBoxContainer = VBoxContainer.new()
	left_vbox.custom_minimum_size.x = 140
	split.add_child(left_vbox)

	var list_header: Label = Label.new()
	list_header.text = "Profiles"
	left_vbox.add_child(list_header)

	_file_list = ItemList.new()
	_file_list.size_flags_vertical = Control.SIZE_EXPAND_FILL
	_file_list.item_selected.connect(_on_file_selected)
	left_vbox.add_child(_file_list)

	var list_btn_hbox: HBoxContainer = HBoxContainer.new()
	left_vbox.add_child(list_btn_hbox)

	var new_btn: Button = Button.new()
	new_btn.text = "Create New"
	new_btn.pressed.connect(_on_create_new)
	list_btn_hbox.add_child(new_btn)

	var delete_btn: Button = Button.new()
	delete_btn.text = "Delete"
	delete_btn.pressed.connect(_on_delete)
	list_btn_hbox.add_child(delete_btn)

	_delete_dialog = ConfirmationDialog.new()
	_delete_dialog.title = "Delete propagation profile?"
	_delete_dialog.ok_button_text = "Delete"
	_delete_dialog.confirmed.connect(_confirm_delete)
	_delete_dialog.canceled.connect(_cancel_delete)
	add_child(_delete_dialog)

	# Right: detail form (scrollable)
	var scroll: ScrollContainer = ScrollContainer.new()
	scroll.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	split.add_child(scroll)

	_detail_container = VBoxContainer.new()
	_detail_container.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_detail_container.add_theme_constant_override("separation", 4)
	scroll.add_child(_detail_container)

	_no_selection_label = Label.new()
	_no_selection_label.text = "Select a profile to edit"
	_no_selection_label.add_theme_color_override("font_color", Color(0.5, 0.5, 0.55))
	_detail_container.add_child(_no_selection_label)

	# Detail form (hidden until a profile is selected)
	_build_detail_form()
	_set_detail_visible(false)


func _build_detail_form() -> void:
	# ── Identity ────────────────────────────────────────────────────
	var id_header: Label = Label.new()
	id_header.text = "Identity"
	id_header.add_theme_font_size_override("font_size", 12)
	id_header.add_theme_color_override("font_color", Color(0.6, 0.8, 1.0))
	_detail_container.add_child(id_header)
	_detail_container.add_child(_hr())

	_propagation_id_edit = LineEdit.new()
	_propagation_id_edit.placeholder_text = "propagation_id (used as filename)"
	_propagation_id_edit.tooltip_text = "Lookup key referenced by glTF extras (xedats_precomputed_id)"
	_propagation_id_edit.text_changed.connect(_mark_dirty)
	_detail_container.add_child(_labeled("Propagation ID", _propagation_id_edit))

	_probe_region_id_edit = LineEdit.new()
	_probe_region_id_edit.placeholder_text = "probe_region_id (optional fallback)"
	_probe_region_id_edit.tooltip_text = "Fallback lookup key when precomputed_id is absent"
	_probe_region_id_edit.text_changed.connect(_mark_dirty)
	_detail_container.add_child(_labeled("Probe Region ID", _probe_region_id_edit))

	# ── Gain ─────────────────────────────────────────────────────────
	_detail_container.add_child(_section_gap())
	var gain_header: Label = Label.new()
	gain_header.text = "Gain"
	gain_header.add_theme_font_size_override("font_size", 12)
	gain_header.add_theme_color_override("font_color", Color(0.6, 0.8, 1.0))
	_detail_container.add_child(gain_header)
	_detail_container.add_child(_hr())

	var gain_hbox: HBoxContainer = HBoxContainer.new()
	_gain_mult_label = Label.new()
	_gain_mult_label.text = "1.00"
	_gain_mult_label.custom_minimum_size.x = 36
	_gain_mult_slider = HSlider.new()
	_gain_mult_slider.min_value = 0.0
	_gain_mult_slider.max_value = 2.0
	_gain_mult_slider.step = 0.01
	_gain_mult_slider.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_gain_mult_slider.value_changed.connect(_on_gain_changed)
	gain_hbox.add_child(_labeled("Gain Multiplier", _gain_mult_slider))
	gain_hbox.add_child(_gain_mult_label)
	_detail_container.add_child(gain_hbox)

	# ── Occlusion ────────────────────────────────────────────────────
	_detail_container.add_child(_section_gap())
	var occ_header: Label = Label.new()
	occ_header.text = "Occlusion"
	occ_header.add_theme_font_size_override("font_size", 12)
	occ_header.add_theme_color_override("font_color", Color(0.6, 0.8, 1.0))
	_detail_container.add_child(occ_header)
	_detail_container.add_child(_hr())

	_override_occ_cb = CheckBox.new()
	_override_occ_cb.text = "Override Enable Occlusion"
	_override_occ_cb.toggled.connect(_on_override_occ_toggled)
	_detail_container.add_child(_override_occ_cb)

	_enable_occ_cb = CheckBox.new()
	_enable_occ_cb.text = "Enable Occlusion"
	_enable_occ_cb.disabled = true
	_enable_occ_cb.toggled.connect(_mark_dirty)
	_detail_container.add_child(_enable_occ_cb)

	var occ_int_hbox: HBoxContainer = HBoxContainer.new()
	_occ_intensity_label = Label.new()
	_occ_intensity_label.text = "0.50"
	_occ_intensity_label.custom_minimum_size.x = 36
	_occ_intensity_slider = HSlider.new()
	_occ_intensity_slider.min_value = 0.0
	_occ_intensity_slider.max_value = 1.0
	_occ_intensity_slider.step = 0.01
	_occ_intensity_slider.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_occ_intensity_slider.value_changed.connect(_on_occ_int_changed)
	occ_int_hbox.add_child(_labeled("Occlusion Intensity", _occ_intensity_slider))
	occ_int_hbox.add_child(_occ_intensity_label)
	_detail_container.add_child(occ_int_hbox)

	# ── Distance Filtering ───────────────────────────────────────────
	_detail_container.add_child(_section_gap())
	var df_header: Label = Label.new()
	df_header.text = "Distance Filtering"
	df_header.add_theme_font_size_override("font_size", 12)
	df_header.add_theme_color_override("font_color", Color(0.6, 0.8, 1.0))
	_detail_container.add_child(df_header)
	_detail_container.add_child(_hr())

	_override_df_cb = CheckBox.new()
	_override_df_cb.text = "Override Enable Distance Filtering"
	_override_df_cb.toggled.connect(_on_override_df_toggled)
	_detail_container.add_child(_override_df_cb)

	_enable_df_cb = CheckBox.new()
	_enable_df_cb.text = "Enable Distance Filtering"
	_enable_df_cb.disabled = true
	_enable_df_cb.toggled.connect(_mark_dirty)
	_detail_container.add_child(_enable_df_cb)

	# ── Audio Filters ────────────────────────────────────────────────
	_detail_container.add_child(_section_gap())
	var filter_header: Label = Label.new()
	filter_header.text = "Audio Filters"
	filter_header.add_theme_font_size_override("font_size", 12)
	filter_header.add_theme_color_override("font_color", Color(0.6, 0.8, 1.0))
	_detail_container.add_child(filter_header)
	_detail_container.add_child(_hr())

	_lowpass_spin = SpinBox.new()
	_lowpass_spin.min_value = -1.0
	_lowpass_spin.max_value = 20000.0
	_lowpass_spin.step = 1.0
	_lowpass_spin.tooltip_text = "Low-pass cutoff in Hz (-1 = disabled)"
	_lowpass_spin.value_changed.connect(_mark_dirty)
	_detail_container.add_child(_labeled("Lowpass Hz", _lowpass_spin))

	_highpass_spin = SpinBox.new()
	_highpass_spin.min_value = -1.0
	_highpass_spin.max_value = 20000.0
	_highpass_spin.step = 1.0
	_highpass_spin.tooltip_text = "High-pass cutoff in Hz (-1 = disabled)"
	_highpass_spin.value_changed.connect(_mark_dirty)
	_detail_container.add_child(_labeled("Highpass Hz", _highpass_spin))

	# ── Reverb ───────────────────────────────────────────────────────
	_detail_container.add_child(_section_gap())
	var reverb_header: Label = Label.new()
	reverb_header.text = "Reverb"
	reverb_header.add_theme_font_size_override("font_size", 12)
	reverb_header.add_theme_color_override("font_color", Color(0.6, 0.8, 1.0))
	_detail_container.add_child(reverb_header)
	_detail_container.add_child(_hr())

	var rw_hbox: HBoxContainer = HBoxContainer.new()
	_reverb_wet_label = Label.new()
	_reverb_wet_label.text = "-1.0"
	_reverb_wet_label.custom_minimum_size.x = 36
	_reverb_wet_slider = HSlider.new()
	_reverb_wet_slider.min_value = -1.0
	_reverb_wet_slider.max_value = 1.0
	_reverb_wet_slider.step = 0.01
	_reverb_wet_slider.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_reverb_wet_slider.value_changed.connect(_on_rw_changed)
	rw_hbox.add_child(_labeled("Reverb Wet", _reverb_wet_slider))
	rw_hbox.add_child(_reverb_wet_label)
	_detail_container.add_child(rw_hbox)

	var rr_hbox: HBoxContainer = HBoxContainer.new()
	_reverb_room_label = Label.new()
	_reverb_room_label.text = "-1.0"
	_reverb_room_label.custom_minimum_size.x = 36
	_reverb_room_slider = HSlider.new()
	_reverb_room_slider.min_value = -1.0
	_reverb_room_slider.max_value = 1.0
	_reverb_room_slider.step = 0.01
	_reverb_room_slider.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_reverb_room_slider.value_changed.connect(_on_rr_changed)
	rr_hbox.add_child(_labeled("Reverb Room", _reverb_room_slider))
	rr_hbox.add_child(_reverb_room_label)
	_detail_container.add_child(rr_hbox)

	# ── Bus ──────────────────────────────────────────────────────────
	_detail_container.add_child(_section_gap())
	var bus_header: Label = Label.new()
	bus_header.text = "Routing"
	bus_header.add_theme_font_size_override("font_size", 12)
	bus_header.add_theme_color_override("font_color", Color(0.6, 0.8, 1.0))
	_detail_container.add_child(bus_header)
	_detail_container.add_child(_hr())

	_target_bus_edit = LineEdit.new()
	_target_bus_edit.placeholder_text = "target_bus_name (empty = auto-derived)"
	_target_bus_edit.text_changed.connect(_mark_dirty)
	_detail_container.add_child(_labeled("Target Bus", _target_bus_edit))

	# ── Save button ──────────────────────────────────────────────────
	_detail_container.add_child(_section_gap())

	_save_button = Button.new()
	_save_button.text = "Save Profile"
	_save_button.pressed.connect(_on_save)
	_detail_container.add_child(_save_button)


func _labeled(text: String, control: Control) -> VBoxContainer:
	var vbox: VBoxContainer = VBoxContainer.new()
	vbox.add_theme_constant_override("separation", 1)
	var label: Label = Label.new()
	label.text = text
	label.add_theme_font_size_override("font_size", 10)
	label.add_theme_color_override("font_color", Color(0.65, 0.65, 0.7))
	vbox.add_child(label)
	vbox.add_child(control)
	return vbox


func _hr() -> HSeparator:
	var sep: HSeparator = HSeparator.new()
	sep.add_theme_color_override("color", Color(0.3, 0.3, 0.35, 0.4))
	return sep


func _section_gap() -> Control:
	var gap: Control = Control.new()
	gap.custom_minimum_size = Vector2(0, 6)
	return gap


# ── List management ──────────────────────────────────────────────

func _refresh_list() -> void:
	if _protect_draft():
		return
	var requested: String = _dir_edit.text.strip_edges()
	var dir: DirAccess = DirAccess.open(requested) if not requested.is_empty() else null
	if dir == null:
		_dir_edit.text = _profile_dir
		_status.text = "Cannot open the selected directory."
		return
	_profile_dir = requested
	_dir_edit.text = requested
	_cancel_delete()
	_file_list.clear()
	_selected_path = ""
	_loaded_hash = ""
	_loaded = null
	_status.text = ""
	dir.list_dir_begin()
	var fname: String = dir.get_next()
	while not fname.is_empty():
		if fname.ends_with(PROFILE_EXT) and not dir.current_is_dir():
			_file_list.add_item(fname.trim_suffix(PROFILE_EXT))
		fname = dir.get_next()
	dir.list_dir_end()

	_set_detail_visible(false)


func _on_file_selected(index: int) -> void:
	if _protect_draft() or index < 0 or index >= _file_list.item_count:
		return

	var item_text: String = _file_list.get_item_text(index)
	var full_path: String = _profile_dir.path_join(item_text + PROFILE_EXT)

	_cancel_delete()
	var before: String = _file_hash(full_path)
	if before.is_empty():
		_restore_selection()
		_status.text = "Profile missing or unreadable. Refresh the list."
		return
	var profile: Resource = ResourceLoader.load(full_path, "", ResourceLoader.CACHE_MODE_REPLACE)
	if not profile is XedatsPrecomputedPropagationProfile or before != _file_hash(full_path):
		_restore_selection()
		_status.text = "Cannot load this propagation profile."
		return

	_selected_path = full_path
	_loaded_hash = before
	# Keep the draft independent of subsequent resource cache reloads.
	_populate_form(profile.duplicate() as XedatsPrecomputedPropagationProfile)
	_set_detail_visible(true)


# ── Form population ─────────────────────────────────────────────

func _populate_form(profile: XedatsPrecomputedPropagationProfile) -> void:
	_populating = true
	_loaded = profile
	_propagation_id_edit.text = profile.propagation_id
	_probe_region_id_edit.text = profile.probe_region_id
	_gain_mult_slider.value = profile.gain_multiplier
	_gain_mult_label.text = "%0.2f" % profile.gain_multiplier

	_override_occ_cb.button_pressed = profile.override_enable_occlusion
	_enable_occ_cb.disabled = not profile.override_enable_occlusion
	_enable_occ_cb.button_pressed = profile.enable_occlusion
	_occ_intensity_slider.value = profile.occlusion_intensity
	_occ_intensity_label.text = "%0.2f" % profile.occlusion_intensity

	_override_df_cb.button_pressed = profile.override_enable_distance_filtering
	_enable_df_cb.disabled = not profile.override_enable_distance_filtering
	_enable_df_cb.button_pressed = profile.enable_distance_filtering

	_lowpass_spin.value = profile.lowpass_cutoff_hz
	_highpass_spin.value = profile.highpass_cutoff_hz
	_reverb_wet_slider.value = profile.reverb_wet
	_reverb_wet_label.text = "%0.2f" % profile.reverb_wet
	_reverb_room_slider.value = profile.reverb_room_size
	_reverb_room_label.text = "%0.2f" % profile.reverb_room_size
	_target_bus_edit.text = profile.target_bus_name
	_baseline = _form_values()
	_populating = false
	_mark_dirty()


func _set_detail_visible(visible: bool) -> void:
	_no_selection_label.visible = not visible
	for child: Node in _detail_container.get_children():
		if child != _no_selection_label:
			child.visible = visible


# ── Form interactions ──────────────────────────────────────────

func _on_gain_changed(value: float) -> void:
	_gain_mult_label.text = "%0.2f" % value
	_mark_dirty()


func _on_occ_int_changed(value: float) -> void:
	_occ_intensity_label.text = "%0.2f" % value
	_mark_dirty()


func _on_override_occ_toggled(enabled: bool) -> void:
	_enable_occ_cb.disabled = not enabled
	_mark_dirty()


func _on_override_df_toggled(enabled: bool) -> void:
	_enable_df_cb.disabled = not enabled
	_mark_dirty()


func _on_rw_changed(value: float) -> void:
	_reverb_wet_label.text = "%0.2f" % value
	_mark_dirty()


func _on_rr_changed(value: float) -> void:
	_reverb_room_label.text = "%0.2f" % value
	_mark_dirty()


func _mark_dirty(_value: Variant = null) -> void:
	if _populating or _loaded == null:
		return
	_cancel_delete()
	_dirty = _selected_path.is_empty() or _form_values() != _baseline
	_discard_button.visible = _dirty
	_status.text = "Unsaved changes. Save or discard before switching profiles." if _dirty else ""


func _restore_selection() -> void:
	_file_list.deselect_all()
	for i: int in _file_list.item_count:
		if _profile_dir.path_join(_file_list.get_item_text(i) + PROFILE_EXT) == _selected_path:
			_file_list.select(i)
			return


func _protect_draft() -> bool:
	if _dirty:
		_dir_edit.text = _profile_dir
		_restore_selection()
		_status.text = "Unsaved changes. Save or discard before continuing."
	return _dirty


func _discard_changes() -> void:
	if not _dirty:
		return
	_dir_edit.text = _profile_dir
	if _selected_path.is_empty():
		_loaded = null
		_dirty = false
		_discard_button.hide()
		_status.text = ""
		_set_detail_visible(false)
	else:
		_populate_form(_loaded)
	_restore_selection()


# ── Actions ─────────────────────────────────────────────────────

func _on_create_new() -> void:
	if _protect_draft():
		return
	_selected_path = ""
	_loaded_hash = ""
	_file_list.deselect_all()
	_populate_form(XedatsPrecomputedPropagationProfile.new())
	_set_detail_visible(true)
	_propagation_id_edit.grab_focus()


func _file_hash(path: String) -> String:
	if not FileAccess.file_exists(path):
		return ""
	return FileAccess.get_sha256(path)


func _matches_selection() -> bool:
	var selection: PackedInt32Array = _file_list.get_selected_items()
	if _selected_path.is_empty():
		if selection.is_empty():
			return true
	elif selection.size() == 1:
		var filename: String = _file_list.get_item_text(selection[0]) + PROFILE_EXT
		if _profile_dir.path_join(filename) == _selected_path:
			return true
	_restore_selection()
	_status.text = "Selection restored. Check the profile and try again."
	return false


func _unchanged_on_disk() -> bool:
	if not _loaded_hash.is_empty() and _file_hash(_selected_path) == _loaded_hash:
		return true
	_status.text = "Profile changed or unavailable. Save a copy under a new ID or discard edits and refresh."
	return false


func _can_delete() -> bool:
	if is_queued_for_deletion() or _protect_draft() or _selected_path.is_empty() or _loaded == null:
		return false
	if _dir_edit.text.strip_edges() != _profile_dir:
		_dir_edit.text = _profile_dir
		_status.text = "Directory restored. Check the selection before deleting."
		return false
	return _matches_selection() and _unchanged_on_disk()


func _on_delete() -> void:
	if not _can_delete():
		return
	_pending_delete = _selected_path
	_delete_dialog.dialog_text = "Permanently delete this profile?\n%s" % _pending_delete
	_delete_dialog.popup_centered()


func _cancel_delete() -> void:
	_pending_delete = ""
	_delete_dialog.hide()


func _confirm_delete() -> void:
	var path: String = _pending_delete
	_cancel_delete()
	if path.is_empty() or path != _selected_path or not _can_delete():
		return
	var err: Error = DirAccess.remove_absolute(path)
	if err != OK:
		_status.text = "Delete failed (%s)." % error_string(err)
		return
	_refresh_list()


func _on_save() -> void:
	_cancel_delete()
	if is_queued_for_deletion() or _loaded == null or not _matches_selection():
		return
	if _dir_edit.text.strip_edges() != _profile_dir:
		_dir_edit.text = _profile_dir
		_status.text = "Directory restored. Save again to use the active directory."
		return
	var propagation_id: String = _propagation_id_edit.text.strip_edges()
	if not propagation_id.is_valid_filename() or propagation_id in [".", ".."]:
		_status.text = "Enter a valid propagation ID without path separators."
		return
	# Region fallback profiles may use a filename different from their internal ID.
	var save_path: String = _selected_path
	if save_path.is_empty() or propagation_id != _baseline["propagation_id"]:
		save_path = _profile_dir.path_join(propagation_id + PROFILE_EXT)
	if save_path == _selected_path:
		if not _unchanged_on_disk():
			return
	elif FileAccess.file_exists(save_path):
		_status.text = "That profile already exists. Choose another ID."
		return

	# Keep untouched values at their original precision, even for stepped sliders.
	var profile: XedatsPrecomputedPropagationProfile = _loaded.duplicate() as XedatsPrecomputedPropagationProfile
	var values: Dictionary = _form_values()
	for key: String in values:
		if values[key] != _baseline[key]:
			profile.set(key, values[key])

	var result: int = ResourceSaver.save(profile, save_path)
	if result != OK:
		_status.text = "Save failed (%s). Your changes are still here." % error_string(result)
		return

	_dirty = false
	_discard_button.hide()
	_refresh_list()

	for i: int in _file_list.item_count:
		if _file_list.get_item_text(i) == save_path.get_file().trim_suffix(PROFILE_EXT):
			_file_list.select(i)
			_on_file_selected(i)
			break


func _form_values() -> Dictionary:
	return {
		"propagation_id": _propagation_id_edit.text.strip_edges(),
		"probe_region_id": _probe_region_id_edit.text.strip_edges(),
		"gain_multiplier": _gain_mult_slider.value,
		"override_enable_occlusion": _override_occ_cb.button_pressed,
		"enable_occlusion": _enable_occ_cb.button_pressed,
		"override_enable_distance_filtering": _override_df_cb.button_pressed,
		"enable_distance_filtering": _enable_df_cb.button_pressed,
		"occlusion_intensity": _occ_intensity_slider.value,
		"lowpass_cutoff_hz": _lowpass_spin.value,
		"highpass_cutoff_hz": _highpass_spin.value,
		"reverb_wet": _reverb_wet_slider.value,
		"reverb_room_size": _reverb_room_slider.value,
		"target_bus_name": _target_bus_edit.text.strip_edges(),
	}


func _on_browse() -> void:
	if _protect_draft():
		return
	var fd: EditorFileDialog = EditorFileDialog.new()
	fd.file_mode = EditorFileDialog.FILE_MODE_OPEN_DIR
	fd.current_dir = _profile_dir
	fd.dir_selected.connect(_on_browse_selected)
	fd.access = EditorFileDialog.ACCESS_FILESYSTEM
	add_child(fd)
	fd.popup_centered_ratio(0.4)


func _on_browse_selected(dir: String) -> void:
	_dir_edit.text = dir
	_refresh_list()
