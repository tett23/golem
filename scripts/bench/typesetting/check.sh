#!/bin/sh
# Validate the measurements, print medians, and emit the four ADR check results.
set -eu
[ "$#" -eq 2 ] || { echo "usage: check.sh METRICS.tsv MISMATCHES.txt" >&2; exit 2; }
[ -r "$2" ] || { echo "missing output comparison results" >&2; exit 2; }
matches=true
[ ! -s "$2" ] || matches=false
awk -F '\t' -v matches="$matches" '
BEGIN {
  split("manual logic kanikosen slides", books, " ")
  split("base head", variants, " ")
}
NR == 1 {
  if ($0 != "book\tvariant\tsample\tinstructions\trss_bytes\twall_s\tcpu_s\theap_bytes\tallocated_bytes") invalid = 1
  next
}
{
  if (NF != 9 || $1 !~ /^(manual|logic|kanikosen|slides)$/ ||
      $2 !~ /^(base|head)$/ || $3 !~ /^[123]$/ ||
      $4 !~ /^[1-9][0-9]*$/ || $5 !~ /^[1-9][0-9]*$/ ||
      $6 !~ /^[0-9]+([.][0-9]+)?$/ || $7 !~ /^[0-9]+([.][0-9]+)?$/ ||
      $8 !~ /^[1-9][0-9]*$/ || $9 !~ /^[1-9][0-9]*$/ ||
      seen[$1,$2,$3]++) {
    invalid = 1
    next
  }
  for (i = 4; i <= 9; i++) value[$1,$2,i,$3] = $i + 0
}
function median(book, variant, field,   a,b,c,min,max) {
  a = value[book,variant,field,1]
  b = value[book,variant,field,2]
  c = value[book,variant,field,3]
  min = (a < b ? a : b); if (c < min) min = c
  max = (a > b ? a : b); if (c > max) max = c
  return a + b + c - min - max
}
END {
  if (invalid || NR != 25) {
    print "expected exactly three complete measurements per book and variant" > "/dev/stderr"
    exit 2
  }
  printf "book\tvariant\tinstructions\trss_bytes\twall_s\tcpu_s\theap_bytes\tallocated_bytes\n"
  within = 1
  for (book = 1; book <= 4; book++) {
    name = books[book]
    for (variant = 1; variant <= 2; variant++) {
      side = variants[variant]
      printf "%s\t%s\t%.0f\t%.0f\t%.2f\t%.2f\t%.0f\t%.0f\n", name, side,
        median(name,side,4), median(name,side,5), median(name,side,6),
        median(name,side,7), median(name,side,8), median(name,side,9)
    }
    if (median(name,"head",4) * 100 > median(name,"base",4) * 102) within = 0
  }
  fewer = median("manual","head",4) * 100 <= median("manual","base",4) * 98
  smaller = median("manual","head",5) * 100 <= median("manual","base",5) * 90
  print "adr_0822_a1=" matches
  print "adr_0823_a1=" matches
  print "adr_0822_a2=" (fewer && within ? "true" : "false")
  print "adr_0823_a2=" (smaller && within ? "true" : "false")
}' "$1"
