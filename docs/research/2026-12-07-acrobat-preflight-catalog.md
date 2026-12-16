# Acrobat Pro のプリフライト機能の目録

この文書は、Acrobat Pro のプリフライトと、その周りにある印刷工程とアクセシビリティの機能を、機能の領域ごとに並べた目録である。
目的は、`golem preflight` が catra (Rust で書く Acrobat の代わりのプリフライトエンジン) を使うときの仕様の材料をそろえることにある。
ここには調べた事実を書き、ADR は書かない。
ただし「Golem での分類」の節の分類と Golem のコードの対応だけは、事実ではなく指示者から伝えられた方針に沿った推定である。

調べは 3 回に分けて行った。
1 回目は定義ファイルと辞書を読み、2 回目は Acrobat の JavaScript の API でプロファイルを無人で動かして、1 回目に未確認だった値の意味を実測で確かめた。
3 回目 (この版) は、2 回目の版への指摘を確かめて直し、処理手順、PDF の構文の検査 (DVA)、実行時のオプション、PDF の最適化を足し、ボックスの外の無視を新しい fixture で確かめ直した。
2 回目と 3 回目で変わったことは、各節の表と「調べられなかったこと」の節に入れた。

## 調べた環境と出典の種類

調べた環境は、macOS 27.0、Acrobat Pro (JavaScript の `app.viewerVersion` は 26.0032211)、プリフライトのプラグインとライブラリ 18.6.0 (276) である。
プラグインの版は `Preflight.acroplugin` と `PreflightLib.framework` の `Info.plist` の `CFBundleShortVersionString` と `CFBundleVersion` で、識別子は `com.adobe.Preflight` だった。
ドロップレットの雛形の `Droplet.app` は識別子が `com.callassoftware.droplet`、版が 1.0 だった。

事実の出典は次の 7 種類で、各表の「出典」の列にどれかを書く。

| 記号 | 出典 | 中身 |
| --- | --- | --- |
| K | プリフライトの定義ファイル (`.kfp` は XML) | `/Library/Application Support/Adobe/Acrobat/DC/SupportFiles/Plugins/Preflight.acroplugin/Contents/Resources/` の `*.kfp` 7 本と `Wizard.kfr` |
| D | Acrobat の文言の辞書 | プリフライトは `.../Preflight.acroplugin/Contents/Frameworks/PreflightLib.framework/Versions/A/Resources/ja.lproj/Primary.zbin` (17,505 項目)。Acrobat 本体は `/Applications/Adobe Acrobat DC/Adobe Acrobat.app/Contents/Resources/ja.lproj/Primary.zbin` (19,774 行)。アクセシビリティチェッカーは同じ `.app` の `Contents/Plugins/Checkers.acroplugin/Contents/Resources/ja.lproj/Primary.zbin` (739 行)。DVA プラグインは同じ `.app` の `Contents/Plugins/DVA.acroplugin/Contents/Resources/ja.lproj/Primary.zbin` (111 行) |
| B | プリフライトのバイナリ | `.../PreflightLib.framework/Versions/A/PreflightLib` と `.../Preflight.acroplugin/Contents/MacOS/Preflight` の中の文字列 |
| J | JavaScript の API での実行 | この調査で `osascript` から Acrobat の `do script` で動かした JavaScript と、その出力。スクリプトと出力は `acrobat-preflight-fixtures/2026-12-07/js-reports/` にある |
| U | Acrobat の画面 | この調査で操作した画面。UI のパスと見えたものを書く |
| P | callas software の pdfEngine Reference | 2015 年 3 月 2 日の版 (後述)。Acrobat のプリフライトエンジンを作る callas の製品の説明書で、画面と CLI を説明する。頁は PDF の頁の番号で、印刷された頁の番号と同じ |
| C | Codex の調査 | [2026-12-05 の調査](2026-12-05-acrobat-preflight.md) と [2026-12-06 の試験記録](../audits/2026-12-06-acrobat-preflight-trials.md) の節 |

Adobe のヘルプのページ (helpx.adobe.com) は、この調査では取得の要求がすべて HTTP 403 で拒まれ、読めなかった。
そのため、Adobe の文書だけを根拠にする事実は書かなかった。
Adobe のヘルプの URL は Codex の調査の「Adobe の資料で確認した機能」の節にある。
辞書 D は画面に出る文言そのものなので、ダイアログの項目やオプションの名前は D を根拠にした。
ただし、D にある文言が今の画面に出ているかは、C が画面で記録した名前か、J のレポートの表示名と一致したものを除いて未確認である。

P は、1 回目の調べの後半で callas の配布元から取得した。
`https://www.callassoftware.com/downloads/` は `https://www.callasdownloads.com/callasdownload/downloads/` に 301 で転送されるので、callasdownloads.com を callas の公式の配布先と判断した。
取得した URL は `https://www.callasdownloads.com/callasdownload/manuals/callas_pdfEngine_Reference.pdf` で、大きさは 11,687,931 バイト、SHA-256 は `79bf547ed22ac769b01bc077af83ecb0308825eade9fd44db3176ceaea5a29bc` である。
ファイルはライセンスのためコミットせず、`.claude/research/callas/pdfEngine_Reference.pdf` に置いた。
P は製品の画面と CLI の説明書で、プロファイルの XML (`.kfp`、`.kfpx`) の形式は載っていない。
そのため、XML の属性の数値の意味は P では決まらず、P で決まったのは画面の項目と型の範囲だけである。
P は 2015 年の版なので、今のエンジン 18.6.0 の項目と違う所がある (例: P の演算子の表に、B にある `between` と正規表現の演算子は無い)。

## JavaScript の API で無人で動かす

Acrobat のプリフライトは、画面を使わずに、AppleScript の `do script` から JavaScript の API で動かせた (J)。
これで、1 回目に画面を開けずに未確認だった重大度と、ボックスの外の無視 (`ignore_objects`) の値を、fixture で実測できた。

動かし方は次のとおりである。
`osascript` で Acrobat に fixture の複製を開かせ、`do script` で JavaScript を渡し、`app.activeDocs` から fixture の文書を探して `doc.preflight(プロファイル, true)` を呼ぶ。
二つ目の引数には `true` を渡したが、API の説明を読めていないので、その意味は未確認である。
呼び出しは解析を終えてから結果を返し、フィックスアップを持つ「新聞広告 (GWG 2012)」でも `numFixed` は 0 だった。
3 回目に、二つ目の引数を `false` にした呼び出しと、省いた呼び出しも fixture の複製で試した (`r6-fixups-false.txt`、`r7-fixups-variants.txt`)。
フィックスアップを持つ 2 つのプロファイルでは、どちらの呼び出しも「GeneralError: 操作は失敗しました。」で失敗し、fixture のファイルは変わらなかった。
実行の後の複製 2 つの SHA-1 は、どちらも元の `ign2.pdf` と同じ `c9967d652a3e8175e67da41e63ef4bc4c0659589` だった (`shasum` で確かめた)。
このことから、`true` はフィックスアップを当てない指定と推定する。
JavaScript からフィックスアップを当てられない理由 (権限、文書の状態、保存先など) は未確認である。
fixture は保存せずに閉じた。
戻り値の `PreflightResult` は `numErrors`、`numWarnings`、`numInfos`、`numFixed`、`numNotFixed` と、`report()` を持つ。
`report()` は callas の `js_results_schema` の XML の文字列を返し、`result` 要素に重大度、`rule` 要素にチェックの表示名を持つ。
該当の数は、ページごとの `page` 要素 (番号つき)、文書の単位の `doc` 要素、番号の無い `pageinfo` 要素のどれかで持つ。
この XML は、画面の「XML レポート」で書き出す XML v2 とは別の、簡略な形式である。
ほかのエージェントの画面の操作と Acrobat を取り合わないように、どの実行も `/private/tmp/claude/acrobat.lock` のディレクトリを取ってから行い、10 分以内に返した。

使えた大域のオブジェクトは `Preflight`、`PreflightProfile`、`PreflightResult`、`PreflightLibrary`、`PreflightAuditTrail` の 5 個である。
`Preflight` は、プロファイルの数と取得 (`getNumProfiles`、`getNthProfile`、`getProfileByName`、`getProfileByFingerPrint`)、規格の確認のプロファイルの作成 (`createComplianceProfile`)、ライブラリの数と取得と既定の切り替え (`getNumLibraries`、`getNthLibrary`、`getLibraryByName`、`getDefaultLibrary`、`setDefaultLibrary`) を持つ。
ライブラリのオブジェクトは `name`、`description`、`locked` だけを持ち、プロファイルを数えるメソッドは無かった。
プロファイルのオブジェクトは `name`、`description`、`hasFixups`、`hasChecks`、`hasConversion` を持つ。
B には `createXMLV2Report`、`createSummary`、`importProfile`、`exportProfile`、`createDroplet` などの名前もあるが、どの大域のオブジェクトにも登録されておらず、呼ぶと未定義だった。
そのため、XML v2 のレポートと、定義ファイルに無いプロファイルの読み込みは、JavaScript では行えなかった。

`Preflight.getNumProfiles()` は、既定のライブラリのプロファイルの数を返す。
この調査の環境では既定のライブラリが「Acrobat Pro DC 2015 プロファイル」で、147 を返した。
Codex の試行で 0 が返った (C の「AppleScript 経由のプリフライト API」) のは、既定のライブラリが空のライブラリだったためと読める。
この環境には Codex の試行で作られた空のライブラリ「Golem Research Library Exchange Imported」があり、これを既定にすると 0 が返る。
Codex の試行のときにどのライブラリが既定だったかは記録に無いので、この説明は推定である。
ライブラリを順に既定に切り替えて数えた後、既定は元の「Acrobat Pro DC 2015 プロファイル」に戻した (`js-reports/t5.txt` の `RESTORED` の行)。

## 実行時のオプション

プロファイルを実行するときの選択は、プロファイルの定義とは別に、実行の画面で決める (D の `DLG_PPREFLIGHT`)。
この節の項目は辞書の文言から読んだもので、画面での並びと既定値は未確認である。

| 項目 | 文言 (D) | JavaScript で試したこと |
| --- | --- | --- |
| フィックスアップを当てない | 「フィックスアップを適用せずにプロファイルを実行」(`DLG_PPREFLIGHT_OmitFixups`) | `doc.preflight` の二つ目の引数の `true` がこれに当たると推定する。フィックスアップを持つプロファイルでは、`false` と省略は失敗した (前の節) |
| ページの範囲 | 「プリフライト対象ページを限定 :」と「から」(`DLG_PPREFLIGHT_OnlyPagesFrom`、`OnlyPagesTo`)。最初と最後のページの値が無効なときの文言がある | `doc.preflight.length` は 0 で、引数の数は分からなかった。範囲を渡す引数は試していない |
| 表示中のレイヤーだけ | 「表示されているレイヤーのみにチェックを実行」(`DLG_PPREFLIGHT_VisOCGsOnly`) | 試していない |
| 解析と修正の選択 | 「解析」「解析してフィックスアップ」「フィックスアップ」(`DoAnalayze`、`DoAnalayzeAndFix`、`DoFix`) | 試していない |
| お気に入り | 「お気に入りに設定」「お気に入りを解除」と、よく使う、前回使ったプロファイルの一覧 (`SetFavorite`、`MostFrequently`、`MostRecently`) | 試していない |

実行の前に、表示の設定を確かめる警告もある (D の `DLG_VIEWERSETUP`)。
これは「表示設定の警告」というダイアログで、ボックスの表示、ローカルフォントの使用、出力インテントを作業用カラースペースに優先すること、出力プレビュー、オーバープリントプレビューの 5 項目について、Acrobat の表示の設定を調整するかを尋ねる。
画面の表示だけに関わる設定で、解析の結果を変えるかは未確認である。

条件の側にも、実行の仕方を変える選択がある。
インキの総量の条件の部品は「最初のヒットの後に停止しない (トリガー値の最大インキ量および領域をレポート)」(D の `DLG_CONEDITPART_EvalAllPixel`) を持ち、最初に上限を超えた画素で止めずに、最大の値と領域を報告させる。
定義ファイルでこの選択に当たる属性は見つけておらず、未確認である。

## プログラムで読める一覧

プログラムで読める一覧は [acrobat-preflight-fixtures/2026-12-07/](acrobat-preflight-fixtures/2026-12-07/) に TSV で置いた。
どの表も 1 行目が列の名前で、区切りはタブ、文字コードは UTF-8 である。
表示名は辞書 D の `<キー>_long` から引き、`@NO_TRANSLATION(Dict_<別のキー>)` の参照は別のキーをたどって解決した。
説明文 (`<キー>_short`) は Adobe の文章の長い複製になるので TSV に入れず、キーから辞書を引けば再現できるようにした。

| ファイル | 行の単位 | 行数 (見出しを除く) |
| --- | --- | ---: |
| `profiles.tsv` | プロファイル | 359 (`.kfp` 281、`Wizard.kfr` 78) |
| `library-profiles.tsv` | 画面のライブラリに出るプロファイル (J) と、その定義のある `.kfp` | 274 |
| `checks.tsv` | チェック (XML の `rule`) | 2,856 (`.kfp` 1,096、`Wizard.kfr` 1,760) |
| `checks-by-id2.tsv` | `.kfp` のチェックを `id2` でまとめたもの | 643 |
| `check-id2-variants.tsv` | 同じ `id2` で定義が違うチェックの組 | 4 (2 組) |
| `builtin-checks.tsv` | プロファイルに組み込むチェック (XML の `wizard/check`) | 33 |
| `wizard-builtin-map.tsv` | `Wizard.kfr` のプロファイルと組み込みチェックの対応 | 78 |
| `standards-rules.tsv` | 規格の確認の組み込みチェックが展開する規格ごとのチェック | 4,520 |
| `conditions.tsv` | 条件 (プロパティ、演算子、値の組) | 2,329 (`.kfp` 1,258、`Wizard.kfr` 1,071) |
| `properties.tsv` | 条件の編集画面のプロパティ | 1,880 |
| `token-golem-map.tsv` | 定義ファイルの条件で使われたプロパティと Golem のコード、配置 PDF を読むかの印 | 821 |
| `variables.tsv` | 変数の定義 | 86 |
| `fixups.tsv` | フィックスアップ | 795 (`.kfp` 594、`Wizard.kfr` 201) |
| `fixup-features.tsv` | フィックスアップの機能 (XML の `ffeat`) | 206 |
| `kfp-elements.tsv` | 定義ファイルの XML の要素と、バイナリにだけある語 | 117 (要素 93、語 24) |
| `dictionary-groups.tsv` | 辞書 D の画面の文言の群 (`DLG_<群>`) | 58 |
| `resources.tsv` | プラグインの `Resources/` のファイルの種類 | 18 |
| `accessibility-checker-rules.tsv` | アクセシビリティチェッカーの規則 | 32 |
| [dva-messages.tsv](acrobat-preflight-fixtures/2026-12-07/dva-messages.tsv) | DVA プラグインの日本語の辞書の行と、対応する DVA のプロパティ | 111 |
| `dictionary-only-property-keys.tsv` | プロパティの群の名前で始まるが `properties.tsv` に無い辞書のキー | 81 |

