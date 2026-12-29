#!/usr/bin/env bash
# Build from one source tree. Never merge an old package into the new archive.
set -euo pipefail
root=$(cd "$(dirname "$0")/../.." && pwd)
cd "$root"
mkdir -p dist
stage=$(mktemp -d "$root/dist/.xedats-2d.XXXXXXXX")
trap 'rm -rf -- "$stage"' EXIT
src=addons/xedats
out="$stage/$src"
mkdir -p "$out"/{Core,Nodes,Shared,Tests_2D}
cp "$src"/{LICENSE,THIRDPARTY_NOTICES.md,plugin.gd} profiles/2d/README.md "$out/"
cp "$src"/Core/*.gd "$out/Core/"
cp "$src"/Shared/XedatsModuleLoader.gd "$out/Shared/"
cp "$src"/Nodes/{XedatsAudioCore,XedatsPlayer2D,XedatsListener2D}.gd "$out/Nodes/"
cp profiles/2d/XedatsSingleton.gd.in "$out/Nodes/XedatsSingleton.gd"
cp "$src"/Tests_2D/xedats_2d_test.{gd,tscn} "$out/Tests_2D/"
sed 's/^description=.*/description="2D audio players, listeners, events and buses."/' "$src/plugin.cfg" >"$out/plugin.cfg"
jq -e '.description = "2D game audio for stock Godot." |
    .discovery.tags = ["audio", "stock-godot", "2d"]' "$src/dream.plugin.json" >"$out/dream.plugin.json"
# Match a clean checkout. Godot generates local UIDs on first import.
cd "$stage"
export TZ=UTC LC_ALL=C
find addons -type f -exec sed -i 's/\r$//' {} +
find addons -type f -exec chmod 644 {} +
find addons -type f -exec touch -t 200001010000 {} +
find addons -type f -print | sort | zip -Xq package.zip -@
mv -T package.zip "$root/dist/Xedats-2D.zip"
echo "Created dist/Xedats-2D.zip"
