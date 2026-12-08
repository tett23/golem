# PDF/X-4 の規範参照台帳

ISO 15930-7:2010 の第 2 条と第 4 条が指す文書を、[ISO 本文の条項別調査](2026-12-06-pdf-x-4-complete-conformance-gaps.md) に結び付ける。
調査対象の実装は main の `d50e9fc5409158c03250b9a06031e4787ef2414d` である。
この台帳の規則と保留項目を [golem-pdf ADR 0017](../adr/0017-determine-complete-pdf-x-4-file-conformance.md) に反映する。

## 個別項目

| 対象 | 台帳 | 確認した単位 |
| --- | --- | --- |
| Adobe PDF Reference 第 5 版 | [辞書キー TSV](../x4-ledger/pdf16-dictionary-keys.tsv) | 245 表の 1,280 行。表番号、PDF 内ページ、印刷ページ、キー、型のラベル、必須性のラベル、記載がある場合の PDF 版。 |
| ISO 本文の個別条件 | [検査条件 TSV](../x4-ledger/iso-file-rules.tsv) | 111 条件。適用条件、合格条件、失敗例を記し、ファイル要件と解釈、外部証拠を区別した。 |
| Adobe PDF Reference の辞書キーの型と必須性 | [表のラベルから導出した条件 TSV](../x4-ledger/pdf16-key-predicates.tsv) | 型の条件 1,250 行と存在条件 299 行。本文の例外を確認したものとは区別した。 |
| Adobe PDF Reference と ISO の文脈付き条件 | [個別の判定規則 TSV](../x4-ledger/pdf16-context-rules.tsv) | 217 条件。PDF の Info と XMP の対応、分版、レイヤー、透明、画像、フォント、権限、アウトライン、ページやキーのツリーを適用条件と失敗例付きで記録した。 |
| Adobe PDF Reference 第 5 版の本文と別形式の表 | [規則 TSV](../x4-ledger/pdf16-confirmed-rules.tsv) | 123 項目。PDF の字句、xref、フォント、インライン画像、ソフトマスク、表 C.1、線形化のヒント表など。 |
| PDF Reference のファイル構造と文書構造 | [本文の判定規則 TSV](../x4-ledger/pdf16-syntax-predicates.tsv) | 82 条件。ファイルとページの構造、Form とカタログの PieceInfo、記事のビーズ連結、線形化時の条件、ページ境界のガイドと印刷マークを含む。適用条件、合否の境界、印刷ページ、既存規則との対応を記した。 |
| PDF Reference のパスと色空間 | [グラフィックスの判定規則 TSV](../x4-ledger/pdf16-graphics-predicates.tsv) | §4.4〜§4.6 の 28 条件。パスの遷移、クリップ、色空間、パターンについて、PDF/X-4 固有の上書きと合わせて記した。 |
| PDF Reference の画像、フォームとフォントの辞書 | [辞書キーの本文と表の判定規則 TSV](../x4-ledger/pdf16-dictionary-predicates.tsv) | 値域、既定値、参照先、条件付き必須性、復号結果との照合を 46 条件に分けた。 |
| PDF Reference の関数とシェーディング | [関数とシェーディングの判定規則 TSV](../x4-ledger/pdf16-function-shading-predicates.tsv) | §3.9 と §4.6.3 の 44 条件。関数の引数と配列、色空間、ストリームのフィールドを照合した。 |
| PDF Reference の演算子 | [演算子の判定規則 TSV](../x4-ledger/pdf16-operator-predicates.tsv) | 表 A.1 の全 73 演算子を個数と型に結び付け、本文から状態とオペランドの 33 条件を照合した。 |
| JBIG2、JPEG 2000、JPEG の復号状態 | [T.88 と T.800 の状態遷移 TSV](../x4-ledger/codec-state-predicates.tsv)、[T.81 の状態遷移 TSV](../x4-ledger/codec-t81-state-predicates.tsv) | 各状態の遷移条件 35 件と、T.81 の算術符号化、階層復号、フィルターの適用範囲の 28 件。 |
| 算術復号の確率状態表 | [MQ の遷移 TSV](../x4-ledger/codec-mq-transitions.tsv)、[JPEG QM の遷移 TSV](../x4-ledger/codec-jpeg-qm-transitions.tsv) | T.88 と T.800 に共通する 47 状態、T.81 の 113 状態。状態ごとの Qe、次状態と反転の有無を照合した。 |
| JPX の初版に残る食い違いと参照先 | [解釈の境界 TSV](pdf-x-4-jpx-edition-ambiguities.tsv)、[署名 TSV](../x4-ledger/jpx-signature-predicates.tsv)、[BiM TSV](../x4-ledger/jpx-bim-predicates.tsv) | 6 行の食い違いを 28 行に分け、署名の 9 条件と BiM の 91 条件を記した。[保留行の診断の境界](pdf-x-4-jpx-edition-followup.tsv) は 8 行を 36 のケースに分け、独立に判定できる部分と不足する根拠を示す。[BiM の訂正票](pdf-x-4-jpx-binary-filter-and-corrigenda.md) は両訂正票の本文を照合し、初回更新のコードを確定した。リストの項目数の式は両訂正票とも変更していない。 |
| Adobe PDF Reference 第 5 版の本文の照合候補 | [出典位置 TSV](pdf-x-4-pdf16-prose-locations.tsv) | 1,514 箇所。第 3 章から附属書 I の範囲で必須、禁止、適用条件、既定値に関係する語句の出現位置を記録した。 |
| 埋め込みフォントと CMap | [形式の判定規則 TSV](../x4-ledger/embedded-font-format-rules.tsv) | PDF Reference §§5.5.1、5.8 と Adobe の形式仕様の 48 条件。埋め込み辞書とフォント形式の対応、フォントストリーム、必須の sfnt テーブル、CFF と CMap の内部条件を記した。[Type 2 Charstring](../x4-ledger/type2-charstring-rules.tsv) は 71 条件。[sfnt の構造](../x4-ledger/sfnt-font-predicates.tsv) は 24 条件。[Type 1 の内部](../x4-ledger/type1-font-predicates.tsv) は 52 条件。[Type 1 の拡張ヒント](../x4-ledger/type1-hint-predicates.tsv) は 27 条件。[Type 1 のプログラム構造](../x4-ledger/type1-program-predicates.tsv) は 30 条件。[Flex のデバイス座標](../x4-ledger/type1-flex-device-predicates.tsv) は 21 条件。[Type 1 の標準例の PostScript](../x4-ledger/type1-postscript-predicates.tsv) は 32 条件。[合成と解像度別分岐の PostScript](../x4-ledger/type1-postscript-branch-predicates.tsv) は 29 条件。[CMap と ToUnicode](../x4-ledger/cmap-mapping-predicates.tsv) は 70 条件。[定義済み CMap の名前](../x4-ledger/predefined-cmap-names.tsv) は 61 件。[定義済み CMap の旧版比較](pdf-x-4-predefined-cmap-archive-comparison.tsv) は 59 件。[Supplement の追加照合](pdf-x-4-predefined-cmap-supplement-evidence.tsv) は 6 名の 14 資料。[上位バイトが異なる範囲の比較](../x4-ledger/cmap-cross-byte-ranges.tsv) は 13 例。 |
| PDF Association の公開モデル | [照合候補 TSV](pdf-x-4-pdf16-model-crosscheck.tsv) | PDF 1.6 用モデルの 426 オブジェクトに対応する 2,841 項目。キー名が一致する Adobe の表番号を照合候補として載せた。 |
| PDF Reference の透明描画 | [透明描画の判定規則 TSV](../x4-ledger/pdf16-transparency-predicates.tsv) | ソフトマスク、透明グループ、パターン、スポット色、オーバープリントで使う描画条件 50 件。 |
| PDF Reference の注釈と外観 | [注釈の判定規則 TSV](../x4-ledger/pdf16-annotation-predicates.tsv) | 表 8.16 の 25 サブタイプと、辞書の型、外観ストリーム、描画と印刷、ISO の注釈矩形の 162 条件。 |
| PDF の画像フィルターの復号 | [フィルターの復号規則 TSV](../x4-ledger/pdf16-filter-decode-predicates.tsv) | Flate と predictor、RunLength、Fax の行とデータの境界などの 27 条件。 |
| CCITT Fax と JBIG2 の MMR | [Fax の復号規則 TSV](../x4-ledger/codec-fax-predicates.tsv) | Group 3 と Group 4 の行の変化点、同期と終端、JBIG2 内の MMR の境界を含む 26 条件。[符号語の判定規則 TSV](../x4-ledger/codec-fax-codewords.tsv) は両規格で一致するラン長の 195 件と非圧縮モードの 18 件。 |
| JPEG 2000 の画像再構成 | [T.800 の逆変換 TSV](../x4-ledger/codec-jp2-reconstruction-predicates.tsv) | 逆変換のバンド配置、延長とフィルター、色成分の再構成の 29 条件と、長さ一つの逆変換の版差 1 件。 |
| ICC | [版別のタグと規則](pdf-x-4-icc-versioned-tag-ledger.md) | ICC.1:1998-09、2001-12、2003-09、ISO 15076-1:2005 に相当する ICC v4.2。公開タグ 168 行と公開型 107 行のほか、ヘッダーとプロファイルクラスの要件を記録した。[v4.2 の型の内部](pdf-x-4-icc-v42-type-fields.md) は 98 条件。[旧版の型](pdf-x-4-icc-legacy-type-fields.md) は未展開だった 67 版別型の上位フィールドを 149 行に分けた。[可変長データ](pdf-x-4-icc-versioned-tag-ledger.md) は v4.2 と旧版の上位規則を合計 41 条件に整理した。[旧版の可変長型の詳細](pdf-x-4-icc-legacy-variable-differences.md) では、表示名のバイト境界、応答曲線と装置設定の内側を個別に照合した。 |
| JPEG、JBIG2、JPX と PDF のフィルター | [画像の符号化規則](pdf-x-4-codec-requirements.md) | 92 の規則項目。JPEG と JBIG2 の [コード値とヘッダーフィールド](../x4-ledger/codec-t81-t88-fields.tsv) も 381 行に展開した。JPX は [30 個のボックス型](../x4-ledger/codec-jpx-boxes.tsv) を FourCC ごとに記録した。[ボックス内のフィールド](../x4-ledger/codec-t801-box-fields.tsv) は 91 行で、当初の保留 16 行を原典と再照合し、8 行のボックス規則を確定した。[IPR](../x4-ledger/jpx-ipr-predicates.tsv) の 31 条件に定義の食い違いも記した。[バイナリフィルターと訂正票](pdf-x-4-jpx-binary-filter-and-corrigenda.md) には、GZIP と DEFLATE の 20 条件、DES の 14 条件と後発の訂正を記した。[符号化と復号の規則 TSV](../x4-ledger/codec-decode-rules.tsv) は 68 条件。[復号の境界と状態遷移](../x4-ledger/codec-decode-boundaries.tsv) は 105 条件。 |
| Adobe の補遺、XMP、XML、RDF/XML、UTF-8、UCS | [補遺とテキスト形式の規則](pdf-x-4-supplement-pdf-xml-text-rules.md) | 参照した版と、版を確定できない条件を区別した。[XML と RDF/XML の構文台帳](../x4-ledger/supplement-xml-rdf-grammar.tsv) は 156 項目。[整形式と RDF/XML の具体条件](../x4-ledger/supplement-xml-rdf-predicates.tsv) は 18 件。[XMP のスキーマ表](../x4-ledger/supplement-xmp-properties.tsv) は 285 行。[格納モデルの条件](../x4-ledger/supplement-xmp-storage.tsv) は 18 件、[プロパティ型](../x4-ledger/supplement-xmp-types.tsv) は 37 型。[プロパティと型の照合](../x4-ledger/supplement-xmp-property-type-joins.tsv) は ISO の補完行を含めて 288 行。 |

