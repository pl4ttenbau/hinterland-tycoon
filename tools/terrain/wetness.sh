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

godot_bin=$(sh "$project_dir/tools/find-godot.sh") || exit 1

# "--" ends Godot's own options: everything after it reaches the script via OS.get_cmdline_user_args().
exec "$godot_bin" --headless --path "$project_dir" \
    --script res://addons/hinterland_tools/terrain/terrain_wetness_cli.gd -- "$@"
