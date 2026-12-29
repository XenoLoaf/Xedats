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
	_audio = XedatsSingleton.instance()
	await process_frame
	var stream: AudioStreamWAV = AudioStreamWAV.new()
	var data: PackedByteArray = PackedByteArray()
	data.resize(44100)
	stream.data = data
	_clips.StreamContainer = [stream]
	var flat: bool = profile == "2d"
	var events: AudioEventSystem = _audio.get_event_system()
	_check(events.register_event("learn.hit", _clips, 1.0, 1.0, "SFX", not flat), "register fixture event")
	_test_controls()
	_test_notes(flat)
	_test_invalid()
	_test_cancel()
	_test_conflicts()
	_test_base_input()
	events.unregister_event("learn.hit")
	print("Learn routes %s: %d checks, %d failures" % [profile, _checks, _failed])
	quit(int(_failed != 0))


const Target = MidiLivePerformanceController.LearnTargetType
var _audio: XedatsSingleton
var _clips: AudioArrayContainer = AudioArrayContainer.new()
var _learned: Array[Array] = []
var _controls: Array[Array] = []
var _notes: Array[int] = []
var _offs: Array[int] = []
var _ignored: Array[int] = []
var _errors: Array[String] = []


func _controller() -> MidiLivePerformanceController:
	_learned.clear()
	_controls.clear()
	_notes.clear()
	_offs.clear()
	_ignored.clear()
	_errors.clear()
	var live: MidiLivePerformanceController = MidiLivePerformanceController.new()
	live.auto_open = false
	live.learned.connect(func(number: int, channel: int, target: String) -> void:
		_learned.append([number, channel, target]))
	live.cc_received.connect(func(number: int, value: int, channel: int) -> void:
		_controls.append([number, value, channel]))
	live.note_triggered.connect(func(note: int, _v: int, _ch: int, _name: String) -> void: _notes.append(note))
	live.note_off.connect(func(note: int, _ch: int) -> void: _offs.append(note))
	live.message_discarded.connect(func(number: int, _ch: int, _why: String) -> void: _ignored.append(number))
	if live.has_signal("learn_failed"):
		live.connect("learn_failed", func(reason: String) -> void: _errors.append(reason))
	root.add_child(live)
	return live


func _cc(number: int, value: int, channel: int = 2) -> InputEventMIDI:
	var event: InputEventMIDI = InputEventMIDI.new()
	event.message = MIDI_MESSAGE_CONTROL_CHANGE
	event.channel = channel
	event.controller_number = number
	event.controller_value = value
	return event


func _note(number: int, velocity: int = 96, channel: int = 2) -> InputEventMIDI:
	var event: InputEventMIDI = InputEventMIDI.new()
	event.message = MIDI_MESSAGE_NOTE_ON
	event.channel = channel
	event.pitch = number
	event.velocity = velocity
	return event


func _test_controls() -> void:
	var live: MidiLivePerformanceController = _controller()
	var original: float = _audio.get_category_volume("Music")
	_audio.set_category_volume("Music", 0.5)
	live.channel_filter = 2
	live.set_learn_target("Music", Target.CATEGORY_VOLUME)
	live.start_learn()
	live._input(_note(60))
	_check(live.learn_mode and _notes == [60], "note passes through while learning a CC")
	live._input(_cc(74, 80, 1))
	_check(_ignored == [74] and live.learn_mode, "filtered CC reports its own number")
	live.enabled = false
	live._input(_cc(74, 80))
	_check(_learned.is_empty() and live.learn_mode, "disabled input cannot learn")
	live.enabled = true
	live._input(_cc(74, 0))
	_check(_learned == [[74, 2, "Music"]] and not live.learn_mode, "CC capture including zero value")
	_check(live.cc_volumes.get(74) == "Music", "CC stored")
	_check(_controls.is_empty() and is_equal_approx(_audio.get_category_volume("Music"), 0.5), "capture does not apply volume")
	live._input(_cc(74, 32))
	_check(_controls == [[74, 32, 2]], "next CC reports real value")
	_check(is_equal_approx(_audio.get_category_volume("Music"), 32.0 / 127.0), "learned fader changes volume")
	live._input(_cc(74, 127))
	_check(_learned.size() == 1 and is_equal_approx(_audio.get_category_volume("Music"), 1.0), "one-shot capture and full scale")
	live.remove_cc_volume(74)
	live._input(_cc(74, 0))
	_check(_controls.size() == 3 and is_equal_approx(_audio.get_category_volume("Music"), 1.0), "unbound CC still signals")
	_audio.set_category_volume("Music", original)
	live.free()


func _test_notes(flat: bool) -> void:
	var live: MidiLivePerformanceController = _controller()
	live.is_2d = flat
	live.note_map = MidiNoteMap.new()
	live.set_learn_cc_mode(false)
	live.set_learn_target("learn.hit", Target.EVENT_TRIGGER)
	live.start_learn()
	live._input(_cc(60, 100))
	_check(live.learn_mode and _controls == [[60, 100, 2]], "CC passes through during note learn")
	_check(live.note_map.note_events.is_empty() and _learned.is_empty(), "wrong type does not mutate map")
	live._input(_note(60, 0))
	var release: InputEventMIDI = _note(61)
	release.message = MIDI_MESSAGE_NOTE_OFF
	live._input(release)
	_check(_offs == [60, 61] and live.learn_mode, "releases do not bind")
	live._input(_note(60))
	_check(_learned == [[60, 2, "learn.hit"]] and not live.learn_mode, "note capture")
	_check(_notes.is_empty() and live.note_map.get_note_event(60) == "learn.hit", "capture consumes note")
	live._input(_note(60))
	var routes: Array[Dictionary] = _audio.get_active_player_bus_routes_2d() if flat else _audio.get_active_player_bus_routes()
	_check(_notes == [60] and routes.size() == 1 and routes[0].playing, "next note plays named audio")
	_check(_audio.get_event_system().get_event("learn.hit").current_playback_count == 1, "registered event used")
	for route: Dictionary in routes:
		var player: Node = root.get_node(route.player_path)
		if flat:
			_audio.return_player_2d_to_pool(player)
		else:
			_audio.return_player_to_pool(player)
	live.free()


