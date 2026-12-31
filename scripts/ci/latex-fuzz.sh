#!/bin/sh
# The nightly fuzzing of golem import latex (root ADR 0835; .github/workflows/
# latex-fuzz-nightly.yml), on the fuzz tests of golem-markdown-test:
#
#   latex-fuzz.sh TEST DIRECTORY [SEED]
#
# TEST is the built golem-markdown-test. It runs batches, each a process of
# its own with a seed of its own, until fifty minutes have passed; a batch has
# ten minutes, so that the whole ends within sixty. The seeds go on from SEED,
# the days since 1970 times 100000 unless given, and each is written before
# its batch. The heap of a process has 2048 MB; the tests bound the time of an
# input themselves.
#
# The first batch that does not pass stops the run: DIRECTORY has its seed
# (seed.txt), its output (log.txt) and two folders, each an input, main.tex,
# with all the files that it may read:
#
#   failed/  the smallest input that did not pass
#   input/   the input the tests were on, written before each conversion, for
#            a run that a crash, the heap or the ten minutes ended
#
# golem import latex DIRECTORY/failed/main.tex --output - converts one again.
#
# The first batch keeps one in ten of its inputs in DIRECTORY/kept, a folder
# for each, for the comparison with the conversion in the wasm module (root
# ADR 0883).
#
# SECONDS_FOR_BATCHES and TESTS set the time and the inputs of each kind in a
# batch, for a run by hand. Exit code 0: every batch passed; 1: one did not;
# 2: a usage error.
set -eu
[ $# -eq 2 ] || [ $# -eq 3 ] || { echo "usage: latex-fuzz.sh TEST DIRECTORY [SEED]" >&2; exit 2; }
TEST=$1
DIRECTORY=$2
SEED=${3:-$(($(date +%s) / 86400 * 100000))}
SECONDS_FOR_BATCHES=${SECONDS_FOR_BATCHES:-3000}
TESTS=${TESTS:-2000}
[ -x "$TEST" ] || { echo "latex-fuzz: not a program: $TEST" >&2; exit 2; }
case "$SEED$SECONDS_FOR_BATCHES$TESTS" in
  *[!0-9]*) echo "latex-fuzz: not numbers: $SEED $SECONDS_FOR_BATCHES $TESTS" >&2; exit 2 ;;
esac
mkdir -p "$DIRECTORY/input" "$DIRECTORY/failed"
DIRECTORY=$(cd "$DIRECTORY" && pwd)
TEST=$(cd "$(dirname "$TEST")" && pwd)/$(basename "$TEST")
# the tests read the examples of CommonMark from the folder of the package
cd "$(dirname "$0")/../../modules/golem-markdown"
START=$(date +%s)
BATCHES=0
while [ $(($(date +%s) - START)) -lt "$SECONDS_FOR_BATCHES" ]; do
  echo "latex-fuzz: seed $SEED, $TESTS inputs of each kind"
  echo "$SEED" >"$DIRECTORY/seed.txt"
  CODE=0
  KEEP=
  if [ "$BATCHES" -eq 0 ]; then KEEP=$DIRECTORY/kept; fi
  env ${KEEP:+"LATEX_FUZZ_KEEP=$KEEP"} LATEX_FUZZ_SEED=$SEED LATEX_FUZZ_TESTS=$TESTS LATEX_FUZZ_INPUT="$DIRECTORY" \
    timeout -k 10 600 "$TEST" -p '/fuzzing/' -j 1 +RTS -M2048m -RTS >"$DIRECTORY/log.txt" 2>&1 || CODE=$?
  if [ "$CODE" -ne 0 ]; then
    cat "$DIRECTORY/log.txt"
    echo "latex-fuzz: seed $SEED did not pass (exit code $CODE; 124 is ten minutes, 251 is 2048 MB)" >&2
    exit 1
  fi
  BATCHES=$((BATCHES + 1))
  SEED=$((SEED + 1))
done
echo "latex-fuzz: $BATCHES batches passed in $(($(date +%s) - START)) seconds"
