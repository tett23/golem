# Acrobat を使う手の確かめ (2026-12-08)

この記録は、docs/roadmap.md の「手で確かめる項目」のうち、Acrobat の PDF/X-4 の検査を使う 5 項目の結果である。
項目は、[golem-pdf ADR 0019](../golem-pdf/adr/0019-meet-the-pdf-x-4-readings-of-0017-in-golem-output.md) A1、[golem-cli ADR 0006](../golem-cli/adr/0006-preflight.md) の Acrobat の部分、[golem-pdf ADR 0008](../golem-pdf/adr/0008-pdf-figures.md)、[golem-pdf ADR 0007](../golem-pdf/adr/0007-registration-crop-marks.md)、[golem-pdf ADR 0009](../golem-pdf/adr/0009-svg-figures.md) である。
文中の `pdfs/`、`reports/`、`projects/`、`scripts/` は、確かめに使ったファイルの置き場所で、リポジトリには入れていない。
PDF は SHA-256 で特定する。

## 環境と方法

- リポジトリ: local main `eadd130bedf6418c7fae5cba7c5785cf7492bd8e` (2026-12-08 19:56)。作業ツリーには `modules/golem-driver/test/EmetSamplesSpec.hs` の未コミットの変更がある (golem-driver のテストだけで、出力には関わらない)。
- Golem: `~/.local/bin/golem` (`golem 0.1.0-rc4`、2026-12-08 20:00 に置かれたもの)。このバイナリは local main の `706b67569` で `cabal install` したものである。`706b67569` から `eadd130be` までの変更は `docs/` の 3 ファイルだけで、出力には関わらない (`git diff --name-only 706b67569 eadd130be`)。
- Acrobat: JavaScript の `app.viewerVersion` は `26.0032211`。
- 方法: 画面の操作 (computer use) の許可を求めたが、許可のカードが時間切れになった (メンテナーの応答なし)。そのため画面は使わず、[2026-12-07 のカタログ](../research/2026-12-07-acrobat-preflight-catalog.md) の「JavaScript の API で無人で動かす」と golem-pdf の acrobat-x4-probes と同じ方法で動かした。`osascript` で Acrobat に PDF の複製を開かせ、`do script` で `doc.preflight(プロファイル, true)` を呼び、`report()` の XML を保存し、`closeDoc(true)` で保存せずに閉じた。スクリプトは `scripts/run.sh`。
- プロファイルは「PDF 規格」ライブラリの「PDF/X-4 への準拠を確認」と「PDF/X-4p への準拠を確認」(項目 1〜3)。項目 4 は加えて、後に挙げる 3 つのプロファイル。
- 既定のライブラリ (`必須`) は、どの実行の後も元に戻した (`reports/*.txt` の `restored=必須`)。
- どの PDF も、解析の前と後で SHA-256 が同じだった (`reports/*.sha-before` と `*.sha-after`)。
- 画面の確かめ (出力プレビューのインキの総量の表示、結果のスクリーンショット) は、画面の許可が無いので行っていない。スクリーンショットは無い。
- ほかのエージェントと取り合わないよう、実行の間は `/private/tmp/claude/acrobat.lock` を取った。
- 組んだ場所は `$TMPDIR/acro-mc-1208/` (= `/private/tmp/claude-501/acro-mc-1208/`)。`examples/` には触れていない。
- 入力は `projects/` に、PDF は `pdfs/` に、Acrobat の報告は `reports/` に複製した。フォントと ICC プロファイルは複製せず、SHA-256 を `projects/INPUT-SHA256` に書いた。

## 入力 (組み直したプロジェクトとフォント)

2026-12-08 08:11〜08:14 に x4-* を作ったプロジェクトが `/private/tmp/claude-501/x4font`、`x4tag` に残っていた。
その出力の SHA-256 が、[pdf-x-4-final-decisions.md](../golem-pdf/research/pdf-x-4-final-decisions.md) に書いた x4-georgia.pdf (`136b3464…`) と x4-tag.pdf (`1837cf0e…`) に一致したので、元の入力はこれと判断した。
x4-ss4.pdf は、x4font の `style.toml` の `latin` を SourceSerif4 にした版と判断した (x4-ss4.pdf の BaseFont が NotoSerifJP と SourceSerif4 の二つだけであること、x4font の `style.toml` の更新時刻が x4-ss4.pdf と同じ 08:13 であることによる。推定)。

