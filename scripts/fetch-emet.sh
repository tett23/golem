#!/bin/sh
# Prepare the static library of tett23/emet and its matched C header for
# one target (root ADR 0659): the commits of emet and of its one
# dependency mimoid, the SHA-256 of their source archives and the version
# of Rust are pinned here. Native and WASI have separate directories under
# third_party/emet; a directory whose VERSION matches the pins is used as
# it is, without Cargo or the network.
#
#   fetch-emet.sh [--path] [--wasm | --target RUST_TARGET | --cli]
#
#   --path            print the directory of the target and write nothing
#   --wasm            wasm32-wasip1 instead of the native target
#   --target T        an alternate Rust target of the list below
#   --cli             the emet command of the native target, from the same
#                     sources, for scripts/emet/run.sh: bin/emet and
#                     bin/peg-hs, its parser, of a directory of their own
#                     under third_party/hosttools, and no library. peg-hs
#                     is built at the commit that emet pins, which takes
#                     git, cabal and the GHC of the cabal.project of peg-hs
#   GOLEM_DOWNLOADS   the directory of the source archives
#                     (default: third_party/downloads)
#   LLVM_OBJCOPY      the llvm-objcopy that renames the Rust personality
#   GOLEM_EMET_LICENSES  1 also puts the documents of the pinned Rust
#                     standard library, which libemet.a contains, in rust/
#                     of the directory, for the release (root ADR 0781)
set -eu

ROOT=$(cd "$(dirname "$0")/.." && pwd)
EMET_COMMIT=e28b64aea908d9526eb426a677a281da137c3647
EMET_SHA=ae1df2e540a1446141cdf49011c69356e9b9386a7e04b6ab1d7e40ca5e5c3ac0
MIMOID_COMMIT=fb775e01a6c0bed3d04fa6cf4c68834269005757
MIMOID_SHA=884f302917d803643667c5fff4c9f9c9717f0e953b1668944a848c3a56d5deb5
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
  echo "usage: fetch-emet.sh [--path] [--wasm | --target RUST_TARGET | --cli]" >&2
  exit 2
}

PATH_ONLY=false
CLI=false
if [ "${1:-}" = --path ]; then PATH_ONLY=true; shift; fi
case "${1:-}" in
  '') [ "$#" -eq 0 ] || usage; TARGET=$(native_target); PROJECTS=cabal.project.local ;;
  --wasm) [ "$#" -eq 1 ] || usage; TARGET=wasm32-wasip1; PROJECTS='cabal.project.wasm.local cabal.project.wasm-tests.local' ;;
  --cli) [ "$#" -eq 1 ] || usage; CLI=true; TARGET=$(native_target); PROJECTS='' ;;
  --target) [ "$#" -eq 2 ] || usage; TARGET=$2; PROJECTS='' ;;
  *) usage ;;
esac

case "$TARGET" in
  aarch64-apple-darwin|x86_64-unknown-linux-gnu|aarch64-unknown-linux-gnu|\
  x86_64-unknown-linux-musl|aarch64-unknown-linux-musl|x86_64-pc-windows-gnu|wasm32-wasip1) ;;
  *) echo "fetch-emet: unsupported target $TARGET" >&2; exit 1 ;;
esac

BASE=$ROOT/third_party/emet
if [ "$CLI" = true ]; then BASE=$ROOT/third_party/hosttools/emet; fi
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

DOWNLOADS=${GOLEM_DOWNLOADS:-$ROOT/third_party/downloads}

# rustup does not lock its downloads, so two builds that install the
# toolchain at once break each other. with_rustup_lock CMD... holds a lock
# beside the archives while CMD runs, and returns its exit code.
with_rustup_lock() {
  if ! command -v rustup >/dev/null; then
    echo "fetch-emet: rustup is needed for emet's Rust $RUST_VERSION" >&2
    return 1
  fi
  RUSTUP_LOCK=$DOWNLOADS/.fetch-emet-rustup.lock
  mkdir -p "$DOWNLOADS"
  waited=0
  until mkdir "$RUSTUP_LOCK" 2>/dev/null; do
    if [ "$waited" -ge 600 ]; then
      echo "fetch-emet: $RUSTUP_LOCK is still held after 600 seconds" >&2
      return 1
    fi
    sleep 1
    waited=$((waited + 1))
  done
  rustup_status=0
  "$@" || rustup_status=$?
  rmdir "$RUSTUP_LOCK"
  return "$rustup_status"
}
install_toolchain() {
  rustc +"$RUST_VERSION" --version >/dev/null 2>&1 ||
    rustup toolchain install "$RUST_VERSION" --profile minimal
}
install_target() {
  install_toolchain && rustup target add --toolchain "$RUST_VERSION" "$TARGET"
}
install_docs() {
  install_toolchain || return
  sysroot=$(rustc +"$RUST_VERSION" --print sysroot) || return
  [ -r "$sysroot/share/doc/rust/COPYRIGHT-library.html" ] ||
    rustup component add --toolchain "$RUST_VERSION" rust-docs
}

