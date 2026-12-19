#!/bin/sh
# Pack and unpack per-run native dependency artifacts (emet and unpinned sofel)
# with mandatory SHA256SUMS verification (root ADR 0749 I2).
#
#   native-deps.sh pack DEST_DIR TARGET [--with-sofel]
#   native-deps.sh unpack ARTIFACT_DIR
#
# GOLEM_ROOT overrides the repository root (for tests).
set -eu

ROOT=${GOLEM_ROOT:-$(cd "$(dirname "$0")/../.." && pwd)}

usage() {
  echo "usage: native-deps.sh pack DEST_DIR TARGET [--with-sofel] | unpack ARTIFACT_DIR" >&2
  exit 2
}

sha256_file() {
  if command -v sha256sum >/dev/null 2>&1; then
    sha256sum "$1" | awk '{ print $1 }'
  elif command -v shasum >/dev/null 2>&1; then
    shasum -a 256 "$1" | awk '{ print $1 }'
  else
    echo "native-deps: sha256sum or shasum is required" >&2
    exit 1
  fi
}

copy_pkg() {
  kind=$1 target=$2 dest=$3
  src="$ROOT/third_party/$kind/$target"
  [ -d "$src" ] || { echo "native-deps: missing $src" >&2; exit 1; }
  [ -s "$src/VERSION" ] || { echo "native-deps: missing $src/VERSION" >&2; exit 1; }
  mkdir -p "$dest/$kind/$target"
  cp -R "$src/." "$dest/$kind/$target/"
}

[ $# -ge 2 ] || usage
CMD=$1
shift

case "$CMD" in
  pack)
    [ $# -ge 2 ] && [ $# -le 3 ] || usage
    DEST=$1
    TARGET=$2
    WITH_SOFEL=false
    if [ $# -eq 3 ]; then
      [ "$3" = --with-sofel ] || usage
      WITH_SOFEL=true
    fi
    case "$TARGET" in
      '' | *..* | */*) echo "native-deps: invalid target $TARGET" >&2; exit 2 ;;
    esac
    rm -rf "$DEST"
    mkdir -p "$DEST"
    copy_pkg emet "$TARGET" "$DEST"
    if [ "$WITH_SOFEL" = true ]; then
      copy_pkg sofel "$TARGET" "$DEST"
    fi
    (
      cd "$DEST"
      find . -type f ! -name SHA256SUMS | sed 's|^\./||' | LC_ALL=C sort | while IFS= read -r rel; do
        printf '%s  %s\n' "$(sha256_file "$rel")" "$rel"
      done
    ) >"$DEST/SHA256SUMS"
    [ -s "$DEST/SHA256SUMS" ] || { echo "native-deps: empty SHA256SUMS" >&2; exit 1; }
    ;;
  unpack)
    [ $# -eq 1 ] || usage
    ART=$1
    SUMS="$ART/SHA256SUMS"
    [ -s "$SUMS" ] || { echo "native-deps: missing or empty $SUMS" >&2; exit 1; }
    # Verify every checksum and path before touching third_party/.
    count=0
    targets_file=$(mktemp)
    trap 'rm -f "${targets_file:?}"' EXIT
    while IFS= read -r line; do
      [ -n "$line" ] || continue
      expected=$(printf '%s\n' "$line" | sed -n 's/^\([0-9a-f]\{64\}\)  \(.*\)$/\1/p')
      rel=$(printf '%s\n' "$line" | sed -n 's/^\([0-9a-f]\{64\}\)  \(.*\)$/\2/p')
      [ -n "$expected" ] && [ -n "$rel" ] || { echo "native-deps: malformed SHA256SUMS line" >&2; exit 1; }
      case "$rel" in
        /* | ../* | */../* | */.. | ..)
          echo "native-deps: unsafe path in SHA256SUMS: $rel" >&2
          exit 1
          ;;
        emet/*/* | sofel/*/*) ;;
        *)
          echo "native-deps: unexpected artifact path in SHA256SUMS: $rel" >&2
          exit 1
          ;;
      esac
      [ -f "$ART/$rel" ] || { echo "native-deps: missing file listed in SHA256SUMS: $rel" >&2; exit 1; }
      actual=$(sha256_file "$ART/$rel")
      [ "$actual" = "$expected" ] || { echo "native-deps: SHA-256 mismatch for $rel" >&2; exit 1; }
      kind=${rel%%/*}
      rest=${rel#*/}
      target=${rest%%/*}
      printf '%s/%s\n' "$kind" "$target" >>"$targets_file"
      count=$((count + 1))
    done <"$SUMS"
    [ "$count" -gt 0 ] || { echo "native-deps: no files verified in $SUMS" >&2; exit 1; }
    LC_ALL=C sort -u "$targets_file" | while IFS= read -r kt; do
      kind=${kt%%/*}
      target=${kt#*/}
      src="$ART/$kind/$target"
      base="$ROOT/third_party/$kind"
      dst="$base/$target"
      mkdir -p "$base"
      tmp=$(mktemp -d "$base/.unpack.XXXXXX")
      cp -R "$src/." "$tmp/"
      rm -rf "${dst:?}"
      mv "$tmp" "$dst"
    done
    ;;
  *)
    usage
    ;;
esac
