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
    --script res://addons/hinterland_tools/infr/road_texture_cutter.gd -- "$@"
