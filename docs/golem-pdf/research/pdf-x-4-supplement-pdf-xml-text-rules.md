# PDF/X-4 が参照する PDF、メタデータ、文字規格の追加照合

ISO 15930-7:2010 の第 2 条は、PDF 1.6 第 5 版、指定日付の正誤表、Blend Modes Addendum、Adobe Supplement の第 3 節、2005 年 6 月の XMP、2004 年版の XML と RDF/XML、RFC 3629、版を指定しない ISO/IEC 10646 を参照する。
第 4 条は PDF Reference をこれらの修正を反映した文書として読むよう指定する。
次の表は原典で確かめた条件を一行ずつ要約したものであり、ファイルの適合条件、reader の振る舞い、勧告を区別する。
Adobe 正誤表の指定版は保存版の文書内改訂日と照合した。

| ID | 出典 | 条件と適用先 | 検証対象と方法 |
| --- | --- | --- | --- |
| P-01 | PDF 1.6 正誤表、表3.13 | trailer の ID の二文字列を直接オブジェクトとし、暗号化しないことを勧める補正。PDF/X-4 の暗号化禁止とも照合する。 | 元の trailer の字句、参照、暗号化状態を検査し、直接オブジェクトは勧告として表示する。 |
| P-02 | 同、95ページ | AES 暗号化時のパディングを PKCS #5 に従う形式に補正する。 | PDF/X-4 は暗号化を禁止するため、暗号化があればその禁止を報告し、AES の復号規則を別の合否条件にしない。 |
| P-03 | 同、95ページ Algorithm 3.1 | AES の暗号化キーに指定の4バイトを付加する。 | PDF/X-4 の暗号化禁止を先に適用する。 |
| P-04 | 同、132ページ | 2文字の言語、国コードの「文字」は Unicode 符号位置ではなく ASCII のバイトを意味する。 | 該当する PDF の言語、国コードを使う場合はバイト数と値を確認する。 |
| P-05 | 同、699ページ | PKCS#1 と PKCS#7 のどちらを勧めるかという署名の説明を補正する。 | reader／writer 向けの勧告であり、これ単独をファイル違反としない。 |
| P-06 | 同、1062ページ | 参照文献に RFC 2898 を追加する。 | P-02 の AES 定義に適用するが、独立のファイル条件はない。 |
| B-01 | Blend Modes Addendum、7.2.4、表7.1 | 分離可能な blend mode の名前と色成分ごとの式を定義し、特色への合成にはこの種類だけを用いる。 | BM の名前、色空間、特色の組合せを判定し、外観再現の検証時に式を使う。 |
| B-02 | 同、表7.2 | 非分離 mode は合成色空間の複数成分を合わせて扱う。 | Hue、Saturation、Color、Luminosity と合成色空間の適用を検証する。 |
| S-01 | Adobe Supplement ExtensionLevel 5 第3.1節 | ColorDodge の背景値0、前景値1で結果を0とし、ColorBurn の背景値1、前景値0で結果を1とする。 | 出力の外観を比較する場合だけ両境界値を含める。BM 名のファイル側許容値はこの式では増えない。 |
| S-02 | 同第3.2節 | Portable Collection の D が有効な文字列でも EmbeddedFiles に一致しない場合の初期表示を reader に定める。 | reader 適合の欄に置き、PDF/X-4 ファイルの独立した違反として数えない。 |
| S-03 | 同第3.3節 | Rich Text String の XHTML に a と href を追加し、名前付きアンカーには対応しない。 | PDF 1.6 のリッチテキスト適合とアクション禁止を別に照合する。 |
| S-04 | 同第3.4節 | XFA 3.0 の参照を勧める。 | PDF/X-4 では XFA 自体が禁止されるため、この勧告を合否条件にしない。 |
| X-01 | XMP 2005、3章 | RDF の省略形を含めてプロパティを構文解析する。x:xmpmeta は省略できるが rdf:RDF とトップレベルの rdf:Description は必要。 | 要求する XMP プロパティを構文形に依存せず照合する。 |
| X-02 | 同、3章 RDF Issues | rdf:parseType=Literal とトップレベルの型付きノードは XMP が扱わず、全 rdf:Description は同じ rdf:about 値を持つ。 | RDF としての妥当性に加え、XMP の制限を調べる。 |
| X-03 | 同、3章 Packet Header | xpacket の begin と id は必須でこの順に置き、指定の id 値を使う。属性間のスペース数と begin が示す符号化を照合する。 | 元のメタデータストリームを、修復や正規化の前に検査する。 |
| X-04 | 同、3章 Packet Trailer | end 属性は先頭で必須、値は r か w。パディングは XML として使える空白とする。 | xpacket の終端と長さを元バイトから検査する。 |
| X-05 | 同、5章 PDF | PDF の XMP は Metadata stream に入れ、UTF-8 で符号化する。増分保存では現行カタログが指すパケットを選ぶ。 | Type／Subtype と現行版の参照、UTF-8 復号を調べる。 |
| M-01 | XML 1.0 第3版、2.1 | XMP パケットの XML は整形式であり、参照する実体も整形式を満たす。 | 指定版に従う XML parser で元の XMP を読む。 |
| M-02 | 同、2.2 | XML の文字範囲は U+0009、U+000A、U+000D と指定範囲に限る。 | 文字参照を展開した後の文字を含めて検査する。 |
| M-03 | 同、3章、4章 | 要素、属性の構文と一意性、実体参照、文字参照、宣言された符号化を検査する。 | 名前空間と RDF へ渡す前に XML の致命的な整形式エラーを検出する。 |
| R-01 | RDF/XML 2004、7.2 | RDF/XML の nodeElement と propertyElt は定義された文法の各形を許す。 | XML 情報集合から RDF/XML 文法とトリプルへの写像を検証する。 |
| R-02 | 同、7.2 | 撤回された rdf:aboutEach、rdf:aboutEachPrefix、rdf:bagID は RDF/XML 文法上の名前として使えない。 | XML として読めても RDF/XML の文法で拒む。XMP の追加制限とも照合する。 |
| U-01 | RFC 3629、3、4節 | UTF-8 は U+0000–U+10FFFF の一意な1–4バイト形式である。過長形式、サロゲート、5バイト以上を拒む。 | PDF 名を #xx 展開後にバイト列で検証する。 |
| U-02 | ISO/IEC 10646、版指定なし | RFC 3629 と XML 1.0 が参照する符号位置の体系と文字範囲を確かめる。2026年12月6日現在の公刊版は2020年版と追補1:2023、追補2:2025である。 | 台帳の版を固定し、収録される符号位置の版差を照合する。第7版 DIS は正式版として扱わない。 |