1 回目の表を作った後に、`checks.tsv`、`profiles.tsv`、`conditions.tsv`、`properties.tsv`、`fixups.tsv`、`builtin-checks.tsv`、`accessibility-checker-rules.tsv` に列を足し、Golem の分類を作り直した。
`js-reports/` には、JavaScript の実行のスクリプト (`*.js`)、その出力 (`*.txt`)、`osascript` で動かす殻のスクリプト、ボックスの内外を試す fixture `ign.pdf` と `ign2.pdf`、`ign.pdf` を 1 ページずつにした `ign-p1.pdf` から `ign-p5.pdf` を置いた。
`r6.js` と `r7.js` は、フィックスアップを当てる呼び出しを試すスクリプトで、出力は `r6-fixups-false.txt` と `r7-fixups-variants.txt` である。
3 回目の fixture は作業用の Python のスクリプトで書いたが、スクリプトはリポジトリの決まりによりコミットしない。
fixture の中身は、どれも数行の内容ストリームなので、PDF を開けば読める。
出力の中の fixture のパスは `<scratch>/` に置き換えた。

`.kfp` の件数は、Codex の数えた 281、1,096、594、1,258 と一致した。
`Wizard.kfr` は zlib で圧縮された容器で、展開すると先頭が `CALS` のバイナリになり、その中に zlib で圧縮された XML の断片が 3,286 個入っていた。
最後の断片の `index` 要素は `profiles="78" rules="1760" fixups="201" conditions="1071" rulesets="109" fixupsets="47" profgroups="19"` で、展開して数えた件数と一致した。

### 辞書ファイルの形式

プリフライトの `Primary.zbin` は `ZString Binary Format` で始まるバイナリで、次の並びで読めた。
読み方が正しいことは、引いた名前が Codex の画面の記録と一致したことで確かめた。
チェック「15 pt 未満のテキストでリッチブラックが使用されている」、プロファイル「PDF/X-4 (Coated FOGRA39) に変換」、プロパティ「文字は .notdef グリフを参照」の 3 件を照らし、どれも一致した (C の「総インキ量、線幅、文字サイズ、寸法、空白の単独チェック」「規格の検査と修正」「CID フォントで輪郭の有無を比較する対照」)。
2 回目では、JavaScript の `report()` が返したチェックの表示名 (例「フォントが埋め込まれていない」「PDF/X の出力インテントがない」) も辞書の名前と一致した。

| 位置 | 中身 |
| --- | --- |
| 先頭 | 文字列 `ZString Binary Format`、4 バイト (`02 07 00 00`)、言語名の長さ (uint32) と言語名 (`ja_JP`)、4 バイトの 0、1 バイト (`59`) |
| 続き | 項目数 N (uint32、17,505)、同じ N、1,021、キーの総バイト数 (677,122)、値の総バイト数 (ja は 1,698,500)、0。1,021 と、先頭の 4 バイトと 1 バイトの意味は未確認 |
| 表 1 | キーの終わりの位置 (uint32) が N−1 個 |
| 表 2 | キーの長さ (uint16) が N 個。合計はキーの総バイト数に等しい |
| 表 3 | 値の開始位置 (uint32、値の領域の先頭からのバイト数) が N 個 |
| 表 4 | 値の長さ (uint16、バイト数) が N 個 |
| 本体 | ASCII のキーを区切りなしで連結したもの、続いて UTF-16LE の値を連結したもの |

Acrobat 本体、アクセシビリティチェッカー、DVA プラグインの日本語の `Primary.zbin` は、`"キー=値"` を行に並べた UTF-16LE のテキストで、形式が違った。
ただし、DVA プラグインの英語の `Primary.zbin` は、プリフライトと同じ `ZString Binary Format` だった。

辞書のキーは、先頭の語で機能の領域に分かれる。
チェックの名前は `R`、`RR`、`RRR`、フィックスアップは `F`、`FFF`、機能は `FEATURE`、プロファイルは `P`、`PPP`、プロパティは群の名前 (`DOC`、`PAGE` など)、画面の文言は `DLG` で始まる。
`DLG` の下は第 2 の語で 58 の群に分かれ、各群の項目の数と働きを `dictionary-groups.tsv` に一行ずつ書いた。
たとえば `DLG_RULEEDIT` はチェックの編集画面、`DLG_CONEDITPART` は条件の値の入力部品、`DLG_VAREDIT` は変数の編集画面、`DLG_PSTANDARDS` は規格の確認と変換の画面の文言である。

### 列の意味

`profiles.tsv` の列は次のとおりである。

| 列 | 意味 |
| --- | --- |
| `source_file` | 定義のあるファイル |
| `id1`、`id2` | 定義の識別子。`id1` はファイルの中で一意で、`id2` は同じ定義を複数のファイルで共有するときに一致する |
| `name_key`、`name_ja`、`name_en` | 名前のキーと、辞書で引いた日本語と英語の表示名 |
| `groups_ja` | プロファイルが属する群 (`profgroup`) の表示名 |
| `visible`、`editable` | `flags` の `visible` と `edit` |
| `n_check_refs`、`check_refs_id1_severity` | プロファイルが `ruleset` 経由で参照するチェックの数と、`id1:重大度` の並び |
| `n_fixup_refs`、`fixup_refs_id1` | `fixupset` 経由で参照するフィックスアップの数と `id1` |
| `builtin_checks` | 組み込みチェック。`名前(sev=重大度;オンのオプション)` |
| `pdfx_convert`、`pdfa_convert`、`pdfe_convert` | `pdfstd` の `pdfx`、`pdfa`、`pdfe` 要素の `convert` 属性と、`/` の後に要素の値 (規格の版の番号) |
| `output_condition` | `pdfstd/outcond` の出力条件の名前 |
| `golem_class_mix` | 参照するチェックの `golem_class` ごとの数 |

`checks.tsv` の列は次のとおりである。
`checks-by-id2.tsv` と `standards-rules.tsv` の同じ名前の列も同じ意味である。

| 列 | 意味 |
| --- | --- |
| `name_source` | 名前の引き方。`own` は自分のキーで引けた。`literal` はキーではない英語の名前がそのまま入っていた。`none` は引けなかった |
| `condition_logic` | 0 はすべての条件が合うとき、1 はどれかの条件が合うときに該当する (推定。後述) |
| `analysis`、`analysis_targets` | `flags` の `analysis` のビットの値と、それを解いた解析の対象。後述 |
| `ignore_objects`、`ignore_objects_meaning` | `flags` の `ignore_objects` の値と、実測で決めた意味。後述 |
| `outputintent_scope` | `outpuintent_scope` 要素の値 (要素名の綴りは定義ファイルのまま) |
| `proc_steps_options`、`report_no_match` | 同じ名前の要素の値 |
| `metadata` | `metalist` のキーと値 (`PapID`、`author` など) |
| `variable_refs` | このチェックが参照する変数の `id1` |
| `conditions`、`condition_ids` | `プロパティ 演算子 値` を ` ; ` でつないだものと、条件の `id1` |
| `property_groups` | 条件が使うプロパティの群 |
| `n_profile_refs`、`severities_in_profiles` | このチェックを参照するプロファイルの数と、重大度ごとの参照の数 |
| `golem_class`、`golem_reason` | Golem での分類と理由 (後述) |
| `golem_codes` | このチェックの全体が当たる Golem の既存のコード。後述 |
| `golem_codes_partial` | チェックの一部の条件だけが当たる Golem のコード。後述 |

`conditions.tsv` の列は、`data_type` が値の型、`value` と `tolerance` と `unit` が値と許容差と単位、`rect_ignore_orientation` が矩形の向きの無視、`list_cust_type` が一覧の特殊な種類、`user_units` が `flags` の同じ名前の属性、`variable_slots` が変数で置き換える値の範囲、`variable_refs` が参照する変数、`n_check_refs` がこの条件を使うチェックの数、`golem_class` が Golem での分類である。
`properties.tsv` の列は次のとおりである。

| 列 | 意味 |
| --- | --- |
| `group`、`group_ja` | プロパティの群と、辞書の `<群>_Group_long` の表示名 |
| `token` | XML の `atom/token` に書く名前 (`群::名前`) |
| `name_ja`、`name_en` | 表示名 |
| `in_preflightlib_binary` | バイナリ B に文字列として現れるか |
| `n_conditions_kfp`、`n_conditions_wizard_kfr` | 定義ファイルの条件がこのプロパティを使う数 |
| `value_types_seen`、`operators_seen` | 定義ファイルの条件で使われた値の型 (`data` の子要素) と演算子 |
| `name_source` | `own` (1,644 個) は自分のキーで名前を引けた。キー名 (230 個、例 `CSICC_icVersion`) は、そのキーで名前を代用した。`none` (6 個) は名前を引けなかった。`checks.tsv` の同じ名前の列とは値の種類が違う |
| `callas_type`、`callas_page` | P のプロパティの一覧 (418 頁から 569 頁) で、英語の名前が一致したプロパティの型と頁 |
| `golem_class`、`golem_codes`、`golem_class_basis` | Golem での分類とコード。`golem_class_basis` は、分類を個々のプロパティで決めた (`token`) か、群から決めた (`group`) か |

`fixups.tsv` の列は、`scope` と `user_units` が `flags` の同じ名前の属性、`features` が `機能(引数,...)` の並び、`features_ja` が辞書の `FEATURE_<機能>Title_long` の表示名、`restricted_to_checks` が適用をチェックの該当箇所に限るときのチェックの番号、`reportFailed` と `proc_steps_options` が同じ名前の要素の値、`metadata` と `variable_refs` と `n_profile_refs` が `checks.tsv` の同じ名前の列と同じ意味である。
`visible` は `flags` の同じ名前の属性、`n_fcfg_used` は使う機能の設定の数である。
`variables.tsv`、`wizard-builtin-map.tsv`、`library-profiles.tsv`、`kfp-elements.tsv`、`dictionary-groups.tsv`、`resources.tsv`、`accessibility-checker-rules.tsv` の列は、1 行目の名前と、各節の説明で読める。

### 件数の内訳

`.kfp` ごとの件数は次のとおりで、Codex の表と同じである。

| ファイル | プロファイル | チェック | フィックスアップ | 条件 |
| --- | ---: | ---: | ---: | ---: |
| `Acro2015.kfp` | 146 | 549 | 297 | 600 |
| `Actions.kfp` | 3 | 0 | 7 | 0 |
| `Essentials.kfp` | 24 | 165 | 44 | 203 |
| `Prepress.kfp` | 46 | 367 | 209 | 436 |
| `Prepress0.kfp` | 0 | 0 | 1 | 0 |
| `Standards.kfp` | 51 | 15 | 31 | 19 |
| `Standards0.kfp` | 11 | 0 | 5 | 0 |
| 合計 | 281 | 1,096 | 594 | 1,258 |
| `Wizard.kfr` (別に数える) | 78 | 1,760 | 201 | 1,071 |

`.kfp` のチェック 1,096 件は、`id2` でまとめると 643 系統になった。
同じ `id2` が複数のファイルにあるのは、同じ定義を複数のライブラリが写して持つためと読める。
643 系統のうち 641 系統は、どの写しも条件と属性が同じだった。
定義が違ったのは「有効なテキストの x-height は 0.9 mm 未満」と「同 1.2 mm 未満」の 2 系統で、どちらも条件だけが違った (`check-id2-variants.tsv`)。
どのプロファイルからも参照されないチェックは、定義で数えて 367 件、系統で数えて 210 系統あった。

名前の引けなかった件数は、1 回目はチェックで 103 件だった。
2 回目は、名前のキーが辞書のキーの先頭と一致するものも引く方法に変え、`.kfp` のチェックは 1,090 件が自分のキーで引け、2 件はキーでない英語の名前が入っていて、4 件が引けなかった。
`Wizard.kfr` のチェックは 97 件が引けず、先頭の一致でも辞書のキーが見つからなかった。
`Wizard.kfr` の名前の引けないチェックは、規格の確認の内部のチェックで、画面に名前が出るかは未確認である。
フィックスアップの機能の名前は、`FEATURE_<機能>Title_long` のキーで引くと 206 種のうち 204 種が引けた。

## Golem での分類

各チェックとプロパティには、Golem のどの段で判定できるかを `golem_class` として付けた。
メンテナー (Golem の方針を決める人) の方針は、指示者 (この調査を頼んだ人) を通して次の二つが伝えられた。
一つは、プリフライトを原稿から判定できる検査と、書き出した PDF の検査に分け、別のコマンドにすることである。
もう一つは、PDF のプリフライトは catra が受け持ち、catra は PDF だけを読み、診断のコードも Golem の G09xxx (`docs/diagnostics.md` の G09001 から G09104) とは別に持つことである。
この方針を書いた文書は、この調査の時点ではまだ無い。

| 値 | 意味 |
| --- | --- |
| `source` | 原稿 (`.gm`、Emet、スタイル、マニフェスト) と、組版の結果と、Golem が読み込む素材 (画像や配置する PDF) から、書き出した PDF を読まずに判定できる |
| `pdf` | 書き出した PDF のバイトか構造を読まないと判定できない |
| `both` | 判定の材料が両方にある。原稿の側で決まる部分と、PDF の書き出しで決まる部分がある |
| `meta` | 他のチェックの結果か、別のファイルを材料にする。`PAGE::NumberOfHitsOnPage` (ページの該当数) と `PAGE::DetectVisualDifferences` (別の PDF との見た目の差) の 2 個だけ |

