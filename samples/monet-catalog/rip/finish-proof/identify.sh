#!/bin/sh
# Adds the PDF/X-4 identification to proof.pdf as an incremental update
# with scripts/samples/pdfx4-identify.sh (root ADR 0771). The first bytes of
# proof.pdf are the original, kept as they are; the values below go to
# both Info and XMP. Its Info has only Producer; the title, the dates and
# Trapped are added.
# After running it, update pdfSha256 of plates.json with the SHA-256 of
# proof.pdf.
set -eu
HERE=$(cd "$(dirname "$0")" && pwd)
exec sh "$HERE/../../../../scripts/samples/pdfx4-identify.sh" \
  --length 601655 \
  --sha256 b2b7c3da69751f5e11e8be0824f090ea90a46f2577aea4f0b7024c9c11dc7767 \
  --title '水面の庭 加工版だけの校正' \
  --producer pypdf \
  --created 1970-01-01T00:00:00Z \
  --modified 1970-01-01T00:00:00Z \
  --trapped False \
  "$HERE/proof.pdf"
