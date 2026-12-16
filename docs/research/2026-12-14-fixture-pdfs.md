# 調査で使った PDF のfixture 99 本の記述

この文書は、docs/research の調査で使った PDF の fixture 99 本を、リポジトリに入れずに記録する。
PDF 本体は容量が大きく（合計で約 45MB のフィクスチャの大半を占める）、多くは生成のスクリプトか、Acrobat、InDesign、InCopy の操作の結果なので、ここには再現に要る事実だけを残す。
各項目は、作った道具、PDF の版、ページ数と各ボックス、フォント、色と描画、特別な構造、調査で何を確かめたかの順に書く。
数値は PDF の中身を読んで得たもので、座標と寸法の単位は pt（1/72 インチ）、原点はページの左下である。
fixture を参照する調査の記録は、[Acrobat のプリフライト](2026-12-05-acrobat-preflight.md)、[Acrobat のプリフライトの一覧](2026-12-07-acrobat-preflight-catalog.md)、[InDesign と InCopy](2026-12-05-indesign-and-incopy.md) である。
fixture を作り直すときは、ここの記述どおりの PDF を生成し、記述にある Acrobat などの操作を同じ版でやり直す。
バイト単位の一致は求めない。
調査の結論は、ここに書いた構造の性質だけに依る。

## 共通の生成の方法

- **ReportLab のfixture**: Python の ReportLab（オープンソース版）の `canvas` で作った。Producer は `ReportLab PDF Library - (opensource)`、Creator は `anonymous`、`/Trapped /False`。各ページの内容は、ReportLab が先頭に置く `1 0 0 1 0 0 cm BT /F1 12 Tf 14.4 TL ET`（標準の Helvetica を F1 として登録するだけの空のテキスト）で始まる。ストリームは ASCII85 と Flate で符号化される。Helvetica と Courier は標準 14 フォントで、埋め込まない。
- **pypdf のfixture**: 内容のストリームを手で書き、Python の pypdf でページとボックスを組み立てた。Producer は `pypdf`。
- **手書きのfixture**: 内容とオブジェクトをスクリプトで直に書いた最小の PDF。Producer は `Golem research fixture` か、Producer を持たない。
- **Acrobat の出力**: 上のいずれかを Acrobat Pro のプリフライトの修正（フィックスアップ）か保存で書き直したもの。元の fixture の名前を項目に書く。Acrobat は C2PA のマニフェスト（JUMBF）を埋め込むことがある。
- **InDesign、InCopy の出力**: 各調査のスクリプト（`*.jsx`）で文書を組み、PDF に書き出したもの。

## acrobat-preflight-fixtures（最初の 10 本）

どれも ReportLab の fixture で、PDF 1.4、1 ページ、MediaBox は `[0 0 360 504]`（5 × 7 インチ）、`/Rotate 0`。
[Acrobat のプリフライト](2026-12-05-acrobat-preflight.md) の表で、プリフライトの各チェックが何を検出するかを確かめた。

- `01-bleed-outside-media.pdf`: TrimBox `[20 20 340 484]`、BleedBox `[-20 -20 380 524]`（MediaBox の外へ 20 pt はみ出す）。内容は線幅 1 の矩形の枠 2 本（`1 1 358 502` と、TrimBox と同じ `20 20 320 464`）。BleedBox が MediaBox に含まれない場合の検出を確かめた。
- `02-unembedded-fonts.pdf`: 28 pt の Helvetica で `Unembedded Helvetica` を (30, 420) に、20 pt の Courier で `Unembedded Courier` を (30, 370) に置く。どちらも埋め込まない。フォント名と埋め込みの有無の一覧を確かめた。カタログの調査でも、「埋め込まれていないフォントを使用しているテキストを一覧表示」が情報 2 件を出すことを確かめた。
- `03-one-ppi-rgb.pdf`: 4 × 4 画素、8 bit、DeviceRGB の画像（Flate）を、Form XObject に包んで 288 × 288 pt で (36, 110) に置く。実効解像度は 1 ppi。100 ppi 以下の画像とその実測値の報告を確かめた。
- `04-transparent-spot.pdf`: 不透明な CMYK `1 0 0 0` の矩形 (40, 180, 170 × 170) に、特色 `Test Orange`（Separation、代替は DeviceCMYK）濃度 1 の矩形 (150, 220, 170 × 170) を、ExtGState の `/ca .35` で重ねる。透明な塗りと特色の版の検出を確かめた。
- `05-four-hundred-percent-ink.pdf`: CMYK `1 1 1 1` の矩形 (40, 130, 280 × 260) と、K だけ `0 0 0 1` の矩形 (40, 80, 280 × 35)。総インキ量 400% の箇所の検出を確かめた（340% を超える箇所として出る）。
- `06-hairlines.pdf`: K 100% の線を、線幅 0、0.01、0.1、1 pt で、x = 36 から 324 の水平線として y = 160、220、280、340 に 1 本ずつ引く。0.124 pt 未満の線と、0.25 pt 未満で複数の色材を使う線の検出を確かめた。
- `07-white-overprint.pdf`: CMYK `1 .65 0 0`（青）の地 (36, 160, 288 × 180) に、CMYK 全成分 0（白）の 90 × 90 の矩形を (72, 200) と (198, 200) に置く。左の矩形だけ ExtGState の `/op true` と `/OPM 1` で塗りのオーバープリントにする。白のオーバープリントの検出（左だけ、1 ページ目に警告 1 件）を確かめた。
- `08-link-and-form.pdf`: 14 pt の Helvetica で `URI link and interactive field` を (36, 420) に置き、テスト用の URL に向く Link 注釈（URI アクション）と、テキスト入力欄の Widget 注釈（AcroForm、外観は 160 × 25 の水色の枠に `Sample`）を同じページに置く。注釈の種類、リンクのアクション、フォームの有無の報告を確かめた。
- `09-one-point-four-ink-text.pdf`: CMYK `1 .8 .7 .3` の 1 pt の Helvetica で `One-point text using four inks` を (36, 380) に、K 100% の 14 pt で `Fourteen-point black text` を (36, 345) に置く。文字の大きさと色版の数を組み合わせたチェックを確かめた。
- `10-mixed-and-blank-pages.pdf`: 3 ページ。1 ページ目は 360 × 504 の縦で枠の矩形 `20 20 320 464`、2 ページ目は 72 × 72 の空白、3 ページ目は 504 × 360 の横で、矩形がページの左と下へはみ出す。ページ寸法の混在、空白ページ、ページの外へ出る物の検出を確かめた。

