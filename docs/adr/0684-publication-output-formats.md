# ADR 0684: 出版用の出力形式と仕様書に載せる対応範囲を定める

Status: accepted-pending

## 文脈

印刷所への入稿、長期保存、読み上げ、電子書籍の配信、発表資料への転用では、同じ原稿でも必要な出力形式が異なる。
利用者が選ぶ形式には、出力ターゲット、同じターゲットで指定する規格への適合宣言、配信先が要求する規格の版がある。
これらを一律に CLI のターゲットとして列挙すると、存在しない指定や、未実装の機能を案内してしまう。
将来、ADR と各モジュールのソースやテストから仕様書の「成果物」を作り直せるように、選択方法とその根拠を記録する。

## 調査した事項

コミット `13acde283` の [CLI](../../modules/golem-cli/app/Main.hs) と[ドライバー](../../modules/golem-driver/src/Golem/Driver.hs) では、PDF、画面用 PDF、EPUB、HTML、Markdown、プレーンテキストを選べる。
[PDF のメタデータ](../../modules/golem-pdf/src/Golem/Pdf/X4.hs) は出力条件に応じて PDF/X-4、PDF/A-2a、PDF/UA-1 の識別情報を書く。
[画面用 PDF の試験](../../modules/golem-driver/test/PdfScreenSpec.hs) はヘッダーの `%PDF-1.7` を確認する。
[タグ付き PDF の試験](../../modules/golem-driver/test/TaggedPdfSpec.hs) は PDF/A-2a の出力インテントがない場合と、PDF/UA-1 だけを指定した場合を区別する。

