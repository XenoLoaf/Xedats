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
	_flat = profile == "2d"
	_test_reversal()
	_test_three_way()
	_test_stop()
	_test_removal()
	_test_callbacks()
	_test_replacement()
	_test_external()
	_test_completion()
	_test_invalid()
	_check(_audio.get_active_player_bus_routes().is_empty() and _audio.get_active_player_bus_routes_2d().is_empty(), "no leaked voices")
	print("Director routes %s: %d checks, %d failures" % [profile, _checks, _failed])
	quit(int(_failed != 0))


var _audio: XedatsSingleton
var _flat: bool
var _clips: AudioArrayContainer = AudioArrayContainer.new()
var _completed: Array[String] = []
var _changed: Array[String] = []


func _phase() -> MidiSequencer:
	var seq: MidiSequencer = MidiSequencer.new()
	seq.is_2d = _flat
	seq.sequence = MidiSequence.new()
	seq.sequence.duration_ticks = 9600
	var note: MidiSequence.MidiEvent = MidiSequence.MidiEvent.new()
	note.note = 60
	note.velocity = 127
	var track: MidiSequence.MidiTrack = MidiSequence.MidiTrack.new()
	track.events = [note]
	seq.sequence.tracks = [track]
	seq.note_map = MidiNoteMap.new()
	seq.note_map.default_container = _clips
	return seq


# Advance Godot's actual tweens without relying on wall time or frame rate.
func _advance(seconds: float) -> void:
	for tween: Tween in get_processed_tweens():
		if tween.is_valid() and tween.is_running():
			tween.custom_step(seconds)


func _start() -> MidiDirector:
	var director: MidiDirector = MidiDirector.new()
	root.add_child(director)
	for name: String in ["A", "B", "C"]:
		director.add_phase(name, _phase())
	director.transition_completed.connect(func(name: String) -> void: _completed.append(name))
	director.phase_changed.connect(func(_from: String, to: String) -> void: _changed.append(to))
	director.set_phase("A", 0.0)
	_advance(0.01)
	director.get_sequencer("A")._process(0.125)
	_completed.clear()
	_changed.clear()
	return director


func _test_reversal() -> void:
	var director: MidiDirector = _start()
	var a: MidiSequencer = director.get_sequencer("A")
	var b: MidiSequencer = director.get_sequencer("B")
	var voice: Node = a._voices.values()[0].player
	director.set_phase("B", 1.0)
	b._process(0.1)
	_advance(0.5)
	_check(is_equal_approx(a.volume_scale, 0.5) and is_equal_approx(b.volume_scale, 0.5), "halfway gains")
	director.set_phase("A", 1.0)
	_check(a.current_tick == 120 and a._voices.size() == 1, "reversal preserves playback position")
	_check(is_equal_approx(a.volume_scale, 0.5), "no gain jump on reversal")
	_advance(0.5)
	_check(a.is_playing and director.is_transitioning, "old completion cannot stop reactivated phase")
	_check(_completed.is_empty(), "no stale completion")
	_check(is_equal_approx(voice.get_volume_linear_normalized(), 0.75), "held voice follows reversal")
	_advance(0.6)
	_check(a.is_playing and not b.is_playing and not director.is_transitioning, "reversal completes")
	_check(_completed == ["A"] and _changed == ["B", "A"], "only winner completes")
	director.free()


func _test_three_way() -> void:
	var director: MidiDirector = _start()
	var a: MidiSequencer = director.get_sequencer("A")
	var b: MidiSequencer = director.get_sequencer("B")
	var c: MidiSequencer = director.get_sequencer("C")
	director.set_phase("B", 4.0)
	_advance(1.0)
	director.set_phase("C", 1.0)
	_advance(0.5)
	_check(is_equal_approx(a.volume_scale, 0.375) and is_equal_approx(b.volume_scale, 0.125), "all old layers fade from current levels")
	_check(is_equal_approx(c.volume_scale, 0.5), "third phase fades in")
	_advance(0.6)
	_check(not a.is_playing and not b.is_playing and c.is_playing, "both previous phases stopped")
	_advance(4.0)
	_check(_completed == ["C"] and is_zero_approx(b.volume_scale), "no delayed gain or signal writes")
	director.free()


func _test_stop() -> void:
	var director: MidiDirector = _start()
	var a: MidiSequencer = director.get_sequencer("A")
	var b: MidiSequencer = director.get_sequencer("B")
	director.set_phase("B", 2.0)
	_advance(0.5)
	director.stop_all()
	_advance(3.0)
	_check(_completed.is_empty(), "stop_all cancels completion")
	_check(not a.is_playing and not b.is_playing and director.current_phase.is_empty(), "stop_all clears playback")
	_check(not director.is_transitioning and is_zero_approx(b.volume_scale), "stop_all cancels gain writes")
	director.set_phase("C", 1.0)
	root.remove_child(director)
	root.add_child(director)
	_advance(2.0)
	_check(_completed.is_empty() and director.current_phase.is_empty(), "tree exit cancels pending transition")
	director.free()