## PDF Reference の辞書キー TSV の読み方

`PDF16-T<表番号>-<キー>` が行の識別子である。
同じ名前でも表が違えば別の条件として扱う。
`*colorant`、`*application-name`、`*opi-version`、`*stream-entries` は、名前が固定されない項目を表す。
`AdobeTypeLabel` と `AdobePresenceLabel` は表頭と説明の冒頭から読み取れる型と必須性のラベルを記す。
`conditional` は、後続の本文と規範参照から適用条件を確認する必要がある。
`see-source` はラベルを抽出していない項目を示す。
`source-located` は原典の行を特定できたことを示し、本文の条件の確認や実装済みの判定には使わない。

`ArlingtonMappedObject` は表が対応するオブジェクトが特定できた場合にだけ記す。
`ArlingtonObjectsByKey` は、同名のキーを含む公開モデル上のオブジェクトの候補数である。
公開モデルは後年の ISO 32000 の記述と正誤表も使って作られているため、PDF/X-4 の根拠には Adobe PDF Reference と ISO 15930-7 が指定した修正を使う。
たとえば、PDF Reference 表 10.50 の `DestOutputProfile` の一般条件には、ISO 15930-7:2010 の 6.4.2.1 による PDF/X-4 固有の必須条件が加わる。

PDF Reference は Adobe が公開する 1,236 ページの PDF を `pdftotext -layout` で抽出して確認した。
取得ファイルの SHA-256 は `8ade80bb8bcc4f5aece6bb4c55ef76e583d21d564102d58a4021432949c95847` である。
表の `KEY`、`TYPE`、`VALUE` または `DESCRIPTION` の列に基づき、継続ページにある行も取り出した。
列の異なる表 4.43、4.44、5.23、7.11、F.2 の対象は、本文と表を読んで規則 TSV に記した。
型の欄で次の行に続く選択肢を調べ、CIDToGIDMap、Shading、Mask、Default、D、K、Width、Height、LineHeight、SI、R の 11 件を修正した。
必須と抽出した項目を表に照合し、PDF 1.0 に限る Name の 4 件、Tagged PDF に限る Type 3 の FontDescriptor、変換方式や版に依存する DigestValue の判定条件を修正した。
同じページに同名キーがある場合は表の見出しを境界とする。
アウトラインは、表 8.3〜8.5 の参照とフラグを検査し、付録 G の例 G.5 と G.6 に従って Count を表示状態から照合する。
ページツリーは、子の参照と親の対応、葉の数、継承を照合する。
線形化の宣言がある場合は、各ページに適用される属性の明示も検査する。
名前ツリーと数値ツリーの Limits は、子孫に記録された実際のキーから算出する。
PageLabels では数値ツリーに加え、ページ 0 に始まる範囲と、範囲ごとの表記を照合する。
ページの VP は表 3.27 の型欄では辞書だが、同じ表の説明欄と §8.8 の指示が一致する配列を判定規則に採用した。
測定辞書は、表 8.106〜8.108 の型、縮尺、単位換算と、手順 8.2 の表示処理を照合した。
CYX の欠落で算出できない測定の種類と、表示の丸め方を本文から確定できない場合を個別に記した。
表 5.14 の CIDToGIDMap はストリームと名前の両方を認める。
表 5.14 は省略時の既定値を Identity とし、409 ページの本文は埋め込み TrueType の CIDFontType2 にキーを要求する。
表の既定値によるグリフの解決と、本文の存在条件を [文脈付き規則](../x4-ledger/pdf16-context-rules.tsv) で分けた。
指定された 2005 年 8 月 31 日版の正誤表には、この記述差を解消する項目がない。
出典位置 TSV の行番号は、文書をレイアウト付きで抽出した後のページ内の行番号である。
位置の抽出には条件の意味や PDF/X-4 に対する適用判定を含めていない。
照合候補には、公開モデルのコミット `cdc485e4238c55bbd6204f6fda31997245d54b71` の `tsv/1.6` を使用した。

