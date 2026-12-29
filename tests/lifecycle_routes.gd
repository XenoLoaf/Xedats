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
	for flat: bool in [true, false]:
		if profile == ("3d" if flat else "2d"):
			continue
		_flat = flat
		_test_notes()
		_test_timeline()
		_test_interruptions()
		_test_reuse()
		_test_callbacks()
	print("Lifecycle routes %s: %d checks, %d failures" % [profile, _checks, _failed])
	quit(int(_failed != 0))


var _audio: XedatsSingleton
var _flat: bool
var _clips: AudioArrayContainer = AudioArrayContainer.new()
var _released: Array[Array] = []


func _setup(seq: MidiSequencer) -> void:
	_released.clear()
	seq.is_2d = _flat
	seq.note_map = MidiNoteMap.new()
	seq.note_map.default_container = _clips
	seq.sequence = MidiSequence.new()
	seq.sequence.tracks = [MidiSequence.MidiTrack.new()]
	seq.sequence.duration_ticks = 100
	seq.note_released.connect(func(n: int, v: int, ch: int, ticks: int, _seconds: float) -> void:
		_released.append([n, v, ch, ticks]))
	root.add_child(seq)
	seq.play()


func _note(seq: MidiSequencer, tick: int, on: bool, channel: int = 0, velocity: int = 90) -> void:
	var event: MidiSequence.MidiEvent = MidiSequence.MidiEvent.new()
	event.note = 60
	event.channel = channel
	event.velocity = velocity
	event.event_type = MidiSequence.MidiEventType.NOTE_ON if on else MidiSequence.MidiEventType.NOTE_OFF
	seq.current_tick = tick
	seq._dispatch_event(event, 0)


func _pedal(seq: MidiSequencer, down: bool, channel: int = 0) -> void:
	var event: MidiSequence.MidiEvent = MidiSequence.MidiEvent.new()
	event.event_type = MidiSequence.MidiEventType.CONTROL_CHANGE
	event.channel = channel
	event.controller = 64
	event.value = 64 if down else 63
	seq._dispatch_event(event, 0)


func _players() -> Array[Dictionary]:
	return _audio.get_active_player_bus_routes_2d() if _flat else _audio.get_active_player_bus_routes()


func _test_notes() -> void:
	var seq: MidiSequencer = MidiSequencer.new()
	_setup(seq)
	_note(seq, 1, true)
	_note(seq, 2, true, 1)
	_pedal(seq, true)
	_note(seq, 4, false, 0, 12)
	_note(seq, 6, false, 1, 13)
	_check(_released == [[60, 13, 1, 4]], "pedal isolated to channel")
	_note(seq, 7, true)
	_pedal(seq, false)
	_check(_released == [[60, 13, 1, 4], [60, 12, 0, 3]], "original key-off timing survives sustain")
	_note(seq, 8, true)
	_note(seq, 12, false, 0, 14)
	_note(seq, 14, false, 0, 15)
	_check(_released.slice(2) == [[60, 14, 0, 5], [60, 15, 0, 6]], "overlapping keys release FIFO")
	_check(_players().size() == 4, "one-shots finish after key-off")
	seq.stop()
	_check(_players().is_empty(), "stop returns released one-shots")
	seq.free()


func _test_timeline() -> void:
	var seq: MidiSoundDesignTimeline = MidiSoundDesignTimeline.new()
	_setup(seq)
	var before: int = _players().size()
	_note(seq, 1, true)
	_note(seq, 2, false)
	_check(_released.size() == 1 and _players().size() == before + 1, "timeline default release")
	seq.stop_on_note_off = true
	_pedal(seq, true)
	_note(seq, 3, true)
	_note(seq, 5, false)
	_check(_players().size() == before + 2 and _players().back().playing, "timeline sustains")
	_note(seq, 6, true)
	_pedal(seq, false)
	_check(_players().size() == before + 2 and _released.size() == 2, "pedal up preserves retrigger")
	_note(seq, 7, true, 0, 0)
	_check(_players().size() == before + 1 and _released.size() == 3, "velocity zero releases")
	seq.free()
	_check(_players().size() == before, "tree exit returns voices")


