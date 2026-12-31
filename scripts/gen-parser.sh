#!/bin/sh
# Regenerates the Golem parser from its grammar (golem-parser ADR 0002),
# the parser of .emet (docs/adr/0160), the BibTeX parser (root ADR 0682), and
# the parsers of the colours of code (root ADR 0856).
# Each module exports only the names that Golem uses (peg-hs ADR 0061):
# Golem.Parser uses parseSyntaxRecover, Golem.Parser.Convert uses
# nameOfSyntaxKind, and LabelSafetySpec uses parse of StrippedGrammar.
set -eu
cd "$(dirname "$0")/.."
# peg-hs has no negated class: it reads [^x] as the character ^ or x, and
# says nothing of it (root ADR 0856 I10). Before anything is written.
sh scripts/ci/negated-classes.sh modules/golem-highlight/grammar/*.hpeg
CABAL=${CABAL:-cabal}
"$CABAL" build -v0 peg-cli:exe:peg-hs
PEG=$("$CABAL" list-bin -v0 peg-cli:exe:peg-hs)
"$PEG" gen modules/golem-parser/grammar/Golem.hpeg --Werror \
  --export parseSyntaxRecover --export nameOfSyntaxKind \
  -o modules/golem-parser/src/Golem/Parser/Generated.hs
# the grammar without its labels, for the label safety test (golem-parser ADR 0007)
"$PEG" gen modules/golem-parser/grammar/Golem.hpeg --Werror --strip-labels StrippedGrammar \
  --export parse -o modules/golem-parser/test/StrippedGrammar.hs
# the grammar without its %nomemo-repeat lines, for comparing the parsers
# with and without them (golem-parser ADR 0015); the lines stay as comments
# so that the line numbers of the grammar are the same
mkdir -p dist-newstyle/gen-parser
sed -e 's/^%nomemo-repeat /# %nomemo-repeat /' \
  -e 's/^%module Golem\.Parser\.Generated$/%module MemoAllGrammar/' \
  modules/golem-parser/grammar/Golem.hpeg >dist-newstyle/gen-parser/Golem.hpeg
"$PEG" gen dist-newstyle/gen-parser/Golem.hpeg --Werror \
  --export parseSyntaxRecover --export nameOfSyntaxKind \
  -o modules/golem-parser/test/MemoAllGrammar.hs
# the supported BibTeX subset for the native importer
"$PEG" gen modules/golem-cli/grammar/Bibtex.hpeg --Werror --export parse \
  -o modules/golem-cli/app/Golem/Cli/Bibtex/Generated.hs
# the manuscript conversion parsers (root ADR 0666)
"$PEG" gen modules/golem-markdown/grammar/Markdown.hpeg --Werror --export parse \
  -o modules/golem-markdown/src/Golem/Markdown/Generated.hs
"$PEG" gen modules/golem-markdown/grammar/LaTeX.hpeg --Werror --export parse \
  -o modules/golem-markdown/src/Golem/Markdown/LaTeX/Generated.hs
"$PEG" gen modules/golem-markdown/grammar/TikZ.hpeg --Werror --export parse \
  -o modules/golem-markdown/src/Golem/Markdown/TikZ/Generated.hs
# the colours of code: a grammar for each language; the libraries that they
# import have no parser of their own (root ADR 0856)
for g in modules/golem-highlight/grammar/*.hpeg; do
  if grep -q '^%library' "$g"; then continue; fi
  "$PEG" gen "$g" --Werror --export parse \
    -o "modules/golem-highlight/src/Golem/Highlight/Grammar/$(basename "$g" .hpeg).hs"
done
