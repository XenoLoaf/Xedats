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
	_test_grid()
	_test_meter()
	_test_transport()
	_test_gate()
	_test_bus()
	_test_fractional()
	_test_stinger(profile == "2d")
	print("Sync routes %s: %d checks, %d failures" % [profile, _checks, _failed])
	quit(int(_failed != 0))


var _beats: Array[int] = []
var _bars: Array[int] = []
var _ticks: Array[int] = []
var _bar_ticks: Array[int] = []


func _song(length: int, events: Array = []) -> MidiSequence:
	var song: MidiSequence = MidiSequence.new()
	song.duration_ticks = length
	var track: MidiSequence.MidiTrack = MidiSequence.MidiTrack.new()
	track.events = events
	song.tracks = [track]
	return song


func _start(song: MidiSequence) -> MidiSequencer:
	_beats.clear()
	_bars.clear()
	_ticks.clear()
	_bar_ticks.clear()
	var seq: MidiSequencer = MidiSequencer.new()
	seq.sequence = song
	seq.beat.connect(func(n: int) -> void:
		_beats.append(n)
		_ticks.append(seq.current_tick))
	seq.bar.connect(func(n: int) -> void:
		_bars.append(n)
		_bar_ticks.append(seq.current_tick))
	root.add_child(seq)
	seq.play()
	return seq


func _meter(tick: int, top: int, bottom: int) -> MidiSequence.MidiEvent:
	var event: MidiSequence.MidiEvent = MidiSequence.MidiEvent.new()
	event.event_type = MidiSequence.MidiEventType.TIME_SIGNATURE
	event.absolute_time = tick
	event.numerator = top
	event.denominator = bottom
	return event


func _test_grid() -> void:
	var seq: MidiSequencer = _start(_song(3840))
	seq._process(0.0)
	seq._process(0.0)
	_check(_beats == [1] and _bars == [1], "initial downbeat once")
	seq._process(2.1)
	_check(_ticks == [0, 480, 960, 1440, 1920], "all crossed beats")
	_check(_bar_ticks == [0, 1920], "default meter")
	seq._process(2.0)
	_check(_beats == [1, 2, 3, 4, 5, 6, 7, 8] and _bars == [1, 2], "no phantom final downbeat")
	seq.free()


func _test_meter() -> void:
	var tempo: MidiSequence.MidiEvent = MidiSequence.MidiEvent.new()
	tempo.event_type = MidiSequence.MidiEventType.TEMPO
	tempo.absolute_time = 480
	tempo.tempo = 1000000
	var song: MidiSequence = _song(3000, [tempo])
	var track: MidiSequence.MidiTrack = MidiSequence.MidiTrack.new()
	track.events = [_meter(0, 3, 4), _meter(1440, 3, 8)]
	song.tracks.append(track)
	var seq: MidiSequencer = _start(song)
	seq._process(2.5)
	_check(_ticks == [0, 480, 960, 1440], "tempo change and meter transition")
	seq._process(1.5)
	_check(_bar_ticks == [0, 1440, 2160] and _bars == [1, 2, 3], "3/8 bars")
	_check(_beats == [1, 2, 3, 4, 5, 6, 7], "continuous numbering")
	seq.seek_to_tick(1440)
	_check(_bars.size() == 3, "seek suppresses historical bars")
	seq._process(1.5)
	_check(_beats.slice(7) == [5, 6, 7] and _bars == [1, 2, 3, 3], "seek resumes on next beat")
	seq.free()
	seq = _start(_song(2000, [_meter(600, 2, 4)]))
	seq._process(1.8)
	_check(_bar_ticks == [0, 600, 1560], "mid-bar change starts a new measure")
	seq.free()


func _test_transport() -> void:
	var seq: MidiSequencer = _start(_song(960))
	seq.loop = true
	seq._process(2.1)
	_check(_beats == [1, 2, 1, 2, 1] and _bars == [1, 1, 1], "loop wraps once per downbeat")
	seq.pause()
	seq._process(1.0)
	_check(_beats.size() == 5, "pause freezes signals")
	seq.resume()
	seq.beat.connect(func(_n: int) -> void: seq.stop(), CONNECT_ONE_SHOT)
	seq._process(2.0)
	_check(_beats.size() == 6 and not seq.is_playing, "stop callback cancels catch-up")
	seq.free()


func _test_gate() -> void:
	var seq: MidiSequencer = _start(_song(5000, [_meter(0, 3, 8)]))
	seq.tempo_override = 60.0
	var gate: MidiRhythmGate = MidiRhythmGate.new()
	gate.target_bus = ""
	gate.pattern = [1.0, 0.25, 0.5, 0.75]
	gate.step_subdivision = 2
	gate.set_sequencer(seq)
	root.add_child(gate)
	seq._process(0.01)
	gate._process(0.01)
	_check(gate._current_step == 0, "gate starts at pattern origin")
	seq._process(0.76)
	gate._process(0.76)
	_check(gate._current_step == 3, "gate follows meter and tempo override across dropped frames")
	seq.pause()
	gate._process(1.0)
	_check(gate._current_step == 3, "gate holds during pause")
	seq.resume()
	seq.seek_to_tick(120)
	gate._process(0.0)
	_check(gate._current_step == 1, "gate follows seek")
	gate.set_sequencer(null)
	gate._process(0.76)
	_check(gate._current_step == 3, "free-running gate catches up subdivisions")
	gate.free()
	seq.free()


