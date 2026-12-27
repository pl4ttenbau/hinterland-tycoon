#!/bin/sh
# Cuts the roadway textures for generated roads out of the old road atlases.
#
#   tools/roads/textures.sh                     plan only, prints what would be cut
#   tools/roads/textures.sh --write             cut every entry of game/jsondata/road_textures.json
#   tools/roads/textures.sh --write mud_road    cut only these entries
#
# All arguments go to road_texture_cutter.gd unchanged; see there for details.
set -eu

case "${1:-}" in
    -h|--help)
        sed -n '2,8p' "$0" | sed 's/^# \{0,1\}//'
        exit 0
        ;;
esac

project_dir=$(CDPATH= cd "$(dirname "$0")/../.." && pwd)

godot_bin=$(sh "$project_dir/tools/find-godot.sh") || exit 1

# "--" ends Godot's own options: everything after it reaches the script via OS.get_cmdline_user_args().
exec "$godot_bin" --headless --path "$project_dir" \
    --script res://addons/hinterland_tools/infr/road_texture_cutter.gd -- "$@"
