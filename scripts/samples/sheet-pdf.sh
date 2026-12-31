#!/bin/sh
# Compares the PDFs that golem lsp makes of single sheets with the PDF of the
# whole book (root ADR 0830). It builds a copy of the book with
# golem build --source-map, asks one golem lsp for each sheet with
# golem/sheetPdf, and compares the pages drawn by shem render with the same
# pages of the book, pixel by pixel. The pages may differ in the leaders of
# a table of contents (I1); its sheet is left out by naming the others. Not in the CI: the books take minutes.
#
# Then it starts one golem lsp for each sheet and asks for the sheet at once,
# and again after golem/sheetPdfRefresh, and compares the two PDFs in the same
# way (root ADR 0872 A1). A sheet that waits for the whole book is named as
# "waited". Titles of other sheets with decoration are plain in the first PDF.
#
#   GOLEM=<path of golem> SHEM=<path of shem> sheet-pdf.sh BOOK [SHEET...]
#   GOLEM=<path of golem> sheet-pdf.sh --measure N BOOK SHEET
#   GOLEM=<path of golem> sheet-pdf.sh --first N BOOK SHEET
#
# BOOK is the folder of a manifest.toml, SHEET a path of its chapters; without
# one, every sheet is compared. The script ends with 1 when a page differs.
# --measure asks for the sheet N times instead, each after a change of one
# sentence that is not saved, and writes the seconds from the request to the
# response and their median (A2 and A3). --first starts golem lsp N times and
# writes the seconds of the first request of each, sent with the start, and
# their median (root ADR 0872 A2 and A3), with what `numbers` of the response
# says and the seconds until golem/sheetPdfRefresh. GOLEM and SHEM are golem and shem on
# PATH when they are not set; DPI (60) is the resolution of the comparison and
# BUILD_OPTIONS holds more options of golem build, as --force-print G07120.
# Everything is written to a new directory that is removed after.
set -eu
usage() { echo "usage: sheet-pdf.sh [--measure N | --first N] BOOK [SHEET...]" >&2; exit 2; }
ROUNDS=0
MODE=whole
case "${1:-}" in
  --measure | --first)
    [ $# -eq 4 ] || usage
    MODE=${1#--}
    ROUNDS=$2
    shift 2
    ;;
esac
[ $# -ge 1 ] && [ -f "$1/manifest.toml" ] || usage
SOURCE=$1
shift
GOLEM=${GOLEM:-golem}
SHEM=${SHEM:-shem}
[ "$MODE" = whole ] || SHEM=true
for tool in "$GOLEM" "$SHEM" perl; do
  command -v "$tool" >/dev/null 2>&1 || { echo "sheet-pdf: no program at $tool" >&2; exit 1; }
done
WORK=$(mktemp -d "${TMPDIR:-/tmp}/sheet-pdf.XXXXXX")
WORK=$(cd "$WORK" && pwd -P)
trap 'rm -rf "${WORK:?}"' EXIT
trap 'rm -rf "${WORK:?}"; exit 1' HUP INT TERM

cp -R "$SOURCE" "$WORK/book"
rm -rf "$WORK/book/build"
# the options are words of their own
# shellcheck disable=SC2086
(cd "$WORK/book" && "$GOLEM" build --target pdf --source-map ${BUILD_OPTIONS:-}) >"$WORK/build.log" 2>&1 || {
  tail -n 20 "$WORK/build.log" >&2
  exit 1
}
VALUES=$(find "$WORK/book/build" -name page-values.json | head -n 1)
[ -n "$VALUES" ] || { echo "sheet-pdf: the build wrote no page-values.json" >&2; exit 1; }

cat >"$WORK/client.pl" <<'PERL'
use strict;
use warnings;
use Encode qw(decode_utf8 encode_utf8);
use IPC::Open2;
use JSON::PP;
use Time::HiRes qw(time);

my ($golem, $work, $values, $mode, $rounds, @sheets) = @ARGV;
my $root = "$work/book";
my $json = JSON::PP->new->utf8->canonical;
my $slurp = sub { open my $f, '<:raw', $_[0] or die "$_[0]: $!"; local $/; <$f> };
chdir $root or die $!;
my ($pid, $out, $in, $refreshed);
my $id = 0;
sub post {
  my $body = $json->encode({ jsonrpc => '2.0', @_ });
  print {$in} 'Content-Length: ' . length($body) . "\r\n\r\n$body";
}
sub request {
  my ($method, $params) = @_;
  post(id => ++$id, method => $method, params => $params);
  while (1) {
    my $message = receive();
    return $message if !exists $message->{method} && defined $message->{id} && $message->{id} eq $id;
  }
}
# one message of the server; the time of the last golem/sheetPdfRefresh is kept
sub receive {
  my $size = 0;
  while (defined(my $line = <$out>)) {
    $line =~ s/\r?\n\z//;
    last if $line eq '';
    $size = $1 if $line =~ /^Content-Length: (\d+)/i;
  }
  die "golem lsp ended\n" unless $size;
  my $read = 0;
  my $body = '';
  while ($read < $size) { my $n = read $out, $body, $size - $read, $read; die "golem lsp ended\n" unless $n; $read += $n }
  my $message = $json->decode($body);
  $refreshed = time if ($message->{method} // '') eq 'golem/sheetPdfRefresh';
  return $message;
}
sub uri { 'file://' . join '/', map { my $p = $_; $p =~ s/([^A-Za-z0-9._~-])/sprintf '%%%02X', ord $1/ge; $p } split m{/}, "$root/$_[0]", -1 }

# a client that shows provisional numbers declares it, the others wait for the whole book
sub start {
  my ($provisional) = @_;
  $pid = open2($out, $in, $golem, 'lsp');
  binmode $_ for $in, $out;
  $in->autoflush(1);
  $refreshed = undef;
  my $capabilities = $provisional ? { experimental => { golem => { provisionalNumbers => JSON::PP::true } } } : {};
  request('initialize', { processId => undef, rootUri => uri(''), capabilities => $capabilities });
  post(method => 'initialized', params => {});
}
sub stop {
  close $in;
  kill 'TERM', $pid;
  waitpid $pid, 0;
}
sub opened {
  my ($sheet) = @_;
  my $text = decode_utf8($slurp->("$root/$sheet"));
  post(method => 'textDocument/didOpen', params => { textDocument => { uri => uri($sheet), languageId => 'golem', version => 0, text => $text } });
  return $text;
}
sub median { my @sorted = sort { $a <=> $b } @_; printf "median\t%.2f\n", $sorted[$#sorted / 2] }
my $recorded = $json->decode($slurp->($values));
@sheets = map { encode_utf8($_->{path}) } @{ $recorded->{sheets} } unless @sheets;
my %approved;
sub sheet {
  my ($sheet, $dir) = @_;
  while (1) {
    my $answer = request('golem/sheetPdf', { textDocument => { uri => uri($sheet) }, outputDir => $dir, pageValues => $values, approvedFonts => [values %approved] });
    die "$sheet: " . $json->encode($answer->{error}) . "\n" if $answer->{error};
    my $result = $answer->{result};
    return $result if $result->{kind} eq 'built';
    # a font is asked for in one response only, once for each of its roles
    my @fonts = @{ $result->{fonts} };
    die "$sheet: asked twice for a font\n" if grep { $approved{"$_->{sha256} $_->{face}"} } @fonts;
    $approved{"$_->{sha256} $_->{face}"} = { sha256 => $_->{sha256}, face => $_->{face} } for @fonts;
  }
}
if ($mode eq 'first') {
  # the fonts are approved before the rounds that are measured
  start(0);
  sheet($sheets[0], "$work/sheet");
  stop();
  my @seconds;
  for my $round (1 .. $rounds) {
    start(1);
    opened($sheets[0]);
    my $start = time;
    my $result = sheet($sheets[0], "$work/sheet");
    push @seconds, time - $start;
    my $whole = '-';
    if ($result->{numbers} ne 'current') {
      receive() until $refreshed;
      $whole = sprintf '%.2f', $refreshed - $start;
    }
    printf "%d\t%.2f\t%s\t%s\n", $round, $seconds[-1], $result->{numbers}, $whole;
    stop();
  }
  median(@seconds);
} elsif ($mode eq 'measure') {
  start(0);
  my $text = opened($sheets[0]);
  sheet($sheets[0], "$work/sheet");
  my @seconds;
  for my $round (1 .. $rounds) {
    my $changed = $text;
    my $more = "\x{3068}" x $round;
    $changed =~ s/(.*)\x{3002}/$1$more\x{3002}/s or die "no sentence to change\n";
    post(method => 'textDocument/didChange', params => { textDocument => { uri => uri($sheets[0]), version => $round }, contentChanges => [{ text => $changed }] });
    my $start = time;
    sheet($sheets[0], "$work/sheet");
    push @seconds, time - $start;
    printf "%d\t%.2f\n", $round, $seconds[-1];
  }
  median(@seconds);
  stop();
} else {
  start(0);
  my $n = 0;
  for my $sheet (@sheets) {
    my $start = time;
    my $result = sheet($sheet, "$work/sheets/" . ++$n);
    printf "%d\t%d\t%s\t%s\t%.2f\t%s\n", $n, $result->{firstPage}{physical}, $result->{pageNumbers}, $result->{position}, time - $start, $sheet;
  }
  stop();
  # the sheets right after the start, and after the whole book
  open my $early, '>:raw', "$work/early.tsv" or die $!;
  $n = 0;
  for my $sheet (@sheets) {
    start(1);
    opened($sheet);
    my $first = sheet($sheet, "$work/early/" . ++$n);
    if ($first->{numbers} ne 'current') {
      receive() until $refreshed;
      my $then = sheet($sheet, "$work/late/$n");
      die "$sheet: $then->{numbers} after golem/sheetPdfRefresh\n" if $then->{numbers} ne 'current';
    }
    print {$early} "$n\t$first->{numbers}\t$sheet\n";
    stop();
  }
  close $early or die $!;
}
PERL

if [ "$MODE" != whole ]; then
  perl "$WORK/client.pl" "$GOLEM" "$WORK" "$VALUES" "$MODE" "$ROUNDS" "$@" 2>"$WORK/lsp.log" || { tail -n 20 "$WORK/lsp.log" >&2; exit 1; }
  exit 0
fi

render() { "$SHEM" render --dpi "${DPI:-60}" --format ppm "$1" "$2" >"$WORK/render.log" 2>&1 || { cat "$WORK/render.log" >&2; exit 1; }; }
perl "$WORK/client.pl" "$GOLEM" "$WORK" "$VALUES" "$MODE" 0 "$@" >"$WORK/answers.tsv" 2>"$WORK/lsp.log" || { tail -n 20 "$WORK/lsp.log" >&2; exit 1; }
WHOLE=$(find "$(dirname "$VALUES")" -name '*.pdf' | head -n 1)
render "$WHOLE" "$WORK/whole"
whole() { sed -n "${1}p" "$WORK/whole.txt"; }
# the pages of the book with text of a manuscript, one number a line
perl -MJSON::PP -0777 -ne '
  my %pages = map { $_->{page} => 1 } @{ decode_json($_)->{runs} };
  print "$_\n" for sort { $a <=> $b } keys %pages;
' "$(dirname "$VALUES")/layout-map.json" >"$WORK/text-pages.txt"
# whether a page of the book is of one colour: the PDF of a sheet leaves out
# the blank pages in it (I9). A page with only what its master draws, as the
# back of a cover, is left out too; it is named in the output, since the
# image alone cannot tell it from a page of the sheet
blank() {
  image_of_page=$(whole "$1")
  [ -n "$image_of_page" ] && perl -0777 -ne 's/\AP6\s+\d+\s+\d+\s+\d+\s//; exit($_ ne substr($_, 0, 3) x (length($_) / 3))' "$image_of_page"
}
find "$WORK/whole" -name '*.ppm' | sort >"$WORK/whole.txt"
status=0
tab=$(printf '\t')
while IFS="$tab" read -r n first numbers position seconds sheet; do
  render "$WORK/sheets/$n/sheet.pdf" "$WORK/pages"
  find "$WORK/pages" -name '*.ppm' | sort >"$WORK/pages.txt"
  count=0
  page=$first
  different=
  skipped=
  while read -r image; do
    count=$((count + 1))
    while ! cmp -s "$image" "$(whole "$page")"; do
      if ! blank "$page"; then
        if [ -z "$(whole "$page")" ] || grep -qx "$page" "$WORK/text-pages.txt"; then
          different="$different $page"
          break
        fi
        skipped="$skipped $page"
      fi
      page=$((page + 1))
    done
    page=$((page + 1))
  done <"$WORK/pages.txt"
  rm -rf "$WORK/pages"
  if [ "$count" -gt 0 ] && [ -z "$different" ]; then
    echo "same	$sheet	$count pages from $first	$numbers/$position	$seconds s${skipped:+	left out without text:$skipped}"
  else
    echo "DIFFERENT	$sheet	$count pages from $first	$numbers/$position	$seconds s	pages:$different${skipped:+	left out without text:$skipped}"
    status=1
  fi
done <"$WORK/answers.tsv"
# the first PDF of each sheet with the one after the whole book
while IFS="$tab" read -r n numbers sheet; do
  if [ "$numbers" = current ]; then
    echo "waited	$sheet"
    continue
  fi
  render "$WORK/early/$n/sheet.pdf" "$WORK/pages"
  render "$WORK/late/$n/sheet.pdf" "$WORK/then"
  if diff -rq "$WORK/pages" "$WORK/then" >"$WORK/pages.diff"; then
    echo "first same	$sheet	$numbers"
  else
    echo "first DIFFERENT	$sheet	$numbers	$(sed "s#$WORK/[a-z]*##g" "$WORK/pages.diff" | tr '\n' ' ')"
    status=1
  fi
  rm -rf "$WORK/pages" "$WORK/then"
done <"$WORK/early.tsv"
exit "$status"