共通の設定は、A5、`[color] intent = "cmyk.icc"`、本文 10pt、30 字 × 30 行、行送り 16pt である。

| フォントとプロファイル | 出どころ | SHA-256 |
| --- | --- | --- |
| NotoSerifJP-Regular.otf (`ja`) | リポジトリの `examples/driver/*/fonts/ja.otf` と同じ | `2c9a12db…2b04` |
| Georgia.ttf (`latin`) | `/System/Library/Fonts/Supplemental/Georgia.ttf` | `4f54eb29…f6218` |
| Georgia Bold.ttf (x4-tag の見出しの `latin`) | `/System/Library/Fonts/Supplemental/Georgia Bold.ttf` | `1cfa9abd…142a` |
| SourceSerif4-Regular.otf (x4-ss4 の `latin`) | リポジトリの `examples/emet-generative-art/fonts/` と同じ | `edf160d0…8787` |
| cmyk.icc (出力インテント) | `/System/Library/ColorSync/Profiles/Generic CMYK Profile.icc` | `0c8a584b…509a` |

| プロジェクト | 本文 (`a.gm`) | 違い |
| --- | --- | --- |
| `ss4` | 見出しと、日本語と Latin の混じった一文 | `latin` が SourceSerif4 |
| `georgia` | `ss4` と同じ | `latin` が Georgia |
| `tag` | 見出し `Abc` と本文 `Abc` | `[fonts.heading]` に Georgia Bold、`[headings.1]` 16pt |
| `clean` | `georgia` と同じ | `[page]` に `bleed = "3mm"` |
| `fig` | 図版 2 つ | `clean` に、Inkscape と LibreOffice Draw の PDF の図版を置いた |
| `marks` | `clean` と同じ | `--marks japanese` で組んだ |

## 1. PDF/X-4 の判定の決定に合わせた出力 ([golem-pdf ADR 0019](../golem-pdf/adr/0019-meet-the-pdf-x-4-readings-of-0017-in-golem-output.md) A1)

組み方は、各プロジェクトで `golem build` (前回の x4-* と同じ既定の組み方)。

| PDF | SHA-256 | PDF/X-4 | PDF/X-4p |
| --- | --- | --- | --- |
| `pdfs/a1-ss4.pdf` | `6f1c6e34e6b51878684dff72807aae851a3d80bb46a132504b83fc4fb380e1a8` | E=0 W=0 I=0 | E=4 |
| `pdfs/a1-georgia.pdf` | `36e0159693ce0bff2d2601344f2319b84756d2001c2c101ff4fc5121be29488d` | E=0 W=0 I=0 | E=4 |
| `pdfs/a1-tag.pdf` | `3d8197d47bd2a88cbe9a81c2e29d558d42168597eb7310e65bbbe685d0e7e0d0` | E=0 W=0 I=0 | E=4 |

- 3 本とも PDF/X-4 のエラーは 0 件で、A1 を満たす。
- PDF/X-4p の 4 件は、前回の acrobat-x4-probes の 5 本と同じ 4 規則 (X-4p の宣言と外部のプロファイルの参照) で、PDF/X-4 の出力には当たらない。規則の名前の並びは 7 本すべてで同じだった (md5 で比べた)。
- 変更が出力に入っていることを、前回のスクリプト (`/private/tmp/claude-501/x4scripts/`) で確かめた。
  - a1-ss4 の SourceSerif4 の CFF は CID キーになった (`widths.py` が、前回の x4-ss4.pdf では `CID-keyed False`、今回は `CID-keyed True` を出す)。
  - a1-georgia の Georgia の `W` は、前回の `/W [15 [270]` から `/W [15 [269.53125]` になった。
