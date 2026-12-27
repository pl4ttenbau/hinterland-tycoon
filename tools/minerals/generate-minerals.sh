#!/usr/bin/env bash
set -eu

project_dir="$(cd -- "$(dirname -- "$0")/../.." && pwd)"
godot_bin=$(sh "$project_dir/tools/find-godot.sh") || exit 1

exec "$godot_bin" --headless --path "$project_dir" \
    --script res://tools/minerals/generate_mineral_maps.gd -- --no-mcp "$@"
