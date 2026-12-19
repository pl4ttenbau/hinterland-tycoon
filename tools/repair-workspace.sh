#!/bin/sh
# Finds, or with --write repairs, what work from a second user account (Claude's shell) can leave
# broken in the working tree. Run it yourself, as the project's owner, with the Godot editor closed:
#
#   tools/repair-workspace.sh           show what is broken, change nothing
#   tools/repair-workspace.sh --write   repair it
#
# What it checks, and why each one happens:
#   1. LFS pointers   Claude's shell has no git-lfs. A branch move there (checkout, merge, pull,
#                     reset) writes LFS-tracked files as small pointer text files instead of the real
#                     images and meshes. Repair: git lfs pull.
#   2. Broken imports If the editor opened the project while those pointers were there, it wrote
#                     valid=false into their .import files. Repair: restore the .import files git
#                     tracks from git; the editor imports the real files again on the next start.
#   3. Not writable   Files Claude creates belong to Claude's account. Normally the project's access
#                     rules (ACL) still let you and the editor write them, but a plain cp drops those
#                     rules, and then the editor fails on reimport ("Cannot open file ... .import").
#                     Repair: replace each such file with your own copy. A folder you cannot write is
#                     moved aside to tmp/claude-owned/ and copied back as yours; ask Claude to delete
#                     what is left in tmp/claude-owned/ (only its owner can). If copying a folder
#                     back fails, the half copy is removed and the original moved back into place.
#
# Only project files are looked at: what git tracks or would add (git ls-files, ignored files left
# out). Never touched: .git/, .godot/ (the editor's import cache), tmp/ and anything else ignored.
set -eu

project_dir=$(CDPATH= cd "$(dirname "$0")/.." && pwd)
cd "$project_dir"

write=false
case "${1:-}" in
    '') ;;
    --write) write=true ;;
    -h|--help) sed -n '2,26p' "$0" | sed 's/^# \{0,1\}//'; exit 0 ;;
    *) printf 'Usage: %s [--write]\n' "$0" >&2; exit 2 ;;
esac

found=0

# 1. LFS pointers. "git lfs ls-files" marks a file with "-" when only its pointer is in the working
# tree, "*" when the real file is there: "<oid> - <path>".
if command -v git-lfs >/dev/null 2>&1; then
    pointers=$(git lfs ls-files | awk '$2 == "-" { sub(/^[^ ]+ - /, ""); print }')
    if [ -n "$pointers" ]; then
        count=$(printf '%s\n' "$pointers" | wc -l)
        found=$((found + count))
        printf 'LFS pointers instead of real files (%d):\n' "$count"
        printf '%s\n' "$pointers" | sed 's/^/  /'
        $write && git lfs pull
    fi
else
    printf 'git-lfs is not installed here: run this script in your own terminal.\n' >&2
    exit 1
fi

# 2. Broken imports: .import files git tracks, changed in the working tree, with valid=false.
broken=$(git diff --name-only -- '*.import' | while IFS= read -r f; do
    grep -qx 'valid=false' "$f" 2>/dev/null && printf '%s\n' "$f"
done)
if [ -n "$broken" ]; then
    count=$(printf '%s\n' "$broken" | wc -l)
    found=$((found + count))
    printf '.import files marked valid=false (%d):\n' "$count"
    printf '%s\n' "$broken" | sed 's/^/  /'
    # One path per line into git: names with spaces stay whole.
    $write && printf '%s\n' "$broken" | git checkout --pathspec-from-file=- --
fi

# 3. Not writable for you, among project files only (tracked, or untracked but not ignored).
# Folders first: copying a folder back also fixes every file inside it, so only the topmost
# unwritable folders are handled, and files only outside of them.
project_files=$(git ls-files --cached --others --exclude-standard | sort -u)
dirs=$(printf '%s\n' "$project_files" | sed -n 's|/[^/]*$||p' |
    awk -F/ 'NF { path = ""; for (i = 1; i <= NF; i++) { path = path (i > 1 ? "/" : "") $i; print path } }' |
    sort -u | while IFS= read -r d; do
        if [ -d "$d" ] && [ ! -w "$d" ]; then printf '%s\n' "$d"; fi
    done)
top_dirs=$(printf '%s\n' "$dirs" | awk 'NF && (prev == "" || index($0, prev "/") != 1) { print; prev = $0 }')
files=$(printf '%s\n' "$project_files" | while IFS= read -r f; do
        if [ -f "$f" ] && [ ! -w "$f" ]; then
            # Line by line, not "for d in": folder names can hold spaces ("addons/Basic FPS Player").
            printf '%s\n' "$top_dirs" | awk -v f="$f" 'NF && index(f, $0 "/") == 1 { inside = 1 }
                END { exit inside ? 0 : 1 }' || printf '%s\n' "$f"
        fi
    done)
if [ -n "$top_dirs$files" ]; then
    printf 'Not writable for you:\n'
    if [ -n "$top_dirs" ]; then printf '%s\n' "$top_dirs" | sed 's|^|  folder |'; fi
    if [ -n "$files" ]; then printf '%s\n' "$files" | sed 's|^|  file   |'; fi
    found=$((found + 1))
    if $write; then
        printf '%s\n' "$files" | while IFS= read -r f; do
            [ -n "$f" ] || continue
            # A copy you make is yours; mv over the old one needs only the folder to be writable.
            if cp -- "$f" "$f.repair-tmp"; then
                mv -f -- "$f.repair-tmp" "$f"
            else
                rm -f -- "$f.repair-tmp"
                printf '  could not copy %s, left as it was\n' "$f" >&2
            fi
        done
        printf '%s\n' "$top_dirs" | while IFS= read -r d; do
            [ -n "$d" ] || continue
            aside="tmp/claude-owned/$d.$(date +%Y%m%d-%H%M%S)"
            mkdir -p "$(dirname "$aside")"
            if ! mv -- "$d" "$aside"; then
                printf '  could not move %s, left as it was\n' "$d" >&2
                continue
            fi
            if cp -r -- "$aside" "$d"; then
                printf '  %s moved aside to %s: ask Claude to delete that.\n' "$d" "$aside"
            else
                # The half copy is yours, so it can go; the original goes back where it was.
                rm -rf -- "$d"
                mv -- "$aside" "$d"
                printf '  could not copy %s, put the original back\n' "$d" >&2
            fi
        done
    fi
fi

if [ "$found" -eq 0 ]; then
    printf 'Nothing to repair.\n'
elif ! $write; then
    printf 'Run with --write to repair (editor closed).\n'
fi
