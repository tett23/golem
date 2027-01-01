#!/bin/sh
# Prepare the bundled inputs for the examples under examples/.
# Usage: sh examples/prepare.sh [PATH...]
# Without arguments, prepares every example under examples/.
set -eu

examples=$(CDPATH= cd -- "$(dirname -- "$0")" && pwd)
root=$(CDPATH= cd -- "$examples/.." && pwd)
driver=$examples/driver
japanese=$root/samples/kanikosen/fonts
tempest=$root/samples/tempest/fonts
latin=$root/modules/golem-font/test/fonts

# Verify the plugin against the project's lock before writing any cache entry.
plugin=$root/extensions/glossary.wasm
expected=$(awk -F '"' '/^sha256 = / { print $2 }' "$driver/epub-forms/plugins.lock")
if command -v sha256sum >/dev/null 2>&1; then
  checksum=$(sha256sum "$plugin")
else
  checksum=$(shasum -a 256 "$plugin")
fi
actual=${checksum%% *}
if [ "$actual" != "$expected" ]; then
  printf '%s\n' 'glossary.wasm does not match examples/driver/epub-forms/plugins.lock.' >&2
  exit 1
fi

sh "$root/scripts/fixtures/copy-fonts.sh"

copy_test_fonts() {
  mkdir -p "$1/fonts"
  cp "$japanese/NotoSerifJP-Regular.otf" "$1/fonts/ja.otf"
  cp "$latin/SourceSansPro-Regular.otf" "$1/fonts/latin.otf"
}

copy_vertical_multicol_fonts() {
  copy_test_fonts "$1"
  cp "$tempest/SourceSerifVariable-Roman.ttf" "$1/fonts/var-latin.ttf"
}

copy_migration_fonts() {
  copy_test_fonts "$1"
  cp "$root/samples/math/fonts/STIX2Math.otf" "$1/fonts/math.otf"
  cp "$root/samples/math/fonts/SourceCodePro-Regular.otf" "$1/fonts/code.otf"
}

prepare_specimen() {
  copy_test_fonts "$1"
  case "$1" in
    "$driver/specimens/dakuten/horizontal" | "$driver/specimens/dakuten/vertical")
      cp "$latin/SourceHanSans-Regular_subset.otf" "$1/fonts/substitute.otf"
      ;;
  esac
}

prepare_font_licenses() {
  copy_test_fonts "$driver/font-licenses"
  cp "$japanese/LICENSE-NotoSerifJP.txt" "$driver/font-licenses/fonts/LICENSE-ja.txt"
  cp "$latin/OFL.txt" "$driver/font-licenses/fonts/LICENSE-latin.md"
}

prepare_epub_forms() {
  # Verify the plugin against the project's lock before writing any cache entry.
  plugin=$root/extensions/glossary.wasm
  expected=$(awk -F '"' '/^sha256 = / { print $2 }' "$driver/epub-forms/plugins.lock")
  if command -v sha256sum >/dev/null 2>&1; then
    checksum=$(sha256sum "$plugin")
  else
    checksum=$(shasum -a 256 "$plugin")
  fi
  actual=${checksum%% *}
  if [ "$actual" != "$expected" ]; then
    printf '%s\n' 'glossary.wasm does not match examples/driver/epub-forms/plugins.lock.' >&2
    exit 1
  fi

  cache=${XDG_CACHE_HOME:-"$HOME/.cache"}/golem/plugins
  mkdir -p "$cache"
  staged=$(mktemp "$cache/.glossary.XXXXXX")
  trap 'rm -f "$staged"' EXIT HUP INT TERM
  cp "$plugin" "$staged"
  mv "$staged" "$cache/$expected.wasm"
  trap - EXIT HUP INT TERM
}

prepare_pd_en() {
  mkdir -p "$1/fonts"
  cp "$tempest/SourceSerifVariable-Roman.ttf" "$tempest/LICENSE-SourceSerif.txt" "$1/fonts/"
}

prepare_pd_ja() {
  mkdir -p "$1/fonts"
  cp "$japanese/NotoSerifJP-Regular.otf" "$japanese/LICENSE-NotoSerifJP.txt" "$1/fonts/"
}

