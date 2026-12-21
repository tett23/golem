# ADR 0765: `putLineKeeping` のバッチ更新化と空入力の高速経路による割当削減

Status: proposed

## 文脈

[2026-12-20 の GHC プロファイル調査](../research/2026-12-20-ghc-prof-manual-and-math-target-self.md) において、`Golem.Layout.Paginate.State.$wputLineKeeping` は `manual` の CPU 時間の 1.1% にとどまる一方、総割当の **7.0%** を占める最大の単一割当ホットスポットであった。
この関数は `manual` のビルド中に `solveGridInterval -> solveInterval -> step -> place -> placeLinesFrom` 経由で 3,713,641 回（割当 4.0%）、`paginateHardPrefixesOpt -> solveGridInterval -> solveInterval -> placeLinesFrom` 経由で 1,860,201 回（割当 2.0%）、`placeTable` 経由で 797,292 回（割当 0.9%）の合計 **6,371,134 回**呼ばれている。

`putLineKeeping` は改ページ DP の探索過程で行ごとに反復呼び出しされるため、1 行あたりのヒープ割当がそのまま `manual` 全体の GC 圧力に直結する。
したがって、本 ADR は、改ページ結果と `State.hs` の既存 API の振る舞いを一切変えずに、`putLineKeeping` とその呼び出し元の過剰なヒープ割当を削減する。

## 調査した事項

