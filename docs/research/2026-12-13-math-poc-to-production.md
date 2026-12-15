# 数式組版と TikZ の PoC を本実装へ移す手順

## 概要

数式と TikZ の本実装は、`origin/main` を起点に、採択済みの五つの ADR に沿って段階的に進められる。
最初に数式の有効化と型付きの意味論 IR を入れ、次に数式の組版、番号と参照、TikZ、各形式への出力を接続する。
PoC の構文解析、組版の部品とテストは移植候補であり、PoC の原稿と出力は移植後の比較に使える（資料 P1、P2、P3）。

PoC では数式のテスト 23 件と TikZ のテスト 104 件が通り、圏論サンプルの PDF を 111 ページ出力した。
本実装の受け入れには、無効時の互換性、プラグイン ABI、原典に照らした数式のメトリクス、PDF と EPUB の検証、ブラウザーでの表示の確認が残る（資料 P1、P3）。

## 範囲と方法

2026 年 12 月 13 日の比較対象は、`origin/main` の `005de763b06c9d48493d597f392a1dc178b55a55` と、ローカルの `proto-math` の `556f81e65da6c8ce68cc9fc97f1a8f29b7289cca` である。
前者では [root ADR 0639][adr0639] から [root ADR 0643][adr0643] がすべて `accepted-pending` であり、`modules/` に `golem-math` と `golem-tikz` はまだ無い（資料 P1、P3）。

ADR の受け入れ条件と、PoC のパーサー、評価、意味論 IR、組版、フォント FFI、描画の接続を照合した。
外部資料は `OpenType MATH MathVariants`、`MathML Core`、`EPUB 3.3 mathml property`、`veraPDF PDF/UA machine verifiable` と `TeXbook Chapter 18 Appendix G` から規格の発行元、著者と出版社の資料へ進んだ。
本調査で実行した検証は PoC のテストと既存の見本 PDF の比較であり、組版エンジンや各出力形式の適合性評価は移植段階で行う（資料 P3、P4、P5、P6、P7、P8）。

## 詳細

### PoC から引き継ぐもの

| 項目 | 確認した状態 | 移植時の扱い | 根拠 |
| --- | --- | --- | --- |
| 数式の入力 | PoC のパーサーはインライン数式を `MathInline Text` に下ろし、評価が原文を渡す。マクロの定義と原文を U+001E でつなぐ箇所がある。 | 位置付きの構文を受け取り、評価でマクロを展開して、原文と構文木を別の欄に持つ `Math` と `MathBlock` を渡す。 | P1、P3 |
| 番号と組版 | PoC は数式の番号を U+001F でつないでコードブロックのキャプションに入れ、組版では NUL を含む文字列を識別子に使う。 | 行単位の番号と参照先を型で表し、配置データにも用途別の型を使う。 | P1、P3 |
| MATH と TikZ | PoC は sofel の MATH API を呼ぶ C ラッパーと、TikZ の構文解析、図の IR、描画テストを持つ。 | 本実装側の sofel のヘッダーとリンク先で必要な API を確認してから移植する。図の座標と出力を同じ IR から検証する。 | P1、P3、P4 |
| ブランチとフィクスチャ | 比較時点の分岐は `origin/main` 側に 8 コミット、PoC 側に 596 コミットである。PoC の `samples/math/` に Git 管理下のファイルは無い。 | 必要なファイルとテストを差分で移す。原稿を公開用フィクスチャに使う場合は、出典とフォントのライセンスを確認する。 | P3 |

### 移植の順序と完了条件

