$EMET build fact.emet --target wasm32-wasip1 -o fact.wasm --no-opt --stats 2>&1; wc -c < fact.wasm; rm fact.wasm
