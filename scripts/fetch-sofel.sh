#!/bin/sh
# Prepare the sofel rc1 static library (root ADR 0581) and its matched header.
# Native and WASI have separate directories and Cabal project files.
# --target prepares an alternate target's directory without editing Cabal.
set -eu

ROOT=$(cd "$(dirname "$0")/.." && pwd)
VERSION=v1.0.0-rc1
COMMIT=e07b6b9906723a46490c7dde8c38f5f8a0b9b75d
SOURCE_SHA=52c0bbe4bdd79fe3fd409178bffdd1057d1f3e63786c8c650d333acf6a4c3324
RUST_VERSION=1.99.1

native_target() {
  case "$(uname -s)-$(uname -m)" in
    Darwin-arm64) echo aarch64-apple-darwin ;;
    Linux-x86_64|Linux-aarch64)
      if [ -f /etc/alpine-release ] || { ldd --version 2>&1 || true; } | grep -q musl; then
        echo "$(uname -m)-unknown-linux-musl"
      else
        echo "$(uname -m)-unknown-linux-gnu"
      fi
      ;;
    *) echo "fetch-sofel: unsupported platform $(uname -s)-$(uname -m)" >&2; return 1 ;;
  esac
}

PATH_ONLY=false
if [ "${1:-}" = --path ]; then PATH_ONLY=true; shift; fi
case "${1:-}" in
  '') [ "$#" -eq 0 ]; TARGET=$(native_target); PROJECTS=cabal.project.local ;;
  --wasm) [ "$#" -eq 1 ]; TARGET=wasm32-wasip1; PROJECTS='cabal.project.wasm.local cabal.project.wasm-tests.local' ;;
  --target) [ "$#" -eq 2 ]; TARGET=$2; PROJECTS='' ;;
  *) echo "usage: fetch-sofel.sh [--path] [--wasm | --target RUST_TARGET]" >&2; exit 2 ;;
esac

case "$TARGET" in
  aarch64-apple-darwin) ASSET_SHA=06688b5e4ee64eb810bfc2b2fa227fc7ca14fecc9393242d361a67d3da703def ;;
  x86_64-unknown-linux-gnu) ASSET_SHA=11e3f79290b44a83d0694d36c45d53a46699b0d504fbe83e9397850efc3f36b5 ;;
  wasm32-wasip1) ASSET_SHA=ab8cfb435507df20b946fed4eabdc0920b4df7061a6e05ad31535b9a7a96e1fb ;;
  aarch64-unknown-linux-gnu|aarch64-unknown-linux-musl|x86_64-unknown-linux-musl) ASSET_SHA= ;;
  *) echo "fetch-sofel: unsupported target $TARGET" >&2; exit 1 ;;
esac

DOWNLOADS=${GOLEM_DOWNLOADS:-$ROOT/third_party/downloads}
BASE=$ROOT/third_party/sofel
DEST=$BASE/$TARGET
ID="$VERSION $COMMIT $TARGET ${ASSET_SHA:-$SOURCE_SHA} private-runtime-v1"
if [ "$PATH_ONLY" = true ]; then printf '%s\n' "$DEST"; exit 0; fi

rustup_for_sofel() {
  if ! command -v rustup >/dev/null; then
    echo "fetch-sofel: rustup is needed for sofel's Rust $RUST_VERSION" >&2
    return 1
  fi
  if ! rustc +"$RUST_VERSION" --version >/dev/null 2>&1; then
    rustup toolchain install "$RUST_VERSION" --profile minimal
  fi
}

