class_name MidiSequencer
extends Node

## Consumes a [MidiSequence] and dispatches note events through [AudioEventSystem].
##
## Manages real-time playback with tempo control, looping, and per-note
## event resolution via [MidiNoteMap]. Supports pitch shifting and
## velocity-to-volume conversion.
##
## Usage:
## [codeblock]
## var seq: MidiSequencer = MidiSequencer.new()
## seq.sequence = preload("res://music/theme.mid")
## seq.note_map = preload("res://music/theme_map.tres")
## add_child(seq)
## seq.play()
## [/codeblock]

## The parsed MIDI sequence to play.
@export var sequence: MidiSequence:
	set(value):
		sequence = value
		_tempo_map = null

## Maps MIDI notes/programs to Xedats audio events.
@export var note_map: MidiNoteMap

## Playback tempo override in BPM. Set to 0 to use the sequence's embedded tempo.
@export var tempo_override: float = 0.0

## Whether playback loops after reaching the end.
@export var loop: bool = false

## Linear gain for new notes and voices still owned by this sequencer.
@export var volume_scale: float = 1.0:
	set(value):
		if volume_scale == value:
			return
		volume_scale = value
		for info: Dictionary in _voices.values():
			if is_instance_valid(info.player):
				info.player.set_volume_linear_normalized(info.base_volume * volume_scale)

## Global pitch shift in semitones added to per-note pitch offsets.
@export var pitch_shift: int = 0

## Spatial position for dispatched 3D audio events.
@export var spatial_position: Vector3 = Vector3.ZERO

## Whether to dispatch through 2D players instead of 3D.
@export var is_2d: bool = false

## Spatial position for dispatched 2D audio events (used when [member is_2d] is true).
@export var spatial_position_2d: Vector2 = Vector2.ZERO

## Audio category for dispatched events.
@export var audio_category: String = "Music"

## Per-channel instrument resource overrides.
## Key = MIDI channel (int 0-15), Value = [MidiInstrumentResource].
## When set, notes on that channel resolve through the instrument resource
## instead of the flat [member note_map].
@export var channel_instruments: Dictionary = {}

## Whether the sequencer is currently playing.
var is_playing: bool = false

## Whether playback is paused.
var is_paused: bool = false

## Current playback position in ticks.
var current_tick: int = 0

# Limit catch-up work after a long stall or an extremely short loop.
const MAX_LOOP_WRAPS_PER_FRAME: int = 64

# Followers must distinguish seeks and restarts from complete loops that
# land on the same tick. Count only wraps actually dispatched by this clock.
var _position_revision: int = 0
var _seek_position: float = -1.0
var _loop_count: int = 0
var _tick_fraction: float = 0.0
var _tempo_map: MidiSequence.TempoMap
var _next_beat: int = 0
var _next_beat_tick: float = 0.0

## Track-specific event indices. Key = track index, Value = current event index.
var _track_event_indices: Dictionary = {}

## Per-channel current program number.
var _channel_programs: Dictionary = {}

# Each key owns a FIFO of presses. Key lifetime and pooled playback lifetime
# differ because a one-shot can outlast its key or be stolen before key-off.
var _active_notes: Dictionary = {}
# A signal handler can stop, restart or seek during a batch of events.
var _transport_revision: int = 0
var _voices: Dictionary = {} # Player instance ID -> note info
var _sustained_notes: Dictionary = {} # Channel -> released presses awaiting pedal-up

## One-based beat number across the sequence. Restarts on loop wrap.
signal beat(beat_number: int)

## One-based bar number, emitted after the beat on each downbeat.
signal bar(bar_number: int)

## Signal emitted when playback reaches the end of the sequence.
signal playback_finished()

## Signal emitted when a note event is dispatched.
signal note_dispatched(note: int, velocity: int, channel: int)

## Signal emitted when a held note is released (NOTE_OFF or sustain release).
## Provides note, key-off velocity, channel, duration in ticks, and duration in seconds.
signal note_released(note: int, velocity: int, channel: int, duration_ticks: int, duration_seconds: float)


func _ready() -> void:
	set_process(false)


func _exit_tree() -> void:
	stop()


