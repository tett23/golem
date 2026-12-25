#!/bin/sh
# Builds the slides: build/pdf-screen/ for the screen, build/pdf/ for print.
set -eu
cd "$(dirname "$0")"
{ [ -d fonts ] && [ -d icc ]; } || sh ./prepare-fonts.sh
golem_cli=${GOLEM:-golem}
"$golem_cli" build --target pdf --target pdf-screen
