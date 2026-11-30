#!/bin/sh
# Builds the four sample papers of samples/papers with the golem of $1
# and fails on any diagnostic of check or build (root ADR 0470 A2,
# root ADR 0475 A2). The fonts are those of the manuals, which
# samples/papers/prepare-fonts.sh fetches and copies.
#
#   sh scripts/ci/sample-papers.sh path/to/golem
set -eu
if [ "$#" -ne 1 ]; then
  echo "usage: $0 GOLEM" >&2
  exit 2
fi
GOLEM=$1
ROOT=$(CDPATH= cd -- "$(dirname -- "$0")/../.." && pwd)
sh "$ROOT/samples/papers/prepare-fonts.sh"
OUT=$(mktemp -d "${TMPDIR:-/tmp}/sample-papers.XXXXXX")
trap 'rm -rf "$OUT"' EXIT
failed=0
for project in muromachi-court discourse-politeness honorifics unsupervised-proofreading; do
  for command in check build; do
    log=$OUT/$project-$command.log
    start=$(date +%s)
    if (cd "$ROOT/samples/papers/$project" && "$GOLEM" "$command") >"$log" 2>&1; then
      status=0
    else
      status=$?
    fi
    end=$(date +%s)
    echo "$project $command: exit $status, $((end - start)) s"
    if [ "$status" -ne 0 ] || [ -s "$log" ]; then
      cat "$log"
      echo "$project $command: expected no diagnostic" >&2
      failed=1
    fi
  done
  for output in pdf html epub text; do
    if [ ! -d "$ROOT/samples/papers/$project/build/$output" ]; then
      echo "$project: no build/$output" >&2
      failed=1
    fi
  done
done
exit "$failed"
