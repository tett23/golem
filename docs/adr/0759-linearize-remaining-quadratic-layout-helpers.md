# ADR 0759: 残存するレイアウト補助関数の二乗計算を線形化し、長い段落の予算追加方針を定める

Status: proposed

## 文脈

[root ADR 0741](0741-eliminate-quadratic-layout-and-arguments-regression.md) では、`Paginate` 内の 3 つの二乗計算を解消したが、長い単一段落における `pdf.prepare` の二乗増加は解消しきれなかった。
[ベンチマーク記録](../benchmarks/2026-12-19-paginate-and-arguments-perf.md) では、[root ADR 0617](0617-join-neighbouring-texts-in-one-pass.md) 形式の 1024 文字 × `n` 行の単一段落で、`n=25` から `n=50` に増やすと `pdf.prepare` が `0.845s` から `3.277s`（約 3.9 倍）、最大常駐メモリが `1,453 MB` から `3,857 MB` へ増加している。
[2026-12-19 の残存二乗調査](../research/2026-12-19-remaining-quadratic-long-paragraph.md) と [2026-12-20 のホットスポット調査](../research/2026-12-20-typesetting-hotspot-analysis.md) は、この残存候補として `Golem.Layout.Japanese` の 6 箇所と `golem-typeset` の 2 箇所を挙げている。

したがって、本 ADR は、これら 8 箇所を `main`（`cef6d5e62`）の実コードと照合して計算量の実態を分類し、出力の完全一致を保ったまま線形化する方針を定める。
あわせて、`docs/budgets.md` に長い段落の時間上限を追加するための計測条件と判断基準を定める。

## 調査した事項

`main`（`cef6d5e62`）で、両調査が挙げた 8 箇所の実コード、型シグネチャ、および公開範囲を直接確認した。

- `modules/golem-layout/src/Golem/Layout/Japanese.hs:533-552` の `composeInlinesTree :: ComposeEnv -> [Inline] -> ([Item], [Anchor], [InlineNode])` は、540 行の `foldl' emit ([], [], IntSet.empty, [])` 内で `length acc`（541、544、550 行）、`acc <> new`（544、552 行）、`bounds <> [...]`（544 行）を毎 piece 呼んでいる。
  `anchors` だけは 541 行で `(length acc, f) : as` として逆順蓄積され、586 行で `reverse anchors` される。
  したがって、piece 数 $P$ に対して $O(P^2)$ の時間と割当が発生する。
- `modules/golem-layout/src/Golem/Layout/Japanese.hs:715-720` の `place`（`fitItemsWith` 内の局所関数）は、`Right a` のたびに `d <> [a]`（718 行）および `lead <> [a]`（719 行）を実行する。
  `Left g` のときは `(lead <> g) : acc`（716 行）である。
  したがって、`Right`（カーニングボックスや非単語グルー）の連続数 $K$ に対して $O(K^2)$ になる。
- `modules/golem-layout/src/Golem/Layout/Japanese.hs:1109-1148` の `rubySegments` と `rubyBase`（`walk` 内の局所関数）は、どちらも `foldl'` で末尾連結を繰り返す。
  `rubySegments` の 1118 行は `ns <> [NodeElem RoleRuby ..., after]` と `ps <> map assign segPieces` を実行し、`rubyBase` の 1132、1138、1148 行は `nodes <> nested`、`owners <> inners`、`nodes <> [content, NodeLeaf (unused + 1)]`、`owners <> replicate (length chars) ...` を実行する。
  したがって、ルビの連なりや入れ子の要素数 $R$ に対して $O(R^2)$ になり得る。
- `modules/golem-layout/src/Golem/Layout/Japanese.hs:1213-1238` の `trailingSpaces :: IntSet.IntSet -> [Item] -> IntSet.IntSet` は、1217 行の `ends = [k | (k, _) <- indexed, isLineEnd (drop k its)] <> [length its]` が各要素で `drop k its` を再走査する。
  さらに、1220 行の `before e` が各終端 `e` ごとに `takeWhile (not . stops . snd) (reverse (take e indexed))` を実行するため、強制改行の個数を $M$、項目数を $N$ とすると $O(N^2 + M \cdot N)$ になる。