prepare_single_page() {
  mkdir -p "$driver/single-page/fonts"
  cp "$japanese/NotoSerifJP-Regular.otf" "$driver/single-page/fonts/ja.otf"
  cp "$japanese/LICENSE-NotoSerifJP.txt" "$driver/single-page/fonts/"
}

prepare_all_specimens() {
  find "$driver/specimens" -name manifest.toml -type f -print | while IFS= read -r manifest; do
    prepare_specimen "${manifest%/manifest.toml}"
  done
}

prepare_all() {
  sh "$root/scripts/fixtures/copy-fonts.sh"
  for name in book-filters code-colors complex-horizontal complex-mixed-direction complex-vertical conformance figures int-width languages page-rounds; do
    copy_test_fonts "$driver/$name"
  done
  copy_vertical_multicol_fonts "$driver/complex-vertical-multicol"
  prepare_font_licenses
  prepare_all_specimens
  prepare_epub_forms
  copy_test_fonts "$driver/emet-samples/auto-tcy-digits"
  for name in migration-markdown-mermaid migration-latex-tikz; do
    copy_migration_fonts "$examples/$name"
  done
}

prepare_target() {
  target=$(CDPATH= cd -- "$1" && pwd)
  case "$target" in
    "$examples" | "$driver")
      prepare_all
      ;;
    "$driver/book-filters" | "$driver/code-colors" | "$driver/complex-horizontal" | "$driver/complex-mixed-direction" | \
    "$driver/complex-vertical" | "$driver/conformance" | "$driver/figures" | \
    "$driver/int-width" | "$driver/languages" | "$driver/page-rounds")
      copy_test_fonts "$target"
      ;;
    "$driver/complex-vertical-multicol")
      copy_vertical_multicol_fonts "$target"
      ;;
    "$driver/font-licenses")
      prepare_font_licenses
      ;;
    "$driver/epub-forms")
      prepare_epub_forms
  copy_test_fonts "$driver/emet-samples/auto-tcy-digits"
      ;;
    "$driver/single-page")
      prepare_single_page
      ;;
    "$driver/pd")
      for book in merry-wives frogs snark elements-of-style nightmare-abbey; do
        prepare_pd_en "$driver/pd/$book"
      done
      for book in koya-hijiri ichiaku-no-suna haru-to-shura taira-no-masakado ushiyama-hotel; do
        prepare_pd_ja "$driver/pd/$book"
      done
      ;;
    "$driver/pd/merry-wives" | "$driver/pd/frogs" | "$driver/pd/snark" | \
    "$driver/pd/elements-of-style" | "$driver/pd/nightmare-abbey")
      prepare_pd_en "$target"
      ;;
    "$driver/pd/koya-hijiri" | "$driver/pd/ichiaku-no-suna" | \
    "$driver/pd/haru-to-shura" | "$driver/pd/taira-no-masakado" | \
    "$driver/pd/ushiyama-hotel")
      prepare_pd_ja "$target"
      ;;
    "$driver/specimens")
      prepare_all_specimens
      ;;
    "$driver/specimens/"*)
      if [ -f "$target/manifest.toml" ]; then
        prepare_specimen "$target"
      else
        find "$target" -name manifest.toml -type f -print | while IFS= read -r manifest; do
          prepare_specimen "${manifest%/manifest.toml}"
        done
      fi
      ;;
    "$examples/migration-markdown-mermaid" | "$examples/migration-latex-tikz")
      copy_migration_fonts "$target"
      ;;
    "$driver/sample" | "$driver/bibliographies" | \
    "$driver"/functions | "$driver/emet-samples" | \
    "$examples/emet-generative-art")
      ;;
    "$driver/emet-samples/auto-tcy-digits")
      copy_test_fonts "$target"
      ;;
    *)
      printf 'Unknown example directory: %s\n' "$1" >&2
      exit 1
      ;;
  esac
}

if [ "$#" -eq 0 ]; then
  prepare_all
else
  for arg in "$@"; do
    prepare_target "$arg"
  done
fi
