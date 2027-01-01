#!/bin/sh
# Builds the widened differential test. Reads the package databases, writes only here.
set -e
cd "$(dirname "$0")"
exec ghc-9.10.3 -O1 -isrc -outputdir build-wide -o wide -optl-Wl,-dead_strip \
  -package-db "$HOME/.cabal/store/ghc-9.10.3-fe9c/package.db" \
  -package-db "${GOLEM_DB:-/private/tmp/claude-clones/golem-0860/dist-newstyle/packagedb/ghc-9.10.3}" \
  -XGHC2021 -XDeriveAnyClass -XDerivingStrategies -XLambdaCase -XOverloadedStrings Wide.hs
