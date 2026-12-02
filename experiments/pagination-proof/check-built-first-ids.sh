#!/bin/sh
# Observe the private Built table without changing production exports.
# An optional first argument chooses another private-source observer.
# RUNGHC must supply the project's compiler and dependency package environment.
set -eu
root=$(CDPATH='' cd -- "$(dirname "$0")/../.." && pwd)
tmp=$(mktemp -d)
trap 'rm -rf "$tmp"' EXIT HUP INT TERM
mkdir -p "$tmp/Golem/Typeset/Flow"
# Each module split from Golem.Typeset.Flow (root ADR 0497), with its export
# list removed, so that the observer sees the private names.
for src in "$root"/modules/golem-typeset/src/Golem/Typeset/Flow/*.hs; do
  name=Golem.Typeset.Flow.$(basename "$src" .hs)
  copy=$tmp/Golem/Typeset/Flow/$(basename "$src")
  awk -v m="$name" '
    $0 == "module " m { header = 1; print "module " m " where"; next }
    header && /^where$/ { header = 0; found++; next }
    !header { print }
    END { if (header || found != 1) exit 1 }
  ' "$src" >"$copy"
  # Compare everything after the original export list with the adapted module.
  awk 'body { print } /^where$/ { body = 1 }' "$src" >"$tmp/original-body"
  awk -v m="$name" 'body { print } $0 == "module " m " where" { body = 1 }' "$copy" >"$tmp/adapted-body"
  cmp "$tmp/original-body" "$tmp/adapted-body"
done
cd "$root"
"${RUNGHC:-runghc}" --ghc-arg="-i$tmp" --ghc-arg="-i$root/modules/golem-typeset/src" "${1:-$root/experiments/pagination-proof/BuiltFirstIds.hs}"
