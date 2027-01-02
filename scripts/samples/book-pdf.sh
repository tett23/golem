#!/bin/sh
# Compares the files that golem lsp makes of a whole book with
# golem/bookPdf, from the state of the build before, with those of golem
# build (root ADR 0896 I1), over the 16 states of edits.sh, and measures the
# builds. Not in the CI of pull requests: the books take minutes.
#
#   GOLEM=<path of golem> [SHEM=<path of shem>] book-pdf.sh NAME BOOK
#   GOLEM=<path of golem> book-pdf.sh --measure N EDIT NAME BOOK
#   GOLEM=<path of golem> book-pdf.sh --churn N FILE BOOK
#   GOLEM=<path of golem> book-pdf.sh --complete FILE BOOK
#
# BOOK is the folder of a manifest.toml, NAME its edits in edits.sh: manual,
# kanikosen, logic or slides. Each state is a line: whether the files and the
# diagnostics are those of golem build, the seconds and the billions of
# instructions of golem lsp from the request to the response, the same of
# golem build, the pages of the book and the pages said to be changed. With
# SHEM, the pages that shem draws otherwise than in the state before at 72
# dpi are counted too, and one that is not said to be changed is an error.
# The last line is the largest resident set of golem lsp in MiB. The script
# ends with 1 when anything differs.
#
# --measure makes the EDIT of edits.sh N times, each in a new golem lsp that
# has set the book as it was, and writes the seconds, the instructions, the
# pages and how many of them changed for each, and the medians. golem build is measured once.
# --churn sets the book N times, each after another character in another
# paragraph of FILE that is not saved, and writes the bytes of the values
# that live after each build, from the statistics of the runtime.
# --complete asks for completions in FILE every 100 ms while the book is
# being set after a character, and for 5 seconds after, and writes the median
# and the largest time of the answers.
#
# Instructions are counted on macOS only, with cc. GOLEM is golem on PATH when it is not
# set; BUILD_OPTIONS holds more options of golem build. Everything is written
# to a new directory that is removed after.
set -eu
usage() { echo "usage: book-pdf.sh NAME BOOK | --measure N EDIT NAME BOOK | --churn N FILE BOOK | --complete FILE BOOK" >&2; exit 2; }
HERE=$(cd "$(dirname "$0")" && pwd)
. "$HERE/edits.sh"
MODE=states
ROUNDS=0
EDIT=
FILE=
NAME=
case "${1:-}" in
  --measure) [ $# -eq 5 ] || usage; MODE=measure; ROUNDS=$2; EDIT=$3; NAME=$4; BOOK=$5 ;;
  --churn) [ $# -eq 4 ] || usage; MODE=churn; ROUNDS=$2; FILE=$3; BOOK=$4 ;;
  --complete) [ $# -eq 3 ] || usage; MODE=complete; FILE=$2; BOOK=$3 ;;
  -*) usage ;;
  *) [ $# -eq 2 ] || usage; NAME=$1; BOOK=$2 ;;
esac
[ -f "$BOOK/manifest.toml" ] || usage
GOLEM=${GOLEM:-golem}
for tool in "$GOLEM" perl ${SHEM:+"$SHEM"}; do
  command -v "$tool" >/dev/null 2>&1 || { echo "book-pdf: no program at $tool" >&2; exit 1; }
done
GOLEM=$(command -v "$GOLEM")
WORK=$(mktemp -d "${TMPDIR:-/tmp}/book-pdf.XXXXXX")
WORK=$(cd "$WORK" && pwd -P)
ended() {
  [ ! -s "$WORK/pid" ] || kill "$(cat "$WORK/pid")" 2>/dev/null || :
  rm -rf "${WORK:?}"
}
trap ended EXIT
trap 'exit 1' HUP INT TERM
# the fonts may be links out of the folder
cp -RL "$BOOK" "$WORK/book"
rm -rf "$WORK/book/build" "$WORK/book/.golem"
cp -R "$WORK/book" "$WORK/first"

# what a process has used so far: its instructions and its largest resident set
COUNTER=
if [ "$(uname -s)" = Darwin ] && command -v cc >/dev/null 2>&1; then
  cat >"$WORK/counter.c" <<'C'
#include <libproc.h>
#include <stdio.h>
#include <stdlib.h>
int main(int argc, char **argv) {
  struct rusage_info_v4 r;
  if (argc < 2 || proc_pid_rusage(atoi(argv[1]), RUSAGE_INFO_V4, (rusage_info_t *)&r)) return 1;
  printf("%llu\n", r.ri_instructions);
  return 0;
}
C
  cc -o "$WORK/counter" "$WORK/counter.c" && COUNTER=$WORK/counter
fi

cat >"$WORK/client.pl" <<'PERL'
use strict;
use warnings;
use Encode qw(decode_utf8 encode_utf8);
use IO::Select;
use IPC::Open2;
use JSON::PP;
use Time::HiRes qw(time sleep);

my ($golem, $work, $counter, $mode, $rounds, $file) = @ARGV;
my $root = "$work/book";
my $json = JSON::PP->new->utf8->canonical;
my $slurp = sub { open my $f, '<:raw', $_[0] or die "$_[0]: $!"; local $/; <$f> };
$| = 1;
chdir $root or die $!;
my ($out, $in);
# the statistics of the runtime give the values that live after each collection,
# on the error stream: golem takes no option that names a file (docs/adr/0050)
local $ENV{GHCRTS} = '-S' . ($ENV{GHCRTS} ? " $ENV{GHCRTS}" : '') if $mode eq 'churn';
# the shell writes its number and becomes golem lsp, as time has one of its own
unlink "$work/pid";
my @timed = $counter ? ('/usr/bin/time', '-l', '-o', "$work/lsp.time") : ();
my $child = open2($out, $in, @timed, 'sh', '-c', 'echo $$ >"$1"; exec "$2" lsp', 'sh', "$work/pid", $golem);
binmode $_ for $in, $out;
$in->autoflush(1);
sleep 0.02 until -s "$work/pid";
my $pid = $slurp->("$work/pid") + 0;
my $id = 0;
my %answers;
my $buffer = '';
sub post {
  my $body = $json->encode({ jsonrpc => '2.0', @_ });
  syswrite_all('Content-Length: ' . length($body) . "\r\n\r\n$body");
}
sub syswrite_all { my $bytes = shift; while (length $bytes) { my $n = syswrite $in, $bytes; die "golem lsp ended\n" unless $n; substr($bytes, 0, $n) = '' } }
# reads what the server sends for so long, or until it has sent something
sub listen_for {
  my ($seconds) = @_;
  return unless IO::Select->new($out)->can_read($seconds);
  my $n = sysread $out, $buffer, 1 << 20, length $buffer;
  die "golem lsp ended\n" unless $n;
  while ($buffer =~ /\A(.*?)\r\n\r\n/s) {
    my ($header, $start) = ($1, $+[0]);
    my ($size) = $header =~ /Content-Length: (\d+)/i;
    last if length($buffer) < $start + $size;
    my $message = $json->decode(substr $buffer, $start, $size);
    substr($buffer, 0, $start + $size) = '';
    if (!exists $message->{method}) { $answers{ $message->{id} } = [time, $message] if defined $message->{id} }
    elsif (defined $message->{id}) { post(id => $message->{id}, result => undef) }
  }
}
sub send_request { my ($method, $params) = @_; post(id => ++$id, method => $method, params => $params); return $id }
sub answer { my ($n) = @_; listen_for(600) until $answers{$n}; return delete $answers{$n} }
sub request { return answer(send_request(@_))->[1] }
sub uri { 'file://' . join '/', map { my $p = $_; $p =~ s/([^A-Za-z0-9._~-])/sprintf '%%%02X', ord $1/ge; $p } split m{/}, $_[0] eq '' ? $root : "$root/$_[0]", -1 }
sub used { return 0 unless $counter; my $n = `$counter $pid`; return $n ? $n + 0 : 0 }
# until the server does nothing: the whole of the book is evaluated before the request that is measured
sub settle {
  my $quiet = 0;
  my $before = cpu();
  while ($quiet < 3) {
    my $until = time + 1;
    while ((my $left = $until - time) > 0) { listen_for($left) }
    my $now = cpu();
    $quiet = $now - $before < 0.05 ? $quiet + 1 : 0;
    $before = $now;
  }
}
sub cpu { my ($t) = `ps -o time= -p $pid`; my $s = 0; $s = $s * 60 + $_ for split /:/, $t; return $s }
my (%approved, $since);
sub book {
  while (1) {
    my $message = request('golem/bookPdf', { root => uri(''), outputDir => "$work/out", approvedFonts => [values %approved], defined $since ? (since => $since) : () });
    return { failed => $message->{error} } if $message->{error};
    my $result = $message->{result};
    if ($result->{kind} eq 'built') { $since = $result->{revision}; return $result }
    my @fonts = @{ $result->{fonts} };
    die "asked twice for a font\n" if grep { $approved{"$_->{sha256} $_->{face}"} } @fonts;
    $approved{"$_->{sha256} $_->{face}"} = { sha256 => $_->{sha256}, face => $_->{face} } for @fonts;
  }
}
sub measured {
  my ($start, $count) = (time, used());
  my $result = book();
  return ($result, time - $start, (used() - $count) / 1e9);
}
sub median { my @sorted = sort { $a <=> $b } @_; return $sorted[$#sorted / 2] }
sub opened {
  my $text = decode_utf8($slurp->("$root/$file"));
  post(method => 'textDocument/didOpen', params => { textDocument => { uri => uri($file), languageId => 'golem', version => 0, text => $text } });
  return $text;
}
sub typed { my ($version, $text) = @_; post(method => 'textDocument/didChange', params => { textDocument => { uri => uri($file), version => $version }, contentChanges => [{ text => $text }] }) }
# the text with a character more at the end of its nth sentence
sub more { my ($text, $n, $character) = @_; my $i = 0; my $count = () = $text =~ /\x{3002}/g; my $at = $n % $count; $text =~ s/\x{3002}/$i++ == $at ? "$character\x{3002}" : "\x{3002}"/ge; return $text }

request('initialize', { processId => undef, rootUri => uri(''), capabilities => { workspace => { didChangeWatchedFiles => { dynamicRegistration => JSON::PP::true } } } });
post(method => 'initialized', params => {});
if ($mode eq 'states') {
  # a line of the files changed for each build asked for: a manuscript as an
  # editor that opens it, the settings as one that watches them
  my ($version, %open) = (0);
  while (defined(my $line = <STDIN>)) {
    chomp $line;
    my @files = split /\t/, $line;
    for (grep { /\.gm\z/ } @files) {
      my ($document, $text) = ({ uri => uri($_), version => ++$version }, decode_utf8($slurp->("$root/$_")));
      if ($open{$_}++) { post(method => 'textDocument/didChange', params => { textDocument => $document, contentChanges => [{ text => $text }] }) }
      else { post(method => 'textDocument/didOpen', params => { textDocument => { %$document, languageId => 'golem', text => $text } }) }
    }
    my @settings = grep { !/\.gm\z/ } @files;
    post(method => 'workspace/didChangeWatchedFiles', params => { changes => [map { { uri => uri($_), type => 2 } } @settings] }) if @settings;
    settle();
    my ($result, $seconds, $instructions) = measured();
    if ($result->{failed}) { print "failed\t", $json->encode($result->{failed}), "\n"; next }
    open my $d, '>:raw', "$work/out/diagnostics.json" or die $!;
    print {$d} $json->encode($result->{diagnostics});
    close $d or die $!;
    printf "%.2f\t%.2f\t%d\t%s\n", $seconds, $instructions, $result->{pageCount}, ref $result->{changed} ? join(',', @{ $result->{changed} }) || 'none' : $result->{changed};
  }
} elsif ($mode eq 'churn') {
  my $text = opened();
  settle();
  book();
  for my $round (1 .. $rounds) {
    $text = more($text, 7 * $round, chr(0x3042 + $round));
    typed($round, $text);
    settle();
    my ($result, $seconds) = measured();
    die $json->encode($result->{failed}) . "\n" if $result->{failed};
    # the runtime collects everything when the server has nothing to do
    settle();
    my $live = 0;
    for (split /\n/, $slurp->("$work/lsp.log")) { my @f = split ' '; $live = $f[2] if /\(Gen: +1\)/ }
    printf "%d\t%.2f\t%d\n", $round, $seconds, $live;
  }
} else {
  my $text = opened();
  settle();
  book();
  settle();
  typed(1, more($text, 3, "\x{3068}"));
  settle();
  my %asked;
  my @waits;
  my $n = send_request('golem/bookPdf', { root => uri(''), outputDir => "$work/out", approvedFonts => [values %approved], since => $since });
  my ($start, $done) = (time, undef);
  while (!defined $done || time < $done + 5) {
    my $asked = send_request('textDocument/completion', { textDocument => { uri => uri($file) }, position => { line => 0, character => 0 } });
    $asked{$asked} = time;
    my $until = time + 0.1;
    while ((my $left = $until - time) > 0) { listen_for($left) }
    for (keys %asked) { push @waits, (delete $answers{$_})->[0] - delete $asked{$_} if $answers{$_} }
    if (!defined $done && $answers{$n}) { $done = (delete $answers{$n})->[0]; printf "book\t%.2f\n", $done - $start }
  }
  for (keys %asked) { push @waits, answer($_)->[0] - $asked{$_} }
  printf "completions\t%d\nmedian\t%.3f\nlargest\t%.3f\n", scalar @waits, median(@waits), (sort { $b <=> $a } @waits)[0];
}
request('shutdown', undef);
post(method => 'exit', params => undef);
close $in;
close $out;
waitpid $child, 0;
unlink "$work/pid";
PERL

lsp() { perl "$WORK/client.pl" "$GOLEM" "$WORK" "$COUNTER" "$@" 2>>"$WORK/lsp.log" || { tail -n 20 "$WORK/lsp.log" >&2; exit 1; }; }
case "$MODE" in
  churn | complete)
    lsp "$MODE" "$ROUNDS" "$FILE"
    exit 0
    ;;
esac

# a golem lsp that answers on descriptor 4 a line for each line on 3
start() {
  rm -f "$WORK/asked" "$WORK/told"
  mkfifo "$WORK/asked" "$WORK/told"
  lsp states 0 "" <"$WORK/asked" >"$WORK/told" &
  CLIENT=$!
  exec 3>"$WORK/asked" 4<"$WORK/told"
}
stop() { exec 3>&- 4<&-; wait "$CLIENT" || exit 1; }
# ask EDIT: the book after the edit, as one line of the client
ask() {
  cp -R "$WORK/book/." "$WORK/before"
  (cd "$WORK/book" && edit "$NAME" "$1") || exit 1
  (cd "$WORK/book" && find . -type f) | sed 's#^\./##' | sort | while read -r f; do cmp -s "$WORK/book/$f" "$WORK/before/$f" || printf '%s\t' "$f"; done >&3
  echo >&3
  read -r answer <&4 || { echo "book-pdf: golem lsp ended" >&2; exit 1; }
}
# the book of golem build, its seconds and its billions of instructions
build() {
  rm -rf "$WORK/book/build"
  # the options are words of their own
  # shellcheck disable=SC2086
  (cd "$WORK/book" && if [ -n "$COUNTER" ]; then set -- /usr/bin/time -l "$GOLEM"; else set -- "$GOLEM"; fi && "$@" build --target pdf --no-notices --source-map --format json ${BUILD_OPTIONS:-}) >"$WORK/build.out" 2>"$WORK/build.log" || { tail -n 20 "$WORK/build.log" >&2; exit 1; }
  built=$(awk '/ real /{ s = $1 } /instructions retired/{ i = $1 } END { if (i) printf "%.2f\t%.2f", s, i / 1e9; else printf "-\t-" }' "$WORK/build.log")
}
tab=$(printf '\t')
# how many pages a list of the client has
counted() { case "$1" in all) echo all ;; none) echo 0 ;; *) printf '%s\n' "$1" | tr ',' '\n' | grep -c . ;; esac; }
medians() { sort -n | awk '{ v[NR] = $1 } END { print v[int((NR + 1) / 2)] }'; }

