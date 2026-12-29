#!/bin/sh
set -eu

project_dir=$(CDPATH= cd "$(dirname "$0")/.." && pwd)

verbose=
only=
# Accepts road_vehicle, road_vehicle_test, or a path like tests/road_vehicle_test.gd.
add_test() {
    name=${1##*/}
    name=${name%.gd}
    name=${name%.tscn}
    case "$name" in *_test) ;; *) name=${name}_test ;; esac
    only="$only $name"
}

for arg in "$@"; do
    case "$arg" in
        -v|--verbose) verbose=--verbose ;;
        -h|--help)
            printf 'Usage: %s [-v|--verbose] [TEST...]\n' "$0"
            printf '%s\n' '  -v, --verbose  pass --verbose to Godot (e.g. to list leaked instances)' \
                '  TEST           run only these tests, e.g. road_vehicle or road_vehicle_test' \
                '                 (such a run keeps the other logs in tmp/)' \
                '  next           run the tests listed in tests/next.txt (git-ignored, one name per line)' \
                '' \
                'Resource limits (environment variables):' \
                '  TEST_NICE=10        CPU priority of the Godot runs, 0-19 (default 10: the desktop stays responsive)' \
                '  TEST_CPU=200%       hard CPU cap, 100% per core (needs systemd-run --user)' \
                '  TEST_MEMORY=4G      hard RAM cap; a run above it is killed and FAILs (needs systemd-run --user)'
            exit 0
            ;;
        next)
            # The tests to run next, one name per line, so a long list needs no long command.
            next_list="$project_dir/tests/next.txt"
            next_names=$(cat "$next_list" 2>/dev/null || true)
            # Without this an empty list would run every test.
            if [ -z "$next_names" ]; then
                printf 'No tests listed in %s\n' "$next_list" >&2
                exit 2
            fi
            for next_name in $next_names; do add_test "$next_name"; done
            ;;
        -*) printf 'Unknown option: %s\n' "$arg" >&2; exit 2 ;;
        *)
            add_test "$arg"
            ;;
    esac
done

cd "$project_dir"

for name in $only; do
    if [ ! -f "tests/$name.gd" ] && [ ! -f "tests/$name.tscn" ]; then
        printf 'No such test: %s\n' "$name" >&2
        exit 2
    fi
done

godot_bin=$(sh "$project_dir/tools/find-godot.sh") || exit 1

# Resource limits for every Godot run (see --help). Godot uses all cores and as much memory as it
# likes; with other programs open that can make the machine sluggish. nice only lowers the priority,
# so the tests still use idle CPU at full speed. The hard caps put each run into a systemd scope.
limit_prefix="nice -n ${TEST_NICE:-10}"
if [ -n "${TEST_CPU:-}" ] || [ -n "${TEST_MEMORY:-}" ]; then
    if ! command -v systemd-run >/dev/null 2>&1; then
        printf '%s\n' 'TEST_CPU/TEST_MEMORY need systemd-run, which is not available.' >&2
        exit 1
    fi
    limit_prefix="systemd-run --user --scope --quiet${TEST_CPU:+ -p CPUQuota=$TEST_CPU}${TEST_MEMORY:+ -p MemoryMax=$TEST_MEMORY -p MemorySwapMax=0} $limit_prefix"
fi

# Logs go to the project's git-ignored tmp/ folder, which every full run empties first.
# A run of selected tests only replaces those tests' logs.
logs="$project_dir/tmp"
mkdir -p "$logs"
[ -n "$only" ] || find "$logs" -mindepth 1 -delete
chmod 755 "$logs"
export XDG_DATA_HOME="$logs/user-data"
passed=0
failed=0
# When this run began and what it runs, to tell a new result from an old one.
printf 'Started %s:%s\n' "$(date '+%Y-%m-%d %H:%M:%S')" "${only:- all tests}"
printf 'Logs: %s\n' "$logs"
printf 'Godot: %s\n' "$godot_bin"

