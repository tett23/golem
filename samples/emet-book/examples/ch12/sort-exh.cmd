$EMET test sort.emet -p small --no-history -j 1 2>&1 | sed -E "s/ \([0-9]+ us\)//"
