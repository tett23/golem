# ADR 0797: 判型をパネルの幅で書き、折りトンボを出す

Status: accepted-pending

## 文脈

カバーと帯は、刷った後に折る。
どこで折るかは、印刷所に伝えなければならない。
その印を折りトンボと呼び、裁ち落としの外に短い線で描く。

Golem は、入稿用の PDF に折りトンボを描けない。
`golem build --marks japanese` が描くのは、仕上がりの四隅の裁ちトンボと、四辺の中央のセンタートンボだけである（[golem-pdf ADR 0004](../golem-pdf/adr/0004-crop-marks-and-bleed.md)）。
`style.toml` には折りの位置を書く場所も無い。

カバーを組むとき、書き手は折りの位置をすでに計算している。
[法哲学の見本のカバー](https://github.com/tett23/golem/blob/9654ef2c1df8c3e8f3c36bddbc7f0c46599a4605/samples/law-philosophy/cover/jacket/style.toml) では、袖 80 mm、表紙 127 mm、背 19 mm、表紙 127 mm、袖 80 mm を足して、判型の幅 433 mm を書いた。
足す前の五つの幅が分かれば、折りの位置は決まる。

そこで、この ADR は、判型をパネルの幅の並びでも書けるようにする。
パネルとは、折りで区切られた一つの面である。
幅の和を判型の幅とし、隣り合うパネルの境に折りトンボを描く。
`panels` を書けば、折りの位置は自動で決まる。

しかし、入稿の直前になって、そのままでは受け付けられないと気づくことがある。
印刷所が折りトンボを求めている、位置が指定と違う、線が短すぎる、といった場合である。
そのとき、判型の書き方やフレームから直す時間は無い。
そこで、折りの位置と線の形を、手で指定する書き方も作る。
手で書いた値は、自動の決まりと違っていても描く。
刷り上がりが壊れうる値には警告を出すが、ビルドは止めない。

## 調査した事項

確かめたのは、main のコミット `9654ef2c1df8c3e8f3c36bddbc7f0c46599a4605` のソースと、手元の `golem` 0.1.0-rc4、`shem` 0.1.0-rc13 の出力である。

### 印刷所の案内

折りの位置を示す方法は、印刷所ごとに違う。

| 印刷所 | 折りの位置の示し方 |
| --- | --- |
| [グラフィック（折りの向き）](https://www.graphic.jp/data_guide/adobe_illustrator/check/direction)、[同（トンボ）](https://www.graphic.jp/feature/trim_mark) | 折りトンボで示すように求める。仕上がりの外側に置く 1 本の線が一般的だとする。画面の確認で位置を指定できる商品では要らない |
| [ウエーブ](https://www.wave-inc.co.jp/weblog/?p=67) | 1 本の線が一般的だとする。トンボの色はレジストレーションとする |
| [関西美術印刷](https://kanbi-comic.com/guide/order/base/) | カバーは、袖、表1、背、表4、袖を続けた一枚で受け取る。トンボは折りの位置も示すと説明する |
| [D-MATE](https://www.d-mate.net/guide_data/guide_musen.html) | 無線綴じの表紙を Illustrator か PDF で入稿するとき、背の位置のトンボを必須とする |
| [ブックプリント](https://bookplt.com/help/bookcover) | トンボを付けない |

線の太さ、長さ、線種を数値で定めた案内は、調べた範囲では見つからなかった。
JIS と ISO の規格の本文は確かめていない。
太さの例には、[印刷所の解説](https://iyoen.com/indesign-pdf-oritonbo/3091/) の 0.05 mm があった。
今の Golem のトンボの 0.25pt（約 0.09 mm）より細い。
同じ印刷所の [別の解説](https://iyoen.com/registration-illustrator-pdf/1171/) は、表と裏で折りの位置が 100 mm と 97 mm になる例を挙げる。
折りトンボを天だけ、または地だけに置くように求める案内は、見つからなかった。

長さの例と破線は、印刷所ではない [英文の解説](https://pdfpress.app/blog/how-to-add-printer-marks-to-pdf) に出てくる。
長さは 3 mm から 5 mm、線は点線か破線が多いという。

### 今の Golem の出力

- トンボの線は太さ 0.25pt、長さ 10 mm である。
  日本式は塗り足しの端から、欧文は塗り足しと 3 mm の大きいほうから、外へ描く（[Marks.hs の 71 行め](https://github.com/tett23/golem/blob/9654ef2c1df8c3e8f3c36bddbc7f0c46599a4605/modules/golem-pdf/src/Golem/Pdf/Marks.hs#L71-L109)）。
  センタートンボは、縁に直角の線と、縁に沿う棒からなる。
  縁に沿う棒は、始点から 5 mm の位置で、中心の左右に 5 mm ずつ伸びる。
- 法哲学のカバーを出力インテントと `--marks japanese` で組むと、`golem validate pdf-x4` の違反は 0 件である。
  判定は「判定不能」になる。
  ICC プロファイルの読み取りなど、検査の側が確定できない規則が残るためである。
- `golem cover` の出力は、入稿用のトンボを受け持てない（[root ADR 0697](0697-build-book-covers-and-dust-jackets.md)）。
  出力は PDF/X-4 でなく、同じ検査で X4-INTENT-01 と X4-XMP-01 の違反になる（[Render.hs の 44 行め](https://github.com/tett23/golem/blob/9654ef2c1df8c3e8f3c36bddbc7f0c46599a4605/modules/golem-cli/shared/Golem/Cli/Cover/Render.hs#L44)）。
  特色を使う絵柄は、「特色（Separation か DeviceN）があります」と拒む（[Import.hs の 169 行め](https://github.com/tett23/golem/blob/9654ef2c1df8c3e8f3c36bddbc7f0c46599a4605/modules/golem-pdf/src/Golem/Pdf/Import.hs#L169)）。
  トンボを付けた絵柄も、同じ理由で拒む。
  トンボの色が、Separation の `All` だからである。
- `golem cover` は、絵柄を渡さないと、パネルの境に線を引いた設計用のテンプレートを出す（[Render.hs の 123 行め](https://github.com/tett23/golem/blob/9654ef2c1df8c3e8f3c36bddbc7f0c46599a4605/modules/golem-cli/shared/Golem/Cli/Cover/Render.hs#L123-L128)）。
  この線は紙面の中にあり、入稿用のトンボではない。

### 折りの線の試作

組んだ PDF のトンボの列に、折りの線を足した。
位置は、仕上がりの左端から 80、207、226、353 mm である。
線は、塗り足しの端から外へ 4 mm とし、実線と破線（線 1 mm、空き 0.5 mm）の二通りを作った。

| 調べたもの | 実線 | 破線 |
| --- | --- | --- |
| `golem validate pdf-x4` | 違反 0 件。線を足す前と同じ報告 | 違反 0 件 |
| `shem separate --dpi 300 --box media` の C、M、Y、K の版 | 四つの版すべてで、80.0、207.0、226.0、353.0 mm に線が出た | 同じ |

グラデーションの図形を外した写しに、横の折りの線も足して調べた。
位置は仕上がりの下端から 54 mm、線は左右の塗り足しの外の 4 mm の実線である。
`golem validate pdf-x4` の報告は、線を足す前と同じだった。
四つの版すべてで、上端から 134.0 mm、つまり下端から 54.0 mm に線が出た。

分版は、見本からグラデーションの図形を外した写しで測った。
外さない見本は、`unsupported in page separations: shading` で止まる。
これは折りトンボとは別の、shem の制限である。
特色の版に折りの線が出ることは、まだ測っていない。

## 実装すること

### `size` の `panels`

`style.toml` の `[page]` の `size` に、`width` の代わりに `panels` を書けるようにする。

```toml
[page]
size = { panels = ["80mm", "127mm", "19mm", "127mm", "80mm"], height = "188mm" }
layout = "single"
bleed = "3mm"
```

`panels` は、仕上がりを正立させたときの、左から右へのパネルの幅の配列である。
判型の幅は、その和とする。
折りの位置は、隣り合うパネルの境とする。
パネルの数は決めない。
五つならカバーと帯、三つなら表紙、二つなら二つ折りの刷り物に使える。

`panels` は、左右固定モード（`layout = "single"`）でだけ使える。
見開きモードは、偶数ページと奇数ページで左右を反転するので、一枚の紙の左からの位置を表せない。

書き誤りには、すでにある diagnostic を使う。

| 書き方 | diagnostic | 位置 |
| --- | --- | --- |
| `width` と `panels` の両方を書く | G03144 | `size` の値 |
| `width` も `panels` も無い。`panels` が空である。`height` が無い | G03152 | `size` の値 |
| パネルの幅か `height` が、0 以下か `zw` である | G03153 | `size` の値 |
| `panels` が配列でない。寸法として読めない要素がある | G03017 | `size` の値 |
| `panels` があるのに、`layout` が `single` でない（省略を含む） | G03144 | `size` の値 |

G03152 と G03153 の今の文面は、`width` と `height` だけを案内する。
`panels` の書き方と、誤っているパネルが左から何番めかも示すように直す。
diagnostic の説明（`docs/diagnostics/03.md`）は、G03152 の見出しと、G03143 と G03144 の対象の一覧も直す。
G07173 の説明は、`docs/diagnostics/07.md` に足す。

出版の設定の `trim` は、今と同じく `{ width, height }` だけをとる。
`trim` は `size` の全体を置き換えるので、`trim` を使うビルドでは折りが無くなる。
`folds` と `fold-marks` は、そのまま残る。
`panels` が消えた後の `"panels"` と、小さくなった判型に収まらない位置は、描かずに警告を出す。

### 手で書く `folds`

`[page]` に `folds` を書くと、折りの位置を手で決められる。
書かなければ、`panels` の境をすべて折りにする。
`panels` も `folds` も無ければ、折りは無い。

`folds` は、どの判型でも、見開きモードでも使える。
`width` で書いたカバーに一行を足せば、フレームも判型も変えずに、折りトンボの付いた PDF を組み直せる。
出版の設定（`--publication`）を使う本では、`style.toml` のハッシュも固定している。
`folds` を足した後に、`publication.lock.json` を固定し直す必要がある。

```toml
folds = ["panels", "40mm"]     # 自動の位置に、左から 40 mm の折りを足す
folds = ["80mm", "207mm"]      # 自動をやめ、書いた位置だけにする
folds = []                     # 折りを無くす
```

`folds` は配列で、要素を次の形で書く。

| 要素 | 意味 |
| --- | --- |
| `"panels"` | `panels` の境のすべて |
| `"40mm"` | 仕上がりの左端から 40 mm の、縦の折り。`{ x = "40mm" }` と同じ |
| `{ x = "40mm", pages = "odd" }` | 奇数ページだけの、縦の折り |
| `{ y = "30mm" }` | 仕上がりの上端から 30 mm の、横の折り |

表には、`x` と `y` のちょうど一方を書く。
`pages` は `"all"`（既定）、`"odd"`、`"even"` のどれかである。
奇数と偶数は、PDF の中で何枚めのページかで数える。
ノンブルの数字とは関係しない。

見開きモードでも、`x` はどのページでも仕上がりの物理的な左端から測る。
ページの偶奇で左右を反転しない。

表と裏で位置が違う巻き三つ折りは、次のように書ける。
内側に入る面は 97 mm で、表では右、裏では左に来る。

```toml
[page]
size = { width = "297mm", height = "210mm" }
layout = "single"
folds = [
  { x = "100mm", pages = "odd" }, { x = "200mm", pages = "odd" },
  { x = "97mm", pages = "even" }, { x = "197mm", pages = "even" },
]
```

何を書いたのか読み取れない書き誤りだけを、エラーにする。
位置は、誤りのある要素とする。

| 書き方 | diagnostic |
| --- | --- |
| `x` と `y` を両方書く | G03144 |
| `x` も `y` も無い | G03166 |
| 表に未知のキーがある | G03136 |
| 配列でない。要素が文字列でも表でもない | G03142 |
| 寸法として読めない。`zw` で書く。`pages` が未知の値である | G03006 |

位置には、負の寸法も書ける。
仕上がりの少し外に線を求められたときのためである。

### 止めずに出す警告

読み取れた値では、ビルドを止めない。
刷り上がりが壊れうる値には警告を出し、描けるものはそのまま描く。
新しいコードの G07173 を使う。
dev と prod のどちらでも警告とし、エラーには上げない。
`--marks` が `japanese` か `western` で、印刷用の PDF を書くビルドでだけ出す。
線が収まるかどうかは、そのときの MediaBox で決まるためである。
`line = "none"` なら出さない。
位置は、元になった `folds` の要素か、`fold-marks` の値とする。

| 値 | 知らせること |
| --- | --- |
| 線が MediaBox に収まらない位置である | その折りだけを描かない |
| `panels` が無いのに `"panels"` を書いた | `"panels"` からは折りが出ない |
| 折りの位置が、仕上がりの端か、その外である | 紙の外を折る指定になっている |
| 同じページの同じ向きの二つの折りが、1 mm より近い | 書き誤りか、二重の指定の見込みがある。二つの位置を示す |
| `folds` に折りがあり、あるページで、`panels` の境の 0.25pt 以内に折りが無い | 絵柄を割り付けた境と、折る位置がずれる。境の位置と、一番近い折りとの差を示す。同じ境の警告は 1 件にまとめる |
| 折りの線が、ほかのトンボの線と重なるか交わる。センタートンボの、縁に直角の線と重なる場合を除く | 印刷所が読み違える見込みがある |
| `fold-marks` があるのに、`panels` も `folds` も無い | 線は出ない |

センタートンボとの重なりを除くのは、二つ折りの正しい形だからである。
`folds = []` は、折りを無くす指定なので、境に折りが無くても警告しない。

折りトンボはいつも塗り足しの外に描くので、手で書いた値でも、線が紙面の中に入ることは無い。
PDF/X-4 の違反の扱いは、この ADR では決めず、今の決まりに従う。

### 折りトンボの形

`--marks japanese` と `--marks western` のとき、折りごとに、紙の両側に一つずつ折りトンボを描く。
縦の折りは天と地に縦の線を、横の折りは左と右に横の線を置く。

- 始点は、裁ちトンボと同じである。
  日本式は塗り足しの端、欧文は塗り足しと 3 mm の大きいほうとする。
- 長さは 4 mm とする。
  センタートンボの、縁に沿う棒は始点から 5 mm にあるので、折りの線はどの位置でも交わらない。
- 太さは 0.25pt、色はレジストレーションの色とする。
  どちらも、今のトンボと同じである。
- 裁ちトンボとセンタートンボの形は変えない。

この形は、`[page]` の `fold-marks` で変えられる。

```toml
fold-marks = "dashed"
fold-marks = { line = "dashed", length = "5mm", weight = "0.05mm" }
```

文字列なら線種だけを、表なら次の三つを決める。
書かなかったものは既定の値にする。

| キー | 値 | 既定 |
| --- | --- | --- |
| `line` | `"solid"` は実線。`"dashed"` は 1 mm の線と 0.5 mm の空きの繰り返しで、長さの端で切る。`"none"` は描かない | `"solid"` |
| `length` | 0 より大きく、13 mm 以下。13 mm は、始点から MediaBox の端までの距離である | `"4mm"` |
| `weight` | 0 より大きく、2 mm 以下 | `"0.25pt"` |

範囲の外の値は G03143、`zw`、寸法として読めない値、未知の線種は G03006、未知のキーは G03136、文字列でも表でもない値は G03142 とする。

変えられるのは、案内や解説に違う値があった線種、長さ、太さだけにした。
天か地の片方だけに描く指定は、求める案内が見つからなかったので作らない。

折りトンボを描く出力は、今のトンボと同じである。
印刷用の PDF には、名前付きの PDF 出力も含めて、`--marks` に従って描く。
画面用の PDF（`pdf-screen`）には描かない。
EPUB と HTML は、`panels` と `folds` を読み込みで検査するだけで、出力には使わない。

### `layout-map.json` の `folds`

`panels` か `folds` を書くと、`mode` が `final` の `layout-map.json` の各ページに `folds` を足す（[root ADR 0663](0663-layout-source-map.md)）。

```json
"folds": {"x": [15419021], "y": []}
```

この例は、塗り足し 3 mm、トンボ無しで、左から 80 mm に折りがあるページのものである。

`x` は縦の折りの x 座標、`y` は横の折りの y 座標で、どちらも小さい順の整数の配列である。
座標系と単位は `trimBox` と同じにする。
`y` は、下から上へ増える PDF の座標で書く。
`style.toml` の `y` が上端からの距離なのとは、向きが逆である。
自動の折りと手で書いた折りは、混ぜて並べ、区別しない。
仕上がりの外の位置も、書いたとおりに入る。
sp で同じ値になる折りは、一つにまとめる。
警告は、まとめる前の値で判定する。
`pages` で絞った折りは、当てはまるページにだけ入る。

`--marks` と `fold-marks` の値によらず、必ず出す。
値は、`trimBox` の端に折りまでの距離を足したものである。
トンボや塗り足しを付けると `trimBox` が動くので、`folds` も同じだけ動く。
ゲラの `layout-map.json` には足さない。
ゲラは、判型をゲラの用紙に置き換えて組むためである。

折りの位置を書き出すのは、Aleph のような道具が、`style.toml` を解釈せずに折りの位置を使えるようにするためである。

`version` は 1 のままにする。
今の Aleph の読み手は、ページの未知のキーを読み飛ばす（[layout_map.rs の `RawPage`](https://github.com/tett23/aleph/blob/53f98e6e638edc92532557d1ffdc4cc8192a3a6b/src-tauri/src/layout_map.rs)）。

## 実装しないこと

- **`golem cover` の出力のトンボ**：先に PDF/X-4 と特色に対応する必要がある。
  別の ADR で決める。
- **背幅の自動計算**：`panels` の背幅は、書き手が書く。
  `golem cover --plan` は、本文のページ数と紙厚から背幅を計算できる。
  その値を `panels` とフレームの位置に渡す仕組みは、別の ADR で決める。
- **フレームをパネルから置くこと**：フレームの `x` は、今と同じく仕上がりの左端から書く。
- **斜めの折り、紙の途中で止まる折り**：天から地まで、または左から右まで通る折りだけを扱う。
- **山折りと谷折りの区別**：印刷所の案内で、折りトンボの線で区別するという記載は見つからなかった。
  カバーと帯では要らない。
- **面付けの折りの印**：折丁の印は、[ロードマップ](../roadmap.md) の面付けの項目で扱う。

## 型とデータ構造

```haskell
-- golem-project
data PageSize
  = NamedSize Text
  | CustomSize Sp Sp
  | PanelSize (NonEmpty Sp) Sp          -- パネルの幅と、判型の高さ

data FoldMarks = FoldMarks { fmLine :: FoldLine, fmLength :: Sp, fmWeight :: Sp }
data FoldLine = SolidFold | DashedFold | NoFold
data FoldItem = FromPanels | FoldAt Axis Sp FoldPages
data Axis = AxisX | AxisY
data FoldPages = AllPages | OddPages | EvenPages
-- Page に足す欄: pageFoldMarks :: FoldMarks、pageFolds :: Maybe [FoldItem]
-- pageTrimSize は、PanelSize のとき (幅の和, 高さ) を返す
foldsOf :: Page -> Int -> Folds         -- ページの番号 (1 から) ごとの折り

-- golem-pdf
data Folds = Folds { foldX :: [Sp], foldY :: [Sp] }   -- 仕上がりの左下からの位置
data FoldShape = FoldShape { fsDashed :: Bool, fsLength :: Sp, fsWeight :: Sp }
foldRules :: MarkStyle -> FoldShape -> Sp -> (Sp, Sp) -> Folds -> [Rect]
-- framePageWith に、形と折りを渡す引数を足す
```

`foldRules` は、結果の矩形を `markRules` と同じ座標で返す。
`style.toml` の `y` は上端から測るので、`foldsOf` が下端からの位置に直す。
`layout-map.json` を作る `PageFrame` にも、折りの位置の欄を足す。
`style.toml` のスキーマには、補完のために `panels`、`folds`、`fold-marks` を足す。

自動の折りの位置は、`PanelSize` の幅を左から足した値である。
幅は一つずつ sp に丸めてから足す。
そのため、`width` に和を書いた判型とは、数 sp 違うことがある。
1 sp は 1/65536 pt である。

## CLI の呼び出しとヘルプ

コマンドとオプションは増やさない。

```sh
golem build --target pdf --marks japanese
```

`--marks` のヘルプに、`panels` か `folds` があれば折りトンボも描くことを書く。

## 不変条件

- I1: 判型の幅は、`panels` の幅の和に等しい。
- I2: `folds` を書かないとき、折りの数は、パネルの数より 1 少ない。
- I3: 折りトンボの矩形は、BleedBox の内部と交わらず、MediaBox に収まる。
- I4: `length` が 4 mm 以下で `weight` が 0.25pt 以下なら、折りトンボの矩形は、センタートンボの、縁に沿う棒と交わらない。
- I5: 描いた折りについて、`foldRules` の矩形をページの座標に移すと、縦の線の中心の x 座標は同じページの `folds.x` に、横の線の中心の y 座標は `folds.y` に、1 sp の差までで等しい。
- I6: `panels` も `folds` も無いプロジェクトでは、PDF と `layout-map.json` のバイト列が変わらない。
- I7: `--marks none` の PDF は、インスタンス ID（trailer の `ID` と XMP の `InstanceID`）を除き、`fold-marks` の値によって変わらない。
- I8: `folds = ["panels"]` は、`folds` を書かないことと同じ折りになる。
- I9: 配列の要素の順は、`"panels"` を含めて、折りの位置を変えない。
- I10: G07173 の有る無しは、PDF を書くかどうかを変えない。

| 入力 | 期待 | 不変条件 |
| --- | --- | --- |
| パネルが 0 個 | G03152 | I1 |
| パネルが 1 個 | 折りは無い。`folds` は空の配列 | I2 |
| 同じ幅のパネルが 2 個 | 折りの線はセンタートンボの縦の線に重なる | I2、I5 |
| 背が 1 mm | 折りの線 2 本が、縁に沿う棒と交わらずに並ぶ | I4 |
| `bleed` が 0 mm、欧文 | 線は仕上がりの 3 mm 外から始まる | I3 |
| `bleed` が 0 mm、日本式 | 今と同じく G07002。塗り足しを付けられないときは、欧文なら折りトンボを出せる | I3 |
| `width` と `panels` の両方 | G03144 | I1 |
| `panels` のある本を `--galley` で組む | `folds` を出さない | なし |
| `folds = []` で、`panels` が 5 個 | 折りは無い。判型の幅は `panels` の和のまま | I1 |
| `width` の判型で `folds = ["80mm"]` | 折りが 1 本 | I5 |
| `folds = ["panels", "40mm"]` で、`panels` が 5 個 | 折りが 5 本 | I5、I9 |
| `folds = ["panels", "80mm"]` で、最初のパネルが 80 mm | G07173 の警告を出し、PDF を書く | I10 |
| `folds = ["0mm"]`、または判型の幅ちょうど | G07173 の警告を出し、線を描く | I3、I10 |
| 日本式、`bleed` が 3 mm で、`folds = ["-20mm", "80mm"]` | 80 mm だけを描き、G07173 の警告を出す | I3、I10 |
| 同じ `folds` で、`--marks none` | 警告は無い。`folds` には二つとも入る | I7 |
| `panels` が無く、`folds = ["panels", "80mm"]` | 80 mm だけを描き、G07173 の警告を出す | I10 |
| 幅 210 mm で `folds = ["105mm"]` | センタートンボに重ねて描く。警告は無い | I5 |
| `panels` が 3 個で、`folds` が奇数ページの境だけ | 偶数ページの境について、G07173 を境ごとに 1 件出す | I10 |
| `length` が 13 mm、13.1 mm | 前者は描く。後者は G03143 | I3 |
| `length` が 6 mm で、センタートンボの棒に掛かる | G07173 の警告を出し、線を描く | I10 |
| 見開きモードで `folds = ["80mm"]` | どのページも、物理的な左から 80 mm | I5 |
| `pages = "even"` の折りだけで、1 ページの本 | 折りは無い。エラーにしない | I5 |

## 受けいれ条件

- A1: 法哲学のカバーの `size` を `panels` に書き換え、`--marks japanese` で組むと、天と地の両方に、左から 80、207、226、353 mm の折りトンボが出る。
- A2: A1 に出力インテントを付けた PDF は、`golem validate pdf-x4` の違反が 0 件である。
- A3: 特色を一つ使うカバーを `shem separate` で分けると、C、M、Y、K と特色のすべての版で、A1 と同じ位置に線が出る。
- A4: `fold-marks = "dashed"` は 3 本の短い線になり、`"none"` では折りの線だけが消える。
- A5: 袖 70 mm、高さ 60 mm の帯を、五つのパネルで書くと、エラー無しで組め、TrimBox の高さが 60 mm になり、折りトンボが 4 か所に出る。
- A6: A1 に `folds = ["panels", "40mm"]` を足すと、40 mm の折りトンボが加わり、ほかの四つは動かない。
- A7: 上の巻き三つ折りの例を 2 ページで組むと、1 ページめは 100 と 200 mm、2 ページめは 97 と 197 mm に出る。
- A8: `{ y = "30mm" }` の折りトンボは、左右の塗り足しの外に、仕上がりの上端から 30 mm の高さで出る。
- A9: 今の法哲学のカバー（`width = "433.00mm"`）に `folds = ["80mm", "207mm", "226mm", "353mm"]` だけを足すと、A1 と同じ位置に折りトンボが出る。
  警告は出ない。
- A10: `panels` を残して `folds = ["80mm", "206mm", "226mm", "353mm"]` と書くと、207 mm の境に折りが無いという警告が出て、prod でも PDF を書く。
- A11: 出版の設定の `trim` で判型を小さくしても、`folds` の値のために PDF が出なくなることは無い。

## テスト設計

- `root ADR 0797 I1, I2` は、1 個から 6 個までのパネルを、`mm`、`pt`、`Q`、`in` で書いた小さな入力を総当たりする。
- `root ADR 0797 I3, I4, I5` は、トンボの二つの形、塗り足し 0、3、5 mm、背 1、5、10、19 mm の組み合わせで、`foldRules` を直に呼び、矩形の交わりと座標を調べる。
- `root ADR 0797 I8, I9` は、位置 3 個までと `"panels"` の並べかたを総当たりし、奇数と偶数のページで比べる。
- `root ADR 0797 I10` は、警告の表の行ごとに、dev と prod で PDF が書かれ、重大度が警告であることを確かめる。
- `root ADR 0797 I6, I7` は、既存の見本と、`fold-marks` の三つの線種の PDF を比べる。
  I7 では、インスタンス ID を除く。
- A3 は、版ごとの画像の天の余白を 1 行読み、線の位置を 0.1 mm の許容差で比べる。
  シェーディングの無い見本を使う。

## トレードオフ

勧める形と、比べた案は次のとおりである。

| 案 | 採るか | 理由 |
| --- | --- | --- |
| `size` にパネルの幅を書く | 採る | 判型の幅と折りの位置を、一つの値から出せる |
| `folds` に位置だけを書く形を、既定にする | 採らない | 幅は別に書くので、背幅を変えたときに幅と折りの両方を直すことになる |
| `folds` を、自動の位置に足すか置き換える指定として作る | 採る | 自動では表せない折りを書ける。二重の指定になるのは、手で書いた位置だけである |
| `folds` と `extra-folds` のように、置き換えと追加で欄を分ける | 採らない | 両方を書いたときの決まりが要る。`"panels"` を要素にすれば、一つの欄で済む |
| 印刷所の決まりに反する手の値を、エラーにする | 採らない | 入稿の直前に、PDF を出せなくなる。刷り上がりが壊れうることは警告で足りる |
| トンボの外側に、任意の線を書ける欄を作る | 採らない | 何でも描けるが、`layout-map.json` に折りとして出せない。折りだけの口でもない |
| 横の折りと、ページごとの折りを後にする | 採らない | `layout-map.json` の形を後で変えることになる。線の作りは縦の折りと同じで、足す量は小さい |
| `golem cover` の JSON のパネルから出す | 採らない | 出力が PDF/X-4 でなく、特色を拒む。入稿に使う PDF は `golem build` で作る |
| `golem build --folds 80mm,207mm` | 採らない | 折りの位置は本の寸法であり、組むたびに指定するものではない |

既定を実線にしたのは、二つの印刷所が 1 本の線を一般的としているためである。
長さの 4 mm には、印刷所の根拠は無い。
センタートンボと重ならないことから決めた。

次のことが分かれば、この決定を見直す。

- 印刷所が、天か地の片方だけなど、`fold-marks` で書けない形を求めている。
- `folds` の手の指定がほとんどのカバーで要ると分かった。
  そのときは、`panels` の書き方が合っていない。
- 使う印刷所が、破線か、別の長さか太さを指定していると分かった。
  `fold-marks` で合わせられるので、見直すのは既定の値だけである。
- 使う印刷所が、トンボのデータの中でセンタートンボと折りトンボを取り違えると分かった。
  二つ折りでは、二つの線が重なる。

`golem cover` も使う本では、パネルの幅が JSON と `style.toml` の両方に残る。
この二重は今と同じで、この ADR では減らない。

## 参考文献

- [グラフィック「折り加工の折り位置」](https://www.graphic.jp/data_guide/adobe_illustrator/check/direction)、[「トンボ」](https://www.graphic.jp/feature/trim_mark)
- [ウエーブの折りトンボの解説](https://www.wave-inc.co.jp/weblog/?p=67)
- [関西美術印刷「基本」](https://kanbi-comic.com/guide/order/base/)
- [D-MATE「無線綴じ」](https://www.d-mate.net/guide_data/guide_musen.html)、[「カバー」](https://d-mate.net/guide_data/guide_cover.html)
- [ブックプリントのカバーの案内](https://bookplt.com/help/bookcover)
- [印刷所の折りトンボの解説（InDesign）](https://iyoen.com/indesign-pdf-oritonbo/3091/)、[同（Illustrator）](https://iyoen.com/registration-illustrator-pdf/1171/)
- [PDF Press「How to Add Printer Marks to PDF」](https://pdfpress.app/blog/how-to-add-printer-marks-to-pdf)
- [golem-pdf ADR 0004](../golem-pdf/adr/0004-crop-marks-and-bleed.md)、[golem-pdf ADR 0007](../golem-pdf/adr/0007-registration-crop-marks.md)
- [root ADR 0400](0400-single-page-layout-with-fixed-left-and-right.md)、[root ADR 0547](0547-split-audited-diagnostics-by-cause-before-v1.md)、[root ADR 0663](0663-layout-source-map.md)、[root ADR 0697](0697-build-book-covers-and-dust-jackets.md)
