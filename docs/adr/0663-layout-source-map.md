# ADR 0663: 組版結果から原稿の文字位置とページと段の対応表を出す

Status: superseded [{"part":"型とデータ構造 の Run の column と、run の役割の決め方","by":["docs/adr/0708-runs-outside-columns-and-copies-in-the-source-map.md"],"kind":"replace"}]

## 文脈

一行の原稿が複数の段やページにまたがると、行番号だけではどの文字から次の区画が始まるかを示せない。
Aleph が原稿をページと段に分けて編集できるよう、空の段も含めた配置と、本文が始まる文字位置を同じ組版結果から渡す。

## 調査した事項

[root ADR 0195](0195-page-start-positions-of-pdf.md) はページ先頭の位置を扱う。
[仕様書](../specifications.md) は CST が空白とコメントを保つと定める。
[ページ先頭の出力](../../modules/golem-typeset/src/Golem/Typeset/Pages.hs) は行と UTF-16 の列を返す。
[版面の定義](../../modules/golem-layout-spec/src/Golem/LayoutSpec.hs) は組み方向を持ち、`columnsFor` で奇数ページと偶数ページの段の矩形を選び分ける。

## 実装すること

### ファイルの形

`--source-map` で対象 PDF の隣に `layout-map.json` を追加する。
[root ADR 0662](0662-galley-output.md) の `--galley` は `--source-map` を含む。
既存の `pages.json` は変えない。

UTF-8 の JSON をキーの UTF-8 昇順、空白と末尾改行なし、整数は十進で書く。
版 1 は `version, pdfSha256, mode, inputs, pages, runs` を持つ。
mode は `galley` または `final` とする。
inputs は原稿、設定、フォント、拡張、組版器とその版を識別する論理名と内容の SHA-256 を論理名順に並べる。
原稿名はプロジェクト相対で区切りをスラッシュとし、大文字と小文字と Unicode の列を保つ。
ハッシュは小文字の十六進で出す。

### アルゴリズム（対応を作る手順）

評価前の CST でファイル、子の種類と同種の兄弟の 0 始まりの添字の列、原文の UTF-8 バイト半開区間を記録する。
同じ経路を校閲用の `anchor-v1` API で任意の選択範囲の最小包含ノードに対しても返す。
入力は原稿のバイト列と半開区間、結果は原稿の SHA-256、経路、ノード内の相対バイト範囲とする。
逆引きは現在の原稿と経路を受け、該当ノードの範囲か該当なしを返す。

最終レイアウト IR の読み順で、描画クラスタごとに `id,page,column,lineId,rect,sources,role` を runs に積む。
id は 0 からの通番、ページと段は 1 始まり、lineId は本文行の 0 始まりの通番とする。
本文以外の lineId は null とする。
role は `body,ruby,copy,generated` のいずれかとする。

sources は原稿名、開始と終了それぞれのバイト位置、行、UTF-16 列を原稿順に持つ。
行と列は 0 始まりで CRLF は一改行、バイト位置は改行変換前とする。
合字と縦中横は構成文字の範囲をまとめ、繰り返す見出しは同じ範囲を別の id で指す。
由来のない生成物の sources は空とする。

### ページと段の先頭文字

pages は PDF の物理ページ順に並べ、空白ページや生成物だけのページも省かない。
各ページに MediaBox、TrimBox、本文の組み方向と、そのページで実際に使った本文の段の矩形を記録する。
`columnRects` は [root ADR 0018](0018-multi-column-layout.md) の読み順に従い、横組みは左から右、縦組みは上から下とする。
配列の長さを段数とし、一段組は一要素、空の段も一要素とする。
図版や段抜き見出しの前後で同じ段が分かれても、別の段に数えない。

`firstRunByColumn` と `starts` は矩形と同じ長さで、添字は段番号から 1 を引いた値とする。
各段の読み順で、原稿由来の本文を含む最初の行を探し、その行で最初に原稿由来の文字を描く `body` の id を `firstRunByColumn` に置く。
柱、ノンブル、ルビの注、再掲、生成した行頭の装飾は起点にしない。
本文がない段では id と `starts` の要素をともに null にする。

`starts` には、そのクラスタの先頭文字に対応する原文の拡張書記素クラスタの直前を記録する。
行分割前から保持した文字ごとの原文位置を使い、段落や CST ノードの先頭への切り下げ、文字列の再検索、行長からの推定はしない。
合字と縦中横は読み順の最初の構成文字を使い、結合文字と絵文字の列を分割しない。
原文の先頭を一意に決められない場合は id を残して位置を null とし、後続の文字へずらさない。

