#!/bin/sh
# Prepare the static library of tett23/emet and its matched C header for
# one target (root ADR 0659): the commits of emet and of its one
# dependency mimoid, the SHA-256 of their source archives and the version
# of Rust are pinned here. Native and WASI have separate directories under
# third_party/emet; a directory whose VERSION matches the pins is used as
# it is, without Cargo or the network.
#
#   fetch-emet.sh [--path] [--wasm | --target RUST_TARGET]
#
#   --path            print the directory of the target and write nothing
#   --wasm            wasm32-wasip1 instead of the native target
#   --target T        an alternate Rust target of the list below
#   GOLEM_DOWNLOADS   the directory of the source archives
#                     (default: third_party/downloads)
#   LLVM_OBJCOPY      the llvm-objcopy that renames the Rust personality
set -eu

ROOT=$(cd "$(dirname "$0")/.." && pwd)
EMET_COMMIT=6e4a76a67bc02fbf06af2c83cdcdb4aad0294ca9
EMET_SHA=79bc109e9b073d1dcb36bbe0c51bd3090e3956d1ba5e1fc287951b54867826a8
MIMOID_COMMIT=6ea4918787ec34c79332f0080c99e4aaa6b58d6c
MIMOID_SHA=a9c7b9e1c4398dcc371580c495f678c558721fc7df71f95c5e0b986e761b5c04
RUST_VERSION=1.100.0

native_target() {
  case "$(uname -s)-$(uname -m)" in
    Darwin-arm64) echo aarch64-apple-darwin ;;
    MINGW*-x86_64|MSYS*-x86_64) echo x86_64-pc-windows-gnu ;;
    Linux-x86_64|Linux-aarch64)
      if [ -f /etc/alpine-release ] || { ldd --version 2>&1 || true; } | grep -q musl; then
        echo "$(uname -m)-unknown-linux-musl"
      else
        echo "$(uname -m)-unknown-linux-gnu"
      fi
      ;;
    *) echo "fetch-emet: unsupported platform $(uname -s)-$(uname -m)" >&2; return 1 ;;
  esac
}

usage() {
  echo "usage: fetch-emet.sh [--path] [--wasm | --target RUST_TARGET]" >&2
  exit 2
}

PATH_ONLY=false
if [ "${1:-}" = --path ]; then PATH_ONLY=true; shift; fi
case "${1:-}" in
  '') [ "$#" -eq 0 ] || usage; TARGET=$(native_target); PROJECTS=cabal.project.local ;;
  --wasm) [ "$#" -eq 1 ] || usage; TARGET=wasm32-wasip1; PROJECTS='cabal.project.wasm.local cabal.project.wasm-tests.local' ;;
  --target) [ "$#" -eq 2 ] || usage; TARGET=$2; PROJECTS='' ;;
  *) usage ;;
esac

case "$TARGET" in
  aarch64-apple-darwin|x86_64-unknown-linux-gnu|aarch64-unknown-linux-gnu|\
  x86_64-unknown-linux-musl|aarch64-unknown-linux-musl|x86_64-pc-windows-gnu|wasm32-wasip1) ;;
  *) echo "fetch-emet: unsupported target $TARGET" >&2; exit 1 ;;
esac

BASE=$ROOT/third_party/emet
DEST=$BASE/$TARGET
if [ "$PATH_ONLY" = true ]; then printf '%s\n' "$DEST"; exit 0; fi
ID="$EMET_COMMIT $EMET_SHA $MIMOID_COMMIT $MIMOID_SHA $RUST_VERSION $TARGET private-runtime-v1"
write_cabal_local() {
  CABAL_DEST=$DEST
  if command -v cygpath >/dev/null 2>&1; then
    CABAL_DEST=$(cygpath -m "$DEST")
  fi
  for project in $PROJECTS; do
    local_file=$ROOT/$project
    if ! grep -Fq "extra-lib-dirs: $CABAL_DEST/lib" "$local_file" 2>/dev/null; then
      printf '\n-- written by scripts/fetch-emet.sh\npackage golem-emet\n  extra-include-dirs: %s/include\n  extra-lib-dirs: %s/lib\n' \
        "$CABAL_DEST" "$CABAL_DEST" >>"$local_file"
    fi
  done
}
if [ -r "$DEST/VERSION" ] && [ "$(cat "$DEST/VERSION")" = "$ID" ] &&
   [ -s "$DEST/include/emet.h" ] &&
   { [ -s "$DEST/lib/libemet.a" ] || [ -s "$DEST/lib/libemet.dll.a" ]; } &&
   [ -s "$DEST/LICENSE" ] && [ -s "$DEST/mimoid-LICENSE" ]; then
  write_cabal_local
  exit 0
