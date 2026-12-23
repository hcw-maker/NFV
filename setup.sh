#!/bin/bash
# Downloads the portable Godot this game was built with (Linux x86_64) and checks it.
set -e
cd "$(dirname "$0")"
v=4.7.2-stable; f=Godot_v${v}_linux.x86_64
[ -x .tools/godot/godot ] && exit 0
if [ "$(uname -s)-$(uname -m)" != "Linux-x86_64" ]; then
  echo "Get Godot 4.7.2 from https://godotengine.org/download/archive/ and open project.godot with it."; exit 1
fi
mkdir -p .tools/godot && touch .tools/.gdignore && cd .tools/godot
b=https://github.com/godotengine/godot-builds/releases/download/$v
echo "Downloading Godot $v..."
curl -fL -o "$f.zip" "$b/$f.zip"
curl -fsSL -o SHA512-SUMS.txt "$b/SHA512-SUMS.txt"
grep " $f.zip\$" SHA512-SUMS.txt | sha512sum -c -
python3 -I -m zipfile -e "$f.zip" . && chmod +x "$f" && ln -sf "$f" godot && rm "$f.zip"
