#!/bin/sh
# Whether golem.wasm lacks the output profile of golem new, which only the
# native golem carries (root ADR 0829 A5): the first 128 bytes of an ICC
# profile, its header, are nowhere in the module.
#
#   lacks-profile.sh WASM ICC
#
# Exits 0 when the header of ICC is not in WASM, 1 when it is, and 2 when a
# file cannot be read or is shorter than a header, or on a usage error.
# NODE chooses the node to run.
set -u
[ $# = 2 ] || { echo "usage: lacks-profile.sh WASM ICC" >&2; exit 2; }
SEARCH='const fs = require("node:fs"); let wasm, header; try { wasm = fs.readFileSync(process.argv[1]); header = fs.readFileSync(process.argv[2]).subarray(0, 128); } catch (e) { console.error(e.message); process.exit(3); } if (header.length < 128 || wasm.length < 128) { console.error("a file of less than 128 bytes"); process.exit(3); } process.exit(wasm.includes(header) ? 1 : 0);'
code=0
"${NODE:-node}" -e "$SEARCH" "$1" "$2" || code=$?
case $code in
  0) exit 0 ;;
  1) echo "lacks-profile.sh: $1 has the ICC profile $2" >&2; exit 1 ;;
  *) echo "lacks-profile.sh: $1 cannot be compared with $2 (node exited $code)" >&2; exit 2 ;;
esac
