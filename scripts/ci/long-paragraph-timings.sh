#!/bin/sh
# Measure long-paragraph PDF typesetting time and heap allocation ratio
# (root ADR 0766):
#
#   long-paragraph-timings.sh --collect-file FILE
#   long-paragraph-timings.sh --prepare-n100
#   long-paragraph-timings.sh --prepare-ratio
#   long-paragraph-timings.sh --alloc-ratio
#   long-paragraph-timings.sh --help
#
# With GOLEM_LONG_PARAGRAPH_FILE set and not empty, the three metric modes
# read the pre-collected TSV without invoking cabal or golem; the measure job
# of budget.yml has no token and reads the artifact produced by
# measure-long-paragraph (root ADR 0706, root ADR 0766).
set -eu
HERE=$(cd "$(dirname "$0")" && pwd)
ROOT=$(cd "$HERE/../.." && pwd)

usage() {
  echo "usage: long-paragraph-timings.sh --collect-file FILE | --prepare-n100 | --prepare-ratio | --alloc-ratio | --help"
}

if [ $# -lt 1 ]; then
  usage >&2
  exit 2
fi

MODE=$1
COLLECT_FILE=
case "$MODE" in
  --help)
    [ $# -eq 1 ] || { usage >&2; exit 2; }
    usage
    exit 0
    ;;
  --collect-file)
    [ $# -eq 2 ] && [ -n "$2" ] || { usage >&2; exit 2; }
    COLLECT_FILE=$2
    ;;
  --prepare-n100 | --prepare-ratio | --alloc-ratio)
    [ $# -eq 1 ] || { usage >&2; exit 2; }
    ;;
  *)
    usage >&2
    exit 2
    ;;
esac

# Read n=50 and n=100 medians from a collected TSV file and emit the requested metric.
read_metric() {
  mode=$1 file=$2
  [ -f "$file" ] || { echo "long-paragraph-timings: no file $file" >&2; exit 1; }
  awk -F '\t' -v mode="$mode" '
    function is_nonneg(s) { return s ~ /^[0-9]+(\.[0-9]+)?$/ }
    { sub(/\r$/, "") }
    NR == 1 {
      for (i = 1; i <= NF; i++) {
        if ($i == "n") col_n = i
        else if ($i == "prepare_median_s") col_p = i
        else if ($i == "alloc_median_bytes") col_a = i
      }
      if (!col_n || !col_p || !col_a) {
        print "long-paragraph-timings: missing required header columns" > "/dev/stderr"
        bad = 1
        exit 1
      }
      next
    }
    NF == 0 { next }
    {
      if (NF < col_n || NF < col_p || NF < col_a) {
        print "long-paragraph-timings: short row at line " NR > "/dev/stderr"
        bad = 1
        exit 1
      }
      n = $col_n
      p = $col_p
      a = $col_a
      if (!is_nonneg(p) || !is_nonneg(a)) {
        print "long-paragraph-timings: non-numeric value at line " NR > "/dev/stderr"
        bad = 1
        exit 1
      }
      if (n == "50") {
        if (has50) { bad = 1; print "long-paragraph-timings: duplicate n=50 row" > "/dev/stderr"; exit 1 }
        has50 = 1
        p50 = p + 0
        a50 = a + 0
      } else if (n == "100") {
        if (has100) { bad = 1; print "long-paragraph-timings: duplicate n=100 row" > "/dev/stderr"; exit 1 }
        has100 = 1
        p100 = p + 0
        a100 = a + 0
      }
    }
    END {
      if (bad) exit 1
      if (!has50 || !has100) {
        print "long-paragraph-timings: missing n=50 or n=100 row" > "/dev/stderr"
        exit 1
      }
      if (p50 <= 0 || a50 <= 0) {
        print "long-paragraph-timings: n=50 denominator must be > 0" > "/dev/stderr"
        exit 1
      }
      if (mode == "--prepare-n100") printf "%.3f\n", p100
      else if (mode == "--prepare-ratio") printf "%.2f\n", p100 / p50
      else if (mode == "--alloc-ratio") printf "%.2f\n", a100 / a50
    }
  ' "$file"
}

median3() {
  printf '%s\n%s\n%s\n' "$1" "$2" "$3" | LC_ALL=C sort -n | sed -n '2p'
}