# A native Golem also links Wasmtime, built with another Rust toolchain.
# Scope the one unmangled language personality in sofel to its own
# archive, including every relocation referring to it. WASI links only
# one Rust archive and keeps its original symbols.
privatize_rust_personality() {
  archive=$1
  case "$TARGET" in
    wasm32-wasip1) return 0 ;;
    *-apple-darwin) prefix=_ ;;
    *) prefix='' ;;
  esac
  symbol=${prefix}rust_eh_personality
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
    echo "fetch-sofel: install llvm-objcopy or set LLVM_OBJCOPY to its path" >&2
    return 1
  fi
  "$tool" --redefine-sym "$symbol=${prefix}golem_sofel_rust_eh_personality" "$archive" "$archive.renamed"
  mv "$archive.renamed" "$archive"
}
if [ ! -r "$DEST/VERSION" ] || [ "$(cat "$DEST/VERSION")" != "$ID" ] ||
   [ ! -f "$DEST/include/sofel.h" ] || [ ! -f "$DEST/lib/libsofel_capi.a" ]; then
  mkdir -p "$BASE"
  TMP=$(mktemp -d "$BASE/.prepare.XXXXXX")
  trap 'rm -rf "${TMP:?}"' EXIT
  mkdir -p "$TMP/package/include" "$TMP/package/lib"
  if [ -n "$ASSET_SHA" ]; then
    ARCHIVE=sofel-$VERSION-$TARGET
    sh "$ROOT/scripts/ci/fetch-url.sh" "$DOWNLOADS/$ARCHIVE.tar.gz" "$ASSET_SHA" \
      "https://github.com/tett23/sofel/releases/download/$VERSION/$ARCHIVE.tar.gz"
    tar -xf "$DOWNLOADS/$ARCHIVE.tar.gz" -C "$TMP"
    SRC=$TMP/$ARCHIVE
    cp "$SRC/include/sofel.h" "$TMP/package/include/"
    cp "$SRC/lib/libsofel_capi.a" "$TMP/package/lib/"
  else
    rustup_for_sofel
    rustup target add --toolchain "$RUST_VERSION" "$TARGET"
    ARCHIVE=$DOWNLOADS/sofel-$COMMIT.tar.gz
    sh "$ROOT/scripts/ci/fetch-url.sh" "$ARCHIVE" "$SOURCE_SHA" \
      "https://codeload.github.com/tett23/sofel/tar.gz/$COMMIT"
    tar -xf "$ARCHIVE" -C "$TMP"
    SRC=$TMP/sofel-$COMMIT
    # The static library leaves the choice of the final C runtime to Golem.
    case "$TARGET" in *-musl) export RUSTFLAGS='-C target-feature=-crt-static' ;; esac
    cargo +"$RUST_VERSION" rustc --locked --release --manifest-path "$SRC/Cargo.toml" \
      --target-dir "$TMP/rust" --target "$TARGET" -p sofel-capi --lib --crate-type staticlib
    cp "$SRC/crates/sofel-capi/include/sofel.h" "$TMP/package/include/"
    cp "$TMP/rust/$TARGET/release/libsofel_capi.a" "$TMP/package/lib/"
  fi
  cp "$SRC/LICENSE" "$SRC/THIRD_PARTY_NOTICES.md" "$TMP/package/"
  privatize_rust_personality "$TMP/package/lib/libsofel_capi.a"
  printf '%s\n' "$ID" > "$TMP/package/VERSION"
  rm -rf "${DEST:?}"
  mv "$TMP/package" "$DEST"
fi

# Retain the licence and attributions of the Rust runtime linked into sofel.
# Only release packaging needs these files for an already-built download.
if [ "${GOLEM_SOFEL_LICENSES:-0}" = 1 ] && [ ! -r "$DEST/rust/COPYRIGHT-library.html" ]; then
  rustup_for_sofel
  sysroot=$(rustc +"$RUST_VERSION" --print sysroot)
  doc=$sysroot/share/doc/rust
  if [ ! -r "$doc/COPYRIGHT-library.html" ]; then
    rustup component add --toolchain "$RUST_VERSION" rust-docs
  fi
  mkdir -p "$DEST/rust"
  cp -R "$doc/licenses" "$DEST/rust/"
  cp "$doc/COPYRIGHT-library.html" "$DEST/rust/"
fi

for project in $PROJECTS; do
  local_file=$ROOT/$project
  if ! grep -Fq "extra-lib-dirs: $DEST/lib" "$local_file" 2>/dev/null; then
    printf '\n-- written by scripts/fetch-sofel.sh\npackage golem-font\n  extra-include-dirs: %s/include\n  extra-lib-dirs: %s/lib\n' \
      "$DEST" "$DEST" >> "$local_file"
  fi
done
