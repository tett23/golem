# ADR 0763: Golem.Typeset.Memo.trieAt のノード表現とキー階層を改善し、参照コストと保持量を削減する

Status: accepted

## 文脈

[GHC プロファイル調査（2026-12-20）](https://github.com/tett23/golem/blob/312e6ac32/docs/research/2026-12-20-ghc-prof-manual-and-math-target-self.md) において、`Golem.Typeset.Memo.trieAt`（[Memo.hs:61-63](https://github.com/tett23/golem/blob/312e6ac32/modules/golem-typeset/src/Golem/Typeset/Memo.hs#L61-L63)）は `manual` で CPU 時間の **9.8%**、割当の **1.7%** を占め、ヒープ保持プロファイル（`manual-hc.hp`）でも **113.8 MB（6.4%）** を保持していた。
これは `manual` の全関数中で `trailingSpaces` の `$wunsafeDrop`（12.8%）に次ぐ第 2 位の CPU ホットスポットである。

[root ADR 0253](0253-memoise-run-shaping-and-shorten-the-memo-key.md) と [root ADR 0255](0255-record-what-implementations-decided-on-2026-11-09.md) が役割番号と特徴の符号を短縮したが、`trieAt` は当時から約 5.8% 残り、現在は 9.8% まで拡大している。
[root ADR 0741](0741-eliminate-quadratic-layout-and-arguments-regression.md) は「実装しないこと」（0741:70）で `trieAt` の平坦配列化を効果計測の後へ先送りしており、本 ADR はその判断を引き継ぐ。
なお、9.8% などの比率は `cef6d5e62` の計測であり、`trailingSpaces` を消した [root ADR 0759](0759-linearize-remaining-quadratic-layout-helpers.md) の実装より前の値である。
そのため、本 ADR は、[root ADR 0034](0034-fewer-unsafe-perform-io.md) の純粋性（`unsafePerformIO` 不使用）を守ったまま、8 分木ノードの表現、キー値域ごとの階層深度、境界検査、および `textDigits` の割当を改善する設計を定める。

## 調査した事項

`main`（`312e6ac32`）の実コードとプロファイル結果を確認し、次の事実を確かめた。

### プロファイル上の呼び出し元と保持量

- `prof-manual.prof` において、`trieAt`（合計 9.7% CPU/1.5% alloc、95 箇所）の最大呼び出し元は `$wrunAt -> $wrunAtSqueezed -> loadPdfFonts2 -> golemFontProvider2 -> memoWith` の **5.3% CPU**（1,605,393 回）であった。
- 続く呼び出し元は `$wlookEnv -> $wcomposeEnv -> ... -> memoWith` の 3 箇所で、**1.2%**（1,686,485 回）、**1.1%**（1,211,888 回）、**0.8%**（1,532,002 回）であった（合算 **3.1%**）。
- 同じ `Memo.hs` の `shapingTextKey`（[91 行](https://github.com/tett23/golem/blob/312e6ac32/modules/golem-typeset/src/Golem/Typeset/Memo.hs#L91)）は **0.8% CPU/1.8% alloc** であった。
- 数学書 3 冊でも `trieAt` は `math-stats` で 2.0%/0.7%、`math-types` で 1.4%/0.5%、`math-category` で 1.2%/0.6% を占めた。
- `manual-hc.hp` では、`(23633)trie/memoWith/golemFo...` がピーク時 **113.8 MB（6.4%）** を保持していた。
  `prof-manual.prof` のコストセンター `23633` は `Golem.Project.Style.Types.$wpoly_go15` と記録されており、`--profiling-detail=late` の帰属によるラベルである可能性が高いため、実際に保持しているオブジェクト種別は `-hd` または `-hy` の再計測まで未確認である。

### 現行実装の構造的コスト

[Memo.hs:28-104](https://github.com/tett23/golem/blob/312e6ac32/modules/golem-typeset/src/Golem/Typeset/Memo.hs#L28-L104) および [FontProvider.hs:425-443](https://github.com/tett23/golem/blob/312e6ac32/modules/golem-typeset/src/Golem/Typeset/FontProvider.hs#L425-L443) の実装は次の構造になっている。

- `digitLimit`（[Memo.hs:28-29](https://github.com/tett23/golem/blob/312e6ac32/modules/golem-typeset/src/Golem/Typeset/Memo.hs#L28-L29)）は `1 shiftL (8 * 3)`（`2^24 = 16,777,216`）である。
- `Radix a`（[41 行](https://github.com/tett23/golem/blob/312e6ac32/modules/golem-typeset/src/Golem/Typeset/Memo.hs#L41)）は `Leaf a | Node !(V.Vector (Radix a))` の **固定深さ 8 の完全 8 分木** である。
  コメント（[38〜39 行](https://github.com/tett23/golem/blob/312e6ac32/modules/golem-typeset/src/Golem/Typeset/Memo.hs#L38-L39)）によれば、16 分木は開発者向けマニュアルでメモリが 10% 増え、4 分木は時間が 2% 増えたため、分岐数 8 が選ばれていた。
- 固定深さ 8 のため、`0`（`"body"` 役割、特徴数 `0`、空文字列）のような小さな整数でも常に 8 段（うち上位 6〜7 段は先頭 0 の枝）を辿り、ASCII 文字（`32..63` で上位 6 段、`64..126` で上位 5 段）、BMP の仮名や漢字（`0x3040..0x7FFF` で上位 3 段、`0x8000..0x9FFF` で上位 2 段）を余分に辿る。
  たとえば `"body"` 役割で特徴なし 1 文字のキー（4 要素）は毎回 32 段のポインタ追跡になり、10 文字の欧文単語（13 要素）は毎回 104 段になる。
- `Node !(V.Vector (Radix a))` は `V.Vector` のラッパー（オフセット、長さ、配列ポインタ）と `Array#` のヘッダを介して子ノードを参照するため、1 ノードあたり `Oct8` のような直列フィールド構造子より大きく、1 段ごとに間接参照が 1 回増える。
- `memoWith`（[70〜75 行](https://github.com/tett23/golem/blob/312e6ac32/modules/golem-typeset/src/Golem/Typeset/Memo.hs#L70-L75)）は `all (\d -> d >= 0 && d < digitLimit) ds` を走査してから `trieAt table ds` を呼んでおり、キーリスト `ds` を 2 回走査して先頭を保持する。
- `textDigits`（[78〜79 行](https://github.com/tett23/golem/blob/312e6ac32/modules/golem-typeset/src/Golem/Typeset/Memo.hs#L78-L79)）は `T.length t : map ord (T.unpack t)` で中間の `[Char]` を割り当てる。
- [FontProvider.hs:425-443](https://github.com/tett23/golem/blob/312e6ac32/modules/golem-typeset/src/Golem/Typeset/FontProvider.hs#L425-L443) は `advanceOf`、`pairKern`、`shapedOf` の 3 つの独立した `memoWith` 表を作り、`key = shapingTextKey (Map.keys roles)` と `unkey = fromShapingTextKey (Map.keys roles)` を共有する。

### 設計上の選択肢の比較

- **`IORef` と `IntMap` / `Map` による可変メモ表**:
  `unsafePerformIO` を必須とし、[root ADR 0034](0034-fewer-unsafe-perform-io.md) および `scripts/ci/unsafe-io.sh`（`scripts/ci/unsafe-io-allowed.txt`）に抵触する。
  さらに、`parPages` の並列描画で `atomicModifyIORef'` の競合が起きる。
- **純粋な `IntMap` / `Map` の持ち回し**:
  `LoadedFonts` の全フィールドと `golem-layout`、`golem-typeset` 全体の呼び出しを `State` または `IO` へ書き換える必要があり、変更範囲が過大である。
- **純粋な階層付き 8 分木（`Oct8` + `TieredRadix`）**:
  `unsafePerformIO` も新規パッケージ依存も使わず、既存の `memoWith` の公開シグネチャを保てる。
  `root ADR 0034` の純粋性とスレッド安全性を保ったまま、分岐数 8 を維持して先頭 0 の段と `V.Vector` の間接参照だけを削れる。

## 実装すること

`Memo.hs` の公開 API（`memoWith`、`digitLimit`、`textDigits`、`shapingTextKey`、`fromShapingTextKey`）と純粋性を保ったまま、次の 4 点を実装する。

1. **`V.Vector (Radix a)` を 8 フィールドの代数的データ型 `Oct8 a` へ置き換える**
   [Memo.hs:41](https://github.com/tett23/golem/blob/312e6ac32/modules/golem-typeset/src/Golem/Typeset/Memo.hs#L41) の `Node !(V.Vector (Radix a))` を `Node !(Oct8 (Radix a))` に置き換え、`V.unsafeIndex` を 0..7 の直接パターンマッチに書き換える。
   `Oct8` の 8 つの子フィールドは **必ず遅延（正格フラグ `!` なし）** とし、未参照の枝を展開しない性質を守る。
2. **値域のビット幅に応じた 8 階層の `TieredRadix a` を導入する**
   固定深さ 8 の単一木をやめ、整数 `d` を互いに素な 8 つの区間へ振り分けて最小の 8 進深さだけを辿る `TieredRadix a` に変更する。
   - 階層 0（`0 <= d < 8`）: 深さ **1**（`"body"` 役割、特徴数 0、長さ 0..7 で 8 倍浅い）
   - 階層 1（`8 <= d < 64`）: 深さ **2**（ASCII `32..63`、役割番号の一部、4 倍浅い）
   - 階層 2（`64 <= d < 512`）: 深さ **3**（ASCII `64..126`、Latin-1、2.7 倍浅い）
   - 階層 3（`512 <= d < 4,096`）: 深さ **4**
   - 階層 4（`4,096 <= d < 32,768`）: 深さ **5**（仮名 `0x3040..0x30FF`、CJK `0x4E00..0x7FFF`）
   - 階層 5（`32,768 <= d < 262,144`）: 深さ **6**（CJK `0x8000..0x9FFF`、BMP 記号、一部の BMP 外文字 `0x10000..0x3FFFF`）
   - 階層 6（`262,144 <= d < 2,097,152`）: 深さ **7**（`0x40000..0x10FFFF` の拡張漢字など）
   - 階層 7（`2,097,152 <= d < 16,777,216`）: 深さ **8**（`digitLimit` 上限）
3. **範囲検査を `trieAtOr` に統合し、2 パス走査をなくす**
   `memoWith`（[70〜75 行](https://github.com/tett23/golem/blob/312e6ac32/modules/golem-typeset/src/Golem/Typeset/Memo.hs#L70-L75)）の `all (\d -> d >= 0 && d < digitLimit) ds` を廃止し、`trieAtOr :: Trie a -> [Int] -> a -> a` が各要素を消費しながら `d >= 0 && d < digitLimit` を検査し、範囲外の要素に出会った時点で即座にフォールバック `f k` を返す。
4. **`textDigits` の `[Char]` 中間割当をなくす**
   [Memo.hs:79](https://github.com/tett23/golem/blob/312e6ac32/modules/golem-typeset/src/Golem/Typeset/Memo.hs#L79) の `T.length t : map ord (T.unpack t)` を `T.length t : T.foldr (\c acc -> ord c : acc) [] t` へ変更し、`[Char]` の割当を除く。

### キャッシュの寿命、上限、および無効化方針

純粋な遅延 trie では実行中に要素を破棄（LRU 等）できないため、キャッシュの寿命と上限を次の規則で管理する。

- メモ表の寿命は、それを返した `LoadedFonts` の生存期間（1 回のビルド）に一致し、`finish` 完了後に GC で全領域が回収される。
- ディスクキャッシュ（`GalleyCache`）へは保存しないため、ビルドをまたぐ無効化は不要である。
- 各要素が `[0, digitLimit)` の範囲外であるキー（非 ASCII の OpenType 特徴など）は従来どおり表へ保存せず、毎回計算して返す。
- 並列評価時は可変状態を持たないためロックや無効化が不要であり、同一キーの同時評価は最悪でも純粋な計算を 2 回行うだけで決定論的な結果を返す。

## 実装しないこと

- `IORef`、`STRef`、`unsafePerformIO`、`HashTable`、または `IntMap`/`Map` を用いた可変メモ表への変更（[root ADR 0034](0034-fewer-unsafe-perform-io.md) と `scripts/ci/unsafe-io.sh` に反する）。
- LRU 等の保持上限（eviction）の導入（可変状態なしには実装できず、1 ビルド寿命で十分である）。
- `golem-typeset.cabal` への新規依存パッケージ（`primitive` 等）の追加。
- [FontProvider.hs:425-437](https://github.com/tett23/golem/blob/312e6ac32/modules/golem-typeset/src/Golem/Typeset/FontProvider.hs#L425-L437) における `advanceOf`、`pairKern`、`shapedOf` の 3 表の統合。
  本 ADR の効果計測後に `trieAt` がまだ主要コストとして残る場合に別 ADR で検討する。
- `shapingTextKey` および `fromShapingTextKey` の符号仕様そのものの変更（[root ADR 0253](0253-memoise-run-shaping-and-shorten-the-memo-key.md)、[root ADR 0255](0255-record-what-implementations-decided-on-2026-11-09.md) との互換を維持する）。

## 型とデータ構造

`modules/golem-typeset/src/Golem/Typeset/Memo.hs` の内部型を次のとおり変更する。
`Oct8` のフィールドと `TieredRadix` の階層フィールドは、未参照領域を評価しないためすべて遅延のままにする。

```haskell
-- | Eight lazy children for a base-8 node without Vector wrapper overhead (root ADR 0763).
data Oct8 a = Oct8 a a a a a a a a

data Radix a
  = Leaf a
  | Node !(Oct8 (Radix a))

-- | Disjoint octal-depth tiers covering [0, 2^24) without leading-zero chains (root ADR 0763).
data TieredRadix a = TieredRadix
  (Radix a) -- tier 0: [0, 8), depth 1
  (Radix a) -- tier 1: [8, 64), depth 2
  (Radix a) -- tier 2: [64, 512), depth 3
  (Radix a) -- tier 3: [512, 4096), depth 4
  (Radix a) -- tier 4: [4096, 32768), depth 5
  (Radix a) -- tier 5: [32768, 262144), depth 6
  (Radix a) -- tier 6: [262144, 2097152), depth 7
  (Radix a) -- tier 7: [2097152, 16777216), depth 8

data Trie a = Trie a (TieredRadix (Trie a))
```

`trieAtOr` は `d` の値域から対応する階層を選び、その階層の深さ分だけ `radixAtDepth` で下降する。
なお、`tier 0` なら `Oct8` の 1 回のパターンマッチで `Leaf` に到達し、`d < 0 || d >= digitLimit` なら即座にフォールバック値を返す。
単射性は、8 つの階層が `[0, 2^24)` を互いに素に分割し、各階層内の `d` の `k` 桁 8 進表現が一意であることから保証される。

## 不変条件

- I1: 任意の `encode`、`decode`、`f`、およびキー `k` について、`memoWith encode decode f k` の結果は `f k` に等しい。
- I2: すべての要素が `[0, digitLimit)` に入る同一キーを複数回参照したとき、`f` は 1 回だけ評価され、未参照のキーおよび範囲外の要素を含むキー（`< 0` または `>= digitLimit`）は記憶されない。
- I3: 8 つの階層境界（`0`、`7`、`8`、`63`、`64`、`511`、`512`、`4095`、`4096`、`32767`、`32768`、`262143`、`262144`、`2097151`、`2097152`、`16777215`）のどの組に対しても、異なる整数 `d1 /= d2` が同じ葉を参照しない（単射性）。
- I4: `textDigits t` の結果は変更前の `T.length t : map ord (T.unpack t)` とすべての `Text` で一致する。
- I5: 並列スレッドから同一キーと異なるキーを同時に参照しても、例外や値の混入が起きず、逐次実行と同じ結果を返す。

| 入力 | 期待 | 不変条件 |
| --- | --- | --- |
| 空キー `[]` | `Trie` の先頭値が返り、2 回目は再評価されない | I1, I2 |
| 階層 0 の境界 `0` と `7` | 深さ 1 で衝突せずに別々の値が保持される | I2, I3 |
| 階層境界の隣接値（`7` と `8`、`63` と `64`、`511` と `512`、`4095` と `4096`、`32767` と `32768`、`262143` と `262144`、`2097151` と `2097152`） | 互いに異なる階層へ割り当てられ、衝突しない | I3 |
| 上限ちょうど `digitLimit - 1`（`16,777,215`） | 階層 7 で記憶され、2 回目は再評価されない | I2, I3 |
| 範囲外の値 `-1`、`digitLimit`、`maxBound`（または先頭が有効で途中が範囲外の列） | 記憶されずに毎回 `f k` を計算する | I1, I2 |
| 空文字列、ASCII、仮名、CJK、サロゲートペア相当の非 BMP 文字（U+10FFFF）を含む `Text` | 変更前の `textDigits` と一致し、正しくメモ化される | I1, I4 |
| 複数スレッドからの同時参照 | 決定論的に同じ値を返し、クラッシュしない | I5 |

## 受けいれ条件

- A1: `golem-typeset`（`MemoSpec` を含む）および `golem-driver` の全既存テストが通り、`manual` および数学書 3 冊の PDF 出力バイト列が変更前と一致する。
- A2: `manual` の `dist-prof` `.prof` において、実装直前の基準の `trieAt` と比べ、`trieAtOr` と `radixAtDepth` の `%time` の合計を 40% 以上減らす。
- A3: `manual` の `dist-prof` `+RTS -l -hc -s` において、`trie/memoWith` 経路のピーク保持量が実装直前の基準（`cef6d5e62` では **113.8 MB**）より減少する。
  あわせて `-hd` または `-hy` を採取し、CC `23633`（`$wpoly_go15`）の保持対象の正体を記録する。
- A4: `scripts/ci/unsafe-io.sh` が終了コード 0 で通り、`golem-typeset.cabal` に新しい依存パッケージが追加されていない。

## テスト設計

先に書いて失敗することを確かめてから実装するテストは次のとおりである。

- `modules/golem-typeset/test/MemoSpec.hs` に `root ADR 0763 I2, I3: tiered radix boundaries are distinct and memoised` を追加し、境界表の 8 階層すべての下端と上端（`0, 7, 8, 63, 64, 511, 512, 4095, 4096, 32767, 32768, 262143, 262144, 2097151, 2097152, digitLimit - 1`）について値の衝突がないことと、2 回目の参照で再評価されないことを検証する。
- `MemoSpec.hs` に `root ADR 0763 I2: out-of-range digit after valid prefix is not memoised` を追加し、`[0, -1]` や `[1, digitLimit]` のような先頭が有効で途中が範囲外のキーでも、`trieAtOr` がフォールバック値を返し記憶しないことを検証する。
- `MemoSpec.hs` に `root ADR 0763 I4: textDigits via T.foldr matches unpack` を追加し、Hedgehog で生成した任意の Unicode 文字列（空、BMP、非 BMP を含む）について `textDigits t === T.length t : map ord (T.unpack t)` を検証する。
- `MemoSpec.hs` に既存の `memoTests` すべてを通したうえで、未参照キーが評価されないことと並列参照の整合（`root ADR 0763 I5`）を確認する。

実装後に実行して記録する確認は次のとおりである。

- `root ADR 0763 A1: output byte parity` として、`manual` および数学書 3 冊の PDF の SHA-256 を比較する。
- `root ADR 0763 A2, A3: profile and heap comparison` として、[root ADR 0760](0760-profile-manual-closures-and-math-target-self.md) と同じ `dist-prof` 条件で `trieAt` の `%time`、`%alloc`、および `manual-hc.hp` の保持量変化を `docs/benchmarks/` に記録する。

## トレードオフ

- `Oct8` と `TieredRadix` の定義および `radixAtDepth` のパターンマッチは現行の `V.Vector` 実装よりコード行数が数十行増える。
  しかし、分岐と深さがコンパイル時に展開されて `V.unsafeIndex` の間接参照が消え、ノードあたりのメモリも削減される。
- `TieredRadix` は 8 階層を先頭で分岐させるため、2^21 以上の極めて大きな整数だけを使う場合には `TieredRadix` の分岐が 1 段余分になる。
  ただし、実際の組版キーの大部分は役割（0〜数十）、特徴数（0〜数個）、長さ（0〜数十）、ASCII（32〜126）、BMP の仮名と漢字（`0x3040..0x9FFF`）であり、平均の下降段数は減る。
- 純粋な遅延 trie のままでは極端に大きな文書でもビルド中の自動破棄ができない。
  ただし、実際の `manual` 規模でも寿命は 1 ビルドに閉じており、純粋性とロックフリーの並列性を犠牲にする `IORef` 化よりも安全である。

## 参考文献

- [GHC プロファイル調査（2026-12-20）](https://github.com/tett23/golem/blob/312e6ac32/docs/research/2026-12-20-ghc-prof-manual-and-math-target-self.md)
- [root ADR 0034](0034-fewer-unsafe-perform-io.md)
- [root ADR 0253](0253-memoise-run-shaping-and-shorten-the-memo-key.md)
- [root ADR 0255](0255-record-what-implementations-decided-on-2026-11-09.md)
- [root ADR 0760](0760-profile-manual-closures-and-math-target-self.md)
- [Memo.hs:1-174](https://github.com/tett23/golem/blob/312e6ac32/modules/golem-typeset/src/Golem/Typeset/Memo.hs#L1-L174)
- [FontProvider.hs:425-443](https://github.com/tett23/golem/blob/312e6ac32/modules/golem-typeset/src/Golem/Typeset/FontProvider.hs#L425-L443)
- [MemoSpec.hs:1-153](https://github.com/tett23/golem/blob/312e6ac32/modules/golem-typeset/test/MemoSpec.hs#L1-L153)
- [unsafe-io-allowed.txt:1-24](https://github.com/tett23/golem/blob/312e6ac32/scripts/ci/unsafe-io-allowed.txt#L1-L24)
- [root ADR 0741](0741-eliminate-quadratic-layout-and-arguments-regression.md)
- [root ADR 0759](0759-linearize-remaining-quadratic-layout-helpers.md)
