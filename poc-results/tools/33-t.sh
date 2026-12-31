#!/bin/sh
# 33-t.sh PKG SUITE [ARGS] : builds and runs one suite
cd /private/tmp/claude-clones/golem-timings; export LLVM_OBJCOPY=/nix/store/mxzykyjd429llpnnvy1dvmvrv4sjb42f-llvm-21.1.8/bin/llvm-objcopy
k=$1; s=$2; shift 2; L=/private/tmp/claude-clones/ps-logs/33-$s${SUF:-}
nice cabal build -v1 -j3 $k:test:$s > $L.build.log 2>&1; r=$?; echo "BUILD $s $r"; [ $r = 0 ] || { grep -E -A9 "^[a-z].*rror:|Error: " $L.build.log | cut -c1-220 | head -c 5000; exit 1; }
export PATH="$(dirname "$(cabal list-bin exe:golem)"):$PATH"; T=$(cabal list-bin $k:test:$s); cd modules/$k; "$T" -j4 --hide-successes "$@" > $L.log 2>&1; echo "RUN $s $?"; grep -aE "tests passed|tests failed|FAIL|SP-OVER" $L.log | cut -c1-200 | head -40
