#!/bin/bash
# Runs the scripted stunt tests, one Godot process per group, in parallel.
cd "$(dirname "$0")"
if timeout 30 .tools/godot/godot --headless --path . --quit-after 3 2>&1 | grep -A2 'SCRIPT ERROR'; then
  echo "FAIL the game does not load, skipping the tests"; exit 1
fi
out=$(mktemp -d); pids=(); trap 'kill "${pids[@]}" 2>/dev/null' EXIT
for g in drive loops jumps crowd beach garage maxed foot menu nuke free help flight combat auto land; do
  timeout 90 .tools/godot/godot --headless --path . --fixed-fps 120 -- --autotest --only=$g "$@" >"$out/$g" 2>&1 & pids+=($!)
done
# two real copies talking over localhost, in real time
for r in host guest; do
  timeout 80 .tools/godot/godot --headless --path . -- --nettest --coop --$r >"$out/coop-$r" 2>&1 & pids+=($!)
  timeout 80 .tools/godot/godot --headless --path . -- --nettest --$r >"$out/net-$r" 2>&1 & pids+=($!)
done
rc=0; for p in "${pids[@]}"; do wait $p || rc=1; done
for f in "$out"/*; do
  grep -q '^DONE .*fails=0' "$f" || { echo "FAIL group ${f##*/} did not finish cleanly"; rc=1; }
  grep -q 'SCRIPT ERROR' "$f" && { echo "FAIL script errors in ${f##*/}"; rc=1; }
done
grep -hvE '^$|^Godot Engine' "$out"/*; rm -r "$out"; exit $rc
