class_name MidiRhythmGate
extends Node

## Tempo-synchronized audio bus effect gating.
##
## Drives a rhythmic pattern of volume or effect modulation on a target
## audio bus, synchronized to a [MidiSequencer] beat grid or a free-running BPM.
##
## Usage:
## [codeblock]
## var gate: MidiRhythmGate = MidiRhythmGate.new()
## gate.set_sequencer(music_sequencer)
## gate.pattern = [1.0, 0.0, 0.5, 0.0]  # quarter-note gate pattern
## gate.target_bus = "SFXEffects"
## gate.step_subdivision = 4  # 16th notes
## add_child(gate)
## [/codeblock]

## Pattern array of float values [0.0–1.0] defining the gate shape.
## Each value represents the volume/effect intensity for one step.
@export var pattern: Array[float] = [1.0, 0.0]

## Number of steps per notated beat. In 4/4, 4 means sixteenth notes.
@export var step_subdivision: int = 2

## Name of the audio bus to modulate.
@export var target_bus: String = "Master"

## Fallback BPM when no sequencer is connected.
@export var bpm: float = 120.0

## Smoothing factor for transitions between steps (0.0 = instant, 1.0 = no change).
@export var smoothing: float = 0.3

## Whether the gate is actively modulating.
@export var enabled: bool = true

var _current_step: int = 0
var _current_value: float = 1.0
var _target_value: float = 1.0
var _free_beats: float = 0.0
var _connected_sequencer: MidiSequencer = null
var _controlled_bus: String = ""
var _original_db: float = 0.0
var _last_db: float = 0.0


func _exit_tree() -> void:
	_restore_bus()


func _process(delta: float) -> void:
	if not enabled or pattern.is_empty() or step_subdivision <= 0:
		_restore_bus()
		return

	var position: float
	if is_instance_valid(_connected_sequencer):
		if not _connected_sequencer.is_playing:
			_restore_bus()
			return
		if _connected_sequencer.is_paused:
			return
		# Read the transport phase directly so a dropped frame or seek cannot
		# accumulate drift or count a beat twice.
		position = _connected_sequencer.get_beat_position()
	else:
		_free_beats += delta * maxf(bpm, 0.0) / 60.0
		position = _free_beats
	_current_step = floori(position * step_subdivision) % pattern.size()
	_target_value = pattern[_current_step]
	_current_value = lerpf(_current_value, _target_value, 1.0 - pow(smoothing, delta * 60.0))
	_apply_value()


func set_sequencer(seq: MidiSequencer) -> void:
	_connected_sequencer = seq
	_free_beats = 0.0


func _restore_bus() -> void:
	if _controlled_bus.is_empty():
		return
	var index: int = AudioServer.get_bus_index(_controlled_bus)
	if index >= 0 and is_equal_approx(AudioServer.get_bus_volume_db(index), _last_db):
		AudioServer.set_bus_volume_db(index, _original_db)
	_controlled_bus = ""


func _apply_value() -> void:
	if target_bus != _controlled_bus:
		_restore_bus()
	if target_bus.is_empty():
		return
	var index: int = AudioServer.get_bus_index(target_bus)
	if index < 0:
		return
	if _controlled_bus.is_empty():
		_controlled_bus = target_bus
		_original_db = AudioServer.get_bus_volume_db(index)
	_last_db = _original_db + linear_to_db(clampf(_current_value, 0.001, 1.0))
	AudioServer.set_bus_volume_db(index, _last_db)


func set_pattern(p: Array[float]) -> void:
	pattern = p
	if pattern.size() > 0:
		_current_step = 0
		_target_value = pattern[0]
