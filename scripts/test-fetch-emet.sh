#!/bin/sh
# Tests of scripts/fetch-emet.sh (root ADR 0659 A2): the native and the
# wasm32-wasip1 packages of emet are built from the pinned commits in a
# copy of the script in a temporary directory, a changed upstream archive
# is rejected before the build, and a package that is there is used without
# Cargo or the network. It uses the network, rustup and Cargo; the emet job
# of .github/workflows/ci.yml runs it.
#
#   GOLEM_DOWNLOADS  the directory of the downloaded archives
#                    (default: third_party/downloads of this checkout)
set -eu
ROOT=$(cd "$(dirname "$0")/.." && pwd)
DOWNLOADS=${GOLEM_DOWNLOADS:-$ROOT/third_party/downloads}
case "$DOWNLOADS" in /*) ;; *) DOWNLOADS=$PWD/$DOWNLOADS ;; esac
TMP=$(mktemp -d)
trap 'rm -rf "${TMP:?}"' EXIT
fail() {
  printf 'FAIL: test-fetch-emet: %s\n' "$1" >&2
  exit 1
}
mkdir -p "$TMP/scripts/ci"
cp "$ROOT/scripts/fetch-emet.sh" "$TMP/scripts/" || fail "scripts/fetch-emet.sh is missing"
cp "$ROOT/scripts/ci/fetch-url.sh" "$TMP/scripts/ci/"
cd "$TMP"

# --path prints the directory of each target and writes nothing.
native=$(sh scripts/fetch-emet.sh --path) || fail "--path failed"
wasi=$(sh scripts/fetch-emet.sh --path --wasm) || fail "--path --wasm failed"
[ "$wasi" = "$TMP/third_party/emet/wasm32-wasip1" ] || fail "--path --wasm printed $wasi"
[ "$native" != "$wasi" ] || fail "the native and the WASI packages share $native"
cli=$(sh scripts/fetch-emet.sh --path --cli) || fail "--path --cli failed"
[ "$cli" = "$TMP/third_party/hosttools/emet/${native##*/}" ] || fail "--path --cli printed $cli"
[ ! -e third_party ] || fail "--path wrote third_party"
if sh scripts/fetch-emet.sh --target ../unexpected 2>/dev/null; then
  fail "a target outside the list was accepted"
fi
if sh scripts/fetch-emet.sh --wasm extra 2>/dev/null; then
  fail "an extra argument was accepted"
fi

if sh scripts/fetch-emet.sh --cli --wasm 2>/dev/null; then
  fail "--cli and --wasm together were accepted"
fi

# A changed upstream archive is rejected before the build starts.
mkdir bin
cat >bin/curl <<'EOF_CURL'
#!/bin/sh
while [ "$1" != -o ]; do shift; done
printf '%s\n' corrupt >"$2"
EOF_CURL
chmod +x bin/curl
if PATH="$TMP/bin:$PATH" GOLEM_DOWNLOADS="$TMP/corrupt" sh scripts/fetch-emet.sh >"$TMP/corrupt.log" 2>&1; then
  fail "a corrupt archive was accepted"
fi
grep -q 'SHA-256 mismatch' "$TMP/corrupt.log" || fail "a corrupt archive failed without a SHA-256 mismatch: $(cat "$TMP/corrupt.log")"
[ ! -e "$native" ] || fail "a corrupt archive left $native"
rm bin/curl

# The native and the WASI packages build at the same time from the same
# archives.
GOLEM_DOWNLOADS=$DOWNLOADS sh scripts/fetch-emet.sh &
native_pid=$!
GOLEM_DOWNLOADS=$DOWNLOADS sh scripts/fetch-emet.sh --wasm &
wasi_pid=$!
result=0
wait "$native_pid" || result=$?
wait "$wasi_pid" || result=$?
[ "$result" -eq 0 ] || fail "a build failed with $result"
for package in "$native" "$wasi"; do
  for file in VERSION include/emet.h lib/libemet.a LICENSE Unicode-LICENSE.txt mimoid-LICENSE; do
    [ -s "$package/$file" ] || fail "$package/$file is missing or empty"
  done
  [ ! -e "$package/rust" ] || fail "$package/rust is there without GOLEM_EMET_LICENSES=1"
  ar -t "$package/lib/libemet.a" >/dev/null || fail "$package/lib/libemet.a is not an archive"
done
cmp -s "$native/include/emet.h" "$wasi/include/emet.h" || fail "the headers of the two packages differ"
if cmp -s "$native/lib/libemet.a" "$wasi/lib/libemet.a"; then
  fail "the native and the WASI archives are the same"
fi

# GOLEM_EMET_LICENSES=1 adds the documents of the Rust standard library to a
# package that is there, without building it again (root ADR 0781).
printf '#!/bin/sh\nexit 97\n' >bin/cargo
chmod +x bin/cargo
PATH="$TMP/bin:$PATH" GOLEM_DOWNLOADS=$DOWNLOADS GOLEM_EMET_LICENSES=1 sh scripts/fetch-emet.sh ||
  fail "root ADR 0781 I3: GOLEM_EMET_LICENSES=1 failed on a prepared package"
[ -s "$native/rust/COPYRIGHT-library.html" ] || fail "root ADR 0781 I3: no rust/COPYRIGHT-library.html"
[ -n "$(find "$native/rust/licenses" -type f | head -n 1)" ] || fail "root ADR 0781 I3: no file in rust/licenses"

# A package that is there skips Cargo and the downloads, even with a cold
# archive cache.
for tool in cargo curl rustc rustup; do
  printf '#!/bin/sh\nexit 97\n' >"bin/$tool"
  chmod +x "bin/$tool"
done
PATH="$TMP/bin:$PATH" GOLEM_DOWNLOADS="$TMP/empty" sh scripts/fetch-emet.sh || fail "the cached native package was not used"
PATH="$TMP/bin:$PATH" GOLEM_DOWNLOADS="$TMP/empty" sh scripts/fetch-emet.sh --wasm || fail "the cached WASI package was not used"
PATH="$TMP/bin:$PATH" GOLEM_DOWNLOADS="$TMP/empty" GOLEM_EMET_LICENSES=1 sh scripts/fetch-emet.sh ||
  fail "root ADR 0781 I3: the cached native package with rust/ was not used"

# A package without the Unicode license is built again: the build is
# reached, and stops at the fake rustup (root ADR 0781).
rm "$native/Unicode-LICENSE.txt"
result=0
PATH="$TMP/bin:$PATH" GOLEM_DOWNLOADS=$DOWNLOADS sh scripts/fetch-emet.sh 2>/dev/null || result=$?
[ "$result" -eq 97 ] || fail "root ADR 0781 I3: a package without Unicode-LICENSE.txt was not built again (exit code $result)"
printf '%s\n' 'fetch-emet: native and WASI package tests passed'
