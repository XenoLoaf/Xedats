class_name MidiDirector
extends Node

## Owns multiple [MidiSequencer] instances and crossfades between them
## based on game phase or section changes.
##
## Each phase has a named [MidiSequencer]. When [method set_phase] is called,
## the director fades out the current sequencer and fades in the target
## sequencer over the transition duration.
##
## Usage:
## [codeblock]
## var director: MidiDirector = MidiDirector.new()
## add_child(director)
## director.add_phase("exploration", exploration_seq)
## director.add_phase("combat", combat_seq)
## director.set_phase("exploration", 2.0)
## # Later:
## director.set_phase("combat", 0.5)
## [/codeblock]

## Named phase sequencers. Key = phase name (String), Value = [MidiSequencer].
@export var phases: Dictionary = {}

## Default transition duration in seconds when none is specified.
@export var default_transition_duration: float = 1.0

## The currently active phase name.
var current_phase: String = ""

## Whether a transition between phases is in progress.
var is_transitioning: bool = false

## Emitted when a phase transition begins.
signal transition_started(from_phase: String, to_phase: String, duration: float)

## Emitted when the active phase changes (immediate — transition may still be running).
signal phase_changed(from_phase: String, to_phase: String)

## Emitted when a transition fully completes.
signal transition_completed(to_phase: String)

# A new request may interrupt more than one audible phase. Preserve each
# sequencer's current gain as the starting point for the replacement fade.
var _levels: Dictionary = {}
var _fade: Tween
var _revision: int = 0


func _exit_tree() -> void:
	_clear_mix()


func add_phase(name: String, sequencer: MidiSequencer) -> void:
	if name.is_empty() or not is_instance_valid(sequencer) or sequencer.is_queued_for_deletion():
		return
	if get_sequencer(name) == sequencer:
		return
	if phases.has(name):
		remove_phase(name)
	var already_registered: bool = phases.values().has(sequencer)
	phases[name] = sequencer
	if already_registered:
		return
	if sequencer.get_parent() == null:
		add_child(sequencer)
	sequencer.volume_scale = 0.0
	sequencer.set_process(false)


func remove_phase(name: String) -> void:
	if not phases.has(name):
		return
	var sequencer: MidiSequencer = get_sequencer(name)
	phases.erase(name)
	if current_phase == name:
		_clear_mix()
	if sequencer == null or phases.values().has(sequencer):
		return
	if _levels.erase(sequencer):
		_silence(sequencer)
	if sequencer.get_parent() == self:
		remove_child(sequencer)
		sequencer.queue_free()


func get_sequencer(phase_name: String) -> MidiSequencer:
	var entry: Variant = phases.get(phase_name)
	if typeof(entry) != TYPE_OBJECT or not is_instance_valid(entry):
		return null
	if not entry is MidiSequencer or entry.is_queued_for_deletion():
		return null
	return entry as MidiSequencer


func get_current_sequencer() -> MidiSequencer:
	return get_sequencer(current_phase)


func set_phase(name: String, duration: float = -1.0) -> void:
	var target: MidiSequencer = get_sequencer(name)
	if target == null or target.sequence == null or target.sequence.tracks.is_empty() \
			or target.sequence.duration_ticks <= 0 or target.sequence.division <= 0:
		push_warning("MidiDirector: No playable sequencer for phase '%s'." % name)
		return
	if current_phase == name:
		return

	_cancel_fade()
	var revision: int = _revision
	var from_phase: String = current_phase
	var seconds: float = duration if duration >= 0.0 else maxf(default_transition_duration, 0.0)
	current_phase = name
	is_transitioning = true

	# Listeners may immediately redirect, stop or remove this phase.
	transition_started.emit(from_phase, name, seconds)
	if revision != _revision:
		return
	phase_changed.emit(from_phase, name)
	if revision != _revision:
		return
	if not is_instance_valid(target) or get_current_sequencer() != target:
		_clear_mix()
		return

	if not _levels.has(target) or not target.is_playing:
		target.volume_scale = 0.0
		target.play()
		_levels[target] = 0.0
	for seq: Variant in _levels:
		if is_instance_valid(seq):
			_levels[seq] = seq.volume_scale

	if seconds == 0.0:
		_finish_fade(revision)
		return
	_fade = create_tween()
	_fade.tween_method(_mix.bind(revision), 0.0, 1.0, seconds)
	_fade.finished.connect(_finish_fade.bind(revision), CONNECT_ONE_SHOT)


func stop_all() -> void:
	# Include idle registered players, once each even if names share a player.
	for entry: Variant in phases.values():
		if typeof(entry) == TYPE_OBJECT and is_instance_valid(entry) and entry is MidiSequencer:
			_levels[entry] = 0.0
	_clear_mix()


func _cancel_fade() -> void:
	_revision += 1
	if _fade != null:
		_fade.kill()
		_fade = null
	is_transitioning = false


func _silence(seq: MidiSequencer) -> void:
	seq.stop()
	seq.volume_scale = 0.0


func _clear_mix() -> void:
	_cancel_fade()
	current_phase = ""
	for seq: Variant in _levels:
		if is_instance_valid(seq):
			_silence(seq)
	_levels.clear()


func _mix(progress: float, revision: int) -> void:
	if revision != _revision:
		return
	var target: MidiSequencer = get_current_sequencer()
	if target == null or not _levels.has(target):
		_clear_mix()
		return
	for seq: Variant in _levels:
		if is_instance_valid(seq):
			seq.volume_scale = lerpf(_levels[seq], 1.0 if seq == target else 0.0, progress)


func _finish_fade(revision: int) -> void:
	if revision != _revision:
		return
	_fade = null
	var target: MidiSequencer = get_current_sequencer()
	if target == null or not _levels.has(target):
		_clear_mix()
		return
	for seq: Variant in _levels:
		if is_instance_valid(seq) and seq != target:
			_silence(seq)
	_levels.clear()
	_levels[target] = 1.0
	target.volume_scale = 1.0
	is_transitioning = false
	transition_completed.emit(current_phase)
