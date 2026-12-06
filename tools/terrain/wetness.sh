#!/bin/sh
# Painted Terrain3D wetness (colour-map alpha below neutral), without the Godot command line around it.
#
#   tools/terrain/wetness.sh --map harzmountains                  report only
#   tools/terrain/wetness.sh --map harzmountains --write          reset the wet pixels, keeping .bak- copies
#   tools/terrain/wetness.sh --map harzmountains --threshold 0.4  only count clearly wet pixels
#
# All arguments go to terrain_wetness_cli.gd unchanged; see there for details.
set -eu

case "${1:-}" in
    ''|-h|--help)
        printf 'Usage: %s --map <map_key> [--write] [--threshold 0.48]\n' "$0"
        [ -n "${1:-}" ] && exit 0 || exit 2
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
exec "$godot_bin" --headless --path "$project_dir" \
    --script res://addons/hinterland_tools/terrain/terrain_wetness_cli.gd -- "$@"
