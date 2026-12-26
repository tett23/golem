#!/bin/sh
# Verify that the runner can measure a positive instruction count.
set -eu
export LC_ALL=C

[ "$#" -eq 1 ] || { echo "usage: $0 LOG_DIR" >&2; exit 2; }
mkdir -p "$1"
logs=$(CDPATH= cd -- "$1" && pwd)
script_dir=$(CDPATH= cd -- "$(dirname -- "$0")" && pwd)
. "$script_dir/cachegrind.sh"

work=$(mktemp -d "${TMPDIR:-/tmp}/golem-cachegrind.XXXXXX")
trap 'rm -rf "$work"' 0
trap 'exit 1' HUP INT TERM

valgrind --version >"$logs/valgrind-version.txt"
instructions=$(cachegrind_count "$work/cachegrind.out" "$logs/cachegrind.log" /dev/null /usr/bin/true)
printf 'Ir\t%s\n' "$instructions" >"$logs/instructions.tsv"
