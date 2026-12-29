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
	var audio: XedatsSingleton = XedatsSingleton.instance()
	await process_frame
	var stream: AudioStreamWAV = AudioStreamWAV.new()
	var bytes: PackedByteArray = PackedByteArray()
	bytes.resize(44100)
	stream.data = bytes
	var clips: AudioArrayContainer = AudioArrayContainer.new()
	clips.StreamContainer = [stream]
	var events: AudioEventSystem = audio.get_event_system()
	_check(events.register_event("flat", clips, 1.0, 1.0, "SFX", false) == (profile != "3d"), "2D registration")
	_check(events.register_event("space", clips) == (profile != "2d"), "3D registration")
	events.event_creation_failed.connect(func(name: String, why: String) -> void:
		_check(false, "unexpected event dispatch %s: %s" % [name, why]))
	for flat: bool in [true, false]:
		var available: bool = profile != ("3d" if flat else "2d")
		for live: bool in [true, false]:
			for mode: String in ["direct", "named", "opposite"]:
				if mode == "opposite" and profile != "full":
					continue
				var mapping: MidiNoteMap = MidiNoteMap.new()
				if mode == "direct":
					mapping.default_container = clips
				else:
					mapping.default_event = "flat" if flat == (mode == "named") else "space"
				_probe(audio, mapping, flat, live, available and mode != "opposite", mode)
	print("MIDI routes %s: %d checks, %d failures" % [profile, _checks, _failed])
	quit(int(_failed != 0))


const XY := Vector2(11, 23)
const XYZ := Vector3(17, 19, 29)
var _signals: int = 0


func _probe(audio: XedatsSingleton, mapping: MidiNoteMap, flat: bool, live: bool, plays: bool, mode: String) -> void:
	var label: String = "%s %s %s" % ["live" if live else "seq", "2d" if flat else "3d", mode]
	var before_2d: int = audio.get_active_player_bus_routes_2d().size()
	var before_3d: int = audio.get_active_player_bus_routes().size()
	_signals = 0
	if live:
		var input: XedatsMIDIInput = XedatsMIDIInput.new()
		input.auto_open = false
		input.note_map = mapping
		input.is_2d = flat
		input.spatial_position_2d = XY
		input.spatial_position = XYZ
		input.note_triggered.connect(func(_n, _v, _c, _e): _signals += 1)
		root.add_child(input)
		var midi: InputEventMIDI = InputEventMIDI.new()
		midi.message = MIDI_MESSAGE_NOTE_ON
		midi.pitch = 60
		midi.velocity = 96
		input._input(midi)
		_check(_signals == 1, label + " input signal")
	else:
		var seq: MidiSequencer = MidiSequencer.new()
		seq.note_map = mapping
		seq.is_2d = flat
		seq.spatial_position_2d = XY
		seq.spatial_position = XYZ
		seq.note_dispatched.connect(func(_n, _v, _c): _signals += 1)
		root.add_child(seq)
		var note: MidiSequence.MidiEvent = MidiSequence.MidiEvent.new()
		note.note = 60
		note.velocity = 96
		seq._dispatch_event(note, 0)
		_check(_signals == int(plays) and seq._active_notes.size() == int(plays), label + " sequencer state")

	var two: Array[Dictionary] = audio.get_active_player_bus_routes_2d()
	var three: Array[Dictionary] = audio.get_active_player_bus_routes()
	_check(two.size() == before_2d + int(plays and flat), label + " 2D count")
	_check(three.size() == before_3d + int(plays and not flat), label + " 3D count")
	if plays:
		var routes: Array[Dictionary] = two if flat else three
		var player: Node = root.get_node(routes.back().player_path)
		_check(player.playing and (player.position == XY if flat else player.position == XYZ), label + " playback")
