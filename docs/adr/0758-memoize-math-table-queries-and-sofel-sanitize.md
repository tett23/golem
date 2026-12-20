# ADR 0758: MATH テーブル問い合わせのグリフ単位メモ化および sofel 側サニタイズ結果のキャッシュ

Status: accepted-pending

## 文脈

[組版ホットスポットの実測プロファイルとコード分析（2026-12-20）](../research/2026-12-20-typesetting-hotspot-analysis.md) において、数学書 3 冊（`samples/math/category`、`types`、`stats`）の `pdf.prepare.self` は全体の `32.3%` から `69.9%`（`2.055s` から `5.323s`）を占めた。
`sample` プロファイルでは、`sofel_font::math_sanitize::Ctx::math` が `math-category` で 1,462 件（`18.4%`）、`math-types` で 868 件（`17.3%`）、`math-stats` で 1,306 件（`20.5%`）観測され、`sofel` 全体では `34.7%` から `38.7%` に達していた。
さらに `math-types` は TikZ ブロックが 4 個しかない一方でインライン数式が 2,026 個あり、`pdf.prepare.self` の支配的要因が TikZ ではなく OpenType `MATH` テーブルの繰り返しサニタイズであることが確認された。

この問題は Golem 側の短期対策と `tett23/sofel` 側の中期対策の二段に分けて解消する。
短期対策では、ピン版 `sofel` を更新せずに Golem 側の `fontMathTable` と `Font` で問い合わせ結果をメモ化し、同一フォントかつ同一グリフに対する重複 FFI 呼び出しを削減する。
中期対策では、`tett23/sofel` 側の `Font` 構築時に `MATH` テーブルのサニタイズ判定を 1 回だけ行う形へ改め、未キャッシュの初回問い合わせでもテーブル全体の再サニタイズを起こさないようにする。
本 ADR は、短期対策のメモ化仕様、スレッド安全性、およびメモリ上限と、中期対策の外部リポジトリ境界を定める。

## 調査した事項

対象コミット `cef6d5e62` の Golem と、ピン版 `sofel`（`fd98015e8fb2399c91abb00666a9c2ee04f02b70`）で次の事実を直接確認した。

- `modules/golem-font/src/Golem/Font.hs:866-907` の `fontMathTable` は `constants`（56 個）だけを遅延リストで保持する一方、`mtItalics`（885 行）、`mtTopAccent`（886 行）、`mtExtended`（887 行）、`mtKern`（888 行）、`mtVariants`（889-891 行）、`mtAssembly`（892-900 行）、`mtMinOverlap`（901 行）を毎回 C FFI へ渡している。
- `modules/golem-font/src/Golem/Font.hs:884` の `mtConstant` は `constants !! i` で参照し、かつ `fontMathTable` が呼ばれるたびに `has` と 56 個の `constants` を C FFI から読み直している。
- `modules/golem-typeset/src/Golem/Typeset/Math.hs:37-41` の `mathFontOf` は呼び出しごとに `fontMathTable font` を呼んでおり、`modules/golem-typeset/src/Golem/Typeset/Draw.hs:1420`、`modules/golem-typeset/src/Golem/Typeset/Flow/Build.hs:134, 1181`、`modules/golem-typeset/src/Golem/Typeset/Flow/Types.hs:1154`、`modules/golem-typeset/src/Golem/Typeset/Tikz.hs:87, 318, 417` から繰り返し呼ばれている。
- `modules/golem-font/cbits/golem/golem_font.c:892-977` の `golem_font_math_*` は、各関数から直接 `sofel_math_*` を呼んでおり、C 側のキャッシュを持たない。
- `modules/golem-font/golem-font.cabal:25-31` より、`golem-font` の依存先は `array`、`base`、`bytestring`、`containers`、`text` である。
- ピン版 `sofel`（`fd98015e8fb2399c91abb00666a9c2ee04f02b70`）の `crates/sofel-font/src/layout_query.rs:96-103` の `fn math(&self)` は、すべての `MATH` 問い合わせ（178、405、440、449、465、549、613 行目）のたびに `crate::math_sanitize::sane(data)` を実行している。
- ピン版 `sofel` の `crates/sofel-font/src/lib.rs:285-306, 689-692` では、`struct Font<'a>`（`Copy`）が `BASE` テーブルを `Font::new` 時点で `base_sanitize::sane(d)` に通して `base: Option<Base<'a>>` として保持している先例がある。
- ピン版 `sofel` の `crates/sofel-font/src/math_sanitize.rs:1` のコメントが示すとおり、現在の毎回チェックは `sofel ADR 0091` で定められている。

## 実装すること

### 1. 短期対策: Golem 側 `Font` 単位の `MathTable` 共有とメモ化

