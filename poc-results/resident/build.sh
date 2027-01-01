#!/bin/sh
# Builds golem of this tree, with the error lines at the end.
cd "$(dirname "$0")/../.." || exit 1
LLVM_OBJCOPY=/nix/store/mxzykyjd429llpnnvy1dvmvrv4sjb42f-llvm-21.1.8/bin/llvm-objcopy cabal build -j4 exe:golem > "${1:-/tmp/golem-resident-build.log}" 2>&1
code=$?
grep -A14 "error:" "${1:-/tmp/golem-resident-build.log}" | head -80
exit $code
