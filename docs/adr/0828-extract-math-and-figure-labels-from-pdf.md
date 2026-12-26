# ADR 0828: 数式と図のラベルを PDF から読み出せるようにする

Status: accepted-pending

## 文脈

Golem の PDF に表示される数式と図中のラベルを、読み上げやテキスト抽出で使いたい。
[root ADR 0643](0643-math-in-pdf-html-epub-and-text-outputs.md) は数式を `Formula` と `/ActualText` で、[root ADR 0642](0642-tikz-drawings.md) と [root ADR 0808](0808-place-labels-in-emet-drawings.md) は図のラベルを PDF の文字で表すと決めた。
しかし、可視の文字や字形が PDF にあっても、抽出する API が同じ文字列を返すとは限らない。

## 調査した事項

`samples/chemistry/build/pdf/urn-uuid-5b7f6c1e-2a49-4d0b-8f13-9c6e2d7a4b80.pdf` の PDF 106 ページ（印刷 90 ページ）の図 10.1 と PDF 145 ページ（印刷 129 ページ）の問 13.3 を調べた。
Poppler と macOS PDFKit の描画では、図のラベルと問 13.3 の指数を視認できた。
PDFKit の `PDFPage.string` は図中のラベルを返さず、問 13.3 では「割合は」の次から「で、半減期は」の前までの式を返さなかった。
Poppler の `pdftotext -layout` は両箇所の字を返したが、数式の字間に空白を挟んだ。
Gemini がこの PDF をどう読んだかは未確認である。