func _process(delta: float) -> void:
	if not is_playing or is_paused:
		return
	if sequence == null or sequence.tracks.is_empty() or sequence.duration_ticks <= 0:
		stop()
		return

	if sequence.division <= 0:
		stop()
		return

	var elapsed: float = get_current_time_seconds() + delta
	var duration: float = get_duration_seconds()
	if not is_finite(elapsed) or not is_finite(duration) or duration <= 0.0:
		stop()
		return
	var wraps: int = 0
	while true:
		var position: float = _clock().tick_at(elapsed, tempo_override)
		var target: int = mini(floori(position), sequence.duration_ticks)
		var revision: int = _transport_revision
		_tick_fraction = 0.0
		_process_events_up_to(target, false, position - target)
		if revision != _transport_revision or is_paused:
			return
		current_tick = target
		if target < sequence.duration_ticks:
			_tick_fraction = position - target
			return
		if not loop:
			# Allow released samples to finish at the natural end of a track.
			is_playing = false
			set_process(false)
			_release_active_notes(true)
			playback_finished.emit()
			return
		# Carry remaining wall time, since the starting tempo may be different.
		elapsed = maxf(0.0, elapsed - duration)
		wraps += 1
		_loop_count += 1
		if wraps >= MAX_LOOP_WRAPS_PER_FRAME:
			# Skip excess whole cycles but keep the correct phase in the final one.
			elapsed = fmod(elapsed, duration)
			if _clock().tick_at(elapsed, tempo_override) >= sequence.duration_ticks:
				elapsed = 0.0
		_release_active_notes()
		_channel_programs.clear()
		current_tick = 0
		_reset_track_positions()


func play() -> void:
	if sequence == null:
		push_warning("MidiSequencer: No sequence assigned.")
		return

	_release_active_notes()
	_position_revision += 1
	_seek_position = -1.0
	_loop_count = 0
	current_tick = 0
	_tick_fraction = 0.0
	_tempo_map = MidiSequence.TempoMap.new(sequence)
	_channel_programs.clear()
	_reset_track_positions()

	is_playing = true
	is_paused = false
	set_process(true)


func stop() -> void:
	is_playing = false
	is_paused = false
	set_process(false)
	_release_active_notes()


func pause() -> void:
	if not is_playing:
		return
	is_paused = true


func resume() -> void:
	if not is_playing:
		return
	is_paused = false


func seek_to_tick(tick: int) -> void:
	if sequence != null:
		_tempo_map = MidiSequence.TempoMap.new(sequence)
		_seek(tick)


func seek_to_seconds(seconds: float) -> void:
	if sequence != null:
		_tempo_map = MidiSequence.TempoMap.new(sequence)
		_seek(_tempo_map.tick_at(seconds, tempo_override))


func _seek(position: float) -> void:
	_release_active_notes()
	position = clampf(position, 0.0, sequence.duration_ticks)
	_position_revision += 1
	_seek_position = position
	_loop_count = 0
	current_tick = floori(position)
	_tick_fraction = 0.0
	_reset_track_positions()
	_channel_programs.clear()
	var revision: int = _transport_revision
	# A seek moves the cursor silently, even if it lands on a downbeat.
	_set_next_beat(floori(_clock().meter_at_tick(current_tick).beat_at(position)) + 1)
	_process_events_up_to(current_tick, true)
	if revision == _transport_revision:
		_tick_fraction = position - current_tick


func _clock() -> MidiSequence.TempoMap:
	if _tempo_map == null:
		_tempo_map = MidiSequence.TempoMap.new(sequence)
	return _tempo_map


func get_current_time_seconds() -> float:
	return _clock().seconds_at(current_tick + _tick_fraction, tempo_override)


func get_duration_seconds() -> float:
	return _clock().seconds_at(sequence.duration_ticks, tempo_override)


## Continuous, zero-based position in the current meter's beat units.
func get_beat_position() -> float:
	return _clock().meter_at_tick(current_tick).beat_at(current_tick + _tick_fraction)


func _set_next_beat(index: int) -> void:
	_next_beat = index
	_next_beat_tick = _clock().meter_at_beat(index).tick_at(index)


