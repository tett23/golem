#!/bin/sh
# Compares the TIFFs of `shem rip` with expected.tsv, point by point.
#
#   check.sh DIR    DIR is the output directory of shem rip with job.json
#
# x and y of expected.tsv are in points from the upper left of the figure.
# job.json asks for 8-bit uncompressed TIFFs of the bleed box at 144 dpi,
# whose samples start at byte 210. A sample of 0 is paper, and 255 is 100%.
# A difference of more than 1% is printed, and the exit code is then 1.
set -eu
here=$(CDPATH= cd -- "$(dirname -- "$0")" && pwd)
dir=${1:?usage: check.sh DIR}

awk -F '\t' '
  BEGIN {
    # the names of the files are the names of the plates in hexadecimal
    split("43 4d 59 4b 476f6c656d2057616b616261 476f6c656d2046756b616d69646f7269 476f6c656d204b696d69646f7269 476f6c656d20416f6d69646f7269 476f6c656d205573756d69646f7269 476f6c656d204d617473756261 e5b8b8e7a39020e7b791 676f6c656d2077616b616261", file, " ")
    bleed = 3 * 72 / 25.4
  }
  NR == 1 { for (i = 5; i <= NF; i++) name[i] = $i; next }
  {
    x = $2 + bleed + ($1 % 2 ? 53.858 : 54.047)
    y = $3 + bleed + 93.543
    at = 210 + int(y * 2) * WIDTH + int(x * 2)
    for (i = 5; i <= NF; i++) print $1 "/" file[i - 4] ".tiff", at, $i, name[i], $1, $4
  }' WIDTH="$(od -An -tu4 -j 18 -N 4 "$dir/1/43.tiff" | tr -d ' ')" "$here/expected.tsv" |
while read -r file at want plate page what; do
  got=0
  [ ! -f "$dir/$file" ] || got=$(od -An -tu1 -j "$at" -N 1 "$dir/$file")
  # shellcheck disable=SC2086
  echo $got "$want" "$plate" "$page" "$what"
done |
awk '
  { d = $1 / 2.55 - $2 }
  d > 1 || d < -1 {
    bad++
    what = $5
    for (i = 6; i <= NF; i++) what = what " " $i
    printf "page %s, %s, plate %s: expected %s%%, got %.1f%%\n", $4, what, $3, $2, $1 / 2.55
  }
  END { printf "%d compared, %d different\n", NR, bad; exit bad > 0 || NR == 0 }'
