# InDesign の PDF/X-4 の書き出しで未決の事項を決める

この文書は、`pdf-x-4-open-decisions.md` の 86 項目（D-001 から D-086）を、Adobe InDesign の振る舞いを正として決めた結果である。
決め方は、メンテナーが示した次の規則に従う。
PDF/X-4 の規格が明らかでない事柄は InDesign の振る舞いを正とし、それでも決まらない事柄は厳しい側を選ぶ。
この文書の決定は、ADR を書くための材料であり、どれもメンテナーの採否を待つ。

## 分類

各項目を三つに分けた。

- I: InDesign が PDF/X-4 として書き出す形、または InDesign が PDF/X-4 の宣言を外す入力で決まる項目。
- S: InDesign では決まらず、項目に挙がった選択肢のうち厳しい側を選んだ項目。
- M: Golem の検査器の設計や方針の問いで、ここでは決めずに「メンテナーの方針」とした項目。

I の項目では、InDesign が書く形は、その形を許す根拠になる。
しかし、InDesign が書かない形を禁じる根拠にはならない。
そこで、InDesign が書く形だけでは決まらない部分は、InDesign の書く形を通し、残りを厳しい側で決めた。
この組み合わせを使った項目には、決定の欄にその旨を書いた。

数は、I が 28 項目、S が 41 項目、M が 17 項目である。

## 実験の環境と方法

実験に使った InDesign は、Adobe InDesign 2027 の 22.0.0.104 である。
書き出した PDF の Producer は Adobe PDF Library 18.0 で、ヘッダーは `%PDF-1.6` である。
書き出しには、組み込みのプリセット `[PDF/X-4:2008 (日本)]` を使った。
このプリセットの値は、standardsCompliance が PDFX42010_STANDARD、互換性が Acrobat 7、出力インテントのプロファイルが Japan Color 2001 Coated である。

文書は ExtendScript で作り、osascript から InDesign に渡した。
スクリプトは `indesign-x4-fixtures/` の `.jsx` で、書き出した PDF も同じディレクトリに置いた。
PDF の中身は、zlib で Flate を展開する使い捨てのスクリプトで読んだ。
そのスクリプトはリポジトリに入れていない。
qpdf はこのマシンに無く、取得もしなかった。

一つの probe だけは、組み込みのプリセットを写した一時のプリセット `golem-x4-probe-tmp` を使った（`probe6-temp-preset.jsx`）。
このプリセットは、出力インテントを Japan Web Coated (Ad) に、タグ付きとレイヤーの書き出しを有効にしたもので、同じスクリプトの終わりで消した。
組み込みのプリセットと InDesign の環境設定は変えていない。
作った文書は、どれも保存せずに閉じた。

各 PDF は 400 KB 前後で、そのうち約 381 KB が出力インテントの ICC プロファイルの圧縮後のストリームである。
PDF/X-4 は出力インテントのプロファイルを必須とするので、この大きさはこれ以上小さくできない。

| PDF | 作ったスクリプト | 中身 |
| --- | --- | --- |
| probe1-mixed.pdf | probe1-mixed.jsx | Arial、Helvetica、Minion、小塚明朝、縦組み、特色、透明、グラデーション、メタデータ |
| probe2-fonts.pdf | probe2-fonts.jsx | ヒントの無い TrueType、記号の TrueType、ビットマップのフォント、私用領域の文字、縦組みのプロポーショナル |
| a-optima.pdf、b-wingdings.pdf、c-bitmap.pdf、d-arial-pua.pdf | bisect-single-feature.jsx | probe2 の機能を一つずつに分けた文書 |
| 3b から 3i | probe3-batch.jsx | インラインの図形、特色名の長さ、拡張の Minion、RGB の合成空間、メタデータの境界、混合インキ、特色が食い違う PDF の配置 |
| 4a、4b、4c | probe4-batch.jsx | 同じグリフを共有する文字、はみ出すクリップの入れ子、多くのグリフを使う Minion |
| 5-vertical-vorg.pdf | probe5-vertical-vorg.jsx | VORG が既定と違う全角の数字の縦組み |
| 6a-jwc-tagged-layers.pdf | probe6-temp-preset.jsx | 登録簿に無い出力条件、タグ付き、レイヤー |
| 7-operators.pdf | probe7-operators.jsx | 破線、水平比率、斜体 |

`probe3-batch.jsx` は 3c（クリップの入れ子）も書き出すが、InDesign がクリップを省いたので PDF は残していない。
クリップの入れ子の結果は 4b で見る。

## 観察

この節は、実験で見た事実を E の番号で並べる。
項目ごとの決定は、次の節でこの番号を引く。
オブジェクトの番号は、それぞれの PDF の中の番号である。

### E-01 PDF/X-4 の宣言を外す入力

InDesign は、条件を満たさない文書を PDF/X-4 のプリセットで書き出すとき、書き出しを止めずに宣言だけを外す。
宣言を外した PDF は、Info の GTS_PDFXVersion も、XMP の pdfxid の名前空間も持たない。
スクリプトからの書き出しでは警告の画面が出ないので、この宣言の有無が InDesign の拒否を見る唯一の手がかりである。

| PDF | 入力 | 宣言 |
| --- | --- | --- |
| a-optima.pdf | cvt、prep、fpgm の無い TrueType | あり |
| b-wingdings.pdf | 記号の TrueType | あり |
| c-bitmap.pdf | ビットマップのフォント（別のフォントに置き換わる） | なし |
| d-arial-pua.pdf | Arial に無い私用領域の文字 U+E000 | なし |
| e-vertical-vpal（残していない） | 縦組みのプロポーショナル | あり |
| probe2-fonts.pdf | 上の全部 | なし |
| 4c-minion-many.pdf | Minion に無い文字を含む 313 文字 | なし |

### E-02 .notdef の参照

フォントに無い私用領域の文字を、InDesign は代わりのフォント（小塚明朝）の CID 0 で描く。
probe2-fonts.pdf の obj 7 は、`<0000>Tj` と、`/Span<</ActualText<FEFFE001>>> BDC <0000>Tj EMC` を書く。
この PDF は E-01 のとおり PDF/X-4 の宣言を持たない。
一方で、probe1-mixed.pdf の Minion に無い「あ」は、小塚明朝の実在のグリフ（CID 0x034B）に置き換わり、宣言は残った。

