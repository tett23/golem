# ADR 0740: 余白や改ページなどの連続ブロック命令の AST から IR への一般変換規則を定める

Status: proposed

## 文脈

[docs/roadmap.md](../roadmap.md) の「IR、ABI、レイアウトエンジンの基盤」は、`@blank-line`、`@need-lines`、`@page-lines`、`@page-break`、`@column-break`、`@no-page-break` など、余白や改ページを決めるブロック命令がほかのブロックを挟まずに複数並んだときの AST から IR への一般変換規則を定めることを求めている。
現在は、`@blank-line` 同士の加算と通知、`@blank-line` と改ページの組み合わせ（`G04010`）、`@no-page-break` と改ページの衝突（`G02072`）などが個別に決められている。
そのため、これら以外の任意の順列（たとえば `@columns`、`@separator`、`@page-lines`、`@need-lines`、`@no-page-break`、`@blank-line`、`@page-break` が混在する並び）で変換と diagnostic の扱いが散在している。

さらに、段落スタイルの分割禁止と連動（[root ADR 0261](0261-keep-options-of-paragraph-styles.md)）は、`@no-page-break` と同じ改ページ制御の仕組み上で組まれている。
また、[root ADR 0345](0345-revise-unitless-zero-in-length-fields.md) は連続する `@blank-line` を評価段で 1 つの `BlankLines` に統合し、合計が 0 のときは `G02254` を出してノードを省くと定めている。
さらに、[root ADR 0717](0717-switch-the-column-layout-in-the-manuscript.md) によって `ColumnSwitch` が `PageControl` に追加され、連続しうるブロック命令の種類が増えている。
本 ADR は、既存の個別規則（[root ADR 0030](0030-manual-page-break-control.md)、[root ADR 0046](0046-blank-line-command.md)、[root ADR 0261](0261-keep-options-of-paragraph-styles.md)、[root ADR 0345](0345-revise-unitless-zero-in-length-fields.md)）と整合する、一般的な AST から IR への変換規則、分類、および衝突判定を定める。

## 調査した事項

最新 `main`（`90c4c2ad4`）で次の事実を直接確認した。

- `modules/golem-eval/src/Golem/Eval/File/Block.hs:1639-1640` の `isBreakCommand` は、`page-break`、`column-break`、`no-page-break`、`need-lines`、`page-lines`、`columns`、`blank-line`、`separator` の 8 命令を、属性のまとまりから先に抜く対象として列挙している。
- 同 `Block.hs:1365-1367` は `attributedWith` の中で `isBreakCommand isBuiltin` に一致する命令を `outside` から先に抜き、評価したブロック列を対象ブロックの前に並べる。
- 同 `Block.hs:2350-2352` は、本文段落のみを許す文脈で同じ `isBreakCommand` を検出してエラーを出し、取り除いている。
- `modules/golem-doc/src/Golem/Doc/IR.hs:194-200` は、これらの命令に対応する IR ブロックとして `ForcedBreak !BreakKind`、`PageControl !PageControl`、`BlankLines !Int64`、および `Separator !Text` を定義する。
- 同 `IR.hs:390-396` の `PageControl` は `NoBreak`、`NoBreakLines !Natural`、`NeedLines !Int`、`AdjustLines !Int`、および `ColumnSwitch !(Maybe Text)` の 5 バリアントを持ち、`keepsPageBreak` は `NoBreak` と正の `NoBreakLines` だけを真とする。
- `modules/golem-assemble/src/Golem/Assemble.hs:837-871` の `ineffectiveBlankLines` は、ファイルをまたいで平坦化したブロック列上で `soft`（`PageControl` と `BlankLines`）と `quiet`（`ForcedBreak` と `soft`）を定義し、`G04009`（末尾の無効な行アキ）と `G04010`（改ページ直前の無効な行アキ）を判定している。
- [root ADR 0030](0030-manual-page-break-control.md) は `@no-page-break` と改ページの隣接を `G02072` としてエラーにし、`@need-lines` と `@page-lines` が間にあっても同一位置とみなすと定めている。
- [root ADR 0046](0046-blank-line-command.md) は `@blank-line` の連続を `G02094` の notice にし、ファイル境界をまたいで `G04009` と `G04010` を判定している。
- [root ADR 0345](0345-revise-unitless-zero-in-length-fields.md) と `modules/golem-eval/src/Golem/Eval/File/Block.hs:127, 2055-2101` の `collapseBlankLines` は、ファイル内の連続する `@blank-line`（間の `PageControl` は連続を切らない）を最初の正の指定の位置で 1 つの `BlankLines` に統合し、2 つ目以降の正の指定に `G02094`、オーバーフロー時に `G02091`、合計が 0 のときは IR ノードを省いて `G02254` を出している。
- `Block.hs:2115-2131` の `conflictingBreaks` は、現在 `NoBreakLines 0`、`NeedLines`、`AdjustLines` のみを `soft` 扱いしており、`ColumnSwitch`、`BlankLines`、およびほかの `keepsPageBreak` が真の `PageControl` を透過対象に含めていない。
- [root ADR 0046](0046-blank-line-command.md) は [root ADR 0047](0047-blank-line-limit.md) 参照の `blankLinesOverPage`（`G04011`、`Assemble.hs:798-826`）によって、ページ行数以上の連続 `BlankLines` も削除している。
- `Assemble.hs:847-851` は、本の末尾かつ後ろに `ForcedBreak` がある `BlankLines` に対して `G04009` と `G04010` の両方を出力している。

