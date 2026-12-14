# UTFPatgen による分綴パターンの再学習

言語ごとに学習語彙を増やし、UTFPatgen で学習した。
出力したパターンは通常の UTF-8 テキストで、前回と同じ Golem の照合器で読める。
UTFPatgen は学習時に使う。
[再学習の調査記録](../../../2026-12-05-hyphenation-dependencies.md#語彙を増やした再学習) ／ [UTFPatgen](https://ctan.org/pkg/utfpatgen)

生成物は言語別のパターンと、各方式の誤分綴と分綴漏れの集計である。
[パターン](generated/patterns/) ／ [前回と同じ試験と追加試験](generated/results.json) ／ [確認試験](generated/confirmation-results.json)

## 語彙と分割

前回の試験語と検証語を、追加した辞書からも除いた。
そのほかの語は、前回と同じ見出し語のハッシュで振り分けた。
新しい試験語は、追加した辞書のうち、ハッシュで試験側に割り当てられ、前回の試験にも検証にも存在しない語から選んだ。
大きな辞書は最大約 200,000 語を候補とする抽出率で学習用の語を取り、約 40,000 語を候補とする抽出率で新しい試験用の語を取った。
分割が食い違う見出し語を除き、分綴をしない語も含めた。
訓練時と同じ辞書由来の試験は、別の語彙資料で規則を検査する試験と区別する。

| 対象 | 語彙の出典 |
| --- | --- |
| 英語 | Grady Ward の Moby Hyphenator II。著者によるパブリックドメインへの提供。 [著者の説明](https://www.gutenberg.org/ebooks/3204) ／ [使用したミラー](https://github.com/Hyneman/moby-project/tree/672f6bdca054c42d375f065ffee87e8ceba0c242/moby/mhyph) |
| フランス語 | Boris New、Christophe Pallier ほかによる Lexique 3.82 の `orthosyll` フィールド。CC BY-SA 4.0。 [配布元と著者](https://github.com/chrplr/openlexicon/blob/master/datasets-info/Lexique382/README-Lexique.md) |
| チェコ語とドイツ語 | pat-gen-opt に収録された `cshyphen_ujc` と `wortliste`。MIT。 [語彙とライセンス](https://github.com/ondrejsojka/pat-gen-opt/tree/0188cb167374ce3d990e7a91c5e64cdfb2c59aca#datasets-and-licenses) |
| アイスランド語 | Kristján Rúnarsson の *Icelandic Hyphenation Dictionary* 第 2 版。CC BY 4.0。 [著者と著作権表示](https://github.com/ondrejsojka/pat-gen-opt/blob/0188cb167374ce3d990e7a91c5e64cdfb2c59aca/data/is/hyphenation-is/README.md) |
| そのほかと補足語彙 | pat-gen-opt の Wiktionary 由来データと Wiktextract の英語版 Wiktionary 由来データ。CC BY-SA 4.0。 [pat-gen-opt の語彙](https://github.com/ondrejsojka/pat-gen-opt/tree/0188cb167374ce3d990e7a91c5e64cdfb2c59aca#datasets-and-licenses) ／ [Wiktextract の帰属](../../README.md) |

生成データは CC BY-SA 4.0 とする。
[CC BY-SA 4.0](https://creativecommons.org/licenses/by-sa/4.0/)

## 再現

前回と同じ Wiktextract の抽出結果を用意し、ファイル名を `source.jsonl` とする。
また、pat-gen-opt と tex-hyphen を前回と同じコミットで、Moby のファイルと Lexique 3.82 の TSV を上掲の出典から取得する。
UTFPatgen は `ba4e98d759992cc6a6191fa8679bf088ee057d80` を `ctangle` で C に変換し、`clang -O3` でコンパイルした。
[前回の再現手順](../README.md#再現手順) ／ [UTFPatgen のビルド手順](https://github.com/tondach01/utfpatgen/tree/ba4e98d759992cc6a6191fa8679bf088ee057d80)

使用した `mhyph.txt` の SHA-256 は `eeb30474c86b8af3469035ec1a0913e35905325ca885290db9dfed9881e230ac` だった。
`Lexique382.tsv` の SHA-256 は `310a9f9c27d54611964d119b1087e78cad299aab1fc8c4d03fac15da686e23f8` だった。

```sh
study=docs/research/hyphenation-fixtures/pattern-study
benchmark=/path/to/pat-gen-opt
upstream=/path/to/tex-hyphen/hyph-utf8/tex/generic/hyph-utf8/patterns/txt
trainer=/path/to/utfpatgen
work=$(mktemp -d)
node "$study/run.mjs" source.jsonl "$benchmark" "$upstream" "$work/frozen" "" --export-gold
node "$study/utfpatgen/run.mjs" "$trainer" source.jsonl "$benchmark" mhyph.txt \
  Lexique382.tsv "$upstream" "$work/frozen/gold.json" "$work/retrained"
cat "$work"/retrained/*.check.tsv |
  runghc -XGHC2021 -XOverloadedStrings -imodules/golem-layout/src \
    "$study/CheckPatterns.hs" "$work/retrained/patterns" "$upstream"

GOLEM_HYPH_CONFIRM_PATTERNS="$work/retrained/patterns" \
  node "$study/utfpatgen/run.mjs" "$trainer" source.jsonl "$benchmark" mhyph.txt \
  Lexique382.tsv "$upstream" "$work/frozen/gold.json" "$work/confirmation"
```

確認用の試験では、追加試験と重ならない別の区画の語を使い、パターンを再学習せずに比較する。
追加試験で辞書中の試験語をすべて使った言語には、この区画に語が残らない。

UTFPatgen の出力では、重みを表すマーカーと直後のバイトを ASCII の数字に変換する。
言語ごとに、検証用の語に対する誤分綴数の 5 倍と分綴漏れ数の合計で設定を選ぶ。
スペイン語の出力には、公開正書法の一部を重み 8 と 9 で反映した。
その規則の試験では、各語に対して指定の位置を一つずつ許可し、禁止できるかを調べる。
[RAE と ASALE の行末分綴規則](https://temporalweb.asale.org/ortograf%C3%ADa/como-signo-de-divisi%C3%B3n-de-palabras-a-final-de-l%C3%ADnea)

```sh
node "$study/utfpatgen/check-spanish.mjs" "$study/utfpatgen/spanish-rules.tsv" \
  "$work/retrained/work/es/compact/words" "$work/retrained/patterns/es.pat.txt" \
  "$upstream/hyph-es.pat.txt"
runghc -XGHC2021 -XOverloadedStrings -imodules/golem-layout/src \
  "$study/CheckPatterns.hs" "$work/retrained/patterns" "$upstream" < "$study/utfpatgen/spanish-check.tsv"
```

ドイツ語で学習語彙の違いを比べるときは、前と同じ試験語を固定して Wiktionary 版も生成する。

```sh
GOLEM_HYPH_LANGUAGES=de GOLEM_HYPH_GERMAN_SOURCE=wiktionary \
  node "$study/utfpatgen/run.mjs" "$trainer" source.jsonl "$benchmark" mhyph.txt \
  Lexique382.tsv "$upstream" "$work/frozen/gold.json" "$work/german-wiktionary"
```