### E-03 出力インテント

probe1-mixed.pdf の obj 1 の出力インテントは、`/Info(Japan Color 2001 Coated)/OutputConditionIdentifier(JC200103)/RegistryName(http://www.color.org)/S/GTS_PDFX` で、OutputCondition を持たない。
プロファイルの obj 11 の辞書は `/Filter/FlateDecode/Length 381584/N 4` だけで、Alternate を持たない。
プロファイルの見出しは、版が 0x02100000（2.1.0）、クラスが prtr、色空間が CMYK、PCS が Lab である。

登録簿に無い出力条件では、6a-jwc-tagged-layers.pdf の obj 1 が `/Info(Japan Web Coated \(Ad\))/OutputConditionIdentifier(Japan Web Coated \(Ad\))/RegistryName(http://www.color.org)` を書く。
InDesign は、識別子にプロファイルの名前を使い、Custom という語を使わない。
ICC のプロファイルの版は、こちらも 2.1.0 である。

### E-04 TrueType の埋め込み

ヒントの表を持つ Arial のサブセット（probe1-mixed.pdf の obj 34）は、cvt、prep、fpgm を保つ。
ヒントの表を持たない Optima のサブセット（a-optima.pdf、probe2-fonts.pdf の obj 34）は、cvt、prep、fpgm を持たない。
InDesign は、元のフォントに無いヒントの表を足さない。
FontFile2 は Length1 を持ち、probe1-mixed.pdf の obj 34 の Length1 43506 は展開後の長さと一致した。

記号でない TrueType は、単純フォントの `/Subtype/TrueType`、`/Encoding/WinAnsiEncoding`、記述子の `/Flags 32` で書かれる。
記号の TrueType の Wingdings は、`/Subtype/Type0` と `/Encoding/Identity-H` の下の CIDFontType2（probe2-fonts.pdf の obj 36）になり、`/CIDToGIDMap/Identity` と記述子の `/Flags 4`（obj 38）を持つ。
この埋め込みのプログラム（obj 40）は cmap の表を持たない。
InDesign が記号の単純な TrueType を書いた例は、実験の中に無い。

### E-05 CFF の埋め込み

名前キーの CFF の Minion Pro は、単純フォントの `/Subtype/Type1` と `FontFile3/Type1C` で書かれる（probe1-mixed.pdf の obj 23、45、53）。
WinAnsi に無い文字を使うと、InDesign は Encoding の辞書を足すが、単純フォントのままにする（3e-minion-extended.pdf の obj 9、13）。
多くの文字を使う 4c-minion-many.pdf でも、Minion は FirstChar 1、LastChar 255 の単純フォントのままである。
ROS を持つ CFF の小塚明朝は、CIDFontType0 と `FontFile3/CIDFontType0C` で書かれ、CFF の中に ROS の演算子（12 30）がある（obj 58、63）。
InDesign が名前キーの CFF を CIDFontType0C に入れた例は、実験の中に無い。

ビットマップのフォント GB18030Bitmap は、Adobe Song Std L の CFF（CIDFontType0C）に置き換わり、Type 3 にはならなかった。
実験のどの PDF にも Type 3 のフォントは無い。

### E-06 幅の辞書とプログラムの幅

InDesign は単純フォントの Widths を整数で書く。
TrueType の hmtx から求めた幅との差の最大は、Arial と Helvetica の空白で 0.16796875/1000 em（Widths 278、プログラム 277.83203125、unitsPerEm 2048）だった。
Optima の差は 0 だった。
整数に丸める以上、差は 0.5/1000 em を超えない。

### E-07 縦組みの寸法

縦組みの CIDFont は、どのグリフも既定の寸法に合うとき、`/DW2[880 -1000]` だけを書き、W2 を書かない（probe1-mixed.pdf の obj 54）。
VORG が既定の 880 と違うグリフを使うと、InDesign は W2 を書く。
5-vertical-vorg.pdf の obj 12 は `/W2[712 712 -1000 500 849 716 716 -1000 500 861 780 780 -1000 500 860 781 781 -1000 500 864 782 782 -1000 500 868 843 843 -1000 500 880]` を書く。
この値は、小塚明朝 Pr6N の VORG（CID 712 が 849、716 が 861、780 が 860、781 が 864、782 が 868）、vmtx の送り 1000、横の幅の半分の 500 と一致した。
縦組みのプロポーショナル（vpal）は、W2 でなく TJ の数で詰める（probe2-fonts.pdf の obj 7）。

### E-08 CMap と DW

InDesign は、Type0 のフォントの Encoding に定義済みの CMap の名前 Identity-H と Identity-V を使い、CMap を埋め込まない。
CIDFont は、どれも DW を書く（DW 1000）。

単純フォントの ToUnicode の CMap は、codespace を `<0000> <FFFF>` の 2 バイトと書き、bfchar の元のコードを `<20>` のような 1 バイトで書く（3b-inline-graphic.pdf の obj 15）。

### E-09 内容ストリームの演算子

InDesign は、テキストオブジェクトの中で Do を使わない。
インラインの図形は、テキストオブジェクトを ET で閉じ、図形を描いてから BT で開き直す（3b-inline-graphic.pdf の obj 8）。
透明のあるテキストは、Form XObject に入れて外から Do で呼ぶ（probe1-mixed.pdf の obj 9）。

InDesign は、テキストオブジェクトの中にマーク内容を置く。
4a-shared-glyph.pdf の obj 7 は、BT と ET の間に `/Span<</ActualText<FEFF2F00>>> BDC <04B0>Tj EMC` を書き、PDF/X-4 の宣言を保つ。
省略可能な内容と構造のマーク内容（6a-jwc-tagged-layers.pdf の obj 17）と、配置した PDF のマーク内容（3i-placed-conflict.pdf の obj 13）は、BT の外に置く。