func _emit_boundary() -> void:
	var revision: int = _transport_revision
	var index: int = _next_beat
	var meter: MidiSequence.Meter = _clock().meter_at_beat(index)
	current_tick = floori(_next_beat_tick)
	_tick_fraction = _next_beat_tick - current_tick
	# Advance before calling listeners. A stinger may pause us here.
	_set_next_beat(index + 1)
	beat.emit(index + 1)
	var offset: int = index - meter.beat
	if revision == _transport_revision and offset % meter.beats_per_bar == 0:
		bar.emit(meter.bar + floori(float(offset) / meter.beats_per_bar) + 1)


func _process_events_up_to(target_tick: int, seeking: bool = false, fraction: float = 0.0) -> void:
	var revision: int = _transport_revision
	# Merge sorted track heads. Strict comparison leaves ties in file order.
	while true:
		var next: MidiSequence.MidiEvent = null
		var selected: int = -1
		for index: int in range(sequence.tracks.size()):
			var track: MidiSequence.MidiTrack = sequence.tracks[index]
			var cursor: int = _track_event_indices[index]
			if cursor >= track.events.size():
				continue
			var candidate: MidiSequence.MidiEvent = track.events[cursor]
			if candidate.absolute_time <= target_tick and (next == null or candidate.absolute_time < next.absolute_time):
				next = candidate
				selected = index
		# Downbeats precede notes at the same tick. Never start a new bar at EOF.
		if not seeking and _next_beat_tick < sequence.duration_ticks and _next_beat_tick <= target_tick + fraction:
			if next == null or _next_beat_tick <= next.absolute_time:
				_emit_boundary()
				if revision != _transport_revision or is_paused:
					return
				_tick_fraction = 0.0
				current_tick = target_tick
				continue
		if next == null:
			return
		_track_event_indices[selected] += 1
		if seeking and next.absolute_time < target_tick and next.event_type in [
			MidiSequence.MidiEventType.NOTE_ON, MidiSequence.MidiEventType.NOTE_OFF]:
			continue
		current_tick = next.absolute_time
		_dispatch_event(next, selected)
		if revision != _transport_revision or (is_paused and not seeking):
			return
		current_tick = target_tick


func _dispatch_event(event: MidiSequence.MidiEvent, _track_idx: int) -> void:
	match event.event_type:
		MidiSequence.MidiEventType.NOTE_ON:
			_dispatch_note(event, event.velocity > 0)
		MidiSequence.MidiEventType.NOTE_OFF:
			_dispatch_note(event, false)
		MidiSequence.MidiEventType.PROGRAM_CHANGE:
			_channel_programs[event.channel] = event.program
		MidiSequence.MidiEventType.CONTROL_CHANGE:
			_handle_control_change(event)


func _dispatch_note(event: MidiSequence.MidiEvent, is_on: bool) -> void:
	var note_key: int = (event.channel << 8) | event.note

	if is_on:
		_dispatch_note_on(event, note_key)
	else:
		_dispatch_note_off(event, note_key)


func _dispatch_note_on(event: MidiSequence.MidiEvent, note_key: int) -> void:
	var instrument: MidiInstrumentResource = channel_instruments.get(event.channel) as MidiInstrumentResource
	var event_name: String = ""
	var container: AudioArrayContainer = null
	var pitch_offset: float = 0.0
	var note_volume_scale: float = 1.0

	if instrument != null:
		var resolved: Dictionary = instrument.resolve(event.note, event.velocity)
		container = resolved.get("container") as AudioArrayContainer
		pitch_offset = float(resolved.get("pitch_offset", 0.0))
		note_volume_scale = float(resolved.get("volume_scale", 1.0))

		if container == null:
			return
	else:
		if note_map == null:
			return
		var program: int = _channel_programs.get(event.channel, 0)
		var resolved: Dictionary = note_map.resolve(event.note, event.channel, program)
		event_name = String(resolved.get("event", ""))
		container = resolved.get("container") as AudioArrayContainer
		pitch_offset = float(resolved.get("pitch_offset", 0.0))
		note_volume_scale = float(resolved.get("volume_scale", 1.0))

		if event_name.is_empty() and container == null:
			return

	var base_volume: float = float(event.velocity) / 127.0 * note_volume_scale
	var pitch: float = _note_to_frequency(event.note) * pow(2.0, (pitch_offset + float(pitch_shift)) / 12.0)

	var revision: int = _transport_revision
	var player: Node = MidiNoteMap.play_resolved(container, event_name, is_2d, spatial_position_2d, spatial_position)

	if player != null:
		if revision != _transport_revision:
			_return_voice({"player": player})
			return
		player.pitch_scale = pitch / _note_to_frequency(event.note)
		player.set_volume_linear_normalized(base_volume * volume_scale)
		if not audio_category.is_empty():
			player.route_to_audio_category(audio_category)

		var info: Dictionary = {
			"player": player,
			"base_volume": base_volume,
			"start_tick": current_tick,
			"note": event.note,
			"channel": event.channel,
		}
		if not _active_notes.has(note_key):
			_active_notes[note_key] = []
		_active_notes[note_key].append(info)
		var id: int = player.get_instance_id()
		_voices[id] = info
		player._voice_ended.connect(_on_voice_ended.bind(id), CONNECT_ONE_SHOT)
		_configure_note_player(player, event.channel)
		note_dispatched.emit(event.note, event.velocity, event.channel)