- `modules/golem-layout/src/Golem/Layout/Japanese.hs:1595-1631` の `locatorItems :: ComposeEnv -> Bool -> Maybe Piece -> Maybe Piece -> Look -> Text -> Text -> Text -> Bool -> [(Int -> Int, Piece)] -> ([Item], [(Int, Int)])` は、1624-1631 行の `foldl' emit ([], [])` 内で `length acc`（1627 行）、`acc <> map restore new`（1631 行）、`coordinates <> positions`（1631 行）を実行する。
  したがって、locator 内の piece 数 $L$ に対して $O(L^2)$ になる。
- `modules/golem-layout/src/Golem/Layout/Japanese.hs:2659-2668` の `markLabelBox :: ComposeEnv -> NoteChannel -> Int -> [Item] -> [Item]` は、2661 行で `ixs` を集め、2663 行で `splitAt i0 items`、2665 行で `before <> [Box ...] <> drop (maximum ixs + 1) items` を実行する。
  この関数はループ内での末尾連結ではなく単発の呼び出しであるため、漸近的には段落長 $N$ に対して $O(N)$ であるが、同じ `items` と昇順の `ixs` を複数回走査している。
- `modules/golem-typeset/src/Golem/Typeset/Flow/Heads.hs:149-157` の `Paragraphs` はモジュール非公開の `newtype Paragraphs = Paragraphs [[Inline]]` であり、154 行の `Semigroup` 実装が `Paragraphs (init a <> [last a <> b] <> bs)` を行う。
  呼び出し元は同ファイルの `numberedParagraphs`（169 行）のみである。
  左結合で連結が重なると、段落数 $K$ と段落内インライン数 $M$ の双方で二乗になる。
- `modules/golem-typeset/src/Golem/Typeset/Flow/Types.hs:603-609` の `ceScriptGlyphs` は、608 行で `glyphs s c /= glyphs s {shExtra = normalTexts (shExtra s <> [feature])} c` を各文字 `c` に対して実行する。
  `modules/golem-typeset/src/Golem/Typeset/Fonts.hs:991-995` および `modules/golem-project/src/Golem/Project/Feature.hs:47-50` で、`normalTexts` は各タグの最後の値を採用する仕様であることを確認した。
  そのため、`shExtra s <> [feature]` を `feature : shExtra s` に単純置換すると、`shExtra s` に `-subs` や `sups=0` が既に含まれる場合に結果が変わる。
- 依存関係として、`modules/golem-layout/golem-layout.cabal:73` と `modules/golem-typeset/golem-typeset.cabal:71` はともに `containers >=0.6 && <0.8` を既に持つため、追加パッケージは不要である。
- 既存予算として、`docs/budgets.md:21-25` は列挙範囲最大、列挙範囲和、Actions キャッシュ合計、プルリクエストの CI 時間、テストの skip の 5 項目を持ち、長い段落の時間上限はまだ持っていない。
- なお、`2026-12-20` の調査（`80eaf715b` 基準）における `manual` の `sample` では、`Golem.Layout.Japanese` の割合は 0.1% 未満であった（匿名クロージャへインライン化された分を除く）。
  また、上記 8 箇所を修正した後に 1024 文字 × `n` 行の二乗増加が解消するか、別箇所（たとえば `composeInlinesTree` の 580 行 `lookup i positions` など）が残るかは未確認である。

## 実装すること

### 1. `composeInlinesTree` と `locatorItems` の長さ保持および逆順蓄積

