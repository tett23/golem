# golem-pdf の仕様

golem-pdf は、Golem の PDF を書き、図版を PDF に置くモジュールである。
この文書には、[仕様書](../specifications.md) より細かい、実装の値と数え方を書く。

## PDF/X-4 の出力

印刷用 PDF の出力インテントは、印刷条件の識別子（`PdfX` の `pxCondition`）から、印刷条件を名づける項目を決める（[golem-pdf ADR 0018](adr/0018-make-golem-pdf-x-4-output-pass-its-own-checks.md)）。
`Golem.Pdf.Writer` の `outputConditionEntries` は、ICC の登録簿にあると扱う印刷条件を、コードの一覧に持つ。
その一覧は `JC200103`（名前は `Japan Color 2001 Coated`）だけであり、検査器の一覧（`knownRegistered`）とは別に持つ。

| 印刷条件 | `RegistryName` | `OutputCondition` | `Info` |
| --- | --- | --- | --- |
| 一覧にある | `http://www.color.org` | 一覧の名前 | 書かない |
| 一覧に無い | 書かない | 印刷条件の識別子 | 印刷条件の識別子 |

`OutputConditionIdentifier`、`OutputCondition`、`Info` は `pdfTextString` で書く。
印字できる ASCII の文字（`' '` から `'~'`）だけならリテラル文字列、それ以外は BOM を付けた UTF-16BE の 16 進文字列である。
PDF/A を重ねた出力では、`GTS_PDFX` と `GTS_PDFA1` の二つの出力インテントに、同じ項目を書く。

内蔵の sRGB のプロファイル（`Golem.Pdf.Srgb` の `srgbProfile`）は、ヘッダーの版のバイト列を `0x04 0x20 0x00 0x00`（v4.2）とする。
タグは v4.2 にある型だけで書き、プロファイルの ID は計算せずに 0 とする。

`FontFile2` のストリームの辞書には、どのフォントでも `Length1` に、圧縮する前のフォントのプログラムのバイト数を書く。
`FontFile3` のストリームには `Length1` を書かない。

## フォントの埋め込み

この節は、PDF に埋め込むフォントの形と、フォントの辞書に書く寸法を決める（[golem-pdf ADR 0019](adr/0019-meet-the-pdf-x-4-readings-of-0017-in-golem-output.md)）。
どの PDF の出力にも当てはまり、PDF/X-4 の出力だけに当てはまる決まりは、その都度示す。

### CID キーの CFF

CFF の輪郭のフォントは、`FontFile3` の `CIDFontType0C` として、CID キーの CFF を埋め込む。
名前キーの CFF は、`Golem.Font.CidKeyed` の `cidKeyedCff` で、次のとおり CID キーに直してから書く。
CID キーの CFF は、そのまま書く。

- Top DICT の先頭に `ROS`（`Adobe`、`Identity`、0）を書き、`CIDCount` にグリフの数を書く。`Encoding` と `Private` は Top DICT から除く。
- charset は、CID とグリフ番号を等しくする（format 2 の一つの範囲）。
- FDArray は、元の Private DICT を持つ Font DICT を一つだけ持ち、FDSelect はすべてのグリフに 0 を当てる（format 3 の一つの範囲）。
- seac の形の `endchar` を持つグリフは、基のグリフの輪郭と、付けるグリフの輪郭を (adx, ady) だけ動かしたものを、一つのグリフの輪郭として書き直す。書き直した輪郭はヒントを持たない。部品のグリフは、サブセットに残す（サブセットが部品を含むことは [root ADR 0420](../adr/0420-validate-the-seac-components-of-embedded-cff.md) の検査が確かめる）。
- seac が指す部品のグリフが元のフォントに無いときは G08135 のエラーとし、PDF を書かない。seac のグリフか部品の輪郭が `div`、`mul`、`sqrt`、`random` を使い、ちょうどの値で読めないときは G08108 のエラーとする。

seac の形でないグリフの CharString、Global Subrs と local Subrs は、バイト列を変えずに書く。
ただし、CharStrings の INDEX の中で、終わりのオフセットが始まりのオフセットより前にある項目は、FreeType が読めないグリフなので、空の CharString として書く。
seac のグリフと部品の CharString は、FreeType と同じく、`endchar` も `return` も無いまま終わる CharString とサブルーチンを、そこで終わるものとして読む。

### ちょうどの値の幅

`W` に書く幅は、グリフの送りを 1000/unitsPerEm 倍した有理数である。
その値が有限の小数になるときは、すべての桁を書く（unitsPerEm 2048 の送り 1229 は `600.09765625`）。
有限の小数にならないときは、PDF/X-4 の出力では G08134 のエラーとし、PDF を書かない。
PDF/X-4 でない出力では、小数点以下 6 桁に、等距離なら偶数の側へ丸め、末尾の 0 を省いて書く（`666.666667`）。
整数の値は、小数点を付けずに書く。

