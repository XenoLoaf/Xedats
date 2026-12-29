#!/usr/bin/env bash
# Import each disposable profile once, then run each suite in a fresh process.
set -euo pipefail
godot_bin=${GODOT_BIN:-godot}
suite=${1:?expected midi-all, midi, lifecycle, timing, sync, automation, layering, director, learn, loading, devices, panel, roll, startup, baker or xebug}
shift
suites=("$suite")
extras=(MIDI)
case "$suite" in
    panel|roll|startup|baker) if (( $# == 0 )); then set -- full; fi ;;
    midi-all) suites=(devices loading learn director layering automation sync timing lifecycle midi) ;;
    devices|loading|learn|director|layering|midi|lifecycle|timing|sync|automation) ;;
    xebug) extras=(Integrations xebug_provider.tres) ;;
    *) exit 2 ;;
esac
root=$(cd "$(dirname "$0")/.." && pwd)
work=$(mktemp -d "$root/.routes-check.XXXXXXXX")
trap 'rm -rf -- "$work"' EXIT
export TMPDIR="$work"
if (( $# == 0 )); then set -- full 3d 2d; fi
for profile in "$@"; do
    stages=("${suites[@]}")
    if [[ ( $suite == panel || $suite == roll || $suite == startup || $suite == baker ) && $profile != full ]]; then echo "Editor tests require full" >&2; exit 2; fi
    if [[ $suite == midi-all && $profile == full ]]; then stages+=(panel roll startup); fi
    case "$profile" in full|2d|3d) ;; *) echo "Unknown profile: $profile" >&2; exit 2 ;; esac
    dir=$(mktemp -d "$work/$profile.XXXXXXXX")
    export XDG_CONFIG_HOME="$dir/config" XDG_CACHE_HOME="$dir/cache" XDG_DATA_HOME="$dir/data"
    mkdir -p "$dir/project/addons/xedats"
    cd "$dir/project"
    if [[ $profile == 2d ]]; then
        bash "$root/profiles/2d/build.sh"
        unzip -q "$root/dist/Xedats-2D.zip"
        for extra in "${extras[@]}"; do
            cp -r "$root/addons/xedats/$extra" addons/xedats/
        done
    else
        excludes=()
        if [[ $profile == 3d ]]; then
            excludes+=(--exclude=GLTF --exclude=Tests_GLTF --exclude=GLTF_Docs --exclude=editor
                       --exclude=Tests_2D --exclude=Tests_Xebug --exclude='XedatsPlayer2D.gd*' --exclude='XedatsListener2D.gd*')
        fi
        rsync -a "${excludes[@]}" "$root/addons/xedats/" addons/xedats/
    fi
    for stage in "${stages[@]}"; do
        if [[ $stage == roll || $stage == startup || $stage == baker ]]; then continue; fi
        cp "$root/tests/${stage}_routes.gd" .
    done
    # The full fixture pair can crash the threaded WAV importer. Exercise it separately in check_wav_import.sh.
    config='config_version=5'
    if [[ $profile == full ]]; then config+=$'\n[editor]\nimport/use_multiple_threads=false'; fi
    printf '%s\n' "$config" >project.godot
    for stage in import "${stages[@]}"; do
        args=(--import)
        if [[ $stage == roll || $stage == startup || $stage == baker ]]; then
            label=${stage^}
            plugin="addons/${stage}_test"
            mkdir -p "$plugin"
            cp "$root/tests/${stage}_routes.gd" "$plugin/"
            printf '[plugin]\nname="%s Test"\ndescription="Isolated test"\nauthor="Xedats"\nversion="1"\nscript="%s_routes.gd"\n' "$label" "$stage" >"$plugin/plugin.cfg"
            printf '%s\n[editor_plugins]\nenabled=PackedStringArray("res://%s/plugin.cfg")\n' "$config" "$plugin" >project.godot
            args=(--editor --quit-after 120)
        elif [[ $stage != import ]]; then
            label=${stage^}
            if [[ $stage == midi ]]; then label=MIDI; fi
            args=(--quit-after 90 --script "res://${stage}_routes.gd" -- "$profile")
        fi
        log="$dir/$stage.log"
        if ! timeout -k 3 45 "$godot_bin" --headless "${args[@]}" >"$log" 2>&1 ||
           grep -Eq 'Error calling from signal|SCRIPT ERROR|Parse Error|Compile Error|Failed to load script|FAIL:|ERROR: Xedats:' "$log" ||
           { [[ $stage != import ]] && ! grep -Eq "^$label routes $profile: [1-9][0-9]* checks, 0 failures" "$log"; }; then
            echo "FAIL $profile $stage" >&2
            tail -35 "$log" >&2
            exit 1
        fi
        if [[ $stage != import ]]; then grep "^$label routes" "$log"; fi
    done
done
