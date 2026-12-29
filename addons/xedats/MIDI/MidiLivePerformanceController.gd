class_name MidiLivePerformanceController
extends XedatsMIDIInput

## Extends [XedatsMIDIInput] with MIDI learn mode for real-time
## binding of hardware controllers to Xedats mixing parameters.
##
## Learning consumes the next matching CC or positive-velocity note-on.
## Other messages continue through the regular input handlers.
##
## Usage:
## [codeblock]
## var controller: MidiLivePerformanceController = MidiLivePerformanceController.new()
## controller.set_cc_volume(7, "Master")
## controller.set_learn_target("SFX", MidiLivePerformanceController.LearnTargetType.CATEGORY_VOLUME)
## controller.start_learn()
## # Move any hardware fader → it binds to SFX category volume
## [/codeblock]

enum LearnTargetType {
	CATEGORY_VOLUME,
	BUS_EFFECT,
	EVENT_TRIGGER,
}

## True while waiting for input matching the selected learn mode.
var learn_mode: bool = false

var _learn_cc: bool = true
var _learn_target_name: String = ""
var _learn_target_type: LearnTargetType = LearnTargetType.CATEGORY_VOLUME

## Emitted after storing a mapping. The first argument is the CC number or note.
signal learned(cc: int, channel: int, target_name: String)

## Emitted on a configuration or capture failure. Existing mappings are preserved.
signal learn_failed(reason: String)


func start_learn() -> void:
	learn_mode = false
	var reason: String = _configuration_error()
	if not reason.is_empty():
		learn_failed.emit(reason)
		return
	learn_mode = true


func stop_learn() -> void:
	learn_mode = false


func set_learn_target(target_name: String, target_type: LearnTargetType) -> void:
	_learn_target_name = target_name
	_learn_target_type = target_type


func set_learn_cc_mode(cc_mode: bool) -> void:
	_learn_cc = cc_mode


func _handle_cc(midi: InputEventMIDI) -> void:
	if learn_mode and _learn_cc:
		_apply_learn(midi.controller_number, midi.channel)
		return
	super._handle_cc(midi)


func _handle_note_on(midi: InputEventMIDI) -> void:
	if learn_mode and not _learn_cc:
		_apply_learn(midi.pitch, midi.channel)
		return
	super._handle_note_on(midi)


func _configuration_error() -> String:
	if _learn_target_name.strip_edges().is_empty():
		return "empty_target"
	match _learn_target_type:
		LearnTargetType.CATEGORY_VOLUME:
			if not _learn_cc:
				return "mode_mismatch"
		LearnTargetType.EVENT_TRIGGER:
			if _learn_cc:
				return "mode_mismatch"
			if note_map == null:
				return "missing_note_map"
		_:
			return "unsupported_target"
	return ""


func _apply_learn(control: int, channel: int) -> void:
	# Listeners can safely rearm from either signal. Check again because the
	# target, mode or shared map may have changed since start_learn().
	learn_mode = false
	var reason: String = _configuration_error()
	if not reason.is_empty():
		learn_failed.emit(reason)
		return
	if _learn_cc:
		set_cc_volume(control, _learn_target_name)
	else:
		# Direct clips outrank named events in MidiNoteMap.play_resolved().
		# Do not silently replace a clip or store an inaudible event binding.
		if note_map.resolve(control, channel, 0).get("container") != null:
			learn_failed.emit("container_override")
			return
		note_map.set_note_event(control, _learn_target_name)
	learned.emit(control, channel, _learn_target_name)
