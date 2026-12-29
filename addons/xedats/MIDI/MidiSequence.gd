class_name MidiSequence
extends Resource

## Pure-GDScript Standard MIDI File (SMF) parser.
##
## Parses .mid files in Format 0 (single track) and Format 1 (multi-track).
## Stores tempo, time signature, and per-track note/controller events with
## delta-time and absolute-tick timing for use by [MidiSequencer].
##
## Usage:
## [codeblock]
## var sequence: MidiSequence = MidiSequence.new()
## if sequence.load_from_file("res://music/boss_theme.mid") == OK:
##     print("Parsed %d tracks, %d total events" % [
##         sequence.tracks.size(), sequence.get_total_event_count()])
## [/codeblock]

enum MidiEventType {
	NOTE_ON,            # Note pressed
	NOTE_OFF,           # Note released
	CONTROL_CHANGE,     # CC (controller change)
	PROGRAM_CHANGE,     # Instrument/patch change
	PITCH_BEND,         # Pitch wheel
	AFTERTOUCH,         # Polyphonic key pressure
	CHANNEL_PRESSURE,   # Channel pressure (mono aftertouch)
	TEMPO,              # Meta: microseconds per quarter note
	TIME_SIGNATURE,     # Meta: numerator, denominator, clocks per click, 32nd notes per quarter
	KEY_SIGNATURE,      # Meta: sharps/flats, major/minor
	TRACK_NAME,         # Meta: track name text
	TEXT,               # Meta: generic text
	END_OF_TRACK,       # Meta: marks end of track data
	META,               # Catch-all for other meta events
	SYSEX,              # System exclusive message
}


class MidiEvent:
	var delta_time: int = 0
	var absolute_time: int = 0
	var event_type: MidiEventType = MidiEventType.NOTE_ON
	var channel: int = 0
	var note: int = 0
	var velocity: int = 0
	var controller: int = 0
	var value: int = 0
	var program: int = 0
	var pitch_bend: int = 8192
	var tempo: int = 500000
	var numerator: int = 4
	var denominator: int = 4
	var meta_type: int = 0
	var meta_data: PackedByteArray = PackedByteArray()
	var meta_text: String = ""
	var sysex_data: PackedByteArray = PackedByteArray()


class MidiTrack:
	var events: Array = []  # Array[MidiEvent]
	var track_name: String = ""


## SMF format: 0 (single track) or 1 (multi-track, synchronous).
var format: int = 0

## Number of tracks declared in the file header.
var num_tracks: int = 0

## Ticks per quarter note, or -frames-per-second if the MSB is set.
var division: int = 480

## Parsed track data. Each track contains its own [MidiEvent] timeline.
var tracks: Array = []  # Array[MidiTrack]

## Total duration in ticks across all tracks.
var duration_ticks: int = 0


func load_from_file(path: String) -> int:
	if not FileAccess.file_exists(path):
		push_error("MidiSequence: File not found: %s" % path)
		return ERR_FILE_NOT_FOUND

	var file: FileAccess = FileAccess.open(path, FileAccess.READ)
	if file == null:
		push_error("MidiSequence: Failed to open file: %s" % path)
		return ERR_CANT_OPEN

	var reader: ChunkReader = ChunkReader.new()
	reader.file = file
	var err: int = _parse_file(reader)
	file.close()
	return err


func load_from_buffer(data: PackedByteArray) -> int:
	var reader: ChunkReader = ChunkReader.new()
	reader.data = data
	return _parse_file(reader)


func get_total_event_count() -> int:
	var count: int = 0
	for track: MidiTrack in tracks:
		count += track.events.size()
	return count


## One time signature segment. Beat and bar offsets are zero-based internally.
class Meter:
	var tick: int = 0
	var beat: int = 0
	var bar: int = 0
	var beats_per_bar: int = 4
	var ticks_per_beat: float = 1.0

	func beat_at(position: float) -> float:
		return beat + (position - tick) / ticks_per_beat

	func tick_at(index: int) -> float:
		return tick + (index - beat) * ticks_per_beat


