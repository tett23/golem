#!/bin/sh
# Adds the PDF/X-4 document identification to a RIP input of samples/ as an
# incremental update (root ADR 0771): an XMP metadata stream with the PDF/X-4
# declaration, the document identifiers, the dates, the title and Trapped; a
# new Catalog, the old one with /Metadata; a new Info that holds the same
# values; and a cross-reference section whose trailer has /Prev and the file
# ID. The first LENGTH bytes of PDF are the original PDF, whose SHA-256 is
# SHA256; they are kept as they are, so that the page contents, resources,
# boxes and output intents do not change, and the update is written after
# them. Running it again on its own output writes the same bytes.
#
#   pdfx4-identify.sh --length N --sha256 HEX --title T --created DATE
#     --modified DATE --trapped True|False [--author A] [--subject S]
#     [--keywords K] [--creator C] [--producer P] PDF
#
# DATE is an XMP date with seconds and a time zone (2000-01-01T00:00:00Z or
# 2000-01-01T00:00:00+09:00). Each of the optional values is written to both
# Info and XMP when it is given, and to neither when it is not. The original
# needs one classic cross-reference section that starts at object 0, a
# trailer with /Root and /Info, no /Encrypt and no /Prev, and a Catalog
# without /Metadata.
set -eu
LC_ALL=C
export LC_ALL

die() { printf 'pdfx4-identify: %s\n' "$*" >&2; exit 1; }
usage() {
  echo "usage: pdfx4-identify.sh --length N --sha256 HEX --title T --created DATE --modified DATE --trapped True|False [--author A] [--subject S] [--keywords K] [--creator C] [--producer P] PDF" >&2
  exit 2
}

LENGTH= SHA= TITLE= CREATED= MODIFIED= TRAPPED=
# the optional values: each has a flag of whether it was given
AUTHOR= HAS_AUTHOR=false SUBJECT= HAS_SUBJECT=false KEYWORDS= HAS_KEYWORDS=false
CREATOR= HAS_CREATOR=false PRODUCER= HAS_PRODUCER=false
while [ $# -gt 1 ]; do
  case $1 in
    --length) LENGTH=$2 ;;
    --sha256) SHA=$2 ;;
    --title) TITLE=$2 ;;
    --created) CREATED=$2 ;;
    --modified) MODIFIED=$2 ;;
    --trapped) TRAPPED=$2 ;;
    --author) AUTHOR=$2 HAS_AUTHOR=true ;;
    --subject) SUBJECT=$2 HAS_SUBJECT=true ;;
    --keywords) KEYWORDS=$2 HAS_KEYWORDS=true ;;
    --creator) CREATOR=$2 HAS_CREATOR=true ;;
    --producer) PRODUCER=$2 HAS_PRODUCER=true ;;
    *) usage ;;
  esac
  shift 2
done
[ $# -eq 1 ] || usage
PDF=$1
case $LENGTH in '' | *[!0-9]*) usage ;; esac
[ -n "$SHA" ] && [ -n "$TITLE" ] && [ -n "$CREATED" ] && [ -n "$MODIFIED" ] || usage
case $TRAPPED in True | False) ;; *) usage ;; esac
[ -f "$PDF" ] || die "$PDF: no such file"

if command -v sha256sum >/dev/null 2>&1; then
  sha256() { sha256sum | cut -d' ' -f1; }
else
  sha256() { shasum -a 256 | cut -d' ' -f1; }
fi

# pdf_date DATE: the PDF date of an XMP date (D:20000101000000Z,
# D:20000101000000+09'00')
pdf_date() {
  d=$(printf '%s\n' "$1" | sed -n 's/^\([0-9]\{4\}\)-\([0-9][0-9]\)-\([0-9][0-9]\)T\([0-9][0-9]\):\([0-9][0-9]\):\([0-9][0-9]\)Z$/D:\1\2\3\4\5\6Z/p')
  [ -n "$d" ] || d=$(printf '%s\n' "$1" | sed -n "s/^\([0-9]\{4\}\)-\([0-9][0-9]\)-\([0-9][0-9]\)T\([0-9][0-9]\):\([0-9][0-9]\):\([0-9][0-9]\)\([+-][0-9][0-9]\):\([0-9][0-9]\)\$/D:\1\2\3\4\5\6\7'\8'/p")
  [ -n "$d" ] || die "$1: not an XMP date with seconds and a time zone"
  printf '%s' "$d"
}

