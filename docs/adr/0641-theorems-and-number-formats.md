# ADR 0641: 定理の段落と、数式と図版の番号

Status: superseded [{"part":"定理の段落の CBOR","by":["docs/adr/0700-encode-math-and-theorem-nodes-in-plugin-abi.md"],"kind":"supplement"},{"part":"定理の段落の頭書きと不変条件の I1","by":["docs/adr/0783-keep-a-paragraph-through-display-math.md"],"kind":"replace"},{"part":"見出しへの `[ref-number]`","by":["docs/adr/0851-refer-to-numbers-as-their-formats-write-them.md"],"kind":"supplement"}]

## 文脈

数学の本は、定義、定理、命題、補題、例、証明の段落と、数式の番号を持つ。
[root ADR 0639](0639-math-notation-ir-and-packages.md) は数式の記法を、[root ADR 0640](0640-math-layout.md) は数式の組み方を提案している。
この ADR は、定理の段落、数式と定理の番号の書式、`[ref-number]` の区切り、図版の置き方のうち数学の本が要るものを決める。
ブランチ proto-math の捨てる前提の仮実装で試したところ、二つの問題が見つかった。
一つは、`[ref-number]` が番号の区切りを `-` に決め打ちしているため、数式の番号の書式と図版の番号の書式をそろえられないことである。
もう一つは、仮実装が定理の印を段落の文字列に制御文字で埋め込んでいることで、本実装にはできない。

## 調査した事項

確かめたのは、local main のコミット `fde8d3a8a09349fc964e661af696e83e27c65414` と、ローカルのブランチ proto-math のコミット `28082acc86fddec24315b277a596e8e7d7d6511e` である。
proto-math は GitHub に無いので、そのコードは `proto-math 28082acc8 <パス>:<行>` の形で示す。

