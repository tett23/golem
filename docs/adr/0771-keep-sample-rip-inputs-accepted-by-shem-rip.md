# ADR 0771: 見本の RIP 入力の PDF に PDF/X-4 の識別を足し、`shem rip` が受け付けることを毎晩確かめる

Status: accepted-pending

## 文脈

`samples/` の二つの見本（`samples/surface-study/` と `samples/monet-catalog/`）には、Shem の `shem rip` で分版を試すための PDF（以下、RIP 入力）が四つある。
どの RIP 入力も、同じディレクトリに `plates.json` と `job.json` を持つ。
二つの見本の README は、そのうち三つについて、この二つのファイルを使って `shem rip` を実行する手順を示している（`samples/surface-study/README.md` の 28 行目と 29 行目、`samples/monet-catalog/README.md` の 32 行目と 33 行目）。
残る `samples/monet-catalog/rip/monet-rip.pdf` については、README は `job.json` へのリンクだけを示す（同じ README の 36 行目）。

しかし、今の Shem は、四つのうち三つを PDF/X-4 の入力規則の違反として拒み、TIFF を書かない。
拒まれるのは、`samples/surface-study/body-rip/surface-rip.pdf`、`samples/surface-study/cover-rip/surface-cover-rip.pdf`、`samples/monet-catalog/rip/finish-proof/proof.pdf` である。
README の手順どおりに動かすと三つとも失敗するので、これらの見本は RIP の検査に使えない。

