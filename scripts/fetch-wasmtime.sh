#!/bin/sh
# Downloads the wasmtime C API for this platform into third_party/wasmtime
# and checks its SHA-256 (golem-plugin ADR 0001: wasmtime 48.0.12).
# On musl (Alpine), for which the glibc archives cannot be linked, it uses
# the musl archives of the same release (docs/adr/0004).
#
#   fetch-wasmtime.sh             fetch, or use third_party/wasmtime
#   fetch-wasmtime.sh --expected  print the VERSION line it expects
#
# third_party/wasmtime/VERSION holds the name of the archive and its
# SHA-256. The directory is used as it is only when both are those of this
# script; otherwise the archive is unpacked again (docs/adr/0044). The
# archive is kept in GOLEM_DOWNLOADS (third_party/downloads by default),
# which CI caches; scripts/ci/fetch-url.sh fetches it, with retries, only
# when the archive there is not of the SHA-256 below (docs/adr/0243).
set -eu
EXPECTED_ONLY=false
case ${1:-} in
  --expected) EXPECTED_ONLY=true ;;
  "") ;;
  *) echo "usage: fetch-wasmtime.sh [--expected]" >&2; exit 2 ;;
esac
VERSION=48.0.12
ROOT=$(cd "$(dirname "$0")/.." && pwd)
is_musl() {
  [ -f /etc/alpine-release ] || { ldd --version 2>&1 || true; } | grep -q musl
}
case "$(uname -s)-$(uname -m)" in
  Darwin-arm64) ARCH=aarch64-macos; SHA=68d78134443917d4b57c32c5c899f48a78d0c0916c82f12e448ee52ada45876d ;;
  Linux-x86_64)
    if is_musl; then ARCH=x86_64-musl; SHA=e5582b14fa50da122321c42cb3d51c6d2d321ccd49e04aa184fa70de51d129d1; else ARCH=x86_64-linux; SHA=90dc896b79480ac4725cad43cb2a3b9173eaf7501e3bdae919dc1c285723455c; fi ;;
  Linux-aarch64)
    if is_musl; then ARCH=aarch64-musl; SHA=cd028a58b77486ee628033aa02be77965f7e91b3105eb089db22afcefa3938d8; else ARCH=aarch64-linux; SHA=2c2407ed739838156898a7b07f66ff79785a50ecf05340e942b3ea5f29057423; fi ;;
  *) echo "unsupported platform: $(uname -s)-$(uname -m)" >&2; exit 1 ;;
esac
NAME=wasmtime-v$VERSION-$ARCH-c-api
if [ "$EXPECTED_ONLY" = true ]; then printf '%s %s\n' "$NAME" "$SHA"; exit 0; fi
DEST=$ROOT/third_party/wasmtime
write_local() {
  # cabal needs absolute paths for libraries of a registered package
  LOCAL=$ROOT/cabal.project.local
  if ! grep -q "third_party/wasmtime" "$LOCAL" 2>/dev/null; then
    printf '\n-- written by scripts/fetch-wasmtime.sh\npackage golem-plugin\n  extra-include-dirs: %s/include\n  extra-lib-dirs: %s/lib\n' "$DEST" "$DEST" >> "$LOCAL"
  fi
}
if [ -f "$DEST/VERSION" ] && [ "$(cat "$DEST/VERSION")" = "$NAME $SHA" ]; then write_local; exit 0; fi
ARCHIVE=${GOLEM_DOWNLOADS:-$ROOT/third_party/downloads}/$NAME.tar.xz
sh "$ROOT/scripts/ci/fetch-url.sh" "$ARCHIVE" "$SHA" "https://github.com/bytecodealliance/wasmtime/releases/download/v$VERSION/$NAME.tar.xz"
TMP=$(mktemp -d)
trap 'rm -rf "${TMP:?}"' EXIT
mkdir -p "$TMP/x"
tar -xf "$ARCHIVE" -C "$TMP/x"
rm -rf "${DEST:?}"
mkdir -p "$DEST"
cp -R "$TMP/x/$NAME/include" "$DEST/include"
mkdir -p "$DEST/lib"
# link statically: only the archive
cp "$TMP/x/$NAME/lib/libwasmtime.a" "$DEST/lib/"
cp "$TMP/x/$NAME/LICENSE" "$DEST/LICENSE"
echo "$NAME $SHA" > "$DEST/VERSION"
write_local
