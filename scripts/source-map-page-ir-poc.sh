#!/bin/sh
set -eu
root=$PWD
lab=$RUNNER_TEMP/source-map-page-ir-profiles
mkdir -p "$lab"
export XDG_CACHE_HOME="$RUNNER_TEMP/source-map-cache"
{
    uname -a
    lscpu
    ghc --version
    cabal --version
    git rev-parse HEAD
    echo "$BASE"
} > "$lab/environment.txt"
. "$root/scripts/bench/typesetting/cachegrind.sh"
valgrind --version >> "$lab/environment.txt"
gdb --version | head -1 >> "$lab/environment.txt"
if [ -n "${POC_PERF:-}" ]; then "$POC_PERF" version >> "$lab/environment.txt"; fi
if [ -n "${POC_PERF:-}" ] && sudo "$POC_PERF" record -o "$RUNNER_TEMP/perf-probe.data" -e cpu-clock:u -- /bin/sh -c 'i=0; while [ "$i" -lt 100000 ]; do i=$((i+1)); done' > "$lab/perf-probe.log" 2>&1; then
    stack_method=perf
else
    stack_method=gdb
fi
echo "CPU stack collection: $stack_method" >> "$lab/environment.txt"
echo 'CLI measurement startup: RtsOptsAll' >> "$lab/environment.txt"
enable_heap_measurement() {
    startup=modules/golem-cli/cbits/startup.c
    grep -Fx '    config.rts_opts_enabled = RtsOptsSafeOnly;' "$startup"
    sed 's/config.rts_opts_enabled = RtsOptsSafeOnly;/config.rts_opts_enabled = RtsOptsAll;/' "$startup" > "$RUNNER_TEMP/startup.c"
    cp "$RUNNER_TEMP/startup.c" "$startup"
}
check_heap_measurement() {
    "$1" --version +RTS -N1 -hT "-po$lab/heap-probe" -RTS
    test -s "$lab/heap-probe.hp"
    rm "$lab/heap-probe.hp"
}
echo 'Building the baseline'
git restore --source="$BASE" -- modules
enable_heap_measurement
cabal build -j2 exe:golem > "$lab/build-base.log" 2>&1
exe=$(cabal list-bin exe:golem)
cp "$exe" "$RUNNER_TEMP/golem-base"
check_heap_measurement "$RUNNER_TEMP/golem-base"
run_book() (
    mode=$1 book=$2 run=$3
    case "$book" in
        manual) cd "$root/manual" ;;
        chemistry) cd "$root/samples/chemistry" ;;
        *) exit 2 ;;
    esac
    rm -rf build .golem-cache .golem/kept-pdf
    log=$lab/$book-$mode-$run
    set -- build --target pdf --source-map --profile dev --format json --timings "$log.json"
    if [ "$run" = detail ]; then set -- "$@" --timings-detail; fi
    binary=$RUNNER_TEMP/golem-$mode
    echo "$book $mode $run"
    case "$run" in
        instructions)
            cachegrind_count "$log.cachegrind" "$log.cachegrind.log" "$log.out" "$binary" "$@" +RTS -N1 -s -RTS > "$log.Ir" 2> "$log.err" ;;
        heap)
            "$binary" "$@" +RTS -N1 -hT -i0.05 "-po$log" -RTS > "$log.out" 2> "$log.err"
            test -s "$log.hp" ;;
        stacks)
            if [ "$stack_method" = perf ]; then
                sudo "$POC_PERF" record -q -o "$RUNNER_TEMP/$mode.perf.data" -e cpu-clock:u -F 49 --call-graph dwarf,4096 -m 512 -- \
                    sudo -u "$(id -un)" env "XDG_CACHE_HOME=$XDG_CACHE_HOME" "TZ=$TZ" "LC_ALL=$LC_ALL" "$binary" "$@" +RTS -N1 -s -RTS > "$log.out" 2> "$log.err"
                sudo "$POC_PERF" script -i "$RUNNER_TEMP/$mode.perf.data" > "$log.stacks"
                sudo "$POC_PERF" report -i "$RUNNER_TEMP/$mode.perf.data" --stdio --no-children > "$log.stack-report"
            else
                "$binary" "$@" +RTS -N1 -s -RTS > "$log.out" 2> "$log.err" &
                app=$!
                while kill -0 "$app" 2>/dev/null; do
                    ps -o time=,stat= -p "$app" > "$log.process" || break
                    if grep -Eq ' R' "$log.process"; then
                        sudo gdb -q -n -batch -iex 'set debuginfod enabled off' -p "$app" \
                            -ex 'thread apply all bt 24' -ex detach >> "$log.stacks" 2>> "$log.gdb.err" || true
                    fi
                    sleep 1
                done
                wait "$app"
            fi
            grep -Eq 'golem|^#0' "$log.stacks" ;;
        *)
            /usr/bin/time -f '%e %U %S %M' -o "$log.time" "$binary" "$@" +RTS -N1 -s -RTS > "$log.out" 2> "$log.err" ;;
    esac
    sed -n '/^\[.*"severity":/p' "$log.err" > "$log.diagnostics"
    (
        cd build/pdf
        sha256sum ./*.pdf ./pages.json ./layout-map.json
    ) > "$log.sha256"
    if [ "$mode" = base ] && [ "$run" = detail ]; then
        mkdir "$lab/$book-reference"
        cp build/pdf/*.pdf build/pdf/pages.json build/pdf/layout-map.json "$lab/$book-reference"
    else
        cmp "$log.sha256" "$lab/$book-base-detail.sha256"
        cmp "$log.diagnostics" "$lab/$book-base-detail.diagnostics"
        cmp "$log.out" "$lab/$book-base-detail.out"
        for file in "$lab/$book-reference/"*; do cmp "$file" "build/pdf/${file##*/}"; done
    fi
)
for book in manual chemistry; do run_book base "$book" detail; done
run_book base manual stacks
run_book base manual heap
run_book base manual instructions
echo 'Building the page-local IR'
git restore --source=HEAD -- modules
enable_heap_measurement
cabal build -j2 exe:golem > "$lab/build-poc.log" 2>&1
cp "$exe" "$RUNNER_TEMP/golem-poc"
check_heap_measurement "$RUNNER_TEMP/golem-poc"
run_book poc manual stacks
run_book poc manual heap
run_book poc manual instructions
for book in manual chemistry; do
    run_book poc "$book" detail
    for run in 1 2 3; do
        if [ "$run" -eq 2 ]; then
            run_book poc "$book" "$run"
            run_book base "$book" "$run"
        else
            run_book base "$book" "$run"
            run_book poc "$book" "$run"
        fi
    done
done
rm -rf "$lab/manual-reference" "$lab/chemistry-reference"
echo 'All PDF, page map, source map and diagnostics comparisons passed.' | tee "$lab/comparison.txt"
