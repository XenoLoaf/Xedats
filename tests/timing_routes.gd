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
	_test_clock()
	_test_tempo()
	_test_order()
	_test_loop()
	_test_file(profile == "2d")
	print("Timing routes %s: %d checks, %d failures" % [profile, _checks, _failed])
	quit(int(_failed != 0))


class Recorder extends MidiSequencer:
	var order: Array[int] = []

	func _dispatch_event(event: MidiSequence.MidiEvent, track_idx: int) -> void:
		if event.event_type == MidiSequence.MidiEventType.PROGRAM_CHANGE:
			order.append(event.program)
		super._dispatch_event(event, track_idx)


func _make(first: Array, second: Array = []) -> Recorder:
	var seq: Recorder = Recorder.new()
	seq.sequence = MidiSequence.new()
	seq.sequence.duration_ticks = 100000
	for events: Array in [first, second]:
		var track: MidiSequence.MidiTrack = MidiSequence.MidiTrack.new()
		track.events = events
		seq.sequence.tracks.append(track)
	root.add_child(seq)
	seq.play()
	return seq


func _event(tick: int, program: int) -> MidiSequence.MidiEvent:
	var e: MidiSequence.MidiEvent = MidiSequence.MidiEvent.new()
	e.event_type = MidiSequence.MidiEventType.PROGRAM_CHANGE
	e.absolute_time = tick
	e.program = program
	return e


func _tempo(tick: int, usec: int) -> MidiSequence.MidiEvent:
	var e: MidiSequence.MidiEvent = _event(tick, 0)
	e.event_type = MidiSequence.MidiEventType.TEMPO
	e.tempo = usec
	return e


func _test_clock() -> void:
	var seq: Recorder = _make([])
	for fps: int in [30, 60, 144, 240]:
		seq.play()
		for frame: int in range(60 * fps):
			seq._process(1.0 / fps)
		print(fps, " FPS, 60 seconds: ", seq.current_tick, " ticks")
		_check(seq.current_tick == 57600, "drift at %d FPS" % fps)
	seq.sequence.division = 24
	seq.play()
	for frame: int in range(120):
		seq._process(1.0 / 120.0)
	_check(seq.current_tick == 48, "subtick frames still advance")
	seq.play()
	seq._process(0.015625)
	seq.pause()
	seq._process(1.0)
	_check(seq.current_tick == 0, "pause freezes time")
	seq.resume()
	seq._process(0.015625)
	_check(seq.current_tick == 1, "resume preserves fractional ticks")
	seq.seek_to_tick(12)
	seq._process(0.015625)
	_check(seq.current_tick == 12, "seek clears previous fraction")
	seq.seek_to_seconds(0.015625)
	seq._process(0.015625)
	_check(seq.current_tick == 1, "seek by seconds retains subtick time")
	seq.free()


func _test_tempo() -> void:
	var seq: Recorder = _make([_tempo(480, 1000000), _tempo(960, 250000)])
	var song: MidiSequence = seq.sequence
	_check(song.get_tempo_at_tick(479) == 500000, "default before first change")
	_check(song.ticks_to_seconds(480) == 0.5, "time at first change")
	_check(song.ticks_to_seconds(1440) == 1.75, "integrate all tempo segments")
	_check(song.seconds_to_ticks(0.25) == 240, "inverse before first change")
	_check(song.seconds_to_ticks(1.625) == 1200, "inverse across changes")
	_check(song.seconds_to_ticks(1.6249) == 1199, "fractional tick floors")
	_check(song.seconds_to_ticks(song.ticks_to_seconds(965)) == 965, "tick round trip")
	seq._process(1.625)
	_check(seq.current_tick == 1200, "single frame crosses tempo changes")
	seq.play()
	for frame: int in range(195):
		seq._process(1.0 / 120.0)
	_check(seq.current_tick == 1200, "small frames match one frame")
	seq.seek_to_seconds(1.625)
	_check(seq.current_tick == 1200, "seek by elapsed seconds")
	seq.tempo_override = 60.0
	seq.play()
	seq._process(1.5)
	_check(seq.current_tick == 720 and seq.get_current_time_seconds() == 1.5, "tempo override")
	seq.free()
	seq = _make([_tempo(480, 750000)], [_tempo(480, 1000000)])
	_check(seq.sequence.get_tempo_at_tick(480) == 1000000, "equal tick changes follow track order")
	seq._process(1.0)
	_check(seq.current_tick == 720, "tempo on second track affects transport")
	seq.free()


