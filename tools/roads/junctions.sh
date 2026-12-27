#!/bin/sh
# Road junction report, without the Godot command line around it. Changes nothing.
#
#   tools/roads/junctions.sh --map harzmountains                     every crossing, flagged ones first
#   tools/roads/junctions.sh --map harzmountains --flagged           only crossings with a flag
#   tools/roads/junctions.sh --map harzmountains --near 3170,1187    crossings within 50 m of x,z
#   tools/roads/junctions.sh --map harzmountains --near 3170,1187 --radius 120
#
# All arguments go to road_junction_report.gd unchanged; see there for what is measured and flagged.
set -eu

case "${1:-}" in
    ''|-h|--help)
        sed -n '2,9p' "$0" | sed 's/^# \{0,1\}//'
        [ -n "${1:-}" ] && exit 0 || exit 2
        ;;
esac

project_dir=$(CDPATH= cd "$(dirname "$0")/../.." && pwd)

godot_bin=$(sh "$project_dir/tools/find-godot.sh") || exit 1

# "--" ends Godot's own options: everything after it reaches the script via OS.get_cmdline_user_args().
exec "$godot_bin" --headless --path "$project_dir" \
    --script res://addons/hinterland_tools/infr/road_junction_report_cli.gd -- "$@"