`Japanese.hs:540-552` の `composeInlinesTree` では、累算器に現在の項目数 `!len` を持たせ、`items` と `locatorBounds` を逆順蓄積（`revAppend`）へ変更する。
541、544、550 行の `length acc` を `len` に置換し、`foldl'` 終了時に `items` と `locatorBounds` を一度だけ `reverse` する。
`locatorItems`（1624-1631 行）も同様に `!len`、`revItems`、`revCoords` を持ち回り、終了時に `items` と `coordinates` を一度だけ `reverse` する。

### 2. `place` の逆順グループ蓄積

`Japanese.hs:715-720` の `place` では、`acc` 内の各グループと `lead` を逆順リストとして保持する。
`Right a` は `a : d` および `a : revLead` として $O(1)$ で追加し、`Left g` は `(reverse g <> revLead) : acc` として `revLead` を空に戻す。
終了時に `reverse (map reverse finalAcc)` で正順へ戻す。

### 3. `rubySegments` と `rubyBase` の末尾連結除去

`Japanese.hs:1109-1124` の `rubySegments` では、`ns` と `ps` を逆順蓄積し、`foldl'` 終了時に一度だけ `reverse` する。
`rubyBase`（1126-1148 行）では、再帰で入れ子になる `nodes` と `owners` を差分リスト（`[InlineNode] -> [InlineNode]` および `[(Int, Maybe LinkTarget)] -> [(Int, Maybe LinkTarget)]`）または逆順累算器の受け渡しへ変更し、二重反転と末尾連結をなくす。

### 4. `trailingSpaces` の単一走査化

`Japanese.hs:1213-1238` の `trailingSpaces` は、`drop k its` と `reverse (take e indexed)` を廃止し、`tails its` と添字 `k` を組み合わせた単一の前方走査へ置換する。
直前の `stops` 要素以降に現れた `(k, x)` を逆順リスト `revRun` に蓄積し、各位置 `k` の要素を `revRun` に入れる前に `isLineEnd` を判定して、成り立つ場合は `revRun` から該当添字を `IntSet` に登録する。
リスト終端でも同様に `revRun` から該当添字を登録し、`stops x` を通過した時点で `revRun` を空へ戻す。

### 5. `markLabelBox` の単一走査化

`Japanese.hs:2659-2668` の `markLabelBox` は、漸近的には $O(N)$ だが、複数回の走査を 1 回へまとめる。
先頭から走査して最初のラベルの `BoxContent`、末尾ラベル直後の残りリスト、および最初のラベルより前の逆順リストを取得し、`markItem` の結果を挟んで正順へ戻す。
ラベル要素が存在しない場合は、入力 `items` をそのまま返す。

### 6. `Paragraphs` の `Semigroup` 結合の線形化

`Flow/Heads.hs:149-157` の非公開型 `Paragraphs` は、左結合での `init`、`last`、および末尾連結をなくす表現へ変更する。
具体的には、先頭段落の差分リスト（`[Inline] -> [Inline]`）、中間段落列の差分リスト（`[[Inline]] -> [[Inline]]`）、さらに末尾段落の差分リストを持つ内部表現を用い、`<>` の結合を $O(1)$ で行い、`numberedParagraphs` の出口で一度だけ `[[Inline]]` へ戻す。
あるいは、`Data.Sequence.Seq` とインライン列の差分リストを用いる場合は、中間段落列の結合は $O(\log(\min(K_1, K_2)))$ になる。

### 7. `ceScriptGlyphs` での意味を保った `feature` 追加

`Flow/Types.hs:603-609` の `ceScriptGlyphs` では、`normalTexts` の「後勝ち」仕様を壊さないことを最優先とする。
`feature : shExtra s` への単純置換は禁止し、同じタグ（`subs` または `sups`）の既存要素を除いたリストに対して `normalTexts` と等価な順序で `feature` を末尾へ置くか、同じ `shExtra s` に対する結果を再利用する。
`ceScriptGlyphs` は通常 `shExtra` が短い経路であるため、実装の変更が複雑になる場合は既存挙動の維持を優先して最小限の整理にとどめる。