## acrobat-preflight-fixtures/2026-12-07

[Acrobat のプリフライトの一覧](2026-12-07-acrobat-preflight-catalog.md) で使った。

- `ui-input-hairlines.pdf`: `06-hairlines.pdf` のバイト単位の複製（Title も `06-hairlines.pdf`）。画面からプリフライトを動かす入力として置いたが、画面で開けなかった。
- `js-reports/ign.pdf`: 手書きの PDF 1.6、5 ページ。全ページで MediaBox `[0 0 400 400]`、BleedBox `[20 20 380 380]`、TrimBox `[40 40 360 360]`。各ページに 6 pt の Courier の文字（灰 `0.5 g`）と、その下の 0.5 pt の K の水平線を置き、ページごとに位置を変える。1 ページ目は (200, 200) の `A` と (200–206, 180) の線（仕上がりの内側）、2 ページ目は x = 27 の `A` と 27–33 の線（裁ち落としと仕上がりのあいだ）、3 ページ目は x = 7 の `A` と 7–13 の線（裁ち落としの外）、4 ページ目は x = 36 の `AAA` と 30–60 の線（仕上がりの線をまたぐ）、5 ページ目は 1 ページ目の内容に加えて x = 380.2 の縦線 (y 100–110)。5 ページ目の線は、中心が裁ち落としの線の 0.2 pt 外で、線幅を含めると 0.05 pt 内に入る。プリフライトの JavaScript からボックスの内外の判定を数え、この線が数えられないことを確かめた。
- `js-reports/ign-p1.pdf`、`ign-p2.pdf`、`ign-p3.pdf`、`ign-p4.pdf`、`ign-p5.pdf`: `ign.pdf` を 1 ページずつに分けたもの（各 1 ページ、ボックスは同じ）。分けたときに特色 `All` の Separation と Helvetica がリソースに加わった。ページごとの判定を個別に確かめた。
- `js-reports/ign2.pdf`: 手書きの PDF 1.6、10 ページ、ボックスは `ign.pdf` と同じ。各ページに右の端の近くの物を一つ置く（例: 0.5 pt の線 (370–390, 200)、赤 `1 0 0 rg` の 20 × 20 の矩形 (370, 190)、文字列 `ABCD` など）。9 ページ目の線は 1 pt の線幅で、中心が裁ち落としの線の 0.3 pt 外、線幅を含めると 0.2 pt 内に入り、数えられた。JavaScript の実行の後も SHA-1 が `c9967d652a3e8175e67da41e63ef4bc4c0659589` のまま変わらないことも確かめた。

## acrobat-preflight-fixtures/advanced

ReportLab の fixture で、MediaBox は `[0 0 300 300]`。
[Acrobat のプリフライト](2026-12-05-acrobat-preflight.md) の発展の表で使った。