### 縦の幅

縦組みで使い、`vhea` と `vmtx` を持つフォントでは、使ったすべてのグリフの `W2` に `[c c w1y vx vy]` を書く。
値は次のとおりで、それぞれを 1000/unitsPerEm 倍した有理数を、`W` と同じ決まりで書く。

- `w1y` は、`vmtx` の縦の送りの符号を変えた値である。
- `vx` は、横の送りの半分である。
- `vy` は、`VORG` があればその縦の原点、無ければ `vmtx` の上の余白（tsb）にグリフの上端を足した値である。上端は、TrueType では `glyf` の yMax、CFF では CharString の制御点の囲みの上端（seac の部品を含む）であり、輪郭の無いグリフでは 0 とする。
  上の余白か上端を表から読めないグリフ（CFF2 のフォント、途中で切れた表）は、FreeType が読む輪郭の囲みの yMax を `vy` とする。

`DW2` は、グリフ 0 の値から同じ決まりで求めた `[vy w1y]` を書く。
グリフ 0 の寸法を読めないときは、`DW2` に `[880 -1000]` を書く。
`DW2` の値が PDF/X-4 の出力で有限の小数にならないときは、グリフ 0 の G08134 とし、位置はそのフォントを縦組みで使った最初の文字とする。
`vhea` か `vmtx` を持たないフォントは、縦の原点を (500, 880) とした値を書く。
`W2` の `w1y` は FreeType が返す縦の送りを 1000/unitsPerEm 倍して整数に丸めた値の符号を変えたもの、`vx` は 500、`vy` は 880 であり、`DW2` は `[880 -1000]` である。

Golem の組版は、縦の原点を (500, 880) として字を置く。
そのため、`Golem.Pdf.Writer` の `alignVerticalGlyphs` は、縦組みのフォントの字ごとに、`W2` の (vx, vy) と (500, 880) の差に文字の大きさを掛けた量だけ、テキスト行列の位置を動かす。
動かす量は、水平の拡大率と、テキスト行列の回転と斜体を掛けてから sp に丸める。
この補正で、`W2` の値が変わっても、ページの上の字の位置は、sp への丸めの差のほかは変わらない。

## PDF/X-4 の検査

出力インテントのある印刷用 PDF を、ISO 15930-7:2010 に照らして検査する（[golem-pdf ADR 0016](adr/0016-check-generated-pdf-x-4-against-iso-15930-7.md)）。
`Golem.Pdf.X4.verify` は書き出す前の `PdfObjects` を読み、`verifyPdf` は書き出したバイト列を PDF 図版の読み手で読み直して同じ規則を適用する。
読み直しには図版の取り込みで使う正規化より前のオブジェクトとストリームを渡す。
CI は横組み、縦組み、図版などの印刷用試料を qpdf と `verifyPdf` で検査する。
Golem が書く出力インテントと、内蔵の sRGB のプロファイルは、`output-condition-info` と `print-icc-profile` の違反にならない（「PDF/X-4 の出力」の節）。
そのため、この二つの検出の回帰テストは、`RegistryName` と `Info` を除いた出力インテントと、版を v4.3 にした sRGB のプロファイルを、テストの中で組み立てて検査する。
図版の試料の `images/gray-icc.png` が持つ v4.3 のグレーのプロファイルは、利用者が渡したプロファイルとして版を変えずに埋め込まれ、CI の試料に `print-icc-profile` の違反として残る。

検査結果には条項番号、規則の識別子、理由と、分かる範囲で PDF のオブジェクト番号とページ番号を持たせる。
検査結果は違反か未検査かを示す。
未検査の理由には、参照を解決できないことや、ストリームを解釈できないことがある。
結果は条項、ページツリー中のページの順、オブジェクト番号の順に並べる。