func _test_invalid() -> void:
	var live: MidiLivePerformanceController = _controller()
	live.set_learn_cc_mode(false)
	live.set_learn_target("learn.hit", Target.EVENT_TRIGGER)
	live.start_learn()
	_check(not live.learn_mode and _errors == ["missing_note_map"], "missing map refused")
	live._input(_note(62))
	_check(_learned.is_empty(), "missing map cannot report success")
	live.note_map = MidiNoteMap.new()
	live.set_learn_target("effect", Target.BUS_EFFECT)
	live.start_learn()
	_check(not live.learn_mode and _errors.has("unsupported_target"), "unimplemented target refused")
	live._input(_note(63))
	_check(_learned.is_empty(), "unsupported binding cannot report success")
	live.set_learn_target("Music", Target.CATEGORY_VOLUME)
	live.start_learn()
	_check(not live.learn_mode and _errors.has("mode_mismatch"), "note cannot bind a fader")
	live.set_learn_cc_mode(true)
	live.set_learn_target("learn.hit", Target.EVENT_TRIGGER)
	live.start_learn()
	_check(not live.learn_mode, "CC cannot bind a note")
	live.set_learn_target("  ", Target.CATEGORY_VOLUME)
	live.start_learn()
	_check(not live.learn_mode and _errors.has("empty_target"), "blank target refused")
	live.set_learn_cc_mode(false)
	live.set_learn_target("learn.hit", Target.EVENT_TRIGGER)
	live.start_learn()
	live.note_map = null
	live._input(_note(64))
	_check(_learned.is_empty() and _errors.count("missing_note_map") == 2, "lost map rechecked at capture")
	live.note_map = MidiNoteMap.new()
	live.note_map.set_note_event(65, "prior")
	live.note_map.set_note_container(65, _clips)
	live.start_learn()
	live._input(_note(65))
	_check(_errors.has("container_override") and _learned.is_empty(), "shadowed event cannot report success")
	_check(live.note_map.get_note_event(65) == "prior" and live.note_map.get_note_container(65) == _clips, "conflict preserves prior mappings")
	live.free()


func _test_cancel() -> void:
	var live: MidiLivePerformanceController = _controller()
	live.set_learn_target("SFX", Target.CATEGORY_VOLUME)
	live.start_learn()
	live.stop_learn()
	live._input(_cc(7, 44))
	_check(_controls == [[7, 44, 2]] and live.cc_volumes.is_empty(), "cancel restores normal dispatch")
	live.learned.connect(func(_cc_num: int, _ch: int, _name: String) -> void: live.start_learn(), CONNECT_ONE_SHOT)
	live.start_learn()
	live._input(_cc(0, 0))
	_check(live.learn_mode and live.cc_volumes.has(0), "listener can rearm during learned signal")
	live._input(_cc(127, 127))
	_check(_learned.size() == 2 and live.cc_volumes.has(127) and not live.learn_mode, "second capture at range limit")
	live.free()


func _test_conflicts() -> void:
	var live: MidiLivePerformanceController = _controller()
	live.note_map = MidiNoteMap.new()
	live.note_map.default_container = _clips
	live.set_learn_cc_mode(false)
	live.set_learn_target("learn.hit", Target.EVENT_TRIGGER)
	live.start_learn()
	live._input(_note(66))
	_check(_errors == ["container_override"] and live.note_map.note_events.is_empty(), "default container keeps priority")
	live.note_map.default_container = null
	live.note_map.set_channel_container(2, _clips)
	live.start_learn()
	live._input(_note(66))
	_check(_errors.size() == 2 and not live.learn_mode, "channel clip prevents ineffective mapping")
	live.start_learn()
	live._input(_note(66, 96, 3))
	_check(_learned == [[66, 3, "learn.hit"]], "unmasked channel can learn")
	_check(live.note_map.resolve(66, 2, 0).container == _clips, "other channel retains direct clip")
	live.set_learn_cc_mode(true)
	live.set_learn_target("SFX", Target.CATEGORY_VOLUME)
	live.set_cc_volume(11, "Music")
	live.start_learn()
	live.set_learn_target("effect", Target.BUS_EFFECT)
	live._input(_cc(11, 90))
	_check(_errors.back() == "unsupported_target" and live.cc_volumes.get(11) == "Music", "changed target preserves old binding")
	_check(_learned.size() == 1 and not live.learn_mode, "failure does not signal success")
	live.free()


func _test_base_input() -> void:
	var input: XedatsMIDIInput = XedatsMIDIInput.new()
	input.auto_open = false
	input.set_cc_volume(11, "SFX")
	root.add_child(input)
	var original: float = _audio.get_category_volume("SFX")
	input._input(_cc(11, 0))
	_check(is_zero_approx(_audio.get_category_volume("SFX")), "plain input mute")
	input._input(_cc(11, 64))
	_check(is_equal_approx(_audio.get_category_volume("SFX"), 64.0 / 127.0), "plain input normalized volume")
	_audio.set_category_volume("SFX", original)
	input.free()