## 原典と未確定の版

PDF 1.6 正誤表の指定版は 2005 年 8 月 31 日である。
Internet Archive の [2005 年 12 月 5 日保存版](https://web.archive.org/web/20051205022119id_/http://partners.adobe.com/public/developer/en/pdf/PDF16Errata.pdf) は原文冒頭に最終更新日を 2005 年 8 月 31 日と明記する。
[Adobe の旧配布 URL の CDX 記録](https://web.archive.org/cdx/search/cdx?url=partners.adobe.com/public/developer/en/pdf/PDF16Errata.pdf&output=json&from=2005&to=2005) は 2005 年内の保存を 4 件返す。
表 P-01〜P-06 はこの指定版の 6 修正点である。
[2006 年 10 月 4 日改訂版](https://printtechnologies.org/standards/files/pdf-reference-1.6-errata.pdf) だけにある注釈、フォントなどの補正はこの台帳の規範的条件から除外する。
[PDF 1.6 第5版](https://opensource.adobe.com/dc-acrobat-sdk-docs/pdfstandards/pdfreference1.6.pdf)、[Blend Modes Addendum](https://printtechnologies.org/standards/files/pdf-reference-1.6-addendum-blend-modes.pdf)、[Adobe Supplement ExtensionLevel 5](https://www.adobe.com/content/dam/cc1/en/devnet/pdf/pdfs/adobe_supplement_iso32000_1.pdf)、[XMP 2005年6月](https://printtechnologies.org/standards/files/xmp-specification-jun05.pdf)、[XML 1.0 第3版](https://www.w3.org/TR/2004/REC-xml-20040204/)、[RDF/XML 2004年版](https://www.w3.org/TR/2004/REC-rdf-syntax-grammar-20040210/)、[RFC 3629](https://www.rfc-editor.org/rfc/rfc3629) を確認した。
ISO/IEC 10646 は ISO 公式の [2020年版](https://www.iso.org/standard/76835.html) と [第7版 DIS](https://www.iso.org/standard/89864.html) の状態を確認した。
2020 年版と 2023、2025 年の追補が公刊され、第 7 版は DIS の審議段階にある。
XML 1.0 第 3 版の生成規則と整形式、妥当性の制約、RDF/XML 2004 第 7 節の生成規則は [個別行の台帳](../x4-ledger/supplement-xml-rdf-grammar.tsv) に識別子と参照先を展開した。
これらは自動抽出とアンカー照合を終えた候補であり、各規則の本文から検査条件への展開は未完である。
XMP 2005 第 3 章の [Storage Model の条件18件](../x4-ledger/supplement-xmp-storage.tsv) と第 4 章の [Property Value Types 37型](../x4-ledger/supplement-xmp-types.tsv) も個別行にまとめた。
さらに、[schema プロパティと型の結合台帳](../x4-ledger/supplement-xmp-property-type-joins.tsv) は原典から抽出した 285 プロパティに、ISO 15930-7 が要求する 3 プロパティを補って 288 行とした。
うち 285 行は型を結合でき、Font 構造で使う String 型の 3 行は 37 型の定義に結び付かなかった。
名前空間 URI は 280 行で原典または ISO 表 2 から特定でき、Font 構造の 8 行は XMP 2005 の URI 表記に欠けたスラッシュをどう扱うか未確定である。
ISO 第 6.10.1 節の接頭辞は文字列だけでなく、表 2 の名前空間 URI を解決して照合する。
型の行は、その型を使うプロパティがある場合の候補であり、schema プロパティ抽出の完全性と条件付きフィールドの全件精読は未完である。
PDF Reference 全章も未精読であり、この表だけで完全適合の規則閉包は成立しない。