# pdf_text TEXT: a PDF string of TEXT, literal when it is printable ASCII,
# UTF-16BE with the byte order mark otherwise
pdf_text() {
  if printf '%s' "$1" | grep -q '[^ -~]'; then
    printf '<feff%s>' "$(printf '%s' "$1" | iconv -f UTF-8 -t UTF-16BE | od -An -v -tx1 | tr -d ' \n')"
  else
    printf '(%s)' "$(printf '%s' "$1" | sed 's/[\\()]/\\&/g')"
  fi
}

# xml TEXT: TEXT escaped for an XML attribute or element
xml() { printf '%s' "$1" | sed 's/&/\&amp;/g; s/</\&lt;/g; s/>/\&gt;/g; s/"/\&quot;/g'; }

CREATED_PDF=$(pdf_date "$CREATED")
MODIFIED_PDF=$(pdf_date "$MODIFIED")

WORK=$(mktemp -d)
trap 'rm -rf "${WORK:?}"' EXIT
trap 'rm -rf "${WORK:?}"; exit 1' HUP INT TERM

SIZE=$(wc -c <"$PDF" | tr -d ' ')
[ "$SIZE" -ge "$LENGTH" ] || die "$PDF: $SIZE bytes, shorter than the original of $LENGTH bytes"
head -c "$LENGTH" "$PDF" >"$WORK/original"
GOT=$(sha256 <"$WORK/original")
[ "$GOT" = "$SHA" ] || die "$PDF: the first $LENGTH bytes have the SHA-256 $GOT, not $SHA of the original"

# the trailer of the original: the last startxref and the dictionary before it
STARTXREF=$(tail -c 1024 "$WORK/original" | tr '\r' '\n' | awk '$0 == "startxref" { getline; v = $0 } END { print v }')
case $STARTXREF in '' | *[!0-9]*) die "$PDF: no startxref in the original" ;; esac
TRAILER=$(tail -c 4096 "$WORK/original" | tr '\r\n' '  ' | sed -n 's/.*trailer *<<\(.*\)>> *startxref.*/\1/p')
[ -n "$TRAILER" ] || die "$PDF: no classic trailer in the original"
case $TRAILER in *"/Prev"* | *"/Encrypt"* | *"/XRefStm"*) die "$PDF: the original has /Prev, /Encrypt or /XRefStm in its trailer" ;; esac
field() { printf '%s\n' "$TRAILER" | sed -n "s/.*\\/$1 *\\([0-9][0-9]*\\) 0 R.*/\\1/p"; }
OBJECTS=$(printf '%s\n' "$TRAILER" | sed -n 's/.*\/Size *\([0-9][0-9]*\).*/\1/p')
ROOT=$(field Root)
INFO=$(field Info)
[ -n "$OBJECTS" ] && [ -n "$ROOT" ] && [ -n "$INFO" ] || die "$PDF: the trailer of the original lacks /Size, /Root or /Info"
ID=$(printf '%s\n' "$TRAILER" | sed -n 's/.*\/ID *\[ *<\([0-9A-Fa-f]*\)> *<\([0-9A-Fa-f]*\)> *\].*/\1 \2/p')
case $TRAILER in
  *"/ID"*) [ -n "$ID" ] || die "$PDF: the trailer ID of the original is not two hexadecimal strings" ;;
  # no ID: both parts are the first 16 bytes of the SHA-256 of the original
  *) ID="$(printf '%.32s' "$SHA") $(printf '%.32s' "$SHA")" ;;
esac
ID0=$(printf '%s\n' "$ID" | cut -d' ' -f1 | tr 'A-F' 'a-f')
ID1=$(printf '%s\n' "$ID" | cut -d' ' -f2 | tr 'A-F' 'a-f')

