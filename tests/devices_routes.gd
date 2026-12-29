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
	var driver: FakeDriver = FakeDriver.new()
	XedatsMIDIInput._driver = driver
	_test_shared(driver)
	_test_manual(driver)
	_test_empty(driver)
	_test_external(driver)
	XedatsMIDIInput._driver = OS
	print("Devices routes %s: %d checks, %d failures" % [profile, _checks, _failed])
	quit(int(_failed != 0))


class FakeDriver:
	var opens: int = 0
	var closes: int = 0
	var devices: PackedStringArray = []
	var available: bool = true

	func open_midi_inputs() -> void:
		opens += 1
		if available:
			devices = ["Keyboard"]

	func close_midi_inputs() -> void:
		closes += 1
		devices.clear()

	func get_connected_midi_inputs() -> PackedStringArray:
		return devices.duplicate()


func _test_shared(driver: FakeDriver) -> void:
	var first: XedatsMIDIInput = XedatsMIDIInput.new()
	var live: MidiLivePerformanceController = MidiLivePerformanceController.new()
	var reports: Array = []
	first.midi_opened.connect(func(names: Array) -> void: reports.append(names))
	live.midi_opened.connect(func(names: Array) -> void: reports.append(names))
	root.add_child(first)
	first.open_midi()
	root.add_child(live)
	_check(driver.opens == 1, "base and live listeners open once")
	_check(reports == [["Keyboard"], ["Keyboard"]], "one report per acquisition")
	first.close_midi()
	first.close_midi()
	first.enabled = false
	first.enabled = true
	_check(driver.opens == 1 and reports.size() == 2, "explicit close survives toggling enabled")
	_check(driver.closes == 0, "closing first listener preserves shared driver")
	_check(first.get_connected_devices().is_empty() and not first.is_processing_input(), "closed listener inactive")
	_check(live.get_connected_devices() == ["Keyboard"] and live.is_processing_input(), "live listener still active")
	first.free()
	root.remove_child(live)
	_check(driver.closes == 1 and live.get_connected_devices().is_empty(), "last exit releases driver")
	root.add_child(live)
	_check(driver.opens == 2 and reports.size() == 3, "automatic listener reacquires on re-entry")
	_check(live.is_processing_input() and live.get_connected_devices() == ["Keyboard"], "re-entered listener active")
	live.set_enabled(false)
	_check(not live.is_processing_input() and driver.closes == 1, "disable pauses delivery")
	live.set_enabled(true)
	_check(live.is_processing_input() and driver.opens == 2, "resume without duplicate open")
	live.free()
	_check(driver.closes == 2, "free releases final listener")


func _test_manual(driver: FakeDriver) -> void:
	driver.opens = 0
	driver.closes = 0
	var manual: XedatsMIDIInput = XedatsMIDIInput.new()
	manual.auto_open = false
	root.add_child(manual)
	_check(not manual.is_processing_input() and driver.opens == 0, "manual listener starts inactive")
	manual.open_midi()
	_check(manual.is_processing_input() and driver.opens == 1, "manual open")
	root.remove_child(manual)
	root.add_child(manual)
	_check(driver.closes == 1 and driver.opens == 1 and not manual.is_processing_input(), "manual re-entry waits for open")
	manual.midi_opened.connect(func(_devices: Array) -> void: manual.close_midi())
	manual.open_midi()
	_check(driver.closes == 2 and not manual.is_processing_input(), "close inside opened signal")
	manual.free()
	var detached: XedatsMIDIInput = XedatsMIDIInput.new()
	detached.open_midi()
	detached.free()
	_check(driver.opens == 3 and driver.closes == 3, "detached manual open cleaned up on free")
	var paused: XedatsMIDIInput = XedatsMIDIInput.new()
	paused.enabled = false
	root.add_child(paused)
	_check(driver.opens == 3 and not paused.is_processing_input(), "disabled listener waits")
	paused.enabled = true
	_check(driver.opens == 4 and paused.is_processing_input(), "first enable opens automatic listener")
	paused.free()
	_check(driver.closes == 4, "late activation balanced")


func _test_empty(driver: FakeDriver) -> void:
	driver.devices.clear()
	driver.available = false
	driver.opens = 0
	driver.closes = 0
	var first: XedatsMIDIInput = XedatsMIDIInput.new()
	var second: XedatsMIDIInput = XedatsMIDIInput.new()
	root.add_child(first)
	root.add_child(second)
	_check(driver.opens == 1 and first.get_connected_devices().is_empty(), "empty device list still shares driver")
	first.free()
	_check(driver.closes == 0, "first exit leaves empty driver open")
	driver.devices = ["Late keyboard"]
	_check(second.get_connected_devices() == ["Late keyboard"], "device queries refresh")
	second.free()
	_check(driver.closes == 1, "last exit closes initially empty driver")
	driver.available = true


func _test_external(driver: FakeDriver) -> void:
	driver.devices = ["External"]
	driver.opens = 0
	driver.closes = 0
	var listener: XedatsMIDIInput = XedatsMIDIInput.new()
	root.add_child(listener)
	_check(driver.opens == 0 and listener.get_connected_devices() == ["External"], "reuse visible external devices")
	listener.free()
	_check(driver.closes == 0 and driver.devices == PackedStringArray(["External"]), "external driver left open")
