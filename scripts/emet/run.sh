#!/bin/sh
# Run the tests of the .emet files of this repository with `emet test`.
#
#   scripts/emet/run.sh [ARGUMENT...]
#
#   ARGUMENT  passed to `emet test`, such as -p numbers or --format ai
#   EMET      the emet command; by default the one of the pinned version,
#             which scripts/fetch-emet.sh --cli builds once with peg-hs,
#             its parser. Another command finds its parser by itself
#   JOBS      the number of threads (default: 4)
#   TESTS     the file or directory of the tests to run, by its path from the
#             root of the repository (default: scripts/emet/tests)
#
# A test is a TestTree of a file under scripts/emet/tests/, which imports the
# file that it checks by its relative path. Golem gives every .emet file the
# library golem:: and the effects of golem_host, and the emet command knows
# neither. So the tests run in a copy of the .emet files in a temporary
# project, where
#
# - the package golem has the sources that Golem embeds, taken from
#   modules/golem-emet/src/Golem/Emet/Embed/Prelude.hs, with Eq and Show
#   derived for its types so that a test can compare and print them,
# - the package golem_host is scripts/emet/golem_host.emet, and
# - every file ends with the import lines that Golem appends.
set -eu

ROOT=$(CDPATH='' cd -- "$(dirname -- "$0")/../.." && pwd)
PRELUDE=$ROOT/modules/golem-emet/src/Golem/Emet/Embed/Prelude.hs
fail() {
  printf 'emet tests: %s\n' "$1" >&2
  exit 1
}

if [ -z "${EMET:-}" ]; then
  sh "$ROOT/scripts/fetch-emet.sh" --cli
  bin=$(sh "$ROOT/scripts/fetch-emet.sh" --path --cli)/bin
  EMET=$bin/emet
  PEG_HS=$bin/peg-hs
  export PEG_HS
fi
command -v "$EMET" >/dev/null 2>&1 || fail "$EMET is not a command"

WORK=$(mktemp -d "${TMPDIR:-/tmp}/golem-emet-tests.XXXXXX")
trap 'rm -rf "${WORK:?}"' EXIT
trap 'exit 1' HUP INT TERM

# haskell_lines NAME: the strings of the list that NAME of Prelude.hs has,
# one per line, without the escapes of Haskell
haskell_lines() {
  awk -v name="$1" '
    $0 == name " =" { inside = 1; next }
    inside && /^$/ { exit }
    inside && /^ *\]$/ { exit }
    inside && match($0, /".*"/) {
      s = substr($0, RSTART + 1, RLENGTH - 2)
      out = ""
      while (s != "") {
        c = substr(s, 1, 1)
        if (c == "\\") { c = substr(s, 2, 1); s = substr(s, 3) } else s = substr(s, 2)
        out = out c
      }
      print out
    }
  ' "$PRELUDE"
}

# derive_eq_show: add the deriving clause to every data type of the input
derive_eq_show() {
  awk '
    function close_data() { if (data) print "  deriving (Eq, Show)"; data = 0 }
    /^$/ || /^[^ ]/ { close_data() }
    /^pub data / { data = 1 }
    { print }
    END { close_data() }
  '
}

mkdir -p "$WORK/deps/golem/src" "$WORK/deps/golem_host/src"
for module in types inline block layout pdf file setting; do
  haskell_lines "${module}Source" | derive_eq_show >"$WORK/deps/golem/src/$module.emet"
  grep -q '^pub ' "$WORK/deps/golem/src/$module.emet" ||
    fail "${module}Source is not in ${PRELUDE#"$ROOT"/}"
done
: >"$WORK/deps/golem/src/main.emet"
cp "$ROOT/scripts/emet/golem_host.emet" "$WORK/deps/golem_host/src/main.emet"
cat >"$WORK/deps/golem_host/emet.toml" <<'EOF_TOML'
[package]
name = "golem_host"
version = "0.1.0"
EOF_TOML
cat >"$WORK/deps/golem/emet.toml" <<'EOF_TOML'
[package]
name = "golem"
version = "0.1.0"

[dependencies]
golem_host = { path = "../golem_host" }
EOF_TOML
cat >"$WORK/emet.toml" <<'EOF_TOML'
[package]
name = "golem_emet_tests"
version = "0.1.0"

[dependencies]
golem = { path = "deps/golem" }
golem_host = { path = "deps/golem_host" }
EOF_TOML

haskell_lines preludeImportLines >"$WORK/imports"
grep -q '^import golem::types::\*$' "$WORK/imports" ||
  fail "preludeImportLines is not in ${PRELUDE#"$ROOT"/}"
(cd "$ROOT" && find extensions manual/functions samples examples/driver scripts/emet/tests \
  -name '*.emet' -type f ! -path 'samples/emet-book/examples/*' ! -path '*/.golem/*') >"$WORK/files"
while IFS= read -r file; do
  mkdir -p "$WORK/$(dirname "$file")"
  {
    cat "$ROOT/$file"
    # the last line of a file may have no line break
    [ -z "$(tail -c 1 "$ROOT/$file")" ] || echo
    grep -q '^import golem::' "$ROOT/$file" || cat "$WORK/imports"
  } >"$WORK/$file"
done <"$WORK/files"

cd "$WORK"
"$EMET" test "${TESTS:-scripts/emet/tests}" --seed 1 --no-history -j "${JOBS:-4}" "$@"