### 8. 長い段落の時間上限を `docs/budgets.md` へ追加する方針

本 ADR では `docs/budgets.md` を直接変更しない。
項目 1〜7 の実装完了後に、[root ADR 0617](0617-join-neighbouring-texts-in-one-pass.md) と同じ 1024 文字 × `n` 行（`n=25, 50, 100`）の単一段落について、`golem build --target pdf --timings` と `+RTS -T -s` の結果を `docs/benchmarks/` に新規記録する。
次の判定関門に従って、後続 ADR で予算追加を判断する。

- `n=50` から `n=100` の `pdf.prepare` 時間比と最大常駐メモリ比が、ともに 2.5 倍以下であることを確認できた場合、`docs/budgets.md` へ長い段落の時間上限（計測スクリプトと上限値）を追加する後続 ADR を起案する。
- いずれかの比が 2.5 倍を超える場合は、残存する二乗箇所を `docs/research/` に記録し、予算追加を見送る（`docs/roadmap.md` の項目も残す）。

## 実装しないこと

- 改ページ結果、禁則、ルビ配置、注番号ラベル、行末空白削除、タイトル書式、および OpenType feature 選択の振る舞いは変更しない。
- `composeInlinesTree` の 580 行（`lookup i positions`）など、今回挙げられた 8 箇所の外にある候補は、本 ADR の実装範囲に含めない。
  実装後の `n=25, 50, 100` 再計測で二乗が残った場合にのみ、別調査として切り出す。
- `docs/budgets.md` の既存予算値の変更や、再計測前の新規予算追加は行わない。
- `manual` の匿名クロージャや `math-stats` の `target.self` の調査は扱わない（[root ADR 0760](0760-profile-manual-closures-and-math-target-self.md) 提案で扱う）。

## アルゴリズム変更の要点

変更前後の計算量と出力不変性を次の表にまとめる。

| 対象 | 変更前 | 変更後 | 出力の不変性 |
| --- | --- | --- | --- |
| `composeInlinesTree`（`Japanese.hs:540-552`） | $O(P^2)$ 時間と割当 | $O(P)$ 時間と割当 | `items`、`anchors`、`codeSpaces`、`locatorBounds` が一致 |
| `place`（`Japanese.hs:715-720`） | `Right` 連続数 $K$ に対し $O(K^2)$ | $O(T)$（トークン総数） | 返却する grapheme 群の順序が一致 |
| `rubySegments`、`rubyBase`（`Japanese.hs:1109-1148`） | $O(R^2)$ 時間と割当 | $O(R)$ 時間と割当 | `LeafState`、`[InlineNode]`、`owners`、割り当て済み piece が一致 |
| `trailingSpaces`（`Japanese.hs:1213-1238`） | $O(N^2 + M \cdot N)$ | $O(N)$ 時間、作業領域は最大 run 長 | 返却する `IntSet` が全入力で一致 |
| `locatorItems`（`Japanese.hs:1624-1631`） | $O(L^2)$ 時間と割当 | $O(L)$ 時間と割当 | `items`、`boxes` の要素と順序が一致 |
| `markLabelBox`（`Japanese.hs:2659-2668`） | 複数回走査の $O(N)$ | 単一走査の $O(N)$ | 返却する `[Item]` が一致 |
| `Paragraphs` `Semigroup`（`Flow/Heads.hs:154`） | 左結合で $O(K^2 + M^2)$ | 連結が $O(1)$、展開が $O(K + M)$ | 展開した `[[Inline]]` が一致 |
| `ceScriptGlyphs`（`Flow/Types.hs:608`） | `\|cs\| × \|shExtra\|` | 後勝ち規則を維持したまま重複正規化を抑制 | `shExtra` の最終 feature 列が一致 |

## 不変条件

