# Acrobat DC と InDesign 2027 を使う受けいれ条件の監査記録 (2026-12-17)

この記録は、`origin/main`（`c6a5d0bae`）から組んだ PDF と InDesign 2027 での実測により、Acrobat DC と InDesign 2027 に関わる ADR の受けいれ条件を確かめた結果である。
対象は、[root ADR 0642](../adr/0642-tikz-drawings.md) の A3、[root ADR 0644](../adr/0644-fit-colour-glyphs-to-one-em-and-flatten-them-for-print.md) の A3、[root ADR 0676](../adr/0676-font-integrity-preflight.md) のテスト設計（Acrobat Pro 確認）、[root ADR 0527](../adr/0527-images-as-the-content-of-frames.md) の A1・A2 である。
この記録で用いた一時ファイル（`projects/`、`pdfs/`、`reports/`、JSX スクリプト、画像）は `/private/tmp/claude/acro-indesign-2026-12-17/` に置き、リポジトリには含めない。

## 環境と方法

検証には、`origin/main`（`c6a5d0baeb3a81e70d413adcc6be5b2ad7d8d677`）からビルドした `golem` 実行ファイルを用いた。
Acrobat DC は `26.0032211`（`app.viewerVersion`）を使用し、AppleScript（`osascript`）経由の `do script` で JavaScript API を呼び出した。
プリフライトには「PDF 規格」ライブラリの「PDF/X-4 への準拠を確認」と「PDF/X-1a への準拠を確認」を用い、`doc.preflight(profile, true)`（フィックスアップ適用なし）で実行した。
実行中は `/private/tmp/claude/acrobat.lock` を取得し、完了後は既定ライブラリを「必須」に戻した。
すべての対象 PDF で、解析前後の SHA-256 が一致した。

InDesign 2027 は `22.0.1.10`（`app.version`）を使用し、`osascript` の `do script`（`language javascript`）から ExtendScript を実行して配置座標・倍率・解像度・PDF 書き出しストリームを実測した。

共通の Golem 設定には、A5 横組み、`[color] intent = "cmyk.icc"`（`/System/Library/ColorSync/Profiles/Generic CMYK Profile.icc`）、`bleed = "3mm"`、`NotoSerifJP-Regular.otf`（`samples/math/fonts/`）、`SourceSerif4-Regular.otf`（同）を用いた。

## 1. TikZ の不透明度を持つ図の PDF/X-4 プリフライト（root [ADR 0642](../adr/0642-tikz-drawings.md) A3）

`opacity=0.5`、`draw opacity=0.4`、`fill opacity=0.6`、数式ノード `$x$ と A`（`STIX2Math.otf`）を含む TikZ 図を `golem build --target pdf --profile prod` で組んだ（`pdfs/tikz-opacity.pdf`、SHA-256: `2f7af786efb1099d6e1d64fb9cbf8e525caf4ff0173c64f1aa7c3974199caf11`）。

| 検査 | 結果 | 備考 |
| --- | --- | --- |
| `golem preflight`（`print`） | エラー 2、警告 1 | G09008 警告 1 件（`golem-tikz:1` を `rgb` と判定）、G09113 エラー 2 件（後述の `NotoSerifJP-Regular`） |
| Acrobat DC「PDF/X-4 への準拠を確認」 | E=0 W=0 I=0 | 指摘なし |

不透明度を使う TikZ 図を持つ PDF は、Acrobat DC の PDF/X-4 プリフライトをエラー・警告・情報 0 件で通過した。[root ADR 0642](../adr/0642-tikz-drawings.md) の A1（`golem-tikz-test` 14 件および `golem-driver-pdf-test`）・A2（仕様書）・A4（`golem-pdf ADR 0002` の補足記録）も満たされている。

## 2. 平坦化した絵文字のカラーグリフのプリフライト（root [ADR 0644](../adr/0644-fit-colour-glyphs-to-one-em-and-flatten-them-for-print.md) A3）

白地の段落と背景色（`cmyk = [10, 0, 0, 0]`）の段落に絵文字を含む原稿を、`NotoColorEmoji-subset.ttf`（CBDT）の `keep` 版・`flatten` 版、および `NotoColorEmojiCOLRv1-subset.ttf`（COLR v1）の `flatten` 版で組み、`golem preflight` と Acrobat DC の PDF/X-4・PDF/X-1a プリフライトを比較した。

| 試料 | SHA-256 | `golem preflight`（`print`） | Acrobat PDF/X-4 | Acrobat PDF/X-1a |
| --- | --- | --- | --- | --- |
| `emoji-keep-cbdt.pdf`（対照） | `f1056a60…d7c702` | 警告 1（G09107: `rgb`）、エラー 5（G09113） | E=0 W=0 I=0 | E=5（PDF/X-1a 非該当 1、透明 2、デバイス非依存色 2） |
| `emoji-flatten-cbdt.pdf` | `6dd14170…e78620` | 警告 0、エラー 5（G09113） | E=0 W=0 I=0 | E=1（PDF/X エントリが `"PDF/X-1a:2003"` でない 1 のみ） |
| `emoji-flatten-colrv1.pdf` | `a3adc107…19ef75` | 警告 0、エラー 5（G09113） | E=0 W=0 I=0 | E=1（PDF/X エントリが `"PDF/X-1a:2003"` でない 1 のみ） |

`keep` 版で PDF/X-1a プリフライトに出た「透明効果が使用されている (画像のソフトマスク)」（2 件）と「デバイスに依存しないカラーが使用されている」（2 件）の指摘は、CBDT・COLR v1 どちらの `flatten` 版でも 0 件となった。[root ADR 0644](../adr/0644-fit-colour-glyphs-to-one-em-and-flatten-them-for-print.md) の A3 を満たす。

