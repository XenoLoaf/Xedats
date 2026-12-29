#!/usr/bin/env bash
# Cold-cache discovery only. Do not import the singleton or load the node scripts.
set -euo pipefail
godot_bin=${GODOT_BIN:-godot}
root=$(cd "$(dirname "$0")/.." && pwd)
work=$(mktemp -d "$root/.loader-check.XXXXXXXX")
trap 'rm -rf -- "$work"' EXIT
export XDG_CONFIG_HOME="$work/config" XDG_CACHE_HOME="$work/cache" XDG_DATA_HOME="$work/data"
for pair in both player listener neither; do
    cd "$work"
    mkdir -p "$pair/addons/xedats/Nodes"
    cd "$pair"
    echo 'config_version=5' >project.godot
    cp "$root/addons/xedats/Shared/XedatsModuleLoader.gd" .
    for node in Player Listener; do
        if [[ $pair == both || $pair == "${node,,}" ]]; then
            cp "$root/addons/xedats/Nodes/Xedats${node}3D.gd" addons/xedats/Nodes/
        fi
    done
    cat >probe.gd <<'GDSCRIPT'
extends SceneTree

const Loader = preload("res://XedatsModuleLoader.gd")

func _initialize() -> void:
	var pair: String = OS.get_cmdline_user_args()[0]
	if Loader.is_3d_available() != (pair == "both"):
		push_error("Unexpected 3D availability for " + pair)
		quit(1)
		return
	print("PASS: ", pair)
	quit()
GDSCRIPT
    timeout 15 "$godot_bin" --headless --script res://probe.gd -- "$pair" >run.log 2>&1 || {
        cat run.log
        exit 1
    }
    if grep -q 'SCRIPT ERROR' run.log || ! grep -Fx "PASS: $pair" run.log; then
        cat run.log
        exit 1
    fi
done
