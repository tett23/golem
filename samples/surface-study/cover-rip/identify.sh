#!/bin/sh
# Adds the PDF/X-4 identification to surface-cover-rip.pdf as an incremental update
# with scripts/samples/pdfx4-identify.sh (root ADR 0771). The first bytes of
# surface-cover-rip.pdf are the original, kept as they are; the values below go to
# both Info and XMP. The values are those of its Info, with Trapped added.
# After running it, update pdfSha256 of plates.json with the SHA-256 of
# surface-cover-rip.pdf.
set -eu
HERE=$(cd "$(dirname "$0")" && pwd)
exec sh "$HERE/../../../scripts/samples/pdfx4-identify.sh" \
  --length 490009 \
  --sha256 ff154dca1dd3c8c496ac8cf44ac0556bd63d3b195cd1207eb1955755e36618ae \
  --title cover \
  --producer Golem \
  --created 1970-01-01T00:00:00Z \
  --modified 1970-01-01T00:00:00Z \
  --trapped False \
  "$HERE/surface-cover-rip.pdf"