q と Q の入れ子は浅い。
34 段の入れ子の枠を傾けてはみ出させた 4b-nested-overflow.pdf でも、内容ストリームの q の深さの最大は 2 だった。
InDesign は、クリップを自分で交わらせてから書く。

### E-10 数の字句

すべての PDF の辞書と内容ストリームで、整数の最大は 383397（Length の値）、実数の絶対値の最大は 566.929、0 でない実数の絶対値の最小は 0.004 だった。
小数部の桁の最大は 7 桁で、probe1-mixed.pdf の obj 13 の `71.1496048` である。
`0.600006` のような単精度の丸めの跡のある値もある（probe1-mixed.pdf の obj 20）。
破線の位相は実数で書かれる（7-operators.pdf の `[3.898 2.197 6.591 1.488]6.094 d`）。
留め継ぎの限界も実数で書かれる（同じ PDF の `7.5 M`）。
InDesign は Tz を使わず、水平比率と斜体を Tm に入れ、Tf の大きさを 1 にする。

### E-11 名前の長さと符号化

InDesign は、127 バイトを超える名前を書き、PDF/X-4 の宣言を保つ。
3d-spot-names.pdf の obj 9 の Separation の名前は、展開の前も後も 200 バイト（`/` を含めて 201 バイト）である。
obj 10 の名前は、`W#20W#20` の形で、展開の前が 201 バイト、展開の後が 101 バイトである（どちらも `/` を含む）。
日本語の特色名（obj 11）は、Shift_JIS のバイト（`あ` が `#82#A0`）で書かれ、展開の前が 301 バイト、展開の後が 101 バイトである。

### E-12 特色と DeviceN

同じ名前の Separation 配列は、ファイルに一つだけ置かれ、すべての参照が同じオブジェクトを指す。
probe1-mixed.pdf の obj 15 は、ページの CS0 と DeviceN の Colorants（obj 39）の両方から参照される。
配置した PDF が同じ名前で別の定義の特色を持つとき、InDesign は配置した側の色を文書の定義に置き換える。
3i-placed-conflict.pdf の obj 15 は文書の定義 `/C1[1.0 0.0 0.0 0.0]` だけを持ち、配置した PDF の定義 `/C1[0.0 0.6 1.0 0.0]` は残らない。
色調の変換は、`/Domain[0 1]` と `/N 1.0` の FunctionType 2 である。

混合インキの DeviceN（3h-mixed-ink.pdf の obj 11）は、`/Subtype/NChannel` と Colorants と Process を持ち、MixingHints（PrintingOrder、Solidities）を持たない。

### E-13 透明

InDesign は、BM を一つの名前で書き、配列を書かない（Normal、Multiply、Screen）。
ExtGState は TR を持たない。
既定の文書の透明グループは、ページの Group（probe1-mixed.pdf の obj 14）も Form XObject の Group（obj 27、28、30、66）も `/CS/DeviceCMYK` である。

透明の合成の色空間を RGB にした文書では、InDesign はページの Group を `/CS/DeviceRGB` にし（3f-rgb-blend.pdf の obj 10）、Form XObject の Group を `/CS [/ICCBased 6 0 R]`（N 3）にする（obj 12、14）。
この PDF も PDF/X-4 の宣言を保つ。
ページのリソースは DefaultRGB を持たない。

### E-14 XMP の形

文書のメタデータ（probe1-mixed.pdf の obj 2）は、一つのストリームに一つのパケットである。
パケットは `<?xpacket begin="..." id="W5M0MpCehiHzreSzNTczkc9d"?>` で始まり（begin は UTF-8 の BOM）、`<?xpacket end="r"?>` で終わる。
rdf:Description は一つで、`rdf:about=""` を持つ。
ストリームの辞書は `/Length 3393/Subtype/XML/Type/Metadata` で、Filter を持たない。
構造化の値は `rdf:parseType="Resource"` で書かれ、rdf:value、rdf:resource、rdf:bagID、文書型宣言は現れない。

部品のメタデータも Filter を持たない。
3i-placed-conflict.pdf は、配置した PDF の XMP を obj 42 に置き、マーク内容のプロパティ `/MC0 26 0 R`（obj 26 は `<</Metadata 42 0 R>>`）から指す。
この部品のメタデータは、文書のメタデータと違う dc:title と DocumentID を持つ。

### E-15 XMP のプロパティ

InDesign が文書のメタデータに書くプロパティは、次のとおりである（probe1-mixed.pdf の obj 2）。

- dc:format、dc:title（x-default の一つの li）、dc:creator（Seq の一つの li）、dc:description、dc:subject（Bag）。
- xmp:CreatorTool、xmp:CreateDate、xmp:MetadataDate、xmp:ModifyDate。
- xmpMM:InstanceID（`uuid:` の形）、xmpMM:OriginalDocumentID（`xmp.did:` の形）、xmpMM:DocumentID（`xmp.id:` の形）、xmpMM:RenditionClass、xmpMM:VersionID、xmpMM:History、xmpMM:DerivedFrom。
- pdf:Producer、pdf:Trapped（False）。
- pdfxid:GTS_PDFXVersion と pdfx:GTS_PDFXVersion（名前空間 `http://ns.adobe.com/pdfx/1.3/`）。

xmpMM:InstanceID と xmpMM:OriginalDocumentID は、XMP 2005 のプロパティの表（`../x4-ledger/supplement-xmp-properties.tsv`）に無い。
キーワードは dc:subject にだけ入り、pdf:Keywords と Info の Keywords は書かれない。
「k1, k2」のような区切りを含むキーワードは、一つの li のまま書かれる（3g-meta-empty-title.pdf）。

### E-16 Info と XMP の値

Info の日付は `D:20261208090130+09'00'` の形で、XMP の日付は `2026-12-08T09:01:30+09:00` の形である。
二つは同じ精度（秒）で、どちらも時差を持つ。
Info の Trapped は名前の `/False` で、XMP の pdf:Trapped は文字列の False である。
Unicode の Title は、BOM の付いた UTF-16BE で、U+001B の言語の印を持たない（probe1-mixed.pdf の obj 67）。