| ISO 15930-7:2010 の条項 | 検査すること | 残る確認 |
| --- | --- | --- |
| 5、6.1–6.3 | PDF/X-4 の宣言は XMP から読む。印刷の内容はページと、印刷要素である TrapNet と PrinterMark の外観からたどる | PDF Reference に照らしたファイル全体の検証と、印刷条件に対する内容の適性 |
| 6.4 | `GTS_PDFX` の出力インテントは一つであり、印刷条件の文字列、条件によって要る `Info`（PDF Reference 表 10.50）、埋め込み ICC のクラスと色空間、`N` を調べる。印刷要素のデバイス色空間と出力インテントの組み合わせ、同一の CMYK ICC プロファイルの再使用を調べる | 全 ICC タグの意味、変換結果と印刷条件の適性、未知の登録先と印刷条件の確認 |
| 6.5、6.6 | 印刷に使うフォントの埋め込み、解決できるグリフの `.notdef` 参照、フォント名と色材名を調べる。モード 3 だけで描くフォントは埋め込みを要求しない | 埋め込んだ全フォントのグリフ幅とエンコーディング |
| 6.7、6.8 | `OPI`、Form XObject の `Ref`、外部ファイルを指すストリームとファイル仕様、規格にないフィルターを調べる | 画像コーデックの全制約と圧縮データの網羅検証 |
| 6.9–6.11 | XMP の構造、必須のプロパティと接頭辞、フィルター、禁止の XMP ヘッダー属性、文書情報辞書との値の一致、トレーラーの `ID` を調べる | ファイルを更新したときの日時と識別子の変化、印刷条件に対するトラッピングの適性 |
| 6.12、6.17、6.18 | ページツリー順に、ボックスの排他条件と包含関係、注釈の位置を調べる。しおりを含め、辞書の役割でアクションと JavaScript を検出する | 検査対象外の注釈形式の固有条件 |
| 6.13–6.15 | `TR`、`HTP`、`TR2`、ハーフトーンの種別と名前、PostScript XObject、暗号化と権限辞書を調べる | ハーフトーンのパラメーターの適性 |
| 6.16 | 該当する検査なし | 代替画像が同じ領域を表すこと |
| 6.19、6.20 | 内容の演算子を読み、未定義の演算子と、透明のブレンド色空間とモードを調べる | 透明の合成結果と見た目 |
| 6.21、6.24、6.25 | 該当する検査なし | 表示設定のボックス、オプションコンテンツ、PDF Reference のアーキテクチャの上限 |
| 6.22、6.23、6.26 | 代替プレゼンテーションと XFA、レンダリングインテントの値を調べる | プレゼンテーションとフォームの PDF Reference 上の全要件 |
| 6.27 | 該当する検査なし | JPEG2000 の色空間やビット深度。Golem の PDF 図版の読み手は JPEG2000 圧縮を拒む |