- main の図版、表、コードブロックの番号の既定の書式は、`図{chapter}-{n}`、`表{chapter}-{n}`、`リスト{chapter}-{n}` である（docs/specifications.md の「リスト番号と表番号」の節、[該当箇所](https://github.com/tett23/golem/blob/fde8d3a8a09349fc964e661af696e83e27c65414/modules/golem-project/src/Golem/Project/Style/Types.hs#L2279-L2282)）。
- main の `[ref-number]` は、書式によらず章の番号と番号を `-` でつなぐ（[該当箇所](https://github.com/tett23/golem/blob/fde8d3a8a09349fc964e661af696e83e27c65414/modules/golem-assemble/src/Golem/Assemble.hs#L828-L836)）。
  書式を `図{chapter}.{n}` にしても、参照は `3-1` になる。
  仕様書も、参照を「`3-2` の形」と書いている（docs/specifications.md の「リスト番号と表番号」の節）。
- main の番号の書式は、golem-numerals の一つの関数で読む「差し込みのある書式」の一つである（docs/specifications.md の「差し込みのある書式」）。
  差し込みの無い書式は G03006、章の外の `{chapter}` は G04004、書式の表記で表せない番号は G04100 になる。
- 仮実装は、既定の書式を `図{chapter}.{n}` などに変え、`[ref-number]` を書式の最初の `{` から最後の `}` までで組むようにした（proto-math 28082acc8 modules/golem-assemble/src/Golem/Assemble.hs:600）。
  既定の書式を変えると、main の golem-project と golem-driver のテストと golden の出力が変わる（https://github.com/tett23/golem/blob/fde8d3a8a09349fc964e661af696e83e27c65414/modules/golem-project/test/Main.hs#L1510、https://github.com/tett23/golem/blob/fde8d3a8a09349fc964e661af696e83e27c65414/modules/golem-driver/test/BuildSpec.hs#L538 など）。
- 仮実装は、`[theorems.<段落スタイル>]` に `name`、`counter`、`numbered`、`qed` を置き、その段落スタイルの段落の頭に「定義 3.1」のような語と番号を付ける。
  番号は章ごとに 1 から数え、`counter` が同じスタイルは番号を共有する。
  語と番号は太字にし、全角の空白を続ける。
  `qed` の段落の終わりには、行末に寄せた □ を置く。
- 仮実装は、定理の語と番号を、段落の文字列の頭に U+001E で囲んだ印として埋め込んでいる（proto-math 28082acc8 modules/golem-eval/src/Golem/Eval/File/Block.hs:2756）。
- main の図版は、キャプションの揃え（`caption-align`）と、画像とキャプションの空き（`caption-gap`、既定 0）を持つ（docs/specifications.md の「キャプションの位置、揃え、空き」）。
  画像そのものを行長の中央に置く欄は無い。
  キャプションを横に置く図版（`side`）の画像は、段の行の始まりの端にそろえる。
- main の段落でないブロック（図版など）の前後の空きは 0 である（docs/specifications.md の「段落スタイルの前後の空き」）。
- 仮実装は、`[figures]` に `align = "start" | "center"` を足し、下にキャプションのある図版の後に格子の一行を空けた。

## 実装すること

### 定理の段落

この ADR では、定理の段落の頭に置く「定義 3.1」のような語と番号を、定理の頭書きと呼ぶ。

- style.toml の `[theorems.<段落スタイル>]` で、段落スタイルを定理の段落にする。
  欄は次の六つとする。

  | 欄 | 意味 | 既定 |
  | --- | --- | --- |
  | `name` | 頭書きの語（「定義」「定理」など） | 必須 |
  | `counter` | 番号の数え方の名前。同じ名前のスタイルは番号を共有する | `"theorem"` |
  | `numbered` | 番号を付けるか | `true` |
  | `number` | 番号の書式 | `"{chapter}.{n}"` |
  | `name-style` | 頭書きの文字スタイル | 組み込みの文字スタイル `theorem-name`（`strong` と同じ見た目） |
  | `qed` | 定理の段落の終わりに、行末に寄せた □ を置くか | `false` |

- 頭書きは、語、空白、番号の順に組み、全角の空白を続けて本文に入る。
  番号の無い頭書きは、語だけとする。
- 番号は、階層 1 の見出しごとに 1 から数える。
- 意味論 IR に、定理の段落の頭書きを表す節を足す。
  節は、段落スタイルの名前、頭書きの語、番号を持つ。
  段落の文字列に印を埋め込まない。
  CBOR には、[root ADR 0639](0639-math-notation-ir-and-packages.md) の二つのタグの次に空いているタグ（この ADR を書いた時点で 33）を当て、CDDL に書く。
  Emet とプラグインには、ほかの節と同じく渡す。
- `qed = true` のスタイルの段落が、行アキの無いまま続く同じスタイルの段落やディスプレイの数式を伴うときは、それらをまとめて一つの定理とし、□ はまとまりの最後に置く。
  まとまりの最後がディスプレイの数式なら、□ は数式の最後の行の行末（番号があれば番号の前）に置く。
  □ と本文の最後の字とのあいだには、少なくとも全角の空白の幅を空け、収まらなければ □ を次の行の行末に送る。
- `@label` を付けた定理の段落は、`[ref-number]` で番号を、`[ref-title]` で頭書きの語を参照できる。
- 出力ごとの頭書きと □ は、次のとおりとする。

  | 出力 | 頭書き | □ |
  | --- | --- | --- |
  | PDF と pdf-screen | `name-style` で組む | まとまりの最後の行の行末に寄せる |
  | HTML と EPUB | `span` 要素に入れ、`name-style` の CSS を当てる | まとまりの最後の段落の終わりの `span` 要素。最後がディスプレイの数式なら、最後の行のグリッドの最後のセルの後のセル |
  | プレーンテキストと Markdown | 頭書きの文字と全角の空白 | まとまりの最後の行の後に空白と □ |

### 数式の番号

- ディスプレイの数式の番号の書式は、`[math]` の `number` で決め、既定を `({chapter}.{n})` とする。
- 数式の番号は、階層 1 の見出しごとに 1 から数える。
- `[math]` の `number` と `[theorems.<段落スタイル>]` の `number` は、「差し込みのある書式」の番号の書式に加える。
  差し込める数、表記、誤りのコードは、図版の番号の書式と同じとする。
  数は `n`、`1`、`2`、`chapter`、表記は `arabic` などで、誤りは G03006 である。
  章の外の `{chapter}`（G04004）と、表せない番号（G04100）の diagnostic も、図版と同じとする。
  番号を数え直す単位は、`{2}` を書いても階層 1 の見出しのままとする。
- `\tag{A}` を書いた行は、番号を消費せず、番号の書式の最初の差し込みから最後の差し込みまでを `A` に置き換えて組む（既定の書式では `(A)`）。
  その行への `[ref-number]` は `A` とする。
- 番号の無い参照先（`numbered = false` の定理の段落、`\notag` の行、番号の無いディスプレイの数式）への `[ref-number]` は、番号の無い表への `[ref-number]` と同じ G04005 にする。

### アルゴリズム（`[ref-number]` の区切り）

- 図版、表、コードブロック、ディスプレイの数式、定理の段落への `[ref-number]` は、参照先の番号の書式から、最初の差し込みの前の文字と、最後の差し込みの後の文字を除いて組む。
  見出し、注、リストの項目への `[ref-number]` は変えない。
  書式ごとの結果は次のとおりである。

  | 書式 | 番号 | `[ref-number]` |
  | --- | --- | --- |
  | `図{chapter}-{n}` | 3 章の 1 | `3-1` |
  | `図{chapter}.{n}` | 3 章の 1 | `3.1` |
  | `({chapter}.{n})` | 3 章の 1 | `3.1` |
  | `図{n}` | 1 | `1` |
  | `{n}番` | 1 | `1` |
  | `{chapter:kanji}-{n}` | 3 章の 1 | `三-1` |

- 図版、表、コードブロックの既定の書式は変えない。
  数学の本で数式と図版の番号をそろえたいときは、書き手が `[figures]` などの `number` を変える。

### 図版の置き方

- `@figure` の引数と `[figures]` の欄に、画像を置く揃え `align`（`start`、`center`、`end`、既定 `start`）を足す。
  キャプションを横に置く図版には `align` を当てず、今の決まりのとおり段の行の始まりの端にそろえる。
- `@figure` の引数と `[figures]` の欄に、図版の前後の空き `space-before` と `space-after` を足す。
  値と決まりは段落スタイルの前後の空きと同じで、既定は 0 とする。
- キャプションの後に固定の一行を空けることはしない。

### diagnostic

- 次の原因に、それぞれ一つのコードを当てる。
  `[theorems.<s>]` の `s` が無い段落スタイル、`name` が無い、`[theorems.<s>]` の知らない欄、欄の値の型の誤り、`name-style` が無い文字スタイル、`[figures]` と `@figure` の `align` の値の誤り。
- 番号の書式の誤りは、上の「数式の番号」のとおり、今のコードを使う。

## 実装しないこと

- 定理の番号を節ごとに数えること（`{section}`）。
- 定理の頭書きに、書き手が付ける題（「定理 3.1（ツォルン）」の括弧の中）を付ける記法。
  必要になったら、別の ADR で決める。
- 図版、表、コードブロックの既定の番号の書式を `.` に変えること。

## 型とデータ構造

段落スタイルの定理の設定と、番号を付けた頭書きを分ける。
疑似コードの `?` は省略可能な値を表す。

```text
TheoremStyle = {name: Text, counter: Text, numbered: Bool, number: Text,
                name-style: Text, qed: Bool}
Heading = {name: Text, number: Text?, style: Text, qed: Bool}
```

## 不変条件

- I1: `[theorems.<s>]` を持つ段落スタイル `s` の段落は、ちょうど一つの頭書きを持つ。
- I2: 同じ `counter` を持つ定理の段落の番号は、一つの章の中で 1 から欠けずに増える。
- I3: `numbered = false` の定理の段落は、番号を消費しない。
- I4: `[ref-number]` の結果は、参照先の番号を書式で組んだ文字列から、最初の差し込みの前の文字と最後の差し込みの後の文字を除いたものに等しい。
- I5: 意味論 IR の文字列に、U+001E と U+001F は入らない。
- I6: `$` の数式、言語が `math` と `tikz` のコードブロック、`[theorems]`、`[math]`、図版の `align`、`space-before`、`space-after` を含まない本の出力は、`[ref-number]` の結果を除いて、この ADR の前と同じである。

| 入力 | 期待 | 不変条件 |
| --- | --- | --- |
| 定理の段落が無い章 | 番号を使わない | I2 |
| 定義と定理が同じ `counter` で二つずつ | 3.1 から 3.4 | I2 |
| `numbered = false` の段落を挟む | 番号が飛ばない | I3 |
| 章をまたぐ | 次の章で 1 に戻る | I2 |
| 上の `[ref-number]` の表の各行 | 表の結果 | I4 |
| `number` を書かない本 | 今と同じ出力 | I6 |
| 頭書きのある段落の IR | 制御文字なし | I5 |

## 受けいれ条件

- A1: I1 から I6 のテストが通る。
- A2: 仕様書とマニュアルに、`[theorems]`、`[math]` の `number`、`[ref-number]` の区切り、図版の `align` と前後の空きを書く。
  仕様書の「`3-2` の形」の記述を、書式に従う形に直し、「既知の不具合」の `[ref-number]` が番号の書式に従わない項目を消す。
- A3: 採択のときに、`[ref-number]` の番号の形と、図版の前後の空きを決めた既存の ADR のステータスに、この ADR による補足を記録する。

## テスト設計

A1 は全不変条件の結果を照合する。
A2 は文書と番号の例を突き合わせ、A3 は採択時に変更対象の節と参照を照合する。

- I1, I2, I3, I5: golem-eval と golem-assemble のテストで、IR と番号を確かめる。
- I4: golem-assemble のテストで、書式ごとの参照を確かめる。
- I6: golem-driver の今ある golden の出力が変わらないことで確かめる。
- テストの名前は `root ADR 0641 I1: …` の形にする。

## トレードオフ

- 既定の書式を `{chapter}.{n}` に変えれば、数学の本は書式を書かずに番号がそろう。
  しかし、今の本の出力が変わり、和書で多い `3-1` の形を選んでいた本の書き手は書式を書き直すことになる。
  今の出力を保つほうを選ぶ。
- 定理の段落を段落スタイルの欄で決めると、定理のための新しい記法が要らない。
  一方で、題を付ける記法は持たない。

## 参考文献

- amsthm パッケージの説明書（American Mathematical Society）
- docs/research/2026-12-09-math-typesetting-provisional-spec.md