文書の題を空にすると、InDesign は Info の Title と dc:title に文書の名前（「名称未設定-16」）を入れる（3g-meta-empty-title.pdf）。
作成者を「Alpha, Beta; Gamma」にすると、Info の Author はその文字列のままで、dc:creator はその文字列の一つの li である。

### E-17 ページの PieceInfo

ページの辞書（probe1-mixed.pdf の obj 12）は PieceInfo を持ち、ページの LastModified を持たない。
PieceInfo の中のデータの辞書は LastModified を持つが、その値は BOM の付いた UTF-16BE の文字列 `D:20261208000130Z` である。
画像の XObject（obj 10）は `/Name/X` を持ち、リソースの辞書は ProcSet を持つ。

### E-18 InDesign が選ばせないもの

InDesign 2027 の PDF/X の規格の選択肢は、PDF/X-1a:2001、PDF/X-3:2002、PDF/X-1a:2003、PDF/X-3:2003、PDF/X-4:2010 だけで、PDF/X-4p は無い。
組み込みのプリセットの書き出しは古典の xref の表を使い、タグ付きの書き出しはオブジェクトストリームと XRefStm を併せた形を使う（6a-jwc-tagged-layers.pdf の obj 35）。

## 項目ごとの決定

各項目の「推奨との差」は、出典の推奨と決定が違うときに「違う」と書き、出典に推奨が無いときに「推奨なし」と書く。

### D-001 ISO/IEC 10646 の版

- 分類: S。
- 実験: InDesign の出力では決まらない。
- 決定: 発行時の版（2003 年版と追補 1 から 7）で読む。
  割り当てられた文字が少ない版のほうが、受け入れる値が狭いからである。
- 推奨との差: 推奨なし。

### D-002 ISO/IEC 14492 の版

- 分類: S。
- 実験: InDesign は JBIG2 を書かない。
- 決定: 第 2 条の 2001 年版で読み、追補の拡張を含めない。
- 推奨との差: 推奨なし。

### D-003 日付つきの参照に訂正票と追補を含めるか

- 分類: M（メンテナーの方針）。
- 理由: 規範の文書の範囲を決める問いで、厳しさの順序が定まらない。

### D-004 ISO 15076-1:2005 の対応物

- 分類: M（メンテナーの方針）。
- 理由: 原典の写しの選び方の問いである。
  参考として、InDesign が埋め込むプロファイルは版 2.1.0 である（E-03）。

### D-005 Namespaces in XML の版

- 分類: M（メンテナーの方針）。
- 理由: 原典の版の選び方の問いで、厳しさの順序が定まらない。

### D-006 Date and Time Formats を原典に加えるか

- 分類: S。
- 決定: NOTE-datetime を原典に加える。
  書式を照合できる側が厳しいからである。
- 推奨との差: 同じ。

### D-007 PDF Reference 1.6 に無い機能とキー

- 分類: S。
- 実験: 実験の PDF に、PDF 1.7 以降のキーは見当たらなかった。
  ただし、すべてのキーを PDF Reference 1.6 の表と自動で照合してはいない（未確認）。
- 決定: 違反とする。
- 推奨との差: 違う（推奨は、印刷に影響しない未定義のキーを違反にしない）。

### D-008 範囲の外の整数

- 分類: S。
- 実験: InDesign の整数の最大は 383397 で、限界より十分小さい（E-10）。
- 決定: 違反とする。
- 推奨との差: 同じ。

### D-009 実数の限界の閾値

- 分類: S。
- 実験: InDesign の実数は 0.004 から 566.929 の間にあり、閾値の選び方に関わらない（E-10）。
- 決定: 単精度の最大値と最小の正規数を閾値にし、0 に近すぎる実数を違反とする。
- 推奨との差: 同じ。

### D-010 小数部の桁

- 分類: I。
- 実験: InDesign は小数部を 7 桁まで書き、PDF/X-4 の宣言を保つ（E-10 の `71.1496048`）。
- 決定: 6 桁目以降を持つ実数を違反にしない。
- 推奨との差: 同じ。

### D-011 名前の長さの数え方

- 分類: S。
- 実験: InDesign は、どの数え方でも 127 バイトを超える 201 バイトの名前を書く（E-11）。
  この出力は数え方を決める手がかりにならない。
  InDesign 自身の不適合の候補として、後の節に挙げた。
- 決定: # の展開の前のバイトで数え、`/` も数える。
  展開の前のほうが長いので、厳しい側である。
- 推奨との差: 違う（推奨は展開の後で数える）。

### D-012 間接オブジェクトの限界

- 分類: S。
- 実験: InDesign の出力は限界に遠い。
- 決定: オブジェクトの番号で数える。
  番号はオブジェクトの数以上なので、厳しい側である。
- 推奨との差: 同じ。

### D-013 q と Q の入れ子の深さ

- 分類: S。
- 実験: InDesign の内容ストリームの q の深さは、34 段の入れ子の枠でも 2 だった（E-09）。
  Form XObject の入れ子の深さも浅く、どちらの数え方でも InDesign の出力は限界に遠い。
- 決定: Form XObject の Do とパターンの暗の保存も数える。
- 推奨との差: 違う（推奨は暗の保存を数えない）。

### D-014 図 4.1 の順序に反する並び

- 分類: S。
- 決定: 不合格とする。
- 推奨との差: 同じ。

### D-015 テキストオブジェクトの中のマーク内容

- 分類: I。
- 実験: InDesign は BT と ET の間に Span の BDC と EMC を書き、PDF/X-4 の宣言を保つ（E-09、4a-shared-glyph.pdf の obj 7）。
- 決定: 許す。
- 推奨との差: 同じ。

### D-016 d1 のグリフ記述の中の色の演算子

- 分類: S。
- 実験: InDesign は Type 3 を書かない（E-05）。
- 決定: 誤りとする。
- 推奨との差: 同じ。

### D-017 線とテキストの引数の範囲と型

- 分類: I（位相の型）と S（範囲）。
- 実験: InDesign は破線の位相を実数で書く（`6.094 d`）。
  留め継ぎの限界も実数で書き（`7.5 M`）、Tz を使わず、Tf の大きさを 1 にする（E-10）。
