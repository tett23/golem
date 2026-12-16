#!/bin/sh
# Prepare the sofel rc4 static library (root ADR 0581, root ADR 0633) and its matched header.
# Native and WASI have separate directories and Cabal project files.
# --target prepares an alternate target's directory without editing Cabal.
set -eu

ROOT=$(cd "$(dirname "$0")/.." && pwd)
VERSION=v1.0.0-rc4
COMMIT=fd98015e8fb2399c91abb00666a9c2ee04f02b70
SOURCE_SHA=7ab646d6a44dea058821046aa77684dd64fb9d5d722415c06347230a45261bb8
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
  aarch64-apple-darwin) ASSET_SHA=48d498129b62a5b59a68238f3dc78b183711461ffd0881e8659cee7873fc7e13 ;;
  x86_64-unknown-linux-gnu) ASSET_SHA=dfabf7da5c06404718a08eba31de309698f39613128e6e021013b6161d8e248c ;;
  wasm32-wasip1) ASSET_SHA=1ab352f2da40b39892315c14ad3af25128baa21febfa99a97c71dab268f83ea5 ;;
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