collect_metrics() {
  out_file=$1
  command -v jq >/dev/null 2>&1 || { echo "long-paragraph-timings: jq is needed" >&2; exit 1; }

  if [ -n "${GOLEM_BIN:-}" ]; then
    BIN=$GOLEM_BIN
  else
    BIN=$(cabal list-bin exe:golem </dev/null)
  fi
  [ -n "$BIN" ] && [ -x "$BIN" ] || { echo "long-paragraph-timings: golem executable not found: ${BIN:-}" >&2; exit 1; }

  TMP_LP=$(mktemp -d "${TMPDIR:-/tmp}/long-paragraph-timings.XXXXXX")
  trap 'rm -rf "${TMP_LP:?}"' EXIT

  out_dir=$(dirname "$out_file")
  mkdir -p "$out_dir"
  staged="$out_dir/.long-paragraph-metrics.$$.tsv"

  printf 'n\tprepare_t1_s\tprepare_t2_s\tprepare_t3_s\tprepare_median_s\talloc_t1_bytes\talloc_t2_bytes\talloc_t3_bytes\talloc_median_bytes\n' >"$staged"

  for n in 50 100; do
    case_dir="$TMP_LP/case-$n"
    cache_dir="$TMP_LP/xdg-cache-$n"
    mkdir -p "$case_dir/fonts" "$cache_dir"
    cp "$ROOT/examples/driver/languages/manifest.toml" "$case_dir/manifest.toml"
    cp "$ROOT/examples/driver/languages/style.toml" "$case_dir/style.toml"
    cp "$ROOT/samples/kanikosen/fonts/NotoSerifJP-Regular.otf" "$case_dir/fonts/ja.otf"
    cp "$ROOT/modules/golem-font/test/fonts/SourceSansPro-Regular.otf" "$case_dir/fonts/latin.otf"
    awk -v n="$n" 'BEGIN { for (r = 0; r < n; r++) { for (i = 0; i < 128; i++) printf "abcdefg "; printf "\n" } }' >"$case_dir/languages.gm"

    # One warmup run discarded before timed trials.
    rm -rf "$case_dir/.golem/cache" "$case_dir/build"
    if ! (cd "$case_dir" && XDG_CACHE_HOME="$cache_dir" "$BIN" build --target pdf --timings "$TMP_LP/warmup-$n.json" +RTS -T -s -RTS) >/dev/null 2>"$TMP_LP/warmup-$n.err"; then
      echo "long-paragraph-timings: warmup failed for n=$n" >&2
      cat "$TMP_LP/warmup-$n.err" >&2
      rm -f "$staged"
      exit 1
    fi

    p1='' p2='' p3=''
    a1='' a2='' a3=''
    for t in 1 2 3; do
      rm -rf "$case_dir/.golem/cache" "$case_dir/build"
      json_file="$TMP_LP/t-$n-$t.json"
      err_file="$TMP_LP/t-$n-$t.err"
      out_log="$TMP_LP/t-$n-$t.out"
      if ! (cd "$case_dir" && XDG_CACHE_HOME="$cache_dir" "$BIN" build --target pdf --timings "$json_file" +RTS -T -s -RTS) >"$out_log" 2>"$err_file"; then
        echo "long-paragraph-timings: build failed for n=$n trial $t" >&2
        cat "$err_file" >&2
        rm -f "$staged"
        exit 1
      fi
      if [ ! -f "$json_file" ]; then
        echo "long-paragraph-timings: missing timings JSON for n=$n trial $t" >&2
        rm -f "$staged"
        exit 1
      fi
      elapsed_ns=$(jq -er 'first(.. | objects | select(.phase? == "pdf.prepare") | .elapsedNs) | if type == "number" and . >= 0 then . else error("invalid elapsedNs") end' "$json_file") || {
        echo "long-paragraph-timings: failed to read pdf.prepare elapsedNs for n=$n trial $t" >&2
        rm -f "$staged"
        exit 1
      }
      prep_s=$(awk -v ns="$elapsed_ns" 'BEGIN { printf "%.3f", ns / 1000000000 }')
      alloc_b=$(awk '/bytes allocated in the heap/ { s = $1; gsub(/,/, "", s); if (s ~ /^[0-9]+$/) { print s; found = 1; exit } } END { exit !found }' "$err_file") || {
        echo "long-paragraph-timings: failed to read heap allocation for n=$n trial $t" >&2
        rm -f "$staged"
        exit 1
      }
      case "$t" in
        1) p1=$prep_s; a1=$alloc_b ;;
        2) p2=$prep_s; a2=$alloc_b ;;
        3) p3=$prep_s; a3=$alloc_b ;;
      esac
    done

    p_med=$(median3 "$p1" "$p2" "$p3")
    a_med=$(median3 "$a1" "$a2" "$a3")
    printf '%s\t%s\t%s\t%s\t%s\t%s\t%s\t%s\t%s\n' "$n" "$p1" "$p2" "$p3" "$p_med" "$a1" "$a2" "$a3" "$a_med" >>"$staged"
  done

  mv "$staged" "$out_file"
}

if [ "$MODE" = --collect-file ]; then
  collect_metrics "$COLLECT_FILE"
  exit 0
fi

if [ -n "${GOLEM_LONG_PARAGRAPH_FILE:-}" ]; then
  read_metric "$MODE" "$GOLEM_LONG_PARAGRAPH_FILE"
  exit $?
fi

TMP_RUN=$(mktemp -d "${TMPDIR:-/tmp}/long-paragraph-run.XXXXXX")
trap 'rm -rf "${TMP_RUN:?}"' EXIT
collect_metrics "$TMP_RUN/metrics.tsv"
read_metric "$MODE" "$TMP_RUN/metrics.tsv"
