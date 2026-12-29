# Xedats audio profiles

From a Linux repository checkout, use the Godot wrapper, Bash, GNU utilities, rsync, jq, zip and unzip.

Set `GODOT_BIN` to select an engine explicitly. For example, run the full profile checks on Godot 4.8 stable with `GODOT_BIN=/path/to/Godot_v4.8-stable_mono_linux.x86_64 bash tests/check_routes.sh midi-all`. All shell runners default to `godot` when `GODOT_BIN` is unset.

```bash
bash tests/check_3d_loader.sh
bash tests/check_audio_profiles.sh
bash tests/check_xebug_routes.sh
```

The loader test checks all four combinations of the 3D player and listener scripts. The other runners create fresh projects and accept individual profile names, for example `bash tests/check_audio_profiles.sh 2d`. Both 2D cases build and extract [the distribution](../profiles/2d/README.md). No prototype patches are needed.

| Audio profile | Installation | Checks |
|---|---|---|
| full | Complete add-on | 13 |
| dual | Both dimensions without MIDI, glTF, editor panels or Xebug | 15 |
| 2d | Extracted archive with 16 2D players and zero 3D players | 23 |

The audio runner checks the import log for script errors and requires a passing scene summary. The 2D archive exercises playback, listener creation, cleanup, unavailable spatial factories and failed 3D registration without overwriting an existing event. Running the scene without profile flags retains the nine smoke checks. Headless tests cannot assess audible output.

The Xebug runner covers full, 3d and 2d installations with 10, 8 and 9 checks respectively. It adds the provider to the extracted 2D package only in scratch. No console installation is required. Tests cover route counts and player inspection by path, including derived scripts, stale paths and unrelated nodes.

## MIDI routes

Run `bash tests/check_midi_routes.sh` for full, 3d and 2d installations, or pass one profile as an argument. The runner adds MIDI to the extracted 2D package only in scratch. Synthetic note-on messages exercise the sequencer and live input with device opening disabled. Tests check positions, playing state, player counts, live signals and sequencer bookkeeping. Expected totals are 46 full, 30 3D and 30 2D checks.

Set `is_2d` on the sequencer or input to match the registered event. Unsupported dimensions and opposite-dimension events produce no voice. Live input still emits `note_triggered`. Sequencers only track notes and emit `note_dispatched` after creating a player. Missing event names on available routes retain the normal error diagnostic.

## glTF shutdown regression

From a freshly imported full project run the fixture scene and inspect the entire log, including shutdown.

```bash
godot --headless --quit-after 600 res://addons/xedats/Tests_GLTF/GLTF/xedats_gltf_fixture_runner.tscn
```

Require exit zero and the successful fixture summary. The unavailable-singleton fixture deliberately warns about local fallback. Script errors, leaked ObjectDB instances or resources still in use indicate a failure even after a passing summary. Use `--verbose` to identify held resources. The runner stops the pooled players before freeing the singleton and allows up to one second after teardown for the fixture WAVs and fallback playback to be released.

## Sequencer note lifecycle

Run `bash tests/check_routes.sh lifecycle` from the repository root. Pass `full`, `3d` or `2d` to select one profile. This runs 48 checks in the full package and 24 in each single-dimension installation. The 2D installation receives the optional MIDI folder only in scratch.

The tests use synthetic notes, an in-memory WAV and simulated player completion. They check per-channel pedal state, overlapping presses, release timing within a frame, note-on with zero velocity, timeline release policy, final tick, restart, seek, loop, tree exit and stop from a signal handler. The pool cases reuse the same node for an unrelated sound, including inside an event callback. A stale sequencer must leave that sound playing. Event concurrency counts must balance on completion and forced return.

These checks exercise sequencer and timeline playback. They do not test physical MIDI devices, real-time audio latency or audible output.

## Sequencer timing

Run `bash tests/check_routes.sh timing` for the full, 3D and 2D installations. Each profile runs 34 checks. The single-dimension cases use the same isolated installations as the MIDI route tests.

