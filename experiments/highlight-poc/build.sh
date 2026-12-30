#!/bin/sh
# Generate the parsers and build the comparison (prototype of root ADR 0856).
set -eu
cd "$(dirname "$0")"
OUT=${OUT:?a directory for the build}
for g in grammar/*.hpeg; do
  n=$(basename "$g" .hpeg); [ "$n" = Kinds ] && continue
  "$PEG_HS" gen "$g" -o "src/Hl/$n.hs"
done
mkdir -p "$OUT"
ghc-9.10.3 ${OPT:--O0} -XGHC2021 -package-env - -package-db "$STORE_DB" -hide-all-packages \
  -package base -package text -package containers -package bytestring -package directory \
  -package-id "$PEG_RUNTIME" -package-id "$SKYLIGHTING" -package-id "$SKYLIGHTING_CORE" \
  -isrc -outputdir "$OUT" -rtsopts src/Compare.hs -o "$OUT/compare"
