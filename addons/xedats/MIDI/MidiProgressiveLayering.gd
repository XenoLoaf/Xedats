class_name MidiProgressiveLayering
extends Node

## Manages vertical orchestration — multiple [MidiSequencer] instances
## playing synchronized layers controlled by a single intensity value.
##
## As [member intensity] changes, layers crossfade in and out at their
## configured thresholds. All layers share the same [member bpm] and clock.
##
## Usage:
## [codeblock]
## var layering: MidiProgressiveLayering = MidiProgressiveLayering.new()
## layering.layers = [bass_layer, perc_layer, harmony_layer, melody_layer]
## add_child(layering)
## layering.play()
## layering.set_intensity(0.3)  # bass + percussion only
## layering.set_intensity(0.7)  # adds harmony
## [/codeblock]

## Array of [MidiLayerDefinition] resources defining each layer.
@export var layers: Array[MidiLayerDefinition] = []

## Current intensity [0.0–1.0]. Drives which layers are active.
@export var intensity: float = 0.0

## Tempo override in BPM for all layers. 0 = use sequence's embedded tempo.
@export var bpm: float = 0.0

## Audio category for all layers (if layer doesn't override).
@export var audio_category: String = "Music"

## Whether all layers are playing.
var is_playing: bool = false

# Keep the fade state and definition with their player. A skipped slot in the
# source array must never change which threshold or gain drives another layer.
class LayerSequencer extends MidiSequencer:
	var definition: MidiLayerDefinition
	var blend: float = 0.0

	func update_gain(level: float, delta: float) -> void:
		var target: float = 1.0 if level >= definition.threshold else 0.0
		if definition.fade_duration <= 0.0:
			blend = target
		else:
			blend = move_toward(blend, target, delta / definition.fade_duration)
		volume_scale = blend * definition.volume_scale


var _sequencers: Array[LayerSequencer] = []
var _play_requested: bool = false


func _ready() -> void:
	set_process(false)
	if _play_requested:
		_start()
	else:
		_prepare_layers()


func _exit_tree() -> void:
	stop()
	request_ready()


func _process(delta: float) -> void:
	if not is_playing:
		return
	for seq: LayerSequencer in _sequencers:
		seq.tempo_override = bpm
		seq.update_gain(intensity, delta)


func play() -> void:
	if not is_node_ready():
		_play_requested = true
		return
	_start()


func _start() -> void:
	stop()
	_prepare_layers()
	for seq: LayerSequencer in _sequencers:
		seq.update_gain(intensity, 0.0)
		seq.play()
	is_playing = not _sequencers.is_empty()
	set_process(is_playing)


func stop() -> void:
	_play_requested = false
	is_playing = false
	set_process(false)
	for seq: LayerSequencer in _sequencers:
		seq.stop()
		seq.blend = 0.0
		seq.volume_scale = 0.0


func set_intensity(value: float) -> void:
	intensity = clampf(value, 0.0, 1.0)


func _prepare_layers() -> void:
	var count: int = 0
	var flat: bool = not XedatsModuleLoader.is_3d_available() and XedatsModuleLoader.is_2d_available()
	for layer: MidiLayerDefinition in layers:
		if layer == null or layer.sequence == null:
			continue
		if layer.sequence.tracks.is_empty() or layer.sequence.duration_ticks <= 0 or layer.sequence.division <= 0:
			continue
		if count == _sequencers.size():
			var child: LayerSequencer = LayerSequencer.new()
			child.name = "LayerSequencer_%d" % count
			child.volume_scale = 0.0
			_sequencers.append(child)
			add_child(child)
		var seq: LayerSequencer = _sequencers[count]
		seq.definition = layer
		seq.sequence = layer.sequence
		seq.note_map = layer.note_map
		seq.is_2d = flat
		seq.audio_category = layer.bus_override if not layer.bus_override.is_empty() else audio_category
		seq.tempo_override = bpm
		seq.loop = true
		count += 1

	while _sequencers.size() > count:
		var unused: LayerSequencer = _sequencers.pop_back()
		remove_child(unused)
		unused.queue_free()
