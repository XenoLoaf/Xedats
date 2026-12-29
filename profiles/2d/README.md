# Xedats 2D

Install this folder as `res://addons/xedats/` in Godot 4.7.2 or later. Use a clean folder. Mixing this package with files from the full distribution can advertise unavailable modules. Keep project content outside the add-on.

The singleton starts on first access. No autoload or external console is required. Register named events with the final argument set to `false` for 2D. The event position uses X and Y.

```gdscript
func play_click(clips: AudioArrayContainer, point: Vector2) -> void:
    var audio: XedatsSingleton = XedatsSingleton.instance()
    var events: AudioEventSystem = audio.get_event_system()
    if events.get_event("ui.click") == null:
        events.register_event("ui.click", clips, 1.0, 1.0, "SFX", false)
    audio.trigger_audio_event("ui.click", Vector3(point.x, point.y, 0.0))
```

This build has no 3D player or listener, MIDI, glTF, Xebug integration or editor panels. Spatial factories return null. Spatial event registration returns false. Choose the full package for code that names the 3D classes. The editor entry point remains available for Godot plugin discovery.

After importing, run `godot --headless res://addons/xedats/Tests_2D/xedats_2d_test.tscn -- --profile-2d` from the project root.