The suite advances the clock directly with simulated frame intervals. At 480 pulses per quarter note and 120 BPM, the target after one minute is exactly 57,600 whole ticks at 30, 60, 144 and 240 FPS. The suite also checks sub-tick frames, pause, seek, fixed BPM, multiple tempo changes in a frame, cross-track order, simultaneous tempo changes and loop catch-up.

A two-track format 1 MIDI fixture is encoded in the test and loaded through the binary reader. A note spans the change from 120 to 60 BPM. Its expected duration is 0.75 seconds. The tests verify the sequencer's logical clock, not the time at which hardware outputs the waveform.

## Musical synchronization

Run `bash tests/check_routes.sh sync` for all three profiles. Each profile runs 37 checks. The suite drives the transport with simulated frame times. It covers default 4/4, 3/4 to 3/8 on a separate track, tempo changes, fractional ticks, partial measures, silent seeks, loop boundaries and callback interruption.

The stinger test plays an in-memory WAV through a pooled player, then checks voice return, cue priority, main-sequence pause ownership and volume restoration. The gate test uses a disposable bus to check relative attenuation, restoration and preservation of an external volume edit. These tests verify playback state and timing at frame boundaries. They do not measure speaker latency or sample-accurate timing.

## MIDI controller automation

Run `bash tests/check_routes.sh automation` to check the automation lane or `bash tests/check_routes.sh midi-all` for the ten runtime MIDI suites plus the full installation’s MIDI Manager, piano roll and editor startup suites. Append `full`, `3d` or `2d` for one installation. The combined runner imports each installation once and starts a separate Godot process for each suite.

Each profile runs 35 automation checks. A simulated minute at 120 BPM and 480 pulses per quarter note must advance exactly 57,600 ticks at 30, 60, 144 and 240 FPS. Cases include multiple tracks with equal timestamps, channel filtering, a paused source, forward and backward seeks, callbacks that change playback, mismatched resolutions, exact and multiple wraps, and shorter or longer automation tracks. A temporary bus and the scratch project's Music category verify mixer restoration. No physical MIDI devices are opened.

## Progressive music layering

Run `bash tests/check_routes.sh layering` to check progressive layering or `bash tests/check_routes.sh midi-all` for all MIDI suites. The 2D runner adds the optional MIDI directory to an extracted archive in scratch. It leaves the distribution unchanged.

Each profile runs 33 checks. They verify volume and fade duration independently, reversing a fade, continuing held notes and one-shot tails, player reuse, thresholds, skipped definitions, bus selection, tempo changes, early play requests, replay with changed layers, tree exit and re-entry. The tests inspect actual pooled players with an in-memory WAV and simulated frame times. They do not evaluate perceived loudness or physical audio output.

## MIDI Director crossfades

Run `bash tests/check_routes.sh director` for all three profiles, or use `bash tests/check_routes.sh midi-all` to include the other MIDI suites. Each installation runs 35 Director checks using in-memory WAV data and Godot tweens advanced with `custom_step()` in an isolated scene tree.

The checks cover reversing a fade while a note is sounding, switching to a third phase, stopping during a transition, tree exit, phase replacement and removal, external ownership and requests from transition signal handlers. The empty-phase case deliberately produces a warning. The suite checks gain and playback state without listening to audio.

## MIDI Learn and live controller input

Run `bash tests/check_routes.sh learn` to exercise all three profiles or `bash tests/check_routes.sh midi-all` for the combined regression suite. Each Learn run performs 39 checks using synthetic Godot `InputEventMIDI` messages with device opening disabled.

The tests verify that a subsequent fader move changes category volume and that a subsequent key press plays the named sound through the correct pool. They also check channel filters, zero-velocity releases, cancellation, rearming from a signal handler, missing or changed note maps, unsupported targets, direct-clip conflicts and the base input class. The Music and SFX volume checks run only in the disposable test project.

## MIDI file loading

Run `bash tests/check_routes.sh loading` for 33 checks per profile. Use the disposable runner because the suite creates a sentinel at `user://_midi_temp.mid` and a synthetic MIDI file. It refuses to overwrite either fixture.