## Snapshot the tempo and meter segments once per playback. Each change affects only
## subsequent ticks. Equal-tick changes follow track order, then event order.
class TempoMap:
	var _ticks: PackedInt64Array = PackedInt64Array()
	var _seconds: PackedFloat64Array = PackedFloat64Array()
	var _tempos: PackedInt64Array = PackedInt64Array()
	var _division: int
	var _meter_ticks: PackedInt64Array = PackedInt64Array()
	var _meter_beats: PackedInt64Array = PackedInt64Array()
	var _meters: Array[Meter] = []

	func _init(song: MidiSequence) -> void:
		_division = song.division
		var changes: Dictionary = {0: 500000}
		var signatures: Dictionary = {0: Vector2i(4, 4)}
		for track: MidiTrack in song.tracks:
			for event: MidiEvent in track.events:
				if event.event_type == MidiEventType.TEMPO and event.tempo > 0:
					changes[event.absolute_time] = event.tempo
				elif event.event_type == MidiEventType.TIME_SIGNATURE:
					if event.numerator > 0 and event.denominator > 0 and event.denominator <= 128:
						signatures[event.absolute_time] = Vector2i(event.numerator, event.denominator)
		_build_meters(signatures)
		_ticks = PackedInt64Array(changes.keys())
		_ticks.sort()
		var elapsed: float = 0.0
		for i: int in range(_ticks.size()):
			if i > 0 and _division > 0:
				elapsed += (_ticks[i] - _ticks[i - 1]) * float(_tempos[i - 1]) / (_division * 1000000.0)
			_seconds.append(elapsed)
			_tempos.append(changes[_ticks[i]])

	func _build_meters(signatures: Dictionary) -> void:
		var starts: Array = signatures.keys()
		starts.sort()
		var previous: Meter
		for tick: int in starts:
			var signature: Vector2i = signatures[tick]
			var meter: Meter = Meter.new()
			meter.tick = tick
			meter.beats_per_bar = signature.x
			meter.ticks_per_beat = maxi(1, _division) * 4.0 / signature.y
			if previous != null:
				if meter.beats_per_bar == previous.beats_per_bar and meter.ticks_per_beat == previous.ticks_per_beat:
					continue
				# A change closes any partial beat and measure at this tick.
				meter.beat = ceili(previous.beat_at(tick))
				meter.bar = previous.bar + ceili(float(meter.beat - previous.beat) / previous.beats_per_bar)
			_meter_ticks.append(tick)
			_meter_beats.append(meter.beat)
			_meters.append(meter)
			previous = meter

	func meter_at_tick(tick: int) -> Meter:
		return _meters[maxi(0, _meter_ticks.bsearch(tick, false) - 1)]

	func meter_at_beat(index: int) -> Meter:
		return _meters[maxi(0, _meter_beats.bsearch(index, false) - 1)]

	func tempo_at(tick: int) -> int:
		return _tempos[maxi(0, _ticks.bsearch(tick, false) - 1)]

	func seconds_at(tick: float, bpm: float) -> float:
		if _division <= 0:
			return 0.0
		if bpm > 0.0:
			return tick * 60.0 / (bpm * _division)
		var i: int = maxi(0, _ticks.bsearch(floori(tick), false) - 1)
		return _seconds[i] + (tick - _ticks[i]) * _tempos[i] / (_division * 1000000.0)

	func tick_at(seconds: float, bpm: float) -> float:
		if _division <= 0:
			return 0.0
		var position: float
		if bpm > 0.0:
			position = seconds * bpm * _division / 60.0
		else:
			var i: int = maxi(0, _seconds.bsearch(seconds, false) - 1)
			position = _ticks[i] + (seconds - _seconds[i]) * _division * 1000000.0 / _tempos[i]
		# Correct round-off at exact tick boundaries without rounding real sub-ticks.
		var nearest: float = roundf(position)
		return nearest if absf(nearest - position) < 0.0000001 else position


