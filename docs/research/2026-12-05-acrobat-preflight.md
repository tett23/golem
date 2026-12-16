# Acrobat Pro のプリフライト調査

2026 年 12 月 5 日に、macOS 27.0 の Acrobat Pro 26.003.22110 で、自作 PDF、Golem 0.1.0-rc4 の出力、公開 PDF を検査した。
自作 PDF の XML レポートに記録されたプリフライトエンジンは 18.6.0 (276) x64 だった。
Golem のマニュアルと実装の参照に使ったリポジトリのコミットは `c6b4236ae4dd780dfb5b4affc7c231d0fe92aa79` である。

## 入稿用の検査で確認した運用上の違い

| 操作 | 実機で確認した結果 |
| --- | --- |
| Golem と Acrobat で同じ PDF を検査 | 日本語の案内冊子、利用者向けマニュアル、開発者向けマニュアルで、同じ SHA-256 の PDF を検査した。[比較結果](#日本語の案内冊子と-golem-のマニュアル) |
| ページ範囲を限定したレポート | fixture 42 の PDF レポートは概要から詳細への参照先にずれがあり、XML レポートは空白の 2、4、5 ページを正しく参照した。[XML との比較](#ページ範囲を限定した-xml-レポートの参照先) |
| 監査追跡のダイジェスト照合 | 同じ監査付き PDF でも照合前に選んだライブラリで結果が変わった。同じライブラリ内で複製の重大度だけを変えた試験でも、編集前の PDF は一致から不一致になった。[ライブラリの切り替え](#アクティブなライブラリを切り替えたダイジェスト照合) [同じライブラリでの対照](#所属ライブラリ内で組み込みプロファイルを複製した対照) |
| RGB 画像のダウンサンプル | 同じ画素データを 300 ppi と 600 ppi で配置した対照は、処理後に 150 ppi と 300 ppi になった。共有画像を使ったfixture 51 は、再検査でも 150 ppi の配置を検出した。[画像を別オブジェクトにした対照](#同じ画素データを持つ別々の画像を配置した対照) [試料 51 の再検査](#ダウンサンプル後の低解像度の検出) |
| 複数 PDF の検査 | ガイド付きアクションでは個別検査と同じ結果を得た。XML の保存先を指定したドロップレットでは振り分け結果を得られなかった。[ガイド付きアクション](#ガイド付きアクションの設定画面と処理結果) [ドロップレット](#xml-の保存先を指定したドロップレットの再試験) |

## 操作と判定の読み方

PDF を開き、macOS では `Command+Shift+X` でプリフライトを開く。
今回は「必須」ライブラリの「デフォルト」で、名前を検索してプロファイルを選んだ。
プロファイルはチェックとフィックスアップをまとめた実行単位で、チェックは条件に合う箇所を報告し、フィックスアップは PDF を変更する。
名前に「変換」が付くプロファイルでも、「解析」を押すと検査だけが走る。
「解析してフィックスアップ」を選んだ実験では、変更後の PDF を別名で保存し、開き直して再解析した。
[Adobe のプロファイルの説明](https://helpx.adobe.com/acrobat/using/preflight-profiles-acrobat-pro.html)

結果の先頭にファイル名と解析したページ範囲が出る。
結果のツリーは規則ごとに該当箇所をまとめ、展開するとページ、対象オブジェクト、条件や測定値が出る。
結果にはエラー、警告、情報があり、印刷品質の調査では何を調べるプロファイルかを併記する必要がある。
たとえば実効解像度の一覧は、検出した低解像度画像を情報として表示した。

## 規格の検査と修正

| 入力 PDF | プロファイルと操作 | Acrobat で確認した結果 |
| --- | --- | --- |
| 自作の印刷対照、2 ページ | PDF/X-4 (Coated FOGRA39) に変換 → 解析 | エラー 8 種。出力インテント、PDF/X-4 エントリ、トラッピング宣言、XMP、アクション、仕上がりサイズまたはアートサイズ、印刷範囲内の注釈、フォント埋め込み |
| 同じ内容に TrimBox と BleedBox を追加した対照 | 同上 | 仕上がりサイズまたはアートサイズの欠落だけが結果から消えた。PDF/X-4 の判定は引き続きエラー |
| Golem の英語の雛形、出力インテントなし。既定と `prod` の 2 通り | 同上 | 両方で出力インテント、PDF/X-4 エントリ、XMP の欠落に関するエラー |
| Golem の同じ雛形、FOGRA39 を指定して `--profile prod --marks japanese` | 同上 | エラーと警告は 0 件。Golem のプリフライトもエラー 0 件、警告 0 件 |
| 出力インテントなしの Golem `prod` を Acrobat で変換 | 同プロファイルの「解析してフィックスアップ」で保存した後、同プロファイルで再解析 | エラーと警告は 0 件。pypdf で XMP および `/S /GTS_PDFX` と `/OutputConditionIdentifier (FOGRA39)` を確認 |
| 公開の veraPDF PDF/A-2b 合格サンプル、1 ページ | PDF/A-2b への変換 → 解析 | エラーと警告は 0 件 |
| ReportLab のテキストフィールド付き自作 PDF、1 ページ | 同上 | PDF/A エントリと XMP の欠落、ストリーム辞書の書式、デバイス色と出力インテント、フォント埋め込みに関するエラー |
| 自作の印刷対照、2 ページ | PDF/UA-1 への準拠を確認 (構文チェックのみ) → 解析 | 自然言語、リンクの `Contents`、`DisplayDocTitle`、XMP、タブ順、フォント埋め込みなどのエラー |
| Golem の画面用 PDF、PDF/UA 宣言なし | 同上 | XMP メタデータエントリが見つからないというエラー |
| Golem の同じ雛形の画面用 PDF、`manifest.toml` の `[targets.pdf-screen]` に `pdfua = "1"` を指定 | 同上 | エラーと警告は 0 件 |
| Adobe 公開の Creative Suite 6 Printing Guide、149 ページ | 同上 | 自然言語、タグ付けされていないコンテンツ、図の代替説明、PDF/UA 識別子などのエラー。pypdf では構造ツリーと XMP が存在した |

出力インテントは、PDF が前提にする印刷条件を記録する。
FOGRA39 の実験では Acrobat が変換時に埋め込んだ ICC プロファイルを、同じ Golem 雛形の `style.toml` の `[color]` の `intent` に指定した。
設定とトンボをそろえた Golem の事前検査と PDF ビルドは、SHA-256 がともに `f367de828bcb7bebc5729ce3a6a8585ea8dd15a552b8d39326bc2d7271c5c436` だった。
`prod` 指定だけで出力インテントが決まらないのは、印刷条件を雛形で決めていないためである。
[出力のマニュアル](../../manual/chapters/06-output.gm) [golem-cli ADR 0006](../golem-cli/adr/0006-preflight.md)

PDF/UA-1 のプロファイルは構文を自動で検査する。
同じファイルにタグと XMP があっても、識別子、言語、代替説明などを個別に検査する。
読み上げ順や代替説明の妥当性を確かめるには、内容に基づく確認も必要になる。
[PDF Association の Matterhorn Protocol](https://pdfa.org/resource/the-matterhorn-protocol/)

公開 PDF は次の配布元から取得した。

- veraPDF の `6-2-4-2-t02-pass-b`。SHA-256 は `d854fd6ab254fad7684f5ebd6ffee3c5e4f773ebb314455fbd2298a6239df842`。[veraPDF Corpus の PDF](https://raw.githubusercontent.com/veraPDF/veraPDF-corpus/master/PDF_A-2b/6.2%20Graphics/6.2.4.2%20ICCBased%20colour%20spaces/veraPDF%20test%20suite%206-2-4-2-t02-pass-b.pdf)
- Adobe の Creative Suite 6 Printing Guide。SHA-256 は `44407a1e1c10f004343fe48acdfa7b31ca9b13d07d9b9c3997c5484355ed6e`。[Adobe の公開 PDF](https://helpx.adobe.com/content/dam/help/en/indesign/pdf/CS6_PrintGuide.pdf)

## 印刷品質の調査と結果の書き出し

自作の印刷対照を「ページオブジェクトを一覧表示 (オブジェクトのタイプ別)」で解析すると、2 ページのテキスト 2 件、1 ページ目の注釈 1 件、線のベクトル 1 件、塗りのベクトル 3 件、色画像 1 件が出た。
画像の行を展開すると、1 ページ目、144 × 144 pt、30.0 ppi、RGB と出た。
元の画像は 60 × 60 画素なので、紙面上の 2 × 2 インチで割った値と一致した。
PDF/X-4 プロファイルの同じファイルのエラー一覧には、画像解像度の項目が出なかった。

「透明オブジェクトを一覧表示」は、自作の印刷対照でアルファ値が 1.0 未満の塗りを検出した。
「透明を統合 (高解像度)」を適用して別名保存すると、同じ一覧の再解析で問題なしになった。
ファイルは 2,889 バイトから 52,192 バイトに増えた。
この実験で確かめたのは透明オブジェクトの検出結果で、特色の版や外観の同一性は未確認である。

結果画面の「レポートを作成」は PDF、XML、テキストの 3 形式を提示した。
自作の印刷対照の PDF/X-4 解析結果を XML に保存し、ページ寸法、リンクの矩形と URI、CMYK と `Test Orange` の 5 版、60 × 60 画素の画像、埋め込まれていない Type 1 フォントを確認した。
XML の `profile_info` に規則定義と条件が、`results` に該当した 8 規則の `hits` が入っていた。
この節の初期 fixture、修正後の PDF、XML レポートは一時ファイルとして使った。
[Adobe のレポートの説明](https://helpx.adobe.com/acrobat/using/preflight-reports-acrobat-pro.html)

## 異常を作り込んだ検査用 PDF 10 本

入稿時に見落としやすい性質を、ReportLab で別々のファイルに作り込んだ。
01 のページボックスは pypdf で設定した。
10 本はいずれも pypdf の厳格モードで再オープンでき、ページの合計は 12 だった。
各ファイルは以下のリンクから開ける。

| PDF | 作り込んだ異常と対照 | 確認する箇所 |
| --- | --- | --- |
| [01 ページサイズを超える塗り足し](2026-12-14-fixture-pdfs.md "acrobat-preflight-fixtures/01-bleed-outside-media.pdf") | MediaBox は `[0 0 360 504]`、TrimBox は `[20 20 340 484]`、BleedBox は `[-20 -20 380 524]` | MediaBox と BleedBox の包含関係 |
| [02 埋め込みのないフォント](2026-12-14-fixture-pdfs.md "acrobat-preflight-fixtures/02-unembedded-fonts.pdf") | Helvetica と Courier の文字があり、どちらもフォントプログラムの埋め込みなし | フォント名と埋め込みの有無 |
| [03 実効解像度 1 ppi](2026-12-14-fixture-pdfs.md "acrobat-preflight-fixtures/03-one-ppi-rgb.pdf") | 4 × 4 画素の DeviceRGB 画像を 288 × 288 pt で配置 | 0 より大きく 100 ppi 以下の画像と、その実測値 |
| [04 透明な特色](2026-12-14-fixture-pdfs.md "acrobat-preflight-fixtures/04-transparent-spot.pdf") | 不透明な CMYK の矩形に、アルファ値 0.35 の特色 `Test Orange` を重ねた | 透明な塗りと特色の版 |
| [05 総インキ量 400%](2026-12-14-fixture-pdfs.md "acrobat-preflight-fixtures/05-four-hundred-percent-ink.pdf") | CMYK の 4 成分が各 100% の矩形と、K だけ 100% の矩形 | 実効インキ総量が 340% を超える箇所。400% は PDF 内の成分値の和 |
| [06 ヘアライン](2026-12-14-fixture-pdfs.md "acrobat-preflight-fixtures/06-hairlines.pdf") | 幅 0、0.01、0.1、1 pt の線を 1 本ずつ配置 | 0.124 pt 未満の線と、0.25 pt 未満で複数の色材を使用する線 |
| [07 白のオーバープリント](2026-12-14-fixture-pdfs.md "acrobat-preflight-fixtures/07-white-overprint.pdf") | 青の地に CMYK が全成分 0 の矩形を 2 個配置。左だけ塗りのオーバープリントあり、`OPM = 1` | 白のオーバープリント。検出対象は左側 |
| [08 リンクとフォーム](2026-12-14-fixture-pdfs.md "acrobat-preflight-fixtures/08-link-and-form.pdf") | テスト用 URL に向くリンク注釈と、入力欄の Widget 注釈を同じページ内に配置 | 注釈の種類、リンクのアクション、フォームの有無 |
| [09 1 pt の 4 色文字](2026-12-14-fixture-pdfs.md "acrobat-preflight-fixtures/09-one-point-four-ink-text.pdf") | 1 pt の 4 色文字と 14 pt の K だけの文字 | サイズと色版数を組み合わせたチェック |
| [10 寸法混在と空白ページ](2026-12-14-fixture-pdfs.md "acrobat-preflight-fixtures/10-mixed-and-blank-pages.pdf") | 360 × 504 pt の縦、72 × 72 pt の空白、504 × 360 pt の横を混在。3 ページ目の矩形がページの左と下にはみ出す | ページ寸法、空白、ページ外にはみ出すオブジェクト |

### 10 本を結合したときの結果

10 本を Acrobat で開き、ファイル番号順に pypdf で束ねた 12 ページの検査用コピーも作った。
以下のページ番号は検査用コピー上の番号で、01 から 09 はファイル番号と同じ、10 は 10 から 12 ページ目に対応する。
結合後もページボックス、リンク、フォームフィールドを再読込して確認した。
文書 ID や XMP などの文書全体にかかる結果は、検査用コピーに対する判定である。

| 解析プロファイル | 観測結果 |
| --- | --- |
| PDF/X-4 (Coated FOGRA39) に変換 | エラー 10 種。01 のはみ出した BleedBox をボックスの入れ子の不整合として検出した。02 の文字 2 件と、08 と 09 の非埋め込み文字を検出した。08 のリンク注釈とフォームフィールドを別の規則で検出した。仕上がりサイズまたはアートサイズの欠落は 2 から 12 ページ目に出た |
| ページオブジェクトを一覧表示 (オブジェクトのタイプ別) | 03 を 3 ページ目の 288 × 288 pt、1.0 ppi、RGB 画像と表示した。全体で注釈 1 件、テキスト 5 件、線のベクトル 7 件、塗りのベクトル 7 件が出た |
| 透明オブジェクトを一覧表示 | 04 を 4 ページ目の透明な特色 `Test Orange` と表示した |
| 潜在的なオーバープリントの問題を一覧表示 | 07 の白い矩形のうち、オーバープリントをオンにした 1 件を警告した。該当箇所は 7 ページ目で、CMYK は全成分 0 と表示された。黒の抜きにも別の警告が出た |

今回の PDF/X-4 プロファイルでは、05 の総インキ量、06 の線幅、09 の文字サイズ、10 の寸法混在と空白は専用の結果として出なかった。
06 の線と 09 の文字は種別一覧の対象で、09 はフォント埋め込みのエラーにもなった。
10 のページ寸法は XML のページ情報に出た。

### 10 本を個別に解析した結果

元の PDF を Acrobat の「ウィンドウ」メニューから 1 本ずつ選び、「PDF/X-4 (Coated FOGRA39) に変換」の「解析」を実行した。
結果画面のファイル名とページ範囲を確認した。
全 10 本に共通して、出力インテント、PDF/X-4 エントリ、文書情報と XMP のトラッピング宣言の不一致、XMP の欠落に関するエラーが出た。
共通の 4 種を除いた個別の結果は次のとおりである。

| PDF | 解析範囲 | 共通の 4 種に加えて検出した項目 |
| --- | --- | --- |
| 01 塗り足し | 1 ページ目 | ページボックスの入れ子の不整合 |
| 02 フォント | 1 ページ目 | 仕上がりサイズまたはアートサイズの欠落、フォントの未埋め込み |
| 03 低解像度 | 1 ページ目 | 仕上がりサイズまたはアートサイズの欠落 |
| 04 透明な特色 | 1 ページ目 | 仕上がりサイズまたはアートサイズの欠落 |
| 05 総インキ量 | 1 ページ目 | 仕上がりサイズまたはアートサイズの欠落 |
| 06 細線 | 1 ページ目 | 仕上がりサイズまたはアートサイズの欠落 |
| 07 白オーバープリント | 1 ページ目 | 仕上がりサイズまたはアートサイズの欠落 |
| 08 リンクとフォーム | 1 ページ目 | アクション、仕上がりサイズまたはアートサイズの欠落、ページ内のフォームフィールド、印刷領域内の注釈、フォントの未埋め込み |
| 09 極小 4 色文字 | 1 ページ目 | 仕上がりサイズまたはアートサイズの欠落、フォントの未埋め込み |
| 10 寸法混在と空白 | 1 から 3 ページ目 | 仕上がりサイズまたはアートサイズの欠落が全 3 ページ |

結合版で出た文書 ID の欠落は、個別の 10 本には出なかった。
個別の全 10 本で出たトラッピング宣言の不一致は、結合版には出なかった。
ページにひも付く検出と、結合で変わりうる文書単位の検出を分けて比較する必要がある。

### 総インキ量、線幅、文字サイズ、寸法、空白の単独チェック

プリフライトのプロファイル画面で虫眼鏡のボタンを選び、単独チェックの一覧に切り替えた。
検索欄の左にあるボタンで全ライブラリ検索を有効にすると、「必須」以外のライブラリのチェックも見つかった。
各チェックを下表の元ファイルに直接適用した。
340% の総インキ量、0.124 pt の線幅、変数で指定する文字サイズのチェックは「Acrobat Pro DC 2015 プロファイル」にあった。
縦横比と空白ページのチェックは「プリプレス、カラーおよび透明度」から選んだ。
[Adobe の全ライブラリ検索の説明](https://helpx.adobe.com/acrobat/using/preflight-libraries-acrobat-pro.html)

| PDF | 単独チェック | Acrobat の結果 |
| --- | --- | --- |
| 05 総インキ量 | 実効インキ総量が 340% を超えている | 1 ページ目にエラー 1 件。チェックの説明では、画像を含むオブジェクトを対象に 15 × 15 mm の領域を調べる。400% はfixtureの CMYK 成分の和であり、結果の表示は 340% 超という判定だった |
| 06 細線 | 裁ち落としサイズ内で線幅が 0.124 pt 未満 | 1 ページ目にエラー 3 件。fixtureの 0、0.01、0.1 pt がしきい値未満で、1 pt は上回る |
| 06 細線 | 裁ち落としサイズ内で線幅が 0.25 pt 未満および複数の色材を使用 | 問題なし。fixtureの 4 本はすべて K だけで描いている |
| 09 極小 4 色文字 | テキストが指定したサイズまたはラインアートより小さい | テキストサイズの変数に 5 を指定してエラー 1 件。結果には `txt_size: 5`、1 ページ目の Helvetica 1.0 pt が表示された |
| 09 極小 4 色文字 | 15 pt 未満のテキストでリッチブラックが使用されている | 問題なし。4 色の文字があることはfixtureから確認できる。組み込みチェックがこの色を拾わなかった条件は未確認 |
| 10 寸法混在と空白 | 仕上がりサイズの縦横比が、ヨーロッパの標準的なサイズ (A4、A3 など) と一致しない | 全 3 ページが該当。詳細に 1 ページ目 360 × 504 pt、2 ページ目 72 × 72 pt、3 ページ目 504 × 360 pt と出た。この条件は標準用紙の比率との比較である。[ページ同士の寸法比較](#回転を含むページ寸法) |
| 10 寸法混在と空白 | ページが空である | エラー 1 件。該当は 2 ページ目で、寸法は 25.4 × 25.4 mm と出た |

## Adobe の資料で確認した機能

組み込みプロファイルのほか、単独チェックと単独フィックスアップを選べる。
追加チェックは数値や真偽の条件を組み合わせられるので、小さい文字と複数色のように、同じオブジェクトに複数の条件を掛けられる。
Adobe は、ページ寸法、色空間、総インキ量、オーバープリント、フォント、画像、注釈、PDF の構文と内部構造を検査対象に挙げている。
[印刷工程ツール](https://helpx.adobe.com/acrobat/using/print-production-tools-overview-acrobat.html) [内部構造の調査](https://helpx.adobe.com/acrobat/using/advanced-preflight-inspections-acrobat-pro.html) [チェックの作成と条件の設定](https://helpx.adobe.com/acrobat/using/preflight-profiles-acrobat-pro.html)

フィックスアップには、色空間の変換、細すぎる線の拡幅、裁ち落としや仕上がりのボックス外にあるオブジェクトの除去、PDF バージョンの変更などがある。
このほか、フォントのアウトライン化、注釈とフォームフィールドの統合も実機のプロファイル一覧に出た。
今回の実機では PDF/X-4 に変換し、別の入力で透明を統合した。
ほかの修正の効果は未確認である。
[フィックスアップ](https://helpx.adobe.com/acrobat/using/correcting-problem-areas-preflight-tool.html)

結果画面には、選んだオブジェクトを見るスナップビューと、実行したプロファイルを PDF に記録する監査証跡のボタンがあった。
Adobe の資料によると、元の PDF への結果コメントの埋め込みや、フォントとグリフ、色空間、画像、シェーディングをまとめたインベントリも作れる。
インベントリレポートの作成と監査証跡の保存は、追加試験で試した。
[結果とオブジェクトの表示](https://helpx.adobe.com/acrobat/using/viewing-preflight-results-objects-resources.html) [インベントリの説明](https://helpx.adobe.com/acrobat/using/preflight-reports-acrobat-pro.html)

同じ条件で複数のファイルを処理する機能として、Adobe はドロップレットとプリフライトアクションを案内している。
これらは適否に応じたファイルの振り分けやレポートの保存に使える。
個別解析とドロップレットの比較は、追加試験で試した。
[バッチ処理の説明](https://helpx.adobe.com/acrobat/using/automating-document-analysis-droplets-or.html)

## Golem のプリフライトとの関係

`golem preflight` は原稿から PDF を組み、グリフの欠落、はみ出した行、図版の解像度、細い罫線、総インキ量、特色、フォント埋め込みなどを調べる。
Acrobat のオブジェクト一覧は、生成した PDF 上でページと対象を特定し、画像が実際に何 ppi で置かれたかなどを示す。
今回の Golem 出力では、Golem のプリフライトと Acrobat の PDF/X-4 検査を同じ PDF に対して行えた。
画像解像度の一覧や PDF/UA の構文チェックは、PDF/X-4 の判定とそれぞれ別のプロファイルで確かめた。
[Golem のプリフライト設定](../../manual/appendices/d-preflight.gm) [README の出力の説明](../../README.md#pdf-の出力と入稿)

## Astra が挙げた追加試験の結果

Astra が既存の調査記録と Adobe 資料から立てた試験案をもとに、追加 fixture を作った。
実行したプロファイルと、Acrobat が表示または書き出した結果を次に示す。

| 試験とfixture | 対照の作り方 | Acrobat で確認した結果 |
| --- | --- | --- |
| 11 埋め込みフォントのグリフ。[輪郭なし](2026-12-14-fixture-pdfs.md "acrobat-preflight-fixtures/advanced/11-embedded-empty-glyph.pdf") / [グリフなし](2026-12-14-fixture-pdfs.md "acrobat-preflight-fixtures/advanced/11-embedded-missing-glyph.pdf") | 1 ページ目は輪郭のある A、2 ページ目は B を参照する。輪郭なしの版には空の B があり、グリフなしの版の埋め込みプログラムには A と `.notdef` だけがある | 輪郭なしの版の種別一覧にはテキストが各 1 件出た。「文字は空白ではないが、グリフが空」では両方の版で該当が出なかった。グリフなしの版のインベントリを作成すると Acrobat が予期しないエラーで終了すると表示し、レポートは得られなかった |
| [12 特色名と分版数](2026-12-14-fixture-pdfs.md "acrobat-preflight-fixtures/advanced/12-spot-name-plates.pdf") | 代替色と濃度が同じ特色を 2 箇所に置き、2 ページ目だけ片方の特色名を変えた | 種別一覧では両ページとも塗り 2 件。XML のページ情報では 1 ページ目が `Study Orange` の 1 版、2 ページ目が `Study Orange` と `Study Orange Alt` の 2 版 |
| [13 入れ子の Form XObject](2026-12-14-fixture-pdfs.md "acrobat-preflight-fixtures/advanced/13-nested-form-xobjects.pdf") | 各ページに同じ塗りを 2 回配置。ページ直下、単一の Form XObject、別の Form XObject から参照する入れ子の順 | 種別一覧に各ページ 2 件、合計 6 件の塗りが出た。同じ参照を再利用しても、表示された件数は描画の回数だった |
| [14 ベクトルとラスター](2026-12-14-fixture-pdfs.md "acrobat-preflight-fixtures/advanced/14-objects-versus-raster.pdf") | 1 ページ目に文字とベクトルの矩形、2 ページ目に同様の図柄を 1,250 × 1,250 画素の画像で配置 | 種別一覧は 1 ページ目に文字と塗りを各 1 件、2 ページ目に RGB 画像を 1 件表示した。画像は 300 × 300 pt、実効解像度 300.0 ppi |
| [15 クリッピングとクロップ](2026-12-14-fixture-pdfs.md "acrobat-preflight-fixtures/advanced/15-clipping-versus-crop.pdf") | 1 ページ目は 800 × 800 画素を 48 pt 四方にクリップし、2 ページ目は同じ部分を 200 × 200 画素として格納 | 種別一覧では両ページとも 300.0 ppi。画像の幅と高さは 1 ページ目が 192 × 192 pt、2 ページ目が 48 × 48 pt で、クリッピング前の配置寸法に差が出た |
| 16 xref オフセットの異常。[正常](2026-12-14-fixture-pdfs.md "acrobat-preflight-fixtures/advanced/16-xref-normal.pdf") / [オフセット +1](2026-12-14-fixture-pdfs.md "acrobat-preflight-fixtures/advanced/16-xref-offset-plus-one.pdf") | xref 表を指す `startxref` の値だけを 1 バイト先にずらした | 異常版も内部構造ビューに文書ルートカタログと文書情報が出た。PDF/A-2b プロファイルの解析では、異常版は「文書構造が壊れています。」で停止し、正常版は PDF/A-2b の個別違反を表示した |
| [17 監査証跡](2026-12-14-fixture-pdfs.md "acrobat-preflight-fixtures/advanced/17-audit-trail-input.pdf") | 種別一覧で塗り 1 件が情報として出た場合と、オーバープリントのフルプロファイルで問題なしだった場合の、それぞれで監査証跡を別名保存 | 両方の保存操作の後に「監査追跡を埋め込めませんでした。」と表示された。証跡を含む PDF が得られず、同名で条件が異なるプロファイルのフィンガープリント照合には進めなかった |

11 のグリフなしの版は、PDF 側に A と B の文字コードと Unicode の対応を保った。
埋め込んだフォントプログラムだけから B のグリフとコードの対応を除いた。
別のレンダラーである Poppler では、輪郭なしの版は 1 ページ目だけ黒い矩形を描き、グリフなしの版は両ページとも代替記号を描いた。
グリフなしの版の 1 ページ目を、表示上の正常例としては扱えない。
終了通知の原因は特定していない。
fixture 13 と 15 では、独立したインベントリレポートも後から作成した。
[フォームと画像のインベントリ](#フォームと画像のインベントリ)
[Adobe のインベントリの説明](https://helpx.adobe.com/acrobat/using/preflight-reports-acrobat-pro.html) [Adobe の内部構造の説明](https://helpx.adobe.com/acrobat/using/advanced-preflight-inspections-acrobat-pro.html) [Adobe の監査証跡の説明](https://helpx.adobe.com/acrobat/using/viewing-preflight-results-objects-resources.html)

### 18 個別解析とドロップレット

「潜在的なオーバープリントの問題を一覧表示」を 3 本に個別に適用した。
警告の fixture には既存の 07 を使い、ほかの 2 本には今回作った 16 と 17 を使った。

| 個別解析の対照 | Acrobat の結果 |
| --- | --- |
| [17 単色の矩形](2026-12-14-fixture-pdfs.md "acrobat-preflight-fixtures/advanced/17-audit-trail-input.pdf") | 問題なし |
| [07 白のオーバープリント](2026-12-14-fixture-pdfs.md "acrobat-preflight-fixtures/07-white-overprint.pdf") | 1 ページ目の白いベクトルに警告 1 件 |
| [16 xref オフセットの異常](2026-12-14-fixture-pdfs.md "acrobat-preflight-fixtures/advanced/16-xref-offset-plus-one.pdf") | 「文書構造が壊れています。」で解析が停止した。プロファイル内の個別規則が返すエラーとは別の停止である |

同じプロファイルで、成功とエラーの別々のフォルダーに XML レポートを保存するドロップレットを作った。
PDF を移動する設定はオフにし、3 本のコピーを Finder からドロップレットに渡した。
成功、エラーの両方のフォルダーにレポートが作られなかった。
生成されたアプリを `codesign --verify --verbose=2 ResearchOverprint.app` で調べると、終了コードは 1 で、`invalid signature (code or signature have been modified)` と `In architecture: arm64` が出た。
この環境ではバッチの判定結果や、警告だけの PDF の振り分け先を確認できなかった。
[Adobe のバッチ処理の説明](https://helpx.adobe.com/acrobat/using/automating-document-analysis-droplets-or.html)

## フィックスアップと解析条件の追加試験

Astra が既存の調査から未検証の操作を洗い出し、Terra が Adobe の資料と印刷の実作業記事から操作名を探した。
Sol が既存 fixture に 2 種のフィックスアップを適用し、保存した PDF と元の PDF を比較した。

細線のフィックスアップの検索には、実作業記事に記載の「最小線幅」と「0.14」を使った。
[Adobe のフィックスアップの説明](https://helpx.adobe.com/jp/acrobat/using/correcting-problem-areas-preflight-tool.html) [細線のフィックスアップを探す手掛かり](https://note.com/printmaniacs/n/n915587b9096c)

### 細線の拡幅

Sol は Acrobat で「最小線幅を 0.14 pt に設定」を 06 に適用し、別名で保存した。
全ライブラリ検索で、フィックスアップと「裁ち落としサイズ内で線幅が 0.124 pt 未満」の単独チェックを、ともに「Acrobat Pro DC 2015 プロファイル」から選んだ。
元の PDF の単独チェックでは 1 ページ目に 3 件が出て、修正後は「問題なし」だった。

pypdf でコンテンツストリームを読み、各線を描く時点で有効な線幅を比較した。
元は 0、0.01、0.1、1 pt で、修正後は 0.14、0.14、0.14、1 pt だった。
Acrobat は元の線幅を指定する命令を残し、対象の線の直前で線幅を上書きしていた。
[06 修正済みの PDF](2026-12-14-fixture-pdfs.md "acrobat-preflight-fixtures/fixups/06-hairlines-acrobat-min-014.pdf")

### 注釈とフォームの統合

Sol は Acrobat の「必須」ライブラリの「注釈とフォームフィールドの統合」で、08 を解析してフィックスアップし、別名で保存した。
修正前は単独チェック「インタラクティブなフォームフィールドは許可されない」が 1 ページ目のフォームフィールドを 1 件報告した。

pypdf で修正前後を比較すると、元の PDF にあったリンク注釈と Widget 注釈、文書の `/AcroForm` が修正後に消えていた。
修正後はページリソースに Form XObject が 2 個あり、ページから抽出できる文字列には入力欄の値 `Sample` が含まれた。
Poppler で両方を 96 dpi で描画した画像は、全画素が一致した。
[08 修正済みの PDF](2026-12-14-fixture-pdfs.md "acrobat-preflight-fixtures/fixups/08-link-and-form-acrobat-flattened.pdf")

### 実機で結果を得られなかった比較

08 の修正後に Acrobat のメニューとファイルを開く操作が応答しなくなった。
修正後の単独チェックは未実施で、注釈とフォームが消えたという観測は保存版の構造を読んだ結果である。

| この時点で未実施の試験 | 比較する内容 |
| --- | --- |
| ページボックス外のオブジェクトの除去 | 仕上がり内の矩形、仕上がりの境界をまたぐ矩形、塗り足しの外にある矩形を用意し、選んだボックスと交差範囲が修正にどう影響するかを調べる |
| 解析のページ範囲 | 10 の「ページが空である」を全ページと 1 ページ目だけで実行し、もとの 2 ページ目の該当が対象から外れるか確かめる |
| 文字サイズの変数 | 09 の文字サイズのしきい値を 5 から 0.5 に下げ、1 pt の文字の検出が変わるか確かめる。[その後の実行結果](#解析するページ範囲と文字サイズの変数) |

[Adobe のページ範囲の説明](https://helpx.adobe.com/archive/acrobat/X/pro/acrobat_X_pro_help.pdf#page=453) [Adobe の変数の説明](https://helpx.adobe.com/acrobat/using/preflight-variables-acrobat-pro.html)

## Astra が挙げた未検証項目の優先順

Astra の網羅性の判定では、組み込みの全規則、Acrobat の主要機能、Golem の入稿用途で必要な代表例を分けた。
以下は Golem の入稿用途を優先した試験順である。
組み込み全規則の網羅率を求めるには、対象バージョンの全ライブラリと規則を棚卸しし、各規則に対応する合格例と不合格例が必要になる。
[Adobe のプロファイルの説明](https://helpx.adobe.com/acrobat/using/preflight-profiles-acrobat-pro.html)

| 優先 | Astra が挙げた項目 | 比較する内容 |
| --- | --- | --- |
| 1 | Golem の実用文書 | 日本語本文、複数書体、画像と PDF 図版を持つ印刷用 PDF と、利用者向けと開発者向けのマニュアルをそれぞれ組む。Golem のプリフライトが示した SHA-256 と一致する PDF を Acrobat で解析する |
| 2 | 判定条件の制御 | カスタムチェックの AND 条件、重大度、しきい値の上下、対象ページ範囲を試す。既出の極小 4 色文字がリッチブラックのチェックに該当しなかった条件も調べる |
| 3 | 修正後の外観と版 | 色変換、フォントのアウトライン化、ページボックス外の除去を試す。透明統合では既出の透明オブジェクト数に加えて、描画結果と特色版を比較する |
| 4 | 検査設定の保存と再現 | プロファイルの複製と条件変更、要約、ライブラリやプロファイルの書き出しと読み込みを試す |
| 5 | 結果共有と一括処理 | 正常なfixtureでのインベントリの生成、PDF とテキストのレポート、結果のレイヤー表示、コメントの埋め込み、監査証跡とフィンガープリント、個別とバッチの突き合わせを試す |
| 6 | 内部構造と別の規格 | フォントの内部構造とグリフ幅、PDF の構造表示モード、他の PDF/X と PDF/A の適合レベル、PDF/E を用途別に試す |

### 日本語の案内冊子と Golem のマニュアル

組版と Golem のプリフライトには `~/.local/bin/golem` を使った。
表示されたバージョンは `0.1.0-rc4`、実行ファイルの SHA-256 は `b1c78cb3b72a90cff48e0c863591170b3720240b7ae9c09913096d0f2ee23a66` だった。
`golem build --target pdf --profile prod` と `golem preflight` を同じ入力とトンボの指定で実行した。
プリフライトが報告した SHA-256 とビルドした PDF の SHA-256 が一致したファイルを、Sol が Acrobat の「PDF/X-4 (Coated FOGRA39) に変換」の「解析」で開いた。

案内冊子は、架空の観察路について、日本語の本文と見出し、欧文の地点番号、RGB の PNG 地図、半透明の塗りを含む CMYK の PDF 図版を用意した。
出力には Noto Serif JP、Noto Sans JP、Source Serif 4、Source Sans 3、Source Code Pro の 5 書体を埋め込んだ。
出力インテントには既出の FOGRA39 の ICC プロファイルを指定し、塗り足しを 3 mm に設定して、両コマンドに `--marks japanese` を渡した。
出力 PDF を pypdf で読むと、1 ページ目に 1,600 × 760 画素の画像、2 ページ目に不透明度 0.52 の塗りを含む Form XObject があった。

この実行ファイルは、PDF 図版の色空間に特色がある fixture を `G08010` で拒否した。
拒否した fixture については Golem 出力を組めなかった。
図版の特色を DeviceCMYK に置き換え、透明の塗りを保った版を以下の比較に使った。

マニュアルはコミット `c6b4236ae4dd780dfb5b4affc7c231d0fe92aa79` の作業コピーを使い、トンボ指定を省略した。
開発者向け原稿は奥付のビルド情報だけを生成した。
利用者向け原稿は、実行ファイルが `table-styles` と新しいルビの記法を拒否したため、一時コピーから印刷見本の表スタイル指定を外し、エラーが出たルビを旧記法に置き換えた。
実行ファイルと同名のリリースタグの原稿も、`@import` の記法が合わず、そのままでは組めなかった。
リポジトリのマニュアル原稿と設定の変更は行っていない。

両マニュアルの PDF では、pypdf で埋め込まれた書体を 6 種確認した。
利用者向けには ICCBased の画像が 3 点、開発者向けには PDF の描画オブジェクトとして配置された Form XObject があった。

| PDF とページ数 | SHA-256 | Golem のプリフライト | Acrobat の PDF/X-4 解析 |
| --- | --- | --- | --- |
| 川沿いの観察路 利用案内、2 ページ | `1f79612b1883ad4e34a893bf9133ce01dc1ec7bdd23b369a4fcf207c61bae4bb` | `print` でエラー 0 件、警告 1 件。RGB の PNG 地図に G09008 | 1 から 2 ページを解析し、エラーと警告は 0 件 |
| Golem 開発者マニュアル、245 ページ | `f7ff49310f4c0e581fc891b3ff2fededb557d2d28b41b2475600f1652bfc30f0` | `manual` でエラーと警告は 0 件。`manual-ci` でもともに 0 件で同じ SHA-256 | 1 から 245 ページを解析。出力インテント、PDF/X-4 エントリ、XMP、アクション、印刷領域内の注釈の 5 規則でエラー。注釈は 1,104 箇所 |
| Golem マニュアル、互換修正した利用者向け原稿、516 ページ | `3dd4f70ff799c768278951447a68d00ced712fbd91c8f700efcf91029e27ec40` | `manual` でエラー 0 件、警告 1 件。PDF 上の 152 ページ目の下線に G09018。線幅 0.06 mm、しきい値 0.10 mm | 1 から 516 ページを解析。開発者向けと同じ 5 規則でエラー。注釈は 1,363 箇所 |

案内冊子の RGB PNG は、出力では ICCBased の画像になった。
Acrobat の XML では、画像の ICC プロファイル名が `sRGB IEC61966-2.1 (Golem)` だった。
Golem の `print` は画像の色空間について入稿向けの警告を出した。
Acrobat の PDF/X-4 解析では、同じ PDF 内の ICCBased の RGB 画像はエラーや警告にならなかった。
[Golem の図版と色空間の説明](../../manual/appendices/d-preflight.gm)

両マニュアルの `manual` は画面での利用を前提とし、Golem の `[pdf-x]` などの印刷用の検査を無効にしている。
そこで `based-on = "none"` と `[pdf-x]` の `severity = "error"` だけを指定して Golem の検査をやり直した。
両冊とも同じ SHA-256 で、出力インテントの欠落を示す G09014 が 1 件出た。
Acrobat の XML を集計すると、PDF/X-4 の印刷領域内の注釈の該当箇所はすべてリンクだった。
その規則のほかは両冊とも 1 規則につき 1 件で、開発者向けは計 1,108 件、利用者向けは計 1,367 件だった。
3 本とも Acrobat の解析後の SHA-256 は表と一致した。
[利用者向けの設定](../../manual/preflight.toml) [開発者向けの設定](../../manual-dev/preflight.toml) [CI 用の設定](../../scripts/ci/manual-preflight.toml)

[案内冊子](2026-12-14-fixture-pdfs.md "acrobat-preflight-fixtures/practical/golem-japanese-river-guide.pdf") [開発者マニュアル](2026-12-14-fixture-pdfs.md "acrobat-preflight-fixtures/practical/golem-developer-manual-head.pdf") [利用者マニュアル](2026-12-14-fixture-pdfs.md "acrobat-preflight-fixtures/practical/golem-user-manual-head-adapted.pdf")

### 解析するページ範囲と文字サイズの変数

Sol は Acrobat で fixture 10 に「ページが空である」を全ページに対して再実行し、2 ページ目の 25.4 × 25.4 mm のページだけが該当することを確かめた。
操作できた範囲では「その他のオプション」を展開できず、1 ページに限定した検査は未実施だった。

fixture 09 は「テキストが指定したサイズまたはラインアートより小さい」を使い、実行時の文字サイズを 0.5 pt にした。
同じ PDF で、既出の 5 pt では 1.0 pt の文字が 1 件該当し、0.5 pt では「問題なし」だった。
結果画面の変数を展開し、`txt_size: 0.5` が使われたことを確認した。
[Adobe の変数の説明](https://helpx.adobe.com/acrobat/using/preflight-variables-acrobat-pro.html)

### 案内冊子の透明統合と外観

Sol が案内冊子を「透明効果が使用されている」で検査すると、2 ページ目の CMYK の塗りが 1 件該当した。
「透明を統合 (高解像度)」を適用し、別名で保存した。
同じ単独チェックで全 2 ページを再解析すると「問題なし」だった。
修正後の PDF の SHA-256 は `78c7c0b82d16a1186970514dccb3521c776d9f11cec4b5fb2f452524fee1a1f8` だった。
修正後の出力インテントは元と同じ FOGRA39 で、埋め込まれた ICC プロファイルのバイト列も一致した。
pypdf でインポートされた図版をたどると、元の PDF にあった不透明度 0.52 の指定は修正後に使われていなかった。

Poppler 26.11.0 で 144 dpi の RGB 画像を描画すると、2 ページ目の図版の色が変わった。
半透明の帯を重ねていた領域の 1 点では、RGB の画素値が `(128, 131, 95)` から `(133, 146, 91)` になった。
ページ全体の画素差は 1 ページ目で 2,326 画素、2 ページ目で 83,776 画素だった。
Acrobat の XML が列挙した版名は、元と修正後の両方で Cyan、Magenta、Yellow、Black の 4 版だった。
この比較で観測した色は Poppler で描画した RGB の値であり、各版のインキ量や印刷機での色は測定していない。
[透明を統合した案内冊子](2026-12-14-fixture-pdfs.md "acrobat-preflight-fixtures/practical/golem-japanese-river-guide-acrobat-flattened.pdf")

### プロファイルの要約

Sol は「必須」ライブラリの「PDF/X-4 (Coated FOGRA39) に変換」を選び、オプションの「プロファイルの要約を作成...」で 47 ページの PDF を出力した。
要約にはチェックの条件と重大度のほか、フィックスアップの説明も載っていた。
たとえば CMYK の出力インテントに関するチェックには重大度「エラー」と条件が記載され、最終ページには `.notdef` グリフを使う文字を空白文字に置換するフィックスアップが記載されていた。

ここまでの追加試験では、優先 1 の 3 本を両方のツールで検査し、優先 2 の文字サイズのしきい値、優先 3 の透明統合と描画、優先 4 の要約を確認した。
優先 2 ではカスタム条件、重大度、ページ範囲、リッチブラックの条件が残る。
優先 3 では色変換、アウトライン化、ページボックス外の除去、透明統合前後の特色版が残る。
優先 4 ではプロファイルの複製、変更、書き出しと読み込みが残る。
優先 5 と 6 は、この時点では未実施だった。

## ページ範囲とカスタムチェックからの再調査

今回追加した対照 PDF は次のとおりである。
fixture 10 の空白ページと fixture 04 の透明な特色は前回の PDF を再利用した。

| 対照 PDF | 変えた条件 |
| --- | --- |
| [文字サイズと書体](2026-12-14-fixture-pdfs.md "acrobat-preflight-fixtures/followup/18-custom-text-size-and-font.pdf") | 1 から 3 ページ目は Helvetica、4 から 6 ページ目は Courier。各書体で 4、5、6 pt を 1 ページにつき 1 箇所置いた |
| [リッチブラックの文字](2026-12-14-fixture-pdfs.md "acrobat-preflight-fixtures/followup/19-rich-black-text-matrix.pdf") | 1 から 6 ページ目は 10 pt。CMYK の百分率は順に `(0, 0, 0, 100)`、`(60, 0, 0, 100)`、`(60, 40, 40, 100)`、`(60, 40, 40, 95)`、`(60, 40, 40, 50)`、`(100, 100, 100, 100)`。7 と 8 ページ目は 2 ページ目と同色で、順に 15 pt と 14.9 pt |
| [ページボックスと矩形](2026-12-14-fixture-pdfs.md "acrobat-preflight-fixtures/followup/20-page-box-objects.pdf") | TrimBox 内に橙の矩形、右境界をまたいで緑の矩形、BleedBox の外で MediaBox の内に青の矩形を置いた |
| [RGB の塗りと文字](2026-12-14-fixture-pdfs.md "acrobat-preflight-fixtures/followup/21-rgb-and-text-fixups.pdf") | DeviceRGB の矩形と Helvetica のテキストを置いた |
| 埋め込みグリフの幅。[一致](2026-12-14-fixture-pdfs.md "acrobat-preflight-fixtures/followup/22-glyph-width-matched.pdf") / [不一致](2026-12-14-fixture-pdfs.md "acrobat-preflight-fixtures/followup/22-glyph-width-mismatch.pdf") | 同じ TrueType の文字 A を使い、不一致版だけ PDF 側の文字幅を 600 から 900 に変えた。埋め込みフォント内のアドバンス幅は両方とも 600 |

### ページ範囲の限定

Sol は fixture 10 を開き、単独チェック「ページが空である」で全 3 ページを解析した。
前回と同じく、物理 2 ページ目だけが該当した。
Adobe の説明では「その他のオプション」で解析範囲を指定できる。
この実行では、アクセシビリティツリーの「その他のオプション」は静的テキストで、プリフライトウィンドウの拡大と前面化を試しても、画面上のクリックを送るツールがその位置のウィンドウを取得できなかった。
fixture 18 のフルプロファイルでも、同じ項目をクリックし、右矢印キーと Space キーを試したが、範囲入力欄は表示されなかった。
この時点では 1 ページ目のみと 2 ページ目のみの結果は得られなかった。
[再起動後の範囲指定の結果](#再起動後に表示できた範囲の設定)
[Adobe のページ範囲の説明](https://helpx.adobe.com/uk/acrobat/using/analyzing-documents-preflight-tool-acrobat.html)

### カスタムチェックの AND 条件と境界値

Sol は「単独チェック」のオプションから「チェックを作成...」を開いた。
必須ライブラリに `Golem Research - Helvetica text below 5 pt` を保存した。
条件は「テキストサイズ」が 5 pt より小さく、「ベースフォント名」が `Helvetica` と等しいことで、「いずれかの条件が一致すれば実行」はオフにした。

fixture 18 の全 6 ページに実行すると、1 ページ目の Helvetica 4.0 pt だけがエラーになった。
2 ページ目の Helvetica 5 pt と 4 ページ目の Courier 4 pt は該当しなかった。
この fixture では、両条件を満たすオブジェクトに限って検出し、しきい値と同じサイズを含まないことを確認した。
[Adobe のカスタムチェックの説明](https://helpx.adobe.com/mena_en/acrobat/using/additional-checks-preflight-tool-acrobat.html)

同じチェックだけを新規プロファイル `Golem Research - Helvetica 5 pt warning` に加え、重大度を「エラー」から「警告」に変えた。
同じ fixture の全 6 ページを解析すると、該当箇所は 1 ページ目の Helvetica 4.0 pt のままで、エラー 0 件、警告 1 件になった。

### リッチブラックと 15 pt の境界

Sol は「Acrobat Pro DC 2015」ライブラリの単独チェック「15 pt 未満のテキストでリッチブラックが使用されている」で fixture 19 の全 8 ページを解析した。
該当は 2、3、6、8 ページ目の 4 件だった。
K が 100% で CMY の少なくとも 1 色を加えた文字を検出した。
C60% と K100% の同じ色を使った 15 pt と 14.9 pt では、14.9 pt だけを検出した。

K だけが 100% の文字と、CMY を加えても K が 95% または 50% の文字は該当しなかった。
fixture 09 の 1 pt の文字の DeviceCMYK は、C 100%、M 80%、Y 70%、K 30% だった。
fixture 09 の不検出は K が 100% の対照だけを検出した結果と整合する。
K のしきい値そのものはこの試験で確定していない。

### フォントのアウトライン化

Sol は fixture 21 に、必須ライブラリの「フォントをアウトラインに変換」を「解析してフィックスアップ」で適用し、別名で保存した。
保存後も pypdf で `Outline sample` を抽出でき、ページのコンテンツには `BT`、`Tj`、`ET` が残った。
テキストが参照するフォントは未埋め込みの Type 1 の Helvetica から、未埋め込みの TrueType の Helvetica に変わった。
Poppler で 144 dpi に描画した画像は一致した。
[試料 21 の修正後 PDF](2026-12-14-fixture-pdfs.md "acrobat-preflight-fixtures/followup/21-acrobat-outlined.pdf")

同じ設定を、埋め込み TrueType を使う fixture 22 の一致版にも適用した。
保存後のページからテキスト描画命令とフォントリソースが消え、文字 A の形はパスの塗りとして残った。
pypdf では文字列を抽出できなくなった。
Poppler の 96 dpi 描画では、400 × 400 画素の画像のうち輪郭周辺の 96 画素が変わった。
[試料 22 の修正後 PDF](2026-12-14-fixture-pdfs.md "acrobat-preflight-fixtures/followup/22-acrobat-outlined.pdf")

### RGB から CMYK への色変換

Sol は fixture 21 の元の PDF に、Acrobat Pro DC 2015 ライブラリの「特色 (Coated FOGRA39) はそのままで CMYK に変換」を「解析してフィックスアップ」で適用した。
保存後、矩形の塗りは DeviceRGB の `(0.10, 0.45, 0.84)` から DeviceCMYK の `(0.909, 0.492, 0, 0)` に変わった。
黒文字は DeviceCMYK の `(0, 0, 0, 1)` になり、出力インテントには `Coated FOGRA39 (ISO 12647-2:2004)` が入った。
Poppler で 144 dpi に描画すると、矩形内で比較した 1 点の RGB の画素値は `(25, 115, 214)` から `(43, 114, 194)` に変わった。
[CMYK 変換後の PDF](2026-12-14-fixture-pdfs.md "acrobat-preflight-fixtures/followup/21-acrobat-cmyk-fogra39.pdf")

### ページボックス外のオブジェクトの除去

Sol は fixture 20 に、「プリプレス、カラーおよび透明度」ライブラリで「外側」を検索して表示された、トンボと裁ち落としサイズ外の特定のオブジェクトを除去するフィックスアップを適用した。
既定設定で保存した PDF を pypdf で読むと、BleedBox の外側にある青い矩形を含む 3 個すべての描画命令と、MediaBox、TrimBox、BleedBox の座標が保存前と一致した。
[既定設定での保存後 PDF](2026-12-14-fixture-pdfs.md "acrobat-preflight-fixtures/followup/20-acrobat-default-outside-bleed.pdf")

### 特色を含む PDF の透明統合

Sol は fixture 04 に、必須ライブラリの「透明を統合 (高解像度)」を「解析してフィックスアップ」で適用した。
元の PDF は特色 `Test Orange` を濃度 1、不透明度 0.35 で塗っていた。
統合後も `Test Orange` の `/Separation` が使われ、特色の塗りは濃度 0.349、不透明度 1 になった。
統合後の PDF を「透明効果が使用されている」で再解析すると、全 1 ページで「問題なし」だった。

Poppler で 144 dpi に描画すると色が変わり、720 × 1,008 画素の画像で 116,161 画素に差が出た。
シアンと特色を重ねていた場所の 1 点では、RGB の画素値が `(250, 191, 176)` から `(250, 183, 149)` に変わった。
[特色の透明統合後の PDF](2026-12-14-fixture-pdfs.md "acrobat-preflight-fixtures/followup/04-acrobat-spot-flattened.pdf")

### プロファイルの複製、書き出しと読み込み

Sol は重大度を警告に設定したプロファイルを「プロファイルを複製...」で複製した。
複製を `.kfp` に書き出し、再取り込み時の表示名に `Golem Research - Helvetica warning imported` を指定した。
書き出されたファイルは XML で、独自チェックと 2 条件を含んでいた。

「プロファイルを読み込み...」を選ぶと、指定した表示名で「取り込まれたプロファイル」に追加された。
読み込んだプロファイルで fixture 18 の全 6 ページを解析すると、書き出す前の設定と同じく、1 ページ目に警告 1 件が出た。

ライブラリは「ライブラリを管理...」で新規の空ライブラリを作り、`.kfpl` に書き出した。
読み込み時に `Golem Research Library Exchange Imported` に改名し、ライブラリ選択欄に表示されることを確認した。
カスタムチェックの実行結果はプロファイルの読み込みで比較し、ライブラリの往復には空の設定を使った。
ライブラリ読み込みの直後にプリフライトのメニューと Acrobat の終了操作が応答しなくなり、調査用 PDF だけが開いていることを確認してから Acrobat を再起動した。
[Adobe のライブラリの説明](https://helpx.adobe.com/acrobat/using/preflight-libraries-acrobat-pro.html)

### プリフライト結果のレポート

fixture 22 の幅が不一致の版で、結果の「レポートを作成...」から PDF レポートの設定を開いた。
概要と詳細が選択されていることを確かめ、「問題点をレイヤーでハイライト」に切り替えた。
設定を確定した後に保存ダイアログを再表示できず、レイヤー付きのレポートは得られなかった。

同じ結果を「テキストレポート」で保存すると、BOM 付き UTF-8 の 149 行のファイルになった。
対象 PDF のファイル名、1 ページ目のグリフ幅のエラー、フォント名と対象オブジェクトの描画状態が含まれていた。

グリフ幅に異常を加えていない fixture 21 では、「インベントリを作成...」から概要と詳細の 2 ページを PDF に保存できた。
既定設定ではフォント、カラー、スムーズシェード、パターン、画像、Form XObject が選択され、画像は両辺の下限が 50 px だった。
詳細に未埋め込みの Type 1 Helvetica と使用グリフが並び、概要に Cyan、Magenta、Yellow、Black の 4 版が出た。
[Adobe のレポートの説明](https://helpx.adobe.com/acrobat/using/preflight-reports-acrobat-pro.html)

### 結果を注釈として挿入

fixture 18 のコピーを警告プロファイルで解析し、「結果を注釈として挿入」を選んで別名保存した。
保存後は 1 ページ目だけに `/Annots` があり、文書概要の `/Text` と対象文字を囲む `/Square` が各 1 件、それぞれの `/Popup` が計 2 件あった。
`/Square` の本文にはチェック名と Helvetica 4.0 pt の警告が記録されていた。
[Adobe の結果コメントの説明](https://helpx.adobe.com/acrobat/using/viewing-preflight-results-objects-resources.html)

### 監査追跡とプロファイルのフィンガープリント

Sol は fixture 18 の注釈付きコピーで「監査追跡を埋め込む」を選び、「埋め込み監査追跡と共に保存」で別名保存した。
保存した PDF の XMP には、読み込んだプロファイルの名前、エラー 0 件、警告 1 件、情報 0 件、およびフィンガープリント `P80336b4ad7f229c1a46fd10d17f39e33` が入っていた。
署名フィールドと署名辞書の `/ByteRange` があり、署名の信頼性の検証は行っていない。
Acrobat の規格タブは表示されたが、座標クリックでウィンドウを取得できず、キー操作でもタブを切り替えられなかった。
そのため Acrobat 内の「プロファイルのフィンガープリントを確認」での照合結果は得られなかった。
[Adobe の監査追跡とフィンガープリントの説明](https://helpx.adobe.com/acrobat/using/viewing-preflight-results-objects-resources.html)

### ガイド付きアクションでの一括処理

Sol は「新規アクションを作成」で、文書処理の「プリフライト」だけを含む `Golem Research - Preflight batch test` を保存した。
ユーザーに確認する設定は既定のオンのままにし、監査追跡を埋め込んだ fixture 18 と fixture 21 のコピーを対象に入れた。
開始ボタンに対するキー操作の後もステップのメニューが残り、座標クリックは対象ウィンドウを取得できなかった。
2 本の一括処理結果は得られず、個別解析との突き合わせは未実施だった。
その後に fixture 22 へ切り替えたものの、ショートカットと左パネルのどちらからもプリフライトを開けなかった。
既定の PDF レポートの再試行と内部構造ビューの表示切り替えは、この時点で中断した。
[Adobe の一括処理の説明](https://helpx.adobe.com/acrobat/using/automating-document-analysis-droplets-or.html)

### 埋め込みフォントのグリフ幅

Sol は fixture 22 の 2 本を「PDF のグリフ幅情報が埋め込みフォントの幅情報と一致しない」で検査した。
PDF 側とフォント内の幅がともに 600 の版は 0 件だった。
PDF 側だけ 900 の版では 1 ページ目の `ResearchGlyphControl-Regular` の 60.0 pt の文字がエラー 1 件になった。
Acrobat の通常表示ではどちらも同じ矩形の字形が見え、Poppler の 96 dpi 描画も全画素が一致した。

### PDF/X-1a、PDF/A-1b、PDF/E-1

Sol は fixture 21 の同じ原本を、全 1 ページ、フィックスアップなしで 3 つの規格向けに解析した。
どのプロファイルも非準拠で、警告は出なかった。

| Acrobat のプロファイル | エラーになった規則 |
| --- | --- |
| 必須ライブラリの「PDF/X-1a (Coated FOGRA39) に変換」の解析 | PDF/X-1a:2001 に対する 8 規則。出力インテント、`GTS_PDFXVersion`、`Trapped`、作成日、更新日、文書 ID、RGB オブジェクト、フォント埋め込み。RGB は矩形と文字の 2 件 |
| PDF 規格ライブラリの「PDF/A-1b への準拠を確認」 | 5 規則。PDF/A-1b の規格エントリ、trailer ID、XMP、出力インテントなしのデバイスプロセスカラー、描画モード 3 以外で使う未埋め込みフォント |
| PDF 規格ライブラリの「PDF/E-1 への準拠を確認」 | 5 規則。規格エントリは PDF/E-1 に対応し、ほかの 4 規則はfixture 21 では PDF/A-1b と同じ項目だった |

今回の 3 プロファイルで確認したのは、fixture 21 が非準拠と判定された理由である。

## 残っていた試験の再開

ここまでの調査で、実行結果が得られなかった試験と、対照を追加すれば判定条件を確かめられる試験を再開した。
組み込みプロファイルと規則全体の網羅率を求めるには、試験結果に加えて、対象バージョンの全ライブラリと、そこに属するチェックとフィックスアップの一覧が要る。

| 試験 | 比較する内容 |
| --- | --- |
| 解析の対象 | 同じ PDF で全ページ、空白を含まないページ、空白だけのページを比較する。可視レイヤーだけを対象にする設定も試す |
| 結果共有と内部表示 | PDF レポートの既定形式とレイヤー形式の保存、結果のスナップビュー、内部 PDF 構造と内部フォント構造の表示を試す。fixture 13 と 15 のインベントリを比較する |
| 監査追跡とバッチ | 保存済みの監査追跡を手元のプロファイルと照合する。個別に解析した複数の対照を一括で処理し、結果を比べる |
| フィックスアップ | fixture 08 のフォーム統合版を再解析する。fixture 20 で除去対象とボックスを変える。PDF のバージョンを変更して入出力を比較する |
| 印刷品質 | ページ同士の寸法比較とページ回転の扱い、リッチブラックを検出する K の境界を調べる |
| 規格 | 追加で解析した PDF/X-1a、PDF/A-1b、PDF/E-1 に対し、それぞれ合格する対照も解析する |
| 設定の移行 | カスタムチェックを含むライブラリを往復し、読み込んだ設定で同じ結果が出るか確かめる |

| 追加の対照 PDF | ページまたはファイル間の違い |
| --- | --- |
| [ページ寸法と回転](2026-12-14-fixture-pdfs.md "acrobat-preflight-fixtures/final-sweep/23-size-and-rotation.pdf") | 最初の 2 ページは 300 × 400 pt。3 ページ目は 400 × 300 pt、4 ページ目は 300 × 400 pt に `/Rotate 90`、5 ページ目は 301 × 400 pt |
| [可視レイヤーと非表示レイヤー](2026-12-14-fixture-pdfs.md "acrobat-preflight-fixtures/final-sweep/24-visible-and-hidden-objects.pdf") | 既定で表示する CMYK の矩形と、既定で非表示の RGB の矩形を同じページに置いた |
| [リッチブラックの K の境界](2026-12-14-fixture-pdfs.md "acrobat-preflight-fixtures/final-sweep/25-rich-black-k-boundary.pdf") | 10 pt の文字で C 60%、M 40%、Y 40% を固定し、K をページ順に 96%、97%、98%、99%、99.9%、100% とした |
| PDF/E-1。[宣言あり](2026-12-14-fixture-pdfs.md "acrobat-preflight-fixtures/final-sweep/26-pdfe1-declared.pdf") / [宣言なし](2026-12-14-fixture-pdfs.md "acrobat-preflight-fixtures/final-sweep/26-pdfe1-undeclared.pdf") | 同じ CalGray の矩形を PDF 1.6 に置き、片方だけに文書情報と XMP の規格宣言を入れた |
| PDF/X-1a:2001。[宣言あり](2026-12-14-fixture-pdfs.md "acrobat-preflight-fixtures/final-sweep/27-pdfx1a-declared.pdf") / [宣言なし](2026-12-14-fixture-pdfs.md "acrobat-preflight-fixtures/final-sweep/27-pdfx1a-undeclared.pdf") | 同じ DeviceCMYK の矩形と FOGRA39 の出力インテントを PDF 1.3 に入れ、片方だけに文書情報の規格宣言を入れた |

規格宣言の有無で作った各対照は、同じ版の Poppler で 96 dpi に描画して比較したところ、同じ規格の組で全画素が一致した。
[PDF/E-1 の識別子](https://www.loc.gov/preservation/digital/formats/fdd/fdd000495.shtml) [PDF/X-1a:2001 の識別子](https://www.loc.gov/preservation/digital/formats/fdd/fdd000124.shtml)

### 中断時点の記録

2026 年 12 月 5 日に指示者の依頼で作業を中断した。
追加の対照 PDF は 7 本を生成し、Poppler で描画した。
追加 fixture の Acrobat による検査結果はまだ得られていない。

Sol はアクティビティモニタで Acrobat 本体が応答していないことを確認し、対象のアプリ名を照合して強制終了した。
直後の起動接続はタイムアウトし、復帰を確認する前に中断した。
再開時は Acrobat の起動状態を確認し、fixture 10 のページ範囲を先に試す。
残りはこの節の試験表を使う。

PDF/A-1b の候補は一時ディレクトリに残る veraPDF の `6-1-5-t02-pass-a` で、文書のアウトラインに fixture 名、XMP に Part 1 Level B の宣言があった。
同じファイルを再取得する場合は SHA-256 `9163bc54c07090d05c52df117ff67042ae19710e77d3c6af6f6a6a23d082c351` で照合できる。
監査追跡の照合には Adobe SDK の `getPreflightAuditTrail` と `getProfileByFingerPrint` も候補で、実機での呼び出しはまだ試していない。
[veraPDF の PDF/A-1b 対照](https://docs.verapdf.org/policy/) [Adobe SDK のフィンガープリントの説明](https://opensource.adobe.com/dc-acrobat-sdk-docs/library/jsapiref/preflight.html#getprofilebyfingerprint)

## 12 月 6 日の追加試験

### インストール済みのプリフライト定義

Acrobat のプリフライトプラグインの `Contents/Resources` にある `.kfp` 7 本を XML として読み、`package` 直下の定義を数えた。
各種類の `id1` は、対象の 7 本で重複しなかった。

| パッケージ | プロファイル | チェック | フィックスアップ | 条件 |
| --- | ---: | ---: | ---: | ---: |
| `Acro2015.kfp` | 146 | 549 | 297 | 600 |
| `Actions.kfp` | 3 | 0 | 7 | 0 |
| `Essentials.kfp` | 24 | 165 | 44 | 203 |
| `Prepress.kfp` | 46 | 367 | 209 | 436 |
| `Prepress0.kfp` | 0 | 0 | 1 | 0 |
| `Standards.kfp` | 51 | 15 | 31 | 19 |
| `Standards0.kfp` | 11 | 0 | 5 | 0 |
| 合計 | 281 | 1,096 | 594 | 1,258 |

この件数は同梱 XML に置かれた定義の数である。
Acrobat のウィンドウに表示される規則だけの件数や、実機での実行数とは別に集計した。
同じ `id2` を持つ項目を 1 件と数えると、プロファイルは 229、チェックは 643、フィックスアップは 359、条件は 705 だった。
`id2` が一致する定義の動作が同じかは、この集計では比較していない。

「15 pt 未満のテキストでリッチブラックが使用されている」の定義には、`BlackObjUsesCMYwithAPercentageOf` が 3 より大きい条件と、テキストサイズが 15 pt 未満の条件があった。
XML から読み取れる数値は CMY に関するプロパティのしきい値である。
callas のリファレンスでは、同名のプロパティは K が 100% の CMYK オブジェクトに対し、CMY の合計を測ると説明されている。
この説明は Acrobat で fixture 19 の K 100% が検出され、K 95% と K 50% が検出されなかった結果と整合する。
Acrobat での K の境界と CMY の合計条件の実測には fixture 25 と 28 を使う。
K を 100% に固定し、CMY の各成分が 3% をまたぐ場合と、各成分が 2% で合計が 3% を超える場合を比べる対照を追加した。
[callas のプロパティの説明](https://www.callasdownloads.com/callasdownload/manuals/callas_pdfEngine_Reference.pdf#page=437) [CMY のしきい値対照](2026-12-14-fixture-pdfs.md "acrobat-preflight-fixtures/final-sweep/28-rich-black-cmy-boundary.pdf")

fixture 25 の全 6 ページを同じ単独チェックで解析すると、K が 100% の 6 ページ目だけが該当した。
K が 96%、97%、98%、99%、99.9% の文字は該当しなかった。
fixture 28 の全 7 ページでは、CMY の合計が 3% を超える 3 から 7 ページ目に 1 件ずつ出た。
C だけが 2.9% または 3% の文字は該当せず、C と M がそれぞれ 2% の文字は該当した。
試した対照では、K が 100%、CMY の合計が 3% を超え、文字サイズが 15 pt 未満のときに検出した。

### ページ範囲と内部 PDF 構造

Acrobat の応答が戻り、Sol は fixture 10 を開いた。
文書画面を拡大してから元の大きさに戻し、プリフライトの「その他のオプション」をキーで操作したが、ページ範囲の入力欄は表示されなかった。

fixture 22 では「PDF の内部構造を参照...」を開き、文書ルートの `/Type /Catalog` と `/Pages` が参照するページツリーを表示できた。

### AppleScript 経由のプリフライト API

インストール済み Acrobat の AppleScript の `do script` を使い、実行中の Acrobat から `app.viewerVersion` を取得した。
同じ経路の `Preflight.getNumProfiles()` は 0 を返し、保存済み監査追跡のフィンガープリントに対応するプロファイルを取得できなかった。
この経路での結果から、画面上のライブラリに該当するプロファイルがないとは判定できない。

同じ API から調査用 PDF を非表示で開こうとすると、Acrobat が対象ファイルの選択を求め、Apple Event がタイムアウトした。
この試行では PDF の解析まで進んでいない。
[Adobe SDK のプリフライト API](https://opensource.adobe.com/dc-acrobat-sdk-docs/library/jsapiref/preflight.html)

### 同じ描画内容で規格宣言の有無を比較

Acrobat に macOS の標準の `open` イベントで対象 PDF を開かせると、AppleScript から開いたファイルを特定できた。
`Preflight.createComplianceProfile` で規格を指定し、`doc.preflight(profile, true)` でフィックスアップを省いて全ページを解析した。
`PreflightResult.report()` の XML を読み、結果の件数と判定規則を照合した。

| 規格 | 対照 | エラー件数と判定規則 |
| --- | --- | --- |
| PDF/E-1:2008 | fixture 26 の宣言ありと宣言なし | 宣言ありは 0 件。宣言なしは「PDF/E エントリがない」が 1 件 |
| PDF/X-1a:2001 | fixture 27 の宣言ありと宣言なし | 宣言ありは 0 件。宣言なしは `GTS_PDFXVersion` の欠落が 1 件 |
| PDF/A-1b:2005 | veraPDF の `6-1-5-t02-pass-a` とfixture 21 | 公開fixtureは 0 件。fixture 21 は 5 規則で計 6 件。出力インテントなしでデバイス色を使った該当が 2 件で、ほかの規則は各 1 件 |
| PDF/X-4:2008 | Golem で組んだ 2 ページの日本語の案内冊子 | 0 件。画面から行った先の PDF/X-4 解析と同じ結果 |

これらの 7 本に警告はなかった。
fixture 21 の PDF/A-1b の画面で報告した 5 は規則数で、API が返した 6 は該当箇所の総数だった。
[Acrobat SDK の規格プロファイル生成](https://opensource.adobe.com/dc-acrobat-sdk-docs/library/jsapiref/preflight.html#createcomplianceprofile)

### フォーム統合版の再解析

fixture 08 の元の PDF と Acrobat でフォームを統合した PDF を、同じ API の PDF/X-4:2008 で再解析した。
元の PDF はエラー 9 件、統合版は 6 規則でエラー 7 件で、ともに警告は 0 件だった。
元の PDF で出たフォームフィールド、印刷範囲内の注釈、文書内アクションの各 1 件は、統合版で出なかった。

統合版では XMP の欠落に代わって、XMP 内の `RenditionClass` と `VersionID` の欠落を検出した。
未埋め込みフォントの該当は 1 件から 2 件に増えた。
フォーム統合で対象の指摘が消えても、PDF/X-4 の判定は非準拠のままだった。

### 回転を含むページ寸法

fixture 23 の TrimBox と回転を Acrobat の `getPageBox` と `getPageRotation` で読んだ。
1 と 2 ページ目は 300 × 400 pt、3 と 4 ページ目は 400 × 300 pt、5 ページ目は 301 × 400 pt と返った。
4 ページ目の PDF 内の TrimBox は 300 × 400 pt で、回転は 90 度である。
この API が返すボックス寸法には回転が反映されている。

Sol は「すべてのページの向きとサイズが同じか 2 pt の許容範囲内にある」で、fixture 23 の全 5 ページを解析した。
全ページでは 0 件だったが、同じ向きと寸法の 1 から 2 ページに限定すると文書単位で 1 件が出た。
この単独チェックでは、名前が示す「同じ」という条件に一致したときにエラーとして報告する。
「ページが回転されている」では、全 5 ページのうち `/Rotate 90` の 4 ページ目だけが該当した。

境界の追加対照では、基準ページの幅 300 pt に対して 2 ページ目を 302 pt と 302.1 pt にした。
両ページを解析すると、幅の差が 2 pt の版には文書単位で 1 件、2.1 pt の版には 0 件だった。
同じ向きのこの対照では、ちょうど 2 pt の差を許容範囲に含めた。
回転だけを比較する対照は、400 × 300 pt のページと、300 × 400 pt を 90 度回転したページを組み合わせた。
格納された寸法が異なっていても、回転後の向きと寸法が同じこの対照には文書単位で 1 件が出た。
[幅の差が 2 pt](2026-12-14-fixture-pdfs.md "acrobat-preflight-fixtures/final-sweep/33-page-width-delta-2pt.pdf") [幅の差が 2.1 pt](2026-12-14-fixture-pdfs.md "acrobat-preflight-fixtures/final-sweep/33-page-width-delta-2-1pt.pdf") [回転の対照](2026-12-14-fixture-pdfs.md "acrobat-preflight-fixtures/final-sweep/34-page-rotation-same-display.pdf")

### 非表示レイヤー内の RGB オブジェクト

fixture 24 は既定で表示する CMYK の矩形と、既定で非表示の RGB の矩形を含む。
Acrobat の画面上のレイヤー状態だけを非表示から表示へ一時的に変え、切り替えの前後を同じ API から PDF/X-1a:2001 で解析した。
どちらもエラー 9 件で、「オブジェクトは RGB を使用」は各 1 件だった。
この API 呼び出しでは、画面上で非表示の RGB も検出した。
この API 試験では、画面の「表示されているレイヤーのみ」は適用していない。
同じ fixture でその設定を有効にした結果は後述する。
[試料 24 の画面上の設定](#再起動後に表示できた範囲の設定)

### PDF/A-3b、PDF/A-4e、PDF/X-6 の比較

同じ API で PDF/A-3b、PDF/A-4、PDF/A-4e、PDF/X-6 の規格プロファイルを生成できた。
試した `PDF/A-2b`、`PDF/A-2b:2011`、`PDF/UA-1:2014`、`PDF/UA-2:2024` はプロファイルを返さなかった。
PDF/A-2b と PDF/UA-1 は、先の実機試験で画面から実行できている。

| Acrobat の規格プロファイル | 対照 PDF | エラー件数 |
| --- | --- | ---: |
| PDF/A-3b:2012 | [試料 29](2026-12-14-fixture-pdfs.md "acrobat-preflight-fixtures/final-sweep/29-pdfa3b-declared.pdf")。PDF 1.7、CalGray の塗り、PDF/A-3b の識別子 | 0 |
| PDF/A-4:2020 と PDF/A-4e:2020 | [試料 30](2026-12-14-fixture-pdfs.md "acrobat-preflight-fixtures/final-sweep/30-pdfa4e-declared.pdf")。PDF 2.0、CalGray の塗り、`pdfaid:conformance` は `E` | 各 0 |
| PDF/A-4:2020 と PDF/A-4e:2020 | [試料 31](2026-12-14-fixture-pdfs.md "acrobat-preflight-fixtures/final-sweep/31-pdfa4-base-declared.pdf")。同じ描画内容で `pdfaid:conformance` を削除 | 各 0 |
| PDF/X-6:2020 | [試料 32](2026-12-14-fixture-pdfs.md "acrobat-preflight-fixtures/final-sweep/32-pdfx6-declared.pdf")。PDF 2.0、DeviceCMYK の塗り、FOGRA39 の出力インテント、XMP の規格宣言と作成日などを持つ | 0 |
| PDF/X-6:2020 | Golem の PDF/X-4 用の案内冊子 | 4。PDF のヘッダー、PDF/X-6 の宣言、変更日以外の文書情報フィールド、文書情報辞書そのもの |

いずれも警告は出なかった。
フォームと同じく、ここでの件数はフィックスアップを省いた解析の結果である。
fixture 30 と 31 は、Poppler の 96 dpi 描画で全画素が一致した。
[PDF Association の PDF/X 規格の一覧](https://pdfa.org/resource/iso-15930-pdfx)

veraPDF 1.30.4 に `-f 4e` を明示すると、fixture 30 は適合、fixture 31 は `pdfaid:conformance` の要件 6.7.3-3 で不適合だった。
`-f 4` では反対に fixture 31 が適合し、fixture 30 は同じ節の規則で不適合だった。
fixture 29 は veraPDF の `-f 3b` でも適合した。
Acrobat の `createComplianceProfile("PDF/A-4e:2020")` は fixture 31 にエラーを出さず、veraPDF と判定が分かれた。
同名の規格を Acrobat の画面から選んだときにも同じ判定になるかは、追加の確認が要る。
[veraPDF の PDF/A-4 の検証規則](https://github.com/veraPDF/veraPDF-validation-profiles/wiki/PDFA-Part-4-rules#rule-673-3)

同梱の `Standards0.kfp` には、PDF/A-4、PDF/A-4e、PDF/A-4f に別々の検査設定があった。
Acrobat のプロファイル検索では PDF/A-4e を選べなかった。
PDF/A-4e の定義を取り出した KFP と、実際に読み込めた KFP の構造に同じ規格設定を入れた版の 2 本を調査用ライブラリに読み込ませたが、Acrobat は両方のファイルを拒否した。
fixture 30 の規格サイドパネルからも個別の PDF/A-4e 検証を選べず、画面での判定は得られなかった。

### 再起動後に表示できた範囲の設定

調査用の書類を閉じ、Acrobat を通常終了して再起動した。
既定の PDF アプリを変更する確認が出たため、対象ウィンドウを確認して「いいえ」で閉じた。
その後、Sol は fixture 31 のプリフライトの「その他のオプション」を展開できた。
「表示されているレイヤーのみ」と「プリフライト対象ページを限定」の両方があり、1 ページでレイヤーのない fixture 31 ではどちらも無効だった。

fixture 10 を開き、全ライブラリ検索で「ページが空である」を選んだ。
「プリフライト対象ページを限定」にチェックを入れ、同じ PDF を 1 から 1 ページ、2 から 2 ページに切り替えてそれぞれ解析した。

| 対象 | 結果 |
| --- | --- |
| 全 3 ページ | 2 ページ目に空白ページ 1 件 |
| 1 から 1 ページ | 結果ヘッダーは「ページ 1」。0 件 |
| 2 から 2 ページ | 結果ヘッダーは「ページ 2」。空白ページ 1 件 |

fixture 24 では、単独チェック「オブジェクトは DeviceRGB で定義されている」を、同じ 1 ページに適用した。
「表示されているレイヤーのみにチェックを実行」がオフの場合は、非表示の RGB の矩形にエラー 1 件が出た。
設定をオンにすると「問題なし」になった。
先の API 呼び出しではレイヤーの表示状態を変えても RGB を検出したが、画面の範囲設定を有効にすると既定で非表示の矩形が検査から外れた。

### 保存できた PDF レポート

fixture 10 の 2 ページ目だけを解析した結果から「レポートを作成」を開き、フォーマットを PDF レポートのまま保存した。
この保存操作では「設定...」を開かなかった。
生成ファイルは 2 ページで、1 ページ目に fixture 名と空白ページの結果の概要、2 ページ目に詳細が入っていた。

PDF の `/OCProperties` には、エラー、情報、警告、すべての問題に対応する 4 個のレイヤーがあった。
詳細ページにはそれぞれを参照するマーク付きコンテンツがあった。
概要ページのリンクの移動先は `[null /Fit]` で、Poppler の `pdfinfo` も注釈の移動先について警告した。
同じ fixture を全 3 ページ解析した PDF レポートは、概要 1 ページと詳細 3 ページの計 4 ページだった。
全ページ版の概要リンクは元の空白ページに対応するレポートの 3 ページ目を参照し、`pdfinfo` の警告もなかった。
さらに 2 から 3 ページに限定した版は、概要 1 ページと詳細 2 ページだった。
空白の詳細の 72 × 72 pt のページはレポートの 2 ページ目だが、概要リンクの移動先は 504 × 360 pt の 3 ページ目だった。
fixture 10 では、2 ページ目だけに限定すると概要リンクの移動先が欠け、2 から 3 ページに限定すると別の詳細ページを指した。

### 仕上がり領域の外にある矩形の除去

fixture 20 に、プリプレスライブラリの `完全にページ領域外にあるページオブジェクトを削除` のうち、説明に仕上がり領域とある項目を適用した。
前回はトンボと裁ち落としサイズに関する別の項目を使い、3 個の矩形が残った。

今回は仕上がり内の橙の矩形と、仕上がり境界をまたぐ緑の矩形は形状が変わらず、仕上がりの外側にある青の矩形だけが消えた。
保存前後で MediaBox、TrimBox、BleedBox は一致した。
[仕上がり領域外を除去した PDF](2026-12-14-fixture-pdfs.md "acrobat-preflight-fixtures/final-sweep/20-acrobat-removed-outside-trim.pdf")

### PDF のバージョンを変更

Sol は fixture 25 に単独フィックスアップ「PDF 1.4 として保存」を適用した。
別名保存した版のファイルヘッダーは `%PDF-1.4` で、元は `%PDF-1.7` だった。
出力のカタログには上書き用の `/Version` がなかった。
全 6 ページで CMYK の描画値と文字列が一致し、Helvetica を指すフォントリソース名は `/F1` から `/T1_0` に変わった。
Poppler の 96 dpi 描画は全ページで全画素が一致した。
[PDF 1.4 として保存した対照](2026-12-14-fixture-pdfs.md "acrobat-preflight-fixtures/final-sweep/25-acrobat-pdf14.pdf")

### フォームと画像のインベントリ

fixture 13 を全ページ対象にし、フォーム XObject を含むインベントリを生成した。
出力は 3 ページで、概要の後にフォーム XObject の詳細が 2 ページあった。
入力 PDF にある異なるフォームの定義は `/FormXob.Leaf` と `/FormXob.Parent` の 2 個で、`Parent` からも `Leaf` を参照している。
この fixture ではインベントリのフォーム詳細の数がフォーム定義の数と一致した。
先のオブジェクト種別一覧では、各ページに塗りを配置した回数を数えていた。

fixture 15 は両ページを対象にし、画像の最小寸法を 50 px から 1 px に変えてインベントリを生成した。
3 ページのレポートの詳細に、800 × 800 px と 200 × 200 px の DeviceRGB 画像が各 1 点出た。
先のオブジェクト種別一覧では、どちらの画像も実効解像度は 300.0 ppi だった。
インベントリの画素数には格納された画像の寸法が出たため、クリッピングされた大きな画像と事前にクロップした画像を区別できた。

### 監査追跡の再作成

fixture 18 の元の PDF と一時コピーを、取り込み済みの警告プロファイルで解析した。
警告 1 件の結果から監査追跡を埋め込んで別名保存すると、どちらも Acrobat が「監査追跡を埋め込めませんでした。」と表示した。
先に作成できたときは、解析結果の注釈を挿入した版を入力に使った。
手順をそろえるため、一時コピーに結果の注釈を挿入して別名保存した。
その版を同じプロファイルで再解析すると警告 1 件を検出し、監査追跡を埋め込んだ PDF を保存できた。
XMP に警告 1 件と前回と同じフィンガープリントが入り、署名フィールドの `/ByteRange` も確認した。
今回の試行では注釈を入れる前は 2 回とも失敗し、先に注釈を保存してからの試行では成功した。

作成した PDF の「表示」からサイドパネルの「規格」を開くと、監査追跡には実行したプロファイル名と警告の結果が出た。
「プロファイルのメッセージダイジェストを確認...」を押すと、このコンピューターにインストールされているプロファイルとは一致しないと表示された。
監査の作成時は取り込み直した調査ライブラリを選択した状態で、全ライブラリ検索から必須ライブラリの警告プロファイルを選んでいた。
必須ライブラリを選択し直し、同じ監査 PDF を再照合しても不一致だった。

### 印字可能なコードを使う空グリフの対照

fixture 11 の空グリフが検出されなかったため、文字 B の PDF 内のコードを WinAnsi の `0x42` にした対照を追加した。
1 ページ目には輪郭のある B、2 ページ目には輪郭のない B、3 ページ目には通常の空白をそれぞれ配置した。
PDF 側の Unicode 対応では、1 と 2 ページ目が B、3 ページ目が空白である。
Poppler の 96 dpi 描画では 1 ページ目だけに描画があり、2 と 3 ページ目は全画素が白だった。
Acrobat では「文字は空白ではないが、グリフが空」を全 3 ページに適用した。
Acrobat Pro DC 2015 とプリプレスの両ライブラリで、エラーと警告は 0 件だった。
印字可能なコードで B を参照し、Unicode 対応にも B を入れた 2 ページ目は、今回も該当しなかった。
[印字可能なコードの空グリフ対照](2026-12-14-fixture-pdfs.md "acrobat-preflight-fixtures/final-sweep/35-printable-empty-glyph.pdf")

### プロファイルを指定した一括処理の再試行

Sol は取り込み済みの独自警告プロファイルをプリフライトのステップに指定し、警告とエラーの一覧を PDF にするガイド付きアクションを保存した。
処理対象には、fixture 18 と fixture 25 の一時コピーを登録した。
画面上の「開始」は、キーと座標の操作を試しても表示が変わらず、一括レポートも作られなかった。
macOS の別のクリック経路でも結果は同じで、その時点で Apple Event による Acrobat の前面化もタイムアウトした。

再起動後も、既定の PDF アプリを変更する確認が開いた状態では調査用 PDF への切り替えが止まった。
Acrobat の確認だけを撮影して選択肢を読み、Tab で「いいえ」に移動して Space で閉じると、通常の fixture 21 の画面に戻った。

### カスタムチェックを含むライブラリの往復

Sol は小規模の調査用ライブラリに独自プロファイルを取り込み、そのライブラリだけを検索してプロファイルがあることを確認した。
ライブラリを `.kfpl` に書き出し、別名の `Golem Research Library With Check Reimported` として読み込んだ。
読み込んだライブラリのプロファイルで fixture 18 の全 6 ページを解析すると、書き出す前と同じように 1 ページ目の Helvetica 4.0 pt に警告が 1 件出た。
カスタムチェックの 2 条件と重大度は、ライブラリにまとめて移したときにも同じ fixture で再現した。

### ドロップレットでの一括処理

同じ警告プロファイルで、警告またはエラーの一覧を PDF に表示するドロップレットを生成した。
Acrobat が書き出したアプリを `codesign --verify --strict` で調べると、arm64 の署名が無効だと表示された。
元のアプリと、調査用コピーにアドホック署名を付けて同じ署名検査を通した版の両方に、fixture 18 と 25 のコピーを渡した。

macOS 上では両方のドロップレットのプロセスが起動したが、どちらも Acrobat に一覧を表示しなかった。
2 本の入力ファイルは元とバイト単位で一致した。
署名検査を通るコピーからも結果を得られず、元の署名が無効だったことだけでは実行結果を説明できなかった。

## PDF/A-4e の識別子を一つずつ変えた追試

fixture 30 の XMP を基準に、識別子を一つずつ変えた 3 本を作った。
各版の PDF ヘッダーは `%PDF-2.0` で、ページの描画命令は fixture 30 と一致した。
Acrobat API の `PDF/A-4e:2020` と veraPDF 1.30.4 の `-f 4e` で解析した。

| 対照 | Acrobat API | veraPDF |
| --- | --- | --- |
| fixture 30 の `part=4`、`conformance=E`、`rev=2020` | エラー 0 件 | 前回の解析で適合 |
| [`conformance=F` に変更](2026-12-14-fixture-pdfs.md "acrobat-preflight-fixtures/final-sweep/36-pdfa4e-f-declaration.pdf") | 1 件。準拠レベルが `E` でない | 不適合。6.7.3-3 |
| [`rev` を削除](2026-12-14-fixture-pdfs.md "acrobat-preflight-fixtures/final-sweep/36-pdfa4e-no-revision.pdf") | エラー 0 件 | 不適合。6.7.3-5 |
| [`part=3` に変更](2026-12-14-fixture-pdfs.md "acrobat-preflight-fixtures/final-sweep/36-pdfa4e-part-three.pdf") | 2 件。バージョン番号の不一致と PDF/A エントリの書式 | 不適合。6.7.3-2 |

今回の API は `F` の明示を検出した一方、`rev` がない版は検出しなかった。
先の `conformance` 自体がない版もエラー 0 件だったため、今回の fixture では識別子に誤った値を入れた場合と、必須の識別子を省いた場合で判定が分かれた。
今回の結果は AppleScript から生成した規格プロファイルで得た。
[veraPDF の判定規則](https://github.com/veraPDF/veraPDF-validation-profiles/wiki/PDFA-Part-4-rules)

Astra の指摘を受け、fixture 30 の XMP の `rev=2020` を `rev=2019` に変えた PDF を追加した。
XMP のほかの属性と描画命令は一致したが、PDF の再保存でオブジェクト番号は変わった。
Acrobat は「PDF/A-4e への準拠を確認」でエラーと警告が 0 件、veraPDF は欠落版と同じ 6.7.3-5 で不適合と判定した。
Acrobat が報告した完全パスと未保存の変更がないことを確認し、解析前後の SHA-256 は `2c10e8e50bf274db43fec7a3d0a00e36b46968cf389fd88f9282629cd35291ae` で一致した。
この試験では `rev` の欠落と、誤った値 `2019` の両方が Acrobat API で検出されなかった。
[改訂年だけを変えた対照](2026-12-14-fixture-pdfs.md "acrobat-preflight-fixtures/final-sweep/37-pdfa4e-wrong-revision.pdf")

### 監査追跡 PDF の署名とダイジェストの照合

監査追跡付きの fixture 18 から `/adbe.pkcs7.detached` の CMS 署名を取り出した。
`/ByteRange` が指定する 2 区間は `[0, 2729, 7475, 54411]` で、ファイル末尾までを含む 57,140 バイトを連結した。
LibreSSL 3.3.6 の `openssl cms -verify -binary -inform DER -noverify` で、元の署名対象は終了コード 0 だった。
連結したデータの中央の 1 バイトを変えた対照では終了コード 4 だった。

この確認は証明書の信頼性を検査せず、埋め込まれた CMS 署名と対象バイト列の一致を確かめた。
同じ PDF で前に出たダイジェストの不一致は、Acrobat がインストール済みのプリフライトプロファイルと照合した結果である。

### 1 ページ目から範囲を限定した PDF レポート

Sol は fixture 10 の 1 から 2 ページに限定し、プリプレスの単独チェック「ページが空である」で、2 ページ目の空白を 1 件検出した。
結果画面で指定した範囲を確認し、PDF レポートを別名で保存した。

レポートは概要 1 ページと詳細 2 ページで、概要のリンクは 72 × 72 pt のレポート 3 ページ目を指した。
同じ空白ページが該当した 4 回の試験では、全ページを解析した版と 1 から 2 ページに限定した版で正しい詳細を指した。
2 ページ目から始めた 2 種類の範囲では、失われたリンク先か、別の詳細ページを指したリンクが出た。

### 注釈を付けずに別名保存した版の監査追跡

Sol は fixture 18 のコピーを Acrobat で別名保存し、結果の注釈を入れずに、前と同じプロファイルで全 6 ページを解析した。
警告 1 件の結果から監査追跡を埋め込むと、別名の PDF に保存できた。
保存前の対照には全ページに注釈がなく、監査追跡付きの PDF の 1 ページ目には署名用の `/Widget` だけがあった。
監査追跡の XMP では警告 1 件、ダイジェストは前回と同じ `P80336b4ad7f229c1a46fd10d17f39e33` だった。

この手順で監査追跡の作成に成功したため、結果注釈の挿入は必須の手順ではない。
別名保存で PDF の構造も変わったので、元の版で埋め込めなかった原因はまだ分離できていない。
[注釈なしで別名保存した対照](2026-12-14-fixture-pdfs.md "acrobat-preflight-fixtures/final-sweep/38-acrobat-resaved-no-annotations.pdf")

別名保存で fixture 38 に追加された文書の XMP とトレーラーの `/ID` を切り分ける対照を用意した。
4 本の PDF は fixture 18 とヘッダー、描画命令、Helvetica と Courier のフォント辞書が一致し、すべてのページに注釈がない。
XMP と `/ID` はそれぞれ fixture 38 の値を使った。
[両方なし](2026-12-14-fixture-pdfs.md "acrobat-preflight-fixtures/final-sweep/39-audit-control-neither.pdf") [XMP だけ](2026-12-14-fixture-pdfs.md "acrobat-preflight-fixtures/final-sweep/39-audit-control-xmp.pdf") [`/ID` だけ](2026-12-14-fixture-pdfs.md "acrobat-preflight-fixtures/final-sweep/39-audit-control-id.pdf") [両方あり](2026-12-14-fixture-pdfs.md "acrobat-preflight-fixtures/final-sweep/39-audit-control-both.pdf")

Sol は入力を Acrobat で再保存せず、同じ警告プロファイルで各 PDF の全 6 ページを解析した。
いずれも警告は 1 件だった。

| 入力の XMP | 入力の `/ID` | 監査追跡を埋め込んだ PDF の保存 |
| --- | --- | --- |
| なし | なし | 「監査追跡を埋め込めませんでした。」 |
| あり | なし | 成功。Acrobat が署名を有効と表示 |
| なし | あり | 「監査追跡を埋め込めませんでした。」 |
| あり | あり | 成功。Acrobat が署名を有効と表示 |

この fixture では fixture 38 由来の XMP を追加すると埋め込みに成功し、入力の `/ID` の有無は成否に影響しなかった。
XMP のどの内容が必要かは、この比較では調べていない。

### CID フォントで輪郭の有無を比較する対照

fixture 35 の TrueType フォントを、Type 0 フォントとその下位の CIDFontType2 から参照する対照を作った。
各ページには順に輪郭のある B、輪郭のない B、空白、`.notdef` を置いた。
`ToUnicode` で対応する文字は順に B、B、空白、Z である。
Poppler の 96 dpi のグレースケール描画では、1 と 4 ページ目に白以外の画素がそれぞれ 2,080 個あり、2 と 3 ページ目はすべて白だった。
[CID フォントの輪郭対照](2026-12-14-fixture-pdfs.md "acrobat-preflight-fixtures/final-sweep/40-cidfont-glyph-contours.pdf")

Acrobat Pro DC 2015 ライブラリの単独チェックを全 4 ページに適用した。
「文字は空白ではないが、グリフが空」はエラーと警告が 0 件だった。
「文字は .notdef グリフを参照」は 4 ページ目だけに 1 件を検出し、結果には埋め込まれた TrueType (CID) の 60 pt の文字として表示された。
輪郭のない B を使う 2 ページ目は、どちらのチェックにも該当しなかった。

同じ fixture で「文書内のすべてのフォントに関する内部構造を参照...」を開くと、2 種類の埋め込み TrueType フォントのテーブル一覧が出た。
`cmap`、`head`、`hmtx`、`loca`、`glyf` などを確認できた。
Acrobat は輪郭のある B を持つフォントで `loca` オフセットの整列に関する表示を出し、輪郭のない B を持つフォントでは `Wrong 'loca' offset entry` と表示した。
空グリフの 0 件は、この `loca` 構造を持つフォントでの結果である。

### 最小限の XMP を付けた監査追跡の対照

fixture 39 の結果を受け、`dc:format` だけを持つ短い XMP で監査追跡を埋め込めるかを調べる対照を作った。
2 本の XML 本体は同じで、片方だけに XMP パケットの開始と終了を示す `xpacket` の処理命令を付けた。
両方とも fixture 39 と同じ描画命令を持ち、トレーラーに `/ID` はない。
[処理命令あり](2026-12-14-fixture-pdfs.md "acrobat-preflight-fixtures/final-sweep/41-minimal-xmp-packet.pdf") [処理命令なし](2026-12-14-fixture-pdfs.md "acrobat-preflight-fixtures/final-sweep/41-minimal-xmp-xml-only.pdf")

Sol は入力を再保存せず、fixture 39 と同じ警告プロファイルで各 PDF の全 6 ページを解析した。
どちらも警告 1 件で監査追跡を埋め込め、Acrobat は保存後にすべての署名が有効だと表示した。
この fixture では `dc:format` だけの XMP で埋め込め、`xpacket` の処理命令も成否に影響しなかった。

### 空白ページが複数ある場合のレポート対照

fixture 10 のレポートのリンク先を、検出ページが複数ある場合でも確かめられるようにした。
fixture 42 は 6 ページで、2、4、5 ページ目が空白である。
各ページの幅を順に 144、160、176、192、208、224 pt としたので、書き出したレポートの詳細ページを幅で同定できる。
[空白ページが複数ある対照](2026-12-14-fixture-pdfs.md "acrobat-preflight-fixtures/final-sweep/42-multi-hit-report-range.pdf")

Sol は「ページが空である」を 2 から 5 ページと全 6 ページに適用し、同じ形式で PDF レポートを保存した。
どちらの概要にも空白の 2、4、5 ページへのリンクが並んだ。
概要のリンクの `/Dest` を取り出し、参照先の詳細ページを幅で照合した。

| 概要に表示された元 PDF のページ | 2 から 5 ページを解析した版の移動先 | 全ページを解析した版の移動先 |
| --- | --- | --- |
| 2 | 元 PDF の 3 ページ目、幅 176 pt | 元 PDF の 2 ページ目、幅 160 pt |
| 4 | 元 PDF の 5 ページ目、幅 208 pt | 元 PDF の 4 ページ目、幅 192 pt |
| 5 | `/Dest` の参照先が `null` | 元 PDF の 5 ページ目、幅 208 pt |

2 ページ目から始めた版では、参照できた 2 本のリンクがそれぞれ次の詳細ページを指し、最後のリンクには参照先がなかった。
全ページ版では 3 本とも対応する詳細へ移動できる参照を持っていた。

### 組み込みプロファイルのダイジェスト照合

Sol は fixture 07 を Acrobat で別名保存し、全ライブラリ検索で Acrobat Pro DC 2015 の組み込みプロファイル「オーバープリントに設定された白のオブジェクトを一覧表示」を選んだ。
解析では白いオブジェクトに情報 1 件が出た。
監査追跡を保存すると、署名が有効と表示され、XMP にプロファイル名と情報 1 件、ダイジェスト `Pfcd3a149ec83e40f2ef53ca7d3e5ed9c` が入った。

規格サイドパネルで「プロファイルのメッセージダイジェストを確認...」を選ぶと、このコンピューターにインストールされているプロファイルと一致しないと表示された。
組み込みプロファイルでも検索経由で実行したこの試行では照合が一致しなかった。
プロファイルが属するライブラリに直接切り替えた状態での同じ試験はできなかった。
[試料 07 の別名保存版](2026-12-14-fixture-pdfs.md "acrobat-preflight-fixtures/final-sweep/43-acrobat-resaved-white-overprint.pdf")

### グリフの `loca` オフセットをそろえた対照

fixture 40 のフォントの内部構造に関する表示を受け、各グリフの `loca` オフセットを 4 バイト境界にそろえ、輪郭のないグリフにもゼロ輪郭のヘッダーを置いた。
輪郭のある B を含むフォントのオフセットは 0、28、40、68、輪郭のない B を含むフォントでは 0、28、40、52 である。
4 ページとも描画命令と抽出される文字は fixture 40 と同じで、Poppler の 96 dpi グレースケール描画も全画素が一致した。
Acrobat で fixture 44 を開くと、輪郭のない B を含む `PrintableGlyphControlEmpty` を抽出できないという警告が出た。
抽出警告が出た版で単独チェックの結果は比較しなかった。
[グリフのオフセットをそろえた対照](2026-12-14-fixture-pdfs.md "acrobat-preflight-fixtures/final-sweep/44-cidfont-aligned-glyph-contours.pdf")

fixture 45 ではゼロ輪郭のヘッダーを追加せず、fixture 40 と同じ長さ 0 の範囲を残してオフセットだけをそろえた。
輪郭のある B を含むフォントのオフセットは 0、28、28、56、輪郭のない B を含むフォントでは 0、28、28、28 となった。
フォントのテーブル内容で差があるのは `glyf`、`head`、`loca` で、全ページの描画結果は fixture 40 と一致した。
Sol が Acrobat で一時コピーを開いた直後には、fixture 44 と同じフォント抽出警告は表示されなかった。
Acrobat の再起動後に同じ一時コピーが前面にあることを確かめた。
内部フォント構造では、輪郭のある B を持つフォントの `loca` の整列に関する表示が消えた。
輪郭のない B を持つフォントには引き続き `Wrong 'loca' offset entry` が出た。
Acrobat Pro DC 2015 ライブラリの 2 つの単独チェックを全 4 ページに適用すると、空グリフは 0 件で、`.notdef` は 4 ページ目だけに 1 件だった。
2 つのチェックの結果は fixture 40 と同じだった。
[オフセットだけをそろえた対照](2026-12-14-fixture-pdfs.md "acrobat-preflight-fixtures/final-sweep/45-cidfont-alignment-only.pdf")

### 輪郭のないグリフの後ろに未使用グリフを置いた対照

fixture 45 で輪郭のない B を持つフォントの末尾に、ページが参照しない輪郭グリフを加えた。
fixture 46 では輪郭のない B の区間は長さ 0 のままで、オフセットは 0、28、28、28、56 になった。
全ページの描画命令、抽出される文字、Poppler の描画結果は fixture 45 と一致した。
[輪郭のない B を末尾から外した対照](2026-12-14-fixture-pdfs.md "acrobat-preflight-fixtures/final-sweep/46-cidfont-empty-nonterminal-glyph.pdf")

Acrobat で開いた直後にフォント抽出警告は出なかった。
内部フォント構造では、輪郭のない B を持つフォントの直下にテーブル一覧が表示され、fixture 45 にあった `Wrong 'loca' offset entry` は表示されなかった。
Acrobat Pro DC 2015 ライブラリの「文字は空白ではないが、グリフが空」は全 4 ページで 0 件だった。
この fixture では `loca` の指摘が消えても、輪郭のない B は同じチェックに該当しなかった。

### スナップビューの表示試験

fixture 45 の 4 ページ目で検出した `.notdef` の詳細を選ぶと、「スナップビューで表示」にキー操作でフォーカスを移せた。
Space と Return では別のウィンドウが表示されず、座標による操作でもボタンを押せなかった。
再試行では文書を最小化すると画面キャプチャが 0 × 0 px になった。
Finder の「このアプリケーションで開く」で Acrobat を選ぶと fixture 45 の文書ウィンドウに戻った。
スナップビューに表示される内容や倍率の設定は未確認である。

### PDF レポートのハイライト設定

fixture 45 の `.notdef` の結果から「レポートを作成」を開き、PDF レポートの「設定...」を表示した。
既定では概要と詳細がオンで、「問題点を透明マスクでハイライト」が選択されていた。
「問題点をレイヤーでハイライト」に切り替え、設定画面で選択が変わったことを確認した。
設定画面を閉じると保存画面を前面に出せなくなった。
比較用の PDF はどちらも保存されなかった。
この時点では設定が元に戻ったかどうかも確認できなかった。

後の試行では、Acrobat の「ファイル」メニューを開いて閉じたときに「レポートを作成」の保存画面を表示できた。
設定画面を再度開くと、概要と詳細はオンで、ハイライトはレイヤーが選択されたままだった。
設定画面を閉じた後、同じ操作では保存画面を再表示できず、レポートは作成できなかった。
指示者の承認を受けて Acrobat を強制終了し、旧プロセスの終了と新しい標準ウィンドウの起動を確認した。
一時コピーを開いたときに既定の PDF アプリを変更する確認が出た。
確認を閉じようとすると操作ツールは背後の文書だけを取得し、その後は Acrobat の起動を確認できる一方で画面の取得がタイムアウトした。
指示者が既定アプリの変更を断った後も画面の取得がタイムアウトしたため、Acrobat を再度起動し直した。
「ウィンドウ」メニューで確認画面を別のディスプレイに移すと、「いいえ」にフォーカスが表示された。
Space で確認を閉じ、fixture 47 の一時コピーを開けた。

保存済みの fixture 42 の全ページ版では、すべての問題、エラー、警告、情報の表示を制御するレイヤー定義を確認した。
レポートを一時コピーし、表示するレイヤーをすべてオフ、エラーだけオン、すべての問題だけオンにした 3 版を Poppler で 96 dpi のグレースケールに描画した。
3 版で画素が異なったのは詳細ページの左上にある表示だけで、元 PDF の描画内容に差はなかった。
この比較で変えたのは保存済み PDF のレイヤーの初期状態である。

再起動後に fixture 45 の全 4 ページを解析し、`.notdef` の検出 1 件から、設定画面を開かずに PDF レポートを保存した。
出力は概要と詳細の計 5 ページで、「すべての問題」、重大度 3 種類、チェック名「文字は .notdef グリフを参照」の計 5 個のレイヤーがあった。
該当箇所のハイライトは、チェック名のレイヤーまたはエラーのレイヤーが表示されると出るように定義されていた。
出力の一時コピーを Poppler で 96 dpi に描画し、全レイヤーをオフにした場合とチェック名のレイヤーだけをオンにした場合を比べた。
レポートの 5 ページ目では、該当グリフ内の採取点が RGB `(0, 0, 0)` から `(128, 0, 0)` に変わった。

次の保存操作で設定画面を開くと、「問題点を透明マスクでハイライト」が選択されていた。
この状態を設定画面で確定すると保存画面を再び前面に出せず、透明マスクの指定を確認したレポートは得られなかった。
最初の出力について確認できたのは PDF 内のレイヤー構造と描画への効果である。

### 特色と RGB を同じページに置いた対照

fixture 47 は fixture 12 の各ページに DeviceRGB の矩形を 1 個ずつ加えたものである。
矩形の色は `(0.10, 0.45, 0.84)` で、各ページに元からある二つの特色の塗りは濃度 0.8 のままである。
fixture 12 と 47 を Poppler で 72 dpi に描画すると、両ページとも追加した矩形の 5,040 画素だけが異なった。
この対照で特色名、濃度、分版数の保持に加え、RGB の矩形が CMYK に変換されるかを同じページで確認できる。
[特色と RGB の対照 PDF](2026-12-14-fixture-pdfs.md "acrobat-preflight-fixtures/final-sweep/47-spot-and-rgb-colour-control.pdf")

Acrobat の「カラーを Coated FOGRA39 に変換 (特色を維持)」を全 2 ページに適用した。
出力では両ページの青い矩形が DeviceCMYK `(0.827, 0.531, 0, 0)` になり、Coated FOGRA39 の出力インテントが追加された。
特色は引き続き `/Separation` で、濃度は二つの塗りとも 0.8 だった。
特色名は 1 ページ目で `Study Orange` の 1 種類、2 ページ目で `Study Orange` と `Study Orange Alt` の 2 種類だった。
特色の代替色を計算する関数は、計算式の型 4 からサンプル値の型 0 に変わった。
Poppler の 72 dpi 描画では、両ページとも青い矩形の 5,040 画素だけが変わり、特色の矩形の画素は一致した。
[特色を維持して CMYK へ変換した PDF](2026-12-14-fixture-pdfs.md "acrobat-preflight-fixtures/final-sweep/47-acrobat-cmyk-spot-preserved.pdf")

### カスタムチェックの OR 条件

fixture 18 の AND 条件のチェックを複製し、「テキストサイズが 5 pt 未満」と「ベースフォント名が Helvetica」の条件を残して、「いずれかの条件が一致すれば実行」をオンにした。
全 6 ページの解析では、Helvetica 4、5、6 pt の 1 から 3 ページ目と Courier 4 pt の 4 ページ目に、各 1 件のエラーが出た。
同じ fixture の AND 条件で検出されたのは Helvetica 4 pt の 1 ページ目だけだった。
OR 条件では、片方の条件を満たす 3 ページも検出された。

### 残る画面上の比較

レポートの設定画面を閉じた後に保存画面を取得できなくなったため、Acrobat を再起動した。
標準ウィンドウとファイル選択画面は表示されたが、fixture 13 の選択後に操作ツールがタイムアウトし、再接続ではネイティブアプリへの接続を開始できなかった。
操作ツールを初期化して再接続すると、fixture 13 が選択された「開く」画面から文書を開けた。

### 内部 PDF 構造のページ表示

fixture 13 の「PDF の内部構造を参照...」を開き、文書ルートの `/Catalog` から `/Pages` の `/Kids` をたどった。
3 ページ目のリソースから `FormXob.Parent` の `4 0 R` と、その中の `FormXob.Leaf` の `3 0 R` を順に展開できた。
末端の「コンテンツストリーム」には `1 0 0 1 0 0 cm` と `BT` が表示された。
上部の表示切り替えを使うと、文書ルートの直下に 1 から 3 ページが並び、ページの描画命令に関係する `Q`、`BMC`、`BT` などのボタンが表示された。
ページ表示でも 3 ページ目を展開して辞書を確認できた。

### Acrobat でのレポートのレイヤー切り替え

保存済みの fixture 45 のレポートを Acrobat で開き、サイドパネルのレイヤー一覧と、検出結果があるレポートの 5 ページ目を表示した。
初期表示では「すべての問題」がオンで、チェック名のレイヤーはオフだった。
この状態では該当箇所は赤く、両方をオフにすると黒くなった。
チェック名のレイヤーだけをオンにすると該当箇所は再び赤くなった。
表示を初期状態に戻し、PDF は保存しなかった。

別の再起動後に同じ全 4 ページを解析し、同じ 1 件の結果から、設定画面を開かずにレポートを再出力した。
2 本はどちらも概要と詳細を合わせて 5 ページで、同じ名前の 5 個のレイヤーと、検出箇所に同じ表示条件を持っていた。
Poppler で 96 dpi に描画すると、2 本の詳細 4 ページは全画素が一致した。
この時点では透明マスクを明示して保存した出力が得られず、2 種類の設定を比較できなかった。

透明マスク版の保存名を先に入力し、設定画面では透明マスクを選んだ状態で、既定の OK を Return で確定する手順も試した。
この手順でも結果画面に戻り、保存画面を前面から取得できなかった。
この時点では指定した出力先に PDF は作成されていなかった。

### 保存画面の復帰と透明マスクを選んだレポート

前の試行で保存画面が見えなくなったプリフライトの結果画面から、macOS の「ウィンドウ」メニューを開いた。
操作ツールが取得するウィンドウの見出しは、その時点で「プリフライト」から「レポートを作成」に変わった。
メニューを閉じても保存画面が表示され、設定前に入力したファイル名と保存先が残っていた。
透明マスクを選んだ試行の保存画面が復帰したため、そのまま保存し、別の PDF が作成されたことを確認した。

この試行では、設定の確定後も保存画面が残っており、前面に表示されなくなっていた。
「ウィンドウ」メニューで画面を取り戻せたことは確認できたが、設定の確定時にどのウィンドウへフォーカスが移るかを決める条件は未特定である。
macOS の診断ログに保存サービスの CPU 使用量超過があったが、今回の保存画面の試行との時間的な対応は確認できなかった。
[Adobe のプリフライトレポートの説明](https://helpx.adobe.com/acrobat/using/preflight-reports-acrobat-pro.html)

透明マスクを選んだ試行で保存した PDF を、以前に設定画面を開かずに保存した PDF と比較した。
fixture 45 を全 4 ページ解析した `.notdef` 1 件のレポートで、どちらも概要 1 ページと詳細 4 ページだった。
出力にはどちらも同じ名前の 5 個のレイヤーがあり、検出箇所の表示条件、詳細ページのコンテンツストリーム、注釈の種類と位置が一致した。
Poppler で 96 dpi に描画した詳細 4 ページの合計 427,200 画素にも差はなかった。
以前の出力は保存時の設定を確認していないため、この結果だけでは透明マスクとレイヤーの明示指定による差を判断できない。

### レイヤーを明示した保存画面の復旧

同じ結果から「問題点をレイヤーでハイライト」を選んで確定すると、再び操作ツールはプリフライトの結果画面を取得した。
macOS のアクセシビリティ API では「レポートを作成」が Acrobat のメインウィンドウだったが、フォーカスされたウィンドウは「プリフライト」だった。
保存パネルは別のディスプレイに表示されており、ファイル名、保存先、有効な保存ボタンを取得できた。
保存パネルだけを主ディスプレイへ移して前面に出すと、フォーカスも「レポートを作成」に移り、操作ツールから保存できた。
設定の確定後も保存パネルは存在し、結果ウィンドウにフォーカスが残っている間は、操作ツールから保存パネルを取得できなかった。

### 透明マスクとレイヤーを明示した PDF の比較

同じ fixture 45 の全 4 ページを解析し、4 ページ目の `.notdef` の検出 1 件から、設定画面で各方式を選んだ二つのレポートを保存した。
どちらも概要 1 ページと詳細 4 ページである。

| 比較項目 | 透明マスクを選んだ出力 | レイヤーを選んだ出力 |
| --- | --- | --- |
| レイヤー数 | 5 個。すべての問題、重大度 3 種類、チェック名 | 7 個。チェック名、その他のページコンテンツ、単色の背景 4 種類、グリッド |
| 初期表示 | すべての問題 | チェック名、その他のページコンテンツ |
| 検出箇所のある詳細ページの注釈 | `/Square` と `/Popup` | なし |
| 検出グリフ内の採取点の RGB | `(128, 0, 0)` | `(0, 0, 0)` |

採取点は Poppler で 96 dpi に描画したレポート 5 ページ目の左上から横 110、縦 150 画素である。
詳細 4 ページの画素差は順に 1,205、1,205、1,205、3,371 画素だった。
透明マスクを選んだ PDF にもレイヤーがあり、方式の違いはレイヤーの有無だけでは判別できなかった。

### 保存パネルのフォーカスと設定の反映を確かめる対照

同じ結果から透明マスクを選び、概要をオフ、詳細をオンにした対照も作った。
設定の確定後に保存パネルが見えなくなったが、今度はパネルの位置を変えず、Acrobat のアクティブ化と保存パネルの前面化だけでフォーカスを戻せた。
保存パネルの座標は操作の前後で同じで、`AXFocusedWindow` は「プリフライト」から「レポートを作成」に変わった。
この試行では、ディスプレイ間でパネルを移動する必要はなかった。

出力は詳細だけの 4 ページで、各ページの描画命令は透明マスクを選んだ 5 ページ版の詳細と一致した。
概要をオフにした指定が、復帰した保存画面から書き出した PDF に反映されたことを確認した。

最後に、試験開始時の概要オン、詳細オン、透明マスクオン、レイヤーオフに戻し、設定画面で 4 項目を確認して確定した。
その後は保存パネルを取得できなかったため、復元後の出力は確認していない。

## 残っていた五つの操作の再試験

### スナップビューの前面表示

fixture 45 の 4 ページ目で検出された `.notdef` の詳細を選び、スナップビューを開いた。
キー操作の直後には macOS のウィンドウ一覧にスナップビューがなかった。
プリフライトウィンドウを文書と同じ画面へ移してボタンをクリックすると、画面に出ていない「プリフライト: スナップビュー」がウィンドウ一覧に現れた。
Acrobat をアクティブにしてスナップビューだけを文書の近くへ移し、前面に出すと、ウィンドウが画面上に表示された。
スナップビューには、4 ページ目で検出された 60 pt の埋め込み TrueType CID グリフの情報と、黒い矩形が表示された。
背景色は白、ライトグレー 25%、グレー 50%、ダークグレー 75%、黒から選べた。
ライトグレーから白に切り替えると背景が変わり、黒い矩形は表示されたままだった。
表示されていた 25% は背景色の濃さであり、倍率を示す数値や倍率を変える操作は確認できなかった。
試行後の背景色は白のままだった。
[Adobe のスナップビューの説明](https://helpx.adobe.com/acrobat/using/viewing-preflight-results-objects-resources.html)

### ガイド付きアクションの設定画面と処理結果

fixture 18 の作業用コピーから `Golem Research - Helvetica batch configured` を開き、処理一覧に fixture 18 と 25 のコピーがあることを確認した。
個別の期待値は、Helvetica で 5 pt 未満の文字がある fixture 18 の 1 ページ目に警告 1 件、全ページの文字が Helvetica 10 pt の fixture 25 に警告 0 件である。

「開始」にキーボードフォーカスを移し、Space と Return を個別に押した。
直後は開始ボタン、処理一覧、文書タイトルに変化がなかったが、「ファイル」メニューから開く操作をすると「プリフライト: アクションウィザード設定」が前面に出た。
取り込み済みの警告プロファイルと、警告とエラーの一覧を PDF にする指定を確認し、設定を変えずに「保存」を押した。
直後にほかの文書を開こうとすると、アクティブなタスクがあるため開けないという表示が出た。
設定画面まで進んだことと、その設定を保存した直後に Acrobat が別の操作を制限したことを確認した。

最初に設定を保存した回では、処理の完了とレポートの出力を確認できなかった。

再試行では、「開始」をクリックすると、一覧の文書を閉じてから開始するかを尋ねる確認が出た。
「はい」を選んだ後、操作ツールは fixture 18 の画面を取得したが、別ディスプレイ側に Acrobat の確認ウィンドウが残っていた。
そのウィンドウだけを撮影すると、以前に出力した調査用 PDF `45-acrobat-notdef-restored-settings-report.pdf` に対する保存確認だった。
この回では、「開始」を押した後も別文書の保存確認が残っていた。

fixture 18 の画面に戻ると、左下には「キャンセル」と「再開」が表示された。
macOS のウィンドウ一覧では「プリフライト: アクションウィザード設定」が別ディスプレイ側に表示されていた。
設定画面だけを文書のある画面へ移して前面に戻し、設定を保存すると、Acrobat は `Problems (2026_12_06).pdf` をポートフォリオとして開き、一覧に fixture 18 と 25 が出た。
この回では開始操作後に応答が必要なウィンドウが別ディスプレイ側に開き、文書の画面だけでは処理の進行や入力待ちを確認できなかった。

Acrobat から保存したポートフォリオには 1 ページの結果 PDF が 2 本添付されていた。
両方とも `Golem Research - Helvetica warning imported` で 1 から 6 ページを処理したと記載されていた。
fixture 18 は 1 ページ目に警告が 1 件あり、fixture 25 は「問題なし」だった。
この結果は個別の期待値と一致し、入力 2 本の SHA-256 は操作前後で一致した。

未開封の入力だけを処理する対照では、アクションを複製し、既定の入力を現在の文書から fixture 18 と 25 のコピーだけがある専用フォルダーに切り替えた。
ほかの調査用タブを開いたまま fixture 46 のタブから実行したところ、処理一覧は未開封の 2 本だけになった。
「開始」を押すと、一覧の文書を閉じるかを尋ねる確認は出ず、アクションウィザード設定が文書と同じ画面に出た。
設定画面の位置は、直前の試行で文書側へ移した後の位置と同じだった。
同じプロファイルと出力設定を保存すると新しいポートフォリオが開き、専用フォルダーの 2 本を全 6 ページ処理したことと、fixture 18 の警告 1 件、fixture 25 の「問題なし」を確認できた。

今回「開始」に反応がないように見えたのは、別文書の保存確認とアクションの設定画面が、操作中の文書とは別のディスプレイに出たためである。
入力を開いていない対照では、入力を閉じるかを尋ねる確認を避けられた。
設定画面が同じ画面に出た理由を入力の違いだけに絞ることはできない。
設定画面を事前に移動しており、ウィンドウの初期配置を決める条件は未特定である。

[Adobe のガイド付きアクションの説明](https://helpx.adobe.com/acrobat/using/action-wizard-acrobat-pro.html)

### 所属ライブラリから実行したプロファイルのダイジェスト照合

fixture 43 を開き、Acrobat Pro DC 2015 ライブラリに切り替えて、全ライブラリ検索をオフにした。
その状態で組み込みプロファイル「オーバープリントに設定された白のオブジェクトを一覧表示」を選ぶと、1 ページ目に情報が 1 件出た。
監査追跡を別名で保存し、署名が有効と表示された PDF の規格サイドパネルでメッセージダイジェストを照合した。
Acrobat は、このコンピューターにインストールされているプロファイルと一致すると表示した。

今回と、全ライブラリ検索から実行して照合が不一致になった以前の出力は、XMP のプロファイル名と検出件数が一致した。
どちらもエラー 0 件、警告 0 件、情報 1 件で、`profile_fingerprint` は `Pfcd3a149ec83e40f2ef53ca7d3e5ed9c` だった。
照合結果は今回と以前で異なったが、その差を決めた条件は未特定である。
組み込みプロファイルの規則を変更した複製との比較は行っていない。
署名済みの出力は作業用ディレクトリに保存した。

### 空白文字とグリフの輪郭を別々に検査

Acrobat Pro DC 2015 ライブラリの「文字は空白ではないが、グリフが空」を 2 回複製し、それぞれの複製から片方の条件を取り除いた。
fixture 46 の全 4 ページを、条件が 1 個ずつ残った 2 種類のチェックで解析した。
元の組み込みチェックは編集していない。

| チェック | 該当ページ | 検出したフォント |
| --- | --- | --- |
| 「グリフの輪郭を参照」が True でない | 2、3 ページ目に各 1 件 | `PrintableGlyphControlEmpty` |
| 「空白文字が含まれる」が True でない | 1、4 ページ目に各 1 件 | `PrintableGlyphControlDrawn` |

2 ページ目は `ToUnicode` で B に対応し、参照グリフに輪郭がない。
輪郭だけを調べる条件では 2 ページ目を検出したが、空白文字の条件では検出しなかった。
4 ページ目は Z に対応する文字コードが輪郭のある `.notdef` を参照する。
2 条件の検出ページに共通部分はなく、以前に同じ fixture を元の組み込みチェックで解析したときの 0 件と整合した。
2 ページ目で空白文字の条件が該当しない理由は未特定である。

### 内部 PDF 構造の描画命令のグループ化

fixture 13 の内部 PDF 構造をページ別に表示し、1 ページ目の `Contents` でコンテンツストリームを開いた。
3 種類の表示ボタンを順に選び、同じコンテンツストリームのツリーを比較した。

| 表示 | 1 ページ目のツリーの変化 |
| --- | --- |
| `Q` | 2 個の `q` に開閉用の三角が付き、`cm`、`k`、`n`、`re`、`f*` は対応する `q` の下に並んだ |
| `BT/ET` | `BT` に開閉用の三角が付き、`/F1 12 Tf` と `TL` はその下に並んだ。`q` 内の命令は元の並びに戻った |
| `BMC` | `q` と `BT` の命令が元の並びに戻った。このページのストリームに `BMC`、`BDC`、`EMC` はないため、対応するグループは表示されなかった |

このページで切り替えた 3 表示では、前の表示で作ったグループが解除され、選んだ命令の組でツリーが表示された。
[Adobe の内部 PDF 構造の表示モードの説明](https://helpx.adobe.com/jp/acrobat/using/advanced-preflight-inspections-acrobat-pro.html)

同じ fixture の 3 ページ目では、`FormXob.Parent` の `4 0 R` から `FormXob.Leaf` の `3 0 R` をたどり、末端のコンテンツストリームを開いた。
`BT/ET` を選ぶと `1 0 0 1 0 0 cm` に続く `BT` に開閉用の三角が付いた。
その下の命令はウィンドウの表示範囲から外れ、再展開した表示は確認できなかった。

マーク付きコンテンツの対照として、fixture 24 の 1 ページ目も同じビューアで開いた。
切り替える前は `/OC /Visible BDC` と `/OC /Hidden BDC` の後に色指定、長方形、塗りの命令が並び、末尾にそれぞれ `EMC` があった。
`BMC` を選ぶと、両方の `BDC` に開閉用の三角が付き、色指定、長方形、塗りの命令が折りたたまれた。
各 `EMC` は終端に表示されたままだった。
[試料 24](2026-12-14-fixture-pdfs.md "acrobat-preflight-fixtures/final-sweep/24-visible-and-hidden-objects.pdf")

## 再試験で残った条件の切り分け

### スナップビューのウィンドウを拡大したときのグリフ

fixture 45 の 4 ページ目の `.notdef` をスナップビューで表示し直すと、背景はライトグレー 25% だった。
ウィンドウの右下をドラッグした試行では寸法が変わらなかった。
ウィンドウの「拡大/縮小」ボタンを押すと、ウィンドウが 251 × 184 px から 3,840 × 2,130 px になり、グリフの黒い矩形も拡大した。

同じウィンドウを操作の前後で撮影した。
撮影画像の中央行と中央列で RGB の全成分が 60 未満になる最長の連続区間を測ると、矩形は幅 61 px、高さ 80 px から幅 600 px、高さ 768 px になった。
拡大後も背景の指定はライトグレー 25% で、倍率を指定する専用のボタンや入力欄は確認できなかった。
同じボタンをもう一度押すと元の 251 × 184 px に戻り、背景はライトグレー 25% のままだった。

### アクティブなライブラリを切り替えたダイジェスト照合

以前の 2 本の監査付き PDF を、同じ Acrobat セッションで再照合した。
片方は全ライブラリ検索から、もう片方は所属ライブラリから同じ組み込みプロファイルを選んで作成した PDF である。
プリフライト上部で調査対象のライブラリを選び、プリフライトウィンドウだけを閉じてから、各 PDF の規格サイドパネルで結果を確認した。
この試験では PDF を再保存しなかった。

| 選択したライブラリ | 全ライブラリ検索から実行した PDF | 所属ライブラリから実行した PDF |
| --- | --- | --- |
| Acrobat Pro DC 2015 プロファイル | 一致 | 一致 |
| `Golem Research Library Exchange Test` | 不一致 | 不一致 |

同じ監査付き PDF でも、照合前に選んだライブラリを変えると一致か不一致かが変わった。
この比較では、監査追跡を作成したときに全ライブラリ検索を使ったかどうかによる差は出なかった。
以前に不一致が出た時点で照合前にどのライブラリが選ばれていたかは、当時の記録から確認できない。

規則を変更した複製の対照を作るため、所属ライブラリで同じ組み込みプロファイルを選び、「プロファイルを複製」を実行した。
操作の後は fixture 43 の文書画面に戻り、Acrobat をアクティブにして取ったウィンドウ一覧にも、複製の編集画面は現れなかった。
この経路では規則変更の前後で照合を比較できなかった。

### Unicode 対応だけを入れ替えたグリフの対照

最初は fixture 46 に新しい `ToUnicode` ストリームを増分保存で追加した。
Acrobat は文書を表示したが、空白文字の単独チェックを開始すると文書構造が壊れているという通知を出した。
増分保存したファイルでは相互参照の形式も変わっているため、この結果から Unicode 対応の変更だけを原因とは判断できない。

fixture 48 は、fixture 46 の非圧縮の `ToUnicode` にある B と半角空白の対応だけを、同じ長さの 4 バイトの置換で入れ替えた。
描画命令、フォントプログラム、相互参照の位置を保ったまま、各ページから抽出される文字を順に B、B、半角空白、Z から、半角空白、半角空白、B、Z へ変えた。
Poppler の 96 dpi のグレースケール描画は、全 4 ページで変更前と一致した。
[試料 48](2026-12-14-fixture-pdfs.md "acrobat-preflight-fixtures/final-sweep/48-cidfont-swapped-tounicode.pdf")

Acrobat Pro DC 2015 ライブラリで、fixture 46 に使った 2 種類の単独チェックを fixture 48 の全 4 ページに適用した。
fixture 48 はどちらのチェックでも正常に解析できた。
表に挙げたページには、それぞれ 1 件の検出があった。

| チェック | fixture 46 の該当ページ | fixture 48 の該当ページ |
| --- | --- | --- |
| 「空白文字が含まれる」が True でない | 1、4 | 4 |
| 「グリフの輪郭を参照」が True でない | 2、3 | 2、3 |

1 ページ目では輪郭を保ったまま B の対応を半角空白に変えると、「空白文字が含まれる」が True でないという条件から外れた。
輪郭がない 2、3 ページ目では、B と半角空白を入れ替えても同じ条件の検出はなかった。
この fixture では Unicode 対応が判定に影響したが、判定の全体を Unicode 対応だけでは説明できない。

### ドロップレットの署名と Acrobat への処理要求

Acrobat が書き出した Helvetica のドロップレットと、インストール済みのプリフライトプラグインにある `Droplet.app` をファイルごとに比較した。
書き出し版に `profile.kfp` と `settings.xml` が加わっており、実行ファイルと署名リソースを含む両方にあるファイルはバイト単位で一致した。
サンドボックス内の `codesign --verify --strict` では、書き出し元と書き出し版の両方が不合格になった。
同じ検査をサンドボックス外で `arm64` と `x86_64` に分けて実行すると、書き出し元は両方で終了コード 0、書き出し版は両方で終了コード 1 で、署名で保護されるリソースの不一致を示すメッセージが出た。
以前に作ったアドホック署名付きの調査用コピーは、サンドボックス外でも両方で検査を通過した。

書き出し元を一時ディレクトリにコピーし、リソースを追加する条件を変えて署名だけを検査した。
追加しない対照では検査を通過し、`profile.kfp` だけ、`settings.xml` だけ、両方を加えた対照は、どちらのアーキテクチャでも同じリソースの不一致になった。
両ファイルは書き出し元から引き継いだ署名リソースの一覧に含まれていなかった。
書き出し版の署名不一致は、実行ファイルを変更せずにリソースをどちらか一つ追加するだけで再現した。

macOS の `syspolicy_check distribution` でも、書き出し版の `profile.kfp` と `settings.xml` が、それぞれアプリの署名後に追加されたファイルとして報告された。
このコマンドは配布に向けた検査であり、Acrobat が PDF を処理したかどうかは判定しない。
`spctl --assess --type execute` による起動ポリシーの評価でも、書き出し版は署名リソースの不一致で終了コード 1、アドホック署名付きのコピーは `rejected` で終了コード 3 だった。

書き出し版のスクリプトを `osadecompile` で読むと、ファイルを受け取る処理では、Acrobat にプリフライトの Apple Event を送る設定に 1 秒のタイムアウトがあった。
該当処理には、エラーを表示する `on error` 節がなかった。
署名検査とスクリプトの調査では、Acrobat がプリフライトの処理要求を受け取るところまでは確認していない。
以前に結果が出なかった実行が Apple Event のタイムアウトによるものかは確認できなかった。

過去の実行時刻を macOS の統合ログで調べると、`syspolicyd` は書き出し版とアドホック署名付きの調査用コピーで、どちらも確認を表示して応答を待ったと記録していた。
後者については `amfid` にエラーコード `-423` があり、同じログ行の説明にはアドホック署名か認識できない証明書チェーンが挙がっていた。
この記録からは、確認への応答や、Acrobat がプリフライトの要求を受け取ったかどうかは分からない。

Finder の「このアプリケーションで開く」から既定のアプリを変更せずに、fixture 18 のコピーを Adobe が書き出したドロップレットへ渡した。
操作直後、操作ツールのアプリ一覧ではドロップレットが実行中と表示された。
Finder に拒否通知は出ず、ドロップレット自身のウィンドウを取得する操作はタイムアウトした。
同じ時刻の統合ログには、`syspolicyd` が起動確認への応答を待った記録と、その後 `launchservicesd` がドロップレットのプロセスを取得した記録があった。
起動確認に続く `tccd` の要求は `kTCCServiceDeveloperTool` を対象としていた。
このログから Acrobat が PDF を受け取ったことは確認できない。
後で取得したプロセス一覧には該当する実行ファイルがなく、Acrobat は直前の調査用 PDF を表示していた。
試験用の入力フォルダーとその親ディレクトリで、試験後に作成されたレポートは見つからなかった。
今回のドロップレットは概要 PDF を表示する設定で、`settings.xml` の成功側とエラー側の出力先はいずれも空だった。
合格、警告、エラーの振り分け結果は確認できなかった。

### 日本語と 5 書体を含む Golem 出力のアウトライン化

Golem で生成した案内冊子のコピーに、Acrobat 必須ライブラリの「フォントをアウトラインに変換」を全 2 ページに適用し、別名で保存した。
フィックスアップの結果画面で適用件数や警告は確認できなかった。
Poppler のフォント一覧では、処理前にあった 5 種類の埋め込みフォントが処理後は 0 種類になった。
各ページから抽出した空白以外の文字は、1 ページ目で 267 文字、2 ページ目で 154 文字から、ともに 0 文字になった。
PDF のページ内容から `BT`、`Tj` などのテキスト命令が消え、曲線や塗りの命令が増えた。

1 ページ目の画像は 1,600 × 760 画素で、展開した画素データも処理前と一致した。
2 ページ目の PDF 図版は描画命令の種類と順序、不透明度 0.52 を保ったが、曲線の座標値の末尾が変わった。
Poppler で 144 dpi の RGB 画像に描画すると、各ページの 1,400,812 画素のうち、1 ページ目は 38,990 画素、2 ページ目は 21,616 画素で差が出た。
前後の 2 ページを並べて目視した範囲では、見出し、本文、図のキャプションとページ番号を引き続き読めた。
1 ページ目の等幅書体で表示した `STOP-01` も残った。
行単位の脱落や大きな位置ずれは見つからなかったが、一文字ずつ輪郭を照合してはいない。

[処理前の案内冊子](2026-12-14-fixture-pdfs.md "acrobat-preflight-fixtures/practical/golem-japanese-river-guide.pdf") [アウトライン化した案内冊子](2026-12-14-fixture-pdfs.md "acrobat-preflight-fixtures/final-sweep/49-golem-river-guide-acrobat-outlined.pdf")

### 配置倍率の異なるカラー画像のダウンサンプル

fixture 50 は 900 × 600 画素の同じ RGB 画像を 5 ページに配置した。
1 から 4 ページ目の実効解像度は順に 300、450、500、600 ppi で、5 ページ目は同じ画像を 300 ppi と 600 ppi で配置した。
Acrobat 必須ライブラリの「450 ppi を超えるカラー画像を 300 ppi にダウンサンプル」を全ページに適用し、別名で保存した。
フィックスアップの結果画面で適用件数や警告は確認できなかった。

出力では、各ページが別々に参照していた 5 個の画像オブジェクトが 1 個に統合された。
画像の画素寸法と展開したデータは入力と一致し、6 箇所の配置で実効解像度は変わらなかった。
同じ画像データの統合がダウンサンプルの判定に影響したかを確かめるため、配置命令を保ち、ページごとに異なる画素データを使う fixture 51 も用意した。

[試料 50](2026-12-14-fixture-pdfs.md "acrobat-preflight-fixtures/final-sweep/50-image-downsample-ppi-control.pdf") [試料 50 の出力](2026-12-14-fixture-pdfs.md "acrobat-preflight-fixtures/final-sweep/50-acrobat-image-downsampled.pdf") [試料 51](2026-12-14-fixture-pdfs.md "acrobat-preflight-fixtures/final-sweep/51-image-downsample-distinct-control.pdf")

fixture 51 に同じフィックスアップを適用すると、1、2 ページ目の画像データは変わらず、3、4 ページ目の画像は 300 ppi まで下がった。
5 ページ目では 2 箇所が同じ画像オブジェクトを参照したまま、画像の画素寸法が 900 × 600 から 450 × 300 に変わった。
結果として、元が 300 ppi の配置は 150 ppi、元が 600 ppi の配置は 300 ppi になった。

| ページ | 処理前の実効解像度 | 処理後の実効解像度 | 処理後の画像の画素寸法 |
| --- | --- | --- | --- |
| 1 | 300 ppi | 300 ppi | 900 × 600 |
| 2 | 450 ppi | 450 ppi | 900 × 600 |
| 3 | 500 ppi | 300 ppi | 540 × 360 |
| 4 | 600 ppi | 300 ppi | 450 × 300 |
| 5 | 300、600 ppi | 150、300 ppi | 450 × 300 を 2 箇所で共有 |

この対照では、共有した画像の画素数が減ると、しきい値を超えなかった配置の実効解像度も下がった。
fixture 50 で画像を統合する処理と解像度を判定する処理の順序は、保存した PDF だけでは確認できない。
[試料 51 の出力](2026-12-14-fixture-pdfs.md "acrobat-preflight-fixtures/final-sweep/51-acrobat-image-downsampled.pdf")

### ダウンサンプル後の低解像度の検出

fixture 51 の処理前後を、Acrobat Pro DC 2015 ライブラリの「カラーおよびグレースケール画像の解像度が 200 ppi 未満である」で全 5 ページずつ解析した。
処理前は問題なしと表示された。
処理後は 5 ページ目にエラーが 1 件あり、詳細では 216 × 144 pt、150 ppi の RGB 画像が示された。
共有画像へのダウンサンプルで解像度が下がった配置を、修正後のプリフライトで検出できた。

### 同じ画素データを持つ別々の画像を配置した対照

fixture 52 の各ページには、別々の画像オブジェクトを 300 ppi と 600 ppi で配置した。
1 ページ目の 2 個は同じ画素データを持ち、2 ページ目の 2 個は画素データが異なる。
同じ 300 ppi へのダウンサンプルを全 2 ページに適用した。

| ページ | 処理後の画像オブジェクト | 処理後の実効解像度 |
| --- | --- | --- |
| 1 | 450 × 300 画素の 1 個を 2 箇所で共有 | 150、300 ppi |
| 2 | 900 × 600 画素と 450 × 300 画素の 2 個 | 300、300 ppi |

入力時の画像オブジェクトを分けても、画素が同じ 1 ページ目の出力では統合され、元が 300 ppi だった配置も解像度が下がった。
画素が異なる 2 ページ目では、元が 300 ppi の画像は画素数を維持した。
保存結果だけでは、画像が統合された時点とダウンサンプルが適用された時点の前後関係は分からない。

[試料 52](2026-12-14-fixture-pdfs.md "acrobat-preflight-fixtures/final-sweep/52-image-downsample-unshared-placements-control.pdf") [試料 52 の出力](2026-12-14-fixture-pdfs.md "acrobat-preflight-fixtures/final-sweep/52-acrobat-image-downsampled.pdf")

### XML の保存先を指定したドロップレットの再試験

Acrobat の標準画面から `Golem Research - Helvetica warning imported` を指定したドロップレットを書き出した。
成功側とエラー側の両方で XML レポートをオンにし、PDF の移動と監査追跡の埋め込みはオフにした。
成功側とエラー側に別々のフォルダーを選んだ。
書き出した `settings.xml` には、両方のフォルダーがドロップレットの親ディレクトリからの相対パスで記録されていた。

サンドボックス外の `codesign --verify --strict` は、書き出し時に追加された `settings.xml` と `profile.kfp` を列挙し、終了コード 1 で終わった。
`spctl --assess --type execute` の終了コードも 1 で、署名リソースの不一致が報告された。
これらは事前の検査結果である。

Finder から fixture 25 と fixture 18 を順に別々に渡した。
どちらの操作直後もドロップレットは実行中と表示されたが、指定した両フォルダーに XML は作成されなかった。
個別検査では fixture 25 が問題なし、fixture 18 が警告 1 件だったが、この再試験から各入力の振り分けは確認できない。

統合ログには、2 回とも起動確認への応答待ちと、その後に別々のプロセスが `AppTranslocation` 以下の一時パスから起動した記録があった。
Apple の説明によれば、この機能はアプリのパスを変更し、アプリ外のファイルを相対パスで参照する動作に影響する。
今回のドロップレットがどのパスを基準に出力先を解決したかは確認できていない。
[Apple の App Translocation の説明](https://developer.apple.com/documentation/xcode/packaging-mac-software-for-distribution)

### ページ範囲を限定した XML レポートの参照先

fixture 42 の全 6 ページと 2 から 5 ページに、プリプレスライブラリの「ページが空である」を適用し、結果をそれぞれ XML に保存した。
Acrobat の画面では、どちらも 3 ページにエラーが計 3 件だった。
XML の各 `hit` が参照するページの `nr` と `mediabox` を、元の PDF のページ番号と幅に照合した。

| 空白ページ | 全ページの XML での参照 | 2 から 5 ページの XML での参照 | 元のページ幅 |
| --- | --- | --- | --- |
| 2 | `PAG2` → 2 | `PAG1` → 2 | 160 pt |
| 4 | `PAG4` → 4 | `PAG3` → 4 | 192 pt |
| 5 | `PAG5` → 5 | `PAG4` → 5 | 208 pt |

範囲を限定した XML では、解析範囲の先頭ページに `PAG1` が割り当てられ、`nr` には元のページ番号が残った。
すべての `hit` は元の空白ページに一致した。
同じ fixture で範囲を限定した以前の PDF レポートには、概要から詳細への参照先にずれがあったが、この XML では対応が保たれた。

### 出力先を絶対パスにしたドロップレットの対照

出力先の参照方法を切り分けるため、ドロップレットの親ディレクトリの外に成功用とエラー用のフォルダーを作り、Acrobat の標準画面で指定した。
書き出した `settings.xml` では、2 個の出力先が絶対パスで記録され、それ以外の設定は相対パスの版と一致した。
`profile.kfp` も、書き出し時に再生成された識別子とその参照、更新日時を除いて一致した。
署名検査と起動ポリシー評価は相対パスの版と同じく、署名リソースの不一致で終了コード 1 だった。

同じ fixture 25 と 18 を Finder から順に渡すと、どちらの操作直後もアプリ一覧でドロップレットが実行中と表示された。
統合ログには 2 回とも起動確認への応答待ちが記録され、その後、異なる一時パスで起動したプロセスを確認できた。
成功用とエラー用の両出力フォルダーは空のままだった。
後のプロセス一覧には該当するドロップレットが見つからなかった。
この環境では出力先を絶対パスにしても振り分け結果を得られなかった。
Acrobat が処理要求を受け取ったかどうかは確認できなかった。

#### 相対パス版と絶対パス版の実行時の終了理由

両版の計 4 回の起動を macOS の統合ログで再照合した。
`AppTranslocation` のパスから相対パス版と特定した PID 46115 と 58158 について、`syspolicyd` はそれぞれ 9 時 13 分 5 秒と 9 時 14 分 45 秒に Gatekeeper の拒否による終了を記録していた。
`AppTranslocation` のパスから絶対パス版と特定した PID 12300 と 15433 について、`syspolicyd` はそれぞれ 9 時 26 分 41 秒と 9 時 29 分 10 秒に Gatekeeper の拒否による終了を記録していた。
4 回とも、直後に同じ PID の終了通知が RunningBoard に届いた。
アプリ一覧で一時的に実行中と表示された後、4 回とも Gatekeeper によって終了していた。

同時刻のプライバシー権限ログは開発者ツール権限の事前照会を記録していた。
これは Acrobat に Apple Event を送る許可の照会とは別である。
Gatekeeper が拒否した詳細はログで伏せられているため、事前に見つかった署名リソースの不一致が実行時の拒否理由だったかは確認できない。
Acrobat が処理要求を受け取ったことや、fixture を振り分ける処理が実行されたことも、このログからは確認できない。

### 複製したカスタムプロファイルの重大度と監査追跡

「必須」ライブラリの `Golem Research - Helvetica warning imported` を複製し、`Golem Research Digest Severity Control` と命名した。
注釈のない fixture 18 の別名保存版を全 6 ページ解析し、1 ページ目の Helvetica に警告が 1 件出た結果を、監査追跡付きの PDF として別名保存した。
XMP に複製の名前、エラー 0 件、警告 1 件、情報 0 件と `P845b4ec15b3145ef995add87661f2d9d` が入っていた。

照合前に選択されたライブラリは Acrobat Pro DC 2015 で、複製が属する「必須」と異なっていた。
規格サイドパネルで照合すると、インストールされているプロファイルと一致しないと表示された。
この結果だけでは重大度を変更した場合の照合は比較できない。

同じ複製を編集し、Helvetica の 5 pt 未満を検出するチェックの重大度を「警告」から「エラー」に変更した。
同じ未署名の入力を全 6 ページ再解析すると、1 ページ目に同じチェックのエラーが 1 件出た。
この結果を再び別名で保存した。

| 複製の重大度 | XMP に記録された件数 | XMP のフィンガープリント |
| --- | --- | --- |
| 警告 | エラー 0 件、警告 1 件、情報 0 件 | `P845b4ec15b3145ef995add87661f2d9d` |
| エラー | エラー 1 件、警告 0 件、情報 0 件 | `P23037be7a8cce68f06b2957343a55191` |

両方の PDF の XMP に同じ複製名があり、重大度の変更前後でフィンガープリントは異なった。
警告版の SHA-256 はエラー版を保存する前後で一致した。
未署名入力と署名付きの 2 本で、展開したページのコンテンツストリームは全 6 ページで一致した。

所属する「必須」ライブラリで 2 本を照合するため、別の fixture からプリフライトを開き直し、ライブラリ選択を試した。
アクセシビリティ経由のクリックは `AXError.notImplemented` を返し、プリフライトを前面に戻してからのクリックでも候補を取得できなかった。
「必須」で警告版とエラー版を照合した結果は未確認である。

プリフライトを、fixture 42 の文書ウィンドウと重ならない位置へ移して再試行した。
macOS のウィンドウ一覧で両方が画面内にあることを確認したが、操作ツールはライブラリボタンの位置で対象ウィンドウを取得できなかった。
別経路では、ボタンの座標で最前面と判定されたのが Dock だったため、クリックは行わなかった。
プリフライトを文書の下と別ディスプレイに置いた対照でも、ボタンがあるウィンドウを最前面と確認できず、クリックを送らなかった。
試行後はプリフライトを元の位置へ戻した。

### 所属ライブラリ内で組み込みプロファイルを複製した対照

Acrobat の「ウィンドウ」メニューで調査用文書を選べない状態のとき、macOS のウィンドウ一覧には「スキャンされた PDF を補正」が別ディスプレイ側に残っていた。
その画面だけを文書側へ移してキャンセルすると、プリフライトの操作に戻れた。
この後もライブラリのプルダウンから「必須」には切り替えられなかった。

選択中の Acrobat Pro DC 2015 ライブラリで全ライブラリ検索をオフにし、組み込みの「オーバープリントに設定された白のオブジェクトを一覧表示」を複製した。
`Golem Research White Overprint Digest Control` と名付けた複製が、同じライブラリの一覧に表示された。
未署名の fixture 43 の 1 ページ目をこの複製で解析すると、「白のオブジェクトが抜きに設定されていない」が情報 1 件として出た。

監査追跡を別名保存し、XMP でエラー 0 件、警告 0 件、情報 1 件と `P7b214035c73e881d514c91021c552059` を確認した。
Acrobat Pro DC 2015 を選んだ状態でプリフライトだけを閉じ、情報版の規格サイドパネルから照合すると、一致と表示された。

同じ複製で、白の塗りを調べる規則だけを「情報」から「警告」に変更し、白の線を調べる規則は「情報」に残した。
バイト単位で一致する未署名の fixture 43 のコピーを再解析すると、同じ塗りに警告が 1 件出た。
再び監査追跡付きの PDF を別名で保存した。
警告版の XMP はエラー 0 件、警告 1 件、情報 0 件で、フィンガープリントは `Pb290b7f42d3fe8e6d3dcc79d79f5ca00` だった。
未署名の fixture と署名付きの 2 本は、展開したページのコンテンツストリームが一致した。

| 照合時にインストールされていた複製 | 情報版の監査追跡 | 警告版の監査追跡 |
| --- | --- | --- |
| 塗りの規則が「情報」 | 一致 | 未作成 |
| 塗りの規則が「警告」 | 不一致 | 一致 |

照合するライブラリを Acrobat Pro DC 2015 に固定したまま、複製の重大度を変えると、同じ情報版 PDF の照合表示は一致から不一致に変わった。
変更後の複製で作った警告版は一致した。
両方の監査付き PDF の SHA-256 は、最後の照合の前後で一致した。

### ページラベルを持つ PDF の範囲指定

fixture 53 は、fixture 42 の各ページの内容と寸法を保ち、`/PageLabels` で先頭から `i`、`ii`、`iii`、`A-1`、`A-2`、`A-3` のラベルを付けた。
ファイル内の並び順で 2、4、5 ページ目が空白であり、対応するラベルは `ii`、`A-1`、`A-2` である。
[試料 53](2026-12-14-fixture-pdfs.md "acrobat-preflight-fixtures/final-sweep/53-page-labels-range-control.pdf")

Acrobat の文書ナビゲーションでは、先頭ページが `i` と表示された。
プリフライトで数値の 2 から 5 を入力し、「ページが空である」を実行すると、結果の見出しは「ページ 2 - 5」で、2、4、5 ページにエラーが各 1 件出た。
fixture 42 で使用したプリプレス版と、fixture 53 で選んだ Acrobat Pro DC 2015 版は、XML に記録された `dict_key` と `creator_id` が一致した。

fixture 53 の XML では、解析対象の 4 ページに、ファイル内での順番を表す `nr` と表示ラベルの `pagelabel` が別々の属性として入った。
検出結果の参照をたどると、`nr` の 2、4、5 に対し `pagelabel` は `ii`、`A-1`、`A-2` だった。
同じ数値範囲を指定した fixture 42 の XML と比べると、参照 ID、元のページ番号、ページ幅は一致した。

同じ範囲欄に `ii` と `A-2` を値として設定しても、表示は 2 と 5 のままだった。
開始欄にキーボードフォーカスを移して `ii` と入力した試行でも、欄の値は 2 から変わらなかった。
この試行では、表示ラベルを直接入力して解析できなかった。
[Adobe のページラベルの説明](https://helpx.adobe.com/hk_en/acrobat/desktop/edit-documents/organize-pages/renumber-pages.html)

### 直前に XML を保存したときのレポート形式

fixture 53 の XML レポートを保存した後、同じ fixture の数値範囲 2 から 5 を解析し、レポートをもう一度保存した。
保存画面に「PDF レポート」と表示されていたため、形式を選び直さず、拡張子 `.pdf` の名前で保存した。
得られたファイルは `%PDF-` で始まらず、XML として読み込めた。
最初の XML と比較すると、再生成されたルールセット識別子と日時だけが異なり、ページラベルと検出結果は一致した。

次の試行では、保存画面の形式をいったん XML にしてから PDF に切り替えた。
画面とアクセシビリティ情報の両方で「PDF レポート」の選択と別のファイル名を確認して保存したが、出力の先頭は XML 宣言で、XML として読み込めた。

PDF レポートの設定を開くと、「概要」と「詳細」はどちらもオフだった。
ハイライト方式を保って「概要」と「詳細」をオンにし、設定を確定した。
その直後はプリフライトにフォーカスが戻ったが、保存パネルを文書と同じディスプレイに移して保存できた。
この出力は `%PDF-1.6` で始まり、概要 1 ページと詳細 4 ページを持つ PDF だった。

再度「概要」と「詳細」を両方オフにした対照では、設定の確定後も別ディスプレイに保存パネルがあった。
保存名と「PDF レポート」の表示をそのパネルで確認したが、アクセシビリティ経由でウィンドウを取得できず、保存は確かめられなかった。
したがって、この試行から両方をオフにしたことだけが XML 出力の原因とは断定できない。

### ページラベルを持つ PDF レポートの参照先

fixture 53 の PDF レポートの概要に表示された検出ページは数値の 2、4、5 だった。
レポート自体の 5 ページには `i`、`ii`、`iii`、`A-1`、`A-2` の表示ラベルが付いていた。
概要リンクの `/Dest` を調べると、2 と 4 はそれぞれ幅 176 pt と 208 pt の詳細ページを指し、5 の参照先は `null` だった。
同じ範囲の fixture 42 の PDF レポートでも参照先は同じで、fixture 53 のページラベルを加えた対照でも、概要から詳細へのずれが再現した。

### 保存パネルを残した回の Acrobat の終了

12 月 6 日の「概要」と「詳細」を両方オフにした回では、11 時 28 分に保存パネルを撮影した時点で、保存ボタンと指定したファイル名が表示されていた。
保存パネルは別ディスプレイにあり、Quartz のウィンドウ一覧には載っていたが、その後のアクセシビリティ API からは取得できなかった。

11 時 35 分 26 秒に macOS の保存パネルサービスが、同 29 秒に Acrobat 本体が終了した。
macOS の統合ログを `log show` で確認すると、`launchd` は両プロセスについて `exited due to SIGKILL | sent by Activity Monitor` と記録していた。
保存パネルを取得できなくなったのは強制終了より前であり、その時点の操作不能の原因はこのログからは特定できない。

### 再起動後の保存パネルのフォーカス

Acrobat を起動し直し、fixture 53 の数値範囲 2 から 5 で「ページが空である」を再解析した。
「PDF レポート」の設定で「概要」と「詳細」が両方オンであることを確かめて設定画面を閉じると、アクセシビリティ API が返すフォーカス先はプリフライトだった。
そのときも保存パネルは別ディスプレイにあり、Quartz のウィンドウ一覧では表示中だった。

保存パネルだけを主ディスプレイに移し、Acrobat をアクティブにしてパネルを前面に出すと、フォーカス先は保存パネルに戻った。
この状態で保存すると、概要 1 ページと詳細 4 ページから成る PDF 1.6 が出力された。
設定画面を閉じた直後にフォーカスがプリフライトに戻る現象は、「概要」と「詳細」が両方オンでも起きた。

### 概要と詳細を両方オフにしたレポート

再起動後の PDF 保存に続けて、XML を保存せずに同じ解析結果のレポートを作った。
「PDF レポート」を選び、「概要」と「詳細」を両方オフにした。
ハイライト方式を保ち、保存パネルにフォーカスを戻してから、画面の形式表示とファイル名を照合して保存した。
出力は PDF 1.6 の 1 ページで、本文は概要レポートだった。
次の保存で設定を開き直すと「概要」はオン、「詳細」はオフだった。
両方がオフの状態は次の回の設定表示まで保持されなかった。
両方をオフにして確定する操作だけでは、先に観察した XML 出力は再現しなかった。

最後に「概要」と「詳細」を両方オンに戻して保存すると、出力は再び 5 ページの PDF 1.6 だった。
この回の保存パネルは前の 2 回と異なる位置にあり、座標を変更せず、Acrobat のアクティブ化とパネルを前面に出す操作でフォーカスが戻った。

### 再起動後に XML 保存履歴を作った対照

概要と詳細が両方オンの PDF を保存した直後、同じ fixture、同じ範囲、同じ解析結果を使い、形式に「XML レポート」を明示して保存した。
保存画面を開き直すと、初期表示は「PDF レポート」だった。
PDF レポートの設定を開かず、拡張子 `.pdf` の別名で保存したところ、出力は XML だった。
この操作順では、概要と詳細をオフにしなくても、XML を先に保存すると次の画面の PDF 表示と実際の出力形式の食い違いが再現した。

続いて保存画面の形式を PDF から XML に切り替え、再び PDF を明示して保存した。
設定画面を開かずに保存すると、この出力も XML だった。
最初の XML と、PDF と表示されていた 2 回の XML は、ルールセットの識別子と日時を除くと内容が一致した。

その後、同じ「PDF レポート」の設定を開くと、概要と詳細が両方オフと表示された。
値を変更せずに OK で確定し、座標を変えずに保存パネルを前面に戻して保存すると、出力は 1 ページの PDF 1.6 だった。
この版の Acrobat では、XML を保存した直後に次の保存画面で PDF と表示されても、XML が出力されることを再現した。
PDF を選び直す操作では解消せず、PDF レポートの設定を開いて確定する手順で PDF 出力に戻った。

次に設定を開くと、概要はオン、詳細はオフと表示された。
詳細をオンに戻して保存すると、概要 1 ページと詳細 4 ページの PDF 1.6 が出力された。

### PDF レポートの設定を閉じる操作の対照

同じ解析結果で XML を先に保存し、PDF と表示された次の保存画面で設定を開いた。
概要と詳細は両方オフだった。
画面とアクセシビリティ情報では OK だけがあり、Escape を 1 回押しても設定画面が閉じなかった。
この方法では、設定を取り消した場合の出力形式を比較できなかった。

続けて値を変更せずに OK を押し、保存パネルの座標を変えずにフォーカスを戻して保存した。
出力は、前の試行と同じく 1 ページの PDF 1.6 だった。

XML を保存し直して、次の保存画面では PDF レポートの設定を開かなかった。
保存パネルが「PDF レポート」と表示されている状態で、Acrobat をアクティブにしてパネルを前面に出した。
この回はパネルの座標を変えず、操作の前後でフォーカス先は保存パネルのままだった。
`.pdf` の名前を指定して保存しても、出力は XML だった。
この条件では、設定を開かず前面に出す操作を加えても、出力形式は PDF に戻らなかった。

概要と詳細をオンに戻す回では、別ディスプレイに表示された保存パネルの座標を変えず、Acrobat をアクティブにしてパネルを前面に出すと、フォーカスがプリフライトから保存パネルに戻った。
復元後の出力は PDF 1.6 の 5 ページだった。
最後に機能のページ範囲限定を解除し、アクセシビリティ情報でオフを確認した。
