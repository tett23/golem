panini lint ja.txt --lang ja --json --wasi-plugin hiraku=hiraku.wasm --plugin-data hiraku=words.tsv 2>/dev/null | jq -c '{line, col, code, suggestion}'
