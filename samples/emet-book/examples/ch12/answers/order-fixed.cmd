{ $EMET test order-fixed.emet --no-history -j 1; echo "exit=$?"; } 2>&1 | sed -E "s/ \([0-9]+ us\)//"
