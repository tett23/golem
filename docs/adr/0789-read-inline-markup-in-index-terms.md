# ADR 0789: 本文でない文字の式を一つの決まりで読み、索引の語に式を書けるようにする

Status: accepted-pending

## 文脈

縦組みの本では、本文の「SM」を `[upright: SM]` と書いて一字ずつ立てられる。
しかし、同じ語を索引の語や参考文献の題に置くと、欧文として横に寝る。
索引の語に式を書くとエラーになり、参考文献の題に書くと式の字がそのまま紙面に出る。

メンテナーは、参考文献に縦中横や任意の式を書けるようにし、索引や caption などの本文でない所も同じにするよう求めた。
この ADR は「任意の式」を、本文と同じ `[…: …]` の記法（正立、縦中横、ルビ、強調、数式など）と読む。

書けるかどうかは場所ごとに違うが、その違いを説明する決まりは無い。
そこで、この ADR は本文でない文字に共通の決まりを一つ置き、その決まりを索引に当てる。
参考文献は [root ADR 0790](0790-write-bibliography-markup-in-csl-custom.md)、柱は [root ADR 0791](0791-keep-heading-inlines-in-running-heads.md) が扱う。

## 調査した事項

確かめたのは、main のコミット `14947a091` のソースと、手元の `golem 0.1.0-rc4` の出力である。

### 本文でない文字の場所

「後」は、0789 から 0791 までを実装した後の状態である。

