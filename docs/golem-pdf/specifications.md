# golem-pdf の仕様

golem-pdf は、Golem の PDF を書き、図版を PDF に置くモジュールである。
この文書には、[仕様書](../specifications.md) より細かい、実装の値と数え方を書く。

## PDF/X-4 の出力

印刷用 PDF の出力インテントは、印刷条件の識別子（`PdfX` の `pxCondition`）から、印刷条件を名づける項目を決める（[golem-pdf ADR 0018](adr/0018-make-golem-pdf-x-4-output-pass-its-own-checks.md)）。
`Golem.Pdf.Writer` の `outputConditionEntries` は、ICC の登録簿にあると扱う印刷条件を、コードの一覧 `registeredConditions` から引く。
その一覧は `JC200103`（名前は `Japan Color 2001 Coated`）だけであり、検査器の一覧（`Golem.Pdf.X4.Ledger` の `checkerRegistryNames`）とは別に持つ。
書き出しの一覧の印刷条件は、どれも検査器の一覧にある（[golem-pdf ADR 0021](adr/0021-check-registered-output-conditions-against-a-hand-written-list.md)）。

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
- `cidKeyedCff` は、使うグリフの集合を受け取る。使うグリフは、原稿が使うグリフと .notdef（グリフの番号 0）である（[golem-pdf ADR 0020](adr/0020-report-a-missing-seac-component-once-as-g08115.md)）。
- 使うグリフの seac が指す部品のグリフが元のフォントに無いときは、G08115 のエラーとし、PDF を書かない。位置は `cffFontProgram` に渡したファイルの先頭（ビルドでは `style.toml` の先頭）、メッセージは G08115 のものとする。サブセットを作る前の [root ADR 0420](../adr/0420-validate-the-seac-components-of-embedded-cff.md) の検査が先に同じ原因を G08115 として止めるので、この経路は二つの判定がずれたときにだけ通る（[golem-pdf ADR 0020](adr/0020-report-a-missing-seac-component-once-as-g08115.md)）。
- 使うグリフの seac のグリフか部品の輪郭が `div`、`mul`、`sqrt`、`random` を使い、ちょうどの値で読めないときは G08108 のエラーとする。
- 使わないグリフの seac が指す部品のグリフが元のフォントに無いとき、または使わないグリフの seac を読めないときは、そのグリフを長さ 0 の CharString として書き、diagnostic を出さない（[golem-pdf ADR 0020](adr/0020-report-a-missing-seac-component-once-as-g08115.md)）。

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
CI は横組み、縦組み、図版などの印刷用 fixture を qpdf と `verifyPdf` で検査する。
Golem が書く出力インテントと、内蔵の sRGB のプロファイルは、`output-condition-info` と `print-icc-profile` の違反にならない（「PDF/X-4 の出力」の節）。
そのため、この二つの検出の回帰テストは、`RegistryName` と `Info` を除いた出力インテントと、版を v4.3 にした sRGB のプロファイルを、テストの中で組み立てて検査する。
図版の fixture の `images/gray-icc.png` が持つ v4.3 のグレーのプロファイルは、利用者が渡したプロファイルとして版を変えずに埋め込まれ、CI の fixture に `print-icc-profile` の違反として残る。

検査結果には条項番号、規則の識別子、理由と、分かる範囲で PDF のオブジェクト番号とページ番号を持たせる。
検査結果は違反か未検査かを示す。
未検査の理由には、参照を解決できないことや、ストリームを解釈できないことや、印刷条件の参照名が台帳の ICC の登録簿の一覧に無いことがある。
結果は条項、ページツリー中のページの順、オブジェクト番号の順に並べる。