fi

# Native Golem also links Wasmtime, whose Rust archive defines the same
# unmangled personality. Rename its definition and references in emet.
privatize_rust_personality() {
  archive=$1
  case "$TARGET" in
    wasm32-wasip1|x86_64-pc-windows-gnu) return 0 ;;
    *-apple-darwin) prefix=_ ;;
    *) prefix='' ;;
  esac
  if [ -n "${LLVM_OBJCOPY:-}" ]; then
    tool=$LLVM_OBJCOPY
  elif command -v llvm-objcopy >/dev/null; then
    tool=llvm-objcopy
  elif [ -z "$prefix" ] && command -v objcopy >/dev/null; then
    tool=objcopy
  elif [ -n "$prefix" ] && command -v brew >/dev/null &&
       [ -x "$(brew --prefix llvm)/bin/llvm-objcopy" ]; then
    tool=$(brew --prefix llvm)/bin/llvm-objcopy
  else
    echo "fetch-emet: install llvm-objcopy or set LLVM_OBJCOPY to its path" >&2
    return 1
  fi
  "$tool" --redefine-sym "${prefix}rust_eh_personality=${prefix}golem_emet_rust_eh_personality" \
    "$archive" "$archive.renamed"
  mv "$archive.renamed" "$archive"
}

DOWNLOADS=${GOLEM_DOWNLOADS:-$ROOT/third_party/downloads}
mkdir -p "$BASE" "$DOWNLOADS"
TMP=$(mktemp -d "$BASE/.prepare.XXXXXX")
FETCH_DIR=
trap 'rm -rf "${TMP:?}"; if [ -n "$FETCH_DIR" ]; then rm -rf "$FETCH_DIR"; fi' EXIT
FETCH_DIR=$(mktemp -d "$DOWNLOADS/.emet-fetch.XXXXXX")

# Native and WASI may fetch the same archives concurrently. Give each
# invocation its own .part files and publish only verified cache entries.
fetch_source() {
  repo=$1
  commit=$2
  sha=$3
  name=$repo-$commit.tar.gz
  if [ -f "$DOWNLOADS/$name" ]; then cp "$DOWNLOADS/$name" "$FETCH_DIR/$name"; fi
  sh "$ROOT/scripts/ci/fetch-url.sh" "$FETCH_DIR/$name" "$sha" \
    "https://codeload.github.com/tett23/$repo/tar.gz/$commit"
  cp "$FETCH_DIR/$name" "$TMP/$name"
  mv "$FETCH_DIR/$name" "$DOWNLOADS/$name"
}
fetch_source emet "$EMET_COMMIT" "$EMET_SHA"
fetch_source mimoid "$MIMOID_COMMIT" "$MIMOID_SHA"

if ! command -v rustup >/dev/null; then
  echo "fetch-emet: rustup is needed for emet's Rust $RUST_VERSION" >&2
  exit 1
fi
# rustup does not lock its downloads, so two builds that install the
# toolchain at once break each other. Hold a lock beside the archives while
# rustup runs.
RUSTUP_LOCK=$DOWNLOADS/.fetch-emet-rustup.lock
mkdir -p "$DOWNLOADS"
waited=0
until mkdir "$RUSTUP_LOCK" 2>/dev/null; do
  if [ "$waited" -ge 600 ]; then
    echo "fetch-emet: $RUSTUP_LOCK is still held after 600 seconds" >&2
    exit 1
  fi
  sleep 1
  waited=$((waited + 1))
