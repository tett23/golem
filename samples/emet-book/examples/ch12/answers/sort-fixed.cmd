{ $EMET test sort-fixed.emet --no-history -j 1 --seed 7; echo "exit=$?"; } 2>&1 | sed -E "s/ \([0-9]+ us\)//"
