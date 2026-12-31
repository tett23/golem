#!/bin/sh
# Self-tests for scripts/publication/run.sh (root ADRs 0677 and 0848).
set -eu

SCRIPT_DIR=$(CDPATH= cd -- "$(dirname -- "$0")" && pwd -P)
RUNNER="$SCRIPT_DIR/run.sh"

TMP_ROOT=$(mktemp -d "${TMPDIR:-/tmp}/golem-pub-test.XXXXXX")
cleanup() {
  rm -rf "$TMP_ROOT"
}
trap cleanup EXIT INT TERM

# Create a deterministic fake golem binary for testing runner invariants independently.
FAKE_GOLEM="$TMP_ROOT/fake-golem"
cat > "$FAKE_GOLEM" <<'EOF'
#!/bin/sh
set -eu
CMD="$1"
shift
case "$CMD" in
  build)
    if [ -f "fail-build" ]; then
      printf '{"diagnostics":[{"severity":"error","code":"G03001","file":"main.gm"}]}\n'
      exit 1
    fi
    if [ -f "dictionary.txt" ] && [ "$(cat dictionary.txt)" != "expected-dict" ]; then
      printf '{"diagnostics":[{"severity":"error","code":"G03423","file":"publication.lock.json"}]}\n'
      exit 1
    fi
    pub=""
    while [ "$#" -gt 0 ]; do
      case "$1" in
        --publication) pub="$2"; shift 2 ;;
        *) shift ;;
      esac
    done
    # as golem: a publication with output has a lock and a folder of its own (root ADR 0848)
    out=build
    lock=$(dirname "$pub")/publication.lock.json
    if grep -q '^output' "$pub"; then
      out=build/editions/$(sed -n 's/^output = "\(.*\)"$/\1/p' "$pub")
      lock="${pub%.*}.edition.lock.json"
    fi
    [ -f "$lock" ] || printf '{"version":1}\n' > "$lock"
    mkdir -p "$out/pdf" "$out/epub"
    [ "$out" = build ] || printf '{"version":1,"publication":"%s"}\n' "$pub" > "$out/edition.json"
    printf '%%PDF-1.4\ndeterministic %s\n' "$out" > "$out/pdf/book.pdf"
    printf 'EPUB-deterministic\n' > "$out/epub/book.epub"
    printf '{"diagnostics":[]}\n'
    ;;
  preflight)
    if [ -f "fail-preflight" ]; then
      printf '{"diagnostics":[{"severity":"error","code":"G09001","file":"main.gm"}]}\n'
      exit 1
    fi
    printf '{"diagnostics":[]}\n'
    ;;
  suite-lock)
    lock_arg=""
    while [ "$#" -gt 0 ]; do
      case "$1" in
        --lock) lock_arg="$2"; shift 2 ;;
        *) shift ;;
      esac
    done
    if [ -n "$lock_arg" ] && grep -q 'invalid-suite-lock' "$lock_arg" 2>/dev/null; then
      printf 'invalid suite.lock.toml\n' >&2
      exit 1
    fi
    ;;
  *)
    exit 2
    ;;
esac
EOF
chmod +x "$FAKE_GOLEM"

tree_hashes() {
  (cd "$1" && find . -type f | sort | while IFS= read -r f; do
    if command -v sha256sum >/dev/null 2>&1; then
      sha256sum "$f"
    else
      shasum -a 256 "$f"
    fi
  done)
}

make_book() {
  d="$1"
  mkdir -p "$d"
  printf 'version = 1\n' > "$d/publication.toml"
  printf '{"version":1}\n' > "$d/publication.lock.json"
  printf 'expected-dict' > "$d/dictionary.txt"
  printf 'hello\n' > "$d/main.gm"
}

# 1. root_adr0677_i1_outputs: two runs produce byte-identical outputs and non-empty report
BOOK1="$TMP_ROOT/book1"
OUT1="$TMP_ROOT/out1"
OUT2="$TMP_ROOT/out2"
make_book "$BOOK1"
"$RUNNER" --input "$BOOK1" --output "$OUT1" --golem "$FAKE_GOLEM" --panini "$TMP_ROOT/no-panini"
"$RUNNER" --input "$BOOK1" --output "$OUT2" --golem "$FAKE_GOLEM" --panini "$TMP_ROOT/no-panini"

H1=$(tree_hashes "$OUT1")
H2=$(tree_hashes "$OUT2")
[ -n "$H1" ] || { printf 'FAIL: empty outputs\n' >&2; exit 1; }
if [ "$H1" != "$H2" ]; then
  printf 'FAIL: outputs differ between two runs\n%s\n---\n%s\n' "$H1" "$H2" >&2
  exit 1
fi
grep -q '"publishable": true' "$OUT1/report.json"

# 2. root_adr0677_i2_inputs: external symlink, modified dictionary, missing lock leave input untouched
BEFORE=$(tree_hashes "$BOOK1")
ln -s /etc/passwd "$BOOK1/escape.gm"
if "$RUNNER" --input "$BOOK1" --output "$TMP_ROOT/out-sym" --golem "$FAKE_GOLEM" --panini "$TMP_ROOT/no-panini" 2>/dev/null; then
  printf 'FAIL: symlink input was accepted\n' >&2
  exit 1
fi
rm "$BOOK1/escape.gm"
AFTER=$(tree_hashes "$BOOK1")
[ "$BEFORE" = "$AFTER" ] || { printf 'FAIL: input modified on symlink failure\n' >&2; exit 1; }

