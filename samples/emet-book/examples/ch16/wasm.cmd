$EMET build fact.emet --target wasm32-wasip1 -o fact.wasm --stats 2>&1; wasmtime run fact.wasm; wc -c < fact.wasm; rm fact.wasm