if [ "$MODE" = measure ]; then
  round=0
  while [ "$round" -lt "$ROUNDS" ]; do
    round=$((round + 1))
    rm -rf "$WORK/book" "$WORK/before"
    cp -R "$WORK/first" "$WORK/book"
    mkdir "$WORK/before"
    start
    ask none
    ask "$EDIT"
    stop
    echo "$round$tab${answer%"$tab"*}$tab$(counted "${answer##*"$tab"}")"
    printf '%s\n' "$answer" >>"$WORK/rounds"
  done
  build
  echo "golem build$tab$built"
  echo "median$tab$(cut -f1 "$WORK/rounds" | medians)$tab$(cut -f2 "$WORK/rounds" | medians)"
  exit 0
fi

mkdir "$WORK/before"
status=0
images=
start
for state in $names; do
  ask "$state"
  case "$answer" in failed*) echo "FAILED$tab$state$tab$answer"; status=1; continue ;; esac
  changed=${answer##*"$tab"}
  build
  same=same
  for pair in "book.pdf:$(cd "$WORK/book/build/pdf" && ls ./*.pdf)" layout-map.json:layout-map.json pages.json:pages.json page-values.json:page-values.json; do
    cmp -s "$WORK/out/${pair%%:*}" "$WORK/book/build/pdf/${pair#*:}" || same="DIFFERENT ${pair%%:*}"
  done
  perl -MJSON::PP -e 'local $/; my $j = JSON::PP->new->utf8->canonical; open my $a, "<:raw", $ARGV[0] or die; open my $b, "<:raw", $ARGV[1] or die; my $text = <$b>; my ($list) = $text =~ /^(\[.*\])\s*$/m or die "no diagnostics in the output of golem build\n"; exit($j->encode($j->decode(<$a>)) ne $j->encode($j->decode($list)))' "$WORK/out/diagnostics.json" "$WORK/build.log" || same="$same, DIFFERENT diagnostics"
  drawn=
  if [ -n "${SHEM:-}" ]; then
    rm -rf "$WORK/images"
    "$SHEM" render --dpi 72 --format ppm "$WORK/out/book.pdf" "$WORK/images" >"$WORK/render.log" 2>&1 || { cat "$WORK/render.log" >&2; exit 1; }
    (cd "$WORK/images" && find . -name '*.ppm' | sort | while read -r f; do cksum <"$f"; done) | awk '{ print NR, $0 }' >"$WORK/images.now"
    if [ -n "$images" ]; then
      drawn=$(grep -vxFf "$WORK/images.before" "$WORK/images.now" | cut -d' ' -f1 || :)
      if [ "$changed" != all ]; then
        for page in $drawn; do case ",$changed," in *",$page,"*) ;; *) same="$same, DIFFERENT page $page is not said to be changed" ;; esac; done
      fi
      drawn=$(printf '%s\n' "$drawn" | grep -c . || :)
    fi
    mv "$WORK/images.now" "$WORK/images.before"
    images=1
  fi
  case "$same" in same) ;; *) status=1 ;; esac
  count=$(counted "$changed")
  echo "$same$tab$state$tab${answer%"$tab"*}$tab$built$tab$count${drawn:+$tab$drawn}"
done
stop
[ ! -s "$WORK/lsp.time" ] || awk '/maximum resident set size/{ printf "largest resident set\t%d MiB\n", $1 / 1048576 }' "$WORK/lsp.time"
exit "$status"
