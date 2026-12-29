class_name XedatsSingleton
extends "XedatsAudioCore.gd"

## Core Xedats audio system singleton for Godot 4.6+.
##
## XedatsSingleton is the main audio system providing:
## - 3D spatial audio with listener management
## - Player pooling for efficient audio playback
## - Custom audio buses for volume categorization
## - Audio event system for named audio triggers
## - Audio state persistence (save/load)
## - Crossfading between audio streams
## - Performance monitoring and profiling
##
## [b]DEPENDENCY NOTE:[/b] This standalone package owns its singleton lifecycle internally.
## The standalone copy no longer depends on AutoloadManager or AutoloadDocking for runtime bootstrapping.
##
## This singleton lazily instantiates itself and attaches to the active scene tree root.
## Access it from anywhere using [code]XedatsSingleton.instance()[/code]:
## [codeblock]
## var audio = XedatsSingleton.instance()
## if audio:
##     audio.play_audio_at_position(my_stream, world_position)
## [/codeblock]
##
## The system maintains a pool of pre-allocated audio players for efficient playback
## without frame rate hitches from constant allocation/deallocation.
##
## [b]COMMON USAGE PATTERNS:[/b]
##
## [b]1. Playing a simple sound at a position:[/b]
## [codeblock]
## var audio = XedatsSingleton.instance()
## if audio:
##     audio.play_audio_at_position(stream, global_position, 0.8, "SFX")
## [/codeblock]
##
## [b]2. Playing sounds from an AudioArrayContainer (with variations):[/b]
## [codeblock]
## var audio = XedatsSingleton.instance()
## if audio:
##     var player = audio.create_player_3d(global_position)
##     player.audio_category = "SFX"
##     player.play_random_from_container(footstep_container)
## [/codeblock]
##
## [b]3. Player footsteps with different surfaces:[/b]
## [codeblock]
## var footstep_grass = preload("res://audio/footsteps/grass.tres")
## func play_footstep() -> void:
##     var player = XedatsSingleton.instance().create_player_3d(global_position)
##     player.audio_category = "SFX"
##     player.play_random_from_container(footstep_grass)
## [/codeblock]
##
## [b]4. World object sounds (doors, chests, interactables):[/b]
## [codeblock]
## func play_door_open() -> void:
##     var audio = XedatsSingleton.instance()
##     var player = audio.create_player_3d(global_position)
##     player.audio_category = "SFX"
##     player.stream = door_open_sound
##     player.pitch_scale = randf_range(0.95, 1.05)
##     player.play()
## [/codeblock]
##
## [b]5. Using the audio event system:[/b]
## [codeblock]
## var audio = XedatsSingleton.instance()
## audio.trigger_audio_event("player_jump", global_position)
## [/codeblock]
##
## See Xedats.md for comprehensive usage documentation and examples.

static var _next_player_id: int = 0
static var _next_listener_id: int = 0

## @var _player_pool
## Pool of pre-allocated XedatsPlayer3D instances for efficient audio playback.
## Players are reused to avoid frame rate hitches from constant allocation/deallocation.
var _player_pool: Array[XedatsPlayer3D] = []

## @var _active_players
## Currently active audio players that are playing sounds.
## These players are returned to the pool when they finish playing.
var _active_players: Array[XedatsPlayer3D] = []

## @var _active_listeners
## Array of all registered XedatsListener3D instances in the scene.
## Only one listener can be active at a time for 3D audio mixing.
var _active_listeners: Array[XedatsListener3D] = []

## @var _current_listener
## The currently active audio listener that determines the 3D audio perspective.
## All spatial audio is mixed relative to this listener's position.
var _current_listener: XedatsListener3D = null

## Initializes the player pool and startup state.
func _initialize_spatial_audio() -> void:
	# Pre-populate player pool
	for i in default_player_pool_size:
		var player: XedatsPlayer3D = _create_player()
		_player_pool.append(player)

	if enable_debug_logging:
		print("Xedats: Audio system initialized with %d pooled players" % _player_pool.size())

	# Set up auto cleanup timer
	var timer: Timer = Timer.new()
	timer.wait_time = auto_cleanup_interval
	timer.autostart = true
	timer.timeout.connect(_cleanup_inactive_players)
	add_child(timer)


func _pooled_3d_count() -> int:
	return _player_pool.size()


func _active_3d_count() -> int:
	return _active_players.size()


