# ADR 0743: パスとボックスを前提としたスタイルの記法原則を定める

Status: proposed

## 文脈

v1.0.0 では、`style.toml` と原稿（`.gm`）にまたがるスタイルの記法とレイアウトエンジンの仕様を確定する。
その前提として、[root ADR 0437](0437-paths-and-the-box-model.md) はパスとボックスモデルを導入し、[root ADR 0438](0438-place-text-frames-anywhere-on-a-page.md) はページの任意の位置にテキストフレームを置く仕組みを追加した。
[root ADR 0739](0739-finalize-style-engine-and-emet-style-format.md)（accepted-pending）は、スタイルとレイアウトのパイプラインを 4 段階の責務境界（宣言と検証、意味論 IR での参照、組版と配置、媒体描画）に分け、`based-on` の継承を宣言と検証の段階で検証すると決めた。

しかし、CSS の慣習を無批判に取り込むと、値の出どころや寸法の意味が曖昧になり、決定的な組版と diagnostics の一貫性が損なわれる。
実際、ロードマップの項目「スタイルの記法の原則」は、パスとボックスを前提とし、CSS の悪いところを引きずらない原則を先に定めるよう求めている。

この ADR は、`style.toml` と原稿でスタイルを書く際の記法原則と、CSS から引き継がない設計上の悪癖を定める。
個々のスタイル設定や新コマンドの文法変更は、この ADR を前提とする後続の ADR で決める。
[root ADR 0739](0739-finalize-style-engine-and-emet-style-format.md) の残りの実装も、この ADR の原則に従う。

## 調査した事項

最新 `main`（`90c4c2ad4`）で次の事実を確認した。

- [root ADR 0437](0437-paths-and-the-box-model.md) は `golem-geometry` にパスと `Rect` を置き、文字を置く領域と避ける領域をボックスと定義する。
  同 ADR の一部は [root ADR 0447](0447-find-the-strip-intervals-by-pieces-between-vertices-and-crossings.md) と [root ADR 0496](0496-share-the-paint-types-of-paths.md) に補われたか置き換えられた。
