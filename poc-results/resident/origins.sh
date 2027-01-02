#!/bin/sh
# origins.sh GOLEM BOOKS OUT: a function of Emet puts three of the texts it is
# given in a row. The function is changed so that the one in the middle is
# another text with the same characters: the range and the characters of the
# paragraph are the same, and only the places of its characters differ.
bin=$1 books=$2 out=$3
mkdir -p "$out/w" && cd "$out/w" || exit 1
cp -cR "$books/logic/fonts" "$books/logic/icc" "$books/logic/style.toml" .
sed 's/^chapters = .*/chapters = ["a.gm"]/' "$books/logic/manifest.toml" > manifest.toml
pick() { printf 'import golem_host\n\n@inline\npub pick :: Inlines -> Inlines\npick xs = case xs of {\n  [a, _, b, _, c] -> [a, %s, c]\n  _ -> xs\n}\n' "$1" > pick.emet; }
printf '@import pick.emet { pick }\n\n[pick: あ[strong: い]あ[strong: い]あ]\n' > a.gm
mkfifo "$out/in" "$out/from"
XDG_CACHE_HOME=$out/xdg GOLEM_RESIDENT=${PARTS:-31} "$bin" resident < "$out/in" > "$out/from" 2> "$out/err" &
resident=$!
exec 3> "$out/in" 4< "$out/from"
turn() {
  echo build >&3; read -r line <&4
  echo "$line" >> "$out/lines.json"
  rm -rf "$out/$1"; cp -cR build/pdf "$out/$1"
  rm -rf "$out/f"; cp -cR "$out/w" "$out/f"; rm -rf "$out/f/build"
  (cd "$out/f" && XDG_CACHE_HOME=$out/xdg2 "$bin" build --target pdf --no-notices --source-map > "$out/$1.log" 2>&1)
  rm -rf "$out/$1-fresh"; cp -cR "$out/f/build/pdf" "$out/$1-fresh"
  for f in "$out/$1-fresh"/*; do cmp -s "$f" "$out/$1/$(basename "$f")" && echo "$1 $(basename "$f") same" || echo "$1 $(basename "$f") DIFF"; done
}
pick b; turn first
pick a; turn origins
exec 3>&- 4<&-
kill $resident
wait
