{ $EMET test sandbox.emet --no-history -j 1; echo "exit=$?"; ls notes.txt; } 2>&1 | sed -E "s/ \([0-9]+ us\)//"