`modules/golem-font/src/Golem/Font.hs` の `Font` 型に `MATH` キャッシュを 1 つ持たせ、同一の `Font` に対するすべての `fontMathTable` 呼び出しが同じ `MathTable` と同じメモ化状態を共有するようにする。

1. `loadRest`（`modules/golem-font/src/Golem/Font.hs:291-323`）で `c_mathHas` を 1 回だけ確認し、値が 0 の場合は `fontMathTable` が常に `Nothing` を返すようにする（`MATH` を持たないフォントの追加メモリを最小化する）。
2. `MATH` を持つフォントでは、`loadRest` で `c_mathConstant` の 56 要素を `UArray Int Int`（`bounds = (0, 55)`）に、`c_mathMinOverlap` の横と縦の 2 要素を正格値 `(Int, Int)` に事前読み込みし、`mtConstant` と `mtMinOverlap` の FFI 再呼び出しを排除する。
3. 有限ドメインのグリフ別問い合わせ（`mtItalics`、`mtTopAccent`、`mtExtended`、`mtVariants`、`mtAssembly`）は、`IORef (IntMap ...)` を `atomicModifyIORef'` で更新するスレッド安全なメモ化テーブルを `Font` 単位に持つ。`mtVariants` と `mtAssembly` は水平と垂直で別の `IORef (IntMap ...)` を持ち、32 ビット環境（`wasm32`）でのキーのオーバーフローを避ける。
4. 任意の高さ `height` を引数に取る `mtKern` は入力ドメインが非有界であるため、`Font` 単位の上限付きキャッシュ `MATH_KERN_CACHE_CAP = 4096`（`IORef (Map.Map (Int, Int, Int) Int)` と件数カウンタ）を設ける。上限に達した時点で新規登録を打ち切るか、既存エントリを入れ替えて上限 `4096` を超えないようにする（どちらの場合も戻り値は FFI 結果と一致し決定性は変わらないが、メモリ上限を厳密に守る）。
5. すべてのキャッシュ関数は、`gid` が `[0, numGlyphs - 1]` の範囲外のときにメモ化テーブルへ書き込まず、キャッシュなしの FFI 結果（`0`、`Nothing`、`False`、`[]`、`([], 0)`）を直接返す。
6. 既存の `MathTable` 型および `fontMathTable :: Font -> Maybe MathTable` の公開シグネチャは変更しない。

### 2. 中期対策: `tett23/sofel` 側での `MATH` サニタイズ結果のキャッシュ

別リポジトリ `tett23/sofel` において、`crates/sofel-font/src/lib.rs:285-306` の `Font<'a>` へ `base: Option<Base<'a>>` と同じ形で `math: Option<Math<'a>>`（または `Copy` を保つためにサニタイズ済みの `&'a [u8]` スライス）を保持させる提案 ADR を起こす。

- `Font::new`（または初回構築経路）で `MATH` テーブルに対して `math_sanitize::sane(data)` を 1 回だけ実行し、`layout_query.rs:96-103` の `fn math(&self)` は保持済みの判定結果を返すだけにする。
- `sofel ADR 0091` が定める HarfBuzz サニタイザの採否規則そのものは変更しない。変えるのは「問い合わせごとに毎回再計算する」から「不変なフォントバイト列あたり 1 回検証する」への評価タイミングのみとする。
- `sofel` 側の変更と新バージョンリリース後、Golem の別 PR で `scripts/fetch-sofel.sh` のピンを更新する。
- 中期対策が入った後も、Golem 側の短期メモ化（FFI 往復と `sofel_math_*` の再評価削減）は有効に機能し続けるが、メモリ使用量や保守性の観点から必要であれば後続の計測で整理を判断する。

## 実装しないこと

- 本 ADR の短期実装フェーズでは `tett23/sofel` のコード変更および `scripts/fetch-sofel.sh` のピン更新は行わない。
- `Golem.Typeset.Math` の組版アルゴリズムおよび `MathTable` の公開インタフェースは変更しない。
- `math-stats` だけで観測された `target.self`（`1.304s`）の原因切り分けと最適化は本 ADR の対象外とする。
- `docs/budgets.md` へのビルド時間予算の追加は行わない。

## 型とデータ構造

`modules/golem-font/src/Golem/Font.hs` の `Font` レコードに内部フィールドを追加する（`MathCache` はモジュール外へ export しない）。

```haskell
data DirCache a = DirCache
  { dcHoriz :: !(IORef (IntMap.IntMap a)),
    dcVert :: !(IORef (IntMap.IntMap a))
  }

data MathCache = MathCache
  { mcConstants :: !(UArray Int Int),
    mcMinOverlap :: !(Int, Int),
    mcItalics :: !(IORef (IntMap.IntMap Int)),
    mcTopAccent :: !(IORef (IntMap.IntMap (Maybe Int))),
    mcExtended :: !(IORef (IntMap.IntMap Bool)),
    mcVariants :: !(DirCache [(Int, Int)]),
    mcAssembly :: !(DirCache ([MathPart], Int)),
    mcKern :: !(IORef (Int, Map.Map (Int, Int, Int) Int))
  }

-- Font レコードへの追加フィールド
fontNumGlyphs :: !Int
fontMathCache :: !(Maybe MathCache)
```