- [root ADR 0437](0437-paths-and-the-box-model.md) は、レイアウト上のボックス、段落スタイルの囲み（`Golem.Typeset.Box`）、行ボックスの三つを別概念として区別する。
- [golem-project ADR 0002](../golem-project/adr/0002-style-toml.md) は、`style.toml` の未知のキー、集合外の列挙値、範囲外の値をエラーとして拒む方針を定めている。
  同 ADR は、絶対寸法（`mm`、`pt`、`Q`、`H`）を読み込み時に有理数から整数 `Sp` へ一度だけ丸め、`zw` を相対寸法として保持する規則も定めている。
  未知のキーは G03136 になり、[StyleSchemaSpec.hs](https://github.com/tett23/golem/blob/90c4c2ad4220b3a987e3e9893039d8bb30932ac3/modules/golem-project/test/StyleSchemaSpec.hs#L273-L280) が表ごとの例を確かめている。
- `docs/specifications.md` の「処理の流れ」は、`style.toml` から作るレイアウト IR に、評価が返す原稿の `@path` の座標を別表で足してから行分割と改ページを行うと記述している。
  同じ仕様書の「設計原則」の「幾何の隔離」は、意味論 IR が幾何情報を持たず、原稿のパスの座標は評価の時にレイアウト IR に移り、意味論 IR にはパスの番号だけが残ると記述している（[root ADR 0525](0525-shapes-paths-and-line-styles-in-the-layout-ir.md)）。
- 意味論 IR を持つ `golem-doc` のライブラリは、`golem-length`、`golem-parser`、`golem-unicode`、`golem-syntax` だけに依存し、`golem-geometry` には依存しない（[golem-doc.cabal](https://github.com/tett23/golem/blob/90c4c2ad4220b3a987e3e9893039d8bb30932ac3/modules/golem-doc/golem-doc.cabal)）。
  ライブラリの依存の向きは [doc-deps.sh](https://github.com/tett23/golem/blob/90c4c2ad4220b3a987e3e9893039d8bb30932ac3/scripts/ci/doc-deps.sh#L48-L55) が CI で検査しているが、`golem-doc` から幾何のパッケージへの依存は検査の対象に入っていない。
- 仕様書は、`based-on` の鎖で子が書いた値が親の値を置き換え、表のキーを親とつなぎ合わせないと定めている（`underline` と `strikethrough`、[docs/adr/0270](0270-underline-and-strikethrough.md)）。
  一方で `features` は、親の値を置き換えず、親の並びの後ろにつなぐ。
- ロードマップの項目「スタイルの記法の原則」は、値の出どころを詳細度とカスケードからしか追えないこと、継承する属性としない属性が混ざること、ボックスの寸法の測り方が二通りあることを悪いところの候補として挙げている。
- ロードマップの項目「HTML の本文の段落の空きの規則」は、HTML の本文段落の余白規則において、詳細度の競合が既知の不具合の要因になっていることを記録している。

## 実装すること

### 記法原則

`style.toml` と原稿のスタイル記法は、次の六原則に従う。

1. **値の出どころの一意性**: ある要素に適用されるスタイル値の出どころを、有限かつ固定の優先順位（既定値、`style.toml` の定義、ファイル局所の再定義、明示したインライン指定）だけで一意に決める。
   選択子の文字数や出現順による詳細度競争を導入しない。
2. **層ごとの継承の明示**: スタイルを「文書既定」「ページとボックス（版面、段、テキストフレーム、傍注領域）」「段落」「文字」「パスと線の描画」の五層に分ける。
   各キーが下位層へ継承されるか否かをスキーマと仕様書で属性単位に一意に定め、暗黙の混在を許さない。
3. **単一のボックス寸法基準**: ボックスの寸法は、外接矩形とパスの形状を基準とする単一の定義に統一する（`Rect` は `rectPath` による閉じたパスの特例）。
   余白、囲み罫、中身の配置領域のどれを指すかをキー名と型で分け、`box-sizing` のような切替スイッチを持たせない。
4. **明示キーと未知要素の拒否**: 新しく足す記法では、短縮記法で関連キーを暗黙に既定値へ戻さない。
   複合値は構造化テーブルか名前付き引数で書き、未知のキー、範囲外の値、無効な参照は黙って無視せずエラーの diagnostic にする。
   既存の `based-on` の規則（`underline` と `strikethrough` は子の値が親の表を置き換え、`features` は親の並びにつなぐ）は、この ADR では変えない。
5. **厳密な数と単位**: 寸法と座標は整数の `Sp` または有理数で扱い、浮動小数を経由する式評価や暗黙の単位換算を入れない。
   相対単位（`zw` 等）をどの基準値で解決するかをスキーマごとに固定する。
6. **意味論と幾何の隔離**: 意味論 IR はページやボックスの幾何を持たない。
   パスやフレームの位置などの幾何は原則 `style.toml` のレイアウト IR に置き、原稿で記述する形状（`@path` など）は意味論 IR に混ぜず幾何層へ分離して渡す。

### CSS から引き継がない悪癖

後続の ADR で CSS の記法や概念を参照する際は、次の八項目を採用してはならない。

| 引き継がない CSS の仕組み | Golem で採る原則 | 根拠と理由 |
| --- | --- | --- |
| 詳細度（specificity）と `!important` によるカスケード | 有限で固定の優先順位のみを使い、上書き箇所を明示する | 値の出どころが追えず、HTML 出力でも詳細度競合の不具合を招くため |
| 継承する属性としない属性の暗黙混在 | 五層ごとに継承の有無をスキーマで明示する | 書き手が `inherit` や `initial` を手当てしないと意図せず崩れるため |
| `content-box` と `border-box` の二重寸法モデル | パスと外接矩形に基づく単一基準と用途別キーを使う | 同じ `width` が設定次第で別意味になり、パス形状と整合しないため |
| 短縮プロパティによる暗黙リセット（`border` や `font`） | 構造化テーブルか名前付き引数で個別キーを更新する | 指定していない属性が黙って既定値へ戻り、差分が読めなくなるため |
| 未知のプロパティや無効値の黙殺 | すべての未知キーと不正値をエラーの diagnostic で拒む | 書き損じが黙って別の見た目になるのを防ぐため（[golem-project ADR 0002](../golem-project/adr/0002-style-toml.md)） |
| 浮動小数による `calc()` と描画時の丸めゆらぎ | 有理数演算と `Sp` への一度だけの最近接偶数丸め | ネイティブと wasm の決定性を保つため（[root ADR 0437](0437-paths-and-the-box-model.md)） |
| インライン `style` 属性のような任意幾何の混入 | 幾何の隔離を守り、レイアウト IR へ分離する | 意味論 IR から HTML や EPUB と PDF を破綻なく生成するため |
| `box` という一語への別概念の押し込み | レイアウトボックス、段落の囲み、行ボックスを別語で呼ぶ | diagnostic のメッセージや仕様書の誤読を防ぐため（[root ADR 0437](0437-paths-and-the-box-model.md)） |

### 文書と検査への適用

この ADR の採択後、`docs/specifications.md` の「設計原則」に「スタイルの記法の原則」の節を追加し、六原則と CSS から引き継がない八項目を表で明記する。
ロードマップの項目「スタイルの記法の原則」は、この節に移したので消す。

不変条件 I2 を CI で保つため、`scripts/ci/doc-deps.sh` の規則に、`golem-doc` のライブラリが `golem-geometry`、`golem-layout`、`golem-typeset` に依存しないことを足す。
意味論 IR の型がページやパスの座標の型を参照できないことを、依存の向きで保つためである。

以後、`style.toml` や原稿のスタイル記法を追加または変更する ADR は、この ADR の六原則と八項目への適合を「不変条件」または「実装すること」の節で確認する。
その確認の観点は、次の節に挙げる。

## レビューの観点

次の三つは、どの入力でも成り立つ性質としてテストに書けないので、不変条件ではなく、後続のスタイル記法の ADR を読むときの観点とする。

- R1: 新しい記法で、ある要素の各属性値の出どころを、選択子の詳細度に依存しない有限の優先順位で一意に説明できる。
- R2: パスまたはボックスに関わる記法は、`content-box` と `border-box` のような寸法解釈の切替を持たない。
- R3: 新しい記法での部分キーの指定は、同じ表の中の未指定のキーを暗黙に既定値へ戻さない。
  既存の `based-on` の例外（`underline`、`strikethrough`、`features`）には当てない。

## 実装しないこと

既存の `style.toml` のキー名や構造をこの ADR 単独で変更しない。
既存の `based-on` の規則（子の値が親の表を置き換える `underline` と `strikethrough`、親の並びにつなぐ `features`）を変えない。
HTML と EPUB が出力する内部 CSS の全面書き換えは行わない（個別の不具合は別 ADR で直す）。
Emet が返すスタイルの具体的な型定義や `@style` の Emet 移行（ロードマップの項目「スタイルとレイアウトエンジンの確定と、Emet が出力できるスタイルの形式」）は、[root ADR 0739](0739-finalize-style-engine-and-emet-style-format.md) と後続の ADR で決める。

## 不変条件

- I1: `style.toml` のスキーマのどの表に未知のキーを一つ足しても、読み込みは黙って成功せず、未知のキーの誤り（G03136 の元になる `unexpected key`）を出す。
  列挙のキーに列挙の集合の外の値を書いても、読み込みは黙って成功しない。
- I2: 評価が返す意味論 IR のブロックに、パスのデータを持つ形（`PathDeclared`、`PathPainted`）は、どの深さにも残らない。
  パスは番号（`PathNumber`）だけで参照され、番号は評価が返すパスの表のキーと一致する。
  加えて、`golem-doc` のライブラリは `golem-geometry`、`golem-layout`、`golem-typeset` に依存しない。

| 入力 | 期待 | 不変条件 |
| --- | --- | --- |
| スキーマの根の表に未知のキーを一つ書く | 未知のキーの誤りになる | I1 |
| スキーマの名前付きの表（段落スタイルなど）と、配列の要素の表に未知のキーを一つ書く | 未知のキーの誤りになる | I1 |
| 列挙のキーに集合の外の値を書く | 読み込みが黙って成功しない | I1 |
| 宣言したパスが無いブロックの列 | ブロックはそのまま残り、表は空 | I2 |
| 宣言したパスが一つ | 番号 1 だけが残り、表のキーは 1 | I2 |
| 正しいパスと正しくないパスが入れ子（引用、フレーム、箇条書き）に混ざる | 正しいパスだけが番号で残り、データを持つ形はどこにも残らない | I2 |
| `golem-doc` のライブラリが `golem-geometry` に推移的に依存する計画 | `doc-deps.sh` が 1 で終わり、その依存を一行で出す | I2 |

## 受けいれ条件

- A1: `docs/specifications.md` に六原則と CSS から引き継がない八項目の表が追加され、この ADR へのリンクが張られている。
- A2: 既存の `style.toml` スキーマ検査テストと `golem-project` の未知キー拒否テストが引き続き通る。
- A3: I1 と I2 のテストと、`doc-deps.sh` の規則と検査が CI で通る。

## テスト設計

I1 は、`modules/golem-project/test/StyleSchemaSpec.hs` で、スキーマのすべての表と列挙のキーを順に取り、未知のキーと集合の外の値を入れた文書を読み込んで確かめる。
I2 の前半は、`modules/golem-eval/test/PathSpec.hs` で、宣言したパスを入れ子に含むブロックの列を Hedgehog で作り、`takeDeclared` の結果を確かめる。
I2 の後半は、`scripts/ci/test.sh` の `doc-deps.sh` の検査に、`golem-doc` が `golem-geometry` に推移的に依存する計画の例を足して確かめる。
テストの名前には `root ADR 0743 I1` のように不変条件の番号を入れる。
A1 は、`docs/specifications.md` 更新後に `adr-guard links` と `close-reading` で確認する。

## トレードオフ

CSS に慣れた利用者が期待する詳細度や短縮記法（`margin` 一括指定など）を採らないため、初期の記述量はやや増える。
その代わり、値の出どころ、差分、diagnostic のコード、ネイティブと wasm の決定性が保たれる。

既存の `docs/specifications.md` の記述（例: `@path` を幾何層へ別渡しする設計）をそのまま活かすため、原稿側で一切の形状定義を禁じる案より表現力を維持できる。
ただし、意味論 IR へ幾何を混入させない境界検査を継続する必要がある。

既存の `based-on` の例外を残すので、新しい記法と古い記法で部分キーの扱いが揃わない。
例外を揃えるには、既存の文書の見た目が変わるので、別の ADR で移行の手順とともに決める。

## 参考文献

- [root ADR 0437](0437-paths-and-the-box-model.md)
- [root ADR 0438](0438-place-text-frames-anywhere-on-a-page.md)
- [root ADR 0447](0447-find-the-strip-intervals-by-pieces-between-vertices-and-crossings.md)
- [root ADR 0496](0496-share-the-paint-types-of-paths.md)
- [root ADR 0525](0525-shapes-paths-and-line-styles-in-the-layout-ir.md)
- [root ADR 0739](0739-finalize-style-engine-and-emet-style-format.md)
- [docs/adr/0270](0270-underline-and-strikethrough.md)
- [golem-project ADR 0002](../golem-project/adr/0002-style-toml.md)
- [docs/roadmap.md](../roadmap.md)（項目「スタイルの記法の原則」と「HTML の本文の段落の空きの規則」）
- [docs/specifications.md](../specifications.md)（「処理の流れ」と「設計原則」の「幾何の隔離」）
