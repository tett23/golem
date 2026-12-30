#!/bin/sh
# Writes whether the changed paths require the tests of the scripts on macOS,
# the job scripts-macos (root ADR 0817): true when one of them is under
# scripts/, .github/ or tools/, or is mise.toml.
#
#   bash needs-script-tests.sh --null    NUL-delimited paths from
#                                        changed-paths.sh, which gives a move
#                                        as two paths
#
# The tests read other files too; the same tests on Linux find an error in
# those. No path, and an input that ends in the middle of one, give true.
set -eu
if [ $# -ne 1 ] || [ "$1" != --null ]; then
  echo "usage: needs-script-tests.sh --null" >&2
  exit 2
fi

seen=false
scripts=false
path=
while IFS= read -r -d '' path; do
  seen=true
  case "$path" in
    scripts/* | .github/* | tools/* | mise.toml) scripts=true ;;
  esac
done
if [ "$seen" = false ] || [ -n "$path" ]; then scripts=true; fi
printf '%s\n' "$scripts"
