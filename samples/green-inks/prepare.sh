#!/bin/sh
# Copies the fonts of the manual, and the ICC profile named by ICC_PROFILE.
# The profile cannot be redistributed, so it is not fetched.
set -eu
here=$(CDPATH= cd -- "$(dirname -- "$0")" && pwd)
root=$(CDPATH= cd -- "$here/../.." && pwd)
sh "$root/scripts/manual/fetch-fonts.sh" "$root/manual/fonts"
mkdir -p "$here/fonts"
cp "$root/manual/fonts/"* "$here/fonts/"

if [ -n "${ICC_PROFILE:-}" ]; then
    mkdir -p "$here/icc"
    cp "$ICC_PROFILE" "$here/icc/JapanColor2001Coated.icc"
fi
