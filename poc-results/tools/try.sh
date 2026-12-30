#!/bin/sh
# try.sh NAME : build the worktree in $PWD, then one run without and three with the kept units, and the stages
P=/private/tmp/claude-clones/ps-logs; n=$1; export LLVM_OBJCOPY=/nix/store/mxzykyjd429llpnnvy1dvmvrv4sjb42f-llvm-21.1.8/bin/llvm-objcopy
cabal build exe:golem > $P/build-$n.log 2>&1 || { grep -A12 'rror' $P/build-$n.log | head -60; exit 1; }
cp "$(find dist-newstyle -type f -name golem -perm +111 | head -1)" $P/bin20/golem-$n; sh $P/ab.sh 1 golem-$n
rm -rf $P/flowc-$n; export GOLEM_POC_FLOW_CACHE=$P/flowc-$n; sh $P/ab.sh 3 golem-$n; du -sh $P/flowc-$n
cd $P/books20/manual; rm -f $P/tm-$n.json; XDG_CACHE_HOME=$P/xdg20 $P/bin20/golem-$n build --target pdf --no-notices --source-map --timings $P/tm-$n.json --timings-detail > /dev/null 2>&1
python3 $P/tm.py $P/tm-$n.json | grep -E 'layout|pdf|build|evalu|walk'