- 決定: d の位相は数とし、整数に限らない。
  M、d の配列の要素、Tz、Tf の大きさには、PDF Reference の本文から読める範囲を課す。
  位相の型は InDesign の出力を通すために数とし、範囲は厳しい側で決めた。
- 推奨との差: 推奨なし。

### D-018 ストリームの終わりで閉じているべきもの

- 分類: S。
- 実験: InDesign の内容ストリームは、どれもテキストオブジェクトとパスオブジェクトを閉じて終わる。
- 決定: 求める。
- 推奨との差: 同じ。

### D-019 BX と EX の置き場所

- 分類: S。
- 実験: InDesign は BX と EX を書かない。
- 決定: 特定の状態に限る。
  ただし、出典はどの状態に限るかを挙げていないので、許す状態の一覧はメンテナーが決める必要がある。
- 推奨との差: 違う（推奨はどの状態にも置けるとする）。

### D-020 d0 と d1 の前の演算子

- 分類: S。
- 実験: InDesign は Type 3 を書かない（E-05）。
- 決定: 許さない。
- 推奨との差: 推奨なし。

### D-021 色の成分の範囲の外の値

- 分類: S。
- 実験: InDesign の色の値は、どれも 0 から 1 の間にある。
- 決定: 誤りとする。
- 推奨との差: 推奨なし。

### D-022 インライン画像のデータの終わり

- 分類: S。
- 実験: InDesign はインライン画像を書かない。
- 決定: 決めない。
  出典が選択肢を挙げておらず、厳しい側を定められない。
- 推奨との差: 推奨なし。

### D-023 現在点を要する演算子の範囲

- 分類: S。
- 決定: `l`、`c`、`v`、`y`、`h` のほかの演算子にも広げる。
- 推奨との差: 違う（推奨は `l`、`c`、`v`、`y`、`h` に限る）。

### D-024 テキストオブジェクトの中の Do

- 分類: I。
- 実験: InDesign は、インラインの図形でも透明のテキストでも、BT と ET の間で Do を使わない（E-09）。
- 決定: 図 4.1 に従い厳しく当て（OP-112）、BT と ET の間の Do を不合格とする。
  InDesign の出力はこの規則で落ちない。
- 推奨との差: 推奨なし。

### D-025 BX と EX の内側の未知の演算子

- 分類: S。
- 決定: X4-OPERATOR-01 を優先する。
- 推奨との差: 同じ。

### D-026 ICC の登録簿の写しを固定するか

- 分類: M（メンテナーの方針）。
- 理由: 外部の事実をファイルの結論に入れるかは、D-076 と同じ検査器の設計の問いである。
- 参考: InDesign は、登録簿に無いと思われる Japan Web Coated (Ad) にも RegistryName `http://www.color.org` を付ける（E-03）。
  登録簿の写しで照合すると、InDesign のこの出力は落ちうる。
  ICC の登録簿にこの名前があるかは確かめていない（未確認）。

### D-027 d1 のグリフと非着色のパターンに 6.4.3 を当てるか

- 分類: S。
- 実験: InDesign は Type 3 も非着色のパターンも書かない。
- 決定: 当てる。
- 推奨との差: 違う（推奨は当てない）。

### D-028 非印刷要素の Separation と 6.4.3.4

- 分類: S。
- 決定: ファイルのすべての Separation に当てる。
- 推奨との差: 推奨なし。

### D-029 同名の Separation 配列の等価

- 分類: I と S。
- 実験: InDesign は同じ名前の Separation を一つのオブジェクトにまとめ、配置した PDF の食い違う定義も文書の定義に置き換える（E-12）。
- 決定: 構造で比べ、構造だけが違うものも違反とする。
  1 と 1.0 は違う値として扱い、DecodeParms の違いも違いとして扱う。
  InDesign の出力は同名の配列を一つしか持たないので、この比べ方で落ちない。
- 推奨との差: 同じ（推奨に無かった 1 と 1.0 と DecodeParms は厳しい側で決めた）。

### D-030 PrintingOrder の整合

- 分類: S。
- 実験: InDesign の DeviceN は MixingHints を持たない（E-12）。
- 決定: 案 A（循環が無い）と案 B（共通の色材の相対順序が同じ）の両方を求める。
  二つの案はどちらも他方を含まないので、両方を求めるのが最も厳しい。
- 推奨との差: 推奨なし。

### D-031 TransferFunction と一次成分の範囲

- 分類: S。
- 実験: InDesign の ExtGState は TR を持たない（E-13）。
- 決定: 二つの読み（標準の装置色空間の名前で固定する読みと、印刷条件の色空間で決める読み）の両方で許されるときだけ合格とする。
- 推奨との差: 推奨なし。

### D-032 6.20 のグループの色空間

- 分類: I。
- 実験: InDesign は、既定ではすべてのグループを `/CS/DeviceCMYK` にする。
  透明の合成の色空間を RGB にすると、ページの Group を `/CS/DeviceRGB` に、Form XObject の Group を 3 成分の ICCBased にし、PDF/X-4 の宣言を保つ（E-13）。
  出力インテントと同じプロファイルの 4 成分の ICCBased をグループに使った例は無い。
- 決定: 6.20 の制限は、印刷要素から到達するすべてのグループ（ページの Group、Form XObject の Group、SMask の G）に当てる。
  ICCBased のグループには 6.4.3.3 の版の条件を当て、出力インテントと同じプロファイルの 4 成分の ICCBased は禁止する。
  装置の色空間のグループには、InDesign の DeviceRGB のページグループを通すために 6.4.3.2 の条件を当てない。
  最後の点は、ISO の 6.4.3.2 を素直に読んだ結果と食い違うので、後の節に InDesign の不適合の候補として挙げた。
- 推奨との差: 推奨なし。

### D-033 合成モードの配列と Compatible

- 分類: I と S。
- 実験: InDesign は BM を一つの名前で書き、配列も Compatible も書かない（E-13）。
- 決定: 配列のすべての要素に制限を当て、Compatible を許さない。
- 推奨との差: 違う（推奨は Compatible を許す）。

