# ADR 0531: `@set` で段落や画像を内容の変数として宣言し、フレームに渡す

Status: superseded-pending [{"part":"I6 の境界の表の @set x の本体に表を置く行","by":["docs/adr/0566-use-the-body-diagnostic-for-tables-in-content-variables.md"],"kind":"replace"}]

## 文脈

履歴書のような様式の文書では、氏名や写真などの内容を、決まった位置のフレームに置く。
今は、`@frame` の本体に内容を直接書くので、内容と、それを置くフレームの指定が、原稿の同じ位置に混ざる。
同じ内容を二つのフレームに置くには、内容を二度書く必要がある。

メンテナーは、2026-12-03 に、次のことを決めた。

- 内容を宣言するブロックの命令を足す。
  内容の対象は、今のところ段落と画像とする。
- `@frame` に宣言した内容の名前を渡すと、その内容をフレームの中に置く。
- 宣言した内容は、変数として使える。
  `@set` に近いが、内容を扱う専用のものであり、`@set` とまとめられればまとめる。
- 同じバイト列の画像は、出力の中で一つの画像にまとめる。

フレームに画像を置くことは [root ADR 0527](0527-images-as-the-content-of-frames.md) で決めた。

## 調査した事項

origin/main（[24e6f8b](https://github.com/tett23/golem/commit/24e6f8b001eadc5852020d6be55d4df7dc25a861)）で、次のことを確かめた。

- 原稿のファイル内変数は、行頭の `@set 名前 = 式` で宣言し、`[= 名前]` で参照する（`docs/specifications.md` の 1909 行、[root ADR 0391](0391-keep-the-at-sign-on-variable-declarations.md)）。
  `@set` の変数は、ファイル単位で有効であり、ほかのファイルからは取り込みで見える（同じファイルの 1580 行）。
- 空行を挟まずに続けて書いたブロックコマンドは一つのコマンドとして読み、本体を受け取るコマンドは、まとまりの本体を受け取る。
  `@set` は「出すだけのコマンド」で、本体を受け取らない（`docs/specifications.md` の「続けて書いたブロックコマンドと本体」、1630 行から、[root ADR 0459](0459-take-the-next-block-as-the-body-without-indentation.md)）。
- `@frame` の引数がフレームの名前一つでないときは G02255 とする（`docs/specifications.md` の 8187 行）。
  [root ADR 0527](0527-images-as-the-content-of-frames.md) は、`@frame` の本体を、段落の列か図版一つとした。
- PDF の図版と SVG の図版は、ファイルのパスと `page` の組ごとに一つのフォームにまとめる（[Draw.hs#L554-L559](https://github.com/tett23/golem/blob/24e6f8b001eadc5852020d6be55d4df7dc25a861/modules/golem-typeset/src/Golem/Typeset/Draw.hs#L554-L559)、[golem-pdf ADR 0008](../golem-pdf/adr/0008-pdf-figures.md)）。
  PNG と JPEG の画像は、図版ごとに別の画像として持たれる（[Draw.hs#L603](https://github.com/tett23/golem/blob/24e6f8b001eadc5852020d6be55d4df7dc25a861/modules/golem-typeset/src/Golem/Typeset/Draw.hs#L603)）。
  PDF の書き出しは、その画像ごとに画像のオブジェクトを書くので、同じ PNG を二つの図版で使うと、同じ画像が二度書かれる（[Writer.hs#L809](https://github.com/tett23/golem/blob/24e6f8b001eadc5852020d6be55d4df7dc25a861/modules/golem-pdf/src/Golem/Pdf/Writer.hs#L809)）。
- 今の構文解析は、`=` の無い `@set name` を一般のブロックコマンドとして読み、評価は G02009（未知のブロックコマンド）とする（`modules/golem-parser/grammar/Golem.hpeg` の 645-655 行、`modules/golem-parser/src/Golem/Parser/Lower.hs` の 183-186 行）。
- 本文に埋め込めない値は G02008 とする（`docs/diagnostics.md` の G02008）。
- `docs/diagnostics.md` と ADR が使う G023 の最大のコードは G02334 である（[root ADR 0530](0530-master-pages-from-manuscripts-and-based-on-masters.md)、`git grep -h -o "G023[0-9][0-9]" -- docs/adr docs/diagnostics.md`）。

## 実装すること

### 内容の変数を `@set` で宣言する

- `@set` の後に名前を一つだけ書き、`=` と式を書かないと、本体を受け取るコマンドとして読む。
  これを、内容の変数の宣言と呼ぶ。
  名前は、`@set 名前 = 式` の名前と同じ規則で読む。
  `@set` の後に名前が無いか、二つ以上の語があり、`=` も無ければ、今のとおり G02009 とする。
- 本体は、本体を受け取るほかのコマンドと同じく、まとまりの後のコマンド（ci+1 から cn）とまとまりの本体（直後のブロック、字下げか `:::` で渡したブロック）とする。
  内容の変数の宣言は、「続けて書いたブロックコマンドと本体」の表で「入れ物を作る本体」に入れ、本体の改ページの仲間は `@frame` と同じく G02256 とする。
- 値は、宣言の位置で、`@set 名前 = 式` と同じ段（S0）で評価する。

```text
@set name
山田 太郎

@set photo
@figure images/photo.jpg alt="証明写真"
```

- 内容の変数の値は、段落の列か、図版一つとする。
  本体の、段落でも図版でもないブロックは、`@frame` の本体と原因が同じなので、ブロックごとに G02256 とし、そのブロックを捨てる。
  本体に図版と段落を混ぜたとき、図版を二つ以上書いたときは、同じ理由で [root ADR 0527](0527-images-as-the-content-of-frames.md) の G02329 と G02330 とし、その変数を定義しない。
  本体の図版のキャプションと配置の引数は、宣言の位置で、0527 の G02331 と G02332 とする。
- 値の段落に、ラベル（`@label`）、注の印、索引の印があれば、印ごとに G02335 とし、その印を捨てる。
  値は二つ以上のフレームに写せるので、写すとラベルの重複や注の番号の二重の振りが起きるためである。
- 本体の無い `@set <名前>` は G02336 とする。
- 内容の変数の宣言は、書いた位置に何も出さない（PDF、HTML、EPUB、プレーンテキストのどれにも）。
- 内容の変数は、`@set 名前 = 式` の変数と同じ名前の集まりに入り、有効な範囲、取り込み、名前の重なりの規則（G02274 など）も同じとする。
- 段落の中の `[= 名前]` のように、内容の変数を本文に埋め込めば、G02008 とする。
- 未使用の変数の G05002 は、`@frame` の二つ目の引数で使った内容の変数を、使われた変数として数える。

### 型

- 評価の値 `Golem.Eval.Value.Value` に、構成子 `VContent !Content` を足す。
  `Content` は、`ContentParagraphs !(NonEmpty Paragraph)`（段落の列、一つ以上）か、`ContentFigure !Figure`（キャプションも配置の引数も無い図版一つ）とする。
  `Paragraph` と `Figure` は、意味論 IR（`Golem.Doc.IR`）の型を使う。
- `typeName` は、`VContent` に `"content"` を返す。
- 内容の変数の diagnostic は、どれも評価（golem-eval、S0）の段で出す。
- 段落を二つ以上渡すには、本体を `:::` で囲むか字下げする（字下げの無い直後のブロックは一つだけが本体になる）。

### フレームに渡す

- `@frame <フレーム名> <内容の変数の名前>` と、二つ目の引数に内容の変数の名前を書くと、その値をフレームの中身にする。
  中身の扱いは、本体に書いたときと同じ（段落の列なら文字の中身、図版一つなら画像の中身）とする。
- 二つ目の引数を書いた `@frame` に本体もあれば G02337 とし、本体を捨てる。
- 二つ目の引数は、`[= 名前]` の名前と同じ規則で解く。
  同じファイルの変数、名前を並べて取り込んだ名前、名前空間つきの名前（`ns.photo`）を書ける。
- 二つ目の引数の名前が定義されていなければ、今の未定義の変数と同じく G02002 とし、そのフレームを置かない。
- 二つ目の引数の名前が、内容の変数でない（`@set 名前 = 式` の）変数なら G02338 とし、そのフレームを置かない。
- 引数が一つでも二つでもなければ、今のとおり G02255 とする。
- 意味論 IR の `FrameBlock` は、今のとおり中身のブロックを持つ。
  評価は、内容の変数の値を `FrameBlock` の中に写す（`ContentParagraphs` なら段落の列、`ContentFigure` なら図版のブロック一つ）。
  そのため、CDDL と ABI は変わらない。

### 同じ画像をまとめる

- 出力の中で、同じバイト列の画像のファイルは、一つの画像にまとめる。
  同じかどうかは、ファイルのバイト列の SHA-256 で決める。
- PDF では、PNG と JPEG の画像は、バイト列が同じなら一つの画像のオブジェクト（XObject）にまとめ、各図版とフレームはそれを置く大きさと位置で参照する。
  PDF の図版と SVG の図版は、今のパスと `page` の組の代わりに、バイト列と `page` の組が同じなら、一つのフォームのオブジェクトにまとめる。
- HTML と EPUB では、バイト列が同じなら、出力に一つのファイルとして書き、各 `<img>` はそのファイルを指す。
  ファイルの名前は、本の順で最初に使った図版のものとする。
- まとめても、置く大きさ、位置、切り抜き、代替テキストは図版ごとに保つ。
- golem preflight の解像度の検査は、置いた図版ごとに行う（今のとおり）。

### diagnostic

| コード | 重大度 | 原因 |
| --- | --- | --- |
| G02335 | エラー | 内容の変数の値に、ラベル、注の印、索引の印がある |
| G02336 | エラー | `@set <名前>` に、`=` も本体も無い |
| G02337 | エラー | 内容の変数を渡した `@frame` に本体もある |
| G02338 | エラー | `@frame` に渡した名前が、内容の変数でない |

### 文書

- 仕様書の「本文からの参照」と「続けて書いたブロックコマンドと本体」の表（`@set` を、`=` の無いときは本体を受け取るコマンドに入れる）、「テキストフレーム」の `@frame` の引数、「図版」に同じ画像をまとめることを書く。
- 使い手のマニュアル、`docs/diagnostics.md` を直し、G02256 の文を内容の変数の本体に広げる。
- LSP の参照の検索と名前の変更は、`@frame` の二つ目の引数を、変数の参照として扱う。
- PDF の図版と SVG の図版のフォームのまとめを、パスと `page` の組から、バイト列と `page` の組に改める。
- 履歴書の見本（[root ADR 0525](0525-shapes-paths-and-line-styles-in-the-layout-ir.md)）は、氏名や写真を内容の変数で宣言し、フレームに渡して組む。

### ステータスの記録

採択したら、次の ADR のステータスに、今の要素を残したまま、次の要素を足す。

- [root ADR 0438](0438-place-text-frames-anywhere-on-a-page.md)：`{"part":"実装すること","by":["docs/adr/0531-content-variables-declared-by-set.md"],"kind":"supplement"}`（`@frame` に二つ目の引数を足す）
- [root ADR 0527](0527-images-as-the-content-of-frames.md)：`{"part":"画像を中身にするフレーム","by":["docs/adr/0531-content-variables-declared-by-set.md"],"kind":"supplement"}`（G02329 と G02330 を内容の変数にも使う）
- [root ADR 0391](0391-keep-the-at-sign-on-variable-declarations.md)：`{"part":null,"by":["docs/adr/0531-content-variables-declared-by-set.md"],"kind":"supplement"}`（`@set` に本体を受け取る形を足す）

## 実装しないこと

- 段落と画像のほかのブロック（表、リスト、コードブロックなど）を、内容の変数にすること。
- マスターページの `[frames.<名前>]` から、原稿の内容の変数を参照すること。
- 内容の変数を、インラインの位置（段落の中）に展開すること。
- 内容の変数を、Emet の関数や `pub block` に値として渡すこと。
  式から `Blocks` の引数に値を渡す書き方が無いので、渡す書き方を決めるときに扱う。
- ラベル、注、索引の印を含む内容を、二つ以上のフレームに写すこと。
- バイト列は違うが見た目の同じ画像（色空間や圧縮の違うもの）をまとめること。

## 不変条件

- I1: 内容の変数の宣言は、どの出力にも、書いた位置に何も出さない。
- I2: `@frame f x`（`x` は内容の変数）の出力は、`x` の値を本体に書いた `@frame f` の出力と等しい。
- I3: 同じ内容の変数を二つのフレームに渡すと、二つのフレームの中身は等しい。
- I4: 同じバイト列の PNG か JPEG を k 個の図版とフレームで使った PDF は、その画像の XObject をちょうど一つ持つ。
- I5: 内容の変数を使わず、同じバイト列の画像を二度以上使わない本の出力は、この ADR の前と等しい。
- I6: 内容の変数について、G02256、G02329、G02330、G02335 から G02338 は、それぞれ原因の一つごとにちょうど一つ出る。

| 入力 | 期待 | 不変条件 |
| --- | --- | --- |
| `@set name` と段落一つ、`@frame title name` | フレームに段落が一つ、宣言の位置には何も無い | I1, I2 |
| `@set photo` と図版一つ、`@frame photo-box photo` | フレームに画像 | I2 |
| 同じ `name` を二つのフレームに渡す | 二つの中身が等しい | I3 |
| 同じファイルを二つの図版で使う PDF | XObject が一つ | I4 |
| 中身の同じ二つの別名のファイル | XObject が一つ、HTML のファイルも一つ | I4 |
| 内容の変数を使わず、画像を一度ずつ使う本 | 出力はこの ADR の前と等しい | I5 |
| `@set x` の本体に表 | G02335 が一つ | I6 |
| 本体の無い `@set x` | G02336 が一つ | I6 |
| `@frame f x` と本体の段落 | G02337 が一つ、本体を捨てる | I6 |
| `@set n = 1` と `@frame f n` | G02338 が一つ、置かない | I6 |
| `@set x` の本体に図版と段落 | G02329 が一つ、`x` は定義されない | I6 |
| `@set x` の本体に図版が二つ | G02330 が一つ、`x` は定義されない | I6 |
| `@set x` の段落に注の印 | G02335 が一つ、印を捨てる | I6 |
| `@frame f undefined` | G02002 が一つ、置かない | I6 |
| `@frame f x y` | G02255 が一つ | I6 |
| `@set` の後に名前も `=` も無い | G02009 が一つ | I6 |
| 取り込んだ `ns.photo` を `@frame f ns.photo` に渡す | フレームに画像 | I2 |
| 同じ PNG を一度だけ使う PDF | XObject が一つ（今と同じ） | I4, I5 |
| `[= name]` を段落に書く（`name` は内容の変数） | G02008 が一つ | I6 |
| `:::` で二段落を `@set x` に渡す | `x` は二段落 | I2 |

## 受けいれ条件

なし。
振る舞いはすべて自動のテストで確かめる。

## テスト設計

golem-eval に、内容の変数の宣言と `@frame` への受け渡しと diagnostic のテストを、`root ADR 0531 I1` から `I3`、`I6` の名前で足す。
golem-pdf と golem-driver に、同じバイト列の画像を二度使う本の XObject の数を数えるテストを、`root ADR 0531 I4` の名前で足す。
golem-html と golem-epub に、同じバイト列の画像のファイルが一つになるテストを足す。
I5 は、今の決定性のハッシュと見た目の回帰テストで確かめる（同じ画像を二度使う入力があれば、そのハッシュは変わる）。

## トレードオフ

内容の変数を `@set` にまとめたので、新しい命令の名前を覚えずに済む。
その代わりに、`@set` は、`=` の有無で、出すだけのコマンドにも、本体を受け取るコマンドにもなる。

同じ画像をまとめると、同じ画像を何度も使う本の PDF と EPUB は小さくなる。
その代わりに、同じ画像を二度以上使う既存の本の出力のバイト列は変わる。

## 参考文献

- [root ADR 0391](0391-keep-the-at-sign-on-variable-declarations.md)
- [root ADR 0438](0438-place-text-frames-anywhere-on-a-page.md)
- [root ADR 0459](0459-take-the-next-block-as-the-body-without-indentation.md)
- [root ADR 0525](0525-shapes-paths-and-line-styles-in-the-layout-ir.md)
- [root ADR 0527](0527-images-as-the-content-of-frames.md)
- [root ADR 0530](0530-master-pages-from-manuscripts-and-based-on-masters.md)