func _test_stinger(flat: bool) -> void:
	var seq: MidiSequencer = _start(_song(6000))
	seq.is_2d = flat
	var audio: XedatsSingleton = XedatsSingleton.instance()
	var original: float = audio.get_category_volume("Music")
	audio.set_category_volume("Music", 0.6)
	var cues: MidiStinger = MidiStinger.new()
	cues.main_sequencer = seq
	root.add_child(cues)
	seq._process(0.1)
	var cue: MidiStingerDefinition = MidiStingerDefinition.new()
	var note: MidiSequence.MidiEvent = MidiSequence.MidiEvent.new()
	note.note = 60
	note.velocity = 100
	var stream: AudioStreamWAV = AudioStreamWAV.new()
	var samples: PackedByteArray = PackedByteArray()
	samples.resize(44100)
	stream.data = samples
	var clips: AudioArrayContainer = AudioArrayContainer.new()
	clips.StreamContainer = [stream]
	cues.note_map = MidiNoteMap.new()
	cues.note_map.default_container = clips
	cue.sequence = _song(480, [note])
	cues.queue_stinger(cue)
	seq._process(1.8)
	_check(not seq.is_paused and not cues._is_stinger_playing, "queued until next bar")
	seq._process(0.7)
	_check(seq.is_paused and seq.current_tick == 1920, "stinger pauses at exact bar")
	_check(cues._active_stinger != null and cues._active_stinger.is_2d == flat, "stinger inherits dimension")
	if cues._active_stinger != null:
		cues._active_stinger._process(0.1)
		var routes: Array[Dictionary] = audio.get_active_player_bus_routes_2d() if flat else audio.get_active_player_bus_routes()
		_check(routes.size() == 1 and routes[0].playing, "cue plays a real pooled voice")
		cues._active_stinger._process(0.4)
	_check(not seq.is_paused and not cues._is_stinger_playing, "completion resumes background")
	_check(audio.get_active_player_bus_routes().is_empty() and audio.get_active_player_bus_routes_2d().is_empty(), "cue returns held voice")
	seq._process(0.1)
	_check(_bar_ticks == [0, 1920] and seq.current_tick == 2016, "resume avoids duplicate downbeat")
	cue.wait_for_bar = false
	cues.queue_stinger(cue)
	_check(seq.is_paused and cues._active_definition == cue, "immediate cue")
	var urgent: MidiStingerDefinition = MidiStingerDefinition.new()
	urgent.priority = 1
	urgent.sequence = _song(240)
	cues.queue_stinger(urgent)
	_check(not seq.is_paused, "replacement waiting for bar cannot deadlock")
	seq._process(2.0)
	_check(cues._active_definition == urgent and seq.current_tick == 3840, "replacement starts on next bar")
	cues._process(0.3)
	_check(is_equal_approx(audio.get_category_volume("Music"), 0.3), "duck relative to original")
	cues.free()
	_check(not seq.is_paused and is_equal_approx(audio.get_category_volume("Music"), 0.6), "exit restores volume and transport")
	seq.pause()
	cues = MidiStinger.new()
	root.add_child(cues)
	cues.main_sequencer = seq
	cues.queue_stinger(cue)
	cues.free()
	_check(seq.is_paused, "cue exit preserves existing pause")
	audio.set_category_volume("Music", original)
	seq.free()


func _test_bus() -> void:
	var index: int = AudioServer.bus_count
	AudioServer.add_bus()
	AudioServer.set_bus_name(index, "XedatsSyncTest")
	AudioServer.set_bus_volume_db(index, -9.0)
	var gate: MidiRhythmGate = MidiRhythmGate.new()
	gate.target_bus = "XedatsSyncTest"
	gate.smoothing = 0.0
	gate.pattern = [0.5]
	root.add_child(gate)
	gate._process(0.01)
	_check(is_equal_approx(AudioServer.get_bus_volume_db(index), -9.0 + linear_to_db(0.5)), "gate scales existing gain")
	gate.enabled = false
	gate._process(0.01)
	_check(is_equal_approx(AudioServer.get_bus_volume_db(index), -9.0), "disabled gate restores gain")
	gate.enabled = true
	gate._process(0.01)
	AudioServer.set_bus_volume_db(index, -12.0)
	gate.free()
	_check(is_equal_approx(AudioServer.get_bus_volume_db(index), -12.0), "gate exit respects external edit")
	AudioServer.remove_bus(index)


func _test_fractional() -> void:
	var song: MidiSequence = _song(10, [_meter(0, 3, 8)])
	song.division = 3
	var seq: MidiSequencer = _start(song)
	seq._process(0.24)
	_check(_beats == [1], "no early fractional beat")
	seq._process(0.01)
	_check(_beats == [1, 2], "fractional beat at tick 1.5")
	seq._process(0.5)
	_check(_bars == [1, 2], "fractional downbeat at tick 4.5")
	seq.free()
