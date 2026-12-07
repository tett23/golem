#!/bin/sh
# Checks the external font approval of a released golem
# (docs/adr/0593-distribute-font-approval-cli.md, with the JSON Lines of
# docs/adr/0591-build-with-externally-approved-font-inputs.md).
#
#   font-approval.sh GOLEM
#
# It copies the project of testdata/font-approval with a font and its
# license from modules/golem-font/test/fonts, puts a previous PDF, HTML
# and EPUB in build/, and runs
#   golem build --font-approval --staging-dir DIR --format json
#     --target pdf --target html --target epub
# answering the plan on the standard input of the same process: it approves
# it, rejects it, replaces the font after the plan, answers another plan and
# answers with another version. Then it builds without --font-approval and
# its standard input closed. It needs no network.
#
# smoke.sh runs it, in the release runners and in the alpine and
# debian:stable-slim containers, so it uses only POSIX sh, mkfifo, sed,
# grep, find, sort and sha256sum (or shasum).
set -eu
HERE=$(cd "$(dirname "$0")" && pwd)
ROOT=$(cd "$HERE/../.." && pwd)
[ $# -eq 1 ] || {
  echo "usage: font-approval.sh GOLEM" >&2
  exit 2
}
case "$1" in
  /*) GOLEM=$1 ;;
  *) GOLEM=$(pwd)/$1 ;;
esac
FIXTURE=$HERE/testdata/font-approval
FONTS=$ROOT/modules/golem-font/test/fonts
FONT=fonts/SourceSansPro-Regular.otf
LICENSE=fonts/OFL.txt
WORK=$(mktemp -d)
trap 'rm -rf "${WORK:?}"' EXIT
# a reply to a golem that has already stopped is an error of printf, not
# the end of this script
trap '' PIPE

fail() {
  printf 'font-approval: %s\n' "$*" >&2
  exit 1
}
step() { printf '== %s\n' "$*"; }
sha() {
  if command -v sha256sum >/dev/null 2>&1; then sha256sum "$1"; else shasum -a 256 "$1"; fi | cut -d ' ' -f 1
}
# digests DIR: the SHA-256 and the path of each file under DIR, sorted
digests() {
  (cd "$1" && find . -type f | LC_ALL=C sort | while IFS= read -r f; do printf '%s %s\n' "$(sha "$f")" "$f"; done)
}
# value KEY LINE: the string value of "KEY" in the JSON line
value() { printf '%s\n' "$2" | sed -n "s/.*\"$1\":\"\\([^\"]*\\)\".*/\\1/p"; }
# has PATTERN LINE: the JSON line matches the basic regular expression
has() { printf '%s\n' "$2" | grep -q -- "$1"; }

FONT_SHA=$(sha "$FONTS/SourceSansPro-Regular.otf")
LICENSE_SHA=$(sha "$FONTS/OFL.txt")

# project NAME: a copy of the fixture with the font, its license and a
# previous PDF, HTML and EPUB in build/
project() {
  p=$WORK/$1
  cp -R "$FIXTURE" "$p"
  mkdir -p "$p/fonts" "$p/build/pdf" "$p/build/html" "$p/build/epub"
  cp "$FONTS/SourceSansPro-Regular.otf" "$p/$FONT"
  cp "$FONTS/OFL.txt" "$p/$LICENSE"
  printf 'previous PDF\n' >"$p/build/pdf/font-approval.pdf"
  printf 'previous HTML\n' >"$p/build/html/index.html"
  printf 'previous EPUB\n' >"$p/build/epub/font-approval.epub"
}

# exchange NAME REPLY [replace]: runs the build with --font-approval in the
# project NAME and the staging directory NAME-stage; reads the plan into
# PLAN; with "replace", writes other bytes to the font; answers with REPLY
# (approve, reject, other-plan or version-2); reads the rest of the
# standard output into REST and the exit code into CODE.
exchange() {
  name=$1 reply=$2 replace=${3:-}
  p=$WORK/$name
  STAGE=$WORK/$name-stage
  mkdir "$STAGE"
  mkfifo "$WORK/$name.in" "$WORK/$name.out"
  (cd "$p" && exec "$GOLEM" build --font-approval --staging-dir "$STAGE" --format json \
    --target pdf --target html --target epub) <"$WORK/$name.in" >"$WORK/$name.out" 2>"$WORK/$name.err" &
  pid=$!
  exec 3>"$WORK/$name.in" 4<"$WORK/$name.out"
  PLAN=
  IFS= read -r PLAN <&4 || true
  id=$(value planId "$PLAN")
  [ -z "$replace" ] || printf 'replaced font\n' >"$p/$FONT"
  case "$reply" in
    approve) answer="{\"type\":\"font-approval\",\"version\":1,\"planId\":\"$id\",\"approved\":true}" ;;
    reject) answer="{\"type\":\"font-approval\",\"version\":1,\"planId\":\"$id\",\"approved\":false}" ;;
    other-plan) answer="{\"type\":\"font-approval\",\"version\":1,\"planId\":\"other-$id\",\"approved\":true}" ;;
    version-2) answer="{\"type\":\"font-approval\",\"version\":2,\"planId\":\"$id\",\"approved\":true}" ;;
  esac
  printf '%s\n' "$answer" >&3 2>/dev/null || true
  exec 3>&-
  REST=$(cat <&4)
  exec 4<&-
  CODE=0
  wait "$pid" || CODE=$?
  ERR=$(cat "$WORK/$name.err")
}

