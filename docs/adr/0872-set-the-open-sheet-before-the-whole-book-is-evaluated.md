# ADR 0872: 本の全体の評価を待たずに、開いているシートの PDF を返す

Status: accepted-pending

## 文脈

[ADR 0830](0830-build-only-the-open-sheet-in-the-language-server.md) は、開いているシートだけの PDF を返す `golem/sheetPdf` を `golem lsp` に足した。
評価の結果がメモリにあるときの応答は速い。
『安定から考える化学入門』（`samples/chemistry`、以下 chemistry）の `chapters/05.gm` では、混んだマシンでも、直してからの応答は壁時計の中央値で 3.4 秒だった。

しかし、サーバーを起動した直後の一回目は、本のすべてのシートの評価が終わるまで答えない。
同じ本の一回目は、混んだマシンで 177.3 秒かかった。
開いたシートに要らない評価まで待つからである。

この ADR は、全体の評価が終わる前に来た要求に、頼まれたシートだけを先に評価して答えることを決める。
ほかのシートで決まる番号は、前に組んだときの値で補い、仮の値だと応答で知らせる。
前の値がない番号は `?` と組む。
仮の値を使うのは、それが仮だと画面に示せるクライアントに答えるときだけとする。

段の名前（S0、S1、S2）と「チャネル」は、[ADR 0830](0830-build-only-the-open-sheet-in-the-language-server.md) と同じ意味で使う。
この ADR では、さらに次の語を使う。

- **全体の評価**：設定の読み込みから、すべてのシートの S0 を経て、S1 が終わるまで。
- **準備**：全体の評価のうち、S0 より前の部分。原稿の構文解析、設定、Emet の関数、プラグイン、参考文献の読み込みを含む。
- **組む範囲**：[ADR 0830](0830-build-only-the-open-sheet-in-the-language-server.md) の決まりで一緒に割り付けるシート。頼まれたシートと、改ページなしに続く前後のシートである。

## 調査した事項

