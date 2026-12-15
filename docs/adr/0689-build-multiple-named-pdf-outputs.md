# ADR 0689: 一度のビルドで名前付き PDF を複数書き出す

Status: superseded [{"part":"名前付きの出力を置き換える手順","by":["docs/adr/0715-replace-named-pdf-outputs-on-windows.md"],"kind":"supplement"}]

## 文脈

一冊から印刷所に渡す PDF/X-4、閲覧用 PDF、別工程に渡す PDF 2.0 をまとめて作りたい。
同じ設定を書き換えてビルドを繰り返すと、渡すファイルと、そのファイルに使った設定を対応させにくい。

## 調査した事項

[ドライバー](../../modules/golem-driver/src/Golem/Driver.hs) は `pdf` と `pdf-screen` を別のターゲットとして受け取る。
二つを一度に選ぶと、[root ADR 0431](0431-plain-pdf-1-7-target.md) に従って組版結果を共有し、別のディレクトリに書く。
[root ADR 0684](0684-publication-output-formats.md) は、一つの PDF が複数の適合宣言を持てることと、生成するファイルの数を区別する。
[root ADR 0686](0686-select-pdf-2-0-output.md) は `pdf` と `pdf-screen` のそれぞれで版を選べるようにするが、同一ターゲットの版と適合宣言を複数組にはできない。
印刷用の出力インテントは `style.toml` にあり、既存の `pdf` はその有効化を PDF/X-4 の出力条件に使う。

## 実装すること

### 名前と設定

`manifest.toml` の `[pdf-outputs.<name>]` に、一つの PDF の元になるターゲットと上書きする設定を書く。
名前は小文字の英字で始まり、小文字の英字、数字、ハイフンからなる。
名前はディレクトリ名になるため、`con`、`prn`、`aux`、`nul`、`com1` から `com9`、`lpt1` から `lpt9` を拒む。
同名の定義や `pdf` と `pdf-screen` 以外の `from` はエラーにする。

設定を省略した項目は元のターゲットから継承する。
`pdf-version` は `"2.0"` で版を選び、`"default"` で元のターゲットの既定版に戻せる。
`pdfa` と `pdfua` に `"none"` を書けば、対応する適合宣言の継承を解除する。
`from = "pdf"` で `intent = "none"` を書けば、その出力が使う印刷用の出力インテントを解除する。
`from = "pdf-screen"` では `pdfa = "2a"` と `intent` を指定できない。
解除はその出力だけに適用し、`style.toml` の原稿設定や別の出力に伝えない。
[root ADR 0686](0686-select-pdf-2-0-output.md) の版と適合宣言の整合性は、継承と解除を解決した後で検査する。

```toml
[pdf-outputs.press]
from = "pdf"
pdf-version = "default"
pdfa = "2a"

[pdf-outputs.exchange]
from = "pdf"
pdf-version = "2.0"
intent = "none"
pdfa = "none"
pdfua = "none"

[pdf-outputs.reader]
from = "pdf-screen"
pdf-version = "default"
pdfua = "1"
```

### 選択、組版、公開

`--target pdf:<name>` で名前付きの出力を選ぶ。
同じ名前を複数回渡した場合は一つにまとめ、存在しない名前は出力を始める前に拒む。
既存のターゲット名と `--target` を省いたときの対象は現行どおりとし、名前付きの出力は明示的に選ぶ。
出力固有の diagnostics とビルド結果には対象の名前を含める。

書き出す前に選択をそれぞれ解決し、出力先と設定に衝突がないか確かめる。
同じ組版入力と組版に影響するオプションを持つ出力では、評価と組版の結果を共有する。
版、適合宣言、書き出しでだけ参照する出力インテントといった値は、PDF を生成して検査する段階で取り替える。
座標を変える別の組版設定を扱うようになったら、組版に影響する入力が等しい出力だけを共有する。

完成した PDF は `build/pdf-outputs/<name>/` に、元のターゲットと同じファイル名で書く。
文書 ID は同じ本の出力で共有し、インスタンス ID の入力に出力名と解決した設定を含める。
`pages.json` は元のターゲットが書く場合に、同じ名前付きディレクトリへ書く。
[root ADR 0663](0663-layout-source-map.md) の `--source-map` が使える場合は、対応する PDF の隣に `layout-map.json` を書く。
同じディレクトリに別の出力の PDF や対応表を置かず、対応表は実際の PDF のハッシュを持つ。

書き出し時の失敗と前回の出力の扱いは、既存の dev と prod の規則を名前付きのディレクトリごとに適用する。
共有する組版が成功したときは、一つの出力が失敗しても、別の出力の書き出しを続ける。
失敗した名前を結果に記録し、要求した出力が一つでも失敗すれば `build` は非ゼロで終わる。