func _listener_3d_count() -> int:
	return _active_listeners.size()


## Returns a pre-allocated audio player from the pool for efficient playback.
## @return XedatsPlayer3D: A ready-to-use audio player instance.
func get_player_from_pool() -> XedatsPlayer3D:
	if not _ensure_capacity_3d():
		return null

	var player: XedatsPlayer3D

	if _player_pool.is_empty():
		# Create new player if pool is empty
		player = _create_player()
		if enable_debug_logging:
			print("Xedats: Created new player (pool empty)")
	else:
		# Get player from pool
		player = _player_pool.pop_back()

	player._set_pool_info(true, _active_players.size())
	_active_players.append(player)

	# Lazy spatial setup: create the per-player effect bus on claim, not at boot.
	if player.enable_spatial_audio:
		player._setup_spatial_audio()

	return player

## Returns an audio player to the pool after it finishes playing.
## @param player: The XedatsPlayer3D instance to return to the pool.
func return_player_to_pool(player: XedatsPlayer3D) -> void:
	if not player._is_from_pool:
		push_error("Xedats: Attempted to return non-pooled player to pool")
		return

	# Reset player state
	player._reset_for_pool()

	# Remove from active list
	_active_players.erase(player)

	# Return to pool if not at max size
	if _player_pool.size() < max_pool_size:
		_player_pool.append(player)
	else:
		# Destroy if pool is full
		player.queue_free()
		if enable_debug_logging:
			print("Xedats: Destroyed player (pool full)")

## Creates a new pooled player node and adds it under the singleton.
## @return XedatsPlayer3D Newly created player instance.
func _create_player() -> XedatsPlayer3D:
	var player: XedatsPlayer3D = XedatsPlayer3D.new()
	player.name = "XedatsPlayer_%d" % _next_player_id
	_next_player_id += 1
	add_child(player)
	return player

## Ensures there is room for another 3D player. At the cap, recycles the oldest
## non-looping active player; returns false (and emits [signal playback_rejected])
## when every active player is a looping sound.
func _ensure_capacity_3d() -> bool:
	if max_simultaneous_sounds <= 0 or _active_players.size() < max_simultaneous_sounds:
		return true
	for i: int in range(_active_players.size()):
		var candidate: XedatsPlayer3D = _active_players[i]
		if not is_instance_valid(candidate):
			_active_players.remove_at(i)
			return true
		if not candidate.playing:
			return_player_to_pool(candidate)
			return true
		if not _is_stream_looping(candidate.stream):
			return_player_to_pool(candidate)
			return true
	playback_rejected.emit("max_simultaneous_sounds reached (3D)")
	return false


## Automatically cleans up inactive audio players and returns them to the pool.
func _cleanup_inactive_players() -> void:
	var to_remove: Array[XedatsPlayer3D] = []
	for player in _active_players:
		if not player.playing:
			to_remove.append(player)

	for player in to_remove:
		return_player_to_pool(player)

	if enable_debug_logging and not to_remove.is_empty():
		print("Xedats: Cleaned up %d inactive players" % to_remove.size())

# On Demand "Xedats Player" creation
## Creates or retrieves a pooled 3D player at the specified world position.
## @param position World position for the player.
## @param parent Optional parent node to attach the player to.
## @return XedatsPlayer3D Ready-to-use player.
func create_player_3d(position: Vector3 = Vector3.ZERO, parent: Node = null) -> XedatsPlayer3D:
	var player: XedatsPlayer3D = get_player_from_pool()
	player.global_position = position

	if parent:
		parent.add_child(player)

	return player

# On Demand "Xedats Listener" creation
## Creates a new 3D audio listener at the specified position.
## @param position: The world position where the listener should be placed.
## @param parent: Optional parent node to attach the listener to. If null, listener is added to this node.
## @return XedatsListener3D: A ready-to-use audio listener positioned at the specified location.
func create_listener_3d(position: Vector3 = Vector3.ZERO, parent: Node = null) -> XedatsListener3D:
	var listener: XedatsListener3D = XedatsListener3D.new()
	listener.name = "XedatsListener_%d" % _next_listener_id
	_next_listener_id += 1
	listener.global_position = position

	if parent:
		parent.add_child(listener)
	else:
		add_child(listener)

	_register_listener(listener)

	if not _current_listener:
		set_current_listener(listener)

	return listener

