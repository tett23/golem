#!/bin/sh
# Adds the PDF/X-4 identification to surface-rip.pdf as an incremental update
# with scripts/samples/pdfx4-identify.sh (root ADR 0771). The first bytes of
# surface-rip.pdf are the original, kept as they are; the values below go to
# both Info and XMP. The values are those of its Info.
# After running it, update pdfSha256 of plates.json with the SHA-256 of
# surface-rip.pdf.
set -eu
HERE=$(cd "$(dirname "$0")" && pwd)
exec sh "$HERE/../../../scripts/samples/pdfx4-identify.sh" \
  --length 1482596 \
  --sha256 b506e0b2beb76e5a5f66f174131ef91d5b07a1450ab415eea5f5eb507aade7fb \
  --title 'Surface Studies' \
  --author anonymous \
  --subject unspecified \
  --keywords '' \
  --creator 'ReportLab PDF Library - www.reportlab.com' \
  --producer 'ReportLab PDF Library - www.reportlab.com' \
  --created 2000-01-01T00:00:00+00:00 \
  --modified 2000-01-01T00:00:00+00:00 \
  --trapped False \
  "$HERE/surface-rip.pdf"