# the cross-reference section: "xref", the subsection "0 OBJECTS", and the
# entries of 20 bytes
XREF=$(tail -c "+$((STARTXREF + 1))" "$WORK/original" | head -c 64 | head -n 2)
[ "$(printf '%s\n' "$XREF" | tr -d '\r' | sed -n 1p)" = xref ] || die "$PDF: startxref does not point at a classic cross-reference section"
[ "$(printf '%s\n' "$XREF" | tr -d '\r' | sed -n 2p | tr -s ' ' | sed 's/ $//')" = "0 $OBJECTS" ] || die "$PDF: the cross-reference section is not one subsection of objects 0 to $((OBJECTS - 1))"
ENTRIES=$((STARTXREF + $(tail -c "+$((STARTXREF + 1))" "$WORK/original" | head -c 64 | head -n 2 | wc -c | tr -d ' ')))
# offset N: the byte offset of object N, which is in use with generation 0
offset() {
  e=$(tail -c "+$((ENTRIES + 20 * $1 + 1))" "$WORK/original" | head -c 18)
  case $e in [0-9][0-9][0-9][0-9][0-9][0-9][0-9][0-9][0-9][0-9]" 00000 n") ;; *) die "$PDF: object $1 is not in use with generation 0" ;; esac
  printf '%s' "$e" | cut -c1-10 | sed 's/^0*\(.\)/\1/'
}

