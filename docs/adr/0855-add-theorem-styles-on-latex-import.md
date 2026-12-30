# ADR 0855: LaTeX の取り込みで、足りない定理のスタイルを style.toml に足す

Status: accepted-pending {"depends":["docs/adr/0835-limit-latex-import-to-counted-commands.md"]}

## 文脈

LaTeX の原稿は、定理や補題の環境を `\newtheorem` で宣言する。
[root ADR 0835](0835-limit-latex-import-to-counted-commands.md) は、宣言された環境を同じ名前の段落スタイルの段落に写し、足りないスタイルの名前を警告に書くと決めた。
「宣言から設定を作ることは、この ADR では決めない」ので、人が `style.toml` に設定を足すまで、原稿は dev でも組めない。

この ADR は、締切の直前の学生がこの手作業をせずに済むように、`golem import latex` が設定を足すことを決める。
雛形から紙面の設定を読む検討のうち、定理の宣言だけを切り出した。
[root ADR 0835](0835-limit-latex-import-to-counted-commands.md) の実装の後に実装する。

## 調査した事項

ソースは `92ffa2fa0` で、[Aleph](https://github.com/tett23/aleph) は `135a19bd` で読んだ。
組版は、手元の `golem 0.1.0-rc4` と `--target text` で確かめた。

### 定理の設定

[root ADR 0641](0641-theorems-and-number-formats.md) の `[theorems.<段落スタイル>]` は、段落スタイルに頭書き（「定理 1.1」のような語と番号）を付ける。
空の `[paragraph-styles.thm]` と、`name` だけの `[theorems.thm]` を足すと、「定理 1.1　本文」と組めた。
`based-on` のない段落スタイルは `body` を引き継ぐので、見た目は本文と同じである。

番号には限りがある。

- 書式を `{n}` にしても、番号は階層 1 の見出しごとに 1 に戻る。
- 節の番号は書けない。書式の `{2}` は空になる。
- 番号のある階層 1 の見出しより前の定理に `{chapter}` を使うと、G04004 のエラーになる。

頭書きは、環境ではなく段落に付く。
一つの `@style thm` に段落を二つ入れると「定理 1.1」と「定理 1.2」が出て、リストだけを入れると頭書きは付かなかった。

### スタイルの名前

スタイルの名前は、英小文字で始まり、英小文字、数字、`-` だけからなる（[Checks.hs](https://github.com/tett23/golem/blob/92ffa2fa057942d1bd8879b08eac5ab83cf15b65/modules/golem-project/src/Golem/Project/Style/Checks.hs#L529-L532)）。
`定理`、`thm*`、`1a` は、引用符で囲んでもエラー（G03146）になった。

### 末尾への追記

`style.toml` の末尾に二つの表を足した結果は、元の書き方で分かれた。

| 元の書き方 | 結果 |
| --- | --- |
| 空、`[paragraph-styles]` の表、点でつないだ `paragraph-styles.x.indent` | 組める |
| `paragraph-styles = {…}`、`theorems = {…}` | エラー（G03006） |
| すでに `[paragraph-styles.thm]` か `theorems.thm.name` がある | エラー（G03006） |
| `[theorems.thm]` だけがある | 元からエラー（G03425） |
| CRLF、BOM、UTF-8 でないバイト列 | 元から読めない |

`golem migrate` は、同じフォルダーの一時ファイルに書き、元が変わっていないことを確かめてから置き換える（[Migrate.hs](https://github.com/tett23/golem/blob/92ffa2fa057942d1bd8879b08eac5ab83cf15b65/modules/golem-cli/shared/Golem/Cli/Migrate.hs#L281-L306)）。

### Aleph の取り込み

Aleph は `golem import latex - --output -` を呼ぶ（[mdconvert.rs](https://github.com/tett23/aleph/blob/135a19bd5d758ecc74acfc292ecbea56234cd92b/src-tauri/src/mdconvert.rs#L64)）。
出力先と原稿のフォルダーは、golem に伝わらない。
プレビューには、標準エラーのうち `-:行:列: warning[コード]: メッセージ` と、同じ形の `error` の行だけが出る。
`golem import` に `--format json` はない。

## 実装すること

### 足すもの

対象は、`\newtheorem` で宣言され、本文に現れる環境である。
題があるために未変換の印（[root ADR 0834](0834-stop-builds-that-keep-unconverted-imports.md)）になる環境も、人が印を直すときに使うので含む。

| 段落スタイル | `[theorems]` の設定 | すること |
| --- | --- | --- |
| ない | ない | 両方を足す |
| ない | ある | 段落スタイルだけを足す |
| ある | ある | 何もしない |
| ある | ない | 足さず、頭書きが付かないことを警告する |

最後の行で足すと、そのスタイルを使うほかの章にも番号が付く。

```toml

[paragraph-styles.thm]

[theorems.thm]
name = "定理"
counter = "thm"
```

`number` は、既定の `{chapter}.{n}` と違うときだけ書く。
見た目のキーは書かず、本文と同じ書体で組む。

### 番号の写し方

| 宣言 | 設定 | 警告 |
| --- | --- | --- |
| `\newtheorem*{rem}{注}` | `numbered = false` | なし |
| `\newtheorem{thm}{定理}[chapter]` など、階層 1 に写る見出しを指すもの | 自分の `counter` | なし |
| `\newtheorem{lem}[thm]{補題}` | `thm` と同じ `counter` と `number` | なし |
| `\newtheorem{thm}{定理}` | 自分の `counter` | 通しの番号が、章ごとの番号になる |
| ほかの見出しやカウンターを指すもの | 自分の `counter` | 指した単位では数え直さない |

番号を共有する環境の集まりを、組と呼ぶ。
組のどれかの `[theorems]` の設定がすでにあれば、宣言の順で最初のものの `counter` と `number` を使う。
なければ、組のおおもとの環境のスタイル名を `counter` にする。
組の外の設定がその名前を使っていれば、`-2`、`-3` と、空いている名前まで番号を上げて付ける。
`counter` を省いた設定は、`numbered = false` でなければ、既定の `theorem` を使っているとみなす。

### 名前と頭書きの語

環境の名前は信頼できない入力なので、次の順に写す。

1. 英大文字を小文字にする。
2. ASCII の許さない字の続きを、一つの `-` に替える。
3. ASCII でない字は、`u` と 16 進の符号位置に替え、`-` で区切る（`定理` は `u5b9a-u7406`）。
4. 英小文字で始まらなければ、頭に `t-` を付ける。
5. 組み込みの段落スタイルか、ほかの環境と重なれば、上と同じく番号を付ける。変えずに使える名前を先に決め、残りは宣言の順に決める。

`.gm` の `@style` にも同じ名前を書き、名前が変わったときは対応を警告に書く。

頭書きの語は、TOML の基本の文字列（`"…"`）で書く。
`"`、`\`、制御文字はエスケープし、改行は空白にする。
語に命令が残るか、語が空なら、環境の元の名前を語にして警告する。
名前が空の宣言は無視する。
同じ名前の宣言が重なれば、最初のものを使って警告する。

### 環境の写し方

`@style` は、環境の最初の段落だけに付け、続きは本文として書く。
全部に付けると、一つの定理に番号が二つ以上出る。
段落でも数式でもないもので始まる環境は、全体を未変換の印にする。

### style.toml を書く条件

OUTPUT のあるフォルダーの、シンボリックリンクを解いたパスから上へたどり、最初に `manifest.toml` のあるフォルダーを本のルートとする。
次のすべてを満たすときだけ、ルートの直下の `style.toml` に足す。

- OUTPUT が `-` ではなく、本のルートがある。
- `style.toml` がないか、シンボリックリンクでない、書き込める通常のファイルで、golem が TOML として読める。
- 足した全文を読み直した値が、今の値に、足す設定だけを加えた値と等しい。

`style.toml` がなければ作り、末尾に改行がなければ一つ置いてから足す。
条件を満たさなければ何も書かず、理由と、足すべき TOML を表示する。
本のルートが分からなければ、対象のすべての TOML を表示する。

### 書く順

先に `.gm` を書き、失敗すれば `style.toml` に触れずに終了コード 1 で終わる。
次に `style.toml` を、`golem migrate` と同じ手順で置き換える。
新しく作るときは、`.gm` と同じく上書きしない。
読んだ後に `style.toml` が変わっていたか、置き換えに失敗したときは、理由と TOML を表示する。
`.gm` を書けていれば、終了コードは 0 とする。

### 取り込み直し

すでにある名前は足さないので、人が直した設定は戻らない。
人が段落スタイルを消していれば、足さないと取り込んだ `.gm` を組めないので、もう一度足す。
`[theorems.<名前>]` だけを消していれば、足さない。

### 知らせ方

足した環境と、足せなかった環境ごとに、新しい警告を標準エラーに一行で出す。
位置は宣言とし、コードは実装のときに割り当てる。

```text
main.tex:5:1: warning[Gxxxxx]: 段落スタイル thm（定理）を style.toml に足しました
```

足していなければ、「style.toml に足してください」と書く。
警告は `style.toml` を書いた後に出し、続けて TOML を表示する。

### エディタから取り込むとき

Aleph は、足す設定を保存の前に見せ、`.gm` や `manifest.toml` と一緒に保存する。
そのため golem は、ファイルを書かずに、`.gm` と足す設定を返す形も持つ。
Aleph の画面と保存は、Aleph の側の ADR で決める。

```console
$ golem import latex main.tex --project ../book --snapshot-stdin --output - --format json
```

| オプション | 役割 |
| --- | --- |
| `--snapshot-stdin` | 保存していないファイルの中身を、標準入力から読む。`--output -` と `--format json` が要る |
| `--project DIR` | 本のルート。省くと、足す設定を見せるだけになる |
| `--format json` | 結果を一行の JSON で標準出力に書く |

`--project` と `--format json` は、`--snapshot-stdin` とだけ使える。
この決まりの違反、`-` の INPUT、DIR の外にある標準入力のパスは、使い方の誤り（終了コード 2）とする。

標準入力は、`golem kinsoku` と同じ `{"revision":…,"files":{…}}` の JSON とする。
パスは DIR からの相対で書き、DIR がなければ INPUT のフォルダーからの相対で書く。
表にあるファイルは表の中身を、ないファイルはディスクを読む。
`\input`、`.cls`、`.sty` を読む範囲は、[root ADR 0835](0835-limit-latex-import-to-counted-commands.md) のとおり INPUT のフォルダーの中とする。
DIR に `manifest.toml` がなければ、親のフォルダーはたどらず、`blocked` を返す。

標準出力は次の形とする。

```json
{"schema":1,"gm":"…","style":{"status":"append","toml":"\n[paragraph-styles.thm]\n…","added":[{"environment":"thm","style":"thm","example":"定理 1.1","numbered":true,"shares":null}]}}
```

| `status` | 意味 |
| --- | --- |
| `none` | 足す設定がない |
| `append` | `toml` を、今の `style.toml` の中身の直後にそのままつなげばよい |
| `blocked` | DIR がないか、「style.toml を書く条件」を満たさない。理由を `reason` に、見せるための設定を `toml` に入れる |

`append` の `toml` は、要るときは先頭に改行を含み、つないだ全文を読み直して確かめてから返す。
`example` は章と番号を 1 とした頭書き、`shares` は番号を共有する相手の頭書きである。

diagnostics は、今の形で標準エラーに出す。
JSON と重なる「足しました」と「足してください」の警告は出さない。
変換のエラーでは JSON を書かず、終了コード 1 とする。

端末から取り込む間に Aleph で `style.toml` を編集していれば、外の変更を合わせる Aleph の今の仕組みに任せる。

### 前の ADR との関係

[root ADR 0835](0835-limit-latex-import-to-counted-commands.md) の「名前で写す表」の `\newtheorem` の行と、設定を作らないという記述を補う。
採択したら、同 ADR のステータスに記録する。

## 実装しないこと

- 今ある設定の変更と整形、TOML の新しい書き方、設定の継承。
- `\theoremstyle` の見た目、`proof` 環境、`\declaretheorem`、通しの番号、節ごとの番号。
- 出版プロファイルが選ぶ別のスタイルのファイルへの追記。

## 不変条件

- I1: 取り込みの後の `style.toml` のバイト列は、前のバイト列で始まる（なければ空とみなす）。
- I2: 書いた `style.toml` を読んだ値は、前の値に、足した名前の設定だけを加えたものに等しい。
- I3: `style.toml` に足した取り込みで、`.gm` に書いた定理の段落スタイルは、どれも `style.toml` にある。
- I4: 足した後の本で同じ入力をもう一度取り込んでも、`style.toml` のバイト列は変わらない。
- I5: OUTPUT のほかに中身を変えるファイルは、本のルートの、シンボリックリンクでない `style.toml` だけである。
- I6: 写した名前はスタイルの名前の形に合い、一つの取り込みの中で重ならず、組み込みの段落スタイルの名前にもならない。
- I7: 置き換えの手順のどこで止めても、`style.toml` は前の内容か、足し終えた内容である。
- I8: `.gm` を書けなかった取り込みは、`style.toml` を変えない。
- I9: 未変換の印にならず、`[theorems]` の設定がある環境は、一つにつき、頭書きをちょうど一つ出す。
- I10: 足したと知らせた名前の集合は、`style.toml` に加わった段落スタイルの名前の集合に等しい。
- I11: `--snapshot-stdin` の取り込みは、どのファイルも変えない。
- I12: `append` の `toml` を今の中身につないだバイト列は、同じ入力を端末から取り込んだ後の `style.toml` に等しい。

| 入力 | 期待 | 不変条件 |
| --- | --- | --- |
| 宣言がない、または使わない | 変えない | I1, I10 |
| `style.toml` がない、空、末尾に改行がない | 足して組める | I1, I2, I3 |
| `[paragraph-styles.thm]` だけがある | 変えずに警告 | I1, I10 |
| `[theorems.thm]` だけがある | 段落スタイルだけを足す | I2, I3, I10 |
| インラインの表、CRLF | 変えずに TOML を表示 | I1, I10 |
| コメントがある | 前のバイト列の後に足す | I1, I2 |
| 足した語を人が直してから二度目 | 直した語のまま | I1, I4 |
| 足した二つの表を人が消してから二度目 | もう一度足す | I3 |
| OUTPUT が既にある | 終了コード 1 で変えない | I8 |
| 本の外を指すリンクの下の OUTPUT、リンクの `style.toml` | 変えずに TOML を表示 | I5 |
| `Thm` と `thm`、`定理`、`1a`、`code`、空白や引用符のある名前 | 使える名前に写る | I6 |
| TOML で特別な字のある語 | 読み直すと元の語 | I2 |
| 読んだ後に別のプロセスが書き換える | 変えずに TOML を表示 | I1, I7 |
| 標準入力で渡した、保存していない `style.toml` | その中身で足りない設定を決め、ディスクは変えない | I11, I12 |
| 二つの段落の環境、リストで始まる環境 | 頭書きが一つ、未変換の印 | I9 |

## 受けいれ条件

- A1: `\newtheorem` の五つの形を持つ原稿を新しい本に取り込み、直さずに dev の `golem build --target text` を動かすと、終了コード 0 で、宣言した語が出る。
- A2: 標準入力と標準出力で取り込むと、標準出力は `.gm` だけで、足すべきスタイルの警告は `-:行:列: warning[` で始まる一行になる。
- A3: 保存していない `style.toml` を標準入力で渡すと、ディスクではなくその中身で、足りない設定を決める。

## テスト設計

- `root ADR 0855 I1`、`I2`、`I4`：表の入力と、Hedgehog で作った `style.toml` で、前後のバイト列と値を比べる。
- `root ADR 0855 I3`、`I9`、`A1`：取り込んだ本を組み、頭書きを数える。
- `root ADR 0855 I5`、`I7`、`I8`：リンク、既にある OUTPUT、読んだ後に変わる `style.toml`、書けないフォルダーで、バイト列を比べる。
- `root ADR 0855 I6`：任意の文字列の組を写す。
- `root ADR 0855 I11`、`I12`、`A3`：同じ入力を二つの呼び方で取り込み、フォルダーの全ファイルと、つないだ結果を比べる。
- `root ADR 0855 I10`、`A2`：警告と `style.toml` の差を突き合わせる。

## トレードオフ

確かめてから置き換えるまでの間の別のプロセスの変更は失われる。

番号のある章より前の定理は、G04004 で組めないままである。
書式を `{n}` にすれば組めるが、違う章に同じ番号が出るので選ばない。

次の案は退けた。

- ASCII でない名前を `theorem`、`theorem-2` と写す。章を別々に取り込むと、同じ名前が別の環境を指しうる。
- 組版のときに、ない段落スタイルを本文とみなす。名前の書き間違いに気づけなくなる。
- 使っていない宣言も足す。人が消した設定が、取り込みのたびに戻る。

## 参考文献

- [root ADR 0641](0641-theorems-and-number-formats.md)
- [root ADR 0834](0834-stop-builds-that-keep-unconverted-imports.md)
- [root ADR 0835](0835-limit-latex-import-to-counted-commands.md)