## 実装すること

### 1. 制御ブロック命令の 4 区分

ほかのブロックを挟まずに連続しうるレイアウト制御命令を、AST から IR への変換規則において次の 4 区分に分類する。

| 区分 | 対象命令 | IR ノード | 意味上の役割 |
| --- | --- | --- | --- |
| 強制改め（`HardBreak`） | `@page-break`、`@column-break` | `ForcedBreak` | 次の内容の開始位置を強制的に改める |
| 改め制約と段変更（`SoftControl`） | `@no-page-break`、`@need-lines`、`@page-lines`、`@columns` | `PageControl` | 改ページ禁止、空き行数要求、段行数調整、段組み切り替えを行う |
| 垂直空き（`VerticalGap`） | `@blank-line` | `BlankLines` | 次の内容の前に行アキを入れる |
| 内容区切り（`VisibleBarrier`） | `@separator` | `Separator` | 描画される区切り要素であり、連続の境界を断つ |

`Separator` は `isBreakCommand` に含まれるため属性のまとまりから抜かれるが、実際の出力に内容を持つため、連続する制御命令の透過対象（`soft` や `quiet`）には含めない。
段落スタイルの `keep-with-next` や `page-break`（[root ADR 0261](0261-keep-options-of-paragraph-styles.md)）は AST の連続ブロック命令ではなく組版時に `Flow`（`FKeepNext`、`FStart`）へ展開されるため、本規則の AST から IR 変換には混入させない。

### 2. 属性まとまりからの抽出と出現順保存の一般規則

`attributedWith`（`Block.hs:1365-1367`）が属性のまとまりから `HardBreak`、`SoftControl`、`VerticalGap`、および `VisibleBarrier` を抜く際は、原稿に書いた相対順序を一切並べ替えずに保持する。
属性コマンド（`@label`、`@toc-title`、`@number`、`@nonumber`、`@notoc`、`@caption`、`@column-widths`）は、抽出した命令を飛び越えて対象ブロックに付着する。