[EPUB のパッケージ処理](../../modules/golem-epub/src/Golem/Epub.hs) は EPUB 3.3 向けのパッケージ文書に `version="3.0"` と書く。
[EPUB 3.3 のパッケージ要素](https://www.w3.org/TR/epub-33/#sec-package-elem) はこの値を指定している。
この属性から EPUB 3.0 向けの互換出力の有無は判定できない。
調べた版に EPUB の版を選ぶ指定と PPTX の出力ターゲットはない。

`Markdown の出力処理`（ローカルの `13acde283`、`modules/golem-markdown/src/Golem/Markdown.hs`） はページの強制区切りを空文字列にする。
`root ADR 0606`（ローカルの `13acde283`、`docs/adr/0606-markdown-output-target.md`） の状態は調査時点で `superseded-pending` であり、[ロードマップ](../roadmap.md) には GitHub での表示確認が残っている。
出力コードの存在と閲覧環境での検証完了は別々に記録する。

## 実装すること

### 出力形式ごとの決定

次の表で既存の出力と v1.x に追加する出力を区別する。
既存の指定、既定のターゲット集合、HTML とプレーンテキストの出力を維持する。
一つの PDF に複数の適合宣言を含められるため、表の行数は生成ファイル数を表さない。

| 形式 | 選択方法または追加する機能 | 起案時の根拠と範囲 |
| --- | --- | --- |
| PDF/X-4 | `pdf` と `style.toml` の `[color]` の `intent` | [golem-pdf ADR 0002](../golem-pdf/adr/0002-pdf-x-4.md) による印刷用出力 |
| PDF/A | `[targets.pdf]` の `pdfa = "2a"` | [root ADR 0183](0183-tagged-pdf-and-pdf-a.md) の PDF/A-2a、出力インテントが必要 |
| PDF/UA | `pdf` または `pdf-screen` の設定で `pdfua = "1"` | [root ADR 0183](0183-tagged-pdf-and-pdf-a.md) と [root ADR 0431](0431-plain-pdf-1-7-target.md) の PDF/UA-1 |
| PDF 1.7 | `--target pdf-screen` | [root ADR 0431](0431-plain-pdf-1-7-target.md) の画面用出力 |
| EPUB 2.0.1 | 旧版の配信先向けにパッケージ文書、NCX の目次、本文を生成する | v1.x に追加する |
| EPUB 3 | EPUB 3.0 向けの互換出力を選べるようにする | v1.x に追加する |
| EPUB 3.3 | `--target epub` の既定の版を維持する | [golem-epub ADR 0001](../golem-epub/adr/0001-epub-packaging.md) の出力 |
| PPTX | 原稿から PowerPoint のスライドを生成する | v1.x に追加する |
| Markdown | `--target markdown` または `[targets.markdown]` | `root ADR 0606`（ローカルの `13acde283`、`docs/adr/0606-markdown-output-target.md`） の GFM と埋め込み HTML、手動確認が残る |

### 追加する出力と省略の扱い

EPUB 3 と EPUB 3.3 を別々に指定する用途には、前者を EPUB 3.0 の読書環境向けとする。
既定版を変えず、各版で使えるメタデータ、目次、本文、スタイルを選ぶ。
EPUB 2.0.1 では章の順序と目次の移動先を保ち、対象の版で表現できない縦組み、ルビ、数式の扱いを版別の ADR で決める。

PPTX では見出し、本文、図版と表を原稿の読み順に従ってスライドに配置する。
Markdown では GFM と既存の埋め込み HTML で表現できるものを残す。
どちらも表現できない装飾やページ制御だけを理由に本文を消さず、描画できない部分を省く。
本文や図版の欠落、入力の破損、変換処理の失敗は、未対応の装飾の省略と区別する。

追加する EPUB の版と PPTX の CLI、設定形式、出力パス、検証方法はそれぞれ着手時の ADR で決める。
パッケージ内の順序、識別子、日時と圧縮条件を固定し、[root ADR 0361](0361-epub-byte-determinism.md) のようにバイト一致を確かめる。

### 仕様書を再生成するときの根拠

形式ごとに、対象のリビジョンで有効な ADR とその修正先、CLI と設定の定義、出力処理、対応する試験を照合する。
この表の起案時の記述だけで実装済みと判定しない。
未実装の形式はロードマップに残し、出力が存在しても手動確認が残る場合は、確認できた範囲だけを仕様書に書く。
根拠が食い違う場合は対象の形式と食い違った箇所をレビューに回す。
適合宣言、検証器が検査した範囲、実機での確認結果を区別する。

## 実装しないこと

PDF/A と PDF/UA の全ての版への対応や、全出力の規格適合を保証しない。
この ADR では仕様書を生成するツール、生成用のファイル形式、CI への組み込み方を決めない。

## 不変条件

- I1: 版を指定しない既存の入力が選ぶ出力形式と EPUB の版は変更前と一致する。
- I2: 同じ入力、指定、組版器と圧縮ライブラリの版から同じ出力バイト列を得る。
- I3: 省略対象の装飾だけが異なる原稿では、PPTX と Markdown に残る本文の文字列と読み順が等しい。
- I4: 仕様書の現在の出力一覧には、提案だけを根拠にした形式が一つもない。

| 入力 | 期待 | 不変条件 |
| --- | --- | --- |
| EPUB の版を指定しない | EPUB 3.3 を生成 | I1 |
| 同じ本を別の作業先で二度生成 | 形式ごとに全バイトが一致 | I2 |
| 未対応の装飾内に本文が一文字 | 本文一文字が残る | I3 |
| 提案だけがあり出力処理のない形式 | 予定にだけ掲載 | I4 |
| 出力処理があり手動確認だけが残る形式 | 出力範囲と未確認事項を区別 | I4 |

## 受けいれ条件

- A1: 既存の指定で作った PDF の版と宣言、EPUB の版、Markdown の省略内容を、各形式の根拠と照合できる。
- A2: 追加する EPUB の各版で目次から同じ章へ移動でき、PPTX を PowerPoint で開いて見出しと本文を読み順に確認できる。

## テスト設計

`root ADR 0684 I1, A1: existing outputs` は既存のターゲット選択、出力インテントの有無、各宣言、EPUB の目次と本文、Markdown の改ページ省略を検査する。
`root ADR 0684 I2: repeatable packages` は時刻と作業先を変えて EPUB と PPTX の全バイトを比較する。
`root ADR 0684 I3: preserve text` は空の装飾、一文字、複数段落を囲む装飾を省いた結果を比較する。
`root ADR 0684 I4: evidence for published formats` は提案だけの形式と手動確認が残る形式を使い、現在の出力一覧に載せる範囲を検査する。
A2 は各版の検証器でパッケージを検査した後、メンテナーが読書環境と PowerPoint の版、開いた見本、目次の移動先と表示結果を記録する。

## トレードオフ

出力形式を版ごとに選べると、配信先の制約に合わせて同じ原稿を使える。
その分、目次、リンク、装飾の省略と再現性を版ごとに検査する必要がある。

## 参考文献

- [W3C, EPUB 3.3, The package element](https://www.w3.org/TR/epub-33/#sec-package-elem)
- [EPUB パッケージの試験](../../modules/golem-epub/test/PackageSpec.hs)
- `Markdown の試験`（ローカルの `13acde283`、`modules/golem-markdown/test/Main.hs`）
