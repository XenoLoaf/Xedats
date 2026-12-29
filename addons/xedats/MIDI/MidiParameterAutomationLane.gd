class_name MidiParameterAutomationLane
extends Node

## Processes MIDI CC events from a [MidiSequence] and applies them
## through [MidiAutomationBinding] resources to drive real-time audio mixing.
##
## Can run standalone (free-running clock) or sync to a [MidiSequencer]'s
## current position for tempo-locked automation.
##
## Usage:
## [codeblock]
## var lane: MidiParameterAutomationLane = MidiParameterAutomationLane.new()
## lane.sequence = preload("res://music/track.mid")
## lane.bindings = [create_volume_binding(), create_reverb_binding()]
## lane.sync_to_sequencer(music_sequencer)
## add_child(lane)
## lane.play()
## [/codeblock]

## The MIDI sequence containing CC automation data.
@export var sequence: MidiSequence

## Array of [MidiAutomationBinding] resources defining CC→parameter mappings.
@export var bindings: Array[MidiAutomationBinding] = []

## Free-running BPM when no sync source is set.
@export var bpm: float = 120.0

## Whether the lane is actively processing.
var is_playing: bool = false

var _current_tick: int = 0
var _fraction: float = 0.0
var _events: Array[MidiSequence.MidiEvent] = []
var _cursor: int = 0
var _revision: int = 0
var _sync_source: MidiSequencer
var _synced: bool = false
var _source_revision: int = 0
var _source_loops: int = 0
# Negative means the lane has already synchronized to this transport revision.
var _origin: float = -1.0
var _mixer: Dictionary = {}


func _ready() -> void:
	set_process(is_playing)


func play() -> void:
	if sequence == null:
		return
	_revision += 1
	_current_tick = 0
	_fraction = 0.0
	_reset_controls()
	_index_controls()
	_bind_position()
	is_playing = true
	set_process(true)


func stop() -> void:
	_revision += 1
	is_playing = false
	set_process(false)


func sync_to_sequencer(sequencer: MidiSequencer) -> void:
	_revision += 1
	_sync_source = sequencer
	_synced = is_instance_valid(sequencer)
	_bind_position()


func unsync() -> void:
	sync_to_sequencer(null)


func _bind_position() -> void:
	_origin = -1.0
	if _synced and is_instance_valid(_sync_source):
		_source_revision = _sync_source._position_revision
		_source_loops = _sync_source._loop_count
		_origin = _sync_source.current_tick + _sync_source._tick_fraction


func _process(delta: float) -> void:
	if not is_playing or sequence == null:
		return
	if _synced:
		if not is_instance_valid(_sync_source):
			stop()
			return
		_follow_source()
		return
	if bpm <= 0.0 or sequence.division <= 0:
		return

	# Keep the remainder small even after hours of playback.
	var advance: float = _fraction + delta * bpm * sequence.division / 60.0
	var whole: int = floori(advance + 0.0000001)
	_fraction = advance - whole
	_current_tick = mini(_current_tick + whole, sequence.duration_ticks)
	if _dispatch_until(_current_tick) and _current_tick >= sequence.duration_ticks:
		stop()


func _follow_source() -> void:
	var source: MidiSequence = _sync_source.sequence
	if source == null or source.division <= 0 or sequence.division <= 0:
		return
	if _source_revision != _sync_source._position_revision:
		_source_revision = _sync_source._position_revision
		_source_loops = 0
		_origin = maxf(0.0, _sync_source._seek_position)
	if _origin >= 0.0:
		var start: int = floori(_local_position(_origin, source.division))
		_origin = -1.0
		_reset_controls()
		if start > 0 and not _dispatch_until(start, true):
			return

	# Drain the old cycle before resetting. A short lane stays armed until
	# the source wraps, and a longer lane never runs past the source's end.
	var end: int = floori(_local_position(source.duration_ticks, source.division))
	while _source_loops < _sync_source._loop_count:
		if not _dispatch_until(end):
			return
		_source_loops += 1
		_reset_controls()

	var source_tick: float = _sync_source.current_tick + _sync_source._tick_fraction
	var position: float = _local_position(source_tick, source.division)
	_current_tick = floori(position)
	_fraction = position - _current_tick
	if not _dispatch_until(_current_tick):
		return
	if not _sync_source.is_playing and _sync_source.current_tick >= source.duration_ticks:
		stop()


