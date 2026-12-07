# ADR 0600: アウトライン化できないグリフの警告に G08128 を割り当てる

Status: accepted-pending

## 文脈

[root ADR 0598](0598-warn-and-preserve-non-outline-glyphs.md) は、アウトライン化できないカラーグリフとビットマップグリフを元の表示で残し、そのとき warning を出すと決めた。
ただし、0598 はその warning のコードを決めていない。
そのため、実装のブランチは、空いていると見たコードを自分で選んだ。

同じ時期に、別のブランチが [root ADR 0591](0591-build-with-externally-approved-font-inputs.md) と [root ADR 0592](0592-use-ktav-font-permissions-in-standalone-builds.md) を実装し、フォント検査付きビルドのエラーに G08126 を使った。
0598 の実装のブランチも、同じ G08126 を warning に選んでいた。
二つのブランチを手元の main に統合したとき、一つのコードが重大度も原因も違う二つの diagnostic を指すことになった。
これは、原因ごとに一つのコードを使う決まりに反する。

統合の作業では、0591 と 0592 の G08126 を残し、0598 の warning を空いていた G08128 に付け替えた。
この ADR は、その付け替えを決定として記録する。

## 調査した事項

手元の main（12a5ba132f9a2c76c543c21fe971c3b660657884）で、次のことを確かめた。
このコミットは、まだ GitHub に push していない。

- `docs/adr` の ADR は、G08126、G08127、G08128 のどれも名指ししていない（`git grep -n -E 'G0812[0-9]' main -- docs/adr` の出力は空）。
- `docs/diagnostics.md` の G08126 は「フォント検査付きビルドを続けられません」（エラー）で、根拠に 0591 と 0592 を挙げる。
- `docs/diagnostics.md` の G08127 は「グリフの輪郭を読み取れません」（エラー）で、根拠に [root ADR 0588](0588-outline-inline-text-in-pdf.md) を挙げる。
- `docs/diagnostics.md` の G08128 は「カラーまたはビットマップのグリフは通常の文字として描画します」（警告）で、根拠に 0598 を挙げる。
- G08126 を出すのは、golem-driver の `fontApprovalError`（[Driver.hs#L467](https://github.com/tett23/golem/blob/12a5ba132f9a2c76c543c21fe971c3b660657884/modules/golem-driver/src/Golem/Driver.hs#L467)）と、golem-cli の `failure`（[FontLicense.hs#L91](https://github.com/tett23/golem/blob/12a5ba132f9a2c76c543c21fe971c3b660657884/modules/golem-cli/app/Golem/Cli/FontLicense.hs#L91)）である。
- G08128 を出すのは、golem-typeset の描画（[Draw.hs#L886](https://github.com/tett23/golem/blob/12a5ba132f9a2c76c543c21fe971c3b660657884/modules/golem-typeset/src/Golem/Typeset/Draw.hs#L886)）だけである。
- 0598 の「テスト設計」は、テスト名に `root ADR 0591` を書くと定めている。
  0598 は、最初は 0591 の番号で書かれ、手元の main に入る前に 0598 に付け直された。
  この一文は、付け直しのときに直し忘れたものである。

## 実装すること

0598 の warning のコードを G08128 とする。
G08126 は、0591 と 0592 のフォント検査付きビルドのエラーだけに使う。
今の実装は、すでにこのとおりである。

0598 のテストの名前には、`root ADR 0591` ではなく `root ADR 0598` と書く。
0598 の不変条件を確かめるテストのうち、G08128 のコードを確かめるものには、加えて `root ADR 0600` と書く。

### ステータスの記録

採択したら、0598 のステータスに次の補足を記録する。

```text
superseded-pending [{"part":"テスト設計","by":["docs/adr/0600-give-the-non-outline-glyph-warning-its-own-code.md"],"kind":"supplement"}]
```

## 実装しないこと

- G08126 と G08128 の意味、重大度、文言を変えること。
- 並行するブランチがコードを取り合わないようにする仕組み（コードの予約など）を作ること。
  必要になったら、別の ADR で決める。

## 不変条件

- I1: 0598 の warning（カラーグリフやビットマップグリフを通常の文字として描画した）は、G08128 の警告として出る。
- I2: G08126 は、フォント検査付きビルドを続けられないときのエラーとしてだけ出る。
- I3: `docs/diagnostics.md` で、G08126 と G08128 の見出しはそれぞれちょうど一つあり、根拠の ADR は G08126 が 0591 と 0592、G08128 が 0598 である。

| 入力 | 期待 | 不変条件 |
| --- | --- | --- |
| `outline` の範囲にカラーグリフを一つ含む PDF のビルド | G08128 の警告が一つ。G08126 は出ない | I1, I2 |
| `outline` の範囲にカラーグリフを含まない PDF のビルド | G08128 も G08126 も出ない | I1, I2 |
| 出力計画に一致しない応答を返したフォント検査付きビルド | G08126 のエラーが一つ。G08128 は出ない | I2 |
| `docs/diagnostics.md` | G08126 と G08128 の見出しがそれぞれ一つ | I3 |

## 受けいれ条件

なし。
I1 から I3 は、自動のテストで確かめる。

## テスト設計

- I1: golem-driver の PdfSpec にある、G08128 の重大度を確かめるテストの名前を `root ADR 0598 I1, root ADR 0600 I1: …` にする。
  カラーグリフを含まない入力で G08128 が出ないことも、同じテストで確かめる。
- I2: golem-driver の GenericFontsSpec と golem-cli の CommandsSpec にある、G08126 を確かめるテストの名前に `root ADR 0600 I2` を加える。
  加えて、カラーグリフを含む PDF のビルドで G08126 が出ないことを確かめる。
- I3: golem-evaluate のテストで、`docs/diagnostics.md` の見出しを数え、G08126 と G08128 がそれぞれ一つで、根拠の ADR が上のとおりであることを確かめる。

## トレードオフ

0598 の warning のコードは、0598 の本文からは分からず、この ADR を読む必要がある。
その代わりに、コミット済みの 0598 を書き換えずに、コードの割り当てを記録できる。

## 参考文献

- [root ADR 0588](0588-outline-inline-text-in-pdf.md)
- [root ADR 0591](0591-build-with-externally-approved-font-inputs.md)
- [root ADR 0592](0592-use-ktav-font-permissions-in-standalone-builds.md)
- [root ADR 0598](0598-warn-and-preserve-non-outline-glyphs.md)
