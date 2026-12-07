# ADR 0605: IPA の文字列の取り出しを PDFKit には求めない

Status: accepted-pending

## 文脈

[root ADR 0597](0597-typeset-complex-ipa-in-pdf.md) は、PDF から取り出す IPA の文字列が、補助記号の順序と元の空白を保つことを求めた（0597 の I3 と A3）。
0597 のテスト設計は、取り出した文字列を Poppler と macOS の PDFKit の両方で照らすと決めている。

0597 と [root ADR 0601](0601-typeset-ipa-as-a-class-of-its-own.md) の実装では、Poppler から取り出した文字列は期待と一致した。
しかし、PDFKit から取り出した文字列では、タイバーと一部の補助記号が落ちた。
そのため、0597 は、実装を終えた後も `superseded-pending` のままである。

メンテナーは、2026-12-07 に、PDFKit の取り出しの不具合は Golem の側で直せないので、あきらめると決めた。
この ADR は、0597 の I3 と A3 を確かめる対象から PDFKit を外す。

## 調査した事項

0601 の実装のブランチ（`codex/implement-root-0597`）で、2026-12-07 に macOS 27.0 で、次のことを確かめた。
記録は、そのブランチの作業ディレクトリの `.claude/research/0597-pdfkit-extraction.txt` にあり、コミットしていない。

- 0597 の I3 のテストの原稿から作った PDF を、PDFKit（`PDFDocument.string`）と pdftotext 26.11.0 で取り出した。
  期待は `ˈkʰæ̃t͡ʃ kʷ a˥˧˩ t̪ n̩ ã̰ n̪̩ ḁ̈ t͜s` である。
  - pdftotext の出力は、期待と一致した。
  - PDFKit の出力は `ˈkʰæ̃t kʷ a˥˧˩ t n̩ ã̰ n̩ ḁ̈ ts` だった。
    `t͡ʃ` の `͡ʃ`、`t̪` の `̪`、`n̪̩` の `̪`、`t͜s` の `͜` が落ちた。
- `ab` を `/ActualText (XYZ)` の `/Span` で囲み、続けて `cd` を描いた最小の PDF を作った。
  PDFKit の出力は、ページの選択でも `PDFDocument.string` でも `ab cd` で、`ActualText` の `XYZ` を使わなかった。
  Golem は、`ToUnicode` で元の文字列を表せないクラスタに `ActualText` を使う（0597 の「調査した事項」）。
  そのため、`ActualText` に頼るクラスタは、PDFKit では元の文字列として取り出されない。
- リポジトリのテストとスクリプトに、PDFKit で文字列を取り出すものは無い（`rg -i pdfkit modules scripts` が、画像の表示を確かめた記録の一行だけを返した）。

## 実装すること

- 0597 の I3 と A3 は、Poppler（pdftotext）で取り出した文字列で確かめる。
  PDFKit で取り出した文字列は、I3 と A3 の対象にしない。
- 0597 のテスト設計の「Poppler と macOS の PDFKit で抽出文字列を照合する」は、「Poppler で抽出文字列を照合する」に置き換える。
- `docs/specifications.md` の IPA の節に、macOS の PDFKit を使う閲覧ソフト（プレビューなど）では、`ActualText` を使わないので、コピーした IPA からタイバーと補助記号が落ちることがある、と書く。
- 0597 のステータスを、`superseded-pending` から `superseded` にし、この ADR を記録する（`part` は `テスト設計`、`kind` は `replace`）。

## 実装しないこと

- PDFKit で正しく取り出せるように、PDF の作り方を変えること。
  `ToUnicode` で一つのグリフに複数の文字を当てる方法などは、ほかの閲覧ソフトの取り出しを変えるおそれがあり、この ADR では調べない。
- PDFKit 以外の閲覧ソフト（Acrobat など）での取り出しを確かめること。

## 不変条件

なし。
この ADR は、確かめる対象の閲覧ソフトを決めるだけで、Golem の出力を変えない。

## 受けいれ条件

なし。
0597 の I3 と A3 は、Poppler で取り出す今のテストで確かめる。

## テスト設計

新しいテストは足さない。
0597 の I3 のテストが pdftotext で取り出した文字列を比べていることを、実装のときに確かめる。

## トレードオフ

macOS のプレビューで IPA をコピーした利用者は、タイバーと補助記号の欠けた文字列を受け取る。
その代わりに、Golem は、ほかの閲覧ソフトの取り出しを変えるおそれのある PDF の作り方の変更をせずに済む。

## 参考文献

- [root ADR 0597](0597-typeset-complex-ipa-in-pdf.md)
- [root ADR 0601](0601-typeset-ipa-as-a-class-of-its-own.md)