func _local_position(source_tick: float, source_division: int) -> float:
	# Scale by quarter notes. Multiply first to keep exact integral boundaries.
	var position: float = source_tick * sequence.division / source_division
	return minf(position, sequence.duration_ticks)


func _index_controls() -> void:
	# Preserve track and in-track order at equal ticks. Only index CC events.
	_events.clear()
	var groups: Dictionary = {}
	for track: MidiSequence.MidiTrack in sequence.tracks:
		for event: MidiSequence.MidiEvent in track.events:
			if event.event_type != MidiSequence.MidiEventType.CONTROL_CHANGE:
				continue
			if not groups.has(event.absolute_time):
				groups[event.absolute_time] = []
			groups[event.absolute_time].append(event)
	var ticks: Array = groups.keys()
	ticks.sort()
	for tick: int in ticks:
		_events.append_array(groups[tick])


func _dispatch_until(tick: int, seeking: bool = false) -> bool:
	if _cursor >= _events.size() or _events[_cursor].absolute_time > tick:
		return true
	var revision: int = _revision
	var transport: int = _sync_source._transport_revision if _synced else 0
	var latest: Dictionary = {}
	if seeking:
		# Chase only the last value of each binding. Retain chronological order
		# between bindings that target the same mixer parameter.
		for index: int in range(_cursor, _events.size()):
			var event: MidiSequence.MidiEvent = _events[index]
			if event.absolute_time > tick:
				break
			for binding: MidiAutomationBinding in bindings:
				if binding != null and binding.matches(event.controller, event.channel):
					latest[binding] = index
	while _cursor < _events.size() and _events[_cursor].absolute_time <= tick:
		var index: int = _cursor
		var event: MidiSequence.MidiEvent = _events[index]
		_cursor += 1
		for binding: MidiAutomationBinding in bindings:
			if binding == null or not binding.matches(event.controller, event.channel):
				continue
			if seeking and latest.get(binding) != index:
				continue
			_apply(binding, event.value)
			# Generic signals can stop or restart either transport synchronously.
			if revision != _revision:
				return false
			if _synced and (not is_instance_valid(_sync_source) or transport != _sync_source._transport_revision):
				return false
	return true


func _apply(binding: MidiAutomationBinding, value: int) -> void:
	var name: String = binding.target_name
	var category: bool = binding.target_type == MidiAutomationBinding.TargetType.CATEGORY_VOLUME
	if name.is_empty() or (not category and binding.target_type != MidiAutomationBinding.TargetType.BUS_VOLUME):
		binding.apply(value)
		return
	var audio: XedatsSingleton = XedatsSingleton.instance() if category else null
	var index: int = AudioServer.get_bus_index(name)
	if (category and audio == null) or (not category and index < 0):
		return
	var key: String = ("category:" if category else "bus:") + name
	if not _mixer.has(key):
		var original: float = audio.get_category_volume(name) if category else AudioServer.get_bus_volume_db(index)
		_mixer[key] = {"name": name, "category": category, "original": original}
	binding.apply(value)
	_mixer[key].last = audio.get_category_volume(name) if category else AudioServer.get_bus_volume_db(index)


func _reset_controls() -> void:
	_cursor = 0
	# Restore only our own writes when winding back before the first CC.
	for state: Dictionary in _mixer.values():
		if state.category:
			var audio: XedatsSingleton = XedatsSingleton.peek_instance()
			if audio != null and is_equal_approx(audio.get_category_volume(state.name), state.last):
				audio.set_category_volume(state.name, state.original)
		else:
			var index: int = AudioServer.get_bus_index(state.name)
			if index >= 0 and is_equal_approx(AudioServer.get_bus_volume_db(index), state.last):
				AudioServer.set_bus_volume_db(index, state.original)
	_mixer.clear()