- SHA-256 は前回と違う。違いが上の二つのほかにあるかは調べていない。

## 2. プリフライトと商用のプリフライトの差 ([golem-cli ADR 0006](../golem-cli/adr/0006-preflight.md)、Acrobat の部分)

組み方は `golem build --target pdf --profile prod`。`golem preflight` の報告する「検査した PDF の SHA-256」と、PDF の SHA-256 が一致することを確かめた。

| PDF | SHA-256 | `golem preflight` | PDF/X-4 |
| --- | --- | --- | --- |
| `pdfs/i2-georgia-prod.pdf` | `8e9d91c367250eeb92ffa0da57c91c67e67827f3f77136929cf6a0828432c459` | エラー 1 (G09010 塗り足し 0mm)、G09014 なし | E=0 W=0 I=0 |
| `pdfs/i2-clean-prod.pdf` | `9c08cb04f9589ad139a52c559262c2a808fc0fc4115cdb00f46203e134499339` | エラー 0、警告 0 | E=0 W=0 I=0 |

- G09014 の出なかった PDF で、Acrobat は PDF/X-4 の誤りを報告しなかった。差は見つからなかった。
- ss4 と tag の prod の PDF (`golem preflight` は G09010 だけ) は Acrobat にかけていない。
- InDesign のプリフライトとの比べは、この確かめに入れていない。

## 3. PDF の図版の商用のプリフライト ([golem-pdf ADR 0008](../golem-pdf/adr/0008-pdf-figures.md))

組み方は `fig` で `golem build --target pdf --profile prod`。図版は `modules/golem-driver/test/fixtures/figures-external/` の `inkscape.pdf` (DeviceRGB、透明のグループ、SMask を持つ) と `libreoffice-draw.pdf` (DeviceRGB、透明のグループを持つ)。HTML のための `web=` には、同じディレクトリの `src/figure.svg` を使った。

- PDF: `pdfs/i3-fig-prod.pdf`、2 ページ、SHA-256 `18af34325b301b81338fbae7b805bd308d5bdf5788d94afa6c883a95dbced6b3`。
- 出力の中に `/DeviceRGB` は残らず、`/ICCBased` が 7 個、`/S /Transparency` が 3 個、`/SMask` が 1 個ある (`strings` で数えた)。
- `golem preflight` は、G09008 の警告 2 件 (印刷の設定で RGB の図版) と、G09014 のエラー 2 件 (図版の単純フォントのグリフ名を検査できないため、ISO 15930-7 6.5.2、1 ページ目のオブジェクト 22、2 ページ目のオブジェクト 30) を出した。
- Acrobat の PDF/X-4: E=0 W=0 I=0。PDF/X-4p は上と同じ 4 件。
- Golem の欠陥は見つからなかった。G09014 は Golem が検査できないことを知らせるもので、Acrobat はこの PDF に誤りを報告しなかった。

## 4. トンボのレジストレーションの色 ([golem-pdf ADR 0007](../golem-pdf/adr/0007-registration-crop-marks.md))

組み方は `marks` で `golem build --target pdf --profile prod --marks japanese`。`golem preflight --marks japanese` はエラー 0、警告 0 で、検査した PDF の SHA-256 は PDF と一致した。

- PDF: `pdfs/i4-marks-japanese.pdf`、SHA-256 `0d5b7d7d98160732c02f6b2ff4383b5e28e90177bb08037fee01694a3575d1a5`。`/Separation /All`、`/TrimBox`、`/BleedBox` を 1 個ずつ持つ。
- 比べるために、トンボの無い `i2-clean-prod.pdf` も同じプロファイルにかけた。