### D-034 6.5.3 の幅の許容差

- 分類: I と S。
- 実験: InDesign は幅を整数に丸め、プログラムの幅との差は最大で 0.168/1000 em だった（E-06）。
  A（完全な一致）では InDesign の出力が落ちる。
- 決定: B（書いた数の桁の半単位まで、つまり整数で書いた幅なら 0.5/1000 em まで）を採る。
  B は InDesign の出力を通し、C の ε = 1/1000 em より厳しい。
  描画モード 3 の出現は、6.5.3 が見える描画を前提にするので、出典の推奨のとおり除く。
- 推奨との差: 違う（推奨は C）。
  Golem の出力の 22 グリフが B を満たすかは確かめていない（未確認）。

### D-035 描画モード 3 だけで使うグリフ

- 分類: S。
- 実験: InDesign は描画モード 3 を使わない。
  実験のすべての PDF の内容ストリームで、Tr の値は 0 だけだった。
- 決定: 字義どおりに、モード 3 だけで使うグリフもプログラムにあることを求める。
  すべての出現に求めるので、フォント辞書ごとかリソース名ごとかの数え方は結論に影響しない。
- 推奨との差: 推奨なし。

### D-036 定義済みの CMap を名前で使うこと

- 分類: I。
- 実験: InDesign は Identity-H と Identity-V を名前で使い、PDF/X-4 の宣言を保つ（E-08）。
- 決定: 埋め込みとみなす。
- 推奨との差: 推奨なし。

### D-037 W も DW も無い CIDFont の幅

- 分類: S。
- 実験: InDesign の CIDFont は必ず DW を書く（E-08）。
- 決定: PDF Reference の既定の 1000 を辞書の幅とし、プログラムの幅と比べる。
- 推奨との差: 違う（推奨は比べない）。

### D-038 記号と非記号の TrueType の判定

- 分類: I と S。
- 実験: InDesign の非記号の TrueType は、Flags 32 と WinAnsiEncoding を必ず持つ。
  記号の TrueType は単純フォントにせず、Flags 4 の CIDFontType2 にする（E-04）。
- 決定: 記述子の Flags の bit 3 と bit 6 で判定する。
  Encoding が無い非記号の TrueType と、二つの旗が両方立つか両方立たないものは失敗とする。
- 推奨との差: 同じ。

### D-039 記号の TrueType の cmap のエンコーディングの数

- 分類: S。
- 実験: InDesign は記号の単純な TrueType を書かない（E-04）。
- 決定: numTables で数える。
- 推奨との差: 同じ。

### D-040 6.5.3 を Type 3 に当てるか

- 分類: S。
- 実験: InDesign は Type 3 を書かない（E-05）。
- 決定: 当てる。
- 推奨との差: 推奨なし。

### D-041 W2 と vmtx を比べるか

- 分類: I。
- 実験: InDesign は、VORG と vmtx に合う W2 を書き、既定に合うグリフだけのときは DW2 だけを書く（E-07）。
  比べても InDesign の出力は落ちない。
- 決定: 比べる。
  縦の原点の y を VORG と、縦の送りを vmtx と比べる。
- 推奨との差: 違う（推奨は比べない）。

### D-042 TrueType の cvt、prep、fpgm

- 分類: I。
- 実験: InDesign は、ヒントの表を持たない Optima を、cvt、prep、fpgm の無いまま埋め込み、PDF/X-4 の宣言を保つ（E-01、E-04）。
- 決定: 元のフォントに無い場合を含め、cvt、prep、fpgm が無いことを違反にしない。
  この決定では、Golem の writer が空の表を足す必要も無い。
- 推奨との差: 違う（推奨は判定不能として報告する）。

### D-043 名前キーの CFF を CIDFontType0C に入れる形

- 分類: I と S。
- 実験: InDesign は、名前キーの CFF を単純フォントの Type1C にだけ入れ、CIDFontType0C には ROS を持つ CFF だけを入れる（E-05）。
  名前キーの CFF を CIDFontType0C に入れた InDesign の出力は無い。
- 決定: 表 5.23 の字義で違反とする。
  InDesign の書く形はこの規則で落ちず、InDesign が書かない形を厳しい側で落とす。
- 推奨との差: 違う（推奨は適合とする）。
  Golem の SourceSerif4 の出力がこの規則に当たるので、writer を変える必要がある。

### D-044 グリフの無い文字の扱い

- 分類: I。
- 実験: InDesign は、.notdef を参照する PDF から PDF/X-4 の宣言を外す（E-01、E-02）。
- 決定: PDF/X-4 の出力で G08100 を error にし、.notdef を参照する PDF を PDF/X-4 として書かない。
- 推奨との差: 同じ（推奨の二つの案のうち error の案）。

### D-045 包みの無いパケット

- 分類: I と S。
- 実験: InDesign のパケットは、必ず xpacket のヘッダーとトレーラーを持つ（E-14）。
- 決定: 違反とする。
- 推奨との差: 同じ。

### D-046 複数のパケットと値の食い違い

- 分類: I。
- 実験: InDesign は、一つのストリームに一つのパケットを書く。
  配置した PDF の部品のメタデータは別のストリームにあり、文書のメタデータと違う値を持つ（E-14）。
  すべてのパケットを比べると、InDesign の出力が落ちる。
- 決定: 一つのストリームをちょうど一つのパケットとし、必須と比較は文書のメタデータだけで行う。
- 推奨との差: 同じ。

### D-047 Filter の禁止の範囲

- 分類: I。
- 実験: InDesign は、文書のメタデータにも部品のメタデータにも Filter を付けない（E-14）。
- 決定: すべてのメタデータのストリームに当てる。
- 推奨との差: 同じ。

### D-048 rdf:about の値

- 分類: I と S。
- 実験: InDesign は `rdf:about=""` だけを書く（E-14）。
- 決定: 空文字列の rdf:about だけを文書の記述として読む。
  空でない値は InDesign が書かない形なので、厳しい側で外す。
- 推奨との差: 違う（推奨は URI 参照も読む）。

### D-049 rdf:bagID

