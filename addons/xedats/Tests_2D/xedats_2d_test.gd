extends Node

## Headless tests for the 2D audio module.
##
## Run from a project containing [code]addons/xedats[/code]:
## [codeblock]
## godot --headless --editor --path <project> --quit
## godot --headless --path <project> \
##   res://addons/xedats/Tests_2D/xedats_2d_test.tscn
## [/codeblock]
##
## This folder is optional. Delete it together with the 2D player/listener
## scripts if the project does not use 2D audio.

var _passed: int = 0
var _failed: int = 0
var _voices_3d: int = 0


func _count_voice(node: Node) -> void:
	if node is AudioStreamPlayer3D:
		_voices_3d += 1


func _ready() -> void:
	get_tree().node_added.connect(_count_voice)
	await get_tree().process_frame
	var xedats: XedatsSingleton = XedatsSingleton.instance()
	_check(XedatsModuleLoader.is_2d_available(), "module loader reports 2D available")

	var pool: Dictionary = xedats.get_pool_stats()
	_check(int(pool.get("total_2d", 0)) > 0, "2D pool initialized: %s" % str(pool))

	var args: PackedStringArray = OS.get_cmdline_user_args()
	if args.has("--profile-2d") or args.has("--profile-dual"):
		_check(not XedatsModuleLoader.is_gltf_available(), "glTF module omitted")
		_check(not XedatsModuleLoader.is_midi_available(), "MIDI module omitted")
	if args.has("--profile-2d"):
		_check(not XedatsModuleLoader.is_3d_available(), "3D provider absent")
		_check(xedats.create_player_3d() == null and xedats.create_listener_3d() == null, "spatial factories decline requests")
		_check(xedats.get_active_player_bus_routes().is_empty(), "no spatial routes")
		_check(xedats.get_current_listener() == null, "no spatial listener")
		_check(int(pool.get("total", -1)) == 0, "no 3D voices allocated")
	elif args.has("--profile-dual") or args.has("--profile-full"):
		_check(int(pool.get("total", 0)) > 0, "3D pool still initialized")

	var player: Node = xedats.create_player_2d(Vector2(10.0, 20.0))
	_check(player != null, "create_player_2d returns a player")
	_check(player is XedatsPlayer2D, "created player is XedatsPlayer2D")

	var listener: Node = xedats.create_listener_2d(Vector2.ZERO)
	_check(listener != null, "create_listener_2d returns a listener")
	_check(listener is XedatsListener2D, "created listener is XedatsListener2D")

	if player != null and player.has_method("stop"):
		player.call("stop")
		xedats.return_player_2d_to_pool(player)

	var stream: AudioStreamWAV = AudioStreamWAV.new()
	stream.format = AudioStreamWAV.FORMAT_16_BITS
	stream.mix_rate = 44100
	stream.stereo = false
	stream.data = PackedByteArray()
	stream.data.resize(4410)
	var container: AudioArrayContainer = AudioArrayContainer.new()
	container.StreamContainer = [stream]
	var event_system: AudioEventSystem = xedats.get_event_system()
	_check(event_system != null, "AudioEventSystem is available")
	if event_system != null:
		if args.has("--profile-2d"):
			var accepted: bool = event_system.register_event("test.3d", container, 1.0, 1.0, "SFX", true)
			_check(not accepted and event_system.get_event("test.3d") == null, "unavailable 3D event rejected")
			if accepted:
				event_system.unregister_event("test.3d")
		elif args.has("--profile-full") or args.has("--profile-dual"):
			_check(event_system.register_event("test.3d", container, 1.0, 1.0, "SFX", true), "3D registration supported")
			event_system.unregister_event("test.3d")
			_check(_voices_3d > 0, "observed 3D pool creation")
		event_system.register_event("test.2d", container, 1.0, 1.0, "SFX", false)
		if args.has("--profile-2d"):
			var original: AudioEventSystem.AudioEvent = event_system.get_event("test.2d")
			var replaced: bool = event_system.register_event("test.2d", container, 1.0, 1.0, "SFX", true)
			_check(not replaced and event_system.get_event("test.2d") == original, "failed update preserves 2D event")
		var event_player: Node = xedats.trigger_audio_event("test.2d", Vector3(5.0, 6.0, 99.0))
		_check(event_player != null, "2D event created a player")
		_check(event_player is XedatsPlayer2D, "2D event player is XedatsPlayer2D")
		if args.has("--profile-2d") or args.has("--profile-dual") or args.has("--profile-full"):
			_check(event_player is XedatsPlayer2D and event_player.global_position == Vector2(5.0, 6.0), "2D playback uses XY")
		if event_player != null and event_player.has_method("stop"):
			event_player.call("stop")
			xedats.return_player_2d_to_pool(event_player)
		event_system.unregister_event("test.2d")

	get_tree().node_added.disconnect(_count_voice)
	if args.has("--profile-2d"):
		_check(xedats.get_pool_stats().get("active_2d") == 0, "all 2D voices returned")
		var health: Dictionary = xedats.get_system_health()
		_check(not str(health["warnings"]).contains("3D"), "no missing spatial provider warnings")
		_check(xedats.get_performance_metrics()["total_players"] == 0, "metrics report no spatial players")
		_check(_voices_3d == 0 and xedats.get_pool_stats().get("total", -1) == 0, "no 3D voices through playback")

	if listener != null:
		listener.queue_free()

	print("=== 2D Audio: %d passed, %d failed ===" % [_passed, _failed])
	if _failed > 0:
		get_tree().quit(1)
		return
	get_tree().quit(0)


## Records a pass or failure.
func _check(condition: bool, message: String) -> void:
	if condition:
		_passed += 1
		print("  PASS: %s" % message)
	else:
		_failed += 1
		printerr("  FAIL: %s" % message)
