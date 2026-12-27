#!/bin/sh
# Starts the game with the newest Godot 4 (tools/find-godot.sh). Works from any folder and through a link.
cd "$(dirname "$(readlink -f "$0")")" || exit 1
godot_bin=$(sh tools/find-godot.sh) || exit 1
exec "$godot_bin" --path . "$@"
