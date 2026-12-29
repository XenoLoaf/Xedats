#!/usr/bin/env bash
# Run the same 2D scene against clean installs. No game files or imported caches.
set -euo pipefail
godot_bin=${GODOT_BIN:-godot}
root=$(cd "$(dirname "$0")/.." && pwd)
work=$(mktemp -d "$root/.audio-check.XXXXXXXX")
trap 'rm -rf -- "$work"' EXIT
export TMPDIR="$work"
failed=0
if (( $# == 0 )); then set -- full dual 2d; fi
for profile in "$@"; do
    case "$profile" in full|dual|2d) ;; *) echo "Unknown profile: $profile" >&2; exit 2 ;; esac
    dir=$(mktemp -d "$work/$profile.XXXXXXXX")
    mkdir -p "$dir/project/addons/xedats"
    export XDG_CONFIG_HOME="$dir/config" XDG_CACHE_HOME="$dir/cache" XDG_DATA_HOME="$dir/data"
    cd "$dir/project"
    if [[ $profile == 2d ]]; then
        bash "$root/profiles/2d/build.sh"
        unzip -q "$root/dist/Xedats-2D.zip"
        if [[ -e addons/xedats/Nodes/XedatsPlayer3D.gd || -e addons/xedats/Nodes/XedatsListener3D.gd ||
              -e addons/xedats/MIDI || -e addons/xedats/GLTF || -e addons/xedats/Integrations ]]; then
            echo "Unexpected optional modules in 2D archive" >&2
            exit 1
        fi
    else
        excludes=()
        if [[ $profile == dual ]]; then
            excludes+=(--exclude=GLTF --exclude=GLTF_Docs --exclude=Tests_GLTF --exclude=MIDI
                       --exclude=editor --exclude=Integrations --exclude=Tests_Xebug --exclude=xebug_provider.tres)
        fi
        rsync -a "${excludes[@]}" "$root/addons/xedats/" addons/xedats/
    fi
    cat >project.godot <<'PROJECT'
config_version=5
[application]
config/name="Xedats profile checks"
run/main_scene="res://addons/xedats/Tests_2D/xedats_2d_test.tscn"
[editor_plugins]
enabled=PackedStringArray("res://addons/xedats/plugin.cfg")
PROJECT
    # Keep default parallel import coverage in check_wav_import.sh.
    if [[ $profile == full ]]; then printf '[editor]\nimport/use_multiple_threads=false\n' >>project.godot; fi
    echo "Testing $profile"
    for stage in import scene; do
        args=(--import)
        if [[ $stage == scene ]]; then args=(--quit-after 120 -- "--profile-$profile"); fi
        log="$dir/$stage.log"
        code=0
        timeout 45 "$godot_bin" --headless "${args[@]}" >"$log" 2>&1 || code=$?
        if (( code != 0 )) || grep -Eq 'SCRIPT ERROR|Parse Error|Compile Error|Failed to load script|FAIL:' "$log" ||
            { [[ $stage == scene ]] && ! grep -Eq '=== 2D Audio: [1-9][0-9]* passed, 0 failed ===' "$log"; }; then
            echo "FAIL $profile $stage (exit $code)"
            grep -m 10 -A1 -E 'SCRIPT ERROR|Parse Error|Compile Error|Failed to load script|FAIL:' "$log" || tail -12 "$log"
            failed=1
            break
        fi
        if [[ $stage == scene ]]; then
            grep -E 'pool initialized|=== 2D Audio' "$log"
        fi
    done
done
exit "$failed"
