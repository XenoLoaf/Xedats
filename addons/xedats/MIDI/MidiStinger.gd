class_name MidiStinger
extends Node

## Queues and plays short musical phrases at bar boundaries with
## background music ducking via [AudioCrossfade]-style volume transitions.
##
## Attach to a scene alongside a main [MidiSequencer]. Call [method queue_stinger]
## to schedule a stinger at the next bar boundary.
##
## Usage:
## [codeblock]
## var stinger_sys: MidiStinger = MidiStinger.new()
## stinger_sys.main_sequencer = background_music_sequencer
## stinger_sys.note_map = preload("res://music/stinger_map.tres")
## add_child(stinger_sys)
## stinger_sys.queue_stinger(victory_stinger_def)
## [/codeblock]

## The main background music sequencer whose beats/bars trigger stinger timing.
var main_sequencer: MidiSequencer = null:
	set(value):
		if main_sequencer == value:
			return
		if is_inside_tree():
			_disconnect_main()
			_cancel_active_stinger()
		main_sequencer = value
		if is_inside_tree():
			_connect_main()

## [MidiNoteMap] used by the stinger's internal sequencer.
@export var note_map: MidiNoteMap

## Audio category for stinger playback (also ducked during stinger).
@export var stinger_category: String = "Music"

var _stinger_queue: Array = []  # Array[MidiStingerDefinition]
var _active_stinger: MidiSequencer = null
var _active_definition: MidiStingerDefinition = null
var _is_stinger_playing: bool = false
var _original_volume: float = 1.0
var _paused_main: bool = false
var _duck_bus: String = ""
var _duck_target: float = 1.0
var _duck_current: float = 1.0
var _duck_speed: float = 0.0


func _enter_tree() -> void:
	set_process(false)
	_connect_main()


func _ready() -> void:
	for definition: MidiStingerDefinition in _stinger_queue:
		if not definition.wait_for_bar:
			_stinger_queue.erase(definition)
			_start_stinger(definition)
			break


func _connect_main() -> void:
	if is_instance_valid(main_sequencer):
		main_sequencer.bar.connect(_on_bar)
		main_sequencer.playback_finished.connect(_on_main_finished)


func _disconnect_main() -> void:
	if is_instance_valid(main_sequencer):
		main_sequencer.bar.disconnect(_on_bar)
		main_sequencer.playback_finished.disconnect(_on_main_finished)


func _exit_tree() -> void:
	_disconnect_main()
	_cancel_active_stinger()
	_restore_volume()


func queue_stinger(definition: MidiStingerDefinition) -> void:
	if definition == null or definition.sequence == null:
		return
	if definition.sequence.duration_ticks <= 0 or definition.sequence.division <= 0 or definition.sequence.tracks.is_empty():
		return
	if _active_definition != null:
		if definition.priority <= _active_definition.priority:
			return
		# The next bar cannot arrive while the old cue holds the transport.
		_cancel_active_stinger()
	if not definition.wait_for_bar and is_inside_tree():
		_start_stinger(definition)
		return
	_stinger_queue.append(definition)
	_stinger_queue.sort_custom(_sort_by_priority_desc)


func _sort_by_priority_desc(a: MidiStingerDefinition, b: MidiStingerDefinition) -> bool:
	return a.priority > b.priority


func _on_bar(_bar_number: int) -> void:
	if not _is_stinger_playing and not _stinger_queue.is_empty():
		_start_stinger(_stinger_queue.pop_front())


func _on_main_finished() -> void:
	_stinger_queue.clear()


func _start_stinger(definition: MidiStingerDefinition) -> void:
	_active_definition = definition
	_active_stinger = MidiSoundDesignTimeline.new()
	_active_stinger.sequence = definition.sequence
	_active_stinger.note_map = note_map
	_active_stinger.audio_category = stinger_category
	if is_instance_valid(main_sequencer):
		_active_stinger.is_2d = main_sequencer.is_2d
		_paused_main = main_sequencer.is_playing and not main_sequencer.is_paused
		if _paused_main:
			main_sequencer.pause()
	add_child(_active_stinger)
	_active_stinger.playback_finished.connect(_on_stinger_finished)
	_is_stinger_playing = true
	_duck_background(true)
	_active_stinger.play()


func _on_stinger_finished() -> void:
	_active_stinger.queue_free()
	_active_stinger = null
	_is_stinger_playing = false
	_duck_background(false)
	_active_definition = null
	if _paused_main and is_instance_valid(main_sequencer):
		main_sequencer.resume()
	_paused_main = false


func _cancel_active_stinger() -> void:
	if _active_stinger != null:
		_active_stinger.playback_finished.disconnect(_on_stinger_finished)
		_active_stinger.stop()
		_on_stinger_finished()


func _duck_background(duck: bool) -> void:
	if duck:
		if _duck_bus != stinger_category:
			_restore_volume()
			var audio: XedatsSingleton = XedatsSingleton.instance()
			if audio == null:
				return
			_duck_bus = stinger_category
			_original_volume = audio.get_category_volume(_duck_bus)
			_duck_current = _original_volume
		_duck_target = _original_volume * (1.0 - clampf(_active_definition.duck_amount, 0.0, 1.0))
	else:
		_duck_target = _original_volume
	_duck_speed = absf(_duck_target - _duck_current) / maxf(_active_definition.fade_duration, 0.01)
	set_process(true)


func _restore_volume() -> void:
	var audio: XedatsSingleton = XedatsSingleton.peek_instance()
	if audio != null and not _duck_bus.is_empty():
		audio.set_category_volume(_duck_bus, _original_volume)
	_duck_bus = ""
	set_process(false)


func _process(delta: float) -> void:
	var audio: XedatsSingleton = XedatsSingleton.peek_instance()
	if audio == null or _duck_bus.is_empty():
		return
	_duck_current = move_toward(_duck_current, _duck_target, delta * _duck_speed)
	audio.set_category_volume(_duck_bus, _duck_current)
	if _duck_current == _duck_target:
		set_process(false)
		if not _is_stinger_playing:
			_duck_bus = ""
