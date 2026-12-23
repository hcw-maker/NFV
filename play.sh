#!/bin/bash
cd "$(dirname "$0")" && ./setup.sh && exec .tools/godot/godot --path . "$@"
