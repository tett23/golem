#!/bin/sh
# The comparison thresholds and invalid measurements (root ADR 0824).
set -eu
here=$(cd "$(dirname "$0")" && pwd)
work=$(mktemp -d)
trap 'rm -rf "$work"' EXIT

write_metrics() {
  {
    printf 'book\tvariant\tsample\tinstructions\trss_bytes\twall_s\tcpu_s\theap_bytes\tallocated_bytes\n'
    for book in manual logic kanikosen slides; do
      count=$2
      if [ "$book" = manual ]; then count=$1; fi
      for sample in 1 2 3; do
        printf '%s\tbase\t%s\t1000\t1000\t1.00\t1.00\t100\t200\n' "$book" "$sample"
        printf '%s\thead\t%s\t%s\t%s\t1.00\t1.00\t100\t200\n' "$book" "$sample" "$count" "$3"
      done
    done
  } > "$work/metrics.tsv"
}

expect() {
  sh "$here/check.sh" "$work/metrics.tsv" "$work/mismatches.txt" > "$work/result"
  for result do grep -Fxq "$result" "$work/result"; done
}

: > "$work/mismatches.txt"
write_metrics 980 1020 900
expect adr_0822_a1=true adr_0823_a1=true adr_0822_a2=true adr_0823_a2=true
awk 'BEGIN { FS = OFS = "\t" } $1 == "manual" && $2 == "head" && $3 == 3 { $4 = 1050; $5 = 1100 } { print }' \
  "$work/metrics.tsv" > "$work/outlier.tsv"
mv "$work/outlier.tsv" "$work/metrics.tsv"
expect adr_0822_a2=true adr_0823_a2=true
write_metrics 981 1020 900
expect adr_0822_a2=false adr_0823_a2=true
write_metrics 980 1020 901
expect adr_0822_a2=true adr_0823_a2=false
write_metrics 980 1021 900
expect adr_0822_a2=false adr_0823_a2=false
write_metrics 980 1020 900
printf 'manual 1: PDF differs\n' > "$work/mismatches.txt"
expect adr_0822_a1=false adr_0823_a1=false
write_metrics 0 1020 900
if sh "$here/check.sh" "$work/metrics.tsv" "$work/mismatches.txt" > "$work/result" 2>/dev/null; then
  echo "zero instructions must fail measurement validation" >&2
  exit 1
fi
test ! -s "$work/result"
write_metrics 980 1020 900
sed '$d' "$work/metrics.tsv" > "$work/incomplete.tsv"
if sh "$here/check.sh" "$work/incomplete.tsv" "$work/mismatches.txt" > "$work/result" 2>/dev/null; then
  echo "an incomplete comparison must fail measurement validation" >&2
  exit 1
fi
test ! -s "$work/result"
