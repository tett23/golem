# ADR 0741: 改ページ DP と状態構築の二乗計算を解消し、arguments 回帰を改善する

Status: proposed

## 文脈

[docs/roadmap.md](../roadmap.md) の「一つの長い段落のレイアウトの二乗」は、[root ADR 0617](0617-join-neighbouring-texts-in-one-pass.md) で隣り合う地の文の結合を線形化した後も、`golem build` と `golem stats` に段落長に対する二乗計算が残っていると記録している。
その後、[2026-12-18 の性能調査](../research/2026-12-18-typesetting-performance-profile.md) が `pdf.layout` の急激な悪化（`manual` で `2.899s` から `34.878s`、ヒープ割り当て `56.71 GB`）の具体的な原因 3 箇所を特定した。
さらに [2026-12-19 の予算超過調査](../research/2026-12-19-budget-overrun-investigation.md) は、オープンな `budget-violation`（`#1518` PR CI 時間 `975s` 対 `<= 300s`、`#1576` 列挙時間和 `26.73s`/`38.81s` 対 `<= 30s`）の最優先（P0）対策として、`Paginate` 高速化と `parser-fmt-manuscripts (arguments)` の回帰修正（`8.57s` から `131.49〜191s`）を挙げた。

本 ADR は、`Paginate` 内の 3 つの二乗計算を線形または準線形へ改善し、結果の完全一致（順位タイブレークを含む）を保ったまま、`pdf.layout`、`golem-driver` テスト、および `enum-timings` を高速化する方針を定める。
あわせて、`parser-fmt-manuscripts (arguments)` の 16 倍回帰の切り分けと修正、および長い段落の性能を予算へ組み込むかの判断手順を定義する。

## 調査した事項

最新 `main`（`90c4c2ad4`）で次の実装箇所を直接確認した。

- `modules/golem-layout/src/Golem/Layout/Paginate/Decide.hs:313-322` の `fitting` は、各行で `last acc` を呼び、さらに `acc <> [ok]` でリスト末尾へ連結している。また `ok` が `False` になっても段落末尾まで走査し続ける。
- `modules/golem-layout/src/Golem/Layout/Paginate/Physical.hs:633-657` の `fitting`（633-643 行）と `fittingWrapped`（645-657 行）も同様に、各行で `last oks` と `oks <> [ok]` を実行し、早期終了していない。
- `modules/golem-layout/src/Golem/Layout/Paginate/State.hs:296-340` の `putSlot`（296-297 行）、`putLineKeeping`（303-318 行）、および `putBlock`（321-340 行）は、毎行 `sSlots st <> [...]`、`sNotes st <> shown`、`sPendingNotes st <> pending`、`sLabels st <> ...`、`sMarks st <> ...`、`sUnmet st <> tall` を末尾連結している。
- `modules/golem-layout/src/Golem/Layout/Paginate/State.hs:353-363` の `closePage` が、これらの蓄積リストを `PageOut` へ引き渡している。
- `modules/golem-layout/src/Golem/Layout/Paginate/Optimize.hs:62-81` の `pruneLayer` は `Eq key` のみを使い、`break (\m -> dpKey m == dpKey n) acc` による線形探索で重複マージを行っているため、層内の候補数 $K$ に対して $O(K^2)$ の比較が発生する。
- `modules/golem-layout/src/Golem/Layout/Paginate/Optimize.hs:37-38` の `dpRank` は呼ばれるたびに `reverse (dpDRev n)` を構築している。
- `modules/golem-layout/src/Golem/Layout/Paginate.hs:1400-1432` の `DPKeyGrid` は 30 フィールド（`dpgPage` から `dpgRemaining`）を持ち、`deriving stock (Eq)` のみを実装している（`Ord` なし）。
- `modules/golem-layout/src/Golem/Layout/Paginate.hs:1499` は `pageNums = Map.keys (Map.fromList [(poNumber c, ()) | c <- newPages])` で一意化を行い、`Optimize.hs:99` は `fin' = finished <> concatMap fst expanded` でリスト連結している。
- `modules/golem-typeset/src/Golem/Typeset/Memo.hs:61-63` の `trieAt` は 8 段の 8 分木を降下しており、2026-12-18 調査では CPU 稼働サンプルの 2.4% を占めた。
- 関連する実測値は 2026-12-18 調査（`6ba6ce1fd`）と 2026-12-19 調査（`d0f9971b7`）に基づく。`manual` の `pdf.layout` は `2.899s`（`84b13b6f0`）から `34.878s`（`6ba6ce1fd`）へ増加し、ヒープ割り当ては `31,384.7 MB` から `56,707.9 MB` へ増加した。
- 2026-12-19 調査（`d0f9971b7`）では、`parser-fmt-manuscripts (arguments)` が `50297605522` の `8.57s` から `50298650722`（[root ADR 0732](0732-switch-normal-typesetting-to-tett23-emet.md) 適用後）で `131.49s`（中央値 `151s`、範囲 `38〜191s`）へ急増した。`90c4c2ad4` における `arguments` の個別内訳プロファイルは未確認である。
- [root ADR 0617](0617-join-neighbouring-texts-in-one-pass.md) では、1024 文字を n 行並べた 1 段落で n=25、50、100 の `golem build` が `2.81s`、`11.2s`、`46.0s`、最大常駐メモリが `1.27GB`、`3.46GB`、`9.9GB` であった（同じ文字数の 100 段落では `0.54s`、`755MB`）。
- 現行 `docs/budgets.md:21-25` は、列挙範囲最大 `<= 10s`、列挙範囲和 `<= 30s`、PR CI 時間 `<= 300s`、キャッシュ合計 `<= 9999999999` バイト、テスト skip `<= 0` の 5 項目を持つ。

