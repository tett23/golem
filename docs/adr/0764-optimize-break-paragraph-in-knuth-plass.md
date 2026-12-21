# ADR 0764: Knuth-Plass 段落分割 `breakParagraph` の重複走査と `step` 割当を削減する

Status: proposed

## 文脈

[2026-12-20 の GHC プロファイル調査](../research/2026-12-20-ghc-prof-manual-and-math-target-self.md) において、`Golem.Layout.KnuthPlass.breakParagraph` は `manual` の CPU 時間の **7.0%**、総割当の **3.1%** を占める上位 4 番目のホットスポットであった。
この関数は `breakAligned` 経由で 4,711 回（個別 6.7% 時間、2.9% 割当）、`layoutTable` 経由で 2,073 回（0.2% 時間、0.2% 割当）呼ばれており、`math-stats` でも 1.9% 時間と 1.9% 割当、`math-category` でも 1.2% 時間と 1.5% 割当を占めている。

すでに [root ADR 0728](0728-use-vector-in-knuth-plass.md) が `items` と累積和 `prefix` の `Map` を `Data.Vector.Vector` へ置き換えている。
しかし、現在の実装（`main` の `312e6ac32`）には、候補ペア評価ごとの重複線形走査と、毎ステップでの `Map` および中間リストの割当が残っている。

したがって、本 ADR は、改行位置とデメリッツおよびタイブレーク規則を一切変えずに、`breakParagraph` 内部に残る重複走査、ループ内再計算、および中間データ構造の割当を削減する。

## 調査した事項

