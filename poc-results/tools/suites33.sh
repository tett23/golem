cd /private/tmp/claude-clones/ps-logs
for x in "$@"; do sh gate.sh && sh 33-t.sh ${x%%:*} ${x##*:}; done; echo SUITESDONE
