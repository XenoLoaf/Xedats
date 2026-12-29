#!/usr/bin/env bash
# Compare clean editor imports without enabling any plugin or running a scene.
set -euo pipefail
godot_bin=${GODOT_BIN:-godot}
ulimit -c 0
root=$(cd "$(dirname "$0")/.." && pwd)
audio=addons/xedats/Tests_GLTF/GLTF/Fixtures/Audio
work=$(mktemp -d "$root/.wav-import.XXXXXXXX")
printf '*\n' >"$work/.gitignore"
cleanup() {
    if (( $? == 0 )); then
        rm -rf -- "$work"
    else
        # Keep logs only, never generated editor credentials or project copies.
        for log in "$work"/*/import.log; do
            [[ -f $log ]] || continue
            folder=${log%/*}
            cp "$log" "$work/${folder##*/}.log"
        done
        rm -rf -- "$work"/*/
        printf 'Import logs retained in %s\n' "$work" >&2
    fi
}
trap cleanup EXIT
export XDG_CONFIG_HOME="$work/config" XDG_CACHE_HOME="$work/cache" XDG_DATA_HOME="$work/data"
export TMPDIR="$work"
files=(door_unlock_sfx open_gate_sfx)
failed=0

run_import() {
    local name=$1 dir="$work/$1" rc=0 stem
    shift
    mkdir -p "$dir/$audio"
    cd "$dir"
    if [[ $name == full-* ]]; then
        cp -r "$root/addons/xedats/." addons/xedats/
    else
        for stem in "$@"; do
            cp "$root/$audio/$stem.wav" "$root/$audio/$stem.wav.import" "$audio/"
        done
    fi
    echo 'config_version=5' >project.godot
    if [[ $name == *-serial ]]; then
        printf '[editor]\nimport/use_multiple_threads=false\n' >>project.godot
    fi
    timeout -k 3 45 "$godot_bin" --headless --import >import.log 2>&1 || rc=$?
    if (( rc != 0 )) || grep -Eq 'SCRIPT ERROR|crashed with signal|caller thread|Failed to import|Failed to load script' import.log; then
        printf 'FAIL %s exit=%d\n' "$name" "$rc" >&2
        tail -20 import.log >&2
        failed=1
        return
    fi
    for stem in "$@"; do
        local samples=(.godot/imported/"$stem".wav-*.sample)
        if (( ${#samples[@]} != 1 )) || [[ ! -s ${samples[0]} ]]; then
            echo "FAIL $name missing or ambiguous sample for $stem" >&2
            failed=1
            return
        fi
        if [[ $name == pair-serial ]]; then
            cp "${samples[0]}" "$work/pair-serial/$stem.sample"
        elif ! cmp "$work/pair-serial/$stem.sample" "${samples[0]}"; then
            echo "FAIL $name sample differs or serial reference unavailable for $stem" >&2
            failed=1
            return
        fi
    done
    printf 'PASS %s (%d samples)\n' "$name" "$#"
}

run_import pair-serial "${files[@]}"
run_import door-only "${files[0]}"
run_import gate-only "${files[1]}"
run_import pair-default "${files[@]}"
run_import full-default "${files[@]}"
run_import full-serial "${files[@]}"
exit "$failed"
