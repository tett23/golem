#!/bin/sh
# Prepare the bundled fonts, ICC profile and images for the sample books under samples/.
# Usage: sh samples/prepare.sh [PATH...]
# Without arguments, runs every samples/*/prepare.sh and
# samples/*/prepare-fonts.sh once in LC_ALL=C path order.
# With PATH arguments, runs the preparing scripts for those sample directories.
set -eu

samples=$(CDPATH= cd -- "$(dirname -- "$0")" && pwd -P)
work=$(mktemp -d)
trap 'rm -rf "$work"' EXIT
trap 'rm -rf "$work"; exit 1' HUP INT TERM
scripts=$work/scripts
: >"$scripts"

add_dir() {
  for s in "$1"/prepare.sh "$1"/prepare-fonts.sh; do
    if [ -f "$s" ]; then
      printf '%s\n' "$s" >>"$scripts"
    fi
  done
}

add_all() {
  for d in "$samples"/*; do
    if [ -d "$d" ]; then
      add_dir "$d"
    fi
  done
}

add_target() {
  if [ ! -d "$1" ]; then
    printf 'Unknown sample directory: %s\n' "$1" >&2
    exit 1
  fi
  target=$(CDPATH= cd -- "$1" && pwd -P)
  case "$target" in
    "$samples")
      add_all
      ;;
    "$samples"/*)
      rel=${target#"$samples"/}
      add_dir "$samples/${rel%%/*}"
      ;;
    *)
      printf 'Unknown sample directory: %s\n' "$1" >&2
      exit 1
      ;;
  esac
}

if [ "$#" -eq 0 ]; then
  add_all
else
  for arg in "$@"; do
    add_target "$arg"
  done
fi

LC_ALL=C sort -u "$scripts" >"$work/sorted"
while IFS= read -r s; do
  printf 'samples/prepare: running %s\n' "${s#"$samples"/}" >&2
  if ! sh "$s" </dev/null; then
    printf 'samples/prepare: %s failed\n' "${s#"$samples"/}" >&2
    exit 1
  fi
done <"$work/sorted"
