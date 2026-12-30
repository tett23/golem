# ADR 0847: 遊び紙と別紙

Status: accepted-pending

## 文脈

本には、本文と違う紙を綴じ込むことがある。
表紙と本文の間に入れる遊び紙、表紙の裏に貼る見返し、紙を変えた扉である。
この ADR では、これらをまとめて別紙と呼ぶ。

Golem は別紙を知らないので、注文欄で選んだ紙は本の設定に残らない。
別紙の厚みは束幅に入らないので、背幅も実物より狭くなる。

そこで、別紙を [root ADR 0842](0842-write-production-instructions.md) の製本の指示に書く。
決めるべきことは、別紙を本文のページとして数えるかである。

## 調査した事項

確かめたのは、2026-12-30 の印刷所の案内と、main のコミット `256b299475ba1dd848f0217714d71f3bf87b36ad` のソースである。

### 印刷所の案内

印刷の無い遊び紙は、総ページ数に数えない。
[栄光](https://www.eikou.com/commodity/option/asobigamichange/) は「遊び紙は総ページ数に数えません」と、[金沢印刷](https://www.kanazawa-p.co.jp/shiyou/shiyou_h/shiyou_bh.html) は「印刷がない場合は、総ページ数に含まれません」と案内する。
印刷する遊び紙を数えるかは、金沢印刷の案内には書かれていない。
注文欄では、紙と、前だけか前後かを選ぶ。
遊び紙のために白ページを入れるよう求める案内は、読んだ範囲に無い。

栄光、金沢印刷、[ねこのしっぽ](https://www.shippo.co.jp/neko/price/op/asobi.shtml) は、中綴じの遊び紙を前後の組だけで受ける。
中綴じでは一枚の紙を背で折るので、前の葉と後ろの葉はつながった一枚になる。

巻の途中の別紙は、位置を台割で伝える。
[緑陽社](https://www.ryokuyou.co.jp/doujin/option/asobi.html) は、これを別の見積もりとし、[紙を変えた扉](https://www.ryokuyou.co.jp/doujin/option/tobira.html) も受ける。
別紙に刷る絵は、本文と別のファイルで渡す（[栄光](https://www.eikou.com/commodity/option/asobigamiprint/)）。
栄光の [見返し](https://www.eikou.com/commodity/option/mikaeshi/) は無線綴じだけで受け、紙代を 4 か所分とする。

背幅に別紙を足すかは、案内によって違う。
栄光の [背幅の式](https://www.eikou.com/making/printglossary/backwidth/) には遊び紙の項が無い。
おたクラブの背幅の計算では、遊び紙の紙を選べる。

### 今の Golem

ページ数を見る検査は、PDF のページだけを数える（[Preflight.hs](https://github.com/tett23/golem/blob/256b299475ba1dd848f0217714d71f3bf87b36ad/modules/golem-preflight/src/Golem/Preflight.hs#L568-L578)）。
別紙を PDF のページにすると、ページ数、ノンブル、折丁の倍数がすべて変わる。

## 実装すること

### 別紙の書き方

`manifest.toml` に、任意の配列 `[[production.inserts]]` を足す。

```toml
[[production.inserts]]
kind = "flyleaf"
position = "front"
color = "黒"
paper = { name = "色上質", grammage-gsm = 80, thickness-mm = 0.1 }

[[production.inserts]]
kind = "title"
position = { after-page = 16 }
paper = { name = "トレーシングペーパー", grammage-gsm = 60 }
artwork = "art/title.pdf"
```

| キー | 値 | 省いたとき |
| --- | --- | --- |
| `kind` | `"flyleaf"`（遊び紙）、`"endpaper"`（見返し）、`"title"`（別紙の扉） | エラー |
| `position` | `"front"`、`"back"`、`{ after-page = n }` | エラー |
| `leaves` | 枚数。1 以上の整数 | 1 |
| `paper` | root [ADR 0842](0842-write-production-instructions.md) の用紙の表 | エラー |
| `color` | 紙の色を伝える文字列。空は不可 | 未指定 |
| `artwork` | 別紙に刷る PDF のパス | 印刷しない |

`after-page` の `n` は、本文の PDF のページ番号とし、その後ろに別紙を挟む。
見返しの `leaves` には、表紙に貼る側を含めず、遊びになる葉だけを数える。
見返しの `position` は、`front` か `back` だけとする。
`artwork` があれば印刷する紙、無ければ印刷しない紙とする。

### 本文のページに数えない

別紙は、本文の PDF に入れず、白ページも作らない。
ノンブル、`pageCount`、`leaves`、折丁の倍数の検査にも数えない。
印刷の無い遊び紙を二社が総ページ数に数えず、白ページを求める案内も無いためである。
一枚の別紙は表と裏の 2 ページ分なので、本文のページの左右は変わらない。

### 位置の検査

次の位置には別紙を挟めないので、エラーとする。
新しいコード（番号は実装のときに空いているものを使う）を原因ごとに分ける。

- `after-page` が奇数である。その位置は一枚の紙の表と裏の間になる。
- `after-page` が 2 より小さいか、本文のページ数以上である。巻頭と巻末には `front` と `back` を使う。
- `saddle` で、`after-page` を使っている。
- `saddle` で、前と後ろの別紙が組になっていない。巻頭から数えた別紙の並びを逆順にしたものが、巻末の並びと、`kind`、`leaves`、`paper`、`color` で一致することを求める。
- `codex` で、`after-page` が `signature` の倍数でない。かがった折丁の途中には挟めない。

`method` が未指定なら、上の二つだけを検査する。

### 束幅

`blockThicknessMm` は、本文の葉数と紙厚の積に、別紙ごとの `leaves` と紙厚の積を足した値とする。
紙厚の無い別紙が一つでもあれば、null とする。
分からない厚みを 0 として足すと、背幅が黙って狭くなるためである。
別紙を足さない印刷所では、`golem cover` の `adjustmentMm` に負の値を書いて合わせる。

### 書き出すもの

`production.json` の `inserts` には、綴じる順に一つずつオブジェクトを書く。
順は、`front`、`after-page` を番号の昇順、`back` とし、同じ位置では `manifest.toml` の順とする。
キーは次の順で、必ずすべて書く。

| キー | 型 | 意味 |
| --- | --- | --- |
| `kind` | 文字列 | 種類 |
| `position` | 文字列 | `front`、`back`、`after-page` |
| `afterPage` | 整数か null | `after-page` のときの番号 |
| `leaves` | 正の整数 | 枚数 |
| `paper` | オブジェクト | 用紙 |
| `color` | 文字列か null | 色 |
| `pdf` | 文字列か null | 刷る PDF のファイル名 |
| `pdfSha256` | 文字列か null | その SHA-256 |

`artwork` のある別紙は、`production.json` の隣に `insert-1.pdf` のように写す。
番号は、印刷しない別紙を飛ばし、`inserts` の並びの順に 1 から数える。
PDF のバイト列は変えない。
ページ数が `leaves` の 2 倍でないか、TrimBox が仕上がりの寸法と 0.01 mm を超えて違えば、エラーとする。
刷る面を取り違えないように、裏が白い扉でも 2 ページめに白ページを置く。

`production.txt` には、綴じる順の表を書く。

```text
綴じる順:
  1. 遊び紙 1 枚（色上質、黒、印刷なし）
  2. 本文 1〜16 ページ
  3. 別紙の扉 1 枚（トレーシングペーパー、insert-1.pdf）
  4. 本文 17〜160 ページ
本文のページ数に、別紙は含まない。
印刷する別紙があるので、総ページ数に数えるかを印刷所に確かめる。
```

最後の一行は、`artwork` のある別紙が一つでもあるときだけ書く。
印刷する遊び紙の数え方を、案内では確かめられていないためである。

## 実装しないこと

- 別紙を白ページとして PDF に入れる切り替えは作らない。求める印刷所が見つかったら、別の ADR で足す。
- 別紙の中身の組版と、`artwork` の色の検査はしない。別のプロジェクトとして組み、そこで `golem preflight` に掛ける。
- `kind` と `method` の可否は、位置の検査のほかは決めない。栄光は見返しを無線綴じだけで受けるが、ほかの印刷所の条件は確かめていない。
- 別紙を挟んだ見え方は、shem の未採択の草案 0147 と Aleph が受け持つ。

## 型とデータ構造

```haskell
data InsertKind = Flyleaf | Endpaper | TitleSheet
data InsertPosition = AtFront | AfterPage !Int | AtBack
data Insert = Insert
  { insKind :: !InsertKind
  , insPosition :: !InsertPosition
  , insLeaves :: !Int
  , insPaper :: !Paper
  , insColor :: !(Maybe Text)
  , insArtwork :: !(Maybe FilePath)
  }
```

`Production` に `prodInserts :: [Insert]` を足す。

## 不変条件

- I1: 別紙を足しても、本文の PDF のバイト列、`pageCount`、`leaves` は変わらない。
- I2: `blockThicknessMm` は、すべての紙厚があれば本文と別紙の厚みの和に等しく、一つでも無ければ null である。
- I3: `after-page` の別紙は、偶数ページの後ろにだけある。
- I4: `inserts` の並びは綴じる順であり、同じ位置では `manifest.toml` の順を保つ。
- I5: `insert-n.pdf` のバイト列は、元の `artwork` と等しい。
- I6: 中綴じの本では、巻頭の別紙の並びを逆にすると、巻末の並びと一致する。
- I7: `production.txt` に総ページ数を確かめる一行があることと、`artwork` のある別紙があることは一致する。

| 入力 | 期待 | 不変条件 |
| --- | --- | --- |
| 別紙なし | `inserts` は空の配列 | I1, I2 |
| 80 葉と遊び紙 2 枚、どれも 0.1 mm | 束幅 8.2 mm | I1, I2 |
| 紙厚の無い遊び紙 1 枚 | 束幅は null | I2 |
| 160 ページの本で `after-page = 15` | エラー | I3 |
| 同じ本で `after-page = 158` | 通る | I3 |
| 同じ本で `after-page = 160` | エラー。`back` を案内する | I3 |
| `codex`、折丁 16、`after-page = 24` | エラー | I3 |
| `after-page = 0` | エラー。`front` を案内する | I3 |
| 見返しか `saddle` で `after-page = 16` | エラー | I3, I6 |
| `saddle` で `front` だけ | エラー | I6 |
| `saddle` で前が A、B、後ろが B、A の順と、A、B の順 | 通る、エラー | I6 |
| 印刷しない別紙だけ、印刷する別紙が一つ | 確かめる一行なし、あり | I7 |
| `leaves = 1` で 1 ページの `artwork` | エラー | I5 |

## 受けいれ条件

- A1: 前後の遊び紙と別紙の扉を持つ見本で、`production.json` と綴じる順の表が上の形になる。
- A2: A1 の本文の PDF が、別紙を消した本の PDF と同じバイト列になる。
- A3: A1 の束幅を使う `golem cover` の背幅が、別紙の厚みの分だけ広がる。
- A4: A1 の `production.json` を、shem の未採択の草案 0147 の実装が読める。

## テスト設計

I1 と I2 は、0 から 3 枚の別紙と紙厚の有無の組で、JSON と PDF を比べる。
I3 と I6 は、16 ページの本で、すべての `after-page` と四つの方式の組を走らせる。
I4 は、同じ位置に二つの別紙を置き、書いた順が残ることを確かめる。
I5 は、写した PDF のハッシュを元と比べる。
I7 は、`artwork` の有無の組で `production.txt` を読む。
名前は `root ADR 0847 I2: inserts add to the block thickness` の形とする。
A1 から A3 は自動のテストで、A4 は shem の本のプレビューで確かめる。

## トレードオフ

別紙を PDF に入れないので、PDF だけを見ても別紙の位置は分からない。
代わりに、ページ数とノンブルが注文欄の数え方と合い、本文の見開きも変わらない。

別紙の厚みを束幅に足すと、栄光の式より背幅が広くなる。
厚みは実物にあるので既定では足し、印刷所の式に合わせる調整は `adjustmentMm` に任せる。

## 参考文献

- [root ADR 0842](0842-write-production-instructions.md)、未採択の草案 0844。
- 印刷所の案内は、「調査した事項」のリンクに示した。
