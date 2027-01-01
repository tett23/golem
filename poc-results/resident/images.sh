#!/bin/sh
# images.sh GOLEM BASE BOOKS OUT: one process builds the manual as it is, with
# an error, with the bytes of a PNG and of an SVG changed under their names,
# and as it was; each is compared with a new process of BASE.
bin=$1 base=$2 books=$3 out=$4
mkdir -p "$out" && cp -cR "$books/manual" "$out/w" && rm -rf "$out/w/build" && cd "$out/w" || exit 1
mkfifo "$out/in" "$out/from"
XDG_CACHE_HOME=$out/xdg GOLEM_RESIDENT=31 "$bin" resident < "$out/in" > "$out/from" 2> "$out/err" &
resident=$!
exec 3> "$out/in" 4< "$out/from"
turn() {
  echo build >&3; read -r line <&4
  echo "$1 $(echo "$line" | sed 's/.*"ok":\([a-z]*\).*/ok \1/') G $(echo "$line" | sed 's/.*"G":\([0-9.]*\).*/\1/') changed $(echo "$line" | sed 's/.*"streamsChanged":\[\([^]]*\)\].*/\1/' | cut -c1-80)"
  [ "$1" = error ] && return
  (cd build/pdf && find . -type f | sort | xargs shasum -a 256) > "$out/$1.sum"
  rm -rf "$out/f"; cp -cR "$out/w" "$out/f"; rm -rf "$out/f/build"
  (cd "$out/f" && XDG_CACHE_HOME=$out/xdg2 "$base" build --target pdf --no-notices --source-map > "$out/$1.log" 2>&1; cd build/pdf && find . -type f | sort | xargs shasum -a 256) > "$out/$1.fresh"
  cmp -s "$out/$1.sum" "$out/$1.fresh" && echo "$1 same" || { echo "$1 DIFF"; diff "$out/$1.sum" "$out/$1.fresh" | cut -c1-120; }
}
turn first
cp chapters/02-basics.gm "$out/keep.gm"; printf '\n@no-such-command\n' >> chapters/02-basics.gm
turn error
cp "$out/keep.gm" chapters/02-basics.gm
cp images/koya-hijiri.png "$out/keep.png"; sips -f horizontal images/koya-hijiri.png > /dev/null
turn png
cp images/workflow.svg "$out/keep.svg"; sed 's/#[0-9a-fA-F]\{6\}/#336699/g' "$out/keep.svg" > images/workflow.svg
cmp -s "$out/keep.svg" images/workflow.svg && sed 's/<\/svg>/<rect x="0" y="0" width="20" height="20"\/><\/svg>/' "$out/keep.svg" > images/workflow.svg
turn svg
cp "$out/keep.png" images/koya-hijiri.png; cp "$out/keep.svg" images/workflow.svg
turn back
exec 3>&- 4<&-
kill $resident
wait