| ISO 15930-7:2010 の条項 | 検査すること | 残る確認 |
| --- | --- | --- |
| 5、6.1–6.3 | PDF/X-4 の宣言は XMP から読む。印刷の内容はページと、印刷要素である TrapNet と PrinterMark の外観からたどる | PDF Reference に照らしたファイル全体の検証と、印刷条件に対する内容の適性 |
| 6.4 | `GTS_PDFX` の出力インテントは一つであり、印刷条件の文字列、条件によって要る `Info`（PDF Reference 表 10.50）、埋め込み ICC のクラスと色空間、`N` を調べる。印刷要素のデバイス色空間と出力インテントの組み合わせ、同一の CMYK ICC プロファイルの再使用を調べる | 全 ICC タグの意味、変換結果と印刷条件の適性、台帳の一覧に無い印刷条件の登録の確認 |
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
`RegistryName` が `http://www.color.org` のとき、検査器は識別子を、台帳の ICC の登録簿の参照名の一覧（`icc-registry-names.tsv`）に照らす（[golem-pdf ADR 0021](adr/0021-check-registered-output-conditions-against-a-hand-written-list.md)）。
一覧の参照名は `JC200103`、`FOGRA39`、`CGATS TR 001` であり、メンテナーが登録簿のページで確かめた日付は、どれも `未確認` である。
識別子が一覧にあれば、登録の照合の指摘を出さない。
一覧に無ければ、規則 `output-condition-registry` を未検査とし、理由を `登録簿の一覧に無い` とする。
`RegistryName` が `http://www.color.org` でない値なら、規則 `output-condition-registry` の違反とする。
ISO 15930-7:2010 の 6.4.2.1 と 6.4.3.3 が参照する ISO 15076-1:2005 は、ICC v4.2 に対応する（[ICC の版の一覧](https://www.color.org/v4spec/)）。

## PDF/X-4 のファイルの要件の検査器

`Golem.Pdf.X4.Validate` の `validate` は、完成した PDF のバイト列を、規則の台帳に照らして判定する（[golem-pdf ADR 0017](adr/0017-determine-complete-pdf-x-4-file-conformance.md)）。
対象は、ISO 15930-7:2010 の PDF/X-4 と PDF/X-4p のファイルであり、Golem が書いた PDF も、ほかのアプリケーションが書いた PDF も同じ規則で判定する。
規則を書き手で切り替える設定は無い。
検査器は `golem-pdf` のライブラリの関数（`Golem.Pdf.X4.Validate.validate`）と、ビルド時に埋め込んだ台帳（`Golem.Pdf.X4.Ledger.embeddedLedger`）を持ち、CLI の `golem validate pdf-x4` から呼ばれる（[golem-cli ADR 0010](../golem-cli/adr/0010-golem-validate-pdf-x4.md)）。
[golem-pdf ADR 0017](adr/0017-determine-complete-pdf-x-4-file-conformance.md) の受けいれ条件の A1 から A3 を満たすまで、結果を完全な判定として公開しない。

### 判定の範囲

検査器が結論に入れるのは、ファイルの規則だけである。
ファイルの規則は、PDF のバイト列だけから合否を決められる規則である。
ファイル外の要件（印刷条件への準備の記録など、ファイルの外の事実が要る要件）と、書き手の義務と読み手の義務（PDF を書くソフトウェアと読むソフトウェアに規格が課す要件）は、結論に入れない。
PDF/X-4 の規則を決めるときは ISO 15930-7:2010 とその規範参照を優先する（[golem-pdf ADR 0024](adr/0024-prioritize-pdf-x-4-requirements-before-acrobat.md)）。
`Golem.Pdf.X4.Ledger.resolveCondition` は、規定が矛盾するか必要な記述がない場合に限り、同じ検査項目でエラーが出る対照と出ない対照を使って対象を判定する。
二回の解析で両方の対照と対象の結果がそれぞれ一致するとき、対象のエラーを違反とし、警告だけであれば違反にしない。
未確認の規範参照、対照の欠落、結果の不一致は `判定の根拠が未確定` とする。
この関数は台帳を見直すために使い、通常の検査は Acrobat を呼び出さない。
PDF/X-4p の外部のプロファイルは、`Callers` の `callerExternalProfiles`（CLI では `--external-profile PATH`）で渡し、`X4P-01`、`X4P-07` から `X4P-14`、`X4P-16`、`X4P-19` で照合する。

### 規則の台帳

規則の台帳は、`docs/golem-pdf/x4-ledger/` の TSV のファイルである。
規則の表は、識別子、根拠、種類、字句の規則、適用の条件、合格の条件、失敗の例、実装の規則名、状態、正の行、備考の 11 列を持つ。
種類は、ファイルの規則、勧告（規格の should の文）、ファイル外の要件、書き手の義務、読み手の義務のどれかである。
字句の規則の列は、直接と間接の参照の別やフィルターの有無のような書き方そのものを制約する規則なら `はい`、ほかは `いいえ` である。
実装の規則名の列は、その行を確かめるプリフライトの規則の名前（`output-condition-info` など）をコンマで区切って並べ、無ければ `未実装` とする。
規格が許すことを述べる行は、`permission` とする。
状態は、次の四つのどれかである。

| 状態 | 意味 |
| --- | --- |
| `確定` | 合格の条件が決まっている |
| `判定不能:<理由>` | 理由は `実行が要る`、`鍵が要る`、`リソースの上限を超えた`、`読めない`、`登録簿の一覧に無い`、`判定の根拠が未確定` のどれか |
| `対象外` | ファイル外の要件、書き手の義務、読み手の義務 |
| `参照` | 同じ要件を持つ別の行を `正の行` の列で指し、合格の条件を持たない |

`PDF16-` の行が `X4-` の行と同じ要件を持つときは、`PDF16-` の行を `参照` にする。
符号語や遷移の表のような、行がデータである表の行は、表全体を一つの規則とする行（`FAX-CODE-TABLE` など）を指す。

台帳には、規則の表のほかに次の表を置く。

| ファイル | 中身 |
| --- | --- |
| `limits.tsv` | 検査器の固定の上限。配列と辞書の入れ子の深さ 256 段、版の数 256、相互参照の項目 8388607、展開するバイト数 268435456、間接参照の連鎖 128 段 |
| `spot-name-patterns.tsv` | 色見本帳の特色名の形（接頭辞と、番号の後に置ける語） |
| `process-color-words.tsv` | 特色名に使わないプロセス色の名前とその訳語 |
| `decisions.tsv` | [判定の決定](research/pdf-x-4-final-decisions.md) の 86 項目と、行ごとの根拠の見直し、従来との差、保留する規則の識別子 |
| `icc-registry-names.tsv` | 出力インテントの登録の照合（`X4-IDX-6.4.2.1-11`）に使う、ICC の登録簿の参照名と、メンテナーがそれを確かめた日付（確かめていなければ `未確認`）。メンテナーが手で書き、登録簿の一部だけを載せる（[golem-pdf ADR 0021](adr/0021-check-registered-output-conditions-against-a-hand-written-list.md)） |

`Golem.Pdf.X4.Ledger` の `loadLedger` は、台帳のディレクトリの TSV をファイル名の順に読み、ファイルごとの SHA-256 を持つ。
`limits.tsv` の値が検査器の上限と異なる台帳と、`icc-registry-names.tsv` の参照名の集まりが検査器の一覧（`Golem.Pdf.X4.Ledger` の `checkerRegistryNames`）と異なる台帳と、識別子が重なる台帳は、読み込みで拒む。
呼び出し側は上限を変えられない。

[決定の一覧](x4-ledger/decisions.tsv) の先頭四列は従来の決定と台帳の行の対応を残す。
後半の四列は判定根拠、従来との差、根拠の詳細、保留する行である。
規格に従うものが 25 件、保留が 37 件、PDF/X-4p の固有要件や勧告など今回の見直しの対象外が 24 件ある。
対照と反復を確認できた実測を根拠にした項目はまだ無い。
保留のうち、規則全体の根拠が定まらない 22 行は、最終列の識別子で指定する。
行全体を保留できない場合は、詳細に未確定の範囲を記し、最終列を `-` とする。
この場合、最終列から個々の条件の判定は変えない。

CI は、`scripts/ci/x4-ledger.sh` で台帳の形式と参照を確かめる。
このスクリプトは、列の数、識別子の重なり、種類と状態の組、`参照` の行き先、[条項から規則への索引](research/pdf-x-4-clause-rule-index.tsv) のすべての文が台帳の行を持つこと、判定の決定の 86 項目がすべて台帳の行に写っていることを確かめる。
`--require-resolved` を付けると、保留の決定や根拠が未確定の行が一つでもあれば失敗する。

### Acrobat の実測記録

実測を採用する行では、判定根拠を `Acrobat`、従来との差を `維持` か `変更`、保留する行を `-` とする。
根拠の詳細には `矛盾:` か `記述なし:` に続けて理由を書き、空白で区切って `evidence/名前.md` とそのファイルの SHA-256 を小文字の十六進で書く。
名前には半角英数字、ハイフン、アンダースコアを使う。
記録のパスは台帳のディレクトリを基準にする。

記録の一つ目の Markdown 表は、項目と値の二列である。
項目は `決定`（D- で始まる識別子）、`OS`、`Acrobat`（ビルド番号）、`プロファイル`（PDF/X-4 への準拠を確認）、`プロファイルの版`（変更日かハッシュ）、`解析設定`、`条件`、`変更点` である。
二つ目の表は、fixture、SHA-256、1 回目、2 回目の四列で、`陽性対照`、`陰性対照`、`対象` の三行を持つ。
結果は `指摘なし`、または `エラー` か `警告` に空白を挟んでページ、対象、指摘文を続けたものである。
記録には fixture の所在と再現手順も記す。

CI は記録のハッシュと表の必須項目、対照の結果、反復の一致を検査する。
同じ検査項目を調べたことと、対象以外の条件を変えていないことはメンテナーが確認する。
実行時の検査器は記録を読み直さず、台帳に固定した規則を使う。

### 規則の判定

検査器は、台帳の状態が `確定` か `判定不能` のファイルの規則と勧告を判定する。
規則の実装は、プリフライト（「PDF/X-4 の検査」の節）と同じ `Golem.Pdf.X4.verifyObjects` である。
プリフライトの結果の一つ一つは、`x4Ledger` で台帳の識別子に、`x4Reason` で判定不能の理由に対応づける。
完成した PDF に対する `preflightWithLedger` は、台帳に基づく根拠の保留を未検査として報告する。
組版中の `verify` は外部の台帳を読み込まない。
たとえば XMP の文書型宣言は、宣言があることだけを理由に XML 違反とせず、`XMP-013` の未検査として扱う。
文書型宣言がなければこの規則は非該当である。

規則ごとの結果は、次の順で決める。

1. 対応づけたプリフライトの違反があれば、違反。
2. 違反が無く未検査があれば、その理由の判定不能。
3. 適用される規則の根拠を保留していれば、`判定の根拠が未確定` による判定不能。
4. 実装の規則名が `permission` の行は、6. の内容の種類に当たる表の行でその内容がファイルに無ければ非該当、ほかは適合。
5. 実装がその規則のすべてを確かめる行は、適用されれば適合、されなければ非該当。
6. コーデック、フォントのプログラム、注釈、透明、関数とシェーディング、PDF/X-4p の参照のような内容の種類に当たる表の行は、ファイルにその内容が無ければ非該当。
7. ほかの行は、台帳の判定不能の理由、または `読めない` の判定不能。

そのため、実装が規則の一部だけを確かめる行は、指摘が無くても適合にならない。

出力インテントの登録の照合（`X4-IDX-6.4.2.1-11`）は、`GTS_PDFX` の出力インテントがちょうど一つあり、その `RegistryName` が `http://www.color.org` で、`OutputConditionIdentifier` が PDF のテキスト文字列のときに適用される（[golem-pdf ADR 0021](adr/0021-check-registered-output-conditions-against-a-hand-written-list.md)）。
識別子は、テキスト文字列として復号した後の文字列で一覧と比べ、大文字と小文字だけが違うものや前後に空白があるものは一覧に無いものとして扱う。
識別子が一覧にあれば適合、無ければ `登録簿の一覧に無い` の判定不能である。
`RegistryName` が無い出力インテントと、識別子が無いかテキスト文字列でない出力インテントでは、この行は非該当である。
`RegistryName` が `http://www.color.org` でない値なら、`X4-INTENT-05` の違反であり、この行は非該当である。
内容のストリームを展開できないファイルでは、インライン画像のフィルターが決まらないので、コーデックの表の行を非該当にしない。

ファイルを読めないときは、修復せずに判定する。
上限を超えたファイルでは、すべての規則が `リソースの上限を超えた` の判定不能になる。
相互参照表やオブジェクトの構文が壊れたファイルでは、ファイルを修復なしで読めることの規則（`X4-READ-01`）を違反にし、ほかの規則を `読めない` の判定不能にする。
相互参照の項目の数の上限 8388607 は、PDF Reference 1.6 の附属書 C のオブジェクトの番号の上限（`PDF16-LIMIT-07`）と同じ値である。
項目の数がこれを超えるファイルは、すべての規則を `リソースの上限を超えた` の判定不能にし、`X4-READ-01` を違反にしない。
読み手は、項目の数の上限を超えたことを、壊れた相互参照表と別のエラー（`TooManyXrefEntries`）で返す。
図版の取り込みの理由の文言は、壊れた相互参照表と同じ `PDF として読めません（相互参照）` のままである（[docs/adr/0040](../adr/0040-pdf-import-resource-limits.md)）。
外部のファイルにデータを置くストリーム（`F` を持つストリーム）で読み手が止まったファイルは、6.7 の規則（`X4-FILES-04`）を違反にし、ほかの規則を `読めない` の判定不能にする。

### fixture

`modules/golem-pdf/test/x4-fixtures.tsv` は、ファイルの規則ごとに、fixture の名前と、検査器がその規則に返す状態（適合、違反、非該当）を並べる。
fixture は、golem-pdf のテストの `X4FixturesSpec` が、最小の PDF/X-4 を一か所ずつ変えて作り、テストが表のとおりの状態になることを確かめる。
`scripts/ci/x4-fixtures.sh` は、表の規則が台帳のファイルの規則であり、それぞれに適合の fixture と違反の fixture があることを確かめ、fixture の無いファイルの規則の数を出す。
`--all` を付けると、fixture の無いファイルの規則を誤りにする。

`modules/golem-pdf/test/x4-a4-expectations.tsv` は、[InDesign の fixture](research/indesign-x4-fixtures/) と [Acrobat の fixture](research/acrobat-x4-probes/) の PDF ごとに、判定の決定から導いた結論、違反の行、違反でない行を並べる。
golem-pdf のテストの `X4ExpectationsSpec` は、実装のある行が期待のとおりの状態になること、実装の無い違反の行が適合にも非該当にもならないこと、違反でない行が違反にならないことを確かめる。

### 結果と結論

`validate` の結果（`Validation`）は、結論、規則ごとの結果、勧告ごとの結果、ファイル外の要件の一覧、台帳の SHA-256 の一覧、上限の値を持つ。
規則ごとの結果は、台帳の識別子、実装の規則名、状態、プリフライトの指摘の文を持ち、台帳の行の順に並ぶ。
状態は、適合（`Conforms`）、違反（`Violates`）、非該当（`NotApplicable`）、判定不能（`Undetermined`）のどれかで、判定不能は理由を一つ持つ。

| 規則の状態 | 結論 |
| --- | --- |
| 違反が一つ以上ある | 不適合（`Nonconforming`） |
| 違反が無く、判定不能が一つ以上ある | 判定不能（`Undecided`） |
| すべて適合か非該当 | ファイルの要件に適合（`ConformsToFileRequirements`） |

「ファイルの要件に適合」は、ファイル外の要件を確かめていないことを含む。
ファイル外の要件の一覧は、どの結論のときも結果に添える。

### 勧告

勧告の結果は、沿う、沿わない、非該当、判定不能のどれかで、結論に入れない。
特色名の勧告（6.4.3.4）は、`Separation` と `DeviceN` の色材の名前のうち `All`、`None`、`Cyan`、`Magenta`、`Yellow`、`Black` でないものを調べる。
名前と比べる語は、どちらも NFKC で正規化し、大文字と小文字を区別せずに比べる。

- `X4-REC-09`：`spot-name-patterns.tsv` の形（接頭辞、省いてもよい空白かハイフン、番号、番号の後に置ける語）にも、呼び出し側が渡した名前にも合わない名前を、沿わない名前として報告する。
- `X4-REC-10`：`process-color-words.tsv` の語か、呼び出し側が足した語と、名前の全体が等しい名前を報告する。部分の一致は報告しない。

### プリフライトとの関係

プリフライトの結果は、違反と未検査の二つで表示し、表示の語は「未検査」のままである。
プリフライトの未検査は、検査器の判定不能に当たる。

## ページの内容のストリーム

グリフのマークは、テキストの状態を `q` と `Q` の外に残さない（[golem-pdf ADR 0015](adr/0015-scaled-glyph-run-restores-horizontal-scaling.md)）。
各ページの内容のストリームは、水平の比率 100 から始まる。
比率を書かないグリフのマーク（`GlyphRun`、`RotatedGlyphRun`、`TransformedGlyphRun`、`rsScale` が 1000 の `StyledGlyphRun`）は、比率 100 で描かれる。

- `ScaledGlyphRun` は、`q BT /F<n> <大きさ> Tf <比率> Tz`、改行、各グリフの `Tm` と `Tj`、`ET Q`、改行の順に書く。比率は千分率を 10 で割った百分率である。比率が 1000 でも同じ形で書く。
- `StyledGlyphRun` は、`q` と `Q` の中で `Tz`、`Tr`、`w` を書く。
- `GlyphRun`、`RotatedGlyphRun`、`TransformedGlyphRun` は `Tz` を書かない。
- `GlyphSlice` は、行の字の配列（`GlyphBuf`）の中の範囲を、書体、大きさ、変形が同じ字のまとまりごとに、`GlyphRun`、`ScaledGlyphRun`、`RotatedGlyphRun` のどれかと同じ形で書く。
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

折りトンボの線は `foldRules` が作る（[root ADR 0797](../adr/0797-draw-fold-marks-from-panel-widths.md)）。
結果は `markRules` と同じく、仕上がりの左下を原点とする座標の矩形である。
折りの位置は `Folds`（golem-geometry の `Golem.Geometry.Folds`）で受け取り、縦の折りは左端から、横の折りは下端からの距離とする。
線の形は `FoldShape` の、破線かどうか、長さ、太さで決まる。
線が MediaBox に収まらない折りには、矩形を作らない。
`framePageWith` は、形を受け取ったときだけ、折りの矩形をトンボの矩形の後に続けて、同じ `RegistrationRules` に入れる。
`foldCollides` は、折りの線がトンボの線に重なるかを判定する。
センタートンボの、縁に直角の線との重なりは数えない。

加工版を分ける PDF は、一つの `Document` から `Golem.Pdf.Split` が作る（[root ADR 0840](../adr/0840-write-finishing-plates-as-separate-pdfs.md)）。
`withoutPlates` は加工版の塗りを除いた `Document` を、`onePlate` は一つの版を DeviceCMYK の墨で塗る `Document` を返す。
どちらも、行列、切り抜き、パスを元のまま残し、残す塗りの順を変えない。
除いた色の後に続くプロセスカラーが元と同じオーバープリントで塗られるように、`withoutPlates` は除く色のグラフィックス状態だけを残す。
`onePlate` は、`RegistrationRules` を、同じ丸めで辺を書く `EdgeRules` と墨 100% に替え、注釈、しおり、ページラベル、構造の木を外す。
版に塗り替えた PDF の図版は、塗り替える前のページ（`ipBeforePlates`）から、残る版か墨で塗り替え直す。
分けられない塗りの検査は、呼ぶ側が `Golem.Preflight.splitFaults` で先に済ませる。

グリフの符号（`Tj` の `<...>` と `ToUnicode` の CMap の `beginbfchar` の左の値）は、大文字の 16 進 4 桁で書く。
xref の表の各行のオフセットは、0 で左から埋めた 10 桁の 10 進で書く。
どちらも `Text.Printf` を使わず、`Golem.Pdf.Number` の `hex4` と `decimal10` が `Builder` で直接に書く。
バイト列は `printf "%04X"` と `printf "%010d"` の出力と同じである（[ADR 0254](../adr/0254-write-glyph-codes-without-printf.md)）。
グリフの番号は CID で 0xFFFF 以下なので、`hex4` は `Word16` を受け取る。

### ページごとの並列

`writePdfWithImageDigests` は、各ページの内容のストリームを作って Flate で圧縮する仕事を、ページごとに spark で並列に計算する（[ADR 0252](../adr/0252-draw-and-serialise-the-pages-of-the-pdf-in-parallel.md)）。
`parPages` は、列のすべての要素を `GHC.Conc.par` で先に投げ、`pseq` で列の順に弱頭部正規形まで待ってから列を返す（`parallel` パッケージの `parList rseq` と同じ）。
`ByteString` は正格なので、弱頭部正規形でストリームの全体が決まる。
ページの描画は内容のストリームの評価で進むので、描画も並列になる。
フォントと画像とフォームの番号付け、xref と trailer の直列化、`instanceId` の SHA-256 は逐次である。
テストは、`writePdfWith id`（逐次）と `writePdfWithImageDigests` のバイト列が一致することを確かめる。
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
- アルファの標本がすべて最大値（8 ビットなら 255、16 ビットなら 65535）の画像には、アルファの面を作らず、SMask を書かない（[golem-pdf ADR 0025](adr/0025-omit-the-soft-mask-of-opaque-images.md)）。色の種類 4 と 6 のアルファにも、tRNS から作る値にも当てる。
- 最大値より小さい標本が一つでもあれば、アルファの面を作り、SMask を書く。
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

## 図版の Form XObject の配置

図版の Form XObject は元の大きさで書き、配置の `cm` で拡大または縮小する。
描いた図版の `Matrix` は単位行列とし、取り込んだ PDF の図版では切り抜きの枠を回転して原点に移す。
拡大率は回転後の幅と高さを使い、配置先の矩形の幅と高さにそれぞれ合わせる。
[golem-pdf ADR 0022](adr/0022-draw-figure-forms-at-their-own-size.md)

図版の枠と配置先の座標は有理数で扱う。
有限十進小数で表せる枠の端と倍率は正確に書き、有限でない枠の端は外側に丸める。
同じ Form の枠はすべての配置で共有し、必要な桁数は各軸で最も大きい配置を基準に決める。
枠と倍率の丸めの誤差はそれぞれ 1/2 sp 以下とし、配置先の原点は sp から正確に換算する。
これにより、元の枠と出力した枠の四隅は配置先と各軸で 1 sp 以内に一致する。
[golem-pdf ADR 0023](adr/0023-bound-figure-form-placement-rounding.md)

## PDF の図版の取り込み

`Golem.Pdf.Import` は、`@figure` の PDF の図版の 1 ページを読み、Form XObject として写せる形にする（[golem-pdf ADR 0008](adr/0008-pdf-figures.md)）。

取り込みの使いかたは `importPageFor` の `PageUse` で選ぶ。
`FigureUse` は図版の取り込み（`importPage`）で、特色をすべて拒む。
`ReplacementUse` はページの差し替えで、渡した定義（`spotDefinitions` が元の PDF から集める）と等しい特色を通し、1 でない `UserUnit` も通す。
`FigureUse` は `DeviceRGB` を sRGB の `ICCBased` に替え、`ReplacementUse` は替えない（`DefaultRGB` を持つページ、パターン、Form の色が変わるため）。
`Contents` が同じストリームを二度以上名指すとき、`FigureUse` は内側の Form にし、`ReplacementUse` はつなぐだけにする（Form の `BBox` が、後の `cm` でページに入る絵を切るため）。

### ページの差し替え

`Golem.Pdf.Replace` の `replacePages` は、元の PDF のバイト列、差し替えの一覧、`plates.json` のバイト列を受け、新しい PDF か、拒む理由の一覧を返す純粋な関数である（[root ADR 0799](../adr/0799-replace-pages-of-finished-pdfs.md)）。
ファイルの読み書きと表示は、golem-cli の `Golem.Cli.PdfReplace` が受け持つ。

同じモジュールの `pageTrimSizes` は、PDF のバイト列から、各ページの TrimBox の幅と高さを、Rotate と UserUnit を当てた pt で返す。
製本の指示の別紙に刷る PDF を、本文の仕上がりと比べるのに使う（[root ADR 0847](../adr/0847-order-flyleaves-and-inserted-sheets.md)）。

- 元の PDF のオブジェクトは番号を保ち、取り込んだオブジェクトは最大の番号の後に続ける。トレーラーから届かないオブジェクトの番号には `null` を書く。
- XMP のほかのストリームは、バイト列を変えずに写す。辞書では、`Length` を直接の値で書き、無いオブジェクトへの参照を `null` に替える。
- 印字できる ASCII のほかのバイトを含む文字列は、十六進数の文字列で書く。
- 元の PDF が暗号化されているとき、ページの木に問題があるとき、一つのページのオブジェクトがページの木に二度出るときは拒む。
- PDF/X-4 の違反は、同じものか、ページが同じでオブジェクトの番号だけが違うものを、元の PDF にもある違反とみなす。同じ違反は件数で比べ、元の PDF より増えた分を新しい違反とする。
- 検査で確かめられない箇所（`x4Unchecked`）は違反に数えない。ページ、規則、内容の同じものの件数を元の PDF と比べ、増えた分を `rdUnchecked` で返す。
- 元の PDF のカタログの `Perms` か、`AcroForm` の `SigFlags` の 1 ビットめか、`AcroForm` の `Fields` から届く署名フィールド（`FT` が `Sig`）の値から電子署名の有無を調べ、`rdSignatureInvalid` で返す。

### リソースの上限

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
- ページの `Contents` の配列で二回以上名指したストリームは、書き換え（DeviceRGB の置き換え）も一度だけ行い、出力にも一度だけ書く（[docs/adr/0051](../adr/0051-reuse-repeated-pdf-content-streams.md)）。そのストリームを内側の Form XObject（`BBox` は外側の Form と同じ、`Matrix` は単位行列、`Resources` はページのリソース）にし、外側の Form の `Resources` の `XObject` に `GolemC<番号>`（元のオブジェクトの番号）の名前で足し、外側の内容の名指しの位置に `/GolemC<番号> Do` を書く。内側の Form の `Resources` には `GolemC<番号>` を入れない。内側の Form はページごとに別のオブジェクトにする。
- 使い回すのは、次のすべてを満たすページだけである。ストリームを単独で読んだときの判定は、書き換えと同じ一度の走査で行う。
  - 配列のすべてのストリームが、未処理の被演算子なく、テキストオブジェクトの外で、組み立て中のパスなく終わり、対応する `BT` のない `ET` を持たない。
  - 二回以上名指したストリームが、`q` と `Q`、`BMC` または `BDC` と `EMC` の数をそろえ、途中で閉じる数が開く数を超えない。
  - 二回以上名指したストリームが、`q` と `Q` の外で、グラフィックスの状態とテキストの状態を変える演算子（`cm`、`w`、`J`、`j`、`M`、`d`、`ri`、`i`、`gs`、色の演算子、`W`、`W*`、`Tc`、`Tw`、`Tz`、`TL`、`Tf`、`Tr`、`Ts`、`"`）を使わない。
  - ページの `XObject` のリソースに、足す名前がまだない。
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

- 書き手の `withOrphans` は、関数を全域に保つために、孤立した葉を一つずつ `P` にして `Document` の子の最後に足す。golem は G07107 の検査の後でしか書き手を呼ばないので、golem の PDF にこの `P` が現れるのは、`golem build --force-print G07107` で検査を通したときだけである（[root ADR 0798](../adr/0798-write-pdfs-stopped-only-by-golems-own-checks.md)）。
- 木にあって描かない葉は、今のとおり書かない。