| 段 | 変更 | 次に進むために確認すること |
| --- | --- | --- |
| 1. 入口と意味論 IR | [root ADR 0639][adr0639]。明示的に数式プラグインを有効にした場合に `$…$` と `math` の囲みを認識する。golem-math に `MathExpr`、golem-doc に位置と原文を持つ節点、評価にマクロ展開を置く。CDDL と Emet、プラグインの接続を更新する。 | 無効時の `$5`、`$x$` と `math` のコードブロックの golden が一致する。有効時は散文とコードの境界、閉じない区切り、診断の位置、マクロの深さ上限を検査する。タグ 31 と 32の空きと ABI 9 を着手時のベースで再確認し、CBOR の往復と `scripts/ci/abi-version.sh` を通す。 |
| 2. 数式の組版 | [root ADR 0640][adr0640]。sofel の MATH と TeXbook を使って箱を作り、行分割、行送り、縦組み、`display-math` を既存の組版に接続する。フォント単位から有理数で換算し、レイアウト IR の sp 境界で最近接偶数へ丸める。 | 同じフォントで LuaTeX の箱の寸法を採り、参照フィクスチャの幅、高さ、深さを比較する。原子間の空きは TeXbook 第 18 章に照らす。横組みと縦組み、数式の行の改ページ、フォントが無い場合を検査し、見本の数式のある全ページをメンテナーが目視する。 |
| 3. 採番と参照 | [root ADR 0641][adr0641]。`[theorems]`、数式の行番号、`\tag`、`\notag`、`\label` を既存の採番と相互参照に接続する。図版の配置と前後の空きも定められた設定に移す。 | 複数行で番号を消費する順序、番号がない参照の診断、ラベルの重複、既存の図版、表、コードの `[ref-number]` を照合する。 |
| 4. TikZ | [root ADR 0642][adr0642]。`tikz` の囲みから、パスと位置付きラベルを持つ図の IR を作る。PDF はベクトルとフォントの字形を使い、HTML と EPUB 用の SVG は図の文字を輪郭で出す。 | 許容する構文と診断、矢印の両端、外接矩形、色、不透明度、ネイティブと wasm の数値を検査する。不透明な図と不透明度を指定した図を含む見本で、後者を Acrobat の PDF/X-4 プリフライトにかける。 |
| 5. 各形式の出力 | [root ADR 0643][adr0643]。PDF は `Formula` と代替文字列、HTML と EPUB は型付きの木から MathML を出す。しおり、ナビゲーションとテキスト系の出力には、定められた箇所で原文を使う。 | `/Alt`、ActualText と数式番号の抽出を照合する。MathML が入る XHTML だけに `properties="mathml"` を付け、epubcheck と veraPDF の PDF/UA-1 検査を通す。Chromium、Firefox、Safari の表示をメンテナーが確認する。 |

段 1 で構文とデータの契約が固まれば、段 2 の箱のテスト、段 3 の採番テスト、段 4 の図の構文と幾何のテストは別の差分で進められる。
数式を含む TikZ ノードの寸法と字形は段 2 に、各形式の最終比較は段 2 から段 4 で確定したデータに依存する。
各段は ADR のテスト設計から先にテストを書き、PoC のコードを選ぶ際も、そのテストが表す振る舞いに合わせる（資料 P1）。

### 圏論サンプルを回帰テストのフィクスチャにする

圏論サンプルの 90 ページは、図 9.3 の矢じりのない二重線、図 9.4 の `η` と `ε` の二重矢印、通常の一重矢印を同時に比較できる。
PoC の修正では、直線の二重線を間隔のある二本の塗りパスとして描いた。
PDFium の描画で形を確認し、PDFKit の抽出テキストは修正前後の全 111 ページで一致した（資料 P3）。

本実装へ持ち込む前に二重線の構文の範囲を決める必要がある。
PoC の原稿が使う `double`、`double distance` と tikz-cd の `equal` は、[root ADR 0642][adr0642] の受理表に載っていない。
見本の意味を保ってこれらを公開する場合は、図の IR とテストを活用し、構文と適用範囲を補足 ADR に記録する（資料 P1、P3）。

## 再現と残る問い

PoC の既存の Cabal ビルド成果物を macOS 27.0 の arm64 環境で実行した。
次のコマンドはリポジトリのルートから実行する。

```sh
git rev-list --left-right --count \
  005de763b06c9d48493d597f392a1dc178b55a55...556f81e65da6c8ce68cc9fc97f1a8f29b7289cca
cd .worktrees/proto-math
for part in math tikz; do
  build=dist-newstyle/build/aarch64-osx/ghc-9.10.3
  suite=golem-$part-test
  "$build/golem-$part-0.1.0/t/$suite/build/$suite/$suite" --num-threads 1
done
```

