# Xedats — XenoLoaf's Dynamic Audio Tool System

Zero-dependency 3D/2D audio system plugin for Godot 4.7+ (verified on 4.7.2 and 4.8 stable).

## What this package contains

- `Core/` — audio subsystems (crossfade, events, state, containers)
- `Nodes/` — runtime nodes (singleton, players, listeners)
- `MIDI/` — MIDI parser, sequencer, effects (optional)
- `GLTF/` — glTF import bridge + profiles (optional)
- `GLTF_Docs/` — authoring guides and research references
- `Shared/` — shared module loader
- `editor/` — inspector plugins for distance bands, propagation, and MIDI note maps
- `Integrations/Xebug/` — optional Xebug provider adapter and command reference
- `xebug_provider.tres` — provider manifest discovered by Xebug 1.1.0+
- `Tests_GLTF/` — headless fixture tests for the GLTF import pipeline (optional)
- `Tests_Xebug/` — headless tests for the Xebug provider adapter (optional)
- `Getting_Started.md` — practical setup guide
- `Xedats.md` — comprehensive API reference

## Installation

### From a release ZIP

Download the release ZIP and copy `addons/xedats/` into your project. The Asset
Store/Library listing is pending; manual installation is the supported path for
1.1.0.

### Manual installation

Copy `addons/xedats/` into your project. Access the singleton from any script:

```gdscript
var audio: XedatsSingleton = XedatsSingleton.instance()
```

The singleton creates itself lazily and attaches to the scene tree — no autoload or project settings required.

## Testing

The 2D test scene is the release smoke test:

```bash
godot --headless --editor --path <project> --quit
godot --headless --path <project> res://addons/xedats/Tests_2D/xedats_2d_test.tscn
```

## Usage

| Resource | Contents |
|----------|----------|
| **[Getting_Started.md](Getting_Started.md)** | Practical setup with common audio patterns |
| **[Xedats.md](Xedats.md)** | Full API reference |

## Plugin

Enable **Xedats Distance Band Editor** in `Project Settings → Plugins` to use the inspector previews and Propagation Baker dock.

## Xebug Integration

Xebug 1.1.0+ discovers `xebug_provider.tres` at the addon root and activates the
adapter only when a `XebugConsole` instance exists. Xedats never instantiates
Xebug, and the adapter has no static Xebug type references, so the core addon
still compiles and runs when Xebug is absent.

See [Integrations/Xebug/README.md](Integrations/Xebug/README.md) for the command
reference and migration from the deprecated `XedatsConsoleModule` package.

## Optional Components

| Component | Path | Removal |
|-----------|------|---------|
| MIDI module | `addons/xedats/MIDI/` | Delete the folder; editor MIDI tools are gated |
| GLTF module | `addons/xedats/GLTF/` | Delete the folder; editor GLTF tools are gated |
| GLTF tests | `addons/xedats/Tests_GLTF/` | Delete with the GLTF module |
| 2D tests | `addons/xedats/Tests_2D/` | Delete if not validating 2D audio |
| Xebug provider | `addons/xedats/xebug_provider.tres`, `addons/xedats/Integrations/Xebug/` | Delete both |
| Xebug provider tests | `addons/xedats/Tests_Xebug/` | Delete the folder |

## License

MIT — see [LICENSE](LICENSE). Xedats glTF audio extensions use the `XEDATS_` vendor prefix and are original implementations.
