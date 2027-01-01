# 組版と印刷のサンプル

`manifest.toml` を持つディレクトリが、一つの見本の本である。

見本の本の一覧は、二つある。

- [books.tsv](books.tsv) は、リリースの zip に PDF を入れる本の一覧である。本ごとに、題、内容、その PDF で確かめられることを書く。
- [books-excluded.tsv](books-excluded.tsv) は、zip に入れないディレクトリと、その理由の一覧である。行のディレクトリの下にある本も、`books.tsv` に行がなければ入れない。

人が読む本は `books.tsv` に書く。
本の部品や例のように単独で読む本でないものと、準備のスクリプトが用意できない材料の要る本は、`books-excluded.tsv` に書く。
見本の本を足したり消したりするときは、同じ変更で一覧も直し、リポジトリのルートで `sh scripts/release/sample-books.sh --check samples` を動かして確かめる。
リリースには、`books.tsv` の本の PDF と README をまとめた `golem-samples-<タグ>.zip` を添える（[仕様書](../docs/specifications.md#見本の本の-zip)）。

リポジトリのルートで `sh samples/prepare.sh` を実行すると、見本の本に必要なフォント、ICC プロファイル、画像を一括して用意できる。
特定の見本だけを用意するときは、`sh samples/prepare.sh samples/<ディレクトリ>` のようにパスを指定する。

見本の本は、出力インテントに Japan Color 2011 Coated を使う。
ICC プロファイルは [icc/](icc/) に置き、`style.toml` の `intent` は本のディレクトリの `icc/JapanColor2011Coated.icc` を指す。
本が自分のディレクトリの外にあるファイルを読めないので、準備のスクリプトが、フォントと一緒に `icc/` のファイルを本ごとに写す。
準備のスクリプトを使わない『蟹工船』、『The Tempest』、『Generative Studies』は、写しをコミットしてある。
このプロファイルの著作権は X-Rite, Inc. にあり、使う条件は [LICENSE-JapanColor2011Coated.txt](icc/LICENSE-JapanColor2011Coated.txt) に書いてある。
ただし、『水面の庭』と『緑の版』は、再配布できない Japan Color 2001 Coated を使うので、それぞれの README の手順で用意する。

- [蟹工船](kanikosen/) は、小林多喜二の『蟹工船』を一冊まるごと縦組みで組む。
- [The Tempest](tempest/) は、シェイクスピアの『テンペスト』を一冊まるごと横組みで組む。
- [数式組版の教科書と試験原稿](math/README.md)
- [水面の庭](monet-catalog/README.md) は作品 50 点の図録と加工版の RIP 検査用サンプル。
- [緑の版](green-inks/README.md) は、緑の特色を八つ使い、分版の結果を版ごとの表と見比べるための冊子で、図は Emet で描く。
- [Generative Studies](emet-generative-art/README.md) は Emet で生成した 100 点の冊子。
- [Emet プログラミング入門](emet-book/README.md) は Emet の入門書で、まえがき、目次、部と章の扉、コラム、演習問題と解答、参考文献、索引、奥付と、カバーと表紙を持つ。
- [Surface Studies](surface-study/README.md) は 16 種のベクトル模様と、加工版・マット PP 指示を持つ表紙のサンプル。
- [Surface Works](surface-works/README.md) は、箔、ニス、浮き出しなどの特殊加工で見せる十二の絵を Emet で描いた上製本で、途中に綴じる別の紙、表紙、カバーを持つ。
- [Golem suite のスライド](golem-suite-slides/README.md) は 16:9 の横長の判型に組んだ、勉強会の発表の 33 枚。
- [論文のサンプル](papers/) は参考文献と本文の組版を確認するための原稿。
- [履歴書の見本](resumes/README.md) は JIS と厚生労働省の様式の四つの履歴書で、罫のパス、写真のフレーム、原稿で選ぶマスターページを使う。
- [縦組みの見本](vertical/README.md) は、上下二段の雑誌の記事、戯曲、音声作品の台本の三冊。
- [正規表現エンジンをつくる](regex-engine/README.md) は、カバー、章の扉、コラム、索引、参考文献、解答を持つ約 200 ページの教科書と、本文で作る Rust の正規表現エンジン。
- [刑法175条から考える法哲学入門](law-philosophy/README.md) は、脚注、コラム、参考文献、索引と、カバーと表紙を持つ、約 300 ページの縦組みの読み物。
- [安定から考える化学入門](chemistry/README.md) は、電子の雲、分子、核図表など約 130 点の図を Emet と TikZ で描いた、約 300 ページの二色の入門書。
