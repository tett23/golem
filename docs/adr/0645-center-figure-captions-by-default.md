# ADR 0645: 図版のキャプションを既定で中央にそろえる

Status: accepted-pending

## 文脈

数学の見本の本を組んだところ、図版のキャプションが中央に来ず、段の行の始まりから組まれた。
幅の狭い図版を段の端に寄せた本では、キャプションが図版の下から外れて見える。
この ADR は、図版のキャプションの揃えの既定を変える。

## 調査した事項

確かめたコミットは、local main の `d28b146bf41c5d9daa1bb79de68c8cfafa74afb0` である。

- 図版のキャプションの揃えは、`@figure` の引数と `[figures]` の欄 `caption-align` で選び、値は `start`、`center`、`end`、既定は `start` である（docs/specifications.md の「キャプションの位置、揃え、空き」、[root ADR 0509](0509-details-of-figure-extent-and-captions.md)、[root ADR 0382](0382-figure-extent-and-captions.md)）。
- 仕様は、三つの欄（`caption-position`、`caption-align`、`caption-gap`）がどれも既定値の図版を、この欄を足す前と同じに組むと書いている。
- キャプションは、`width` によらず段の行長で組む（docs/specifications.md の「キャプションと大きさ」）。

## 実装すること

- `caption-position` が `below` か `above` の図版で、`caption-align` を `@figure` の引数にも `[figures]` の欄にも書かないときの既定を `center` にする。
  キャプションの各行は、今の `center` の決まりのとおり、行の空きを伸ばさずに改行し、行の長さの中央に寄せる。
- `caption-position = "side"` の図版の既定は、今のとおり `start` とする。
  画像の横に置くキャプションを中央にそろえると、画像との境が不ぞろいに見えるためである。
- HTML と EPUB でも、既定で `<figcaption>` の `text-align` に `center` を書く。
- 値の種類と、キャプションを組む行長は変えない。
- この決定で、[root ADR 0509](0509-details-of-figure-extent-and-captions.md) の引数の表の `caption-align` の既定値と、I3（引数と欄を一つも書かない本の PDF を今と同じバイト列にする）を置き換える。
  仕様の「三つとも既定値の図版は、この節の前からの組み方と同じに組む」は、`caption-align = "start"` を書いた図版の組み方として書き直す。

## 実装しないこと

- キャプションを組む行長を、図版の幅に合わせること。
- 表とコードブロックのキャプションの揃えを変えること。

## 不変条件

- I1: `caption-position` が `below` か `above` で `caption-align` を書かない図版のキャプションの各行は、`caption-align = "center"` を書いた図版と同じ位置に組まれる。
- I2: `caption-align = "start"` を書いた図版の組み方は、この ADR の前の既定の組み方と同じである。
- I3: `caption-position = "side"` で `caption-align` を書かない図版の組み方は、この ADR の前と同じである。

| 入力 | 期待 | 不変条件 |
| --- | --- | --- |
| `caption-align` を書かない一行のキャプション | 中央 | I1 |
| `caption-align` を書かない、二行に折り返すキャプション | どの行も中央 | I1 |
| `[figures]` に `caption-align = "start"` | この ADR の前と同じ | I2 |
| `caption-position = "side"`、`caption-align` を書かない | この ADR の前と同じ | I3 |

## 受けいれ条件

- A1: I1 から I3 のテストが通る。
- A2: 仕様書とマニュアルの既定値を直す。
- A3: 既定の揃えで組んだ golden の出力を、新しい揃えで作り直し、差分が図版のキャプションの行と字の位置と、HTML の `text-align` だけであることを確かめる。
- A4: 採択のときに、[root ADR 0509](0509-details-of-figure-extent-and-captions.md) のステータスに、置き換える部分を記録する。

## テスト設計

- I1 から I3：golem-driver の PDF と HTML のテストで、キャプションの行の位置と `text-align` を確かめる。
- テストの名前は `root ADR 0645 I1: …` の形にする。

## トレードオフ

- 既定を変えると、`caption-align` を書いていない今の本のキャプションの位置が変わる。
  v1 の前なので、良い既定を優先する。
- 行の始まりにそろえる組み方も一般的であり、どちらが良いかは本による。
  数学書と技術書で多い中央を既定とし、ほかは欄で選ぶ。

## 参考文献

なし
