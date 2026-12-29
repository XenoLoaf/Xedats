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
	_test_mapping()
	_test_playback()
	_test_reentry()
	_test_gain()
	_test_reuse()
	print("Layering routes %s: %d checks, %d failures" % [profile, _checks, _failed])
	quit(int(_failed != 0))


var _audio: XedatsSingleton
var _flat: bool
var _clips: AudioArrayContainer = AudioArrayContainer.new()


func _layer(threshold: float, scale: float, fade: float) -> MidiLayerDefinition:
	var layer: MidiLayerDefinition = MidiLayerDefinition.new()
	layer.threshold = threshold
	layer.volume_scale = scale
	layer.fade_duration = fade
	layer.sequence = MidiSequence.new()
	layer.sequence.duration_ticks = 9600
	var track: MidiSequence.MidiTrack = MidiSequence.MidiTrack.new()
	var on: MidiSequence.MidiEvent = MidiSequence.MidiEvent.new()
	on.note = 60
	on.velocity = 100
	var off: MidiSequence.MidiEvent = MidiSequence.MidiEvent.new()
	off.event_type = MidiSequence.MidiEventType.NOTE_OFF
	off.note = 60
	off.absolute_time = 480
	track.events = [on, off]
	layer.sequence.tracks = [track]
	layer.note_map = MidiNoteMap.new()
	layer.note_map.default_container = _clips
	layer.note_map.note_volume_scales[60] = 0.8
	return layer


func _test_mapping() -> void:
	var mix: MidiProgressiveLayering = MidiProgressiveLayering.new()
	var bass: MidiLayerDefinition = _layer(0.0, 0.5, 0.0)
	var drums: MidiLayerDefinition = _layer(0.75, 0.8, 0.0)
	drums.bus_override = "SFX"
	mix.layers = [MidiLayerDefinition.new(), bass, drums, null]
	mix.bpm = 90
	root.add_child(mix)
	_check(mix.get_child_count() == 2, "skip incomplete entries")
	var a: MidiSequencer = mix.get_child(0) as MidiSequencer
	var b: MidiSequencer = mix.get_child(1) as MidiSequencer
	_check(a.is_node_ready() and b.is_node_ready(), "children ready after insertion")
	_check(a.sequence == bass.sequence and b.sequence == drums.sequence, "source alignment")
	_check(a.audio_category == "Music" and b.audio_category == "SFX", "routing overrides")
	mix.play()
	mix._process(1.0)
	_check(is_equal_approx(a.volume_scale, 0.5) and is_zero_approx(b.volume_scale), "thresholds follow valid layers")
	mix.set_intensity(0.75)
	mix._process(0.0)
	_check(is_equal_approx(b.volume_scale, 0.8), "threshold inclusive and zero fade immediate")
	a._process(0.5)
	b._process(0.5)
	_check(a.current_tick == 360 and b.current_tick == 360, "shared BPM")
	mix.set_intensity(0.0)
	mix._process(0.1)
	a._process(0.5)
	b._process(0.5)
	_check(a.current_tick == 720 and b.current_tick == 720, "muted layers keep time")
	mix.bpm = 60.0
	mix._process(0.5)
	a._process(0.5)
	b._process(0.5)
	_check(a.current_tick == 960 and b.current_tick == 960, "live tempo change reaches all layers")
	mix.stop()
	_check(not mix.is_playing and not a.is_playing and not b.is_playing, "stop all")
	mix.free()


func _test_playback() -> void:
	var mix: MidiProgressiveLayering = MidiProgressiveLayering.new()
	mix.layers = [null, MidiLayerDefinition.new()]
	root.add_child(mix)
	mix.play()
	_check(not mix.is_playing, "empty controller remains idle")
	mix.free()
	mix = MidiProgressiveLayering.new()
	mix.layers = [_layer(0.0, 1.0, 1.0)]
	mix.play()
	root.add_child(mix)
	var seq: MidiSequencer = mix.get_child(0) as MidiSequencer
	_check(mix.is_playing and seq.is_playing and seq.is_processing(), "play requested before tree entry")
	mix.stop()
	mix.play()
	mix._process(0.6)
	mix.stop()
	mix.play()
	_check(is_zero_approx(seq.volume_scale), "replay starts fade from zero")
	mix._process(0.25)
	_check(is_equal_approx(seq.volume_scale, 0.25), "replay fade duration")
	mix.layers = [_layer(0.0, 0.7, 0.0)]
	mix.play()
	_check(mix.get_child_count() == 1 and seq.sequence == mix.layers[0].sequence, "replay binds changed definitions once")
	mix.free()


