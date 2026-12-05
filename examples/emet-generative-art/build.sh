#!/bin/sh
set -eu

cd "$(dirname "$0")"
golem_cli=${GOLEM:-golem}
"$golem_cli" build --target pdf
