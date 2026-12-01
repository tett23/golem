# ADR 0497: Flow、Style、File の三つのモジュールを責務で分ける

Status: accepted-pending

## 文脈

手で書いたモジュールのうち、`Golem.Typeset.Flow`、`Golem.Project.Style`、`Golem.Eval.File` の三つは、どれも 4000 行を超え、いくつもの責務を一つのファイルに持つ（[docs/research/package-structure-review.md](../research/package-structure-review.md)）。

[root ADR 0173](0173-rc4-refactoring.md) は、モジュールと関数は行数ではなく、つねに責務で分けると決めた（0173 の 368 行）。
同じ ADR は、`Golem.Eval.File` と `Golem.Project.Style` を、責務を調べていないので分けないとした（0173 の 293 行）。
この ADR のための調べは、その責務の調べにあたる。

メンテナーは、2026-12-02 に、見直しの案をすべて採ると決めた。
この ADR は、その案 5（大きなモジュールを分ける）を決める。
golem-typeset を「流れ」と「描画」の二つのパッケージに分けるかは、モジュールを分けた後に、境目がはっきりしてから決める。

## 調査した事項

origin/main（[38f9a6e](https://github.com/tett23/golem/commit/38f9a6ec6a155a17f7b51fe55a0b861c589f422f)）で、調べを受け持ったエージェントが、ファイルを書き出して perl と awk で数えた。
まとまりのあいだの参照は、トップレベルの名前の語の一致で数えたので、注釈の中の言及や同じ名前の局所の変数も拾い、多めに出る。

### 共通

- 三つとも、`INLINE` と `SPECIALISE` の指定は無く、モジュールごとの `ghc-options` も無い。
- 三つのファイルの履歴に、分けることを理由にしたコミットは無い。

### `Golem.Typeset.Flow`（6318 行）

- 公開の名前は 101、行頭の `data`、`newtype`、`type` は 34、インスタンスは 2（`Paragraphs` の `Semigroup` と `Monoid`）。
  公開の名前のうち `fitItems` は golem-layout の再 export で、このファイルでは定義しない。
- 見出しは無く、名前の並びから次の責務に分かれる：公開の型、版面の検査、入り口とページ分割、脚注の番号、柱と題とノンブル、目次と索引と文献、傍注と注の番号、フレームと回り込み、組版の環境と揃えと字下げ、本文の単位の組版、ドロップキャップと字取り、図版と表、行の番号付け、流れの組み立て、本の部品と行き先、コードブロック、図版の読み込み。
- 後ろの責務が、前の型と組版の環境を使う向きが主である。
  版面の検査と目次のあいだに、相互の参照がある可能性がある（確かめていない）。
- このモジュールを import するのは、`modules` では golem-typeset の 4 ファイルだけで、`experiments/pagination-proof` の 46 ファイルが import する。
- `experiments/pagination-proof` のスクリプト 11 本（形の検査 10 本と `check-built-first-ids.sh`）が、`Flow.hs` を読む（[root ADR 0352](0352-prove-pagination-in-lean.md) の証明）。

### `Golem.Project.Style`（5036 行）

- 公開の名前は 163、行頭の `data`、`newtype`、`type` は 83、インスタンスの大半は `FromValue`（30 以上）である。
  公開の名前のうち `Sp`、`Feature`、`FeatureSite` は、ほかのモジュールの再 export である。
- 責務は、型と既定値、`Style` のレコード、`FromValue` のインスタンスと読み取りの補助、番号の書式と位置の検査、値の解決、`parseStyle` と検査（G03 の diagnostic）、ファイルの中のスタイル、フォントのファイルと行送りの検査、`style.toml` のスキーマである。
- 読み取りの補助（`enumKey`、`withValue`）をインスタンスと読み取りの関数が使い、読み取りが、スキーマの側に書いた値の一覧（`lineBreaksValues` など）を使う（[Style.hs#L2556](https://github.com/tett23/golem/blob/38f9a6ec6a155a17f7b51fe55a0b861c589f422f/modules/golem-project/src/Golem/Project/Style.hs#L2556) と `:4657-4660`）。
  `Style` のレコードは、後ろで定義した型（`CaptionPosition`、`Endnotes` など）を参照する。
  そのため、責務の境目で分けるときは、値の一覧と共有の補助を下のモジュールに置かないと、import が循環する。
- `FromValue` のインスタンスは、型の定義から離れた場所にある。
  型を別のモジュールに移し、インスタンスを残すと、孤児のインスタンスになる。
- このモジュールを import するのは、`modules` の 120 ファイルである。

### `Golem.Eval.File`（4414 行）

- 公開の名前は 30、型の定義は 27、インスタンスは無い。
- 13 の見出しがあり、責務はそのまま見出しに沿う：型と入り口、出力の文字、改行、行のスタイル、ブロック、`.emet` の関数、行に並べた命令、言語、段落スタイル、図と表とリスト、表、コードブロック、インライン、引数。
- 入り口の `evalFile` とブロックの評価、ブロックと行に並べた命令、インラインと引数が、互いに呼び合う可能性が高い（関数の単位では確かめていない）。
- このモジュールを import するのは、`modules` の 49 ファイルである。
- `Golem.Project.Style` か `Golem.Eval.File` を import する `experiments` の下のファイルは 31 ある（`pagination-proof` 19、`syntax` 8 など）。

## 実装すること

### 分け方の決まり

三つのモジュールを、次の決まりで分ける。

- 分ける境目は責務とし、行数を理由にしない（[root ADR 0173](0173-rc4-refactoring.md) のとおり）。
- 元のモジュール（`Golem.Typeset.Flow`、`Golem.Project.Style`、`Golem.Eval.File`）は残さない。
  分けたモジュールの名前を集めて再 export するだけの窓口のモジュールも置かない。
  窓口を置くと、新しいモジュールを足すたびに窓口へ集める先が増え、それを防げないためである。
- 使う側（ほかのパッケージ、同じパッケージのほかのモジュール、テスト、`experiments` の下のファイル）は、名前を定義した分けたモジュールを直に import する。
  元のモジュールが再 export していた名前（`fitItems`、`Sp`、`Feature`、`FeatureSite`）は、定義したモジュールから import する。
- 分けたモジュールのうち、ほかのパッケージか、同じパッケージの test-suite から import されるものは `exposed-modules` に、ほかは `other-modules` に置く。
  テストから import されるものも、[root ADR 0495](0495-no-src-code-only-for-tests.md) の決まり（製品の経路で使う関数だけを公開する）に従う。
- 型と、その型の型クラスのインスタンスは、同じモジュールに置く（孤児のインスタンスを作らない）。
- import が循環するときは、`.hs-boot` を使わず、共有する型と補助の関数を、より下のモジュールに出して解く。
- 関数の中身と振る舞いは変えない。

### 分けた後のモジュール

| 元 | 分けた後（元の名前を頭に付けたモジュール） |
| --- | --- |
| `Golem.Typeset.Flow` | `Types`（公開の型と組版の環境の型）、`Geometry`（版面の検査）、`Heads`（柱、題、ノンブル、目次、索引、文献）、`Notes`（脚注と傍注の番号と環境）、`Frames`（フレームと回り込み）、`Units`（本文の単位の組版、揃え、字下げ、ドロップキャップ、字取り）、`Figures`（図版、表、コードブロック、図版の読み込み）、`Build`（入り口、ページ分割、行の番号付け、流れの組み立て、本の部品） |
| `Golem.Project.Style` | `Types`（型、既定値、`Style` のレコード、型と同じ場所の `FromValue` のインスタンス）、`Read`（読み取りの補助と、読み取りとスキーマが共有する値の一覧）、`Resolve`（値の解決）、`Checks`（`parseStyle` と検査）、`Local`（ファイルの中のスタイル）、`Fonts`（フォントのファイルと行送りの検査）、`Schema`（スキーマ） |
| `Golem.Eval.File` | `Context`（型と状態と diagnostic の補助）、`Text`（出力の文字、改行、行のスタイル）、`Block`（ブロック、行に並べた命令、言語、段落スタイル、図と表とリスト）、`Functions`（`.emet` の関数）、`Table`（表）、`Code`（コードブロック）、`Inline`（インラインと引数） |

表の分け方は、調べた責務からの案である。
実装のときに、循環を解くために共有のものを下のモジュールに出した結果、境目が一つ二つ動くことは認める。
動かしたときは、プルリクエストに理由を書く。

### 順序と、ほかの作業との関係

三つは、別々のプルリクエストで分ける。
`Golem.Eval.File`、`Golem.Project.Style`、`Golem.Typeset.Flow` の順に行う。
`Golem.Typeset.Flow` を分けるプルリクエストは、次のことを同じプルリクエストで行う。

- 形の検査のスクリプト 10 本が写す行の場所を直す。
- `check-built-first-ids.sh` を、分けたモジュールのそれぞれの export の一覧を消した写しを作る形に直す。
- 46 ファイルの import を、分けたモジュールに直す。
- `check.sh` と、`check-built-first-ids.sh` で 46 ファイルを動かして、通ることを確かめる。
[root ADR 0352](0352-prove-pagination-in-lean.md) の証明の作業と同じ時期に `Flow.hs` を動かすと衝突するので、証明の作業のプルリクエストが開いていないときに行う。

[root ADR 0498](0498-read-style-without-golem-assemble.md) は `Golem.Project.Style` の import を変えるので、0498 を先に実装する。
[root ADR 0495](0495-no-src-code-only-for-tests.md) は `Flow.hs` の公開の名前を変えるので、0495 を先に実装する。

仕様書と開発者向けのマニュアルに出る三つのモジュールの名前を、同じプルリクエストで直す。

## 実装しないこと

パッケージは分けない（golem-typeset の分け方は、この後に別の ADR で決める）。
関数の中身、名前、型、振る舞いは変えない。
三つのほかのモジュールは分けない。
今ある窓口のモジュール（パッケージの名前のモジュールが、ほかのモジュールの名前を再 export するもの）は、この ADR では変えない。

## 不変条件

- I1: この ADR の前と後で、すべてのフィクスチャの PDF、HTML、EPUB、プレーンテキストの出力と diagnostic は同じである。
- I2: 元の三つのモジュールで定義し、公開していた名前は、どれも、分けた後のちょうど一つのモジュールで定義され、同じ型を持つ。
- I3: 分けた後のモジュールに、ほかのモジュールの名前を再 export するだけのモジュールは無い。また、分けた後のモジュールのうち `exposed-modules` にあるものは、どれも、ほかのパッケージか、同じパッケージの test-suite から import されている。
- I4: 分けた後の三つのパッケージに、孤児のインスタンスと `.hs-boot` のファイルは無い。
- I5: `Flow.hs` を分けた後も、`experiments/pagination-proof/check.sh` と、`check-built-first-ids.sh` で動かす 46 ファイルは、どれも終了コード 0 で終わる。

| 入力 | 期待 | 不変条件 |
| --- | --- | --- |
| 既存のフィクスチャとゴールデン | 変わらない | I1 |
| 元のモジュールの公開の名前と型の一覧（前） | 分けた後の公開の名前と型の和に、ちょうど一度ずつ含まれる | I2 |
| 分けた後のモジュールの一覧 | 再 export だけのモジュールが無い | I3 |
| 三つのパッケージの `.cabal` | `exposed-modules` のモジュールは、外から import されている | I3 |
| `-Worphans` を付けたビルド | 警告が無い | I4 |
| `Flow.hs` を分けた後の `check.sh` | 終了コード 0 | I5 |

## 受けいれ条件

なし。
不変条件のテストで足りるためである。

## テスト設計

I1 は、既存のゴールデンと visual のテストが変わらないことで確かめる。
I2 は、分ける前と後に GHCi の `:browse` で公開の名前と型の一覧を取り、モジュールの修飾を落として並べ替えてから比べるスクリプトを、それぞれのプルリクエストで動かして、結果をプルリクエストに書く。
GHCi は、`plan.json` の compiler-id の版の GHC を使う。
I3 は、`root ADR 0497 I3` を名前に入れた検査を `scripts/ci/test.sh` に置き、三つのパッケージの `.cabal` と、モジュールの export の一覧と、import で確かめ続ける。
I4 は、ファイルの一覧と `-Worphans` で確かめる。
I5 は、`Flow.hs` を分けるプルリクエストで `check.sh` を動かし、結果をプルリクエストに書く。

## トレードオフ

窓口を置かないので、使う側の import を書き換える量が多い。
`Golem.Project.Style` を import するファイルは `modules` に 120、`Golem.Eval.File` は 49 あり、`experiments` の下にも 77 ある。
その代わり、名前がどこで定義されているかが import から直に分かり、窓口の export の一覧を保つ手間も無い。

`Golem.Typeset.Flow` を分けると、`experiments/pagination-proof` の形の検査のスクリプトを、同じ時期に直す必要がある。

## 参考文献

- [docs/research/package-structure-review.md](../research/package-structure-review.md)
- [root ADR 0173](0173-rc4-refactoring.md)
- [root ADR 0352](0352-prove-pagination-in-lean.md)
- [root ADR 0498](0498-read-style-without-golem-assemble.md)