`golem preflight --target pdf:<name>` は、同じ設定を解決し、選んだ一つの出力を検査する。
ターゲットを省いたプリフライトは現在の対象を検査する。
版と適合宣言は PDF の実体と照合して、出力形式の一覧に検査結果を記録する。

## 実装しないこと

名前付き出力ごとに別の原稿や判型を設定すること、外部 ICC プロファイルを名前付き出力で切り替えること、新しい適合規格を追加することは対象外とする。

## 型とデータ構造

名前付き出力は、元のターゲットと差分を持つ。
`Inherit` は設定を省いた状態を表す。

```text
PdfBase = Pdf | PdfScreen
PdfOutput = {from: PdfBase,
             version: Inherit | DefaultVersion | Pdf20,
             pdfa: Inherit | None | PdfA2a,
             pdfua: Inherit | None | PdfUa1,
             intent: Inherit | None}
Target = ExistingTarget | NamedPdf(Name)
```

## CLI の呼び出しとヘルプ

三つの PDF を組み、そのうち入稿用を検査する。

```sh
golem build --target pdf:press --target pdf:exchange --target pdf:reader
golem preflight --target pdf:press
golem build --help
golem preflight --help
```

```text
使い方: golem build … [--target TARGET]…

  --target TARGET          出力の種類または pdf:<名前> を選ぶ（複数指定可）

使い方: golem preflight … [--target pdf:<名前>]

  --target pdf:<名前>      名前付き PDF の設定でプリフライトする
```

## 不変条件

- I1: 既存の指定が生成する出力のパスとバイト列は、名前付き出力を追加しても変わらない。
- I2: 成功した各 PDF とその対応表は、同じ名前の設定で単独で組んだ場合とバイト列が一致する。
- I3: 版と適合宣言は解決した設定と一致し、同じビルドのほかの PDF に移らない。
- I4: 再利用した組版の結果は、各出力で個別に求めた結果と一致する。
- I5: 失敗した出力のファイル管理はその名前のディレクトリに限られ、全体の終了コードは失敗を表す。

| 入力 | 期待 | 不変条件 |
| --- | --- | --- |
| 名前を定義し `--target` を省略 | 従来のビルドと同じターゲットとバイト列 | I1 |
| `pdf:press` を二度指定 | 名前付きの出力は一つ | I2 |
| `press` と `exchange` を同時に指定 | 同じ本から PDF/X-4 と適合宣言のない PDF 2.0 を別々に出力 | I2, I3, I4 |
| 出力先に書けない名前と書ける名前 | 成功した PDF を残し、失敗した名前と非ゼロ終了を確認 | I5 |

## 受けいれ条件

- A1: 一つの `golem build` で上の三つの PDF を作り、各ヘッダー、適合宣言、出力先を読み戻して分けられる。
- A2: 組版を共有するケースで、同時出力と個別出力のバイト列が一致し、組版が一度だけ行われることを記録で確かめられる。
- A3: 一つの出力の書き出しを失敗させ、成功した PDF とその対応表を使える。名前付きのプリフライトが、同じ名前でビルドしたときの条件を使う。

## テスト設計

`root_adr0689_i1_legacy` は、既定の出力と `--target pdf --target pdf-screen` で既存の成果物をバイト比較する。
`root_adr0689_i2_named` は、名前の重複、予約名、未定義名、ターゲットの指定順、同じ出力の重複指定を検査する。
`root_adr0689_i3_profiles` は設定例の三つを生成し、版、XMP、出力インテントの有無と名前付きのプリフライトを照合する。

`root_adr0689_i4_shared_layout` は組版の呼び出し回数を計測し、それぞれを単独で組んだときの PDF と対応表をバイト比較する。
`root_adr0689_i5_publication_failure` は名前付きの一つだけを書けない状態にし、dev と prod の結果、残るファイル、終了コードを照合する。

## トレードオフ

出力名で設定と成果物を対応させるので、同じ組み合わせを自動処理で再実行できる。
名前付きの設定と CLI の対応を決める分、単に同じコマンドを繰り返す場合より設定が増える。

## 参考文献

- [root ADR 0431](0431-plain-pdf-1-7-target.md)
- [root ADR 0663](0663-layout-source-map.md)
- [root ADR 0684](0684-publication-output-formats.md)
- [root ADR 0686](0686-select-pdf-2-0-output.md)
- Microsoft, [Naming Files, Paths, and Namespaces](https://learn.microsoft.com/en-us/windows/win32/fileio/naming-a-file)。Windows の予約デバイス名の規則。