# check_plan: the plan is of version 1, names the three targets, and lists
# the font with its SHA-256 for each use, with the license for HTML and EPUB
check_plan() {
  [ -n "$PLAN" ] || fail "no plan on the standard output (exit code $CODE): $ERR"
  [ "$(value type "$PLAN")" = font-plan ] || fail "the first line is not a font-plan: $PLAN"
  has '"version":1[,}]' "$PLAN" || fail "the plan is not of version 1: $PLAN"
  [ -n "$(value planId "$PLAN")" ] || fail "the plan has no planId: $PLAN"
  for t in pdf html epub; do
    has "\"targets\":\\[[^]]*\"$t\"" "$PLAN" || fail "the plan does not name the target $t: $PLAN"
  done
  has "\"sha256\":\"$FONT_SHA\"" "$PLAN" || fail "the plan does not give the SHA-256 of $FONT: $PLAN"
  has "\"sha256\":\"$LICENSE_SHA\"" "$PLAN" || fail "the plan does not give the SHA-256 of $LICENSE: $PLAN"
  has '"use":"pdf-subset"' "$PLAN" || has '"use":"pdf-whole"' "$PLAN" || fail "the plan has no font embedded in the PDF: $PLAN"
  for u in html-bundle epub-bundle; do
    has "\"use\":\"$u\"" "$PLAN" || fail "the plan has no font of the use $u: $PLAN"
  done
}

# stopped NAME BEFORE: the build failed with G08126, gave no completion,
# wrote nothing to the staging directory and left build/ as BEFORE
stopped() {
  [ "$CODE" -ne 0 ] || fail "$1: golem exited with 0"
  [ -z "$REST" ] || fail "$1: golem wrote after the plan: $REST"
  [ -z "$(ls -A "$STAGE")" ] || fail "$1: golem wrote to the staging directory: $(ls -A "$STAGE")"
  [ "$(digests "$WORK/$1/build")" = "$2" ] || fail "$1: the previous output in build/ changed"
  printf '%s\n' "$ERR" | grep -q G08126 || fail "$1: the diagnostics do not have G08126: $ERR"
}

step "root ADR 0593 I1, I2: approving the plan of PDF, HTML and EPUB writes them to the staging directory only"
project approve
BEFORE=$(digests "$WORK/approve/build")
exchange approve approve
check_plan
[ "$CODE" -eq 0 ] || fail "approve: golem exited with $CODE: $ERR"
[ "$(printf '%s\n' "$REST" | grep -c '')" -eq 1 ] || fail "approve: not one line after the plan: $REST"
[ "$(value type "$REST")" = build-complete ] || fail "approve: the second line is not a build-complete: $REST"
has '"version":1[,}]' "$REST" || fail "approve: the completion is not of version 1: $REST"
[ "$(value planId "$REST")" = "$(value planId "$PLAN")" ] || fail "approve: the planId of the completion differs: $REST"
FILES=$(printf '%s\n' "$REST" | sed -n 's/.*"files":\[\([^]]*\)\].*/\1/p' | tr ',' '\n' | sed 's/^"//; s/"$//' | LC_ALL=C sort)
[ -n "$FILES" ] || fail "approve: the completion lists no files: $REST"
if printf '%s\n' "$FILES" | grep -q -e '^/' -e '^\.\./' -e '/\.\./'; then
  fail "approve: a file is not relative to the staging directory: $FILES"
fi
[ "$(cd "$STAGE" && find . -type f | sed 's,^\./,,' | LC_ALL=C sort)" = "$FILES" ] ||
  fail "approve: the files in the staging directory are not those of the completion: $FILES"
for pattern in '^build/pdf/[^/]*\.pdf$' '^build/html/index\.html$' '^build/epub/[^/]*\.epub$' \
  "^build/html/$FONT\$" "^build/html/$LICENSE\$"; do
  printf '%s\n' "$FILES" | grep -q "$pattern" || fail "approve: no file matches $pattern: $FILES"
done
[ "$(sha "$STAGE/build/html/$FONT")" = "$FONT_SHA" ] || fail "approve: the HTML bundles other bytes than $FONT"
[ "$(digests "$WORK/approve/build")" = "$BEFORE" ] || fail "approve: the previous output in build/ changed"

step "root ADR 0593 I2, I3: rejecting the plan keeps the previous output"
project reject
BEFORE=$(digests "$WORK/reject/build")
exchange reject reject
check_plan
stopped reject "$BEFORE"

step "root ADR 0593 I2, I3: replacing the font after the plan keeps the previous output"
project replace
BEFORE=$(digests "$WORK/replace/build")
exchange replace approve replace
check_plan
stopped replace "$BEFORE"

step "root ADR 0593 I2, I3: an approval of another plan keeps the previous output"
project other-plan
BEFORE=$(digests "$WORK/other-plan/build")
exchange other-plan other-plan
check_plan
stopped other-plan "$BEFORE"

step "root ADR 0593 I2, I3: an approval of another version keeps the previous output"
project version-2
BEFORE=$(digests "$WORK/version-2/build")
exchange version-2 version-2
check_plan
stopped version-2 "$BEFORE"

step "root ADR 0593 I4: a build without --font-approval does not read the standard input and writes build/"
project plain
rm -rf "$WORK/plain/build"
CODE=0
(cd "$WORK/plain" && exec "$GOLEM" build --format json --target pdf --target html --target epub) \
  <&- >"$WORK/plain.out" 2>"$WORK/plain.err" || CODE=$?
[ "$CODE" -eq 0 ] || fail "plain: golem exited with $CODE: $(cat "$WORK/plain.err")"
[ ! -s "$WORK/plain.out" ] || fail "plain: golem wrote to the standard output: $(cat "$WORK/plain.out")"
for pattern in 'build/pdf/*.pdf' 'build/html/index.html' 'build/epub/*.epub'; do
  # shellcheck disable=SC2086 # the pattern is expanded on purpose
  set -- "$WORK"/plain/$pattern
  [ -f "$1" ] || fail "plain: no $pattern"
done
step "font approval ok"