- `11-embedded-empty-glyph.pdf`: PDF 1.4、2 ページ。調査用に作った TrueType フォント `ResearchGlyphControl-Regular`（サブセット名 `AAAAAA+`、FontFile2 で埋め込み）で、1 ページ目は輪郭のある `A`（コード 1）を、2 ページ目は輪郭の無い空の `B`（コード 2）を、60 pt で (50, 150) に置く。フォントは A、B、`.notdef` を持つ。種別一覧にテキストが各 1 件出ることと、「文字は空白ではないが、グリフが空」が該当を出さないことを確かめた。
- `11-embedded-missing-glyph.pdf`: PDF 1.3。上と同じ内容だが、埋め込んだフォントのプログラムには `A` と `.notdef` しか無く、2 ページ目の `B` はグリフが無い（フォントは FontFile2 で埋め込む）。グリフの欠けの報告を確かめた。
- `12-spot-name-plates.pdf`: 2 ページ。濃度 0.8 の特色の 90 × 80 の矩形を (42, 98) と (160, 98) に置く。1 ページ目は両方 `Study Orange`、2 ページ目は右だけ `Study Orange Alt`（代替色と濃度は同じ、代替は DeviceCMYK）。XML のページ情報で、1 ページ目が 1 版、2 ページ目が 2 版になることを確かめた。
- `13-nested-form-xobjects.pdf`: 3 ページ。CMYK `.1 .6 0 0` の 42 × 32 の矩形を各ページに 2 回描く。1 ページ目はページの内容に直に、2 ページ目は Form XObject `Leaf` を経て、3 ページ目は `Leaf` を参照する別の Form XObject を経て描く。同じ参照を再利用しても、件数が描画の回数（各ページ 2 件、計 6 件）になることを確かめた。
- `14-objects-versus-raster.pdf`: 2 ページ。1 ページ目は 28.8 pt の Helvetica の `Vector sample` を (49.2, 172) に置き、RGB `.176 .471 .627` の矩形 (48, 84, 192 × 48) を描く。2 ページ目は同じ図柄を 1250 × 1250 画素、8 bit、DeviceRGB の画像にして 300 × 300 pt で全面に置く（300 ppi）。種別一覧が文字と塗りと画像を分けて数えることを確かめた。
- `15-clipping-versus-crop.pdf`: 2 ページ。1 ページ目は 800 × 800 画素の RGB 画像を 192 × 192 pt で (52, 52) に置き、(100, 100) からの 48 pt 四方でクリップする。2 ページ目は、同じ部分を 200 × 200 画素の画像として 48 × 48 pt で (100, 100) に置く。どちらも実効 300 ppi で、画像の寸法の報告がクリッピングの前の配置寸法になることを確かめた。
- `16-xref-normal.pdf`: 1 ページ、16 pt の Helvetica で `Cross-reference offset control` を (36, 156) に置く。正常な xref の対照。PDF/A-2b のプロファイルで個別の違反が出ることを確かめた。
- `16-xref-offset-plus-one.pdf`: `16-xref-normal.pdf` の `startxref` の値だけを 1 大きくし、xref 表の 1 バイト先を指すようにしたもの（ファイルの長さは同じ）。解析が文書構造の壊れを知らせて止まることを確かめた。
- `17-audit-trail-input.pdf`: 1 ページ、CMYK `1 0 0 0` の 120 × 40 の矩形を (60, 110) に置くだけ。監査証跡を別名保存する操作の入力で、「監査追跡を埋め込めませんでした。」が出て証跡入りの PDF が得られなかった。

## acrobat-preflight-fixtures/followup

[Acrobat のプリフライト](2026-12-05-acrobat-preflight.md) の追試の表とフィックスアップの節で使った。
pypdf の fixture は MediaBox が `[0 0 300 200]` で、Helvetica と Courier は埋め込まない。

