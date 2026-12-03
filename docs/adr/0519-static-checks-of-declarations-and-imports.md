# ADR 0519: 字句だけで決まる宣言と取り込みの規則を静的パスで確かめる

Status: accepted-pending

## 文脈

[root ADR 0514](0514-static-pass-and-unknown-command-names.md) は静的な検査の段（静的パス）を設けた。
調査の文書 [`docs/research/2026-12-03-checks-done-at-run-time-that-could-be-static.md`](../research/2026-12-03-checks-done-at-run-time-that-could-be-static.md) の推奨の 6 番目は、変数の宣言と取り込みの規則（群 B）を、静的パスへ移すことである。

群 B の多くの検査は、`@set` の評価が成り立ったかと、式の評価が最初の誤りで止まることで、結果が変わる。
[root ADR 0461](0461-report-the-diagnostics-that-follow-from-another-error.md) は、評価に失敗した `@set` は変数を定義せず、その参照は G02002 とし、式の評価を最初の誤りで止める決まりは変えないと決めた。
メンテナーは、2026-12-03 に、0461 を保ち、群 B のうち字句だけで決まる検査だけを静的パスへ移すと決めた。

## 調査した事項

origin/main（[8285b88](https://github.com/tett23/golem/commit/8285b88eb4faeee1dbde7ebac8426e11a10ff847)）で、次のことを確かめた。
コードごとの条件と出す箇所は、調査の文書の群 B の表にある。

- 予約語を変数や名前空間に使った誤り（G02023）は、名前を字句で照らすだけで決まる（[Block.hs#L221](https://github.com/tett23/golem/blob/8285b88eb4faeee1dbde7ebac8426e11a10ff847/modules/golem-eval/src/Golem/Eval/File/Block.hs#L221)、[#L305](https://github.com/tett23/golem/blob/8285b88eb4faeee1dbde7ebac8426e11a10ff847/modules/golem-eval/src/Golem/Eval/File/Block.hs#L305)）。
- `@manifest` などがファイルの最初にない誤り（G02049）は、ブロックの並びだけで決まる（[Block.hs#L933](https://github.com/tett23/golem/blob/8285b88eb4faeee1dbde7ebac8426e11a10ff847/modules/golem-eval/src/Golem/Eval/File/Block.hs#L933)）。
- 予約語を取り込む名前に使った誤り（G02275）は、字句で決まる（[Block.hs#L441](https://github.com/tett23/golem/blob/8285b88eb4faeee1dbde7ebac8426e11a10ff847/modules/golem-eval/src/Golem/Eval/File/Block.hs#L441)）。
- 変数の二度めの定義（G02024）と、取り込みの検査（G02270 から G02274、G02276 から G02278、G02280）は、`@set` の評価の成否で結果が変わる（[Block.hs#L219-L230](https://github.com/tett23/golem/blob/8285b88eb4faeee1dbde7ebac8426e11a10ff847/modules/golem-eval/src/Golem/Eval/File/Block.hs#L219-L230)、[#L394-L400](https://github.com/tett23/golem/blob/8285b88eb4faeee1dbde7ebac8426e11a10ff847/modules/golem-eval/src/Golem/Eval/File/Block.hs#L394-L400)）。
- 式の中の未定義の名前（G02002）と未定義の関数（G02061）は、式の評価が最初の誤りで止まるので、二つめからは出ない（[Expr.hs#L167-L172](https://github.com/tett23/golem/blob/8285b88eb4faeee1dbde7ebac8426e11a10ff847/modules/golem-eval/src/Golem/Eval/Expr.hs#L167-L172)）。
  0461 は、この決まりを変えないと決めている。

## 実装すること

- G02023、G02049、G02275 は、静的パスが受け持つ。
  評価は、同じ箇所にこれらを出さない。
- G02002、G02024、G02061、G02270 から G02274、G02276 から G02278、G02280 は、0461 のとおり、今のまま評価が受け持つ。
- 仕様書の「段階ごとの位置と文言」の節と、`docs/diagnostics.md` の G02023、G02049、G02275 の「段階とモジュール」を直す。

## 実装しないこと

- 0461 の、評価に失敗した `@set` の扱いと、式の評価を最初の誤りで止める決まりを変えること。
- 評価の成否で結果が変わる検査を、静的パスへ移すこと。

## 不変条件

- I1: G02023、G02049、G02275 の誤りは、評価のエラーの有無によらず、箇所ごとにちょうど一つの diagnostic になる。
- I2: 静的パスと評価は、同じ箇所に同じコードを二つ出さない。
- I3: G02002、G02024、G02061 と取り込みの検査の diagnostics は、この ADR の前と等しい。

| 入力 | 期待 | 不変条件 |
| --- | --- | --- |
| 予約語を名前にした `@set` | G02023 が一つ（静的パスから） | I1 |
| 二つめのブロックに書いた `@manifest` | G02049 が一つ | I1 |
| 予約語を並べた `@import` | G02275 が一つ | I1 |
| 予約語を名前にした `@set` と、別の箇所の評価の誤り | G02023 と評価の誤りが一つずつ | I1, I2 |
| `@set x = 1/0` と `@set x = 2` | G02003 だけ（今と同じ） | I3 |

## 受けいれ条件

なし。
不変条件のテストで足りるためである。

## テスト設計

golem-eval のテストに、`root ADR 0519 I1` から `I3` を名前に入れたテストを足す。
I3 は、0461 の今のテストが同じ結果になることで確かめる。
テストを先に書き、今の実装で I1 の評価の誤りを足した行が落ちることを確かめてから実装する。

## トレードオフ

群 B の多くは評価に残るので、静的パスに移る検査は少ない。
評価の成否で結果が変わる検査を移すには、0461 の決まりを改める ADR が要る。

## 参考文献

- [調査の文書：実行時の検査のうち評価の前に行えるもの](../research/2026-12-03-checks-done-at-run-time-that-could-be-static.md)
- [root ADR 0461](0461-report-the-diagnostics-that-follow-from-another-error.md)
- [root ADR 0514](0514-static-pass-and-unknown-command-names.md)
