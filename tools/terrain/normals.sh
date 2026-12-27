#!/bin/sh
# Links the real normal maps in every map's Terrain3D texture list, without the Godot command line around it.
#
#   tools/terrain/normals.sh            report only
#   tools/terrain/normals.sh --write    link them, keeping .bak- copies
#
# Close the Godot editor first. See terrain_normals_cli.gd for details.
set -eu

case "${1:-}" in
    ''|--write) ;;
    *)
        printf 'Usage: %s [--write]\n' "$0"
        case "$1" in -h|--help) exit 0 ;; *) exit 2 ;; esac
        ;;
esac

project_dir=$(CDPATH= cd "$(dirname "$0")/../.." && pwd)

godot_bin=$(sh "$project_dir/tools/find-godot.sh") || exit 1

# "--" ends Godot's own options: everything after it reaches the script via OS.get_cmdline_user_args().
exec "$godot_bin" --headless --path "$project_dir" \
    --script res://addons/hinterland_tools/terrain/terrain_normals_cli.gd -- "$@"