- `18-custom-text-size-and-font.pdf`: PDF 1.3、6 ページ、Title `Text size and base font controls`。各ページに `Sample` を (50, 100) に 1 箇所置く。1 から 3 ページ目は Helvetica の 4、5、6 pt、4 から 6 ページ目は Courier の 4、5、6 pt。注釈、XMP、トレーラーの `/ID` は無い。文字の大きさと書体の条件を組み合わせた独自のチェックを確かめた（1 ページ目の Helvetica 4 pt だけが該当）。fixture 38、39、41 はこの fixture を元にする。
- `19-rich-black-text-matrix.pdf`: PDF 1.3、8 ページ、Title `Process black controls`。各ページに Helvetica の文字を (50, 100) に 1 箇所置く。1 から 6 ページ目は 10 pt で、CMYK はページ順に `0 0 0 1`、`.6 0 0 1`、`.6 .4 .4 1`、`.6 .4 .4 .95`、`.6 .4 .4 .5`、`1 1 1 1`。文字列は色を表す `K only`、`C60 K100`、`C60 M40 Y40 K100`、`C60 M40 Y40 K95`、`C60 M40 Y40 K50`、`CMYK 100 percent each`。7 と 8 ページ目は `.6 0 0 1` で、15 pt の `C60 K100 15 pt` と 14.9 pt の `C60 K100 14.9 pt`。リッチブラックの文字のチェックが K 100% だけを検出することを確かめた。
- `20-page-box-objects.pdf`: PDF 1.3、1 ページ、Title `Inside, crossing and outside page boxes`。TrimBox `[50 40 240 160]`、BleedBox `[35 25 255 175]`。CMYK `0 .75 1 0`（橙）の矩形 (70, 60, 35 × 35) を仕上がりの内に、`.8 0 .7 0`（緑）の矩形 (225, 60, 30 × 35) を仕上がりの右の線をまたいで、`.8 .5 0 0`（青）の矩形 (265, 60, 25 × 35) を裁ち落としの外で MediaBox の内に置く。ページボックスとの位置関係の検出と、ボックスの外の物を消すフィックスアップを確かめた。
- `20-acrobat-default-outside-bleed.pdf`: `20-page-box-objects.pdf` に、「プリプレス、カラーおよび透明度」ライブラリのトンボと裁ち落としの外の物を除くフィックスアップを既定の設定で適用して保存したもの。PDF 1.3 のまま、CropBox と `/Rotate 0`、XMP、C2PA のマニフェストが加わった。3 個の矩形と 3 種のボックスは保存前と同じで、何も消えなかった。
- `21-rgb-and-text-fixups.pdf`: PDF 1.3、1 ページ、Title `RGB and live text`、ボックスは fixture 20 と同じ。DeviceRGB `.1 .45 .84` の矩形 (50, 50, 85 × 60) と、黒 `0 0 0 rg` の 20 pt の Helvetica の `Outline sample` を (50, 130) に置く。アウトライン化と CMYK への変換のフィックスアップの入力。
- `21-acrobat-outlined.pdf`: fixture 21 に必須ライブラリの「フォントをアウトラインに変換」を適用したもの。文字は `BT`/`Tj` のまま残り、フォントは Type 1 の Helvetica から TrueType の Helvetica（FontDescriptor の名前は Arial、埋め込まない）に変わった。描画は変わらなかった。
- `21-acrobat-cmyk-fogra39.pdf`: fixture 21 に「特色 (Coated FOGRA39) はそのままで CMYK に変換」を適用したもの。矩形は DeviceCMYK `.909 .492 0 0`、文字は `0 0 0 1` になり、FOGRA39 の ICC プロファイル（約 650KB）を持つ `GTS_PDFX` の出力インテントが加わった。
- `22-glyph-width-matched.pdf`: PDF 1.4、1 ページ、MediaBox `[0 0 300 300]`、Title `Embedded TrueType glyph width control`。fixture 11 と同じ調査用 TrueType（`AAAAAA+ResearchGlyphControl-Regular`、埋め込み）の文字 A（コード 1）を 60 pt で (50, 150) に置く。PDF の `/Widths` とフォント内のアドバンス幅はともに 600。
- `22-glyph-width-mismatch.pdf`: 上と同じで、PDF の `/Widths` の A の幅だけを 900 にしたもの（フォント内は 600 のまま）。文字幅の不一致の検出を確かめた。
- `22-acrobat-outlined.pdf`: `22-glyph-width-matched.pdf` にアウトライン化を適用したもの。文字の描画とフォントのリソースが消え、A の形は塗りのパス（例: `50 153 m 74 153 l 74 189 l 50 189 l h f`）として残った。
- `04-acrobat-spot-flattened.pdf`: fixture 04 に必須ライブラリの「透明を統合 (高解像度)」を適用したもの。PDF 1.4 のまま、特色 `Test Orange` は Separation のまま残り、濃度 0.349、不透明度 1 の塗りに分割された。重なりの部分は `0.651 0 0 0` の CMYK と特色の濃度 0.349 をオーバープリント（`/OP true`、`/op true`、`/OPM 1`）で重ねる形になり、AcroForm と ZapfDingbats が加わった。

## acrobat-preflight-fixtures/fixups

- `06-hairlines-acrobat-min-014.pdf`: fixture 06 に「最小線幅を 0.14 pt に設定」を適用して保存したもの。元の線幅の命令を残したまま、各線の直前に `.14 w` を加え、有効な線幅は 0.14、0.14、0.14、1 pt になった。C2PA のマニフェストが加わった。
- `08-link-and-form-acrobat-flattened.pdf`: fixture 08 に「注釈とフォームフィールドの統合」を適用して保存したもの。Link 注釈、Widget 注釈、`/AcroForm` が消え、入力欄の外観は Form XObject（`/XO1` を (36, 405) に置く）としてページの内容に入った。描画は元と画素単位で一致した。

## acrobat-preflight-fixtures/final-sweep

[Acrobat のプリフライト](2026-12-05-acrobat-preflight.md) の最後の追試で使った。
特に書かないかぎり、pypdf か手書きの fixture で、MediaBox は `[0 0 300 200]` である。

