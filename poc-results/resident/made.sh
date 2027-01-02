#!/bin/sh
# made.sh GOLEM BOOKS OUT: a filter of Emet adds a paragraph that is wider than
# its line, and one with such a footnote. A line of comment is then added before the filter: no
# range and no character of the manuscript changes, and only the place where the
# paragraph was made, which the warning names. The diagnostics of one process
# are compared with those of new processes. GOLEM writes them with GOLEM_REPORT=1.
bin=$1 books=$2 out=$3
mkdir -p "$out/w" && cd "$out/w" || exit 1
cp -cR "$books/logic/fonts" "$books/logic/icc" "$books/logic/style.toml" .
{ sed 's/^chapters = .*/chapters = ["a.gm"]/' "$books/logic/manifest.toml"; printf '\n[[filters]]\nfunction = "wide.emet"\nfilter = "wide"\nfiles = ["a.gm"]\n'; } > manifest.toml
printf 'あいう\n\nほか\n' > a.gm
w=$(printf 'W%.0s' $(seq 1 90))
filter() { printf 'import golem_host\n%s\n@filter\npub wide :: Blocks -> Blocks\nwide bs = bs ++ [Paragraph Nothing [Text "%s"], Paragraph Nothing [Text "注", Note [Paragraph Nothing [Text "%s"]]]]\n' "$1" "$w" "$w" > wide.emet; }
mkfifo "$out/in" "$out/from"
XDG_CACHE_HOME=$out/xdg GOLEM_REPORT=1 GOLEM_RESIDENT=${PARTS:-31} "$bin" resident < "$out/in" > "$out/from" 2> "$out/err" &
resident=$!
exec 3> "$out/in" 4< "$out/from"
build() {
  echo build >&3; read -r line <&4; echo "$line" > "$out/$1.json"
  rm -rf "$out/f"; cp -cR "$out/w" "$out/f"; rm -rf "$out/f/build" "$out/f/.golem"
  (cd "$out/f" && echo build | XDG_CACHE_HOME=$out/xdg2 GOLEM_REPORT=1 GOLEM_RESIDENT=${PARTS:-31} "$bin" resident > "$out/$1-fresh.json" 2>> "$out/err")
  for f in "$out/$1" "$out/$1-fresh"; do sed 's/.*"report":"//; s/","rounds".*//' "$f.json" > "$f.txt"; done
  cmp -s "$out/$1.txt" "$out/$1-fresh.txt" && echo "$1 diagnostics same" || { echo "$1 diagnostics DIFF"; diff "$out/$1.txt" "$out/$1-fresh.txt" | cut -c1-600; }
}
filter ""; build first
filter "-- a line more"; build moved
exec 3>&- 4<&-
kill $resident
wait