| プロファイル (ライブラリ) | トンボあり | トンボなし |
| --- | --- | --- |
| PDF/X-4 への準拠を確認 (PDF 規格) | E=0 W=0 I=0 | E=0 W=0 I=0 |
| シートフィードオフセット (CMYK) (GWG 2015) (プリプレス、カラーおよび透明度) | W=3: 黒の 12pt 未満のテキスト 3 件 | W=2: 同じ規則 2 件 |
| 潜在的な印刷の問題を一覧表示 (同) | W=1: オブジェクトが仕上がりの内側 1.5mm より近い 1 件 | 0 件 |
| PXR シートフィードオフセット印刷用クラシック HQ (Acrobat Pro DC 2015 プロファイル) | E=1 (PDF/X-3:2003 でない)、W=1 (出力のプロファイルが不明)、I=3 (抜きの黒の小さい文字) | E=1、W=1、I=2 |

- インキの総量の指摘は、どのプロファイルでも出なかった。三つのプロファイルは実効インキ総量の条件を持つが、カタログの `checks.tsv` と `profiles.tsv` では、その条件は仕上がりか塗り足しの外を無視する。GWG 2015 と「潜在的な印刷の問題を一覧表示」は 320.5% 以上を BleedBox の外を無視して、PXR は 320% 超を TrimBox の外を無視して調べる (どれも 15mm の領域)。トンボはその外にあるので、この結果は、トンボのレジストレーションの色 (4 版 100%) を検査の対象にしていないと読める。
- トンボありで増えた 1 件ずつ (12pt 未満の黒のテキスト、仕上がりの内側 1.5mm) は、トンボの PDF に入る隠しノンブルによると推定する。どのオブジェクトが当たったかは、JavaScript の報告にオブジェクトが出ないので確かめていない。
- PXR のエラーと警告は、PDF/X-3 を求めるプロファイルと、Generic CMYK Profile を印刷用として知らないことによるもので、トンボとは関わらない。
- 出力プレビューでのインキの総量の表示と、InDesign の書き出しとの形の比べは、行っていない (画面の許可が無い、InDesign は使わない指示)。

## 5. SVG の図版の見た目の Acrobat の部分 ([golem-pdf ADR 0009](../golem-pdf/adr/0009-svg-figures.md))

[golem-pdf ADR 0009](../golem-pdf/adr/0009-svg-figures.md) の「自動テストにしない確かめ方」は、SVG の図版を含む PDF を Acrobat の PDF/X-4 の検査に通すとだけ書き、試料を決めていない。
そこで、Golem が置ける SVG として、リポジトリにある次の 8 つを一冊に置いた (`projects/svg/`、SVG の SHA-256 は `projects/INPUT-SHA256`)。

- `manual-dev/images/` の、文字を輪郭にした 6 つ (channels-example、channels、modules、pipeline、purity、stages)
- `modules/golem-driver/test/fixtures/figures-external/inkscape.svg` (Inkscape 1.4.4 の書き出し。README の表では placed)
- `examples/driver/figures/images/diagram.svg`

組み方は、`clean` (塗り足し 3mm、`[color] intent` あり) に図版を置き、`golem build --target pdf --profile prod` で組んだ。

- PDF: `pdfs/i5-svg-prod.pdf`、5 ページ、SHA-256 `158702dfa2aad8e5a8e2d694660491f6de416a924b8b0669dae09d80e0e7a171`。この SHA-256 は `golem preflight` の「検査した PDF」の SHA-256 と一致した。
- 出力には Form XObject が 8 個、ICCBased が 8 個あり、`/DeviceRGB` は残っていない (`strings` で数えた)。
- `golem preflight` の結果はエラー 0、警告 8 だった。警告は 8 つの図版に 1 件ずつ出た G09008 (印刷の設定で RGB の図版を置いた) である。
- Acrobat の結果は、PDF/X-4 が E=0 W=0 I=0 だった。PDF/X-4p は、ほかの PDF と同じ 4 規則の E=4 だった。
- 解析の前と後で、SHA-256 は同じだった。
- Golem の欠陥は見つからなかった。Illustrator と draw.io の SVG は、置けないか (draw.io は G08011)、手元に無い (Illustrator) ので入れていない。

## できなかったこと

- 画面の操作と、スクリーンショットの保存 (許可のカードが時間切れ)。
- 出力プレビュー (インキの総量の表示)。
- `~/.local/bin/golem` がどのコミットから作られたかの確かめ。
