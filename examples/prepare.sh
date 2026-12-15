#!/bin/sh
# Prepare the bundled inputs for the driver workspaces.
set -eu

examples=$(CDPATH= cd -- "$(dirname -- "$0")" && pwd)
root=$(CDPATH= cd -- "$examples/.." && pwd)
driver=$examples/driver
japanese=$root/samples/kanikosen/fonts
latin=$root/modules/golem-font/test/fonts

# Verify the plugin against the project's lock before writing any cache entry.
plugin=$root/plugins/wasm/glossary.wasm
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

for name in complex-horizontal complex-vertical conformance figures font-licenses int-width languages; do
  copy_test_fonts "$driver/$name"
done
find "$driver/specimens" -name manifest.toml -type f -print | while IFS= read -r manifest; do
  copy_test_fonts "${manifest%/manifest.toml}"
done
cp "$japanese/LICENSE-NotoSerifJP.txt" "$driver/font-licenses/fonts/LICENSE-ja.txt"
cp "$latin/OFL.txt" "$driver/font-licenses/fonts/LICENSE-latin.md"

cache=${XDG_CACHE_HOME:-"$HOME/.cache"}/golem/plugins
mkdir -p "$cache"
staged=$(mktemp "$cache/.glossary.XXXXXX")
trap 'rm -f "$staged"' EXIT
cp "$plugin" "$staged"
mv "$staged" "$cache/$expected.wasm"
