#!/bin/sh
# churn.sh GOLEM BOOKS BOOK OUT FRESH TIMES: one process goes between the
# states "same" and "char" of edits.sh; prints the memory of each build.
here=$(cd "$(dirname "$0")" && pwd); . "$here/edits.sh"
bin=$1 books=$2 book=$3 out=$4/$3 fresh=$5/$3 times=$6
mkdir -p "$out" && cp -cR "$books/$book" "$out/w" && rm -rf "$out/w/build" && cd "$out/w" || exit 1
edit "$book" none; edit "$book" same
cp -cR "$out/w" "$out/same"; edit "$book" char; cp -cR "$out/w" "$out/char"
mkfifo "$out/in" "$out/from"
XDG_CACHE_HOME=$out/xdg GOLEM_RESIDENT=31 "$bin" resident < "$out/in" > "$out/from" 2> "$out/err" &
resident=$!
exec 3> "$out/in" 4< "$out/from"
i=0
while [ $i -lt "$times" ]; do
  for name in same char; do
    (cd "$out/$name" && find . -type f -name '*.gm' | while read -r f; do cmp -s "$f" "$out/w/$f" || cp "$f" "$out/w/$f"; done)
    echo build >&3; read -r line <&4
    (cd build/pdf && find . -type f | sort | xargs shasum -a 256) > "$out/now.sum"
    cmp -s "$out/now.sum" "$fresh/$name.sum" && s=same || s=DIFF
    echo "$i $name $s $(echo "$line" | sed 's/.*"footprint":\([0-9]*\).*/\1/') $(echo "$line" | sed 's/.*"rss":\([0-9]*\).*/\1/') $(echo "$line" | sed 's/.*"G":\([0-9.]*\).*/\1/')"
  done
  i=$((i + 1))
done
exec 3>&- 4<&-
kill $resident
wait
