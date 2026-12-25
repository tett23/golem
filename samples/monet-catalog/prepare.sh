#!/bin/sh
set -eu
here=$(CDPATH= cd -- "$(dirname -- "$0")" && pwd)
samples=$(dirname -- "$here")
cd "$here"

body="$samples/kanikosen/fonts"
latin="$samples/emet-generative-art/fonts"
cp "$body/NotoSerifJP-Regular.otf" "$body/LICENSE-NotoSerifJP.txt" fonts/
cp "$latin/SourceSerif4-Regular.otf" "$latin/LICENSE-SourceSerif4.md" fonts/
for project in unbound hand-mini; do
    cp "$body/NotoSerifJP-Regular.otf" "$body/LICENSE-NotoSerifJP.txt" "binding-examples/$project/"
    mkdir -p "binding-examples/$project/icc"
    cp "$samples/icc/"* "binding-examples/$project/icc/"
done

if [ -n "${ICC_PROFILE:-}" ]; then
    mkdir -p icc
    cp "$ICC_PROFILE" icc/JapanColor2001Coated.icc
fi

if command -v sha256sum >/dev/null 2>&1; then
    digest() { sha256sum "$1" | cut -d ' ' -f 1; }
else
    digest() { shasum -a 256 "$1" | cut -d ' ' -f 1; }
fi

mkdir -p gallery
stage=$(mktemp -d gallery/.prepare.XXXXXX)
trap 'rm -rf "$stage"' EXIT
trap 'exit 1' HUP INT TERM
jq -er '.[] | [.path, .image, .sha256] | @tsv' gallery-records.json > "$stage/images.tsv"
tab=$(printf '\t')
while IFS="$tab" read -r path url expected; do
    case "$path" in gallery/*.jpg) ;; *) printf 'Unexpected image path: %s\n' "$path" >&2; exit 1 ;; esac
    case "${path#gallery/}" in */*) printf 'Nested image path: %s\n' "$path" >&2; exit 1 ;; esac
    if [ -f "$path" ] && [ "$(digest "$path")" = "$expected" ]; then
        continue
    fi
    curl --fail --silent --show-error --location --proto '=https' --proto-redir '=https' \
        --retry 2 --max-time 180 --user-agent 'Golem samples (https://github.com/tett23/golem)' \
        --output "$stage/image.jpg" "$url"
    if [ "$(digest "$stage/image.jpg")" != "$expected" ]; then
        printf 'Unexpected SHA-256: %s\n' "$path" >&2
        exit 1
    fi
    mv "$stage/image.jpg" "$path"
done < "$stage/images.tsv"
