# InDesign の PDF/X-4 を Acrobat のプリフライトで検証した結果

この文書は、InDesign 2027 が書き出した PDF を、Acrobat の組み込みのプリフライトで PDF/X-4 として検証した結果をまとめる。
対象の PDF と、それぞれが何を確かめるためのものかは、[InDesign の PDF/X-4 の調べ](pdf-x-4-indesign-decisions.md) にある。
ここでいう「癖」は、その文書が PDF/X-4 や PDF Reference との食い違いの候補として挙げた、InDesign の書き出しの性質を指す。

## 方法

検証には、Acrobat の「PDF 規格」ライブラリにある組み込みのプロファイルを使った。
PDF/X-4 は「PDF/X-4 への準拠を確認」（内部名 `P_6_VerifycompliancewithPDFX4`）、PDF/X-4p は「PDF/X-4p への準拠を確認」（内部名 `P_6_VerifycompliancewithPDFX4p`）である。
どちらのプロファイルもフィックスアップを持たない。

環境の版は次のとおりである。

| 項目 | 値 |
| --- | --- |
| Acrobat | 26.003.22110（`app.viewerVersion` は 26.0032211、Full） |
| Preflight プラグイン | 18.6.0 (276)、`Standards.kfp` の `pdfpreflight version="18.0"` |
| PDF/X-4 のプロファイル | 作成 2011-06-20、変更 2021-03-16、author は Acrobat DC |
| PDF/X-4p のプロファイル | 作成 2007-11-15、変更 2021-03-16、author は Acrobat DC |

解析は、AppleScript の `do script` から Acrobat の JavaScript を呼んで行った。
PDF を macOS の `open` で Acrobat に開かせ、`Preflight.getProfileByName` で上のプロファイルを取り、`doc.preflight(profile, true)` でフィックスアップを省いて全ページを解析した。
結果は `PreflightResult.report()` の XML で読み、文書は `closeDoc(true)` で保存せずに閉じた。
解析の前と後で、19 本の PDF の SHA-256 は一致した。

## 結果の一覧

PDF/X-4 のプロファイルでは、19 本のうち 13 本がエラー 0 件だった。
警告と情報は、どの PDF でも 0 件だった。
エラーの出た 6 本は次のとおりである。

| PDF | エラーの規則（該当数） |
| --- | --- |
| 3d-spot-names.pdf | 名前オブジェクトが 127 バイトを超える実装上の制限（文書で 1）、特色名が有効な UTF-8 文字列でない（1 ページ目で 1） |
| 3f-rgb-blend.pdf | 出力インテントが RGB でないのに、RGB が透明のブレンドカラースペースに使われている（1 ページ目で 3） |
| c-bitmap.pdf | PDF/X-4 のエントリが無いか正しくない（1）、XMP の Media Management スキーマに VersionID が無い（1） |
| d-arial-pua.pdf | 上の 2 規則（各 1）、文字が .notdef グリフを参照（1 ページ目で 1） |
| 4c-minion-many.pdf | 上の 3 規則（.notdef は 1 ページ目で 3） |
| probe2-fonts.pdf | 上の 3 規則（.notdef は 1 ページ目で 4） |

PDF/X-4p のプロファイルでは、19 本すべてがエラーになった。
どの PDF にも、PDF/X-4p のエントリの不備と、出力インテントの参照 ICC プロファイルに関する 3 規則（参照のエントリが無い、変換先プロファイルが埋め込まれている、参照の定義が正しくない）の計 4 件が出た。
残りのエラーは PDF/X-4 のプロファイルと同じ規則だった。
InDesign 2027 には PDF/X-4p の書き出しが無いので、この結果は予想どおりである。

## 癖ごとの判定

調べた癖のうち、Acrobat がエラーにしたのは、特色名の長さ、RGB のブレンドカラースペース、PDF/X-4 の宣言の欠落の三つである。

| 癖 | 判定 | Acrobat の報告 |
| --- | --- | --- |
| 3d-spot-names.pdf の obj 9 の Separation の名前（/ を含めて 201 バイト） | エラー | 127 バイトを超える名前を文書で 1 件 |
| 3d-spot-names.pdf の obj 11 の Separation の名前（Shift_JIS のバイト列、展開の後 101 バイト） | エラー | 特色名が有効な UTF-8 でない、1 件 |
| 3f-rgb-blend.pdf の obj 10 のページのグループの `/CS /DeviceRGB`（出力インテントは CMYK） | エラー | 上の RGB のブレンドの規則で 3 件 |
| 6a-jwc-tagged-layers.pdf の RegistryName `http://www.color.org` と、登録簿に無いと思われる（未確認）識別子 `Japan Web Coated (Ad)` | 通過 | 指摘なし |
| 3b-inline-graphic.pdf の obj 15 の ToUnicode（2 バイトのコード空間に 1 バイトの bfchar） | 通過 | 指摘なし |
| a-optima.pdf の cvt、prep、fpgm の無い TrueType | 通過 | 指摘なし |
| d-arial-pua.pdf と c-bitmap.pdf の PDF/X-4 の宣言の欠落 | エラー | PDF/X-4 のエントリの不備と、XMP の VersionID の欠落 |
| probe1-mixed.pdf のページの PieceInfo と、ページの LastModified の欠落 | 通過 | 指摘なし |

3d-spot-names.pdf の UTF-8 の指摘は、201 バイトの obj 9 ではなく obj 11 の名前に当たると読める。
obj 9 と obj 10 の名前は、`#` の展開の後に UTF-8 として正しく、obj 11 だけが正しくない。
ただし、レポートはオブジェクトの番号を返さないので、どの名前に当たったかは未確認である。
同じく、127 バイトの規則の 1 件は、展開の後に 127 バイトを超える名前が obj 9 だけであることから obj 9 と読めるが、これも未確認である。
obj 10 は展開の前が 201 バイト、展開の後が 101 バイトなので、Acrobat はこの規則で展開の後の長さを数えていると推測できる。

宣言を外した PDF では、宣言の欠落と一緒に XMP の VersionID の欠落も出た。
宣言を保った 13 本では VersionID の指摘が出ていないので、InDesign は宣言を外すときに VersionID も書かないと推測できる。
.notdef の指摘は、宣言を外した 4 本のうち c-bitmap.pdf を除く 3 本に出た。
これは、InDesign が .notdef を参照する PDF から宣言を外すという [E-02 の観察](pdf-x-4-indesign-decisions.md#e-02-notdef-の参照) と合う。
c-bitmap.pdf は .notdef の指摘なしで宣言を外されている。
[E-01](pdf-x-4-indesign-decisions.md#e-01-pdfx-4-の宣言を外す入力) によれば、この PDF ではビットマップのフォントが別のフォントに置き換わっており、宣言が外れた理由はこの置き換えと推測できるが、未確認である。
