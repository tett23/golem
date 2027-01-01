#!/bin/sh
# dry.sh BOOKS OUT: applies the edits to copies of the sources alone.
here=$(cd "$(dirname "$0")" && pwd); . "$here/edits.sh"
for book in manual kanikosen logic slides; do
  rm -rf "$2/$book"; mkdir -p "$2/$book"
  (cd "$1/$book" && find . -name '*.gm' -o -name style.toml | grep -v build/ | cpio -pdm "$2/$book" 2>/dev/null)
  (cd "$2/$book" && for name in $names; do edit "$book" "$name" || echo "BAD $book $name"; done && echo "ok $book")
done
