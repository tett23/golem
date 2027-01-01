#!/bin/sh
# matrix.sh GOLEM NAME: every book with each set of parts.
for p in 31 0 1 3 7 15; do for b in slides kanikosen logic manual; do
  /private/tmp/claude-clones/ps-logs/bin1231/books/resident/tools/resident.sh $1 /private/tmp/claude-clones/ps-logs/bin1231/books/resident/src $b /private/tmp/claude-clones/ps-logs/bin1231/books/resident/$2-$p /private/tmp/claude-clones/ps-logs/bin1231/books/resident/fresh $p > /private/tmp/claude-clones/ps-logs/bin1231/books/resident/$2-$b-$p.txt 2>&1
done; done
