$EMET build fact10.emet --target wasm32-wasip1 -o a.wasm \
  && wasmtime a.wasm
$EMET build fact10.emet -o b.wasm && wasmtime b.wasm
echo "exit=$?"; rm -f a.wasm b.wasm
