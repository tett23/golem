# ADR 0686: PDF 2.0 を出力時に選べるようにする

Status: accepted-pending

## 文脈

PDF 2.0 を受け付ける閲覧や後工程に、Golem から直接 PDF 2.0 を渡せるようにしたい。
既存の PDF/X-4 入稿や、画面用 PDF 1.7 を使う工程では、マニフェストを書き換えずに同じ PDF が必要である。

## 調査した事項

[PDF の書き出し](../../modules/golem-pdf/src/Golem/Pdf/Writer.hs) は `pdf` を 1.6、`pdf-screen` を 1.7 として書く。
どちらも、題、日時、Producer をトレーラが参照する文書情報辞書に記録する。
`golem 0.1.0-rc4` で同じ原稿を両ターゲットに組み、出力の先頭がそれぞれ `%PDF-1.6` と `%PDF-1.7` になることを確認した。
`[targets.pdf-screen]` に `pdf-version = "2.0"` を足した場合は、`golem check --format json` が未知のキーの G03136 を返した。
[PDF 図版の読み込み](../../modules/golem-pdf/src/Golem/Pdf/Import.hs) は既に `%PDF-2.0` を受け付ける。
参照表、相互参照ストリーム、オブジェクトストリームと増分更新の読み込みがあり、取り込めるページの範囲は [golem-pdf ADR 0008](../golem-pdf/adr/0008-pdf-figures.md) で決めている。

ISO 32000-2:2020 は PDF 2.0 の基本仕様である。
PDF Association の正誤表では、文書メタデータに XMP ストリームを推奨し、UTF-8 を求める（14.3）。
同じ正誤表は、最初にファイルを書くときにはトレーラの `ID` の二要素を同じ値にし、Catalog の `Version` はヘッダーが示す版を引き下げられないと明確にしている（14.4、7.5.2）。
タグには PDF 1.7 と PDF 2.0 の標準の名前空間があり、省略時は PDF 1.7 が既定である（14.8.6.1）。
PDF/X-6、PDF/A-4、PDF/UA-2 は、基本仕様を使用する別の適合規格である。

## 実装すること

### 出力ごとの設定

`manifest.toml` の `[targets.pdf]` と `[targets.pdf-screen]` で、文字列 `pdf-version = "2.0"` を受け付ける。
キーを省いたターゲットでは、現行の版と出力を使う。
二つのターゲットの版は独立に選び、組版の結果を共有する。
選べない値はキーの値の範囲を示してエラーにする。

PDF 2.0 は個別の適合宣言を付けない PDF として書く。
選択したターゲットで `pdfa` または `pdfua` が有効なら、`pdf-version` の位置にエラーを出す。
`pdf` で `style.toml` の `intent` が有効なら、現行の出力が PDF/X-4 として扱うため、同じようにエラーを出す。
`pdf-screen` は [root ADR 0431](0431-plain-pdf-1-7-target.md) のとおり印刷用の `intent` を使わないため、画面用だけを PDF 2.0 にできる。
`golem check` と `golem build` は設定の衝突を同じ規則と位置で報告し、該当する版のファイルを生成しない。

### 出力の構造と図版

golem-project でターゲットごとに解決した版を golem-driver から golem-pdf の writer に渡す。
PDF 2.0 は `%PDF-2.0` で始め、Catalog に版の上書きは置かない。
相互参照とトレーラは ISO 32000-2 の規則で書く。
最初のトレーラの `ID` には、解決したターゲットと版を区別する既存の決定的なハッシュから求めた同じ値を二つ書く。
XMP の文書 ID とインスタンス ID の関係には、現行のメタデータ規則を適用する。

PDF 2.0 では UTF-8 の XMP を Catalog の `Metadata` に置き、題、関係者、日時、Producer、文書 ID とインスタンス ID を記録する。
この出力では文書情報辞書を作らない。
[golem-pdf ADR 0005](../golem-pdf/adr/0005-producer.md) のうち文書情報辞書にも Producer を書く部分は、PDF 2.0 に限ってこの規則に置き換える。

既存の意味論 IR を使い、タグは PDF 1.7 の既定の名前空間で解釈できるようにする。
標準外の役を使うなら既定の名前空間の標準の役に写し、参照する MCID、親子関係、リンク、代替文字列と文字抽出を照合する。
先に writer が使うオブジェクト、リソースと演算子を列挙し、ISO 32000-2:2020 と採用する正誤表の節、検査方法、fixture を対応させる。
公開前に、ヘッダーと別に、書き出した実際のオブジェクトをこの対応表で検査する。

PDF 図版は PDF 2.0 のヘッダー、および Catalog の `Version` で 2.0 を宣言した fixture を検査に加える。
実効版はヘッダーと Catalog の版から決め、配置は [golem-pdf ADR 0008](../golem-pdf/adr/0008-pdf-figures.md) の範囲を守る。
対象ページの描画に必要な機能を保持できないときは、図版の位置に読み込みの diagnostic を出す。
既存の PDF 1.x 出力の図版の扱いは従来の規則に従う。

