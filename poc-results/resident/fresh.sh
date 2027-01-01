#!/bin/sh
# fresh.sh GOLEM BOOKS BOOK OUT: builds each state of edits.sh in a process of
# its own, and leaves the SHA-256 of the outputs in OUT/BOOK/NAME.sum.
here=$(cd "$(dirname "$0")" && pwd); . "$here/edits.sh"
bin=$1 books=$2 book=$3 out=$4/$3
mkdir -p "$out" && rm -rf "$out/w" && cp -cR "$books/$book" "$out/w" && rm -rf "$out/w/build" && cd "$out/w" || exit 1
for name in $names; do
  edit "$book" "$name"
  case " ${ONLY:-$names} " in *" $name "*) ;; *) continue ;; esac
  XDG_CACHE_HOME=$out/xdg /usr/bin/time -l "$bin" build --target pdf --no-notices --source-map > "$out/$name.log" 2>&1 || { echo "FAIL $book $name"; tail -40 "$out/$name.log" | head -12; }
  (cd build/pdf && find . -type f | sort | xargs shasum -a 256) > "$out/$name.sum"
  mkdir -p "$out/$name" && cp -c build/pdf/* "$out/$name/" 2>/dev/null
  grep -q error "$out/$name.log" && grep -m1 error "$out/$name.log"
  echo "$book $name $(awk '/instructions retired/ {printf "%.2f G", $1/1e9} /maximum resident/ {printf "rss %d MB ", $1/1048576}' "$out/$name.log") load $(sysctl -n vm.loadavg)"
done
