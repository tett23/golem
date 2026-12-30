#!/bin/sh
# build.sh NAME : builds golem of the worktree into bin20/golem-NAME
cd /private/tmp/claude-clones/golem-ir-display; L=../ps-logs/ir-display
cabal build -v1 -j3 exe:golem > $L/build-$1.log 2>&1; r=$?
[ $r = 0 ] && cp -c "$(cabal list-bin exe:golem)" ../ps-logs/bin20/golem-$1.tmp && mv ../ps-logs/bin20/golem-$1.tmp ../ps-logs/bin20/golem-$1
echo "EXIT $r"; grep -A12 "rror:" $L/build-$1.log | cut -c1-200 | head -60
