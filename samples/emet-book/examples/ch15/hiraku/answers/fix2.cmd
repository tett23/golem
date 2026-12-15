cp ../ja.txt fix.txt; panini lint fix.txt --lang ja --fix --in-place --wasi-plugin hiraku=../hiraku.wasm --plugin-data hiraku=words2.tsv; cat fix.txt; rm fix.txt