本実装の最初の作業は、更新した `origin/main` で ADR の状態と未使用のプラグインタグを確認し、無効時の golden と有効時の CBOR 往復テストを置くことになる。
数式と TikZ のテストが通った PoC の結果からは、公開用の ABI、PDF/UA、EPUB、ブラウザーの適合を判定できない。
veraPDF の PDF/UA 検査は自動で確認できる要件を対象とするため、代替文字列が式を伝えるかの確認も見本のレビューに含める（資料 P1、P7）。

## 参考文献

- **P1** Golem。採択済みの [root ADR 0639][adr0639]、[root ADR 0640][adr0640]、[root ADR 0641][adr0641]、[root ADR 0642][adr0642]、[root ADR 0643][adr0643]。「実装すること」「受けいれ条件」「テスト設計」。`005de763b06c9d48493d597f392a1dc178b55a55`。
- **P2** Golem。[数式と TikZ の組版のモジュール分割と実装の進め方](math-and-tikz-plan.md)、[数式の組版の仮仕様](2026-12-09-math-typesetting-provisional-spec.md)。モジュールの候補と参照フィクスチャ。受け入れ条件は採択済み ADR を参照した。
- **P3** Golem。ローカル PoC の `556f81e65da6c8ce68cc9fc97f1a8f29b7289cca`。`modules/golem-math/src/Golem/Math/Syntax.hs:145–166`、`modules/golem-assemble/src/Golem/Assemble.hs:612–663`、`modules/golem-typeset/src/Golem/Typeset/Math.hs:80–156`、`modules/golem-font/cbits/golem/golem_font.c:862–936`、`modules/golem-tikz/src/Golem/Tikz.hs:1184–1192`。未追跡の `samples/math/category/09-adjunctions.gm:99–119` と生成 PDF の 90 ページ。2026 年 12 月 13 日確認。
- **P4** Microsoft。[OpenType 1.9.1, MATH](https://learn.microsoft.com/en-us/typography/opentype/spec/math)。Overview、MathConstants、MathGlyphInfo、MathVariants。2026 年 12 月 13 日参照。
- **P5** W3C。[MathML Core](https://www.w3.org/TR/2025/CR-mathml-core-20250624/)。Candidate Recommendation Snapshot、2025 年 6 月 24 日。第 2 節と第 3 節。2026 年 12 月 13 日参照。
- **P6** W3C。[EPUB 3.3](https://www.w3.org/TR/2026/REC-epub-33-20260113/)。Recommendation、2026 年 1 月 13 日。MathML と D.6.2 の `mathml`。2026 年 12 月 13 日参照。
- **P7** veraPDF Consortium。[veraPDF Validation](https://docs.verapdf.org/validation/)。PDF/UA の自動検証の範囲。2026 年 12 月 13 日参照。
- **P8** Donald E. Knuth。[著者の資料](https://www-cs-faculty.stanford.edu/~knuth/abcde.html)、Addison-Wesley Professional の [The TeXbook の目次](https://www.informit.com/store/computers-typesetting-volume-a-the-texbook-9780137494170)、第 18 章と付録 G。出版社で確認できたのは目次までで、[CTAN が案内するソース](https://ctan.org/pkg/texbook) は CTAN のリダイレクト先と MIT ミラーの双方で閲覧ツールから取得できなかった。原子間の空きの表と付録の規則を PoC のコードと照合する作業は未実施。2026 年 12 月 13 日参照。

[adr0639]: https://github.com/tett23/golem/blob/005de763b06c9d48493d597f392a1dc178b55a55/docs/adr/0639-math-notation-ir-and-packages.md
[adr0640]: https://github.com/tett23/golem/blob/005de763b06c9d48493d597f392a1dc178b55a55/docs/adr/0640-math-layout.md
[adr0641]: https://github.com/tett23/golem/blob/005de763b06c9d48493d597f392a1dc178b55a55/docs/adr/0641-theorems-and-number-formats.md
[adr0642]: https://github.com/tett23/golem/blob/005de763b06c9d48493d597f392a1dc178b55a55/docs/adr/0642-tikz-drawings.md
[adr0643]: https://github.com/tett23/golem/blob/005de763b06c9d48493d597f392a1dc178b55a55/docs/adr/0643-math-in-pdf-html-epub-and-text-outputs.md