`mcVariants` と `mcAssembly` は `DirCache` により水平（`vertical == False`）と垂直（`vertical == True`）の `IntMap` を分離し、`0 <= gid && gid < fontNumGlyphs f` の `gid` をそのままキーに用いる。
そのため、64 ビット環境だけでなく 32 ビット環境（`wasm32`）でもキーのオーバーフローは起きない。

`mcKern` のタプル第 1 要素は登録済み件数であり、`MATH_KERN_CACHE_CAP = 4096` を上限とする。
件数が `4096` 以上になった後の未登録キーは FFI の結果を返すだけでマップへ挿入しないため、`Map.size` は常に `4096` 以下に保たれる。
この方針であれば、キャッシュからの退避に伴うロックや順序管理を持たずに上限を守れる。

## 境界の整理（Golem と `tett23/sofel`）

| 項目 | 短期（Golem リポジトリ） | 中期（`tett23/sofel` リポジトリ） |
| --- | --- | --- |
| 変更対象 | `modules/golem-font/src/Golem/Font.hs` | `crates/sofel-font/src/lib.rs`、`layout_query.rs` |
| ピン更新 | 不要（`fd98015e` のまま） | 必要（新リリースと `scripts/fetch-sofel.sh` 更新） |
| 必要な ADR | 本 ADR（`root ADR 0758`） | `tett23/sofel` 側の ADR（`sofel ADR 0091` の更新） |
| 削減対象 | 同一 `(font, gid)` の重複 FFI、`c_mathHas` と `c_mathConstant` の再読み込み | 未キャッシュ初回問い合わせや `mtKern` 上限外の再サニタイズ |

## 不変条件

- I1: 任意の `MATH` を持つフォントおよび任意の入力に対して、`fontMathTable` の各フィールド（`mtConstant`、`mtItalics`、`mtTopAccent`、`mtExtended`、`mtKern`、`mtVariants`、`mtAssembly`、`mtMinOverlap`）の戻り値はキャッシュなしの C FFI 呼び出し結果と全要素一致する。
- I2: `MATH` テーブルを持たないフォントでは、`fontMathTable` は常に `Nothing` を返し、キャッシュ用の `IORef` や配列を確保しない。
- I3: 同一フォントの `MathTable` 問い合わせを複数スレッド（複数 GHC Capability）から同時に実行しても、データ競合や例外が起きず、単一スレッド実行と一致する。
- I4: `fontMathTable f` を複数回呼んでも、`c_mathHas`、`c_mathConstant`（56 要素）、および `c_mathMinOverlap`（2 要素）は `loadRest` 時の 1 回しか実行されない。
- I5: 範囲外のグリフ ID（`gid < 0` または `gid >= numGlyphs`）や `mtConstant` の範囲外インデックス（`i < 0` または `i >= 56`）に対してはキャッシュへ書き込まず、既存と同じ既定値（`0`、`Nothing`、`False`、`[]`、`([], 0)`）を返す。
- I6: `mcKern` の保持件数は任意の異なる `(gid, corner, height)` 列を入力しても常に `MATH_KERN_CACHE_CAP`（`4096`）以下に保たれる。

| 入力 | 期待 | 不変条件 |
| --- | --- | --- |
| `MATH` テーブルなしのフォント | `fontMathTable f == Nothing` かつ `fontMathCache == Nothing` | I2 |
| `mtConstant (-1)` と `mtConstant 56` | `0` を返し、配列境界外アクセスを起こさない | I1, I5 |
| `mtItalics`、`mtTopAccent`、`mtExtended` への範囲外 `gid` | それぞれ `0`、`Nothing`、`False` を返し、キャッシュを増やさない | I1, I5 |
| `mtKern` へ 5,000 通りの異なる `height` | 全戻り値が FFI 結果と一致し、`mcKern` のサイズは `4096` 以下 | I1, I6 |
| 同一フォントを複数スレッドから同時問い合わせ | 競合せず、単一スレッド実行結果と一致 | I1, I3 |
| `fontMathTable f` の複数回呼び出し | 共有の `MathCache` を返し、初期化値が再計算されない | I1, I4 |

## 受けいれ条件

