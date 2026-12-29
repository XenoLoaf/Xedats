# Xedats — XenoLoaf's Dynamic Audio Tool System

[![Godot](https://img.shields.io/badge/Godot-4.7%E2%80%934.8-478cbf?logo=godot-engine&logoColor=white)](https://godotengine.org/)
[![License](https://img.shields.io/badge/license-MIT-green)](./LICENSE)

**Xedats** (**Xe**noLoaf's **D**ynamic **A**udio **T**ool **S**ystem) is a standalone, zero-dependency 3D/2D audio system plugin for Godot 4.7+. It provides object pooling, spatial audio, named event dispatch, bus routing, audio persistence, crossfading, MIDI playback, and a glTF audio import bridge — no autoloads, no external packages required.

## Compatibility

| Xedats | Godot |
|--------|-------|
| 1.1.0 | 4.7+ (verified on 4.7.2 and 4.8 stable) |

---

## Features

- **Object pooling** — pre-allocated 3D and 2D audio player pools with configurable size limits
- **Spatial 3D audio** — doppler effects, per-player occlusion with raycast filtering, distance band profiles
- **2D audio** — UI and non-positional playback with the same pool/bus/event system as 3D
- **Audio event system** — register named events (`player_footstep_grass`, `door_open`, etc.) and trigger them from anywhere
- **Bus routing** — category-based routing (SFX, Music, VoiceLines, Ambient, Master) with runtime hot-swap helpers
- **Crossfading** — duck-typed crossfade between any node with `set_volume_linear_normalized()`, with quad/cubic/expo/sine easing
- **MIDI playback** — parse `.mid` files (SMF 0/1), map notes to audio events, hardware MIDI input bridge, stinger/layering/gate effects
- **glTF audio import (beta)** — `GLTFDocumentExtension` bridge for `XEDATS_audio_emitter` and `XEDATS_audio_material` metadata
- **Audio persistence** — save/load category volumes, mute states, and master volume to disk
- **Performance monitoring** — pool stats, active player counts, peak tracking, capacity usage percentage
- **Zero dependencies** — no AutoloadManager, no Xebug, no external packages. `XedatsSingleton.instance()` bootstraps everything on first access.

---

## Installation

1. Download the release ZIP (or clone the repository) and copy `addons/xedats/` into your project. The Godot Asset Store/Library listing is pending; manual installation is the supported path for 1.1.0.
2. Access the singleton from any script:

```gdscript
var audio: XedatsSingleton = XedatsSingleton.instance()
```

The singleton creates itself lazily and attaches to the scene tree root — no autoload or project settings required.

---

## Quick Start

```gdscript
var audio := XedatsSingleton.instance()

# Play a 3D sound at position
var player: XedatsPlayer3D = audio.create_player_3d(global_position)
player.stream = preload("res://audio/explosion.ogg")
player.audio_category = "SFX"
player.play()

# Play a 2D UI sound
var ui_player: XedatsPlayer2D = audio.create_player_2d(Vector2.ZERO)
ui_player.stream = preload("res://audio/click.ogg")
ui_player.play()

# Use the event system with a single clip
var jump_audio := AudioArrayContainer.new()
jump_audio.StreamContainer = [preload("res://audio/jump.ogg")]
audio.get_event_system().register_event("player_jump", jump_audio, 0.8, 1.0, "SFX")
audio.trigger_audio_event("player_jump", global_position)
```

Full API reference: **[addons/xedats/Xedats.md](addons/xedats/Xedats.md)**  
Getting started guide: **[addons/xedats/Getting_Started.md](addons/xedats/Getting_Started.md)**

---

## 2D-only package

The full add-on remains the default. For a 2D game, run `bash profiles/2d/build.sh` from a Linux repository checkout with GNU utilities, jq and zip. Extract `dist/Xedats-2D.zip` at the project root into a clean `res://addons/xedats/` directory. Keep a backup of any project content before switching packages.

Both builds share `Nodes/XedatsAudioCore.gd`. The full singleton provides the typed 3D API. The 2D build substitutes a small entry point and omits spatial scripts, MIDI, glTF, Xebug and editor panels. Removing spatial scripts by hand from the full package breaks its typed references.

Event registration defaults to 3D. Pass `false` as the final argument to `register_event` for 2D. Registration for an unavailable dimension returns `false` and preserves any existing event. Dispatch stays in the requested dimension. See the [2D example](profiles/2d/README.md) and [profile tests](tests/README.md).

## MIDI routing

Set `MidiSequencer.is_2d` or `XedatsMIDIInput.is_2d` to match the named event. The default is 3D. Both senders skip playback when the selected dimension is unavailable or the event belongs to the other dimension. Direct clips take priority over named events. The live input signal still reports received notes even when playback is skipped.

### MIDI Learn

Use `MidiLivePerformanceController` to capture a fader or a note. The first matching message stores the mapping. Subsequent messages use it. Unrelated message types continue through the normal handlers. Use `stop_learn()` to cancel.

```gdscript
func learn_fader(live: MidiLivePerformanceController) -> void:
    live.set_learn_cc_mode(true)
    live.set_learn_target("Music", MidiLivePerformanceController.LearnTargetType.CATEGORY_VOLUME)
    live.start_learn()

func learn_note(live: MidiLivePerformanceController) -> void:
    live.set_learn_cc_mode(false)
    live.set_learn_target("drums.hit", MidiLivePerformanceController.LearnTargetType.EVENT_TRIGGER)
    live.start_learn()
```

For note capture, assign a `MidiNoteMap` first. A positive-velocity note-on updates that resource, including any other users of the same map. The `learned` signal confirms the mapping was stored. Register the named event in the matching audio dimension before playback. The channel reported by `learned` identifies the input that was captured. Bindings remain keyed by controller number or pitch. Set `channel_filter` to restrict the input channel.

`learn_failed(reason)` disarms capture and preserves existing bindings. Reasons include `empty_target`, `mode_mismatch`, `missing_note_map`, `unsupported_target` and `container_override`. The last means a direct clip would take precedence on that key and channel. Bus-effect learning remains unsupported. See the [Learn tests](tests/README.md).

### Sequencer note lifetime

Each channel has its own sustain pedal (CC 64). Repeated presses of a key release in the order they were pressed. Pedal-up emits deferred `note_released` signals with the original key-off velocity and duration. A note-on with velocity zero is a release.

By default samples may finish after key-off. Set `MidiSoundDesignTimeline.stop_on_note_off` to stop the corresponding voice on release, including deferred release after sustain. Explicit stop, restart, seek, loop wrap and leaving the tree return the sequencer's remaining voices to the pool. Seeking restores program and pedal state without replaying earlier attacks. Released one-shot samples may finish at the natural end of a sequence.

### Sequencer timing

The MIDI reader uses pulses per quarter note (PPQN). It returns `ERR_UNAVAILABLE` for SMPTE frame-based timing. Before the first tempo event the clock runs at 120 BPM. A positive `tempo_override` sets a fixed BPM. Playback and seeking build a tempo map from all tracks. After editing tempo events or division in place, seek or restart to refresh the map.

Events dispatch by tick, then track index, then position in the track. The last tempo event at a given tick sets the tempo from that point forward. Playback retains fractional ticks between frames. `seek_to_seconds()` keeps the fractional position while `seconds_to_ticks()` returns whole ticks.

After a stall, the sequencer processes up to 64 loop wraps per frame and skips any further whole cycles to resume at the correct point in the last cycle. See the [timing tests](tests/README.md).

### Beats, bars and musical cues

`MidiSequencer` emits `beat` followed by `bar` on a downbeat, before MIDI events at the same tick. Both counts start at 1 on the first playback update and restart on each loop. Seeking skips earlier boundaries and resumes at the next beat. A signature change starts a new bar even when the preceding measure was incomplete. The default is 4/4. A beat follows the written denominator, so 6/8 has six eighth-note beats. Denominators above 128 are ignored.

Set `MidiStinger.main_sequencer` and `note_map`, then call `queue_stinger(definition)`. The default cue waits for a downbeat. Set `definition.wait_for_bar = false` for immediate playback. A cue inherits the main sequence's 2D or 3D mode and resumes the sequence only if it paused it. The configured stinger category controls both routing and volume ducking.

Call `gate.set_sequencer(seq)` to make `MidiRhythmGate` follow the sequence's fractional beat position, including seeks and tempo overrides. The pattern starts at index zero and scales the existing bus gain. Call `gate.set_sequencer(null)` to use its independent BPM clock. See the [synchronization tests](tests/README.md).

### MIDI controller automation

Assign a sequence and bindings to `MidiParameterAutomationLane`, then call `play()`. The lane indexes controller changes at playback start. Restart after editing the event list. Standalone playback uses the lane's BPM and retains fractional ticks. Use `sync_to_sequencer(seq)` to follow a sequencer in quarter notes, even when the files have different tick resolutions. Call `unsync()` to continue from the current position at the lane's BPM.

Normal playback delivers changes by tick, track and event order. On a seek the lane applies the latest matching change per binding at the destination. Before the first change, it restores the previous category or bus volume if the lane still owns the last value. Generic signal bindings emit nothing when no earlier value exists. Explicit stop leaves the final mix in place.

Each source loop completes the previous cycle's changes and starts the lane again. A shorter lane waits for the source to wrap. The lane stops when the source finishes or is freed. See the [automation tests](tests/README.md).

### Progressive music layering

Assign `MidiLayerDefinition` resources to `MidiProgressiveLayering.layers`. Call `play()` to start all valid sequences together, then use `set_intensity()` to control which layers are audible. Muted layers keep advancing. The controller skips missing definitions and sequences without playable timing data. Call `play()` again to rebuild the mapping after replacing or reordering layers.

A layer fades in when intensity reaches its threshold. The fade runs from zero to the configured linear gain over `fade_duration` seconds. For example, a layer with gain 0.5 and a one-second fade reaches 0.25 after half a second. Zero duration switches immediately. Reversing a fade preserves its progress.

Changes to `MidiSequencer.volume_scale` also affect held notes and unfinished one-shot samples owned by that sequencer. Each voice retains its velocity and note-map gain. Previously returned players are unaffected. Layers use 3D when available and 2D in a 2D-only installation with MIDI added. Set a positive `bpm` for a shared tempo override or leave it at zero to follow each sequence's tempo map. See the [layering checks](tests/README.md).

### MIDI Director crossfades

Add `MidiDirector` to the scene tree and register each named sequencer with `add_phase()`. Use `set_phase("combat", 0.5)` to crossfade over half a second. A request during a fade starts at the current gain of every participating sequencer. Returning to a still-playing phase preserves its notes and playback position.

Only a completed transition emits `transition_completed`. A zero-duration switch completes before `set_phase()` returns. An invalid destination leaves the current fade running. Removing the destination cancels the mix and clears the active phase. Removing an outgoing phase lets the destination finish fading in. Use `stop_all()` to cancel the transition and silence all registered sequencers. See the [Director tests](tests/README.md).

## Piano roll editing

Inspect a `MidiNoteMap` and choose **Open Piano Roll Editor**. Submit a name to edit an event or submit a blank name to remove just the event. Drag to paint the starting event across adjacent keys. These operations preserve direct audio containers, which still take playback priority. Right-click to clear both the event and container for a note or selected range. Pitch offsets and volume scales are preserved.

Opening the same map again focuses its existing window. Separate maps have independent windows, including unsaved maps. If a note’s event changes elsewhere while you edit it, the older draft is discarded. Changes to other notes leave the draft intact. Disabling Xedats closes the piano rolls opened by its inspector.

Click and release on the same key to edit. Shift-click extends a range from the selection anchor. Ctrl-click toggles individual keys. Neither modifier starts painting. Press Escape, leave the window’s focus or release outside the visible rows to cancel a drag. When a key has both a direct clip and an event, the row and hover status show the clip first and name the event it overrides.

Use Godot’s editor Undo and Redo commands for committed changes, even after closing the piano roll. Each range edit is one action. Save the resource or its containing scene to persist changes on disk.

## MIDI Manager in the editor

Open MIDI Manager in the bottom panel to scan devices on Linux, macOS or Windows. On Web, press Refresh to request MIDI access and press it again after granting permission to update the list. Availability depends on the engine build and browser. Unsupported platforms disable the controls.

Refresh restarts a desktop driver opened by the panel. If Godot already lists connected devices, the panel only reads that list. Rescan from the original tool first. An external driver with zero devices cannot be identified by its device list. The monitor pauses when hidden and leaves MIDI events available to other tools. Removing the panel releases inputs it opened.

## MIDI device ownership

Runtime `XedatsMIDIInput` and `MidiLivePerformanceController` nodes share one driver. The last listener to close or exit releases a driver opened by Xedats. If Godot already lists connected inputs, Xedats leaves those connections open. Godot cannot distinguish an externally opened driver with no connected devices from a closed driver by device list alone. Coordinate other direct OS calls separately.

Automatic listeners open when enabled on entry or first enabled later. Disabling pauses input while retaining the connection. Call `close_midi()` to release it. Re-enabling after an explicit close requires `open_midi()` until the next automatic scene entry. With `auto_open = false`, call `open_midi()` on each entry. Each acquisition emits `midi_opened`, including when no devices are detected. Sharing the driver leaves viewport event handling unchanged.

## MIDI file loading

Use `MidiSequence.load_from_file(path)` for a file or `load_from_buffer(bytes)` for MIDI already in memory. Both accept format 0 and 1 with ticks per quarter note. Check for `OK` before switching playback. A failed load leaves the previous sequence intact. Unsupported formats and SMPTE timing return `ERR_UNAVAILABLE`. Truncated chunks and malformed event payloads return `ERR_FILE_CORRUPT`.

Buffer loading uses no temporary file. File loading reads one track chunk at a time. Track names are available through `track.track_name` and `MidiEventType.TRACK_NAME`.

## Optional Components

The editor waits two frames before registering optional features. Disabling Xedats cancels pending startup. When re-enabled, the plugin checks the MIDI and glTF source files again. If you restore a missing module, let Godot finish importing its files and re-enable Xedats to restore the controls.

The following table describes the full package.

| Component | Location | Purpose | Removable? |
|-----------|----------|---------|------------|
| **Editor plugin** | `addons/xedats/editor/` | Inspector preview for distance band profiles, propagation profile baker dock | Yes — editor-only, not needed at runtime |
| **Xebug provider** | `addons/xedats/xebug_provider.tres`, `addons/xedats/Integrations/Xebug/` | Built-in `xedats.*` console commands. Activates only when [Xebug](https://github.com/XenoLoaf/Xebug) 1.1.0+ is present; Xedats never instantiates it. | Yes — delete the manifest and integration folder |
| **Console module (deprecated)** | `packages/XedatsConsoleModule/` | Legacy manual bridge. `xd.*` commands are obsolete and the bare `audio` command is superseded. Kept for source compatibility only. | Yes — do not use in new projects |
| **Project overlay** | `packages/XedatsProjectOverlay/` | Project-owned data catalog and XE2–XE6 modules: events, cues, voice budget, buses, effects, providers, scheduler, adaptive music, dialogue, data packs, doctor, and reload. Copy `xedats_ext/` into the project root; never edit the core. | Yes — separate optional package |
| **GLTF module** | `addons/xedats/GLTF/` | `GLTFDocumentExtension` bridge for importing audio metadata from glTF files | Yes — delete the folder; editor GLTF tools are gated |
| **GLTF Tests** | `addons/xedats/Tests_GLTF/` | Headless fixture tests for the glTF import pipeline (25+ fixtures) | Yes — delete with the GLTF module |
| **2D Tests** | `addons/xedats/Tests_2D/` | Headless 2D pool, listener, and event-dispatch tests | Yes — delete if not validating 2D audio |
| **GLTF Docs** | `addons/xedats/GLTF_Docs/` | Authoring guides and research references for the glTF audio module | Yes — documentation only |
| **MIDI module** | `addons/xedats/MIDI/` | MIDI parser, sequencer, note map, hardware input, stinger/layering/gate effects | Yes — delete the `MIDI/` folder; editor MIDI tools are gated |
| **Xebug companion modules** | `xebug-modules` branch | Pool monitor, bus inspector, event monitor, runtime validator for [Xebug](https://github.com/XenoLoaf/Xebug) | Yes — separate branch, not on `main` |

### Enabling the Editor Plugin

1. Ensure `addons/xedats/plugin.cfg` exists in your project.
2. Go to **Project Settings → Plugins** and enable **Xedats — Dynamic Audio Tool System**.
3. The Propagation Baker dock appears in the right panel (drag to reposition).

### Editing propagation profiles

The Propagation Baker shows an unsaved changes message while your form differs from the loaded profile. Use **Save Profile** or **Discard Changes** before switching profiles, refreshing, browsing directories, creating another profile or deleting. Discard restores the loaded values or closes a new draft. Save before disabling Xedats or closing the editor. Drafts live only in the dock.

Saving keeps the selected filename even if the internal ID differs, as it can for region fallbacks. Changing the ID saves a copy and leaves the original in place. The Baker refuses to overwrite another existing profile. If you type a directory, press **Refresh** to load it before editing.

The Baker checks the selection and compares the file contents with the loaded version before overwriting or deleting. If another editor changes or removes the file, your draft stays open. To keep your work, enter a new, unused ID and save a copy. To load the disk version, discard any edits, press **Refresh** and select the profile again.

**Delete** shows the full path and requires confirmation. Confirming permanently removes the file. The Baker rechecks the target at confirmation time. These checks do not lock files against simultaneous writes.

### Enabling the Xebug Integration (built-in)

The integration is included in `addons/xedats/`; no package copying or autoload is required.

1. Install Xebug 1.1.0+ under `res://addons/` (current release: `res://addons/xebug/`).
2. Create the console from your project when you want it:
```gdscript
var console: Node = XebugConsole.instance()
```
3. Xebug scans `res://addons/*/xebug_provider.tres` during console initialization. The Xedats manifest registers the `xedats.*` commands only when Xebug is present.
4. Run `providers` in the console and confirm `Xedats` is listed.

Xedats does not call `XebugConsole.instance()` itself and does not require Xebug to compile or run. See `addons/xedats/Integrations/Xebug/README.md` for the command reference and migration notes.

The old `packages/XedatsConsoleModule/` package is deprecated. Its `xd.*` commands are obsolete (the backing `XedatsDebugTool` no longer exists) and the bare `audio` command is superseded by `xedats.*`. Do not instantiate it in new projects.

### Enabling the Project Overlay

1. Copy `packages/XedatsProjectOverlay/xedats_ext/` into the project root as `res://xedats_ext/`.
2. Edit `events.json`, `cues.json`, `profile.json`, optional XE3–XE6 data files, provider descriptors, and `packs` in `xedats_ext.json`.
3. Call the boot once after the Xedats singleton is ready:
```gdscript
var result: Dictionary = XedatsExtBoot.install("res://xedats_ext")
if not bool(result.get("ok", false)):
    push_error(result.get("message", ""))
```
The overlay registers events and creates only the project-owned buses it declares.
See `packages/XedatsProjectOverlay/README.md` for schemas and teardown.

Validate the data headlessly:

```bash
godot --headless --path <project> --script res://xedats_ext/doctor.gd
```

For live tuning, `boot.reload()` stops overlay-owned playbacks and re-installs
from the same root.

Xebug companion modules (pool monitor, bus inspector, event monitor, runtime validator) are available on the **[`xebug-modules`](../../tree/xebug-modules)** branch.

### Enabling glTF Audio Import

1. Ensure `addons/xedats/GLTF/` and `addons/xedats/GLTF/Profiles/` are present.
2. Enable plugin: `res://addons/xedats/plugin.cfg` in **Project Settings → Plugins**.
3. See **[GLTF_Docs/Setup_GLTF_Audio_Surfaces.md](addons/xedats/GLTF_Docs/Setup_GLTF_Audio_Surfaces.md)** for full authoring guidance.
4. The `Tests_GLTF/` folder contains fixture-based import validation tests — safe to omit in shipped builds.

---

## Project Bundle

~~A pre-bundled setup with the wider XenoLoaf Tool Suite (Xedats + Xebug + AutoloadManager) pre-wired together is planned.~~ *Work in progress — not yet available.*

---

## Repository Layout

```
Xedats-Standalone/
├── addons/
│   └── xedats/                  ← standalone runtime plugin
│       ├── Core/                ← audio subsystems (crossfade, events, state, containers)
│       ├── Nodes/               ← runtime nodes (singleton, players, listeners)
│       ├── MIDI/                ← MIDI parser, sequencer, effects (optional)
│       ├── GLTF/                ← glTF import bridge + profiles (optional)
│       ├── editor/              ← inspector plugins (optional)
│       ├── Xedats.md            ← comprehensive API reference
│       └── Getting_Started.md   ← practical usage guide
├── packages/
│   ├── XedatsConsoleModule/     ← deprecated console command bridge
│   └── XedatsProjectOverlay/    ← optional project-owned data overlay
├── .gitattributes
├── .gitignore
├── LICENSE
└── README.md
```

---

## Testing

Run the same smoke checks as GitHub Actions from a fresh checkout with Python 3
and Godot 4.7+ on your `PATH`.

```sh
python test-environment/run_headless.py
```

Pass `--godot /path/to/godot` to select an engine executable. On Windows, use the
console executable. The runner creates a temporary project for the 2D, Xebug
provider, glTF fixture, and overlay doctor checks and prints its path.

The 2D test scene runs headlessly in a project that contains `addons/xedats/`:

```bash
godot --headless --editor --path <project> --quit
godot --headless --path <project> res://addons/xedats/Tests_2D/xedats_2d_test.tscn
```

The 2D suite is the release smoke test (9 assertions). The glTF fixture tests and
Xebug provider tests require their optional modules and fixtures; see
`addons/xedats/Tests_GLTF/` and `addons/xedats/Tests_Xebug/`.

## Documentation

| Document | Contents |
|----------|----------|
| **[Xedats.md](addons/xedats/Xedats.md)** | Full API reference: buses, events, crossfading, MIDI, glTF, best practices |
| **[Getting_Started.md](addons/xedats/Getting_Started.md)** | Practical setup guide with common object/interaction audio patterns |
| **[GLTF_Docs/](addons/xedats/GLTF_Docs/)** | glTF audio authoring, spatial audio research, implementation plan |
| **[CHANGELOG.md](CHANGELOG.md)** | Release history and compatibility notes |
| **[THIRDPARTY_NOTICES.md](THIRDPARTY_NOTICES.md)** | Third-party dependency declarations |

---

## License

MIT — see [LICENSE](./LICENSE).

Xedats glTF audio extensions use the `XEDATS_` vendor prefix and are original implementations. They are not implementations of any Khronos or OMI specification. See [THIRDPARTY_NOTICES.md](THIRDPARTY_NOTICES.md) for details.
