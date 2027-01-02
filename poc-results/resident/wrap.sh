#!/bin/sh
# wrap.sh GOLEM BOOKS OUT: a book whose first file ends with a figure that the
# text runs around, and whose next file starts with a paragraph. One process
# builds it as it is and after a character was added; each output is compared
# with a new process, and then a control. Needs the fonts of BOOKS/logic and a PNG of BOOKS/manual.
bin=$1 books=$2 out=$3
mkdir -p "$out/w" && cd "$out/w" || exit 1
cp -cR "$books/logic/fonts" "$books/logic/icc" "$books/logic/style.toml" .
cp "$books/manual/images/koya-hijiri.png" figure.png
sed 's/^chapters = .*/chapters = ["a.gm", "b.gm"]/' "$books/logic/manifest.toml" > manifest.toml
text='本文の行は、図版の脇では短くなり、図版を過ぎると元の長さに戻る。'
long="$text$text$text$text$text$text"
printf '%s\n\n@nonumber\n@figure figure.png alt="図" wrap=end width=12zw\n' "$long" > a.gm
printf '%s\n\n%s\n' "$long" "$long" > b.gm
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
turn first
printf '%sあ\n\n%s\n' "$long" "$long" > b.gm
turn char
# the control: all the text beside the figure is in the file of the figure
printf '%s\n\n@nonumber\n@figure figure.png alt="図" wrap=end width=12zw\n\n%s%sあ\n' "$long" "$long" "$long" > a.gm
printf '%s\n' "$long" > b.gm
turn control
exec 3>&- 4<&-
kill $resident
wait
