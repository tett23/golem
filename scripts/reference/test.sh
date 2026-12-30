#!/bin/sh
# Tests of scripts/reference/build.sh and of the reference that it built
# (root ADR 0832). Each project is a small one in a temporary directory;
# nothing here uses the network.
#
#   test.sh               the tests with a fake golem
#   GOLEM=PATH test.sh    also those that need the real golem, and the
#                         text of reference/build/html, which
#                         build.sh reference must have written before
set -u
HERE=$(cd "$(dirname "$0")" && pwd)
ROOT=$(cd "$HERE/../.." && pwd)
WORK=$(mktemp -d "${TMPDIR:-/tmp}/golem-reference.XXXXXX") || exit 1
trap 'rm -rf "${WORK:?}"' EXIT
FAILURES=0
COUNT=0

ok() { COUNT=$((COUNT + 1)); }
ng() {
  COUNT=$((COUNT + 1))
  FAILURES=$((FAILURES + 1))
  printf 'FAIL: %s\n' "$1"
  if [ -s "$WORK/err" ]; then sed 's/^/  stderr: /' "$WORK/err"; fi
}

# check NAME COMMAND...: passes when COMMAND succeeds
check() {
  name=$1
  shift
  if "$@"; then ok; else ng "$name"; fi
}

# build GOLEM ARGUMENT...: build.sh on the projects of $P, stderr to
# $WORK/err, the exit code to $CODE
build() {
  golem=$1
  shift
  CODE=0
  GOLEM=$golem GOLEM_REFERENCE_ROOT=$P sh "$HERE/build.sh" "$@" >"$WORK/out" 2>"$WORK/err" || CODE=$?
}

# fails NAME CODE TEXT: the last build ended with CODE and wrote TEXT
fails() {
  if [ "$CODE" = "$2" ] && grep -qF -- "$3" "$WORK/err"; then ok; else
    ng "$1 (exit code $CODE, expected $2 and '$3')"
  fi
}

# project: a reference that builds, in $P/reference
project() {
  P=$WORK/project
  rm -rf "$P"
  mkdir -p "$P/reference/generated"
  cat >"$P/reference/manifest.toml" <<'EOF'
[[chapters]]
file = "top.gm"

[[chapters]]
file = "text.gm"

[metadata]
id = "urn:uuid:00000000-0000-4000-8000-000000000832"
title = "小さなリファレンス"
language = "ja"
date = 2026-12-30

[targets.html]

[source]
paragraph-separator = "blank-line"
EOF
  cat >"$P/reference/style.toml" <<'EOF'
[page]
size = "A5"
writing-mode = "horizontal"
EOF
  cat >"$P/reference/top.gm" <<'EOF'
# 入口

[ref-title inline-tcy]
EOF
  cat >"$P/reference/text.gm" <<'EOF'
@import generated/commands.gm * as sig

@label inline-tcy
# 縦中横

[code: [= sig.inline_tcy]]
EOF
  echo '@set inline_tcy = "[tcy: 本文]"' >"$P/reference/generated/commands.gm"
  echo license >"$P/reference/LICENSE"
}

# ---------------------------------------------------------------- with a fake golem

# the fake records its arguments; golem build writes a page. FAKE_CODE and
# FAKE_TEXT are the exit code and the output of the subcommand FAKE_AT
cat >"$WORK/golem" <<'EOF'
#!/bin/sh
echo "$*" >>"$FAKE_LOG"
if [ "$1" = build ]; then mkdir -p build/html; echo page >build/html/index.html; fi
if [ "$1" = "${FAKE_AT-}" ]; then
  if [ -n "${FAKE_TEXT-}" ]; then echo "$FAKE_TEXT"; fi
  exit "${FAKE_CODE-0}"
fi
EOF
chmod +x "$WORK/golem"
FAKE_LOG=$WORK/log
export FAKE_LOG

# fake AT CODE TEXT: sets what the fake does. An assignment before a call of
# a function would stay after it in some shells, such as the sh of macOS
fake() {
  FAKE_AT=$1 FAKE_CODE=$2 FAKE_TEXT=$3
  export FAKE_AT FAKE_CODE FAKE_TEXT
}
fake '' 0 ''

# not_run NAME: golem did not run since the log was emptied
not_run() { check "$1: golem does not run" test ! -s "$FAKE_LOG"; }

project
: >"$FAKE_LOG"
mkdir -p "$P/reference/build/html"
echo old >"$P/reference/build/html/old.html"
build "$WORK/golem" reference
check "root ADR 0832 I7: a clean project builds" test "$CODE" = 0
check "root ADR 0832: golem lint runs, then golem build" test "$(cat "$FAKE_LOG")" = "lint
build --target html"
check "root ADR 0832: the HTML carries the license" cmp -s "$P/reference/LICENSE" "$P/reference/build/html/LICENSE"
check "root ADR 0832: an old page does not stay" test ! -e "$P/reference/build/html/old.html"

for at in lint build; do
  project
  fake "$at" 1 ''
  build "$WORK/golem" reference
  fails "root ADR 0832 I7: golem $at fails without output" 1 "golem $at"
  project
  fake "$at" 0 'one line'
  build "$WORK/golem" reference
  fails "root ADR 0832 I7: golem $at writes a line and exits with 0" 1 "one line"
done
fake '' 0 ''