`pageStart` は最初に id のある段の `starts` と同じ値とし、該当段がなければ null とする。
一段目が空で二段目から本文が始まる場合も、この位置を改ページに使う。
自動と明示の改段と改ページに同じ手順を適用し、命令の位置と、その後に組んだ本文の位置を区別する。

### 座標と公開

段の矩形と各 run の `rect` は回転前の PDF の既定ユーザー空間の絶対座標[左,下,右,上]とする。
塗り足しを差し引かず、各座標を 65536 倍して最近接偶数に丸める。
各行の先頭クラスタと同じ lineId の矩形をまとめれば行の位置を復元できる。
PDF と表を同じ組版結果から書き、失敗時には対応する組として公開しない。

## 実装しないこと

画像からの文字認識や生成物への近傍行の割り当ては行わない。

## 型とデータ構造

対応表の矩形は符号付き整数四つで表す。

```text
Rect = [Int; 4]
Position = {byte: Nat, line: Nat, column: Nat}
Source = {file: Text, start: Position, end: Position}
Run = {id: Nat, page: Nat, column: Nat, lineId: Nat | null, rect: Rect,
       sources: List<Source>, role: body | ruby | copy | generated}
Start = {file: Text, position: Position}
Page = {mediaBox: Rect, trimBox: Rect, writingMode: horizontal | vertical,
        columnRects: List<Rect>, firstRunByColumn: List<Nat | null>,
        starts: List<Start | null>, pageStart: Start | null}
LayoutMap = {version: 1, pdfSha256: Hex64, mode: galley | final,
             inputs: List<{name: Text, sha256: Hex64}>, pages: List<Page>, runs: List<Run>}
Anchor = {sha256: Hex64, path: List<{kind: Text, index: Nat}>, start: Nat, end: Nat}
```

## CLI の呼び出しとヘルプ

次の例で実行し、最後の行でヘルプを表示する。

```sh
golem build --target pdf --source-map
golem build --help
```

ヘルプの追加部分を示す。
`…` は既存のオプションを省略した箇所である。

```text
使い方: golem build … [--source-map]

  --source-map  PDF の隣に layout-map.json を出力する
  -h, --help  このヘルプを表示する
```

## 不変条件

- I1: 同じ入力を別ディレクトリで組んでも表のバイト列は等しい。
- I2: 全 sources と Start のバイト位置と行と列は同じ原文位置を指す。
- I3: 各ページの三つの段配列は同じ長さで、同じ添字が読み順で同じ段を表す。
- I4: null でない段とページの開始位置は、その区画の最初の原稿由来の本文文字の書記素境界に一致する。

| 入力 | 期待 | 不変条件 |
| --- | --- | --- |
| 空白ページ | 全段の矩形を残し、全ての先頭は null | I1, I3, I4 |
| 一段組の原稿一行が二ページにまたがる | 二ページ目の列は次の本文文字の直前 | I2, I4 |
| 三段で第一段が空 | 第二段とページの開始位置が一致 | I3, I4 |
| 先頭文字の由来が曖昧 | id を残し、開始位置は null | I4 |
| 一合字に二文字 | 二文字の範囲 | I2 |
| 絵文字と CRLF の次 | 次行の列 0 | I2 |
| 見出しの再掲 | 二つの id | I1, I2 |

## 受けいれ条件

- A1: 章の先頭がページ途中にある縦組みの二段組で、改段前後の文字から正しいページ矩形を得る。
- A2: 原稿の一行が二ページ以上にまたがる一段組と多段組で、対応表の開始位置から各ページと段の先頭文字を復元できる。

## テスト設計

`root_adr0663_a1_help` は上の実行例とヘルプを検査し、引数の不足と未知のオプションを拒むことを確かめる。

`root_adr0663_i1_bytes` で異なる作業場所と並列度の表を比較する。
`root_adr0663_i2_span` は結合文字、絵文字、ルビ、分割行を原文と照合する。
`root_adr0663_a1_columns` で明示改段と自動改段の矩形を PDF の描画位置と比較する。

`root_adr0663_i3_column_geometry` は奇数ページと偶数ページ、横組みと縦組み、一段、二段、三段と末尾の空段を最終配置と照合する。
`root_adr0663_i4_a2_first_character` は文字を識別できる原稿で明示と自動の改ページと改段を起こし、PDF で確認した先頭文字の原文位置を期待値として固定する。
同一行に同じ語が繰り返される例、結合濁点、絵文字、ルビ、先頭の空段と由来が曖昧な例を含める。
`--source-map` の有無で PDF と `pages.json` のバイト列も比較する。

## トレードオフ

クラスタ単位で逆引きできる分、表が大きくなる。

## 参考文献

なし