func _test_interruptions() -> void:
	var seq: MidiSequencer = MidiSequencer.new()
	_setup(seq)
	var before: int = _players().size()
	_note(seq, 1, true)
	seq.play()
	_check(_players().size() == before, "restart")
	var old: MidiSequence.MidiEvent = MidiSequence.MidiEvent.new()
	old.note = 60
	old.velocity = 100
	old.absolute_time = 1
	seq.sequence.tracks[0].events = [old]
	seq._process_events_up_to(1)
	seq.seek_to_tick(50)
	_check(_players().size() == before, "seek skips old attacks")
	seq.sequence.tracks[0].events.clear()
	_note(seq, 99, true)
	seq.loop = true
	seq._process(0.003)
	_check(_players().size() == before and seq._active_notes.is_empty(), "loop clears held notes")
	seq.loop = false
	_note(seq, 99, true)
	var off: MidiSequence.MidiEvent = MidiSequence.MidiEvent.new()
	off.event_type = MidiSequence.MidiEventType.NOTE_OFF
	off.note = 60
	off.absolute_time = 100
	seq.sequence.tracks[0].events = [off]
	seq._process(0.003)
	_check(_released == [[60, 0, 0, 1]] and not seq.is_playing, "final tick release")
	_check(_players().size() == before + 1 and _players().back().playing, "natural end permits sample tail")
	seq.free()


func _test_reuse() -> void:
	var seq: MidiSequencer = MidiSequencer.new()
	_setup(seq)
	var name: String = "test-note-" + str(_flat)
	var events: AudioEventSystem = _audio.get_event_system()
	events.register_event(name, _clips, 1.0, 1.0, "SFX", not _flat)
	seq.note_map.default_container = null
	seq.note_map.default_event = name
	_note(seq, 1, true)
	var player: Node = root.get_node(_players().back().player_path)
	_return(player)
	_check(events.get_event(name).current_playback_count == 0, "pool return clears event count")
	var other: Node = _audio.create_player_2d() if _flat else _audio.create_player_3d()
	other.play_random_from_container(_clips)
	_check(player == other, "test reclaimed same player")
	seq.stop()
	_check(other.playing, "stale stop cannot silence new owner")
	_return(other)
	seq.play()
	_note(seq, 2, true)
	player = root.get_node(_players().back().player_path)
	player.finished.emit()
	_check(events.get_event(name).current_playback_count == 0, "natural completion balances event")
	var before: int = _players().size()
	seq.stop()
	_check(_players().size() == before, "finished player stays returned")

	seq.play()
	events.event_triggered.connect(func(_name: String, voice: Node) -> void:
		_return(voice)
		var replacement: Node = _audio.create_player_2d() if _flat else _audio.create_player_3d()
		replacement.play_random_from_container(_clips)
	, CONNECT_ONE_SHOT)
	_note(seq, 3, true)
	_check(seq._active_notes.is_empty(), "reentrant return cancels dispatch")
	seq.stop()
	_check(_players().size() == before + 1 and _players().back().playing, "reentrant replacement survives")
	if _players().size() > before:
		_return(root.get_node(_players().back().player_path))
	seq.free()


func _return(player: Node) -> void:
	if _flat:
		_audio.return_player_2d_to_pool(player)
	else:
		_audio.return_player_to_pool(player)


func _test_callbacks() -> void:
	var seq: MidiSequencer = MidiSequencer.new()
	_setup(seq)
	var before: int = _players().size()
	var attack: MidiSequence.MidiEvent = MidiSequence.MidiEvent.new()
	attack.note = 60
	attack.velocity = 100
	attack.absolute_time = 1
	var release: MidiSequence.MidiEvent = MidiSequence.MidiEvent.new()
	release.event_type = MidiSequence.MidiEventType.NOTE_OFF
	release.note = 60
	release.absolute_time = 4
	seq.sequence.tracks[0].events = [attack, release]
	seq._process(0.01)
	_check(_released == [[60, 0, 0, 3]], "same-frame key duration uses event ticks")
	seq.play()
	seq.sequence.tracks[0].events = [attack, attack]
	seq.note_dispatched.connect(func(_n: int, _v: int, _ch: int) -> void: seq.stop(), CONNECT_ONE_SHOT)
	seq._process(0.01)
	_check(not seq.is_playing and _players().size() == before, "callback stop cancels batch")
	seq.free()
