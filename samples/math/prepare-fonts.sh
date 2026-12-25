#!/bin/sh
set -eu
here=$(CDPATH= cd -- "$(dirname -- "$0")" && pwd)
for manifest in "$here"/*/manifest.toml; do
    project=${manifest%/*}
    mkdir -p "$project/fonts"
    cp "$here/fonts/"* "$project/fonts/"
    mkdir -p "$project/icc"
    cp "$here/../icc/"* "$project/icc/"
done
