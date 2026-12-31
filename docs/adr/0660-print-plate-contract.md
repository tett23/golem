# ADR 0660: 印刷用 PDF の色材と加工指示を対応付ける

Status: superseded [{"part":"I1 のうち、宣言の順によらないことの、加工版の PDF のファイル名と finishing-plates.json の file への当てはめ","by":["docs/adr/0840-write-finishing-plates-as-separate-pdfs.md"],"kind":"replace"},{"part":"「版の宣言」の用途の一覧と、「アルゴリズム（PDF と加工指示）」の plates.json の形式","by":["docs/adr/0839-name-foils-and-debossing-on-plates.md"],"kind":"replace"}]

## 文脈

加工業者が白版とニス版を区別するには、色材名と版の用途を入稿時に固定する必要がある。

## 調査した事項

[現行仕様](../specifications.md) はプロセスカラーとトンボの Separation All を扱う。
特色の検査には G09020 がある。
本案は印刷用 PDF に限って色材を拡張する。

## 実装すること

### 版の宣言

`style.toml` の `[[plate]]` に UTF-8 の `name`、用途 `role`、代替色 `cmyk` を書く。
用途は `spot white varnish op-varnish high-uv emboss pseudo-emboss foil height` のいずれかとする。
OP ニス（`op-varnish`）と疑似エンボス（`pseudo-emboss`）はそれぞれ独立した加工版とする。
OP ニスという用途から描画状態の `OP`、`op`、`OPM` を推定しない。
疑似エンボスを型押しや高さ版に変換しない。

DNP 向けの `name` には発注先が案件ごとに指定した版名をそのまま使う。
[公開の製造仕様書](https://ad.san-ei-corp.co.jp/wp-content/uploads/2023/12/%E5%A4%A7%E6%97%A5%E6%9C%AC%E5%8D%B0%E5%88%B7%E5%87%BA%E5%8A%9B%E4%BB%95%E6%A7%98%E6%9B%B8_231218.pdf#page=1) の特色欄は記入式のため、用途名を DNP の指定名として補わない。
指定名の照合が済むまで DNP 向けの入稿検査を合格にしない。

濃度と代替色の各成分は 0 から 65535 の整数とする。
高さ版は最大高さ `maxUm` を正の整数で必須とし、濃度に比例して 0 から最大までを表す。
白の下刷り、箔の型、ニスの厚みは発注側が用途とともに指定する。
DIC と PANTONE の特色は `role = "spot"` とし、発注先と合意した表記と明示した代替色を使う。
番号の前後の空白、末尾の C と U、大文字と小文字を区別し、同じ代替色でも版をまとめない。
色番号から色値を推定せず、ビルド時に端末のカラーブックや外部サービスを参照しない。
名前は正規化せず、空、重複、CMYK の予約名、All、None を拒む。

### アルゴリズム（PDF と加工指示）

スウォッチの `plates` は版名から濃度への表とする。
単色は `/Separation`、複数色は名前の UTF-8 順の `/DeviceN` にし、PDF 名の区切りと非 ASCII バイトを大文字の `#HH` で表す。
代替空間は DeviceCMYK とし、各出力成分は `min(1, Σ tint_i × alternate_i)` とする。
式には単位区間へ換算した値を使い、単色は関数型 2、複数色は関数型 4 で表す。
DeviceN の Colorants は同じ Separation を参照する。
出力インテントは本組の CMYK のままにする。

スウォッチの `overprint-stroke`、`overprint-fill`、`overprint-mode` は既定を false、false、0 とする。
各描画を q と Q で囲み、ExtGState に OP、op、OPM を明記する。
OPM は 0 と 1 だけを認める。
加工版を使うスウォッチでは `overprint-stroke` と `overprint-fill` の両方を明示させ、未指定なら入稿を止める。
既存の特色禁止ルールは維持し、許可リストにある名前と用途の組だけを例外にできる。

PDF の隣に `plates.json` を置く。
版 1 の UTF-8 JSON に `version,pdfSha256,plates` の順で値を置く。
各項目は `name,role,cmyk,maxUm` の順とし、高さ以外の maxUm は null とする。
配列は名前のバイト順、ハッシュは小文字の十六進、空白と末尾改行は省く。
`shem ADR 0087` はこの表と PDF を一組で読む。

## 実装しないこと

画面用 PDF に加工指示を埋め込まない。
特色を含む画面用出力は代替色である旨を通知する。
現行の部分検査から PDF/X-4 全体の適合を宣言しない。
`golem-pdf ADR 0017`（ローカルの `13acde283`、`docs/golem-pdf/adr/0017-determine-complete-pdf-x-4-file-conformance.md`）の完全な判定は実装待ちである。

## 型とデータ構造

版名をスウォッチと加工指示の共通のキーにする。
疑似コードの `?` は省略可能な値を表す。

```text
Plate = {name: Text, role: spot | white | varnish | op-varnish | high-uv | emboss | pseudo-emboss | foil | height,
         cmyk: [UInt16; 4], maxUm: PositiveInt | null}
Swatch = {plates: Map<Text, UInt16>, overprint-stroke: Bool?,
          overprint-fill: Bool?, overprint-mode: (0 | 1)?}
PlateFile = {version: 1, pdfSha256: Hex64, plates: List<Plate>}
```

## 不変条件

- I1: 同じ宣言の順序を変えても PDF と加工指示のバイト列は変わらない。
- I2: 未宣言の版を参照した本から入稿用の組を発行しない。

| 入力 | 期待 | 不変条件 |
| --- | --- | --- |
| 版なし | 従来の PDF のみ | I1 |
| 白版一つ | Separation | I1 |
| 箔と白を逆順で指定 | 同じ DeviceN | I1 |
| 未知の箔名 | 発行失敗 | I2 |

## 受けいれ条件

- A1: Acrobat Pro の出力プレビューで各版の名前と抜きの領域が見本に一致する。

## テスト設計

`root_adr0660_i1_book_names` は `DIC 1`、`PANTONE 185 C`、`PANTONE 185 U`、`PANTONE 185 c` に同じ試験用の代替色を指定する。
宣言順を逆にして PDF と加工指示のバイト一致を検査し、復号した四つの版名が元の集合と一致することを確かめる。

OP ニスと疑似エンボスに別名と同じ代替色を与え、PDF 名を復号したバイト列と加工指示を照合する。
同じ用途で抜きと重ね刷りを切り替え、版名が変わらないことを確かめる。

`root_adr0660_i1_order` で PDF と JSON をバイト比較し、`root_adr0660_i2_missing` で欠落時の出力を検査する。
A1 はメンテナーが白の上に特色を重ねた領域と抜いた領域を作り、出力プレビューで版を一つずつ消して確認する。
同じ PDF の PDF/X-4 プリフライト結果と印刷所の RIP の版名を記録する。

## トレードオフ

用途の誤推定を防げる一方、PDF 単体の受け渡しでは高さの単位を復元できない。

## 参考文献

[Adobe のカラーブックの扱い](https://helpx.adobe.com/illustrator/kb/pantone-color-books-illustrator.html)

[Adobe Acrobat の出力プレビュー](https://helpx.adobe.com/acrobat/desktop/print-documents/manage-color-and-print-quality/previewing-output-acrobat-pro.html)
