# ADR 0895: ktav で確かめたフォントの一覧を成果物の隣に書く

Status: accepted-pending

## 文脈

指示者は 2027-01-01 に、ktav のフォントライセンスの通過状況を SBOM のようなものとしてビルド成果物に含めるよう求めた。
SBOM は、ソフトウェアに入っている部品を並べた、プログラムで読める文書である。
この ADR では、一つの成果物に入るフォントと、それぞれについて ktav が確かめた結果を並べた文書を「一覧」と呼ぶ。

今の Golem は、ktav の判定をビルドを通すか止めるかにだけ使い、判定の結果を残さない。
[root ADR 0592](https://github.com/tett23/golem/blob/main/docs/adr/0592-use-ktav-font-permissions-in-standalone-builds.md) のビルドが通った後に、どのフォントを何を根拠に使ったかを成果物から知る方法は無い。

一覧の形式と中身は、[ktav ADR 0093](https://github.com/tett23/ktav/blob/main/docs/adr/0093-write-a-font-bill-of-materials.md)（同時に出す草案）が決める。
この ADR は、Golem がいつ一覧を作り、どこに置き、古い一覧をどう防ぐかを決める。

## 調査した事項

コードと仕様書は [`fb77acd`](https://github.com/tett23/golem/tree/fb77acd705b37881de070bc63f6317cf3fd70dfc) で読んだ。
手元の版では対象のビルドを動かせなかったので、`font-plan` の実際の出力は未確認である。

### ktav で確かめるビルド

Golem は、フォント一件ごとに ktav を起動し、全部が許可されたときだけ成果物を公開する。
[`buildWithKtav`](https://github.com/tett23/golem/blob/fb77acd705b37881de070bc63f6317cf3fd70dfc/modules/golem-cli/app/Golem/Cli/FontLicense.hs#L70-L108) は作業先に成果物を書き、使った個別許可を公開の直前に確かめ直してから、`build` を一度に置き換える。
一つでも許可されなければ、前の成果物が残る。
Windows では、このビルドは G08126 で止まる。

公開で入れ替わるのは、`build` の中の、選んだ出力のフォルダーだけである。
[`preparePublication`](https://github.com/tett23/golem/blob/fb77acd705b37881de070bc63f6317cf3fd70dfc/modules/golem-cli/app/Golem/Cli/FontLicense.hs#L210-L212) は、`build` のほかのファイルを写して残す。

### フォントの計画に載らないもの

配置した PDF の図版の中のフォントは、ktav に渡っていない。
[`fontPlan`](https://github.com/tett23/golem/blob/fb77acd705b37881de070bc63f6317cf3fd70dfc/modules/golem-driver/src/Golem/Driver.hs#L2271-L2291) は、HTML と EPUB に同梱するフォントと、PDF に Golem が埋め込むフォントだけを並べる。
図版の取り込みは、[フォントが埋め込まれていること](https://github.com/tett23/golem/blob/fb77acd705b37881de070bc63f6317cf3fd70dfc/modules/golem-pdf/src/Golem/Pdf/Import.hs#L1751-L1752) だけを調べ、その場所で Type0 と Type3 を除くフォントの名前を読める。

### 読み手と前例

`--font-approval` の完了の知らせに欄を足しても、今の Aleph は読める。
Aleph の [完了の知らせの型](https://github.com/tett23/aleph/blob/1d2019719315cc542434e7ee91047cf4870b5f7e/src-tauri/src/font_output.rs#L68-L78) は、知らない欄を拒む指定を持たない。

PDF の隣に付随のファイルを書く前例はある。
`plates.json` は PDF の隣にあり、`pdfSha256` で PDF と結び付く。
[root ADR 0800](https://github.com/tett23/golem/blob/main/docs/adr/0800-keep-the-last-good-pdfs-outside-build.md) の控えは、PDF と隣のファイルを写し、すべてのバイトが前の控えと等しければ足さない。
写すのは、[ビルドが書いたファイルの並び](https://github.com/tett23/golem/blob/fb77acd705b37881de070bc63f6317cf3fd70dfc/modules/golem-driver/src/Golem/Driver.hs#L767-L770) にあるものだけである。

[CycloneDX の仕様の概要](https://cyclonedx.org/specification/overview/) は、`*.cdx.json` を一覧と認識される名前として挙げる。

samples とマニュアルには、`check = "ktav"` を書いた本が見つからなかった。

## 実装すること

### 書くビルド

ktav で確かめるビルドは、ゲラを除き、PDF と、フォントを同梱する設定の HTML と EPUB に、一つずつ一覧を書く。
使ったフォントが一つも無くても書く。
対象は、`manifest.toml` の `check = "ktav"` か `--check-font-licenses` で確かめたビルドである。
一覧を切る設定は作らない。
ktav で確かめることを選んだ人に、その結果を渡さない理由が無いからである。

一覧に、許可されなかったフォントは現れない。
許可が一つでも無ければ、今までどおりビルドが止まり、成果物も一覧も公開しない。

### 置き場所

一覧の名前は `fonts.cdx.json` とし、次の場所に置く。

| 出力 | 一覧の場所 |
| --- | --- |
| `pdf` | `build/pdf/fonts.cdx.json` |
| `pdf-screen` | `build/pdf-screen/fonts.cdx.json` |
| `pdf:<名前>` | `build/pdf-outputs/<名前>/fonts.cdx.json` |
| `epub`（フォントを同梱） | `build/epub/fonts.cdx.json` |
| `html`（フォントを同梱） | `build/font-bom/html/fonts.cdx.json` |

[エディション](https://github.com/tett23/golem/blob/main/docs/adr/0848-build-editions-from-shared-sheets.md) では、`build` を `build/editions/<名前>` に読み替える。

HTML の一覧だけは、出力のフォルダーの外に置く。
`build/html` は丸ごとサーバーに置かれるので、そこに書くと一覧を意図せず公開してしまう。

成果物の中には一覧を入れない。
PDF に添付すると入稿する PDF のバイト列が変わり、EPUB のコンテナに入れると読者に配る本に制作の記録が混じる。
隣に置けば、渡す相手に応じて一覧を付けるかどうかを選べる。

### 手順

一覧は、成果物のバイト列が決まった後に作り、成果物と同時に公開する。

1. 今までどおりフォントを確かめ、作業先に成果物を書く。
2. PDF と EPUB では、作業先のファイルの SHA-256 を計算する。HTML はファイルが一つに決まらないので、`artifact` を null とする。
3. 今までどおり、使った個別許可を確かめ直す。
4. 出力ごとに `ktav --json license bom --project <ルート> --require-approved` を呼び、計画のうちその出力のフォント、図版のフォント、成果物の名前と SHA-256 を標準入力に渡す。`--ktav-state-dir` があれば `--state-dir` として渡す。
5. 標準出力のバイト列を、変えずに作業先の一覧の場所に書き、ビルドが書いたファイルの並びに加える。
6. 成果物と一覧を一度に公開する。

HTML を組むときは、`build/font-bom/html` も、選んだ出力のフォルダーと同じく入れ替える。
今の公開の処理は、選んでいないフォルダーを前の `build` から作業先へ写すので、そのままでは新しい一覧とぶつかる。

PDF の一覧は、並びに加えるので [root ADR 0800](https://github.com/tett23/golem/blob/main/docs/adr/0800-keep-the-last-good-pdfs-outside-build.md) の控えにも入る。

一覧を作れなければ、G08126 で止め、成果物も公開しない。
一覧の無い成果物を出すと、確かめていないビルドの成果物と見分けが付かないからである。

`license bom` を持たない古い ktav のときは、G08126 の文面で要る ktav の版を示す。
古いかどうかは、`license bom` が失敗したときに `ktav --version` で調べる。
版の番号は、[ktav ADR 0093](https://github.com/tett23/ktav/blob/main/docs/adr/0093-write-a-font-bill-of-materials.md) を含む最初のリリースの番号とし、実装のときに決める。

### 古い一覧を残さない

ktav で確かめないビルドは、書き出すターゲットの場所に残る一覧を消す。
前のビルドの一覧が新しい成果物の隣に残ると、確かめていないフォントを確かめたように見せてしまう。
HTML では `build/font-bom/html` の一覧を消す。
フォントを同梱しない設定に変えた HTML と EPUB でも、同じく消す。
ゲラは印刷用 PDF を書き換えないので、どの一覧も消さない。

成果物を別の場所へ写した後も、組が合っているかを確かめられる。
PDF と EPUB の一覧は成果物の SHA-256 を持つので、手元のファイルの値と比べればよい。

### 一覧の入力

一覧は、[root ADR 0002](https://github.com/tett23/golem/blob/main/docs/adr/0002-determinism.md) が決めるビルドの入力のほかに、ktav の版、カタログ、個別許可を入力とする。
決められた入力にこの三つは無いので、一覧に限って補う。
PDF、HTML、EPUB のバイト列は、今までどおりこの三つで変わらない。

### 図版の PDF のフォント

配置した PDF の図版の中のフォントは、ktav が見ていないものとして一覧に載せる。
載せなければ、一覧が成果物のフォントをすべて示しているように読めてしまう。
そのために、取り込みで見つけたフォントの名前を、図版のパスと SHA-256 と一緒に集める。
集めるのは、置いたページが使うフォントである。
同じファイルの違うページを置いたときは一件にまとめ、名前を合わせる。
Type0 のフォントは、子孫の CIDFont の名前で一件と数える。
Type3 のフォントも数える。
名前の無いフォントは `(unnamed)` と書く。
HTML と EPUB は PDF の図版の代わりに `web` の画像を使うので、並びは空になる。
図版に許可の無いフォントがあるかは分からないので、ビルドは止めない。

### 外部で確かめるビルドへの知らせ

`--font-approval` のビルドでは、Golem は一覧を書かず、一覧を書く材料を完了の知らせの `fontBoms` に足す。
このモードでは、確かめるのも公開するのも呼び出し側だからである。
要素は、作業先からの相対パス `path` と、`ktav license bom` の標準入力にそのまま渡せる `input` を持つ。
`path` は、上の置き場所の表の場所とする。

`fontBoms` の並びは、一覧が一つも要らないときも空で書く。
フォントを同梱しない HTML と EPUB、ゲラの要素は書かない。
呼び出し側は、並びが無いことで、対応していない Golem を見分けられる。
知らせの `version` は 1 のままとする。
今の読み手は知らない欄を無視し、ほかの欄の意味は変わらないからである。

Aleph がこの知らせを使って一覧を書き、古い一覧を消すことは、[aleph ADR 0375](https://github.com/tett23/aleph/blob/main/docs/adr/0375-write-the-font-bill-of-materials-in-aleph-builds.md)（同時に出す草案）が決める。

### 仕様書

仕様書の「単体ビルドのフォント許諾」に一覧の場所と手順を、「外部からフォントの使用を確認するビルド」に `fontBoms` を書く。

## 実装しないこと

次の出力には一覧を書かない。

- ゲラ。確認のための出力で、渡す成果物ではない。
- フォントを同梱しない HTML と EPUB、text、markdown。フォントのファイルを含まない。

次のフォントは一覧に載せず、一覧の中の固定の文でそのことを示す。

- 輪郭だけで描いた字のフォント。PDF にフォントのファイルが入らず、今の ktav の確認の対象でもない。
- SVG の図版の中のフォント。今の `font-plan` に載らず、ktav も確かめていない。どのフォントで描くかを集める方法は調べていない。

`golem preflight` は変えない。
このコマンドは PDF をファイルに書かず、ktav も呼ばない。

Windows の対応は増やさない。
ktav で確かめるビルドがもともと動かないので、一覧も書かない。

ICC プロファイルと画像の権利は扱わない。

## 型とデータ構造

図版のフォントを次の型で持つ。

```haskell
data FigureFonts = FigureFonts
  { ffTarget :: !Text,       -- PlannedFont の pfTarget と同じ値
    ffFigure :: !FilePath,   -- ワークスペースからの相対パス
    ffSha256 :: !Text,       -- 図版のファイルの SHA-256
    ffNames :: ![Text]       -- BaseFont の名前。無ければ "(unnamed)"。重なりを除いて並べる
  }
```

ktav に渡す JSON は次の形とする。

```json
{
  "version": 1,
  "target": "pdf",
  "generator": { "name": "golem", "version": "1.0.0" },
  "artifact": { "name": "book.pdf", "sha256": "…" },
  "fonts": [
    {
      "target": "pdf", "role": "body", "path": "fonts/NotoSerifJP-Regular.otf",
      "face": 0, "sha256": "…", "use": "pdf-subset", "documents": []
    }
  ],
  "figureFonts": [
    { "figure": "figures/chart.pdf", "sha256": "…", "names": ["ABCDEF+Helvetica"] }
  ]
}
```

完了の知らせの `fontBoms` は次の形とする。
`input` は上の標準入力と同じ形であり、ここでは二つの欄だけを示す。

```json
"fontBoms": [
  { "path": "build/pdf/fonts.cdx.json", "input": { "version": 1, "target": "pdf" } }
]
```

## 不変条件

- `I1`: ゲラでなく、ktav で確かめるビルドが成功したとき、書き出した PDF と、フォントを同梱する設定の HTML と EPUB のそれぞれに、一覧がちょうど一つある。
- `I2`: PDF と EPUB の一覧が持つ SHA-256 は、隣の成果物の SHA-256 と等しい。
- `I3`: 一覧のバイト列は、ktav の標準出力と等しい。
- `I4`: 一覧を作れなかったビルドの前後で、`build` の中身は等しい。
- `I5`: `--font-approval` を使わず、ktav で確かめないビルドか、フォントを同梱しない設定のビルドが成功したとき、書き出したターゲットの一覧の場所にファイルは無い。
- `I6`: 選ばなかった出力の一覧は、ビルドの前後で等しい。ゲラでは、すべての一覧が等しい。
- `I7`: 同じ入力では、ktav で確かめるビルドと確かめないビルドの成果物のバイト列は等しい。
- `I8`: `build/html` の下に一覧は無い。
- `I9`: PDF の出力で渡した `figureFonts` の（図版の SHA-256、名前）の集合は、配置した図版のページが使うフォントの（図版の SHA-256、名前）の集合と等しい。
- `I10`: `I1` のビルドで PDF の控えを足したとき、その控えに PDF の隣と同じバイト列の一覧がある。
- `I11`: `--font-approval` のビルドが完了したとき、`fontBoms` の（`path`、`input`）の集合は、同じ本を ktav で確かめるビルドが書く一覧の場所と、そのときの ktav の標準入力の集合と等しい。ゲラでは空である。

| 入力 | 期待 | 不変条件 |
| --- | --- | --- |
| すべての字が輪郭の PDF | `fonts` が空の入力を渡し、一覧を書く | I1, I2 |
| フォントが一つの PDF | 一覧が一つ | I1, I2, I3 |
| PDF、名前付き PDF、HTML、EPUB を一度に組む | 一覧が四つ | I1, I8 |
| フォントを同梱しない HTML | 一覧は無く、前の一覧も消える | I1, I5 |
| 前の一覧がある状態で、確かめる HTML をもう一度組む | 新しい一覧に替わる | I1, I3 |
| 確かめる PDF を組み、控えを足す | 控えに一覧がある | I10 |
| 許可がすべてある | 成果物と一覧を公開する | I1 |
| 許可が一つ足りない | 前の `build` のまま | I4 |
| ktav に `license bom` が無い | G08126 を出し、前の `build` のまま | I4 |
| 確かめるビルドの後に、確かめないビルド | 一覧が消える | I5, I7 |
| `pdf` だけを選んだビルド | `epub` の一覧は元のまま | I6 |
| ktav で確かめるゲラ、確かめないゲラ | 一覧を書かず、どの一覧も元のまま | I6 |
| 図版の PDF が無い | `figureFonts` が空 | I9 |
| フォントを持たない PDF の図版が一つ | その図版の名前が空 | I9 |
| 同じ図版を二か所に置く | 図版が一件 | I9 |
| 同じファイルの違うページを二つ置く | 図版が一件で、名前は二つのページの和 | I9 |
| Type0 のフォントを一つ持つ図版 | 子孫の CIDFont の名前が一つ | I9 |
| `BaseFont` の無い Type3 のフォントを持つ図版 | `(unnamed)` | I9 |
| `--font-approval` で PDF と、同梱しない HTML を組む | `fontBoms` の要素は PDF の一つ | I11 |
| `--font-approval` でゲラを組む | `fontBoms` は空の並び | I11 |

## 受けいれ条件

- `A1`: [ktav ADR 0093](https://github.com/tett23/ktav/blob/main/docs/adr/0093-write-a-font-bill-of-materials.md) を含む ktav を使い、フォントのライセンス文書を持つ本を組むと、置き場所の表の五つの一覧がすべてできる。
- `A2`: `A1` の一覧を cyclonedx-cli の `validate` が CycloneDX 1.6 として受けいれる。
- `A3`: 同じ本を、同じ版の ktav、同じカタログ、同じ個別許可で二度組んだ一覧が、バイト単位で等しい。
- `A4`: `fontBoms` を足した完了の知らせを、今の Aleph の知らせを読む関数が受けいれる。

## テスト設計

テストの名前は `root ADR 0895 I1: …` の形にする。

- I1 から I6、I8、I10 は、標準入力を記録して決まった答えを返す偽の ktav を使い、出力の組み合わせを列挙して確かめる。
- I4 では、偽の ktav が誤りを返す、途中で終わる、`license bom` を知らない、の三つを試す。
- I7 は、同じ本を二つのビルドで組んで成果物を比べる。
- I9 は、フォントを持たない図版、一つ持つ図版、二つ持つ図版を組み合わせて、渡した名前を比べる。
- I11 は、同じ本を二つのビルドで組み、知らせの `input` と、偽の ktav が記録した標準入力を比べる。
- A1 から A3 は、版を固定した ktav と cyclonedx-cli を使う CI のテストで確かめる。
- A4 は、Golem が書いた知らせを Aleph の単体テストの資料に置いて確かめる。

## トレードオフ

古い ktav を使う人のビルドは、この版から止まる。
一覧を省いて通すこともできるが、一覧の有無が ktav の版で変わると、無いことの意味が分からなくなる。

利用者は、成果物の隣に求めていないファイルを一つ得る。
入稿のときにフォルダーごと渡すと、使ったフォントの名前が相手に伝わる。
契約の情報とパスは、[ktav ADR 0093](https://github.com/tett23/ktav/blob/main/docs/adr/0093-write-a-font-bill-of-materials.md) により一覧に入らない。

控えが一つ増えることがある。
PDF のバイト列が同じでも、カタログの更新だけで一覧が変わると、控えは別のものとして足される。

[aleph ADR 0375](https://github.com/tett23/aleph/blob/main/docs/adr/0375-write-the-font-bill-of-materials-in-aleph-builds.md) を含まない Aleph で HTML を組むと、前に Golem で組んだときの一覧が残る。
HTML の一覧は成果物の SHA-256 を持たないので、一覧だけからは古いと分からない。

ktav の起動が、出力ごとに一回増える。
手元の小さなカタログ（593 KB）では、一件の判定は 0.018 秒だった。
大きいカタログと、フォントの多い本での時間は測っていない。

図版のフォントは、名前が分かるだけで権利は分からない。
一覧を読む人は、`not-examined` の図版について、図版を作った人に確かめる必要がある。

## 参考文献

- [CycloneDX Specification Overview](https://cyclonedx.org/specification/overview/)
- [CycloneDX 1.6 JSON スキーマ](https://raw.githubusercontent.com/CycloneDX/specification/master/schema/bom-1.6.schema.json)
