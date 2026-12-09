# ADR 0635: ブロックコマンドが返した表に `@style` の表のスタイルを当てる

Status: accepted-pending

## 文脈

`@style 名前` は、後に続く対象の種類でスタイルを引く（[root ADR 0542](0542-unify-block-styles-by-target-kind.md)）。
対象が表なら表のスタイル、`@path` なら線のスタイル、段落なら段落スタイルである。
`@style` は本体を受け取るコマンドなので、空行を挟まずに続けて書いたブロックコマンドの出力も、`@style` の本体になる（docs/specifications.md の「続けて書いたブロックコマンドと本体」の節）。
仕様書は、`.emet` の関数とプラグインのブロックコマンドが返した段落に、評価の後に段落スタイルを当てると決めている（docs/specifications.md の「`@style` の本体」の節）。

しかし、ブロックコマンドが表を一つ返すとき、前に書いた `@style` の表のスタイルは当たらない。
名前が定義されていなくても、diagnostic は出ない。
書き手は、罫が意図と違うことに出力を見るまで気づけず、名前の誤りにも気づけない。
これは、Golem の「黙って出力を変えない」方針に反する。
仕様書は、ブロックコマンドが返した表を `@style` の対象として扱うかを明記していない。

## 調査した事項

確かめた版は、local main のコミット `556e6dc1f47e8b036bfdd1830b3ad4d4cfd8f55f` で組んだ `golem` である。
確かめたプロジェクトは、`style.toml` の `[tables]` に `table-style = "grid"` を書き、`[table-styles]` に `grid` と `personal` を定義した。

- `.emet` の `pub block` が表を一つ返す関数 `@r.box` の前に、`@style personal` を続けて書いた。
  HTML の出力の `<table>` の class は `table-style-grid` であり、プロジェクトの `table-style` の値が当たった。
  同じ `@style personal` を `|` の表に付けると、`table-style-personal` になった。
- `@style nosuch`（どこにも定義の無い名前）を `@r.box` の前に続けて書くと、`golem build` は diagnostic を一つも出さなかった。
  `|` の表の前に書くと、G02318（`定義されていない表のスタイルです: nosuch`）になった。
- 段落を一つ返す関数の前に `@style nosuch` を書くと、G02047（`定義されていない段落スタイルです: nosuch`）になった。
  段落の出力では、仕様書のとおり段落スタイルを引いている。
- 属性の `@caption` は、表を返す関数の出力の表に付いた（章の外の表なので G04004 が出たことで確かめた）。
- 意味論 IR の表は、表のスタイルの名前 `tableStyleName` と、セルの段落スタイル `tableStyle` を別に持つ（docs/specifications.md の「表の属性」の節）。
  Emet の `Block.Table` の `style` の欄は、セルの段落スタイルに当たる（https://github.com/tett23/golem/blob/556e6dc1f47e8b036bfdd1830b3ad4d4cfd8f55f/modules/golem-emet/src/Golem/Emet/Builtins.hs#L353）。
  プラグインが返す表は、`tableStyleName` を持てる（docs/specifications.md の「表のスタイル」の節）。
- 表のスタイルが当たらない原因の場所は、未確認である。

## 実装すること

`@style 名前` の本体が、ブロックコマンド（`.emet` の `pub block`、プラグインのブロックコマンド）の出力で、その出力が表一つだけのときは、その表を `@style` の対象の表として扱う。

- 名前を表のスタイルとして引き、表の `tableStyleName` をその名前にする。
- 出力の表がすでに `tableStyleName` を持っていても、`@style` の名前で上書きする。
  原稿に書いた `@style` は、関数やプラグインの既定より書き手の意図に近いためである。
- 名前が無ければ G02318 とし、表は出力が持っていた `tableStyleName`、無ければ `[tables]` の `table-style` で組む。
- diagnostic の位置は、G02318 の今の決まりのとおり、`@style` の行である。

出力が表一つでないときの扱いは、今の仕様のまま変えない。

- 段落だけの出力には、段落スタイルを当てる（今の振る舞い）。
- 表とほかのブロックの混ざった出力は、表やパスをほかのブロックと本体に混ぜたときと同じく G02013 とする。
- 段落も表も無い出力は G02046 とする。

## 実装しないこと

- Emet の `Block.Table` に、表のスタイルの名前の欄を足すこと。
- `@style` を、出力の中の二つ以上の表に当てること。
- ブロックコマンドが返したパスへの `@style`。
  この ADR は、表の誤りだけを扱う。

## 不変条件

- I1: ブロックコマンドの出力が表一つで、`@style N` の N が表のスタイルとして定義されているとき、結果の表の `tableStyleName` は N である。
- I2: ブロックコマンドの出力が表一つで、N が表のスタイルとして定義されていないとき、G02318 がちょうど一つ出る。
- I3: 同じ表を `|` の表として原稿に直に書いたときと、`@style N` の結果（`tableStyleName` と diagnostic のコード）が同じである。
- I4: `@style` を書かないとき、ブロックコマンドの出力は今と変わらない。

| 入力 | 期待 | 不変条件 |
| --- | --- | --- |
| `@style personal` + 表を一つ返す関数（`table-style` は `grid`） | 表の `tableStyleName` が `personal` | I1, I3 |
| `@style nosuch` + 表を一つ返す関数 | G02318 が一つ、表は `grid` | I2, I3 |
| `@style personal` + `tableStyleName` が `other` の表を返すプラグイン | `personal` | I1 |
| `@style nosuch` + `tableStyleName` が `other` の表を返すプラグイン | G02318 が一つ、表は `other` | I2 |
| `@style small` + 段落を一つ返す関数 | 段落の段落スタイルが `small`（今と同じ） | I4 |
| `@style personal` + 表と段落を返す関数 | G02013 | I3 |
| `@style personal` + 何も返さない関数 | G02046 | I3 |
| `@style` を書かない、表を返す関数 | 今と同じ出力 | I4 |

## 受けいれ条件

- A1: I1 から I4 のテストが通る。
- A2: docs/specifications.md の「`@style` の本体」の節と「表のスタイル」の節、docs/diagnostics.md の G02318 に、この規則を書く。

## テスト設計

- I1 から I4 の関数の行：golem-evaluate のテストで、表と段落を返す `.emet` の関数を使って評価し、意味論 IR の表のスタイルの名前と diagnostic のコードを確かめる。
  golem-eval は golem-emet に依存しないので、golem-eval のテストには置かない（[root ADR 0494](0494-no-golem-dependency-only-in-tests.md)）。
- プラグインの行：golem-driver のテストで、テスト用のプラグインの表を返すブロックコマンドを使って確かめる。
- テストの名前は `root ADR 0635 I1: …` の形にする。

## トレードオフ

- 出力が表一つかどうかで、`@style` の引き先が変わる。
  関数の作り手が出力を表一つから段落に変えると、同じ原稿の `@style` が段落スタイルとして引かれる。
  同じ名前の表のスタイルと段落スタイルが両方あれば、引き先は diagnostic なしで変わる。
  これは [root ADR 0542](0542-unify-block-styles-by-target-kind.md) の、対象の種類で引く決まりがもともと持つ性質であり、この ADR では変えない。
- プラグインの表の名前を `@style` より優先する案もある。
  しかし、書き手が原稿で選んだ罫が、プラグインの既定に黙って負ける。

## 参考文献

なし
