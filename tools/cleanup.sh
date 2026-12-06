#!/bin/sh
# Lists, or with --write deletes, the leftovers our tools and tests leave in the project:
#
#   tools/cleanup.sh           show what would go, delete nothing
#   tools/cleanup.sh --write   delete it
#
# What counts as a leftover:
#   *.bak-*                      backups the JSON writer, tracks.sh and wetness.sh keep next to a file
#   tmp/*                        test logs, test maps and test user data (tests/run-tests.sh makes them anew)
#   world/__infr_json_test_*     maps a failed infr_json test left behind
#   addons/godot_mcp/__mcp_snippet_*   scripts the Godot MCP plugin writes per snippet
#   __pycache__/, *.pyc          Python caches of the tools
#
# Never touched: anything git tracks (checked file by file), doc/tmp/ (notes and screenshots),
# .godot/ (the editor's import cache) and the map source folders (before.zip and friends are history).
set -eu

project_dir=$(CDPATH= cd "$(dirname "$0")/.." && pwd)
cd "$project_dir"

write=false
case "${1:-}" in
    '') ;;
    --write) write=true ;;
    -h|--help) sed -n '2,15p' "$0" | sed 's/^# \{0,1\}//'; exit 0 ;;
    *) printf 'Usage: %s [--write]\n' "$0" >&2; exit 2 ;;
esac

list=$(mktemp)
trap 'rm -f "$list"' EXIT

{
    find . -path ./.git -prune -o -path ./.godot -prune -o -path ./doc/tmp -prune -o \
        -name '*.bak-*' -print
    [ -d tmp ] && find tmp -mindepth 1 -maxdepth 1 -print
    find world -maxdepth 1 -name '__infr_json_test_*' -print 2>/dev/null || true
    find addons/godot_mcp -maxdepth 1 -name '__mcp_snippet_*' -print 2>/dev/null || true
    find . -path ./.git -prune -o -path ./.godot -prune -o \( -name __pycache__ -o -name '*.pyc' \) -print
} | sed 's|^\./||' | sort -u > "$list"

count=0
while IFS= read -r path; do
    [ -n "$path" ] || continue
    # A tracked file (or a folder holding one) is project content, whatever its name says.
    if [ -n "$(git ls-files -- "$path" | head -n 1)" ]; then
        printf 'keep (tracked)  %s\n' "$path"
        continue
    fi
    count=$((count + 1))
    if $write; then
        rm -rf -- "$path"
        printf 'deleted         %s\n' "$path"
    else
        printf 'would delete    %s\n' "$path"
    fi
done < "$list"

if [ "$count" -eq 0 ]; then
    echo "Nothing to clean up."
elif $write; then
    echo "$count leftovers deleted."
else
    echo "$count leftovers. Run with --write to delete them."
fi