| 場所 | 今 | 後 | 理由と決める ADR |
| --- | --- | --- | --- |
| 索引の語、`sub` | 書けない（G02041） | 書ける | この ADR |
| 索引の `see`、`see-sub` | 書けない（G02146） | 書ける。見た目は参照先から取る | この ADR |
| 索引の読み | 字 | 字 | 並べ替えのキーなので字に限る |
| 参考文献の題、掲載先、発行者など | 字 | 別の欄に書ける | root [ADR 0790](0790-write-bibliography-markup-in-csl-custom.md) |
| 参考文献の名前、番号、日付、URL | 字 | 字 | root [ADR 0790](0790-write-bibliography-markup-in-csl-custom.md) |
| 引用の `prefix`、`suffix` | 文字列だけ（G02299） | 書ける | root [ADR 0790](0790-write-bibliography-markup-in-csl-custom.md) |
| 柱に出る見出し | 式が字に落ちる | 式を保つ | root [ADR 0791](0791-keep-heading-inlines-in-running-heads.md) |
| 見出し、目次、`[ref-title]` | 書ける | 同じ | 変えない |
| 図、表、コード、`tikz` の caption | 書ける | 同じ | [root ADR 0782](0782-read-tikz-caption-attributes-as-caption-text.md)、[0784](0784-write-math-with-explicit-commands.md)、[0787](0787-read-quoted-arguments-in-tikz-captions.md) |
| 脚注、傍注、章末注、定義リスト、`\|` で書く表 | 書ける | 同じ | 変えない |
| 扉、奥付の原稿 | 書ける | 同じ | 普通の原稿なので本文と同じ |
| `@table` の CSV と TSV のセル | 字 | 字 | 予約済みの `cells=markup`（[ロードマップ](https://github.com/tett23/golem/blob/14947a09163a9814427fe6f2ce3b6164a82f4268/docs/roadmap.md#L329)）に任せる |
| `manifest.toml` の題と著者 | 字 | 字 | 書誌のメタデータとして出力に書く |
| `style.toml` の番号や柱の書式 | 字 | 字 | `[{n}]` のように `[` を字として使う |
| PDF のしおり、HTML の `title`、XMP、OPF、`alt` | 字 | 字 | 出力先が文字列しか受けない |
| ルビの読み | 地の文と圏点（G02043） | 同じ | 本文の中の記法なので対象にしない |

### 索引の今の実装

- `IndexEntry` の語は `[Text]` である（[IR.hs の 940 行め](https://github.com/tett23/golem/blob/14947a09163a9814427fe6f2ce3b6164a82f4268/modules/golem-doc/src/Golem/Doc/IR.hs#L940-L947)）。
- 語か `sub` が地の文でなければ G02041 になる（[Inline.hs の 1747 行め](https://github.com/tett23/golem/blob/14947a09163a9814427fe6f2ce3b6164a82f4268/modules/golem-eval/src/Golem/Eval/File/Inline.hs#L1747-L1749)）。
  `[tcy: SM]`、`[math: E=mc^2]`、`sub=[tcy: SM]` のどれでもこのエラーが出た。
- `see=[tcy: SM]` は G02146 になった（[同 2029 行め](https://github.com/tett23/golem/blob/14947a09163a9814427fe6f2ce3b6164a82f4268/modules/golem-eval/src/Golem/Eval/File/Inline.hs#L2029)）。
- 組み立ては、語と読みの組が等しい印を一つの項目にまとめる（[Assemble.hs の 1286 行め](https://github.com/tett23/golem/blob/14947a09163a9814427fe6f2ce3b6164a82f4268/modules/golem-assemble/src/Golem/Assemble.hs#L1286)）。
- 出力は、語と参照を字として組む（[Heads.hs の 655 行め](https://github.com/tett23/golem/blob/14947a09163a9814427fe6f2ce3b6164a82f4268/modules/golem-typeset/src/Golem/Typeset/Flow/Heads.hs#L655)、[Html.hs の 1437 行め](https://github.com/tett23/golem/blob/14947a09163a9814427fe6f2ce3b6164a82f4268/modules/golem-html/src/Golem/Html.hs#L1437)）。

### 式を字に落とす関数

目次、しおり、柱などは、式を字にするときに `inlineText` を使う（[Assemble.hs の 494 行め](https://github.com/tett23/golem/blob/14947a09163a9814427fe6f2ce3b6164a82f4268/modules/golem-assemble/src/Golem/Assemble.hs#L494)）。
正立と縦中横は中の字、ルビは親文字、数式は TeX の原文、`tikz` は `alt` になる。

### 略語を一字ずつ立てる書き方

メンテナーは、欧字の略語を一つの枠に詰めず、一字ずつ立てると決めた。
`[upright: SM]` は、書記素ごとに独立した枠へ入れて回転せずに置く（[root ADR 0380](0380-extended-japanese-composition.md)）。
縦組みの PDF を作ると、`[upright: SM]` と `[tcy: S][tcy: M]` は、画像では同じ見えかたになった。
位置の数値が一致するかは測っていない。

### 自動で立てる規則

縦組みの見本 5 冊の書誌から、題、掲載先、発行者にある大文字 2 字から 4 字の塊を数えた。
塊は 6 か所あり、立てたいものは「SM」の 2 か所だけだった。
残りは「BBC News」の BBC、欧文の題の中の BDSM、2 か所の「JIS X 4051」の JIS である。

本文には、正規表現スタイルで自動の規則を当てられる（[root ADR 0661](0661-regex-style-boxes.md)）。
`[A-Z](?=[A-Z])|(?<=[A-Z])[A-Z]` に `box = "tcy"` を付けて組むと、「BBC News」は BBC だけが立ち、News が寝た。

### ABI の版

main の `abiVersion` は 9（[IR.hs の 154 行め](https://github.com/tett23/golem/blob/14947a09163a9814427fe6f2ce3b6164a82f4268/modules/golem-doc/src/Golem/Doc/IR.hs#L154)）、v0.1.0-rc4 は 8 である。
版はリリースごとに一度だけ上げる（[root ADR 0052](0052-plugin-abi-version-bump-rule.md)）。

## 実装すること

### 共通の決まり

本文でない文字は、次の三つからなる一つの決まりで読む。

1. 原稿（`.gm`）に直に書き、読み手の目に触れる文字は、本文と同じ規則で読む。
2. 原稿の外のデータ（CSL-JSON、CSV、TSV、`manifest.toml`、`style.toml`）の文字は、字のまま読む。
   式は、書き手が式だと明示した別の場所でだけ読む。
3. 文字だけが要る所（並べ替え、照合、しおり、メタデータ、プレーンテキスト）では、式を `inlineText` で字にする。

原稿とデータを分けるのは、データをほかの道具と共有するためである。
データの標準の欄に Golem の記法を書くと、ほかの道具の出力に記法が漏れる。

### 索引の語

索引の語と `sub` には、本文と同じインラインを書ける。

```
[index reading=えすえむ: [upright: SM]]
[index reading=みせ sub="[upright: SM]の店" sub-reading=えすえむのみせ: 店]
```

`sub`、`see`、`see-sub` の値の読み方は、次のとおりとする。

- 引用符で囲んだ値と、引用符の無い語は、root [ADR 0782](0782-read-tikz-caption-attributes-as-caption-text.md) の `caption` と同じ規則で読む。
  値の中の `\"` は root [ADR 0787](0787-read-quoted-arguments-in-tikz-captions.md) と同じに読む。
- `sub=[upright: SM]` のように、値に直に書いたコマンドも受ける。
- `[= …]` で計算した文字列は、字のまま使う。

語と `sub` には、脚注、傍注、章末注、索引の印、引用、相互参照、チャネル項目、改行を書けない。
書けば G02041 とし、文言を「索引の語には、注、索引の印、引用、相互参照、改行を書けません」に変える。
字に落とすと空になる語は、今の空の語と同じ G02163 とする。

### 項目の見た目

項目の同一は、今と同じく語の字と読みの組で決める。
語の字は、`inlineText` で得る。

項目は、文書の順で最初の、式のある印の見た目で組む。
そのため、書き手は一つの印に式を書けばよく、残りの印は `SM` と字だけで書ける。
式のある印が無ければ、字のまま組む。

同じ項目に異なる式が二つ以上あれば、警告 G04106 を最初の食い違う印に出す。
書き手は索引の頁からどの印の式が使われたかを知れないので、警告が要る。
比べるときは、原稿の位置を除く。

### 参照

`see` と `see-sub` の値は、字に落として参照先と照合する。
表示には、参照先の項目の見た目を使う。
参照先に式があれば `see=SM` と字だけで書いても、参照は立った SM になる。

参照の語が空なら、今と同じ G02146 とする。

### 採択と実装の順

0789、0790、0791 の順に採択し、実装する。
この ADR は IR を変えるので、ABI の版 9 を出荷する前に実装すれば、版を上げ直さずに済む。
0790 は、`inlineText` の移動、書けないインラインの検査、`sub` の値の読み方をこの ADR から使うので、この ADR の後に実装する。
0791 はほかの二つに依存しない。

## 実装しないこと

- 略語を自動で立てる規則は作らない。
  見本では 6 か所のうち 4 か所を誤って立て、ルビや数式も表せないので、書き手が書く式のほうが強い。
- 索引と参考文献には、これまでと同じく正規表現スタイルを当てない。
- 読みには式を書けない。
- `cells=markup` は、この ADR では実装しない。

## 型とデータ構造

```haskell
data IndexEntry r = IndexEntry
  { ieTerms :: ![[InlineF r]], -- 一段か二段。段ごとのインライン
    ieReadings :: ![Text],
    ieKind :: !IndexKind -- IndexSee は今と同じく字の列を持つ
  }

data IndexTerm = IndexTerm
  { itText :: !Text, -- 照合と並べ替えの字
    itInlines :: ![Inline] -- 組むインライン
  }
-- IndexGroup の igTerms は [IndexTerm] になる
```

- CDDL のタグ 14 は `terms: [1*2 inlines]` にする（[golem-doc.cddl の 94 行め](https://github.com/tett23/golem/blob/14947a09163a9814427fe6f2ce3b6164a82f4268/modules/golem-doc/schema/golem-doc.cddl#L94)）。
- Emet の構築子は `IndexMark (List (List Inline)) (List String) IndexKind` にする。
- `inlineText` は golem-assemble から golem-doc に移す。
- `Golem.Doc.Validate` は、プラグインと Emet の関数が作った語にも、書けないインラインの検査を当てる。

## 不変条件

- I1: 式を字に落とした原稿と元の原稿は、項目の数、順、見出し、頁の参照が等しい索引を作る。
- I2: 索引の項目の見た目は、語の字と読みが等しい印のうち、文書の順で最初の式のある印の語に等しい。
- I3: G04106 は、同じ項目に位置を除いて異なる式が二つ以上あるとき、かつそのときに限り、項目ごとに一つ出る。
- I4: 参照の表示は、参照先の項目の見た目に等しい。
- I5: 書けないインラインをどの深さかに含む語は G02041、字に落とすと空になる語は G02163 になり、どちらも印を作らない。
- I6: 式の無い原稿の索引は、どの出力でも今と同じである。
- I7: 語に式を持つ IR は、CBOR と Emet を往復しても変わらない。

| 入力 | 期待 | 不変条件 |
| --- | --- | --- |
| 印が一つ、語は `[upright: SM]` | 正立の SM の項目が一つ | I1, I2 |
| 一つめが `SM`、二つめが `[upright: SM]` | 正立の SM の項目が一つ。警告なし | I2, I3 |
| 一つめが `[upright: SM]`、二つめが `[tcy: SM]` | 正立の SM。G04106 が一つ | I2, I3 |
| 同じ語で読みが違う | 二つの項目。警告なし | I1, I3 |
| 参照先だけが式を持つ `see=SM` | 参照も正立の SM | I4 |
| `[strong: [note: 注]]` を語に書く | G02041 | I5 |
| `[strong: ]` を語に書く | G02163 | I5 |
| 索引の印が無い | 今と同じ空の索引 | I6 |

## 受けいれ条件

- A1: 縦組みの PDF の索引で、`[upright: SM]` の S と M が一字ずつ立つ。
- A2: PDF、HTML、EPUB の索引に、数式、ルビ、強調が本文と同じ形で出る。
- A3: 既存の索引の golden のテストを、期待を変えずに通す。

## テスト設計

| テストの名前 | 確かめること |
| --- | --- |
| `root ADR 0789 I1: keep entries and order without markup` | 式のある原稿と字だけの原稿の索引を比べる |
| `root ADR 0789 I2: take the look of the first marked-up term` | 印の順を入れ替えて比べる |
| `root ADR 0789 I3: warn once of different looks` | 式が 0、1、2、3 通りの項目 |
| `root ADR 0789 I4: show a reference as its target` | `see` と `see-sub`、三種類の参照 |
| `root ADR 0789 I5: reject anchors in terms` | 書けないインラインの種類ごとに、浅い所と深い所 |
| `root ADR 0789 I6: keep plain indexes` | 既存の golden |
| `root ADR 0789 I7: round-trip marked-up terms` | CDDL、CBOR、Emet、Rust の SDK |

## トレードオフ

`IndexMark` を作るプラグインと Emet の関数は、書き直しが要る。
語の字と見た目を別の欄に持てば書き直しは減るが、二つが食い違う IR を作れてしまう。
v1.0.0 の前なので、IR を一つの正しい形にするほうを選ぶ。

`sub` と `see` の文字列の `[` と `\` は、字から記法に変わる。
リポジトリの `.gm` には、`[`、`]`、`\` を含む `sub`、`see`、`see-sub` の文字列が無い。
外部の原稿は調べていない。
そのような原稿では `\[` と書き直す必要がある。

## 参考文献

なし
