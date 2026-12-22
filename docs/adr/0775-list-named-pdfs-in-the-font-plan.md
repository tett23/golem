# ADR 0775: フォントを確かめるビルドの計画に名前付き PDF を載せる

Status: accepted-pending

## 文脈

名前付き PDF は、`manifest.toml` の `[pdf-outputs.<名前>]` で設定し、`golem build --target pdf:<名前>` で作る PDF である（[root ADR 0689](0689-build-multiple-named-pdf-outputs.md)）。
フォントの使用を確かめてから成果物を書くビルドは二つあり、この ADR では [root ADR 0773](0773-write-the-source-map-in-font-checked-builds.md) と同じ名前で呼ぶ。

- 許可を経るビルド: `golem build --font-approval --staging-dir DIR`。フォントの計画を出し、呼び出し側が許可してから作業先に書く（[root ADR 0591](0591-build-with-externally-approved-font-inputs.md)）。
- ktav で確かめるビルド: `--check-font-licenses` か、`manifest.toml` の `check = "ktav"` で選ぶ。同じ計画の各フェイスを ktav に問い合わせてから `build/` に書く（[root ADR 0592](0592-use-ktav-font-permissions-in-standalone-builds.md)）。

しかし、名前付き PDF は計画に載らず、許可を待たずに書かれる。
そのため、使用を許されていないフォントを埋め込んだ PDF が、検査を求めたビルドから出る。
この ADR は、名前付き PDF を計画に載せ、ほかのターゲットと同じ検査を通すことを決める。

## 調査した事項