- A1: `golem-font` および `golem-typeset` の全テストスイートが通過し、数学書 3 冊（`samples/math/category`、`types`、`stats`）の `--target pdf` 出力バイト列が変更前と一致する。
- A2: 短期対策の適用後、数学書 3 冊のウォーム計測（`golem build --target pdf --timings`、n=3 中央値）で `pdf.prepare.self`（ベースライン `math-category` `5.323s`、`math-types` `4.244s`、`math-stats` `2.055s`）および `sample` 上の `sofel math_sanitize` 比率（ベースライン `17.3%` から `20.5%`）が有意に削減される（目標: `math_sanitize` 比率 50% 以上削減）。
- A3: `tett23/sofel` の中期対策 ADR の起案と上流実装が完了した後のピン更新では、数学書 3 冊の `sample` 上で `sofel math_sanitize` 比率が `1%` 未満まで低下することを確認する。

## テスト設計

- `root ADR 0758 I1: memoized MathTable matches direct FFI`: `MATH` テーブルを持つフィクスチャフォントで、全 8 フィールドの繰り返し問い合わせ結果が直接呼び出し（および変更前）と一致することを検証する。
- `root ADR 0758 I2: non-math font returns Nothing`: `MATH` テーブルを持たないフォントで `fontMathTable` が `Nothing` を返すことを検証する。
- `root ADR 0758 I3: concurrent MathTable queries`: `modules/golem-font/test/ConcurrencySpec.hs` で複数スレッドから `mtItalics`、`mtTopAccent`、`mtExtended`、`mtKern`、`mtVariants`、`mtAssembly` を並列に呼び出し、単一スレッド結果との一致を検証する。
- `root ADR 0758 I4: repeated fontMathTable shares cache`: 同一 `Font` に対して `fontMathTable` を複数回呼んでも全フィールドが一貫して同じ値を返すこと、およびベンチマークまたは呼び出し回数確認で初期化の再実行がないことを確かめる。
- `root ADR 0758 I5: out-of-range glyph and constant indices`: `mtConstant (-1)`、`mtConstant 56`、負の `gid`、および `numGlyphs` 以上の `gid` が既定値を返すことを検証する。
- `root ADR 0758 I6: mtKern cache stays bounded`: 5,000 通りの異なる `height` を `mtKern` へ渡した後に、キャッシュ内部件数が `4096` 以下であることと戻り値の一致を検証する（公開 API を変えないため、テスト用の内部の補助関数経由で件数を読む）。
- `root ADR 0758 A2: math books pdf.prepare.self and math_sanitize`: 実装後に数学書 3 冊のウォーム 3 回の中央値と `sample` を採取して記録する（一回限りの確認であり `docs/budgets.md` には追加しない）。

## トレードオフ

Golem 側 `Font` に `MathCache` を保持すると、`MATH` テーブルを持つ数式フォント 1 書体あたり、参照されたグリフ数に比例した `IntMap` のメモリを消費する。
ただし、数式フォントは通常 1 文書あたり少数であり、最も大きくなりやすい `mtKern` も上限 `4096` エントリに制限するため、常駐メモリ増加は小さい。
また、`IORef` の更新に `atomicModifyIORef'` を用いると、複数スレッドが同時に未キャッシュの同一グリフへアクセスした際に同じ FFI を二重実行する可能性がある。
しかし、問い合わせは純粋関数であり決定性を損なわず、ロックを保持したまま FFI を呼ぶ設計に比べて並列性を保てるため、このトレードオフを受け入れる。

なお、`Golem.Font` 側のメモ化だけでは「文書中で初めて参照されたグリフ」および `mcKern` の上限 `4096` を超えた問い合わせごとに `sofel` 側の `math_sanitize` が走る。
そのため、短期対策で重複分の大半を取り除きつつ、中期対策の `tett23/sofel` 側修正によって初回コストそのものを解消する二段構成とする。

## 参考文献

- [組版ホットスポットの実測プロファイルとコード分析（2026-12-20）](../research/2026-12-20-typesetting-hotspot-analysis.md)
- [root ADR 0581](0581-use-sofel-for-shaping-and-font-processing.md)
- [root ADR 0640](0640-math-layout.md)
- [`modules/golem-font/src/Golem/Font.hs`](../../modules/golem-font/src/Golem/Font.hs#L866-L907)
- [`modules/golem-font/cbits/golem/golem_font.c`](../../modules/golem-font/cbits/golem/golem_font.c#L892-L977)
- [`modules/golem-typeset/src/Golem/Typeset/Math.hs`](../../modules/golem-typeset/src/Golem/Typeset/Math.hs#L37-L72)
- [`modules/golem-font/golem-font.cabal`](../../modules/golem-font/golem-font.cabal#L21-L39)
- `sofel`（`fd98015e8fb2399c91abb00666a9c2ee04f02b70`）`crates/sofel-font/src/layout_query.rs`、`crates/sofel-font/src/lib.rs`、`crates/sofel-font/src/math_sanitize.rs`
