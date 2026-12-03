#!/bin/sh
# The debug RTS for the test suites under the watchdog of golem-test-support
# in CI (root ADR 0520). With the cabal flag debug-rts, the watchdog writes
# every Haskell thread with printAllThreads of the debug RTS before it
# aborts; the suites that link it must then be linked with -debug, as only
# the debug RTS has printAllThreads.
#
#   debug-rts.sh packages [MODULES]  the packages whose test suites use
#                                    watchTests, one per line
#   debug-rts.sh config [MODULES]    the lines of cabal.project.local: the
#                                    flag of golem-test-support, and
#                                    ghc-options: -debug for each package of
#                                    packages
#
# A package is one whose test directory, MODULES/NAME/test (MODULES is the
# modules/ of the repository unless given), has a .hs file with the word
# watchTests; golem-test-support, which defines it, is always one. The
# ghc-options of cabal.project.local are those of a whole package, so the
# other components of these packages, golem among them, are linked with
# -debug too: CI writes the lines only on the runners of the tests and in
# cache-dist, whose dist-newstyle they restore, and the runners of the
# outputs build golem without them.
set -eu
HERE=$(cd "$(dirname "$0")" && pwd)
usage() { echo "usage: debug-rts.sh packages|config [MODULES]" >&2; exit 2; }
[ $# -ge 1 ] && [ $# -le 2 ] || usage
MODULES=${2:-$HERE/../../modules}
[ -d "$MODULES" ] || { echo "debug-rts.sh: no directory $MODULES" >&2; exit 1; }
export LC_ALL=C

packages() {
  {
    echo golem-test-support
    for d in "$MODULES"/*/test; do
      [ -d "$d" ] || continue
      if grep -rlw --include='*.hs' watchTests "$d" >/dev/null 2>&1; then basename "$(dirname "$d")"; fi
    done
  } | sort -u
}

case "$1" in
  packages) packages ;;
  config)
    echo '-- written by scripts/ci/debug-rts.sh (root ADR 0520)'
    echo 'constraints: golem-test-support +debug-rts'
    packages | while read -r p; do
      printf 'package %s\n  ghc-options: -debug\n' "$p"
    done
    ;;
  *) usage ;;
esac
