# ADR 0853: Git の衝突の跡が残った原稿を止める

Status: accepted-pending

## 文脈

二人が同じ段落を直して Git で合わせると、Git は両方の文を原稿に残し、その前後に印の行を書く。
この ADR では、Git が書いた印の行と、その間の文を「衝突の跡」と呼び、略して「跡」とも書く。
書き手は、残す文を決めて印の行を消さなければならない。

しかし、印の行を消し忘れても、Golem は原稿を止めない。
印の行は Golem の文法では普通の段落の字なので、本文に `<<<<<<< HEAD` と印刷される（[原稿の往復の調査](https://github.com/tett23/golem/pull/1909) の B3）。
プリフライトも跡を報告しないので、誤りは入稿の後まで残りうる。

一方で、Git を説明する技術書は、同じ形の例をコードブロックに載せる。
例と本物の跡は字が同じなので、字だけでは見分けられない。
この ADR は、跡とみなす形、止める段と重大度、例を通す方法を決める。

## 調査した事項

ソースは main の [`256b29947`](https://github.com/tett23/golem/tree/256b299475ba1dd848f0217714d71f3bf87b36ad) で読んだ。
実行は、0.1.0-rc4 と表示する手元のビルドと、Git 2.56.0 で行った。

### Git が書く形

Git の印は、既定では同じ字を 7 個並べた行である（[git-merge の「HOW CONFLICTS ARE PRESENTED」](https://git-scm.com/docs/git-merge#_how_conflicts_are_presented)）。
`merge.conflictStyle` の三つの値の形で同じファイルを衝突させ、印の順を確かめた。

| 値 | 印の順 |
| --- | --- |
| `merge`（既定） | `<<<<<<<`、`=======`、`>>>>>>>` |
| `diff3`、`zdiff3` | `<<<<<<<`、`\|\|\|\|\|\|\|`、`=======`、`>>>>>>>` |

- 印は行の先頭にあり、字下げは付かない。
- `=======` の後には何も付かない。ほかの印の後には、空白一つと名前（`HEAD` やブランチの名前）が付く。
- 名前が無いときは、空白も付かない（libgit2 1.9.7 の [`xmerge.c`](https://github.com/libgit2/libgit2/blob/v1.9.7/deps/xdiff/xmerge.c) の `fill_conflict_hunk` を読んだ）。
- CRLF のファイルでは、印の行も CRLF で終わる。
- 改行で終わらないファイルでも、最後の印の行は改行で終わる。
- 属性 `conflict-marker-size` を 10 にすると、印は 10 字になる（[gitattributes](https://git-scm.com/docs/gitattributes#_conflict_marker_size)）。
- `git diff --check` は、印がそろうことを確かめず、`=======` だけの行も跡として報告する。

### 今の Golem の振る舞い

印がそろった跡を、いろいろな場所に置いて動かした。
「報告なし」は、その跡についての diagnostic が出ないことを表す。

| 場所 | 結果 |
| --- | --- |
| 本文（`merge` の形） | 報告なし。`golem check`、`golem lint`、`golem build --target pdf --profile prod` の終了コードは 0。HTML に `<<<<<<< HEAD` が出る |
| 本文（CRLF） | 報告なし |
| 本文（`diff3` の形） | `\|\|\|\|\|\|\|` の行で G01010 |
| コードブロックの中 | 報告なし |
| 字下げしたコードブロックの中で、印だけが行の先頭にある形 | 報告なし |
| 1 列の CSV | 報告なし |
| 2 列の CSV と TSV | 列の数の誤り（G02154） |
| `@listing` で取り込むファイル | 報告なし |
| `manifest.toml`、`style.toml` | TOML の誤り（G03001、G03006） |
| `preflight.toml` | `golem preflight` で TOML の誤り（G09001） |
| `.emet` | 構文の誤り（E01009） |

`golem fmt` は、本文に跡のある原稿に終了コード 0 を返した。
印の行は、そのまま残った。

行頭の `<`、`=`、`>` をバックスラッシュでエスケープした原稿は、diagnostic なしで通った。
AST では、エスケープした字は元の字として読まれていた。

`golem import markdown` は、跡のある Markdown を終了コード 0 で変換した。
`=======` は見出しの下線、`>>>>>>>` は入れ子の引用として読まれ、どちらの印も出力から消えた。
出た diagnostic は、入れ子の引用の警告（G10006）だけだった。

リポジトリの `.gm`、`.csv`、`.tsv` には、行の先頭が四つの印のどれかで始まる行が無い（`rg -n '^(<<<<<<<|=======|>>>>>>>|\|\|\|\|\|\|\|)'` が 0 件。`.gm` は 459 個）。

### 使える仕組み

- 構文の誤りがあるファイルでは、評価の diagnostics が出ない。未知のコマンドと閉じていない括弧を同じ原稿に書くと、括弧の G01017 だけが出た。
- 重大度がプロファイルで変わるコードは `profileDependentCodes` にまとめてあり、prod ではエラーになる（[`Diagnostic.hs`](https://github.com/tett23/golem/blob/256b299475ba1dd848f0217714d71f3bf87b36ad/modules/golem-syntax/src/Golem/Syntax/Diagnostic.hs#L224-L256)）。
- `golem check` と `golem build` は、プロファイルを選べる。`golem preflight` は常に prod で組み、構文から出力までの誤りを `golem build` と同じコードで出す（[仕様書](https://github.com/tett23/golem/blob/256b299475ba1dd848f0217714d71f3bf87b36ad/docs/specifications.md#golem-preflight)）。
- コードブロックの開始の行は、キーワード引数を取る（[golem-driver ADR 0023](https://github.com/tett23/golem/blob/main/docs/golem-driver/adr/0023-code-block-book-features.md)）。知らないキーは G02069 になる（[`Code.hs`](https://github.com/tett23/golem/blob/256b299475ba1dd848f0217714d71f3bf87b36ad/modules/golem-eval/src/Golem/Eval/File/Code.hs#L49-L74)）。
- `--force-print` で通せるのは G07107、G07120、G08134 だけで、原稿の誤りは通せない（[root ADR 0798](https://github.com/tett23/golem/blob/main/docs/adr/0798-write-pdfs-stopped-only-by-golems-own-checks.md)）。
- 構文の段階の新しいコードは G01100 から割り当てる。使われているのは G01100 から G01103 である（`rg -o 'G01[0-9]{3}' modules docs manual`）。

## 実装すること

### 跡とみなす形

元のテキストを行に分け、各行を次の表で分類する。
行の終わりは LF、CRLF、ファイルの終わりのどれかで、LF の前の CR は行の中身に含めない。

| 分類 | 行の中身 |
| --- | --- |
| 開始 | `<` がちょうど 7 個。その後は行末か、空白（U+0020）と任意の字 |
| 元 | `\|` がちょうど 7 個。その後は開始と同じ |
| 区切り | `=` がちょうど 7 個だけ |
| 終了 | `>` がちょうど 7 個。その後は開始と同じ |
| ほか | 上のどれでもない行 |

字下げした行、同じ字が 8 個以上並ぶ行、7 個の直後に空白でない字が続く行は「ほか」である。

跡は、開始、区切り、終了の行がこの順にそろった範囲とする。
範囲は、次の表の状態を先頭の行から順に進めて決める。
「元」の行はあってもなくてもよく、「ほか」の行と同じく状態を変えない。

| 状態 | 開始 | 区切り | 終了 |
| --- | --- | --- | --- |
| 外 | 前半へ | 外のまま | 外のまま |
| 前半 | 前半のまま、開始を置き直す | 後半へ | 外へ |
| 後半 | 前半へ、開始を置き直す | 後半のまま | 跡を一つ記録し、外へ |

開始の行が入れ子になった形では、最後の開始の行からの跡だけを記録する。
内側を直すと、次の検査で外側が見つかる。
ファイルの終わりまで終了の行が無い形は、跡とみなさない。

### 二つのコード

跡がどこにあるかで、コードと重大度を分ける。

| コード | 場所 | dev | prod |
| --- | --- | --- | --- |
| G01104 | G01105 の場所のほか | エラー | エラー |
| G01105 | 一つのコードブロックの中か、`@listing` が取り込む行 | 警告 | エラー |

「一つのコードブロックの中」とは、開始の行から終了の行までのすべてが、一つのコードブロックの囲みの内側にあることをいう。
次の跡は、コードとして見せるものではないので G01104 とする。

- 囲みの行を含む跡と、二つのコードブロックにまたがる跡
- `quote` と `prose` の囲みの中の跡（散文である）
- `@math` を付けた `tikz` の囲みの中の跡（図を描く命令である）

二つのコードの文面は次のとおりとする。

```text
chapters/01.gm:12:1: error[G01104]: Git の衝突の跡が残っています。残す文を決めて、<<<<<<< から >>>>>>> までの印の行を消してください
  | <<<<<<< HEAD
```

```text
chapters/03.gm:40:1: warning[G01105]: コードの中に Git の衝突の跡があります。跡なら印の行を消し、見せるための例なら conflict-example=true を書いてください
  | <<<<<<< HEAD
```

位置は開始の行の全体とする。
関連する位置として終了の行を示し、`ここまでが衝突の跡です` と添える。
跡一つにつき、diagnostic を一つ出す。

G01104 が一つでもあるファイルでは、構文の diagnostics を G01104 と G01105 だけにする。
印の行が起こす G01010 などは、跡を直せば消えるからである。
このファイルの評価の diagnostics は、ほかの構文の誤りと同じく出ない。

### 例を通す印

コードブロックと `@listing` に、キーワード引数 `conflict-example` を足す。

````text
```text conflict-example=true
<<<<<<< HEAD
今日は晴れ。
=======
今日は雨。
>>>>>>> feature
```
````

値は `true` か `false` で、既定は `false` である。
構文解析の段で読むので、値は字のまま書き、式では書けない。
ほかの値は、今あるキーの誤った値と同じく G02166 とする。
`true` のコードブロックと `@listing` には、G01105 を出さない。
この引数は、紙面とほかの出力を変えない。

コードブロックの外で例を見せたいときは、行頭の字を `\<` のようにエスケープする。
箇条書きの中などで字下げしたコードブロックの例は、印の行も字下げされるので、引数を書かなくても diagnostic が出ない。

### 検査する段とファイル

検査は、原稿のファイルを構文解析するすべての入口で行う。
`golem check`、`golem build`、`golem lint`、`golem preflight`、`golem inspect`、LSP が、同じ diagnostics を出す。
`golem fmt` は、G01104 のある原稿を、ほかの構文の誤りと同じく整形しない。
G01105 だけの原稿は整形する。

| ファイル | 扱い |
| --- | --- |
| `.gm`（取り込まれるものを含む） | G01104 と G01105 |
| `@table` が読む CSV と TSV | G01104。読み込みの段で止め、列の数の誤り（G02154）は出さない |
| `@listing` が読むファイル | 取り込む行に一行でも重なる跡を G01105 とする。位置は読んだファイルの開始の行、関連する位置は終了の行と `@listing` とする |
| `manifest.toml`、`style.toml`、`preflight.toml`、`.emet` | 変えない。印の行は今も誤りになる |

### 文書

- `docs/diagnostics/01.md` に G01104 と G01105 の節を足し、`diagnostics.md` のプロファイルで変わるコードの一覧に G01105 を足す。
- `docs/specifications.md` と `docs/markup.md` に、跡の形、二つのコード、`conflict-example` を書く。

## 実装しないこと

- 印がそろわない形を止めること。`=======` だけの行は、Markdown の見出しの下線や飾りの線として書かれうる。
- 跡を直す機能。どちらの文を残すかは書き手が決める。
- 7 字でない印を見つけること。`conflict-marker-size` を変えたリポジトリの跡は、この検査を通る。
- `--force-print` で G01104 と G01105 を通すこと。どちらも原稿を直せば消える。
- `golem import markdown` の入力を検査すること。変換で印が消えることは確かめたので、必要なら別の ADR で決める。
- TOML の複数行の文字列と、`.emet` の文字列とコメントの中の跡を見つけること。

## 型とデータ構造

跡を見つける関数は、golem-syntax に置く純粋な関数とする。
golem-parser と golem-eval が同じ関数を使い、判定を二か所に書かない。

```haskell
-- | 衝突の跡。行の番号は 0 から数え、両端を含む。
data ConflictRegion = ConflictRegion
  { crOpenLine :: !Int,
    crCloseLine :: !Int,
    crOpen :: !(Int, Int),   -- 開始の行のバイト範囲（改行を含まない）
    crClose :: !(Int, Int)   -- 終了の行のバイト範囲（改行を含まない）
  }

conflictRegions :: Text -> [ConflictRegion]
```

golem-parser は、元のテキストの跡と、CST のコードブロックの範囲と引数を照らして、G01104 か G01105 を出す。
引数の中の文字列を読み直すときは、この検査をしない。
表のファイルの G01104 は golem-parser の読み込みの段が出し、`@listing` の G01105 は golem-eval が出す。
golem-eval の `CodeArgs` には `caConflictExample :: Bool` を、`profileDependentCodes` には G01105 を足す。

## 不変条件

- `I1`: `conflictRegions` が返す各範囲は、開始の行で始まり、終了の行で終わり、間に区切りの行を一つ以上含み、互いに重ならない。
- `I2`: 開始、区切り、終了の行がこの順に並び、その間に開始と終了の行がほかに無いなら、`conflictRegions` はその範囲を返す。
- `I3`: 改行をすべて LF にしたテキストと、すべて CRLF にしたテキストで、`conflictRegions` の行の番号は等しい。
- `I4`: すべての行を空白一つで字下げしたテキストでは、`conflictRegions` は空である。
- `I5`: `.gm` の跡の一つ一つは、G01104、G01105、`conflict-example=true` のコードブロックの中、のちょうど一つに当たる。
- `I6`: G01104 のある `.gm` の構文と評価の diagnostics は、G01104 と G01105 だけである。
- `I7`: G01104 か G01105 のある本を prod で組むと、終了コードは 1 で、出力を書かない。
- `I8`: 跡の無い本では、diagnostics と出力のバイト列がこの変更の前と等しい。
- `I9`: `conflict-example=true` を書いた原稿と、その引数だけを除いた原稿は、位置の情報を除いて同じ IR になる。

| 入力 | 期待 | 不変条件 |
| --- | --- | --- |
| 空のファイル | 跡なし | I1, I8 |
| `=======` だけ、`<<<<<<<` だけ | 跡なし | I1, I8 |
| 三つの印だけで、間の文が無い | 跡一つ | I2 |
| 開始と区切りがあり、終了が無い | 跡なし | I1 |
| 終了の行の後に改行が無い | 跡一つ | I2 |
| `diff3` の形 | 跡一つ、G01010 は出ない | I2, I6 |
| CRLF | LF と同じ行 | I3 |
| 印が 6 個、8 個 | 跡なし | I1 |
| `<<<<<<<HEAD`、`======= x` | 印の行ではない | I1 |
| 印を空白一つで字下げ | 跡なし | I4 |
| 後半に `=======` の行がもう一つある | 跡一つ | I2 |
| 開始、開始、区切り、終了 | 二つめの開始からの跡一つ | I1, I2 |
| 跡が二つ続く | 跡二つ | I1, I2 |
| コードブロックの中 | G01105 | I5, I7 |
| `conflict-example=true` のコードブロックの中 | diagnostic なし | I5, I9 |
| 跡の中に囲みの行がある | G01104 | I5 |
| `quote` の囲みの中 | G01104 | I5 |

## 受けいれ条件

- `A1`: 本文に跡のある本で、`golem check`、`golem build`、`golem preflight` が G01104 を出し、終了コード 1 を返す。
- `A2`: 引数の無いコードブロックに跡のある本で、`golem check` は警告を出して終了コード 0 を返し、`golem check --profile prod` と `golem preflight` は G01105 のエラーで終了コード 1 を返す。
- `A3`: A2 のコードブロックに `conflict-example=true` を書くと、三つのコマンドのどれも G01105 を出さない。
- `A4`: 1 列の CSV と、`@listing` で取り込むファイルの跡が、そのファイルの行の位置で報告される。
- `A5`: LSP が、跡のある原稿の開始の行に G01104 を出す。
- `A6`: リポジトリの見本の本とマニュアルの diagnostics が、この変更の前と等しい。
- `A7`: `golem fmt` は、G01104 のある原稿を書き換えない。

## テスト設計

- I1 から I4: golem-syntax の性質テスト。四つの印、7 個でない並び、字下げ、普通の行から選んだ列を作り、LF と CRLF でつなぐ。長さ 6 までの列は、すべての組を試す。
- I2 の実物: `git merge-file` で作った `merge`、`diff3`、`zdiff3` の出力を固定のファイルとして置き、跡が一つずつ見つかることを確かめる。
- I5 と I6: golem-parser のテスト。境界の表の入力を、本文、コードブロック、`quote` の囲み、字下げしたコードブロック、囲みをまたぐ形に置く。
- I7、A1 から A4、A7: golem-cli のテスト。小さな本を使い、終了コードと出力の有無を見る。
- I8 と A6: 今ある見本とマニュアルの検査を使う。
- I9: golem-eval のテスト。引数の有無だけが違う原稿の IR を比べる。
- A5: golem-lsp のテスト。跡を入れる編集と消す編集で、diagnostic が出て消えることを確かめる。

## トレードオフ

### コードの中の跡の扱い

コードの中では、例と本物の跡を字で見分けられない。
次の四つの案を比べた。

| 案 | 利点 | 欠点 |
| --- | --- | --- |
| 検査しない | 例を誤って止めない | コードの中の本物の跡が、黙って印刷される |
| 常に警告 | 例も止まらない | 印刷の前にも止まらない。例のある本では警告が消えない |
| 常にエラー、例には印 | 本物を必ず止める | 例のある本が、下書きの段階から止まる |
| dev は警告、prod はエラー、例には印（採用） | 下書きは止まらず、入稿の前には止まる | 例に引数を一つ書く手間がある |

採用した案は、書きかけの本を止めず、印刷の前に書き手の判断を一度だけ求める。
例のある今の本は、引数を書くまで prod で止まるが、直し方は diagnostic の文面に出る。
マニフェストで章ごとに検査を切る案は採らない。
その章の本文に残った本物の跡も通してしまうからである。

### 見のがすもの

`conflict-example=true` を書いたコードブロックの中に本物の跡が残っても、報告しない。
引数を書いたコードブロックだけを除くことで、見のがす範囲を狭くした。

書き手が印の行を一部だけ消した形も報告しない。
印がそろわない形まで止めると、飾りの線や見出しの下線を誤って止めるからである。

### 誤って止めるもの

CSV の引用符で囲んだセルに、行の先頭から始まる例を書くと G01104 になる。
これを通す引数は設けない。
表のセルに印の行を載せる本は、まれだと考える（推測）。

## 参考文献

- [git-merge: HOW CONFLICTS ARE PRESENTED](https://git-scm.com/docs/git-merge#_how_conflicts_are_presented)
- [gitattributes: conflict-marker-size](https://git-scm.com/docs/gitattributes#_conflict_marker_size)
- [git-diff](https://git-scm.com/docs/git-diff)（`--check`）
- [libgit2 v1.9.7 の `xmerge.c`](https://github.com/libgit2/libgit2/blob/v1.9.7/deps/xdiff/xmerge.c)
- [原稿の往復の調査](https://github.com/tett23/golem/pull/1909)
- [root ADR 0061](https://github.com/tett23/golem/blob/main/docs/adr/0061-five-digit-diagnostic-codes.md)（コードの番号）
- [root ADR 0685](https://github.com/tett23/golem/blob/main/docs/adr/0685-read-manuscripts-with-crlf.md)（CRLF の原稿）
- [root ADR 0798](https://github.com/tett23/golem/blob/main/docs/adr/0798-write-pdfs-stopped-only-by-golems-own-checks.md)（エラーを名指しで通す仕組み）
- [golem-driver ADR 0023](https://github.com/tett23/golem/blob/main/docs/golem-driver/adr/0023-code-block-book-features.md)（コードブロックの引数）