- `20-acrobat-removed-outside-trim.pdf`: fixture 20 に、ページ領域の外のオブジェクトを削除するフィックスアップのうち、仕上がり領域を基準にする項目を適用したもの。仕上がりの外の青い矩形だけが消え、橙と緑の矩形と 3 種のボックスは残った。
- `23-size-and-rotation.pdf`: PDF 1.3、5 ページ、Title `Page size and rotation controls`。各ページの TrimBox は MediaBox と同じで、K 100% の 30 × 30 の矩形を (100, 100) に置く。MediaBox は 1 と 2 ページ目が 300 × 400、3 ページ目が 400 × 300、4 ページ目が 300 × 400 に `/Rotate 90`、5 ページ目が 301 × 400。ページ寸法と向きの混在の検出を確かめた。
- `24-visible-and-hidden-objects.pdf`: PDF 1.7、1 ページ、Title `Visible CMYK and hidden RGB layers`。カタログに `/OCProperties` を持ち、既定で表示するオプショナルコンテンツ `Visible` と、既定で隠す `Hidden` の 2 グループを定義する。`Visible` の中に CMYK `0 .75 1 0` の矩形 (25, 50, 90 × 100)、`Hidden` の中に RGB `1 0 0` の矩形 (175, 50, 90 × 100) を置く。隠れたレイヤーの RGB が検査に数えられるかを確かめた。
- `25-rich-black-k-boundary.pdf`: PDF 1.7、6 ページ、Title `K component threshold controls`。10 pt の Helvetica の文字を (30, 100) に置き、CMY を `.6 .4 .4` に固定して、K をページ順に 0.96、0.97、0.98、0.99、0.999、1 にする。文字列は `K 0.96` のように K の値を書く。リッチブラックのチェックの K のしきい値を確かめた。
- `25-acrobat-pdf14.pdf`: fixture 25 に「PDF 1.4 として保存」を適用したもの。ヘッダーが `%PDF-1.4` になり、フォントリソースの名前が `/F1` から `/T1_0` に変わった。描画と CMYK の値は同じ。
- `26-pdfe1-declared.pdf` と `26-pdfe1-undeclared.pdf`: 手書きの PDF 1.6、1 ページ、Title `Engineering format control`、Producer `Golem research fixture`。CalGray の色空間 `/CG` で灰 0.32 の矩形 (40, 50, 220 × 90) を塗る。宣言ありの版だけが、文書情報と XMP に `pdfe:ISO_PDFEVersion` = `PDF/E-1` を持つ。PDF/E-1 の検査が宣言の有無で変わるかを確かめた。
- `27-pdfx1a-declared.pdf` と `27-pdfx1a-undeclared.pdf`: pypdf の PDF 1.3、1 ページ、Title `Press format control`。TrimBox `[12 12 288 188]`、BleedBox `[6 6 294 194]`、DeviceCMYK `0 .7 1 0` の矩形 (40, 50, 220 × 90)、FOGRA39 の ICC プロファイルを持つ `GTS_PDFX` の出力インテント、`/Trapped /False`。宣言ありの版だけが文書情報に `GTS_PDFXVersion` = `PDF/X-1a:2001` を持つ。
- `28-rich-black-cmy-boundary.pdf`: PDF 1.3、7 ページ、Title `CMY threshold controls for rich black`。10 pt の Helvetica の文字を (30, 100) に置き、K を 1 に固定して、CMY をページ順に `.029 0 0`、`.030 0 0`、`.031 0 0`、`.02 .02 0`、`.02 .02 .02`、`0 .031 0`、`0 0 .031` にする。文字列は `CMY .029 0 0` のように値を書く。CMY の各成分と合計のしきい値（3%）を確かめた。
- `29-pdfa3b-declared.pdf`: 手書きの PDF 1.7、1 ページ、Title `Archive format control`。fixture 26 と同じ CalGray の矩形を持ち、XMP に `pdfaid:part` = 3、`pdfaid:conformance` = B を持つ。PDF/A-3b のプロファイルでエラーが 0 件になることを確かめた。
- `30-pdfa4e-declared.pdf`: 手書きの PDF 2.0、1 ページ。同じ CalGray の矩形と、XMP の `pdfaid:part` = 4、`pdfaid:conformance` = E、`pdfaid:rev` = 2020。
- `31-pdfa4-base-declared.pdf`: fixture 30 から `pdfaid:conformance` を除いたもの（PDF/A-4 の基本の宣言）。
- `32-pdfx6-declared.pdf`: 手書きの PDF 2.0、1 ページ。ボックスと DeviceCMYK `0 .7 1 0` の矩形は fixture 27 と同じで、FOGRA39 の出力インテント（ICC は Adobe 配布の Coated FOGRA39、約 480KB）と、XMP の `pdfxid:GTS_PDFXVersion` = `PDF/X-6`、作成日などを持つ。
- `33-page-width-delta-2pt.pdf` と `33-page-width-delta-2-1pt.pdf`: PDF 1.3、2 ページ、Title `Page width and orientation control`。各ページの TrimBox は MediaBox と同じで、K 100% の 30 × 30 の矩形を (100, 100) に置く。1 ページ目は 300 × 400、2 ページ目は幅だけが 302 または 302.1。ページ寸法の差の許容値（2 pt）を確かめた。
- `34-page-rotation-same-display.pdf`: 同じ形で、1 ページ目は 300 × 400、2 ページ目は 400 × 300 の MediaBox に `/Rotate 90`（表示の向きは 1 ページ目と同じ）。
- `35-printable-empty-glyph.pdf`: PDF 1.3、3 ページ、Title `Visible B, empty B, and empty space controls`。調査用の TrueType を 2 本埋め込む。`PrintableGlyphControlDrawn` は B に輪郭を持ち、`PrintableGlyphControlEmpty` は B を輪郭の無いグリフにする。60 pt で (70, 70) に、1 ページ目は Drawn の B（コード 0x42）、2 ページ目は Empty の B、3 ページ目は空白（コード 0x20）を置く。印字できるコードの空グリフの検出を確かめた。
- `36-pdfa4e-f-declaration.pdf`、`36-pdfa4e-no-revision.pdf`、`36-pdfa4e-part-three.pdf`: fixture 30 の XMP だけを変えたもの。順に `pdfaid:conformance` を F に、`pdfaid:rev` を削除、`pdfaid:part` を 3 に変えた。Acrobat と veraPDF の判定の違いを確かめた。
- `37-pdfa4e-wrong-revision.pdf`: fixture 30 の `pdfaid:rev` を 2019 にしたもの。
- `38-acrobat-resaved-no-annotations.pdf`: fixture 18 を Acrobat で別名保存したもの。CropBox と `/Rotate 0`、XMP（`xmpMM:DocumentID` = `uuid:f2adf403-bf2b-8a45-b64b-64e1f7c3c08d`）、トレーラーの `/ID` = `1992B0B032E641AB994B6B93F4C6E024`（2 要素とも同じ）が加わった。注釈は無い。この版では監査証跡を埋め込めた。
- `39-audit-control-neither.pdf`、`39-audit-control-xmp.pdf`、`39-audit-control-id.pdf`、`39-audit-control-both.pdf`: fixture 18 と同じヘッダー、描画、フォント辞書を持ち、fixture 38 の XMP と `/ID` を、順に両方なし、XMP だけ、`/ID` だけ、両方ありで加えたもの。監査証跡の埋め込みに要る要素を切り分けた。
- `40-cidfont-glyph-contours.pdf`: PDF 1.4、4 ページ。fixture 35 の 2 本の TrueType を Type 0 と CIDFontType2 から参照し、2 バイトのコードで 60 pt の文字を (70, 70) に置く。ページ順に Drawn の B（CID 2）、Empty の B（CID 2）、空白（CID 1）、`.notdef`（CID 0）。ToUnicode は順に B、B、空白、Z。
- `41-minimal-xmp-packet.pdf` と `41-minimal-xmp-xml-only.pdf`: fixture 18 の描画に、`dc:format` = `application/pdf` だけを持つ短い XMP を付けたもの。前者だけが `<?xpacket begin=… id="W5M0MpCehiHzreSzNTczkc9d"?>` と `<?xpacket end="w"?>` で包む。トレーラーに `/ID` は無い。
- `42-multi-hit-report-range.pdf`: PDF 1.4、6 ページ。高さはすべて 120 pt、幅はページ順に 144、160、176、192、208、224 pt。1、3、6 ページ目に黒 `0 g` の 40 × 40 の矩形を (20, 20) に置き、2、4、5 ページ目は空白。空白ページが複数あるときのレポートの範囲を、幅でページを同定して確かめた。
- `43-acrobat-resaved-white-overprint.pdf`: fixture 07 を Acrobat で別名保存したもの（内容は fixture 07 と同じで、CropBox と XMP が加わった）。監査証跡の保存と、プロファイルのダイジェストの照合を確かめた。
- `44-cidfont-aligned-glyph-contours.pdf`: fixture 40 のフォントの `loca` の各オフセットを 4 バイト境界にそろえ、輪郭の無いグリフにもゼロ輪郭のヘッダーを置いたもの。オフセットは Drawn が 0、28、40、68、Empty が 0、28、40、52。描画と抽出される文字は fixture 40 と同じ。
- `45-cidfont-alignment-only.pdf`: fixture 40 のオフセットだけを 4 バイト境界にそろえ、ゼロ輪郭のヘッダーは置かないもの。
- `46-cidfont-empty-nonterminal-glyph.pdf`: fixture 45 の Empty のフォントの末尾に、ページが参照しない輪郭グリフを加えたもの。輪郭の無い B の区間は長さ 0 で、オフセットは 0、28、28、28、56。
- `47-spot-and-rgb-colour-control.pdf`: fixture 12 の各ページに、DeviceRGB `.10 .45 .84` の 90 × 56 の矩形を (42, 206) に 1 個ずつ加えたもの（ReportLab、PDF 1.3）。
- `47-acrobat-cmyk-spot-preserved.pdf`: fixture 47 に「カラーを Coated FOGRA39 に変換 (特色を維持)」を適用したもの。RGB の矩形が DeviceCMYK `.827 .531 0 0` になり、FOGRA39 の出力インテントが加わった。特色の 2 版と濃度 0.8 は残り、代替色の関数は型 4 から型 0 に変わった。
- `48-cidfont-swapped-tounicode.pdf`: fixture 46 の非圧縮の ToUnicode で、B と空白の対応だけを同じ長さの置換で入れ替えたもの。抽出される文字は順に空白、空白、B、Z になる。描画、フォント、相互参照の位置は変えない。
- `49-golem-river-guide-acrobat-outlined.pdf`: 実用 fixture の案内冊子（`practical/golem-japanese-river-guide.pdf`）に、Acrobat の「フォントをアウトラインに変換」を適用したもの。2 ページの文字がすべて塗りのパスになり、構造タグ（`/P <</MCID n>> BDC`）、出力インテント、1600 × 760 画素の画像、不透明度 0.52 の図版は残った。
- `50-image-downsample-ppi-control.pdf`: pypdf の PDF 1.3、5 ページ、MediaBox `[0 0 360 360]`。900 × 600 画素、8 bit、DeviceRGB の画像（R が横方向に、G が縦方向に 0 から 255 へ変わり、B が 44 で一定のグラデーション）を、ページごとに別のオブジェクトとして同じ画素で持つ。1 から 4 ページ目は (30, 200) に 216 × 144、144 × 96、129.6 × 86.4、108 × 72 pt で置き（実効 300、450、500、600 ppi）、5 ページ目は 216 × 144 を (30, 200) に、108 × 72 を (30, 50) に置く。
- `50-acrobat-image-downsampled.pdf`: fixture 50 に「450 ppi を超えるカラー画像を 300 ppi にダウンサンプル」を適用したもの。5 個の画像は 1 個に統合され、画素数は変わらなかった。
- `51-image-downsample-distinct-control.pdf`: fixture 50 と同じ配置で、画像の画素をページごとに変えたもの（R、G の開始値と B の値をページごとにずらしたグラデーション）。
- `51-acrobat-image-downsampled.pdf`: fixture 51 に同じフィックスアップを適用したもの。画像はページ順に 900 × 600、900 × 600、540 × 360、450 × 300、450 × 300 画素になった。5 ページ目の 450 × 300 は 2 箇所で共有され、元が 300 ppi の配置も 150 ppi に下がった。
- `52-image-downsample-unshared-placements-control.pdf`: PDF 1.3、2 ページ、MediaBox `[0 0 360 360]`。各ページで 216 × 144 pt を (30, 200) に、108 × 72 pt を (30, 50) に、別々の画像オブジェクトとして置く。1 ページ目の 2 個は同じ画素、2 ページ目の 2 個は違う画素。
- `52-acrobat-image-downsampled.pdf`: fixture 52 に同じフィックスアップを適用したもの。1 ページ目は 450 × 300 画素の 1 個に統合されて 150 と 300 ppi になり、2 ページ目は 900 × 600 と 450 × 300 の 2 個になった。
- `53-page-labels-range-control.pdf`: fixture 42 の内容と寸法を保ち、カタログの `/PageLabels` で先頭から `i`、`ii`、`iii`、`A-1`、`A-2`、`A-3` のラベルを付けたもの。ページの範囲の指定がラベルと並び順のどちらで解釈されるかを確かめた。

