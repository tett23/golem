# ADR 0516: PDF の組版と出力の段で出す設定の検査を、静的パスでも行う

Status: accepted-pending

## 文脈

[root ADR 0514](0514-static-pass-and-unknown-command-names.md) は、評価の前の静的な検査の段（静的パス）を設けた。
調査の文書 [`docs/research/2026-12-03-checks-done-at-run-time-that-could-be-static.md`](../research/2026-12-03-checks-done-at-run-time-that-could-be-static.md) の推奨の 3 番目は、PDF の組版と出力の段で出す検査のうち、原稿と `style.toml` とターゲットだけで決まるものを、静的パスへ移すことである。

これらの検査は、今は組版と出力の段で出すので、評価にエラーがあるビルドでは出ない。
`golem check` と LSP にも出ない。
書き手は、評価の誤りを直して組み直すまで、版面の設定と原稿の食い違いを知らない。

## 調査した事項

origin/main（[8285b88](https://github.com/tett23/golem/commit/8285b88eb4faeee1dbde7ebac8426e11a10ff847)）で、次のことを確かめた。
コードごとの条件と出す箇所は、調査の文書の群 G の表にある。

- `golem build` は、評価までの diagnostics にエラーがあると、本を組まない（[Driver.hs#L325-L333](https://github.com/tett23/golem/blob/8285b88eb4faeee1dbde7ebac8426e11a10ff847/modules/golem-driver/src/Golem/Driver.hs#L325-L333)）。
  `golem check` は本を組まない（[Driver.hs#L349-L362](https://github.com/tett23/golem/blob/8285b88eb4faeee1dbde7ebac8426e11a10ff847/modules/golem-driver/src/Golem/Driver.hs#L349-L362)）。
- 傍注の検査（G07032、G07034、G07035）は、PDF の組版でだけ行う（[Notes.hs#L247-L256](https://github.com/tett23/golem/blob/8285b88eb4faeee1dbde7ebac8426e11a10ff847/modules/golem-typeset/src/Golem/Typeset/Flow/Notes.hs#L247-L256)）。
- LSP は、golem-typeset、golem-layout、golem-driver に依存しないので、これらのコードを出さない（`modules/golem-lsp/golem-lsp.cabal`）。
- 対象のコードと、条件を決める入力は次のとおりである。

| コード | 条件 | 入力 |
| --- | --- | --- |
| G07026 | 段組みの版面で図版を回り込ませた | 原稿の `wrap`、style の段の数 |
| G07032 | 縦組みの版面で傍注を使った | 原稿の傍注、style の組み方向 |
| G07034 | 傍注の領域の無い版面で傍注を使った | 原稿の傍注、style の `[sidenotes]` |
| G07035 | 脚注の本文と図版のキャプションの中の傍注 | 原稿の入れ子 |
| G07137 | `@frame` のフレームに `wrap = "around"` を使った | 原稿のフレームの名前、style の `[frames]` |
| G07147 | `fit-characters` の段落の `[fill]` | 原稿の段落スタイルの名前と `[fill]`、style |
| G07045 | ルビの親文字の圏点を PDF で描かない（notice） | 原稿の入れ子 |
| G03113 | PDF/A に `[color]` の intent が無い | マニフェスト、style |

- どのコードも、PDF のターゲットがあるときだけ出す。
- G03113 の位置は、マニフェストの `targets.pdf.pdfa` の値である（[Draw.hs#L363-L366](https://github.com/tett23/golem/blob/8285b88eb4faeee1dbde7ebac8426e11a10ff847/modules/golem-typeset/src/Golem/Typeset/Draw.hs#L363-L366)）。
- 調査の文書の群 G のうち、G07103（PDF/UA の見出しの段）と G08008（コードの書体の役割）は、本の全体を見る検査である。
  G08008 は本に一つで、G07103 はファイルをまたいで前の見出しを見る。
- golem-typeset と golem-eval は、どちらも golem-project に依存する（それぞれの `.cabal`）。
- 関数とプラグインの出力（見出し、傍注、`[fill]`、ルビ、コード、フレーム）と、展開と Emet の `FrameBlock` で作ったフレームの名前にも、同じ検査が当たる（調査の文書の群 G の注記）。
  これらは、評価の前には分からない。

## 実装すること

### 静的パスの入力

静的パスの入力に、次を足す。

- `style.toml` と、ファイルの `@style-def` を合わせたスタイル（今の評価の前に読むもの）。
- マニフェストと、ビルドのターゲットの組。
  静的パスは、PDF のターゲットがあるかを読む。
  LSP では、マニフェストのターゲットをそのまま使う。

### 検査

- 上の表のコードは、原稿に字句で書いた箇所を、PDF のターゲットがあるときに、静的パスでも確かめる。
- G03113 は原稿を読まずに決まるので、静的パスではなく、マニフェストと `style.toml` を読む段で確かめる。
  位置は、今と同じくマニフェストの `targets.pdf.pdfa` の値とする。
  出力の段の今の検査は消し、マニフェストを読む段だけが受け持つ。
- G07103 と G08008 は、この ADR では移さない。
  ファイルをまたぐ静的パスを、別の ADR で決めてから移す。
- 組版と出力の段の今の検査は、関数とプラグインの出力と、展開で作った箇所のために残す。
- **受け持ちの分け方**：[root ADR 0514](0514-static-pass-and-unknown-command-names.md) の「重なりの除き方」の例外を使う。
  組版と出力の段の diagnostic のうち、コードと位置（`SrcSpan`）が静的パスの diagnostic と等しいものは、合わせるときに落とす。
  意味論の IR は、原稿の箇所と関数の出力を区別する印を持たないためである。
- **条件の置き場所**：`style.toml` だけで決まる条件（縦組みか、傍注の領域があるか、段の数）は、golem-project の関数にし、静的パスと組版の段の両方から呼ぶ。
  原稿の上の条件は AST を、組版の段は IR を見るので、そこは二か所に書く。
- 静的パスの diagnostics は、評価にエラーがあるビルドにも、`golem check` にも、LSP にも出す。

### 文書

- 仕様書の「段階ごとの位置と文言」の節と、`golem check` の節に、これらのコードを静的パスでも出すことを書く。
- `docs/diagnostics.md` の各コードの「段階とモジュール」を直す。

## 実装しないこと

- 組版と出力の段の検査を消すこと。
- 意味論の IR に、原稿の箇所か関数の出力かの印を足すこと。
- PDF のターゲットが無い本に、これらのコードを出すこと。
- 本の全体を見る検査（G07103、G08008）を移すこと。

## 不変条件

- I1: PDF のターゲットがある本の、原稿に字句で書いた表の誤りは、評価のエラーの有無によらず、`golem build`、`golem check`、LSP のどれでも、箇所ごとにちょうど一つの diagnostic になる。
- I2: 関数とプラグインの出力の誤りは、この ADR の前と同じく、組版と出力の段から出る。
- I3: 同じコードと同じ位置の diagnostic は、合わせた diagnostics に一つしかない。
- I4: PDF のターゲットが無い本では、静的パスは表のコードを出さない。
- I5: 評価のエラーが無い本では、この ADR の前と後で、`golem build` の diagnostics の集合が等しい。
- I6: PDF/A の指定と intent の無い `[color]` の本では、評価のエラーの有無によらず、G03113 がマニフェストの `targets.pdf.pdfa` の位置に一つ出る。

| 入力 | 期待 | 不変条件 |
| --- | --- | --- |
| 縦組みの版面の傍注と、評価のエラー | G07032 が一つ（`golem build` と `golem check`） | I1 |
| 傍注の領域の無い版面の傍注を LSP で開く | G07034 が一つ | I1 |
| 段組みの版面の回り込む図版で、評価のエラーが無い | G07026 が一つ（今と同じ） | I3, I5 |
| HTML だけのターゲットの本の傍注と縦組み | G07032 が出ない | I4 |
| Emet の関数が返した傍注を、縦組みの版面で | G07032 が一つ（組版の段から） | I2 |
| PDF/A の指定と intent の無い `[color]` | G03113 が一つ（マニフェストの段から） | I6 |

## 受けいれ条件

なし。
不変条件のテストで足りるためである。

## テスト設計

golem-eval（静的パス）と golem-driver のテストに、`root ADR 0516 I1` から `I6` を名前に入れたテストを足す。
I1 は、表のコードごとに、評価のエラーを一つ足した原稿で、`golem build` と `golem check` の diagnostics を確かめる。
LSP は、golem-lsp のテストで、表のコードのうち二つを確かめる。
I3 と I5 は、今の組版のテストが、合わせた後も同じ集合になることで確かめる。
テストを先に書き、今の実装で I1 が落ちることを確かめてから実装する。

## トレードオフ

同じ条件の検査を、静的パスと組版の段の二か所に書く。
二か所の条件が食い違うと、片方だけが出す。
条件を一つの関数にまとめ、二か所から呼ぶことで、食い違いを防ぐ。

重なりをコードと位置で除くので、関数の出力の箇所の位置が、たまたま原稿の箇所と等しいと、片方が落ちる。
関数が散文スロットの原稿をそのまま返すとき、その IR の位置が原稿の位置のままかは確かめていない（未確認）。
位置が等しければ、同じ誤りの二重の報告にあたるので、落としてよい。

## 参考文献

- [調査の文書：実行時の検査のうち評価の前に行えるもの](../research/2026-12-03-checks-done-at-run-time-that-could-be-static.md)
- [root ADR 0514](0514-static-pass-and-unknown-command-names.md)
- [golem-driver ADR 0006](../golem-driver/adr/0006-pdf-sidenotes.md)