func _test_order() -> void:
	var seq: Recorder = _make([_event(10, 2), _event(10, 3), _event(30, 6)],
			[_event(5, 1), _event(10, 4), _event(20, 5)])
	seq._process(0.05)
	_check(seq.order == [1, 2, 3, 4, 5, 6], "stable tick, track and event order")
	seq.seek_to_tick(35)
	_check(seq._channel_programs[0] == 6, "seek restores latest program")
	seq.free()


func _test_loop() -> void:
	var seq: Recorder = _make([_event(0, 1), _tempo(480, 1000000), _event(960, 2)])
	seq.sequence.duration_ticks = 960
	seq.loop = true
	seq._process(3.25)
	_check(seq.current_tick == 240, "loop overflow uses elapsed seconds")
	_check(seq.order == [1, 2, 1, 2, 1], "each crossed loop dispatches its events")
	seq.free()
	seq = _make([_event(0, 1)])
	seq.sequence.duration_ticks = 2
	seq.loop = true
	seq._process(1.03125)
	_check(seq.current_tick == 0 and seq.order.size() <= 65, "pathological loop catch-up is bounded")
	seq.free()


var _release_seconds: float = -1.0


func _test_file(flat: bool) -> void:
	# SMF format 1, 480 PPQN. Change from 120 to 60 BPM at tick 480.
	# The second track holds middle C from tick 240 to tick 720.
	var data: PackedByteArray = (
		"4d546864000000060001000201e0" +
		"4d54726b0000001400ff510307a1208360ff51030f42408360ff2f00" +
		"4d54726b0000000f8170903c648360803c308170ff2f00"
	).hex_decode()
	var song: MidiSequence = MidiSequence.new()
	var result: int = song.load_from_buffer(data)
	_check(result == OK, "format 1 MIDI file loads")
	if result != OK:
		return
	_check(song.division == 480 and song.tracks.size() == 2 and song.duration_ticks == 960, "big-endian MIDI header and track lengths")
	_check(song.ticks_to_seconds(song.duration_ticks) == 1.5, "file duration includes both tempos")

	var seq: MidiSequencer = MidiSequencer.new()
	seq.sequence = song
	seq.is_2d = flat
	seq.note_map = MidiNoteMap.new()
	var stream: AudioStreamWAV = AudioStreamWAV.new()
	var samples: PackedByteArray = PackedByteArray()
	samples.resize(44100)
	stream.data = samples
	var clips: AudioArrayContainer = AudioArrayContainer.new()
	clips.StreamContainer = [stream]
	seq.note_map.default_container = clips
	seq.note_released.connect(func(_n: int, _v: int, _ch: int, _ticks: int, seconds: float) -> void:
		_release_seconds = seconds)
	root.add_child(seq)
	seq.play()
	seq._process(0.75)
	_check(seq.current_tick == 600 and seq.get_note_duration(60, 0) == 0.5, "active note spans tempo boundary")
	seq._process(0.25)
	_check(_release_seconds == 0.75, "release duration uses start and end times")
	seq._process(0.5)
	_check(not seq.is_playing and seq.current_tick == 960, "precise end of file")
	seq.free()

	data[12] = 0xe7
	_check(MidiSequence.new().load_from_buffer(data) == ERR_UNAVAILABLE, "SMPTE is not a PPQN division")
