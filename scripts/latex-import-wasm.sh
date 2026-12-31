#!/bin/sh
# Makes the module that golem import latex runs (root ADR 0883) and tells
# cabal of it, for the build of golem:
#
#   latex-import-wasm.sh                 build what is not there yet
#   latex-import-wasm.sh --module FILE   take the .wasm that another machine
#                                        built (CI builds it once)
#   latex-import-wasm.sh --wasm          build third_party/latex-import/
#                                        latex-import.wasm alone
#   latex-import-wasm.sh --key           print the SHA-256 of what the .wasm
#                                        is built from
#
# Run it again after a change of a package below; with none it ends within
# seconds. It writes third_party/latex-import/latex-import.wasm and
# latex-import.cwasm, the machine code of the module for every processor of
# this architecture, made with the wasmtime of third_party/wasmtime, which
# must be there (scripts/fetch-wasmtime.sh). The build of golem-cli puts the
# latter into golem; the path is written into cabal.project.local, as
# scripts/fetch-wasmtime.sh does.
#
# The first run fetches the wasm toolchain (scripts/fetch-ghc-wasm.sh), of
# 4 GB. Worktrees share it, the native alex and happy, and the modules that
# are built, in GOLEM_BUILD_CACHE (golem-build of the cache of the user by
# default). GOLEM_GHC_WASM and HOSTTOOLS name the toolchain and the
# directory of alex and happy where they are elsewhere, as in CI.
set -eu
ROOT=$(cd "$(dirname "$0")/.." && pwd)
MODE=all
MODULE=
case "${1:-}" in
  "") ;;
  --key | --wasm) MODE=${1#--} ;;
  --module) [ $# -eq 2 ] || { echo "usage: latex-import-wasm.sh --module FILE" >&2; exit 2; }; MODULE=$2 ;;
  *) echo "usage: latex-import-wasm.sh [--key | --wasm | --module FILE]" >&2; exit 2 ;;
esac
# the packages of the module: the check after the build finds one that is missing
PACKAGES="golem-assemble golem-bibliography golem-doc golem-geometry golem-highlight golem-latex-import golem-length golem-markdown golem-math golem-numerals golem-parser golem-project golem-regex golem-syntax golem-unicode"
OUT=$ROOT/third_party/latex-import

# the hex digests of files or of the input, one per line: Alpine has no
# shasum, macOS may have no sha256sum
if command -v sha256sum >/dev/null 2>&1; then DIGEST=sha256sum; else DIGEST="shasum -a 256"; fi
sha256() { # [FILE...]
  # \ starts the line of a name with a backslash
  $DIGEST "$@" | sed 's/^\\//; s/ .*$//'
}

key() {
  (
    cd "$ROOT"
    {
      printf '%s\n' cabal.project.wasm cabal.project.wasm.freeze scripts/fetch-ghc-wasm.sh
      for p in $PACKAGES; do
        find "modules/$p" -type f ! -path '*/test/*' ! -path '*/dist-newstyle/*' ! -name '.*'
      done
    } | LC_ALL=C sort >"$TMP/files"
    # the names too, since a module can move
    cat "$TMP/files"
    # shellcheck disable=SC2086
    tr '\n' '\0' <"$TMP/files" | xargs -0 $DIGEST | sed 's/^\\//; s/ .*$//'
  ) | sha256
}
TMP=$(mktemp -d)
trap 'rm -rf "${TMP:?}"' EXIT
KEY=$(key)
if [ "$MODE" = key ]; then echo "$KEY"; exit 0; fi

CACHE=${GOLEM_BUILD_CACHE:-${XDG_CACHE_HOME:-$HOME/.cache}/golem-build}
mkdir -p "$OUT"
WASM=$OUT/latex-import.wasm

build() {
  if [ -n "${GOLEM_GHC_WASM:-}" ]; then TOOLS=$GOLEM_GHC_WASM
  elif [ -f "$ROOT/third_party/ghc-wasm/VERSION" ]; then TOOLS=$ROOT/third_party/ghc-wasm
  else TOOLS=$CACHE/ghc-wasm; fi
  mkdir -p "$TOOLS"
  TOOLS=$(cd "$TOOLS" && pwd)
  GOLEM_GHC_WASM=$TOOLS sh "$ROOT/scripts/fetch-ghc-wasm.sh"
  # toml-parser needs the native alex and happy, of the versions of
  # cabal.project.freeze (docs/adr/0202)
  if [ -z "${HOSTTOOLS:-}" ]; then
    HOSTTOOLS=$CACHE/hosttools
    if [ ! -x "$HOSTTOOLS/alex" ] || [ ! -x "$HOSTTOOLS/happy" ]; then
      (cd "$TMP" && cabal install alex-3.5.4.2 happy-2.2 --installdir="$HOSTTOOLS" --install-method=copy --overwrite-policy=always)
    fi
  fi
  # cabal looks for ghc-pkg and hsc2hs on the PATH too, and stops at those of
  # another GHC
  mkdir -p "$TMP/bin"
  for t in ghc-pkg hsc2hs; do
    printf '#!/bin/sh\nexec "%s/wasm32-wasi-ghc/bin/wasm32-wasi-%s" "$@"\n' "$TOOLS" "$t" >"$TMP/bin/$t"
    chmod 755 "$TMP/bin/$t"
  done
  (
    cd "$ROOT"
    . "$TOOLS/env"
    export PATH="$TMP/bin:$HOSTTOOLS:$PATH"
    [ -d "$TOOLS/.cabal/packages" ] || wasm32-wasi-cabal update
    set -- --project-file=cabal.project.wasm --builddir=dist-wasm
    wasm32-wasi-cabal "$@" build -v1 exe:golem-latex-import
    # every package that is in the module is in the key
    node -e '
      const plan = JSON.parse(require("fs").readFileSync("dist-wasm/cache/plan.json", "utf8"))["install-plan"];
      const units = new Map(plan.map((u) => [u.id, u]));
      const seen = new Set();
      const walk = (id) => {
        const u = units.get(id);
        if (!u || seen.has(id)) return;
        seen.add(id);
        for (const d of [...(u.depends || []), ...Object.values(u.components || {}).flatMap((c) => c.depends)]) walk(d);
      };
      plan.filter((u) => u["pkg-name"] === "golem-latex-import").forEach((u) => walk(u.id));
      const named = new Set(process.argv[1].split(" "));
      const missing = [...new Set([...seen].map((id) => units.get(id)["pkg-name"]))].filter((n) => n.startsWith("golem-") && !named.has(n));
      if (missing.length) { console.error("latex-import-wasm: not in PACKAGES: " + missing.join(" ")); process.exit(1); }
    ' "$PACKAGES"
    "$STRIP" "$(wasm32-wasi-cabal "$@" list-bin -v0 exe:golem-latex-import)" -o "$TMP/latex-import.wasm"
  )
  mv "$TMP/latex-import.wasm" "$WASM"
}

