# ADR 0517: 図版の引数の誤りを、互いに独立に確かめて、すべて報告する

Status: superseded-pending [{"part":"「独立した検査」の同時に出られる誤りの組、「不変条件」の境界の表の Emet の行、および「テスト設計」の I1 と I2 の入力","by":["docs/adr/0568-clarify-reachable-figure-error-combinations.md"],"kind":"replace"}]

## 文脈

`@figure` は、引数の誤りを一つずつ確かめ、最初の誤りで残りの検査をやめる。
形式かページに誤りがあると、何も報告せずに残りの検査をやめる分岐もある。
そのため、一つの図版に二つ以上の誤りがあると、一回のビルドでは一つしか出ない。

調査の文書 [`docs/research/2026-12-03-checks-done-at-run-time-that-could-be-static.md`](../research/2026-12-03-checks-done-at-run-time-that-could-be-static.md) の推奨の 4 番目は、図版の引数の検査を、静的パス（[root ADR 0514](0514-static-pass-and-unknown-command-names.md)）で互いに独立に行うことである。
関数とプラグインが作った図版を確かめる `checkFigure` も、同じく最初の誤りで止まるので、独立に確かめる形に変える。

## 調査した事項

origin/main（[8285b88](https://github.com/tett23/golem/commit/8285b88eb4faeee1dbde7ebac8426e11a10ff847)）で、次のことを確かめた。

- `@figure` は、alt の欠け（G02028）、web の代替画像の欠け（G02029）、`wrap` の値（G02030）、`rotate` の値（G02087）、幅と回り込み（G02031、G02133）を、この順に確かめ、最初の誤りで止まる（[Block.hs#L1765-L1790](https://github.com/tett23/golem/blob/8285b88eb4faeee1dbde7ebac8426e11a10ff847/modules/golem-eval/src/Golem/Eval/File/Block.hs#L1765-L1790)）。
- 形式かページに誤りがあると、何も報告せずに `wrap` から後の検査をやめる（同じ箇所の `not fine || isLeft page -> pure []`）。
- `checkFigure` は、関数とプラグインが作った図版を同じ順に確かめ、web の代替画像の欠けか、形式、ページ、ファイルの誤りがあると、`wrap`、`rotate`、幅を確かめない（[Block.hs#L1671-L1694](https://github.com/tett23/golem/blob/8285b88eb4faeee1dbde7ebac8426e11a10ff847/modules/golem-eval/src/Golem/Eval/File/Block.hs#L1671-L1694)）。
  注釈は、原稿の図版と同じ順で報告するためと書く。
- 対象のコードは、G02028、G02029、G02030、G02031、G02073、G02074、G02075、G02087、G02133、G02285、G02286 である（調査の文書の群 E と群 G）。
  形式（G02073、G02074）は拡張子だけで、`page`（G02075）は語か式の数で、輪郭（G02285）は `style.toml` で決まる。
- 図版のファイルの有無は、評価の段で確かめる（調査の文書の群 H）。
- G02031（`wrap` に `width` が無い）と G02133（`width` が読めない）は、`width` の有無で分かれるので、同時には起きない（`figureLayoutError`、同じファイル）。
- [root ADR 0461](0461-report-the-diagnostics-that-follow-from-another-error.md) は、一つの誤りに続く誤りに別のコードを当てて出すと決めている。
  [root ADR 0508](0508-fixed-command-signatures.md) の原則 5 は、引数のあいだの制約を、型ではなく評価の diagnostic で確かめると決めている。

## 実装すること

### 独立した検査

- 図版の引数の検査は、互いに独立に行う。
  一つの誤りで、ほかの検査をやめない。
  表のどの二つの誤りも、同じ図版に同時に出られる。
- ただし、二つの引数の組み合わせを見る検査は、組の片方の値が誤っているときは、判定できないのでしない。
  前提の表は次のとおりである。

  | 検査 | 前提 |
  | --- | --- |
  | G02031（回り込む図版に `width` が無い） | `wrap` の値が正しい（G02030 が無い） |
  | G02087 のうち、回して回り込ませる組み合わせ | `wrap` と `rotate` の値が正しい（G02030 と、値の G02087 が無い） |
  | G02286（`wrap` の無い図版の `outline`） | なし |
  | G02285（`style.toml` に無い輪郭） | なし |
  | ほかのコード | なし |

  前提の無い検査は、ほかの誤りの有無によらず確かめる。
  これは、0461 の続く誤りの扱いとは別で、判定に要る値が無いために検査できないものを出さない、ということである。
  0508 の原則 5 のとおり、組み合わせの制約は diagnostic で確かめる。
- 何も報告せずに検査をやめる分岐は、無くす。

### 受け持ち

- 原稿の `@figure` に字句で書いた引数は、静的パスが確かめる。
  輪郭（G02285）は、静的パスの入力の `style.toml` で確かめる（[root ADR 0516](0516-static-checks-of-pdf-layout-settings.md) が足す入力）。
- 展開と式文脈で書いた引数は、評価が確かめる。
- 関数とプラグインが作った図版は、`checkFigure` が確かめる。
  `checkFigure` も、上の独立した検査の形に変える。
- 図版のファイルの有無は、今のとおり評価が確かめる。

### 文書

- 仕様書の図版の節に、図版の引数の誤りを互いに独立に報告することを書く。
- `docs/diagnostics.md` の各コードの「段階とモジュール」を直す。

## 実装しないこと

- 図版のファイルの有無と中身の検査を、静的パスへ移すこと。
- コードの原因を変えること。

## 不変条件

- I1: 原稿の図版の、前提の満たされた検査の誤りが k 個あれば、静的パスと評価は、合わせてちょうど k 個の diagnostic を出す。
- I2: 関数とプラグインが作った図版にも、`checkFigure` が I1 と同じ規則で diagnostics を出す。
- I3: 前提の表の前提が満たされない検査は、diagnostic を出さない（G02030 があれば G02031 を出さない）。
- I4: 誤りが一つだけの図版では、この ADR の前と後で、diagnostics の集合が等しい。

| 入力 | 期待 | 不変条件 |
| --- | --- | --- |
| alt が無く、`wrap=left` の図版 | G02028 と G02030 が一つずつ | I1 |
| 形式が違い、`rotate=45` の図版 | G02074 と G02087 が一つずつ | I1 |
| `wrap=left` で `width` の無い図版 | G02030 が一つだけ | I1, I3 |
| `outline` があり `wrap` が無く、輪郭が `style.toml` に無い図版 | G02286 と G02285 が一つずつ | I1 |
| alt だけが無い図版 | G02028 が一つ（今と同じ） | I4 |
| Emet の関数が返した、alt が無く `wrap` の値が違う図版 | 二つの diagnostic | I2 |

## 受けいれ条件

なし。
不変条件のテストで足りるためである。

## テスト設計

golem-eval のテストに、`root ADR 0517 I1` から `I4` を名前に入れたテストを足す。
I1 は、対象のコードのうち互いに前提の無い組をすべて列挙し、二つの誤りを持つ図版で二つの diagnostic が出ることを確かめる。
I3 は、前提の表の行ごとに、前提が満たされない入力で確かめる。
I2 は、Emet の関数が返す図版で同じ組を確かめる。
テストを先に書き、今の実装で I1 と I2 が落ちることを確かめてから実装する。

## トレードオフ

一つの図版に多くの誤りがあると、一回のビルドの diagnostics が増える。
仕様書の「もぐらの数がわからないもぐら叩きをさせない」に合わせ、独立した誤りはすべて出す。
前提の値が読めない検査は出さないので、派生エラーで数を水増しすることはない。

## 参考文献

- [調査の文書：実行時の検査のうち評価の前に行えるもの](../research/2026-12-03-checks-done-at-run-time-that-could-be-static.md)
- [root ADR 0461](0461-report-the-diagnostics-that-follow-from-another-error.md)
- [root ADR 0508](0508-fixed-command-signatures.md)
- [root ADR 0514](0514-static-pass-and-unknown-command-names.md)
- [root ADR 0516](0516-static-checks-of-pdf-layout-settings.md)
