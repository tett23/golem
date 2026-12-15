$EMET build fact.emet --target aarch64-apple-darwin -o fact.bin; ls -l fact.bin | cut -c1-10; chmod +x fact.bin; ./fact.bin; rm fact.bin