この分類は、書き出した PDF を読むかどうかで分ける。
配置する PDF は Golem が読み込む素材なので、その中を読んで決まるものも `source` に数える。
ただし、配置する PDF を開いて中を読むのは、図版のファイルのヘッダーを読むより重い仕事なので、分類とは別の列で示す。
`token-golem-map.tsv` の `needs_placed_pdf` の列は、ページの描画の中のオブジェクトを判定するプロパティの群 (`CONTSTM`、`CS` で始まる群、`OPTIONALCONT`、`OPI`、`POSTSCRIPT`、`OBJXMP`) で `source` か `both` のものを `if_placed` とし、ほかを `no` とした。
`if_placed` は、そのオブジェクトが配置した PDF の中にあれば、配置する PDF を読む必要があることを表す。
この列は群から一律に決めたもので、プロパティごとに確かめたものではない。
821 個のうち `if_placed` は 149 個 (`source` が 130、`both` が 19) である。
`OPTIONALCONT`、`OPI`、`POSTSCRIPT`、`OBJXMP` の群は、2 回目に群か個々のプロパティで `pdf` に分類したので、`if_placed` は付いていない。
この 4 群のうち、配置した PDF のレイヤーや OPI のように Golem の入力の素材の中を読めば決まるものは、基準どおりなら `source` に `if_placed` を付けることになるが、分類のし直しはしていない。
[InDesign のプリフライトの一覧](2026-12-07-indesign-preflight-catalog.md#golem-に当てはめたときの分類) も、その第 3 回にこの基準にそろえた。
InDesign の一覧は、配置 PDF のレイヤーを見る `ADBE_LayerVisibility` と `ADBE_OPI` を「source (配置 PDF)」にしており、この 4 群の扱いとは食い違う。

1 回目は分類を群ごとに決めたが、2 回目は定義ファイルの条件で使われた 821 個のプロパティを一つずつ分類し直した (`token-golem-map.tsv`)。
使われていない 1,059 個のプロパティは群の分類のままで、`properties.tsv` の `golem_class_basis` が `group` のものがそれに当たる。
個々のプロパティの分類は、規則の表 (群と名前の正規表現、分類、コード、理由) で決めた。
理由は `golem_reason` の列にある。
821 個の内訳は `pdf` が 540、`source` が 203、`both` が 76、`meta` が 2 だった。

チェックの分類は条件のプロパティの分類から合成した。
すべての条件が `source` ならチェックは `source`、すべて `pdf` なら `pdf`、それ以外は `both` とした。
`meta` の条件は合成から除き、条件が `meta` だけのチェックを `meta` とした。
ただし、該当を絞るだけの条件 (フィルター) は合成から除いた。
フィルターは、ページの記述の中の位置や種類 (`CONTSTM::Is...`)、画像の寸法とビット数、ボックスの内外 (`ObjectIsInside`、`ObjectIsOutside`) と、否定で使う透明の有無である。
`.kfp` のチェック 1,096 件の内訳は次のとおりだった。

| 分類 | 件数 | うち `golem_codes` が付いた件数 | うち `golem_codes_partial` だけが付いた件数 |
| --- | ---: | ---: | ---: |
| `source` | 693 | 126 | 214 |
| `both` | 82 | 19 | 15 |
| `pdf` | 319 | 5 | 0 |
| `meta` | 2 | 0 | 0 |

Golem のコードは、プロパティごとに、Golem の既存の診断が同じ事実を判定するときだけ付けた。
対応する診断が無いプロパティには何も付けない。
コードの付いたプロパティは 821 個のうち 85 個で、多い順に G09014 (PDF/X-4 の要件) が 29 個、G09008 (図版の色空間) が 10 個、G09003 (フォントの形式) が 9 個、G09020 (特色) が 7 個だった。
画像だけを判定するコード (G09008、G09009、G09011) は条件が画像に限られているときだけ、文字だけを判定するコード (G09012) は条件が文字に限られているときだけ付けた。
解像度、埋め込み、文字の大きさ、線幅などは演算子の向きで意味が変わるので、演算子を見てコードを付けた。
G09014 は PDF/X-4 の要件だけを扱うので、PDF/A と PDF/E の出力インテントのプロパティ (`OUTINTENTSA::HasOutputProfile`、`OUTINTENTSE::HasOutputProfile`) には付けない。
2 回目の版はこの 2 個に G09014 と G08006 を付けていたが、Golem は PDF/A と PDF/E の出力インテントを書かないので、3 回目に外した。
同じ理由で、組み込みチェックの PDF/A と PDF/E の確認 (`PRCWzXComp_PDFDocumentA`、`PRCWzXCompEmb_PDFDocumentA`、`PRCWzXComp_PDFDocumentE`) の G09014 は、`golem_codes` から `golem_codes_partial` に移した。
暗号化や JavaScript のように、PDF/X-4 と PDF/A の両方が禁じる事柄を判定するプロパティには、G09014 を残した。
`standards-rules.tsv` の PDF/A と PDF/E の行の G09014 は、同じ事実を判定するという意味で、その規格の要件を Golem が確かめるという意味ではない。
解像度が下限より大きく上限より小さい画像を報告するチェックでは、上限が 300 ppi 以下のときだけ G09006 と G07151 (どちらも解像度が足りない診断) を付けた。
上限がそれより大きい組は、解像度の不足ではなく範囲の外れを探すチェックだからである。

チェックのコードは、フィルターを除くすべての条件に共通するコードを `golem_codes` に、一部の条件だけのコードを `golem_codes_partial` に分けた。
どれかの条件で該当するチェック (`condition_logic` が 1) では、すべての枝にコードがあるときに限り、その和を `golem_codes` にした。
特色の名前、版の数、x-height、インキの総量、フォントの種類、仕上がりからの距離など、Golem の診断より細かい条件を持つプロパティのコードは、いつも `golem_codes_partial` に入れた。
Golem の診断がそのチェックの一部の場合しか判定しないからである。
この分類とコードは推定で、Golem の診断の述語とチェックの条件を一つずつ照らして確かめたものではない。

## プロファイル

プロファイルは、チェック、フィックスアップ、組み込みチェック、規格への変換の設定をまとめた実行の単位である (C:「操作と判定の読み方」)。
プロファイルはライブラリに属し、ライブラリの中で群に分けて表示される。

| 項目 | 事実 | 出典 |
| --- | --- | --- |
| ライブラリ | 組み込みのライブラリは「Acrobat Pro DC 2015 プロファイル」「必須」「プリプレス、カラーおよび透明度」「PDF 規格」の 4 個。この環境には Codex の試行で作られたライブラリが 3 個あり、合わせて 7 個だった | D (`DLG_REP`)、J |
| ライブラリの操作 | 作成、複製、編集、読み込み、書き出し、管理、以前の版からの移行、変更のレビュー、自動更新の受信、ロック、色のテーマ | D (`DLG_REP`) |
| プロファイルの操作 | 作成、PDF 設定からの作成、複製、編集、詳細な編集、削除、読み込み、書き出し、実行、要約の作成、ドロップレットの作成と編集 | D (`DLG_PFRAME`) |
| 書き出しの形式 | `.kfp` (プロファイル単体) と `.kfpl` (ライブラリ) | C (「プロファイルの複製、書き出しと読み込み」「カスタムチェックを含むライブラリの往復」)。Codex の書き出しの複製を `acrobat-preflight-fixtures/2026-12-07/codex-exports/` に置いた |
| 変換の設定 | `pdfstd` 要素に PDF/X、PDF/A、PDF/E への変換、出力条件、トラッピングのキー、出力インテントのオプションを持つ。埋め込みファイル用に `pdfstdemb` を別に持つ | K |
| 監査用の識別 | `id1` から `id5` の 5 個の識別子を持つ。監査追跡のフィンガープリントとの関係は C の「監査追跡とプロファイルのフィンガープリント」と「組み込みプロファイルのダイジェスト照合」 | K、C |
| 付属の情報 | `metalist` に作者 (`author`)、連絡先、評価、取り除く標準のフィックスアップ (`PRC_Remove`) を持つものがある | K |

各ライブラリを既定に切り替えて JavaScript でプロファイルの名前を数え、`.kfp` の同じ名前のプロファイルと照らした (`library-profiles.tsv`)。

| ライブラリ | プロファイルの数 (J) | 名前の一致した `.kfp` |
| --- | ---: | --- |
| Acrobat Pro DC 2015 プロファイル | 147 | 145 件が `Acro2015.kfp` にある。残りの 2 件は、Codex の試行で作られたプロファイルと、「250 . 450 ppi の範囲外の…」。`.kfp` の「250 ～ 450 ppi」の「～」が JavaScript の出力で化けたものと推定する |
| 必須 | 28 | 23 件が `Essentials.kfp` にある。4 件は Codex の試行で作られたもの、1 件は `.kfp` に同じ名前が無い |
| プリプレス、カラーおよび透明度 | 46 | 45 件が `Prepress.kfp` にある。1 件は `.kfp` に同じ名前が無い |
| PDF 規格 | 51 | 49 件が `Standards.kfp` か `Standards0.kfp` にある。2 件は `.kfp` に同じ名前が無い |
| Codex の試行で作られた 3 個 | 1、0、1 | どれも `.kfp` に無い |

名前の一致から、組み込みの 4 個のライブラリは `Acro2015`、`Essentials`、`Prepress`、`Standards` の各 `.kfp` を元にすると推定する。
名前が一致しただけなので、そのファイルから読み込まれたことまでは示せない。
`Standards0.kfp` の PDF/A-4、PDF/X-6、PDF/VT-3 の確認のプロファイル 7 件と名前の無い 1 件はどのライブラリにも出ず、変換のプロファイル 3 件は「PDF 規格」に出た。
`Actions.kfp` の 3 件 (PDF/A-1b への変換、sRGB への変換、欠落しているフォントの埋め込み) と同じ名前のプロファイルは「Acrobat Pro DC 2015 プロファイル」に出たが、同じ名前が `Acro2015.kfp` にもあり、どちらが元かは決まらない。
同じ名前のプロファイルは複数の `.kfp` にあり、`.kfp` を越えて写されている。
Codex の試行で作られたものを除くと、`.kfp` に同じ名前の無いプロファイルは「必須」に 1 件、「プリプレス、カラーおよび透明度」に 1 件、「PDF 規格」に 2 件の計 4 件ある。
このほかに、文字の化けと推定した「Acrobat Pro DC 2015 プロファイル」の 1 件がある。
4 件の出どころは未確認である。

`.kfp` のプロファイルの群ごとの件数は次のとおりである (1 件が複数の群に属しうる)。

| 群 | `Acro2015` | `Essentials` | `Prepress` | `Standards` | `Standards0` | `Actions` |
| --- | ---: | ---: | ---: | ---: | ---: | ---: |
| PDF 解析 | 21 | 5 | 8 | | | |
| PDF フィックスアップ | 24 | 5 | 5 | | | |
| プリプレス | 25 | 1 | 15 | | | |
| デジタルプリンティングおよびオンラインパブリッシング | 4 | 2 | 3 | | | |
| 色を置換 | 17 | | 2 | | | |
| PDF レイヤーを作成 | 5 | | | | | |
| PDF バージョン互換性 | 5 | | | | | |
| PDF/X | 19 | 8 | 9 | 19 | 3 | |
| PDF/A | 20 | 2 | | 20 | 3 | |
| PDF/E | 3 | | | 2 | | |
| PDF/UA | | 1 | | 2 | | |
| PDF/VT | 2 | | | 2 | 1 | |
| `G18_PDFXandPDFA` (訳なし) | | | | 4 | 4 | |
| PDF | | | | 1 | | |
| 処理手順 | | | | 1 | | |
| パッケージ | | | 3 | | | |
| プリフライト証明書 | 1 | | 1 | | | |
| 取り込まれたプロファイル | | | | | | 3 |

`.kfp` の 281 件のうち、`edit="1"` は `Essentials.kfp` の 1 件だけで、ほかは編集できない組み込みのプロファイルだった。
プロファイルの日本語の名前には誤訳がある。
「関連する印刷縦横比を一覧表示」の英語の名前は「List relevant printing aspects」で、中身はフォントの埋め込みなどを含む印刷上の注意点の一覧だった (J の `r2-f02.txt` で、このプロファイルは「フォントが埋め込まれていない」を報告した)。

利用者が作ったライブラリとプロファイルの保存先は見つからなかった。
`~/Library/Application Support/Adobe/Acrobat` の下と Acrobat の設定の plist を、ライブラリの名前とプロファイルの名前の文字列で探したが、平文では現れなかった。
B には `CPreflightPrefs` と、バイナリのリポジトリを開けないときの文言があるので、独自のバイナリの形式で保存していると推定する。
アクションウィザードの手順は `~/Library/Application Support/Adobe/Acrobat/DC/Sequences/*.sequ` に置かれていた。

## チェックとその重大度

チェックは、条件を組み合わせて、該当するオブジェクトかプロパティを報告する定義である (C:「操作と判定の読み方」)。
チェックの重大度は、プロファイルの `ruleset/rule` の `check_severity` 属性で、プロファイルごとに決まる。

| 項目 | 事実 | 出典 |
| --- | --- | --- |
| 重大度の値 | `.kfp` と `Wizard.kfr` の参照で 3 が 9,867 回、2 が 1,508 回、1 が 210 回 | K |
| 値と名前の対応 | 3 はエラー、2 は警告。Codex が重大度だけを変えて書き出した `codex-exports/18-digest-control-warning.kfp` は 2、`codex-exports/18-digest-control-error.kfp` は 3 だった。JavaScript の実行でも、参照の重大度が 2 のチェックは `severity="Warning"`、3 のチェックは `severity="Error"` で報告された | C (書き出しファイル)、J |
| 1 の名前 | 情報。「デジタルプリンティング (カラー)」は Courier のチェック (`Re7d20d9b…`) を重大度 1 で参照し、`r2-f02.txt` でこのチェックは `severity="Info"` で報告された。編集画面の文言「エラー」「警告」「情報のみ」(`DLG_RULEEDIT`) と、P (400 頁) の重大度の段 (実行しない、情報、警告、エラー) とも合う。ただし、ライブラリのこのプロファイルが `Acro2015.kfp` の同じ名前の定義と同じであることは、名前の一致からの推定である | J、D、P |
| `check_timing` | すべて 2 (11,585 回)。B に同じ名前の文字列はあるが、ほかの値は定義ファイルに無く、意味は未確認 | K、B |
| `report_no_match` | すべて空の要素 (2,856 回)。B に同じ名前がある。名前からは、該当しなかったことを報告する設定と読めるが、未確認 | K、B |
| チェックの編集画面の項目 | 適用先、ボックスの外のオブジェクトを無視、チェック結果を反転、いずれかの条件が一致すれば実行、チェックに適合した場合のレポート、チェックのリストで非表示、処理手順のオブジェクトの扱い (後述の「処理手順」の節)、ページの倍率の扱い、コメントと説明 | D (`DLG_RULEEDIT`) |
| 重大度ごとの意味の文 | エラーは「エラーとしてレポート」、警告は「最終的な判断はユーザーに任されます」、情報は「単に情報としてレポート」 | D (`DLG_RULEEDIT`) |

`condition_logic` は、`.kfp` の 10 件と `Wizard.kfr` の 5 件だけが 1 だった。
P (415 頁) によれば、チェックは既定ではすべての条件が合うときに該当し、「Fire if any condition is met」を選ぶとどれかの条件で該当する。
1 のチェックは、どれも条件の並びが「A か B」と読める名前を持つ (例「キャリブレーションされていない CMYK または Gray を使用するオブジェクトを一覧表示」「テキストが指定したサイズまたはラインアートより小さい」)。
これと辞書の文言「いずれかの条件が一致すれば実行」から、1 はどれかの条件で該当する設定と判断した。
1 のチェックを fixture で動かして確かめてはいない。

編集画面の「チェック結果を反転」に当たる属性は、出荷の定義ファイルのどこにも無かった。
既定の値のときは属性を書かないのか、別の名前の属性なのかは未確認である。
1 回目と 2 回目は、編集画面の「PS」を PostScript と読み、これに当たる属性も無いと書いたが、誤りだった。
「PS」は処理手順 (Processing Steps) の略で、チェックの `proc_steps_options` 要素に当たると読める (後述の「処理手順」の節)。

### 解析の範囲 (`analysis`)

`flags` の `analysis` はビットの和で、チェックをどこに当てるかを表す。
辞書の `DLG_RULEEDIT` の適用先の文言の並びと、各値を持つチェックの条件の群を照らして、次のように解いた。

| ビット | 適用先 |
| ---: | --- |
| 1 | ページコンテンツ |
| 2 | 注釈の表示 |
| 4 | フォームフィールドの表示 |
| 8 | ソフトマスク |
| 16 | 現在のファイル |
| 32 | 埋め込みファイル |

`.kfp` で多い値は 17 (ページコンテンツと現在のファイル) の 724 件、23 (それに注釈とフォームフィールド) の 258 件、31 (さらにソフトマスク) の 60 件だった。
16 と 32 は同じ値に現れなかった。
`Wizard.kfr` の規格の確認では、同じチェックが 16 を持つ版 (`PRCWzXComp_`) と 32 を持つ版 (`PRCWzXCompEmb_`) の二つがあり、32 は埋め込みファイルの PDF/A の確認に使われていた。
文書の単位のプロパティだけを使うチェックは、16 だけを持つ。
この対応は値と文言と群の相関からの推定で、ビットを変えて fixture で動かしてはいない。

### 処理手順 (`proc_steps_options`)

処理手順 (Processing Steps) は ISO 19593-1 の規格で、ページの上の刷る絵柄ではないオブジェクト (寸法線、白版、ニスなど) を、レイヤーのメタデータで印づける仕組みである。
これは辞書 D の `OPTIONALCONT_ProcStepsPresent_short` などの説明文を要約したもので、規格の本文は読んでいない。
説明文の一つ (`OPTIONALCONT_ProcStepsDoesNotHaveTypeEntry_short`) は規格の番号を「ISO 19539-1」と書くが、ほかの説明文はどれも 19593 なので、19539 は書き誤りと読める。

チェックの編集画面には、処理手順のオブジェクトをどう扱うかの選択がある (D の `DLG_RULEEDIT_PSObjects*`)。
英語の名前は「Processing Steps objects (PS)」で、日本語の名前は「ステップオブジェクトを処理中 (PS)」と訳されている。
選択肢は、すべて (PS および PS 以外)、PS を除外、PS を除外 (PS White および PS Varnish を除く)、PS のみ、の 4 つである。

この選択に当たると読めるのが、チェックとフィックスアップの `proc_steps_options` 要素である。
`.kfp` では、この要素は `Prepress.kfp`、`Prepress0.kfp`、`Standards.kfp`、`Standards0.kfp` にだけ 628 回現れ、`Acro2015.kfp`、`Essentials.kfp`、`Actions.kfp` には無かった。
628 回の内訳は、チェックの 382 回がすべて `0`、フィックスアップの 246 回のうち 244 回が空で 2 回が `0` である。
`Wizard.kfr` では、チェックの 1,760 件がすべて `0`、フィックスアップは `0` が 185 件、空が 16 件だった。
`checks.tsv` と `fixups.tsv` の `proc_steps_options` の列は、要素が無いときと空のときを区別せず、どちらも空にしている。
値が `0` だけなので、`0` が既定の「すべて」に当たると推定するが、4 つの選択肢と値の対応は未確認である。

処理手順を判定するプロパティは 9 個で、`OPTIONALCONT` の 8 個と `CONTSTM::HasProcessingSteps` である。
そのうち 6 個を `Standards.kfp` の 6 件のチェックが使い、そのチェックはプロファイル「処理手順のメタデータ情報の一覧表示」(群は「処理手順」) にまとまっていた。
使われていないのは、`OPTIONALCONT::ProcStepLayersMissingOnPage`、`OPTIONALCONT::ProcStepsDoesNotHaveTypeEntry`、`CONTSTM::HasProcessingSteps` の 3 個である。
`OPTIONALCONT::ProcessingSteps` の条件は、処理手順の種類を `Structural`、`Dimensions`、`Braille`、`Legend`、`Positions`、`White`、`Varnish` の一覧と比べる。
辞書には、オブジェクトを処理手順のレイヤーに置く、レイヤーに処理手順のメタデータを足す、名前を変えるフィックスアップの機能 (`FEATURE_PutObjPSteps*`、`FEATURE_AddPSteps*`、`FEATURE_ModifyPSteps*`) の文言もあるが、出荷の定義では使われていない。

### ボックスの外の無視 (`ignore_objects`)

`flags` の `ignore_objects` は、ページのボックスの外にあるオブジェクトを無視する設定である。
`.kfp` では 0 が 750 件、2 が 181 件、3 が 165 件だった。
2 と 3 の意味は、ボックスの内外を試す 2 つの fixture で確かめた (J の `r3-ign.txt` と `r4-ign2.txt`)。
2 は仕上がりのボックスの外にあるオブジェクトを、3 は裁ち落としのボックスの外にあるオブジェクトを無視する。
ボックスをまたぐオブジェクトは、2 でも 3 でも無視されなかった。

1 つ目の fixture `ign.pdf` (`js-reports/ign.pdf`) は、2 回目に作った 5 ページの PDF で、メディアボックスが 400 pt 四方、裁ち落としのボックスが 20 pt から 380 pt、仕上がりのボックスが 40 pt から 360 pt である。
各ページに 6 pt の Courier の文字と 0.5 pt の黒の線を一つずつ置き、置く位置をページごとに変えた。
1 ページ目は中央、2 ページ目は仕上がりと裁ち落としの間、3 ページ目は裁ち落としとメディアの間、4 ページ目は仕上がりの線 (x = 40) をまたぐ位置に置いた。
5 ページ目は 1 ページ目と同じ物に加えて、裁ち落としの線の 0.2 pt 外 (x = 380.2) に線をもう一本足した。
4 ページ目の物は x = 30 から 60 にあり、裁ち落としの線 (x = 20) はまたがない。
「新聞広告 (GWG 2012)」のプロファイルで動かすと、次の結果になった。

| チェック | `ignore_objects` | 該当したページ |
| --- | ---: | --- |
| 仕上がりサイズ内の Courier | 2 | 1、4、5 |
| 黒の線 (100% グレー) の幅が 2 pt 未満である | 3 | 1、2、4、5 |

この結果は、2 が仕上がりの外の物を無視し、仕上がりをまたぐ物を無視しないことを示す。
一方、3 について、裁ち落としをまたぐ物を無視しないことは、この fixture では示せていなかった (2 回目の版はそう書いていたが、またぐ物を置いていなかった)。

そこで 3 回目に、2 つ目の fixture `ign2.pdf` (`js-reports/ign2.pdf`) を作った。
ボックスは `ign.pdf` と同じで、10 ページのそれぞれに右の端の近くの物を置いた。
同じプロファイルで動かした結果は次のとおりである (`r4-ign2.txt`)。

| ページ | 置いた物 | 試したチェックと `ignore_objects` | 該当 |
| ---: | --- | --- | --- |
| 1 | 黒の線 (0.5 pt)、x = 370 から 390。裁ち落とし (x = 380) をまたぐ | 黒の線 (100% グレー)、3 | した |
| 2 | RGB の塗りの矩形、x = 370 から 390。裁ち落としをまたぐ | DeviceRGB で定義、3 | した |
| 3 | RGB の 10 pt の Helvetica の文字、x = 372 から。裁ち落としをまたぐ | DeviceRGB で定義、3 | した |
| 4 | レジストレーションの塗り、x = 350 から 370。仕上がり (x = 360) をまたぐ | レジストレーションカラーが仕上がりサイズの内側、2 | した |
| 5 | レジストレーションの塗り、x = 365 から 375。仕上がりと裁ち落としの間 | 同上、2 | しない |
| 6 | 線、RGB の塗り、RGB の文字、レジストレーションの塗りを、すべて x = 410 から 430 (メディアの外) に置く | 上のすべて | しない |
| 7 | 線と RGB の塗りを x = 390 から 410 に置く。メディアの線 (x = 400) をまたぐが、裁ち落としの外 | 黒の線、DeviceRGB、3 | しない |
| 8 | 6 ページ目と同じ 4 つを中央に置く (対照) | 上のすべて | した |
| 9 | 1 pt の線、中心が x = 380.3。中心は裁ち落としの外で、線幅を含めると 0.2 pt 内に入る | 黒の線、3 | した |
| 10 | RGB の塗り、x = 380 から 390。裁ち落としの線に外から接する | DeviceRGB、3 | しない |

1 から 3 ページ目から、3 は裁ち落としをまたぐ線、塗り、文字を無視しないと分かる。
4 と 5 ページ目は、塗りでも 2 が仕上がりの外だけを無視することを示す。
10 ページ目から、ボックスの線に外から接するだけの物は外に数えると分かる。

内外の判定に線幅を含めるかは、2 つの fixture で結果が分かれた。
`ign.pdf` の 5 ページ目の線は、中心が裁ち落としの線から 0.2 pt 外にあり、0.5 pt の線幅を含めると 0.05 pt 内に入るが、数えられなかった。
`ign2.pdf` の 9 ページ目の線は、中心が 0.3 pt 外にあり、1 pt の線幅を含めると 0.2 pt 内に入って、数えられた。
中心の線だけで判定するなら 9 ページ目も外になるので、線幅は判定に入ると読める。
0.05 pt が数えられなかったのは、判定に許容差があるためと推定するが、その幅は未確認である。

同じ実行で「テキストレンダリングモードが 3 以外だが、フォントが埋め込まれていない」も、3 ページ目と 8 ページ目の文字を報告し、6 ページ目のメディアの外の文字を報告しなかった。
このチェックは組み込みチェックの PDF/X-4 の確認が展開したもの (`Wizard.kfr` の `R10dc7451…`) で、`ignore_objects` は 3 なので、上の結果と合う。
`ignore_objects` が 0 のチェックがメディアの外の物を報告するかは、試していないので未確認である。

組み込みチェック「空のページがある」(`PAGE::PageIsEmptyInsideTrimBox_Blee`) は、裁ち落としの中に物の無いページを報告すると読める。
`ign.pdf` を 1 ページずつの PDF に分けて動かすと、3 ページ目 (裁ち落としの外にだけ物がある) だけが報告された (`r4-ignpages.txt`)。
`ign2.pdf` では 3 件が報告され、裁ち落としの中に物の無いページ (6、7、10) の数と合った。
レポートにページの番号が無いので、`ign2.pdf` の 3 件がどのページかは数の一致からの推定である。
プロパティの名前は仕上がりのボックスを含むが、2 ページ目 (仕上がりの外で裁ち落としの中に物がある) は報告されなかったので、空かどうかは裁ち落としのボックスで判定していると読める。
ただし、このプロファイルの組み込みチェックは差し込み口 `IgnoreOutsideBoxes` を持つので、どのボックスで判定するかがこの差し込み口で変わるかは未確認である。
編集画面の文言にはアート、トリミング、メディアの各ボックスと表示領域もあるが、それらに当たる値は定義ファイルに無く、未確認である。

### 組み込みチェック

組み込みチェックは、プロファイルの `wizard/check` に名前とオプションだけで書くチェックで、33 種類あった。
一覧は `builtin-checks.tsv` にある。

| 種類 | 名前の例 | 数 |
| --- | --- | ---: |
| 文書 (`PRCWzDocu_`) | 構文の問題、破損、暗号化、必要な Acrobat の版 | 4 |
| ページ (`PRCWzPage_`) | ページ数、空のページ、寸法か向きの不一致 | 3 |
| 色 (`PRCWzColr_`) | RGB、デバイスに依存しない色、特色の数、特色名の不一致、CMY 版の画像 | 5 |
| フォント (`PRCWzFont_`) | 埋め込み、非埋め込み、OpenType、CID (TrueType)、CID (Type 1) | 5 |
| 画像 (`PRCWzImag_`) | 非圧縮、ビットマップとカラー画像の解像度の上限と下限 | 5 |
| 描画 (`PRCWzRend_`) | トランスファー曲線、ハーフトーン、PostScript、線の太さ、透明 | 5 |
| 規格 (`PRCWzXComp_`、`PRCWzXCompEmb_`) | PDF/X、PDF/A、PDF/E、PDF/UA、PDF/VT への準拠。`Emb` は埋め込みファイルの PDF/A | 6 |

組み込みチェックの `check_severity` は 0、1、2 の 3 値で、ふつうのチェックとは値の向きが逆だった。
JavaScript の実行で、次のとおり確かめた。

| プロファイルとfixture | 組み込みチェックと重大度の値 | 結果 |
| --- | --- | --- |
| 「埋め込まれていないフォントを使用しているテキストを一覧表示」、Codex のfixture [02](2026-12-14-fixture-pdfs.md "acrobat-preflight-fixtures/02-unembedded-fonts.pdf") の複製 | 非埋め込みのフォント、2 | 情報 2 件 (`severity="Info"`) |
| 「新聞広告 (GWG 2012)」、Codex のfixture [10](2026-12-14-fixture-pdfs.md "acrobat-preflight-fixtures/10-mixed-and-blank-pages.pdf") の複製 | 空のページ、0。ページ数が 1 より大きい、0 | エラー |
| 「関連する印刷縦横比を一覧表示」、fixture 02 の複製 (`r2-f02.txt`) | 非埋め込みのフォント、1 | 警告 2 件 (`severity="Warning"`) |
| 「デジタルプリンティング (カラー)」、fixture 10 の複製 (`r2-f10.txt`) | ページのサイズか向きの不一致、1。空のページ、2 | 前者が警告、後者が情報 |

よって組み込みチェックでは、0 がエラー、1 が警告、2 が情報である。
2 回目の版は 1 を実行していないと書いたが、2 回目の出力 (`r2-f02.txt`、`r2-f10.txt`) に 1 の組み込みチェックの結果がすでにあり、どちらも警告だった。
ただし、表の組み込みチェックと重大度の値は `Acro2015.kfp` の同じ名前のプロファイルの定義から読んだもので、ライブラリのプロファイルが同じ定義であることは名前の一致からの推定である。

`Wizard.kfr` の 78 のプロファイルのうち 35 は組み込みチェックと同じ名前を持ち、33 種の組み込みチェックのどれかに当たる (`wizard-builtin-map.tsv`)。
35 と 33 の差は、必要な Acrobat の版と PDF/X の確認がそれぞれ 2 個あるためである。
残りの 43 は、組み込みチェックの補助の版 (18) と、ふつうのプロファイル (25) だった。
組み込みチェックに当たるプロファイルのチェックは、値の所に仮の値 (99、999、1 など) を持つ雛形である。
プロファイルの `wizard/check/data` の差し込み口 (`PixelsPerInch`、`Points`、`Number` と `Operator`、`SpotColorSepsOnPage`、`IgnoreOutsideBoxes`、`As`、`AcroVers` と、規格の版の印) が、この仮の値を置き換えると読める。
置き換えの仕組みは B の文字列と値の対応からの推定で、置き換えた後の定義は取り出していない。

規格の組み込みチェックが選べる版は次のとおりである (K の `data` の `name`)。

| 規格 | 版 |
| --- | --- |
| PDF/X | `PDFX1A2001`、`PDFX1A2003`、`PDFX32002`、`PDFX32003`、`PDFX4`、`PDFX4p`、`PDFX5g`、`PDFX5n`、`PDFX5pg`、`PDFX6`、`PDFX6n`、`PDFX6p` |
| PDF/A | `PDFA1a2005`、`PDFA1b2005`、`PDFA2a`、`PDFA2b`、`PDFA2u`、`PDFA3a`、`PDFA3b`、`PDFA3u`、`PDFA3ZFeRD`、`PDFA4`、`PDFA4e`、`PDFA4f` |
| PDF/E | `PDFE12008` |
| PDF/UA | `PDFUA1`、`PDFUA2` |
| PDF/VT | `PDFVT1`、`PDFVT2`、`PDFVT3` |

規格の確認の組み込みチェックは、`Wizard.kfr` の `PRCWzXComp_` のプロファイルで、規格の版ごとに一つの `ruleset` に展開される。
その規格ごとのチェックの一覧を `standards-rules.tsv` (4,520 行) に置いた。
この表の `standard` の列は規格の版ではなく、ルールセットの名前からプロファイルの名前と `_` を除いた残りである。
規格の版ごとのルールセット (`PRCWzXComp_PDFDocumentA_PDFA2b` など) では、残りが版の名前 (`PDFA2b`) になる。
ただし、残りの綴りは前の表の版の名前と違うものがあり (`PDFA1a_2005` と `PDFA1a2005`、`PDFE_2008` と `PDFE12008` など)、`PDFA3ZFeRD2` のように前の表に無い値もある。
一方、版ごとでないルールセットでは版の名前にならない。
`PRCWzXComp_PDFDocument` の既定のルールセット (`SSS_RULESET_DEF_NAME`) の 139 行はプロファイルの名前のまま、`PRCWzXComp_PDFDocument_Ref` の 7 行は `Ref` になった。
ほかに `PRCWzXComp_PDFXOutputCondition` と `PRCWzXComp_PDFDocumentRGB` が 1 行ずつある。
この 4 種類の 148 行が、どの版の確認で使われるかは未確認である。
規格ごとのチェックの数は、例として PDF/A-3a が 253、PDF/A-2a が 242、PDF/X-5pg が 196、PDF/X-4 が 171、PDF/UA-1 が 82、PDF/VT-3 が 26 である。
`PDFUA2` は選べるが、対応する `ruleset` は見つからなかった。
規格のチェックの多くは `metalist` に `PapID` (`035_implementation_limit`、`030_file_corrupt` など) を持ち、`standards-rules.tsv` の `papid_category` の列に入れた。
`PapID` は規格の検証の結果を分類する callas の印と読めるが、値の一覧の定義は見つかっていない。

## 条件とプロパティ

条件は、プロパティ、演算子、値の三つ組である (K の `condition/atom` の `group`、`token`、`operator`、`data`)。
プロパティは 36 の群に分かれ、名前はバイナリ B に `群::名前` の文字列として現れる。
下の表の分類は群の既定で、使われた 821 個のプロパティは一つずつ分類し直した (`token-golem-map.tsv`)。

| 群 | 表示名 (D) | B のプロパティ数 | `.kfp` の条件で使われたプロパティの数 | 群の既定の分類 |
| --- | --- | ---: | ---: | --- |
| `ACROFORM` | フォームフィールド | 49 | 5 | `pdf` |
| `ANNOT` | 注釈 | 56 | 10 | `both` |
| `BARCODE` | バーコード / マトリックスコード | 17 | 0 | `pdf` |
| `CERTIFY` | プリフライト証明書 | 13 | 7 | `pdf` |
| `CONTSTM` | ページ記述 | 70 | 22 | `both` |
| `CSCOLOR` | カラー | 91 | 37 | `source` |
| `CSFONT` | フォント | 108 | 31 | `both` |
| `CSGST_F` | 塗りのグラフィック状態プロパティ | 14 | 5 | `source` |
| `CSGST_G` | 全般のグラフィック状態プロパティ | 51 | 19 | `source` |
| `CSGST_S` | 線のグラフィック状態プロパティ | 32 | 7 | `source` |
| `CSHALFTONE` | ハーフトーン | 24 | 5 | `pdf` |
| `CSICC` | ICC カラースペース | 44 | 2 | `both` |
| `CSIMAGE` | 画像 | 80 | 15 | `both` |
| `CSTEXT` | テキスト | 41 | 11 | `source` |
| `DOC` | 文書 | 249 | 34 | `pdf` |
| `DOCINFO` | 文書情報 | 38 | 10 | `both` |
| `DOCXMP` | 文書メタデータ | 103 | 0 | `both` |
| `DVACSTRM` | PDF コンテンツストリームのエラー | 17 | 17 | `pdf` |
| `DVAEFF` | PDF コンテンツストリームの効率 | 19 | 0 | `pdf` |
| `DVASTRUCT` | 構造化 PDF のエラー | 17 | 17 | `pdf` |
| `DVASYNTAX` | PDF シンタックスのエラー | 20 | 20 | `pdf` |
| `OBJXMP` | オブジェクトメタデータ | 72 | 0 | `pdf` |
| `OPI` | OPI | 40 | 0 | `pdf` |
| `OPTIONALCONT` | レイヤー | 54 | 9 | `pdf` |
| `OUTINTENTS` | PDF/X の出力インテント | 62 | 16 | `both` |
| `OUTINTENTS_ICC` | PDF/X の出力インテント (ICC プロファイルプロパティ) | 33 | 4 | `both` |
| `OUTINTENTSA` | PDF/A の出力インテント | 20 | 2 | `both` |
| `OUTINTENTSA_ICC` | PDF/A の出力インテント (ICC プロファイルプロパティ) | 32 | 1 | `both` |
| `OUTINTENTSE` | PDF/E の出力インテント | 19 | 1 | `both` |
| `OUTINTENTSE_ICC` | PDF/E の出力インテント (ICC プロファイルプロパティ) | 32 | 0 | `both` |
| `PAGE` | ページ | 199 | 26 | `both` |
| `PDFVT` | PDF/VT | 58 | 1 | `pdf` |
| `POSTSCRIPT` | 埋め込み PostScript | 3 | 3 | `pdf` |
| `SIFTER` | (訳なし) | 1 | 0 | `pdf` |
| `SIGNATURES` | 署名 | 20 | 1 | `pdf` |
| `STRUCTPDF` | 構造化 PDF | 82 | 0 | `both` |

B のプロパティは 1,880 個で、定義ファイルの条件がどれかを使うのは 821 個 (`.kfp` だけでは 338 個) だった。
B にはこのほかに `LAB::L`、`RGB::Red` など `Group::` を持たない名前が 4 個あり、プロパティの群ではないので一覧から除いた。
B の 1,880 個がすべて条件の編集画面に出るかは未確認である。
1,880 個の分類は、`pdf` が 892、`both` が 655、`source` が 331、`meta` が 2 になった。

辞書 D には、プロパティの群の名前で始まるのに `properties.tsv` に無いキーが 81 個あった (`dictionary-only-property-keys.tsv`)。
そのうち 4 個は、キーの名前の末尾に空白が入っただけの綴りの違いで、同じ名前のプロパティが `properties.tsv` にある (`same_property_in_properties_tsv` の列)。
残りの 77 個は、B に `群::名前` の形では現れず、`群_名前` のキーと名前だけが現れた。
内訳は、ICC プロファイルのタグ (`CSICC::icSigAToB0Tag` など) が 34 個、内容ストリームの効率 (`PAGE::EfficiOfColorOperators` など) が 17 個、ファイルの大きさの単位違い (`DOC::FilesizeKB` など) が 4 個、仕上がりからの距離の単位違い (`CONTSTM::SmallestDistOutTBoxBorder_mm` など) が 3 個、そのほかが 19 個である。
条件で選べるプロパティではなく、結果の詳細に出す項目の名前と推定するが、未確認である。
Codex の XML レポートと照らすことも試みたが、Codex の記録には XML の本文が残っておらず、照らせなかった。
Codex の記録 (C の「ページラベルを持つ PDF の範囲指定」) は XML レポートにページラベルが出たと書いており、77 個の一つ `PAGE::PageLabel` (ページラベル) が詳細の項目であることと矛盾しない。

### PDF の構文の検査 (DVA)

`DVACSTRM`、`DVAEFF`、`DVASTRUCT`、`DVASYNTAX` の 4 群、73 個のプロパティは、Acrobat 本体の DVA プラグインと同じ検査を表すと推定する。
DVA プラグインは `/Applications/Adobe Acrobat DC/Adobe Acrobat.app/Contents/Plugins/DVA.acroplugin` にあり、識別子は `com.adobe.AcrobatPlugin.DVA`、版は 26.003.22110 である。
辞書の説明文 (`IDS_ABOUT_DESCRIPTION`) は、文書を解析して PDF の仕様に合うかを確かめるプラグインだと説明する。
プリフライトの B には、`HitDVAGenSyntaxError.cpp`、`HitDVAContentStreamError.cpp`、`HitDVAStructureAnalyse.cpp`、`HitDVAContentStreamEff.cpp` のソースのパスが文字列として現れ、4 群と 1 対 1 に対応する名前を持つ。
プリフライトが DVA プラグインを呼ぶのか、同じ検査を自分で持つのかは未確認である。

DVA プラグインの日本語の辞書 (`Contents/Resources/ja.lproj/Primary.zbin`、UTF-16LE の `"キー=値"` の 111 行) を [dva-messages.tsv](acrobat-preflight-fixtures/2026-12-07/dva-messages.tsv) にした。
各行に、キー、日本語の文言、種類、対応するプロパティ、対応の根拠を書いた。
111 行の種類は、誤りの文言が 62、効率の報告が 21、プラグインの説明が 14、内部の例外や形式の表の誤りが 9、処理中の状態の表示が 5 である。
対応は、キーの名前とプロパティの名前の一致で決め、英語の辞書 (`en.lproj`、プリフライトと同じ `ZString Binary Format`) の文言とプロパティの英語の表示名でも照らした。
73 個のうち 71 個に文言が対応した。
`DVASYNTAX::ErrorInFonts` はフォントの辞書とデータの誤りの 2 つの文言、`DVASYNTAX::ErrorsInICCProfiles` は ICC プロファイルの 10 の文言に、主題で対応させた。
`DVASYNTAX::ErrorsInImages` と `DVASYNTAX::ErrorsInXMPMetadata` に当たる文言は DVA の辞書に無かった。

DVA プラグインのバイナリには、`CompareDictToFormalRep`、`VerifyAtFormalRep`、`FormalRepOfOperator` などの関数の名前があり、辞書にも「PDF の形式表現」の誤りの文言 (`IDS_FORMALREP_ERROR`、`IDS_OBJDESC_MISSING`) がある。
このことから、DVA は PDF の辞書と演算子を、プログラムで読める型の表 (形式表現) と照らして検査すると読める。
その表がプリフライトの `Resources/PDF1_7FormalRep.pdf` と同じものかは未確認で、DVA プラグインの `Resources/` には言語の辞書のほかにファイルが無かった。

DVA のプロパティを条件に使うチェックは、`.kfp` に 162 件あり、`Acro2015.kfp`、`Essentials.kfp`、`Prepress.kfp` に 54 件ずつ同じものが入っている。
そのうち 108 件がプロファイルから参照される。
`Wizard.kfr` では、規格の確認の 2 件が `DVACSTRM::UnknownOperator` を使う。
`DVAEFF` の 19 個は、どの条件にも使われていない。

### 演算子

演算子は B に `OP::` で 42 個あり、辞書 D に表示名がある (`OP_<名前>_long`)。

| 種類 | 演算子 (表示名) |
| --- | --- |
| 真偽 | `is_true`、`is_not_true` (True、True でない)、`is_embedded`、`is_not_embedded` |
| 数の比較 | `equal`、`unequal`、`less`、`less_or_equal`、`greater`、`greater_or_equal`、`between`、`notbetween`、`is_multiple_of`、`is_not_multiple_of` |
| 複数の値の比較 | `highest_value_less`、`highest_value_less_or_equal`、`lowest_value_greater`、`lowest_value_greater_or_equal`、`at_least_one`、`all_is_different` |
| 寸法の比較 | `is_higher`、`is_lower`、`is_wider`、`is_narrower`、`is_higher_and_wider`、`is_higher_or_wider`、`is_lower_and_narrower`、`is_lower_or_narrower` |
| 文字列 | `begins`、`not_begins`、`ends`、`not_ends`、`contains`、`not_contains`、`is_include`、`not_is_include` |
| 一覧 | `is_contained_in`、`is_not_contained_in` |
| 正規表現 | `is_regex`、`is_not_regex`、`is_regex_search`、`is_not_regex_search` |

`.kfp` の条件で使われた回数は、`is_true` 470、`greater` 163、`is_not_true` 155、`less` 102、`less_or_equal` 70、`equal` 65、`greater_or_equal` 55、`unequal` 45 の順だった。

### 値の型

条件の値は `data` の子要素の型で、`.kfp` と `Wizard.kfr` の 2,329 件では次の 5 種類だった。

| 型 | 件数 | 中身 |
| --- | ---: | --- |
| `text` | 1,593 | `value`。真偽の演算子では空 |
| `num` | 555 | `value` と `tolerance` |
| `list` | 170 | `item` の並び (例: 圧縮フィルタの名前の一覧)。`cust_type` 属性で特殊な一覧を示す |
| `rect` | 9 | `width`、`height`、`tolerance`、`ignore`。単位付きの文字列 (例: `0pt`) |
| `numunit` | 2 | `value`、`tolerance`、`unit` (例: `mm`) |

`list` の `cust_type` は 4 種類で、どれも決まったプロパティと組で現れた。
1 は `PAGE::EffectiveInkCoverage` (インキの総量、16 件)、5 は `PAGE::PageUsesSpecificPlates` (版の指定、9 件)、7 は `CONTSTM::SmallestDistFromTrimBox` (仕上がりからの距離、8 件)、3 は `PAGE::DetectVisualDifferences` (見た目の差、2 件) である。
これらの一覧は、ふつうの値の一覧ではなく、各プロパティに固有の引数の組と読める。

P (415 頁から 417 頁の「Property types」) は、プロパティの型ごとに選べる値と演算子を次のように挙げる。

| P の型 | 値と演算子 |
| --- | --- |
| Boolean | is true、is not true |
| File | equal to、unequal to と、ファイルの選択 |
| Not configurable | 設定の値が無く、真でないときに該当する |
| Number | 任意の値。equal to、unequal to、greater than、greater than or equal to、less than、less than or equal to、is a multiple of、is not a multiple of と、許容値 |
| Text | 任意の値。begins with、does not begin with、ends with、does not end with、contains、does not contain、equal to、unequal to、is contained in、is not contained in、is contained in list、is not contained in list |
| Text Extended | 任意の値。all are unequal、at least one is equal、contains、does not contain、equal to、unequal to、is contained in、is not contained in |
| Text List | is contained in list、is not contained in list |
| Rect | 幅と高さの 2 値か、仕上がり、メディア、トリミング、裁ち落とし、アートの各ボックス。equal to、unequal to、higher、lower、wider、narrower、higher and wider、higher or wider、lower and narrower、lower or narrower と、許容値、向きの無視、単位 (cm、mm、inch、pt、pica) |

この型は、定義ファイルの `data` の型と次のように対応して見える。
`text` は Boolean と Text の系統、`num` は Number、`list` は Text List、`rect` は Rect に当たる。
この対応は名前と中身の一致からの推測で、P に XML との対応の記述は無い。
P の型の表には、B の `between`、`notbetween`、`is_regex` などの演算子が無い。

P の 418 頁から 569 頁には、群ごとにプロパティの名前と型の一覧がある。
英語の表示名で照らすと、1,880 個のうち 1,175 個に P の型が付いた (`properties.tsv` の `callas_type`)。
定義ファイルで使われていない 1,059 個のうち、P の型が付いたのは 678 個で、Boolean が 276、Number が 187、Text が 166、Not configurable が 32、Number と Rect の両方が 12、Number と Text の両方が 4、File が 1 だった。
残りの 381 個は P と名前が一致せず、型は未確認である。
2015 年より後に足されたか、名前が変わったと推定する。
型が分かれば、使える演算子は上の P の表で決まる。

### 単位と許容差

`num` の `tolerance` が 0 でない条件は、`.kfp` の 2 件だけで、どちらもプロファイルから参照されないチェックの中にあった。
一つは解像度の 300 で許容差 10、もう一つは縦横比の 0.707 で許容差 0.002 である。
参照されないチェックは JavaScript で読み込んで動かせない (`importProfile` が使えない) ので、許容差の働き方は fixture で確かめられなかった。
編集画面の文言は「プラスマイナス」で、Codex は矩形の許容差 2 pt が絶対値で、境界を含むことを確かめている (C の「総インキ量、線幅、文字サイズ、寸法、空白の単独チェック」)。
このことから、数の許容差も値の前後の絶対値の幅と推定するが、未確認である。

`rect` の `ignore` は「向きを無視」の設定である (D の `DLG_CONEDITPART`、P の 417 頁)。
1 のとき、幅と高さを入れ替えた寸法も一致とみなすと読める。

`flags` の `user_units` は、編集画面の「ページの倍率を考慮」(D の `DLG_RULEEDIT`) に当たる。
PDF の `UserUnit` による拡大を寸法の比較に含めるかの設定と読める。
条件では 2,329 件すべてが 1 で、フィックスアップでは 0 と 1 の両方がある。
`numunit` の `unit` は出荷の定義では `mm` だけで、`rect` の値は `0pt`、`297mm` のように単位を値の文字列に含む。

### 出力インテントの範囲

チェックの `outpuintent_scope` 要素は、`.kfp` では 0 だけで、`Wizard.kfr` では 0 のほかに 2 が 88 件、1 が 2 件あった。
2 と 1 は、出力インテントの群 (`OUTINTENTS`、`OUTINTENTSA_ICC` など) を条件に持つ規格のチェックにだけ現れた。
編集画面には、出力インテントを文書、実効、ページのどれから取るかの文言がある (D)。
0、1、2 とこの三つの語の対応は未確認である。

### 変数

変数は、条件の値やフィックスアップの引数の一部を、実行のときに差し替えられるようにする仕組みである。
`.kfp` には 86 個の変数の定義があり、`Acro2015.kfp` に 45 個、`Prepress.kfp` に 41 個あった (`variables.tsv`)。
1 回目に数えた `variable` 要素 192 個は、この 86 個の定義と、106 個の参照を合わせた数である。

変数の参照には 2 つの形がある。
一つは、チェック、条件、フィックスアップが `variables/variable` に、`var_idx` 属性と変数の `id1` を並べる形である。
もう一つは、値を持つ要素 (`value`、`fparam`、`item`、`width`、`height`) が `var_idx`、`var_pos`、`var_len` の属性を持つ形である。
`var_idx` は前者の並びの番号を指し、`var_pos` と `var_len` は値の文字列のどこを変数で置き換えるかを示す。
たとえば値 `1.5mm` に `var_pos="0" var_len="3"` が付くと、先頭の `1.5` が変数の値に置き換わる。
プロファイルの `ruleset` の参照に `var_usage="1"` と `var_idx_onoff` が付くと、チェックの有効と無効を変数で切り替える。
`fixupset` の参照も同じ属性でフィックスアップを切り替える。

変数の定義は、名前 (`varkey`)、既定値 (`varvalue`)、選択肢 (`varlistvalues`) と、型の属性 `varval_type` を持つ。
`varval_type` は 0 が 32 個、2 が 54 個で、0 の 32 個はすべて作成の日時を持っていた。
編集画面の型は、文字列、整数、小数、真偽、一覧、ポップアップ、範囲、スクリプトの 8 種類である (D の `DLG_VAREDIT`)。
0 と 2 がどの型に当たるかは未確認である。
B にはこのほかに `varscript` と `var_idx_sev` の語があり、変数をスクリプトで決める仕組みと、重大度を変数で決める仕組みがあると読めるが、出荷の定義では使われていない。

## フィックスアップ

フィックスアップは PDF を書き換える定義で、一つ以上の機能 (`ffeat`) と引数 (`fparam`) の組 (`fcfg`) を持つ (K)。
`.kfp` と `Wizard.kfr` で使われた機能は 206 種類で、一覧は `fixup-features.tsv` にある。
引数には名前が無く、並びの位置で意味が決まる。
各位置の意味は、辞書の `FEATURE_<機能><項目>_long` の画面の項目の名前から推定するしかない。

| 種類 | 機能の例 (K の名前) |
| --- | --- |
| 色 | `CCSettings`、`CCDestination`、`QuickColorConversion`、`MapColors`、`MapSpotColors`、`NormalizeSpotColorNames`、`MergeSpotColorNames`、`ConvertRegistrationColorToBlack`、`OverprintBlack`、`KnockoutWhite`、`SetOverprintAndKnockout`、`AdjustDotGain`、`ReplaceICCBasedWithDevice`、`SetTransparencyBlendCS` |
| 出力インテント | `EmbeddOutputIntent`、`ManageColorAndModifyOI`、`OISetICCProfile`、`OIRemoveICCProfile`、`RemoveOutputIntent` |
| フォント | `EmbedFonts`、`SubsetEmbeddedFonts`、`ConvertFontsToOutlines`、`ConvertSimpleFontsToCIDFonts`、`ConvertTrueTypeToCFF`、`FixGlyphWidthInfo`、`FixCIDSet`、`FixCIDToGIDMap`、`RemoveNotdef`、`AddMissingSpaceGlyphs`、`MakeFontNameUnique` |
| 画像 | `DsRcmpClrImgs`、`DsRcmpGscImgs`、`DsRcmpMchImgs` (ダウンサンプルと再圧縮)、`ReduceImageBitDepth`、`RecompressJ2KWihJPEG`、`RcmprssLZWTFlt`、`CropImg`、`DtctAndMrgImgFrgmnts`、`RemoveAlternateImages`、`ModifyInterpolateEntry` |
| 線と透明 | `IncreaseLineWidth`、`IncreaseXCompLineWidth`、`FlattenTransparency`、`RemoveUnnecessaryTransparencyGroups`、`ConvertSoftMaskToImageMask`、`CnvrtSmthLnsTCrvs` |
| ページとボックス | `SetPageBox`、`SetPageBoxEx`、`CorrectPageBoxes`、`SetPageBoxesBasedOnMarks`、`CreateBleed`、`GenerateBleed`、`CropPagesToBoundingBox`、`ScalePageContent`、`ScalePagesEx`、`RotatePages`、`FlipPages`、`InsertEmptyPage`、`RemoveEmptyPages`、`RemoveObjectsOutOfBox`、`AddMarks`、`RemovePrinterMarks`、`StampPage`、`SetUserUnit` |
| 規格と文書 | `PDFVersion`、`FixPDFXMetadataIssues`、`FixPDFAMetadataIssues`、`FixPDFA2MetadataIssues`、`FixPDFEMetadataIssues`、`RemovePDFXKeys`、`RemovePDFAKeys`、`RemovePDFEKeys`、`RemovePDFUAKeys`、`SetPDFUA_1Entry`、`TrappedKey`、`FixObjectValuesForPDFA`、`RepairFS` |
| メタデータ | `SetTitle`、`SetAuthor`、`SetSubject`、`SetKeywords`、`SetCreationDate`、`SetModificationDate`、`SetCustomProperty`、`SetXMPMetadata`、`RemoveXMP`、`UncompXMP` |
| 構造とアクセシビリティ | `MapStructureToPredefinedTypes`、`SetStructElemType`、`MarkNonStructAsArtifact`、`MarkHeadFootAsPagArtifact`、`CreateBookmarkFromHeading`、`MergeAdjacentHeadings`、`SetLanguage`、`SetDocLangFromTagging`、`SetTabOrderToDocStruct`、`RemoveAllTaggingInfo`、`DuplicateTextAsInvisible` |
| 削除 | `RemoveActions`、`RemoveJavaScript`、`RemoveEmbeddedFiles`、`RemoveEmbeddedPostScript`、`RemoveOPI`、`RemoveSignatures`、`RemoveJobTickets`、`RemoveLayer`、`RemoveObjects`、`DscrdDcmntStrctr`、`DscrdEmbdddThmbnls`、`DscrdPrvtDtOfOthrApps`、`RmvInvldLnks`、`RmvInvldBkmrks` |
| レイヤーと表示 | `PutObjectsOnLayer`、`SetLayer...` の 8 種、`SetInitialView...` の 3 種、`SetRenderingIntent`、`SetHalftoneDict`、`TransferCurves`、`SetFlatness`、`SetSmoothness` |
| フォームと注釈 | `Forms`、`Annotation`、`DscrdAllCmmntsFrmWdgts`、`DscrdFrmActns`、`CreateContentInLinkAnnot` |

`flags` の `scope` は 16 と 48 の 2 値だった。
`.kfp` では 16 が 591 件、48 が 3 件で、`Wizard.kfr` では 48 が 150 件、16 が 51 件だった。
チェックの `analysis` のビットに合わせると、16 は現在のファイル、48 は現在のファイルと埋め込みファイルに当てる設定と読める。
`Wizard.kfr` で 48 が多いのは、規格への変換で埋め込みファイルも直すためと読めるが、確かめてはいない。

40 件のフィックスアップは、`metalist` の `CALS_CLM_REFRULE_IDX` でチェックを指し、そのチェックが見つけたオブジェクトにだけ当たる (`fixups.tsv` の `restricted_to_checks`)。
40 件はどれも、機能の最初の引数 (適用するオブジェクトの絞り込み) に `PRCCUSTOMCHECK` を持つ。
これは編集画面の「このフィックスアップを適用」(`DLG_FIXUP`) の選択に当たると読める。
`reportFailed` 要素は 795 件すべてで空だった。
名前からは、フィックスアップの失敗を報告する設定と読めるが、未確認である。
フィックスアップの編集画面の文言は `DLG_FIXUP` (54 項目) と `DLG_FIXUPSPOTCOLOR` (14 項目) にある (D)。
個々のフィックスアップの効果を実機で試した範囲は C の「フィックスアップと解析条件の追加試験」にあり、それ以外の効果は未確認である。

## 規格への準拠の確認と変換

規格の確認と変換は、プリフライトの「規格」の画面 (`DLG_PSTANDARDS`) と、変換の設定を持つプロファイルで行う (D、K)。

| 項目 | 事実 | 出典 |
| --- | --- | --- |
| 変換できる規格 | PDF/X-1a、PDF/X-3、PDF/X-4、PDF/X-4p、PDF/X-6、PDF/X-6p、PDF/A-1a、PDF/A-1b、PDF/A-2a、PDF/A-2b、PDF/A-2u、PDF/A-3a、PDF/A-3b、PDF/A-3u、PDF/A-4、PDF/A-4e、PDF/A-4f、PDF/E-1 | D (`DLG_PSTANDARDS` の「… として保存」) |
| 変換のプロファイルが見つからない規格 (変換の機能が無いかは未確認) | PDF/X-5g、PDF/X-5n、PDF/X-5pg、PDF/X-6n、PDF/UA-1 (構文チェックのみ)、PDF/VT-1、PDF/VT-2、PDF/VT-3、ZUGFeRD | K (`Standards*.kfp` の「… への準拠を確認」) |
| PDF/UA の範囲 | 名前が「PDF/UA-1 への準拠を確認 (構文チェックのみ)」で、組み込みチェックは `PDFUA1` と `PDFUA2` を選べる。`PDFUA2` の規格ごとのチェックは `Wizard.kfr` に無い | K |
| 規格ごとのチェック | 規格の版ごとのチェックの一覧は `standards-rules.tsv` | K |
| 変換の手順 | 変換プロファイルと出力条件を選び、「フィックスアップを実行」を選べる。出力条件がプロファイルと違えば出力条件が優先されると画面に出る | D (`DLG_PSTANDARDS`) |
| PDF/X の変換のオプション | デバイスに依存しない RGB または Lab を変換先の色空間に変換 (`devindeprgb2dest`)、デバイスに依存しない Gray または CMYK のキャリブレーションを解除 (`devindepgcmykdec`)、埋め込み出力インテントを使用、トラッピングのキー (`trapped`) | D (`DLG_PROFEDIT`)、K |
| PDF/A の変換のオプション | 標準の変換に失敗した場合の扱い (すべてのページを画像に変換、問題のあるページを画像に変換、PostScript で再変換)、画像の解像度 (`force_conv_dpi`、定義では 100 か 0)、ICC プロファイルを省略、PDF 以外の文書をソースとして埋め込む (PDF/A-3 のみ) | D (`DLG_PREFSPDFA`、`DLG_PROFEDIT`)、K |
| 状態の表示 | プリフライトのウィンドウに PDF/X と PDF/A の状態を出す。「確認されていません」「PDF/X ファイルではありません」などの文言がある | D (`DLG_PFRAME`、`DLG_PREFSGENERAL`) |
| 規格の情報の削除 | `PDF/X 情報を完全に削除...`、`PDF/A の情報を完全に削除...` | D (`DLG_PFRAME`) |
| 出力インテント | 環境設定で出力インテントを作成、複製、削除、PDF/X ファイルからのキャプチャ、ICC の書き出しができる。項目は出力条件 ID、出力条件、レジストリ、ICC プロファイル、PDF/X-4p の ICC の URL | D (`DLG_PREFSOUTPUT`) |
| 同梱の出力インテント | Coated FOGRA39、Coated GRACoL 2006、ISO Newspaper 26 と 30、ISO Web Coated、Japan Color 2001 Coated と Uncoated、Japan Color 2002 Newspaper、Japan Web Coated、sRGB、US Web Coated (SWOP) v2、Web Coated SWOP 2006 Grade 3 と Grade 5 | K (`Resources/OutputIntent/` の 13 ファイル) |

変換を設定したプロファイルは 359 件中、PDF/X が 82 件、PDF/A が 33 件、PDF/E が 2 件だった (K の `convert` が 0 でないもの)。
変換の実機での結果は C の「規格の検査と修正」と「PDF/A-3b、PDF/A-4e、PDF/X-6 の比較」にある。

## 定義ファイルの要素とリソースのファイル

定義ファイルの XML の要素 93 種と、B にだけ現れる語 24 種を `kfp-elements.tsv` に並べた。
各行に、親の要素、`.kfp` と `Wizard.kfr` での数、属性の値の分布、値の分布、意味と、その意味が確かなものか (定まった、推定、未確認) を書いた。
1 回目に説明しなかった要素のうち、意味の決まったものの例は次のとおりである。
`metalist` はチェックとフィックスアップの付属の情報、`iccprofilelist` と `pdfxoutintentlist` と `curves` と `resources` はライブラリが使う ICC プロファイル、出力インテント、トーンカーブ、リソースの一覧、`afrelationship` は埋め込みファイルの関係の値である。
`id3`、`id4`、`id5` は、値の分布から、内容のハッシュ 2 種と、元にした定義の `id2` と推定した。

`metaprofs`、`actions`、`quickfixes`、`ccpolicies`、`occdsetups`、`fspolicies` は、出荷の定義では中身の無い入れ物だった。
B には、これらの中に入ると読める語 (`metaprof`、`sequence`、`step`、`quickfix`、`qfcfg`、`actionid`、`ccpolicy` など) があり、`CMetaProf` などのクラスの名前もある。
メタプロファイルは、プロファイルを順に動かす手順と読めるが、出荷の定義に例が無いので、どれも未確認である。

プラグインの `Resources/` のファイルの種類と働きを `resources.tsv` に書いた。
catra に関わりが深いのは次の 3 種類である。
`PDF1_7FormalRep.pdf` は、PDF 1.7 の辞書の型をプログラムで読める形にした表を添付に持つ PDF で、構文のチェック (`DVASYNTAX`) の元と推定する (前の「PDF の構文の検査 (DVA)」の節)。
`PDFAExtSchema/Default.pdfaschema` は、PDF/A の XMP の拡張スキーマの表で、32 スキーマ、469 プロパティを持つ。
`OutputIntent/` の 13 ファイルは、出力インテントの ICC プロファイルを埋めた PDF である。
このほか、網点の太りのカーブ (`.crv` が 19 本)、フォントと文字コードの表、Distiller のジョブオプション、ZUGFeRD と Factur-X の XSD、7-Zip の実行ファイルがあった。
`Preflight.p12` は 2,537 バイトの PKCS#12 と推定するファイルで、中は開いていない。

## 結果の表示と調べる道具

結果の画面と、PDF の中を調べる道具は次のとおりである。

| 機能 | 入力 | 出力 | 出典 |
| --- | --- | --- | --- |
| 結果のツリー | 解析の結果 | チェックごとに該当箇所をまとめ、ページ、オブジェクト、測定値を出す | C (「操作と判定の読み方」) |
| 詳細の量 | 環境設定 | 結果のすべての詳細、重要な詳細、詳細なし。チェック結果の表示の最大数。概要に出すリソースの最大数 | D (`DLG_PREFSGENERAL`) |
| スナップビュー | 結果で選んだオブジェクト | そのオブジェクトだけを描いた小さなウィンドウ | C (「スナップビューの前面表示」) |
| PDF の内部構造を参照 | 開いている PDF | 文書のルートからのオブジェクトのツリー。ページの描画命令のグループ化も見られる | D (`DLG_PFRAME`)、C (「内部 PDF 構造のページ表示」) |
| フォントの内部構造を参照 | 開いている PDF | 文書のすべてのフォントか一つのフォントの内部構造 | D (`DLG_PFRAME`) |
| インベントリ | 開いている PDF、ページ範囲、対象の種類 | 色、フォント、フォーム XObject、画像、パターン、スムースシェード、透明効果の一覧の PDF。各サイズの最小ピクセル数、詳細フィールドと XMP を含めるかを選ぶ。雛形は `Resources/Inventory/InventoryTemplate.pdf` | D (`DLG_INVENTORYREPORT`)、K、C |
| プロファイルの要約 | プロファイル | チェックの条件と重大度とフィックスアップの説明を並べた PDF | D、C (「プロファイルの要約」) |
| 監査追跡 | 解析の結果 | 実行したプロファイルと結果を PDF に埋め込む | D (`DLG_PFRAME`)、C |
| プリフライト証明書 | 解析の結果 | 署名付きの証明を PDF に埋め込む。署名の鍵は `Resources/Preflight.p12` と読めるが未確認。P (399 頁) にはプロファイルの群「Preflight Certificate」があり、証明書を確かめるプロファイルを入れると書くが、署名の仕方の説明は無い | D (`DLG_PFRAME`)、K、P |

## レポート

レポートは解析の結果をファイルに書き出す機能である。

| 形式 | オプション | 出典 |
| --- | --- | --- |
| PDF レポート | 概要と詳細を選ぶ。詳細の問題点を注釈、レイヤー、透明マスクのどれでハイライトするかを選ぶ | D (`DLG_SAVEREPORT`、`DLG_BATCH`) |
| ハイライトの設定 | エラー、警告、情報ごとの色、線の太さとスタイル、境界ボックスの境界線、透明マスクの不透明度 | D (`DLG_PREFSHIGHLIGHTING`) |
| XML レポート | 保存先を選ぶ | D、C (「ページ範囲を限定した XML レポートの参照先」) |
| JavaScript の結果 | `PreflightResult.report()` の XML の文字列。重大度、チェックの表示名、ページか文書の単位の該当数だけを持つ | J |
| テキストレポート | | D (`DLG_BATCH`) |
| 結果を注釈として挿入 | 元の PDF に注釈を足す。「プリフライト注釈を削除」で消せる | D (`DLG_PFRAME`)、C (「結果を注釈として挿入」) |
| CxF、ZUGFeRD | `Resources/Reports/` に CxF3 と ZUGFeRD、Factur-X の XSD がある。レポートでの使い方は未確認。P には CxF と ZUGFeRD の語が無い (0 件) | K、P |

レイヤーと透明マスクのレポートを開いたときのレイヤーの構成は、C の「透明マスクとレイヤーを明示した PDF の比較」で確かめてある。

## 一括処理

複数の PDF を同じプロファイルで処理する方法として、ドロップレットとアクションウィザードがあり、JavaScript の API もある。
表の「バッチの一覧」は処理の方法ではなく、これらに共通する出力である。

| 機能 | 入力 | 出力とオプション | 出典 |
| --- | --- | --- | --- |
| ドロップレット | ドロップした PDF | プロファイルを保持するアプリケーション。成功とエラーのフォルダー、各フォルダーへの PDF のコピー、移動、エイリアスの保存、レポートの作成と保存、レポートの形式 (なし、PDF の 7 種、テキスト、XML) | D (`DLG_DROPLET`、`DLG_BATCH`)、C (「ドロップレットでの一括処理」) |
| アクションウィザード | アクションに含めたプリフライトの手順 | プロファイル、成功とエラーの扱い、レポートの設定 (「アクションウィザード設定」) | D (`DLG_BATCH`)、C (「ガイド付きアクションの設定画面と処理結果」) |
| バッチの一覧 | | エラーか警告が見つかったファイルの一覧を PDF に出す | D (`DLG_BATCH`) |
| JavaScript | `Preflight` オブジェクトと開いた文書 | 既定のライブラリのプロファイルを名前で取り、`doc.preflight` で実行して、件数と簡略な XML を得る。前の「JavaScript の API で無人で動かす」の節を参照 | J |

## 印刷工程のほかの道具

プリフライトの外に、印刷工程のツール群がある (D の本体の辞書の `avAXQuickToolsTooltip_PrintProduction_*`)。

| 道具 | 何をするか (辞書のツールの説明文を言い換えた要約) | 主なオプション (D) | 出典 |
| --- | --- | --- | --- |
| 出力プレビュー | 色分解とカラー警告をプレビューし、色のプロファイルを試し、ページ上のオブジェクトを検査する | 色分解、色分解 (In-RIP) | D |
| インキ設定 | 表示と印刷のときのインキ (特色) の扱いを変える | インキの種類、ND 値、トラッピングの順序、インキエイリアス、すべてのスポットカラーをプロセスカラーに変換 | D |
| 色を置換 | PDF の色空間 (CMYK、RGB、グレー、特色) を変換する | 一致条件 (オブジェクトの種類、カラーの種類、最小と最大のテキストサイズ)、変換属性 (変換コマンド、変換のプロファイル、埋め込み、レンダリングインテント)、ページ範囲、出力インテントへの変換、黒を維持、グレーを CMYK の黒に変更、CMYK 原色を維持、インキの設定、プリセットの保存と読み込み | D |
| `分割・統合プレビュー` | 透明オブジェクトをプレビューし、透明を削除か統合する | `透明の分割・統合プリセット` (新規、編集、削除、リセット、保存)、変換用の色空間 | D |
| ヘアラインを修正 | ヘアラインを探して太い線に置き換える | ヘアライン処理の最大しきい値、置換する太さ、単位、パターンを含める、Type 3 フォントを含める、ページ範囲 | D |
| ページボックスを設定 | 仕上がり、裁ち落とし、アートのボックスと余白を変える | 余白 (上下左右、ゼロに設定、余白を削除)、ボックスの種類 (トリミング、仕上がり、裁ち落とし、アート)、ページサイズの変更 (固定サイズ、カスタム、オフセット、中央)、ページ範囲 | D |
| トンボを追加 | 標準のトンボを追加する | コーナートンボ (内と外)、センタートンボ、スタイル (西洋式と日本式)、線幅、オフセット、トンボの位置までページを拡大、適用先 | D |
| トラッププリセット | トラップの設定を作るか適用する。設定は PDF に保存されないと説明にある | | D |
| Acrobat Distiller | Distiller を開く | | D |

これらの道具の画面の既定値は、画面を開けなかったので確かめていない。
代わりに、同じ働きのフィックスアップの機能が出荷の定義で使う引数を、既定値の手がかりとして下に並べた (K)。
引数の意味は、辞書の `FEATURE_<機能>` の項目の並びから当てたもので、位置との対応は推定である。

| 機能 | 出荷の定義の引数 | 読み |
| --- | --- | --- |
| `IncreaseLineWidth` (線幅を拡大) | `0.14`、`0.14`、`pt`、`1`、`1`、`None` | しきい値 0.14 pt 未満の線を 0.14 pt にする。続く 2 個は、ゆがんだ変換の線を含めるなどの選択と読める |
| `IncreaseXCompLineWidth` (多色の線の線幅を拡大) | `0.25`、`0.25`、`pt`、`1`、`1` | 多色の線は 0.25 pt にする |
| `FlattenTransparency` (透明を統合) | `100`、`1200`、`300`、…、`JPEG` と、`75`、`300`、`150`、…、`JPEG` の 2 系統 | ラスタライズとベクトルのバランス、ラインアートとテキストの解像度、グラデーションとメッシュの解像度の順と読める |
| `AddMarks` (トンボ類を追加) | `1`、`1`、`0.125`、`pt`、`12`、`pt`、`9`、`pt`、`Spotcolor`、`0`、空、`1` | 太さ 0.125 pt、長さ 12 pt、オフセット 9 pt、色は特色の黒。最初の 2 個はトンボの種類の選択と読める |
| `CreateBleed` (アップスケールして裁ち落としを作成) | `1.5`、`mm`、`5` | 裁ち落とし 1.5 mm |
| `GenerateBleed` (ページのエッジに裁ち落としを作成) | `Edge`、`2`、`mm`、`300`、`OI` | 端の画素を伸ばして 2 mm の裁ち落としを作る。300 は解像度、`OI` は色を出力インテントに合わせる選択と読める |

出力プレビューのインキの総量の表示とオブジェクトインスペクターの項目は未確認である。
実際に処理した結果は、Codex が試した細線 (ヘアライン) の拡幅と透明の統合 (C の「細線の拡幅」「特色を含む PDF の透明統合」) を除いて未確認である。

## アクセシビリティチェッカー

アクセシビリティチェッカーはプリフライトとは別のプラグイン (Checkers) で、32 の規則を持つ (D の `IDS_ACCCHECK_RULENAME_*`)。
一覧と Golem での分類は `accessibility-checker-rules.tsv` にある。

規則の分け方は、辞書に 2 通りあった。
レポートの分類 (`IDS_ACCCHECK_ERRORTYPE_*`) は 7 つで、オプションの画面の分類 (`ACC_CHECK_CAT1` から `CAT4`) は 4 つである。
オプションの画面の文言は `$$$/Dialogs/AccCheckOptions/<分類><番号>` のキーを持ち、その文言が規則の短い説明 (`IDS_ACCCHECK_SHORTDESC_<規則>`) と一致する。
この一致で、32 の規則すべてをオプションの画面の分類に割り当てた (`options_key` と `options_category_ja` の列)。
1 回目の 7 つの分類への割り当ては辞書の並び順からの推測で、4 つの分類への割り当てと矛盾しなかったが、確定はしていない。
そのため、下の表のレポートの分類の列は推定である。

| レポートの分類 | オプションの画面の分類 | 規則の数 | 規則 |
| --- | --- | ---: | --- |
| 文書 | 文書 (`doc`) | 8 | アクセシビリティ権限フラグ、画像のみの PDF、タグ付き PDF、論理的な読み上げ順序、優先言語、タイトル、しおり、色のコントラスト |
| ページコンテンツ | ページコンテンツ (`pagecontent`) | 9 | タグ付きコンテンツ、タグ付き注釈、タブの順序、文字エンコーディング、タグ付きマルチメディア、画面のちらつき、スクリプト、時間制限のある応答、ナビゲーションリンク |
| フォーム | フォーム、テーブルおよび箇条書き (`ftl`) | 2 | タグ付きフォームフィールド、フィールドの説明 |
| テーブル | 同上 | 5 | 行、TH と TD、ヘッダー、規則性、概要 |
| 箇条書き | 同上 | 2 | 箇条書き項目、Lbl と LBody |
| 代替テキスト | 代替テキストと見出し (`ath`) | 5 | 図の代替テキスト、ネストされた代替テキスト、コンテンツに関連付けられている、注釈を隠している、その他の要素の代替テキスト |
| 見出し | 同上 | 1 | 適切なネスト |

規則の結果は「合格」「不合格」「手動チェックが必要」「手動チェックに合格」「手動チェックに不合格」「スキップ」のどれかになる (D の `IDS_ACCCHECK_STATUS_*`)。
オプションは、ページの範囲 (すべて、開始ページと終了ページ)、レポートの作成と保存先、文書にレポートを添付するかである (D の `$$$/Dialogs/AccCheckOptions/*`)。
修正の機能として、タブの順序を構造の順序に合わせる処理がある (D の `IDS_ACCCHECK_FIX_TABORDER_*`)。
Acrobat 本体の辞書には、クイックチェック (Shift+Command+6)、完全チェック、レポートを開く、自動タグ付け、代替テキストの設定、読み上げ順序のツールが並ぶ (D の `avAXQuickToolsTooltip_Accessibility_*`)。

## 墨消しとサニタイズ

墨消しとサニタイズは保護のツールで、プリフライトとは別の機能である (D の `avAXQuickToolsTooltip_Redact_*` と `..._Protection_*`)。
サニタイズ (「非表示情報をすべて削除」) は、注釈、メタデータ、リンク、フォームフィールドなどの機密性の高い情報を一度に削除すると説明されている。
「非表示情報を検索して削除」は、文書を検査して見つかった非表示の情報を、種類ごとに選んで削除する機能である。
削除の種類は、辞書の `avRmInfoPanelOptionsRemove*` に次の 12 個がある。
デジタル署名、メタデータ、添付ファイル、しおり、埋め込まれた検索用インデックス、注釈、フォームフィールド、非表示テキスト、非表示レイヤー、削除またはトリミングされたコンテンツ、リンクとアクションと JavaScript、重なり合うオブジェクトである。
このうち、メタデータ、添付ファイル、注釈、非表示レイヤー、アクションと JavaScript は、プリフライトのフィックスアップ (`RemoveXMP`、`RemoveEmbeddedFiles`、`DscrdAllCmmntsFrmWdgts`、`DscdHdnLyCntFltnVsblLyrs`、`RemoveActions`、`RemoveJavaScript`) にも同じ働きのものがある。
両者が同じ処理を使うかは未確認である。
アクセシビリティチェッカー (`Checkers.acroplugin`) の辞書には、このほかに「PDF コンサルタント」という機能の群の文言があり、容量の調査 (`IDS_SPACEAUDIT`)、内容ストリームの監査 (`IDS_CONTNETSTMAUDIT`)、オブジェクトの検出と削除 (`IDS_VIRUSCHECK`) の文言がある (D)。
容量の調査は次の「PDF の最適化と容量の調査」の節で扱う。

## PDF の最適化と容量の調査

PDF の最適化は、PDF を書き直して小さくする機能で、プリフライトとは別の Acrobat 本体の機能である (D の本体の辞書)。
メニューの名前は「PDF の最適化」(`avPDFOptimizerMenuItem`) と「最適化された PDF」(`avSaveAsOptimizedMenuItem`) である。
`avPDFOptimizer` で始まるキーは、`avPDFOptimizerMenuItem`、`avPDFOptimizerMenuItemHelp`、`avPDFOptimizerCollectionTitle` の 3 個だけだった。
設定と処理の文言は `avDocOpt` で始まる 151 個のキーにある。
設定の欄は、画像、フォント、透明、オブジェクトを破棄、ユーザーデータを破棄、最適化の 6 つである (`avDocOptImgSettings`、`avDocOptFntSettings`、`avDocOptTransSettings`、`avDocOptDiscardSettings`、`avDocOptDiscardUserInfoSettings`、`avDocOptClnSettings`)。
`Settings` で終わるキーはもう一つ `avDocOptRmPrintSettings` があるが、文言は `埋め込まれた印刷設定を破棄しています。` という処理中の表示なので、欄に数えなかった。
画像の圧縮の選択肢は、JPEG、JPEG2000、ZIP、JBIG2、CCITT Group 3 と 4、既存を保持、圧縮を変更しない、圧縮を解除で、品質は低、中、高の段を持つ。
フォントの欄は、埋め込んだフォントを右の一覧に移して埋め込みを解除する。
破棄の処理の文言は、サムネール、レイヤー、プライベートデータ、構造情報、オブジェクトデータ、メタデータと文書情報、添付ファイル、検索用インデックス、しおり、埋め込まれた印刷設定と、`フォームフィールドを分割・統合しています。`、`直線を曲線に結合しています。` の処理を挙げる。
既定値と、各欄の項目の並びは、画面を開いていないので未確認である。

最適化の処理の多くは、プリフライトのフィックスアップの機能にも同じ働きのものがある (前の「フィックスアップ」の節の削除と画像の行)。
たとえば、サムネールの破棄は `DscrdEmbdddThmbnls`、プライベートデータの破棄は `DscrdPrvtDtOfOthrApps`、構造情報の破棄は `DscrdDcmntStrctr`、直線を曲線に結合は `CnvrtSmthLnsTCrvs`、画像の再圧縮は `DsRcmpClrImgs` などに当たる。
フィックスアップの機能の名前は、最適化の項目の英語の名前の母音を落とした形に見えるが、両者が同じ処理を使うかは未確認である。
フォントの埋め込みの解除に当たるフィックスアップの機能は、出荷の定義には見つからなかった。

容量の調査は、PDF のバイト数を種類ごとに数えて割合を出す機能で、アクセシビリティチェッカーと同じ `Checkers.acroplugin` にある (D の `IDS_SPACEAUDIT_*`)。
数える種類は、サムネール、画像、しおり、コンテンツストリーム、フォント、構造情報、フォーム、リンク、注釈、移動先、Web Capture 情報、文書のオーバーヘッド、カラースペース、Xobject フォーム、パターン、シェーディング、拡張グラフィックステート、ピース情報、相互参照テーブル、不明の 20 種と、合計とファイルサイズである。
追加保存のあるファイルでは結果が正しくない可能性があるという警告の文言 (`IDS_SPACEAUDIT_APPENDSAVE_WARN`) がある。
プリフライトの側でこの数え方に当たるのは、ファイルの大きさのプロパティ (`DOC::FilesizeKB` など) と、内容ストリームの効率 (`DVAEFF`) だけで、種類ごとのバイト数を判定するプロパティは見つからなかった。

## 比較

Acrobat には `Compare.acroplugin` があり、文書の比較の機能を持つ (`/Library/Application Support/Adobe/Acrobat/DC/SupportFiles/Plugins/Compare.acroplugin` の存在)。
本体の辞書 (`avCompare*`) によれば、比較は古い文書と新しい文書の 2 つを入力にとり、違いを強調した比較の結果を出す。
結果は、2 つを左右に並べる表示と、切り替えて重ねる表示で見られ、変更の種類で絞り込める。
文字だけを比べる選択 (画像とグラフィックを含めない) があり、スキャンした PDF では画像どうしの比較だけになる。
署名した版と今の版を比べる機能も別にある。
プリフライトの結果を比べる機能ではない。

プリフライトの中にも、見た目の差を調べるプロパティ `PAGE::DetectVisualDifferences` がある。
これは別の PDF と描画を比べる条件で、`list` の `cust_type` が 3 の引数を持つ。
出荷の定義では 2 件の条件が使う。
Codex は、実機で比較を得られなかった試みを C の「実機で結果を得られなかった比較」に記録している。

## 画面で確かめたこと

この調査で画面から確かめられたのは、メニューバーと「表示」「ファイル」のメニューの項目と、「すべてのツール」に初めに見える項目だけだった。
2026 年 12 月 7 日 22 時 25 分ごろ、Acrobat をバックグラウンドの操作で調べた。

| UI のパス | 見えたもの |
| --- | --- |
| メニューバー | 「Apple」「Acrobat」「ファイル」「編集」「表示」「ウィンドウ」「ヘルプ」の 7 個。プリフライトや印刷工程のメニューは無い |
| 表示 | 表示を回転、ページナビゲーション、ページ表示、ズーム、閲覧モード、フルスクリーンモード、表示切り替え、表示テーマ、新しい Acrobat を無効にする、読み上げ、トラッカー... |
| 表示 > 表示切り替え | メニューバー、ツールバーをカスタマイズ、サイドパネル、定規とグリッド、カーソル座標 |
| ファイル | 開く...、最近使用したファイルを開く、作成、ファイルを結合、保存、別名で保存...、その他の形式で保存、PDF を圧縮、PDF を書き出し、パスワードを使用して保護、電子サインを依頼、ファイルを共有、プリント...、簡易検索、高度な検索、文書のプロパティ...、復帰、ファイルを閉じる |
| 文書のウィンドウの左の「すべてのツール」 | 初めに見える項目にプリフライトと印刷工程は無く、「さらに表示」の下にあると読めるが、開いていないので未確認 |

プリフライトの項目はメニューバーに無かった。
Codex の記録では、プリフライトは `Command+Shift+X` で開く (C の「操作と判定の読み方」)。
同じキーは辞書のツールの説明 (`avAXQuickToolsTooltip_PrintProduction_Preflight`) にもあり、印刷工程のツールからの経路は未確認である。

fixture (`acrobat-preflight-fixtures/2026-12-07/ui-input-hairlines.pdf`、Codex の fixture [06](2026-12-14-fixture-pdfs.md "acrobat-preflight-fixtures/06-hairlines.pdf") の複製) は、画面で開けなかった。
ファイル > 開く... の Open パネルへの入力は、操作の道具が「Acrobat の許可では操作できない別のプロセス」として拒んだ。
全画面の操作には承認が要り、メンテナーが不在で承認を得られなかった。
その後の画面の操作の 2 度目の試み (22 時 40 分ごろ) でも、全画面のスクリーンショットとクリックが「user interrupt」で中断され、画面の項目は確かめられなかった。
そのため、調査の 2 回目では画面を使わず、JavaScript の API で fixture を開いて動かす方法に切り替えた。

## 調べられなかったこと

次の項目は、この調査では未確認のまま残った。

| 項目 | 理由 |
| --- | --- |
| 重大度の値と、ライブラリのプロファイルの定義の対応 | 重大度 1 から 3 と、組み込みチェックの 0 から 2 は実測したが、ライブラリのプロファイルが `.kfp` の同じ名前の定義と同じであることは名前の一致からの推定 |
| `analysis` の各ビットの意味 | 値と辞書の文言と群の相関からの推定。ビットを変えたプロファイルを読み込む `importProfile` が JavaScript で使えない |
| `ignore_objects` のアート、トリミング、メディアの各ボックスと表示領域の値 | 定義ファイルにその値が無い。2 と 3 は実測した |
| ボックスの内外の判定の許容差 | 線幅を含めて 0.2 pt 内に入る線は数えられ、0.05 pt の線は数えられなかった。その間は試していない |
| JavaScript からフィックスアップを当てること | `doc.preflight` の二つ目の引数を `false` にしても省いても失敗した。理由は分からない |
| 処理手順の `proc_steps_options` の値と 4 つの選択肢の対応 | 出荷の定義の値が `0` か空だけ |
| DVA の検査をプリフライトが呼ぶか、`PDF1_7FormalRep.pdf` を DVA が使うか | 文字列の名前の一致しか見ていない |
| PDF の最適化の既定値 | 画面を開いていない |
| 実行時のオプションの画面での並びと既定値、ページの範囲を JavaScript で渡す方法 | 画面を開いていない。`doc.preflight.length` は 0 で、引数の数が分からない |
| 表示設定の警告が解析の結果を変えるか | 辞書の文言しか見ていない |
| `EvalAllPixel` に当たる定義ファイルの属性 | 定義ファイルで見つけていない |
| `ignore_objects` が 0 のチェックがメディアの外の物を報告するか | fixtureの該当したチェックはどれも 2 か 3 だった |
| 数の許容差の働き方 | 許容差の付いた条件は参照されないチェックの中の 2 件だけで、JavaScript では動かせない |
| `outpuintent_scope` の 0、1、2 と、文書、実効、ページの対応 | 定義ファイルの使われ方からは決まらない |
| `check_timing`、`report_no_match`、`reportFailed` の意味 | 出荷の定義では一つの値か空の要素しかない |
| チェック結果の反転の属性 | 出荷の定義に属性が無く、編集画面も開けなかった |
| `varval_type` の 0 と 2 が当たる変数の型 | 型の名前と値の対応が辞書にもバイナリにも見つからない |
| 使われていない 1,059 個のうち 381 個のプロパティの型 | P の 2015 年の版に名前が無い。678 個は P で型が分かった |
| `Wizard.kfr` の名前の引けない 97 件のチェックの表示名 | 辞書にキーが無い |
| ライブラリに出る 4 件の `.kfp` に無いプロファイルの出どころと、1 件の名前の化け | 定義ファイルに同じ名前が無い。化けは推定 |
| 利用者のライブラリとプロファイルの保存先 | 平文では見つからなかった |
| メタプロファイル、アクション、クイックフィックスなどの中身 | 出荷の定義では空の入れ物で、B の語しか無い |
| 組み込みチェックの差し込み口が雛形の値を置き換える仕組み | B の文字列と値の対応からの推定で、置き換えた後の定義を取り出していない |
| XML v2 のレポートの無人での作成 | `createXMLV2Report` は B にあるが、JavaScript に登録されていない |
| 印刷工程の道具の画面の既定値と結果 | 画面を開けなかった。フィックスアップの引数を手がかりとして挙げたが、位置と意味の対応は推定 |
| サニタイズとフィックスアップが同じ処理を使うか | 辞書には説明文しか無い |
| 比較の結果のファイルの形式 | 辞書の文言しか見ていない |
| `PDFUA2` の規格ごとのチェック | 組み込みチェックで選べるが、`Wizard.kfr` に `ruleset` が無い |
| Adobe のヘルプのページ | helpx.adobe.com が HTTP 403 を返した |
| PDF/VT の変換 | 定義には PDF/VT の確認のプロファイルしか無かった。P (399 頁) にも、PDF/VT の群は準拠を確かめるプロファイルとしてしか無い。変換の機能があるかは未確認 |
