# ADR 0854: 取り込んだ脚注に Markdown の名前を付ける

Status: accepted-pending

## 文脈

著者が Markdown で書き、編集者が取り込んだ `.gm` を直す仕事では、著者が直した Markdown を取り込みなおすことがある。
今は、取り込みなおすと編集者の直しが消える（[原稿の往復の調査](https://github.com/tett23/golem/pull/1909) の B1）。
Aleph の側では、前に取り込んだ Markdown と新しい Markdown の違いだけを、今の `.gm` に合わせる ADR を提案している（[aleph ADR 0368](https://github.com/tett23/aleph/blob/main/docs/adr/0368-merge-a-reimported-manuscript.md)、提案中）。

この合わせかたは、著者が直していない段落の変換の結果が、前と同じであることを前提とする。
[root ADR 0607](0607-import-markdown-as-golem-source.md) の変換は、一段落を一行で書くので、この前提をほぼ満たす。

しかし、脚注だけは前提を満たさない。
脚注の名前は `fn-1`、`fn-2` のように、定義の現れた順で決まるからである。
著者が先頭に脚注を一つ足すと、後ろの脚注の名前がすべてずれ、直していない段落まで変わったように見える。
この ADR は、順番ではなく Markdown の名前から脚注の名前を作ると決める。

## 調査した事項

ソースは main の [`92ffa2fa0`](https://github.com/tett23/golem/tree/92ffa2fa057942d1bd8879b08eac5ab83cf15b65) で読んだ。
実行は、0.1.0-rc4 と表示する手元のビルドで行った。

### 今の名前

- 名前は、本文から参照される定義に 1 から番号を振り、`fn-` を付けて作る（[`Import.hs` の 100 行め](https://github.com/tett23/golem/blob/92ffa2fa057942d1bd8879b08eac5ab83cf15b65/modules/golem-markdown/src/Golem/Markdown/Import.hs#L100) と [278 行め](https://github.com/tett23/golem/blob/92ffa2fa057942d1bd8879b08eac5ab83cf15b65/modules/golem-markdown/src/Golem/Markdown/Import.hs#L278)）。
- `[^Note]` と `[^a_b]` のある Markdown を取り込むと、名前は `fn-1` と `fn-2` になり、元の名前は残らなかった。
- `@note` の名前に使える字は、英小文字、数字、`-`、`_` である（[`docs/markup.md` の「脚注」](../markup.md#脚注)）。
- 紙面の脚注の番号は、`[note 名前]` の位置で振る（同じ節）。名前は紙面に出ない。

### 名前のずれが起こす食い違い

著者の直しと編集者の直しの組を作り、行ごとの 3 方向のマージで合わせた。
マージには、Aleph の [`merge3`](https://github.com/tett23/aleph/blob/ea8966dbc3c2184cf90ec750b253cea23d9aef23/src-tauri/src/merge3.rs#L149) を切り出したものを使った。
「名前から作る」の列は、今の変換の結果の `fn-K` を、Markdown の名前に置き換えて試したものである。

| 著者の直し | 編集者の直し | 順番から作る（今） | 名前から作る |
| --- | --- | --- | --- |
| 先頭に脚注を足す | 脚注のある段落を直す | 食い違い 1 | 正しく合う |
| 先頭に脚注を足す | 後ろの脚注の本文を直す | 食い違い 1 | 正しく合う |
| 脚注を一つ消す | ほかの脚注のある段落を直す | 食い違い 1 | 正しく合う |
| 定義の順を入れ替える | 脚注のある段落を二つ直す | 食い違い 2 | 正しく合う |
| 先頭に脚注を足す | 脚注の定義の直前の段落を直す | 正しく合う | 食い違い 1 |
| 先頭に脚注を足す | 末尾に `fn-3` を手で足す | **食い違いなしで `fn-3` が二つになる** | 食い違い 1 |

上の四つでは、編集者の文を選ぶと、段落に古い番号が残る。
そのうち、定義の順を入れ替えた組が最も危ない。
二つの段落とも編集者の文を選ぶと、二つの脚注の中身が入れ替わる。
名前の数は合っているので、中身の入れ替わった原稿に `golem check` を動かしても、脚注の誤りは一つも出なかった。
名前が重なった原稿では、G02140 のエラーが出た。

下の二つで食い違いが増えるのは、著者の足した定義が、編集者の直した行のすぐ隣に入るからである。
黙って誤るよりは、人に選ばせるほうがよい。

## 実装すること

`golem import markdown` の gfm と zenn の両方で、脚注の名前を次の表のとおりに作る。
もとにする字は、参照と定義を突き合わせるために今も使っている、正規化した名前（`normalizeLabel` の結果）とする。

| 正規化した名前 | 脚注の名前 | 例 |
| --- | --- | --- |
| 英小文字、数字、`-`、`_` だけ | `fn-` と、その名前 | `[^1]` は `fn-1`、`[^Note]` は `fn-note` |
| ほかの字を含む | `fnx-` と、UTF-8 のバイト列を小文字の 16 進で書いたもの | `[^注]` は `fnx-e6b3a8` |

`@note` を置く順は、今のとおり定義の現れた順とする。
落とす脚注（参照されない定義、二つめ以降の参照）の扱いと diagnostics も変えない。

`docs/specifications.md` の「golem import markdown」の変換の表と、番号 K の説明を書き換える。

## 実装しないこと

- 前の取り込みとの違いを合わせること。`golem import markdown` は一つの Markdown を一つの原稿に変えるだけとし、合わせる処理は [aleph ADR 0368](https://github.com/tett23/aleph/blob/main/docs/adr/0368-merge-a-reimported-manuscript.md) で決める。
- 出力先が既にあるときに上書きすること。今のとおりエラーで止まる。
- 衝突の跡を出力に書くこと。跡のある原稿は [root ADR 0853](https://github.com/tett23/golem/blob/main/docs/adr/0853-stop-manuscripts-with-git-conflict-markers.md) が止める。
- `golem import latex` の脚注の名前。LaTeX の `\footnote` には名前が無い。
- すでに取り込んだ原稿の名前を書き換えること。

## ほかの決定との関係

| 決定 | 置き換えるところ | 残すところ |
| --- | --- | --- |
| [root ADR 0607](0607-import-markdown-as-golem-source.md) | 変換の表の「脚注の参照と定義」の行のうち、K を定義の順の番号とすること | ほかの変換、不変条件、出力先があれば止まること |
| [root ADR 0619](0619-drop-the-markdown-round-trip-of-adr-0607.md) | なし | 書き出した Markdown（0606）を取り込みなおすと元に戻る、とは約束しないこと |
| [root ADR 0666](0666-manuscript-conversion.md) | なし | 方言を明示すること、gfm と zenn の変換の範囲 |

0619 が扱うのは、Golem から書き出した Markdown を取り込む向きである。
この ADR が助けるのは、著者の Markdown を何度も取り込む向きで、編集者の直しを Markdown に戻すことは含まない。
したがって、0619 の決定は変わらない。

採択するときは、0607 のステータスの行に、上の行を置き換えた記録を足す。

## 不変条件

- `I1`: 正規化した名前が違う二つの脚注は、違う名前になる。
- `I2`: 作った名前は、`@note` の名前に使える字だけからなる。
- `I3`: 脚注の名前は、その脚注の正規化した名前だけで決まる。ほかの脚注を足しても、消しても、順を入れ替えても変わらない。
- `I4`: 名前を定義の順の番号に置き換えた出力は、この変更の前の出力と等しい。diagnostics も等しい。

| 入力 | 期待 | 不変条件 |
| --- | --- | --- |
| 脚注なし | 変更の前と同じ出力 | I4 |
| `[^1]` が一つ | `fn-1` | I2, I4 |
| `[^2]`、`[^1]` の順の定義 | `fn-2`、`fn-1` | I3, I4 |
| `[^Note]` と `[^note]` | 同じ脚注として扱う（今と同じ） | I4 |
| `[^注]` | `fnx-e6b3a8` | I2 |
| `[^注]` と `[^x-e6b3a8]` | `fnx-e6b3a8` と `fn-x-e6b3a8` | I1 |
| `[^a.b]` と `[^a-b]` | 違う名前 | I1, I2 |
| 先頭に脚注を一つ足した Markdown | 前からある脚注の行は変わらない | I3 |

## 受けいれ条件

- `A1`: 二つの方言で、`[^1]`、`[^Note]`、`[^注]` を含む Markdown を取り込んだ本が、`golem check` を脚注の diagnostics なしで通る。
- `A2`: 脚注が二つある Markdown と、その先頭に一つ足した Markdown を取り込み、結果を `diff` で比べると、足した参照と定義の行だけが違う。

## テスト設計

- I1 から I3: golem-markdown の性質テスト。使える字、大文字、日本語、記号から名前を作り、二つの名前の組、定義の追加と入れ替えを試す。
- I4: 今ある脚注のテストの期待を、名前だけ書き換える。ほかの行が変わらないことを確かめる。
- A1 と A2: golem-cli の `MarkdownImportSpec` に足す。

## トレードオフ

### 作りかたの比較

| 案 | 利点 | 欠点 |
| --- | --- | --- |
| 定義の順の番号（今） | 短く、そろって見える | 一つ足すと、後ろがすべて変わる |
| 脚注の本文から作る | 名前の無い書き方にも使える | 本文を直すと名前が変わる |
| `[note: 本文]` として段落の中に書く | 名前が要らない | 二段落の脚注は書けない。脚注の直しと段落の直しが、同じ行でぶつかる |
| Markdown の名前から作る（採用） | 直していない脚注は変わらない | 使えない字のある名前は、読みにくい 16 進になる |

### 残る弱さ

著者が `[^1]`、`[^2]` のような番号を手で振りなおすと、名前はやはりずれる。
このときは、番号を振りなおした段落だけが変わるので、食い違いとして人に見える。

すでに取り込んだ原稿には、古い名前が残る。
古い原稿と新しい取り込みを合わせると、脚注のある段落を著者が直したときに、名前の違いが混ざる。
[aleph ADR 0368](https://github.com/tett23/aleph/blob/main/docs/adr/0368-merge-a-reimported-manuscript.md) より先にこの ADR を実装すれば、取り込みの記録を持つ原稿は、初めから新しい名前になる。

zenn の脚注は、[PR 1911](https://github.com/tett23/golem/pull/1911) で gfm と同じ処理に移す。
そのため、この ADR はその PR の後に実装する。

## 参考文献

- [原稿の往復の調査](https://github.com/tett23/golem/pull/1909)
- [GitHub の脚注の書き方](https://docs.github.com/en/get-started/writing-on-github/getting-started-with-writing-and-formatting-on-github/basic-writing-and-formatting-syntax#footnotes)