## 実装すること

### 1. `fitting` と `fittingWrapped` の早期終了付き正格な末尾再帰への変更

`Paginate/Decide.hs:313-322` の `fitting` および `Paginate/Physical.hs:633-657` の `fitting` と `fittingWrapped` を、蓄積リスト（`acc`、`oks`）を持たない正格な末尾再帰へ書き換える。
行が収まらなくなった時点で即座に件数を返し、段落末尾までの走査および `last` と末尾連結を廃止する。
これにより、1 回の呼び出しの計算量を段落長 $L$ に対する $O(L^2)$ から、収まる行数 $f$ に対する $O(f)$（最悪 $O(L)$）へ削減し、ヒープ割り当てを定数にする。

### 2. `Paginate/State.hs` の逆順蓄積と `closePage` での反転

`St` の `sSlots`、`sNotes`、`sPendingNotes`、`sLabels`、`sMarks`、`sUnmet` を、ページ構築中は逆順の `cons`（`x : xs`）または `reverseAppend` で蓄積する方式へ変更する。
`closePage`（`State.hs:353-363`）で `PageOut` を構築する時点でのみ `reverse` して正順へ戻す。
`sSlots` や `sNotes` を参照する既存箇所（`Paginate/Cache.hs`、`Paginate.hs:1441` の `dpKeyGrid`、`Paginate/State.hs` 内の `null` 判定など）は、正順が必要か否かを確認し、比較用のキーでは逆順のまま比較できるものはそのまま扱う。
これにより、1 ページ内行数 $S$ に対する $O(S^2)$ の再構築を $O(S)$ へ削減する。

### 3. `DPKeyGrid` の `Ord` 実装と `pruneLayer` の $O(K \log K)$ 化

`DPKeyGrid`（`Paginate.hs:1400-1432`）および内部の比較対象型に `Ord` を実装し、`pruneLayer`（`Optimize.hs:62-81`）を `Data.Map.Strict.fromListWith` を用いた $O(K \log K)$ のマージへ置換する。
あわせて、`sortOn dpRank` における `reverse (dpDRev n)` の重複計算を避けるため、`dpRank` 比較値を事前計算したペアでソートする。
同じ `DPKey` を持つ 2 ノードが同順位（`dpRank` が等しい）のときの勝者選択は、既存の `if dpRank n < dpRank m then n else m`（先に現れた側を保持）と同じ規則を `Map.fromListWith` の結合関数で厳密に保つ。
さらに、`solveInterval`（`Optimize.hs:99`）の `finished <> concatMap fst expanded` を逆順蓄積へ変えて終了時に反転（`pickWinner` の同順位規則を維持）し、`Paginate.hs:1499` の `pageNums` は `IntSet` または `Map.keys` 相当の軽量集合へ整理する。

### 4. `parser-fmt-manuscripts (arguments)` 回帰の切り分けと修正

`arguments` スイートの 60 テストが `8.57s` から `131〜191s` に膨張した原因を、プロファイルと個別テスト計測で特定する。
2026-12-19 調査で観測した通り [root ADR 0732](0732-switch-normal-typesetting-to-tett23-emet.md)（`tett23/emet` 組み込み切り替え）直後に急増しているため、`Golem.Emet.Embed` 呼び出し回数、FFI 初期化の重複、および入力ごとの再構築コストを切り分け対象とする。
特定した重複初期化または不要な再評価を排除し、`arguments` スイートを実行時間の回帰前の水準に近づける。
修正後に `arguments` の実測値を記録し、なお別要因で `Paginate` 以外のボトルネックが残る場合は切り出した小 ADR で追う。

