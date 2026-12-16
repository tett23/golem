# 未学習語で分綴パターンを評価する fixture

`generated/patterns/` に、語の一部分と分綴の重みを組み合わせた言語別のパターンを置く。
ファイルは Golem の `parsePatterns` で読む形式で、学習用の例外辞書なしで使う。
`generated/results.json` には学習、検証、試験に入った語の件数、選んだ設定、言語別の比較結果がある。
パターンを読み込むときは、`counts` にある言語ごとの `left` と `right` を前後の最小字数に使う。
[調査記録](../../2026-12-05-hyphenation-dependencies.md#未学習語でのパターン評価)

## 入力とライセンス

入力は、前回と同じ英語版 Wiktionary の Wiktextract 抽出範囲と、パターン学習の公開ベンチマーク pat-gen-opt の語彙である。
前回の入力のうち、分綴フィールドに一致する先頭 100,000 行を使う。
パターンの学習では、言語ごとの 128 件の制限を外し、分けないと記された見出し語も加える。
補った語彙のファイルと採用件数は `extraSources` に、評価専用の語彙のファイルは `curated` に記録した。
[Wiktextract の入力と帰属](../README.md) ／ [pat-gen-opt の語彙とライセンス](https://github.com/ondrejsojka/pat-gen-opt/tree/0188cb167374ce3d990e7a91c5e64cdfb2c59aca#datasets-and-licenses)

生成したパターンは、Wiktionary 由来の注記と、アイスランド語では `hyphenation-is` の語彙も照合して算出した。
生成結果を CC BY-SA 4.0 で配布する。
アイスランド語の語彙は、Kristján Rúnarsson の *Icelandic Hyphenation Dictionary* 第 2 版に由来する。
入力データのライセンスは CC BY 4.0 である。
比較対象の hyph-utf8 のパターンと例外は生成結果に含めていない。
[アイスランド語の語彙の著者と著作権表示](https://github.com/ondrejsojka/pat-gen-opt/blob/0188cb167374ce3d990e7a91c5e64cdfb2c59aca/data/is/hyphenation-is/README.md) ／ [CC BY-SA 4.0](https://creativecommons.org/licenses/by-sa/4.0/) ／ [CC BY 4.0](https://creativecommons.org/licenses/by/4.0/)

## 再現手順

リポジトリのルートで次のコマンドを実行する。
最初に、前回と同じ版の `wiktextract.jsonl.gz` と `language-subtag-registry` を用意する。
また、pat-gen-opt の `0188cb167374ce3d990e7a91c5e64cdfb2c59aca` と tex-hyphen の `5684c0f51c0b81133db2efbe60a408b4155a3ff5` を取得して、各変数にその場所を設定する。
出力先には空のディレクトリを使う。
[Wiktextract の取得手順](../README.md#生成と照合) ／ [pat-gen-opt](https://github.com/ondrejsojka/pat-gen-opt) ／ [tex-hyphen](https://github.com/hyphenation/tex-hyphen)

```sh
fixture_dir=docs/research/hyphenation-fixtures
study="$fixture_dir/pattern-study"
benchmark=/path/to/pat-gen-opt
upstream=/path/to/tex-hyphen/hyph-utf8/tex/generic/hyph-utf8/patterns/txt
work=$(mktemp -d)
gzip -dc wiktextract.jsonl.gz |
  node "$fixture_dir/extract.mjs" language-subtag-registry --training > "$work/source.jsonl"

node "$study/run.mjs" "$work/source.jsonl" "$benchmark" "$upstream" \
  "$work/result" "$work/check.tsv"
diff -r "$study/generated" "$work/result"

runghc -XGHC2021 -XOverloadedStrings -imodules/golem-layout/src \
  "$study/CheckPatterns.hs" "$work/result/patterns" "$upstream" < "$work/check.tsv"
runghc -XGHC2021 -XOverloadedStrings -imodules/golem-layout/src \
  "$study/CheckPatterns.hs" "$work/result/patterns" "$upstream" < "$study/spanish-check.tsv"
```

`CheckPatterns.hs` は候補と比較対象のすべての予測を現行の Golem で照合する。
`results.json` の `fp` は誤分綴の位置数、`fn` は分綴漏れの位置数である。
`wordsFP` と `wordsFN` はそれぞれが起きた語の件数、`exact` は全位置が一致した語の件数である。
`gold` は前後の最小字数を適用した正解位置の総数である。
`spanish-check.tsv` はスペイン語の正書法を照らし合わせた 4 語について、二つのモデルが出した位置を収めている。
[スペイン語の照合結果](../../2026-12-05-hyphenation-dependencies.md#スペイン語の行末分綴を正書法で確認)
