#!/bin/sh
# waits until no other clone compiles
while ps -Ao args= | grep -E '^([^ ]*/)?cabal (v2-)?build' | grep -q .; do sleep 10; done
[ $(df -g /private/tmp | awk 'NR==2{print $4}') -ge 15 ] || { echo "DISK LOW"; exit 1; }
