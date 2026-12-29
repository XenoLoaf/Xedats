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
	_clock()
	_order()
	_seeks()
	_loops()
	_resolution()
	_interruption()
	_mixer()
	_source_changes()
	_callback_seek()
	_bus()
	_source_limit()
	print("Automation routes %s: %d checks, %d failures" % [profile, _checks, _failed])
	quit(int(_failed != 0))


var _values: Array[int] = []


func _cc(tick: int, value: int, channel: int = 0, controller: int = 7) -> MidiSequence.MidiEvent:
	var event: MidiSequence.MidiEvent = MidiSequence.MidiEvent.new()
	event.event_type = MidiSequence.MidiEventType.CONTROL_CHANGE
	event.absolute_time = tick
	event.channel = channel
	event.controller = controller
	event.value = value
	return event


func _song(length: int, first: Array, second: Array = []) -> MidiSequence:
	var song: MidiSequence = MidiSequence.new()
	song.duration_ticks = length
	for events: Array in [first, second]:
		var track: MidiSequence.MidiTrack = MidiSequence.MidiTrack.new()
		track.events = events
		song.tracks.append(track)
	return song


func _source(song: MidiSequence) -> MidiSequencer:
	var seq: MidiSequencer = MidiSequencer.new()
	seq.sequence = song
	root.add_child(seq)
	seq.play()
	return seq


func _lane(song: MidiSequence, seq: MidiSequencer = null) -> MidiParameterAutomationLane:
	_values.clear()
	var lane: MidiParameterAutomationLane = MidiParameterAutomationLane.new()
	lane.sequence = song
	var binding: MidiAutomationBinding = MidiAutomationBinding.new()
	binding.target_type = MidiAutomationBinding.TargetType.GENERIC_SIGNAL
	binding.channel = 0
	binding.max_value = 127.0
	binding.cc_applied.connect(func(_cc_num: int, value: float, _normalized: float) -> void:
		_values.append(roundi(value)))
	lane.bindings = [binding]
	if seq != null:
		lane.sync_to_sequencer(seq)
	root.add_child(lane)
	lane.play()
	return lane


func _clock() -> void:
	var lane: MidiParameterAutomationLane = _lane(_song(60000, [_cc(57600, 1)]))
	for fps: int in [30, 60, 144, 240]:
		lane.play()
		_values.clear()
		for frame: int in range(fps * 60):
			lane._process(1.0 / fps)
		print(fps, " FPS, 60 seconds: ", lane._current_tick)
		_check(lane._current_tick == 57600 and _values == [1], "minute at %d FPS" % fps)
	lane.sequence.division = 24
	lane.play()
	for frame: int in range(120):
		lane._process(1.0 / 120.0)
	_check(lane._current_tick == 48, "sub-tick frames")
	lane.free()


func _order() -> void:
	var lane: MidiParameterAutomationLane = _lane(_song(96,
		[_cc(0, 1), _cc(24, 3), _cc(24, 4), _cc(96, 6)],
		[_cc(12, 2), _cc(24, 5), _cc(48, 7, 1), _cc(60, 8, 0, 8)]))
	lane._process(0.1)
	_check(_values == [1, 2, 3, 4, 5, 6], "stable tick order and channel/controller filters")
	_check(not lane.is_playing, "standalone finishes")
	lane._process(0.5)
	_check(_values.count(6) == 1, "final tick exactly once")
	lane.free()


func _seeks() -> void:
	var song: MidiSequence = _song(960, [_cc(0, 1), _cc(240, 3), _cc(480, 4)], [_cc(120, 2)])
	var seq: MidiSequencer = _source(song)
	var lane: MidiParameterAutomationLane = _lane(song, seq)
	seq._process(0.55)
	lane._process(0.55)
	_check(_values == [1, 2, 3, 4], "sync normal ordering")
	_values.clear()
	seq.pause()
	lane._process(1.0)
	_check(_values.is_empty(), "pause suppresses repeats")
	seq.seek_to_tick(160)
	lane._process(0.0)
	_check(_values == [2], "rewind restores latest value once")
	seq.resume()
	seq._process(0.1)
	lane._process(0.1)
	_check(_values == [2, 3], "rewind re-arms future changes")
	_values.clear()
	seq.seek_to_tick(0)
	lane._process(0.0)
	seq.seek_to_tick(600)
	lane._process(0.0)
	_check(_values == [1, 4], "forward seek skips intermediate CC callbacks")
	seq.play()
	lane._process(0.0)
	_check(not _values.is_empty() and _values.back() == 1, "source restart")
	lane.free()
	seq.free()


func _loops() -> void:
	var song: MidiSequence = _song(960, [_cc(0, 1), _cc(480, 2), _cc(960, 3)])
	var seq: MidiSequencer = _source(song)
	seq.loop = true
	var lane: MidiParameterAutomationLane = _lane(song, seq)
	lane._process(0.0)
	seq._process(1.0)
	lane._process(1.0)
	_check(_values == [1, 2, 3, 1], "exact wrap at tick zero")
	_values.clear()
	seq._process(2.75)
	lane._process(2.75)
	_check(_values == [2, 3, 1, 2, 3, 1, 2], "multiple wraps in one frame")
	_values.clear()
	seq._process(0.5)
	lane._process(0.5)
	_check(_values == [3, 1], "crossing loop tail")
	lane.free()
	seq.free()