`main` の `312e6ac32` で [State.hs](https://github.com/tett23/golem/blob/312e6ac32/modules/golem-layout/src/Golem/Layout/Paginate/State.hs)（[99〜192 行](https://github.com/tett23/golem/blob/312e6ac32/modules/golem-layout/src/Golem/Layout/Paginate/State.hs#L99-L192)、[299〜354 行](https://github.com/tett23/golem/blob/312e6ac32/modules/golem-layout/src/Golem/Layout/Paginate/State.hs#L299-L354)）および [Paginate.hs](https://github.com/tett23/golem/blob/312e6ac32/modules/golem-layout/src/Golem/Layout/Paginate.hs)（990、995、1037、1139、1187、1189、1201、1227、1233、1309、1321、1332 行）を確認した。

### 39 フィールドを持つ `St` レコードの毎行複製

`St`（[`State.hs:99-174`](https://github.com/tett23/golem/blob/312e6ac32/modules/golem-layout/src/Golem/Layout/Paginate/State.hs#L99-L174)）は **39 フィールド**を持つ厳格レコードであり、各フィールドは `!Int`、`!Bool`、`![...]`、`!(Maybe ...)`、`!ColumnSet`、または `!(Map ...)` のいずれかである。
64 ビット環境の GHC では 1 フィールドが 1 語（8 バイト）を占めるため、`St` のヒープオブジェクト 1 個はヘッダー 1 語を含めて **40 語（320 バイト）**となる。

しかし、`putLineKeeping`（[`State.hs:306-321`](https://github.com/tett23/golem/blob/312e6ac32/modules/golem-layout/src/Golem/Layout/Paginate/State.hs#L306-L321)）が更新するフィールドは最大でも `sSlots`、`sUsed`、`sNoteLines`、`sNotes`、`sPendingNotes`、`sLabels`、`sMarks`、`sHeadingOnly` の **8 フィールド**のみである。
残る 31 フィールドは変化しないにもかかわらず、6,371,134 回の呼び出しのたびに `St` 全体が複製されるため、プロファイルオーバーヘッドを除いた通常実行でも **`6,371,134 × 320 B ≒ 2.04 GB`** の `St` 複製割当が発生している計算になる（なお、プロファイル実行では `manual` 総割当 47.16 GB の 7.0% ≒ 3.30 GB であり、残りは `sSlots` 要素、脚注処理の一時構造、およびプロファイルヘッダー分を含むと推測されるが、内訳の厳密な比率は未確認である）。

### `putLineKeeping` 内部の無条件処理とサンク

`putLineKeeping`（[`State.hs:306-321`](https://github.com/tett23/golem/blob/312e6ac32/modules/golem-layout/src/Golem/Layout/Paginate/State.hs#L306-L321)）は次の処理を毎行無条件に実行している。

- `noteLines = sum (map nbLines (lbNotes l))`（308 行）: `lbNotes l` が空でも `map` と `sum` の評価を通る。
- `sep = if sNoteLines st == 0 && noteLines > 0 then envSeparator env else 0`（309 行）
- `room = cap env st - sUsed st - 1 - reserve - sNoteLines st - sep`（310 行）: `lbNotes l` が空でも `cap env st`（[`State.hs:187-192`](https://github.com/tett23/golem/blob/312e6ac32/modules/golem-layout/src/Golem/Layout/Paginate/State.hs#L187-L192)）を評価する。
- `(shown, pending) = splitNotes room (lbNotes l)`（311 行）: 結果タプルを確保する。
- `sNoteLines = sNoteLines st + (if null shown && reserve > 0 then 0 else sep) + sum [c | (_, _, c) <- shown]`（315 行）: `shown` が空でもリスト内包表記の枠を扱う。
- `reverseAppend`（299-300 行、316-319 行）: 脚注、保留脚注、ラベル、索引マークの 4 フィールドすべてで呼ぶ。

注意すべき境界仕様として、315 行の `if null shown && reserve > 0 then 0 else sep` がある。
`lbNotes l` が空のときは `noteLines == 0` であるため `sep == 0` かつ `shown == []` となり、`reserve` の値にかかわらず `sNoteLines` は変化しない。
一方、`lbNotes l` が非空で `shown` が空のときは、`reserve > 0` なら `sep` を足さず、`reserve == 0` なら `sNoteLines st == 0` のときに `sep` を足す。

### 呼び出し元の全パターンがリスト畳み込みである事実

`Paginate.hs` における `putLine`（`putLineKeeping env 0`、[`State.hs:302-303`](https://github.com/tett23/golem/blob/312e6ac32/modules/golem-layout/src/Golem/Layout/Paginate/State.hs#L302-L303)）と `putLineKeeping` の呼び出し元をすべて確認した結果、例外なくリストに対する `foldl'` で使われていた。

- `placeLinesFrom`（[`Paginate.hs:990, 995`](https://github.com/tett23/golem/blob/312e6ac32/modules/golem-layout/src/Golem/Layout/Paginate.hs#L990)）: `foldl' (putLine env) st ls` および `foldl' (putLine env) st (take k ls)`
- `placeStanzaFrom`（[`Paginate.hs:1037`](https://github.com/tett23/golem/blob/312e6ac32/modules/golem-layout/src/Golem/Layout/Paginate.hs#L1037)）: `putVerses s = foldl' (putLine env) s . concat`
- `commitRuled`（[`Paginate.hs:1139`](https://github.com/tett23/golem/blob/312e6ac32/modules/golem-layout/src/Golem/Layout/Paginate.hs#L1139)）: `foldl' (\s' (j, l) -> putLineKeeping env (length ls - 1 - j + k2) s' l) st1 (zip [0 ..] ls)`（ここで `length ls` を毎行評価し、`zip [0 ..] ls` のタプルリストも割り当てている）
- `placeTable`（[`Paginate.hs:1187, 1189, 1201, 1227, 1233, 1309, 1321, 1332`](https://github.com/tett23/golem/blob/312e6ac32/modules/golem-layout/src/Golem/Layout/Paginate.hs#L1187)）: すべて `foldl' (putLine env)`

また、`cap env st`（[`State.hs:187-192`](https://github.com/tett23/golem/blob/312e6ac32/modules/golem-layout/src/Golem/Layout/Paginate/State.hs#L187-L192)）は `sCapacity`、`sAdjust`、`sBox` のみに依存しており、`putLineKeeping` はこれら 3 フィールドを変更しない。
したがって、リスト畳み込み全体で `cap env st` はループ不変である。

なお、`St` のフィールド（`sSlots`、`sNotes`、`sLabels`、`sMarks`、`sPendingNotes`）は `Paginate.hs`、`Paginate/BookParts.hs`、`Paginate/Cache.hs` から広く直接参照されている。
そのため、`St` 自体のレコード定義を分割すると変更範囲が複数モジュールへ広がる。

## 実装すること

`St` のレコード定義と既存 `putLine` および `putLineKeeping` の公開仕様を維持したまま、以下の 3 点を実装する。

### 1. バッチ更新関数 `putLines`、`putLinesKeeping`、`putLinesTake`、`putLinesReserveFrom` の追加

`Golem.Layout.Paginate.State` に、8 つの変更対象フィールドだけを正格な局所引数（`!used`、`!noteLines`、`!slots`、`!notes`、`!pending`、`!labels`、`!marks`、`!headingOnly`）として持ち回り、ループ終了時に一度だけ `St` を構築するバッチ更新関数を追加する。
ループ開始時に `capVal = cap env st` および `sepVal = envSeparator env` を一度だけ計算してループ外へ括り出す。

- `putLines :: Env -> St -> [LineBox] -> St`: `reserve = 0` で全行を配置する（`putLinesKeeping env 0`）。
- `putLinesKeeping :: Env -> Int -> St -> [LineBox] -> St`: 固定の `reserve` で全行を配置する。
- `putLinesTake :: Env -> Int -> St -> [LineBox] -> (St, [LineBox])`: 先頭から最大 `k` 行を配置し、残りのリストを `take k` と `drop k` の二重走査なしで返す。
- `putLinesReserveFrom :: Env -> Int -> St -> [LineBox] -> St`: `commitRuled` 用に、残り行数に合わせて `reserve` を毎行 1 ずつ減らしながら配置する。

入力リストが空のときは、元の `st` を一切複製せずにそのまま返す。

### 2. `stepLine`（および `putLineKeeping`）での空入力の高速経路と正格集計

バッチ更新の 1 行ステップと単一行の `putLineKeeping` で共通の内部ロジックを用い、以下の最適化を行う。

- `null (lbNotes l)` のとき、`noteLines`、`sep`、`room`、`splitNotes`、`cap env st` の計算および `sNotes` と `sPendingNotes` への `reverseAppend` をスキップする。
- `null (lbNotes l)` が偽のときは、`sum (map nbLines ...)` を `foldl' (\acc nb -> acc + nbLines nb) 0` へ、`sum [c | (_, _, c) <- shown]` を `foldl' (\acc (_, _, c) -> acc + c) 0` へ置き換え、中間リスト割当を避ける。
- `if null shown && reserve > 0 then 0 else sep`（[`State.hs:315`](https://github.com/tett23/golem/blob/312e6ac32/modules/golem-layout/src/Golem/Layout/Paginate/State.hs#L315)）の境界仕様をそのまま維持する。
- `null (lbLabels l)` および `null (lbMarks l)` のときは `reverseAppend` の呼び出しをスキップする。
- `putLine` と `putLineKeeping` は引き続きエクスポートし、既存の単一行呼び出し元（[`test/PageBreakingOptSpec.hs:413-415`](https://github.com/tett23/golem/blob/312e6ac32/modules/golem-layout/test/PageBreakingOptSpec.hs#L413-L415)、[`test/PaginateSpec.hs:1449`](https://github.com/tett23/golem/blob/312e6ac32/modules/golem-layout/test/PaginateSpec.hs#L1449) など）を壊さない。

### 3. `Paginate.hs` の呼び出し元をバッチ更新へ置換

以下の箇所をそれぞれ対応するバッチ更新関数へ置き換える。

- [`Paginate.hs:990`](https://github.com/tett23/golem/blob/312e6ac32/modules/golem-layout/src/Golem/Layout/Paginate.hs#L990): `putLines env st ls`
- [`Paginate.hs:995-996`](https://github.com/tett23/golem/blob/312e6ac32/modules/golem-layout/src/Golem/Layout/Paginate.hs#L995-L996): `let (stTaken, restLs) = putLinesTake env k st ls` とし、`st1 = foldl' (flip addUnmet) stTaken short`、`stepCol kp st1 (isStart && k == 0) restLs` へ置き換える（`take k ls` と `drop k ls` を廃止）。
- [`Paginate.hs:1037`](https://github.com/tett23/golem/blob/312e6ac32/modules/golem-layout/src/Golem/Layout/Paginate.hs#L1037): `putVerses s = putLines env s . concat`
- [`Paginate.hs:1139`](https://github.com/tett23/golem/blob/312e6ac32/modules/golem-layout/src/Golem/Layout/Paginate.hs#L1139): `RuledLines _ ls -> putLinesReserveFrom env (length ls - 1 + k2) st1 ls`（`zip [0 ..]` と毎回の `length ls` を廃止）
- [`Paginate.hs:1187, 1189, 1201, 1227, 1233, 1309, 1321, 1332`](https://github.com/tett23/golem/blob/312e6ac32/modules/golem-layout/src/Golem/Layout/Paginate.hs#L1187): `putLines env` へ置換

## 実装しないこと

- `St` の 39 フィールド定義の分割（`BookParts.hs`、`Cache.hs`、`Paginate.hs` へ変更が波及するため、本 ADR のバッチ更新後に割当がなお過大な場合に別 ADR で検討する）。
- `sSlots` のデータ構造変更（`[(Int, Slotted)]` から `Seq` や `Vector` への変更）。
- `Golem.Layout.Paginate.Physical.putLine`（[`Physical.hs:595`](https://github.com/tett23/golem/blob/312e6ac32/modules/golem-layout/src/Golem/Layout/Paginate/Physical.hs#L595)）の変更。
- `putBlock`（[`State.hs:324-343`](https://github.com/tett23/golem/blob/312e6ac32/modules/golem-layout/src/Golem/Layout/Paginate/State.hs#L324-L343)）の変更（今回のプロファイル上位表に現れていない）。
- 改ページ DP の探索回数や枝刈り条件の変更（`solveInterval` は割当 1.8% のため対象外）。

## 型とデータ構造

`St`、`Env`、`LineBox` の型定義は変更しない。
`Golem.Layout.Paginate.State` のエクスポートに以下の 4 関数を追加する。

```haskell
putLines :: Env -> St -> [LineBox] -> St
putLinesKeeping :: Env -> Int -> St -> [LineBox] -> St
putLinesTake :: Env -> Int -> St -> [LineBox] -> (St, [LineBox])
putLinesReserveFrom :: Env -> Int -> St -> [LineBox] -> St
```

内部では次の正格なアキュムレータ相当の値を関数引数として持ち回り、ループ終了時に 1 回だけ `St` を更新する。

```haskell
-- ループ中のみ保持し、関数引数のままワーカー/ラッパーで展開させる
-- (!used :: Int, !noteLines :: Int, !slots :: [(Int, Slotted)],
--  !notes :: [(NoteId, Int, Int)], !pending :: [(NoteId, Int, Int)],
--  !labels :: [Text], !marks :: [SrcSpan], !headingOnly :: Bool)
```

## 不変条件

- `I1`: 任意の `Env`、`reserve :: Int`、`St`、および `[LineBox]` に対して、`putLinesKeeping env reserve st ls` は `foldl' (putLineKeeping env reserve) st ls` と全 39 フィールドで等しい `St` を返す。
- `I2`: 任意の `Env`、`k :: Int`、`St`、および `[LineBox]` に対して、`putLinesTake env k st ls` は `(foldl' (putLine env) st (take k ls), drop k ls)` と全フィールドおよび残りリストで一致する。
- `I3`: 任意の `Env`、`k2 :: Int`、`St`、および `[LineBox]` に対して、`putLinesReserveFrom env (length ls - 1 + k2) st ls` は `foldl' (\s' (j, l) -> putLineKeeping env (length ls - 1 - j + k2) s' l) st (zip [0 ..] ls)` と一致する。
- `I4`: `lbNotes l` が空である行を配置するとき、`reserve` の値や `sNoteLines st == 0` の成否にかかわらず `sNoteLines`、`sNotes`、`sPendingNotes` は変化しない。
- `I5`: `lbNotes l` が非空で `noteLines > 0` かつ `splitNotes` の `shown` が空となる行を配置するとき、`sNoteLines st == 0` であれば `reserve > 0` なら `sep` を加算せず、`reserve == 0` なら `sep` を加算する（[`State.hs:315`](https://github.com/tett23/golem/blob/312e6ac32/modules/golem-layout/src/Golem/Layout/Paginate/State.hs#L315) の既存仕様）。

| 入力 | 期待 | 不変条件 |
| --- | --- | --- |
| 空の `[LineBox]` | 元の `St` を変更なく返す（`putLinesTake` は `(st, [])`） | `I1, I2, I3` |
| `k <= 0` または `k > length ls` の `putLinesTake` | `k <= 0` は `(st, ls)`、`k > length ls` は `(putLines env st ls, [])` を返す | `I2` |
| `lbNotes`、`lbLabels`、`lbMarks` がすべて空の複数行（`sHeadingOnly = True` から開始） | `sSlots` と `sUsed` が正しく進み、`sHeadingOnly` が `False` になる | `I1, I4` |
| `sNoteLines == 0`、`lbNotes` 非空、残り `room <= 0`（`shown == []`）で `reserve > 0` | `sNoteLines` は `0` のまま、全脚注が `sPendingNotes` に入る | `I1, I3, I5` |
| `sNoteLines == 0`、`lbNotes` 非空、残り `room <= 0`（`shown == []`）で `reserve == 0` | `sNoteLines` に `envSeparator env` が加算され、全脚注が `sPendingNotes` に入る | `I1, I5` |
| 1 行内に収まる脚注と次のページへ分割される脚注、およびラベルと索引マークが混在する複数行 | `sNotes`、`sPendingNotes`、`sLabels`、`sMarks` の順序と `sNoteLines` が従来の `foldl'` と一致する | `I1, I2, I3` |

## 受けいれ条件

- `A1`: `golem-layout`、`golem-typeset`、および `golem-driver` の全既存テストが通過する。
- `A2`: `manual` の PDF 出力 SHA-256 が変更前と一致する。
- `A3`: 実装の直前と直後に、同じ環境で `manual` を `dist-prof` および `-O1` で計測し、`docs/benchmarks/` に新しい記録を保存する。`$wputLineKeeping`（およびバッチ化した新関数群）の合計割当比率が実装の直前の基準から低下し、`manual` のヒープ総割当（`-O1`）も実装の直前の基準から減少することを確認する。文脈の 7.0% と 49.96 GB は `cef6d5e62` の値であり、[root ADR 0759](0759-linearize-remaining-quadratic-layout-helpers.md) の実装より前の基準である。

## テスト設計

- `modules/golem-layout/test/PaginateSpec.hs`（または新規の `PutLinesSpec.hs`）に以下のテストを追加する。
  - `root ADR 0765 I1: putLinesKeeping matches foldl putLineKeeping`: 空リスト、ノートなし複数行、ノート分割混在、ラベルと索引マーク混在で `putLinesKeeping` と従来の `foldl'` の全出力フィールド（`Eq` 相当の比較ヘルパー）の一致を検証する。
  - `root ADR 0765 I2: putLinesTake matches take and drop`: `k = -1, 0, 1, n, n + 1` の境界で `(st, rest)` の一致を検証する。
  - `root ADR 0765 I3: putLinesReserveFrom matches ruled lines fold`: 複数行の `RuledLines` と `k2 = 0, 2` で減少する `reserve` での一致を検証する。
  - `root ADR 0765 I4, I5: note separator edge cases`: `sNoteLines == 0` において、`lbNotes` 空、`lbNotes` 非空かつ `shown == []` で `reserve == 0` と `reserve > 0` の 3 ケースを検証する。
- `A2` と `A3` の確認は、実装 PR 作成前に `manual` の PDF SHA-256 比較および `dist-prof` と `-O1` による再計測を実施し、`docs/benchmarks/` に保存して確かめる。

## トレードオフ

- `putLineKeeping` のバッチ更新化により、`State.hs` 内に単一行版とバッチ版の 4 関数が増える。
  ただし、1 行分の状態遷移ロジックを内部関数に集約すれば重複は最小になり、`St` の 39 フィールドを全モジュールにわたって分割する改修に比べてリスクと差分が極めて小さい。
- `putLines` は段落やチャンク単位で `St` 複製を 1 回に減らすが、1 行ごとに 1 個ずつのチャンク（表の 1 行セルなど）では `St` 複製が 1 回残る。
  また、`sSlots` のコンスセル `(used, SLine lbId) : slots` とタプル自体の割当は残る。
  これらが再計測後もなお上位割当を占める場合は、`St` フィールド分割や `sSlots` 表現変更を別 ADR で判断する。

## 参考文献

- [2026-12-20 の GHC プロファイル調査](../research/2026-12-20-ghc-prof-manual-and-math-target-self.md)
- [State.hs:99-192](https://github.com/tett23/golem/blob/312e6ac32/modules/golem-layout/src/Golem/Layout/Paginate/State.hs#L99-L192)、[State.hs:299-354](https://github.com/tett23/golem/blob/312e6ac32/modules/golem-layout/src/Golem/Layout/Paginate/State.hs#L299-L354)
- [Paginate.hs](https://github.com/tett23/golem/blob/312e6ac32/modules/golem-layout/src/Golem/Layout/Paginate.hs)（990、995、1037、1139、1187、1189、1201、1227、1233、1309、1321、1332 行）
- [PageBreakingOptSpec.hs:413-415](https://github.com/tett23/golem/blob/312e6ac32/modules/golem-layout/test/PageBreakingOptSpec.hs#L413-L415)
- [PaginateSpec.hs:1449](https://github.com/tett23/golem/blob/312e6ac32/modules/golem-layout/test/PaginateSpec.hs#L1449)
