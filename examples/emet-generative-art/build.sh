#!/bin/sh
set -eu

cd "$(dirname "$0")"
golem_cli=${GOLEM:-golem}
temporary=$(mktemp -d images/.generative-studies.XXXXXX)
trap 'rm -f "$temporary"/*; rmdir "$temporary"' EXIT
trap 'exit 1' HUP INT TERM

generate_plates() {
  source=$1
  function=$2
  shift 2
  {
    printf 'import "%s"\n' "$source"
    number=1
    for name do
      printf '%s %s\n' "$function" "$number"
      number=$((number + 1))
    done
  } | "$golem_cli" repl emet >"$temporary/repl.out"

  # The REPL quotes strings. Every plate is one line of SVG, with single
  # quotes for attributes and no backslashes.
  awk -v names="$*" -v directory="$temporary" '
    BEGIN { expected = split(names, file, " ") }
    NR > expected || !/^"<svg [^"\\]*<\/svg>"$/ { invalid = 1; next }
    { print substr($0, 2, length($0) - 2) > (directory "/" file[NR] ".svg") }
    END { if (invalid || NR != expected) exit 1 }
  ' "$temporary/repl.out"

  for name do
    mv "$temporary/$name.svg" "images/$name.svg"
  done
}

generate_plates functions/gallery.emet piece \
  tidal-archive meridian equinox dune-memory intertidal-cells red-shift \
  petal-relay night-transit ledger-of-rain offset-quarry
generate_plates functions/gradients.emet gradientPiece \
  fold-survey copper-halo fault-lines deep-lantern shutter-field heliotrope \
  prism-register glissade seed-atlas loom-index
"$golem_cli" build --target pdf
