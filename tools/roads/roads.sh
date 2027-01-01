#!/bin/sh
# Road commands, without the Godot command line around them.
#
#   tools/roads/roads.sh repair --map harzmountains            plan only, prints what would change (roads joined in
#                                                              their middle, ends that just miss, missing links)
#   tools/roads/roads.sh repair --map harzmountains --write    apply, keeping .bak- copies
#   tools/roads/roads.sh junctions --map harzmountains         how every crossing looks, flagged ones first
#   tools/roads/roads.sh junctions --map harzmountains --flagged            only crossings with a flag
#   tools/roads/roads.sh junctions --map harzmountains --near 3170,1187     crossings within 50 m of x,z
#   tools/roads/roads.sh junctions --map harzmountains --near 3170,1187 --radius 120
#
# All arguments go to road_tools_cli.gd unchanged. Details: road_repair.gd and road_junction_report.gd.
set -eu

case "${1:-}" in
    ''|-h|--help)
        sed -n '2,11p' "$0" | sed 's/^# \{0,1\}//'
        [ -n "${1:-}" ] && exit 0 || exit 2
        ;;
esac

project_dir=$(CDPATH= cd "$(dirname "$0")/../.." && pwd)

godot_bin=$(sh "$project_dir/tools/find-godot.sh") || exit 1

# "--" ends Godot's own options: everything after it reaches the script via OS.get_cmdline_user_args().
exec "$godot_bin" --headless --path "$project_dir" \
    --script res://addons/hinterland_tools/infr/road_tools_cli.gd -- "$@"