AST から IR への変換段階では、`HardBreak` と `SoftControl` を統合や削除せず、1 命令につき 1 つの IR ノードを出現順に生成する。
この非破壊原則により、diagnostic の正確な位置情報、フィルタプラグインによる観察、および `golem inspect --as ir` での透明性を保つ。
`VerticalGap`（`@blank-line`）については、[root ADR 0345](0345-revise-unitless-zero-in-length-fields.md) の `collapseBlankLines` に従い、ファイル内で `SoftControl` をまたいで連続する `@blank-line` を多倍長整数で加算し、合計が正なら最初の正の指定の位置に 1 つの `BlankLines` を置く（`SoftControl` の相対順序は保持し、合計が 0 なら `BlankLines` を出さずに `G02254` を出す）。
`@need-lines` の最大値と `@page-lines` の加算は、評価ではなくレイアウトの責務とする。

### 3. 連続列に対する一般 diagnostic 規則（評価段と組み立て段の役割分担）

連続するブロック命令の組（間に `SoftControl` と `VerticalGap` しか挟まらないものを「同一境界の連続列」と呼ぶ）に対する規則を、次の 2 段階に整理してすべての組み合わせを全域で定義する。

1. **評価段（`golem-eval`、単一ファイル内）**:
   - `VerticalGap`（`BlankLines`）の連続列を [root ADR 0345](0345-revise-unitless-zero-in-length-fields.md) に従って `collapseBlankLines` で畳み込み、正の指定が同一境界に 2 つ以上現れた場合は 2 つ目以降の正の指定に `G02094`（notice）を出す。合計が 0 のときは IR ノードを省いて `G02254`（info）、合計が `Int64` の範囲を超えるときは超過した引数に `G02091`（エラー）を出してその連続の `BlankLines` を省く。
   - `SoftControl` のうち `keepsPageBreak` が真のもの（`NoBreak`、`NoBreakLines n`）と `HardBreak`（`ForcedBreak`）が同一境界に現れた場合、`G02072`（エラー）を出す。この判定では `RoleSoftControl`（`NeedLines`、`AdjustLines`、`ColumnSwitch`、`NoBreakLines 0`、およびほかの `keepsPageBreak`）と `RoleVerticalGap`（`BlankLines`）を透過対象に含める。
   - そのほかの同一境界の組み合わせ（`NeedLines` の連続、`AdjustLines` の連続、`ColumnSwitch` との組み合わせ、`HardBreak` 同士の連続）はエラーにせず、出現順のまま IR に残す。
2. **組み立て段（`golem-assemble`、ファイル境界横断）**:
   - `VisibleBarrier`（`Separator`）を境界として、ファイル横断で同一境界の連続列を走査する。
   - 本の末尾（後ろに `HardBreak`、`SoftControl`、`VerticalGap` しか無い位置）の `VerticalGap` を削除し、`G04009`（notice）を出す。
   - 後ろに `HardBreak` が続く同一境界の `VerticalGap` を削除し、`G04010`（警告）を出す。本の末尾かつ後ろに `HardBreak` がある場合は、`Assemble.hs:847-851` の現行挙動どおり `G04009` と `G04010` の両方を出す。
   - 残った `VerticalGap` の連続和がページ行数以上のとき、各 `VerticalGap` を削除し、`G04011` を出す。
   - ファイルをまたぐ `keepsPageBreak` と `HardBreak` の衝突は評価段では見えないため、既存の [root ADR 0030](0030-manual-page-break-control.md) の方針に従い、改ページ時の未達警告（`G07037`）として扱う。

### 4. `SoftControl` 同士の適用優先順位の明文化

同一境界に複数の `SoftControl` が現れた場合、レイアウト側が IR の順序を解釈する優先規則を次のとおり固定する。

1. `HardBreak`（`ForcedBreak`）が存在すれば、先に改ページまたは改段を適用する。
2. `ColumnSwitch` は、その後の段組み設定として適用する。
3. `AdjustLines` は、適用先となる現在の段に対してすべて加算する。
4. `NeedLines` は、連続する中の最大値を用いて判定する。
5. `NoBreak` と `NoBreakLines` が複数ある場合は、大きい要求量（`NoBreak` は既存の既定値、正の `NoBreakLines n` は `n`）を採用する。
6. `VerticalGap` は、`HardBreak`、`NeedLines`、`AdjustLines` の後にまとめて次のブロックの前に置く。

