# ADR 0514: 評価の前の静的な検査の段を設け、未知のコマンドの名前をそこで確かめる

Status: accepted-pending

## 文脈

Golem は、原稿の多くの誤りを、`.gm` の評価の中で見つける。
評価には、最初の誤りで残りの検査をやめる分岐がいくつもあり、そこで隠れた誤りは、一回のビルドでは出ない。
組版の段で見つける誤りは、評価にエラーがあると出ず、`golem check` と LSP にも出ない。

仕様書の「もぐらの数がわからないもぐら叩きをさせない」は、一回の実行で判定できる独立した誤りを、その実行ですべて報告すると決めている。
調査の文書 [`docs/research/2026-12-03-checks-done-at-run-time-that-could-be-static.md`](../research/2026-12-03-checks-done-at-run-time-that-could-be-static.md) は、原稿の字句と宣言だけで決まる検査を洗い出し、静的な検査の段を設けて、そこへ移すことを勧めた。
文書の推奨の 1 番目が、未知のコマンドの名前の検査である。

この ADR は、静的な検査の段の枠組み（入力、受け持ち、評価との関係）と、その最初の検査として、未知のコマンドの名前を決める。
推奨の 2 番目から後の検査は、それぞれ別の ADR で、この段に足す。

## 調査した事項

