# ADR 0669: 組み込んだ Emet で実用レシピを検査する

Status: accepted-pending

## 文脈

本の一部に拡張を導入するとき、最小の原稿と期待出力を一緒に試せるようにする。

## 調査した事項

`root ADR 0659`（ローカルの `13acde283`、`docs/adr/0659-embed-tett23-emet.md`）は採択済みで実装を待つ。
同案は組み込みの前提を P1 から P9 としている。
`root ADR 0604`（ローカルの `13acde283`、`docs/adr/0604-gather-samples-in-extensions-and-add-kunojiten.md`）は見本を extensions に集める。

## 実装すること

### 統合の判定

各レシピは同梱する Emet と同じ版で検証する。
固定した Emet と mimoid の組について P1 から P9 の判定、C ABI、Wasm の呼び戻し、純粋関数の新旧比較を別々に記録する。
未達の項目があれば組み込み完了と表示しない。
組み込みの順序と diagnostic は `root ADR 0659`（ローカルの `13acde283`、`docs/adr/0659-embed-tett23-emet.md`）に従う。

### サンプルと再利用する関数の目録

配布する .emet の原本は `extensions/` 直下に一つずつ置く。
既存の numbers.emet、dates.emet、text.emet、colophon.emet と糖衣構文フィルタも同じ目録に載せる。
`extensions/recipes/<id>/` には呼び出す .gm、最小の style.toml、期待する意味論 IR と失敗例を置き、目録から原本を相対パスで参照する。
`extensions/recipes.toml` の各項目に用途、ライセンス、必要な権限、依存する関数と入力ごとの SHA-256 を記す。
配布時は ID の UTF-8 バイト順で項目を読み、依存先を含めて同じパスを一度だけ複製する。
ID の重複、依存の循環、領域外を指すパス、ハッシュの不一致は配布前に報告する。

### 組版結果の比較

技術書のコード一覧、図の座標とキャプション、表の見出しと合計、数の糖衣構文フィルタを一例ずつ用意する。
各例は入力を一つ変えたときにどの出力が変わるかを示す。
純粋な変換はファイル、時計、乱数に触れず、許可のないエフェクトは読み込み時に拒む。
各例をネイティブと Wasm で型検査し、同じ入力に対する IR の CBOR と diagnostic のコード、位置を比較する。
Aleph の用途別ライブラリは検査済みの同じ目録を同梱にも後日の取得にも使えるようにする。
CI は目録と全参照先をテスト入力に分類する。

## 実装しないこと

組み込み言語をもう一つ定義せず、実行時に外部のコンパイラを取得しない。

## 型とデータ構造

```text
Catalog = {version: Text, recipes: List<Recipe>}
Recipe = {id: Text, purpose: Text, source: RelativePath, requires: List<Text>,
          license: Text, permissions: List<Text>, files: Map<RelativePath, Hex64>}
```

requires は目録の ID を参照し、files は source と見本の全入力を含む。

## 不変条件

- I1: レシピを複製しても入力が同じなら出力の CBOR は等しい。
- I2: 未許可のエフェクトを含むレシピは本番用の見本に入らない。
- I3: 目録の各 ID から原本が一つに決まり、複製先の全ファイルのハッシュが目録と一致する。

| 入力 | 期待 | 不変条件 |
| --- | --- | --- |
| 純粋な空表 | 両経路で同じ IR | I1 |
| 未使用の枝に禁止操作 | 読み込み拒否 | I2 |
| 一例の検査欠落 | 同梱保留 | I2 |
| 二例から同じ関数を参照 | 原本を一つだけ複製 | I3 |
| 依存が循環 | 配布を停止 | I3 |

## 受けいれ条件

- A1: 四例を新規プロジェクトへ一つずつ移して、記載された出力と diagnostic を再現できる。

## テスト設計

`root_adr0669_i1_examples` は四例の CBOR を比較する。
`root_adr0669_i2_effects` は未使用の枝と検査漏れを試す。
`root_adr0669_i3_catalog` は共有、重複、循環、領域外参照と改変を試す。
`root_adr0669_a1_copy` は空の作業場所へ見本のファイルだけを移して実行する。

## トレードオフ

実行ファイルと同じ例を掲載できる一方、公開 API の変更時に例も移行する必要がある。

## 参考文献

なし
