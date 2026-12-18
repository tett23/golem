#!/bin/sh
# Convert manuscript.md to chapters/01.gm without modifying or deleting manuscript.md.
set -eu

here=$(CDPATH= cd -- "$(dirname -- "$0")" && pwd)
cd "$here"

force=0
case "${1:-}" in
  "")
    ;;
  --force)
    force=1
    ;;
  *)
    printf 'Usage: sh migrate.sh [--force]\n' >&2
    exit 2
    ;;
esac

src=manuscript.md
out=chapters/01.gm
alts=figure-alts.json
golem_bin=${GOLEM:-golem}

if [ ! -f "$src" ]; then
  printf 'Source file not found: %s\n' "$src" >&2
  exit 1
fi

tmp_dir=$(mktemp -d)
trap 'rm -rf "$tmp_dir"' EXIT HUP INT TERM
cp "$src" "$tmp_dir/src.orig"

mkdir -p chapters

if [ "$force" -eq 1 ]; then
  "$golem_bin" import markdown "$src" \
    --dialect zenn \
    --figure-alt "$alts" \
    --output "$tmp_dir/out.gm"
  mv "$tmp_dir/out.gm" "$out"
  printf 'Generated %s from %s.\n' "$out" "$src"
elif [ -e "$out" ]; then
  "$golem_bin" import markdown "$src" \
    --dialect zenn \
    --figure-alt "$alts" \
    --output "$tmp_dir/out.gm"
  if cmp -s "$out" "$tmp_dir/out.gm"; then
    printf '%s already exists and matches %s (existing file kept; pass --force to overwrite).\n' "$out" "$src"
  else
    printf '%s already exists and differs from %s (existing file kept; pass --force to overwrite).\n' "$out" "$src" >&2
    exit 1
  fi
else
  "$golem_bin" import markdown "$src" \
    --dialect zenn \
    --figure-alt "$alts" \
    --output "$out"
  printf 'Generated %s from %s.\n' "$out" "$src"
fi

if [ ! -f "$src" ] || ! cmp -s "$src" "$tmp_dir/src.orig"; then
  printf 'Source file %s was unexpectedly modified or removed!\n' "$src" >&2
  exit 1
fi

printf 'Verified: %s is intact and unchanged.\n' "$src"