func _test_removal() -> void:
	var director: MidiDirector = _start()
	var a: MidiSequencer = director.get_sequencer("A")
	director.set_phase("B", 1.0)
	_advance(0.2)
	director.remove_phase("B")
	_check(not director.is_transitioning and director.current_phase.is_empty(), "removing destination ends mix")
	_advance(1.0)
	_check(_completed.is_empty() and not a.is_playing, "removed destination never completes")
	director.free()
	director = _start()
	director.set_phase("B", 1.0)
	director.remove_phase("A")
	_advance(1.1)
	_check(_completed == ["B"] and director.get_sequencer("B").is_playing, "removing outgoing phase keeps target")
	director.free()


func _test_callbacks() -> void:
	var director: MidiDirector = _start()
	director.transition_started.connect(func(_from: String, _to: String, _duration: float) -> void:
		director.set_phase("C", 0.25), CONNECT_ONE_SHOT)
	director.set_phase("B", 1.0)
	_advance(2.0)
	_check(_changed == ["C"] and _completed == ["C"], "transition_started redirect supersedes old request")
	_check(not director.get_sequencer("A").is_playing and not director.get_sequencer("B").is_playing, "redirect leaves one player")
	director.free()
	director = _start()
	director.phase_changed.connect(func(_from: String, _to: String) -> void: director.stop_all(), CONNECT_ONE_SHOT)
	director.set_phase("B", 1.0)
	_advance(2.0)
	_check(_completed.is_empty() and not director.get_sequencer("B").is_playing, "phase_changed stop prevents start")
	director.free()


func _test_replacement() -> void:
	var director: MidiDirector = _start()
	director.set_phase("B", 1.0)
	_advance(0.3)
	var old: MidiSequencer = director.get_sequencer("B")
	var replacement: MidiSequencer = _phase()
	director.add_phase("B", replacement)
	_check(old.is_queued_for_deletion() and not old.is_playing, "old child released on replacement")
	_advance(1.0)
	_check(_completed.is_empty() and not replacement.is_playing, "replacement cannot inherit stale completion")
	director.set_phase("B", 0.0)
	_check(_completed == ["B"] and replacement.is_playing and not director.is_transitioning, "zero duration commits immediately")
	director.add_phase("B", replacement)
	director.set_phase("B", 1.0)
	_check(is_equal_approx(replacement.volume_scale, 1.0) and _completed.size() == 1, "duplicate registration and selection are harmless")
	director.add_phase("alias", replacement)
	director.remove_phase("alias")
	_check(replacement.is_playing and not replacement.is_queued_for_deletion(), "removing an alias preserves active owner")
	director.free()


func _test_external() -> void:
	var director: MidiDirector = _start()
	var external: MidiSequencer = _phase()
	root.add_child(external)
	director.add_phase("external", external)
	director.set_phase("external", 1.0)
	_advance(0.1)
	director.remove_phase("external")
	_check(not external.is_playing and external.get_parent() == root and not external.is_queued_for_deletion(), "external phase stopped but retained")
	director.add_phase("external", external)
	director.set_phase("external", 1.0)
	_advance(0.1)
	external.free()
	_advance(1.1)
	_check(_completed.is_empty() and not director.is_transitioning and director.current_phase.is_empty(), "freed target cancels fade")
	director.free()


func _test_completion() -> void:
	var director: MidiDirector = _start()
	director.default_transition_duration = 0.5
	director.transition_completed.connect(func(_name: String) -> void: director.set_phase("C", 0.25), CONNECT_ONE_SHOT)
	director.set_phase("B")
	_advance(0.51)
	_check(_completed == ["B"] and director.is_transitioning and director.current_phase == "C", "completion can start another fade")
	_advance(0.26)
	_check(_completed == ["B", "C"] and not director.is_transitioning, "chained completion is unique")
	_check(not director.get_sequencer("B").is_playing and director.get_sequencer("C").is_playing, "chained completion leaves correct player")
	director.free()


func _test_invalid() -> void:
	var director: MidiDirector = _start()
	director.add_phase("empty", MidiSequencer.new())
	director.set_phase("B", 1.0)
	_advance(0.25)
	director.set_phase("empty", 0.1)
	_check(director.current_phase == "B" and director.is_transitioning, "invalid destination preserves valid fade")
	_advance(0.76)
	_check(_completed == ["B"] and _changed == ["B"], "invalid phase emits no transition events")
	director.free()
