#!/bin/sh
set -eu
root=$PWD
lab=$RUNNER_TEMP/source-map-page-profiles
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
git restore --source="$BASE" -- modules
cabal build -j2 exe:golem > "$lab/build-base.log" 2>&1
exe=$(cabal list-bin exe:golem)
cp "$exe" "$RUNNER_TEMP/golem-base"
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
    /usr/bin/time -f '%e %U %S %M' -o "$log.time" "$RUNNER_TEMP/golem-$mode" "$@" +RTS -N1 -s -RTS > "$log.out" 2> "$log.err"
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
git restore --source=HEAD -- modules
cabal build -j2 exe:golem > "$lab/build-poc.log" 2>&1
cp "$exe" "$RUNNER_TEMP/golem-poc"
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