func get_tempo_at_tick(tick: int) -> int:
	return TempoMap.new(self).tempo_at(tick)


func ticks_to_seconds(ticks: int, override_bpm: float = -1.0) -> float:
	return TempoMap.new(self).seconds_at(ticks, override_bpm)


func seconds_to_ticks(seconds: float, override_bpm: float = -1.0) -> int:
	return floori(TempoMap.new(self).tick_at(seconds, override_bpm))


# File loads keep one track in memory. Buffer loads never touch user storage.
class ChunkReader:
	var file: FileAccess
	var data: PackedByteArray
	var pos: int = 0

	func read(count: int) -> PackedByteArray:
		if file != null:
			if count > file.get_length() - file.get_position():
				return PackedByteArray()
			return file.get_buffer(count)
		if count > data.size() - pos:
			return PackedByteArray()
		pos += count
		return data.slice(pos - count, pos)

	func chunk(id: String) -> PackedByteArray:
		var prefix: PackedByteArray = read(8)
		if prefix.size() != 8 or prefix.slice(0, 4) != id.to_ascii_buffer():
			return PackedByteArray()
		var length: int = (prefix[4] << 24) | (prefix[5] << 16) | (prefix[6] << 8) | prefix[7]
		var payload: PackedByteArray = read(length)
		return payload if payload.size() == length else PackedByteArray()


func _parse_file(reader: ChunkReader) -> int:
	var header: PackedByteArray = reader.chunk("MThd")
	if header.size() < 6:
		return ERR_FILE_CORRUPT
	var new_format: int = (header[0] << 8) | header[1]
	var count: int = (header[2] << 8) | header[3]
	var ppqn: int = (header[4] << 8) | header[5]
	if new_format > 1 or ppqn & 0x8000:
		return ERR_UNAVAILABLE
	if ppqn == 0 or count == 0 or (new_format == 0 and count != 1):
		return ERR_FILE_CORRUPT

	var parsed: Array = []
	var duration: int = 0
	for _index: int in range(count):
		var track: MidiTrack = _parse_track(reader.chunk("MTrk"))
		if track == null:
			return ERR_FILE_CORRUPT
		parsed.append(track)
		if not track.events.is_empty():
			duration = maxi(duration, track.events.back().absolute_time)

	# Publish only after every declared track has been decoded.
	format = new_format
	num_tracks = count
	division = ppqn
	tracks = parsed
	duration_ticks = duration
	return OK