### 5. 長い段落の性能再現計測と予算化判断

項目 1〜3 の実装後に、[root ADR 0617](0617-join-neighbouring-texts-in-one-pass.md) の 1024 文字 n 行（n=25、50、100）の `golem build` と `golem stats`、および 2026-12-18 調査の `manual` ビルドを再計測する。
二乗計算が解消されていること（n=25、50、100 の比が約 1:2:4 の線形範囲に収まること）を確認できた場合は、`docs/budgets.md` へ長い段落の性能予算を追加するかを数値に基づいて別 ADR で提案する。
まだ `pdf.layout` 以外に二乗が残っていた場合は、その箇所を新しい調査記録（`docs/research/`）に残し、`docs/roadmap.md` の項目を更新する。

## 実装しないこと

- 改ページ DP の目的関数、ペナルティ重み、`maxStates = 64`、または `dpRank` の優先順位仕様を変更しない（出力は完全一致させる）。
- `Golem.Typeset.Memo.trieAt` の平坦配列化（2026-12-18 調査の優先度 4、2.4%）は、本 ADR の効果計測後に必要性を判断し、本 ADR では含めない。
- `emet` や arm `sofel` のリリース成果物配布化、`tests-driver` の再分割、`scripts-macos` の OS 分離、`wasm` の予算見直しは、別 ADR で扱う（2026-12-19 調査の P1〜P3）。
- `docs/budgets.md` の既存予算値の緩和や削除は行わない。

## アルゴリズム変更の要点

変更前後の計算量とメモリ特性を次の表にまとめる。

| 対象 | 変更前 | 変更後 | 出力の不変性 |
| --- | --- | --- | --- |
| `Decide.fitting`、`Physical.fitting`、`Physical.fittingWrapped` | $O(L^2)$ 時間と $O(L^2)$ 割当 | $O(f)$ 時間と $O(1)$ 割当 | 戻り値の整数は全入力で同一 |
| `State.putSlot`、`putLineKeeping`、`putBlock` | $O(S^2)$ 時間と $O(S^2)$ 割当 | $O(S)$ 時間と $O(S)$ 割当 | `closePage` で反転した `PageOut` は同一 |
| `Optimize.pruneLayer` | $O(K^2)$ の `Eq` 比較 | $O(K \log K)$ の `Ord` 比較（`Map.fromListWith`） | 同順位時の勝者規則を含め同一 |
| `Optimize.solveInterval` の `finished` 蓄積 | 層ごとに先頭から再連結 | 逆順蓄積と終了時反転（`pickWinner` の同順位規則を維持） | 勝者ノードは同一 |

## 不変条件

- I1: `Decide.fitting`、`Physical.fitting`、`Physical.fittingWrapped` は、すべての入力 `(env, st, ls)` で変更前と同じ整数を返す。
- I2: `Paginate` の出力（全 `PageOut` のスロット、注、ラベル、マーク、未達一覧、ページ数、およびコスト）は、最適化の前後ですべての既存テスト、列挙範囲、および golden fixture でバイト一致または完全一致する。
- I3: `pruneLayer` は、同じ `DPKey` を持つノードが複数ある場合、厳密に `dpRank` が小さい側を保持し、同順位のときは先頭に近い側を保持する。
- I4: `1024` 文字を `n` 行並べた単一段落の `golem build` 実行時間とヒープ割り当ては、n=50 と n=100 の増加比が二乗（4 倍付近）ではなく線形（約 2 倍）の範囲へ縮小する。
- I5: 最適化後の `manual` PDF ビルドの `pdf.layout` 時間と RTS 総割り当て量は、2026-12-18 調査のベースライン（`34.878s`、`56,707.9 MB`）より減少する。

| 入力 | 期待 | 不変条件 |
| --- | --- | --- |
| 空の行リスト `[]` の `fitting` | `0` を返す | I1 |
| 1 行も入らない段での `fitting` | 先頭行で即座に停止し `0` を返す | I1 |
| 全行がちょうど収まる段での `fitting` | 行数 `L` を返す | I1 |
| 末尾 1 行だけあふれる段での `fitting` | `L - 1` を返す | I1 |
| 空のページで `closePage` を呼ぶ | 出力ページを追加しない | I2 |
| 複数行、複数注、複数ラベルを持つページでの `closePage` | 各リストの順序が変更前と一致する | I2 |
| 同一 `DPKey` で異なる `dpRank`、および同一 `dpRank` のノード列 | 最小ランクかつ最先出現ノードを保持する | I3 |
| 既存の列挙テスト全入力（`GOLEM_ENUM_*`） | 結果が変更前と完全一致する | I2 |
| 1024 文字 × n 行（n=25、50、100）の単一段落 | n 倍に対して時間とメモリがほぼ線形になる | I4 |