- 分類: S。
- 実験: InDesign は rdf:bagID を書かない。
- 決定: 違反とする。
- 推奨との差: 同じ。

### D-050 文書型宣言

- 分類: S。
- 実験: InDesign は文書型宣言を書かない。
- 決定: 違反とする。
- 推奨との差: 違う（推奨は未検査として報告する）。

### D-051 rdf:resource と rdf:value の値

- 分類: S。
- 実験: InDesign は rdf:parseType="Resource" を使い、rdf:value も rdf:resource も書かない（E-14）。
- 決定: rdf:value の形だけを値として読む。
  rdf:resource の形はプロパティの値として読まない。
- 推奨との差: 違う（推奨は URI 型で rdf:resource も読む）。

### D-052 URI 型の構文

- 分類: I と S。
- 実験: InDesign の URI 型の値は、`xmp.id:`、`xmp.did:`、`uuid:` のスキームを持つ絶対 URI である（E-15）。
- 決定: スキームを持つ絶対 URI の構文を求める。
- 推奨との差: 同じ。

### D-053 dc:title の空の要素

- 分類: I と S。
- 実験: InDesign は dc:title に空でない x-default を一つだけ書き、題が空のときも文書の名前を入れる（E-16）。
- 決定: すべての rdf:li が空でないことを求める。
- 推奨との差: 同じ。

### D-054 定義の無いプロパティ

- 分類: I。
- 実験: InDesign は、表 2 の xmpMM の名前空間に、XMP 2005 の表に無い xmpMM:InstanceID と xmpMM:OriginalDocumentID を書き、PDF/X-4 の宣言を保つ（E-15）。
  定義の無いプロパティを違反にすると、InDesign のすべての出力が落ちる。
- 決定: pdfxid の名前空間と、表 3 に無い Info の項目の写し（XMP-035）のほかは違反にしない。
  InDesign の pdfx:GTS_PDFXVersion は、XMP 2005 の第 4 章のスキーマに無いローカル名なので、XMP-035 に当たらない。
- 推奨との差: 同じ。

### D-055 Info の項目の有無と空の値

- 分類: I と S。
- 実験: InDesign は値が null や空の Info の項目を書かず、題が空のときも文書の名前を入れる（E-16）。
- 決定: null を無いものとし、空文字列をあるものとして、対応するプロパティに空文字列を求める。
  出典の二つの選択肢のうち、空文字列をあるものとするほうが多くを求めるので、厳しい側である。
- 推奨との差: 同じ。

### D-056 Author と dc:creator

- 分類: I。
- 実験: InDesign は、区切りを含む作成者「Alpha, Beta; Gamma」を、Author の文字列のままの dc:creator の一つの li に書く（E-16）。
- 決定: 本文に従い一要素とする。
- 推奨との差: 同じ。

### D-057 Keywords と dc:subject

- 分類: S。
- 実験: InDesign は Info の Keywords を書かず、キーワードを dc:subject にだけ書く（E-15）。
  Info の Keywords があるときの InDesign の形は観察できない。
- 決定: Info に Keywords があるときは、pdf:Keywords を求めて値を比べ、dc:subject があることも求める。
  dc:subject の値は、Keywords を分ける規則が原典に無いので比べない。
- 推奨との差: 違う（推奨は dc:subject を求めない）。

### D-058 Trapped の名前と Text

- 分類: I と S。
- 実験: InDesign は Info に名前の `/False` を、XMP に文字列の False を書く（E-16）。
- 決定: #xx を展開した名前の文字列を、大文字小文字を区別して比べる。
  名前でない Trapped は型の誤りとする。
- 推奨との差: 同じ。

### D-059 日付の精度

- 分類: I と S。
- 実験: InDesign の Info と XMP の日付は、同じ精度（秒と時差）で書かれる（E-16）。
- 決定: 構成要素の集合が等しいことを求める。
- 推奨との差: 同じ。

### D-060 時差の無い日付

- 分類: I と S。
- 実験: InDesign の日付は、Info も XMP も必ず時差を持つ（E-16）。
- 決定: 時差の無い PDF の時刻を UTC とみなさず、独自の符号で等価としない。
- 推奨との差: 同じ。

### D-061 Unicode の文字列の言語の印

- 分類: S。
- 実験: InDesign の Unicode の Info の文字列は、言語の印を持たない（E-16）。
- 決定: 取り除かずに比べる。
- 推奨との差: 違う（推奨は取り除く）。

### D-062 表 3 の比較の失敗の符号

- 分類: M（メンテナーの方針）。
- 理由: 診断の符号の設計の問いである。

### D-063 DocumentID の規則の判定式

- 分類: I と S。
- 実験: InDesign の xmpMM:DocumentID は `xmp.id:06f30b27-e0fc-4aa4-9eaa-7e23705f24a0` の形で、`uuid:` の形でない（E-15）。
- 決定: 有無と型と uuid の形（勧告）の判定式に直す。
  一意性はファイルから判定できないので判定しない。
  この判定式では、InDesign の出力は uuid の形の勧告に当たるが、勧告なので不適合にはならない。
- 推奨との差: 同じ。

### D-064 附属書 A を対象に含めるか

- 分類: M（メンテナーの方針）。
- 参考: InDesign 2027 は PDF/X-4p を書き出せない（E-18）。

### D-065 X-4p の外部のプロファイル

- 分類: S。
- 実験: InDesign は PDF/X-4p を書き出せない（E-18）。
- 決定: パスを入力で受け、URL は取りに行かない。
- 推奨との差: 同じ。

### D-066 6.3 の完全な交換を X-4p で緩めるか

- 分類: S。
- 決定: 緩めない。
- 推奨との差: 違う（推奨は緩める）。

### D-067 ICCVersion の読み方

- 分類: S。
- 決定: 生の 4 バイトと読む。
- 推奨との差: 同じ。

### D-068 v4 の profileDescriptionTag のどのレコードと比べるか

- 分類: S。
- 決定: 特定のレコードと比べる。
  どのレコードとするかは、出典が挙げていないのでメンテナーが決める必要がある。
- 推奨との差: 違う（推奨はどれか一つと一致すれば合格）。

