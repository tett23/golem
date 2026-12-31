#!/bin/sh
# A grammar of peg-hs has no character class that starts with ^ (root ADR
# 0856 I10): peg-hs has no negated class, reads [^x] as the character ^ or
# x, and says nothing of it. The characters that are not x are (![x] .).
#
#   negated-classes.sh FILE...
#
# Writes FILE:LINE: LINE of each, and exits with 1. A [^ in a literal, in a
# comment or after a backslash is none; one in the Haskell of an action
# counts, and is written ['^'.
set -eu
awk '
  FNR == 1 { quote = "" }
  {
    n = length($0); inclass = 0; quote = ""; bad = 0
    for (i = 1; i <= n; i++) {
      c = substr($0, i, 1)
      if (c == "\\") { i++; continue }
      if (quote != "") { if (c == quote) quote = ""; continue }
      if (inclass) { if (c == "]") inclass = 0; continue }
      if (c == "#") break
      if (c == "\"") { quote = c; continue }
      if (c == "\047" && substr($0, i - 1, 1) !~ /[A-Za-z0-9_\047]/) { quote = c; continue }
      if (c == "[") { if (substr($0, i + 1, 1) == "^") bad = 1; inclass = 1 }
    }
    if (bad) { print FILENAME ":" FNR ": " $0 >"/dev/stderr"; status = 1 }
  }
  END {
    if (status) print "negated-classes: peg-hs has no negated class; write (![x] .) for [^x]" >"/dev/stderr"
    exit status
  }
' "$@"
