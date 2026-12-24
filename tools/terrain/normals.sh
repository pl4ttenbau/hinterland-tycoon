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
    --script res://addons/hinterland_tools/terrain/terrain_normals_cli.gd -- "$@"