コードの参照は、すべて [256b96ed2](https://github.com/tett23/golem/tree/256b96ed2aedfc5024002b242d6701efe10ead2b) の行を指す。

### 一回目の応答の時間

[ADR 0830](0830-build-only-the-open-sheet-in-the-language-server.md) を実装したバイナリで、サーバーを起動した直後の一回目の応答を 1 回ずつ測った。
マシンは M1 Max で、1 分の load average は約 130、CPU の空きは 0〜3% だった。

| 本 | 一回目の応答（壁時計、秒） |
| --- | ---: |
| math/logic | 2.6 |
| law-philosophy | 4.8 |
| regex-engine | 7.8 |
| マニュアル | 18.5 |
| chemistry | 177.3 |

空いたマシンでの時間は測っていない。

### 時間の大半は S0 である

chemistry の全体の評価では、S0 が CPU 時間のほとんどを占める。
`golem build --timings-detail` を二度測った結果を、次の表に示す。
二つはバイナリも混みかたも違うので、互いには比べない。

| 段 | 測定 1（CPU、秒） | 測定 2（CPU、秒） |
| --- | ---: | ---: |
| ビルドの全体 | 71.9 | 62.1 |
| 全体の評価（`evaluate`） | 記録なし | 39.8 |
| S0（`evaluate.s0`） | 50.3 | 37.8 |
| S1（`evaluate.s1`） | 0.05 | 0.2 未満 |

測定 2 は、[ADR 0830](0830-build-only-the-open-sheet-in-the-language-server.md) の実装より前の golem 0.1.0-rc4 のビルドで、2026-12-31 に、load average が約 110 のときに 1 回測った。
この測定では、全体の評価から S0 を引いた残りは CPU で 2.0 秒だった。

S0 の時間の大半は、図を描く Emet の関数が使う。
`golem check` の命令数は 364.0 G（G は 10 億）で、図の関数の中身を軽いものに替えると 57.9 G になった。
差は全体の約 84% である。

### 一つのシートの評価は短い

`manifest.toml` の章を一枚だけにして `golem check` を動かすと、多くの章は全体よりずっと短く終わった。
CPU 時間は、章によっては測っていない。

| 残した章 | 命令数（G） | CPU 時間（秒） |
| --- | ---: | ---: |
| `chapters/01.gm` | 10.1 | 未計測 |
| `chapters/03.gm` | 50.0 | 未計測 |
| `chapters/04.gm` | 74.5 | 7.6 |
| `chapters/05.gm` | 10.2 | 1.0 |
| `chapters/06.gm` | 35.0 | 未計測 |

ただし、ほかのシートのラベルへの参照は、G04003 のエラーになった。
したがって、シートを一枚だけ評価するには、ほかのシートの値を補う必要がある。
一枚だけの値には準備の時間も入っている。

### 一回目の応答が待つもの

要求は、二つの理由で全体の評価を待つ。

第一に、評価のロックを待つ。
起動したときの評価は、プロジェクトのロックを持ったまま、読み込みから結果の公開までを行う（[Server.hs#L762-L764](https://github.com/tett23/golem/blob/256b96ed2aedfc5024002b242d6701efe10ead2b/modules/golem-lsp/src/Golem/Lsp/Server.hs#L762-L764)）。
`golem/sheetPdf` は、同じロックを取って編集を評価してから、公開された結果を使う（[Server.hs#L771-L776](https://github.com/tett23/golem/blob/256b96ed2aedfc5024002b242d6701efe10ead2b/modules/golem-lsp/src/Golem/Lsp/Server.hs#L771-L776)）。

第二に、S1 がすべてのシートの S0 を使う。
S1 は、どこかのシートにエラーがあれば本を作らないので、すべてのシートの diagnostics を先に調べる（[Evaluate.hs#L660](https://github.com/tett23/golem/blob/256b96ed2aedfc5024002b242d6701efe10ead2b/modules/golem-evaluate/src/Golem/Evaluate.hs#L660)、[#L720](https://github.com/tett23/golem/blob/256b96ed2aedfc5024002b242d6701efe10ead2b/modules/golem-evaluate/src/Golem/Evaluate.hs#L720)）。

### 待ちは、起動の直後に限らない

見出しやラベルを直したときも、全体の評価を待つ。
言語サーバーが一つのファイルだけを評価しなおすのは、そのファイルの見出し、ラベル、外へ出す変数、`@import` などが変わらないときだけである。
変われば、プロジェクトの全体を評価しなおす（[Workspace.hs#L349-L357](https://github.com/tett23/golem/blob/256b96ed2aedfc5024002b242d6701efe10ead2b/modules/golem-lsp/src/Golem/Lsp/Workspace.hs#L349-L357)）。
前の S0 の結果は使わない（[Workspace.hs#L170](https://github.com/tett23/golem/blob/256b96ed2aedfc5024002b242d6701efe10ead2b/modules/golem-lsp/src/Golem/Lsp/Workspace.hs#L170)）。
この場合の応答の時間は、まだ測っていない。

### S0 は一つずつ順に進む

S0 は、`@import` の順に並べたシートを、一つのスレッドで先頭から順に評価する（[Evaluate.hs#L882-L887](https://github.com/tett23/golem/blob/256b96ed2aedfc5024002b242d6701efe10ead2b/modules/golem-evaluate/src/Golem/Evaluate.hs#L882-L887)）。
あるシートの S0 がほかのシートから受け取るのは、`@import` した先が外へ出す値だけである（[Evaluate.hs#L920-L928](https://github.com/tett23/golem/blob/256b96ed2aedfc5024002b242d6701efe10ead2b/modules/golem-evaluate/src/Golem/Evaluate.hs#L920-L928)）。
そのため、頼まれたシートとその `@import` の先だけを、先に評価できる。

Emet の関数の呼び出しは、同じ `.emet` の入口につき一度に一つしか走らない。
呼び出しのあいだ、入口ごとのロックを持つからである（[Embed.hs#L847](https://github.com/tett23/golem/blob/256b96ed2aedfc5024002b242d6701efe10ead2b/modules/golem-emet/src/Golem/Emet/Embed.hs#L847)）。
chemistry の `chapters/01.gm` から `chapters/06.gm` までは、どれも同じ `functions/art.emet` を使う。

### ほかのシートから来る値

一つのシートの紙面に要る、ほかのシートの値は、次のとおりである。

| 値 | 決まる段 | 今の `page-values.json` |
| --- | --- | --- |
| ページ番号、シートの始まりの位置 | S2 | ある |
| 見出し、図、コード、表、定理、式の番号の数え始め | S1（[Assemble.hs#L617-L618](https://github.com/tett23/golem/blob/256b96ed2aedfc5024002b242d6701efe10ead2b/modules/golem-assemble/src/Golem/Assemble.hs#L617-L618)） | ない |
| 脚注、傍注、後注の番号の数え始め | S1（[Assemble.hs#L1167-L1181](https://github.com/tett23/golem/blob/256b96ed2aedfc5024002b242d6701efe10ead2b/modules/golem-assemble/src/Golem/Assemble.hs#L1167-L1181)） | ない |
| ほかのシートのラベルの番号と題 | S1（[Assemble.hs#L990-L1007](https://github.com/tett23/golem/blob/256b96ed2aedfc5024002b242d6701efe10ead2b/modules/golem-assemble/src/Golem/Assemble.hs#L990-L1007)） | ない |
| 引用の番号 | S1（[Assemble.hs#L1264-L1271](https://github.com/tett23/golem/blob/256b96ed2aedfc5024002b242d6701efe10ead2b/modules/golem-assemble/src/Golem/Assemble.hs#L1264-L1271)） | ない |
| 章の総数 | S1（[Assemble.hs#L763](https://github.com/tett23/golem/blob/256b96ed2aedfc5024002b242d6701efe10ead2b/modules/golem-assemble/src/Golem/Assemble.hs#L763)） | ない |
| 柱に使う前の見出し、前のシートの最後のマスターページ | S1 の後（[BookPages.hs#L178-L179](https://github.com/tett23/golem/blob/256b96ed2aedfc5024002b242d6701efe10ead2b/modules/golem-typeset/src/Golem/Typeset/BookPages.hs#L178-L179)） | ない |
| 目次、索引、参考文献の一覧、`@channel` の一覧の中身 | S1 | ない |

`page-values.json` を読むコードは、名前を挙げたキーだけを読み、ほかのキーを無視する（[PageValues.hs#L138-L151](https://github.com/tett23/golem/blob/256b96ed2aedfc5024002b242d6701efe10ead2b/modules/golem-driver/src/Golem/Driver/PageValues.hs#L138-L151)）。

`page-values.json` の `inputs` には、`.emet`、画像、表のファイル、参考文献のデータが入らない（[Driver.hs#L2684-L2689](https://github.com/tett23/golem/blob/256b96ed2aedfc5024002b242d6701efe10ead2b/modules/golem-driver/src/Golem/Driver.hs#L2684-L2689)）。
したがって、`inputs` が一致しても、番号が今の入力のものだとは言い切れない。

### aleph の扱い

aleph は、応答の `kind` が `built` なら PDF を表示し、`pageNumbers` と `position` から状態文を作る（[sheet-preview.ts](https://github.com/tett23/aleph/blob/d686e56c/app/preview/sheet-preview.ts)）。
知らないキーは見ないので、応答にキーを足しても今の aleph は動く。

## 実装すること

### 1. 全体の評価が走っているあいだは、頼まれたシートを先に評価する

仮の値を示せるクライアントから `golem/sheetPdf` が来たときに、全体の評価が終わっていなければ、組む範囲のシートだけを評価して答える。
この動きを「先に組む」と呼ぶ。
仮の値を示せるかどうかは、クライアントが `initialize` で宣言する（第 7 節）。
起動した直後だけでなく、見出しの変更などで全体を評価しなおすときも、同じように先に組む。

手順は次のとおりとする。

1. 準備が終わるのを待つ。準備の結果は、S0 の終わりを待たずに、サーバーの中で使えるようにする。
2. 組む範囲のシートと、それらが `@import` する先だけの S0 を、別のスレッドで評価する。本文は、未保存の編集を含む今のものを使う。
3. そのシートだけで S1 を行い、ほかのシートの値を番号の記録（次の節）で補う。
4. [ADR 0830](0830-build-only-the-open-sheet-in-the-language-server.md) の決まりで割り付け、PDF を書いて答える。

先に組むための S0 が走っているあいだ、全体の評価は次のシートの S0 を始めない。
始めていたシートの S0 は止めない。
すでに終わったシートの S0 の結果は、本文が同じなら使う。
先に組むために評価した結果も、本文が同じなら全体の評価で使い、同じシートを二度評価しない。

全体の評価は、先に組む要求がなければ、エディタで開いているシートとその `@import` の先から始め、残りを今の順に続ける。
要求が来る前から、開いているシートの評価を進めるためである。

### 2. 番号の記録を `page-values.json` に足す

ほかのシートの値は、前に全体を組んだときの番号から補う。
この値を「番号の記録」と呼び、`page-values.json` にキー `numbering` として足す。
書くのは、今と同じく `golem build --target pdf --source-map` である。

番号の記録に入れるのは、「ほかのシートから来る値」の表の値のうち、番号、題の文字、マスターページの名前だけとする。
原稿の本文、図、評価の結果は入れない。
題は文字だけを残し、強調やルビなどの装飾は捨てる。

メンテナーは 2026-12-26 に、S0 と S1 をキャッシュしないと決めた。
番号の記録は S1 で決まる値の写しだが、全体の評価を省くためには使わない。
全体の評価はいつも行い、記録の値は、その結果が出るまでの仮の表示にだけ使う。

サーバーのメモリに、前に終わった全体の評価があるときは、ファイルよりもそれを優先する。
見出しを直したときは、直す前の本の値のほうが、前に組んだファイルより新しいからである。
メモリの本からは、ファイルと同じ形の番号の記録を作って使う。

### 3. 記録の値の使いかた

組む範囲の中で決まる値には、いつも今の値を使う。
記録の値を使うのは、範囲の外から来る値だけである。

- **番号の数え始め**：組む範囲の先頭のシートの、直前までの数を記録から取る。そこからは今の原稿で数える。
- **ラベルの参照**：範囲の中にラベルがあれば今の値を、なければ記録の値を使う。どちらにもなければ `?` と組む。
- **引用の番号**：記録の番号を使う。記録にない文献は `?` と組む。
- **章の総数、柱の見出し、マスターページ**：記録の値を使う。

番号の記録がないときも、全体の評価を待たずに答える。
このとき、範囲の外を見ないと決まらない番号は、ページ番号を除いて `?` と組み、1 から数えた番号は出さない。
ページ番号は [ADR 0830](0830-build-only-the-open-sheet-in-the-language-server.md) のまま扱い、`pageNumbers` で知らせる。
もっともらしいが誤った番号を出すと、読む人が正しい番号と見分けられないからである。

- 章の見出しの番号は `?` になる。
- 節や図の番号のように、いくつかの数をつないだ番号では、決まらない数だけを `?` にする。章の始まりから範囲に入っていれば、その章の最初の図は `図 ?.1` になる。
- 数え始めが範囲の中で決まる番号は、今の原稿で数えて出す。章ごとに数えなおす脚注がこれに当たる。本を通して数える脚注の番号は `?` になる。
- 範囲の外への参照、引用の番号、章の総数は `?` と組む。
- 柱に使う前の見出しは空にし、マスターページは既定のものを使う。どちらも番号ではないからである。

記録はあるが、組む範囲の先頭のシートが載っていないときは、数え始めを同じように扱う。

範囲の外を見ないと決められないエラーは、先に組むときには出さない。
存在しないラベルへの参照（G04003）と、章の外の番号（G04004）がこれに当たる。
これらは、全体の評価が終わった後に、今までどおり出す。

### 4. 先に組まない場合

次の場合は、今までどおり全体の評価が終わるのを待って答える。
前に組んだ番号だけでは、紙面を作れないからである。

- 組む範囲のシートに、`@toc`、`@index`、`@bibliography`、`@channel` の一覧がある。
- `manifest.toml` に `[[book-filters]]` がある。本のすべてのシートを引数に取るからである。
- 参考文献のスタイルが、引用を注にする形である。前の引用によって注の文が変わるからである。
- 準備を始めた後に、`manifest.toml`、`style.toml`、`.emet` など、本文でない入力か、`@import` か、読み込む画像や表の指定が変わった。

一覧があるかどうかは、組む範囲の S0 の結果で決める。

### 5. エラーの扱い

準備で見つかったエラーと、組む範囲の S0 のエラーがあれば、今までどおり `RequestFailed` を返す。
構文のエラーは準備で見つかるので、ほかのシートのものでも同じである。

ほかのシートの S0 のエラーは、先に組むときにはまだ分からない。
そのため、PDF を返した後で全体の評価がエラーを見つけることがある。
その後の要求には、[ADR 0830](0830-build-only-the-open-sheet-in-the-language-server.md) のとおりエラーを返す。

### 6. 仮の番号だと知らせる

応答に、キー `numbers` を足す。

| `numbers` | 意味 |
| --- | --- |
| `current` | 全体の評価の結果から組んだ |
| `provisional` | 先に組み、番号の記録を使った |
| `none` | 先に組んだが、番号の記録がないか、組む範囲の先頭のシートが記録に載っていなかった |

`inputs` のハッシュが一致していても、先に組んだ応答は `current` にしない。
`inputs` に入らない入力があるからである。
`pageNumbers` と `position` の決めかたは、[ADR 0830](0830-build-only-the-open-sheet-in-the-language-server.md) のまま変えない。

全体の評価が終わったら、サーバーは通知 `golem/sheetPdfRefresh` を送る。
評価がエラーで終わったときも送る。
送るのは、そのプロジェクトで前の全体の評価が終わってから、`numbers` が `current` でない PDF を返したときだけとする。
先に組んでいる途中で全体の評価が終わったときは、`numbers` が `current` でない応答を返した直後に送る。
受け取った側は、表示しているシートの `golem/sheetPdf` を送りなおす。

#### 決まらない番号の `?` の色

`golem/sheetPdf` の紙面で、決まらない値の代わりに golem が置いた `?` は、本文と違う色で組む。
字を赤（DeviceCMYK で C0 M100 Y100 K20）、その字の背後を淡い黄（C0 M5 Y30 K0）で塗る。
背後も塗るのは、もともと赤い字の中や、色地の上でも見分けられるようにするためである。
塗る範囲は、`?` の送り幅と、文字サイズの高さの四角とする。
縦組みでは、送りの向きを入れ替える。

- 色を付けるのは `?` の一字だけである。`図 ?.1` の `図` と `.1` は、もとの色のままにする。
- [ADR 0830](0830-build-only-the-open-sheet-in-the-language-server.md) が、ほかのシートへのページ番号の参照に置く `?` にも、同じ色を付ける。
- 原稿に書かれた `?` と、番号の記録から取った題の中の `?` には付けない。
- 番号の記録から取った、前に組んだときの番号には付けない。
- 色は、割り付けた後の描画だけで使う。字の幅、詰め、行の折り返しは、色のないときと同じにする。
- 紙面に描かない文字（PDF のしおり、リンクの説明など）は変えない。

色は設定で変えられない。
`golem build` が書く PDF、EPUB、HTML には、この色を付けない。

### 7. 互換

この変更は、今の aleph と古い golem のどちらとも組み合わせて使える。
先に組むことと通知は、クライアントが `initialize` の `capabilities.experimental.golem.provisionalNumbers` に `true` を書いたときだけ行う。
書いたクライアントは、`numbers` が `current` でない PDF の番号が仮だと画面に示し、通知を受けたら組みなおすことを約束する。
書いていないクライアントには、今までどおり全体の評価を待って答える。

- サーバーが `initialize` の応答で知らせる `capabilities.experimental.golem.sheetPdf` の版は `1` のままとする。引数は変わらず、応答はキーが増えるだけだからである。
- 応答に `numbers` がなければ、呼んだ側は `current` とみなす。古い golem は、全体の評価を待ってから答えるからである。
- `page-values.json` の `version` は `1` のままとする。`numbering` がないファイルは、番号の記録がないものとして読む。

今の aleph は宣言をしないので、一回目の待ちは変わらない。
aleph が宣言をし、仮の番号だと画面に示し、通知を受けて組みなおすことは、aleph の別の ADR で決める。

### 8. 時間の目標

chemistry の 30 ページまでのシートで、起動した直後の一回目の要求を受けてから、PDF を書き終えるまでを、空いた M1 Max の壁時計で、中央値 6 秒に組む範囲の S0 の CPU 時間を足した時間以内とする。
フォントの許可を待つ時間は含まない。

6 秒は、CPU 時間の合計に余裕を足した値である。
準備と S1 が 2.0 秒、シートの割り付けと PDF の書き出しが、[ADR 0830](0830-build-only-the-open-sheet-in-the-language-server.md) の測定で 2.34〜2.83 秒だった。
この見積もりなら、`chapters/05.gm` は 7 秒以内、`chapters/04.gm` は 14 秒以内になる。
空いたマシンでは壁時計が CPU 時間に近づくと見込むが、これは推測であり、まだ測っていない。

実装するときに測り、`docs/budgets.md` に予算として足す。

## 実装しないこと

次の案は、この ADR では採らない。

- **S0 の結果をディスクに残す**：二度目からの起動は速くなる見込みだが、メンテナーが S0 と S1 をキャッシュしないと決めている。初めて開く本では役に立たない。
- **S0 を複数のコアに分ける**：後に回す。chemistry の S0 の大半は Emet の関数で、同じ入口の呼び出しは一度に一つしか走らない。並べて走らせるには、入口をコアの数だけ作るなど、Emet との境界を先に変える必要がある。分けても、すべてのシートの評価を待つことは変わらない。マシンが混んでいれば、空いたコアもない。
- **評価器を速くする**：別に進める。IR の最適化の試行では、chemistry の命令数の減りは約 12% だった（[emet の記録](https://github.com/tett23/emet/blob/main/docs/research/2026-12-30-evaluation-ir-trials.md)）。この減りだけでは、一回目の待ちはなくならない。
- **本の側の関数を軽くする**：本の側の工夫として残す。電子雲の升目の密度を変えると、命令数は 364.0 G から 256.7 G に減った。しかし、図の見た目が変わり、ほかの本は速くならない。
- **見出しを直したときに、ほかのシートの S0 をメモリから使い回す**：別の ADR で扱う。全体の評価そのものを短くできる見込みがあるが、起動した直後の待ちは変わらない。

次のことも行わない。

- 前に組んだときの番号の一つ一つに、紙面の上で印を付けること。色を付けるのは、決まらない番号の `?` だけである。
- `golem build` の評価の順序や出力を変えること。`page-values.json` に `numbering` を足すことだけを除く。
- `inputs` に入らない入力を `page-values.json` に足し、`pageNumbers` の判定を直すこと。

採択のときは、[ADR 0830](0830-build-only-the-open-sheet-in-the-language-server.md) のステータスに、「S1 で決まるチャネルに、いつも今の値を使うこと」と「ほかのシートの評価のエラーで PDF を書かないこと」の、全体の評価が終わる前の扱いをこの ADR が置き換えることを記録する。

## 型とデータ構造

応答は、`built` にキーを一つ足す。

```typescript
type SheetPdfBuilt = {
  // ADR 0830 のキーに足す
  numbers: "current" | "provisional" | "none";
};
```

通知 `golem/sheetPdfRefresh` の引数は、次のとおりとする。

```typescript
type SheetPdfRefreshParams = { rootUri: string }; // 全体の評価が終わったプロジェクトのルート
```

`page-values.json` には、次の `numbering` を足す。

```typescript
type PageValues = {
  // ADR 0830 のキーに足す
  numbering?: {
    chapters: number; // 章の総数
    labels: Record<string, LabelNumber>;
    bibliographies: string[][]; // 参考文献の一覧ごとの、番号の順の文献のキー
    sheets: SheetNumbering[]; // manifest.toml の並びの順
  };
};
type LabelNumber = {
  sheet: string; // ラベルのあるシートのパス
  number?: { value: number } | { text: string };
  title: string; // 装飾を除いた文字
  note?: "footnote" | "sidenote" | "endnote";
};
type SheetNumbering = {
  path: string;
  before: Counters; // このシートの直前までの数
  bibliography: number; // 引用の番号を取る bibliographies の位置
  headings: { level: number; numbers?: number[]; number?: string; title: string }[];
  master?: string; // このシートの最後の @master が選ぶ名前
};
type Counters = {
  headings: number[]; // 階層ごとの番号
  unnumberedLevel?: number; // 続いている @nonumber の階層
  chapter?: number;
  figure: number;
  listing: number;
  table: number;
  theorems: Record<string, number>;
  math: number;
  footnote: number;
  sidenote: number;
  endnote: number;
};
```

## 不変条件

[ADR 0830](0830-build-only-the-open-sheet-in-the-language-server.md) の不変条件は、先に組むときも成り立つ。
この ADR は、次の条件を足す。

- `I1`: `numbers` は、応答の PDF を、今の入力の全体の評価の結果から組んだとき、かつそのときに限り、`current` である。
- `I2`: 先に組むとき、応答までに新しく始まる S0 は、組む範囲のシートと、それらが `@import` する先のものだけである。
- `I3`: 今の入力で組んだ番号の記録を使って先に組んだ PDF は、ほかのシートの題に装飾がなければ、全体の評価の後に組んだ同じシートの PDF と、各ページで同じ描画になる。
- `I4`: 全体の評価の結果（本と diagnostics）は、その途中に来た `golem/sheetPdf` の有無、数、時機によらない。
- `I5`: 仮の値を示せると宣言したクライアントに `numbers` が `current` でない PDF を返したら、その後に通知が一度だけ届く。届くのは、返した時点で全体の評価が終わっていれば直後、終わっていなければ次に終わったときである。全体の評価が終わるまでに何度返しても、通知は一度である。
- `I6`: 組む範囲の外にしかないラベルへの参照を理由に、先に組む要求が失敗することはない。
- `I7`: 番号の記録の有無と中身は、全体の評価の結果から組んだ PDF の番号を変えない。
- `I8`: 仮の値を示せると宣言していないクライアントには、`numbers` が `current` の PDF だけを返し、通知を送らない。
- `I9`: 先に組んだ PDF のページ番号でない番号のうち、範囲の中だけでは決まらず、番号の記録にも値がないものは `?` である。
- `I10`: `golem/sheetPdf` の紙面で色を変えて描く字は、決まらない値の代わりに golem が置いた `?` のすべてであり、それだけである。
- `I11`: `?` の色を変えても、すべての字の位置と行とページの分けかたは、色を変えないときと同じである。
- `I12`: `golem build` の出力は、この色の決まりによって変わらない。

次の表の要求は、断りがなければ、仮の値を示せると宣言したクライアントのものとする。

| 入力 | 期待 | 不変条件 |
| --- | --- | --- |
| 本のシートが一つだけで、評価の途中に要求 | 先に組み、`none` か `provisional`。終われば通知 | I1, I5 |
| 全体の評価が終わった後の要求 | `current`。通知は送らない | I1, I5 |
| 記録があり、原稿を変えずに起動した直後 | `provisional`。紙面は全体の評価の後と同じ | I1, I3 |
| 記録がなく、章の始まるシートを頼む | `none`。章の番号は `?`、最初の図は `?.1`、範囲の外への参照は `?` | I1, I6, I9 |
| 記録がなく、章の途中のシートを頼む | `none`。図の番号は `?.?` | I1, I9 |
| 記録に、組む範囲の先頭のシートが載っていない | `none`。数え始めは `?`、記録にあるラベルへの参照は記録の値 | I1, I9 |
| 原稿に `?` と書いた文と、決まらない番号の `?` が同じ行にある | 番号の `?` だけが色付き。字の位置は変わらない | I10, I11 |
| 赤い字のスタイルや色地の見出しの中に、決まらない番号がある | `?` の背後が淡い黄で、字が赤 | I10 |
| 別のシートのラベルの題が `なぜ?` で、記録から取って組む | 題の `?` に色は付かない | I10 |
| 柱、数式の番号、脚注の番号に `?` が出る | どれも色付き | I10 |
| 宣言していないクライアントが、起動した直後に要求 | 全体の評価を待ち、`current`。通知は送らない | I1, I8 |
| 起動した直後で、`page-values.json` に `numbering` がない | `numbers` は `none`。ページ番号は記録の値 | I1 |
| 記録より後に、前の章を一つ足した | `provisional`。章の番号は記録の値で、通知の後に直る | I1, I5, I7 |
| 記録にも本にもないラベルへの参照 | `?` と組む。全体の評価の後は G04003 | I4, I6, I9 |
| 頼んだシートがほかの `.gm` を `@import` する | `@import` の先も先に評価する | I2 |
| 頼んだシートの S0 が、全体の評価ですでに走っている | その終わりを待って使う | I2, I4 |
| ほかのシートに S0 のエラーがある | PDF を返す。通知の後の要求はエラー | I4, I5 |
| 頼んだシートに `@toc` がある | 全体の評価を待ち、`current` | I1 |
| 先に組んでいる途中で、全体の評価が終わる | `provisional` か `none` を返し、直後に通知を送る。次の要求は `current` | I1, I5 |
| 全体の評価の途中に二度要求し、一度目を取り消す | 二度目だけが書く。通知は多くて一度 | I4, I5 |
| 見出しを直した直後の要求 | メモリの前の本の値で先に組み、`provisional` | I1, I2 |

## 受けいれ条件

- `A1`: chemistry、マニュアル、regex-engine、law-philosophy、logic の、先に組むすべてのシートで、I3 を画素の比較で満たす。題の装飾が違いの原因であるページは、一覧にして除く。
- `A2`: chemistry の `chapters/05.gm` と `chapters/04.gm` で、「時間の目標」を満たす。
- `A3`: 空いたマシンで、5 冊の一回目の応答の壁時計と CPU 時間、全体の評価が終わるまでの時間を、変更の前と後で測る。記録を `docs/benchmarks/` に、予算を `docs/budgets.md` に足す。

## テスト設計

- I1、I3、I5 から I9 までは、言語サーバーに要求を送る自動テストで確かめる。[ADR 0830](0830-build-only-the-open-sheet-in-the-language-server.md) のテストと同じく固定の小さい本を使い、境界の表の行ごとに一つ以上のテストを書く。
- I10 と I11 は、書いた PDF の描画の命令から、色を変えた字と全部の字の位置を取り出して確かめる。I12 は、`golem build` の PDF がこの変更の前と同じであることで確かめる。
- I2 と I4 は、S0 を始めてよい時機をテストが決められるようにし、始まったシートの名前と順序を記録して確かめる。頼まれていないシートの S0 を止めたまま、応答が届くことも確かめる。
- I4 は、要求を送らないときと、途中で送ったときの、本と diagnostics が等しいことで確かめる。
- A1 は、[ADR 0830](0830-build-only-the-open-sheet-in-the-language-server.md) の `scripts/samples/sheet-pdf.sh` に、起動した直後の要求と通知の後の要求を比べる動きを足し、実装のときに 5 冊に対して動かす。時間がかかるので、プルリクエストの CI には入れない。
- A2 と A3 は、サーバーを 5 回起動し、一回目の応答の中央値を採る。

## トレードオフ

- 一回目の紙面の番号は、仮のことがある。前に組んだ後で章や図を足していれば、通知の後に番号が変わり、行の位置も動くことがある。
- 記録がない本では、章や図の番号の一部が、全体の評価が終わるまで `?` になる。待たせるよりも、本文と図を先に見せることを選んだ。
- 仮の値を示せないクライアントの一回目は、今と同じだけ待つ。
- 重い図を持つシートそのものは速くならない。`chapters/04.gm` は、一枚だけでも CPU で 7.6 秒かかる。
- 全体の評価が Emet の関数を呼んでいる最中に要求が来ると、同じ入口の呼び出しが終わるのを待つ。その後も、始まっていたシートの評価が終わるまでは、呼び出しを取り合う。一度の呼び出しの長さは測っていない。
- 目次、索引、参考文献のシートの一回目は、今と同じだけ待つ。
- S1 を、一部のシートと番号の記録から始められる形に変える。数え始めを受け取る引数が増え、番号を足す変更では記録の形も合わせて変える必要がある。
- `page-values.json` が大きくなる。増える量は測っていない。

## 参考文献

なし