origin/main（[8285b88](https://github.com/tett23/golem/commit/8285b88eb4faeee1dbde7ebac8426e11a10ff847)）で、次のことを確かめた。
調査の文書の Fable による監査と改訂は、同じ文書の「改訂」の節にある。

### 未知のコマンドの名前

- 未知のブロックコマンドは G02009 で、評価が出す（[Block.hs#L360](https://github.com/tett23/golem/blob/8285b88eb4faeee1dbde7ebac8426e11a10ff847/modules/golem-eval/src/Golem/Eval/File/Block.hs#L360)、[#L583-L587](https://github.com/tett23/golem/blob/8285b88eb4faeee1dbde7ebac8426e11a10ff847/modules/golem-eval/src/Golem/Eval/File/Block.hs#L583-L587)）。
- 未知のインラインのコマンドは G02022 で、評価が出す（[Inline.hs#L169-L173](https://github.com/tett23/golem/blob/8285b88eb4faeee1dbde7ebac8426e11a10ff847/modules/golem-eval/src/Golem/Eval/File/Inline.hs#L169-L173)、[#L419](https://github.com/tett23/golem/blob/8285b88eb4faeee1dbde7ebac8426e11a10ff847/modules/golem-eval/src/Golem/Eval/File/Inline.hs#L419)）。
- どちらも `unknownName` を通り、プラグインの読み込みに失敗していれば G02282 に替わる（[Context.hs#L336-L339](https://github.com/tett23/golem/blob/8285b88eb4faeee1dbde7ebac8426e11a10ff847/modules/golem-eval/src/Golem/Eval/File/Context.hs#L336-L339)、[root ADR 0461](0461-report-the-diagnostics-that-follow-from-another-error.md)）。
- コマンドの名前は、原稿に字句で書くだけで、展開（`*[...]`）や式で作れない。
  Emet の関数とプラグインは、コマンドの呼び出しではなく意味論の IR を返すので、未知の名前は生じない（調査の文書の群 A）。

### 評価の前に名前を求める処理

- `fileOverrides` は、評価の前に、`@import` の行とプラグインの上書きの宣言から、位置ごとに上書きした名前を求める（[Block.hs#L61](https://github.com/tett23/golem/blob/8285b88eb4faeee1dbde7ebac8426e11a10ff847/modules/golem-eval/src/Golem/Eval/File/Block.hs#L61)）。
  LSP も使う（[Features.hs#L171](https://github.com/tett23/golem/blob/8285b88eb4faeee1dbde7ebac8426e11a10ff847/modules/golem-lsp/src/Golem/Lsp/Features.hs#L171)）。
- 組み込みのインラインのコマンドの名前は、`Builtin.hs` の表にある（[Builtin.hs#L68-L72](https://github.com/tett23/golem/blob/8285b88eb4faeee1dbde7ebac8426e11a10ff847/modules/golem-eval/src/Golem/Eval/Builtin.hs#L68-L72)）。
- golem-lsp は golem-eval に依存する（`modules/golem-lsp/golem-lsp.cabal`）。

### 打ち切りで隠れる名前

- Emet の関数のインラインのコマンドは、引数に誤りがあると散文スロットを評価しない（[Inline.hs#L182-L189](https://github.com/tett23/golem/blob/8285b88eb4faeee1dbde7ebac8426e11a10ff847/modules/golem-eval/src/Golem/Eval/File/Inline.hs#L182-L189)）。
- 組み込みのインラインのコマンドは、散文スロットの数が誤っていると、引数もスロットも読まない（[Inline.hs#L441-L445](https://github.com/tett23/golem/blob/8285b88eb4faeee1dbde7ebac8426e11a10ff847/modules/golem-eval/src/Golem/Eval/File/Inline.hs#L441-L445)）。
- 展開に誤りがあると、そのコマンドの全体を捨てる（[Inline.hs#L348](https://github.com/tett23/golem/blob/8285b88eb4faeee1dbde7ebac8426e11a10ff847/modules/golem-eval/src/Golem/Eval/File/Inline.hs#L348)、[Block.hs#L248](https://github.com/tett23/golem/blob/8285b88eb4faeee1dbde7ebac8426e11a10ff847/modules/golem-eval/src/Golem/Eval/File/Block.hs#L248)）。
- これらのスロットや本体の中にある未知のコマンドの名前は、今は報告されない。

### diagnostics の並び

- diagnostics は、出力の前に `sortDiagnostics` で並べる（[Diagnostic.hs#L238-L242](https://github.com/tett23/golem/blob/8285b88eb4faeee1dbde7ebac8426e11a10ff847/modules/golem-syntax/src/Golem/Syntax/Diagnostic.hs#L238-L242)、[golem-syntax ADR 0003](../golem-syntax/adr/0003-diagnostic-order.md)）。
  そのため、同じ集合の diagnostics は、どの段で出しても同じ並びになる（引数の誤りの一部の組を除く）。

## 実装すること

### 静的な検査の段

golem-eval に、静的な検査の段（以下、静的パス）を置く。

- **入力**：一つのファイルの AST と、評価の前に揃う宣言だけを読む。
  宣言は、組み込みのコマンドの表、`fileOverrides` の上書きの名前、取り込んだ `.emet` の関数の表、プラグインの `golem_describe` の結果である。
  後の ADR で、`style.toml`、マニフェスト、ターゲットを足せる。
- **読まないもの**：式の値、展開の値、ファイルの中身、フォント、ページ分割、関数とプラグインの出力を読まない。
- **走る場所**：`golem build`、`golem check`、LSP の三つが、評価の前に走らせる。
  構文エラーのあるファイルには走らせない。
  ほかのファイルに構文エラーがあり、プロジェクトの全体を評価しないときも、構文エラーの無いファイルには走らせる。
  処理をできるだけ遅く止め、一回の実行でより多くの誤りを報告するためである。
- **評価との関係**：静的パスのエラーがあっても、評価とその後の段は今と同じく進める。
  静的パスは、評価が見つける誤りを減らさない。
- **受け持ち**：一つの箇所の一つの検査は、静的パスと、評価か後の段のどちらか一方だけが受け持つ。
  検査ごとに、どちらが受け持つかを ADR で決める。
  静的パスが受け持つ箇所では、評価と後の段は同じ diagnostic を出さない。
- **重なりの除き方**：後の段が意味論の IR を検査し、IR が原稿の箇所と関数の出力を区別しないために一方だけに受け持たせられない検査は、例外として、静的パスと後の段の両方に検査させてよい。
  そのときは、合わせるときに、静的パスの diagnostic とコードと位置が等しい後の段の diagnostic を落とす。
  この例外を使う検査は、その ADR に書く。
- **並び**：静的パスの diagnostics は、評価の diagnostics と一つに合わせて、今の `sortDiagnostics` で並べる。
- **決定性**：静的パスの入力は AST と宣言だけなので、同じ入力から同じ diagnostics を出す。

### 未知のコマンドの名前

- G02009 と G02022 は、静的パスが受け持つ。
  AST のすべてのコマンドの名前を、組み込みの表、上書きの名前、取り込んだ関数の表、プラグインのコマンドの名前と照らす。
  評価が打ち切りで読まない散文スロットと本体の中のコマンドも照らす。
- プラグインの読み込みに失敗しているときは、今の `unknownName` と同じく G02282 に替える。
- 読み込めなかった `.emet` の名前空間の名前は、今のとおり G02279 などに回し、静的パスは G02009 と G02022 を出さない。
- 評価は、未知の名前に出会っても、G02009、G02022、G02282 を出さず、今と同じくその呼び出しを空にする。

### 移さない検査

- 調査の文書の群 A のうち、宣言されていないチャネル（G02090）は、推奨の 5 番目（字句の値と名前の引き先）の ADR で扱う。
  名前を展開で書けるので、評価に残す検査が要るためである。
- ほかの `@import` と重なった名前の呼び出し（G02280）は、推奨の 6 番目（宣言と取り込み）の ADR で扱う。
  重なりが `@set` の評価の成否で変わるためである。

### 文書

- 仕様書の「段階ごとの位置と文言」の節に、静的パスの段と、G02009 と G02022 を出す段を書く。
- `docs/diagnostics.md` の G02009、G02022 の「段階とモジュール」を直す。
- 開発者向けのマニュアルの、評価の段を説明する章に、静的パスを書く。

## 実装しないこと

- 構文エラーのあるファイルに静的パスを走らせること。
  回復した AST の上の誤りが、構文エラーの派生でないかを決める規則が要るので、別の ADR で決める。
- 推奨の 2 番目から後の検査を、この ADR で移すこと。
- 静的パスのエラーで評価を止めること。
- `@import` で並べたが別の空間にある名前の呼び出しを、新しく誤りにすること。
  今は何も出さずに空にするので、静的パスもそのとおりにする。

## 不変条件

- I1: 構文エラーの無いファイルの未知のコマンドの名前は、その名前を書いた箇所ごとに、G02009 か G02022 か G02282 をちょうど一つ出す。
  散文スロット、本体、引数の入れ子のどこに書いても、外側のコマンドの誤りによらず出す。
- I2: 静的パスと評価は、同じ箇所に同じコードを二つ出さない。
- I3: 未知のコマンドの名前のほかに誤りの無いファイルでは、静的パスを入れる前と後で、diagnostics の集合と並びが等しい。
- I4: 静的パスがエラーを出したファイルでも、評価が出す diagnostics のうち、静的パスへ移したコードのほかのものは、静的パスを入れる前と同じものを含む。
- I5: 同じ入力から、静的パスは同じ diagnostics を同じ並びで出す。
- I6: 構文エラーのあるファイルには、静的パスの diagnostics を出さない。ほかのファイルの構文エラーは、構文エラーの無いファイルの静的パスの diagnostics を減らさない。

| 入力 | 期待 | 不変条件 |
| --- | --- | --- |
| 未知のインラインのコマンド一つ | G02022 が一つ | I1, I3 |
| 未知のブロックコマンド一つ | G02009 が一つ | I1, I3 |
| 散文スロットの数を誤った組み込みのコマンドの中の未知のコマンド | G02038 と G02022 が一つずつ | I1, I4 |
| 引数を誤った Emet の関数の散文スロットの中の未知のコマンド | 引数の誤りと G02022 が一つずつ | I1, I4 |
| 展開に誤りのあるコマンドの散文スロットの中の未知のコマンド | 展開の誤りと G02022 が一つずつ | I1, I4 |
| プラグインの読み込みに失敗した本の未知の名前 | G02282 が一つ | I1 |
| 未知の名前が二つある段落 | G02022 が二つ | I1, I2 |
| 構文エラーのあるファイル | 構文の diagnostics だけ（今と同じ） | I6 |
| 構文エラーのあるファイルと、未知の名前のある別のファイル | 構文の diagnostics と G02022 が一つ | I6 |

## 受けいれ条件

なし。
不変条件のテストで足りるためである。

## テスト設計

golem-eval のテストに、`root ADR 0514 I1` から `I6` を名前に入れたテストを足す。
I1 は、表の入力に加えて、未知の名前を散文スロット、本体、引数の入れ子に置いた原稿を列挙し、名前ごとに一つ出ることを確かめる。
I2 は、静的パスと評価の diagnostics を合わせ、同じ箇所の同じコードが一つだけであることを確かめる。
I3 は、今ある G02009、G02022、G02282 のテストが、静的パスを入れた後も同じ結果になることで確かめる。
golem-lsp と golem-driver の `golem check` のテストにも、未知の名前が静的パスから出ることを確かめるテストを一つずつ足す。
テストを先に書き、今の実装で I1 の打ち切りの行が落ちることを確かめてから実装する。

## トレードオフ

静的パスは、AST をもう一度たどるので、評価の前に時間がかかる。
名前を照らすだけなので、評価や組版に比べて小さいと見込むが、測っていない（未確認）。

静的パスと評価の受け持ちを、検査ごとに決める必要がある。
受け持ちを誤ると、同じ誤りを二つ出すか、一つも出さない。
I2 と各検査の ADR の不変条件で、これを防ぐ。

## 参考文献

- [調査の文書：実行時の検査のうち評価の前に行えるもの](../research/2026-12-03-checks-done-at-run-time-that-could-be-static.md)
- [root ADR 0027](0027-exhaustive-command-dispatch-by-types.md)
- [root ADR 0461](0461-report-the-diagnostics-that-follow-from-another-error.md)
- [root ADR 0508](0508-fixed-command-signatures.md)
- [golem-syntax ADR 0003](../golem-syntax/adr/0003-diagnostic-order.md)
