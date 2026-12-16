# ADR 0544: v1.0.0 で索引のスラッシュの移行用 diagnosticを外す

Status: superseded [{"part":"実装すること の G02315 と G02316 を外す時期","by":["docs/adr/0573-switch-style-and-index-syntax-on-main-before-v1.md"],"kind":"replace"},{"part":"golem fmt による索引の語の \\/ の正規化","by":["docs/adr/0657-migrate-notation-with-named-rules.md"],"kind":"replace"}]

## 文脈

索引の段は `sub=` などの名前付き引数で指定する。
移行のために裸の `/` を拒む期間を v1.0.0 のリリースまでとする。

## 調査した事項

[root ADR 0511](0511-ruby-with-one-reading-and-index-levels-by-name.md) は G02315 と G02316 を後の ADR で外すとした。
`Golem.Eval.File.Inline` は、索引の散文スロットの裸のスラッシュに G02315、読みと参照先の引数に G02316 を出す。
`Golem.Fmt.RubyNotation` は旧索引の段を名前付き引数へ移す。

## 実装すること

v1.0.0 のリリースの変更で G02315 と G02316 の検査を外す。
索引の語、`reading=`、`sub-reading=`、`see=`、`see-sub=` にある裸の `/` は文字一つとして扱う。
従来の `\/` も同じ字として受け付ける。
通常の `golem fmt` は、索引の裸の `/` を旧記法の段に解釈して書き換える処理を外し、索引で不要になったエスケープを正規化できるようにする。

旧原稿を移行する案内では、v1.0.0 に上げる前にそれまでの `golem fmt` で名前付きの段に変換する手順を示す。
diagnostic カタログの二つの節は、番号を保って「廃止」に変える。
採択時は root [ADR 0511](0511-ruby-with-one-reading-and-index-levels-by-name.md) の二つのコードを残す期間と、索引の旧記法の整形の決定に、この ADR への部分修正を記録する。

## 実装しないこと

索引以外の記法の整形、ルビの移行、名前付きで書く索引の段を変えること。

## 不変条件

- I1: v1.0.0 の索引の語と読みと参照先で、裸の `/` と `\/` は同じ字になり、項目の段を増やさない。
- I2: v1.0.0 の通常の `golem fmt` を通しても、スラッシュを含む索引の評価結果が等しい。
- I3: G02315 と G02316 は出力されず、カタログには廃止の記録がある。

| 入力 | 期待 | 不変条件 |
| --- | --- | --- |
| 裸の `a/b` と `a\/b` | それぞれスラッシュ一つを含む同じ語 | I1, I2 |
| `see=` と `see-sub=` にスラッシュ | 名前付きの段とスラッシュの字を保つ | I1, I2 |
| 廃止した二つの diagnostic番号を引く | 廃止の節が読める | I3 |

## 受けいれ条件

なし。
振る舞いは自動のテストで確かめる。

## テスト設計

テスト名は `root ADR 0544` と、確かめる不変条件か受けいれ条件の番号で始める。

golem-eval と golem-fmt に I1 と I2 のテストを足す。
移行前のバージョンで段を名前付きに直した原稿が同じ索引を組む例も固定する。
diagnostic カタログ、diagnostic の埋め込み、旧番号の不使用を I3 で検査する。

## トレードオフ

旧原稿の区切りと文字としてのスラッシュは、字面だけでは判別できない。
意味が切り替わる時点をリリース境界に固定し、移行をその前に行う。

## 参考文献

- [root ADR 0511](0511-ruby-with-one-reading-and-index-levels-by-name.md)
- [root ADR 0174](0174-compatibility-promises-for-1-0.md)
