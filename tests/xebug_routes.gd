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
	var provider: Script = load("res://addons/xedats/Integrations/Xebug/xedats_xebug_provider.gd")
	if provider == null or not provider.can_instantiate():
		printerr("FAIL: provider could not load in ", profile)
		quit(1)
		return
	var bridge: RefCounted = provider.new()
	var audio: XedatsSingleton = XedatsSingleton.instance()
	await process_frame
	var expected_2d: int = 0 if profile == "3d" else 2
	var expected_3d: int = 0 if profile == "2d" else 1
	for index: int in expected_2d:
		audio.create_player_2d(Vector2(index, index))
	if expected_3d > 0:
		audio.create_player_3d(Vector3.ONE)
	var result: Dictionary = bridge.call("_cmd_players", PackedStringArray())
	_check(result.ok and result.players.size() == expected_2d + expected_3d, "combined route count")
	_check(result.routes.size() == expected_3d and result.routes == audio.get_active_player_bus_routes(), "3D routes")
	_check(result.routes_2d.size() == expected_2d and result.routes_2d == audio.get_active_player_bus_routes_2d(), "2D routes")
	for route: Dictionary in result.routes + result.routes_2d:
		var inspected: Dictionary = bridge.call("_cmd_player_inspect", PackedStringArray([route.player_path]))
		_check(inspected.ok and inspected.player.path == route.player_path and inspected.player.player_type == route.player_type, "inspect " + route.player_path)
	var derived_script: GDScript = GDScript.new()
	derived_script.source_code = "extends XedatsPlayer3D" if profile == "3d" else "extends XedatsPlayer2D"
	var loaded: bool = derived_script.reload() == OK
	_check(loaded, "derived script loads")
	if loaded:
		var derived: Node = derived_script.new()
		root.add_child(derived)
		var route: Dictionary = {"player_path": String(derived.get_path())}
		_check(bridge.call("_resolve_player_from_route", route) == derived, "recognize derived player")
		derived.free()
	var unrelated: Node = AudioStreamPlayer2D.new()
	root.add_child(unrelated)
	var stale: Dictionary = {"player_path": String(unrelated.get_path())}
	_check(bridge.call("_resolve_player_from_route", stale) == null, "reject unrelated audio node")
	unrelated.free()
	_check(bridge.call("_resolve_player_from_route", stale) == null, "reject stale route")
	print("Xebug routes ", profile, ": ", _checks, " checks, ", _failed, " failures")
	quit(_failed)