## 画像の復号条件の読み方

[復号の境界と状態遷移](../x4-ledger/codec-decode-boundaries.tsv) は T.81、T.88、T.800 と T.801 の条件を一行ずつ記す。
`stream` は符号化データの条件、`decoder` は検査器が中間結果を求める手順、`evidence` は元画像などとの照合が必要な主張を表す。
`decoder` の失敗例はその手順を誤った実装の例である。
元データを入手できない場合は、`evidence` の規則を未判定として残す。
T.801 (08/2002) の第 2 節が参照する T.800 (2002) は、[ITU の 2002 年 8 月版](https://www.itu.int/rec/dologin_pub.asp?id=T-REC-T.800-200208-S%21%21PDF-E&lang=e&type=items) から確認した。
参照した T.800 の PDF の SHA-256 は `f6623d00cc7451c339db45dfcce3dd5d2524490e45e01f42e1eb5221cb4abf28` である。

## XMP のスキーマ表

[XMP 2005 年 6 月版](https://printtechnologies.org/standards/files/xmp-specification-jun05.pdf) を `pdftotext -layout` で読み、スキーマ表にある名前空間付きのプロパティ、型のラベル、カテゴリと掲載ページを抜き出した。
取得ファイルの SHA-256 は `6b37c443a46786488428fbf5fa4d0c4201a328670b3f98d4a5d9a07a4cff4fa0` である。
`source-located` は掲載位置の確認を表す。
プロパティの必須性、名前空間の別表記、型の値域、構造体フィールドの全件を確認したという意味ではない。

## 調査が閉じていない範囲

辞書キー TSV では、キーごとの本文の値域、既定値、他のキーに依存する条件、修正指示のすべてを個別の判定規則に展開できていない。
照合候補 TSV にはキーの同名一致も含むため、表への対応づけが確定していない項目がある。
PDF の演算子と辞書の本文で規定される動作にも、出典を押さえた段階の条件がある。
埋め込みフォントの Type 1、CFF、TrueType、OpenType では、PDF Reference §5.8 が各フォントプログラムの形式を別の参照文書で定義している。
CFF と CMap は [Adobe の形式仕様](https://adobe-type-tools.github.io/font-tech-notes/) から確認した条件を追加した。
フォントストリームのセグメント境界、必須テーブル、CFF の charset、Charstring と Private DICT の一部は判定規則にした。
[Adobe Technical Note 5177](https://adobe-type-tools.github.io/font-tech-notes/pdfs/5177.Type2.pdf) は、数値符号、演算子、ヒント、引数の境界、PDF 用の互換構文を照合した。
[OpenType 1.4](https://learn.microsoft.com/en-us/typography/opentype/otspec140/) のディレクトリ、輪郭と横方向メトリクスは、[Apple の TrueType マニュアル](https://developer.apple.com/fonts/TrueType-Reference-Manual/RM06/Chap6.html) と適用先を区別した。
[Adobe Type 1 Font Format](https://adobe-type-tools.github.io/font-tech-notes/pdfs/T1_SPEC.pdf) と [補遺 TN5015](https://adobe-type-tools.github.io/font-tech-notes/pdfs/5015.Type1_Supp.pdf) から、Type 1 の復号、数値符号、標準の演算子と辞書の一部を照合した。
Type 1 の拡張ヒントでは Flex の点列と高さ、ヒント置換の呼び出し、Counter Control のデータの順序とステムの復元を照合した。
PDF Reference §5.5.1 では、MMType1 に埋め込む実体は選択した軸座標を反映した通常の Type 1 と定める。
Type 1 のプログラム構造では、合成フォントに内包する基本フォント、ハイブリッドフォントの解像度別の辞書、トークンと辞書の境界、Multiple Master の元プログラムを示す辞書と補間処理を照合した。
合成フォントのキャッシュ条件は原典内の比較対象が明確になるまで、結果に影響する場合に判定不能とする。
[PostScript Language Reference 第3版](https://www.adobe.com/jp/print/postscript/pdfs/PLRM.pdf#page=338) の表 5.2〜5.4 と Type 1 の本文から、FontMatrix、FontBBox、Encoding と CharStrings の型を照合した。
Flex のデバイス座標では、TN5015 付録 B の点の選択、ピクセルへの補正、直線と曲線の最終判定を照合した。
Type 1 の標準プログラムの例 1 と例 2 について、PLRM 第 3 版で辞書の構築、符号化、入力の切り替え、RD、ND、NP の効果を照合した。
合成フォントとハイブリッドフォントの分岐から、フォントの検索、辞書の複製、VM の復元、解像度の取得と比較の条件を照合した。
Type 1 では、標準例や特殊形式の手続きから到達するほかの演算子と任意の PostScript 手続きの評価、出力環境に固有の組み込み Flex の処理が残る。
埋め込み CMap では、PDF Reference §§5.6.4、5.9.2 と [Adobe TN5014](https://adobe-type-tools.github.io/font-tech-notes/pdfs/5014.CIDFont_Spec.pdf) から、コード境界、継承、通常の CID と代替 CID、ToUnicode の出力を照合した。
TN5014 §7.4 の usecmap には例 14 と逆の優先順位が書かれている。
PDF の UseCMap には、表 5.17 の差分指定と例 14 に従い、派生側のマッピングを選ぶ。
Adobe が公開する Ext-RKSJ-H 11.006 と Ext-RKSJ-V 12.005 では、コード 8141 の CID は基底で 634、派生で 7887 になる。
[Ext-RKSJ-H](https://raw.githubusercontent.com/adobe-type-tools/cmap-resources/master/Adobe-Japan1-7/CMap/Ext-RKSJ-H) と [Ext-RKSJ-V](https://raw.githubusercontent.com/adobe-type-tools/cmap-resources/master/Adobe-Japan1-7/CMap/Ext-RKSJ-V) の範囲定義から計算した。
[Adobe TN5411](https://www.audentia-gestion.fr/ADOBE/5411.ToUnicode.pdf) の CID を入力とする変換資料の条件と、PDF に埋め込む ToUnicode の条件を区別した。
上位バイトが異なる範囲について、TN5014 §5 は多次元の入力域を許すが、端点から個々の CID を求める順序は定義していない。
[Adobe TN5099](https://www.adobe.com/content/dam/acom/en/devnet/font/pdfs/5099.CMapResources.pdf) では、Identity のマッピングも上位バイトが同じ 256 コード以下の範囲に分けている。
TN5014 付録 B.4 で末尾だけの変化を求める条件は ATM-J 3.5 の互換性に対して記載されている。
[Ghostscript のソース](https://raw.githubusercontent.com/ArtifexSoftware/ghostpdl/master/base/gsfcmap1.c) では末尾が最も速く変わる直積の順位を使い、[MuPDF のソース](https://raw.githubusercontent.com/ArtifexSoftware/mupdf/master/source/pdf/pdf-cmap.c) では整数値と下端の差を使う。
[PDF Association の課題 838](https://github.com/pdf-association/pdf-issues/issues/838) では、後版に対する明文化の提案が未解決である。
両方の解釈で一致する条件と、解釈で合否が変わる条件を [13 例の比較表](../x4-ledger/cmap-cross-byte-ranges.tsv) に記した。
CMap の継承では、辞書だけの UseCMap、派生側にマッピング行を持たない形式、書字方向、参照の循環を区別した。
TN5014 の usecmap にある 5 レベルの上限は、最外側を含めるかと、PDF の辞書だけで継承する場合にも適用するかが明記されていない。
PDF Reference の 424〜425 ページでは、通常のグリフが欠けたときの代替 CID、CID 0、無効なコードからの回復時の消費バイト数をそれぞれ定める。
[Apple の TrueType 仕様](https://developer.apple.com/fonts/TrueType-Reference-Manual/RM06/Chap6loca.html) は、GID 0 の欠落グリフと、空白文字などの輪郭を持たないグリフを区別する。
ISO 15930-7:2010 の §6.5.2 はすべてのテキスト描画演算子を対象とする。
モード 3 専用のフォントに対する §6.5.1 の埋め込み例外は、§6.5.2 の欠落グリフの参照禁止に影響しない。
PDF Reference 第 5 版の例 5.16 は、ヘッダーコメントを持たない ToUnicode を示す。
空の codespace と文字列末尾の短いコードに対する代替描画、ToUnicode の名前と文字コレクション名の扱いは、[後版の課題 559](https://github.com/pdf-association/pdf-issues/issues/559) と [課題 780](https://github.com/pdf-association/pdf-issues/issues/780) でも未解決である。
[後版の正誤表](https://pdf-issues.pdfa.org/32000-2-2020/clause09.html#H9.10.3) は、ToUnicode の出力末尾バイトの上限と TN5411 の関係を補っている。
PDF Reference 第 5 版の表 5.15 にある定義済み CMap の全 61 名を、表 5.16 の PDF 1.2 から 1.5 の文字コレクションと照合した。
指定された 2005 年 8 月 31 日版の正誤表には、これらの表を変更する項目がない。
[Adobe の公開資料](https://github.com/adobe-type-tools/cmap-resources) のコミット `f5cf3bca7fdfeaceb77aa82847e974f2306c20b4` で、全 61 名の CMapName、書字方向、Supplement、既存の基底を照合した。
同名資料のうち 12 件は Supplement が表 5.16 の末尾の値と異なる。
公開資料の版と SHA-256 を併記し、2004 年当時の規範マッピングとしてそのまま扱わない。
[Adobe の改訂履歴](https://ccjktype.fonts.adobe.com/2012/05/cmap-resource-policies.html) では、UniJIS-UTF16-V の U+303B から CID 12107 への直接の対応を 2005 年 12 月に削除したと記録している。
照合した公開版では派生側にこのコードがなく、基底の UniJIS-UTF16-H が CID 12106 を返す。
Debian の旧ソースアーカイブは、Adobe の元の配布アーカイブを内包する。
[日本語 0+20040605](https://mirrors.aliyun.com/debian-archive/debian/pool/non-free/c/cmap-adobe-japan1/)、[簡体字 0+20030802](https://mirrors.aliyun.com/debian-archive/debian/pool/non-free/c/cmap-adobe-gb1/)、[繁体字 0+20040609](https://mirrors.aliyun.com/debian-archive/debian/pool/non-free/c/cmap-adobe-cns1/) と [韓国語 0+20020208](https://mirrors.aliyun.com/debian-archive/debian/pool/non-free/c/cmap-adobe-korea1/) から、表の 57 名を取り出した。
旧版比較には個別リソースの位置と SHA-256 を記し、継承を解決した CID と代替 CID の結果を公開版と照合した。
旧版 59 件のうち 53 件の Supplement が表 5.16 の末尾の値と一致した。
CID の対応に差がある資料は 13 件で、代替 CID の対応に差がある資料はなかった。
[Supplement の追加照合](pdf-x-4-predefined-cmap-supplement-evidence.tsv) は、旧版比較で宣言の数値が異なった 6 名について、基底を適用する前後の CID の上限と対応コード数を記す。
対応コード数と上限は通常の CID を対象とする。
[2004 年 7 月 27 日版の Xpdf の日本語資料](https://ftp.yz.yamagata-u.ac.jp/pub/linux/momonga/2/SOURCES/xpdf-japanese-2004-jul-27.tar.gz) から、表 5.16 と同じ Adobe-Japan1-5 の UniJIS-UTF16-H/V を確認した。
水平と垂直で各 13609 コードに対応し、CID の最大値は 20316 だった。
U+303B は水平が CID 12106、垂直が CID 12107 だった。
U+02C0 はこの旧版で CID 15897 に対応し、照合した Adobe-Japan1-6 の配布物では通常の CID への対応がなかった。
後者には、前者にないコードのうち Adobe-Japan1-5 の上限以内の CID に対応するコードも各 17 件あった。
[Adobe の文字コレクション表](https://github.com/adobe-type-tools/Adobe-Japan1#character-collection-supplements) の CID 上限で絞っても、後者から前者の対応は復元できない。
[Debian が保存する 2001 年の繁体字資料](https://mirrors.aliyun.com/debian-archive/debian/pool/non-free/c/cmap-adobe-cns1/) では、HKscs-B5-V は Adobe-CNS1-0 を宣言し、基底の HKscs-B5-H は Adobe-CNS1-3 を宣言する。
垂直の独自定義は CID 14098 までで、基底の適用後は CID 18845 までに対応する。
[Adobe の Supplement 3 と 4 の記録](https://github.com/adobe-type-tools/Adobe-CNS1#supplement-4adobe-cns1-4) のとおり、文字コード C8E0 は Supplement 3 の配布物では CID 732、Supplement 4 の配布物では CID 18846 に対応する。
[Adobe TN5094 §6.3](https://adobe-type-tools.github.io/font-tech-notes/pdfs/5094.CJK_CID.pdf#page=27) は、UniKS-UTF16-H/V を Adobe-Korea1-2 で加わった CMap として挙げる。
2002 年の Adobe-Korea1-2 のアーカイブと [2004 年の Xpdf の韓国語資料](https://ftp.yz.yamagata-u.ac.jp/pub/linux/momonga/2/SOURCES/xpdf-korean-2004-jul-27.tar.gz) に含まれる同名資料は、いずれも Adobe-Korea1-1 を宣言する。
両アーカイブで通常の CID と代替 CID の対応が一致し、CID の最大値は Supplement 1 の上限 18154 だった。
表 5.16 の値は対象版のコレクションを示す根拠に使い、個別のコードの対応は基底を適用した当時の資料で確かめる。
Identity-H と Identity-V の写像は PDF Reference が直接定義する。
繁体字の Debian アーカイブに収録されていない 2 名は、[2004 年 7 月 27 日版の Xpdf の繁体字資料](https://ftp.yz.yamagata-u.ac.jp/pub/linux/momonga/3/SOURCES/) から取得した。
ETenms-B5-H は後年の資料と CID の対応が一致する。
ETenms-B5-V は双方とも Adobe-CNS1-0 だが、10 コードの CID が異なる。
CMap では、対象版の全コードの対応表、継承の上限が作用する参照、Encoding のプログラムのヘッダーの扱い、描画回復に対する根拠が残る。
TrueType 命令と残りのテーブル、CFF の残る構造や操作も未展開である。
ICC の各タグ型の内部、画像の符号化処理、XMP と XML/RDF の規則の残りは、各台帳に記した。

ISO 15930-7:2010 が指定する PDF 1.6 の 2005 年 8 月 31 日版正誤表は、Adobe の旧配布 URL の保存版にある。
取得した PDF の SHA-256 は `fb9bbeabe10aca912f54c5e3e24d1d1217b0e9311a8b661d3a3338a9d5fdc9c1` である。
[指定版の六つの修正点](pdf-x-4-supplement-pdf-xml-text-rules.md) を台帳に入れ、2006 年版だけの補正は判定規則の根拠から外した。
ISO/IEC 10646 は版指定のない参照である。
調査時点の公開版は ISO/IEC 10646:2020 と Amd 1:2023 および Amd 2:2025 であり、第 7 版は公開規格に移行していない。
規格番号は特定したが、追加部分本文から規則を展開する調査は残る。

## 参考文献

- [Adobe PDF Reference 第 5 版](https://opensource.adobe.com/dc-acrobat-sdk-docs/pdfstandards/pdfreference1.6.pdf)
- [PDF Association Arlington PDF Model](https://github.com/pdf-association/arlington-pdf-model/tree/cdc485e4238c55bbd6204f6fda31997245d54b71/tsv/1.6)
- [Adobe PDF 1.6 正誤表、2005 年 8 月 31 日版の保存版](https://web.archive.org/web/20051205022119id_/http://partners.adobe.com/public/developer/en/pdf/PDF16Errata.pdf)
- [ISO/IEC 10646:2020 と追補](https://www.iso.org/standard/76835.html)
- [ISO/IEC 10646 第 7 版の状態](https://www.iso.org/standard/89864.html)
