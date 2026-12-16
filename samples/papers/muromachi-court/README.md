# 室町期の朝廷を考える見本

『室町期の朝廷を関係の交点として読む』は、和文の縦組みの見本である。
題、副題、著者、要旨を版面の幅の一段で組み、その左から本文を `style.toml` の `[column-sets.body]` の二段で組む（[root ADR 0717](../../../docs/adr/0717-switch-the-column-layout-in-the-manuscript.md)）。
本文は書誌の題名を手がかりに読書の問いを組み立てた独自原稿であり、史料調査や文献の精読の成果を報告する論文ではない。
参考文献十件の出典は[文献スタイルの調査](../../../docs/research/bibliography-styles.md#見本の論文の参考文献)にあり、未確認の今谷一九九〇年の叢書番号は補っていない。
本文の引用に、確認していないページの指定は加えていない。

リポジトリのルートで次を実行する。
`golem` には、このチェックアウトからビルドした実行ファイルを使う。
フォントは既存の CI と同じ取得先と SHA-256 を検査して準備し、Git には含めない。

```sh
sh samples/papers/prepare-fonts.sh
cd samples/papers/muromachi-court
golem check
golem build
```

PDF は `build/pdf/`、HTML は `build/html/`、EPUB は `build/epub/`、二種類のテキストは `build/text/` に出る。
`style.toml` の `court-notes` は章末注を指定し、書籍を『』、論文を「」で囲み、巻号と年を漢数字にする。
今谷一九九〇年と富田一九八九年を再引用し、二度目には「前掲注（最初の注番号）」を出す宣言である。
これは[採択した root ADR 0470](../../../docs/adr/0470-bibliography-styles-by-name-and-by-declaration.md)の慣行の見本であり、特定の雑誌がこの句読点を定めているという主張ではない。

引用は章末注になり、本文には注の番号だけが残る。
二度目の引用は、最初に引用した注の番号を「前掲注（一）」の形で引く。
年と巻号は、例にならって一字ずつの漢数字（`kanji-digits`）で書く。
『史学雑誌』は巻を「編」と呼ぶが、宣言は誌ごとに単位の語を変えられないので、どの誌も「第…巻」と書く。
root [ADR 0470](../../../docs/adr/0470-bibliography-styles-by-name-and-by-declaration.md) A1 のメンテナーによる投稿品質の目視と、日本歴史か史学雑誌の実際の誌面との比較は未完了である。
CI の `sample-papers` のジョブが、三つの見本を診断なしで組めることを確かめる。
