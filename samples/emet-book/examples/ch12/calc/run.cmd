{ $EMET test --no-history -j 2 --seed 7; echo "exit=$?"; } 2>&1 | sed -E "s/ \([0-9]+ us\)//"
