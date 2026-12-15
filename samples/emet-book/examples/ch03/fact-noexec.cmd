$EMET build fact.emet --target aarch64-apple-darwin \
  --emit exe -o fact && ls -l fact | cut -c1-10
./fact 2>/dev/null; echo "exit=$?"; rm -f fact