if [ -n "$MODULE" ]; then
  cp "$MODULE" "$TMP/module"
  mv "$TMP/module" "$WASM"
elif [ ! -f "$OUT/KEY" ] || [ "$(cat "$OUT/KEY")" != "$KEY" ] || [ ! -f "$WASM" ]; then
  KEPT=$CACHE/latex-import/$KEY.wasm
  if [ -f "$KEPT" ]; then
    cp "$KEPT" "$WASM"
  else
    build
    # an edit during the build may be in the module or not
    if [ "$(key)" != "$KEY" ]; then echo "latex-import-wasm: a source changed during the build: run this again" >&2; exit 1; fi
    mkdir -p "$CACHE/latex-import"
    cp "$WASM" "$KEPT.$$" && mv "$KEPT.$$" "$KEPT"
  fi
fi
echo "$KEY" >"$OUT/KEY"
if [ "$MODE" = wasm ]; then exit 0; fi

# the machine code, by a program on the host of golem-plugin, so that golem
# reads it with the settings it was made with
WASMTIME=$ROOT/third_party/wasmtime
[ -d "$WASMTIME/include" ] || { echo "latex-import-wasm: no third_party/wasmtime: run scripts/fetch-wasmtime.sh first" >&2; exit 1; }
HOST=$ROOT/modules/golem-plugin/cbits
STAMP="$(sha256 "$WASM" "$HOST/golem_import.c" "$HOST/golem_import.h" "$WASMTIME/VERSION" "$ROOT/scripts/latex-import/compile.c" | tr '\n' ' ')$(uname -s)-$(uname -m)"
CWASM=$OUT/latex-import.cwasm
if [ ! -f "$CWASM" ] || [ ! -f "$OUT/STAMP" ] || [ "$(cat "$OUT/STAMP")" != "$STAMP" ]; then
  rm -f "$OUT/STAMP"
  case "$(uname -s)" in
    Darwin) CC=${CC:-cc} LIBS="$WASMTIME/lib/libwasmtime.a -framework CoreFoundation" EXE= ;;
    Linux) CC=${CC:-cc} LIBS="$WASMTIME/lib/libwasmtime.a -lm -lpthread -ldl" EXE= ;;
    *) # Windows: the C compiler of GHC, and the DLL of scripts/windows/fetch-deps.ps1
      CC=$(cygpath -u "$(ghc --print-libdir)")/../mingw/bin/clang.exe
      LIBS="$WASMTIME/lib/libwasmtime.dll.a" EXE=.exe
      PATH=$WASMTIME/bin:$PATH
      ;;
  esac
  # shellcheck disable=SC2086
  "$CC" -O1 -I"$HOST" -I"$WASMTIME/include" "$ROOT/scripts/latex-import/compile.c" "$HOST/golem_import.c" -o "$TMP/compile$EXE" $LIBS
  "$TMP/compile$EXE" "$WASM" "$TMP/latex-import.cwasm"
  mv "$TMP/latex-import.cwasm" "$CWASM"
  echo "$STAMP" >"$OUT/STAMP"
fi

# cabal builds golem-cli again when these lines change, and its C source
# when that is newer than its object
DIR=$OUT
case "$(uname -s)" in MINGW* | MSYS* | CYGWIN*) DIR=$(cygpath -m "$OUT") ;; esac
LOCAL=$ROOT/cabal.project.local
MARK='-- written by scripts/latex-import-wasm.sh'
SHA=$(sha256 "$CWASM")
if ! grep -qF "GOLEM_LATEX_IMPORT_$SHA" "$LOCAL" 2>/dev/null; then
  if [ -f "$LOCAL" ]; then
    awk -v mark="$MARK" '$0 == mark { skip = 4 } skip > 0 { skip--; next } { print }' "$LOCAL" >"$TMP/local"
  else
    : >"$TMP/local"
  fi
  printf '%s\npackage golem-cli\n  extra-include-dirs: %s\n  cc-options: -DGOLEM_LATEX_IMPORT_%s\n' "$MARK" "$DIR" "$SHA" >>"$TMP/local"
  cat "$TMP/local" >"$LOCAL"
  touch "$ROOT/modules/golem-cli/cbits/latex-import.c"
fi