- I1: `composeInlinesTree` と `locatorItems` は、すべての入力で変更前と同じ `items`、`anchors`、`locatorBounds`、および `boxes` を返す。
- I2: `fitItemsWith`（内部の `place`）は、すべての入力で変更前と同じ配置結果と写像関数を返す。
- I3: `rubySegments` と `rubyBase` を通る `composeInlinesTree` の結果は、すべてのルビ入力（単独、連なり、入れ子装飾、参照付き親字）で変更前と一致する。
- I4: `trailingSpaces` は、すべての `(codeSpaces, items)` に対して変更前の定義と等しい `IntSet` を返す。
- I5: `markLabelBox` は、すべての入力で変更前と同じ `[Item]` を返す。
- I6: `Paragraphs` の `Semigroup` 結合を任意の括弧付けで展開した結果は、変更前の定義と一致し、`Monoid` の単位元則と結合則を満たす。
- I7: `ceScriptGlyphs` は、`shExtra` に同一タグの否定または数値指定（`-subs`、`sups=0` 等）が含まれる場合でも、`normalTexts (shExtra s <> [feature])` と同じ結果を用いて判定する。
- I8: [root ADR 0617](0617-join-neighbouring-texts-in-one-pass.md) 形式の 1024 文字 × `n` 行単一段落で、`n=50` から `n=100` への `pdf.prepare` 時間比および最大常駐メモリ比が 2.5 倍以下である。

| 入力 | 期待 | 不変条件 |
| --- | --- | --- |
| 空のインライン列および空の locator | 空の項目列と空の境界表を返す | I1 |
| アンカー、スペース、`PLocator` が混在する複数 piece 列 | 各インデックスと順序が変更前と一致する | I1 |
| `Right` が連続する先頭位置、中間位置、末尾位置のトークン列 | グループ結合順序が変更前と一致する | I2 |
| `Left` の後に `Right` が無く終わるトークン列 | 余分な空グループを作らない | I2 |
| 単独ルビ、グループルビ、参照を含む入れ子ルビ親字 | `NodeElem` 構造、`owners`、`LeafState` が一致する | I3 |
| 空の項目列、強制改行なし、末尾が `lineEnd` の項目列 | 変更前の `trailingSpaces` と等しい `IntSet` を返す | I4 |
| `stops` がないまま複数の `isLineEnd` が並ぶ項目列 | 各 `isLineEnd` 前のスペースと `isKept` だけを返す | I4 |
| `codeSpaces` に強制改行直前のグルーや `lineEnd` 内の添字を含む入力 | 変更前と等しい `IntSet` を返す | I4 |
| ラベル要素なし、先頭ラベル、中間にラベル、連続ラベルの `items` | 変更前と一致する `[Item]` を返す | I5 |
| 空の `Paragraphs`、単一段落、左結合および右結合の複数段落列 | 変更前と等しい `[[Inline]]` を返す | I6 |
| `shExtra` に `"-subs"` または `"sups=0"` を含む `ceScriptGlyphs` 入力 | 末尾の `feature` が優先され変更前と同じ判定を返す | I7 |
| 1024 文字 × `n` 行（`n=25, 50, 100`）の単一段落 | `n=50→100` の時間比とメモリ比が 2.5 倍以下 | I8 |

## 受けいれ条件

- A1: `golem-layout`、`golem-typeset`、および `golem-driver` の既存テストと golden PDF テストが、出力差分ゼロで通過する。
- A2: 1024 文字 × `n` 行（`n=25, 50, 100`）の単一段落と `manual` PDF ビルドの `--timings` および `+RTS -T -s` を実装前後で計測し、`docs/benchmarks/` に新しい記録を保存する。
- A3: A2 の結果が I8 を満たすか否かに応じて、`docs/budgets.md` への予算追加 ADR を起案するか、残存候補を `docs/research/` に記録する。

## テスト設計