func _resolution() -> void:
	var seq: MidiSequencer = _source(_song(960, []))
	seq.loop = true
	var song: MidiSequence = _song(120, [_cc(60, 1), _cc(120, 2)])
	song.division = 240
	var lane: MidiParameterAutomationLane = _lane(song, seq)
	seq._process(0.1)
	lane._process(0.1)
	_check(_values.is_empty() and lane._current_tick == 48, "match quarter notes across PPQN")
	seq._process(0.3)
	lane._process(0.3)
	_check(_values == [1, 2] and lane.is_playing, "short lane waits for source wrap")
	_values.clear()
	seq._process(0.75)
	lane._process(0.75)
	_check(_values == [1], "short lane re-arms")
	lane.unsync()
	lane._process(0.05)
	_check(lane._current_tick == 96, "unsync continues from local position")
	lane.free()
	seq.free()


func _interruption() -> void:
	var lane: MidiParameterAutomationLane = _lane(_song(960, [_cc(0, 1), _cc(48, 2)]))
	lane.bindings[0].cc_applied.connect(func(_c: int, _v: float, _n: float) -> void: lane.stop(), CONNECT_ONE_SHOT)
	lane._process(0.1)
	_check(_values == [1], "callback stop cancels batch")
	lane.free()


func _mixer() -> void:
	var song: MidiSequence = _song(960, [_cc(120, 127), _cc(480, 0)])
	var seq: MidiSequencer = _source(song)
	var lane: MidiParameterAutomationLane = _lane(song, seq)
	var audio: XedatsSingleton = XedatsSingleton.instance()
	var original: float = audio.get_category_volume("Music")
	audio.set_category_volume("Music", 0.6)
	var binding: MidiAutomationBinding = MidiAutomationBinding.new()
	binding.target_name = "Music"
	lane.bindings.append(binding)
	seq.seek_to_tick(600)
	lane._process(0.0)
	_check(is_zero_approx(audio.get_category_volume("Music")), "mixer receives final CC")
	seq.seek_to_tick(240)
	lane._process(0.0)
	_check(is_equal_approx(audio.get_category_volume("Music"), 1.0), "mixer restores earlier CC")
	seq.seek_to_tick(0)
	lane._process(0.0)
	_check(is_equal_approx(audio.get_category_volume("Music"), 0.6), "before first CC restores prior volume")
	audio.set_category_volume("Music", original)
	lane.free()
	seq.free()


func _source_changes() -> void:
	var song: MidiSequence = _song(960, [_cc(0, 1), _cc(120, 2), _cc(480, 3), _cc(960, 4)])
	var first: MidiSequencer = _source(song)
	var second: MidiSequencer = _source(song)
	first.seek_to_tick(600)
	var lane: MidiParameterAutomationLane = _lane(song, first)
	lane._process(0.0)
	_check(_values == [3], "mid-song attachment skips historical callbacks")
	second.seek_to_tick(120)
	lane.sync_to_sequencer(second)
	lane._process(0.0)
	_check(_values == [3, 2], "rebind to earlier source")
	_values.clear()
	second._process(1.0)
	lane._process(1.0)
	_check(_values == [3, 4] and not lane.is_playing, "source completion drains last controllers")
	lane.sync_to_sequencer(first)
	lane.play()
	first.free()
	lane._process(0.1)
	_check(not lane.is_playing, "lost source stops lane")
	lane.free()
	second.free()


func _callback_seek() -> void:
	var song: MidiSequence = _song(960, [_cc(0, 1), _cc(120, 2), _cc(480, 3)])
	var seq: MidiSequencer = _source(song)
	var lane: MidiParameterAutomationLane = _lane(song, seq)
	lane.bindings[0].cc_applied.connect(func(_c: int, _v: float, _n: float) -> void: seq.seek_to_tick(120), CONNECT_ONE_SHOT)
	seq._process(0.6)
	lane._process(0.6)
	_check(_values == [1], "source seek interrupts old batch")
	lane._process(0.0)
	_check(_values == [1, 2], "callback seek restores new position")
	lane.free()
	seq.free()


func _bus() -> void:
	var index: int = AudioServer.bus_count
	AudioServer.add_bus()
	AudioServer.set_bus_name(index, "XedatsAutomationTest")
	AudioServer.set_bus_volume_db(index, -9.0)
	var song: MidiSequence = _song(960, [_cc(120, 127)])
	var seq: MidiSequencer = _source(song)
	var lane: MidiParameterAutomationLane = _lane(song, seq)
	var binding: MidiAutomationBinding = MidiAutomationBinding.new()
	binding.target_type = MidiAutomationBinding.TargetType.BUS_VOLUME
	binding.target_name = "XedatsAutomationTest"
	lane.bindings.append(binding)
	seq.seek_to_tick(240)
	lane._process(0.0)
	_check(is_zero_approx(AudioServer.get_bus_volume_db(index)), "bus controller applied")
	seq.seek_to_tick(60)
	lane._process(0.0)
	_check(is_equal_approx(AudioServer.get_bus_volume_db(index), -9.0), "original bus dB before first CC")
	seq.seek_to_tick(240)
	lane._process(0.0)
	AudioServer.set_bus_volume_db(index, -12.0)
	seq.seek_to_tick(0)
	lane._process(0.0)
	_check(is_equal_approx(AudioServer.get_bus_volume_db(index), -12.0), "preserve outside bus edit")
	lane.free()
	seq.free()
	AudioServer.remove_bus(index)


func _source_limit() -> void:
	var seq: MidiSequencer = _source(_song(480, []))
	seq.loop = true
	var lane: MidiParameterAutomationLane = _lane(_song(960, [_cc(0, 1), _cc(480, 2), _cc(960, 3)]), seq)
	seq._process(0.5)
	lane._process(0.5)
	_check(_values == [1, 2, 1], "longer lane limited to source end")
	lane.free()
	seq.free()