この順序は既存の [root ADR 0030](0030-manual-page-break-control.md) および [root ADR 0046](0046-blank-line-command.md) の個別挙動と一致する。
したがって、`@blank-line`、`@need-lines`、`@page-lines`、`@page-break`、`@column-break`、`@no-page-break`、`@columns` のどの順列を書いても未定義の変換が残らない。

### 5. 表の網羅テストと文書化

4 区分のうち 2 つおよび 3 つを並べた全組み合わせ表を作成し、`docs/specifications.md` に一般規則として記載する。
また、`G02072`、`G02094`、`G04009`、`G04010`、`G04011` が同じ「同一境界の連続列」の定義を共有していることを、`Golem.Eval.File.Block` と `Golem.Assemble` の共通 helper コメントおよび仕様書に明記する。

## 実装しないこと

- [root ADR 0345](0345-revise-unitless-zero-in-length-fields.md) が定める `collapseBlankLines` の統合挙動と `G02254` を変更すること（単一ファイル内の連続 `@blank-line` の合算と合計 0 の省略を維持するため）。
- `HardBreak` や `SoftControl` を評価段で統合または削除すること（個々の `SrcSpan`、diagnostic の位置、プラグインの観察可能性を保つため）。
- `Separator` を `SoftControl` や `VerticalGap` の透過対象に含めること（`@separator` は視覚的な内容を持つブロックであるため）。
- 既存の diagnostic コード番号（`G02072`、`G02091`、`G02094`、`G02254`、`G04009`、`G04010`、`G04011`、`G07037`、`G07047`）の変更。
- `golem-doc.cddl` や `abiVersion` の変更（既存の `ForcedBreak`、`PageControl`、`BlankLines`、`Separator` のみを対象とするため）。
- `golem fmt` による連続命令の自動統合または並べ替え。

## 型とデータ構造

評価段と組み立て段で共有する連続列の分類は、新しい IR 型を追加せず、既存の `BlockBody` に対する全域述語で定義する。

```haskell
-- | 同一境界の連続列におけるブロックの区分
data StackRole
  = RoleHardBreak      -- ^ ForcedBreak
  | RoleSoftControl    -- ^ PageControl (NoBreak, NoBreakLines, NeedLines, AdjustLines, ColumnSwitch)
  | RoleVerticalGap    -- ^ BlankLines
  | RoleBarrier        -- ^ Separator およびその他の本文ブロック
  deriving stock (Eq, Show)

stackRole :: BlockBody -> StackRole
stackRole = \case
  ForcedBreak _ -> RoleHardBreak
  PageControl _ -> RoleSoftControl
  BlankLines _ -> RoleVerticalGap
  _ -> RoleBarrier
```

`RoleSoftControl` のうち `keepsPageBreak` が真の要素のみが `RoleHardBreak` と衝突し、`G02072`（単一ファイル内）または `G07037`（ファイル横断または実行時未達）を生じる。
`golem-eval` の `collapseBlankLines` と `conflictingBreaks`、および `golem-assemble` の `blankLinesOverPage` と `ineffectiveBlankLines` は、いずれもこの `stackRole` を共有して同一境界の連続列を判定する。

## 不変条件

