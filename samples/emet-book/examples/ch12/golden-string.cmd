$EMET test golden-string.emet --no-history -j 1 2>&1 | sed -E "s/ \([0-9]+ us\)//"