func _configure_note_player(_player: Node, _channel: int) -> void:
	pass


func _on_voice_ended(id: int) -> void:
	# The same node may be checked out for another sound immediately.
	if _voices.has(id):
		_voices[id].player = null
		_voices.erase(id)


func _dispatch_note_off(event: MidiSequence.MidiEvent, note_key: int) -> void:
	if not _active_notes.has(note_key):
		return
	var presses: Array = _active_notes[note_key]
	var info: Dictionary = presses.pop_front()
	if presses.is_empty():
		_active_notes.erase(note_key)
	info.off_tick = current_tick
	info.off_velocity = event.velocity
	if _sustained_notes.has(event.channel):
		_sustained_notes[event.channel].append(info)
	else:
		_release_note(info)


func _release_note(info: Dictionary) -> void:
	var ticks: int = maxi(0, info.off_tick - info.start_tick)
	var seconds: float = _interval_seconds(info.start_tick, info.off_tick) if sequence != null else 0.0
	if _stop_on_release():
		_return_voice(info)
	else:
		info.released = true
	note_released.emit(info.note, info.off_velocity, info.channel, ticks, seconds)


func _stop_on_release() -> bool:
	return false


func _handle_control_change(event: MidiSequence.MidiEvent) -> void:
	if event.controller != 64:
		return
	if event.value >= 64:
		if not _sustained_notes.has(event.channel):
			_sustained_notes[event.channel] = []
	elif _sustained_notes.has(event.channel):
		var pending: Array = _sustained_notes[event.channel]
		_sustained_notes.erase(event.channel)
		var revision: int = _transport_revision
		for info: Dictionary in pending:
			_release_note(info)
			if revision != _transport_revision:
				break


func get_note_duration(note: int, channel: int) -> float:
	var key: int = (channel << 8) | note
	if sequence == null or not _active_notes.has(key):
		return 0.0
	var latest: Dictionary = _active_notes[key].back()
	return _interval_seconds(latest.start_tick, current_tick)


func _interval_seconds(start: int, end: int) -> float:
	var map: MidiSequence.TempoMap = _clock()
	return maxf(0.0, map.seconds_at(end, tempo_override) - map.seconds_at(start, tempo_override))


func _note_to_frequency(note: int) -> float:
	return 440.0 * pow(2.0, float(note - 69) / 12.0)


func _reset_track_positions() -> void:
	_set_next_beat(0)
	for i: int in range(sequence.tracks.size()):
		_track_event_indices[i] = 0


func _return_voice(info: Dictionary) -> void:
	if not is_instance_valid(info.player):
		return
	var audio: XedatsSingleton = XedatsSingleton.peek_instance()
	if audio == null:
		return
	if info.player is AudioStreamPlayer2D:
		audio.return_player_2d_to_pool(info.player)
	else:
		audio.return_player_to_pool(info.player)


func _release_active_notes(allow_tails: bool = false) -> void:
	_transport_revision += 1
	for info: Dictionary in _voices.values():
		if allow_tails and info.get("released", false) and is_instance_valid(info.player):
			var audio: XedatsSingleton = XedatsSingleton.peek_instance()
			if audio != null and not audio._is_stream_looping(info.player.stream):
				continue
		_return_voice(info)
	if not allow_tails:
		_voices.clear()
	_active_notes.clear()
	_sustained_notes.clear()