# Headless runs do not rescan scripts, so new or renamed class_names stay unknown
# until the editor updates its class cache. --import does that scan and quits.
printf '%s\n' 'Refreshing script class cache...'
# shellcheck disable=SC2086 # limit_prefix is a command prefix and must split into words.
if ! $limit_prefix "$godot_bin" --headless --path . --import >"$logs/_import.log" 2>&1; then
    printf '%s\n' "Class cache refresh reported errors, see $logs/_import.log" >&2
fi
# The scan reads every script, so it also finds a broken one that none of the selected tests load. Only a warning:
# right after a new class_name was added, the scan can complain about it and still get it right for the tests.
import_errors=$(grep -c 'SCRIPT ERROR:' "$logs/_import.log" || true)
if [ "$import_errors" -gt 0 ]; then
    printf 'WARNING  %s script error(s) while scanning all scripts (tmp/_import.log), the first:\n' "$import_errors"
    grep -m 1 -A 1 'SCRIPT ERROR:' "$logs/_import.log" | sed 's/^ */         /'
fi

for test in tests/*_test.gd tests/*_test.tscn; do
    [ -f "$test" ] || continue
    name=${test##*/}
    name=${name%.*}
    if [ -n "$only" ]; then
        case " $only " in
            *" $name "*) ;;
            *) continue ;;
        esac
    fi
    case "$test" in
        *.gd)
            # The scene initializes any required nodes and runs the attached script.
            [ ! -f "${test%.gd}.tscn" ] || continue
            set -- --script "res://$test"
            ;;
        *.tscn)
            set -- "res://$test"
            ;;
    esac
    case "$name" in
        infrastructure_collision_test|road_vehicle_test|road_routing_test|road_junction_route_test|road_route_transfer_test|road_uturn_test|industry_truck_run_test|station_creator_test)
            set -- --fixed-fps 60 "$@"
            ;;
    esac

    # --numbers=us: the tests expect 4,830.5, whatever this computer's language writes (DecimalStringHelper).
    # The game's frame limit (project.godot) would only make the tests wait.
    set -- "$godot_bin" --max-fps 0 --headless --path . ${verbose:+"$verbose"} "$@" -- --no-mcp --numbers=us
    if command -v timeout >/dev/null 2>&1; then
        set -- timeout 120s "$@"
    fi
    # shellcheck disable=SC2086 # see above
    set -- $limit_prefix "$@"
    started=$(date +%s)
    status=0
    "$@" >"$logs/$name.log" 2>&1 || status=$?
    elapsed=$(($(date +%s) - started))
    # A script error only stops the function it happens in. The test goes on and may still report 0 failures, so any
    # script error in the log fails it. Plain "ERROR:" lines don't count: some tests cause those on purpose.
    script_errors=$(grep -c 'SCRIPT ERROR:' "$logs/$name.log" || true)
    if [ "$status" -eq 0 ] && [ "$script_errors" -gt 0 ]; then
        result=ERROR
        failed=$((failed + 1))
    elif [ "$status" -eq 0 ]; then
        result=PASS
        passed=$((passed + 1))
    else
        # timeout exits with 124 when it had to stop a test that never quit.
        [ "$status" -eq 124 ] && result=TIMEOUT || result=FAIL
        failed=$((failed + 1))
    fi
    printf '%-8s %-34s %4ss\n' "$result" "$name" "$elapsed"
    if [ "$script_errors" -gt 0 ]; then
        # The first one with its place in the code; the rest is in the log.
        printf '         %s script error(s), the first:\n' "$script_errors"
        grep -m 1 -A 1 'SCRIPT ERROR:' "$logs/$name.log" | sed 's/^ */         /'
    fi
done

printf '\n%d passed, %d failed (finished %s)\n' "$passed" "$failed" "$(date '+%H:%M:%S')"
[ "$failed" -eq 0 ]
