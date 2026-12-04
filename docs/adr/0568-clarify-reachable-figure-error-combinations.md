# ADR 0568: 図版の引数の独立した検査を、既存の型で作れる入力で確かめる

Status: accepted-pending

## 文脈

[root ADR 0517](0517-check-every-figure-argument-independently.md) は、一つの図版に独立した誤りがあれば、すべてを報告すると決めた。
不変条件の表には、Emet で型の検査を通らず、図版の検査まで届かない例がある。
原稿の引数にも、前提の表とは別に、同じ引数に二つの異なる値を要する組がある。

## 調査した事項

[root ADR 0516](0516-static-checks-of-pdf-layout-settings.md) の実装コミット `2e5f2e7b9` を含む版で、次を確かめた。

- Emet の [`Block.Figure`](../../modules/golem-emet/src/Golem/Emet/Builtins.hs) は `alt :: String` を必須とし、`wrap :: Maybe Wrap` の `Wrap` を `WrapStart` と `WrapEnd` の二つに限る。
  `alt` を欠いた図版や、これら以外の回り込みを持つ図版を Emet の関数は返せない。
- [`Golem.Eval.File.Block`](../../modules/golem-eval/src/Golem/Eval/File/Block.hs) は、Emet のブロックの戻り値を意味論 IR に移し、図版の画像を登録してから `checkFigure` を呼ぶ。
  SVG 図版の `page = Just 1` は G02075 の条件を満たす。
  `wrap = Just WrapStart` と `width = Nothing` は G02031 の条件を満たす。
  これらを同時に持つ図版を Emet の関数から返して実際に `golem build --target text --format json` を実行すると、G02075 だけが出た。
- PDF 図版で `web` が無い G02029 と、`web` があり画像形式が違う G02073 には、同じ原稿の図版で両方に当たる入力が無い。
  それぞれの条件は、同じモジュールの `figureNeedsWeb` と `figureFormatErrors` にある。

## 実装すること

[root ADR 0517](0517-check-every-figure-argument-independently.md) の「独立した検査」と I1、I2 で、二つの誤りを同時に確かめる入力は、既存の引数の文法と型で作れて、二つの検査の条件を満たす図版とする。
Emet からの例は、ページと幅に誤りのある SVG 図版に替える。
誤りの理由とコードは [root ADR 0517](0517-check-every-figure-argument-independently.md) のままとする。

## 実装しないこと

Emet の図版や意味論 IR の型とコンストラクタを変えること。

## 不変条件

- I1: 原稿の引数で同時に成立する誤りは、[root ADR 0517](0517-check-every-figure-argument-independently.md) の前提を満たすものを、箇所ごとに一件ずつ報告する。
- I2: Emet の関数が返した図版に、`checkFigure` の独立した二つの誤りがあれば、それぞれを一件ずつ報告する。

| 入力 | 期待 | 不変条件 |
| --- | --- | --- |
| `alt` が無く `wrap=left` の原稿の図版 | G02028 と G02030 が一件ずつ | I1 |
| Emet が返す SVG 図版で `page = Just 1`、`wrap = Just WrapStart`、`width = Nothing` | G02075 と G02031 が一件ずつ | I2 |

## 受けいれ条件

不変条件の自動テストで確かめる。

## テスト設計

原稿のテストでは、[root ADR 0517](0517-check-every-figure-argument-independently.md) のコードの組のうち、既存の文法で実際に二つの誤りを作れる組を列挙する。
Emet のテストでは、上の SVG 図版を関数が返すプロジェクトをビルドし、関数の呼び出し位置に G02075 と G02031 が一件ずつ出ることを確かめる。
テスト名に対応する不変条件の番号を入れる。

## トレードオフ

Emet の型の検査が受け持つ誤りと、図版として組版に渡す前に `checkFigure` が受け持つ誤りを、それぞれに届く入力で確かめる。

## 参考文献

- [root ADR 0517](0517-check-every-figure-argument-independently.md)