printf 'tampered-dict' > "$BOOK1/dictionary.txt"
BEFORE_TAMPER=$(tree_hashes "$BOOK1")
if "$RUNNER" --input "$BOOK1" --output "$TMP_ROOT/out-dict" --golem "$FAKE_GOLEM" --panini "$TMP_ROOT/no-panini" 2>/dev/null; then
  printf 'FAIL: tampered dictionary was accepted\n' >&2
  exit 1
fi
AFTER_TAMPER=$(tree_hashes "$BOOK1")
[ "$BEFORE_TAMPER" = "$AFTER_TAMPER" ] || { printf 'FAIL: input modified on dictionary failure\n' >&2; exit 1; }

printf 'expected-dict' > "$BOOK1/dictionary.txt"
printf 'invalid-suite-lock\n' > "$BOOK1/suite.lock.toml"
BEFORE_SUITE=$(tree_hashes "$BOOK1")
if "$RUNNER" --input "$BOOK1" --output "$TMP_ROOT/out-suite" --golem "$FAKE_GOLEM" --panini "$TMP_ROOT/no-panini" 2>/dev/null; then
  printf 'FAIL: invalid suite.lock.toml was accepted\n' >&2
  exit 1
fi
AFTER_SUITE=$(tree_hashes "$BOOK1")
[ "$BEFORE_SUITE" = "$AFTER_SUITE" ] || { printf 'FAIL: input modified on suite.lock.toml failure\n' >&2; exit 1; }
rm "$BOOK1/suite.lock.toml"

# 3. root_adr0677_a1_handoff: failing preflight keeps diagnostics and fails; fixing passes
BOOK_FIX="$TMP_ROOT/book-fix"
OUT_FAIL="$TMP_ROOT/out-fail"
OUT_PASS="$TMP_ROOT/out-pass"
make_book "$BOOK_FIX"
: > "$BOOK_FIX/fail-preflight"
if "$RUNNER" --input "$BOOK_FIX" --output "$OUT_FAIL" --golem "$FAKE_GOLEM" --panini "$TMP_ROOT/no-panini" 2>/dev/null; then
  printf 'FAIL: failing preflight should exit non-zero\n' >&2
  exit 1
fi
[ -f "$OUT_FAIL/preflight.json" ] || { printf 'FAIL: preflight.json missing on failure\n' >&2; exit 1; }
grep -q 'G09001' "$OUT_FAIL/preflight.json"
grep -q '"publishable": false' "$OUT_FAIL/report.json"

rm "$BOOK_FIX/fail-preflight"
"$RUNNER" --input "$BOOK_FIX" --output "$OUT_PASS" --golem "$FAKE_GOLEM" --panini "$TMP_ROOT/no-panini"
grep -q '"publishable": true' "$OUT_PASS/report.json"

# 4. root_adr0848_i4_lock, root_adr0848_a1_editions: a publication with output is
# read with its own lock, and its outputs are taken from its folder
BOOK_ED="$TMP_ROOT/book-editions"
make_book "$BOOK_ED"
mkdir -p "$BOOK_ED/editions" "$BOOK_ED/build/editions/stale/pdf"
printf '{"version":1,"publication":"editions/stale.toml"}\n' > "$BOOK_ED/build/editions/stale/edition.json"
printf 'version = 1\noutput = "bunko"\n' > "$BOOK_ED/editions/bunko.toml"
printf '{"version":1}\n' > "$BOOK_ED/editions/publication.lock.json"
if "$RUNNER" --input "$BOOK_ED" --output "$TMP_ROOT/out-ed-lock" --publication editions/bunko.toml --golem "$FAKE_GOLEM" --panini "$TMP_ROOT/no-panini" 2> "$TMP_ROOT/ed-lock.log"; then
  printf 'FAIL: the lock of another publication was accepted for an edition\n' >&2
  exit 1
fi
grep -q 'missing editions/bunko.edition.lock.json' "$TMP_ROOT/ed-lock.log"
rm "$BOOK_ED/editions/publication.lock.json"
printf '{"version":1}\n' > "$BOOK_ED/editions/bunko.edition.lock.json"
"$RUNNER" --input "$BOOK_ED" --output "$TMP_ROOT/out-ed" --publication editions/bunko.toml --golem "$FAKE_GOLEM" --panini "$TMP_ROOT/no-panini"
grep -q 'build/editions/bunko$' "$TMP_ROOT/out-ed/pdf/book.pdf"
[ -f "$TMP_ROOT/out-ed/epub/book.epub" ] || { printf 'FAIL: the EPUB of the edition is missing\n' >&2; exit 1; }
grep -q '"publishable": true' "$TMP_ROOT/out-ed/report.json"
"$RUNNER" --input "$BOOK_ED" --output "$TMP_ROOT/out-book" --golem "$FAKE_GOLEM" --panini "$TMP_ROOT/no-panini"
grep -q 'deterministic build$' "$TMP_ROOT/out-book/pdf/book.pdf"
rm "$BOOK_ED/editions/bunko.edition.lock.json" "$BOOK_ED/build/editions/stale/edition.json"
if "$RUNNER" --input "$BOOK_ED" --output "$TMP_ROOT/out-ed-none" --publication editions/bunko.toml --golem "$FAKE_GOLEM" --panini "$TMP_ROOT/no-panini" 2>/dev/null; then
  printf 'FAIL: an edition without a lock was accepted\n' >&2
  exit 1
fi

printf 'PASS: root_adr0677_i1_outputs, root_adr0677_i2_inputs, root_adr0677_a1_handoff, root_adr0848_i4_lock, root_adr0848_a1_editions\n'
