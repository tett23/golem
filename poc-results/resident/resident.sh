#!/bin/sh
# resident.sh GOLEM BOOKS BOOK OUT FRESH [PARTS]: one process builds every
# state of edits.sh; each output is compared with the one of fresh.sh.
here=$(cd "$(dirname "$0")" && pwd); . "$here/edits.sh"
bin=$1 books=$2 book=$3 out=$4/$3 fresh=$5/$3 parts=${6:-63}
mkdir -p "$out" && cp -cR "$books/$book" "$out/w" && rm -rf "$out/w/build" && cd "$out/w" || exit 1
mkfifo "$out/in" "$out/from"
XDG_CACHE_HOME=$out/xdg GOLEM_RESIDENT=$parts "$bin" resident < "$out/in" > "$out/from" 2> "$out/err" &
resident=$!
exec 3> "$out/in" 4< "$out/from"
for name in $names; do
  edit "$book" "$name"
  if [ -n "$TIMINGS" ]; then echo "timings $out/$name.timings.json" >&3; else echo build >&3; fi
  read -r line <&4 || { echo "$book $name DIED"; tail -3 "$out/err"; break; }
  (cd build/pdf && find . -type f | sort | xargs shasum -a 256) > "$out/$name.sum"
  if cmp -s "$out/$name.sum" "$fresh/$name.sum"; then same=same; else same="DIFF($(diff "$out/$name.sum" "$fresh/$name.sum" | sed -n 's/^> [0-9a-f]* *//p' | tr '\n' ' '))"; mkdir -p "$out/$name"; cp -c build/pdf/* "$out/$name/"; fi
  echo "$line" >> "$out/lines.json"
  echo "$book $name $same load $(sysctl -n vm.loadavg | cut -d' ' -f2) $line" | cut -c1-1500
done
exec 3>&- 4<&-
# the end of a named pipe does not wake the process on macOS
kill $resident
wait
