# 分綴の調査用データ

分綴候補と照合器の fixture を置く。
`exceptions.jsonl` の各行は、言語タグ `language`、見出し語 `word`、分けた文字列の配列 `parts`、元記事 `source` を持つ。
`parts` を ASCII ハイフンで連結すると、Golem が読む例外の書式になる。
各語の分け方は元記事の記載に由来する。
`edges.jsonl` は人工語を含む fixture で、言語や語彙の件数に含めない。
[調査記録](../2026-12-05-hyphenation-dependencies.md)

## 由来とライセンス

`exceptions.jsonl` は、英語版 Wiktionary の 2026 年 10 月 1 日版を Wiktextract が抽出したデータから、対象とするフィールドを取り出して JSONL に変換したものである。
元記事の執筆者は、各行のリンク先の記事の履歴に記録されている。
変換したデータは CC BY-SA 4.0 で配布する。
[Wiktextract の配布ページ](https://kaikki.org/dictionary/rawdata.html) ／ [Wiktionary の著作権表示](https://en.wiktionary.org/wiki/Wiktionary:Copyrights) ／ [CC BY-SA 4.0](https://creativecommons.org/licenses/by-sa/4.0/)

## 生成と照合

リポジトリのルートで実行する。
`wiktextract.jsonl.gz` は英語版の raw データで、`language-subtag-registry` は IANA の 2026 年 11 月 30 日版である。
配布元のデータは更新されるため、再生成には同じ版を使う。
抽出の入力に使った、分綴フィールドに一致する先頭 100,000 行の SHA-256 は `04eea7409b168fee8689bd619e1b0e0c94c897c8b05f2a737a751401647a5112` だった。
[IANA の言語サブタグレジストリ](https://www.iana.org/assignments/language-subtag-registry/language-subtag-registry)

```sh
fixture_dir=docs/research/hyphenation-fixtures
gzip -dc wiktextract.jsonl.gz |
  node "$fixture_dir/extract.mjs" language-subtag-registry > "$fixture_dir/exceptions.jsonl"
node "$fixture_dir/edges.mjs" > "$fixture_dir/edges.jsonl"
```

照合では、実語の例外を読み直して元の `parts` を復元できるか、人工の fixture で期待した位置を照合器が返すかを別々に検査する。

```sh
fixture_dir=docs/research/hyphenation-fixtures
jq -r '[.language,.word,(.parts | join("-")),1,1,"",(.parts | join("-")),"",""] | @tsv' \
  "$fixture_dir/exceptions.jsonl" |
  runghc -XGHC2021 -XOverloadedStrings -imodules/golem-layout/src "$fixture_dir/Check.hs"

jq -r '[.family,.word,(.expected | join("-")),.left,.right,.patterns,.bundled,.book,.file] | @tsv' \
  "$fixture_dir/edges.jsonl" |
  runghc -XGHC2021 -XOverloadedStrings -imodules/golem-layout/src "$fixture_dir/Check.hs"
```
