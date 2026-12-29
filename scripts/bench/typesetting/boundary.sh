#!/bin/sh
# Compare the cases around early release of drawing records (root ADR 0823 A1).
set -eu
[ "$#" -eq 4 ] || { echo "usage: $0 BASE HEAD FIXTURE_ROOT ARTIFACT_DIR" >&2; exit 2; }
base=$1 head=$2 work=$3 result=$4
export LC_ALL=C TZ=UTC

cases='concealed flatten free wrap features galley private-use no-map screen'
mkdir "$work/boundary"
cd "$work/boundary"
mkdir -p common/fonts
cp "$work/manual/fonts/NotoSerifJP-Regular.otf" common/fonts/ja.otf
cp "$work/manual/fonts/SourceSerif4-Regular.otf" common/fonts/latin.otf
cat >common/manifest.toml <<'TOML'
chapters = ["a.gm"]

[metadata]
id = "urn:uuid:11111111-2222-4333-8444-555555555555"
title = "割り付けの再利用"
language = "ja"
date = 2026-12-26

[source]
paragraph-separator = "blank-line"

[targets.pdf]
TOML
cat >common/style.toml <<'TOML'
[page]
size = "A5"
binding = "left"
writing-mode = "horizontal"

[page.grid]
font-size = "13Q"
characters = 20
lines = 15
line-pitch = "22H"
columns = 1
position = { top = "18mm", gutter = "15mm" }

[fonts.body]
ja = "fonts/ja.otf"
latin = "fonts/latin.otf"

[paragraph-styles.body]
first-line-indent = "0zw"
TOML
cat >common/a.gm <<'GOLEM'
比較用の本文。[ref-page final]

@page-break

@label final
改ページ後の本文。
GOLEM
for fixture in $cases; do
  cp -R common "$fixture"
done

cat >concealed/a.gm <<'GOLEM'
Visible [hide width=2zw: HIDDEN TEXT] text.

@page-break

After the break.
GOLEM
printf '\ncolor-glyphs = "flatten"\n' >>flatten/manifest.toml
sed '/^\[page.grid\]$/a\
alignment = "free"
' common/style.toml >free/style.toml
cat >>wrap/style.toml <<'TOML'

[frames.side]
x = "0mm"
y = "18mm"
width = "84mm"
height = "36mm"
wrap = "around"
x-from = "outside"
wrap-gap = "0"

[masters.body]
frames = ["side"]
TOML
cat >>features/style.toml <<'TOML'

[character-styles.rare]
features = ["zzzz"]
TOML
cat >features/a.gm <<'GOLEM'
パ [ruby かな: 仮名] [style rare: 仮名 abc].

@page-break

[style rare: 仮名 abc] [ruby よみ: 読み] パ.
GOLEM

printf '\npdfa = "2a"\n' >>private-use/manifest.toml
printf '\n[color]\nintent = "intent.icc"\n' >>private-use/style.toml
cp "$work/samples/icc/JapanColor2011Coated.icc" private-use/intent.icc
# Two private-use characters, U+E000 and U+E001.
printf '本文\356\200\200。\n\n@page-break\n\n本文\356\200\201。\n' >private-use/a.gm
printf '\n[targets.pdf-screen]\n' >>screen/manifest.toml

compare_variant() (
  fixture=$1 variant=$2 binary=$3
  logs="$result/logs/boundary/$fixture/$variant"
  mkdir -p "$logs"
  cd "$fixture"

  set -- build --format json
  expected_status=0
  case "$fixture" in
    galley) set -- "$@" --galley ;;
    private-use) set -- "$@" --target pdf --source-map; expected_status=1 ;;
    no-map) set -- "$@" --target pdf ;;
    screen) set -- "$@" --target pdf-screen --source-map ;;
    *) set -- "$@" --target pdf --source-map ;;
  esac
  status=0
  "$binary" "$@" +RTS -N1 -RTS >"$logs/stdout.jsonl" 2>"$logs/diagnostics.jsonl" || status=$?
  printf '%s\n' "$status" >"$logs/status"
  mismatch() {
    printf 'boundary %s %s: %s\n' "$fixture" "$variant" "$*" >>"$result/mismatches.txt"
  }
  [ "$status" -eq "$expected_status" ] ||
    mismatch "exit status $status, expected $expected_status"

  : >"$logs/hashes.txt"
  if [ -d build ]; then
    (
      cd build
      find . -type f \( -name '*.pdf' -o -name 'layout-map.json' -o -name 'pages.json' \) -print >"$logs/paths.txt"
      sort -o "$logs/paths.txt" "$logs/paths.txt"
      while IFS= read -r path; do shasum -a 256 "$path" || exit 1; done <"$logs/paths.txt"
    ) >"$logs/hashes.txt"
  fi
  require_output() {
    grep -q "$1" "$logs/hashes.txt" || mismatch "missing $2"
  }
  case "$fixture" in
    private-use)
      if [ -s "$logs/hashes.txt" ]; then mismatch 'unexpected output from rejected PDF/A'; fi
      for code in G07104 U+E000 U+E001; do
        grep -Fq "$code" "$logs/diagnostics.jsonl" || mismatch "missing PDF/A diagnostic $code"
      done
      ;;
    galley)
      require_output '  \./galley/.*\.pdf$' 'galley PDF'
      require_output '  \./galley/layout-map\.json$' 'galley layout map'
      ;;
    screen)
      require_output '  \./pdf-screen/.*\.pdf$' 'screen PDF'
      if grep -q '/layout-map\.json$' "$logs/hashes.txt"; then mismatch 'unexpected screen layout map'; fi
      ;;
    *)
      require_output '  \./pdf/.*\.pdf$' 'print PDF'
      require_output '  \./pdf/pages\.json$' 'print pages'
      case "$fixture" in
        no-map)
          if grep -q '/layout-map\.json$' "$logs/hashes.txt"; then mismatch 'unexpected print layout map'; fi
          ;;
        *) require_output '  \./pdf/layout-map\.json$' 'print layout map' ;;
      esac
      if [ "$fixture" = features ]; then
        grep -Fq G08103 "$logs/diagnostics.jsonl" || mismatch 'missing unsupported feature diagnostic'
      fi
      ;;
  esac
  rm -rf build .golem
)

for fixture in $cases; do
  compare_variant "$fixture" base "$base"
  compare_variant "$fixture" head "$head"
  logs="$result/logs/boundary/$fixture"
  for file in status hashes.txt stdout.jsonl diagnostics.jsonl; do
    if ! cmp -s "$logs/base/$file" "$logs/head/$file"; then
      printf 'boundary %s: %s differs\n' "$fixture" "$file" >>"$result/mismatches.txt"
    fi
  done
  printf 'boundary %s\n' "$fixture"
done
