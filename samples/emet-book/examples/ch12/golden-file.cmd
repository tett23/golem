{ $EMET test golden-file.emet --no-history -j 1 --no-create --delete-output always; echo "exit=$?"; ls render.actual; } 2>&1 | sed -E "s/ \([0-9]+ us\)//"