Checks cover track names, running status, variable-length deltas, SysEx, header constraints, incomplete events and preservation of the previous sequence after a failed file or buffer load. The timing suite covers a two-track tempo change during playback.

## MIDI device lifecycle

Run `bash tests/check_routes.sh devices` for 26 checks per profile. The suite installs a fake driver in its own process before creating listeners. It covers base and live controllers sharing devices, manual and automatic opening, re-entry, disabling, explicit close, detached cleanup, closing from a signal, changing device lists and externally opened inputs. Two empty-device warnings are expected. Physical hardware and the editor device panel are outside this test.

## MIDI Manager editor panel

Run `bash tests/check_routes.sh panel` for 29 checks on the full installation. The combined `midi-all` run also includes this suite for full only. The 2D and 3D profiles omit the editor panel.

A headless scene tree exercises the actual controls with a simulated driver. Tests cover platform checks, unsupported refresh, Web permission timing, borrowed devices, rescan, visibility, re-entry and passive monitoring through viewport input. These checks do not exercise physical devices, browser permissions or docking in the editor GUI.

## Piano roll history, input and inspector windows

Run `bash tests/check_routes.sh roll` for 67 checks in the full installation. The runner installs a temporary test plugin in the disposable project and launches the headless Godot editor. The startup suite runs in a separate editor process with its own test plugin. The reduced profiles omit the editor.

The test exercises the editor undo history, resource change signals, status updates, single and range clear, adjacent paint, repeated inline submission and undo after window destruction. It saves a map to the isolated user directory and reloads it without the resource cache to verify event names and shared clip references. Synthetic mouse and keyboard events exercise the piano control and window signals, including modifier selection, scroll clipping, canceled releases, focus loss, Escape, paint endpoints and hover labels. The test does not exercise native window capture or physical input.

The inspector checks mount the Xedats MIDI inspector alone in a temporary editor plugin. They press the inspector button, rebuild controls, open two unsaved maps, close and reopen before the next frame, and test notified and silent external edits. Removing the plugin host runs Xedats teardown and verifies that unrelated windows survive. This avoids activating the hardware panel.

## Editor plugin startup

Run `bash tests/check_routes.sh startup` for 19 checks in a disposable full installation. The suite also runs at the end of `midi-all full`. It toggles Xedats through the headless editor API, substitutes a simulated MIDI driver before the panel becomes ready and verifies that both docks are freed. Registration probes cover repeated initialization and leaving the tree before or during startup. A separate probe simulates missing optional files after warming the module cache and verifies recovery on re-entry.

## Isolated WAV import diagnostic

Run `bash tests/check_wav_import.sh` on Linux from this checkout. It runs six clean headless imports with Xedats disabled. Each has a 45-second timeout plus a three-second termination grace period. It imports both WAVs serially to establish a reference, then imports each file separately, both together with default settings, and the full add-on with default and serial settings. Successful outputs must match the serial samples byte for byte.

A nonzero result means at least one case failed. The runner completes the remaining comparisons and prints the path to a hidden directory containing the logs. Check the serial reference first. If it failed, later comparisons can report a missing reference. A successful run removes the scratch directory. Intermittent crashes can take several runs to appear.

The full profiles in `check_routes.sh` and `check_audio_profiles.sh` use serial asset import in disposable projects to avoid an intermittent crash seen with two WAVs in Godot 4.7.2 Mono. The diagnostic retains default import coverage. No installed project settings or fixture metadata are changed.

## Propagation Baker

Run `bash tests/check_routes.sh baker` for 55 checks in the full editor installation. The runner creates disposable profiles in an isolated user directory. The suite exercises signal arguments, form population, reverting edits, switching profiles, refresh, directory selection, creation, discard, blocked deletes, filename collisions, precision and uncached save verification. The file tests simulate external replacements and removals, recover a draft under a new ID, and exercise cancellation, stale confirmations and confirmed deletion of a disposable profile. Run this separately from `midi-all`.