func _test_gain() -> void:
	var mix: MidiProgressiveLayering = MidiProgressiveLayering.new()
	mix.layers = [_layer(0.5, 0.5, 1.0)]
	root.add_child(mix)
	mix.play()
	var seq: MidiSequencer = mix.get_child(0) as MidiSequencer
	_check(seq.is_2d == _flat, "available audio dimension")
	seq._process(0.1)
	_check(seq._voices.size() == 1, "attack while muted")
	if seq._voices.is_empty():
		mix.free()
		return
	var voice: Node = seq._voices.values()[0].player
	var base: float = 100.0 / 127.0 * 0.8
	_check(is_zero_approx(voice.get_volume_linear_normalized()), "starts silent")
	mix.set_intensity(1.0)
	mix._process(0.25)
	_check(is_equal_approx(seq.volume_scale, 0.125), "quarter fade below unity")
	_check(is_equal_approx(voice.get_volume_linear_normalized(), base * 0.125), "held voice keeps note gain")
	mix._process(0.75)
	_check(is_equal_approx(seq.volume_scale, 0.5), "scale applied once")
	_check(is_equal_approx(voice.get_volume_linear_normalized(), base * 0.5), "full held gain")
	seq._process(0.5)
	_check(seq._active_notes.is_empty() and voice.playing, "one-shot tail still playing")
	mix.set_intensity(0.0)
	mix._process(0.5)
	_check(is_equal_approx(voice.get_volume_linear_normalized(), base * 0.25), "tail fades continuously")
	mix.set_intensity(1.0)
	mix._process(0.25)
	_check(is_equal_approx(voice.get_volume_linear_normalized(), base * 0.375), "reversal preserves progress")
	mix.stop()
	_check(seq._voices.is_empty() and not voice.playing, "stop releases tails")
	mix.free()


func _test_reuse() -> void:
	var mix: MidiProgressiveLayering = MidiProgressiveLayering.new()
	mix.layers = [_layer(0.0, 1.0, 1.0)]
	root.add_child(mix)
	mix.play()
	var seq: MidiSequencer = mix.get_child(0) as MidiSequencer
	seq._process(0.1)
	if seq._voices.is_empty():
		_check(false, "reuse setup")
		mix.free()
		return
	var voice: Node = seq._voices.values()[0].player
	if _flat:
		_audio.return_player_2d_to_pool(voice)
	else:
		_audio.return_player_to_pool(voice)
	var other: Node = _audio.create_player_2d() if _flat else _audio.create_player_3d()
	other.play_random_from_container(_clips)
	other.set_volume_linear_normalized(0.42)
	mix._process(0.7)
	mix.free()
	_check(other == voice and other.playing, "reassigned player survives teardown")
	_check(is_equal_approx(other.get_volume_linear_normalized(), 0.42), "reassigned gain preserved")
	if _flat:
		_audio.return_player_2d_to_pool(other)
	else:
		_audio.return_player_to_pool(other)


func _test_reentry() -> void:
	var mix: MidiProgressiveLayering = MidiProgressiveLayering.new()
	var bass: MidiLayerDefinition = _layer(0.0, 0.7, 0.0)
	var pad: MidiLayerDefinition = _layer(0.3, 0.3, 0.4)
	mix.layers = [bass, null, pad]
	root.add_child(mix)
	mix.play()
	var seq: MidiSequencer = mix.get_child(0) as MidiSequencer
	seq._process(0.1)
	root.remove_child(mix)
	_check(not mix.is_playing and not seq.is_playing and seq._voices.is_empty(), "tree exit stops and releases")
	mix.layers = [null, pad]
	mix.play()
	root.add_child(mix)
	_check(mix.is_playing and mix.get_child_count() == 1, "re-entry drops obsolete child")
	_check(seq.sequence == pad.sequence and seq.is_processing(), "re-entry starts replacement")
	mix.layers = [bass, pad]
	mix.play()
	_check(mix.get_child_count() == 2 and mix.get_child(1).is_processing(), "replay adds a new layer")
	mix.layers.clear()
	mix.play()
	_check(not mix.is_playing and mix.get_child_count() == 0, "clearing layers releases all children")
	mix.free()
