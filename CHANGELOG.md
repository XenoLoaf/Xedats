# Changelog

All notable changes to Xedats are documented here. The format follows
[Keep a Changelog](https://keepachangelog.com/en/1.1.0/), and the project uses
[Semantic Versioning](https://semver.org/).

## [1.1.0] - 2026-12-08

### Added

- XE0–XE6 project overlay: events, cues, voice budget, buses, effects, providers,
  scheduler, adaptive music, dialogue, data packs, doctor, and reload.
- glTF audio import bridge (beta) for `XEDATS_audio_emitter` and
  `XEDATS_audio_material` metadata, with headless fixture tests.
- MIDI playback: SMF 0/1 parser, sequencer, note map, hardware input bridge, and
  stinger/layering/gate effects.
- Xebug provider integration (`xedats.*` commands) and optional companion
  modules.
- Distance band profiles, propagation baker editor tools, and 2D/3D player pools.
- Headless 2D, glTF, and Xebug provider test scenes.

### Changed

- Restructured the package to `addons/xedats/` for the Asset Store layout.
- Hardened optional integrations so the core compiles and runs without Xebug,
  MIDI, or glTF modules.
- Godot 4.7 compile parity and pooling/routing/MIDI dispatch fixes.
- README now documents the release ZIP install and the tested compatibility.

### Fixed

- Pooling, bus routing, MIDI dispatch, and Godot 4.7 compile issues.
- Path references after the `addons/xedats/` restructure.

### Removed

- `MidiVisualizer` companion package (moved to the `MIDI_Visualizer` branch).

### Compatibility

- Godot 4.7+ (verified on 4.7.2).
- MIT licensed. Optional modules can be removed without touching the core.

## [0.1.0-core] - 2026-08-05

Initial core tag: singleton, player pools, events, buses, and crossfades.

[1.1.0]: https://github.com/XenoLoaf/Xedats/compare/v0.1.0-core...v1.1.0