## 実装しないこと

PDF/X-6、PDF/A-4、PDF/UA-2 は、出力の要件と適合の検査を別の ADR で決める。
暗号化、電子署名、フォームの処理、PDF の増分編集、任意の PDF 2.0 ファイルの完全な検証は対象外とする。

## 型とデータ構造

マニフェストでの指定と、writer が受け取る版を分ける。

```text
PdfVersionSetting = Default | SelectPdf20
PdfVersion = Pdf16 | Pdf17 | Pdf20
```

`Default` は `pdf` で `Pdf16`、`pdf-screen` で `Pdf17` に解決する。

## CLI の呼び出し

たとえば画面用だけ版を選ぶときは、次の設定を追加する。

```toml
[targets.pdf-screen]
pdf-version = "2.0"
```

既存のターゲット名で組む。
CLI にオプションは追加しない。

```sh
golem check
golem build --target pdf --target pdf-screen
```

## 不変条件

- I1: キーを省いた既存設定は、同じ版の Golem で実装前後の出力バイト列が一致する。
- I2: PDF 2.0 の出力は、ヘッダー、最初のトレーラの `ID`、XMP、使用したオブジェクトとタグの検査を通る。
- I3: 対象のターゲットに両立しない適合の設定があれば、版の指定位置を報告して該当する PDF を生成しない。
- I4: 同じ組版結果を版だけ変えて書くと、各ターゲットが従来使うページの矩形、本文の位置と抽出する文字列は一致する。

| 入力 | 期待 | 不変条件 |
| --- | --- | --- |
| 両ターゲットでキー省略 | 1.6 と 1.7 の既存出力とバイト一致 | I1 |
| 画面用だけ `2.0`、印刷用に `intent` | 画面用は 2.0、印刷用は従来の PDF/X-4 | I1, I2 |
| `pdf` に `2.0` と PDF/X-4 用の `intent` | 設定の衝突を示し、該当する PDF を生成しない | I3 |
| 横組みと縦組みで図版とリンクを含む原稿 | ターゲットごとに版の変更前後の位置と抽出文字が等しい | I2, I4 |

## 受けいれ条件

- A1: `pdf` と `pdf-screen` のそれぞれで選択した PDF 2.0 を生成でき、独立した二つの PDF リーダーでページ、文字抽出、しおりとリンクを照合できる。
- A2: 既存の PDF/X-4、PDF/A-2a、PDF/UA-1 の出力を同じ設定で比較し、バイト列と適合検査の結果が一致する。
- A3: PDF 2.0 の図版を配置する fixture で、表示と切り抜きを確認できる。対応範囲外の描画を必要とする図版には、元ファイルの位置を示す diagnostic が出る。

## テスト設計

`root_adr0686_i1_legacy_bytes` は、現行の印刷、閲覧、適合宣言付きの PDF の golden を固定する。
`root_adr0686_i2_objects` は、ヘッダー、トレーラの `ID`、XMP、構造ツリーと参照を最終バイト列から読み戻し、writer が使用する規則ごとの fixture を検査する。
ヘッダーだけを 2.0 に改めた現行 PDF も渡し、PDF 2.0 の書き出しに求める検査で失敗することを確かめる。
`root_adr0686_i3_conflict` は、値の誤りと既存の各適合設定の衝突を含め、`check` と `build` の位置と新規出力の有無を確かめる。

`root_adr0686_a1_two_readers` は、同じ横組みと縦組みの fixture を組み、PDFium と PDFKit でページの矩形、描画、文字抽出とリンクを確かめる。
`qpdf --check` はファイル構造の検査に使う。
`root_adr0686_a2_legacy_profiles` は既存の適合検査を引き続き使い、`root_adr0686_a3_import` はヘッダーと Catalog のどちらかが 2.0 を示す対応例と、使えない描画を含む例を検査する。

## トレードオフ

ターゲットごとに版を選ぶので、印刷用と画面用を同時に出す本でも、受け入れ先に合わせて導入できる。
通常の PDF 2.0 を出す段階で、入稿や長期保存、アクセシビリティの各適合規格に固有の検査を扱う時期は別に決められる。

## 参考文献

- ISO, [ISO 32000-2:2020](https://www.iso.org/standard/75839.html) と PDF Association の [Errata Collection 3 の案内](https://pdfa.org/resource/iso-32000-2/) および [技術正誤表](https://pdf-issues.pdfa.org/32000-2-2020/)。7.5、14.3、14.4、14.8 を参照。
- ISO, [ISO 15930-9:2020](https://www.iso.org/standard/77103.html)。PDF/X-6 の適合規格。
- PDF Association, [Tagged PDF の名前空間に関する FAQ](https://pdfa.org/resource/tagged-pdf-q-a/) と [PDF 規格一覧](https://pdfa.org/pdf-standards/)。
- qpdf, [`--check` の検査範囲](https://qpdf.readthedocs.io/en/stable/cli.html#option-check)。