`main` の `312e6ac32` で [KnuthPlass.hs](https://github.com/tett23/golem/blob/312e6ac32/modules/golem-layout/src/Golem/Layout/KnuthPlass.hs)（[436〜704 行](https://github.com/tett23/golem/blob/312e6ac32/modules/golem-layout/src/Golem/Layout/KnuthPlass.hs#L436-L704)）を確認した。
[golem-layout.cabal:73,83](https://github.com/tett23/golem/blob/312e6ac32/modules/golem-layout/golem-layout.cabal#L73-L83) は `containers >=0.6 && <0.8` と `vector >=0.13 && <0.14` を既に依存に含んでいるため、追加パッケージは不要である。

### [root ADR 0728](0728-use-vector-in-knuth-plass.md) による完了済みの項目

`breakParagraph`（[`KnuthPlass.hs:494-526`](https://github.com/tett23/golem/blob/312e6ac32/modules/golem-layout/src/Golem/Layout/KnuthPlass.hs#L494-L526)）では、以下の配列化がすでに導入済みである。

- `arr = V.fromList items`（517 行）および `n = V.length arr`（518 行）
- `at i = arr \`V.unsafeIndex\` i`（519 行）
- `prefix = V.scanl' add (Totals 0 0 0 0) arr`（521 行）および `sumsTo i = prefix \`V.unsafeIndex\` i`（526 行）

### 残存している主なコスト

`breakParagraph` のホット経路を読み解いた結果、以下の 5 箇所に不要な走査と割当が残っていることを確認した。

1. **`protrusionOf` と `edgesOf` による最大 4 回の重複線形走査**（[`KnuthPlass.hs:616-617, 651-666`](https://github.com/tett23/golem/blob/312e6ac32/modules/golem-layout/src/Golem/Layout/KnuthPlass.hs#L616-L617)）:
   `evaluate` は活性ノード `a` と候補位置 `b` の組ごとに、`protrusionOf s b`（616 行）と `edgesOf s b`（617 行）を呼ぶ。
   `pProtrusion ps` が真の場合、両関数がそれぞれ独立に `listToMaybe [c | j <- [s .. b - 1], Box _ c <- [at j]]`（654、664 行）と `listToMaybe [c | j <- [b - 1, b - 2 .. s], Box _ c <- [at j]]`（655、665 行）を実行し、区間 `[s, b)` を最大 4 回線形走査してリスト内包表記の枠を割り当てている。
   `pProtrusion ps` が偽の場合も `edgesOf`（663-666 行）は常に呼ばれるため、最低 2 回の線形走査が発生する。
   同じ `protrusionOf` と `edgesOf` は `mkLine`（687-688 行）からも呼ばれる。
2. **`after` の毎回の線形スキップ**（[`KnuthPlass.hs:537-544, 594, 610`](https://github.com/tett23/golem/blob/312e6ac32/modules/golem-layout/src/Golem/Layout/KnuthPlass.hs#L537-L544)）:
   `evaluate`（610 行）と `overflow`（594 行）が `after (nPos a)` を呼ぶたびに、`startsLine (at j)` が真になる位置まで `j + 1` を線形にスキップしている。
   `a` の位置に対する `after (nPos a)` の値は段落全体で不変であり、`arr` の後方 1 パスで事前計算できる。
3. **`step` での複数パス走査、`Eval` ボックス化、および `Map (Int, Fitness)` 構築**（[`KnuthPlass.hs:548-567`](https://github.com/tett23/golem/blob/312e6ac32/modules/golem-layout/src/Golem/Layout/KnuthPlass.hs#L548-L567)）:
   `step` は `evals = [(a, evaluate tol emergency a b) | a <- actives]`（549 行）でタプルと `Eval`（459 行）のリストを生成した後、`feasible`（550 行）と `survivors`（555 行）で 2 回走査する。
   さらに、候補 `b` ごとに `Map.Map (Int, Fitness) Node` を新規構築して `Map.insertWith`（563 行）で重複排除し、`Map.elems`（557 行）を `survivors <> newNodes`（567 行）で連結している。
   `fitnessOf`（438-443 行）が返す `Fitness` は `0 | 1 | 2 | 3` の 4 値のみであり、`nLine` は `start` で `0`（547 行）、遷移のたびに `+ 1`（560、592 行）されるため非負である。
4. **`b` のみに依存する値の活性ノードごとの再計算**（[`KnuthPlass.hs:613-615, 634-636, 639`](https://github.com/tett23/golem/blob/312e6ac32/modules/golem-layout/src/Golem/Layout/KnuthPlass.hs#L613-L615)）:
   `evaluate` の内部で、`penW`（613-615 行）、`pen`（634-636 行）、および `flaggedAt b`（639 行）を活性ノード `a` の数だけ毎回 `at b` のパターンマッチで取得している。
   `forced`（551-553 行）も含め、これらは `b` が決まった時点で 1 回だけ取り出せる。
5. **`attempt` ごとの `candidates` リスト再構築**（[`KnuthPlass.hs:500-515, 546`](https://github.com/tett23/golem/blob/312e6ac32/modules/golem-layout/src/Golem/Layout/KnuthPlass.hs#L500-L515)）:
   `run` を呼ぶたびに `candidates = [i | i <- [0 .. n - 1], isBreak i, usePatterns || not (patternAt i)]`（546 行）が構築される。
   `usePatterns` が偽になるのはパス 1 のみ（512 行）であり、パス 2 からパス 4 は同一の候補列を使用する。

なお、[Length.hs:31](https://github.com/tett23/golem/blob/312e6ac32/modules/golem-length/src/Golem/Length.hs#L31) において `Sp` は `newtype Sp = Sp {unSp :: Integer}` と定義されているため、`Totals`（457 行）の 4 フィールドは多倍長整数を保持するボックス化レコードのままである。
各改善が `manual` の 7.0% CPU のうちそれぞれ何パーセントを占めるかは、プロファイル出力に局所関数の個別内訳が無いため未確認である。

## 実装すること

`breakParagraph` の外部インタフェースと探索結果を維持したまま、以下の 4 点を実装する。

### 1. `firstBoxAt`、`lastBoxBefore`、および `afterAt` の `Data.Vector.Unboxed.Vector Int` 事前計算

`arr` 構築直後に、長さ `n + 1` の非ボックス化整数ベクトル 3 本を後方および前方の 1 パス走査で構築する。
すべて `vector` パッケージ内の `Data.Vector.Unboxed`（`VU`）を使用し、外部依存を追加しない。

- `firstBoxAt :: VU.Vector Int`: 添字 `s`（`0 <= s <= n`）に対し、`s <= j < n` で `Box` となる最小の添字 `j` を格納する（存在しなければ `n`）。
  `s < b` のとき `firstBoxAt VU.! s < b` であれば、区間 `[s, b)` の先頭 `Box` は `at (firstBoxAt VU.! s)` であり、そうでなければ区間内に `Box` は存在しない。
- `lastBoxBefore :: VU.Vector Int`: 添字 `b`（`0 <= b <= n`）に対し、`0 <= j < b` で `Box` となる最大の添字 `j` を格納する（存在しなければ `-1`）。
  `s < b` のとき `lastBoxBefore VU.! b >= s` であれば、区間 `[s, b)` の末尾 `Box` は `at (lastBoxBefore VU.! b)` であり、そうでなければ区間内に `Box` は存在しない。
- `afterAt :: VU.Vector Int`: 添字 `k`（`0 <= k <= n`）に対し、`k <= j < n` で `startsLine (at j)` が真となる最小の添字 `j` を格納する（存在しなければ `n`）。
  `i < 0` のときは既存定義（538 行）と同様に `0` を返し、`0 <= i < n` のときは `afterAt VU.! (i + 1)` を返す。

### 2. `protrusionAndEdges` による単一取得と `b` 依存情報のループ外括り出し

`protrusionOf`（651-661 行）と `edgesOf`（663-666 行）を統合し、上記 `firstBoxAt` と `lastBoxBefore` を $O(1)$ で参照する `boxBounds s b` に置き換える。
`pProtrusion ps` が真の場合は `(protS, protE, edgeS, edgeE)` を、偽の場合は `(0, 0, edgeS, edgeE)` を返す。
なお、`b` が `PatternHyphen q` または `SoftHyphen q` のときの `protE = q`（657-660 行）は、`[s, b)` に `Box` が存在しない場合にも適用されるため、既存定義どおりに保つ。

`pushOut`（[`KnuthPlass.hs:580-590`](https://github.com/tett23/golem/blob/312e6ac32/modules/golem-layout/src/Golem/Layout/KnuthPlass.hs#L580-L590)）は、`b` より前の別の候補位置 `p` で `evaluate` を呼ぶ。
この `p` についても、`step` と同じ手順で `BreakInfo` を作って `evaluate` に渡す。

また、`step` の先頭で候補 `b` を 1 回だけ `at b` で照合し、`forced`、`penW`、`pen`、`flaggedB`、`endProtrude`（`PatternHyphen q` または `SoftHyphen q` の `Just q`、それ以外は `Nothing`）、および `tw = sumsTo b`、`lastBoxIdx = lastBoxBefore \`VU.unsafeIndex\` b` を取り出してループへ渡す。

### 3. `step` の単一パス化と `IntMap` 化

`evals`、`feasible`、`survivors` の 3 段階リスト処理を、活性ノード列 `actives` に対する単一の再帰走査（または `foldl'`）へ統合する。
`Eval` ボックス化データ型（459 行）を介さず、生存ノードを逆順リスト `revSurv` に蓄積しながら、実行可能ノードを `Data.IntMap.Strict.IntMap Node` へ直接挿入する。

`IntMap` のキーには `keyOf line fit = line * 4 + fit` を用いる。
`line = nLine a + 1 >= 1` かつ `0 <= fit <= 3` であるため、整数キーの昇順は `(line, fit)` の辞書順と厳密に一致する。
衝突時の更新規則は既存（563 行）と同じく `if nDem new <= nDem old then new else old` とし、`IntMap.elems` の順序が既存の `Map.elems` と一致することを保証する。
最後に `reverse revSurv <> IntMap.elems bestMap`（または局所 `revAppend` による逆順連結）を返す。

### 4. `candidates` の事前構築と再利用

`breakParagraph` の `where` 節で、パターンハイフンを含む候補列 `allCandidates` と、含まない候補列 `plainCandidates = filter (not . patternAt) allCandidates` をそれぞれ 1 回だけ構築する。
`run` は `usePatterns` に応じて `allCandidates` または `plainCandidates` を参照する。

## 実装しないこと

- `Sp` 型（`Integer`）の `Int64` 化や表現変更（[root ADR 0728](0728-use-vector-in-knuth-plass.md) と同様に対象外とする）。
- 悪さ（badness）計算式、デメリッツ計算式、パス 1 からパス 4 の遷移条件、および `pushOut` と `overfullRescue` の選択規則の変更。
- `$wglueAmounts`（[`KnuthPlass.hs:802`](https://github.com/tett23/golem/blob/312e6ac32/modules/golem-layout/src/Golem/Layout/KnuthPlass.hs#L802)、1.1% 時間、1.2% 割当）および `$wplaceLine`（[`KnuthPlass.hs:739`](https://github.com/tett23/golem/blob/312e6ac32/modules/golem-layout/src/Golem/Layout/KnuthPlass.hs#L739)、0.6% 時間、1.6% 割当）の最適化（別 ADR で判断する）。
- `pushOut` 内部の `candidates` 探索の配列化（`manual` での `pushOut` 実行頻度が未計測のため見送る）。
- `Golem.Layout.KnuthPlass` の公開 API とエクスポート一覧の変更。

## 型とデータ構造

モジュール非公開の補助型と構造を次のように変更する。
`Eval`（459 行）は不要になるため削除する。

```haskell
-- b のみから決まる候補位置メタデータ（step ごとに 1 回だけ計算）
data BreakInfo = BreakInfo
  { biPos :: !Int,
    biTotals :: !Totals,
    biPenW :: !Sp,
    biPen :: !Int,
    biForced :: !Bool,
    biFlagged :: !Bool,
    biHyphenProtrude :: !(Maybe Sp),
    biLastBox :: !Int -- lastBoxBefore VU.! b (-1 if none in [0, b))
  }
```

事前計算配列の型と長さは次のとおりである。

- `firstBoxAt :: VU.Vector Int`（長さ `n + 1`、`0 <= s <= n` で参照）
- `lastBoxBefore :: VU.Vector Int`（長さ `n + 1`、`0 <= b <= n` で参照）
- `afterAt :: VU.Vector Int`（長さ `n + 1`、`i < 0` なら `0`、それ以外は `i + 1` で参照）

## アルゴリズム変更の要点

| 箇所 | 変更前 | 変更後 | 出力不変性 |
| --- | --- | --- | --- |
| `protrusionOf` / `edgesOf`（651-666 行） | `evaluate` ごとに `[s, b)` を 2〜4 回線形走査 | `firstBoxAt` / `lastBoxBefore` で $O(1)$ 参照 | `protS`, `protE`, `edgeS`, `edgeE` が一致 |
| `after`（537-544 行） | 呼び出しごとに `startsLine` まで線形スキップ | `afterAt` で $O(1)$ 参照 | `after i` が全 `-1 <= i < n` で一致 |
| `step`（548-567 行） | `evals` リスト生成 + 2 回走査 + `Map (Int, Fitness)` | 単一走査 + `IntMap Node`（キー `line * 4 + fit`） | `actives` の順序と要素が一致 |
| `b` 依存情報（551-553, 613-615, 634-639 行） | 活性ノードごとに `at b` を再照合 | 候補ごとに `BreakInfo` を 1 回生成 | 評価値が一致 |
| `candidates`（546 行） | `attempt` ごとに再構築 | `allCandidates` と `plainCandidates` を再利用 | パスごとの候補列が一致 |

## 不変条件

- `I1`: 任意の `Params`、行幅関数 `lineWidth`、および `[Item]` に対して、変更後の `breakParagraph` が返す `Breaks`（`brLines`、`brPositions`、`brDemerits`、`brPass`）は変更前の結果と一致する。
- `I2`: すべての添字 `0 <= s <= n`、`0 <= b <= n`、および `-1 <= i < n` において、`firstBoxAt`、`lastBoxBefore`、`afterAt` を用いた参照は変更前の線形走査と等しい値を返し、境界外アクセスを起こさない。
- `I3`: `IntMap` のキー `nLine' * 4 + fit` は、任意の到達可能ノード（`nLine' >= 1` かつ `0 <= fit <= 3`）について `(nLine', fit)` の辞書順を保存し、`step` が返す `survivors <> newNodes` の順序と等価デメリッツ時の後続優先タイブレークが変更前と一致する。
- `I4`: 区間 `[s, b)` に `Box` が 1 つも含まれない場合でも、`b` の要素が `PatternHyphen q` または `SoftHyphen q` であれば `protE = q` が返り、`edgeS`、`edgeE`、`protS` は `0` を返す。

| 入力 | 期待 | 不変条件 |
| --- | --- | --- |
| 空の `[Item]` または `[fillGlue, endPenalty]`（`n = 0` や `Box` 無し） | 変更前と同じ `Breaks` を返し、境界エラーが起きない | `I1, I2` |
| `Box` を含まず `Glue` と `PatternHyphen q` だけで終わる区間 `[s, b)` | `protS = 0`、`edgeS = 0`、`edgeE = 0`、`protE = q` となる | `I2, I4` |
| `pProtrusion = False` かつ `bcEdgeStart` / `bcEdgeEnd` が非ゼロの `Box` を含む段落 | `protS = protE = 0` のまま `edgeS` / `edgeE` が変更前と一致する | `I1, I2` |
| 同一 `(nLine', fit)` に等しい `nDem` の候補が複数到達する段落 | 後の先行ノードが保持され、`actives` 順序が変更前と一致する | `I1, I3` |
| パス 1 からパス 4（`pushOut` および `overfullRescue`）まで遷移する長い段落 | 選択パス、全行アイテム、配置位置、デメリッツが変更前と一致する | `I1, I2, I3` |
| 連続する非 `startsLine` 要素（複数の `Glue` や非強制 `Penalty`）の直後で改行する段落 | `afterAt` が次の `startsLine` または `n` を正確に返す | `I2` |

## 受けいれ条件

- `A1`: `golem-layout`（`KnuthPlassVectorSpec` および列挙テストを含む）、`golem-typeset`、および `golem-driver` の全テストが通過する。
- `A2`: `manual` の PDF 出力 SHA-256 が変更前と一致する。
- `A3`: 実装の直前と直後に、同じ環境で `manual` を同一手順（`-O1` および `dist-prof`）で計測し、`docs/benchmarks/` に新しい記録を保存して、`breakParagraph` の CPU 比率と割当比率、および `pdf.layout` 所要時間の変化を、実装の直前の基準と比べて確認する。文脈の 7.0% と 3.1% は `cef6d5e62` の値であり、[root ADR 0759](0759-linearize-remaining-quadratic-layout-helpers.md) の実装より前の基準である。あわせて、[root ADR 0766](0766-budget-long-paragraph-typesetting-time.md) の長い段落の予算の検査が通る。

## テスト設計

- `modules/golem-layout/test/KnuthPlassVectorSpec.hs`（または新規の `KnuthPlassOptSpec.hs`）に以下のテストを追加する。
  - `root ADR 0764 I1: optimized breakParagraph matches reference output`: 既存の `parityCases` に加え、`pProtrusion = False` と非ゼロ `bcEdgeStart`/`bcEdgeEnd` の組、等価デメリッツのタイブレーク入力、パス 1〜4 遷移、および `Box` 無し区間を含む入力で変更前の参照実装（既存の `breakParagraphMap` 等）と `Breaks` が完全一致することを検証する。
  - `root ADR 0764 I2, I4: precomputed box and after indices match linear scans`: `n = 0`、単一 `Box`、`Box` を持たない `PatternHyphen`/`SoftHyphen` 区間、非 `startsLine` 要素の連続を含む入力で、事前計算後の `breakParagraph` が変更前と等しく境界外エラーを起こさないことを検証する。
  - `root ADR 0764 I3: IntMap key preserves fitness ordering and tie-break`: 4 つの `Fitness` 値（`0..3`）すべてと同一 `nLine` の衝突および等価デメリッツを含むケースで、選択される先行ノードと `brPositions` が変更前と一致することを検証する。
- `A2` と `A3` の確認は、実装 PR 作成前に `manual` の PDF SHA-256 比較および `dist-prof` と `-O1` による再計測を実施し、結果を `docs/benchmarks/` に記録して確かめる。

## トレードオフ

- `firstBoxAt`、`lastBoxBefore`、`afterAt` の 3 本の `VU.Vector Int` を構築するため、段落ごとに `3 * (n + 1) * 8` バイトの連続メモリを確保する追加コストが発生する。
  ただし、短い段落では数十から数百バイトで即座に GC され、長い段落では `evaluate` 内の繰り返し線形走査（活性ノード数 × 候補数 × 2〜4 回）を排除する効果がはるかに大きい。
- `IntMap` は `Map` と比べてキーのペア割当と `Ord` 比較が消えるが、キー計算 `line * 4 + fit` は `fit` が `0..3` の範囲にある不変条件に依存する。
  `fitnessOf` が `0..3` を返す制約をテスト（`I3`）とコメントで固定して誤改修を防ぐ。
- `step` の単一パス化で `Eval` 型を廃止すると、局所コードは少し密度が高くなるが、ホットループの中間リストとボックス割当が減少する。

## 参考文献

- [2026-12-20 の GHC プロファイル調査](../research/2026-12-20-ghc-prof-manual-and-math-target-self.md)
- [root ADR 0728](0728-use-vector-in-knuth-plass.md)（`Golem.Layout.KnuthPlass` の Vector 化による O(1) DP 参照）
- [KnuthPlass.hs:436-704](https://github.com/tett23/golem/blob/312e6ac32/modules/golem-layout/src/Golem/Layout/KnuthPlass.hs#L436-L704)
- [KnuthPlassVectorSpec.hs](https://github.com/tett23/golem/blob/312e6ac32/modules/golem-layout/test/KnuthPlassVectorSpec.hs)
- [golem-layout.cabal:73-83](https://github.com/tett23/golem/blob/312e6ac32/modules/golem-layout/golem-layout.cabal#L73-L83)
- [Length.hs:31](https://github.com/tett23/golem/blob/312e6ac32/modules/golem-length/src/Golem/Length.hs#L31)
- [root ADR 0766](0766-budget-long-paragraph-typesetting-time.md)（長い段落の組版時間と割当比の予算）
