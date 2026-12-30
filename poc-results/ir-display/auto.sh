cd /private/tmp/claude-clones/ps-logs/ir-display
until [ -x ../bin20/golem-d1 ]; do sleep 5; done
sleep 3; (BOOKS=manual sh measure.sh golem-d1 2 > run-manual.log 2>&1) & sh -c 'BOOKS="samples/kanikosen samples/math/logic samples/golem-suite-slides" sh measure.sh golem-d1 2 > run-small.log 2>&1'; wait
