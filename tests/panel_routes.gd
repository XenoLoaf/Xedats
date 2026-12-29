## Run in an isolated profile with Xedats installed. See tests/README.md.
extends SceneTree

var _failed: int = 0
var _checks: int = 0


func _initialize() -> void:
	call_deferred("_run")


func _check(p_result: bool, p_message: String) -> void:
	_checks += 1
	if not p_result:
		_failed += 1
		printerr("FAIL: ", p_message)


func _run() -> void:
	var args: PackedStringArray = OS.get_cmdline_user_args()
	if args.size() != 1 or args[0] not in ["full", "2d", "3d"]:
		printerr("Expected one profile argument: full, 2d or 3d")
		quit(2)
		return
	var profile: String = args[0]
	_test_platforms()
	_test_borrowed()
	_test_panel()
	print("Panel routes %s: %d checks, %d failures" % [profile, _checks, _failed])
	quit(int(_failed != 0))


const MidiPanel = preload("res://addons/xedats/editor/midi_device_panel.gd")


class FakeDriver:
	var platform: String = "Linux"
	var devices: PackedStringArray = []
	var opens: int = 0
	var closes: int = 0
	var queries: int = 0

	func get_name() -> String:
		return platform

	func get_connected_midi_inputs() -> PackedStringArray:
		queries += 1
		return devices.duplicate()

	func open_midi_inputs() -> void:
		opens += 1
		devices = ["Board %d" % opens]

	func close_midi_inputs() -> void:
		closes += 1
		devices.clear()


func _test_platforms() -> void:
	var driver: FakeDriver = FakeDriver.new()
	var panel: MidiPanel = MidiPanel.new()
	panel._driver = driver
	for platform: String in ["Linux", "Windows", "macOS", "Web"]:
		driver.platform = platform
		_check(panel._is_midi_supported(), platform + " without MIDI feature tag")
	driver.platform = "Android"
	root.add_child(panel)
	panel.refresh_devices()
	_check(driver.opens == 0 and driver.queries == 0, "unsupported refresh never touches driver")
	_check(panel._refresh_button.disabled and panel._toggle_monitor_button.disabled, "unsupported controls disabled")
	_check(not panel._devices_label.text.contains("Scanning"), "unsupported scan finishes")
	panel.free()
	_check(driver.closes == 0, "unsupported exit leaves driver alone")
	driver = FakeDriver.new()
	driver.platform = "Web"
	panel = MidiPanel.new()
	panel._driver = driver
	root.add_child(panel)
	_check(driver.opens == 0 and not panel._refresh_button.disabled, "Web waits for user gesture")
	panel._refresh_button.pressed.emit()
	_check(driver.opens == 1 and panel._devices_label.text.contains("Board 1"), "Web opens from Refresh")
	panel.refresh_devices()
	_check(driver.opens == 1 and driver.closes == 0, "Web can poll asynchronous device list")
	panel.free()
	_check(driver.closes == 1, "Web release")


func _test_borrowed() -> void:
	var driver: FakeDriver = FakeDriver.new()
	driver.devices = ["External"]
	var panel: MidiPanel = MidiPanel.new()
	panel._driver = driver
	root.add_child(panel)
	_check(driver.opens == 0 and panel._devices_label.text.contains("External"), "display existing devices")
	driver.devices = ["Changed"]
	panel.refresh_devices()
	_check(driver.opens == 0 and driver.closes == 0 and panel._devices_label.text.contains("Changed"), "borrowed refresh only queries")
	driver.devices.clear()
	panel.refresh_devices()
	_check(panel._status_label.text.contains("No MIDI devices"), "empty borrowed list")
	_check(panel._devices_label.text.contains("Rescan in the tool"), "borrowed driver guidance")
	panel.free()
	_check(driver.closes == 0, "borrowed driver survives exit")


func _test_panel() -> void:
	var driver: FakeDriver = FakeDriver.new()
	var panel: MidiPanel = MidiPanel.new()
	panel._driver = driver
	panel.hide()
	root.add_child(panel)
	_check(driver.opens == 0 and driver.queries == 0, "hidden panel waits")
	panel.show()
	_check(driver.opens == 1 and panel._devices_label.text.contains("Board 1"), "first show scans")
	_check(not panel.is_processing_input(), "monitor initially off")
	panel.refresh_devices()
	_check(driver.opens == 2 and driver.closes == 1 and panel._devices_label.text.contains("Board 2"), "owned desktop refresh rescans")
	panel._toggle_monitor_button.button_pressed = true
	_check(panel.is_processing_input(), "monitor enabled")
	var cc: InputEventMIDI = InputEventMIDI.new()
	cc.message = MIDI_MESSAGE_CONTROL_CHANGE
	cc.controller_number = 74
	cc.controller_value = 99
	root.push_input(cc)
	_check(not root.is_input_handled(), "monitor leaves input available")
	_check(panel._monitor_label.text.contains("74 = 99"), "controller display")
	panel.hide()
	_check(not panel.is_processing_input(), "hidden monitor pauses")
	panel.show()
	_check(panel.is_processing_input() and driver.opens == 2, "show resumes without reopening")
	root.remove_child(panel)
	_check(driver.closes == 2 and not panel._midi_open, "exit releases ownership")
	root.add_child(panel)
	_check(driver.opens == 3 and panel.get_child_count() == 1, "re-entry without duplicate controls")
	panel.free()
	_check(driver.closes == 3, "balanced final close")
