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
	_test_loading()
	print("Loading routes %s: %d checks, %d failures" % [profile, _checks, _failed])
	quit(int(_failed != 0))


func _song(events: String) -> PackedByteArray:
	return ("4d54686400000006000000010060" + "4d54726b%08x" % (events.length() >> 1) + events).hex_decode()


func _test_loading() -> void:
	# The runner supplies a disposable user directory. Never overwrite existing fixtures.
	var temp: String = "user://_midi_temp.mid"
	var path: String = "user://loading.mid"
	if FileAccess.file_exists(temp) or FileAccess.file_exists(path):
		_check(false, "requires fresh user directory")
		return
	var file: FileAccess = FileAccess.open(temp, FileAccess.WRITE)
	file.store_string("keep")
	file.close()
	var valid: PackedByteArray = _song("00ff030341424300c20500923c4081003c0000f00201f700ff2f00")
	var song: MidiSequence = MidiSequence.new()
	_check(song.load_from_buffer(valid) == OK, "format zero buffer")
	_check(FileAccess.get_file_as_string(temp) == "keep", "existing user file preserved")
	file = FileAccess.open(path, FileAccess.WRITE)
	file.store_buffer(valid)
	file.close()
	_check(song.load_from_file(path) == OK, "format zero file")
	if song.tracks.is_empty():
		return
	var track: MidiSequence.MidiTrack = song.tracks[0]
	_check(track.track_name == "ABC" and track.events[0].event_type == MidiSequence.MidiEventType.TRACK_NAME, "track name")
	_check(track.events[1].program == 5 and track.events[1].channel == 2, "single data byte")
	_check(track.events[3].event_type == MidiSequence.MidiEventType.NOTE_OFF and track.events[3].absolute_time == 128, "running status and delta")
	_check(track.events[4].sysex_data == "01f7".hex_decode(), "SysEx payload")
	var partial: PackedByteArray = ("4d546864000000060001000201e0" +
		"4d54726b0000000400ff2f00" + "4d54726b0000000400ff").hex_decode()
	file = FileAccess.open(path, FileAccess.WRITE)
	file.store_buffer(partial)
	file.close()
	_check(song.load_from_file(path) == ERR_FILE_CORRUPT, "truncated second track")
	_check(song.tracks == [track] and song.format == 0 and song.num_tracks == 1 and song.division == 96 and song.duration_ticks == 128, "file failure preserves previous song")
	for events: String in ["00ff010341", "00f70301", "00ff51020102", "00ff58020304", "00ff590100",
			"00ff2f0100", "00ff5103000000", "00ff0180", "00f080", "00f1", "00903cff",
			"8080808000ff2f00", "003c40", "00ff", "00c0", "00903c", "80", "00"]:
		_check(song.load_from_buffer(_song(events)) == ERR_FILE_CORRUPT, "invalid event " + events)
	_check(song.load_from_buffer(valid.slice(0, 10)) == ERR_FILE_CORRUPT, "short header")
	var changed: PackedByteArray = valid.duplicate()
	changed[9] = 2
	_check(song.load_from_buffer(changed) == ERR_UNAVAILABLE, "unsupported format two")
	changed[9] = 0
	changed[11] = 0
	_check(song.load_from_buffer(changed) == ERR_FILE_CORRUPT, "zero tracks")
	changed[11] = 2
	_check(song.load_from_buffer(changed) == ERR_FILE_CORRUPT, "format zero requires one track")
	changed[11] = 1
	changed[13] = 0
	_check(song.load_from_buffer(changed) == ERR_FILE_CORRUPT, "zero division")
	_check(song.tracks == [track] and song.duration_ticks == 128, "buffer failure preserves previous song")
	DirAccess.remove_absolute(ProjectSettings.globalize_path(path))
	DirAccess.remove_absolute(ProjectSettings.globalize_path(temp))