## acrobat-preflight-fixtures/practical

Golem 0.1.0-rc4 で組んだ実用の PDF で、[Acrobat のプリフライト](2026-12-05-acrobat-preflight.md) の実用 fixture の節で使った。
文字はすべて CFF の CID フォント（Type 0 と CIDFontType0、FontFile で埋め込み、サブセット）で、構造タグ、MarkInfo、しおりを持つ。

- `golem-japanese-river-guide.pdf`: 架空の観察路「川沿いの観察路」の利用案内の 2 ページの冊子。PDF 1.6、PDF/X-4（文書情報と XMP の `GTS_PDFXVersion`）、FOGRA39 の出力インテント。MediaBox `[0 0 510.2362 685.9842]`、TrimBox `[45.3543 45.3543 464.8819 640.6299]`（A5、419.5 × 595.3 pt）、BleedBox は仕上がりの外へ 3 mm（8.5 pt）。日本語の本文と見出し、欧文の地点番号（例: `STOP-01`）を 9.2126 pt で組み、Noto Serif JP、Noto Sans JP Bold、Source Serif 4、Source Sans 3 Bold、Source Code Pro を埋め込む。1 ページ目に 1600 × 760 画素の RGB の PNG 地図（ICCBased の sRGB）、2 ページ目に不透明度 0.52 の塗りを含む CMYK の PDF 図版（Form XObject）を置き、`--marks japanese` で日本式のトンボ（特色 `All`）を付けた。SHA-256 は `1f79612b1883ad4e34a893bf9133ce01dc1ec7bdd23b369a4fcf207c61bae4bb`。
- `golem-japanese-river-guide-acrobat-flattened.pdf`: 上に「透明を統合 (高解像度)」を適用したもの。2 ページ目の図版の不透明度の指定が使われなくなり、AcroForm、Helvetica、ZapfDingbats が加わった。SHA-256 は `78c7c0b82d16a1186970514dccb3521c776d9f11cec4b5fb2f452524fee1a1f8`。
- `golem-developer-manual-head.pdf`: コミット `c6b4236ae4dd780dfb5b4affc7c231d0fe92aa79` の開発者マニュアル（`manual-dev/`）を、トンボなしで組んだ 245 ページの PDF。PDF 1.6、515.9 × 728.5 pt（B5）、ボックスはすべて同じ、出力インテントなし。Noto Sans JP の Regular と Bold、Noto Serif JP、Source Serif 4、Source Sans 3 Bold、Source Code Pro を埋め込み、Link 注釈（1,104 箇所）とページラベルを持つ。SHA-256 は `f7ff49310f4c0e581fc891b3ff2fededb557d2d28b41b2475600f1652bfc30f0`。
- `golem-user-manual-head-adapted.pdf`: 同じコミットの利用者向けマニュアル（`manual/`）を、表スタイルの指定を外し、新しいルビの記法を旧記法に直した一時コピーで組んだ 516 ページの PDF。PDF 1.6、419.5 × 595.3 pt（A5）、ICCBased の画像 3 点と Link 注釈（1,363 箇所）を持つ。152 ページ目に線幅 0.06 mm の下線がある。SHA-256 は `3dd4f70ff799c768278951447a68d00ced712fbd91c8f700efcf91029e27ec40`。

