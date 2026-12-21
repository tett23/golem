# ADR 0762: Golem.Typeset.Draw.runAtSqueezed のヒープ保持と CPU コストを削減する

Status: accepted

## 文脈

[GHC プロファイル調査（2026-12-20）](https://github.com/tett23/golem/blob/312e6ac32/docs/research/2026-12-20-ghc-prof-manual-and-math-target-self.md) において、`manual` のヒープピーク生存メモリは `t=54.95s` 時点で **1,769.8 MB** であった。
そのうち `Golem.Typeset.Draw.$wrunAtSqueezed`（[Draw.hs:1487](https://github.com/tett23/golem/blob/312e6ac32/modules/golem-typeset/src/Golem/Typeset/Draw.hs#L1487)）の経路は **597.2 MB（33.7%）** を保持し、関連する `Golem.Typeset.TextLayer.actualTextOf` 経路（`$wrunAtSqueezed` 経由）も **124.2 MB（7.0%）** を保持しており、合算でピーク保持の **40.7%**（**721.4 MB**）を占めた。

さらに、`prof-manual.prof` において `$wrunAtSqueezed` は全体の個別で **5.6% CPU / 3.7% alloc** を消費している（[研究記録の 150 行](https://github.com/tett23/golem/blob/312e6ac32/docs/research/2026-12-20-ghc-prof-manual-and-math-target-self.md#L150)）。
呼び出し元ごとに見ると、`writeDocumentViewWith -> $wentryAt -> $wdrawLineAt -> $wrunAt` 経由が個別 **5.5% CPU / 3.3% alloc**、包括 **14.3% CPU / 6.4% alloc**、291,765 回である（[研究記録の 184 行](https://github.com/tett23/golem/blob/312e6ac32/docs/research/2026-12-20-ghc-prof-manual-and-math-target-self.md#L184)）。
これらの比率は `cef6d5e62` の計測であり、[root ADR 0759](0759-linearize-remaining-quadratic-layout-helpers.md) の実装より前の値である。
そのため、本 ADR は、`runAtSqueezed` と `deTextEntries` をめぐる遅延保持、不要な中間マップ生成、および局所的な二乗計算を解消する設計を定める。

## 調査した事項

`main`（`312e6ac32`）の実コードと `manual-hc.hp`、`prof-manual.prof` を突き合わせ、次の事実を確認した。

### ヒープ保持とコストの内訳

`manual-hc.hp` および `prof-manual.prof` の上位記録は次のとおりである。

- `(36318)$wrunAtSqueezed/$wrun...` は **597.2 MB（33.7%）** を保持した。
  `prof-manual.prof` のコストセンター `36318` は `CAF` 下の `Golem.Layout.KnuthPlass.glueKindName11` と記録されている。
  ただし、`glueKindName`（[KnuthPlass.hs:304-316](https://github.com/tett23/golem/blob/312e6ac32/modules/golem-layout/src/Golem/Layout/KnuthPlass.hs#L304-L316)）は `GlueKind -> Maybe Text` の純粋なパターンマッチであり、`Draw.hs` の [1487-1745](https://github.com/tett23/golem/blob/312e6ac32/modules/golem-typeset/src/Golem/Typeset/Draw.hs#L1487-L1745) から直接は呼ばれない。
  そのため、`--profiling-detail=late` のコストセンター帰属によるラベルのずれである可能性が高く、597.2 MB を占める具体的なクロージャ種別自体は `-hy` または `-hd` を伴う再計測まで未確認である。
- `(36285)$wdrawLineAt/$wentryA...` は **124.2 MB（7.0%）** を保持した。
  対応するコストセンター `36285` は `Golem.Typeset.TextLayer.actualTextOf`（`$wrunAtSqueezed` 経由、399,411 回）である。
- `$wrunAtSqueezed` の主な呼び出し元は `writeDocumentViewWith -> $wentryAt -> $wdrawLineAt -> $wrunAt`（個別 5.5% CPU/3.3% alloc、包括 14.3%/6.4%、291,765 回）である。

### 実コードで確認した遅延保持と不要な計算

`modules/golem-typeset/src/Golem/Typeset/Draw.hs` と `modules/golem-typeset/src/Golem/Typeset/TextLayer.hs` には、次の 4 つの具体的な問題がある。

1. **全ページをまたぐ `deTextEntries` の遅延依存（`Draw.hs` の [892-893](https://github.com/tett23/golem/blob/312e6ac32/modules/golem-typeset/src/Golem/Typeset/Draw.hs#L892-L893), [977](https://github.com/tett23/golem/blob/312e6ac32/modules/golem-typeset/src/Golem/Typeset/Draw.hs#L977), [1109-1118](https://github.com/tett23/golem/blob/312e6ac32/modules/golem-typeset/src/Golem/Typeset/Draw.hs#L1109-L1118), [1549-1553](https://github.com/tett23/golem/blob/312e6ac32/modules/golem-typeset/src/Golem/Typeset/Draw.hs#L1549-L1553)）**
   `beforeHide`（[995 行](https://github.com/tett23/golem/blob/312e6ac32/modules/golem-typeset/src/Golem/Typeset/Draw.hs#L995)）は `deTextEntries = if null hideSites then textEntries else Map.empty`（[977 行](https://github.com/tett23/golem/blob/312e6ac32/modules/golem-typeset/src/Golem/Typeset/Draw.hs#L977)）を持つ `DrawEnv` で全ページを描画する。
   `textEntries` は `unicodeEntries`（[1110 行](https://github.com/tett23/golem/blob/312e6ac32/modules/golem-typeset/src/Golem/Typeset/Draw.hs#L1110)）であり、`collectGlyphMaps drawn`（[846〜872 行](https://github.com/tett23/golem/blob/312e6ac32/modules/golem-typeset/src/Golem/Typeset/Draw.hs#L846-L872)、[1109 行](https://github.com/tett23/golem/blob/312e6ac32/modules/golem-typeset/src/Golem/Typeset/Draw.hs#L1109)）が全ページの `pdUses` を集約し終わるまで確定しない。
   一方、`runAtSqueezed` の `replacement`（[1549〜1553 行](https://github.com/tett23/golem/blob/312e6ac32/modules/golem-typeset/src/Golem/Typeset/Draw.hs#L1549-L1553)）は各クラスタの描画結果 `P.ActualText` を決める際に `deTextEntries env` を参照するため、全ページの `pdUses` 収集が終わるまで `occ`、`gs`、`env`、`actualTextOf` のサンクが保持される。
2. **単一クラスタに対する `actualTextOf` の過剰な割当（`Draw.hs` の [1552](https://github.com/tett23/golem/blob/312e6ac32/modules/golem-typeset/src/Golem/Typeset/Draw.hs#L1552), [1901](https://github.com/tett23/golem/blob/312e6ac32/modules/golem-typeset/src/Golem/Typeset/Draw.hs#L1901), [1962](https://github.com/tett23/golem/blob/312e6ac32/modules/golem-typeset/src/Golem/Typeset/Draw.hs#L1962), [1994](https://github.com/tett23/golem/blob/312e6ac32/modules/golem-typeset/src/Golem/Typeset/Draw.hs#L1994)、`TextLayer.hs` の [50-64](https://github.com/tett23/golem/blob/312e6ac32/modules/golem-typeset/src/Golem/Typeset/TextLayer.hs#L50-L64)）**
   `actualTextOf`（`TextLayer.hs` の [50-64](https://github.com/tett23/golem/blob/312e6ac32/modules/golem-typeset/src/Golem/Typeset/TextLayer.hs#L50-L64)）は、複数クラスタの列を `occurrences`（`span`）で切り分け、各クラスタに対して `T.concat` と `[([Int], Maybe Text)]` を生成する。
   `Draw.hs` の [1552](https://github.com/tett23/golem/blob/312e6ac32/modules/golem-typeset/src/Golem/Typeset/Draw.hs#L1552) は既にクラスタ単位へ分割済みの `occ` に対して 1 クラスタ分のリスト `[(g, t', part) | ...]` を新規割当して `actualTextOf` を呼び、`Draw.hs` の [1901](https://github.com/tett23/golem/blob/312e6ac32/modules/golem-typeset/src/Golem/Typeset/Draw.hs#L1901), [1962](https://github.com/tett23/golem/blob/312e6ac32/modules/golem-typeset/src/Golem/Typeset/Draw.hs#L1962), [1994](https://github.com/tett23/golem/blob/312e6ac32/modules/golem-typeset/src/Golem/Typeset/Draw.hs#L1994) も 1 要素リストを渡してパターンマッチしている。
   これが `manual-hc.hp` で **124.2 MB（7.0%）** が `actualTextOf` に残る直接の実装要因である。
3. **`trackingAfter` の二乗探索（`Draw.hs` の [1500-1503](https://github.com/tett23/golem/blob/312e6ac32/modules/golem-typeset/src/Golem/Typeset/Draw.hs#L1500-L1503)）**
   `trackingAfter r shaped` は `cluster c = minimum (T.length r : filter (> c) starts) - c` を各グリフで実行しており、ラン内グリフ数 $G$ に対して $O(G^2)$ になっている。
   しかも直後の `gs`（[1514〜1515 行](https://github.com/tett23/golem/blob/312e6ac32/modules/golem-typeset/src/Golem/Typeset/Draw.hs#L1514-L1515)）は同じ `shaped` から `clusterStarts = IntSet.fromList (map shCluster shaped)` と `nextCluster c = fromMaybe (T.length r) (IntSet.lookupGT c clusterStarts)` を既に計算しており、重複している。
4. **`advanceAt` マップの無条件構築（`Draw.hs` の [1528](https://github.com/tett23/golem/blob/312e6ac32/modules/golem-typeset/src/Golem/Typeset/Draw.hs#L1528), [1610](https://github.com/tett23/golem/blob/312e6ac32/modules/golem-typeset/src/Golem/Typeset/Draw.hs#L1610)）**
   `advanceAt = Map.fromList [((off, g, offText), a) | ...]`（[1528 行](https://github.com/tett23/golem/blob/312e6ac32/modules/golem-typeset/src/Golem/Typeset/Draw.hs#L1528)）は、`glyphBox`（[1610 行](https://github.com/tett23/golem/blob/312e6ac32/modules/golem-typeset/src/Golem/Typeset/Draw.hs#L1610)、`deFlatten env && emojiBox` のときだけ到達）以外から参照されない。
   それにもかかわらず、`runAtSqueezed` のスコープで毎回定義されており、`deFlatten env` が `False` の通常ビルドでも `gs` と `advs` を捕捉するサンクが作られる。

なお、`uses`（`Draw.hs` の [1744](https://github.com/tett23/golem/blob/312e6ac32/modules/golem-typeset/src/Golem/Typeset/Draw.hs#L1744)）は `deTextEntries` に依存しないことを確認した。
したがって、全ページの `uses` 集計と `P.ActualText` の付与判定は本質的に独立しており、循環させずに分離できる。

## 実装すること

PDF 出力のバイト列とテキスト層（`ToUnicode` および `/ActualText`）の意味を変えずに、次の 4 点を実装する。

1. **`actualTextForCluster` による単一クラスタ判定の直接化**
   `modules/golem-typeset/src/Golem/Typeset/TextLayer.hs` に `actualTextForCluster :: Map Int Text -> [(Int, Text, ClusterPart)] -> Maybe Text` を追加し、`occurrences` や `([Int], Maybe Text)` のリストを作らずに直接判定する。
   単一グリフ（`[(g, t, _)]`）の高速経路では `Map.findWithDefault "" g entries == t` の 1 回の参照だけで `Nothing` または `Just t` を返す。
   `Draw.hs` の [1552](https://github.com/tett23/golem/blob/312e6ac32/modules/golem-typeset/src/Golem/Typeset/Draw.hs#L1552), [1901](https://github.com/tett23/golem/blob/312e6ac32/modules/golem-typeset/src/Golem/Typeset/Draw.hs#L1901), [1962](https://github.com/tett23/golem/blob/312e6ac32/modules/golem-typeset/src/Golem/Typeset/Draw.hs#L1962), [1994](https://github.com/tett23/golem/blob/312e6ac32/modules/golem-typeset/src/Golem/Typeset/Draw.hs#L1994) の 4 箇所をこの関数へ置き換える。
2. **`trackingAfter` の線形化と `clusterStarts` の共有**
   `Draw.hs` の [1500-1516](https://github.com/tett23/golem/blob/312e6ac32/modules/golem-typeset/src/Golem/Typeset/Draw.hs#L1500-L1516) で、`clusterStarts` と `nextCluster` の計算をランごとに 1 回だけ行う形へ統合する。
   `trackingAfter` 内の `minimum (T.length r : filter (> c) starts)` を削除し、同じ `nextCluster`（または `starts` の単一走査）を `gs` と共有して $O(G)$ にする。
3. **`advanceAt` の生成を `deFlatten env && emojiBox` 条件内へ限定**
   `Draw.hs` の [1528](https://github.com/tett23/golem/blob/312e6ac32/modules/golem-typeset/src/Golem/Typeset/Draw.hs#L1528) の `advanceAt` を `colour` 内の `deFlatten env && emojiBox` が成り立つ枝にだけ置く（あるいは `boxed` 計算時だけ `gs` と `advs` から局所的に引く）。
   通常のテキストランで `Map.fromList` のサンクが `gs` と `advs` を捕捉するのを防ぐ。
4. **`deTextEntries` 参照時の保持縮小と再計測**
   `Draw.hs` の [1549-1553](https://github.com/tett23/golem/blob/312e6ac32/modules/golem-typeset/src/Golem/Typeset/Draw.hs#L1549-L1553) の `replacement` では、単一クラスタ判定が `occ` や `gs` や `DrawEnv` を不要に捕捉しないよう、`(ix, tu, [(g, t', part)])` の最小値だけを正格に取り出してから `actualTextForCluster` を呼ぶ。
   さらに、`writeDocumentViewWith`（`Draw.hs` の [977](https://github.com/tett23/golem/blob/312e6ac32/modules/golem-typeset/src/Golem/Typeset/Draw.hs#L977), [1109-1118](https://github.com/tett23/golem/blob/312e6ac32/modules/golem-typeset/src/Golem/Typeset/Draw.hs#L1109-L1118)）で `null hideSites` の場合は `collectGlyphMaps` の完了後に `unicodeEntries` を `Map.foldl'` と `seq` による局所ヘルパ（新規依存なし）で正格化してからページ描画結果を消費し、実装後に `manual` で `+RTS -l -hc -hd -s`（または `-hy`）を再採取して `597.2 MB` の保持クロージャ（旧 CC `36318`）が実際に解消したかを確認する。

実装後の `-hc`/`-hd` 計測でも `runAtSqueezed` 経路に **150 MB 以上** の保持が残る場合は、そのクロージャ型を特定して後続 ADR で `P.ActualText` の二パス化（描画時に `pdUses` を先に取り出し、確定した `unicodeEntries` を用いて `P.Mark` の `/ActualText` を後段で解決する構造）へ進む。

## 実装しないこと

- `golem-pdf` の `P.Mark` 型への一時コンストラクタの追加（本 ADR ではまず `golem-typeset` 内の変更で保持量を確認する）。
- `hideSites` が非空の場合（`concealPages` 経路）の変更。
  この経路では `deTextEntries` は既に `Map.empty` である（`Draw.hs` の [977](https://github.com/tett23/golem/blob/312e6ac32/modules/golem-typeset/src/Golem/Typeset/Draw.hs#L977)）。
- 縦書きと横書きの配置計算、`squeezed` の丸め、合成ボールドと斜体、`phoneticGroup`、カラーグリフ描画、および `emBoxAt` の幾何計算の変更。
- `Golem.Layout.KnuthPlass.glueKindName` 自体の変更（実コード上 `runAtSqueezed` から直接呼ばれておらず、CC ラベル帰属の再確認を先に行う）。
- `Golem.Typeset.Memo.trieAt`（別 ADR の `root ADR 0763` で扱う）の変更。

## 型とデータ構造

`modules/golem-typeset/src/Golem/Typeset/TextLayer.hs` に次の純粋関数を追加する。

```haskell
-- | Judge whether one already-grouped cluster occurrence needs ActualText
-- against the font's ToUnicode entries (golem-driver ADR 0030, root ADR 0762).
actualTextForCluster :: Map Int Text -> [(Int, Text, ClusterPart)] -> Maybe Text
actualTextForCluster entries = \case
  [] -> Nothing
  [(g, text, _)] ->
    if Map.findWithDefault "" g entries == text then Nothing else Just text
  gs@((_, text, ClusterLead) : rest)
    | all (\(_, _, p) -> p == ClusterRest) rest ->
        let back = T.concat [Map.findWithDefault "" g entries | (g, _, _) <- gs]
         in if back == text then Nothing else Just text
  gs -> case actualTextOf entries gs of
    [(_, r)] -> r
    _ -> Nothing
```

列が `ClusterLead` と 0 個以上の `ClusterRest` の形でないとき（たとえば `ClusterWhole` が二つ並ぶ列）は、`actualTextOf` に戻す。
今のコード（[Draw.hs:1552](https://github.com/tett23/golem/blob/312e6ac32/modules/golem-typeset/src/Golem/Typeset/Draw.hs#L1552) の `[(_, Just t)]`）では、そうした列は `actualTextOf` が二つ以上の組を返すので `Nothing` になり、この戻りで同じ結果を保つ。

既存の `actualTextOf` は外部公開 API および既存テストとの互換のため維持する。
`Draw.hs` の [1500-1516](https://github.com/tett23/golem/blob/312e6ac32/modules/golem-typeset/src/Golem/Typeset/Draw.hs#L1500-L1516) の `gs` 生成では、ランごとに `clusterStarts` を一度だけ計算する `shapedWithClusters` の形にまとめ、`trackingAfter` と `nextCluster` で同じ `IntSet` または隣接差を使う。

## 不変条件

- I1: 任意の `entries :: Map Int Text` と単一クラスタ列 `gs`（空でない、`ClusterWhole` 単独、または `ClusterLead` の後に 0 個以上の `ClusterRest`）について、`actualTextForCluster entries gs` は `case actualTextOf entries gs of [(_, r)] -> r; _ -> Nothing` と一致する。
- I2: 任意の `shaped :: [Shaped]` とテキスト長 `len` について、線形化した `trackingAfter` が返す隙間リストは、変更前の `minimum (len : filter (> c) starts) - c` による結果と要素ごとに一致する。
- I3: `deFlatten env == False` のとき、`runAtSqueezed` は `advanceAt` マップを構築せず、出力 `([P.Mark], [RunGlyph])` は変更前と一致する。
- I4: `Draw.hs` の [1552](https://github.com/tett23/golem/blob/312e6ac32/modules/golem-typeset/src/Golem/Typeset/Draw.hs#L1552), [1901](https://github.com/tett23/golem/blob/312e6ac32/modules/golem-typeset/src/Golem/Typeset/Draw.hs#L1901), [1962](https://github.com/tett23/golem/blob/312e6ac32/modules/golem-typeset/src/Golem/Typeset/Draw.hs#L1962), [1994](https://github.com/tett23/golem/blob/312e6ac32/modules/golem-typeset/src/Golem/Typeset/Draw.hs#L1994) の `/ActualText` 付与判定および `P.Mark` の列は、すべてのフォントとクラスタ境界で変更前と一致する。

| 入力 | 期待 | 不変条件 |
| --- | --- | --- |
| 空のクラスタ `[]` | `actualTextForCluster` は `Nothing` を返す | I1 |
| `entries` に一致する単一グリフ `[(g, "あ", ClusterWhole)]` | `Nothing` を返し、リスト連結や `span` を走らせない | I1 |
| `entries` に不一致または未登録の単一グリフ | `Just "あ"` を返す | I1 |
| 2 グリフ以上の合字と分解のクラスタ（`ClusterLead` + `ClusterRest`） | `T.concat` 結果が先頭グリフのテキストと一致すれば `Nothing`、違えば `Just text` | I1 |
| 同一クラスタ番号が連続する `shaped`（例: `[0, 0, 2, 2]`、`len = 4`） | 変更前の `trackingAfter` と同じ `[0, gap 2, 0, gap 2]` 相当の結果を返す | I2 |
| `deFlatten = False` の通常 PDF ビルド | `advanceAt` を構築せず、`([P.Mark], [RunGlyph])` が変更前と一致 | I3 |
| 絵文字カラーグリフを平坦化する `deFlatten = True` の PDF ビルド | 変更前と同一の `ColourGlyphBox` 境界矩形を生成 | I3, I4 |

## 受けいれ条件

- A1: `golem-typeset` および `golem-driver` の全既存テストが通り、`manual` および数学書 3 冊の PDF 出力バイト列が変更前と一致する。
- A2: `manual` の `dist-prof` `+RTS -l -hc -s` 計測において、`actualTextOf` のピーク保持量が実装直前の基準から 50% 以上減少し、旧 CC `36318` の経路（`$wrunAtSqueezed`）の保持が **150 MB 未満**になる。
  150 MB 以上が残るときは、`P.ActualText` の二パス化の ADR を起こす。
- A3: `manual` の `dist-prof` `.prof` において、`$wrunAtSqueezed` の `%time` と `%alloc` が、実装の直前に同じ手順で計測した基準以下になる。
  文脈の 5.6% と 3.7% は `cef6d5e62` の値であり、比べる基準にしない。
- A4: 再採取した `-hc` または `-hy` プロファイルの結果と、`597.2 MB`（旧 CC `36318`）の正体の確認結果を `docs/benchmarks/` に記録する。

## テスト設計

先に書いて失敗することを確かめてから実装するテストは次のとおりである。

- `golem-typeset` のテストに `root ADR 0762 I1: actualTextForCluster matches actualTextOf` を追加し、境界表の空クラスタ、一致単一グリフ、不一致単一グリフ、未登録単一グリフ、および `ClusterLead` + `ClusterRest` 複数グリフ列について `actualTextForCluster` と `actualTextOf` の一致を検証する。
- `golem-typeset` のテストに `root ADR 0762 I2: linearized trackingAfter matches quadratic definition` を追加し、空列、単一グリフ、同一クラスタ重複、昇順と単一クラスタ末尾の入力で変更前定義との一致を検証する。
- `golem-typeset` のテスト（または `golem-driver` の出力比較テスト）で `root ADR 0762 I3, I4: flatten off and on parity` を追加し、通常テキストと平坦化対象カラーグリフの双方で変更前と同じ `P.Mark` と `RunGlyph` を確認する。

実装後に実行して記録する確認は次のとおりである。

- `root ADR 0762 A1: manual and math PDF byte parity` として、PDF の SHA-256 を比較する。
- `root ADR 0762 A2, A3, A4: heap profile and prof comparison` として、`manual` で `+RTS -p -s` および `+RTS -l -hc -s`（あわせて `-hy`）を再計測し、`actualTextOf` と `$wrunAtSqueezed` の保持量、CPU 時間、割当量の変化を記録する。

## トレードオフ

- 本 ADR は `golem-pdf` の `P.Mark` 型を変更しないため、変更範囲が `golem-typeset` に閉じてリスクが小さい。
  一方で、`deTextEntries` に起因するページ横断の遅延保持が `actualTextForCluster` と局所正格化だけで十分に解消しない可能性が残る。
  そのため、`150 MB` の再評価関門を設け、残存した場合にだけ二パス化の後続 ADR を切る。
- `Draw.hs` の [1528](https://github.com/tett23/golem/blob/312e6ac32/modules/golem-typeset/src/Golem/Typeset/Draw.hs#L1528) の `advanceAt` を条件付きにすると、`deFlatten = True` かつ絵文字カラーグリフが多い文書ではその枝でのみ局所的にマップを作るが、非平坦化文書（大多数）では不要なサンク確保をゼロにできる。
- `trackingAfter` と `nextCluster` を `IntSet` または単一逆順走査にまとめるとコードがわずかに短くなり、長い欧文ランや合字の多いランでの二乗計算も消える。

## 参考文献

- [GHC プロファイル調査（2026-12-20）](https://github.com/tett23/golem/blob/312e6ac32/docs/research/2026-12-20-ghc-prof-manual-and-math-target-self.md)
- [root ADR 0726](0726-reduce-quadratic-glyph-collection-in-draw.md)
- [root ADR 0760](0760-profile-manual-closures-and-math-target-self.md)
- `Draw.hs` の [846-872](https://github.com/tett23/golem/blob/312e6ac32/modules/golem-typeset/src/Golem/Typeset/Draw.hs#L846-L872), [890-905](https://github.com/tett23/golem/blob/312e6ac32/modules/golem-typeset/src/Golem/Typeset/Draw.hs#L890-L905), [977](https://github.com/tett23/golem/blob/312e6ac32/modules/golem-typeset/src/Golem/Typeset/Draw.hs#L977), [992-1005](https://github.com/tett23/golem/blob/312e6ac32/modules/golem-typeset/src/Golem/Typeset/Draw.hs#L992-L1005), [1109-1118](https://github.com/tett23/golem/blob/312e6ac32/modules/golem-typeset/src/Golem/Typeset/Draw.hs#L1109-L1118), [1486-1748](https://github.com/tett23/golem/blob/312e6ac32/modules/golem-typeset/src/Golem/Typeset/Draw.hs#L1486-L1748), [1901](https://github.com/tett23/golem/blob/312e6ac32/modules/golem-typeset/src/Golem/Typeset/Draw.hs#L1901), [1962](https://github.com/tett23/golem/blob/312e6ac32/modules/golem-typeset/src/Golem/Typeset/Draw.hs#L1962), [1994](https://github.com/tett23/golem/blob/312e6ac32/modules/golem-typeset/src/Golem/Typeset/Draw.hs#L1994)
- [TextLayer.hs:50-64](https://github.com/tett23/golem/blob/312e6ac32/modules/golem-typeset/src/Golem/Typeset/TextLayer.hs#L50-L64)
- [KnuthPlass.hs:304-316](https://github.com/tett23/golem/blob/312e6ac32/modules/golem-layout/src/Golem/Layout/KnuthPlass.hs#L304-L316)
- [root ADR 0759](0759-linearize-remaining-quadratic-layout-helpers.md)