### D-069 X-4p と本文の規則の食い違い

- 分類: S。
- 決定: 本文の規則を置き換える範囲を最も狭く読み、EF の必須から外すのを URLs の中のファイル指定に限る。
- 推奨との差: 同じ。

### D-070 古いとされる要素を勧告に含めるか

- 分類: S。
- 実験: InDesign は ProcSet と画像の Name を書く（E-17）。
  これらを勧告に含めると InDesign の出力に勧告が出るが、勧告なので不適合にはならない。
- 決定: 含める。
- 推奨との差: 違う（推奨は含めない）。

### D-071 Custom のほかに勧告の対象にする語

- 分類: I と S。
- 実験: InDesign は、登録簿に無い出力条件にもプロファイルの名前を識別子に使い、Custom を使わない（E-03）。
- 決定: Custom に Unknown と None を足し、大文字小文字を区別しない部分一致で勧告する。
  InDesign の識別子はこの勧告に当たらない。
- 推奨との差: 違う（推奨は Custom だけの一致）。

### D-072 業界で認められた特色名の一覧

- 分類: S。
- 決定: 一覧を持って判定する。
  一覧の出典は規格に無いので、メンテナーが決める必要がある。
- 推奨との差: 推奨なし。

### D-073 特色名の訳語の一覧

- 分類: S。
- 実験: InDesign は日本語の特色名を Shift_JIS のバイトで書く（E-11）。
  訳語の照合では、名前のバイトを UTF-8 と決めつけられない。
- 決定: 大文字小文字を区別せずに比べる。
  言語と語の一覧は未定のままとする。
- 推奨との差: 違う（推奨は区別する完全一致）。

### D-074 Colorants の整合の標本点と許容差

- 分類: S。
- 決定: 出典の値（標本点 0、0.25、0.5、0.75、1 と許容差 0.01）を採る。
  数値の厳しさは選択肢から定まらないので、出典の値を据え置いた。
- 推奨との差: 同じ。

### D-075 Solidities の既定値の読み

- 分類: S。
- 実験: InDesign の DeviceN は Solidities を持たない（E-12）。
- 決定: 既定と等しい値と読む。
  もう一方の読みはファイルから判定できず、厳しい側にならない。
- 推奨との差: 同じ。

### D-076 から D-086 検査器の範囲と符号

- 分類: M（メンテナーの方針）。
  D-076、D-077、D-078、D-079、D-080、D-081、D-082、D-083、D-084、D-085、D-086 の 11 項目である。
- 参考: D-080 の案 A（6.2 の除外のほかはすべて不適合）を採ると、InDesign のページの PieceInfo（E-17）が PDF Reference の表 3.27 の LastModified の条件に当たりうる。

## InDesign 自身が適合しないように見える出力

次の出力は、InDesign が PDF/X-4 の宣言を保ったまま書いたもので、ISO 15930-7 か PDF Reference 1.6 と食い違うように見える。
「InDesign の振る舞いを正とする」規則をそのまま当てると、これらは検査器で通すことになる。
どれを通すかは、メンテナーの判断が要る。

1. 名前の長さ（6.25 と表 C.1）。
   3d-spot-names.pdf の obj 9 の Separation の名前は、展開の後でも 200 バイト（`/` を含めて 201 バイト）で、127 バイトの限界を超える。
2. ページグループの色空間（6.20 と 6.4.3.2）。
   3f-rgb-blend.pdf の obj 10 のページの Group は、CMYK の出力インテントのもとで `/CS/DeviceRGB` で、ページのリソースは DefaultRGB を持たない。
   研究の索引（`pdf-x-4-clause-rule-index.tsv` の 6.20 の 3 の行）は、この形を失敗の例に挙げている。
   D-032 の決定は、この出力を通すために 6.4.3.2 をグループに当てないことにした。
3. 登録簿の名前（6.4.2.1）。
   6a-jwc-tagged-layers.pdf の obj 1 は、RegistryName `http://www.color.org` と OutputConditionIdentifier `Japan Web Coated (Ad)` を組み合わせる。
   ISO は、RegistryName があるとき識別子が登録簿の項目の名前と一致することを求める。
   この名前が ICC の登録簿にあるかは確かめていない（未確認）。
4. ページの LastModified（PDF Reference 1.6 の表 3.27）。
   probe1-mixed.pdf の obj 12 のページは PieceInfo を持ち、LastModified を持たない。
   研究の台帳（`../x4-ledger/pdf16-dictionary-keys.tsv` の 93 行）は、この LastModified を条件つきの必須としている。
   PieceInfo の中のデータの辞書の LastModified は、日付の書式でなく、BOM の付いた UTF-16BE の文字列である。
5. ToUnicode の codespace（PDF Reference 1.6 の 5.6.4、5.9）。
   3b-inline-graphic.pdf の obj 15 は、2 バイトの codespace `<0000> <FFFF>` のもとで 1 バイトのコード `<20>` を bfchar に書く。
   研究の CMap の規則（`../x4-ledger/cmap-mapping-predicates.tsv` の CM-S04、CM-M01）を ToUnicode に当てると、このコードは codespace に属さない。

## 確かめられなかったこと

次の事柄は、この調査では確かめていない。

- Acrobat のプリフライトによる照合。
  Acrobat は起動しておらず、起動するとサインインや利用条件の画面が出るおそれがあるので、使わなかった。
- InDesign のプリフライトのパネルと書き出しの警告の画面の文言。
  スクリプトからの書き出しは画面を出さないので、拒否は PDF/X-4 の宣言の有無だけで見た（E-01）。
- InDesign が書かない形の振る舞い。
  Type 3、インライン画像、TR、PrintingOrder と Solidities、BX と EX、BM の配列、PDF/X-4p は、InDesign の書き出しでは作れなかった。
- ICC の登録簿の中身。
  ファイルを取得しない制約のもとで、Japan Web Coated (Ad) の登録の有無は確かめられなかった。
- InDesign の出力のキーと PDF Reference 1.6 の表との自動照合（D-007）。
- D-034 の B の許容差のもとでの Golem の出力の合否。
