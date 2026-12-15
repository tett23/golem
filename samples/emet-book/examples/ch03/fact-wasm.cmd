$EMET build fact.emet --target wasm32-wasip1 -o fact.wasm \
  && wasmtime fact.wasm; rm -f fact.wasm
