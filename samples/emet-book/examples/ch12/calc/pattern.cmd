$EMET test -p 'main/calc/*' --no-history -j 2 --seed 7 2>&1 | sed -E "s/ \([0-9]+ us\)//"
