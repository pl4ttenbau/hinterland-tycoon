#!/bin/sh
# Rail track commands, without the Godot command line around them.
#
#   tools/rail/tracks.sh repair --map mpsb            plan only, prints what would change
#                                                   (kinks at joins and switches, duplicate points)
#   tools/rail/tracks.sh repair --map mpsb --write    apply, keeping a .bak- copy of tracks.json
#   tools/rail/tracks.sh forks --map mpsb             compare the forks in the file with the geometry
#                                                   and warn about track ends that almost meet
#   tools/rail/tracks.sh forks --map mpsb --write     set the forks to what the geometry calls for
#
# All arguments go to rail_track_repair_cli.gd unchanged; see rail_track_repair_tool.gd for details.
set -eu

case "${1:-}" in
    ''|-h|--help)
        printf 'Usage: %s <repair | forks> --map <map_key> [--write]\n' "$0"
        [ -n "${1:-}" ] && exit 0 || exit 2
        ;;
esac

project_dir=$(CDPATH= cd "$(dirname "$0")/../.." && pwd)

godot_bin=$(sh "$project_dir/tools/find-godot.sh") || exit 1

# "--" ends Godot's own options: everything after it reaches the script via OS.get_cmdline_user_args().
exec "$godot_bin" --headless --path "$project_dir" \
    --script res://addons/hinterland_tools/infr/rail_track_repair_cli.gd -- "$@"