- I1: 属性まとまりの中に書かれた `HardBreak`、`SoftControl`、`VerticalGap`、および `Separator` は、出現順を保ったまま対象ブロックの前に置かれ、`HardBreak`、`SoftControl`、`Separator` は 1 命令につき 1 つの IR ノードが生成される。`VerticalGap`（`@blank-line`）は [root ADR 0345](0345-revise-unitless-zero-in-length-fields.md) に従い、同一境界の連続列で合算され、正の合計なら最初の正の指定の位置に 1 つの `BlankLines` ノードが生成され、合計が 0 なら `G02254` を出して省かれる。
- I2: 同一境界の連続列に `keepsPageBreak` が真の `PageControl` と `ForcedBreak` が両方含まれる場合、単一ファイル内では必ず `G02072` が出力され、間に `NeedLines`、`AdjustLines`、`ColumnSwitch`、`NoBreakLines 0`、ほかの `keepsPageBreak`、`BlankLines` が挟まっていても変わらない。
- I3: 同一境界の連続列に正の `BlankLines` が 2 つ以上含まれる場合、単一ファイル内では 2 つ目以降の正の指定のそれぞれに `G02094` が出力され、間に `PageControl` が挟まっていても変わらない。
- I4: `Separator` または本文ブロックを間に挟む 2 つの制御命令は同一境界に属さず、`G02072`、`G02094`、`G04010` のいずれの対象にもならない。
- I5: 組み立て段でファイル境界を横断する同一境界の連続列について、`BlankLines` の後に `ForcedBreak` があれば `G04010` で削除され、本末であれば `G04009` で削除され（両方当てはまれば両方出る）、残る和がページ行数以上なら `G04011` で削除される。
- I6: 4 区分のうち `HardBreak`、`SoftControl`、`VerticalGap` の任意の長さ 1〜3 の順列について、AST から IR への変換関数は例外なく決定的な IR 列と diagnostic 列を返す。
- I7: 既存の [root ADR 0030](0030-manual-page-break-control.md)、[root ADR 0046](0046-blank-line-command.md)、[root ADR 0261](0261-keep-options-of-paragraph-styles.md)、[root ADR 0345](0345-revise-unitless-zero-in-length-fields.md) の全テスト入力で、IR と出力バイト列が変わらない（`conflictingBreaks` の `G02072` 透過拡張により新規に diagnostic 対象となる入力を除く）。

| 入力 | 期待 | 不変条件 |
| --- | --- | --- |
| 空の連続列（通常の段落同士） | 制御 IR ノードなし、diagnostic なし | I1, I6 |
| `@page-break` のみの 1 命令 | `[ForcedBreak BreakPage]` | I1, I6 |
| `@no-page-break`、`@need-lines 3`、`@page-break` | `G02072` が 1 件出る | I2 |
| `@no-page-break`、`@columns 2`、`@page-break` | `G02072` が 1 件出る | I2 |
| `@no-page-break`、`@blank-line`、`@page-break` | `G02072` が 1 件出る | I2 |
| `@blank-line`、`@page-lines +1`、`@blank-line 2` | 2 つ目の `@blank-line` に `G02094`、IR は `[BlankLines 3, PageControl (AdjustLines 1)]` | I1, I3 |
| `@blank-line`、`@separator rule`、`@page-break` | 同一境界が断たれるため `G04010` は出ない | I4 |
| ファイル 1 末尾 `@blank-line`、ファイル 2 先頭 `@column-break` | `G04010` が出て `@blank-line` が削除される | I5 |
| `@columns 2`、`@need-lines 5`、`@page-lines +1` の並び | 出現順の 3 つの `PageControl` が生成され、diagnostic なし | I1, I6 |
| 本末の `@blank-line`、`@no-page-break`、`@page-break` | `@blank-line` に `G04009` および `G04010` が出て削除される | I5 |

## 受けいれ条件

- A1: `HardBreak`、`SoftControl`（5 バリアント）、`VerticalGap` の全組み合わせ（長さ 1〜3）に対する網羅テストが追加され、CI で通過する。
- A2: `docs/specifications.md` に連続ブロック命令の 4 区分と一般変換規則、および評価段と組み立て段の役割分担表が追記される。
- A3: [root ADR 0030](0030-manual-page-break-control.md)、[root ADR 0046](0046-blank-line-command.md)、[root ADR 0261](0261-keep-options-of-paragraph-styles.md)、[root ADR 0345](0345-revise-unitless-zero-in-length-fields.md) の既存テストおよび golden 出力がすべて維持される。

