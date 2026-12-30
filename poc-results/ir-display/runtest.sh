cd /private/tmp/claude-clones/golem-ir-display; L=$PWD/../ps-logs/ir-display
cabal build -v1 -j3 golem-pdf:tests > $L/build-test.log 2>&1; R=$?; echo EXIT $R >> $L/build-test.log; [ $R = 0 ] || exit
T=$(find dist-newstyle/build -type f -name golem-pdf-test | head -1); T=$PWD/$T; cd modules/golem-pdf; $T > $L/run-test.log 2>&1; echo TESTEXIT $? >> $L/run-test.log
