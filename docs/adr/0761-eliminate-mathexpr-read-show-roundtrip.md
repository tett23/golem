# ADR 0761: Golem.Typeset.Math の MathExpr における Read と Show の文字列往復を廃止する

Status: proposed

## 文脈

[GHC プロファイル調査（2026-12-20）](https://github.com/tett23/golem/blob/312e6ac32/docs/research/2026-12-20-ghc-prof-manual-and-math-target-self.md) により、数学書 3 冊で最大のボトルネックが `Golem.Doc.IR.MathExpr` の `Read` と `Show` の文字列往復であることが確定した。
`dist-prof` 計測における `Golem.Doc.IR` の `Read` と `Show` 関連 SCC の合算比率は、`math-category` で CPU の **55.5%**、総割当の **59.7%**、`math-types` で CPU の **54.6%**、総割当の **65.2%**、`math-stats` で CPU の **35.2%**、総割当の **47.6%** に達している。
これらの値は `cef6d5e62` での計測であり、[root ADR 0759](0759-linearize-remaining-quadratic-layout-helpers.md) の実装より前の基準である。

この文字列往復は、[root ADR 0640](0640-math-layout.md) と [root ADR 0643](0643-math-in-pdf-html-epub-and-text-outputs.md) で導入された `Golem.Typeset.Math` のボックスキー表現に起因する。
そのため、本 ADR は、パッケージ依存を増やさずに型付きの `MathBox` 値をレイアウトと描画へ直接受け渡す設計を定め、`Read` と `Show` の文字列往復を廃止する。

## 調査した事項

`main`（`312e6ac32`）の実コードとプロファイル結果を確認し、以下の事実を確かめた。

### プロファイル上の呼び出し経路

`math-category` の `.prof` における `Read` と `Show` の内訳と主なコールスタックは次のとおりである。

- `Golem.Doc.IR` の `$w$creadPrec` は、`math-category` で 48.1% CPU/45.5% alloc、`math-types` で 51.0%/57.7%、`math-stats` で 30.3%/39.6% を占めた。
- `$fReadMathExpr_$creadListPrec` は、`math-category` で 7.1%/13.2%、`math-types` で 3.5%/6.3%、`math-stats` で 5.1%/7.0% を占めた。
- `$w$cshowsPrec27` は、`math-category` で 0.3%/1.4% であった。
- 最大の呼び出し経路は `Golem.Typeset.Draw.$wdrawLineAt -> Golem.Typeset.Math.$winlineMathBox -> $wpieceOf -> mathAltText1 -> Golem.Doc.IR.$fReadMathExpr1`（122,686 回、個別 37.1% CPU/4.5% alloc、包括 41.3%/8.2%）であった。
- 次点は `Golem.Typeset.Draw.$wdrawLineAt -> Golem.Typeset.Math.$wmathSourceText -> $wpieceOf -> mathAltText1`（123,230 回、個別 4.1%/15.6%、包括 5.5%/20.2%）であった。
- 3 位は `Golem.Typeset.Flow.Build.mathLayoutDiagnostics -> $winlineMathBox -> $wpieceOf -> mathAltText1`（122,308 回、個別 3.9%/15.5%、包括 5.3%/20.1%）であった。
- ディスプレイ数式の `displayRowOf -> displayRowPosition1 -> $fReadMathExpr_$creadListPrec` は各 5,163 から 5,168 回呼ばれていた。

### 文字列往復が導入された構造と依存関係

[Math.hs:75-111](https://github.com/tett23/golem/blob/312e6ac32/modules/golem-typeset/src/Golem/Typeset/Math.hs#L75-L111) は、次の 4 種類のキーを文字列へ変換している。

- `displayMathKey`（75〜79 行）は `"\0d\0" <> T.pack (show (i, env, map mathRowCells rows, tex))` を作り、`displayRowOf`（81〜82 行）が `readMaybe . T.unpack` で復元している。
- `phantomKey`（85〜86 行）は `"\0p\0" <> t` を作り、`phantomOf`（88〜89 行）が接頭辞を除く。
- `numberKey`（96〜97 行）は `"\0n\0" <> T.pack (show (widest, n))` を作り、`numberOf`（99〜100 行）が `readMaybe . T.unpack` で復元している。
- `pieceKey`（107〜108 行）は `"\0i\0" <> T.pack (show (i, expr))` を作り、`pieceOf`（110〜111 行）が `readMaybe . T.unpack` で復元している。

このような文字列化が必要だった理由は、レイアウト層の箱型に数式ペイロードのフィールドが無かったためである。
[KnuthPlass.hs:61-108](https://github.com/tett23/golem/blob/312e6ac32/modules/golem-layout/src/Golem/Layout/KnuthPlass.hs#L61-L108) の `BoxContent` は `bcText :: !Text` を持ち、割り注（`bcWarichu`）や均等割り付け（`bcInner`）には専用フィールドを持つが、数式用のフィールドを持たない。
[Japanese.hs:444](https://github.com/tett23/golem/blob/312e6ac32/modules/golem-layout/src/Golem/Layout/Japanese.hs#L444) の `Piece` の `PBox !Look !Text !BoxKind !Sp` も同様に `Text` しか持たない。
また、[Japanese.hs:289-291](https://github.com/tett23/golem/blob/312e6ac32/modules/golem-layout/src/Golem/Layout/Japanese.hs#L289-L291) の `ComposeEnv` は `ceMathPieces :: Look -> Text -> MathExpr -> [(Text, Rational, (Rational, Rational, Rational), Int)]` を定義しており、キーの受け渡しを `Text` に固定していた。

一方で、パッケージの循環依存は存在しない。
[golem-layout.cabal:74](https://github.com/tett23/golem/blob/312e6ac32/modules/golem-layout/golem-layout.cabal#L74) は既に `golem-doc` に依存しており、[Japanese.hs:77](https://github.com/tett23/golem/blob/312e6ac32/modules/golem-layout/src/Golem/Layout/Japanese.hs#L77)、[Look.hs:30](https://github.com/tett23/golem/blob/312e6ac32/modules/golem-layout/src/Golem/Layout/Look.hs#L30)、[Ruby.hs:28](https://github.com/tett23/golem/blob/312e6ac32/modules/golem-layout/src/Golem/Layout/Ruby.hs#L28)、[Paginate.hs:75](https://github.com/tett23/golem/blob/312e6ac32/modules/golem-layout/src/Golem/Layout/Paginate.hs#L75) など 10 個以上のモジュールが `Golem.Doc.IR` を直接 import している。
さらに、[IR.hs](https://github.com/tett23/golem/blob/312e6ac32/modules/golem-doc/src/Golem/Doc/IR.hs) で `deriving stock (Eq, Read, Show)` の `Read` を持つ型は `MathExpr`（[262 行](https://github.com/tett23/golem/blob/312e6ac32/modules/golem-doc/src/Golem/Doc/IR.hs#L262)）だけであり、リポジトリ全体で `MathExpr` に対して `readMaybe` を呼ぶ箇所は `Math.hs` の 82、100、111 行だけであることを `rg` で確認した。

関連する呼び出し元とシリアライズ箇所は次のとおりである。

- [Build.hs:945](https://github.com/tett23/golem/blob/312e6ac32/modules/golem-typeset/src/Golem/Typeset/Flow/Build.hs#L945) は、ディスプレイ数式の行を `MathInline sp k (MathAtom "")` というダミーの `MathAtom ""` に包んで `Unit.uInlines` へ格納している。
- [Types.hs:775-813](https://github.com/tett23/golem/blob/312e6ac32/modules/golem-typeset/src/Golem/Typeset/Flow/Types.hs#L775-L813) の `Unit` は `uInlines :: [Inline]` を持ち、[1169 行](https://github.com/tett23/golem/blob/312e6ac32/modules/golem-typeset/src/Golem/Typeset/Flow/Types.hs#L1169) の `lookEnv` が `ceMathPieces` と `ceMathAlt` を設定している。`lookEnv` は `Unit` を受け取らず、`Unit` から合成の環境を作るのは [1246 行](https://github.com/tett23/golem/blob/312e6ac32/modules/golem-typeset/src/Golem/Typeset/Flow/Types.hs#L1246) の `unitEnv` である。
- [Japanese.hs:357](https://github.com/tett23/golem/blob/312e6ac32/modules/golem-layout/src/Golem/Layout/Japanese.hs#L357) の `defaultComposeEnv` は、`ceMathPieces` をキーの文字列そのものと文字数の半分の幅を返す関数にしている。
- [Build.hs:1188-1203](https://github.com/tett23/golem/blob/312e6ac32/modules/golem-typeset/src/Golem/Typeset/Flow/Build.hs#L1188-L1203) の `mathLayoutDiagnostics` は `isDisplayKey`、`isPhantomKey`、`isNumberKey`、`inlineMathBox`、`inlineMathPieces` を呼ぶ。
- [Draw.hs:1419-1441](https://github.com/tett23/golem/blob/312e6ac32/modules/golem-typeset/src/Golem/Typeset/Draw.hs#L1419-L1441)（[2510 行](https://github.com/tett23/golem/blob/312e6ac32/modules/golem-typeset/src/Golem/Typeset/Draw.hs#L2510) から呼び出し）は `bcText c` を `inlineMathBox` と `mathSourceText` に渡す。
- [Japanese.hs:1195](https://github.com/tett23/golem/blob/312e6ac32/modules/golem-layout/src/Golem/Layout/Japanese.hs#L1195) は `not (T.null (bcText c))` を判定し、[3421 行と 3429 行](https://github.com/tett23/golem/blob/312e6ac32/modules/golem-layout/src/Golem/Layout/Japanese.hs#L3421-L3429) は `boxKind c == KindMath` で `Just 'A'` を返す。
- [GalleyCache.hs:48](https://github.com/tett23/golem/blob/312e6ac32/modules/golem-typeset/src/Golem/Typeset/GalleyCache.hs#L48) と [375-415 行](https://github.com/tett23/golem/blob/312e6ac32/modules/golem-typeset/src/Golem/Typeset/GalleyCache.hs#L375-L415) は `flowMagic = "GOLEM_GALLEY_FLOW_V1"` の形式で `BoxContent` を `Data.Binary` により直列化する。[76-89 行](https://github.com/tett23/golem/blob/312e6ac32/modules/golem-typeset/src/Golem/Typeset/GalleyCache.hs#L76-L89) の `putUnitKey` はキャッシュのキーに `uInlines` を入れる。
- [AdjustOrderSpec.hs:63](https://github.com/tett23/golem/blob/312e6ac32/modules/golem-layout/test/AdjustOrderSpec.hs#L63) は `BoxContent` に追加された既定値フィールドを `show` 出力の比較前に除去している。

### 数式の箱の `bcText` と `Piece` を読む箇所

数式の箱の `bcText` には、今はキーの文字列（先頭が `\0` の空でない文字列）が入っている。
キーをやめると `bcText` の中身が変わるため、`bcText` と `Piece` を読む箇所を `rg` で洗い出した。

| 箇所 | 読むもの | 今の数式の箱での振る舞い |
| --- | --- | --- |
| [Japanese.hs:1195](https://github.com/tett23/golem/blob/312e6ac32/modules/golem-layout/src/Golem/Layout/Japanese.hs#L1195) | `bcText` が空でないか | 文字を持つ箱として `lkNoBreak` を返す |
| [Japanese.hs:1649](https://github.com/tett23/golem/blob/312e6ac32/modules/golem-layout/src/Golem/Layout/Japanese.hs#L1649) | `bcText` の文字数 | 箱の座標の終わりをキーの文字数だけ進める |
| [Geometry.hs:285, 287](https://github.com/tett23/golem/blob/312e6ac32/modules/golem-typeset/src/Golem/Typeset/Flow/Geometry.hs#L285-L287) | `bcText` が空でないか | 約物のあとのカーンの前後の文字を持つ箱として数える |
| [Draw.hs:2082](https://github.com/tett23/golem/blob/312e6ac32/modules/golem-typeset/src/Golem/Typeset/Draw.hs#L2082) | `bcText` の UTF-8 のバイト数 | 箱の源の範囲をキーのバイト数だけ取る |
| [Japanese.hs:508](https://github.com/tett23/golem/blob/312e6ac32/modules/golem-layout/src/Golem/Layout/Japanese.hs#L508) | `PBox` の文字列（`displayedInlines`） | キーの文字列を返す |
| [Japanese.hs:1556](https://github.com/tett23/golem/blob/312e6ac32/modules/golem-layout/src/Golem/Layout/Japanese.hs#L1556) | `PBox` の文字数（`pieceOrigins`） | キーの文字数を返す |
| [Japanese.hs:2290](https://github.com/tett23/golem/blob/312e6ac32/modules/golem-layout/src/Golem/Layout/Japanese.hs#L2290) | `PBox` の `Look`（`pieceLook`） | 箱の `Look` を返す |
| [Japanese.hs:2337](https://github.com/tett23/golem/blob/312e6ac32/modules/golem-layout/src/Golem/Layout/Japanese.hs#L2337) | `PBox` の文字（上付きと下付きのグリフの判定） | キーの各文字を返す |
| [Japanese.hs:2349](https://github.com/tett23/golem/blob/312e6ac32/modules/golem-layout/src/Golem/Layout/Japanese.hs#L2349) | `PBox` の `Look` と幅（上付きと下付きの `Look`） | `Look` を替え、幅が字の大きさならそれも替える |
| [Japanese.hs:2440](https://github.com/tett23/golem/blob/312e6ac32/modules/golem-layout/src/Golem/Layout/Japanese.hs#L2440) | `PBox` から `Box` を作る | キーを `bcText` に入れた `Box` を作る |

これらは、数式の箱が空でない文字列を持つことを前提にしている。
キーの文字列は意味のない内部の表現であり、その文字数やバイト数にも意味がない。

## 実装すること

パッケージ依存の追加、`IORef`、`unsafePerformIO`、およびグローバルな ID テーブルを使わず、既存の `bcWarichu` と `bcInner` と同じ流儀で `MathBox` を直接受け渡す。

1. [KnuthPlass.hs](https://github.com/tett23/golem/blob/312e6ac32/modules/golem-layout/src/Golem/Layout/KnuthPlass.hs) に `Golem.Doc.IR (MathExpr)` の import を追加し、`MathBox` 型と `BoxContent` の `bcMath :: !(Maybe MathBox)` フィールドを追加する。
   あわせて、数式の箱の `bcText` に入れる 1 文字の印 `mathBoxMark = "\xFFFC"`（U+FFFC OBJECT REPLACEMENT CHARACTER）を定義する。
2. [Japanese.hs:444](https://github.com/tett23/golem/blob/312e6ac32/modules/golem-layout/src/Golem/Layout/Japanese.hs#L444) の `Piece` に `PMathBox !Look !MathBox !Sp` を追加し、`PBox` の既存呼び出し箇所を変えずに数式ボックスを保持する。
   `PMathBox` を `Box` へ下げる際は `bcTag = fromEnum KindMath`、`bcMath = Just mb`、`bcText = mathBoxMark` を設定する。
   `bcText` と `Piece` を読む箇所（前節の表）では、`PMathBox` を文字列 `mathBoxMark` の `PBox` と同じに扱う。すなわち、`displayedInlines` は `mathBoxMark` を返し、`pieceOrigins` の文字数は 1、`pieceLook` は箱の `Look`、上付きと下付きの判定の文字は `mathBoxMark` の 1 文字、上付きと下付きの `Look` の替え方は `PBox` と同じにする。
   `bcText` が空でないので、`Japanese.hs:1195` と `Geometry.hs:285, 287` の判定は変えない。
   `Japanese.hs:1649` と `Draw.hs:2082` の文字数とバイト数は、キーのものから印の 1 文字（3 バイト）のものに変わる。
3. [Japanese.hs:289-291](https://github.com/tett23/golem/blob/312e6ac32/modules/golem-layout/src/Golem/Layout/Japanese.hs#L289-L291) の `ComposeEnv` の `ceMathPieces` の戻り値を `[(MathBox, Rational, (Rational, Rational, Rational), Int)]` に変える。`ceMathAlt :: Text -> MathExpr -> Text` の型は変えない。
   [Japanese.hs:357](https://github.com/tett23/golem/blob/312e6ac32/modules/golem-layout/src/Golem/Layout/Japanese.hs#L357) の `defaultComposeEnv` の `ceMathPieces` は、今と同じ幅（`src` の文字数の半分の em）で `MathBoxPiece 0 expr` を一つ返す。
   `ComposeEnv` に、スロット番号から `MathBox` を引く欄は足さない。スロット番号の解決は、次の 4 の `unitEnv` が作る `ceMathPieces` と `ceMathAlt` の関数の中で閉じる。
4. ディスプレイ数式の輸送では、`Golem.Doc.IR.InlineF` を変更せず、[Types.hs:775](https://github.com/tett23/golem/blob/312e6ac32/modules/golem-typeset/src/Golem/Typeset/Flow/Types.hs#L775) の `Unit` に `uMathBoxes :: !(IntMap MathBox)`（数式以外の `Unit` では `IntMap.empty`）を追加する。
   [Build.hs:933-956](https://github.com/tett23/golem/blob/312e6ac32/modules/golem-typeset/src/Golem/Typeset/Flow/Build.hs#L933-L956) では `MathBlock` の行ごとに、その行の `MathBoxDisplay`、`MathBoxNumber`、`MathBoxPhantom` を `uMathBoxes` に格納し、`MathInline` の `src` には `"\0m\0" <> T.pack (show slot)` のスロット番号文字列だけを入れる。
   `lookEnv`（[Types.hs:1169](https://github.com/tett23/golem/blob/312e6ac32/modules/golem-typeset/src/Golem/Typeset/Flow/Types.hs#L1169)）は `Unit` を受け取らないので、空の表で `ceMathPieces` と `ceMathAlt` を作る。
   `unitEnv`（[Types.hs:1246](https://github.com/tett23/golem/blob/312e6ac32/modules/golem-typeset/src/Golem/Typeset/Flow/Types.hs#L1246)）は、`uMathBoxes u` が空でないとき、その表でスロット番号を引く `ceMathPieces` と `ceMathAlt` に差し替える。
   引けたスロットは `MathBox` 一つとその幅のピースになり、`ceMathAlt` は `mathBoxAltText` を返す。引けない `src` は、今のインライン数式と同じく `inlineMathPieces` と `mathExprToTex` で扱う。
5. [Math.hs](https://github.com/tett23/golem/blob/312e6ac32/modules/golem-typeset/src/Golem/Typeset/Math.hs) から `import Text.Read (readMaybe)` および `show` と `readMaybe` の往復をすべて削除する。
   `displayMathKey`、`numberKey`、`phantomKey`、`pieceKey` を `MathBox` を組み立てる関数（`MathBoxDisplay`、`MathBoxNumber`、`MathBoxPhantom`、`MathBoxPiece`）へ置き換え、`inlineMathBox` を `inlineMathBoxOf :: MathFont -> MathBox -> Box` へ置き換え、スロット番号の復号には `Data.Text.Read.decimal` だけを使う。
   また、`mathBoxSourceText`、`mathBoxAltText`、`mathBoxDisplayPosition` を `MathBox` 上の直接パターンマッチで実装する。
6. [Draw.hs:1419-1441, 2510](https://github.com/tett23/golem/blob/312e6ac32/modules/golem-typeset/src/Golem/Typeset/Draw.hs#L1419-L1441) および [Build.hs:1188-1203](https://github.com/tett23/golem/blob/312e6ac32/modules/golem-typeset/src/Golem/Typeset/Flow/Build.hs#L1188-L1203) を、`bcMath c` または `uMathBoxes u` の `MathBox` を直接参照するよう更新する。
7. [GalleyCache.hs:48, 375-415](https://github.com/tett23/golem/blob/312e6ac32/modules/golem-typeset/src/Golem/Typeset/GalleyCache.hs#L375-L415) の `flowMagic` を `"GOLEM_GALLEY_FLOW_V2"` へ上げ、`putMathBox`、`getMathBox`、`putMathExpr`、`getMathExpr` を `Data.Binary` で追加する。
   [GalleyCache.hs:76-89](https://github.com/tett23/golem/blob/312e6ac32/modules/golem-typeset/src/Golem/Typeset/GalleyCache.hs#L76-L89) の `putUnitKey` に、`uMathBoxes u` を昇順の `(スロット番号, MathBox)` の列として `putMathBox` で書く処理を加える。
   ディスプレイ数式の `uInlines` にはスロット番号しか残らないため、これを加えないと、数式だけが違う章が同じキーになり、別の章のキャッシュを読む。
8. [IR.hs:262](https://github.com/tett23/golem/blob/312e6ac32/modules/golem-doc/src/Golem/Doc/IR.hs#L262) の `MathExpr` から `Read` 導出を外し、`deriving stock (Eq, Show)` に変更して `Read` 往復の再混入を防ぐ。
9. [AdjustOrderSpec.hs:63](https://github.com/tett23/golem/blob/312e6ac32/modules/golem-layout/test/AdjustOrderSpec.hs#L63) の除去対象リストに `", bcMath = Nothing"` を追加し、既存の `BoxContent` 構築箇所に `Nothing` を補う。

## 実装しないこと

- `Golem.Doc.IR.InlineF` の `MathInline !SrcSpan !Text !MathExpr` コンストラクタの形状変更（CBOR や Emet の ABI、すなわち [root ADR 0700](0700-encode-math-and-theorem-nodes-in-plugin-abi.md) の契約に影響する）。
- `golem-layout` や `golem-typeset` への新しい外部パッケージ依存の追加。
- `IORef` や `unsafePerformIO` を使ったグローバルな数式 ID テーブル（[root ADR 0034](0034-fewer-unsafe-perform-io.md) の純粋性方針に反する）。
- `Golem.Math.Layout` 自身の数式組版アルゴリズムや `Golem.Font` 側のシェイピングおよび `MATH` テーブル問い合わせの最適化。
- PDF 出力の `/ActualText`、`/Alt`、グリフ位置、および diagnostic（`G08802`、`G08803`）の発火条件の変更。

## 型とデータ構造

[KnuthPlass.hs](https://github.com/tett23/golem/blob/312e6ac32/modules/golem-layout/src/Golem/Layout/KnuthPlass.hs) に次の型を追加し、`BoxContent` に `bcMath` を加える。

```haskell
-- | Typed payload for math boxes carried from composition to drawing (root ADR 0761).
data MathBox
  = MathBoxDisplay !Int !Text ![[MathExpr]] !Text
  | MathBoxPhantom !Text
  | MathBoxNumber !Text !Text
  | MathBoxPiece !Int !MathExpr
  deriving stock (Eq, Show)

-- | The text of a math box: one object replacement character (root ADR 0761).
mathBoxMark :: Text
mathBoxMark = "\xFFFC"

data BoxContent = BoxContent
  { -- ... 既存フィールド ...
    bcInner :: !(Maybe (Sp, [Item])),
    bcMath :: !(Maybe MathBox)
  }
  deriving stock (Eq, Show)
```

`MathBoxDisplay` の第 4 フィールドには `Build.hs` で展開済みの TeX 文字列を一度だけ計算して保持し、描画ごとの `mathExprToTex` 連結を繰り返さない。
`MathBoxPiece` は `pieceKey` と同じ `(i, expr)` だけを持ち、`i == 0` のときだけ `mathExprToTex expr` を評価する。

[Japanese.hs](https://github.com/tett23/golem/blob/312e6ac32/modules/golem-layout/src/Golem/Layout/Japanese.hs) の `Piece` と `ComposeEnv` は次の形にする。

```haskell
data Piece
  = -- ... 既存コンストラクタ ...
    PMathBox !Look !MathBox !Sp

data ComposeEnv = ComposeEnv
  { -- ... 既存フィールド ...
    ceMathPieces :: Look -> Text -> MathExpr -> [(MathBox, Rational, (Rational, Rational, Rational), Int)],
    ceMathAlt :: Text -> MathExpr -> Text
  }
```

[Types.hs](https://github.com/tett23/golem/blob/312e6ac32/modules/golem-typeset/src/Golem/Typeset/Flow/Types.hs) の `Unit` には `uMathBoxes :: !(IntMap MathBox)` を追加し、`uKind` と同様に `Eq` 導出を維持する。
`GalleyCache.hs` は `BoxContent` と同様に `putMathBox` と `getMathBox` で `Word8` タグ `0..3` を、`putMathExpr` と `getMathExpr` で `Word8` タグ `0..4` を読み書きする。

## 不変条件

- I1: 任意の `MathBox`（`MathBoxDisplay`、`MathBoxPhantom`、`MathBoxNumber`、`MathBoxPiece`）について、`inlineMathBoxOf mf mb`、`mathBoxSourceText mb`、`mathBoxAltText mb`、`mathBoxDisplayPosition mb` の結果は、変更前の文字列キー経由の結果と一致する。
- I2: 任意の `MathExpr` と `MathBox` について、`GalleyCache` の `putMathExpr` と `getMathExpr`、および `putMathBox` と `getMathBox` の往復は恒等である。`uMathBoxes` だけが違う二つの `Unit` の `putUnitKey` は違うバイト列になる。
- I3: インライン数式およびディスプレイ数式の構築、diagnostic 判定、描画のどの経路でも `MathExpr` の `show` および `readMaybe` は呼ばれない。
- I4: `bcMath` が `Just mb` かつ `boxKind c == KindMath` のボックスについて、`bcText` は `mathBoxMark` であり、`firstChar` と `lastChar` は変更前と同じ `Just 'A'` を返し、`Japanese.hs:1195` の `lkNoBreak` 判定も変更前と一致する。
- I5: 任意のスロット文字列について、先頭が `"\0m\0"` で後続が非負 10 進整数だけの場合に復号が成功し、それ以外は `Nothing` を返す。

| 入力 | 期待 | 不変条件 |
| --- | --- | --- |
| 空の `MathSeq []` や `MathAtom ""` を含むインライン数式 | 変更前と同一の `Box` と `/ActualText`、`/Alt` を返す | I1, I2, I3 |
| 複数ピースに分割されたインライン数式（`i = 0` と `i >= 1`） | `i = 0` のみ展開 TeX、`i >= 1` は空文字列を返す | I1 |
| 行番号とファントムボックスを伴う複数行のディスプレイ数式 | `uMathBoxes` 経由で `MathBoxDisplay`、`MathBoxNumber`、`MathBoxPhantom` が復元される | I1, I2, I3 |
| `"\0m\0"` 以外の文字列または負数を含むスロット文字列 | `Nothing` を返し、例外を出さない | I5 |
| `bcText = mathBoxMark` かつ `bcMath = Just mb` の `KindMath` ボックス | `firstChar`/`lastChar` が `Just 'A'`、`lkNoBreak` 判定が変更前と一致 | I4 |
| `MathBox` を含む `ChapterFlowCache` の V2 保存と読み込み | `MathBox` の全フィールドが元の値と等しい | I2 |
| `uMathBoxes` だけが違う二つの `Unit` | `putUnitKey` のバイト列が違う | I2 |
| `flowMagic` が V1 の古いキャッシュファイル | `fail "bad magic"` により安全にキャッシュミスとして再計算される | I2 |

## 受けいれ条件

- A1: `golem-doc`、`golem-layout`、`golem-typeset`、`golem-driver` の全既存テストが通り、`manual` および数学書 3 冊（`math-stats`、`math-types`、`math-category`）の PDF 出力バイト列が変更前と一致する。
- A2: 数学書 3 冊（`math-stats`、`math-types`、`math-category`）の `dist-prof` `.prof` において、`Golem.Doc.IR` の `Read` と `Show` 関連 SCC の合計比率が **0.0%** になる。
- A3: 実装の直前に同じ環境で計測した基準と比べて、通常 `-O1` のウォーム計測で、数学書 3 冊の総割当バイト数（`+RTS -s`）が `math-category` と `math-types` で **40% 以上**、`math-stats` で **30% 以上** 減少し、`pdf.prepare.self` の壁時計時間の中央値（`n=3`）も減少する。
- A4: `Golem.Doc.IR.MathExpr` に `Read` インスタンスが存在せず、`scripts/ci/unsafe-io.sh` および `scripts/ci/test-only-deps.sh` が通る。

## テスト設計

先に書いて失敗することを確かめてから実装するテストは次のとおりである。

- `golem-typeset` のテストに `root ADR 0761 I1: MathBox equivalence with legacy key behavior` を追加し、境界表の空数式、複数ピース（`i = 0` と `i >= 1`）、複数行ディスプレイ数式、番号ボックス、ファントムボックスについて `inlineMathBoxOf`、`mathBoxSourceText`、`mathBoxAltText`、`mathBoxDisplayPosition` を検証する。
- `golem-typeset` の `GalleyCache` テストに `root ADR 0761 I2: MathBox and MathExpr Binary roundtrip` を追加し、全コンストラクタ（`MathAtom`、`MathSeq`、`MathOp`、`MathScript`、`MathMatrix`、`MathBoxDisplay`、`MathBoxPhantom`、`MathBoxNumber`、`MathBoxPiece`）の往復一致、`uMathBoxes` だけが違う `Unit` のキャッシュキーの違い、V1 マジック文字列の拒否を確認する。
- `golem-layout` のテストに `root ADR 0761 I4: KindMath box with the mark as bcText preserves class and noBreak` を追加し、`bcText = mathBoxMark` の `KindMath` ボックスに対する `firstChar`、`lastChar`、`lkNoBreak` 判定を検証する。
- `golem-typeset` のテストに `root ADR 0761 I5: math slot decoding rejects malformed keys` を追加し、空文字列、接頭辞なし、負数、非数字後続が `Nothing` を返すことを検証する。

実装後に実行して記録する確認は次のとおりである。

- `root ADR 0761 A1: output byte parity` として、`manual` および数学書 3 冊の PDF の SHA-256 を変更前後で比較する。
- `root ADR 0761 A2, A3: profile and allocation reduction` として、[root ADR 0760](0760-profile-manual-closures-and-math-target-self.md) と同じ手順で、実装の直前と直後に `dist-prof` `.prof` と `-O1` `+RTS -s` および `--timings`（`n=3` 中央値）を採取し、`docs/benchmarks/` に記録する。

## トレードオフ

- `BoxContent` に `bcMath :: !(Maybe MathBox)` フィールドを 1 つ増やすため、非数式のすべてのボックスが 1 ワード（64 ビット環境で 8 バイト）増える。
  しかし、既存の `bcWarichu` や `bcInner` と同じ設計であり、数式文書での 35.2%〜55.5% の CPU 削減および 47.6%〜65.2% の割当削減に見合う。
- `Unit` に `uMathBoxes :: !(IntMap MathBox)` を持たせるため、非数式ユニットにも空マップ（共有定数 `IntMap.empty`）へのポインタ 1 ワードが増える。
  その代わり、`Golem.Doc.IR.InlineF` とその CBOR/Emet ABI を変更せずにディスプレイ数式の `Read`/`Show` 往復をなくせる。
- 数式の箱の `bcText` を空にせず 1 文字の印にするため、`bcText` を読む箇所が数式の箱を文字を持つ箱として扱う振る舞いを保てる。
  その代わり、箱の座標と源の範囲の長さは、意味のないキーの長さから印の 1 文字の長さに変わる。
- `flowMagic` を V2 へ上げることで既存の `galley` ディスクキャッシュは一度だけ無効化されるが、安全に再生成される。

## 参考文献

- [GHC プロファイル調査（2026-12-20）](https://github.com/tett23/golem/blob/312e6ac32/docs/research/2026-12-20-ghc-prof-manual-and-math-target-self.md)
- [root ADR 0034](0034-fewer-unsafe-perform-io.md)
- [root ADR 0640](0640-math-layout.md)
- [root ADR 0643](0643-math-in-pdf-html-epub-and-text-outputs.md)
- [root ADR 0700](0700-encode-math-and-theorem-nodes-in-plugin-abi.md)
- [root ADR 0759](0759-linearize-remaining-quadratic-layout-helpers.md)
- [root ADR 0760](0760-profile-manual-closures-and-math-target-self.md)
- [Math.hs:75-175](https://github.com/tett23/golem/blob/312e6ac32/modules/golem-typeset/src/Golem/Typeset/Math.hs#L75-L175)
- [IR.hs:256-262](https://github.com/tett23/golem/blob/312e6ac32/modules/golem-doc/src/Golem/Doc/IR.hs#L256-L262)、[IR.hs:727](https://github.com/tett23/golem/blob/312e6ac32/modules/golem-doc/src/Golem/Doc/IR.hs#L727)
- [KnuthPlass.hs:61-109](https://github.com/tett23/golem/blob/312e6ac32/modules/golem-layout/src/Golem/Layout/KnuthPlass.hs#L61-L109)
- [Japanese.hs:289-291](https://github.com/tett23/golem/blob/312e6ac32/modules/golem-layout/src/Golem/Layout/Japanese.hs#L289-L291)、[357](https://github.com/tett23/golem/blob/312e6ac32/modules/golem-layout/src/Golem/Layout/Japanese.hs#L357)、[444](https://github.com/tett23/golem/blob/312e6ac32/modules/golem-layout/src/Golem/Layout/Japanese.hs#L444)、[1195](https://github.com/tett23/golem/blob/312e6ac32/modules/golem-layout/src/Golem/Layout/Japanese.hs#L1195)、[1403-1408](https://github.com/tett23/golem/blob/312e6ac32/modules/golem-layout/src/Golem/Layout/Japanese.hs#L1403-L1408)、[3421-3429](https://github.com/tett23/golem/blob/312e6ac32/modules/golem-layout/src/Golem/Layout/Japanese.hs#L3421-L3429)
- [Build.hs:933-956](https://github.com/tett23/golem/blob/312e6ac32/modules/golem-typeset/src/Golem/Typeset/Flow/Build.hs#L933-L956)、[Build.hs:1188-1204](https://github.com/tett23/golem/blob/312e6ac32/modules/golem-typeset/src/Golem/Typeset/Flow/Build.hs#L1188-L1204)
- [Types.hs:775-813](https://github.com/tett23/golem/blob/312e6ac32/modules/golem-typeset/src/Golem/Typeset/Flow/Types.hs#L775-L813)、[1169](https://github.com/tett23/golem/blob/312e6ac32/modules/golem-typeset/src/Golem/Typeset/Flow/Types.hs#L1169)、[1246](https://github.com/tett23/golem/blob/312e6ac32/modules/golem-typeset/src/Golem/Typeset/Flow/Types.hs#L1246)
- [Draw.hs:1419-1441](https://github.com/tett23/golem/blob/312e6ac32/modules/golem-typeset/src/Golem/Typeset/Draw.hs#L1419-L1441)、[2082](https://github.com/tett23/golem/blob/312e6ac32/modules/golem-typeset/src/Golem/Typeset/Draw.hs#L2082)、[2510](https://github.com/tett23/golem/blob/312e6ac32/modules/golem-typeset/src/Golem/Typeset/Draw.hs#L2510)
- [Geometry.hs:285-287](https://github.com/tett23/golem/blob/312e6ac32/modules/golem-typeset/src/Golem/Typeset/Flow/Geometry.hs#L285-L287)
- [GalleyCache.hs:47-48](https://github.com/tett23/golem/blob/312e6ac32/modules/golem-typeset/src/Golem/Typeset/GalleyCache.hs#L47-L48)、[76-89](https://github.com/tett23/golem/blob/312e6ac32/modules/golem-typeset/src/Golem/Typeset/GalleyCache.hs#L76-L89)、[375-415](https://github.com/tett23/golem/blob/312e6ac32/modules/golem-typeset/src/Golem/Typeset/GalleyCache.hs#L375-L415)