## テスト設計

- `root ADR 0740 I1, I6: stacked control commands keep order and convert totally`: `golem-eval` で `HardBreak`、`SoftControl` の代表、`VerticalGap`、`Separator` の長さ 1〜3 の順列を列挙し、クラッシュせず `HardBreak`/`SoftControl`/`Separator` が出現順どおりに保たれ、`VerticalGap` が [root ADR 0345](0345-revise-unitless-zero-in-length-fields.md) のとおり合算されることを確認する。
- `root ADR 0740 I2: keepsPageBreak and ForcedBreak on one boundary emit G02072`: `NoBreak` および `NoBreakLines` と `ForcedBreak` の全組み合わせ（間に `NeedLines`、`AdjustLines`、`ColumnSwitch`、`NoBreakLines 0`、`BlankLines` を挟む例を含む）を `golem-eval` で検査する。
- `root ADR 0740 I3: repeated BlankLines on one boundary emit G02094`: 間に `PageControl` を挟むケースを含めて `golem-eval` で検査する。
- `root ADR 0740 I4: Separator breaks a stacked control boundary`: `@blank-line`、`@separator`、`@page-break` および `@no-page-break`、`@separator`、`@page-break` で誤って衝突 diagnostic が出ないことを `golem-eval` と `golem-assemble` で検査する。
- `root ADR 0740 I5: cross-file boundaries apply G04009, G04010, and G04011`: `golem-assemble` でファイル境界越しの各組み合わせを検査する。
- `root ADR 0740 I7: existing 0030, 0046, 0261, and 0345 tests remain unchanged`: 既存スイートと golden 一致で確認する。

## トレードオフ

評価段で連続する `NeedLines`、`AdjustLines`、`HardBreak` を統合せずに IR に残すため、極端に命令を重ねた原稿では IR の要素数が命令数に比例して増える。
しかし、その代わりに各命令の `SrcSpan` が失われず、プラグインフィルタが元の記述を観測でき、diagnostic の正確な行番号報告が保たれる。
一方、`BlankLines` については [root ADR 0345](0345-revise-unitless-zero-in-length-fields.md) の合算規則を維持するため評価段で 1 ノードに畳み込むが、2 つ目以降の正の指定への `G02094`、オーバーフロー時の `G02091`、合計 0 時の `G02254` はそれぞれの位置で報告する。

また、単一ファイル内の `NoBreak` と `ForcedBreak` の衝突は `G02072` エラーにする一方、ファイル境界をまたぐ同種の衝突は `G07037` 警告のままとする。
これは [root ADR 0030](0030-manual-page-break-control.md) との互換性を保つ判断であり、ファイル単位の独立評価の境界を維持するための制約である。

## 参考文献

- [docs/roadmap.md](../roadmap.md)（「IR、ABI、レイアウトエンジンの基盤」）
- [root ADR 0030](0030-manual-page-break-control.md)（改ページの手での制御）
- [root ADR 0046](0046-blank-line-command.md)（`@blank-line` で段落のあいだに行アキを入れる）
- [root ADR 0261](0261-keep-options-of-paragraph-styles.md)（段落スタイルの分割禁止と連動）
- [root ADR 0345](0345-revise-unitless-zero-in-length-fields.md)（長さを取る欄で単位のないゼロを受け付ける）
- [root ADR 0717](0717-switch-the-column-layout-in-the-manuscript.md)（原稿の途中で段組みを切り替える）
- `modules/golem-eval/src/Golem/Eval/File/Block.hs`、`modules/golem-doc/src/Golem/Doc/IR.hs`、`modules/golem-assemble/src/Golem/Assemble.hs`（コミット `90c4c2ad4`）