# the Catalog of the original, given /Metadata of the new stream
METADATA=$OBJECTS
CATALOG_AT=$(offset "$ROOT")
CATALOG=$(tail -c "+$((CATALOG_AT + 1))" "$WORK/original" | head -c 65536 | sed '/endobj/q')
case $CATALOG in "$ROOT 0 obj"*endobj*) ;; *) die "$PDF: object $ROOT is not a Catalog object" ;; esac
CATALOG=${CATALOG#"$ROOT 0 obj"}
CATALOG=${CATALOG%endobj*}
case $CATALOG in *"/Metadata"* | *stream*) die "$PDF: the Catalog already has /Metadata or is not a dictionary" ;; esac
case $CATALOG in *"/Type /Catalog"* | *"/Type/Catalog"*) ;; *) die "$PDF: object $ROOT is not a Catalog" ;; esac
REST=${CATALOG##*>>}
[ -z "$(printf '%s' "$REST" | tr -d ' \t\r\n')" ] || die "$PDF: the Catalog does not end with >>"
CATALOG=${CATALOG%>>*}

# the XMP packet
{
  printf '<?xpacket begin="\357\273\277" id="W5M0MpCehiHzreSzNTczkc9d"?>\n'
  printf '<x:xmpmeta xmlns:x="adobe:ns:meta/">\n'
  printf '<rdf:RDF xmlns:rdf="http://www.w3.org/1999/02/22-rdf-syntax-ns#">\n'
  printf '<rdf:Description rdf:about=""\n'
  printf ' xmlns:pdfxid="http://www.npes.org/pdfx/ns/id/"\n'
  printf ' xmlns:pdf="http://ns.adobe.com/pdf/1.3/"\n'
  printf ' xmlns:xmpMM="http://ns.adobe.com/xap/1.0/mm/"\n'
  printf ' xmlns:xmp="http://ns.adobe.com/xap/1.0/"\n'
  printf ' xmlns:dc="http://purl.org/dc/elements/1.1/"\n'
  printf ' pdfxid:GTS_PDFXVersion="PDF/X-4"\n'
  printf ' pdf:Trapped="%s"\n' "$TRAPPED"
  printf ' xmpMM:DocumentID="uuid:%s-%s-%s-%s-%s"\n' "$(printf '%s' "$ID0" | cut -c1-8)" "$(printf '%s' "$ID0" | cut -c9-12)" "$(printf '%s' "$ID0" | cut -c13-16)" "$(printf '%s' "$ID0" | cut -c17-20)" "$(printf '%s' "$ID0" | cut -c21-32)"
  printf ' xmpMM:VersionID="1"\n'
  printf ' xmpMM:RenditionClass="default"\n'
  printf ' xmp:CreateDate="%s"\n' "$CREATED"
  printf ' xmp:ModifyDate="%s"\n' "$MODIFIED"
  printf ' xmp:MetadataDate="%s"' "$MODIFIED"
  [ "$HAS_CREATOR" = false ] || printf '\n xmp:CreatorTool="%s"' "$(xml "$CREATOR")"
  [ "$HAS_PRODUCER" = false ] || printf '\n pdf:Producer="%s"' "$(xml "$PRODUCER")"
  [ "$HAS_KEYWORDS" = false ] || printf '\n pdf:Keywords="%s"' "$(xml "$KEYWORDS")"
  printf '>\n'
  printf ' <dc:title><rdf:Alt><rdf:li xml:lang="x-default">%s</rdf:li></rdf:Alt></dc:title>\n' "$(xml "$TITLE")"
  [ "$HAS_AUTHOR" = false ] || printf ' <dc:creator><rdf:Seq><rdf:li>%s</rdf:li></rdf:Seq></dc:creator>\n' "$(xml "$AUTHOR")"
  [ "$HAS_SUBJECT" = false ] || printf ' <dc:description><rdf:Alt><rdf:li xml:lang="x-default">%s</rdf:li></rdf:Alt></dc:description>\n' "$(xml "$SUBJECT")"
  printf '</rdf:Description>\n'
  printf '</rdf:RDF>\n'
  printf '</x:xmpmeta>\n'
  printf '<?xpacket end="w"?>'
} >"$WORK/xmp"

# the update, after the original and an end of line
OUT=$WORK/out
cp "$WORK/original" "$OUT"
[ "$(tail -c 1 "$OUT" | od -An -tx1 | tr -d ' \n')" = 0a ] || printf '\n' >>"$OUT"
at() { wc -c <"$OUT" | tr -d ' '; }
AT_METADATA=$(at)
{
  printf '%s 0 obj\n<< /Type /Metadata /Subtype /XML /Length %s >>\nstream\n' "$METADATA" "$(wc -c <"$WORK/xmp" | tr -d ' ')"
  cat "$WORK/xmp"
  printf '\nendstream\nendobj\n'
} >>"$OUT"
AT_CATALOG=$(at)
printf '%s 0 obj%s/Metadata %s 0 R\n>>\nendobj\n' "$ROOT" "$CATALOG" "$METADATA" >>"$OUT"
AT_INFO=$(at)
{
  printf '%s 0 obj\n<<\n' "$INFO"
  printf '/Title %s\n' "$(pdf_text "$TITLE")"
  [ "$HAS_AUTHOR" = false ] || printf '/Author %s\n' "$(pdf_text "$AUTHOR")"
  [ "$HAS_SUBJECT" = false ] || printf '/Subject %s\n' "$(pdf_text "$SUBJECT")"
  [ "$HAS_KEYWORDS" = false ] || printf '/Keywords %s\n' "$(pdf_text "$KEYWORDS")"
  [ "$HAS_CREATOR" = false ] || printf '/Creator %s\n' "$(pdf_text "$CREATOR")"
  [ "$HAS_PRODUCER" = false ] || printf '/Producer %s\n' "$(pdf_text "$PRODUCER")"
  printf '/CreationDate (%s)\n/ModDate (%s)\n' "$CREATED_PDF" "$MODIFIED_PDF"
  printf '/Trapped /%s\n/GTS_PDFXVersion (PDF/X-4)\n>>\nendobj\n' "$TRAPPED"
} >>"$OUT"
AT_XREF=$(at)
# the subsections in the order of the object numbers
for entry in "$ROOT $AT_CATALOG" "$INFO $AT_INFO" "$METADATA $AT_METADATA"; do printf '%s\n' "$entry"; done |
  sort -n |
  awk 'BEGIN { print "xref" } { printf "%d 1\n%010d 00000 n \n", $1, $2 }' >>"$OUT"
printf 'trailer\n<< /Size %s /Root %s 0 R /Info %s 0 R /ID [<%s> <%s>] /Prev %s >>\nstartxref\n%s\n%%%%EOF\n' \
  "$((OBJECTS + 1))" "$ROOT" "$INFO" "$ID0" "$ID1" "$STARTXREF" "$AT_XREF" >>"$OUT"

# root ADR 0771 I2: the original is the prefix of the result, untouched
if ! head -c "$LENGTH" "$OUT" | cmp -s - "$WORK/original"; then
  die "root ADR 0771 I2: the first $LENGTH bytes of the result differ from the original"
fi
cp "$OUT" "$PDF"
