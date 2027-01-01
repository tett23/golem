#!/bin/sh
# Type checks the packages changed here from their sources, without code.
cd "$(dirname "$0")/../.." || exit 1
dirs=$(for d in modules/*/src; do printf -- '-i%s ' "$d"; done)
dirs="$dirs -imodules/golem-evaluate/src-plugins"
ids=$(jq -r '."install-plan" as $p | ($p | map(select(.style=="local") | .id)) as $local | [$p[] | select(.style=="local") | (.depends // [])[], ((.components // {} | to_entries[] | select(.key=="lib" or .key=="exe:golem") | .value.depends) // [])[]] | unique - $local | .[]' dist-newstyle/cache/plan.json | sort -u | sed 's/^/-package-id=/')
ghc-9.10.3 -v0 -fno-code -Wall -Wcompat -XGHC2021 -XLambdaCase -XOverloadedStrings -XDerivingStrategies -XDeriveAnyClass -hide-all-packages -no-user-package-db -package-db "$HOME/.cabal/store/ghc-9.10.3-fe9c/package.db" $ids $dirs "$@" 2>&1
