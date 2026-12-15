#!/bin/sh
# usage: withlock.sh cmd...   waits up to 20 min for the lock
i=0; until mkdir /private/tmp/claude/indesign.lock 2>/dev/null; do i=$((i+1)); [ $i -gt 240 ] && { echo TIMEOUT; exit 9; }; sleep 5; done
trap 'rmdir /private/tmp/claude/indesign.lock' EXIT
date; "$@"
