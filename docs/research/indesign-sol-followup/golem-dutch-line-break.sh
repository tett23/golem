#!/bin/sh
set -eu

font=${1:?Path to KozMinPr6N-Regular.otf}
output=${2:?Scratch output directory}

mkdir -p "$output"
while IFS='|' read -r tag width word; do
  case_dir="$output/$tag"
  mkdir -p "$case_dir"
  cp "$font" "$case_dir/font.otf"
  printf '[style word: %s]\n' "$word" > "$case_dir/book.gm"
  cat > "$case_dir/manifest.toml" <<'MANIFEST'
chapters = ["book.gm"]
[metadata]
id = "urn:uuid:00000000-0000-4000-8000-000020261206"
title = "Dutch word division"
language = "nl"
date = 2026-12-06
[source]
paragraph-separator = "blank-line"
[targets.pdf]
MANIFEST
  cat > "$case_dir/style.toml" <<STYLE
[page]
size = { width = "270pt", height = "128pt" }
binding = "left"
writing-mode = "horizontal"
[page.grid]
font-size = "1pt"
characters = $width
lines = 6
line-pitch = "13pt"
position = { top = "40pt", gutter = "50pt" }
[fonts.body]
ja = "font.otf"
latin = "font.otf"
[composition]
pretolerance = -1
[paragraph-styles.body]
first-line-indent = "0zw"
align = "left"

[character-styles.word]
size = "10pt"
STYLE
  (cd "$case_dir" && golem build --target pdf --profile prod > build.log 2>&1)
done <<'SAMPLES'
creeren|20|creëren
cafeetje|24|cafeetje
ministeriele|43|ministeriële
pianootje|31|pianootje
koosjer|20|koosjer
creeren-manual|20|cre[shy]ëren
SAMPLES