## 3. フォント整合性検査と Acrobat Pro の比較（root [ADR 0676](../adr/0676-font-integrity-preflight.md)）

和文・欧文混植、合字（`fi fl ffi`）、補助平面文字（`𠮷`）、IVS（`葛󠄀`）を含む見本を組んだ（`pdfs/font-integrity-0676.pdf`、SHA-256: `0f34c9eedb9910a88fea7d13b705477682a36f3ee8e75de5bba8b4e9ab279275`）。

| 検査 | 結果 | 詳細 |
| --- | --- | --- |
| `golem preflight`（`print`） | エラー 14（G09113）、警告 0 | `EPXFJA+NotoSerifJP-Regular` の CFF で「使用 CID に対応する CharStrings が範囲外です、期待 <17677〜17770、実際 19985〜61923」を報告 |
| Acrobat DC「PDF/X-4 への準拠を確認」 | E=0 W=0 I=0 | 指摘なし |
| Acrobat DC テキスト抽出（`getPageNthWord`） | 37 語を抽出 | `日本語と|Latin|の|混植|。|fiflffi|合字|、|補助平面|..|野家|、|IVS|葛|飾|。|1|　|フォント整合性の確認` |

Acrobat DC は埋め込まれた CID キー CFF サブセットを PDF/X-4 違反とせず、欧文合字（`fiflffi`）と日本語本文を正しく抽出した（`𠮷` は元フォントにグリフがなく `..`、IVS は基底文字 `葛` として抽出）。
一方、`golem preflight` の `G09113` は、サブセット後の `CharStrings` 個数に対して元の CID 番号を比較し 14 件のエラーを報告した。
なお、[root ADR 0676](../adr/0676-font-integrity-preflight.md) には [root ADR 0667](../adr/0667-verified-printer-presets.md) の印刷所別プリセット検査表への規則追加が残るため、ステータスは `accepted-pending` を維持する。

## 4. 画像を中身にするフレームの InDesign 2027 照合と見本（root [ADR 0527](../adr/0527-images-as-the-content-of-frames.md) A1・A2）

[root ADR 0527](../adr/0527-images-as-the-content-of-frames.md) の「InDesign の挙動（未確認）」5 項目を InDesign 2027（`22.0.1.10`）で実測した（300×150 px・72 ppi の PNG と、JFIF 密度情報を `units=0, x=1, y=1` にした 360×180 px の JPEG を、200×200 pt の矩形フレーム `[50, 50, 250, 250]` に配置）。

| 確認項目 | InDesign 2027 の実測結果 | 0527 との一致 |
| --- | --- | --- |
| 基準点と合わせ方の既定値 | `fittingOnEmptyFrame = NONE`（`1852796517`）、`fittingAlignment = CENTER_ANCHOR`（`1095656308`） | 一致 |
| 合わせ方なし（`NONE`）での配置位置 | 倍率 100% だが、既定（`CENTER_ANCHOR`）では `[75, 0, 225, 300]`（中央揃え）、`BOTTOM_RIGHT_ANCHOR` 設定時は `[100, -50, 250, 250]`（右下揃え） | **不一致**（0527 は `fit-anchor` によらず左上固定と記載） |
| 4 種の合わせ方 | `FILL_PROPORTIONALLY`: `133.35%`（`[50, -50, 250, 350]`）、`PROPORTIONALLY`: `66.675%`（`[100, 50, 200, 250]`）、`CONTENT_TO_FRAME`: `[50, 50, 250, 250]`、`CENTER_CONTENT`: `100%`（`BOTTOM_RIGHT_ANCHOR` でも中央 `[75, 0, 225, 300]`） | 一致 |
| 解像度情報のない JPEG | 360×180 px を配置すると `360×180 pt`、`actualPpi = 72, 72` | 一致 |
| 枠線と画像の重なり順（PDF） | 書き出し PDF の内容ストリームで `W n` クリップ＋`/Im0 Do` の後に `K ... re S` で枠線を描画（`INSIDE_ALIGNMENT` で線外への画像のはみ出しなし） | 一致 |

A1 の実測で `fit = "none"` の揃える位置に違いが見つかったため、A1 の定め「違いがあれば、この ADR を修正する ADR を書く」に従い、[root ADR 0527](../adr/0527-images-as-the-content-of-frames.md) は `superseded-pending` のまま残す。

A2 として `samples/resumes/` を `golem build --target pdf` で組み（`pdfs/resumes.pdf`、SHA-256: `fa8e7dbeeeb9754b477e1e0061a05c03b1261457549509e6d1c027d8d18d9120`）、1 ページ目（JIS 写真あり）を QuickLook で画像化して確認したところ、右上の写真欄の枠内に人物シルエット画像が収まっていることを確認した。

## 5. 今回完了しなかった項目

- **[root ADR 0221](../adr/0221-check-iso-15930-7-for-link-annotations-before-rc4.md)**: ISO 15930-7:2010 の 6.17・6.18 については [2026-12-05 の照合記録](2026-12-05-pdf-x-4-iso-15930-7.md) で照合済みであるが、[golem-pdf ADR 0002](../golem-pdf/adr/0002-pdf-x-4.md) の要件一覧全体の未検査条項およびビューアでのリンククリック確認が残っている。
- **[golem-pdf ADR 0017](../golem-pdf/adr/0017-determine-complete-pdf-x-4-file-conformance.md)**: 未実装の規則、fixture（A2）、台帳を固定する ADR（A3）が未完了のため、`superseded-pending` を維持する。