done
rustup_status=0
if ! rustc +"$RUST_VERSION" --version >/dev/null 2>&1; then
  rustup toolchain install "$RUST_VERSION" --profile minimal || rustup_status=$?
fi
if [ "$rustup_status" -eq 0 ]; then
  rustup target add --toolchain "$RUST_VERSION" "$TARGET" || rustup_status=$?
fi
rmdir "$RUSTUP_LOCK"
[ "$rustup_status" -eq 0 ] || exit "$rustup_status"

mkdir -p "$TMP/vendor" "$TMP/package/include" "$TMP/package/lib"
tar -xf "$TMP/emet-$EMET_COMMIT.tar.gz" -C "$TMP"
tar -xf "$TMP/mimoid-$MIMOID_COMMIT.tar.gz" -C "$TMP/vendor"
SRC=$TMP/emet-$EMET_COMMIT
MIMOID=$TMP/vendor/mimoid-$MIMOID_COMMIT

# Use the already verified archive as Cargo's local source for the locked
# git dependency. The archive's SHA-256 covers every file in this directory.
printf '%s\n' '{"files":{},"package":null}' >"$MIMOID/.cargo-checksum.json"
for subcrate in "$MIMOID"/crates/* "$MIMOID"/languages/*; do
  if [ -f "$subcrate/Cargo.toml" ]; then
    printf '%s\n' '{"files":{},"package":null}' >"$subcrate/.cargo-checksum.json"
    ln -s "$subcrate" "$TMP/vendor/mimoid-$(basename "$(dirname "$subcrate")")-$(basename "$subcrate")"
  fi
done
mkdir -p "$SRC/.cargo"
cat >"$SRC/.cargo/config.toml" <<EOF_CONFIG
[source.mimoid-git]
git = "https://github.com/tett23/mimoid.git"
rev = "$MIMOID_COMMIT"
replace-with = "golem-vendored"

[source.golem-vendored]
directory = "../vendor"
EOF_CONFIG

(
  cd "$SRC"
  # Let the native Golem executable select the final C runtime on musl.
  case "$TARGET" in *-musl) export RUSTFLAGS='-C target-feature=-crt-static' ;; esac
  case "$TARGET" in
    x86_64-pc-windows-gnu) CRATE_TYPE=cdylib ;;
    *) CRATE_TYPE=staticlib ;;
  esac
  cargo +"$RUST_VERSION" rustc --offline --locked --release --target-dir "$TMP/rust" \
    --target "$TARGET" --lib --crate-type "$CRATE_TYPE"
)
cp "$SRC/include/emet.h" "$TMP/package/include/"
case "$TARGET" in
  x86_64-pc-windows-gnu)
    mkdir -p "$TMP/package/bin"
    cp "$TMP/rust/$TARGET/release/emet.dll" "$TMP/package/bin/emet.dll"
    if [ -f "$TMP/rust/$TARGET/release/libemet.dll.a" ]; then
      cp "$TMP/rust/$TARGET/release/libemet.dll.a" "$TMP/package/lib/libemet.dll.a"
    else
      cp "$TMP/rust/$TARGET/release/emet.dll.a" "$TMP/package/lib/libemet.dll.a"
    fi
    ;;
  *)
    cp "$TMP/rust/$TARGET/release/libemet.a" "$TMP/package/lib/"
    ;;
esac
cp "$SRC/LICENSE" "$TMP/package/LICENSE"
cp "$MIMOID/LICENSE" "$TMP/package/mimoid-LICENSE"
privatize_rust_personality "$TMP/package/lib/libemet.a"
printf '%s\n' "$ID" >"$TMP/package/VERSION"
rm -rf "${DEST:?}"
mv "$TMP/package" "$DEST"
write_cabal_local
