# ADR 0518: 字句で書いた値、列挙、スタイルとマニフェストの名前を静的パスで確かめる

Status: accepted-pending

## 文脈

[root ADR 0514](0514-static-pass-and-unknown-command-names.md) は静的な検査の段（静的パス）を設け、[root ADR 0515](0515-command-signature-table-and-static-arity-checks.md) は組み込みのコマンドのシグネチャの表を作った。
調査の文書 [`docs/research/2026-12-03-checks-done-at-run-time-that-could-be-static.md`](../research/2026-12-03-checks-done-at-run-time-that-could-be-static.md) の推奨の 5 番目は、字句で書いた値と列挙の検査（群 E）、字句で決まる notice と info（群 I）、`style.toml` とマニフェストの名前の引き先（群 G の一部）を、静的パスへ移すことである。

どれも、条件を表に写せる。
0515 のシグネチャの表に、列挙の値と、名前の引き先を足せば作れる。

## 調査した事項

origin/main（[8285b88](https://github.com/tett23/golem/commit/8285b88eb4faeee1dbde7ebac8426e11a10ff847)）で、次のことを確かめた。
コードごとの条件と出す箇所は、調査の文書の群 E、群 G、群 I の表にある。

- 名前と列挙の値を読む関数の多くは、語と文字列だけを受け付ける。
  `nameArg` は式文脈に `Nothing` を返し、`argText` は空の文字列を返す（[Inline.hs#L1014-L1018](https://github.com/tett23/golem/blob/8285b88eb4faeee1dbde7ebac8426e11a10ff847/modules/golem-eval/src/Golem/Eval/File/Inline.hs#L1014-L1018)、[#L1039-L1043](https://github.com/tett23/golem/blob/8285b88eb4faeee1dbde7ebac8426e11a10ff847/modules/golem-eval/src/Golem/Eval/File/Inline.hs#L1039-L1043)）。
  これらの引数で値に頼る道は、展開だけである。
- 数を読む引数（`naturalArg`、[Inline.hs#L1145](https://github.com/tett23/golem/blob/8285b88eb4faeee1dbde7ebac8426e11a10ff847/modules/golem-eval/src/Golem/Eval/File/Inline.hs#L1145)）、`link` の URL、`cite` のキーと名前付き引数は、式文脈も受け付ける（調査の文書の「評価は引数を字句の値と動的な値に分けて受け取る」）。
- 関数の出力のスウォッチ、文字スタイル、段落スタイル、圏点の形、ラベルは、評価の後に `nameErrors` が確かめる（[Functions.hs#L55-L64](https://github.com/tett23/golem/blob/8285b88eb4faeee1dbde7ebac8426e11a10ff847/modules/golem-eval/src/Golem/Eval/File/Functions.hs#L55-L64)）。
- G03289（フレームの名前）と G04105（区切りスタイル）は、評価の後に golem-evaluate が意味論の IR から出す（[Evaluate.hs#L465](https://github.com/tett23/golem/blob/8285b88eb4faeee1dbde7ebac8426e11a10ff847/modules/golem-evaluate/src/Golem/Evaluate.hs#L465)、[#L504](https://github.com/tett23/golem/blob/8285b88eb4faeee1dbde7ebac8426e11a10ff847/modules/golem-evaluate/src/Golem/Evaluate.hs#L504)）。
- 表の `align` の値（G02081）は表のファイルの列の数を、コードブロックの引数（G02069）はコードの行を、`distribute` の語句（G02302）は評価した後の語句を、出力に書けない字（G02089）は本文の字を見る（調査の文書の群 E の注記）。
- 数が大きすぎる誤り（G02086）と範囲の向き（G02106）は、引数のほかに、式の中のリテラルでも出す（`Expr.hs`）。
- ルビと索引の値の検査（G02015、G02042、G02146、G02157）は、[root ADR 0511](0511-ruby-with-one-reading-and-index-levels-by-name.md) で変わる。

## 実装すること

### 対象

次のコードを、原稿に字句で書いた値について、静的パスで確かめる。

- 群 E のうち、図版の引数（[root ADR 0517](0517-check-every-figure-argument-independently.md) が扱う）、ルビと索引、ファイルや評価した後の値を見るもの（G02069、G02081、G02089、G02302）を除くもの：G02019、G02025、G02026、G02027、G02039、G02055、G02058、G02060、G02070、G02078、G02080、G02084、G02086、G02091、G02092、G02099、G02105、G02106、G02113、G02124、G02125、G02126、G02127、G02132、G02135、G02142、G02144、G02148、G02156、G02251、G02289、G02298、G02299。
  G02086 と G02106 は、コマンドの引数に書いた値だけを移し、式の中のリテラルは評価に残す。
- 群 I：G02005、G02063、G02064、G02079、G02094、G02254。
- 名前の引き先：G02017（スウォッチ）、G02018（文字スタイル）、G02047（段落スタイル）、G02076 と G02098（`@printings`）、G02090（チャネル）、G03289（フレーム）、G04105（区切りスタイル）。

### 表と入力

- 0515 のシグネチャの表に、引数ごとの値の種類（列挙の値の集合、名前の引き先、数、URL、言語のタグ、ラベルの形など）を足す。
  評価も、同じ表から値の種類を読む。
- 名前の引き先は、[root ADR 0516](0516-static-checks-of-pdf-layout-settings.md) が静的パスに足した `style.toml`、`@style-def`、マニフェストで引く。
- プロファイル（G02005）は、ビルドの入力として静的パスに渡す。

### 受け持ち

- 語と文字列で書いた値は、静的パスが受け持つ。
- 展開と式文脈で書いた値は、評価が受け持つ。
- 関数とプラグインの出力の名前は、今のとおり評価の後の `nameErrors` が受け持つ。
- G03289 と G04105 は、[root ADR 0514](0514-static-pass-and-unknown-command-names.md) の「重なりの除き方」の例外を使い、静的パスと golem-evaluate の両方に検査させ、コードと位置の等しいものを落とす。
- G02090 は、プラグインの読み込みに失敗しているときは、今と同じく G02282 に替える（[root ADR 0461](0461-report-the-diagnostics-that-follow-from-another-error.md)）。
- ルビと索引のコードは、0511 の実装の後に、0511 のシグネチャで静的パスへ移す。
  それまでは評価が受け持つ。
- 本の全体を見る検査（G03259、G04011）は、この ADR では移さない。
  ファイルをまたぐ静的パスを、別の ADR で決めてから移す。

### 文書

- 仕様書の「段階ごとの位置と文言」の節と、`docs/diagnostics.md` の各コードの「段階とモジュール」を直す。

## 実装しないこと

- 値の種類を変えること（たとえば、名前の引数に式文脈を許すこと）。
- 本の全体を見る静的パスを作ること。

## 不変条件

- I1: 原稿に語か文字列で書いた値の、対象のコードの誤りは、評価のエラーの有無と、同じ呼び出しのほかの誤りの有無によらず、箇所ごとにちょうど一つの diagnostic になる。
- I2: 展開と式文脈で書いた値と、関数の出力の誤りの diagnostics は、この ADR の前と等しい。
- I3: 静的パスと評価は、同じ箇所に同じコードを二つ出さない。
- I4: 評価と静的パスは、値の種類を同じ表から読む。

| 入力 | 期待 | 不変条件 |
| --- | --- | --- |
| `[kenten shape=star: …]`（未知の形） | G02039 が一つ（静的パスから） | I1 |
| 未知の形の圏点と、散文スロットの数の誤りを同じ呼び出しに | G02039 と G02038 が一つずつ | I1 |
| `style.toml` に無いスウォッチを語で書いた `[color]` | G02017 が一つ（静的パスから） | I1 |
| 展開で書いた、無いスウォッチ | G02017 が一つ（評価から） | I2, I3 |
| Emet の関数が返した、無い文字スタイル | G02018 が一つ（`nameErrors` から） | I2 |
| prod のプロファイルの校正用のコメント | G02005 が一つ | I1 |

## 受けいれ条件

なし。
不変条件のテストで足りるためである。

## テスト設計

golem-eval のテストに、`root ADR 0518 I1` から `I4` を名前に入れたテストを足す。
I1 は、対象のコードごとに、語と文字列で書いた誤りの入力と、評価のエラーを一つ足した入力を作り、diagnostic が一つ出ることを確かめる。
I2 は、展開、式文脈、関数の出力の今のテストが、同じ結果になることで確かめる。
テストを先に書き、今の実装で I1 の評価のエラーを足した行が落ちることを確かめてから実装する。

## トレードオフ

値の種類を表に移す作業が要る。
対象のコードが多いので、実装は複数のプルリクエストに分けてよい。
その場合も、一つのコードの受け持ちは、一つのプルリクエストの中で静的パスへ移し切る。

## 参考文献

- [調査の文書：実行時の検査のうち評価の前に行えるもの](../research/2026-12-03-checks-done-at-run-time-that-could-be-static.md)
- [root ADR 0461](0461-report-the-diagnostics-that-follow-from-another-error.md)
- [root ADR 0511](0511-ruby-with-one-reading-and-index-levels-by-name.md)
- [root ADR 0514](0514-static-pass-and-unknown-command-names.md)
- [root ADR 0515](0515-command-signature-table-and-static-arity-checks.md)
- [root ADR 0516](0516-static-checks-of-pdf-layout-settings.md)
- [root ADR 0517](0517-check-every-figure-argument-independently.md)