## Registers a listener in the active listener collection.
## @param listener Listener instance to register.
func _register_listener(listener: XedatsListener3D) -> void:
	if not _active_listeners.has(listener):
		_active_listeners.append(listener)

## Unregisters a listener and clears current listener if it matches.
## @param listener Listener instance to unregister.
func _unregister_listener(listener: XedatsListener3D) -> void:
	_active_listeners.erase(listener)
	if _current_listener == listener:
		_current_listener = null

## Sets the active 3D audio listener, making it the spatial audio origin point.
## All positional audio is mixed relative to this listener's position and orientation.
## Calls [code]make_current()[/code] on the listener to register it with the AudioServer.
##
## If [param listener] is [code]null[/code], a warning is emitted and state is unchanged.
##
## @param listener The [XedatsListener3D] instance to activate as the current listener.
func set_current_listener(listener: XedatsListener3D) -> void:
	if listener == null:
		push_warning("Xedats: Attempting to set current listener to null")
		return

	_current_listener = listener
	listener.make_current()

## Gets the current active listener.
## @return XedatsListener3D Current listener, or null.
func get_current_listener() -> XedatsListener3D:
	return _current_listener

## Plays an [AudioStream] at a world-space position using a pooled [XedatsPlayer3D].
## The player is automatically reclaimed when playback ends.
## For randomized multi-clip playback use [method play_audio_container_at_position] instead.
##
## @param stream The [AudioStream] resource to play.
## @param position World-space position where the sound originates.
## @param volume Linear volume scalar applied to the player (converted to dB internally). Defaults to [code]1.0[/code].
## @param category Audio category for volume grouping. Defaults to [code]"SFX"[/code].
## @return The [XedatsPlayer3D] used for playback; returned to the pool once playback ends.
func play_audio_at_position(stream: AudioStream, position: Vector3, volume: float = 1.0, category: String = "SFX") -> XedatsPlayer3D:
	var player: XedatsPlayer3D = create_player_3d(position)
	player.stream = stream
	player.volume_db = linear_to_db(volume)
	player.route_to_audio_category(category)
	player.play()
	return player

## Plays a stream selected from an [AudioArrayContainer] at a world-space position.
## Stream selection follows the container's [enum AudioArrayContainer.PlaybackMode]
## (sequential, random, or non-repeating random). Volume and pitch variations defined on
## the container are applied automatically.
##
## @param container The [AudioArrayContainer] resource to draw a stream from.
## @param position World-space position where the sound should originate.
## @param category Audio category for volume grouping. Defaults to [code]"SFX"[/code].
## @return The [XedatsPlayer3D] used for playback; returned to the pool once playback ends.
func play_audio_container_at_position(container: AudioArrayContainer, position: Vector3, category: String = "SFX") -> XedatsPlayer3D:
	var player: XedatsPlayer3D = create_player_3d(position)
	player.route_to_audio_category(category)
	player.play_random_from_container(container)
	return player

## Returns active 3D player routing snapshots for debugging and live inspection.
func get_active_player_bus_routes() -> Array[Dictionary]:
	var routes: Array[Dictionary] = []
	for player: XedatsPlayer3D in _active_players:
		if not is_instance_valid(player):
			continue
		var bus_name: String = String(player.bus)
		var bus_index: int = AudioServer.get_bus_index(bus_name)
		var send_target: String = ""
		if bus_index >= 0 and bus_name != "Master":
			send_target = String(AudioServer.get_bus_send(bus_index))

		routes.append({
			"player_name": String(player.name),
			"player_path": String(player.get_path()) if player.is_inside_tree() else "",
			"player_type": "3D",
			"category": String(player.audio_category),
			"bus": bus_name,
			"bus_exists": bus_index >= 0,
			"send": send_target,
			"effect_lane": BUILTIN_EFFECT_BUS_SENDS.has(bus_name) or bus_name.ends_with("Effects"),
			"playing": player.playing,
		})
	return routes

func _route_output(player: Node, normalized_category: String, use_effect_bus: bool, requested_bus: String) -> String:
	# 3D players keep their per-player effect bus; its send follows the category.
	if player is XedatsPlayer3D:
		return (player as XedatsPlayer3D)._route_to_effect_bus(
			normalized_category, use_effect_bus, requested_bus
		)
	return super._route_output(player, normalized_category, use_effect_bus, requested_bus)
