# InDesign のプリフライト機能の一覧

調査日は 2026 年 12 月 7 日である。
macOS の日本語版 InDesign 2027 を、DOM の `app.version` が返す `22.0.0.104` で調べた。
目的は、Golem の `golem preflight` と、PDF だけを検査する catra の仕様を後で書くための材料として、InDesign のプリフライトとその周りの機能を漏れなく並べることである。
Acrobat のプリフライトは [Acrobat のプリフライト比較](2026-12-05-acrobat-preflight.md) で扱い、ここでは扱わない。
前の調査の [InDesign と Golem の比較](2026-12-05-indesign-and-incopy.md) で確かめたことは繰り返さず、必要な箇所でリンクする。

## 調べ方と根拠

事実の根拠は、InDesign で動かした ExtendScript とその出力、InDesign の中の文字列と辞書、InDesign が書き出したファイル、画面の操作のツールの応答の四つである。
スクリプトは `osascript` から InDesign の `do script` で動かした。
スクリプトは [scripts/](indesign-preflight-fixtures/2026-12-07/scripts/) に、出力は [raw/](indesign-preflight-fixtures/2026-12-07/raw/) に置いた。
fixture の文書は一時ディレクトリに新しく作り、利用者の文書は開いていない。

同じ日に、第 1 回の調査の抜けを埋める調査を、スクリプトとプラグインの文字列でもう一度した。
この文書では、これを第 2 回と呼ぶ。
[確かめられなかったこと](#確かめられなかったこと) の節の「2 回目の調べ」は、別に行った全画面の操作の調べで、第 2 回とは別のものである。
第 2 回のスクリプトは [scripts/round2/](indesign-preflight-fixtures/2026-12-07/scripts/round2/) に、出力は [raw/round2/](indesign-preflight-fixtures/2026-12-07/raw/round2/) に置いた。
スクリプトの中の出力先は一時ディレクトリのままで、出力を後で fixtures に写した。
第 2 回では、文書のウィンドウを開いた fixture と、AppleScript の `delay` でアイドルを挟んだ読み取りも使った。
画面の文言は、プラグインのリソース (`idrc_ACTD`、`idrc_MENR`、`idrc_VIEW`、`idrc_PMST` など) から `strings` で抜いたキーを `app.translateKeyString` で訳したものと、DOM の `app.menus` と `app.menuActions` から読んだものである。
訳せたキーは 25 のプラグインの 3,631 件で、[ui-strings-ja-plugins.tsv](indesign-preflight-fixtures/2026-12-07/raw/round2/ui-strings-ja-plugins.tsv) にある。

第 3 回は、InDesign を動かさずに、ディスクの上のファイルだけで文言を補った。
InDesign は第 2 回の終わりから応答しないままなので、第 3 回では InDesign と InCopy に一切触れていない。
各プラグインの日本語の文言は、`Adobe InDesign 2027.app/Contents/MacOS/` の下の `<プラグイン>.InDesignPlugin/Versions/A/Resources/idrc_PMST/<番号>.idrc` にあった。
このファイルは、先頭の 12 バイトに 3 つの uint32 (ロケール、8、総サイズ) を持ち、続いて長さ (uint16) と UTF-8 の文字列の組を、キー、値の順に並べる。
ロケールは 1 が英語、5 が日本語で、たとえば `1001.idrc` が英語、`1005.idrc` が日本語だった。
キーは多くの場合、英語の文言そのもの (例 `&Keep Violations`) か、`k` で始まる名前である。
組版、スペルチェック、ハイパーリンク、条件テキスト、検索と置換、フォントの 23 のプラグインから 2,397 行を [ui-strings-ja-disk.tsv](indesign-preflight-fixtures/2026-12-07/raw/round3/ui-strings-ja-disk.tsv) に抜き出し、同じキーの英語の文言を添えた。
値に改行を含む行の一部は、抜き出しのときに落ちた (検索と置換のパネルは第 2 回の 940 件に対して 937 件)。

第 2 回の終わりに、InDesign が応答しなくなった。
手書きの OPI の EPS を配置するスクリプトの途中で、主スレッドが `EPS Page Item` と `AdobeMPS` の中で 100% の CPU を使い続けた (`sample` の出力で確かめた)。
強制終了はこの調査の権限で許されなかったので、InDesign はその状態のまま残した。
そのため、配置 PDF への反応、残りのルールの fixture、報告の書き出し、`Flag` の綴り、パッケージの取りやめの試験は動かせず、各節で未確認と書いた。

画面の操作では、ほとんど何も確かめられなかった。
背景からの操作で、ステータスバーのプリフライトメニューを三度押したが、三度とも「Click aborted (user interrupt)」で中断された。
メニューから「ウィンドウ／出力／分版プレビュー」は押せたが、開いたパネルはウィンドウの一覧にも画像にも現れなかった。
第 1 回では、全画面の操作の許可は求めない方針だったので、ダイアログとパネルの見た目、並び、ラベルの位置は、すべて未確認である。
全画面の操作を承認した後の試みは、[確かめられなかったこと](#確かめられなかったこと) の節にある。
操作とツールの応答は [ui-attempts.txt](indesign-preflight-fixtures/2026-12-07/raw/ui-attempts.txt) に書き写した。

Adobe のヘルプのページも読めなかった。
helpx.adobe.com の 10 ページを取りにいき、すべて HTTP 403 が返った。
そのため、この文書の UI の文言は、InDesign の中の文字列を `app.translateKeyString` で日本語に戻したものである。
文字列のキーと訳は [ui-strings-ja.tsv](indesign-preflight-fixtures/2026-12-07/raw/ui-strings-ja.tsv) に 458 件ある。
キーは、プラグイン `Package and Preflight` と `Package and Preflight UI` のバイナリから `strings` で抜き出した。

第 2 回でも Adobe のヘルプは読めなかった。
Internet Archive の写しを試したが、取得の道具が web.archive.org を拒み、写しの一覧の問い合わせも途中から HTTP 502 になった。
写しが残っていたのは `透明の分割・統合`、オーバープリント、PDF の設定の 3 ページだけで、本文は一つも取れなかった。
検索の結果からは、ヘルプの置き場所が helpx.adobe.com/indesign/desktop/print/preflight/に移ったことだけが分かり、その本文も読んでいない。
InDesign の中を探しても、スクリプトの DOM の OMV の XML と SDK のヘッダーは見つからなかった。
そのため、第 2 回でも UI の文言の根拠は InDesign の中の文字列と DOM である。

プログラムで読む一覧は次の五つである。

| ファイル | 中身 | 行数 |
| --- | --- | --- |
| [rules.tsv](indesign-preflight-fixtures/2026-12-07/rules.tsv) | ルール ID、カテゴリー、UI の名前、[基本] での状態、オプションと既定値、Golem での分類 | 38 |
| [options.tsv](indesign-preflight-fixtures/2026-12-07/options.tsv) | ルールのデータオブジェクトの名前、型、既定値、単位か整数の意味、UI のラベルのキーと訳 | 93 |
| [comparison-codes.tsv](indesign-preflight-fixtures/2026-12-07/comparison-codes.tsv) | 整数のデータオブジェクトの値と意味と、選択肢の文言の推定 | 16 |
| [messages.tsv](indesign-preflight-fixtures/2026-12-07/messages.tsv) | 検出したルールの、結果のカテゴリーと問題の見出し | 30 |
| [print-readiness.tsv](indesign-preflight-fixtures/2026-12-07/print-readiness.tsv) | AI アシスタントの Print Readiness の検査ごとの中身、しきい値、出典の行 | 26 |

## 機能の全体

InDesign のプリフライトの周りには、検査を決めるもの、検査を走らせるもの、出力の前に人が目で確かめるものがある。
次の表は、この調査で扱った機能と、確かめた方法をまとめたものである。

| 機能 | 確かめた方法 | 結果の節 |
| --- | --- | --- |
| ライブプリフライトとプリフライトパネル | DOM、文字列、メニューの DOM。パネルの見た目は未確認 | [プリフライトパネルとライブプリフライト](#プリフライトパネルとライブプリフライト) |
| AI アシスタントの Print Readiness | 付属の UXP の JavaScript を読んだ | [Print Readiness](#print-readiness) |
| InCopy のプリフライト | InCopy の DOM とプラグイン | [InCopy](#incopy) |
| 出力と書き出しの警告、開くときの警告、アクセシビリティ、データ結合、ブックの同期、フォント検索 | プラグインの文字列とメニューの DOM | [プリフライトの周りの警告](#プリフライトの周りの警告) |
| プロファイルとルール | DOM で全ルールを追加し、データオブジェクトを列挙 | [ルールの一覧](#ルールの一覧) |
| [基本] プロファイル | DOM | [基本プロファイル](#基本プロファイル) |
| プロファイルの読み込みと書き出し | IDML の書き出しと `loadPreflightProfile` | [IDPP の形式](#idpp-の形式) |
| 検査の範囲 | DOM で値を変えて検査 | [検査の範囲](#検査の範囲) |
| 報告の書き出し | DOM と付属のスクリプト | [報告の書き出し](#報告の書き出し) |
| ブックのプリフライト | DOM | [ブックのプリフライト](#ブックのプリフライト) |
| パッケージ | DOM で実行し、出力仕様書を読んだ | [パッケージ](#パッケージ) |
| 分版プレビューとインキ管理 | DOM のインキの値とプラグインの文字列。パネルの見た目は未確認 | [分版プレビューとインキ管理](#分版プレビューとインキ管理) |
| `透明の分割・統合` のプレビューとプリセット | DOM のプリセットとプラグインの文字列。プレビューの見た目は未確認 | [`透明の分割・統合`](#透明の分割統合) |
| オーバープリントプレビューと色の校正 | ウィンドウ付きの文書の `layoutWindows[0]` とメニューの DOM | [オーバープリントプレビュー](#オーバープリントプレビュー) |
| Golem の診断のコードからの対応 | 診断の一覧と、この文書の結果 | [Golem のコードから見た対応](#golem-のコードから見た対応) |
| PDF 書き出しプリセットと PDF/X | DOM | [PDF 書き出しプリセット](#pdf-書き出しプリセット) |
| フォント検索、ドキュメントフォント、リンクパネル | DOM の状態の値とパッケージの出力 | [フォントとリンクの状態](#フォントとリンクの状態) |
| スクリプトの DOM | reflect と AppleScript の辞書 | [スクリプトの DOM](#スクリプトの-dom) |

## ルールの一覧

InDesign 2027 のプリフライトのルールは 38 個である。
`app.allPreflightRuleIDs` は 38 個の ID を返し、`app.preflightRules` も 38 個を返した。
空のプロファイルに 38 個をすべて追加でき、データオブジェクトは合わせて 93 個だった。
[all-preflight-rule-ids.txt](indesign-preflight-fixtures/2026-12-07/raw/all-preflight-rule-ids.txt) ／ [dom-rules.tsv](indesign-preflight-fixtures/2026-12-07/raw/dom-rules.tsv) ／ [rules.jsx](indesign-preflight-fixtures/2026-12-07/scripts/rules.jsx)

プラグインのバイナリには、ほかに 9 個の `ADBE_` で始まる ID があった。
`ADBE_CompositionViolations`、`ADBE_DPOE`、`ADBE_ImageCompression`、`ADBE_PlacedContentSpot`、`ADBE_PlacedEPS`、`ADBE_PlacedPDF`、`ADBE_RichBlack`、`ADBE_TextAndTransparency`、`ADBE_UnusedColors` である。
この 9 個は `preflightProfileRules.add` が「プリフライトプロファイルルールを追加できません。」で拒み、`app.allPreflightRuleIDs` にも無い。
[binary-adbe-ids.txt](indesign-preflight-fixtures/2026-12-07/raw/binary-adbe-ids.txt) ／ [dom-profiles-and-probe.tsv](indesign-preflight-fixtures/2026-12-07/raw/dom-profiles-and-probe.tsv) ／ [enum.jsx](indesign-preflight-fixtures/2026-12-07/scripts/enum.jsx)

第 2 回で、9 個とも UI の名前のキーが訳せることを確かめた。
キーは `k<名前>RuleDescription` の形で、訳は次の表のとおりである。
バイナリの中で、9 個の ID は `AdobePatentID="B745"` と `kBasicCopy` の直後に並び、`ADBE_RichBlack` と `ADBE_TextAndTransparency` の間に `TestingHelper` という文字列が挟まる。
この並びから、試験用か未公開のルールと推すが、未確認である。
DOM の `PreflightRule.fullFeature` は 38 個とも false で、この 9 個は DOM に現れないので、`fullFeature` との関係も未確認である。
[preflight-binary-unlisted-ids.txt](indesign-preflight-fixtures/2026-12-07/raw/round2/preflight-binary-unlisted-ids.txt) ／ [ui-strings-ja-plugins.tsv](indesign-preflight-fixtures/2026-12-07/raw/round2/ui-strings-ja-plugins.tsv)

| ID | UI の名前 |
| --- | --- |
| `ADBE_CompositionViolations` | 組版違反 |
| `ADBE_DPOE` | DPOE |
| `ADBE_ImageCompression` | 画像圧縮 |
| `ADBE_PlacedContentSpot` | 配置された内容の特色 |
| `ADBE_PlacedEPS` | 配置された EPS |
| `ADBE_PlacedPDF` | 配置された PDF |
| `ADBE_RichBlack` | リッチブラック |
| `ADBE_TextAndTransparency` | テキストと透明度 |
| `ADBE_UnusedColors` | 未使用のカラー |

古い版の IDPP と比べると、ルールは版ごとに増えている。
前の調査で得た印刷会社の IDPP のうち、`product="16.4(55)"` と `17.4(51)` のものは 37 ルールで、この版の 38 ルールから `ADBE_MathExprPlaceHolders` を除いたものと一致した。
`product="6.0(352)"` (CS4) のものは 31 ルールで、さらに `ADBE_HiddenPageItem`、`ADBE_InaccessibleUrlLinks`、`ADBE_MultiPageSizes`、`ADBE_SpanColumns`、`ADBE_TrackedChange`、`ADBE_UnresolvedCaption` が無かった。
どの版の IDPP にも、上の 9 個の ID は無かった。
[vendor-idpp-rule-diff.tsv](indesign-preflight-fixtures/2026-12-07/raw/round2/vendor-idpp-rule-diff.tsv)

カテゴリーは五つある。
`app.allPreflightRuleCategories` は「カラー、ドキュメント、リンク、画像とオブジェクト、テキスト」を返した。
ルールのオブジェクトにはカテゴリーのプロパティが無いので、ルールとカテゴリーの対応は、検査の結果の木の深さ 1 の見出しから実測した。
38 個のうち 30 個は fixture で検出でき、その見出しでカテゴリーが決まった。
30 個のうち `ADBE_StrokeRequirements` と `ADBE_SpellCheck` の 2 個は、第 2 回で検出したものである。
検出できなかった 8 個のうち 7 個は、`app.preflightRules` の索引の並びから推した値を「未確認」と添えて表に載せた。
残りの 1 個 (索引 37) は推していない。
実測した 30 個の索引は、カテゴリーごとに連続した範囲に収まっていた。
第 2 回で実測した 2 個のカテゴリーは、第 1 回に索引から推した値と一致した。
その範囲を、実測した索引を含む最小の区間とし、間と端の検出できなかった索引も同じカテゴリーとみなすと、0 から 2 がリンク、3 から 9 がカラー、10 から 18 が画像とオブジェクト、19 から 31 がテキスト、32 から 36 がドキュメントになる。
リンクの索引 1 と 2 は、索引 0 のすぐ後でカラーの索引 3 の前にあることから推したものである。
索引 37 の `ADBE_MathExprPlaceHolders` は、どの範囲にも入らないので、カテゴリーを推していない。
[trigger-results.tsv](indesign-preflight-fixtures/2026-12-07/raw/trigger-results.tsv) ／ [sweep.tsv](indesign-preflight-fixtures/2026-12-07/raw/sweep.tsv) ／ [sweep2.tsv](indesign-preflight-fixtures/2026-12-07/raw/sweep2.tsv) ／ [trigger.jsx](indesign-preflight-fixtures/2026-12-07/scripts/trigger.jsx)

次の表は、38 個のルールのすべてである。
UI の名前は、DOM の `description` が返した日本語である。
オプションの値は `名前:型=既定値` の形で、新しく追加したルールの既定値と[基本]の値と、[基本プロファイル](#基本プロファイル) の節で述べる `kDigPubProfileName` のプロファイルの値は、93 個とも同じだった。
長さの単位はポイントで、解像度は ppi である。
「Golem での分類」と「対応する Golem のコード」の列は、後の節の [Golem に当てはめたときの分類](#golem-に当てはめたときの分類) で説明する。
カテゴリーの「(未確認)」は索引の並びから推したもので、索引 37 の「未確認」はどの範囲にも入らないものである。

| 索引 | ルール ID | カテゴリー | UI の名前 | [基本] | オプションと既定値 | Golem での分類 | 対応する Golem のコード |
| --- | --- | --- | --- | --- | --- | --- | --- |
| 0 | `ADBE_MissingModifiedGraphics` | リンク | 不明および変更済みリンク | エラー | なし | source | G02033 (ビルドのエラー。ファイルがない) |
| 1 | `ADBE_InaccessibleUrlLinks` | リンク (未確認) | アクセスできない URL リンク | エラー | なし | source | G02060 (ビルドのエラー。URL を指す図版。対応は推定) |
| 2 | `ADBE_OPI` | リンク (未確認) | OPI リンク | 無効 | なし | source (配置 PDF) | なし |
| 3 | `ADBE_TransparencyBlending` | カラー | 必要な透明ブレンドスペース | 無効 | `space:integer=3` | both | なし |
| 4 | `ADBE_CMYPlates` | カラー | シアン、マゼンタまたはイエロープレートの使用を許可しない | 無効 | なし | source (配置 PDF) | G09021 |
| 5 | `ADBE_Colorspace` | カラー | 使用を許可しないカラースペースおよびカラーモード | 無効 | `no_cmyk:boolean=false`<br>`no_gray:boolean=false`<br>`no_hsb:boolean=false`<br>`no_lab:boolean=false`<br>`no_rgb:boolean=false`<br>`no_spot:boolean=false` | source (配置 PDF) | G09008 |
| 6 | `ADBE_SpotColorSetup` | カラー | 特色の設定 | 無効 | `lab_spots:boolean=true`<br>`lab_spots_enabled:boolean=false`<br>`max_spots:integer=1`<br>`max_spots_enabled:boolean=true` | source (配置 PDF) | G09020 (特色を使うかだけ。数と Lab の設定は無い) |
| 7 | `ADBE_Overprint` | カラー | InDesign で適用されたオーバープリント | 無効 | なし | source (配置 PDF) | なし |
| 8 | `ADBE_WhiteOverprint` | カラー (未確認) | 白または［紙色］に適用されたオーバープリント | 無効 | なし | source (配置 PDF) | なし |
| 9 | `ADBE_Registration` | カラー | 適用された [レジストレーション] | 無効 | なし | source (配置 PDF) | なし |
| 10 | `ADBE_ImageResolution` | 画像とオブジェクト | 画像解像度 | 無効 | `bw_max_enabled:boolean=false`<br>`bw_max_res:real=2400`<br>`bw_min_enabled:boolean=true`<br>`bw_min_res:real=800`<br>`color_max_enabled:boolean=false`<br>`color_max_res:real=1200`<br>`color_min_enabled:boolean=true`<br>`color_min_res:real=250`<br>`gray_max_enabled:boolean=false`<br>`gray_max_res:real=1200`<br>`gray_min_enabled:boolean=true`<br>`gray_min_res:real=250`<br>`tolerance:real=0.5` | source (配置 PDF) | G09006, G09007 |
| 11 | `ADBE_ScaledGraphics` | 画像とオブジェクト | 配置されたオブジェクトの縦横の比率を固定しない拡大 / 縮小 | 無効 | `max_scale:real=100.5` | source | なし |
| 12 | `ADBE_TransparencyUsage` | 画像とオブジェクト | 透明度を使用 | 無効 | なし | source (配置 PDF) | なし |
| 13 | `ADBE_ImageColorManagement` | 画像とオブジェクト (未確認) | 画像の ICC プロファイル | 無効 | `no_cmyk_profiles:boolean=true`<br>`no_image_overrides:boolean=true`<br>`overrides_exclude_uncal:boolean=true` | source | G09009 (出力インテントと違う CMYK のプロファイルだけ) |
| 14 | `ADBE_LayerVisibility` | 画像とオブジェクト (未確認) | レイヤー表示のオーバーライド | 無効 | なし | source (配置 PDF) | なし |
| 15 | `ADBE_StrokeRequirements` | 画像とオブジェクト | 最小線幅 | 無効 | `min_width:real=0.125`<br>`min_width_trap_safe_only:boolean=false` | source (配置 PDF) | G09018 |
| 16 | `ADBE_InteractiveContent` | 画像とオブジェクト | インタラクティブ | 無効 | `no_AnimatedObject:boolean=true`<br>`no_Audio:boolean=true`<br>`no_Button:boolean=true`<br>`no_FormField:boolean=true`<br>`no_MSO:boolean=true`<br>`no_Video:boolean=true` | source | なし |
| 17 | `ADBE_BleedTrimHazard` | 画像とオブジェクト | 裁ち落とし / トンボの危険性 | 無効 | `binding_enabled:boolean=false`<br>`binding_width:real=1`<br>`live_b:real=18`<br>`live_l:real=18`<br>`live_r:real=18`<br>`live_t:real=18`<br>`tolerance:real=0.01` | source | G09011, G09012 |
| 18 | `ADBE_HiddenPageItem` | 画像とオブジェクト | 非表示のページアイテム | 無効 | なし | source | なし |
| 19 | `ADBE_OversetText` | テキスト | オーバーセットテキスト | エラー | なし | source | なし (G07105 と G09013 は行長からのはみ出しで、別の事柄) |
| 20 | `ADBE_TextOverrides` | テキスト | 段落スタイルと文字スタイルのオーバーライド | 無効 | `ignore_color_overrides:boolean=false`<br>`ignore_font_overrides:boolean=false`<br>`ignore_kerning_tracking_overrides:boolean=false`<br>`ignore_language_overrides:boolean=false` | source | なし |
| 21 | `ADBE_MissingFonts` | テキスト (未確認) | 環境にないフォント | エラー | なし | source (配置 PDF) | なし |
| 22 | `ADBE_MissingGlyph` | テキスト | 見つからない字形 | 無効 | なし | source (配置 PDF) | G09002, G08100 |
| 23 | `ADBE_SpellCheck` | テキスト | ダイナミックスペルチェックでエラーを検出 | 無効 | なし | source | なし |
| 24 | `ADBE_FontUsage` | テキスト | 使用を許可しないフォントタイプ | 無効 | `no_ATC:boolean=false`<br>`no_Bitmap:boolean=false`<br>`no_CID:boolean=false`<br>`no_MultipleMaster:boolean=false`<br>`no_OpenTypeCFF:boolean=false`<br>`no_OpenTypeCID:boolean=false`<br>`no_OpenTypeTT:boolean=false`<br>`no_TrueType:boolean=false`<br>`no_Type1:boolean=false`<br>`no_protected:boolean=true` | source (配置 PDF) | G09003 |
| 25 | `ADBE_ScaledType` | テキスト | 縦横の比率を固定しない拡大 / 縮小 | 無効 | `ignore_justification:boolean=true`<br>`max_scale:real=100.5` | source (配置 PDF) | なし |
| 26 | `ADBE_SmallText` | テキスト | 最小文字サイズ | 無効 | `minSize:real=4`<br>`minSize_trap_safe_only:boolean=false` | source (配置 PDF) | G09004 |
| 27 | `ADBE_CrossReferences` | テキスト | 相互参照 | 無効 | `xrefs_out_of_date:boolean=true`<br>`xrefs_unresolved:boolean=true` | source | なし |
| 28 | `ADBE_ConditionIndicators` | テキスト | 条件テキストインジケーターをプリント | 無効 | なし | source | なし |
| 29 | `ADBE_TrackedChange` | テキスト | トラックされた変更 | 無効 | なし | source | なし |
| 30 | `ADBE_UnresolvedCaption` | テキスト (未確認) | 未解決のキャプションの変数 | エラー | なし | source | なし |
| 31 | `ADBE_SpanColumns` | テキスト | 順守されていない段抜きと段分割設定 | 無効 | なし | source | なし |
| 32 | `ADBE_PageSizeOrientation` | ドキュメント | ページのサイズと向き | 無効 | `height:real=792`<br>`ignore_orientation:boolean=false`<br>`tolerance:real=0.01`<br>`width:real=612` | both | なし |
| 33 | `ADBE_PageCount` | ドキュメント | 必要なページ数 | 無効 | `comparison_type:integer=2`<br>`comparison_value:integer=1`<br>`comparison_value_aux:integer=1` | source | G09016 (倍数だけ) |
| 34 | `ADBE_BlankPages` | ドキュメント | 白紙 | 無効 | `ignore_master:boolean=true`<br>`ignore_nonprinting:boolean=true` | source | G09017 |
| 35 | `ADBE_BleedSlug` | ドキュメント | 裁ち落としと印刷可能領域の設定 | 無効 | `bleed_b:real=9`<br>`bleed_b_aux:real=9`<br>`bleed_comparison_type:integer=3`<br>`bleed_enabled:boolean=true`<br>`bleed_l:real=9`<br>`bleed_l_aux:real=9`<br>`bleed_r:real=9`<br>`bleed_r_aux:real=9`<br>`bleed_t:real=9`<br>`bleed_t_aux:real=9`<br>`slug_b:real=18`<br>`slug_b_aux:real=18`<br>`slug_comparison_type:integer=3`<br>`slug_enabled:boolean=false`<br>`slug_l:real=18`<br>`slug_l_aux:real=18`<br>`slug_r:real=18`<br>`slug_r_aux:real=18`<br>`slug_t:real=18`<br>`slug_t_aux:real=18`<br>`tolerance:real=0.01` | both | G09010 (塗り足しの幅の下限だけ。印刷可能領域は無い) |
| 36 | `ADBE_MultiPageSizes` | ドキュメント | すべてのページのサイズと向きを同じにする | 無効 | なし | both | なし |
| 37 | `ADBE_MathExprPlaceHolders` | 未確認 | 数式プレースホルダー | エラー | なし | source | なし |

### 整数のオプションの意味

三つのルールは、比較の種類や色空間を整数で持つ。
UI での選択肢の文言は見ていないので、値を一つずつ変えて検査し、結果の文面から意味を決めた。
二つの比較の種類では、値 0 と範囲の外の値は、`dataValue` への代入は通るが、検査を始めると `パラメーターが不正です。 (30477)` で失敗した。
ブレンドスペースの `space` は、0 から 5 のどの値でも検査は失敗しなかった。

| データオブジェクト | 値と意味 | 根拠 |
| --- | --- | --- |
| `ADBE_BleedSlug` の `bleed_comparison_type` と `slug_comparison_type` | 1 は指定値と等しい、2 は最大、3 は最小 (既定値)、4 は範囲 (`bleed_t` から `bleed_t_aux` まで。四辺とも同じ形)。0 と 5 以上は 30477 | [sweep2.tsv](indesign-preflight-fixtures/2026-12-07/raw/sweep2.tsv) ／ [sweep3.tsv](indesign-preflight-fixtures/2026-12-07/raw/sweep3.tsv) |
| `ADBE_PageCount` の `comparison_type` | 1 は正確に N ページ、2 は最低 N ページ (既定値、N は 1)、3 は最大 N ページ、4 は N ページの倍数、5 は N ページと M ページの間 (M は `comparison_value_aux`)。0 と 6 以上は 30477 | 同上 |
| `ADBE_TransparencyBlending` の `space` | 2 は RGB を要求し、3 は CMYK を要求する (既定値)。0、1、4、5 は文書が RGB でも CMYK でも何も報告しなかった | 同上 |

比較の語は、第 2 回でキーの名前と組で読めた。
キーは `kComparison_Equal` (指定値を使用)、`kComparison_Minimum` (最小値)、`kComparison_Maximum` (最大値)、`kComparison_AtLeast` (最小)、`kComparison_AtMost` (最大)、`kComparison_MultipleOf` (倍数)、`kComparison_Between` (範囲) の七つである。
`Package and Preflight UI` のバイナリでは、`bleed_comparison_type` の直後に `kComparison_Equal`、`kComparison_Minimum`、`kComparison_Maximum` が並び、`comparison_type` の直後に `kComparison_AtLeast`、`kComparison_AtMost`、`kComparison_MultipleOf` が並ぶ。
したがって、裁ち落としと印刷可能領域の選択肢は「指定値を使用」「最大値」「最小値」「範囲」、ページ数の選択肢は「指定値を使用」「最小」「最大」「倍数」「範囲」と推す。
並びで隣り合うのは上の三つずつで、`kComparison_Between` の位置は並びからは決まらず、「範囲」は実測した整数 (4 と 5) から推した。
キーの名前は実測した整数の意味と一致するので、整数と文言の対応も [comparison-codes.tsv](indesign-preflight-fixtures/2026-12-07/comparison-codes.tsv) の最後の列のとおりと推す。
ただし、ダイアログの選択肢の並びは見ていないので、この対応は未確認のままである。
同じ並びから、ブレンドスペースの選択肢は「RGB」「CMYK」(`kDocumentRGBSpace`、`kDocumentCMYKSpace`)、`lab_spots` の選択肢は「Lab 値を使用」「CMYK 相当を使用」(`kSpotSetupUseLabValues`、`kSpotSetupUseCMYKEquivalents`) と分かった。
第 1 回にラベルを対応させられなかった 30 個のオプションのうち 28 個に、この並びからラベルのキーを当てた。
残る 2 個は `ADBE_PageCount` の `comparison_value` と `comparison_value_aux` で、専用のラベルのキーが無い。
[preflight-ui-binary-param-order.txt](indesign-preflight-fixtures/2026-12-07/raw/round2/preflight-ui-binary-param-order.txt) ／ [options.tsv](indesign-preflight-fixtures/2026-12-07/options.tsv)

### 検出できなかったルール

第 1 回では 10 個のルールを検出できなかった。
第 2 回で 2 個を検出し、残る 8 個は未確認のままである。
次の表は、10 個それぞれの fixture と結果である。
第 2 回の fixture のうち、白のオーバープリント、環境にないフォント、画像の ICC プロファイル、レイヤーの表示、未解決のキャプション、OPI のものは [placed.jsx](indesign-preflight-fixtures/2026-12-07/scripts/round2/placed.jsx) にまとめたが、OPI の EPS の配置で InDesign が応答しなくなり、結果は一つも得られなかった。

| ルール ID | fixtureと結果 |
| --- | --- |
| `ADBE_InaccessibleUrlLinks` | 未確認。第 1 回に URL へのハイパーリンクを置いたが、報告は無かった。第 2 回の文字列では、このルールの問題の文面が「リンクされた URL はアクセス不可です。」で、リンクのプラグインに「URL リンクにアクセスできません。詳しくは、リンクパネルを参照してください。」がある。したがって、対象はハイパーリンクではなく、リンクパネルに載る URL のリンク (URL で配置した図版や AEM Assets のリンク) と推す。検出させるfixtureは作っていない |
| `ADBE_OPI` | 未確認。第 2 回に OPI 1.3 と 2.0 の注釈を持つ EPS を手で書いて配置したところ ([opi.eps](indesign-preflight-fixtures/2026-12-07/scripts/round2/in/opi.eps))、InDesign が応答しなくなった |
| `ADBE_WhiteOverprint` | 文書の中の要素では未確認。第 1 回に紙色の枠への `overprintFill` は「現在の状態でこのプロパティを適用できません。」で拒まれた ([trigger-setup.tsv](indesign-preflight-fixtures/2026-12-07/raw/trigger-setup.tsv) の 20 行目)。第 2 回に CMYK 0/0/0/0 のスウォッチで塗り、線、文字のオーバープリントを作る手順を書いたが、InDesign が応答しなくなって動いていない。一方、前の調査では、白の塗りにオーバープリントを設定した PDF を配置すると、印刷会社の 5 プロファイルすべてが「内容 には白のオーバープリントがあります。」と報告した ([InDesign と Golem の比較](2026-12-05-indesign-and-incopy.md#細い罫線リンクの変化透明白のオーバープリント)) |
| `ADBE_ImageColorManagement` | 未確認。第 2 回に Generic CMYK Profile を埋め込んだ CMYK JPEG の配置と、RGB 画像のプロファイルの上書きを用意したが、InDesign が応答しなくなって動いていない |
| `ADBE_LayerVisibility` | 未確認。第 2 回に OCG を 4 個持つ PDF を配置して `graphicLayerOptions` で表示を変える手順を用意したが、動いていない |
| `ADBE_StrokeRequirements` | 第 2 回に検出した。第 1 回の不検出は単位の解釈による。第 1 回の文書は線の単位がミリメートルで、`strokeWeight=0.05` は 0.05 mm (約 0.142 pt) と解釈され、既定のしきい値 0.125 pt を上回っていた。第 2 回に `app.scriptPreferences.measurementUnit` をポイントにして線幅を振ると、0.01 pt から 0.124 pt までの 6 本を検出し、0.126 pt 以上は検出しなかった。しきい値を 0.3 にすると 0.2 pt まで検出した。線の単位がミリメートルの文書では「必須: 最小線幅 : 0.044 mm」、ポイントの文書では「0.125 pt」と、文書の線の単位で示した ([thin.tsv](indesign-preflight-fixtures/2026-12-07/raw/round2/thin.tsv) ／ [thin-ptunits.tsv](indesign-preflight-fixtures/2026-12-07/raw/round2/thin-ptunits.tsv) ／ [thin-windowed.tsv](indesign-preflight-fixtures/2026-12-07/raw/round2/thin-windowed.tsv)) |
| `ADBE_MissingFonts` | 未確認。第 1 回に `appliedFont` に無いフォントを入れると 15875、`fontStyle` に無いスタイルを入れると 15874 で拒まれた。第 2 回に、無いフォントを指定したタグ付きテキスト ([missingfont.txt](indesign-preflight-fixtures/2026-12-07/scripts/round2/in/missingfont.txt)) を流し込む手順を用意したが、動いていない |
| `ADBE_SpellCheck` | 第 2 回に検出した。ウィンドウを開いた文書に `Teh quick brwn fox jumpd.` を置き、AppleScript の `delay` で 18 秒のアイドルを挟んでから検査すると、「ダイナミックスペルチェックの問題」と `1 つ以上のスペルミスが見つかりました。` を報告した。第 1 回の文書はウィンドウを開いておらず、アイドルも挟んでいなかった。どちらが働いたかは切り分けていない ([live-read.tsv](indesign-preflight-fixtures/2026-12-07/raw/round2/live-read.tsv) の `explicit` の行) |
| `ADBE_UnresolvedCaption` | 未確認。第 2 回に、ライブキャプションの変数を図版と離れた枠に置く手順を用意したが、動いていない |
| `ADBE_MathExprPlaceHolders` | 未確認。数式の DOM を `reflect` で探す手順を用意したが、動いていない |

第 2 回の最初のライブの試験の文書では、0.05 pt の線と 3 pt の文字が検出されなかった ([live1.tsv](indesign-preflight-fixtures/2026-12-07/raw/round2/live1.tsv) ／ [live-read.tsv](indesign-preflight-fixtures/2026-12-07/raw/round2/live-read.tsv))。
同じ文書で、レジストレーションとスペルチェックは検出した。
線幅だけを振った別の文書では、単位がポイントでもウィンドウ付きでも検出したので、この不検出の理由は未確認である。

### 結果の形

検査の結果は、深さ 1 から 4 の木である。
深さ 1 はカテゴリーと件数、深さ 2 はルールの問題の見出しと件数、深さ 3 は問題のある要素とページ、深さ 4 はさらに細かい要素である。
各行は「問題」「必須」「現在」「修復」などのラベルと値の組を持ち、組の内容は行の文面と同じである。
たとえば最小文字サイズは、4 pt のしきい値を「最小サイズ: 5.644 Q」と Q で示した。
5.644 は 4 pt を Q に換算した値である (4 × 25.4 ÷ 72 ÷ 0.25 = 5.644)。
結果の文面は、ルールの値をポイントで持ち、文書の単位で示す。
第 2 回に、文字の単位が Q で線の単位がミリメートルの文書 (この日本語版で新しく作った文書の既定) では「5.644 Q」と「0.044 mm」、両方をポイントにした文書では「4 pt」と「0.125 pt」と示すことを確かめた。
第 1 回の fixture の「現在のサイズ: 2 Q」も、スクリプトで `pointSize=2` と書いた値が文字の単位の Q で解釈されたものである。
[trigger-results.tsv](indesign-preflight-fixtures/2026-12-07/raw/trigger-results.tsv) ／ [messages.tsv](indesign-preflight-fixtures/2026-12-07/messages.tsv) ／ [thin.tsv](indesign-preflight-fixtures/2026-12-07/raw/round2/thin.tsv) ／ [thin-ptunits.tsv](indesign-preflight-fixtures/2026-12-07/raw/round2/thin-ptunits.tsv)

## 基本プロファイル

[基本]プロファイルは、6 個のルールをエラーにし、残りの 32 個を無効にしている。
エラーにしているのは、`ADBE_MissingModifiedGraphics`、`ADBE_InaccessibleUrlLinks`、`ADBE_MissingFonts`、`ADBE_OversetText`、`ADBE_UnresolvedCaption`、`ADBE_MathExprPlaceHolders` である。
説明文は `リンクされたアイテムが見つからないか、変更されています。``テキストがオーバーセットになっています。``環境にないフォントがテキストに適用されています。``ライブキャプションが未解決です。` の四つの条件しか挙げておらず、URL と数式のルールは説明文に無い。
`p1rule` の行: [dom-rules.tsv](indesign-preflight-fixtures/2026-12-07/raw/dom-rules.tsv)

[基本]は変えられず、埋め込みもできない。
文書への `embed` は「プリセットのプリフライトプロファイルを埋め込むことはできません (80401)」で拒まれた。
`duplicate` で複製すると、名前が「新規プリフライトプロファイル」、説明が `デフォルトのルール設定が適用されたデフォルトプロファイルのコピーです。` のプロファイルができ、これは埋め込めた。
文字列には `^1 プロファイルを変更できません。 ^2 プロファイルを基に新規プロファイルを作成しますか？` もある。
[report.tsv](indesign-preflight-fixtures/2026-12-07/raw/report.tsv) ／ [report.jsx](indesign-preflight-fixtures/2026-12-07/scripts/report.jsx)

アプリには、[基本]のほかに、名前が `kDigPubProfileName` のままのプロファイルがもう一つある。
説明も `kDigPubProfileDescription` のままで、ルールの状態とデータオブジェクトは[基本]と同じだった。
キーの名前からデジタル出版向けのものと推すが、UI に出るかは未確認である。

## プリフライトパネルとライブプリフライト

ライブプリフライトは、編集中の文書を作業用プロファイルで検査し続ける機能である。
文書のウィンドウの下端には、プリフライトプロファイルを選ぶコンボボックスと「プリフライトメニュー」のボタンがあることを、画面の操作のツールが返したアクセシビリティの要素の一覧で確かめた ([ui-attempts.txt](indesign-preflight-fixtures/2026-12-07/raw/ui-attempts.txt))。
パネルの中の表示は未確認である。
前の調査では、ステータスバーの表示が「エラーなし」と「2 個のエラー」に変わり、パネルで「テキスト (2)」まで開けたことを確かめている（[InDesign と Golem の比較](2026-12-05-indesign-and-incopy.md)）。

プリフライトの動作を決めるオプションは、アプリと文書の両方にある。
次の表は、DOM の `preflightOptions` のプロパティと、アプリでの値である。
ページ範囲 (`preflightScope`) は、アプリから読むと `この要求に対して無効なオブジェクトです。 (30614)` になり、文書から読むと `PREFLIGHT_ALL_PAGES` だった。

| プロパティ | 値の種類 | アプリの値 | 辞書の説明 |
| --- | --- | --- | --- |
| `preflightOff` | 真偽 | false | すべての文書かこの文書でプリフライトを切る |
| `preflightWorkingProfile` | 名前かプロファイル | `[基本]` | 作業用プロファイル |
| `preflightProfilePolicy` | `USE_EMBEDDED_PROFILE`、`USE_WORKING_PROFILE` | `USE_EMBEDDED_PROFILE` | 文書やブックを開くとき、埋め込みと作業用のどちらを使うか |
| `preflightEmbedWorkingProfile` | 真偽 | false | 新しい文書に作業用プロファイルを埋め込む。文書から読むと 30614 |
| `preflightScope` | `PREFLIGHT_ALL_PAGES`、`PREFLIGHT_SELECTED_DOCUMENTS`、`PREFLIGHT_ALL_DOCUMENTS` か、`1-3,5` の形の文字列 | 読めない (30614) | 検査するページか文書 |
| `preflightWhichLayers` | `PREFLIGHT_ALL_LAYERS`、`PREFLIGHT_VISIBLE_LAYERS`、`PREFLIGHT_VISIBLE_PRINTABLE_LAYERS` | `PREFLIGHT_VISIBLE_PRINTABLE_LAYERS` | 検査するレイヤー |
| `preflightIncludeObjectsOnPasteboard` | 真偽 | false | ペーストボードの要素も検査する |
| `preflightIncludeNonprintingObjects` | 真偽 | false | 印刷しない要素も検査する |

[dom-reflect.tsv](indesign-preflight-fixtures/2026-12-07/raw/dom-reflect.tsv) ／ [applescript-dictionary-preflight.txt](indesign-preflight-fixtures/2026-12-07/raw/applescript-dictionary-preflight.txt)

パネルとステータスバーのメニューの項目は、第 2 回に DOM の `app.menus` から読んだ。
次の表は、項目を上から順に並べたもので、区切りの線は省いた。
各項目を押したときに開くダイアログの見た目は未確認である。

| メニュー | 項目 |
| --- | --- |
| プリフライトパネルメニュー | プロファイルを管理...、プリフライトオプション...、レポートを保存...、行数をエラー単位で制限、すべてのドキュメントのプリフライトを有効にする |
| プリフライトポップアップメニュー (文書のウィンドウの下端) | プリフライト、プロファイルを管理...、ドキュメントのプリフライト、すべてのドキュメントのプリフライトを有効にする |
| ブックパネルメニューのうちプリフライトと出力の項目 | ブックをプリフライト...、ブックをプリント用にパッケージ...、ブックを PDF に書き出し...、ブックを EPUB に書き出し...、ブックをプリント...、ブックを同期、同期オプション... |

[menus.tsv](indesign-preflight-fixtures/2026-12-07/raw/round2/menus.tsv) ／ [menus.jsx](indesign-preflight-fixtures/2026-12-07/scripts/round2/menus.jsx)

ダイアログの欄のラベルは、プラグインの文字列から分かる。
「プリフライトオプション」のダイアログは、「作業用プロファイル :」、「ドキュメントを開くとき :」の下の「埋め込みプロファイルを使用」と「作業用プロファイルを使用」、「含める」の下の「レイヤー :」「ペーストボード上のオブジェクト」「印刷しないオブジェクト」のラベルを持つ。
レイヤーの選択肢は「すべてのレイヤー」「表示中のレイヤー」「表示中でプリント可能なレイヤー」である。
パネルは、ページの範囲を「すべて」と指定ページから選ぶ欄と、選んだプロファイルを埋め込むボタンと、前後のエラーへ移るボタンを持つ。
「プリフライトブックオプション」のダイアログは、「スコープ」の下に「ブック全体」と「選択したドキュメントのみ」、「プリフライトプロファイル」の下に「ドキュメントの埋め込みプロファイルを使用」を持ち、`ドキュメントに埋め込みプロファイルがない場合、作業用プロファイル (^1) が使用されます。` と注記する。
欄の並びと位置は未確認である。
根拠は [ui-strings-ja-plugins.tsv](indesign-preflight-fixtures/2026-12-07/raw/round2/ui-strings-ja-plugins.tsv) の `Package_and_Preflight_UI` の行である。

## 検査の範囲

スクリプトから作った検査では、範囲のオプションは結果を変えなかった。
二つのページのそれぞれにオーバーセットの枠を置き、ペーストボード、印刷しない枠、隠したレイヤー、印刷しないレイヤーにも同じ枠を置いた。
文書とアプリの `preflightOptions` の四つのオプションとページ範囲 `"1"`、`"2"` を順に変えたが、[基本]での結果は毎回ページ 1 と 2 の 2 件だった。
したがって、`app.preflightProcesses.add` で始めた検査は、この四つのオプションを読まないか、別の値を使っている。
[scope.tsv](indesign-preflight-fixtures/2026-12-07/raw/scope.tsv) ／ [scope.jsx](indesign-preflight-fixtures/2026-12-07/scripts/scope.jsx)

第 2 回では、ウィンドウを開いた文書でも同じ結果になった。
ルールはレイアウトの状態に左右されない `ADBE_Registration` に替え、レジストレーションの塗りの枠を第 1 回と同じ 6 か所に置いた。
文書の四つのオプションとページ範囲を変えるたびに読み戻し、値が変わったことを確かめてから検査したが、`preflightProcesses.add` の検査は毎回ページ 1 と 2 の 2 件だった。
ペーストボード、印刷しない枠、隠したレイヤー、印刷しないレイヤーの枠は、どの値でも報告されなかった。
[windowed.tsv](indesign-preflight-fixtures/2026-12-07/raw/round2/windowed.tsv) ／ [windowed.jsx](indesign-preflight-fixtures/2026-12-07/scripts/round2/windowed.jsx)

一方、ライブプリフライトは範囲のオプションに従った。
文書を作ると、`app.preflightProcesses` にその文書を対象とする検査が一つ増え、そのプロファイルは作業用プロファイルの[基本]だった。
この検査の `appliedProfile` は読み取り専用で、スクリプトから別のプロファイルに替えられなかった。
そこで、[基本]が検出するオーバーセットの枠を 6 か所に置き、オプションを変えるたびに `delay` で 5 秒のアイドルを挟んで、ライブの検査の結果を読んだ。
既定の値では、ページ 1 と 2 の 2 件だった。
ペーストボード、印刷しないオブジェクト、すべてのレイヤーを含めると、6 件になり、ペーストボードの枠はページ番号の欄が `PB` だった。
この試行は 3 つのオプションを一度に変えたので、どのオプションがどの枠を加えたかは分けて確かめていない。
オプションを一つずつ変える試行は、[次の実験](#次の実験) に挙げた。
ページ範囲を `"2"` にし、ほかを既定に戻すと、ページ 2 の 1 件だった。
したがって、範囲のオプションはライブプリフライトの検査にだけ適用され、スクリプトの `preflightProcesses.add` の検査はオプションを無視して、すべてのページの、表示中でプリント可能なレイヤーの、ペーストボードと印刷しない要素を除いた範囲を検査する。
パネルの「プロファイル」の選択から始めた検査がどちらに従うかは、未確認である。
[l2-read.tsv](indesign-preflight-fixtures/2026-12-07/raw/round2/l2-read.tsv) ／ [l2.applescript](indesign-preflight-fixtures/2026-12-07/scripts/round2/l2.applescript) ／ [l2setup.jsx](indesign-preflight-fixtures/2026-12-07/scripts/round2/l2setup.jsx)

## IDPP の形式

プロファイルのファイル (`.idpp`) は、IDML のスニペットと同じ XML である。
スクリプトの DOM にはプロファイルを書き出すメソッドが無いので、全ルールを持つプロファイルを文書に埋め込み、その文書を IDML で書き出した。
IDML の `designmap.xml` の中に、`PreflightProfile` の要素がそのまま入っていた。
この要素を取り出して包んだものが [golem-probe-all.idpp](indesign-preflight-fixtures/2026-12-07/golem-probe-all.idpp) である。
[idml.jsx](indesign-preflight-fixtures/2026-12-07/scripts/idml.jsx)

| 要素と属性 | 中身 |
| --- | --- |
| XML 宣言の後の処理命令 | `<?aid style="50" type="snippet" readerVersion="6.0" featureSet="257" product="22.0(104)" ?>` と `<?aid SnippetType="PreflightProfile"?>` |
| `Application` | 属性 `DOMVersion` (この版では `22.0`) |
| `PreflightProfile` | 属性 `Self`、`Name`、`Description` |
| `PreflightRuleInstance` | 属性 `Self`、`Name` と `Id` (ともにルール ID)、`Description` (`$ID/kBlankPagesRuleDescription` の形のキー)、`Flag`。ファイルで見た値は `RuleIsDisabled` (この調査の IDPP と印刷会社の IDPP) と `ReturnAsError` (印刷会社の IDPP) の 2 つ。`ReturnAsWarning` と `ReturnAsInformational` は列挙型の名前から推した綴りで、未確認 |
| `RuleDataObject` | 属性 `Self`、`Name`、`Id`、`DataType` (`BooleanDataType`、`IntegerDataType`、`RealDataType` など) |
| `Properties` の下の `DataValue` | 属性 `type` (`boolean`、`long`、`double`) と値の文字列 |

`Flag` の四つの値のうち、ファイルで見たのは `RuleIsDisabled` と `ReturnAsError` だけで、残りの二つは列挙型 `PreflightRuleFlag` の名前から推したものである。
第 2 回に、前の調査で得た印刷会社の IDPP 7 本も調べたが、`Flag` は 7 本とも `RuleIsDisabled` と `ReturnAsError` だけだった ([vendor-idpp-rule-diff.tsv](indesign-preflight-fixtures/2026-12-07/raw/round2/vendor-idpp-rule-diff.tsv))。
警告と情報にしたルールを持つプロファイルを IDML に書き出す手順は [flags.jsx](indesign-preflight-fixtures/2026-12-07/scripts/round2/flags.jsx) に書いたが、InDesign が応答しなくなって動かせず、`ReturnAsWarning` と `ReturnAsInformational` の綴りは未確認のままである。
データオブジェクトを持たないルールは、`PreflightRuleInstance` を空の要素として書く。
全ルールのファイルでは、`DataValue` は `boolean` が 49 個、`double` が 37 個、`long` が 7 個だった。

読み込みには、`snippet` の処理命令が要る。
処理命令を `SnippetType` の一行だけにしたファイルを `app.loadPreflightProfile` に渡すと、`null` が返り、プロファイルは増えなかった。
`type="snippet"` の処理命令を足すと、38 ルールと 93 データオブジェクトのプロファイルとして読み込めた。
前の調査で三美印刷の配布ページから得て一時ディレクトリに残っていた IDPP (`product="16.4(55)"`、`DOMVersion="16.2"`) も、37 ルールのプロファイルとして読み込めた。
このファイルは fixtures に入れておらず、入手元は [InDesign と Golem の比較](2026-12-05-indesign-and-incopy.md#印刷会社が配布するプリフライト) の節にある。
[load2.tsv](indesign-preflight-fixtures/2026-12-07/raw/load2.tsv) ／ [load.tsv](indesign-preflight-fixtures/2026-12-07/raw/load.tsv)

## 報告の書き出し

報告は PDF とテキストの二つの形式で書き出す。
報告を作るのは、InDesign に付属する `Scripts/Preflight/ExportPreflightReport.jsx` と、PDF の雛形 `PreflightReport.indt` である。
スクリプトの注釈によれば、C++ の側が `get_prefs` と `export` の二つの動作でこのスクリプトを呼び、`export` には文書名、ブックかどうか、プロファイル名、出力先、結果の行の配列、作った後に開くか、PDF のフォント名を渡す。
結果の行は、深さ (1 から 5)、文面、ページ番号、詳しい文面、ラベルと値の組の配列の五つを持ち、パネルの表示と同じ情報である。
テキストの形式は UTF-8 で、表題、文書名、プロファイル名、要約、詳細の順に書く。

スクリプトの `saveReport` では、報告のファイルはできなかった。
`.txt`、`.pdf`、文字列のパス、`File` のどれを渡しても、エラーは出ず、ファイルも作られなかった。
ブックの `preflight` に出力先を渡しても同じだった。
パネルのメニューから書き出したときの報告は未確認である。
パネルのメニューに「レポートを保存...」があることは、第 2 回に DOM で確かめた。
付属のスクリプトの `get_prefs` は、保存のダイアログに出す形式として PDF とテキストの二つを返す作りである。
第 2 回に、付属のスクリプトを `app.doScript` で `export` の引数を付けて直に呼ぶ手順と、雛形 `PreflightReport.indt` の構造を読む手順を [report2.jsx](indesign-preflight-fixtures/2026-12-07/scripts/round2/report2.jsx) に書いたが、InDesign が応答しなくなって動かせなかった。
スクリプトの中身から読めるのは、雛形が一つのテキストフレームと結果の表を持ち、`L` に深さを付けた名前の段落スタイル (`L1` など) と、それに `Info` を付けた段落スタイルで深さごとに書式を変え、ブックでは深さ 1 の行を文書名として `BookDoc` で書くことである。
雛形そのものの構造と、報告の実物は未確認である。
[report.tsv](indesign-preflight-fixtures/2026-12-07/raw/report.tsv) ／ [load2.tsv](indesign-preflight-fixtures/2026-12-07/raw/load2.tsv)

## ブックのプリフライト

ブックは、ブック全体を検査し、報告を書き出す `preflight` のメソッドを持つ。
引数は報告の出力先と、作った後に開くかの真偽である。
ブックには、アプリの `preflightBookOptions` があり、`preflightWorkingProfile` は `[基本]`、ペーストボードと印刷しない要素は false だった。
ブックのオブジェクトから `preflightOptions` を読むことはできなかった (55)。
文書を一つ足したブックで `preflight` を呼ぶと `undefined` が返り、報告のファイルはできなかった。
ブックの各文書の結果の見え方は未確認である。
第 2 回に、文書を二つ保存して閉じた状態のブックで `preflight` を呼ぶ手順を [report2.jsx](indesign-preflight-fixtures/2026-12-07/scripts/round2/report2.jsx) に書いたが、InDesign が応答しなくなって動かせなかった。
ブックのパネルのメニューとプリフライトブックオプションのダイアログのラベルは、[プリフライトパネルとライブプリフライト](#プリフライトパネルとライブプリフライト) の節に書いた。
付属のスクリプトの注釈によれば、ブックで「ドキュメントの埋め込みプロファイルを使用」を選ぶと、報告のプロファイル名は空になり、スクリプトが `use_embedded_profile` の訳で埋める。
[load.tsv](indesign-preflight-fixtures/2026-12-07/raw/load.tsv) ／ [load.jsx](indesign-preflight-fixtures/2026-12-07/scripts/load.jsx)

## パッケージ

パッケージは、文書、フォント、リンクした図版を一つのフォルダーに集め、出力仕様書を書く機能である。
スクリプトでは文書の `packageForPrint` で、引数は AppleScript の辞書の順に次の 14 個である。

- 出力先
- フォントをコピー
- リンクした図版をコピー
- カラープロファイルをコピー
- 図版のリンクを更新
- 隠したレイヤーのフォントとリンクも含める
- プリフライトのエラーを無視
- 報告を作る
- IDML を含める
- PDF を含める
- PDF のプリセット名
- 文書のハイフネーション例外だけを使う
- 版のコメント
- 強制保存

辞書の説明によれば、「プリフライトのエラーを無視」が false なら、エラーがあるときにパッケージを取りやめる。
この動作は未確認である。
第 2 回に、オーバーセットのある文書をこの引数の true と false でパッケージする手順を [flags.jsx](indesign-preflight-fixtures/2026-12-07/scripts/round2/flags.jsx) に書いたが、InDesign が応答しなくなって動かせなかった。

fixture の文書をパッケージすると、出力仕様書 `出力仕様書.txt` ができた。
元のファイルは `file` が CRLF の UTF-8 と判定し、次の節を持っていた。
保存した写しは、CR を除き、プリンター名を伏せたものである。

| 節 | fixtureでの中身 |
| --- | --- |
| 見出し | 「ADOBE INDESIGN サービスビューローレポート印刷の指示」、文書名、日付、作成日、修正日 |
| 連絡先の情報 | 会社名、連絡先、所在地、電話、Fax、電子メール、特記事項 (ダイアログで入れる欄で、空) |
| 外部プラグインと透明 | 「外部プラグイン 0」「透明オブジェクト : ページ3」 |
| フォント | 「1 使用フォント; 0 無効, 0 埋め込み, 0 不完全, 0 保護」と、フォントごとの名前、形式、ステータス |
| カラーとインキ | 「4 プロセスインキ; 2 特色インキ」と、インキごとの角度と線数。角度と線数は、DOM のインキの値 (線数 70 など) と違い、すべて 0.000 だった |
| リンクと画像 | 「3 リンク; 0 変更日, 1 無効, 0 アクセス不可」「0 埋め込み, 3 RGB カラースペースを使用」と、無効か埋め込みのリンクの名前、形式、ステータス |
| プリント設定 | PPD、出力、部数、見開き、ページ、校正、タイル、スケール、レイヤー、印刷マーク、裁ち落とし、カラー、トラップ、解像度、OPI、用紙と方向、ネガ |
| ファイルパッケージリスト | 集めたファイルの名前、形式、大きさ |

フォルダーには、文書、IDML、`Document fonts` (フォントと `AdobeFnt25.lst`)、`Links` (見つかった図版だけ) ができた。
見つからない図版があっても、エラーを無視する設定ではパッケージは `true` を返し、その図版は `Links` に入らなかった。
パッケージのダイアログの見た目は未確認である。
ダイアログの文字列からは、節の見出しが「概要」「フォント」「リンクと画像」「カラーとインキ」「プリント設定」で、「(問題のみ表示)」の切り替えを持つことが分かる。
状態の語は、フォントの「保護」「不完全」と、リンクの「無効」「アクセス不可」「埋め込み」と、「RGB カラースペースを使用」「にはレイヤーオーバーライドがあります」「重複の特色」「ドキュメントソースプロファイルが見つかりません」「オブジェクトソースプロファイルが見つかりません」である。
[ui-strings-ja-plugins.tsv](indesign-preflight-fixtures/2026-12-07/raw/round2/ui-strings-ja-plugins.tsv) の `Package_and_Preflight` の `S4` で始まる行
[package-report.txt](indesign-preflight-fixtures/2026-12-07/raw/package-report.txt) ／ [package-result.txt](indesign-preflight-fixtures/2026-12-07/raw/package-result.txt) ／ [pkg.jsx](indesign-preflight-fixtures/2026-12-07/scripts/pkg.jsx)

## 分版プレビューとインキ管理

分版プレビューのパネルは、メニュー「ウィンドウ／出力／分版プレビュー」から開く。
パネルの見た目は未確認だが、第 2 回にプラグイン `Output Preview` の文字列から、パネルの欄と選択肢が分かった。
パネルの「表示 :」の選択肢は「オフ」「色分解」「インキ限定」の三つである (キーは `SepPrvModeOff`、`SepPrvModeOPP`、`SepPrvModeInkCoverage`)。
「インキ限定」のときの総インキ量の上限は、280%、300%、320%、340%、360%、380%、400% の 7 段階から選ぶ。
パネルの定義 (`idrc_VIEW`) では、この一覧の前に 300% が置かれており、既定値は 300% と推すが、未確認である。
パネルのメニューは「インキ管理...」「単数プレートを黒で表示」「リッチブラックをシミュレート」の三つである (DOM の `app.menus` で確かめた)。
文字列には、ほかに「ハーフトーンをシミュレート」と「なし」「100 lpi」「175 lpi」「200 lpi」の選択肢と、「分版プレビューのデフォルトを設定」があるが、どこに出るかは未確認である。
文書のウィンドウの名前には、色分解のときに「[オーバープリントプレビュー]」、インキ限定のときに「[インキ制限]」が付く。
スクリプトの文書のオブジェクトには、分版プレビューのプロパティが無かった (`separationPreview` で 55)。
第 2 回に、ウィンドウを開いた文書の `layoutWindows[0]` のプロパティもすべて読んだが、分版プレビューとインキ限定の表示を切り替えるプロパティは無かった。
[ui-strings-ja-plugins.tsv](indesign-preflight-fixtures/2026-12-07/raw/round2/ui-strings-ja-plugins.tsv) の `Output_Preview` の行 ／ [menus.tsv](indesign-preflight-fixtures/2026-12-07/raw/round2/menus.tsv) ／ [windowed.tsv](indesign-preflight-fixtures/2026-12-07/raw/round2/windowed.tsv)

インキ管理の値は、文書の `inks` の各インキが持つ。
次の表は、fixture の文書のプロセスインキと特色二つのプロパティである。

| プロパティ | fixtureの値 | 意味 |
| --- | --- | --- |
| `inkType` | 6 個とも `NORMAL`。列挙型は `NORMAL`、`OPAQUE`、`TRANSPARENT`、`OPAQUE_IGNORE` | インキの種類 |
| `neutralDensity` | C 0.61、M 0.76、Y 0.16、K 1.7、特色 0.7752 と 0.75307 | 中性濃度 |
| `trapOrder` | C は 1 | トラップの順 |
| `aliasInkName` | `k[NoAlias]` | 別のインキへの割り当て |
| `convertToProcess` | false | 特色をプロセスに変換する |
| `printInk` | true | このインキを出力する |
| `frequency`、`angle` | 線数 70、角度は C 75、M 15、Y 0、K 45 | 網点の線数と角度 |
| `isProcessInk` | プロセスは true、特色は false | プロセスインキかどうか |

「特色に標準 Lab 値を使用」は、インキではなく文書の設定である。
プリフライトの `ADBE_SpotColorSetup` の `lab_spots` は、この設定を要求し、fixture では「インキ管理の設定が正しくありません」と報告した。
[misc.tsv](indesign-preflight-fixtures/2026-12-07/raw/misc.tsv) ／ [misc.jsx](indesign-preflight-fixtures/2026-12-07/scripts/misc.jsx)

## `透明の分割・統合`

`透明の分割・統合` のプリセットは三つある。
プレビューのパネルは、メニュー`ウィンドウ／出力／透明の分割・統合` から開く。
パネルの見た目は未確認だが、第 2 回にプラグイン `Output Preview` の文字列から、欄と選択肢が分かった。
パネルは「ハイライト :」の選択肢、「自動ハイライト更新」のチェックボックス、「更新」のボタン、「プリセット :」の選択肢、「スプレッドオーバーライドを無視」のチェックボックス、「設定を印刷に適用」のボタンを持つ。
ハイライトの選択肢は、「なし」「ラスタライズされる複雑な領域」「透明オブジェクト」「影響されるすべてのオブジェクト」「変更済みグラフィック」「アウトライン化される線」「アウトライン化されるテキスト」「ラスタライズされるテキストと線」「ラスタライズされるすべての領域」の九つである (キーは `FlatPrvHighlight` で始まる 9 個)。
パネルのメニューは `透明の分割・統合プリセット...` の一つである。
キーボードショートカットの割り当てだけの動作として、「すべてのプレートを表示」と、シアン、マゼンタ、イエロー、ブラック、1 番目から 5 番目の特色のプレートを表示する動作がある。
文字列には `透明ブレンド領域を RGB に設定します。オーバープリントプレビューでは、特色を含むオーバープリントのみをプレビューできます。` という警告もある。
[ui-strings-ja-plugins.tsv](indesign-preflight-fixtures/2026-12-07/raw/round2/ui-strings-ja-plugins.tsv) の `Output_Preview` の行 ／ [menus.tsv](indesign-preflight-fixtures/2026-12-07/raw/round2/menus.tsv)

| プリセット | ラスタライズとベクトルのバランス | ラインアートとテキストの解像度 | グラデーションとメッシュの解像度 | テキストをアウトラインに変換 | 線をアウトラインに変換 | 複雑な領域をクリップ |
| --- | --- | --- | --- | --- | --- | --- |
| [低解像度] | 75 | 300 | 150 | false | true | false |
| [中解像度] | 75 | 400 | 200 | false | true | true |
| [高解像度] | 100 | 1200 | 400 | false | false | true |

ラインアートとテキストの解像度は、`lineArtAndTextResolution` を取り直した [extra.tsv](indesign-preflight-fixtures/2026-12-07/raw/extra.tsv) の値である。
列挙型 `FlattenerLevel` は `LOW`、`MEDIUM_LOW`、`MEDIUM`、`MEDIUM_HIGH`、`HIGH` の五つで、透明ブレンドスペースの列挙型 `BlendingSpace` は `DEFAULT_VALUE`、`RGB`、`CMYK` の三つである。
[misc.tsv](indesign-preflight-fixtures/2026-12-07/raw/misc.tsv)

## オーバープリントプレビュー

オーバープリントプレビューは、メニュー「表示／オーバープリントプレビュー」で切り替える。
第 1 回は、ウィンドウを開かない文書とアプリのプロパティを `overprint` で探し、表示の切り替えのプロパティを見つけられなかった。
第 2 回に、ウィンドウを開いた文書の `layoutWindows[0]` を読むと、`overprintPreview` があった。
新しい文書では false で、true を書くと true が読め、false に戻せた。
同じウィンドウは、色の校正の `proofingType` (`PROOF_OFF`)、`proofingProfile` (「ドキュメントの CMYK 領域を使用」)、`simulateInkBlack` (false)、`simulatePaperWhite` (false)、`preserveColorNumbers` (false) も持つ。
メニュー「表示／校正設定」の項目は「カスタム...」「ドキュメントの CMYK 領域を使用」「作業用 CMYK を使用」「Macintosh RGB」「Windows RGB」「モニター RGB」で、「表示／色の校正」で切り替える。
画面の表示が変わったかは見ていない。
[windowed.tsv](indesign-preflight-fixtures/2026-12-07/raw/round2/windowed.tsv) の `lw` の行 ／ [menu-actions.tsv](indesign-preflight-fixtures/2026-12-07/raw/round2/menu-actions.tsv)
プリフライトの側では、`ADBE_Overprint` と `ADBE_WhiteOverprint` がオーバープリントの設定を検査する。
黒の枠には `overprintFill` を設定でき、`ADBE_Overprint` がそれを「塗り : オーバープリントを適用できません。」と報告した。
紙色の枠への設定は「現在の状態でこのプロパティを適用できません。」で拒まれた。
どちらの枠の結果かは、ログの行の順と [trigger.jsx](indesign-preflight-fixtures/2026-12-07/scripts/trigger.jsx) の 43 行目と 44 行目の手順の順で決めた。
[trigger-setup.tsv](indesign-preflight-fixtures/2026-12-07/raw/trigger-setup.tsv)

## PDF 書き出しプリセット

PDF 書き出しのプリセットは七つあり、そのうち四つが PDF/X の規格を指定する。
書き出しのダイアログの「概要」の警告と、設定が規格と食い違うときの表示は未確認である。

| プリセット | `standardsCompliance` | `acrobatCompatibility` | `pdfColorSpace` | `pdfDestinationProfile` | `pdfXProfile` | `includeICCProfiles` | カラー画像のサンプリング (ppi、しきい値) | `appliedFlattenerPreset` |
| --- | --- | --- | --- | --- | --- | --- | --- | --- |
| [PDF/X-4:2008 (日本)] | `PDFX42010_STANDARD` | `ACROBAT_7` | `UNCHANGED_COLOR_SPACE` | `USE_NO_PROFILE` | `USE_DOCUMENT` | `INCLUDE_RGB_AND_TAGGED` | `BICUBIC_DOWNSAMPLE` 300、450 | 読めない |
| [高品質印刷] | `NONE` | `ACROBAT_5` | `UNCHANGED_COLOR_SPACE` | `USE_NO_PROFILE` | `USE_NO_PROFILE` | `INCLUDE_TAGGED` | `BICUBIC_DOWNSAMPLE` 300、450 | 読めない |
| [PDF/X-3:2002 (日本)] | `PDFX32002_STANDARD` | `ACROBAT_4` | `UNCHANGED_COLOR_SPACE` | `USE_NO_PROFILE` | `USE_DOCUMENT` | `INCLUDE_RGB_AND_TAGGED` | `BICUBIC_DOWNSAMPLE` 300、450 | [高解像度] |
| [PDF/X-1a:2001 (日本)] | `PDFX1A2001_STANDARD` | `ACROBAT_4` | `REPURPOSE_CMYK` | `USE_DOCUMENT` | `USE_DOCUMENT` | `INCLUDE_NONE` | `BICUBIC_DOWNSAMPLE` 300、450 | [高解像度] |
| [最小ファイルサイズ] | `NONE` | `ACROBAT_6` | `RGB` | sRGB IEC61966-2.1 | `USE_NO_PROFILE` | `INCLUDE_ALL` | `BICUBIC_DOWNSAMPLE` 100、150 | 読めない |
| `[雑誌広告送稿用]` | `PDFX32002_STANDARD` | `ACROBAT_4` | `UNCHANGED_COLOR_SPACE` | `USE_NO_PROFILE` | Japan Color 2001 Coated | `INCLUDE_RGB_AND_TAGGED` | `NONE`、451 | [高解像度] |
| [プレス品質] | `NONE` | `ACROBAT_5` | `REPURPOSE_CMYK` | `USE_DOCUMENT` | `USE_DOCUMENT` | `INCLUDE_NONE` | `BICUBIC_DOWNSAMPLE` 300、450 | 読めない |

規格の列挙型 `PDFXStandards` は、`NONE`、`PDFX1A2001_STANDARD`、`PDFX32002_STANDARD`、`PDFX1A2003_STANDARD`、`PDFX32003_STANDARD`、`PDFX42010_STANDARD` の六つである。
PDF/X-4:2008 と名づけたプリセットの値は `PDFX42010_STANDARD` だった。
`[雑誌広告送稿用]` だけが、文書の裁ち落とし設定を使う (`useDocumentBleedWithPDF` が true)。
トンボの種類 `pdfMarkType` は七つとも `J_MARK_WITH_CIRCLE` だった。
`透明の分割・統合` のプリセットが「読めない」のものは、`appliedFlattenerPreset` が 30615 を返したものである。
[misc.tsv](indesign-preflight-fixtures/2026-12-07/raw/misc.tsv)

## フォントとリンクの状態

フォント検索、ドキュメントフォント、リンクパネルは、どれも状態の値を DOM で持つ。
画面のダイアログとパネルは未確認で、次の表は DOM の列挙型と fixture での値である。

| 機能 | DOM の値 | fixtureでの観察 |
| --- | --- | --- |
| フォントの状態 (`Font.status`) | `INSTALLED`、`NOT_AVAILABLE`、`FAUXED`、`SUBSTITUTED`、`UNKNOWN` | 小塚明朝 Pr6N R が `INSTALLED` |
| フォントの形式 (`Font.fontType`) | `TYPE_1`、`TRUETYPE`、`CID`、`ATC`、`BITMAP`、`OCF`、`OPENTYPE_CFF`、`OPENTYPE_CID`、`OPENTYPE_TT`、`UNKNOWN` | `OPENTYPE_CID`。プリフライトの `ADBE_FontUsage` の `no_OpenTypeCID` で「フォントが許可されていません : OpenType (CID)」と報告した |
| フォントの許諾 | `allowPDFEmbedding`、`allowOutlines`、`allowEditableEmbedding`、`restrictedPrinting` | 順に true、true、true、false |
| ドキュメントフォント | パッケージの `Document fonts` フォルダー | フォントのファイルと `AdobeFnt25.lst` が入った |
| リンクの状態 (`Link.status`) | `NORMAL`、`LINK_OUT_OF_DATE`、`LINK_MISSING`、`LINK_EMBEDDED`、`LINK_INACCESSIBLE` | 消した図版が `LINK_MISSING`、ほかは `NORMAL` |

見つからないリンクは、文書を保存して開き直した後の検査で、`ADBE_MissingModifiedGraphics` が「無効なリンク」として報告した。
図版を消した直後の同じ文書の検査では、報告されなかった。
[misc.tsv](indesign-preflight-fixtures/2026-12-07/raw/misc.tsv) ／ [sweep.tsv](indesign-preflight-fixtures/2026-12-07/raw/sweep.tsv)

## Print Readiness

Print Readiness は、AI アシスタントから呼ぶ印刷の準備の検査である。
実体は、InDesign に付属する UXP の JavaScript で、`Resources/UXP/com.adobe.indesign.creative-assistant/preflight/` の五つのファイル (`constants.js`、`thresholds.js`、`evaluator.js`、`tools.js`、`printReadiness.js`) にある。
この節は、そのソースを読んで書いた。
AI アシスタントの画面から実際に動かしてはいない。
検査ごとの中身、しきい値、ソースの行は [print-readiness.tsv](indesign-preflight-fixtures/2026-12-07/print-readiness.tsv) にある。

検査のしきい値は、印刷の用途ごとに決まる。
用途は四つで、`thresholds.js` の 31 行目から 58 行目に次の値がある。
用途で値が変わる長さと文字の大きさは無く、塗り足しの下限はどの用途も 3 mm である。
ソースの注釈は、この値を「Phase-1 の一般的な既定値」と呼び、印刷所ごとの値は後の段階で入るとしている (`thresholds.js` の 22 行目と 23 行目)。

| 用途 | 画像の解像度の下限 | 塗り足しの下限 | 総インキ量の上限 | 色の変換先 |
| --- | --- | --- | --- | --- |
| `offset_coated` (コート紙のオフセット) | 300 ppi | 3 mm | 300% | CMYK |
| `offset_uncoated_newsprint` (非塗工紙と新聞) | 200 ppi | 3 mm | 240% | CMYK |
| `digital` (デジタル印刷) | 300 ppi | 3 mm | 検査しない | CMYK |
| `large_format` (大判) | 150 ppi | 3 mm | 検査しない | CMYK |

用途は、利用者が指定しなければ、PDF 書き出しのプリセットから推す (`thresholds.js` の 73 行目から 98 行目)。
出力先のプロファイル名が新聞や非塗工紙の名前 (`news`、`ifra`、`uncoated`、`fogra45` など) に合えば非塗工紙と新聞、塗工紙の名前 (`coated`、`fogra39`、`gracol`、`swop` など) に合えばコート紙とし、どちらも確かな推定として扱う。
PDF/X の規格か CMYK の指定があってプロファイル名で決まらなければ、コート紙と推すが、確かな推定とはしない。
どれにも当たらなければ、用途を利用者に尋ねる。

検査は 22 項目あり、どれも UXP の DOM を直に読む。
[print-readiness.tsv](indesign-preflight-fixtures/2026-12-07/print-readiness.tsv) の 26 行のうち、残りの 4 行は検査の項目ではない。
その 4 行は、用途の推定 (`intent-classification`)、検証できない配置物の記録 (`placed-vectors-unverified`)、ページ単位の総インキ量を検査しない記録 (`page-level-ink-coverage`)、標準のプリフライトの結果の受け渡し (`native-preflight`) である。
書き出しの設定では PDF/X の規格、色の変換、トンボ、塗り足し、画像のダウンサンプルの下限、単ページの書き出しを見る。
文書では塗り足し、仕上がりの寸法の揃い、マージンからのはみ出し、見開きの文書のページ数が偶数か、画像の実効解像度、リンク切れと更新、フォントの欠落と代用を見る。
色では刷版の数、正規化すると同じになる特色の重複、レジストレーションの使用、CMYK の仕事の中の RGB のスウォッチ、プロセスのスウォッチの CMYK の値の和、白のオーバープリント、12 pt 未満の文字のリッチブラック (K が 60 以上で他の版も使うもの) を見る。
総インキ量は、スウォッチの値の和だけを見る (`evaluator.js` の 286 行目から 301 行目)。
ページの上で重なった色の総インキ量は検査せず、「未検査」として記録する (`evaluator.js` の 301 行目)。
配置した PDF と EPS の中も検査せず、「検証できない」と記録する。
走査する要素の数には上限があり、ページアイテムが 500、文字が 2000、画像が 500 である (`tools.js` の 33 行目から 35 行目)。

結果は四つの状態のどれかになる (`constants.js` の 41 行目から 46 行目)。
判定は `evaluator.js` の 339 行目から 350 行目の `decideVerdict` が次の順で行う。

1. 重大度が高い (`high`) 項目が一つでも不合格なら、`needs_fixes` (直す必要がある)。
2. そうでなく、未検査の項目が一つでもあれば、`not_fully_checked` (すべては検査していない)。
3. そうでなく、用途を推定で決めたなら、`needs_printer_spec` (印刷所の仕様が要る)。
4. それ以外は `ready_to_export` (書き出してよい)。

重大度は `high`、`warning`、`info` の三段で、`warning` と `info` の不合格は状態を変えず、並び順だけを変える。
ページの総インキ量は常に未検査として記録されるので、重大度の高い不合格が無ければ、結果は常に `not_fully_checked` になると推すが、動かして確かめてはいない。

Print Readiness は、InDesign のプリフライトも一緒に走らせる。
`tools.js` の 556 行目からの `runNativePreflight` は、文書の作業用プロファイルを読み、`app.preflightProcesses.add` で検査を始め、`aggregatedResults` を木に組み直して返す。
返した木は判定にも項目の一覧にも使わず、別の欄でそのまま返す (`printReadiness.js` の 124 行目から 127 行目)。
判定を左右するのは、この検査が失敗したときだけで、そのときは「未検査」の項目が一つ増える。
`preflightProcesses.add` の検査なので、[検査の範囲](#検査の範囲) の節で述べたとおり、文書の範囲のオプションは適用されないと推す。
Print Readiness が写したり使ったりする `ADBE_` のルールの ID は、五つのファイルのどこにも無かった。
AI アシスタントには `check_print_readiness` という名前の道具として渡され、結果を文章にするのはサーバーの側である (`printReadiness.js` の 28 行目から 30 行目)。

## InCopy

InCopy 2027 には、プリフライトの機能が無い。
InCopy の `app` に `allPreflightRuleIDs`、`preflightProfiles`、`preflightProcesses`、`preflightOptions` などを読みにいくと、八つとも「Object does not support the property or method」(55) を返した。
`app.reflect` のプロパティとメソッドにも、`preflight` を含む名前は無かった。
`app.translateKeyString("$ID/kPreflightUIPaletteName")` は訳されずにキーのまま返った。
メニューの動作 1737 個のうち、プリフライト、パッケージ、分版を名前に含むものは、アサインのパネルの「パッケージを開く...」の一つだけだった。
一方、InCopy の中にも `Plug-Ins/Prepress/Package and Preflight.InDesignPlugin` があり、そのバイナリには `ADBE_` で始まる文字列が 94 個あった。
UI のプラグイン `Package and Preflight UI` は無かった。
エンジンのプラグインが入っている理由は未確認である。
[incopy.tsv](indesign-preflight-fixtures/2026-12-07/raw/round2/incopy.tsv) ／ [incopy.jsx](indesign-preflight-fixtures/2026-12-07/scripts/round2/incopy.jsx)

## プリフライトの周りの警告

InDesign は、プリフライトのほかにも、出力、書き出し、文書を開くときに問題を知らせる。
第 2 回に、出力と書き出しと文書の周りの 25 のプラグインの文字列を訳し、警告と誤りの文面と思われるキーを [adjacent-warnings-ja.tsv](indesign-preflight-fixtures/2026-12-07/raw/round2/adjacent-warnings-ja.tsv) に 472 件抜き出した。
抜き出しはキーの名前に warn、error、alert、missing、overset、mismatch などを含むかで決めたので、漏れと余分がある。
次の表は、機能ごとの主な文面である。
どれも文字列とメニューの DOM から読んだもので、いつ出るかとダイアログの見た目は未確認である。

| 機能 | 文字列とメニューから分かること |
| --- | --- |
| プリントダイアログ | 「概要」の欄と「概要を保存...」のボタンがある。プリントの前の警告に、見つからないか変更されたリンクやアクセスできない URL のリンク (`kBrokenLinkError`。「キャンセル」でリンクパネルに戻る)、文書の透明ブレンドスペースが RGB で出力が CMYK (`kBlendSpaceWarning`)、白紙のページだけを選んだとき (`kAllBlankPagesError`)、ASCII の出力にバイナリの EPS がある (`kBinaryDataError`)、未解決か期限切れの相互参照 (`kBadXRefStatusWarning`) がある |
| トラッププリセット | 「ウィンドウ／出力／トラッププリセット」のパネルで、メニューは新規、複製、削除、編集、読み込み、未使用プリセットをすべて選択。ページへの割り当ては「トラッププリセットを割り当て」。トラップの位置の選択肢に「中央」「スプレッド」がある |
| プリント属性 | 「ウィンドウ／出力／プリント属性」がある。パネルの中身は調べていない |
| 色の校正 | [オーバープリントプレビュー](#オーバープリントプレビュー) の節に書いた |
| 文書を開くときのフォント | 「環境にないフォント」のダイアログ。閉じると、元のフォントが使えるまで既定のフォントで代用すると知らせる。Adobe Fonts で探す文面が、接続やログインの状態ごとに 6 通りある |
| 文書を開くときのリンク | 「不明なソースへのリンク」と「アクセスできない URL へのリンク」を、1 個か複数か、保存の後に変わったかで分けた文面がある (`kMissingLinksWarning`、`kOnlyInaccessibleHTTPLinksWarning` など)。AEM Assets のリンクには「Adobe Asset Link にログインします。」と出す |
| 文書を開くときのカラープロファイル | 「埋め込まれたプロファイルの不一致」「指定されたプロファイルの不一致」「プロファイルまたはポリシーの不一致」。埋め込みのプロファイルが作業用スペースと違うとき、作業用スペースに変換するか、ポリシーで処分すると知らせる |
| PDF 書き出し | 「概要」の欄と「警告」がある。代用フォントがあると PDF/X に準拠しない旨 (`kSubstituteFontPDFXViolationWarning`)、透明ブレンドスペースと書き出し先の色空間が合わない旨 (`kBlendSpaceMismatchWarning`)、出力インテントのプロファイルが使えない旨 (`PDFSettings_215_Error`)、スクリーンリーダーのテキストアクセスを切ると米国リハビリテーション法 508 条に準拠しなくなる旨 (`VisualAccessWarning`) |
| EPUB と HTML の書き出し | `kHTMLEPub` で始まる警告が 47 個ある。未解決のハイパーリンク、見つからないアンカーと索引と目次の項目、CSS 名の不一致、サイズの違うページ、ルビとハイパーリンクの重なり、文字の拡大縮小やグラデーションが書き出せない旨、オブジェクトのラスタライズなど |
| アクセシビリティ | 書き出しに「アクセシビリティ」の欄と「代替テキスト」の欄がある。EPUB のメタデータに、アクセシビリティの概要、特徴、ハザード、資格情報 (EPUB アクセシビリティ 1.1 と WCAG 2.0 と 2.1 の A、AA、AAA) を入れる欄がある。読み順は「アーティクルパネルと同じ」を選べる。PDF の側には「タグ付き PDF 環境設定」がある。メニューには「生成された代替テキストを削除」と「代替テキストバッジを表示」がある。代替テキストやタグの欠けを検査する機能は、文字列からは見つからなかった |
| データ結合 | 「画像が見つからないときに警告」と「ドキュメントの作成時にオーバーセットテキストレポートを生成」の選択がある。オーバーセットの報告は、作成日時、元のファイル、対象の文書、オーバーセットテキストを含むストーリーの数を書き、「見つからない画像レポート.txt」も作る |
| ブックの同期 | 同期やページ番号の振り直しでオーバーセットが増えたり減ったりする旨、環境にないフォントがあり代用フォントで組み直す旨、章ごとにカラープロファイルの元が違う旨 (`InconsistentCMSProfilesInChaptersError`) |
| フォント検索 | 「書式／フォントの検索と置換...」がある。文書に環境にないフォントが無いときは「ドキュメントには、環境にないフォントはありません。」と出す |

[adjacent-warnings-ja.tsv](indesign-preflight-fixtures/2026-12-07/raw/round2/adjacent-warnings-ja.tsv) ／ [ui-strings-ja-plugins.tsv](indesign-preflight-fixtures/2026-12-07/raw/round2/ui-strings-ja-plugins.tsv) ／ [menus.tsv](indesign-preflight-fixtures/2026-12-07/raw/round2/menus.tsv) ／ [menu-actions.tsv](indesign-preflight-fixtures/2026-12-07/raw/round2/menu-actions.tsv)

## 組版の違反のハイライト

InDesign は、組版の問題をプリフライトとは別に、文書の上のハイライトで示す。
第 3 回に、環境設定の「組版」に当たる Text Preferences のプラグインの文言を、ディスクから読んだ ([ui-strings-ja-disk.tsv](indesign-preflight-fixtures/2026-12-07/raw/round3/ui-strings-ja-disk.tsv))。
ハイライトの欄は「ハイライト表示オプション」で、次の 5 項目を持つ。
ダイアログの見た目と既定のオンとオフは、画面を開いていないので未確認である。

| キー (英語の文言) | 日本語の文言 | 読み |
| --- | --- | --- |
| `&Keep Violations` | H&&J 違反保持(&K) | 段落の分離禁止などの保持の指定を守れなかった行。日本語の文言は「H&J」を含むが、英語は保持 (Keep) の違反で、訳が英語とずれている |
| `&H&&J Violations` | H&&J 違反(&H) | ハイフネーションと均等配置 (H&J) の設定を守れなかった行 |
| `Substituted &Fonts` | 代替フォント(&F) | 環境にないフォントの代わりに使ったフォント |
| `&Substituted Glyphs` | 代替字形(&S) | 代わりに使った字形 |
| `&Custom Tracking/Kerning` | カスタマイズされたトラッキング / カーニング(&C) | 既定でない字送りとカーニング |

`&&` は文言の中の `&` を表し、`(&K)` などはキーボードの近道の文字である。
表の「読み」の列は、英語の文言からの推定である。
メニューには、H&J の違反と保持の違反と代替字形の表示を切り替える項目がある (Text のプラグインの「H/J 違反を表示」「保持バイオレーションを表示」「代替字形を表示/隠す」)。
同じ「保持の違反」が、環境設定では「H&&J 違反保持」、メニューでは「保持バイオレーション」と、別の語に訳されている。

ハイライトの対象は、プリフライトのルールとは重ならない。
38 個のルールには組版の違反を見るものが無く、プラグインのバイナリにだけある 9 個の ID の一つ `ADBE_CompositionViolations` の UI の名前のキー `kCompositionViolationsRuleDescription` が「組版違反」と訳される ([ルールの一覧](#ルールの一覧))。
このルールは追加を拒まれたので、ハイライトの 5 項目のどれを見るのかは未確認である。

ハイライトの周りの機能の文言は、次のとおりである。
どれも文言だけを読んだもので、振る舞いは確かめていない。

| 機能 | 文言から分かること |
| --- | --- |
| 段落コンポーザー | コンポーザーは、Adobe 欧文段落、Adobe 欧文単数行、Adobe 日本語段落、Adobe 日本語単数行、`Adobe 多言語対応段落`、`Adobe 多言語対応単数行`、Linnaeus の 7 種類 (Paragraph Composer のプラグインのキー `HL Composer` など) |
| スペルチェック | 「ダイナミックスペルチェックを有効にする」と「ダイナミック文法チェックを有効にする」の選択がある (Spelling Panel) |
| ハイパーリンクと相互参照 | 状態の文言に「参照段落またはテキストアンカーがありません」「参照ドキュメントがありません」がある (Hyperlinks)。ブックの相互参照の更新では、見つからないフォントがあると代用フォントで組み直すと知らせる |
| 条件テキスト | 「条件テキスト上にインジケーターを表示」「表示してプリント」「隠す」の 3 つの状態がある (Conditional Text UI)。プリフライトの `ADBE_ConditionIndicators` は、このうちプリントする状態を見ると読める |
| 検索と置換、フォント | 環境にないフォントの一覧、Adobe Fonts で探す文言、「スキップ」のボタンがある (Find and Change Panel、Font Usage Dialog) |

## スクリプトの DOM

プリフライトの DOM は、ルールの定義、プロファイル、検査の三つの層からなる。
次の表は、ExtendScript の reflect と AppleScript の辞書で確かめたクラスと主なメンバーである。

| クラスかメンバー | 中身 |
| --- | --- |
| `app.allPreflightRuleIDs` | 38 個のルール ID の配列 |
| `app.allPreflightRuleCategories` | 五つのカテゴリー名の配列 |
| `app.allPreflightObjectTypes` | 検査の対象の型 59 個。先頭の 22 個は (`OTBook`、`OTDocument`、`OTSpread`、`OTPage`、`OTDocumentLayer`、`OTPageItem`、`OTGraphic`、`OTImage`、`OTPDF`、`OTEPS`、`OTINDD`、`OTTextFrame`、`OTTextColumn`、`OTGroup`、`OTStory`、`OTSpreadLayer`、`OTGraphicFrame`、`OTTextContent`、`OTSwatch`、`OTCharStyle`、`OTParaStyle`、`OTObjectStyle`) で、全件は [extra.tsv](indesign-preflight-fixtures/2026-12-07/raw/extra.tsv) にある。`OTSpelling`、`OTTrackedChange`、`OTXRefInText`、`OTTextFootnote`、`OTSVG` なども含む |
| `PreflightRule` (`app.preflightRules`) | ルールの定義。`id`、`name` (ID と同じ)、`description` (UI の名前)、`fullFeature` (38 個とも false)。データオブジェクトを持たない |
| `PreflightProfile` (`app.preflightProfiles`、`document.preflightProfiles`) | `name`、`description`、`id`、`label`、`preflightProfileRules`、`preflightRuleInstances`。メソッドは `duplicate`、`update`、`unembed`、`save`、`remove`。書き出しのメソッドは無い |
| `PreflightProfileRule` と `PreflightRuleInstance` | `id`、`name`、`description`、`flag` (`RULE_IS_DISABLED`、`RETURN_AS_ERROR`、`RETURN_AS_WARNING`、`RETURN_AS_INFORMATIONAL`)、`ruleDataObjects`。追加した直後の `flag` は 38 個とも `RULE_IS_DISABLED` ([dom-profiles-and-probe.tsv](indesign-preflight-fixtures/2026-12-07/raw/dom-profiles-and-probe.tsv) の `probe` の `rule` の行 38 件) |
| `RuleDataObject` | `name`、`dataType` (`INTEGER_DATA_TYPE`、`SHORT_INTEGER_DATA_TYPE`、`REAL_DATA_TYPE`、`STRING_DATA_TYPE`、`BOOLEAN_DATA_TYPE`、`OBJECT_DATA_TYPE`、`LIST_DATA_TYPE`)、`dataValue`。38 ルールで使う型は真偽、整数、実数の三つだけ |
| `PreflightProcess` (`app.preflightProcesses.add(文書, プロファイル)`) | `targetObject`、`appliedProfile`、`processResults` (文字列)、`processInventory` (訪れた要素の木の文字列)、`aggregatedResults`、`description` (状態と処理時間)。メソッドは `waitForProcess(秒)`、`saveReport(ファイル)`、`remove` |
| `aggregatedResults` | `[文書名, プロファイル名, [[深さ, 文面, ページ, 詳しい文面, [[ラベル, 値], ...]], ...]]` |
| `app.loadPreflightProfile(ファイル)` | IDPP か InDesign 文書からプロファイルを読み込む |
| `document.embed(プロファイル)` | プロファイルを文書に埋め込む。辞書の説明は「Embed this profile to the document.」 |
| `book.preflight(出力先, 開くか)` | ブックを検査し、報告を書く |
| `document.packageForPrint(...)` | パッケージ。引数は [パッケージ](#パッケージ) の節 |
| `app.translateKeyString("$ID/キー")` | UI の文字列のキーを現在の言語に訳す |

`waitForProcess` は、引数を省くと false を返したが、その後の `aggregatedResults` は揃っていた。
`processResults` は「Errors Found (1): テキストフレーム (R=2)」の形の英語の要約で、`description` は「State: Results complete Database: 20 nodes; ...」の形で処理の時間を含む。
[dom-reflect.tsv](indesign-preflight-fixtures/2026-12-07/raw/dom-reflect.tsv) ／ [applescript-dictionary-preflight.txt](indesign-preflight-fixtures/2026-12-07/raw/applescript-dictionary-preflight.txt) ／ [reflect.jsx](indesign-preflight-fixtures/2026-12-07/scripts/reflect.jsx)

## Golem に当てはめたときの分類

Golem は、原稿から決まる検査と、組んだ PDF の検査を別のコマンドに分ける。
そこで、各ルールを、書き出した PDF を読まずに決まる `source`、書き出した PDF を読む必要がある `pdf`、その両方の `both` に分けた。
`source` の材料は、原稿、組版の結果と、Golem が読み込む素材 (図版のファイルと配置する PDF) である。
この基準は、[Acrobat のプリフライトの目録](2026-12-07-acrobat-preflight-catalog.md#golem-での分類) の分類と同じである。
この分類は、ルールの意味からの判断であり、Golem の実装で確かめたものではない。
メンテナーの方針では、`pdf` のルールは PDF だけを読む catra が独自のコードで扱う予定なので、Golem のコードを対応させていない。
`source` と `both` のルールには、[Golem の仕様](../specifications.md#golem-preflight) と [診断の一覧](../diagnostics.md) で重なる事柄を扱う既存のコードを添えた。
重なりは一部のことが多く、括弧の中にその範囲を書いた。
たとえば `ADBE_PageCount` の六つの比較のうち、G09016 が扱うのは倍数だけである。

配置した図版を読むかどうかは、分類とは別の印で示す。
配置した PNG と JPEG の画素数と埋め込みプロファイルは、図版のファイルのヘッダーから分かる。
一方、配置した PDF の中を検査するルールは、配置する PDF を開いて中を読まないと判定できない。
配置する PDF は Golem の入力の素材なので、このルールも `source` に数え、表では「source (配置 PDF)」と書いた。
[rules.tsv](indesign-preflight-fixtures/2026-12-07/rules.tsv) では、`needs_placed_pdf` の列が `yes` のものがそれに当たる。
第 2 回は、配置した PDF の中を検査するルールを `both` (`ADBE_OPI` だけは `pdf`) にしていた。
第 3 回で、Acrobat の目録と基準をそろえるため、`source` と配置 PDF の印に改めた。

ルールが配置した PDF の中を検査するかは、修復の文面のキーで判断した。
第 2 回に、配置したファイルを直すよう求める修復の文面が、次の 11 個のキーにあることを確かめた。
`kCMYRuleFix_PlacedContent`、`kColorspaceRuleFix_PlacedContent`、`kImageResFix_PlacedContent`、`kRegistrationRuleFix_PlacedContent`、`kScaledTypeRuleFix_PlacedContent`、`kStrokeRuleFix_PlacedContent`、`kFonTypeRuleFix_Placed`、`kMissingFontRuleFix_Placed`、`kMissingGlyphRule_Fix_Placed`、`kSmallTextRule_Fix_Placed`、`kXPUsageRule_Fix_Placed` である。
文面はどれも「ソースファイルを編集」の句を含み、配置したファイルの中身を直すよう求める。
配置 PDF の印を付けたルールのうち、`ADBE_SpotColorSetup`、`ADBE_Overprint`、`ADBE_WhiteOverprint`、`ADBE_LayerVisibility` は、このキーを持たない。
このうち `ADBE_WhiteOverprint` は、前の調査で、白の塗りにオーバープリントを設定した PDF を配置すると `内容には白のオーバープリントがあります。` と報告したので、推定ではない。
ほかの 3 個に印を付けたのは、ルールの対象からの推定である。
`ADBE_OPI` もキーを持たないが、OPI は配置した EPS や PDF の中のコメントや辞書で表すので、印を付けた。
第 1 回は、11 個の修復の文面のキーを持つルールのうち `ADBE_ImageResolution`、`ADBE_ScaledType`、`ADBE_MissingFonts`、`ADBE_MissingGlyph`、`ADBE_SmallText` の 5 個を印なしの `source` にしており、配置 PDF を読むことが表に出ていなかった。
配置した PDF を実際に置いて各ルールの反応を測る試験は、InDesign が応答しなくなって動かせず、未確認である。
[ui-strings-ja-plugins.tsv](indesign-preflight-fixtures/2026-12-07/raw/round2/ui-strings-ja-plugins.tsv) の `Package_and_Preflight` の行 ／ [placed.jsx](indesign-preflight-fixtures/2026-12-07/scripts/round2/placed.jsx)

`both` は、書き出した PDF のほうを読まないと決まらない部分を持つルールである。
塗り足しや判型のように、原稿の設定と出力の PDF のページのボックス (MediaBox、TrimBox、BleedBox) が食い違いうるものと、出力の透明グループの色空間 (`/Group` の `/CS`) を見る `ADBE_TransparencyBlending` を `both` とした。
トンボとノド元からの距離を見る `ADBE_BleedTrimHazard` は、Golem が組版の結果として要素の矩形と仕上がりの位置を持つので `source` とした。
`ADBE_ConditionIndicators` と `ADBE_TrackedChange` は、対象の機能が Golem に無いので、検査する対象が無い。
この二つは、仮に機能があれば原稿で決まるという意味で `source` に数えた。
結果は、`source` が 34 個 (うち配置 PDF の印が 16 個)、`both` が 4 個、`pdf` が 0 個である。
第 2 回の数は、`source` が 18 個、`both` が 19 個、`pdf` が 1 個 (`ADBE_OPI`) だった。

| ルール ID | 分類 | 理由 |
| --- | --- | --- |
| `ADBE_MissingModifiedGraphics` | source | 図版ファイルの有無と更新は組む前の入力で決まる |
| `ADBE_InaccessibleUrlLinks` | source | URL で参照する図版の到達性は入力の側の問題 |
| `ADBE_OPI` | source (配置 PDF) | OPI は配置した EPS や PDF の中のコメントや辞書で表す |
| `ADBE_TransparencyBlending` | both | 設定は原稿側で決まるが、出力の /Group の /CS は PDF で確かめる |
| `ADBE_CMYPlates` | source (配置 PDF) | Golem が塗る色は原稿で分かるが、配置した PDF や画像の中の色は PDF を読む必要がある |
| `ADBE_Colorspace` | source (配置 PDF) | スウォッチと図版の色空間は入力で分かるが、配置 PDF の中は PDF を読む |
| `ADBE_SpotColorSetup` | source (配置 PDF) | 特色の定義は原稿の色の宣言で分かるが、配置 PDF の特色は PDF を読む |
| `ADBE_Overprint` | source (配置 PDF) | Golem が付けたオーバープリントは原稿で分かるが、配置した PDF の中のオーバープリントはその PDF を読む |
| `ADBE_WhiteOverprint` | source (配置 PDF) | 同上 |
| `ADBE_Registration` | source (配置 PDF) | 同上 |
| `ADBE_ImageResolution` | source (配置 PDF) | 配置した画像の画素数と配置寸法は組版の結果で決まるが、配置 PDF の中の画像は PDF を読む (修復の文面 `kImageResFix_PlacedContent`) |
| `ADBE_ScaledGraphics` | source | 配置時の縦横の倍率は組版の結果で決まる |
| `ADBE_TransparencyUsage` | source (配置 PDF) | Golem が使う透明は原稿で分かるが、配置 PDF の中の透明は PDF を読む |
| `ADBE_ImageColorManagement` | source | 画像の埋め込みプロファイルは入力ファイルで分かる |
| `ADBE_LayerVisibility` | source (配置 PDF) | 配置 PDF のレイヤー (OCG) の表示の上書きで、配置 PDF を読む |
| `ADBE_StrokeRequirements` | source (配置 PDF) | Golem が引く罫は原稿で分かるが、配置 PDF の中の線は PDF を読む |
| `ADBE_InteractiveContent` | source | ボタンや動画などの要素は原稿の構造で分かる |
| `ADBE_BleedTrimHazard` | source | 配置の矩形とトンボの関係は組版の結果で決まる |
| `ADBE_HiddenPageItem` | source | 非表示の要素は原稿の構造で分かる |
| `ADBE_OversetText` | source | オーバーセットは組版の結果で決まる |
| `ADBE_TextOverrides` | source | スタイルの上書きは原稿の構造で分かる |
| `ADBE_MissingFonts` | source (配置 PDF) | Golem が使うフォントの解決は組む前に決まるが、配置 PDF の中のフォントは PDF を読む (修復の文面 `kMissingFontRuleFix_Placed`) |
| `ADBE_MissingGlyph` | source (配置 PDF) | 字形の有無はフォントと文字で決まるが、配置 PDF の中の字形は PDF を読む (修復の文面 `kMissingGlyphRule_Fix_Placed`) |
| `ADBE_SpellCheck` | source | 綴りは原稿の文字列で決まる |
| `ADBE_FontUsage` | source (配置 PDF) | Golem が使うフォントの形式は入力で分かるが、配置 PDF の中のフォントは PDF を読む |
| `ADBE_ScaledType` | source (配置 PDF) | 文字の縦横の比率は組版の結果で決まるが、配置 PDF の中の文字は PDF を読む (修復の文面 `kScaledTypeRuleFix_PlacedContent`) |
| `ADBE_SmallText` | source (配置 PDF) | 文字の大きさは組版の結果で決まるが、配置 PDF の中の文字は PDF を読む (修復の文面 `kSmallTextRule_Fix_Placed`) |
| `ADBE_CrossReferences` | source | 相互参照の解決は組版の結果で決まる |
| `ADBE_ConditionIndicators` | source | 条件テキストは InDesign の編集機能で、Golem に対応する機能は無い |
| `ADBE_TrackedChange` | source | 変更の追跡は編集機能で、Golem に対応する機能は無い |
| `ADBE_UnresolvedCaption` | source | キャプションの変数の解決は組版の結果で決まる |
| `ADBE_SpanColumns` | source | 段抜きの設定と結果は組版の結果で決まる |
| `ADBE_PageSizeOrientation` | both | 判型は原稿の設定で分かるが、出力の MediaBox と TrimBox は PDF で確かめる |
| `ADBE_PageCount` | source | ページ数は組版の結果で決まる |
| `ADBE_BlankPages` | source | 白紙のページは組版の結果で決まる |
| `ADBE_BleedSlug` | both | 塗り足しの設定は原稿で分かるが、出力の BleedBox は PDF で確かめる |
| `ADBE_MultiPageSizes` | both | ページごとの寸法は組版の結果で分かるが、出力のボックスは PDF で確かめる |
| `ADBE_MathExprPlaceHolders` | source | 数式の置き場所は原稿の構造で決まる |

## Golem のコードから見た対応

この節は、Golem の preflight の診断のコードごとに、InDesign で近い機能を引く逆引きである。
コードの意味は、[docs/specifications.md](../specifications.md) と [監査の記録](../audits/2026-11-17-diagnostic-cause-audit.md) の G09xxx の行から取った。
InDesign の側の名前は、この文書の [ルールの一覧](#ルールの一覧) と [Print Readiness](#print-readiness) の節にあるものである。
「対応なし」は、InDesign のプリフライトのルールにも、この文書で調べた周りの機能にも、同じ原因を報告するものが見つからなかったことを表す。

| Golem のコード | 原因 | InDesign で近いもの | 違い |
| --- | --- | --- | --- |
| G09001、G09100〜G09104 | 規則の設定を読めない | 対応なし | 処理命令の欠けた IDPP を渡すと `app.loadPreflightProfile` は null を返し ([load.tsv](indesign-preflight-fixtures/2026-12-07/raw/load.tsv))、原因ごとのコードを持たない |
| G09002 | 字形が無く glyph 0 で描いた | `ADBE_MissingGlyph` | InDesign は文書の中の字を見る。Golem は描いた結果を見る |
| G09003 | 設定が許さない形式のフォント | `ADBE_FontUsage` | InDesign は形式 (Type 1、TrueType など) と保護されたフォントを選べる |
| G09004 | 文字が小さすぎる | `ADBE_SmallText`、Print Readiness の small-text-black | Print Readiness は小さい字の黒が K だけかも見る |
| G09005 | 廃止 | なし | `preflight.toml` に書くと G09103 になる |
| G09006、G09007 | 画像の解像度が下限を下回る、上限を超える | `ADBE_ImageResolution` の下限と上限、Print Readiness の image-resolution | InDesign は配置した PDF の中の画像も見る。Golem は PNG と JPEG だけを見る |
| G09008 | 設定が許さない色空間の図版 | `ADBE_Colorspace` | InDesign は RGB、CMYK、特色、グレー、Lab を個別に禁じる |
| G09009 | 図版の ICC プロファイルが出力インテントと違う | `ADBE_ImageColorManagement` の一部 | InDesign のルールのオプションは、CMYK の画像のプロファイル、画像ごとの上書き、未較正の除外である。検出は未確認 |
| G09010 | 塗り足しが足りない | `ADBE_BleedSlug`、Print Readiness の document-bleed と export-bleed | InDesign は文書の設定の値を見る。Golem は版面の外に出た要素を見る |
| G09011、G09012 | 断裁の危険域に図版 (G09011) や文字と線 (G09012) がかかる | `ADBE_BleedTrimHazard` | InDesign は一つのルールで要素の種類を分けない |
| G09013 | 行が行長からはみ出す | 対応なし | `ADBE_OversetText` は枠からあふれた文字を数え、行長からのはみ出しとは別のものである |
| G09014 | PDF/X の要件 (出力インテント) を満たさない | PDF 書き出しプリセットの `standardsCompliance`、Print Readiness の pdfx-standard | プリフライトのルールには無い |
| G09015 | スウォッチのインキの総量が上限を超える | 分版プレビューの「インキ限定」(280〜400%)、Print Readiness の ink-coverage | プリフライトのルールには無い。Print Readiness は Golem と同じくスウォッチの値で見る |
| G09016 | ページ数が倍数でない | `ADBE_PageCount` の倍数 | InDesign は「以上」「以下」「等しい」「範囲」も選べる |
| G09017 | 空白のページがある | `ADBE_BlankPages` | なし |
| G09018 | 線が細すぎる | `ADBE_StrokeRequirements` | InDesign のしきい値は pt で持ち、文書の単位で表示する |
| G09019 | フォントを埋め込んでいない | 対応なし | 近いのは、パッケージの報告の「埋め込み」と「保護」、`ADBE_FontUsage` の保護されたフォント、PDF/X の書き出しの警告 `kSubstituteFontPDFXViolationWarning` である |
| G09020 | 特色の色空間を使う | `ADBE_Colorspace` の特色の禁止、`ADBE_SpotColorSetup` | InDesign は特色の数の上限と、Lab の値か CMYK 相当かも見る |
| G09021 | C、M、Y の版に色が出る | `ADBE_CMYPlates` | なし |

## 次の実験

InDesign が応答しないので、第 3 回では次の試行を動かせなかった。
InDesign を終了して立ち上げ直せるようになったら、次の順に動かす。

1. 配置した図版への反応を、段ごとに確かめる。[placed3.jsx](indesign-preflight-fixtures/2026-12-07/scripts/round3/placed3.jsx) は、第 2 回の [placed.jsx](indesign-preflight-fixtures/2026-12-07/scripts/round2/placed.jsx) を書き直したもので、図版を一つ置くたびに検査し、結果をその場でファイルに追記する。第 2 回の `placed.jsx` は結果を終わりにまとめて書いたので、途中で応答しなくなると何も残らなかった。ログも一行ごとにファイルを開いて追記し、閉じる ([common3.jsxinc](indesign-preflight-fixtures/2026-12-07/scripts/round3/common3.jsxinc))。
2. OPI の EPS の配置は、[opi.jsx](indesign-preflight-fixtures/2026-12-07/scripts/round3/opi.jsx) に分けた。第 2 回はこの配置で応答しなくなったので、ほかの試行をすべて終えた後に、強制終了できる状態で一つだけ動かす。
3. しきい値のちょうどの値で、ルールが該当するかを確かめる。`ADBE_StrokeRequirements` の 0.125 pt の線と 0.124 pt の線、`ADBE_SmallText` の 4 pt の文字と 3.99 pt の文字、`ADBE_PageSizeOrientation` の許容差 (`tolerance`、既定 0.01) のちょうどの差と、それを少し超える差を置く。境界で該当するか (未満か以下か) は未確認である。
4. ライブプリフライトの範囲のオプションを、一つずつ変える。第 2 回はペーストボード、印刷しないオブジェクト、すべてのレイヤーを一度に変えた ([検査の範囲](#検査の範囲))。
5. 警告と情報にしたルールを持つプロファイルを IDML に書き出し、`Flag` の綴りを確かめる ([flags.jsx](indesign-preflight-fixtures/2026-12-07/scripts/round2/flags.jsx))。

`placed3.jsx`、`common3.jsxinc`、`opi.jsx` は、どれも第 3 回には動かしていない。
出力先のディレクトリ (`S`) は、動かす前に書き換える。

## 確かめられなかったこと

第 1 回では、画面の操作と Adobe のヘルプが使えなかったので、多くの事柄が未確認だった。
第 2 回では、そのうちの多くを、プラグインのリソースの文字列、`app.menus`、スクリプトの DOM、ウィンドウを持つ文書での試行で確かめた。
次の表の右の列は、第 2 回の後でも未確認のまま残る事柄とその理由である。

2 回目の調べ (2026-12-07 22 時 40 分ごろ) では、メンテナーが全画面の操作を承認していたが、第 1 回の未確認の事柄は、画面の操作ではどれも確かめられなかった。
全画面のスクリーンショットは「user interrupt」で中断され、全画面の制御を取り直す承認の求めには時間内に応答が無かった。
背景の操作では、ホーム画面のスクリーンショットは撮れたが、「ファイル > 最近使用したファイルを開く」の項目は無効と返った。
最近使ったファイルのタイルのダブルクリックも、AX の要素「開く」の押下も、「user interrupt」で中断された。
中断は、HID の入力が 60 秒以上途切れた後にも起きた。
指示者が中断を求めている可能性があるので、画面の操作はそこで止め、画面の操作では文書を一つも開いていない。

| 機能 | 第 2 回で確かめたこと | 未確認のまま残る事柄と理由 |
| --- | --- | --- |
| プロファイルの定義のダイアログ | 整数のオプションの選択肢の文言、30 個のうち 28 個のオプションのラベル | ルールの並びとカテゴリーの開閉の画面。`comparison_value` と `comparison_value_aux` のラベル (ラベルのキーが無い) |
| プリフライトパネル | パネルのメニューの項目、状態のポップアップの項目、「プリフライトオプション」のダイアログのラベル、範囲のオプションはライブプリフライトにだけ適用されること | 結果の表示の画面 (画面を操作しなかった) |
| ルール | 2 個のルールのカテゴリーと報告の文面 (`StrokeRequirements`、`SpellCheck`) | 8 個のルールの検出と文面 (InDesign が応答しなくなり、配置の試行を続けられなかった)。`PreflightRuleFlag` の警告と情報の IDPP での綴り (配布の IDPP に例が無く、書き出しの試行を動かせなかった) |
| 報告 | 書き出しの形式 (PDF とテキスト)、テンプレートの構成 (スクリプトのソースから) | 書き出した PDF とテキストの実物 (同じ理由で動かせなかった) |
| ブック | ブックのパネルのメニューとオプションのダイアログのラベル | 文書を閉じたままの検査と、文書ごとの結果 (同じ理由で動かせなかった) |
| パッケージ | ダイアログの節の見出しと状態の語 | エラーがあるときに取り消すかの振る舞い (同じ理由で動かせなかった) |
| 分版プレビュー | 表示のモード、インキ限定の 7 段の値、パネルのメニュー | 既定のしきい値 (300% は推定)。画面の表示 |
| `透明の分割・統合` のプレビュー | パネルの操作と 9 種類の強調表示 | 画面の表示 |
| オーバープリントプレビュー | `layoutWindows[0].overprintPreview` の読み書き、校正設定のメニュー | 画面の表示 |
| PDF 書き出し | 書き出しの警告の文字列 ([プリフライトの周りの警告](#プリフライトの周りの警告)) | 「概要」の画面に警告がどう出るか |
| フォント検索とリンクパネル | 警告とメニューの文字列 | ダイアログとパネルの画面 |
| Adobe のヘルプ | 移った先の URL | 本文 (helpx.adobe.com と Web のアーカイブが取得を拒んだ) |

## 試行の副作用

第 1 回の試行の後、自分で開いた文書はすべて閉じ、プロファイルの数は元の 2 件に戻したことを確かめた。
ただし、`app.spellPreferences.dynamicSpellCheck` を true にしたまま戻していない。
変える前の値は記録していない。
また、「ウィンドウ／出力／分版プレビュー」のパネルを開いたまま閉じていない。

2 回目の調べでは、`dynamicSpellCheck` を戻せなかった。
戻す先の工場出荷時の値は、Adobe のヘルプ (helpx.adobe.com) が HTTP 403 を返したので、Adobe の文書では確かめていない。
Web の検索の結果に出た CreativePro の記事 (https://creativepro.com/tip-week-dynamic-spelling/) の抜粋は、環境設定の「ダイナミックスペルチェックを有効にする」が既定ではオフだと読める書き方をしていた。
この記事の本文は HTTP 403 で読めず、根拠は検索の結果の抜粋だけである。
InDesign 2027 の既定がオフかは未確認である。
値を変えるにはスクリプトか、メニューの「編集 > スペルチェック」か環境設定の画面が要る。
スクリプトは、Apple Events を止めるサンドボックスの中から送れず、画面は上の中断で操作できなかった。
そのため、`dynamicSpellCheck` は true のまま残っている。

第 2 回の試行の副作用は次のとおりである。
`placed.jsx` の実行中に InDesign (pid 61021) が応答しなくなり、CPU を 100% 使い続けた。
`sample` では、主スレッドが EPS の配置 (EPS Page Item と AdobeMPS) の中にあり、手で書いた OPI の EPS を配置したことが原因と推定する。
InDesign を強制終了する操作は許されなかったので、そのままにし、事情を `/private/tmp/claude/indesign-hung-note.txt` に書いた。
`/private/tmp/claude/indesign.lock` は解放した。
このセッションでは、`placed.jsx` の後始末が動かなかったので、`app.scriptPreferences.userInteractionLevel` が NEVER_INTERACT のまま残っている (変える前は INTERACT_WITH_ALL)。
同じ理由で、`placed.jsx` が開いた保存していない非表示の文書が一つ開いたままである。
InDesign を終了すれば、どちらも消える。
`dynamicSpellCheck` は、第 2 回の始めに true で、第 2 回の後も true である。
`app.scriptPreferences.measurementUnit` は、変えた試行ごとに AUTO_VALUE に戻した。
`layoutWindows[0].overprintPreview` は false に戻した。
第 2 回で足したプロファイルは、応答しなくなる前の試行ではすべて消し、数は 2 件に戻っていた。

第 3 回は InDesign と InCopy に触れていないので、副作用は無い。
第 2 回の終わりの状態 (応答しない InDesign、NEVER_INTERACT の設定、保存していない非表示の文書) は、そのまま残っている。
