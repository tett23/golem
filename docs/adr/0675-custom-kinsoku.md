# ADR 0675: 行頭と行末の禁則を名前付きの集合で調整する

Status: superseded-pending [{"part":"golem kinsoku の版 2 の選択の表記、キーの順、拒むときの出力と終了コード","by":["docs/adr/0707-fix-the-kinsoku-snapshot-contract.md"],"kind":"supplement"}]

## 文脈

書籍ごとに行頭へ置きたくない記号を追加し、一部の段落だけで解除したい。

## 調査した事項

[仕様書](../specifications.md#golem-kinsoku) の `golem kinsoku` は strict と loose、ぶら下げを返す。
[root ADR 0417](0417-print-resolved-kinsoku-settings.md) の既存 JSON を読むエディタがある。

## 実装すること

### style.toml

```toml
[kinsoku-sets.book]
start-add = ["★"]
start-remove = ["ー"]
end-add = ["※"]
end-remove = []

[composition]
kinsoku = "strict"
kinsoku-set = "book"
```

集合名は `[a-z][a-z0-9-]*` に一致するものに限り、解除を表す `none` は予約する。
不正な名前と `[kinsoku-sets.none]` の定義は G03395 とし、未知の参照と理由を分ける。

名前付き集合は行頭と行末それぞれに追加と解除の配列を持つ。
配列の要素は改行を除く一つの拡張書記素とし、正規化せず原文で照合する。
既存の strict または loose の結果から解除し、追加を適用する。

段落スタイルの kinsoku-set は継承後に本の選択を置き換え、none は既定の強さだけに戻す。
未知名を G03395、同じ側の追加と解除の競合を G03396、不正な要素を G03397 とする。
集合の未指定は既存の結果を保つ。

### アルゴリズム（改行候補）

候補の直後が行頭禁止、直前が行末禁止ならその候補を除く。
既存の空白越しの判定と明示ハイフンの規則にも同じ集合を渡す。
解除は他の分離禁止、書記素内部、明示改行、強制配置の規則を変えない。
縦横の本文、表、フレームと続きの枠で同じ判定を使う。

`golem kinsoku --schema 2` は集合と段落別の選択、解決した追加と解除を UTF-8 順で返す。
`--snapshot-stdin` を併用すると、標準入力の UTF-8 JSON から版を表す整数 revision と、プロジェクト相対パスから未保存の全文への表 files を読む。
重複したパス、絶対パス、プロジェクト外に出るパスを拒み、表にないファイルだけをディスクから読む。
[root ADR 0674](0674-frame-overflow-severity.md) の試し組みにも同じ入力を渡し、両方の応答に revision を返す。
従来の引数では schema 1 のままとする。
スキーマ、LSP 補完と diagnostic 一覧を同時に更新する。

## 実装しないこと

HTML と EPUB の閲覧環境に PDF と同じ位置での改行を強制しない。

## 型とデータ構造

入力の files はファイルの相対パスと全文の対応である。
疑似コードの `?` は省略可能な値を表す。

```text
Snapshot = {revision: Nat, files: Map<Text, Text>}
SetDelta = {start-add: List<Text>, start-remove: List<Text>,
            end-add: List<Text>, end-remove: List<Text>}
Choice = Inherit | Reset | Named(Text)
Resolved = {schema: 2, revision: Nat?, sets: Map<Text, SetDelta>,
            paragraphs: Map<Text, {choice: Choice, effective: SetDelta}>}
```

## CLI の呼び出しとヘルプ

次の例で実行し、最後の行でヘルプを表示する。

```sh
golem kinsoku --schema 2 .
golem kinsoku --schema 2 --snapshot-stdin < edits.json
golem kinsoku --help
```

ヘルプの文面を示す。

```text
使い方: golem kinsoku [PATH] [--schema 1|2] [--snapshot-stdin]

  PATH              プロジェクトを探す起点（既定は現在のディレクトリ）
  --schema 1|2      出力する JSON の版（既定は 1）
  --snapshot-stdin  標準入力の変更を重ねる（版 2 のみ）
  -h, --help  このヘルプを表示する
```

## 不変条件

- I1: 未指定と空集合の候補列は既存の候補列に一致する。
- I2: 同じ集合と段落を使うとき、設定の列挙順で改行の候補は変わらない。

| 入力 | 期待 | 不変条件 |
| --- | --- | --- |
| 空の追加と解除 | 変更なし | I1 |
| ★ の前 | 行頭追加なら候補なし | I2 |
| ー の前 | ほかの禁止がなければ解除 | I2 |
| 同じ字を両方に指定 | G03396 | I2 |

## 受けいれ条件

- A1: Aleph のパネルで保存した集合が再読込時と PDF の行分割に同じように反映される。

## テスト設計

`root_adr0675_a1_help` は上の実行例とヘルプを検査し、引数の不足と未知のオプションを拒むことを確かめる。

有効な `a-1`、予約語の定義、未知の参照、解除の `none` と、未保存の本文と設定を同時に変えた例を試す。

`root_adr0675_i1_default` は既存の縦横の見本と schema 1 を比較する。
`root_adr0675_i2_sets` は追加、解除、競合、空白、結合列と続きの枠を検査する。
`root_adr0675_a1_panel` は schema 2 と実際の分割候補を照合する。

## トレードオフ

文字単位で例外を表せるが、強制配置が必要な行では指定どおりに分割できないことがある。

## 参考文献

なし