## indesign-sol-followup

Adobe InDesign 22.0（Macintosh）で組み、Adobe PDF Library 18.0 で書き出した PDF で、[InDesign と InCopy](2026-12-05-indesign-and-incopy.md) で使った。
どれも PDF 1.4 で、5 種のボックスは MediaBox と同じ。
文字は K 100% で、ExtGState にオーバープリント（`/OP true`、`/op true`、`/OPM 1`）を持つ。
組む条件と各ページの結果は、同じディレクトリのスクリプト（`*.jsx`）と TSV にある。
PDF を作り直すときは、その JSX を同じ版の InDesign で実行する。

- `indesign-dutch-line-break.pdf`: 38 ページ、A4（595.276 × 841.89 pt）。小塚明朝 Pr6N Regular の 10 pt、行送り 13 pt で、オランダ語の `creëren`、`ministeriële`、`pianootje`、`cafeetje`、`koosjer` と、`cre` の後にソフトハイフンを入れた `creëren` を、自動分綴の有無と行長（例: 20、22、75 pt）を変えて 1 ページに 1 条件ずつ置く。分綴で綴りが変わる箇所（`creë-ren` が `cre-ëren` になるなど）は `ActualText` の Span で原文を保つ。条件と結果は `indesign-dutch-line-break-dom.tsv` と `indesign-dutch-line-break-pdf.tsv`、スクリプトは `indesign-dutch-line-break.jsx`。
- `indesign-french-homograph.pdf`: 80 ページ、A4。Courier New（TrueType、埋め込み）の 10 pt で、フランス語の名詞 `Son président` と動詞 `Ils président` を、ソフトハイフンの有無（`noun`、`noun-shy`、`noun-both`、`verb`、`verb-shy` の 5 種）、段落と単数行の 2 種のコンポーザー、8 種の行長（47 から 79 pt）で組む。条件は `indesign-french-homograph.tsv`、スクリプトは `indesign-french-homograph.jsx`。
- `indesign-portuguese-line-break.pdf`: 99 ページ、270 × 128 pt。小塚明朝 Pr6N の 10 pt で、`ex-alferes`、`serená-los-emos`、`vice-almirante` を、U+002D、U+2011、U+00AD の 3 種の書き方、pt-PT、pt-BR、en-US の 3 言語、複数の行長（20 から 110 pt）で組む。行の頭にハイフンを再掲するかを確かめた。条件は `indesign-portuguese-line-break.tsv`、スクリプトは `indesign-portuguese-line-break.jsx`。
- `indesign-shy-before-nb.pdf`: 8 ページ、270 × 128 pt。`serená-los-emos` の 2 箇所のハイフンを U+00AD と U+2011 の並びで書き、pt-PT と en-US で、行長 36、43、55、110 pt に組む。U+2011 の字形は `ActualText` = U+2011 の Span に入る。条件は `indesign-shy-before-nb.tsv`、スクリプトは `indesign-shy-before-nb.jsx`。
- `tcy-left-ruby-fulleights-adobe-short.pdf` と `tcy-left-ruby-fulleights-adobe-long.pdf`: 4 ページ、270 × 128 pt。小塚明朝 Pr6N の 10 pt の縦組みで、`子丑寅甲乙丙丁` の後に全角の `８８８８８８８８` の縦中横を置き、その左にルビ（5 pt、別の色）を付ける。ルビの読みは short が 6 字、long が 9 字。4 ページは行送り 14、21、38、44 pt で、ぶら下げあり。本文とルビの画素の重なりを確かめた。条件は `tcy-left-ruby-forms.tsv`。
- `incopy-tracked-copyfit/before.pdf`、`pending.pdf`、`after.pdf`: どれも 4 ページ、A4。InDesign で枠に小塚明朝 Pr6N の 13 pt の `語` を組み、InCopy の変更の追跡で 4 字の追加または削除を保留にした文書を、編集前、保留中、承認または却下の後に書き出したもの。4 ページは追加の承認、追加の却下、削除の承認、削除の却下に当たる。どの PDF も各ページに 7 字だけを印字する（`語` × 7 を (52.5, 801.89) から）。条件と計測は `design.tsv`、`copy.tsv`、`pdf-counts.tsv`、スクリプトは `run.jsx`。
