#!/bin/sh
# Runs every example of the book and compares its output with the recorded one.
#
#   EMET=/path/to/emet GOLEM=/path/to/golem sh check-examples.sh [DIR...]
#
# An example is a file NAME.cmd under examples/. It holds one shell command,
# run in the directory of the file with $EMET and $GOLEM set. Its standard
# output and standard error, merged, must equal NAME.out byte for byte.
# With ACCEPT=1 the script writes NAME.out instead of comparing.
set -eu
HERE=$(CDPATH= cd -- "$(dirname -- "$0")" && pwd)
EMET=${EMET:-emet}
GOLEM=${GOLEM:-golem}
export EMET GOLEM
[ "$#" -gt 0 ] || set -- "$HERE/examples"
status=0
count=0
for cmd in $(find "$@" -name '*.cmd' | LC_ALL=C sort); do
  dir=${cmd%/*}
  name=${cmd##*/}
  name=${name%.cmd}
  actual=$(cd "$dir" && sh -c "$(cat "$name.cmd")" 2>&1 || true)
  count=$((count + 1))
  if [ "${ACCEPT:-0}" = 1 ]; then
    printf '%s\n' "$actual" > "$dir/$name.out"
  elif [ ! -f "$dir/$name.out" ]; then
    echo "missing: $dir/$name.out" >&2
    status=1
  elif [ "$actual" != "$(cat "$dir/$name.out")" ]; then
    echo "differs: $dir/$name.cmd" >&2
    printf '%s\n' "$actual" | diff "$dir/$name.out" - >&2 || true
    status=1
  fi
done
echo "checked $count examples"
exit "$status"
