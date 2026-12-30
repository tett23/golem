# ADR 0845: 小口の染めと箔を指示として書く

Status: accepted-pending

## 文脈

本を断裁した後の断面に、色を染めたり箔を押したりする加工がある。
断面は、小口、天、地の三つの辺にある。
天に金の箔を押したものは天金と呼ばれる。

この加工には印刷用のデータが要らず、印刷所には加工の種類、辺、色の名前を伝える。
Golem には、その三つを本と一緒に残す場所が無い。

一方で、断面の色は本文の絵の影響を受ける。
断ち切りまで続く絵は、断面にもインキの色が出る。
そこで、加工の指示を [root ADR 0842](0842-write-production-instructions.md) の製本の指示に載せ、色が重なるページを知らせる。

## 調査した事項

確かめたのは、2026-12-30 の印刷所の案内と、main のコミット `256b299475ba1dd848f0217714d71f3bf87b36ad` のソースである。

染めでは、色を名前で伝える。
[緑陽社の小口染め](https://www.ryokuyou.co.jp/doujin/option/sanpou.html) は、原稿を求めず、背幅 10 mm 以上とし、表紙に原則としてクリア PP を求める。
[栄光の小口染め](https://www.eikou.com/commodity/option/koguchizome/) は、8 色から選ぶ形で、PP を求める。

箔でも原稿は要らないが、PP の条件が逆になる。
[緑陽社の三方の箔](https://www.ryokuyou.co.jp/doujin/option/tenkin.html) は、PP の表紙を受けない。
仕上がりは 1〜2 mm 小さくなる。

表紙の PP は、本文のビルドからは分からない。
PP の指定は `golem cover` の設定の `finish` にあり、`golem build` はこの設定を読まない（[Cover/Config.hs](https://github.com/tett23/golem/blob/256b299475ba1dd848f0217714d71f3bf87b36ad/modules/golem-cli/shared/Golem/Cli/Cover/Config.hs#L87)）。

## 実装すること

### 指示の書き方

`manifest.toml` の `[production]` に、任意の表 `[production.edges]` を足す。

```toml
[production.edges]
finish = "foil"
sides = ["head"]
color = "金"
```

| キー | 値 |
| --- | --- |
| `finish` | `"dye"`（染め）か `"foil"`（箔） |
| `sides` | `"fore"`（小口）、`"head"`（天）、`"tail"`（地）から一つ以上。重複は不可 |
| `color` | 印刷所の色の名前か番号。空は不可 |

三つとも必須とする。
どの辺をどの色にするかには、推測で置ける値が無いためである。
Golem は `color` の文字列を解釈しない。

三つの辺の加工と色は同じとする。
辺ごとに変える指定は持たない。

### 書き出すもの

染めと箔のためには、版も絵も作らない。
`production.json` の `edges` に、辺ごとに一つのオブジェクトを `fore`、`head`、`tail` の順で書く。
キーは次の順で、必ずすべて書く。

| キー | 型 | 染めと箔での値 |
| --- | --- | --- |
| `side` | 文字列 | 辺 |
| `finish` | 文字列 | `dye` か `foil` |
| `color` | 文字列か null | 書いた文字列 |
| `pdf` | 文字列か null | null |
| `pdfSha256` | 文字列か null | null |
| `widthMm` | 数か null | null |
| `heightMm` | 数か null | null |
| `bleedMm` | 数か null | null |
| `template` | 真偽値 | false |

null のキーには、未採択の草案 0846 が断面への印刷のときの値を入れる。
版は、root [ADR 0842](0842-write-production-instructions.md) の 1 のままとする。

`production.txt` には、加工、辺、色を書く。
箔のときは、断面を整えるために仕上がりが 1〜2 mm 小さくなる例があることも書く。

### PP との組み合わせ

染めと箔では、表紙の PP の可否が印刷所によって逆になる。
Golem は、どの組み合わせも止めない。

`production.txt` には、小口の加工と並べて、表紙の PP を印刷所の条件と照らすよう書く。
`golem cover` は、`spine.mode` が `production` のとき、読んだ `production.json` の `edges` が空でなければ、小口の加工と自分の `finish` を並べた一行を標準エラーに書く。
この一行は知らせであり、出力と終了コードを変えない。

### 断面に色が出るページ

加工する辺の仕上がりの線を越えて続く図版か塗りがあれば、notice で知らせる。
新しいコード（番号は実装のときに空いているものを使う）とし、位置は `sides` の値とする。
辺ごとに一つにまとめ、当たるページの番号を並べる。
印刷用 PDF を組む経路で出すので、`golem build` と `golem preflight` の両方に出る。

塗りの矩形には、root [ADR 0843](0843-cut-pages-to-a-die-shape.md) の `pvFills` を使う。
0843 より先に実装するときは、この欄をこの ADR の実装で足す。

## 実装しないこと

- 染めの色の見え方は計算しない。色の名前から色の値を決める根拠が無いので、表示の色はプレビューの側に任せる。
- 背幅の下限は検査しない。印刷所によって違うので、`production.txt` の束幅で確かめる。
- 箔で小さくなる分を、判型や余白に足さない。
- 断面へ絵を刷る加工は、未採択の草案 0846 で扱う。

## 型とデータ構造

```haskell
data EdgeSide = Fore | Head | Tail

data Edges = Edges
  { edgeFinish :: !EdgeFinish
  , edgeSides :: !(NonEmpty EdgeSide)
  }

data EdgeFinish = Dye !Text | Foil !Text
```

`Production` に `prodEdges :: Maybe Edges` を足す。

## 不変条件

- I1: `[production.edges]` を足しても、印刷用 PDF のバイト列は変わらない。
- I2: `edges` の要素は、`sides` に書いた辺とちょうど一対一で対応し、書いた順によらず `fore`、`head`、`tail` の順に並ぶ。
- I3: `color` は、書いた文字列のまま `production.json` に載る。
- I4: notice に並ぶページは、加工する辺の仕上がりの線を越える図版か塗りを持つページと一致する。
- I5: 小口の加工と `finish` のどの組み合わせでも、`golem cover` の PDF と `finishing.json` は変わらない。

| 入力 | 期待 | 不変条件 |
| --- | --- | --- |
| `[production.edges]` が無い | `edges` は空の配列 | I1, I2 |
| `sides = []` | エラー | I2 |
| `sides = ["head"]` | 要素が一つ | I2 |
| `sides = ["tail", "fore", "head"]` | `fore`、`head`、`tail` の順 | I2 |
| `sides = ["head", "head"]` | エラー | I2 |
| 仕上がりの線ちょうどで終わる塗り | 知らせない | I4 |
| 塗り足しまで続く塗りが小口だけにあり、天だけを加工 | 知らせない | I4 |
| 染めと `finish` が `none` | 一行を書き、終了コード 0 | I5 |

## 受けいれ条件

- A1: 天金を指定した見本の `production.json` と `production.txt` に、箔、天、色が載る。
- A2: 小口に断ち切りの絵を持つ見本で、小口を染めると、そのページの番号だけが notice に並ぶ。
- A3: A1 の指示を読む `golem cover` が、箔と PP の指定を並べた一行を書く。

## テスト設計

I1 と I2 は、三つの辺のすべての組と順で JSON を作り、並びと PDF のバイト列を確かめる。
I3 は、記号と全角の字を含む色の名前で確かめる。
I4 は、四つの辺のそれぞれに絵を置いたページと、置かないページで確かめる。
I5 は `CoverSpec.hs` に足し、二つの加工と三つの `finish` の組を走らせる。
名前は `root ADR 0845 I2: edges are listed fore, head, tail` の形とする。
A1 から A3 は、自動のテストで確かめる。

## トレードオフ

PP との組み合わせを止めないので、受けられない注文に気づくのは印刷所の確認のときになりうる。
しかし、止める規則をどちらに合わせても、もう一方の印刷所の正しい注文を拒むことになる。

色を文字列のまま持つので、誤った色の名前も通る。
色の一覧は印刷所ごとに違い、Golem の中に写すと古くなる。

## 参考文献

- [root ADR 0697](0697-build-book-covers-and-dust-jackets.md)、[root ADR 0842](0842-write-production-instructions.md)、未採択の草案 0846。
- 印刷所の案内は、「調査した事項」のリンクに示した。
