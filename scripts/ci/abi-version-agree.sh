#!/bin/sh
# Checks that the three places of the plugin ABI version agree (root ADR
# 0738 I1): abiVersion of Golem.Doc.IR, abiVersion of Golem.Plugin, and the
# literal abi-version of the document rule of golem-doc.cddl. Unlike
# abi-version.sh, it needs no release tag.
#
#   abi-version-agree.sh
#
# Exit code 0: one integer in the three. Exit code 1: a place without the
# version, or two versions; each place and its version go to stderr,
# `abi-version-agree: ...`. GOLEM_ROOT sets the root of the repository
# (the tests use it).
set -u
ROOT=${GOLEM_ROOT:-$(cd "$(dirname "$0")/../.." && pwd)}
cd "$ROOT" || exit 2

IR=modules/golem-doc/src/Golem/Doc/IR.hs
PLUGIN=modules/golem-plugin/src/Golem/Plugin.hs
CDDL=modules/golem-doc/schema/golem-doc.cddl

FOUND=0
ng() {
  printf 'abi-version-agree: %s\n' "$*" >&2
  FOUND=1
}

# the integer of `abiVersion = N` of a Haskell module
hs_version() { [ -f "$1" ] && sed -n 's/^abiVersion = \([0-9][0-9]*\)[[:space:]]*$/\1/p' "$1"; }
# the integer of `abi-version: N` of the document rule of the CDDL
cddl_version() { [ -f "$1" ] && sed -n 's/^document = \[abi-version: \([0-9][0-9]*\),.*/\1/p' "$1"; }

V_IR=$(hs_version "$IR")
V_PLUGIN=$(hs_version "$PLUGIN")
V_CDDL=$(cddl_version "$CDDL")
[ "$(printf '%s\n' "$V_IR" | grep -c .)" = 1 ] || ng "$IR has no one line abiVersion = N"
[ "$(printf '%s\n' "$V_PLUGIN" | grep -c .)" = 1 ] || ng "$PLUGIN has no one line abiVersion = N"
[ "$(printf '%s\n' "$V_CDDL" | grep -c .)" = 1 ] || ng "$CDDL has no one rule document = [abi-version: N, ...]"
[ "$FOUND" = 0 ] || exit 1

if [ "$V_IR" = "$V_PLUGIN" ] && [ "$V_IR" = "$V_CDDL" ]; then
  echo "abi-version-agree: $V_IR in $IR, $PLUGIN and $CDDL"
  exit 0
fi
ng "the ABI versions differ: $V_IR in $IR, $V_PLUGIN in $PLUGIN, $V_CDDL in $CDDL"
exit 1