拒まれる理由は、Shem が後から入力の検査を足したことにある。
Shem は 2026-12-13 のコミット `b91af5e` で、Catalog の XMP メタデータの PDF/X-4 宣言を `shem rip` の前に検査するようになった（[tett23/shem ADR 0101](https://github.com/tett23/shem/blob/main/docs/adr/0101-align-pdf-x4-decisions-with-golem.md)、[tett23/shem ADR 0103](https://github.com/tett23/shem/blob/main/docs/adr/0103-check-pdf-x4-document-identification.md)）。
見本の `verification/` にある Shem の検査の記録（以下、検査の記録）は、この検査を持たない `shem 0.1.0-rc12` で作られている。
一方、三つの PDF は、作られたときから PDF/X-4 の識別を持っていなかった。

## 調査した事項

Golem の `origin/main`（`3d5f4ddd1`、2026-12-22）の作業木で `sh samples/prepare.sh` を済ませ、`~/.local/bin/shem`（`shem --version` は `shem 0.1.0-rc13`、Shem のコミット `7055666` からビルドしたもの）を使った。

### `shem rip` の結果

各 RIP 入力のディレクトリで、README と同じ `plates.json` と `job.json` を渡して次を実行した（出力先は作業木の外の新しいディレクトリ）。

```sh
shem rip <RIP 入力> --plates plates.json --job job.json --output <新しいディレクトリ>
```

| RIP 入力 | 終了コード | 標準エラー出力 |
| --- | --- | --- |
| `surface-study/body-rip/surface-rip.pdf` | 1 | `shem: surface-rip.pdf: object 1: PDF/X-4 input violation: pdfx4-declaration: Catalog Metadata stream is missing` |
| `surface-study/cover-rip/surface-cover-rip.pdf` | 1 | `shem: surface-cover-rip.pdf: object 1: PDF/X-4 input violation: pdfx4-declaration: Catalog Metadata stream is missing` |
| `monet-catalog/rip/finish-proof/proof.pdf` | 1 | `shem: proof.pdf: object 3: PDF/X-4 input violation: pdfx4-declaration: Catalog Metadata stream is missing` |
| `monet-catalog/rip/monet-rip.pdf` | 0 | なし。TIFF を 56 枚（8 ページ × 7 版）書いた |

拒まれた三つでは、標準エラー出力は違反を一件だけ示した。
そのため、Catalog のメタデータを足した後に別の違反が出るかは未確認である。
Acrobat の記録は、本文の `surface-rip.pdf` に「文書情報と XMP でトラッピングエントリが一致していない」も挙げている（`surface-study/verification/surface-body-acrobat-pdfx4.txt` の 17 行目）。

### PDF の中身

四つの PDF を latin-1 の文字列として読み、`/Metadata`、`GTS_PDFX`、`/Producer` を探した。

| RIP 入力 | `/Metadata` | `GTS_PDFX` | `/Producer` |
| --- | --- | --- | --- |
| `surface-rip.pdf` | なし | あり | `ReportLab PDF Library - www.reportlab.com` |
| `surface-cover-rip.pdf` | なし | あり | `Golem` |
| `proof.pdf` | なし | あり | `pypdf` |
| `monet-rip.pdf` | あり | あり | `Golem 0.1.0-rc4` |

四つの `plates.json` の `pdfSha256` は、どれも同じディレクトリの RIP 入力の SHA-256 と同じである（`surface-rip.pdf` は `b506e0b2…`、`surface-cover-rip.pdf` は `ff154dca…`、`proof.pdf` は `b2b7c3da…`、`monet-rip.pdf` は `87c04340…`）。
Shem の仕様書（コミット `7055666` の `docs/specifications.md` の 229 行目と 230 行目）は、特色のある PDF で `plates.json` を必須とし、PDF の SHA-256 を照合すると定める。
したがって、RIP 入力のバイト列を変えると、`plates.json` も直す必要がある。

### いつ、どこから入ったか

- 四つの PDF は、どれも `7ae9d9169`（2026-12-14、「Move book, catalog, and generative art projects under samples」、PR #1543 でマージ）で新しく加わった。`git show -M --name-status` では移動ではなく追加である。
- RIP 入力を名指しする ADR と仕様書は無い。`git grep` で `monet-rip`、`surface-rip`、`surface-cover-rip`、`finish-proof` を探すと、見本の README と `.gitignore` だけが当たる。見本の本を夜ごとに組む仕組みは [root ADR 0716](https://github.com/tett23/golem/blob/main/docs/adr/0716-move-kanikosen-and-tempest-to-samples-and-release-sample-books.md) が決めたが、この ADR も RIP 入力を扱わない。
- RIP 入力を作るスクリプトとプロジェクトは、リポジトリに無い。`samples/surface-study/` には `manifest.toml` が無く、`samples/monet-catalog/manifest.toml` の対象は 50 点の図録の `[targets.pdf]` だけである。
- 見本の検査の記録（`surface-study/verification/*-head-report.json`、`monet-catalog/rip/verification/monet-finish-head-report.json`）の `tool` は、どれも `shem 0.1.0-rc12` である。
- `surface-study/verification/surface-cover-acrobat-pdfx4.txt` は、Acrobat の PDF/X-4 プリフライトで「PDF/X-4 エントリがないか、または正しくない」と「メタデータがない (XMP)」の 2 件のエラーを記録している。`surface-study/README.md` も、本文に 3 件、表紙に 2 件のエラーがあったと書いている。
- `monet-catalog/rip/verification/monet-acrobat-pdfx4.txt` は、`monet-rip.pdf` について `Errors=0; Warnings=0` である。

### Shem の版

- Shem で `Catalog Metadata stream is missing` を入れたコミットは `b91af5e`（2026-12-13、「Validate PDF/X-4 document identification and metadata」）で、これを含むタグは `v0.1.0-rc13`（2026-12-18）だけである（`git tag --contains b91af5e`）。`v0.1.0-rc12` は 2026-12-10 のタグである。
- Shem の仕様書（コミット `7055666` の `docs/specifications.md` の 217 行目と 236 行目から 243 行目。Shem の `main` の `d188bf9` では 255 行目と 274 行目から 281 行目）は、`shem rip` が製版の前に PDF/X-4 の規則を検査し、違反か判定不能があれば TIFF を公開しないこと、Catalog の XMP の PDF/X-4 宣言、文書の識別子、日付、題名を検査することを定める。
- Golem の CI が使う Shem は `scripts/visual/fetch-shem.sh` の 34 行目の `VERSION=0.1.0-rc9` で、この検査を持たない。

### 増分更新で識別を足した試し

三つの PDF は、どれも相互参照表を一つだけ持ち、相互参照ストリームとオブジェクトストリームを持たない（`startxref` が一つで、`/XRef` と `/ObjStm` が無い）。
トレーラーの `/ID` は、`surface-rip.pdf` と `surface-cover-rip.pdf` にはあり、`proof.pdf` には無い。
文書情報は、`surface-rip.pdf` が題名、作成者、主題、キーワード、作成アプリ、PDF の作成アプリ、二つの日付、`/Trapped /False` を持つ。
`surface-cover-rip.pdf` は題名（UTF-16 の `cover`）、PDF の作成アプリ（`Golem`）、二つの日付（`D:19700101000000Z`）だけを持ち、`proof.pdf` は PDF の作成アプリ（`pypdf`）だけを持つ。

POSIX の sh のスクリプト（`printf`、`head`、`tail`、`sed`、`awk`、`od`、`iconv`、`cmp`、`wc` を使う）で、元の PDF の後ろに増分更新を書き足した。
更新は、XMP のメタデータのストリーム、元の Catalog に `/Metadata` を足した新しい Catalog、元と同じ値に `/GTS_PDFXVersion (PDF/X-4)` と `/Trapped` を足した新しい文書情報、相互参照表、`/Prev` と `/ID` を持つトレーラーである。
元に無い値は、`proof.pdf` の題名を `水面の庭 加工版だけの校正`、`proof.pdf` の二つの日付を `1970-01-01T00:00:00Z`、`surface-cover-rip.pdf` と `proof.pdf` の `Trapped` を `False`、`proof.pdf` の `/ID` を元の PDF の SHA-256 の先頭 16 バイトとした。
`plates.json` の `pdfSha256` を新しい SHA-256 に直し、`job.json` の `dpi` だけを 8 に変えた写しで `shem rip` を実行した。

| RIP 入力 | 元の大きさ（バイト） | 更新後の大きさ（バイト） | 手元の `shem`（`7055666`） | `v0.1.0-rc13` の配布物 |
| --- | --- | --- | --- | --- |
| `surface-rip.pdf` | 1482596 | 1484734 | 終了コード 0、TIFF 84 枚 | 終了コード 0、TIFF 84 枚 |
| `surface-cover-rip.pdf` | 490009 | 491754 | 終了コード 0、TIFF 7 枚 | 終了コード 0、TIFF 7 枚 |
| `proof.pdf` | 601655 | 603369 | 終了コード 0、TIFF 21 枚 | 終了コード 0、TIFF 21 枚 |

`v0.1.0-rc13` の配布物は、`shem-v0.1.0-rc13-aarch64-apple-darwin.tar.gz` を取り、リリースの `SHA256SUMS` と照らしたもの（`shasum -a 256 -c` が `OK`）で、`shem --version` は `shem 0.1.0-rc13` である。
同じ配布物は、元の三つの PDF を、「`shem rip` の結果」の表と同じ違反（`pdfx4-declaration: Catalog Metadata stream is missing`）で拒み、終了コード 1 で終わった。
x86-64 の Linux の配布物 `shem-v0.1.0-rc13-x86_64-unknown-linux-musl.tar.gz` の SHA-256 は `38cf456046b114aa6f645803ac6b1d246a216ae95b0bc87140dd62156abebecb` で、`SHA256SUMS` と一致した。

### 結論

三つの PDF は、Golem の今のビルドの古い出力ではない。
リポジトリのどのビルドもこれらを作らず、作られたときから PDF/X-4 の識別を欠いていた。
Shem の検査が厳しくなったことで、その欠けが `shem rip` の失敗として表に出た。

## 実装すること

### 三つの RIP 入力に識別を足す

- 三つの PDF の後ろに増分更新を書き足し、PDF/X-4 の識別（Catalog の XMP メタデータの PDF/X-4 宣言、文書の識別子、日付、題名、`Trapped`、文書情報との一致、トレーラーのファイル ID）を足す。元の PDF のバイト列は、更新した PDF の先頭にそのまま残すので、ページの内容のストリーム、リソース、ページの箱、出力インテントは変わらない。
- 更新が定義するオブジェクトは、XMP のメタデータのストリーム、元の Catalog に `/Metadata` を足した Catalog、文書情報の三つだけとする。文書情報には、元の値と同じ値を、XMP にも同じ値を書く。元に無い値は、「増分更新で識別を足した試し」に書いた値とする。
- 識別を足す手順は、POSIX の sh で書く（`CONTRIBUTING.md` の `scripts/` の決まり）。どの RIP 入力にも使う手順を `scripts/samples/pdfx4-identify.sh` に置き、各 RIP 入力のディレクトリの `identify.sh` が、元の PDF の大きさと SHA-256、文書情報に書く値を渡して呼ぶ。
- 元の PDF は別のファイルとしてコミットせず、更新した PDF の先頭の、元の大きさのバイト列として持つ。`pdfx4-identify.sh` は、そのバイト列の SHA-256 が渡された値と等しいことを確かめてから、その後ろに更新を書き直すので、同じ値で何度走らせても同じバイト列になる。
- 更新した PDF の SHA-256 で、同じディレクトリの `plates.json` の `pdfSha256` を直す。
- `shem 0.1.0-rc13` 以降で `shem rip` と `shem rip-check` を走らせ直し、`verification/` の Shem の記録を置き換える。Acrobat の記録は、メンテナーが取り直す。
- 二つの見本の README の検査の結果の文を、新しい記録に合わせて直す。

### 毎晩、RIP 入力を `shem rip` に通す

- `scripts/samples/rip-inputs.sh` を足す。`samples/` の下で `plates.json` と `job.json` を持つディレクトリごとに、そのディレクトリのただ一つの PDF を RIP 入力として、同じディレクトリの `plates.json` と `job.json` で `shem rip` に通す。終了コードが 0 でないものの名前と標準エラー出力を出し、一つでもあれば失敗する。PDF が無いか二つ以上あるディレクトリも失敗にする。使う `shem` のパスは、`scripts/visual/check.sh` の 54 行目と同じく環境変数 `SHEM` で受け取る。
- `.github/workflows/samples-nightly.yml` に、このスクリプトを走らせるジョブ `rip-inputs` を足す。ジョブは、このワークフローの今の条件（`main` が前の成功から変わった日と、手で起動したとき）でだけ手順を走らせる。分版の時間をジョブ `books` の `timeout-minutes: 60` に数えないため、別のジョブにし、`timeout-minutes` を 120 とする。失敗は、ほかのジョブと同じく `ci-failure.yml` で issue に記録する（[root ADR 0706](https://github.com/tett23/golem/blob/main/docs/adr/0706-report-scheduled-ci-failures-and-budgets-in-issues.md)）。
- このジョブに使う Shem は、`v0.1.0-rc13` の `shem-v0.1.0-rc13-x86_64-unknown-linux-musl.tar.gz` とし、「増分更新で識別を足した試し」に書いた SHA-256 で確かめて取る。`scripts/visual/fetch-shem.sh` の版は変えない。

## 実装しないこと

- RIP 入力を Golem のプロジェクトから組み直すこと。今のリポジトリには、そのための原稿が無い。
- `scripts/visual/fetch-shem.sh` の版を上げること。visual の検査の結果が変わりうるので、別に決める。
- Shem の検査を緩めること。Shem の決定に属する。
- `monet-rip.pdf` を変えること。今の Shem で受け付けられる。

## 不変条件

- I1: `scripts/samples/rip-inputs.sh` が対象にする RIP 入力のどれも、固定した Shem の `shem rip` が終了コード 0 で終わる。
- I2: 識別を足した RIP 入力の先頭の、元の PDF の大きさのバイト列は、元の PDF と等しい。後ろの更新が定義するオブジェクトは、XMP のメタデータのストリーム、Catalog、文書情報だけである。
- I3: 各 `plates.json` の `pdfSha256` は、同じディレクトリの RIP 入力の SHA-256 と等しい。
- I4: `scripts/samples/rip-inputs.sh` は、`shem rip` が 0 でない終了コードで終わった RIP 入力が一つでもあれば、0 でない終了コードで終わる。

| 入力 | 期待 | 不変条件 |
| --- | --- | --- |
| RIP 入力が無い `samples/` | 終了コード 0、対象 0 件と出す | I1, I4 |
| 今の `monet-rip.pdf` だけ | 終了コード 0 | I1 |
| 今の `surface-rip.pdf` が一つ混ざる | 終了コード 1、`surface-rip.pdf` と `pdfx4-declaration` を出す | I4 |
| 識別を足した三つと `monet-rip.pdf` | 終了コード 0 | I1, I3 |
| 識別を足した `proof.pdf` と元の `proof.pdf`（601655 バイト） | 先頭の 601655 バイトが等しい | I2 |
| `pdfSha256` を一文字変えた `plates.json` | `shem rip` が失敗し、スクリプトが終了コード 1 | I3, I4 |

## 受けいれ条件

- A1: 識別を足した後の `samples-nightly.yml` の実行で、RIP 入力の手順が成功する。
- A2: 識別を足した三つの PDF で、Acrobat Pro の PDF/X-4 プリフライトの「PDF/X-4 エントリがないか、または正しくない」と「メタデータがない (XMP)」が出ない。

## テスト設計

- I4 は、`scripts/ci/test.sh` に `root ADR 0771 I4: …` という名前の検査を足し、一時ディレクトリに今の `surface-rip.pdf` と `monet-rip.pdf` の RIP 入力を写して確かめる。`shem rip` の代わりに、入力のファイル名に応じて決めた終了コードと標準エラー出力を返す偽の `shem` を `SHEM` で渡す。
- I1 と I3 は、`samples-nightly.yml` の手順 `root ADR 0771 I1, I3: …` で確かめる。I3 の違反は `shem rip` の失敗として出る。
- I2 は、`pdfx4-identify.sh` の中で、書き出した PDF の先頭を元の PDF と `cmp` で比べ、違えば `root ADR 0771 I2: …` と出して失敗する。更新に書くオブジェクトは、スクリプトが書く三つだけである。
- A1 は、nightly の結果で確かめる。失敗は `ci-failure.yml` が issue に記録する。
- A2 は、メンテナーが Acrobat Pro で確かめ、`verification/` の記録を置き換える。

## トレードオフ

識別を後から足す形にすると、RIP 入力の絵柄は変わらず、検査の記録の TIFF と比べやすい。
その代わり、RIP 入力は Golem が組んだ出力ではなく、Golem の PDF/X-4 の出力を確かめる見本にはならない。
Golem から組み直せば Golem の出力も確かめられるが、ReportLab で描いた 16 種の模様を Golem の原稿に移す作業が要り、この ADR の範囲を超える。

識別を増分更新で足すと、元の PDF は更新した PDF の先頭にそのまま残り、元の PDF を別にコミットしなくても、内容が変わらないことを `cmp` で確かめられる。
POSIX の sh のスクリプトは、PDF の全体を解釈せずに、トレーラー、相互参照表、Catalog だけを読んで更新を書けばよい。
その代わり、更新した PDF には、元の Catalog と文書情報が、参照されない古い版として残る。
また、スクリプトが読めるのは、相互参照表が一つで、暗号化が無く、Catalog が `/Metadata` を持たない PDF だけであり、ほかの PDF には使えない。

毎晩の検査は、`shem rip` が実際に分版するので時間がかかる。
`job.json` の `dpi` だけを 8 に変えた写しで `monet-rip.pdf` を分版すると、手元の macOS で実時間 5 分 28.83 秒（user 195.93 秒）かかった。
この計測は 96 dpi の分版と同時に走らせたもので、単独の時間は未計測である。
`job.json` の 96 dpi での時間は未計測であり、ジョブ `rip-inputs` の `timeout-minutes: 120` に収まるかは未確認である。
収まらなければ、ジョブの打ち切りが失敗として `ci-failure.yml` の issue に記録される。
`samples/monet-catalog/README.md` の 42 行目は、`monet-rip.pdf` の 96 dpi の試行を時間がかかったために中断したと書いている。
PR ごとの CI に入れず nightly に置くのは、この時間のためである。

## 参考文献

- [tett23/shem ADR 0101](https://github.com/tett23/shem/blob/main/docs/adr/0101-align-pdf-x4-decisions-with-golem.md)
- [tett23/shem ADR 0103](https://github.com/tett23/shem/blob/main/docs/adr/0103-check-pdf-x4-document-identification.md)
- [root ADR 0716](https://github.com/tett23/golem/blob/main/docs/adr/0716-move-kanikosen-and-tempest-to-samples-and-release-sample-books.md)
- [root ADR 0706](https://github.com/tett23/golem/blob/main/docs/adr/0706-report-scheduled-ci-failures-and-budgets-in-issues.md)
- ISO 15930-7:2010（PDF/X-4）
