# ADR 0025: 全画素が不透明な PNG の soft mask を書かない

Status: accepted-pending

## 文脈

印刷所や出版サービスには、透明を含む PDF を受け付けないか、結合（フラット化）してから渡すよう求めるところがある。
Amazon の KDP もその一つで、透明なオブジェクトとレイヤーを、入稿の前に元のファイルで結合するよう求めている。

一方、Golem は、見た目に透明が無い画像からも透明を持つ PDF を作る。
画素ごとの不透明度（アルファ）のチャンネルを持つ PNG は、全画素が不透明でも soft mask（`/SMask`）を付けて書くためである。
画面を撮った PNG には、この形のものが多い。

Golem のマニュアルがその例である。
マニュアルの PDF が持つ透明は、不透明な PNG から付いた soft mask だけだった。

この ADR は、全画素が不透明な画像に soft mask を書かないことを決める。
画素の見た目は変わらず、新しい設定も要らない。

## 調査した事項

コードは、main の `8aac66a67` を読んだ。
組んで試した `golem` は 0.1.0-rc4 である。

### 今の振る舞い

`readPng` は、色の種類 4 と 6 の画像と、tRNS のチャンクを持つ画像に、アルファの面（`imgAlpha`）を作る（[Image.hs の 215 行から 225 行](https://github.com/tett23/golem/blob/8aac66a67432fca491de22a92ecf1b8896f80c62/modules/golem-pdf/src/Golem/Pdf/Image.hs#L215-L225)）。
`Writer` は、`imgAlpha` があれば中身を見ずに `/SMask` を書き、`DeviceGray` の画像のオブジェクトを一つ足す（[Writer.hs の 2027 行](https://github.com/tett23/golem/blob/8aac66a67432fca491de22a92ecf1b8896f80c62/modules/golem-pdf/src/Golem/Pdf/Writer.hs#L2027)）。
オブジェクトの数も、`imgAlpha` の有無で決める（[同 1158 行](https://github.com/tett23/golem/blob/8aac66a67432fca491de22a92ecf1b8896f80c62/modules/golem-pdf/src/Golem/Pdf/Writer.hs#L1158)）。

これは [golem-pdf ADR 0014](0014-png-trns-transparency.md) の決定による。
[golem-pdf の仕様書](../specifications.md#アルファの面) は、「tRNS があれば、透明の画素が一つもなくても SMask を書く」と定めている。

### マニュアルの透明

2026-12-30 に組んだ二つのマニュアルの PDF から、画像と透明の指定を数えた。

| 本 | ページ | soft mask を持つ画像 | 1 未満の不透明度、描画モード、透明グループ |
| --- | --- | --- | --- |
| `manual` | 588 | 3 | 0 |
| `manual-dev` | 259 | 0 | 0 |

三つの画像は、357×503、620×874、466×612 画素の PNG で、どれも色の種類 6 である。
soft mask の標本は、三つともすべて 255（不透明）だった。

### プリフライトの結果

620×874 画素の画像を縦組みの小さな本に置き、`preflight.toml` で `transparency` をエラーにして比べた。

| 画像 | G09109（透明） | `golem preflight` の終了コード |
| --- | --- | --- |
| 元の PNG（アルファはすべて 255） | 出る | 1 |
| 同じ画素からアルファを除いた PNG | 出ない | 0 |
| 上半分のアルファを 128 にした PNG | 出る | 1 |

### KDP の説明

KDP の [ペーパーバックの提出ガイドライン](https://kdp.amazon.com/en_US/help/topic/G201857950) と [原稿ファイルの保存](https://kdp.amazon.com/en_US/help/topic/G202145060) は、透明なオブジェクトとレイヤーを元のファイルで結合するよう求める。
[書式の問題を直す説明](https://kdp.amazon.com/en_US/help/topic/G201834260) は、結合していない透明がアップロードのエラーの原因になりうるとする。
不透明なアルファを例外とする記述は、三つのページに見つからなかった。
KDP が soft mask の有無を自動で検査しているかどうかは、確かめていない。

## 実装すること

- `readPng` は、アルファの標本がすべて最大値（8 ビットなら 255、16 ビットなら 65535）のとき、`imgAlpha` を `Nothing` にする。色の種類 4 と 6 のチャンネルと、tRNS から作った面の両方に当てる。
- `Writer` は変えない。`imgAlpha` が `Nothing` の画像には、`/SMask` もその画像のオブジェクトも書かない。
- 標本が一つでも最大値より小さければ、今と同じアルファの面と `/SMask` を書く。
- [golem-pdf の仕様書](../specifications.md#アルファの面) の「SMask を書くかどうかは、tRNS のチャンクがあるかだけで決まる」を、この規則に改める。[仕様書](../../specifications.md) の「画像の読み込み」の節の「tRNS があれば、透明の画素がなくても SMask を書く」も同じく改める。

## 実装しないこと

- 透明な画素を持つ画像を、不透明な画像に変えること。
- PDF と SVG の図版、カラーグリフの透明を変えること。
- HTML と EPUB に写す PNG のバイト列を変えること。
- tRNS を拒む条件と、アルファの面の値を変えること。

## 不変条件

- I1: アルファの標本がすべて最大値の PNG から作る画像の辞書は、`/SMask` を持たず、その PDF は soft mask の画像のオブジェクトを持たない。
- I2: アルファの面が無い PNG と、最大値より小さい標本が一つでもある PNG から書く PDF は、この変更の前とバイト列が等しい。
- I3: 色の種類 6 で全画素が不透明な PNG と、その色の標本だけを持つ色の種類 2 の PNG とで、画像のオブジェクトの辞書と画素の列は等しい。色の種類 4 と 0 の組でも同じである。
- I4: HTML と EPUB の出力は、この変更の前とバイト列が等しい。

| 入力 | 期待 | 不変条件 |
| --- | --- | --- |
| 1×1 画素、アルファ 255 | `/SMask` なし | I1 |
| 1×1 画素、アルファ 254 | `/SMask` あり | I2 |
| 最後の画素だけがアルファ 254 | `/SMask` あり | I2 |
| 16 ビット、アルファ 65535 だけ | `/SMask` なし | I1 |
| 16 ビット、アルファ 65280（上位のバイトだけが 255） | `/SMask` あり | I2 |
| パレットの画像で、tRNS のバイトがすべて 255 | `/SMask` なし | I1 |
| パレットの画像で、透明な番号をどの画素も使わない | `/SMask` なし | I1 |
| アルファも tRNS も無い | 今と同じ | I2 |

## 受けいれ条件

- A1: マニュアルを組んだ PDF に、soft mask、1 未満の不透明度、`Normal` 以外の描画モード、透明グループが一つも無い。
- A2:「プリフライトの結果」の表の 1 行めの本で、`transparency` をエラーにした `golem preflight` が G09109 を出さない。

## テスト設計

- I1 と I2 は、`modules/golem-pdf/test/ImageSpec.hs` に、境界の表の行ごとに足す（`golem-pdf ADR 0025 I1: …` など）。
- I3 は、同じ色の標本から二つの PNG をテストの中で作り、画像のオブジェクトを比べる。
- I4 は、soft mask を持つ画像の fixture で、HTML と EPUB の出力を比べる。
- A1 は、マニュアルを組む CI のジョブで G09109 が無いことを確かめる。
- A2 は、`golem preflight` のテストに足す。
- [golem-pdf ADR 0014](0014-png-trns-transparency.md) のテストのうち、不透明な tRNS に `/SMask` を求めるものは、期待を改めて、この ADR の番号を付ける。

## トレードオフ

- 不透明なアルファを持つ PNG を使う本では、PDF のバイト列が変わる。`scripts/determinism/hashes.txt` を作り直す必要がある。
- アルファの標本を一度走査する手間が増える。最大値より小さい標本を見つけた所で止められるので、端まで読むのは不透明な画像だけである。走査の時間は計っていない。
- `Writer` で判定する案は採らない。`imgAlpha` を見る箇所は、単色化と網点にもあり、読むときに一度決めれば、どこでも同じ扱いになるためである。
- 原稿の側で PNG からアルファを除く案は採らない。マニュアルの 3 枚はそれで直るが、画面を撮った PNG を置く本のすべてで、同じ手作業が要る。

## 参考文献

- [golem-pdf ADR 0014](0014-png-trns-transparency.md)
- [root ADR 0644](../../adr/0644-fit-colour-glyphs-to-one-em-and-flatten-them-for-print.md)（G09109 を足した ADR）
- Amazon KDP, [Paperback Submission Guidelines](https://kdp.amazon.com/en_US/help/topic/G201857950)（2026-12-30 閲覧）
- Amazon KDP, [Save Your Manuscript File](https://kdp.amazon.com/en_US/help/topic/G202145060)（2026-12-30 閲覧）
- Amazon KDP, [Fix Paperback and Hardcover Formatting Issues](https://kdp.amazon.com/en_US/help/topic/G201834260)（2026-12-30 閲覧）