6.4.2.1 の印刷条件の識別子は PDFDocEncoding または UTF-16BE のテキスト文字列として読む（[PDF Reference 1.6](https://opensource.adobe.com/dc-acrobat-sdk-docs/pdfstandards/pdfreference1.6.pdf)、3.8.1）。
`RegistryName` が `http://www.color.org` のとき、`JC200103`、`FOGRA39`、`CGATS TR 001` は登録を確認できる（[ICC の印刷条件登録簿](https://registry.color.org/cmyk-registry/)）。
ISO 15930-7:2010 の 6.4.2.1 と 6.4.3.3 が参照する ISO 15076-1:2005 は、ICC v4.2 に対応する（[ICC の版の一覧](https://www.color.org/v4spec/)）。

## ページの内容のストリーム

グリフのマークは、テキストの状態を `q` と `Q` の外に残さない（[golem-pdf ADR 0015](adr/0015-scaled-glyph-run-restores-horizontal-scaling.md)）。
各ページの内容のストリームは、水平の比率 100 から始まる。
比率を書かないグリフのマーク（`GlyphRun`、`RotatedGlyphRun`、`TransformedGlyphRun`、`rsScale` が 1000 の `StyledGlyphRun`）は、比率 100 で描かれる。

- `ScaledGlyphRun` は、`q BT /F<n> <大きさ> Tf <比率> Tz`、改行、各グリフの `Tm` と `Tj`、`ET Q`、改行の順に書く。比率は千分率を 10 で割った百分率である。比率が 1000 でも同じ形で書く。
- `StyledGlyphRun` は、`q` と `Q` の中で `Tz`、`Tr`、`w` を書く。
- `GlyphRun`、`RotatedGlyphRun`、`TransformedGlyphRun` は `Tz` を書かない。
- そのため、マークの内容のストリームを解釈し終えた時点の比率と `q` の深さは、解釈を始める前と同じである。`Form` の `Do` は、比率 100 の状態で呼ばれる。

線で描くパスのマーク `StrokedPath` は、段落の囲みの角丸の枠に使う（[docs/adr/0271](../adr/0271-paragraph-backgrounds-and-borders.md)）。
線の太さの `w`、丸い線端の `1 J`、ダッシュの配列の `d` を書いてから、`m`、`l`、`c` のパスと、閉じたパスでは `h S`、開いたパスでは `S` を書く。
グラフィックスの状態を変えるので、呼ぶ側が `Saved`（`q` と `Q`）の中に置く。
囲みの背景の角丸のパスは、直線も両端に制御点を置いた曲線として `CurveFill` で書く（見た目の回帰のテストのラスタライザ shem が `l` を読まなかったときの書き方のままである）。

トンボの線は、書いた PDF の上でも BleedBox の内部に入らない（[golem-pdf ADR 0007](adr/0007-registration-crop-marks.md)）。
そのため、`framePageWith` はトンボの矩形をページの座標で持ち、内容を動かす `cm` の外に置く。
`RegistrationRules` の矩形は、左と下の辺の位置を pt の小数 4 桁に一度だけ丸めて書き、幅と高さには、丸めた右と上の辺との差を書く。
BleedBox の辺も同じ丸めで書くので、sp で BleedBox に接するだけの線は、丸めた後も BleedBox の内部に入らない。
テストは、書いた PDF のバイトから BleedBox と Separation `/All` で塗った矩形を読んで、このことを確かめる。

グリフの符号（`Tj` の `<...>` と `ToUnicode` の CMap の `beginbfchar` の左の値）は、大文字の 16 進 4 桁で書く。
xref の表の各行のオフセットは、0 で左から埋めた 10 桁の 10 進で書く。
どちらも `Text.Printf` を使わず、`Golem.Pdf.Number` の `hex4` と `decimal10` が `Builder` で直接に書く。
バイト列は `printf "%04X"` と `printf "%010d"` の出力と同じである（[ADR 0254](../adr/0254-write-glyph-codes-without-printf.md)）。
グリフの番号は CID で 0xFFFF 以下なので、`hex4` は `Word16` を受け取る。

### ページごとの並列

`writePdf` は、各ページの内容のストリームを作って Flate で圧縮する仕事を、ページごとに spark で並列に計算する（[ADR 0252](../adr/0252-draw-and-serialise-the-pages-of-the-pdf-in-parallel.md)）。
`parPages` は、列のすべての要素を `GHC.Conc.par` で先に投げ、`pseq` で列の順に弱頭部正規形まで待ってから列を返す（`parallel` パッケージの `parList rseq` と同じ）。
`ByteString` は正格なので、弱頭部正規形でストリームの全体が決まる。
ページの描画は内容のストリームの評価で進むので、描画も並列になる。
フォントと画像とフォームの番号付け、xref と trailer の直列化、`instanceId` の SHA-256 は逐次である。
テストは、`writePdfWith id`（逐次）と `writePdf` のバイト列が一致することを確かめる。
スレッドのないランタイム（golem.wasm）では `par` は何もせず、同じバイト列を逐次に作る。

golem-typeset の `writeDocumentView` は、各ページで使うグリフ（`pdUses`）を集める前に、ページごとのグリフの決定を `parPages` で並列に評価する。
グリフの決定は描画のシェイピングを含み、集めた結果はフォントのサブセット化に渡る。

## PNG の画像

`Golem.Pdf.Image.readPng` は、PNG の画素を取り出し、透過をアルファの面（`imgAlpha`）にする。
アルファの面は、`Writer.imageObjects` が `DeviceGray` の画像の XObject として書き、画像の辞書の `/SMask` から指す。
`/Mask`（色のキーのマスク）は書かない。

### アルファの面

| PNG | アルファの面 | ビット深度 |
|---|---|---|
| 色の種類 4 と 6 | 画素のアルファの標本をそのまま並べる | 画像と同じ（8 か 16） |
| 色の種類 3 と tRNS | 画素のパレットの番号の、tRNS のバイト。tRNS が短く、番号に当たるバイトがなければ 255 | 8 |
| 色の種類 0 と 2 と tRNS | すべての標本が tRNS の色と一致する画素は 0、ほかは 255 | 8 |

- tRNS のない色の種類 0、2、3 の画像には、アルファの面がなく、SMask を書かない。
- tRNS があれば、透明の画素が一つもなくても SMask を書く。SMask を書くかどうかは、tRNS のチャンクがあるかだけで決まる。
- 色の種類 0 と 2 の tRNS は、2 バイトずつ 16 ビットの整数として読み、ビット深度が 16 より小さければ下位のビット深度ぶんだけを残す。PNG の仕様（第 3 版の 11.3.1.1 節）がデコーダーにそう求めているので、上位のビットが 0 でない tRNS も拒まない。
- 16 ビットの画像は、標本を 16 ビットの整数のまま比べる。8 ビットに縮めてから比べない。
- ビット深度が 1、2、4 の画像は、行ごとに標本を上位のビットから読み、行の末尾の埋め草のビットは読まない。
- 比べるのは整数だけで、浮動小数点数を使わない。同じ PNG からは同じ SMask のバイト列が得られる。

### 拒む tRNS

次の PNG は、図版を置かずに G08010 とし、メッセージ `図版を PDF に置けません: <パス>（<理由>）` の理由を次のとおりとする（[golem-pdf ADR 0014](adr/0014-png-trns-transparency.md)）。

| 場合 | 理由 |
|---|---|
| tRNS が二つ以上ある | `PNG に tRNS が二つ以上あります` |
| 色の種類 4 か 6 に tRNS がある | `アルファのある PNG に tRNS があります` |
| 色の種類 3 の tRNS が、PLTE の色の数より長い | `PNG の tRNS がパレットより長いです` |
| 色の種類 0 の tRNS が 2 バイトでない、色の種類 2 の tRNS が 6 バイトでない | `PNG の tRNS の長さが色の種類に合いません` |
| tRNS を持ち、`幅 × 高さ` が 2^29 を超える | `tRNS を持つ PNG の画素が多すぎます` |

一つの PNG がいくつかに当たるときは、表の上のものを理由にする。
tRNS の置き場所（PLTE の前や IDAT の後）は調べない。

画素の数の上限は、アルファの面が画素ごとに 1 バイトだからである。
ビット深度が 1 の画像では、アルファの面が画素のデータの 8 倍になるので、フィルタの前の画素のデータの上限（512 MiB、[docs/adr/0035](../adr/0035-security-hardening.md)）だけでは、アルファの面が 4 GiB に届きうる。
判定は IDAT を展開する前に `Integer` で行う。
フィルタの前の画素のデータの上限を先に調べ、それを超える PNG は `PNG の画像が大きすぎます` になる。

## PDF の図版の取り込み

`Golem.Pdf.Import` は、`@figure` の PDF の図版の 1 ページを読み、Form XObject として写せる形にする（[golem-pdf ADR 0008](adr/0008-pdf-figures.md)）。

### 資源の上限

上限は、図版のファイル一つの取り込み（`importPage` の一回の呼び出し）の中で数える（[docs/adr/0040](../adr/0040-pdf-import-resource-limits.md)）。
上限を超えた取り込みは G08010 とし、`PDF として読めません（理由）` の括弧の中に理由を書く。
つないだページの内容の上限だけは、G08015 とする（[docs/adr/0051](../adr/0051-reuse-repeated-pdf-content-streams.md)、[root ADR 0409](../adr/0409-limit-the-outer-content-of-reused-pdf-streams.md)）。
内側の Form にするストリームの番号の上限は、G08020 とする（[docs/adr/0259](../adr/0259-record-what-the-audit-of-the-ci-release-and-tooling-adrs-found-on-2026-11-09.md)）。

| 対象 | 上限 | 理由 |
|---|---|---|
| 展開したバイト数の合計 | 256 MiB（2^28 バイト） | `展開した大きさが上限を超えました` |
| 一つのストリームの展開 | 256 MiB | `展開した大きさが上限を超えました` |
| ページの内容（`Contents` の配列をつないだもの。使い回すページでは、外側の内容） | 256 MiB | G08015（[docs/adr/0051](../adr/0051-reuse-repeated-pdf-content-streams.md)、[root ADR 0409](../adr/0409-limit-the-outer-content-of-reused-pdf-streams.md)） |
| 内側の Form にするストリームのオブジェクトの番号 | 2,147,483,647（2^31 − 1） | G08020（[docs/adr/0259](../adr/0259-record-what-the-audit-of-the-ci-release-and-tooling-adrs-found-on-2026-11-09.md)） |
| ページの木の深さ | 64 | `ページの木` |
| 相互参照の項目の数 | 8,388,607 | `相互参照` |
| 相互参照ストリームの `Size` | 8,388,608 | `相互参照` |
| 改訂（`Prev`）の数 | 256 | `相互参照` |
| 配列と辞書の入れ子 | 256 | `入れ子が深すぎます` |
| 予測子の `Colors` | 1 以上 32 以下 | `予測子` |
| 予測子の `BitsPerComponent` | 1、2、4、8、16 | `予測子` |
| 予測子の `Columns` | 1 以上 | `予測子` |

8,388,607 は、ISO 32000-1 の Annex C が定めるオブジェクトの番号の最大である。
2^31 − 1 は、内側の Form のキー（−(番号 × 2^32 + ページ)）が `Int64` で負のまま収まる番号の最大である。
この番号を超えるストリームも、一度だけ名指すか、使い回せずにつなぐページでは内側の Form にしないので、上限に当たらない。
32 は、DeviceN の色空間の成分の数の上限である。
予測子の値は、予測子を使うとき（`Predictor` が 1 でないとき）にだけ確かめる。

### 展開の数え方

- フィルタの各段の出力を足す。Flate の出力、その後の予測子の出力、ASCIIHex と ASCII85 の出力である。`Predictor` が 1 の Flate は、Flate の出力だけを数える。
- 数えるのは、ページの内容のストリーム、Form XObject とパターンと Type 3 のフォントの字形の内容、ICC プロファイル、オブジェクトのストリーム、相互参照のストリームである。画像のストリームは展開せずに写すので、数えない。
- 同じオブジェクトのストリームは一度だけ展開し、結果を使い回す。使い回した展開は数えない。
- ファイルの中の間接オブジェクトは一度だけ解析し、結果を使い回す。オブジェクトのストリームの複数の組が同じ位置を指すときも、その位置のオブジェクトは一度だけ解析する。
- オブジェクトのストリームの `Filter` か `DecodeParms` が、そのストリーム自身の中か、そのストリームを読むのに要る別のオブジェクトのストリームの中にあれば、展開できないので `オブジェクトのストリーム` の理由で止める。
- どの段も、合計の残りを超える出力を作らない。Flate は残りを超えた時点で展開をやめる。ASCIIHex と ASCII85 は出力の大きさを先に数え、残りを超えた時点で数えるのをやめて止める。
- ページの `Contents` の配列で二回以上名指したストリームは、書き換え（DeviceRGB の置き換え）も一度だけ行い、出力にも一度だけ書く（[docs/adr/0051](../adr/0051-reuse-repeated-pdf-content-streams.md)）。そのストリームを内側の Form XObject（`BBox` は外側の Form と同じ、`Matrix` は単位行列、`Resources` はページの資源）にし、外側の Form の `Resources` の `XObject` に `GolemC<番号>`（元のオブジェクトの番号）の名前で足し、外側の内容の名指しの位置に `/GolemC<番号> Do` を書く。内側の Form の `Resources` には `GolemC<番号>` を入れない。内側の Form はページごとに別のオブジェクトにする。
- 使い回すのは、次のすべてを満たすページだけである。ストリームを単独で読んだときの判定は、書き換えと同じ一度の走査で行う。
  - 配列のすべてのストリームが、未処理の被演算子なく、テキストオブジェクトの外で、組み立て中のパスなく終わり、対応する `BT` のない `ET` を持たない。
  - 二回以上名指したストリームが、`q` と `Q`、`BMC` または `BDC` と `EMC` の数をそろえ、途中で閉じる数が開く数を超えない。
  - 二回以上名指したストリームが、`q` と `Q` の外で、グラフィックスの状態とテキストの状態を変える演算子（`cm`、`w`、`J`、`j`、`M`、`d`、`ri`、`i`、`gs`、色の演算子、`W`、`W*`、`Tc`、`Tw`、`Tz`、`TL`、`Tf`、`Tr`、`Ts`、`"`）を使わない。
  - ページの `XObject` の資源に、足す名前がまだない。
- 使い回せないページは、ストリームを改行でつなぐ。つないだ内容（各ストリームの書き換える前の長さの和と、あいだの改行の数）が 256 MiB を超えれば G08015 とする。長さはつなぐ前に計算し、超える内容をメモリに作らない。
- 使い回すページの外側の内容にも、同じ上限をかける（[root ADR 0409](../adr/0409-limit-the-outer-content-of-reused-pdf-streams.md)）。外側の内容の長さは、書き換えた後の使い回さないストリームの長さと `/GolemC<番号> Do` の行の長さの和に、あいだの改行の数を足したものである。これが 256 MiB を超えれば G08015 とする。長さはつなぐ前に計算し、超える内容をメモリに作らない。
- 使い回せないページの内容と、使い回すページの外側の内容は、どちらも同じ関数（`joinContent`）でつなぐ。この関数は、長さを計算してから上限を確かめ、収まるときだけつなぐ。
- 展開の合計とつないだ内容の長さは、別々の上限である（[Golem ADR 0359](../adr/0359-imported-content-separators.md)）。あいだの改行は、つないだ内容の長さにだけ数え、展開の合計には数えない。そのため、二つのストリームの展開の合計がちょうど 256 MiB のページは、展開の上限に収まり、つないだ内容の上限で G08015 になる。
- 内容のストリームのほか、Form XObject などの内容と ICC プロファイルも、つなぐ前に展開する。展開の合計が上限を超えれば、つないだ内容の長さにかかわらず、`展開した大きさが上限を超えました` の理由で G08010 とする。

### 整数の幅

wasm32 の GHC の `Int` は 32 ビットであり、ネイティブのビルドの `Int` は 64 ビットである。
読み込みの値が `Int` の幅で変わらないように、次の値は、どのターゲットでも `Int64` で求める（[docs/adr/0247](../adr/0247-keep-the-values-of-golem-wasm-independent-of-the-width-of-int.md)）。

- 取りこむ PDF のオブジェクトの番号（`Golem.Pdf.Import.ObjNum`）。間接参照、相互参照とオブジェクトのストリームの表のキー、`ImportedPage` の `ipObjects` のキーと、その中の参照、内側の Form のキー（−(番号 × 2^32 + ページ)）である。参照の型は `ObjOf ObjNum` であり、`Golem.Pdf.Writer` の `formObjects` が、書く PDF の番号（`Int`）に付け替える。書く PDF の番号は `Int` のままである。
- 相互参照のストリームの行の欄（8 バイトまで）。
- ASCII85 の組の値と、最後の組を埋めた値。上限の 2^32 − 1 との比べも、この型で行う。
- 内容のストリームの形を数える状態。marked content の深さを 34 ビットめから数える。
- PNG の 4 バイトの整数。IHDR の幅と高さは、1 以上 2^31 − 1 以下であることを確かめてから `Int` にする。チャンクの長さは、残りのバイト数とこの型で比べる。

`ICCBased` の `/N` は、`ColorUse` の `UseIcc` の成分の数として、大きさを限らない `Integer` のまま持つ。

### ページの木

- 訪れたノードの集合を木の全体で一つ持ち、一度訪れたノードをもう一度指す参照で止める。PDF の仕様はページの木のノードに `Parent` を一つだけ許すので、同じノードを二つの `Kids` から指す木は正しい PDF ではない（ISO 32000-1 7.7.3）。
- `Kids` の値を参照で書いた配列も、ノードと同じく集合に入れ、もう一度指す参照で止める。二つのノードが同じ配列を指すと、配列の中に直接書いたノードを二度訪れることになるからである。
- `page` のページに届いた時点で歩くのをやめる。それより後ろのノードは読まない。

### 相互参照

- 改訂の開始の位置と `XRefStm` の位置を一つの集合に入れる。すでに見た位置を指す `Prev` と `XRefStm` は、読み直さずに空とする。
- 項目の数は、表とストリームのすべての改訂を合わせて数える。ストリームの項目の数は、`Index` の項目の数と、展開したデータにある行の数の小さいほうである。
- 相互参照ストリームは、行を辞書に組み立てず、展開したデータの中の行をオブジェクトの番号から引く。そのため `Index` の小区間は、ISO 32000-1 7.5.8.2 のとおり番号の順に並び、重ならないものに限る。外れれば `相互参照` の理由で止める。

### 予測子と内容のストリーム

- TIFF の予測子（`Predictor` が 2）は、行の長さに比例する時間で戻す。
- 内容のストリームの書き換え（DeviceRGB を sRGB の色空間にする）は、トークンの列を作らず、入力を一度歩きながら出力を書く。書き換えのないストリームは、入力をそのまま使う。
- 内容のストリームの大きさには、展開の上限のほかに上限を設けない。

## リンクの注釈

リンクの注釈（[docs/adr/0182](../adr/0182-external-links.md)）は、`Page` の `pageAnnots :: [Annotation]` が持つ。
`data Annotation = LinkAnnotation { annotRect, annotAction, annotLink, annotContents }`、`data LinkAction = UriAction Text | GoTo Dest`、`data Dest = DestXyz Int Sp` である。
`UriAction` は外部の URL を開き、`GoTo` は文書の中の行先へ行く（[docs/adr/0267](../adr/0267-pdf-bookmarks-and-links-inside-the-document.md)）。
`DestXyz` はページの位置（0 から）とウィンドウの上端の y 座標を持ち、`/XYZ` の明示した行先の一つの形だけを表す。
`annotLink` は注釈の属する構造の木の `Link`（`KidAnnot` の `AnnotId`）を、`annotContents` は `/Contents` に書くリンクの文字を持つ（[docs/adr/0183](../adr/0183-tagged-pdf-and-pdf-a.md)）。

- `GoTo` の注釈は、`/A` の代わりに `/Dest [p 0 R /XYZ null t null]` を持つ。`p` は行先のページのオブジェクト、`t` は `/Rect` と同じ書き方の数である。名前の付いた行先と `/GoTo` のアクションは書かない。ほかのキーは `UriAction` の注釈と同じである。
- 一つのページの注釈は、`UriAction` と `GoTo` を分けずに与えられた順に書く。
- `framePageWith` は、内容と同じだけ注釈の矩形を動かす（塗り足しとトンボの分）。行先の `t` は動かさないので、呼ぶ側が同じ分を足して渡す。
- `documentObjects` は、注釈を PDF/X-4 の出力インテントと XMP の後、構造の木と文書情報の前に、ページの順、ページの中の順で書く。
- 注釈のあるページの辞書は、`/Annots` と `/Tabs /S` を持つ。
- `annotLink` のある注釈は `/StructParent` を持つ。番号は、ページの `StructParents`（ページの番号）の後に、注釈の順に振る。`ParentTree` はその番号から `Link` を引き、`Link` の `KidAnnot` は注釈ごとの `OBJR` になる（[docs/adr/0183](../adr/0183-tagged-pdf-and-pdf-a.md)）。
- 注釈のない PDF のオブジェクトの番号とバイト列は変わらない。
- `asciiUri` は、URL の ASCII でない文字を UTF-8 のバイトごとに `%XX`（大文字）にし、ASCII の文字は `%XX` を含めてそのまま残す。
- PDF/X-4 の検査は、注釈の位置を 6.17、アクションの有無を 6.18 として独立に調べる。
- URI アクションは注釈の位置を問わず違反となる。ページを直接指す `Dest` にはアクションの禁止を適用しない。

## しおり

しおり（文書のアウトライン、[docs/adr/0267](../adr/0267-pdf-bookmarks-and-links-inside-the-document.md)）は、`Document` の `docOutline :: [OutlineItem]` が持つ。
`data OutlineItem = OutlineItem { oiTitle :: Text, oiDest :: Dest, oiKids :: [OutlineItem] }` である。
`outlineFromLevels` は、文書の順の項目と階層の並びから木を作る。
ある項目の親は、それより前で階層が小さい最も近い項目であり、なければルートである。
階層 1 の次に階層 3 が来れば、階層 3 の項目は階層 1 の項目の子になる。

- 項目がなければ、文書カタログに `/Outlines` も `/PageMode` も書かず、PDF のバイト列は変わらない。
- 項目があれば、文書カタログに `/Outlines` と `/PageMode /UseOutlines` を書く。
- しおりのオブジェクトは、注釈のオブジェクトの後、構造の木の前に置く。`/Outlines` の辞書（`/Type /Outlines`、`/First`、`/Last`、`/Count`）、その後に項目を先行順に並べる。
- 項目は `/Title`（`pdfTextString`）、`/Parent`、`/Prev`、`/Next`、`/First`、`/Last`、`/Count`、`/Dest` のうち要るものを持つ。辞書のキーは、ほかの辞書と同じく名前の順に書く。
- 子を持つ項目はすべて閉じて書く。`/Count` は、ルートでは最上位の項目の数、子を持つ項目では子の数を負にした値で、子を持たない項目には書かない（ISO 32000-1 の 12.3.3）。
- `/Dest` は注釈の `GoTo` と同じ形の明示した行先である。

## ページラベル

ページラベル（[docs/adr/0260](../adr/0260-front-matter-folios-and-page-labels.md)）は、`Document` の `docPageLabels :: [PageLabelRange]` が持つ。
`data PageLabelRange = PageLabelRange { plrFirstPage :: Int, plrStyle :: Maybe PageLabelStyle, plrPrefix :: Text, plrStart :: Integer }`、`data PageLabelStyle = LabelDecimal | LabelUpperRoman | LabelLowerRoman` である。
golem-pdf の型は golem-numerals に依らず、様式（`D`、`R`、`r`、なし）と接頭辞と開始の番号だけを持つ。
範囲をどう作るかは golem-typeset が決める。

- 範囲が空なら、文書カタログに `/PageLabels` を書かず、PDF のバイト列は変わらない。
- 範囲があれば、文書カタログの `/StructTreeRoot` の後に `/PageLabels << /Nums [...] >>` を書く。`/Nums` には、範囲の最初のページの位置（0 から）とラベルの辞書を、与えられた順に並べる。
- ラベルの辞書は、様式があれば `/S`、接頭辞が空でなければ `/P`（`pdfTextString`）、様式があって開始の番号が 1 でなければ `/St` を持つ。
- テストは、数の木を ISO 32000-1 の 12.4.2 の規則で読む小さな読み手を持ち、ページ位置ごとのラベルを確かめる。

## 構造の木と描いた葉

`contentLeaves` は、ページの内容から、中身のある印付きの内容（`Tagged`）の葉を、描いた順に返す。
`orphanLeaves` は、構造の木と描いた葉の並びから、木にない葉（孤立した葉）を、最初に描いた順に、重ねずに返す（[docs/adr/0216](../adr/0216-drawn-content-missing-from-the-structure-tree-is-an-error.md)）。
golem-typeset は、PDF を書く前に `orphanLeaves` で調べ、孤立した葉があれば G07107 で PDF を書かない。

- 書き手の `withOrphans` は、関数を全域に保つために、孤立した葉を一つずつ `P` にして `Document` の子の最後に足す。golem は G07107 の検査の後でしか書き手を呼ばないので、golem の PDF にこの `P` は現れない。
- 木にあって描かない葉は、今のとおり書かない。
