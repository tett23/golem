#!/bin/sh
# build2.sh : builds the main this branch starts from (golem-base) and then the branch (golem-poc3) in one worktree
cd /private/tmp/claude-clones/golem-ir-counts || exit 1; P=../ps-logs/ir-counts
git restore --source=2c2265efd -- modules && cabal build --disable-tests exe:golem > $P/build-base.log 2>&1 && cp "$(cabal list-bin --disable-tests exe:golem)" $P/bin/golem-base; echo base $?
git restore --source=HEAD -- modules; git status --short modules
cabal build --disable-tests exe:golem > $P/build-poc3.log 2>&1 && cp "$(cabal list-bin --disable-tests exe:golem)" $P/bin/golem-poc3; echo poc3 $?
