# ADR 0840: 加工版を別の PDF に書き出す

Status: accepted-pending

## 文脈

Golem は、箔やニスの版を、印刷用 PDF の中の特色として書く（[root ADR 0660](0660-print-plate-contract.md)）。
しかし、同人誌の印刷所の多くは、加工の場所を墨 100% で塗った、別のファイルを求める。
書き手は、Golem の PDF から箔だけを取り出し、墨に塗り替える作業を、ほかのソフトですることになる。

この作業では、箔の位置がずれたり、印刷用のデータに箔の色が残ったりしやすい。
そこで、この ADR は、同じ組版の結果から加工版ごとの PDF を `golem build` が書く設定を足す。

## 調査した事項

### 印刷所の案内

加工版は、印刷用のデータと同じトンボと座標で、墨 100% のベタで作る社が多く、渡し方は社によって違う。

| 渡し方 | 印刷所 |
| --- | --- |
| 別のファイル | [大陽出版](https://www.taiyoushuppan.co.jp/doujin/product/kihon/hotstamp-data.php)、[栄光](https://www.eikou.com/making/special-binding/)、[トム出版](https://www.tomshuppan.co.jp/manual/tokushu_genkou_sakusei.html) |
| 同じファイルの別のレイヤー（高精細箔は別のファイル） | [緑陽社](https://www.ryokuyou.co.jp/doujin/option/haku.html) |
| どちらでもよい | [ねこのしっぽ](https://www.shippo.co.jp/neko/price/op/foil_stamp.shtml) |

[プリントパック](https://www.printpac.co.jp/contents/lineup/kakou_haku/index.html) は、K100% 以外の箔のデータを再入稿とする。
複数の箔は、箔ごとにレイヤーかファイルを分ける（[浅田屋](https://haku-asadaya.com/contents/data-guide/)、[STARBOOKS](https://www.starbooks.jp/lp/etching/)）が、STARBOOKS は PDF では別々のファイルを求める。
特色の版名での入稿を求める案内は、読んだ範囲に無かった。

### 今の Golem の出力

ソースは、main のコミット `256b29947` で読んだ。

- 版を宣言した本では、印刷用 PDF の隣に `plates.json` を書き、宣言したすべての版を載せる（[Driver.hs の 2557 行め](https://github.com/tett23/golem/blob/256b299475ba1dd848f0217714d71f3bf87b36ad/modules/golem-driver/src/Golem/Driver.hs#L2557-L2561)）。
- 宣言した版の色空間は、塗るかどうかによらず、最初のページのリソースに置く（[Draw.hs の 1234 行め](https://github.com/tett23/golem/blob/256b299475ba1dd848f0217714d71f3bf87b36ad/modules/golem-typeset/src/Golem/Typeset/Draw.hs#L1234-L1235)）。
- トンボの線は、`Separation` の `All` で塗る（[golem-pdf ADR 0007](../golem-pdf/adr/0007-registration-crop-marks.md)）。

## 実装すること

### 設定

`manifest.toml` の `[targets.pdf]` に、文字列を取る二つのキーを足す。

| キー | 値 | 意味 |
| --- | --- | --- |
| `finishing-plates` | `in-pdf`（既定） | 加工版を印刷用 PDF の中の特色として書く。今と同じ |
| `finishing-plates` | `separate` | 加工版ごとの PDF に分ける |
| `finishing-plate-tints` | `solid`（既定） | 分ける版の濃度を 0 と 65535 に限る |
| `finishing-plate-tints` | `any` | 途中の濃度も許し、墨の濃度として書く |

`finishing-plates` が `in-pdf` のとき、または省いたときに `finishing-plate-tints` を書けば、`in-pdf` では使わない設定なので、新しいコードの設定のエラーとする。
加工版とは、`role` が `spot` でも `white` でもない版である（[root ADR 0838](0838-check-finishing-plates-by-role.md)）。

### 加工版の PDF

`separate` では、塗りのある加工版ごとに、一つの PDF を `build/pdf` に書く。
名前は、`<本の PDF の名前>.<番号>-<用途>.pdf` とする（`novel.01-foil.pdf` など）。
番号は、宣言した加工版の全体に、`style.toml` に書いた順で 01 から付け、塗らない加工版の番号は欠番とする。
空白や漢字を含みうる版名は、ファイルの名前に使わず、後で述べる JSON に書く。

加工版の PDF には、その版を塗るページだけを、元の順で、次の内容で入れる。

- その版の塗りだけを、元と同じ位置、形、順で描き、濃度 t を DeviceCMYK の墨だけの濃度 t に写す。
- 前に塗った場所を消すので、濃度 0 の塗りも描く。
- トンボと折りトンボは、C、M、Y の版に線が出ないように、同じ位置に `All` でなく墨 100% で描く。
- `MediaBox`、`BleedBox`、`TrimBox` と出力インテントは、印刷用 PDF の同じページと同じにする。

### 印刷用 PDF に残す塗り

印刷用 PDF からは、分けた版の塗りと色空間を除く。
加工版とほかの色材を持つ `DeviceN` の塗りは、DeviceCMYK に直さず、残った色材だけの `DeviceN`、一つなら `Separation` で書く。
プロセスカラーの成分は、元の `DeviceN` にある色材だけを、濃度 0 も含めて残す。
DeviceCMYK に直すと、元の指定に無い成分にも 0 を塗り、下の版を抜くためである。
分けた版はオーバープリントなので、除いても、残りの版の内容は変わらない。

シェーディングと画像は、色材が一つの加工版だけならその版の PDF に、加工版を含まなければ印刷用 PDF に置く。
加工版とほかの色材（ほかの加工版も含む）が混ざるものは、分けられないのでエラーとする。
未採択の草案 0841 で取り込んだ Form XObject の中の塗りも、同じ規則で分け、切り抜きとグラフィックス状態は残す。

### 発行を止める条件

`separate` で次のどれかに当たれば、新しいコード（番号は実装のときに空いているものを使う）のエラーとし、印刷用 PDF も加工版の PDF も書かない。

- 分けると版の形が変わる塗り、つまり root [ADR 0838](0838-check-finishing-plates-by-role.md) の抜き、透明、上の印刷に当たる塗りがある（`preflight.toml` の重大度によらない）。
- `solid` で、濃度が 0 でも 65535 でもない塗りがある。
- 加工版とほかの色材を一つのシェーディングか画像に持つ。
- 高さを墨の濃度だけでは伝えられない、`role` が `height` の版を塗る。

宣言したのに塗らない加工版は、ファイルを書かず、[root ADR 0837](0837-paint-figures-on-their-plates.md) の警告で名前を示す。

### 一組で置く

印刷用 PDF、加工版の PDF、`plates.json`、`finishing-plates.json` は、一組として出力のフォルダに置く。
一時フォルダにすべてを書き終えてから移し、途中で失敗したら、前のビルドの分も含めて一つも残さない。
`--force-print` のビルドでは、`build/pdf-forced` に同じ規則で一組を置き、`build/pdf` は変えない。

### `golem pdf replace`

`golem pdf replace` は、入力の PDF と同じフォルダに `finishing-plates.json` があり、`printPdfSha256` が入力の PDF の SHA-256 と一致するとき、加工版の PDF と合わなくなるので、新しいコードのエラーで拒む（元の PDF でも、差し替え用の PDF でも同じ）。

### `finishing-plates.json` と `plates.json`

`separate` では、印刷用 PDF の隣に `finishing-plates.json` を書く。

```json
{"version":1,"printPdfSha256":"…","plates":[{"name":"Foil Gold","role":"foil","material":"ツヤ消し金 No.8","file":"novel.01-foil.pdf","sha256":"…","pages":[1,3]}]}
```

- `pages` は、加工版の PDF の各ページに当たる、印刷用 PDF のページの番号である。
- `material` は、[root ADR 0839](0839-name-foils-and-debossing-on-plates.md) の欄の値で、無ければ `null` とする。
- 塗らない加工版は、`file` と `sha256` を `null`、`pages` を空にして載せる。
- 配列の順、ハッシュ、空白の規則は `plates.json` と同じである。
- `plates.json` には印刷用 PDF に残った版だけを書き、version も残った版で判定し、残った版が無ければ書かない。

### 検査

`golem preflight` は、root [ADR 0837](0837-paint-figures-on-their-plates.md) と 0838 の検査を、分ける前の塗りに当て、PDF/X-4 と色の検査（G09014、G09020、G09021）は書き出す PDF のそれぞれに当てる。
分けた版は印刷用 PDF に残らないので、`[spot-colors]` の `allowed` に書かなくても G09020 にならない。

### 変える決定

- [root ADR 0799](0799-replace-pages-of-finished-pdfs.md) の拒む条件に、分けた印刷用 PDF を足す。
- [root ADR 0660](0660-print-plate-contract.md) の I1 のうち、宣言の順によらないことは、加工版の PDF のファイル名と、`finishing-plates.json` の `file` には当てはめない。

## 実装しないこと

- PDF/X-4 との両立を規格の本文で確かめていないので、加工版をレイヤーに分けない。
- 白版と特色は印刷用 PDF に残し、`golem cover` の出力は分けない。

## 型とデータ構造

```text
FinishingOutput     = InPdf | Separate(Solid | Any)
FinishingPlateFile  = {version: 1, printPdfSha256: Hex64, plates: List<FinishingPlateEntry>}
FinishingPlateEntry = {name: Text, role: Role, material: Text | null,
                       file: Text | null, sha256: Hex64 | null, pages: List<PositiveInt>}
```

## 不変条件

- I1: `in-pdf` の本では、書くファイルの集合とバイト列が、この変更の前と一致する。
- I2: 加工版の PDF の j ページめの墨の版は、トンボを除き、`in-pdf` の PDF の `pages[j]` ページめのその版と、同じ場所で同じ濃度を持つ。
- I3: 印刷用 PDF に残る版の内容は、プロセスカラーの 4 版も含めて、`in-pdf` で書いた PDF の同じ版と一致する。
- I4: 印刷用 PDF の色空間に、分けた版の名前は現れない。
- I5: 加工版の PDF の j ページめの三つのボックスは、印刷用 PDF の `pages[j]` ページめのボックスに等しい。
- I6: 加工版の PDF の塗り、シェーディング、画像の色は、どれも C、M、Y が 0 の DeviceCMYK であり、印刷用 PDF に残る塗りの色材の集合は、元の色材の集合から加工版を除いたものに等しい。
- I7: 出力のフォルダにある一組は、すべてそろって互いの SHA-256 が合うか、一つも無いかのどちらかである。
- I8: `golem pdf replace` は、`printPdfSha256` の一致する `finishing-plates.json` が隣にある入力では、何も書かない。

| 入力 | 期待 | 不変条件 |
| --- | --- | --- |
| 版の宣言が無い本で `separate` | 印刷用 PDF だけ。JSON も書かない | I1 |
| 箔一つを 2 ページめだけで塗る | 1 ページの PDF、`pages` は `[2]` | I2, I5 |
| 箔と特色を持つ一つのスウォッチ | 箔は別の PDF、特色は `Separation` で残る | I2, I3, I4 |
| 箔、`Cyan` 0%、`Black` 50% の `DeviceN` | `Cyan` と `Black` の `DeviceN` で残る | I3, I6 |
| 箔だけのシェーディングを `any` で分ける | 箔の PDF に移る | I2, I6 |
| 箔と特色のシェーディングか画像、またはオーバープリントしない箔 | エラー。何も書かない | I3, I6 |
| 塗った箔の上を、濃度 0 の箔で塗る | 重なる場所の濃度が 0 | I2 |
| 濃度 65534 で `solid` と `any` | 前はエラー、後は発行 | I2 |
| 宣言した箔を塗らない | ファイルなし、`file` は `null`、警告 | I4 |
| 二つの加工版のうち、先に宣言したほうを塗らない | 残る一つの番号は 02 | I2 |
| `in-pdf` で `finishing-plate-tints` を書く | 設定のエラー。何も書かない | I1 |
| 二つめの加工版の PDF を書く途中で失敗 | 一つも残らない | I7 |
| `finishing-plates.json` のハッシュが一致する入力と、違う入力 | 前は拒み、後は今と同じ | I8 |

## 受けいれ条件

- A1: 二つの箔を持つカバーを `separate` で組むと、二つの PDF ができ、それぞれを画像編集ソフトで開いて印刷用 PDF と重ねると、トンボと箔の位置が合う。
- A2: どの PDF も `golem validate pdf-x4` の違反が 0 件である。

## テスト設計

`root ADR 0840 I2, I3, I4, I6: split plates paint the same places` は、一つから三つの版と重なる矩形を総当たりにし、`in-pdf` と `separate` の PDF から読んだ塗りを、格子の点ごとに比べる。
塗りには、単色、加工版と特色とプロセスカラーを混ぜた `DeviceN`、シェーディング、画像と、それらを含む Form XObject を使う。
`root ADR 0840 I5: page boxes` は、塗り足しとトンボの有無、折りトンボのあるページで、ボックスとトンボの座標を比べる。
`root ADR 0840 I1: in-pdf writes the same files` は、変更の前の出力を固定値として比べる。
`root ADR 0840 I7: the set is published whole` は、`build/pdf` と `build/pdf-forced` のそれぞれで、書く途中の各段で失敗させ、残るファイルを確かめる。
`root ADR 0840 I8: replace refuses a split PDF` は、JSON が無い、ハッシュが違う、一致する、の三つを、元の PDF と差し替え用の PDF で確かめる。
A2 は golem-driver のテストで確かめ、A1 はメンテナーが手で確かめる。

## トレードオフ

既定を `separate` にすると、今の本の出力が変わり、一つの PDF で版を照合する Shem の使い方もできなくなるので、既定は変えない。
濃度を墨の濃淡に写すと、網点か加工の強さかを伝えられないので、既定の `solid` では止める。
`golem pdf replace` は隣の JSON で分けた PDF を見分けるので、印刷用 PDF だけを別のフォルダに移すと、拒めない。

## 参考文献

- 「印刷所の案内」のページ（2026-12-30 確認）
- [root ADR 0660](0660-print-plate-contract.md)、[root ADR 0797](0797-draw-fold-marks-from-panel-widths.md)、[root ADR 0799](0799-replace-pages-of-finished-pdfs.md)
