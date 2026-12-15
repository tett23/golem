$EMET build --target aarch64-apple-darwin \
  --emit exe -o hello && chmod +x hello && ./hello
rm -f hello
