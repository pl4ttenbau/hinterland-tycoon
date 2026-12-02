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
    --script res://addons/hinterland_tools/infr/road_junction_report_cli.gd -- "$@"