## 受けいれ条件

- A1: `golem-layout` の既存テストと列挙テスト、および `golem-driver` の全 golden PDF テストが、出力差分ゼロで通過する。
- A2: 最適化前後で `manual` PDF ビルドの `--timings` と `+RTS -T -s`、および [root ADR 0617](0617-join-neighbouring-texts-in-one-pass.md) の n=25、50、100 計測を採取し、新しい記録を `docs/benchmarks/` に保存する。
- A3: `parser-fmt-manuscripts (arguments)` の回帰原因を切り分けて改善し、CI の `arguments` 実行時間を記録する。改善後の PR CI での `#1518` および `#1576` の数値を再観測する。

## テスト設計

- `root ADR 0741 I1: fitting and fittingWrapped match reference results on boundary inputs`: `Decide.fitting`、`Physical.fitting`、`Physical.fittingWrapped` に対し、空、1 行不可、全行適合、1 行超過、注付き混在のケースで旧実装と同等の参照述語と一致することを確認する。
- `root ADR 0741 I2: reversed State accumulation produces identical PageOut order`: 複数行、複数注、ラベル、マーク、`TallHeading` を含むページで `closePage` 後の各フィールド順序が変更前と一致することを確認する。
- `root ADR 0741 I3: pruneLayer keeps minimum dpRank and preserves tie-breaking order`: 同一 `DPKey` の順不同列および同順位ペアを渡し、勝者と `dpIsGreedy` 保持を確認する。
- `root ADR 0741 I4: single long paragraph build scales linearly`（手動またはベンチマーク計測）: `root ADR 0617` と同じ 1024 文字 × n 行（n=25、50、100）を計測し、`docs/benchmarks/` に記録する。
- `root ADR 0741 I5: manual pdf.layout time and RTS allocation drop sharply`（ベンチマーク計測）: `golem build --target pdf --timings` と `+RTS -T -s` の計測結果を `docs/benchmarks/` に記録する。
- `root ADR 0741 A3`: 対象 CI ジョブ `parser-fmt-manuscripts (arguments)` の実行時間を PR の CI ログで検証する。

## トレードオフ

`St` の内部リストを逆順保持に変更すると、`sSlots` や `sNotes` を直接読むモジュール（キャッシュや DP キー構築）で順序の前提を精査する負担が生じる。
しかし、各ページで必ず発生する $O(S^2)$ 割り当てを除去する効果が大きく、変更自体は `closePage` 境界に閉じ込められる。

また、`DPKeyGrid` に `Ord` を実装すると、30 フィールドの辞書順比較が全ノードマージで走るため、比較順序を誤ると速度が出ない可能性がある。
フィールド比較は先頭に識別力の高い整数フィールド（`dpgPage`、`dpgColumn`、`dpgUsed`、`dpgNoteLines` など）を置くことで、大半の不等比較を早期終了させる。

## 参考文献

- [docs/roadmap.md](../roadmap.md)（「一つの長い段落のレイアウトの二乗」）
- [docs/budgets.md](../budgets.md)（現行 CI および列挙予算）
- [root ADR 0617](0617-join-neighbouring-texts-in-one-pass.md)（隣り合う地の文を一度に結ぶ）
- [root ADR 0655](0655-choose-page-breaks-by-dynamic-programming.md)（改ページを範囲ごとの動的計画法で選ぶ）
- [root ADR 0656](0656-optimise-page-breaks-per-spread.md)（見開きの左右のページの行の数の差と見開き単位の図版の距離を改ページのコストに入れる）
- [root ADR 0732](0732-switch-normal-typesetting-to-tett23-emet.md)（通常組版の `tett23/emet` 切り替え）
- [2026-12-18 の性能調査](../research/2026-12-18-typesetting-performance-profile.md)
- [2026-12-19 の予算超過調査](../research/2026-12-19-budget-overrun-investigation.md)
- `modules/golem-layout/src/Golem/Layout/Paginate/Decide.hs`、`Physical.hs`、`State.hs`、`Optimize.hs`、`Paginate.hs`、`modules/golem-typeset/src/Golem/Typeset/Memo.hs`（コミット `90c4c2ad4`）