- `root ADR 0759 I1: composeInlinesTree and locatorItems match reference output`: アンカー、`PLocator`、コードスペースを含む入力で、変更前の参照結果と一致することを `golem-layout` テストで確認する。
- `root ADR 0759 I2: fitItemsWith place preserves grapheme grouping order`: 先頭、中間、および末尾に `Right` が連続するケースで `fitItemsWith` の結果と写像関数を検証する。
- `root ADR 0759 I3: rubySegments and rubyBase preserve nodes and owners`: 単独、連なり、参照付き入れ子親字のルビで構造と leaf 番号の一致を検証する。
- `root ADR 0759 I4: trailingSpaces single pass matches reference definition`: 変更前の `trailingSpaces` をテスト内の参照関数として写し、空、強制改行の連続、末尾 `lineEnd`、`codeSpaces` の境界を含む入力で完全一致を検証する（製品コードに参照関数は置かない）。
- `root ADR 0759 I5: markLabelBox single pass matches reference output`: ラベルなし、先頭ラベル、中間ラベル、複数ラベルの境界ケースを検証する。
- `root ADR 0759 I6: Paragraphs semigroup matches reference and monoid laws`: `Flow/Heads.hs` の `numberedParagraphs` 経由で、空、単一段落、左結合、右結合の結果一致を検証する。
- `root ADR 0759 I7: ceScriptGlyphs preserves last-feature-wins semantics`: `shExtra` に `"-subs"` と `"sups=0"` を入れた条件で、`normalTexts (shExtra s <> [feature])` と同じ結果になることを検証する。
- `root ADR 0759 I8, A2`（手動ベンチマーク計測）: `root ADR 0617` と同じ 1024 文字 × `n` 行（`n=25, 50, 100`）の単一段落と `manual` を孤立環境で計測し、`docs/benchmarks/` に保存する。
- `root ADR 0759 A3`（文書確認）: `docs/benchmarks/` の記録に基づいて予算追加 ADR を起案するか、残存箇所を `docs/research/` に記録したことを確認する。

## トレードオフ

逆順蓄積と差分リストは、`Japanese.hs` 内の局所変数に「逆順」の前提を持ち込むため、将来の改修時に順序を誤るリスクが少し増える。
しかし、各関数の内部に閉じて出口で一度だけ反転するため、外部インタフェースと既存テストは一切変わらず、二乗計算を確実に排除できる。

また、`markLabelBox` と `ceScriptGlyphs` は厳密な二乗候補ではないが、両調査の一覧に含まれているため本 ADR で実態を明記したうえで扱いを決めた。
これにより、不要な複雑化や `normalTexts` の意味変化（`feature : shExtra s` による誤変換）を防げる。

さらに、`docs/budgets.md` への追加を本 ADR ではなく再計測後の後続 ADR に分けることで、未解消の二乗が残るまま不安定な上限値を CI に入れる事態を避けられる。

## 参考文献

- [docs/budgets.md](../budgets.md)
- [docs/roadmap.md](../roadmap.md)（「一つの長い段落のレイアウトの二乗」）
- [root ADR 0617](0617-join-neighbouring-texts-in-one-pass.md)（隣り合う地の文を一度に結ぶ）
- [root ADR 0741](0741-eliminate-quadratic-layout-and-arguments-regression.md)（改ページ DP と状態構築の二乗計算を解消し、arguments 回帰を改善する）
- [2026-12-19 の残存二乗調査](../research/2026-12-19-remaining-quadratic-long-paragraph.md)
- [2026-12-19 のベンチマーク記録](../benchmarks/2026-12-19-paginate-and-arguments-perf.md)
- [2026-12-20 のホットスポット調査](../research/2026-12-20-typesetting-hotspot-analysis.md)
- `modules/golem-layout/src/Golem/Layout/Japanese.hs`、`modules/golem-typeset/src/Golem/Typeset/Flow/Heads.hs`、`modules/golem-typeset/src/Golem/Typeset/Flow/Types.hs`、`modules/golem-typeset/src/Golem/Typeset/Fonts.hs`、`modules/golem-project/src/Golem/Project/Feature.hs`（`main` の `cef6d5e62`）
