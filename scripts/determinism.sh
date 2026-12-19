#!/bin/sh
# Builds the fixed inputs and prints the SHA-256 of every output file, and
# of the stdout and the stderr of each `golem build --format json` with its
# exit code. CI runs this on x86-64 and aarch64 and compares the lists
# (docs/adr/0001, docs/adr/0002, docs/adr/0071, golem-eval ADR 0001). The
# two manuals are inputs too: they are built with their fonts, which are
# fetched once, and left in manual/build and manual-dev/build for CI to
# upload (docs/adr/0022, docs/adr/0024). scripts/manual/build.sh fails a
# manual on any diagnostic, so only their files are listed.
#
# The lines are `<SHA-256>  <input>/<file>`, `<SHA-256>  <input>/stdout`,
# `<SHA-256>  <input>/stderr` and `exit <code>  <input>`.
#
# --no-manuals leaves the manuals out. Their colophons have the commit, so
# their lines change with every commit; the list without them is the one
# that CI compares with the committed scripts/determinism/hashes.txt
# (docs/adr/0173). The visual regression test compares their pages.
#
# GOLEM chooses the golem to run. For the tests: GOLEM_MANUAL_ROOT is the
# folder that holds the manuals, as in scripts/manual/build.sh.
set -eu
MANUALS_TOO=1
case "${1:-}" in
  "") ;;
  --no-manuals) MANUALS_TOO=0 ;;
  *)
    printf 'determinism.sh: unknown option: %s\n' "$1" >&2
    exit 2
    ;;
esac
if command -v sha256sum >/dev/null 2>&1; then SHA="sha256sum"; else SHA="shasum -a 256"; fi
GOLEM=${GOLEM:-golem}
ROOT=$(cd "$(dirname "$0")/.." && pwd)
MANUALS=$(cd "${GOLEM_MANUAL_ROOT:-$ROOT}" && pwd)
WORK=$(mktemp -d)
trap 'rm -rf "$WORK"' EXIT

sha() { $SHA "$1" | cut -d' ' -f1; }

# files NAME DIR: the SHA-256 of every file under DIR/build
files() {
  [ -d "$2/build" ] || return 0
  (cd "$2" && find build -type f | LC_ALL=C sort | while read -r f; do
    printf '%s  %s\n' "$(sha "$f")" "$1/$f"
  done)
}

# build NAME DIR [ARG...]: builds DIR with the ARGs and lists its files, the
# SHA-256 of stdout and of stderr, and the exit code, which may be other
# than 0 (the input diagnostics ends in an error)
build() {
  name=$1 dir=$2
  shift 2
  rm -rf "$dir/build"
  code=0
  (cd "$dir" && "$GOLEM" build --format json "$@" >"$WORK/stdout" 2>"$WORK/stderr") || code=$?
  files "$name" "$dir"
  printf '%s  %s\n' "$(sha "$WORK/stdout")" "$name/stdout"
  printf '%s  %s\n' "$(sha "$WORK/stderr")" "$name/stderr"
  printf 'exit %s  %s\n' "$code" "$name"
}

for project in "$ROOT/scripts/determinism" "$ROOT/examples/driver/sample" "$ROOT/examples/driver/functions" "$ROOT/examples/driver/emet-samples" "$ROOT/examples/driver/bundled"; do
  build "$(basename "$project")" "$project" --target html --target epub --target text
  rm -rf "$project/build"
done
# the PDF path: Noto Serif JP of the kanikosen fixture, which has every
# character of the sample (docs/adr/0081), and Source Sans Pro of golem-font
cp -R "$ROOT/examples/driver/sample" "$WORK/pdf"
mkdir -p "$WORK/pdf/fonts"
cp "$ROOT/samples/kanikosen/fonts/NotoSerifJP-Regular.otf" "$WORK/pdf/fonts/ja.otf"
cp "$ROOT/modules/golem-font/test/fonts/SourceSansPro-Regular.otf" "$WORK/pdf/fonts/latin.otf"
cp "$ROOT/scripts/determinism/pdf-style.toml" "$WORK/pdf/style.toml"
# with the PDF for the screen of the same layout (root ADR 0431)
build pdf "$WORK/pdf" --target pdf --target pdf-screen
# the two books that combine the features (docs/adr/0175), and the book of
# two book filters applied in their order (root ADR 0610), to every target,
# with the same fonts
for book in complex-vertical complex-horizontal complex-vertical-multicol complex-mixed-direction book-filters; do
  cp -R "$ROOT/examples/driver/$book" "$WORK/$book"
  rm -rf "$WORK/$book/build"
  mkdir -p "$WORK/$book/fonts"
  cp "$ROOT/samples/kanikosen/fonts/NotoSerifJP-Regular.otf" "$WORK/$book/fonts/ja.otf"
  cp "$ROOT/modules/golem-font/test/fonts/SourceSansPro-Regular.otf" "$WORK/$book/fonts/latin.otf"
  if [ "$book" = complex-vertical-multicol ]; then
    cp "$ROOT/samples/tempest/fonts/SourceSerifVariable-Roman.ttf" "$WORK/$book/fonts/var-latin.ttf"
  fi
  build "$book" "$WORK/$book" --target pdf --target html --target epub --target text
done
# the Markdown (root ADR 0606), in builds of their own so that the lines
# of the builds above do not change
build sample-markdown "$ROOT/examples/driver/sample" --target markdown
rm -rf "$ROOT/examples/driver/sample/build"
build complex-horizontal-markdown "$WORK/complex-horizontal" --target markdown
# the four résumés of the paths, the frames of images and the master pages
# chosen by the manuscript (root ADR 0525, 0527, 0530), with the font that
# samples/resumes/prepare-fonts.sh copies
cp -R "$ROOT/samples/resumes" "$WORK/resumes"
rm -rf "$WORK/resumes/build" "$WORK/resumes/fonts"
sh "$WORK/resumes/prepare-fonts.sh" "$ROOT"
build resumes "$WORK/resumes" --target pdf
# the input that gives diagnostics and ends in an error (docs/adr/0029,
# docs/adr/0071)
cp -R "$ROOT/scripts/env-determinism/diagnostics" "$WORK/diagnostics"
build diagnostics "$WORK/diagnostics"
# the commands that bundled Emet implements, each with a diagnostic (root
# ADR 0611)
cp -R "$ROOT/modules/golem-driver/test/fixtures/bundled-diagnostics" "$WORK/bundled-diagnostics"
build bundled-diagnostics "$WORK/bundled-diagnostics" --target html --target epub --target text
# the manuals (docs/adr/0022, docs/adr/0024)
[ "$MANUALS_TOO" = 1 ] || exit 0
GOLEM=$GOLEM sh "$ROOT/scripts/manual/build.sh" manual manual-dev
for manual in manual manual-dev; do
  files "$manual" "$MANUALS/$manual"
done