コードは `c2393f890` を読み、[8b67d9a7a](https://github.com/tett23/golem/commit/8b67d9a7a99b7aa81cbea145d421d487b136ce85) をビルドした golem を動かした。
使った本は、Source Sans Pro だけを使い、`bunko`（`from = "pdf"`）と `shinsho`（`from = "pdf-screen"`）を定義している。

### 許可を経るビルド

| ターゲット | 計画の `targets` | 計画の `fonts` | `approved: false` を返した後の作業先 |
| --- | --- | --- | --- |
| `pdf` | `pdf` | `pdf` の一件 | 空 |
| `pdf:bunko` | 空 | 空 | `bunko` の PDF と `pages.json` |
| `pdf`、`pdf:bunko`、`pdf:shinsho` | `pdf` | `pdf` の一件 | `bunko` と `shinsho` の PDF、`bunko` の `pages.json` |

- 終了コードは、`approved: false` では三つとも 1、`true` では三つとも 0 だった。手元の `golem 0.1.0-rc4` でも、この表と終了コードは同じだった。`pdf:bunko` の PDF には、サブセットにした SourceSansPro-Regular が埋め込まれていた。
- ビットマップの絵文字を足すと、`pdf` は G08132 で止まり、`pdf:bunko` は空の計画を出して、許可の後に PDF を書いた。画像として描くフォントを拒む検査（[root ADR 0596](0596-draw-colr-glyphs-in-pdf.md)）も通っていない。
- `pdf:bunko` と、設定に誤りのある名前付き PDF を一緒に選ぶと、計画を出さず、何も書かなかった。確かめないビルドは、同じ指定で `bunko` を書いた。

原因は、`writeTargets` が名前付き PDF をほかのターゲットから分け（[Driver.hs:1589](https://github.com/tett23/golem/blob/c2393f8905d617cc15f494fb10f4fed37f138549/modules/golem-driver/src/Golem/Driver.hs#L1589)）、計画にはほかのターゲットだけを渡し（[Driver.hs:1716](https://github.com/tett23/golem/blob/c2393f8905d617cc15f494fb10f4fed37f138549/modules/golem-driver/src/Golem/Driver.hs#L1716)）、許可の結果を見ずに名前付き PDF を書くこと（[Driver.hs:1733](https://github.com/tett23/golem/blob/c2393f8905d617cc15f494fb10f4fed37f138549/modules/golem-driver/src/Golem/Driver.hs#L1733)）である。

### ktav で確かめるビルド

- 必ず失敗する ktav を渡すと、`pdf` は終了コード 1 で止まった。`pdf:bunko` は ktav を一度も呼ばず、終了コード 0 で PDF を書いた。`--check-font-licenses` と `check = "ktav"` のどちらでも同じだった。
- `build/pdf-outputs/bunko/` があると、すべてを許す ktav でも、`pdf:bunko` と `pdf:shinsho` のビルドは G08126（`createDirectory: already exists`）で止まった。残す出力をターゲットの名前で見分けるので（[FontLicense.hs:204-215](https://github.com/tett23/golem/blob/c2393f8905d617cc15f494fb10f4fed37f138549/modules/golem-cli/app/Golem/Cli/FontLicense.hs#L204-L215)）、`pdf-outputs` をフォルダごと写そうとして、作業先の同じフォルダとぶつかる。
- `checkFont` は、`pdf:<名前>` を知らない用途として拒む（[FontLicense.hs:106-113](https://github.com/tett23/golem/blob/c2393f8905d617cc15f494fb10f4fed37f138549/modules/golem-cli/app/Golem/Cli/FontLicense.hs#L106-L113)）。計画に載せるだけでは、名前付き PDF を一つも作れなくなる。

### 計画を読む側

Aleph は、計画の `version` が 1 でなければ拒み、`targets` が自分の頼んだターゲットに含まれるかを確かめる（[font_output.rs:510-517](https://github.com/tett23/aleph/blob/079ea463b8b56536304012a09c9dc879ff11d2be/src-tauri/src/font_output.rs#L510-L517)）。
`pdf:<名前>` は、`targets` でもフォントの `target` でも PDF として受ける（[font_output.rs:351-352](https://github.com/tett23/aleph/blob/079ea463b8b56536304012a09c9dc879ff11d2be/src-tauri/src/font_output.rs#L351-L352)、[:505](https://github.com/tett23/aleph/blob/079ea463b8b56536304012a09c9dc879ff11d2be/src-tauri/src/font_output.rs#L505)）。

## 案の比較

| 案 | 判断 |
| --- | --- |
| (a) `targets` と `fonts` に `pdf:<名前>` を載せ、`version` は 1 のままにする | 採る |
| (b) 同じ内容で `version` を 2 にする | 今の Aleph が `pdf` だけのビルドまで拒むので採らない |
| (c) 元のターゲット（`pdf` か `pdf-screen`）の項目として載せる | どの PDF に埋め込むかが分からず、頼んでいないターゲットが載るので採らない |
| (d) 二つのビルドで名前付き PDF を拒む | 検査を求める本で名前付き PDF を作れなくなるので採らない |

## 実装すること

- 計画の `targets` に、選んだ名前付き PDF を `pdf:<名前>` の形で載せる。`fonts` には、名前付き PDF ごとに、その PDF が埋め込むフェイスを一件ずつ載せる。項目の `target` は `pdf:<名前>`、`use` は今の PDF と同じ `pdf-subset` か `pdf-whole` とする。
- 計画の `version` は 1 のままとする。増えるのは `target` の値だけで、その値は `pdf:<名前>` を頼んだ呼び出し側にだけ届くためである。
- 二つのビルドは、選んだすべての PDF を組み、埋め込むフォントを集めてから、一つの計画を出す。許可を受けるまで、どのターゲットのファイルも書かない。G08132 の検査は、名前付き PDF にも当てはめる。
- 選んだターゲットの一つでもエラーで作れないときは、全体を止め、何も残さない。計画を出す前にエラーが分かれば、計画も出さない。
- `checkFont` は、`pdf:<名前>` の項目を `pdf` と同じ用途で ktav に問い合わせる。
- ktav で確かめるビルドの公開では、選んだ出力のフォルダを `targetOutputDir` で決め、そのフォルダだけを入れ替える。`build/pdf-outputs` か選んだ出力のフォルダの場所に、フォルダでないものがあれば、G08126 で止める。
- `docs/specifications.md` の「外部からフォントの使用を確認するビルド」と「単体ビルドのフォント許諾」の節と、`docs/diagnostics/08.md` の G08132 に、名前付き PDF の扱いを書く。

[root ADR 0689](0689-build-multiple-named-pdf-outputs.md) の「一つの出力が失敗しても、別の出力の書き出しを続ける」は、確かめないビルドの規則として残る。
二つのビルドは、全体を一つの計画として許可を受けるので（[root ADR 0591](0591-build-with-externally-approved-font-inputs.md)）、一部だけを成果物にしない。

## 実装しないこと

- 確かめないビルドの名前付き PDF の書き方と、[root ADR 0715](0715-replace-named-pdf-outputs-on-windows.md) の置き換えの手順を変えること。
- `--galley` を ktav の検査に通すこと。`check = "ktav"` の本でも、`--galley` は ktav を呼ばずに `build/galley/` に書いた（[Main.hs:522-523](https://github.com/tett23/golem/blob/c2393f8905d617cc15f494fb10f4fed37f138549/modules/golem-cli/app/Main.hs#L522-L523)）。ゲラの扱いは別の ADR で決める。

## 型とデータ構造

計画の JSON の項目は増えない。
`renderNamedPdfOutputs` は PDF ごとに `[PdfFontUse]` も返し、`fontPlan` は PDF のフォントを `[(Target, PdfFontUse)]` で受け取る。

## 不変条件

- I1: 計画の `targets` は、そのビルドが許可の後に書くターゲットの集合と等しく、重複が無い。
- I2: 計画のうち `target` が `pdf:<名前>` の項目のフェイスの集合は、その PDF に埋め込まれたフェイスの集合と等しい。
- I3: 許可が届かないか、選んだターゲットの一つでもエラーで作れなければ、作業先は空で、終了コードは 0 でない。
- I4: 二つのビルドが書く名前付き PDF と `pages.json` は、確かめないビルドが同じ引数で書くものとバイト列が等しい。
- I5: ktav で確かめるビルドは、計画のすべての項目を ktav に問い合わせ、一つでも許されなければ `build/` を変えない。
- I6: ktav で確かめるビルドが成功したとき、`build/` のうち選んだ出力のフォルダの外は、前とバイト列が等しい。
- I7: 名前付き PDF を選ばないビルドの計画（`planId` を除く）と成果物は、この変更の前と等しい。

| 入力 | 期待 | 不変条件 |
| --- | --- | --- |
| `pdf:bunko` を一度、または二度書いて許可する | `targets` は `pdf:bunko` 一つで、`fonts` は一件 | I1, I2, I4 |
| `pdf`、`pdf:bunko`、`pdf:shinsho` を許可する | 計画は一つで、`targets` は三つ、`fonts` は三件 | I1, I2, I4 |
| すべての字をパスに変換した `pdf:bunko` | `targets` に載り、`fonts` は空 | I1, I2 |
| `html` と `pdf:bunko` を拒む、別の `planId` を返す、標準入力を閉じる | 作業先は空 | I3 |
| ビットマップの絵文字を使う `pdf:bunko` | 計画を出さず、G08132 で止まる | I3 |
| `pdf:bunko` と、設定に誤りのある名前 | 計画を出さず、何も書かない | I3 |
| ktav が `pdf` を許し、`pdf:bunko` のフェイスを拒む | `build/` は変わらない | I5 |
| `build/pdf-outputs` が通常のファイル | G08126 で止まり、`build/` は変わらない | I5 |
| `bunko` があり、`pdf:bunko` か `pdf:shinsho` を作る | 選んだほうだけが新しくなる | I6 |
| `pdf`、`html`、`epub` を選ぶ | 計画と成果物は変更の前と同じ | I7 |

## 受けいれ条件

- A1: `[pdf-outputs.bunko]` のある本を、必ず失敗する ktav と `--check-font-licenses --target pdf:bunko` でビルドすると、終了コード 1 で終わり、`build/pdf-outputs/` はできない。
- A2: [aleph ADR 0332](https://github.com/tett23/aleph/blob/main/docs/adr/0332-publish-named-pdfs-after-their-font-check.md)（提案中）を実装した Aleph で `pdf:bunko` をビルドすると、`build/pdf-outputs/bunko/` に PDF ができる。

## テスト設計

- I1 から I7 は、`modules/golem-cli/test/CommandsSpec.hs` の許可のテストと偽の ktav のテストに、表の行ごとに足す（`root_adr0775_i1_i2_named_plan` など）。I2 は、書いた PDF の FontDescriptor の名前を、計画の `path` のフォントと比べる。I5 と I6 は、ktav に渡した引数の記録と、`build/` の全ファイルの SHA-256 を比べる。
- A1 は `root_adr0775_a1_…` として自動で確かめ、A2 は macOS の Aleph で手で確かめる。

## トレードオフ

- 二つのビルドは、許可を待つあいだ、選んだすべての PDF を組んだ結果をメモリーに持つ。
- 同じフェイスでも、名前付き PDF の数だけ項目と ktav の呼び出しが増える。代わりに、拒まれた理由を PDF の名前つきで示せる。
- 検査を通らずに名前付き PDF を作れていた本は、フォントの許可が無ければ止まる。検査を求めた設定のとおりに動くようになった結果なので、移行の期間は置かない。

## 参考文献

なし