func _parse_track(track_data: PackedByteArray) -> MidiTrack:
	if track_data.is_empty():
		return null
	var track: MidiTrack = MidiTrack.new()
	var pos: int = 0
	var absolute_time: int = 0
	var running_status: int = 0

	while pos < track_data.size():
		var event: MidiEvent = MidiEvent.new()
		var delta_result: Array = _read_vlq(track_data, pos)
		if delta_result.is_empty() or delta_result[1] >= track_data.size():
			return null
		event.delta_time = int(delta_result[0])
		pos = int(delta_result[1])
		absolute_time += event.delta_time
		event.absolute_time = absolute_time

		var status_byte: int = track_data[pos]
		pos += 1

		if status_byte < 0x80:
			# Running status — use previous status byte, rewind pos
			if running_status == 0:
				return null
			status_byte = running_status
			pos -= 1
		elif status_byte < 0xF0:
			running_status = status_byte
		else:
			running_status = 0

		if status_byte == 0xFF:
			if pos >= track_data.size() or track_data[pos] >= 0x80:
				return null
			var meta_type: int = track_data[pos]
			pos += 1
			var length_result: Array = _read_vlq(track_data, pos)
			if length_result.is_empty() or length_result[0] > track_data.size() - length_result[1]:
				return null
			var meta_length: int = int(length_result[0])
			pos = int(length_result[1])

			match meta_type:
				0x00:
					# Sequence number (ignored in SMF)
					pos += meta_length
					continue
				0x01, 0x02, 0x04, 0x05, 0x06, 0x07:
					# Text events
					event.event_type = MidiEventType.TEXT
					event.meta_type = meta_type
					event.meta_text = track_data.slice(pos, pos + meta_length).get_string_from_utf8()
				0x20:
					# Channel prefix
					pos += meta_length
					continue
				0x2F:
					if meta_length != 0:
						return null
					event.event_type = MidiEventType.END_OF_TRACK
				0x51:
					if meta_length != 3:
						return null
					event.event_type = MidiEventType.TEMPO
					event.tempo = (track_data[pos] << 16) | (track_data[pos + 1] << 8) | track_data[pos + 2]
					if event.tempo == 0:
						return null
				0x58:
					if meta_length != 4 or track_data[pos] == 0 or track_data[pos + 1] >= 63:
						return null
					event.event_type = MidiEventType.TIME_SIGNATURE
					event.numerator = track_data[pos]
					event.denominator = 1 << track_data[pos + 1]
				0x59:
					if meta_length != 2:
						return null
					event.event_type = MidiEventType.KEY_SIGNATURE
				0x03:
					event.meta_type = meta_type
					event.event_type = MidiEventType.TRACK_NAME
					event.meta_text = track_data.slice(pos, pos + meta_length).get_string_from_utf8()
					track.track_name = event.meta_text
				_:
					event.event_type = MidiEventType.META
					event.meta_type = meta_type
					event.meta_data = track_data.slice(pos, pos + meta_length)

			pos += meta_length
			track.events.append(event)

		elif status_byte == 0xF0 or status_byte == 0xF7:
			var length_result: Array = _read_vlq(track_data, pos)
			if length_result.is_empty() or length_result[0] > track_data.size() - length_result[1]:
				return null
			var sysex_length: int = int(length_result[0])
			pos = int(length_result[1])
			event.event_type = MidiEventType.SYSEX
			event.sysex_data = track_data.slice(pos, pos + sysex_length)
			pos += sysex_length
			track.events.append(event)

		else:
			event.channel = status_byte & 0x0F
			var message_type: int = status_byte & 0xF0

			if message_type == 0xF0:
				return null
			var width: int = 1 if message_type in [0xC0, 0xD0] else 2
			if pos + width > track_data.size() or track_data[pos] >= 0x80:
				return null
			if width == 2 and track_data[pos + 1] >= 0x80:
				return null
			match message_type:
				0x80:
					event.event_type = MidiEventType.NOTE_OFF
					event.note = track_data[pos]
					event.velocity = track_data[pos + 1]
				0x90:
					var velocity: int = track_data[pos + 1]
					if velocity == 0:
						event.event_type = MidiEventType.NOTE_OFF
					else:
						event.event_type = MidiEventType.NOTE_ON
					event.note = track_data[pos]
					event.velocity = velocity
				0xA0:
					event.event_type = MidiEventType.AFTERTOUCH
					event.note = track_data[pos]
					event.value = track_data[pos + 1]
				0xB0:
					event.event_type = MidiEventType.CONTROL_CHANGE
					event.controller = track_data[pos]
					event.value = track_data[pos + 1]
				0xC0:
					event.event_type = MidiEventType.PROGRAM_CHANGE
					event.program = track_data[pos]
				0xD0:
					event.event_type = MidiEventType.CHANNEL_PRESSURE
					event.value = track_data[pos]
				0xE0:
					event.event_type = MidiEventType.PITCH_BEND
					event.pitch_bend = track_data[pos] | (track_data[pos + 1] << 7)
			pos += width

			track.events.append(event)

	return track


func _read_vlq(data: PackedByteArray, start: int) -> Array:
	var value: int = 0
	var pos: int = start
	var byte_val: int
	while pos < data.size() and pos - start < 4:
		byte_val = data[pos]
		pos += 1
		value = (value << 7) | (byte_val & 0x7F)
		if (byte_val & 0x80) == 0:
			return [value, pos]
	return []
