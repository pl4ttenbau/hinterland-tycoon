#!/bin/sh
# Prints which Godot to use, for all our scripts:
#   godot_bin=$(sh "$project_dir/tools/find-godot.sh") || exit 1
#
# 1. GODOT_BIN, when it is set.
# 2. The newest Godot 4 with its version in the name on PATH, such as /usr/bin/godot4.7.2. So a new version is found
#    without changing anything here, as long as its link is there.
# 3. godot4 or godot on PATH.
# 4. The newest Godot_v4… in ~/Apps, as downloaded.
set -eu

# From lines "<name> <path>", the path with the highest version: 4.10 comes after 4.9.
newest() {
    sort -V | tail -n 1 | cut -d ' ' -f 2-
}

# Lists the programs among the given files that way. A pattern without a match stays as it is and is no file.
programs() {
    for file in "$@"; do
        if [ -f "$file" ] && [ -x "$file" ]; then
            printf '%s %s\n' "${file##*/}" "$file"
        fi
    done
}

on_path() {
    IFS=:
    for folder in $PATH; do
        programs "$folder"/godot4.*
    done
}

found=${GODOT_BIN:-}
[ -n "$found" ] || found=$(on_path | newest)
[ -n "$found" ] || found=$(command -v godot4 || command -v godot || true)
[ -n "$found" ] || found=$(programs "${HOME:-}"/Apps/Godot_v4*_linux.x86_64 | newest)

if [ -z "$found" ] || ! command -v "$found" >/dev/null 2>&1; then
    printf '%s\n' 'Godot 4 executable not found. Set GODOT_BIN to its path.' >&2
    exit 1
fi
printf '%s\n' "$found"