# row 14: a generated file that no source imports
project
echo '@set link = "f"' >"$P/reference/generated/functions.gm"
: >"$FAKE_LOG"
build "$WORK/golem" reference
fails "root ADR 0832 I5: a generated file that no source imports" 1 "generated/functions.gm"
not_run "root ADR 0832 I5: a generated file that no source imports"

# a file that the manifest does not list is not a source
echo '@import generated/functions.gm * as f' >"$P/reference/unlisted.gm"
build "$WORK/golem" reference
fails "root ADR 0832 I5: only a file outside the manifest imports it" 1 "generated/functions.gm"

# row 18
project
printf '\n[diagnostics]\nsilence-notices = ["G05004"]\n' >>"$P/reference/manifest.toml"
: >"$FAKE_LOG"
build "$WORK/golem" reference
fails "root ADR 0832 I7: silence-notices" 1 "silence-notices"
not_run "root ADR 0832 I7: silence-notices"

project
rm "$P/reference/LICENSE"
: >"$FAKE_LOG"
build "$WORK/golem" reference
fails "root ADR 0832: no LICENSE" 1 "LICENSE"
not_run "root ADR 0832: no LICENSE"

# row 19
project
: >"$FAKE_LOG"
build "$WORK/golem" reference manual
fails "root ADR 0832 I7: an unknown project" 2 "manual"
not_run "root ADR 0832 I7: an unknown project"

# without arguments both are built, and one that is not there fails
build "$WORK/golem"
fails "root ADR 0832 I7: a project that is not there" 1 "reference-dev"

# ---------------------------------------------------------------- the text of the pages

# body_text FILE...: the text of the <body> of each page, without the tags
body_text() {
  for page in "$@"; do
    sed -n '/<body/,$p' "$page" | sed 's/<[^>]*>//g'
  done
}

COMMANDS='new|build|specimen|check|preflight|plugin|lint|fmt|migrate|import|cover|pdf|emet|repl|lsp|stats|inspect|explain|svg|kinsoku|suite-lock|aleph|validate|help'
# command_lines FILE...: the lines of the text that show a command line of
# golem, a subcommand after golem or an option
command_lines() {
  body_text "$@" | grep -E "golem[[:space:]]+($COMMANDS)([^a-z-]|\$)|(^|[[:space:]])--[a-z]"
}

# page TEXT: a page with TEXT in its body and a command line in its head
page() { printf '<head><title>golem build --target</title></head>\n<body>\n<p>%s</p>\n</body>\n' "$1" >"$WORK/page.html"; }
for text in 'golem build で組みます。' '<code>golem</code> <code>lint</code>' 'golem fmt' '値は --target です。' '--json'; do
  page "$text"
  if command_lines "$WORK/page.html" >"$WORK/lines"; then ok; else ng "root ADR 0832 A3: a command line passes: $text"; fi
done
for text in 'Golem で組みます。' 'golem の原稿' '行の --- は区切りです。' 'golem builder'; do
  page "$text"
  if command_lines "$WORK/page.html" >"$WORK/lines"; then ng "root ADR 0832 A3: not a command line: $text"; else ok; fi
done

# ---------------------------------------------------------------- with the real golem

if [ -n "${GOLEM-}" ]; then
  # the names are the first words of the lines under the heading of the commands
  "$GOLEM" --help | awk '/^[^ ]/ { on = 0 } on && /^  [a-z]/ { print $1 } /^コマンド:/ { on = 1 }' >"$WORK/subcommands"
  check "root ADR 0832 A3: golem --help lists the subcommands" grep -qx build "$WORK/subcommands"
  unknown=$(grep -vxE "$COMMANDS" "$WORK/subcommands")
  check "root ADR 0832 A3: every subcommand of golem is looked for (missing: $unknown)" test -z "$unknown"

  project
  build "$GOLEM" reference
  check "root ADR 0832 I5-I7: a small reference builds" test "$CODE" = 0

  # row 15: a variable that no source uses
  project
  echo '@set inline_br = "[br]"' >>"$P/reference/generated/commands.gm"
  build "$GOLEM" reference
  fails "root ADR 0832 I5: a variable that no source uses" 1 "G05002"

  # row 16: a name that the generated file does not have
  project
  echo '[code: [= sig.inline_none]]' >>"$P/reference/text.gm"
  build "$GOLEM" reference
  fails "root ADR 0832 I7: a name that the generated file does not have" 1 "G02002"

  # row 17: a label without a reference
  project
  printf '\n@label inline-br\n## 改行\n\n本文。\n' >>"$P/reference/text.gm"
  build "$GOLEM" reference
  fails "root ADR 0832 I6: a label without a reference" 1 "G05004"

  : >"$WORK/err"
  HTML=$ROOT/reference/build/html
  find "$HTML" -name '*.html' >"$WORK/pages"
  check "root ADR 0832 A3: build.sh reference wrote its pages" test -s "$WORK/pages"
  # the names of the pages have no spaces
  # shellcheck disable=SC2046
  if command_lines $(cat "$WORK/pages") >"$WORK/lines"; then
    ng "root ADR 0832 A3: the user reference shows no command line"
    sed 's/^/  /' "$WORK/lines"
  else ok; fi
else
  echo "skipped: the tests with the real golem (GOLEM is not set)"
fi

# ----------------------------------------------------------------
printf '%s tests, %s failures\n' "$COUNT" "$FAILURES"
[ "$FAILURES" -eq 0 ]
