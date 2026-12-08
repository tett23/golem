# ADR 0619: Markdown の往復の不変条件を落とす

Status: accepted-pending

## 文脈

[root ADR 0607](0607-import-markdown-as-golem-source.md) は、Markdown を Golem の原稿に変換する `golem import markdown` を決めた。
その不変条件 I6 は、[root ADR 0606](0606-markdown-output-target.md) が書き出す Markdown について、往復が閉じることを求める。
I6 の文は次のとおりである。

> [root ADR 0606](0606-markdown-output-target.md) の Markdown のうち、この ADR の変換で落とす要素を含まないものを変換し、それを Markdown にし、また変換すると、一度目の変換と同じ原稿になる。

ところが、0607 を実装すると、この文の範囲の中に、往復が閉じない入力が三つ見つかった。
一つめは番号の付いた見出し、二つめはほかのファイルへのリンク、三つめは画像である。
どれも、0606 が決めた書き出し方か、その実装から起きる。
実装は、I6 のテストを、往復が閉じる入力だけに絞って書いた（[MarkdownTargetSpec.hs#L60-L130](https://github.com/tett23/golem/blob/f4ff41f462b7216a17743ff2c2676773027c9eea/modules/golem-driver/test/MarkdownTargetSpec.hs#L60-L130)）。

メンテナーは、2026-12-08 に、I6 を落とすと決めた。
二つの変換は用途が違うためである。
Markdown から Golem の原稿への変換（0607）は、ほかのツールで書いた原稿を Golem に移す手間を省くためにある。
Golem の原稿から Markdown への変換（0606）は、本を Web で公開するためにある。
0606 の Markdown を取り込み直す使い方は、どちらの用途にも無い。
そのため、往復が閉じることを約束する理由が無い。

## 調査した事項

### 番号の付いた見出し

0606 は、見出しを、階層の数の `#` と、プレーンテキストと同じ番号と題で書く（[root ADR 0606](0606-markdown-output-target.md) のブロックの表の「見出し」の行）。
0607 は、その文字を見出しの題として取り込むので、取り込んだ原稿をビルドすると、番号がもう一度付く。

インストールした `golem`（f4ff41f46 でビルドしたもの）で、次のとおり確かめた。
`examples/driver/sample` を写し、`style.toml` の `[headings.1]` を `number = "第{n:kanji}章"` にした。

1. 原稿 `# 見出し` を `golem build --target markdown` で書き出すと、`# 第一章　見出し` になる。
2. その Markdown を `golem import markdown` で取り込むと、原稿 `# 第一章　見出し` になる（一度目の変換）。
3. その原稿を書き出すと `# 第一章　第一章　見出し` になり、取り込むと原稿 `# 第一章　第一章　見出し` になる（二度目の変換）。

### ほかのファイルへのリンク

0606 は、相互参照と目次の項目を、ほかの Markdown のファイルへの相対のリンクとして書く（[root ADR 0606](0606-markdown-output-target.md) のインラインの表の「相互参照」の行と、ブロックの表の「目次」の行）。
0607 は、そのリンクを `[link]` として取り込むが、Golem の `[link]` は http と https の URL だけを受け付け、ほかの URL を G02126 のエラーにする（`docs/diagnostics.md` の G02126）。

インストールした `golem` で、次のとおり確かめた。

1. `# 見出し`、空行、`[二章](02.md)を見る。` の三行の Markdown を `golem import markdown` で取り込むと、終了コードは 0 で、段落は `[link "02.md": 二章]を見る。` になる。
2. その原稿を `examples/driver/sample` の写しの `chapters/01.gm` に置いて `golem build` を動かすと、`chapters/01.gm:3:1: error[G02126]: リンクにできる URL は http と https だけです: 02.md` を出し、終了コード 1 で終わる。

ビルドがエラーで終わるので、二度目の取り込みの入力となる Markdown を書き出せない。

### 画像

0606 の実装は、画像のパスを、Markdown のファイルから見た相対のパスで書く（[Markdown.hs#L172](https://github.com/tett23/golem/blob/f4ff41f462b7216a17743ff2c2676773027c9eea/modules/golem-markdown/src/Golem/Markdown.hs#L172)、[Markdown.hs#L272-L278](https://github.com/tett23/golem/blob/f4ff41f462b7216a17743ff2c2676773027c9eea/modules/golem-markdown/src/Golem/Markdown.hs#L272-L278)）。
0607 はそのパスのまま `@figure` に取り込む。
`@figure` は、`..` でプロジェクトルートの外に出るパスを G02060 のエラーにする（`docs/diagnostics.md` の G02060）。

インストールした `golem` で、次のとおり確かめた。

1. `examples/driver/complex-horizontal` を写して `golem build --target markdown` を動かすと、`build/markdown/chapters/01.md` の 7 行めは `![四つの箱を矢印でつないだ依存関係のグラフ](../images/graph.svg)` になる。
2. そのファイルを `golem import markdown` で取り込み、`chapters/01.gm` に置いてビルドすると、`chapters/01.gm:7:1: error[G02060]: プロジェクトルートの外を指しています: ../images/graph.svg` を出し、終了コード 1 で終わる。
3. `# 章`、空行、`![a](images/graph.svg)` の三行の Markdown を取り込んで `chapters/01.gm` に置き、書き出すと、画像は `![a](../images/graph.svg)` になり、一度目の原稿と違うパスになる。

## 実装すること

- [root ADR 0607](0607-import-markdown-as-golem-source.md) の不変条件 I6 と、テスト設計の I6 の行を落とす。
  境界の表のルビの行が引く I6 も落とし、その行は I3 だけを確かめる。
- この ADR を採択するときに、0607 のステータスの行を、次の値にする。
  0607 は受けいれ条件 A1（Aleph の照合）を手で確かめるのを待っているので、`superseded-pending` にする。

  ```text
  Status: superseded-pending [{"part":"不変条件 の I6 と境界の表のルビの行","by":["docs/adr/0619-drop-the-markdown-round-trip-of-adr-0607.md"],"kind":"replace"},{"part":"テスト設計 の I6","by":["docs/adr/0619-drop-the-markdown-round-trip-of-adr-0607.md"],"kind":"replace"}]
  ```

- golem-driver の I6 の二つのテストと、それだけが使う関数（`unnumbered`、`webLinksOnly`、`roundTripSource`、`roundTrip`、`markdownOf`）を消す（[MarkdownTargetSpec.hs#L60-L130](https://github.com/tett23/golem/blob/f4ff41f462b7216a17743ff2c2676773027c9eea/modules/golem-driver/test/MarkdownTargetSpec.hs#L60-L130)）。
  ほかのテストが使う関数は残す。
  使われなくなる import と、`MarkdownTargetSpec.hs` の頭のコメントの I6 も消す。
- golem-driver-output-test の `build-depends` から golem-markdown を外し、I6 のためだと書いたコメントを消す（[golem-driver.cabal#L262-L264](https://github.com/tett23/golem/blob/f4ff41f462b7216a17743ff2c2676773027c9eea/modules/golem-driver/golem-driver.cabal#L262-L264)）。
  その依存は I6 のテストだけが使っている。
- `docs/roadmap.md` から「Markdown の取り込み」の項目を消す。
  その項目は、I6 が成り立たない入力があることを書いたもので、I6 を落とすと残る作業が無くなる。
- `docs/roadmap.md` の「課題にしなかった事項」に、0606 の書き出しと 0607 の取り込みの往復を約束しないことを、理由とこの ADR へのリンクとともに足す。
- 0607 の残りの A1 は、「手で確かめる項目」の「Markdown の取り込みと Aleph の照合」に残る。
  その項目に、この ADR へのリンクを足し、0606 の Markdown との往復を golem-driver のテストが確かめるという文を消す。

実装を終えたら、この ADR のステータスを `accepted` にする。

## 実装しないこと

- 取り込みで、見出しの文字から番号を取り除くこと。
- ほかのファイルを指すリンクと画像のパスを、取り込みで別の形にすること。
- 0606 の書き出し方を、取り込み直せる形に変えること。

## 不変条件

なし。
この ADR は不変条件を落とすだけで、新しい振る舞いを決めない。

## 受けいれ条件

なし。

## テスト設計

I6 のテストを消した後に、golem-driver の残りのテストと、golem-markdown と golem-cli の 0607 のテストが通ることを確かめる。

## トレードオフ

0606 の Markdown を取り込み直したときに、元の原稿に戻るかどうかを、テストが確かめなくなる。
二つの変換の用途が違い、取り込み直す使い方が無いので、確かめない。
その代わりに、0607 の取り込みと 0606 の書き出しを、互いに縛らずに、それぞれの用途に合わせて変えられる。

## 参考文献

- [root ADR 0606: Markdown の出力ターゲットを足す](0606-markdown-output-target.md)
- [root ADR 0607: Markdown を Golem の原稿に変換する](0607-import-markdown-as-golem-source.md)
