#!/bin/sh
# Checks that every test suite of golem-driver that imports the common
# stanza driver-suite (-threaded, -N) runs its tests under the watchdog of
# golem-test-support for 300 seconds (root ADR 0500): the line of its
# main-is file that starts with "main =" contains "watchTests 300".
#
#   driver-watchdog.sh [CABAL_FILE]
#
# CABAL_FILE is modules/golem-driver/golem-driver.cabal by default. The
# main-is file of a suite is looked for under its own hs-source-dirs, then
# under those of driver-suite, relative to the directory of CABAL_FILE.
# The cabal file is read as werror.sh reads it: the names of sections and
# fields in any case, comments and blank lines skipped. Suites that do not
# import driver-suite (golem-driver-global-test, which is not -threaded,
# and golem-driver-parallel-test, which has its own watchdog) are not
# checked. Only the "main =" line is read: a main written on several lines
# fails the check, and is written on one line instead.
#
# Exit code 0: every such suite is under watchTests 300.
# Exit code 1: some are not; the name of each is one line on stderr.
# Exit code 2: the cabal file or a main-is file cannot be read.
set -eu
HERE=$(cd "$(dirname "$0")" && pwd)
CABAL=${1:-$HERE/../../modules/golem-driver/golem-driver.cabal}
export LC_ALL=C

cannot() {
  printf 'driver-watchdog: %s\n' "$*" >&2
  exit 2
}

[ -f "$CABAL" ] || cannot "no such file: $CABAL"
DIR=$(cd "$(dirname "$CABAL")" && pwd)

# one line per test suite that imports driver-suite:
#   NAME<TAB>MAIN-IS<TAB>DIRS (its own hs-source-dirs, then driver-suite's)
SUITES=$(awk '
  function flush() {
    if (kind == "test-suite" && imported) printf "%s\t%s\t%s %s\n", name, mainis[name], dirs[name], common
  }
  /^[ \t]*--/ || /^[ \t]*$/ { next }
  /^[^ \t]/ {
    flush()
    kind = tolower($1); name = $2; imported = 0; field = ""
    if (kind == "common" && name == "driver-suite") incommon = 1; else incommon = 0
    next
  }
  tolower($1) == "if" || tolower($1) == "else" { field = ""; next }
  {
    line = $0
    if (match(line, /^[ \t]*[A-Za-z][A-Za-z0-9_-]*[ \t]*:/)) {
      field = tolower(substr(line, 1, RLENGTH)); gsub(/[ \t:]/, "", field)
      line = substr(line, RLENGTH + 1)
    }
    gsub(/,/, " ", line)
    if (field == "import") {
      n = split(line, w, " ")
      for (i = 1; i <= n; i++) if (w[i] == "driver-suite") imported = 1
    } else if (field == "main-is") {
      gsub(/[ \t]/, "", line); if (line != "") mainis[name] = line
    } else if (field == "hs-source-dirs") {
      gsub(/"/, " ", line)
      if (incommon) common = common " " line; else dirs[name] = dirs[name] " " line
    }
  }
  END { flush() }
' "$CABAL")

FAILED=0
TAB=$(printf '\t')
OLDIFS=$IFS
IFS='
'
for s in $SUITES; do
  IFS=$TAB read -r name main dirs <<EOF
$s
EOF
  [ -n "$main" ] || cannot "$name has no main-is"
  file=
  IFS=$OLDIFS
  for d in $dirs; do
    if [ -f "$DIR/$d/$main" ]; then
      file=$DIR/$d/$main
      break
    fi
  done
  [ -n "$file" ] || cannot "$name: no $main under its hs-source-dirs"
  if ! grep -E '^main[ \t]*=' "$file" | grep -qE 'watchTests 300([^0-9]|$)'; then
    printf '%s\n' "$name" >&2
    FAILED=1
  fi
  IFS='
'
done
IFS=$OLDIFS

[ "$FAILED" -eq 0 ] || exit 1