# Retain the licences and attributions of the Rust standard library linked
# into emet. Only the release packaging needs them, so they are added to a
# directory that is already prepared too.
keep_rust_licenses() {
  if [ "${GOLEM_EMET_LICENSES:-0}" != 1 ] || [ -r "$DEST/rust/COPYRIGHT-library.html" ]; then return 0; fi
  with_rustup_lock install_docs
  doc=$(rustc +"$RUST_VERSION" --print sysroot)/share/doc/rust
  mkdir -p "$DEST/rust"
  cp -R "$doc/licenses" "$DEST/rust/"
  cp "$doc/COPYRIGHT-library.html" "$DEST/rust/"
}

if [ "$CLI" = true ] && [ -r "$DEST/VERSION" ] &&
   [ "$(cat "$DEST/VERSION")" = "$ID" ] && [ -x "$DEST/bin/emet" ] && [ -x "$DEST/bin/peg-hs" ]; then
  exit 0
fi
if [ "$CLI" = false ] && [ -r "$DEST/VERSION" ] && [ "$(cat "$DEST/VERSION")" = "$ID" ] &&
   [ -s "$DEST/include/emet.h" ] &&
   { [ -s "$DEST/lib/libemet.a" ] || [ -s "$DEST/lib/libemet.dll.a" ]; } &&
   [ -s "$DEST/LICENSE" ] && [ -s "$DEST/Unicode-LICENSE.txt" ] && [ -s "$DEST/mimoid-LICENSE" ]; then
  keep_rust_licenses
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

with_rustup_lock install_target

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
    ln -s "$subcrate" "$TMP/vendor/$(basename "$subcrate")"
  fi
done
# mimoid-lang-common reads ../../../tests/support from its src. Through a
# symbolic link that is the tests of mimoid. Under MSYS ln -s copies the
# crate, and the path then ends at $TMP/tests.
ln -s "$MIMOID/tests" "$TMP/tests"
mkdir -p "$SRC/.cargo"
cat >"$SRC/.cargo/config.toml" <<EOF_CONFIG
[source.mimoid-git]
git = "https://github.com/tett23/mimoid.git"
rev = "$MIMOID_COMMIT"
replace-with = "golem-vendored"

[source.golem-vendored]
directory = "../vendor"
EOF_CONFIG

if [ "$CLI" = true ]; then
  # As cabal does with a dependency, only a build that fails shows its
  # output: the warnings of peg-hs are not those of Golem.
  EMET_PEG_HS_CLI_ONLY=1 sh "$SRC/scripts/setup-peg-hs.sh" "$TMP/peg-hs" >"$TMP/peg-hs.log" 2>&1 || {
    cat "$TMP/peg-hs.log" >&2
    echo "fetch-emet: peg-hs did not build" >&2
    exit 1
  }
  (
    cd "$SRC"
    cargo +"$RUST_VERSION" build --offline --locked --release --target-dir "$TMP/rust" \
      --target "$TARGET" --bin emet
  )
  mkdir -p "$TMP/package/bin"
  cp "$TMP/peg-hs/bin/peg-hs" "$TMP/package/bin/peg-hs"
  bin=emet
  case "$TARGET" in *-windows-*) bin=emet.exe ;; esac
  cp "$TMP/rust/$TARGET/release/$bin" "$TMP/package/bin/emet"
  printf '%s\n' "$ID" >"$TMP/package/VERSION"
  rm -rf "${DEST:?}"
  mv "$TMP/package" "$DEST"
  exit 0
fi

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
# of the data of CaseFolding.txt in the tables of emet (root ADR 0781)
cp "$SRC/src/packed/builtins/Unicode-LICENSE.txt" "$TMP/package/Unicode-LICENSE.txt"
cp "$MIMOID/LICENSE" "$TMP/package/mimoid-LICENSE"
privatize_rust_personality "$TMP/package/lib/libemet.a"
printf '%s\n' "$ID" >"$TMP/package/VERSION"
rm -rf "${DEST:?}"
mv "$TMP/package" "$DEST"
keep_rust_licenses
write_cabal_local