現行の数式描画は、組んだ字形の集合を `/ActualText` で包む（[Draw.hs](../../modules/golem-typeset/src/Golem/Typeset/Draw.hs#L1697-L1698)）。
図 10.1 を含む図版は、ラベルを含む内容を一つの `Figure` の子に置き、図全体の説明を `/Alt` に持つ（[Structure.hs](../../modules/golem-typeset/src/Golem/Typeset/Structure.hs#L204-L208)）。
[root ADR 0605](0605-do-not-require-ipa-extraction-from-pdfkit.md) の PDFKit の実験では、`/ActualText` による置換が `PDFDocument.string` に反映されなかった。
PDFKit の今回の欠落がどの PDF 構造や API の挙動で起こるかは未確定である。

PDF Association は、読める文字の Unicode、論理的な読み順、図の代替テキストを別の要件として説明している。
同団体の [Accessible PDF Techniques](https://pdfa.org/understanding-pdf-accessibility-techniques/) は、文字として伝える非テキスト内容の手段として不可視のテキストと `ActualText` を挙げ、実際の文字が抽出できるかを検査する。
[Tagged PDF Best Practice Guide](https://pdfa.org/download-area/publications/Tagged-PDF-Best-Practice-Guide.pdf) は、`Figure` の中の `ActualText` は `Span` に付けること、長い文字列には描画モード 3 の不可視テキストを使えることを述べる。

## 実装すること

印刷用 PDF と画面用 PDF の数式について、図の外のインライン式とディスプレイ式を、展開した TeX の文字列として抽出可能にする。
展開した TeX は [root ADR 0643](0643-math-in-pdf-html-epub-and-text-outputs.md) の定義に従い、式を話し言葉に変換する規則はここでは定めない。
本文との順序と、式番号が式の外の文字であることを保つ。
PDFKit が `/ActualText` を読まない経路にも、視覚を変えずにこの文字列を渡す。

TikZ と Emet の図の文字ラベルについて、原稿または描画 IR の文字列を、ラベルが定義された順に抽出可能にする。
図の幾何や描画の意味を説明する `/Alt` と、文字ラベルの抽出値を別に保つ。
読み上げ用の構造では、図の代替テキストとラベルの関係を決め、同じラベルを図の説明と子の文字列から二度読ませない。
元の可視ラベル、抽出用の文字、代替テキストを独立に重複して読ませない。

実装では、既存の `Formula`、`Figure`、`Span`、`/Alt`、`/ActualText`、フォントの `ToUnicode` と PDF の構造上の読み順を使う。
PDFKit に不足する文字を補う場合は、関連する字形の位置に不可視の文字を置き、その文字を構造上で重複して読ませない方法を小さな PDF で先に確かめる。
PDFKit と Poppler が同じ意味の抽出結果を一度だけ返し、PDF/UA の検査が通る方法だけを採用する。
これらを両立できない場合は、満たせない入力と抽出器を特定してこの ADR の実装を完了扱いにしない。

## 実装しないこと

HTML、EPUB、プレーンテキスト、Markdown の数式と図の出力は、この ADR の対象に含めない。
[root ADR 0605](0605-do-not-require-ipa-extraction-from-pdfkit.md) の IPA の PDFKit 検査範囲は変更しない。

## 不変条件

- I1: 図の外の数式一つから、展開した TeX の文字列を PDFKit と Poppler の各抽出結果に一度だけ得られ、前後の本文と式番号の順序が保たれる。
- I2: TikZ または Emet のラベルを持つ図一つから、各ラベルの文字列を PDFKit と Poppler の各抽出結果に一度ずつ得られ、図全体の代替テキストも構造に残る。
- I3: 構造の読み順では、図の説明とラベルが同じ内容を重複して読まれず、数式の可視字形と抽出用の文字も重複して読まれない。
- I4: PDF のページ寸法、字形の位置、図形とラベルの可視の描画、および他の出力の文字列は、変更前と一致する。

| 入力 | 期待 | 不変条件 |
| --- | --- | --- |
| 前後が本文のインライン式一つ | 式が一度だけ本文の間に現れる | I1, I3 |
| 複数行の式と番号 | 各行と番号が原稿の順で一度ずつ現れる | I1, I3 |
| 図中の通常文字と数式ラベル | ラベルの字と展開した TeX をラベルが定義された順に得る | I2, I3 |
| ラベルのない図 | 図の `/Alt` が残り、余分なラベル文字が現れない | I2, I3 |
| 図を非表示にしたページ | 隠した図のラベルと代替テキストが抽出されない | I2, I3 |

## 受けいれ条件

- A1: 化学の本を組み直し、図 10.1 のラベルと問 13.3 の指数を PDFKit と `pdftotext` から得る。
- A2: 印刷用 PDF と画面用 PDF で I1 から I4 のテスト、PDF/UA と PDF/X-4 の既存の検査を通す。
- A3: macOS の読み上げで図の説明とラベル、式と本文の読み順を確かめ、重複がないことを記録する。

## テスト設計

まず、`/ActualText` のみ、`Span` の構造、描画モード 3 の不可視テキストを含む小さな PDF を作り、PDFKit の `PDFDocument.string`、Poppler の `pdftotext -layout`、PDF の構造木と veraPDF の結果を比較する（I1、I2、I3）。
その結果に基づき、一つの文字列を一度だけ返す構造と描画命令を決める。

次に、インライン式、ディスプレイ式、TikZ 図、Emet 図、隠した図を最小原稿から組み、PDFKit と Poppler の抽出値を文字列で照合する（I1、I2、I3）。
化学の本は実例として抽出値、レンダリング画像、出力ファイルを確認する（A1）。
同じ原稿から作った変更前後の PDF をページごとに描画して差分を調べ、HTML、EPUB、テキスト、Markdown の出力も照合する（I4、A2）。
読み上げは macOS の実機で、本文、式、図、キャプションの順と重複を記録する（A3）。

## トレードオフ

不可視のテキストを使うと、PDF の内容ストリームとフォントの使用が増える。
`/ActualText` だけを使う場合より PDFKit での抽出を確かめられるが、文字を二重に抽出する読者もあり得るため、実際の PDF で重複のないことを受けいれ条件にする。

## 参考文献

- [PDF Association, Understanding Techniques for Accessible PDF](https://pdfa.org/understanding-pdf-accessibility-techniques/)
- [PDF Association, Tagged PDF Best Practice Guide: Syntax 1.0.1](https://pdfa.org/download-area/publications/Tagged-PDF-Best-Practice-Guide.pdf)
- [root ADR 0643](0643-math-in-pdf-html-epub-and-text-outputs.md)
- [root ADR 0642](0642-tikz-drawings.md)
- [root ADR 0605](0605-do-not-require-ipa-extraction-from-pdfkit.md)
- [root ADR 0808](0808-place-labels-in-emet-drawings.md)
