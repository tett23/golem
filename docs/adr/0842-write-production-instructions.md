# ADR 0842: 製本の指示を production.json に書く

Status: accepted-pending

## 文脈

本を注文するとき、PDF のほかに、綴じ方、本文の用紙、ページ数、束幅を印刷所へ伝える。
束幅とは、本文の紙を重ねた厚みをいう。
Golem には、この条件を書く場所が無い。
書き手は、組み終えた PDF のページ数を数え、注文欄とカバーの設定に手で写す。
原稿を直してページ数が変わると、カバーの背幅だけが古いまま残る。

そこで、製本の条件を `manifest.toml` に書き、組版の結果と合わせて印刷用 PDF の隣に書き出す。
カバーの背幅は、そのファイルから計算する。
後の ADR が決める変形断裁、コデックス装、小口の加工、遊び紙の指示も、同じファイルに載せる。

## 調査した事項

確かめたのは、main のコミット `256b299475ba1dd848f0217714d71f3bf87b36ad` のソースである。

カバーの背幅は、手で書いたページ数から決まる。
`golem cover` は、`spine` の `bodyPages` を 2 で割って切り上げ、紙厚を掛けて `adjustmentMm` を足す（[Cover/Config.hs](https://github.com/tett23/golem/blob/256b299475ba1dd848f0217714d71f3bf87b36ad/modules/golem-cli/shared/Golem/Cli/Cover/Config.hs#L141-L157)）。
本文の PDF は読まないので、`bodyPages` が違っていても止まらない。
`Paper` は名前、重さ、任意の紙厚からなり、重さは坪量か、斤量と原紙の寸法と枚数で表す（[同](https://github.com/tett23/golem/blob/256b299475ba1dd848f0217714d71f3bf87b36ad/modules/golem-cli/shared/Golem/Cli/Cover/Config.hs#L36-L46)）。

印刷用 PDF の隣には、すでにいくつかの JSON を書いている。
`plates.json` は版 1 で、PDF の SHA-256 を持ち、キーの順を固定する（[Driver.hs](https://github.com/tett23/golem/blob/256b299475ba1dd848f0217714d71f3bf87b36ad/modules/golem-driver/src/Golem/Driver.hs#L2707-L2725)）。
名前付き PDF は `build/pdf-outputs/<名前>/` に、強制出力は `build/pdf-forced/` に、同じ組で書く。

製本の方式は `style.toml` に持たないと決めてある。
[golem-driver ADR 0021](../golem-driver/adr/0021-hidden-folios.md) は、そのために中綴じの本では利用者が隠しノンブルを止めると決めた。

`finishing.json` の読み手は、知らない値を拒む。
shem は、版 1 以外、知らないキー、`explicit` と `automatic` 以外の `spine.mode` をエラーにする（[finishing.rs](https://github.com/tett23/shem/blob/a59c2b108558687c55dcbbd9c232f13ceeef1ce4/src/cli/cover_preview/finishing.rs#L51-L71)、[同](https://github.com/tett23/shem/blob/a59c2b108558687c55dcbbd9c232f13ceeef1ce4/src/cli/cover_preview/finishing.rs#L265-L282)）。

## 実装すること

### `[production]`

`manifest.toml` に、任意の表 `[production]` を足す。
この表がある本だけが、製本の指示を書き出す。

```toml
[production]
method = "perfect"

[production.body-paper]
name = "上質紙"
grammage-gsm = 81.4
thickness-mm = 0.1
```

| キー | 値 | 省いたとき |
| --- | --- | --- |
| `method` | `"perfect"`（無線綴じ）、`"saddle"`（中綴じ）、`"case"`（上製） | 未指定 |
| `body-paper` | 本文用紙の表 | 未指定 |

`body-paper` は、[root ADR 0697](0697-build-book-covers-and-dust-jackets.md) の `Paper` と同じ内容を持つ。
`name` と重さは必須で、`thickness-mm` は任意とする。
重さは、`grammage-gsm` か、`ream = { kg = 70.5, width-mm = 788, height-mm = 1091, sheets = 1000 }` のどちらか一方で書く。
数は、書いた十進の数のとおりの有理数として読む。
書いていない条件は、推測して補わず、JSON では null、指示書では「未指定」とする。
坪量から紙厚を求めることもしない。

### 書き出すファイル

`golem build` は、印刷用 PDF の隣に、`production.json` と `production.txt` を書く。
前者はプログラムが読み、後者は人が読む。
名前付き PDF と強制出力でも、それぞれの PDF の隣に書く。
画面用の PDF には書かない。
PDF をエラーで書かないときは、この二つも書かない。

`production.json` の版は 1 とする。
キーは次の表の順に、空白を置かず一行で書き、改行で終える。
どのキーも必ず書く。
値が無いときは null とし、配列では空の配列とする。
ただし、用紙の `thicknessMm` は、今の `finishing.json` と同じく、紙厚が無ければキーごと省く。
用紙のオブジェクトの中のキーの順は定めない。

| キー | 型 | 意味 |
| --- | --- | --- |
| `version` | 整数 | 1 |
| `pdf` | 文字列 | 本文の PDF のファイル名 |
| `pdfSha256` | 文字列 | 本文の PDF の SHA-256。小文字の十六進 |
| `pageCount` | 正の整数 | 本文の PDF のページ数。白ページを含む |
| `leaves` | 正の整数 | 本文の葉数。`ceil(pageCount / 2)` |
| `trim` | オブジェクト | 仕上がりの `widthMm` と `heightMm` |
| `trimBox` | 数四つの配列 | 1 ページ目の TrimBox。左、下、右、上の順の pt |
| `binding` | 文字列か null | 綴じの側の `left` か `right`。左右固定モードの本では null |
| `method` | 文字列か null | 製本の方式 |
| `signature` | 整数か null | 折丁のページ数。未採択の草案 0844 が値を決める |
| `thread` | 文字列か null | 糸の色。未採択の草案 0844 が値を決める |
| `bodyPaper` | オブジェクトか null | 本文用紙。`finishing.json` の用紙と同じ形 |
| `blockThicknessMm` | 数か null | 束幅 |
| `die` | オブジェクトか null | 変形断裁の型。root [ADR 0843](0843-cut-pages-to-a-die-shape.md) が中身を決める |
| `edges` | 配列 | 小口の加工。[root ADR 0845](0845-order-edge-dyeing-and-gilding.md) と、未採択の草案 0846 が中身を決める |
| `inserts` | 配列 | 遊び紙と別紙。[root ADR 0847](0847-order-flyleaves-and-inserted-sheets.md) が中身を決める |

後の ADR が値を決めるキーも、版 1 に初めから置く。
その ADR を実装するまでは、null か空の配列を書く。
ここに無いキーを足すときは、版を 2 にする。

`blockThicknessMm` は、葉数に本文用紙の紙厚を掛けた値とする。
紙厚が無ければ null とし、表紙の厚さと印刷所ごとの補正は含めない。
`trim` の値は、sp で持つ判型を mm に直し、小数 4 桁に丸める。
1 sp は約 0.0000054 mm なので、この丸めで 0.001 mm 刻みの指定は元の数に戻る。
座標は、`finishing.json` と同じく PDF のページボックスと同じ丸めで書く。

`production.txt` は、PDF の名前と SHA-256 を先頭に置き、同じ内容を日本語で一行に一つずつ書く。

```text
本文の PDF: my-book.pdf
SHA-256: 0123…
仕上がり: 幅 128 mm、高さ 182 mm
ページ数: 160（80 葉）
製本: 右綴じ、無線綴じ
本文用紙: 上質紙、81.4 g/m2、紙厚 0.1 mm
束幅: 8 mm（80 葉 × 0.1 mm。表紙と補正を含まない）
```

### `golem cover` の背幅

`golem cover` の `spine` に、`mode` が `"production"` の書き方を足す。

```json
{"mode": "production", "file": "build/pdf/production.json", "adjustmentMm": 0.3}
```

背幅は、`blockThicknessMm` に `adjustmentMm` を足した値とする。
`adjustmentMm` を省くと 0 とし、`file` は `artwork` と同じく設定ファイルのディレクトリの中の相対パスとする。
今の `widthMm` と `bodyPages` の書き方は残す。

本文用紙は `production.json` から取る。
root [ADR 0697](0697-build-book-covers-and-dust-jackets.md) のうち `bodyPaper` を必須とする部分を変え、二か所の用紙が食い違わないように、この書き方では `bodyPaper` をエラーにする。

次のどれかに当たれば、理由を示して出力しない。

- `production.json` の版が 1 でない、または形が上の表に合わない。
- `pdf` の名前のファイルが隣に無い、または SHA-256 が合わない。
- `trim` の寸法か、null でない `binding` が、カバーの設定と違う。
- `blockThicknessMm` が null であるか、背の面の無い `saddle` である。

`spine.mode` が `production` のカバーでは、`finishing.json` を版 2 で書く。
版 1 の読み手は、この値を拒むためである。
版 2 は、版 1 のキーに `binding` と `die`（型の無いカバーでは null）を足した形とする。
`spine` は、`widthMm`、`mode`、`productionPdfSha256`、`blockThicknessMm`、`adjustmentMm` の五つのキーを持つ。
版 2 のキーの順は、どの入れ子でも定めない。
`spine.mode` が `explicit` か `automatic` の、型の無い `cover` と `jacket` は、今と同じバイト列の版 1 で書く。
版 2 を読む変更は [shem ADR 0146](https://github.com/tett23/shem/blob/main/docs/adr/0146-preview-die-cut-covers.md) が受け持ち、golem はその shem が出た後に版 2 を書き始める。

## 実装しないこと

- 隠しノンブルを `method` で切り替えない。[golem-driver ADR 0021](../golem-driver/adr/0021-hidden-folios.md) のとおり、中綴じの本では利用者が `enabled = false` を書く。
- 中綴じのページ数が 4 の倍数かは検査しない。`preflight.toml` の `page-count` の `multiple-of` が、同じ検査を持つ。
- PP などの表紙の加工は `production.json` に書かない。`golem cover` の設定が持ち、`finishing.json` に載る。
- `golem pdf replace` は `production.json` を写さない。差し替えた PDF は SHA-256 が違い、`golem cover` が古い指示を拒む。
- 印刷所の注文書の形式と、注文の送信は扱わない。

## 型とデータ構造

```haskell
data Method = Perfect | Saddle | Case
data Production = Production {prodMethod :: !(Maybe Method), prodBodyPaper :: !(Maybe Paper)}
data Spine = Explicit !Rational | Automatic !Integer !Rational | FromProduction !FilePath !Rational
```

`Manifest` に `manifestProduction :: Maybe Production` を足し、`Paper` とその JSON の書き方は golem-project に移して両方の JSON で使う。

## 不変条件

- I1: `[production]` の無い本の出力ディレクトリは、この変更の前と同じファイルとバイト列になる。
- I2: `[production]` を足しても、印刷用 PDF のバイト列は変わらない。
- I3: `production.json` の `pdfSha256` は隣の PDF の SHA-256 と、`pageCount` はその PDF のページ数と等しい。
- I4: `production.json` は表のキーを表の順にすべて持ち、書いていない条件は null か空の配列である。
- I5: `inserts` が空の本の `blockThicknessMm` は、紙厚があれば葉数と紙厚の積に等しく、無ければ null である。
- I6: `golem cover` の `production` の背幅は、`blockThicknessMm` と `adjustmentMm` の和に等しい。
- I7: `golem cover` は、`production` の書き方で上に挙げた拒む条件に一つでも当たれば、何も書かない。
- I8: `spine.mode` が `explicit` か `automatic` の、型の無いカバーの `finishing.json` は、今と同じバイト列である。

| 入力 | 期待 | 不変条件 |
| --- | --- | --- |
| `[production]` が無い | 二つのファイルを書かない | I1 |
| 空の `[production]` | 方式、用紙、束幅が null | I2, I4, I5 |
| 1 ページ、紙厚 0.1 mm | 1 葉、束幅 0.1 mm | I3, I5 |
| 97 ページ、紙厚 0.1 mm | 49 葉、束幅 4.9 mm | I3, I5 |
| 紙厚の無い用紙で背幅を求める | エラー、出力なし | I5, I7 |
| 補正 0.3 mm、束幅 4.9 mm | 背幅 5.2 mm | I6 |
| PDF を組み直し、`production.json` だけ古い | エラー、出力なし | I7 |
| `binding` が null の `production.json` | 綴じの側を比べずに通る | I7 |
| `method` が `saddle` の本の `cover` | エラー、出力なし | I7 |

## 受けいれ条件

- A1: 160 ページの見本で、`production.json` と `production.txt` が PDF の隣にでき、上の例の値になる。
- A2: A1 の本を 2 ページ増やして組み直すと、カバーの設定を変えずに、背幅が紙厚の分だけ増える。

## テスト設計

I1、I2、I8 は、`[production]` の有無と三つの `spine` の書き方で出力を作り、バイト列を比べる。
I3、I4、I5 は、1、2、97 ページの小さな本で JSON を読み、PDF から数えたページ数と照らす。
I6 と I7 は `CoverSpec.hs` に足し、寸法、綴じの側、SHA-256 を一つずつ変えて拒むことを確かめる。
A1 と A2 は、`golem build` と `golem cover` を続けて走らせて確かめる。
名前は `root ADR 0842 I5: block thickness is leaves times paper thickness` の形とする。

## トレードオフ

`[production]` を `manifest.toml` に置くと、紙面を決める `style.toml` は製本の方式を知らないままになる。
そのため、方式に合わせて紙面を変える作業は、書き手に残る。
使わない機能のキーも常に書くので `production.json` は長くなるが、機能を足しても版は変わらない。

## 参考文献

- [root ADR 0660](0660-print-plate-contract.md)、[root ADR 0697](0697-build-book-covers-and-dust-jackets.md)、[root ADR 0798](0798-write-pdfs-stopped-only-by-golems-own-checks.md)、[root ADR 0799](0799-replace-pages-of-finished-pdfs.md)。
- [golem-driver ADR 0021](../golem-driver/adr/0021-hidden-folios.md)。
