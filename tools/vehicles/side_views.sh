#!/bin/sh
# Photographs rail vehicles from the side, with a transparent background, as sideview.png in the vehicle's folder.
#
#   sh tools/vehicles/side_views.sh                    every vehicle that has no side view yet
#   sh tools/vehicles/side_views.sh dr_v100 mpsb_12    only these, also when they have one
#   sh tools/vehicles/side_views.sh --all              all of them again, e.g. after changing the light
#
# A window opens for a few seconds and shows each photo. See side_view_studio.gd for details.
set -eu

case "${1:-}" in
    -h|--help)
        printf 'Usage: %s [--all | VEHICLE_KEY...]\n' "$0"
        exit 0
        ;;
esac

project_dir=$(CDPATH= cd "$(dirname "$0")/../.." && pwd)

# Same lookup as tests/run-tests.sh: GODOT_BIN, then godot4/godot on PATH, then the usual local install.
godot_bin=${GODOT_BIN:-$(command -v godot4 || command -v godot || true)}
if [ -z "$godot_bin" ]; then
    godot_bin=/home/cornelinux/Apps/Godot_v4.7.2-stable_linux.x86_64
fi
if ! command -v "$godot_bin" >/dev/null 2>&1; then
    printf '%s\n' 'Godot 4 executable not found. Set GODOT_BIN to its path.' >&2
    exit 1
fi

# "--" ends Godot's own options: everything after it reaches the script via OS.get_cmdline_user_args().
exec "$godot_bin" --path "$project_dir" res://tools/vehicles/side_view_studio.tscn -- --no-mcp "$@"
