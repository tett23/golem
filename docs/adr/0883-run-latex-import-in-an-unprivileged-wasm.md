# ADR 0883: LaTeX の取り込みを、権限のない WebAssembly の中で動かす

Status: accepted-pending {"depends":["docs/adr/0835-limit-latex-import-to-counted-commands.md"]}

## 文脈

LaTeX の変換器を WebAssembly（wasm）のモジュールに分けると、変換器が触れられるのは、原稿のフォルダーから golem が渡すファイルだけになり、時間とメモリーも外から止められる。
ただし、危険がすべて消えるわけではない。
wasmtime 自体の不具合、変換した原稿の中身、golem の側でファイルを読む部分の危険は残る。

この ADR は、メンテナーの心配と問いに答える。
心配は、他人の書いた LaTeX を勝手に動かすのは危ないので隔離したい、というものである。
問いは、wasm のモジュールに分ければ安全にできるのではないか、というものである。
研究室の雛形を取り込むときは、他人の書いた `.tex`、`.cls`、`.sty` が入力になる。

一方で、Golem の価値は、締切直前の大学院生を徹夜させないことにある。
隔離のために正しい論文の取り込みが止まれば、その価値を損なう。

そこで、変換器を実際に wasm に組んで三つの OS で動かし、出力、時間、メモリー、配布物の大きさを測った。
測った結果は、wasm に分ける案を支えた。
この ADR は、変換器を権限のない wasm の中で動かし、計算の量とメモリーに上限を付けることを決める。

## 調査した事項

Golem は [`085e3e8f3`](https://github.com/tett23/golem/tree/085e3e8f379f80d0b2763e5eb9bdbf439ecff56c)、Aleph は [`a417c645`](https://github.com/tett23/aleph/tree/a417c645c4c0ea3a4cb20e3ae8f5ba2ed45e2358) を読んだ。

### TeX は動いていない

Golem にも Aleph にも、TeX の処理系を起動する箇所は見つからなかった。
`golem import latex` は、LaTeX を自前の文法で読み、差し込むだけのマクロを自前で展開する。

- Golem の製品の Haskell で外部のプログラムを起動するのは、git を呼ぶ [`SuiteLock.hs`](https://github.com/tett23/golem/blob/085e3e8f379f80d0b2763e5eb9bdbf439ecff56c/modules/golem-cli/app/Golem/Cli/SuiteLock.hs#L265-L301) と、ktav を呼ぶ [`FontLicense.hs`](https://github.com/tett23/golem/blob/085e3e8f379f80d0b2763e5eb9bdbf439ecff56c/modules/golem-cli/app/Golem/Cli/FontLicense.hs#L143-L158) だけだった。`modules/` を `System.Process`、`createProcess`、`readProcess`、`callProcess`、`rawSystem`、`spawnProcess`、`executeFile`、`forkProcess` で検索した。
- Golem の `modules/`、`scripts/`、`.github/` と、Aleph の `src/`、`src-tauri/src/`、`scripts/` を、`pdflatex`、`lualatex`、`xelatex`、`uplatex`、`platex`、`pdftex`、`dvipdfmx`、`dvisvgm`、`latexmk`、`tectonic` で検索した。Aleph には一つもなく、Golem ではテストとその fixture の説明にだけあった。
- 変換の本体の [`importLatex`](https://github.com/tett23/golem/blob/085e3e8f379f80d0b2763e5eb9bdbf439ecff56c/modules/golem-markdown/src/Golem/Markdown/Convert.hs#L220) は、型が `(Monad m) => (FilePath -> m LatexFile) -> …` で、外に触れる手段は、渡されたファイルの読み手だけである。

### 信頼できない原稿にできること

悪意のある書き方を並べた原稿を、手元の macOS で組んだ `golem import latex` に渡した。
変換は終了コード 0 で終わり、書かれたのは出力と `style.toml` への追記だけだった。

| 試したこと | 結果 |
| --- | --- |
| `\input{../out/secret}`、`\input{/etc/hosts}`、`\input{~/.zshrc}` | 読まずに未変換の印 |
| 外のファイルかフォルダーを指すシンボリックリンク、名前付きパイプ、`/dev/zero` へのリンク | 読まずに未変換の印 |
| フォルダーの中に置いた、外のファイルのハードリンク | 読む。通常のファイルと区別できない |
| `\write18`、`\ShellEscape`、`\directlua`、`\input{\|"コマンド"}` | 何も起動せずに未変換の印 |
| `\openout`、`\write`、`\openin`、`\read` | ファイルに触れずに未変換の印 |
| 本文、`\verb`、`verbatim`、脚注、リンク、未変換の印の中に書いた `@import` か `[import …]` | エスケープされるか、コードブロックか文字列の中に残り、Golem の命令にならない |
| `\newtheorem` の名前に書いた `"`、改行、`[plugins.x]` | TOML の文字列としてエスケープされ、設定のキーにならない |
| `\includegraphics` の `../`、絶対パス、URL | `.gm` にはそのまま残り、`golem check` が G02060 のエラーにする |
| `\url{file:///etc/passwd}` | `.gm` にはそのまま残り、`golem check` が G02125 のエラーにする |

したがって、今の変換器で現実に残る危険は、時間とメモリーを使い切る入力である。
[root ADR 0879](0879-lower-the-expansion-count-limit-of-latex-import.md) が展開の回数の上限を 10,000 に下げても、長い本文を写すマクロは数十回の呼び出しで足りるので止まらない。

### 自分のプロセスの中で付ける上限の弱点

GHC の実行時システム（RTS）には、ヒープの上限を決める `-M` がある。
この ADR の前の案は、`-M2g` と、CPU 時間を見張るスレッドで変換を止めるものだった。

この案には、止められない処理が残る。
メモリーを割り当てない無限ループと、CPU 時間が 2 秒を超えたら例外を投げる見張りを、確かめ用の小さな Haskell のプログラムで動かした。
例外は `-N1` でも `-N2` でも届かず、プログラムは、試験用に付けた 8 秒の `RLIMIT_CPU` で OS に止められるまで回り続けた。
macOS（手元）と Linux（CI）で同じ結果になった。

### 試作

変換器を wasm に組む試作を作り、GitHub Actions で動かした。
試作のコードは、[`fcc2fea42`](https://github.com/tett23/golem/tree/fcc2fea42fac846ff3388910653e3f39cf5508ff/experiments/latex-import-wasm) にある。
実行の記録は、上限を変えながら測った [1 回目](https://github.com/tett23/golem/actions/runs/52971510715) と、この ADR の上限で測った [2 回目](https://github.com/tett23/golem/actions/runs/52992222300) である。

- モジュールは、golem-markdown と、それが使う golem のモジュール 14 個を、`scripts/fetch-ghc-wasm.sh` の GHC で wasm32 に組んだものである。
- ホストは、[`golem_plugin.c`](https://github.com/tett23/golem/blob/085e3e8f379f80d0b2763e5eb9bdbf439ecff56c/modules/golem-plugin/cbits/golem_plugin.c) と同じ wasmtime 48.0.12 の C API を使う小さな C のプログラムである。
- 動かしたマシンは、`ubuntu-24.04`（x86-64）、`macos-15`（arm64）、`windows-2025`（x86-64）である。

#### 権限を渡さずに動く

モジュールは、WASI の関数を 18 個 import する。
試作のホストは WASI の実装を一つもつながず、18 個すべてに、空の答えか「そのファイルはない」という答えを返した。
時計は、いつも 0 を返す。
変換は、この答えだけで最後まで進んだ。

#### 出力はネイティブと一致した

`.gm`、警告、diagnostics を、同じコミットのネイティブの変換器の出力とバイト列で比べた。

- [root ADR 0835](0835-limit-latex-import-to-counted-commands.md) の標本の 23 原稿を含む、雛形の `.tex` 90 個がすべて一致した。雛形はライセンスのないものを含むので、手元の macOS だけで比べた。
- 作った原稿 18 個のうち、上限の中で終わったものは、三つの OS ですべて一致した。止まったものは、三つの OS で同じ理由により止まった。

#### 大きさと、読み込みの時間

| もの | 大きさ | 圧縮した大きさ（zstd -19） |
| --- | --- | --- |
| wasm | 8.1 MB | 0.93 MB |
| コンパイルした機械語（cwasm）、Linux x86-64 | 30.1 MB | 3.5 MB |
| 同、macOS arm64 | 33.1 MB | 3.2 MB（gzip -9 では 4.6 MB） |
| 同、Windows x86-64 | 41.5 MB | 測っていない |

比べる相手の配布物は、`v0.1.0-rc4` の `golem-*.tar.gz` が 30 MB から 35 MB、手元に置いてある最適化済みの golem が 327 MB である。

| 読み込みかた | かかった時間 |
| --- | --- |
| cwasm をメモリーから読む | 0.02 秒から 0.04 秒 |
| wasm を毎回コンパイルする、4 CPU（macOS は 3 CPU） | 2.5 秒から 3.2 秒 |
| wasm を毎回コンパイルする、1 CPU | 5.2 秒から 10.4 秒 |

#### 論文の変換にかかる量

作った論文は、和文の段落に、見出し、数式、脚注、文献の参照と、差し込むだけのマクロの呼び出しを混ぜたものである。
実物の学位論文ではない。

| 原稿 | fuel | wasm のメモリー | wasm の CPU 時間 | ネイティブの CPU 時間 |
| --- | --- | --- | --- | --- |
| 約 30 万字の論文（955,609 バイト） | 110 億 | 86 MB | 1.9 秒から 3.4 秒 | 0.4 秒 |
| 約 4 倍の論文（3,831,161 バイト） | 446 億 | 264 MB | 7.8 秒から 13.1 秒 | 1.5 秒から 1.8 秒 |
| 雛形のうち最も重いもの（読んだファイルは合計約 146 KB） | 92 億 | 85 MB | 3.3 秒（手元の macOS） | 測っていない |

fuel は、wasmtime が数える、実行した wasm の命令のおよその数である。
ネイティブは Linux だけで測った。
同じ Linux で比べると、wasm の CPU 時間はネイティブの 4 倍から 8 倍だった。

雛形の値は、バイト数あたりでは作った論文の約 5 倍になった。
変換できない呼び出しを見つけるたびに初めからやり直すためと推測する。
同じ割合で 30 万字まで伸びると、約 600 億になる。
この伸ばし方も推測である。

#### 上限は外から止まる

メモリーを割り当てない無限ループは、100 億の fuel で止まり、三つの OS で 0.6 秒から 2.7 秒かかった。
外の時計で止める wasmtime の epoch でも止まった。

次の表は、メモリー 1 GiB、RTS の `-M896m`、fuel 3,000 億という、この ADR の上限で測った結果である。
展開の回数の上限は、[root ADR 0879](0879-lower-the-expansion-count-limit-of-latex-import.md) の 10,000 にした。

| 入力 | 結果 | fuel | CPU 時間 |
| --- | --- | --- | --- |
| `\q` を並べた 9 KB の本文を写すマクロを 29 回 | メモリーで停止 | 660 億 | 11 秒から 12 秒 |
| 同じく 60 回 | メモリーで停止 | 702 億 | 12 秒から 13 秒 |
| `\%` の本文を 29 回 | 変換 | 2,390 億 | 13 秒から 16 秒 |
| 同じく 60 回 | メモリーで停止 | 1,800 億 | 23 秒から 28 秒 |
| `\emph{a}` の本文を 29 回 | 変換 | 1,110 億 | 6 秒から 8 秒 |
| 同じく 60 回 | fuel で停止 | 3,000 億 | 13 秒から 18 秒 |
| `$x$` の本文を 29 回 | 変換 | 1,540 億 | 11 秒から 13 秒 |
| 同じく 60 回 | fuel で停止 | 3,000 億 | 12 秒から 16 秒 |
| 脚注と箇条書きの本文を 29 回 | 変換 | 313 億 | 2 秒から 3 秒 |
| 同じく 60 回 | 変換 | 1,180 億 | 6 秒から 8 秒 |
| `\q` を 1 MiB 並べた原稿 | メモリーで停止 | 1,890 億 | 26 秒から 30 秒 |
| 定義を 14 段重ねた 779 バイトの原稿 | 展開の回数の G10108 | 77 億 | 2 秒 |

展開の回数の上限を 100,000 のままにすると、779 バイトの原稿は、17 秒から 23 秒でメモリーの上限で止まった。

fuel の値は、三つの OS で一の位まで一致した。
どの原稿がどの上限で止まるかは、マシンの速さや混み具合によらない。
時計で止める epoch は、同じ原稿を、三つの OS で違う所で止めた。

#### 作って分かった決まり

試作で、三つの落とし穴が見つかった。

- ホストのメモリーの上限だけでは、きれいに止まらない。`-M` を付けずに上限へ当てると、RTS は `strange closure type` の内部エラーなどで落ちるか、2 兆の fuel を使い切るまで 507 秒回り続けた。確保の失敗に気付かずに進み、ヒープを壊したためと推測する。`-M` をホストの上限より小さくすると、RTS が自分で気付いて止まった。
- fuel は、モジュールを実体化した後に入れる。実体化に使う fuel は、同じ wasm でも、読み込みかたによって 0 から 197 万まで変わった。後に入れると一致した。
- cwasm は、信頼できるものだけを読む。wasmtime の文書は、細工した cwasm を読むと任意のコードが動きうると書いている。

### macOS の署名

今の配布物は、Hardened Runtime のないアドホック署名なので、wasmtime はそのまま動く。
プラグインも、同じ wasmtime で今すでに動いている。

Developer ID で公証するときは、Hardened Runtime が要る。
手元の macOS（System Integrity Protection は有効）で、アドホック署名に Hardened Runtime を付けて試した。

| entitlement | cwasm をメモリーから読むか、その場でコンパイルする | cwasm をファイルから直接写す |
| --- | --- | --- |
| なし | 強制終了 | 失敗 |
| `com.apple.security.cs.allow-jit` | 強制終了 | 失敗 |
| `com.apple.security.cs.allow-unsigned-executable-memory` | 動く | 失敗 |

[root ADR 0004](0004-binary-distribution-and-release.md) の「実装しないこと」は `allow-jit` が要ると書いているが、試した wasmtime では足りなかった。
同じ確かめを `macos-15` の runner でもしたが、System Integrity Protection が無効で、どの組み合わせも動いたので、判断に使わない。

## 実装すること

### TeX を動かさない

Golem は、どのコマンドからも TeX の処理系を起動しない。
[root ADR 0835](0835-limit-latex-import-to-counted-commands.md) が取り込みについて決めたことを、Golem の全体に広げる。
後の ADR が TeX の処理系を呼ぶと決めるときは、その ADR が、ファイル、通信、子プロセスを制限する隔離を同時に決める。

### 変換を wasm の中で動かす

`golem import latex` は、原稿の解析、マクロの展開、`.gm` の書き出しを、一つの wasm のモジュールの中で行う。
モジュールの実体は、一回の取り込みごとに新しく作り、終われば捨てる。

モジュールが golem から受け取るのは、原稿と、頼んだファイルの中身、画像の代替テキスト、原稿の名前だけである。
WASI の関数には、名前を決めた 18 個に、空の答えだけを返す。
時刻、乱数、環境変数、引数、ファイル、通信は渡さない。
この 18 個にない import を持つモジュールは、golem を組むときにエラーにする。

wasm が使えないときに、ネイティブの変換器へ黙って切り替えることはしない。
切り替えると、隔離されていないことに利用者が気付けない。

プラグインに import を渡さない決まり（[golem-plugin ADR 0001](../golem-plugin/adr/0001-wasm-host-and-abi.md)）は変えない。
この節の答えを返すのは、golem に同梱する取り込みのモジュールだけである。
wasmtime を呼ぶ C のコードは、同じ ADR のとおり golem-plugin の中に置く。

### ファイルは golem が読んで渡す

`\input` などで要るファイルは、モジュールがパスを答えとして返し、golem が中身を渡して続きから進める。
足りないファイルを集めて初めから変換し直す形より、同じ仕事を繰り返さない。
ホストの関数を一つ import にする形と比べると、モジュールに渡す関数が増えない。

パスの検査は、今と同じ `readBeside` が golem の側で行う。
モジュールの頼むパスは信頼しない。
`..`、絶対パス、外へのリンク、通常のファイルでないものは、モジュールがどう頼んでも読まない。

golem の側でも、渡すファイルを 1,000 個、一つ 4 MiB、合計 16 MiB までにする。
値は [root ADR 0835](0835-limit-latex-import-to-counted-commands.md) と同じである。
正しく動くモジュールは自分で先に数えて G10108 で止まるので、golem の側の上限を超えた頼みは、後の「出力を golem が確かめる」と同じ G10111 で止める。
一度渡したファイルは覚えておき、同じパスには同じ中身を渡す。

### 上限

| 上限 | 値 | 根拠 |
| --- | --- | --- |
| 計算の量（fuel） | 3,000 億 | 作った 30 万字の論文の約 27 倍、4 倍の論文の約 6.7 倍、最も重い雛形の約 32 倍。その雛形を 30 万字に伸ばした推測の約 5 倍 |
| ヒープ（RTS の `-M`） | 896 MiB | ホストの上限より先に RTS が止まる値 |
| wasm のメモリー（ホストの上限） | 1 GiB | 30 万字の論文の約 12 倍、4 倍の論文の約 3.9 倍 |

fuel は、モジュールを実体化した後に入れる。
経過時間と CPU 時間では止めない。
混んだマシンや遅いマシンで、正しい論文が止まらないようにするためである。

[root ADR 0835](0835-limit-latex-import-to-counted-commands.md) と [root ADR 0879](0879-lower-the-expansion-count-limit-of-latex-import.md) の、展開の回数などの上限は、モジュールの中に残す。
この上限は、原因の命令を位置で示せる。

### 出力を golem が確かめる

モジュールの出力は、信頼できない入力として扱う。
変換器に不具合があってモジュールが乗っ取られれば、`.gm` には何でも書けるからである。
golem は、ファイルを書く前に次を確かめる。

- `.gm` が UTF-8 で、64 MiB（展開した文字列の合計の上限の 4 倍）以下で、golem の構文の解析を通る。
- `.gm` に現れる命令が、変換器の書き出す命令の一覧にある。一覧は golem-markdown に一つだけ置き、書き出しと検査の両方で使う。
- 警告と diagnostics のコードが取り込みの一覧にあり、位置が渡したファイルの範囲にある。
- 定理の宣言は、名前と設定の値だけを受け取る。`style.toml` に足す TOML は、今と同じく golem の側で作る。

一つでも合わなければ、何も書かずに G10111 のエラーで終わる。
原稿の誤りではないので、メッセージで不具合の報告を頼む。

この検査は、文章の中身までは守らない。
乗っ取られたモジュールは、文を書き換えることも、プロジェクトの外を指す画像のパスを書くこともできる。
後者は、今と同じく `golem check` が止める。

### 止まったとき

上限で止まった取り込みは、G10110 のエラーを一つ書いて、終了コード 1 で終わる。
`.gm` も `style.toml` も変えない。
位置は INPUT の先頭とする。
どの命令が原因かは、この上限からは分からないためである。
G10110 と G10111 の番号は、実装のときに使われていれば、次の空いた番号にする。

```
main.tex:1:1: error[G10110]: 変換に使うメモリーの上限を超えたので、変換を止めました。原稿は変えていません。章ごとに分けて取り込むか、--no-resource-limits を付けてください
```

fuel のときは、「メモリーの上限」を「計算の量の上限」に替える。
RTS がヒープの上限で止まったことは、モジュールの入口が状態の値で返し、ほかの異常終了と分ける。
ほかの異常終了は、G10111 とする。

### 上限を外して続ける

`--no-resource-limits` を付けると、fuel の上限を外し、メモリーを wasm32 の上限まで広げて変換する。
正しい論文が止まった利用者が、締切の前に自分で先へ進めるようにするためである。
ファイルや通信に触れられないことと、[root ADR 0835](0835-limit-latex-import-to-counted-commands.md) の数の上限は変わらない。

### 配布と組み立て

golem は、cwasm を自分の実行ファイルの中に持ち、メモリーから読む。
利用者が書ける場所のファイルやキャッシュからは、cwasm を読まない。
cwasm は、その OS と CPU の種類で共通に動く命令だけを使い、golem と同じ wasmtime で作る。

- `golem import latex` の wasm は、golem と同じコミットから組む。CI では、wasm を一つのジョブで組み、各 OS のビルドに渡す。
- `scripts/fetch-ghc-wasm.sh` に macOS arm64 の道具を足し、手元でも同じ版で組めるようにする。
- wasm がまだ手元になければ、golem のビルドは、組みかたを示すエラーで止まる。
- 配布物に入るライブラリのライセンスを、`scripts/release/licenses.sh` で確かめる。

### 呼び出す側との契約と、Aleph に要ること

Aleph のように golem を子プロセスで動かす側は、次のことに頼ってよい。

- 上限で止まれば、終了コードは 0 ではなく、標準出力は空で、ファイルは変わっていない。
- 標準エラー出力に G10110 があれば、理由は上限である。
- 利用者が続けると決めたら、同じ引数に `--no-resource-limits` を足して呼び直せる。
- 途中で子プロセスを終わらせても、書きかけのファイルは残らない。

Aleph の利用者はコマンドのオプションを使えないので、Aleph の画面に次のものが要る。
形は、Aleph の側の ADR で決める。

- 止まった理由と、原稿が変わっていないことの表示。
- 上限を外して続ける操作。
- 章ごとに分けて取り込む案内。原因の位置は分からないことも示す。
- 変換を待つ間の中止。今の Aleph は、[`run_input`](https://github.com/tett23/aleph/blob/a417c645c4c0ea3a4cb20e3ae8f5ba2ed45e2358/src-tauri/src/mdconvert.rs#L395) で終わりを期限なしに待つ。

### 文書

`docs/specifications.md` の取り込みの節に、隔離、上限、`--no-resource-limits` を書く。
`docs/diagnostics/10.md` に G10110 と G10111 を足す。
採択したときに、[root ADR 0004](0004-binary-distribution-and-release.md) のステータスの行へ、Hardened Runtime の entitlement についての補足として記録する。

## 実装しないこと

- Markdown、単体の TikZ、文献の取り込みを wasm の中で動かすこと。Markdown と TikZ は同じ golem-markdown にあるので、同じモジュールに広げられると推測するが、測っていない。
- `golem import latex` のほかの上限と、上限の値を選ぶオプション。
- 出力した `.gm` を組むときの時間とメモリーの上限。
- OS のサンドボックス。
- ハードリンクの見分け。
- Developer ID の署名と公証。
- Aleph の変更。

## CLI の呼び出しとヘルプ

```
golem import latex main.tex --output main.gm
golem import latex main.tex --output main.gm --no-resource-limits
```

`golem import latex --help` のオプションに、次の行を足す。

```
  --no-resource-limits     変換に使う計算の量とメモリー（1 GiB）の上限を外す
```

## 不変条件

- I1: `golem import latex` は、どの原稿でも、子プロセスを起動しない。
- I2: モジュールは、決めた 18 個のほかに import を持たない。ホストの答えは、時刻、環境、ファイルによらない。
- I3: モジュールがどのパスを頼んでも、golem は、INPUT のフォルダーの外を指すパスとリンクの中身を渡さず、1,000 個か合計 16 MiB を超えてファイルを渡さない。
- I4: 上限で止まるか、出力の検査に落ちた取り込みは、OUTPUT を作らず、`style.toml` を変えず、0 でない終了コードで終わる。
- I5: 上限の中で終わる取り込みの `.gm`、警告、diagnostics は、ネイティブの `importLatex` と一致する。
- I6: 同じ版の golem と同じ入力では、終わるか止まるか、どの上限で止まるかが、OS と CPU によらない。
- I7: どの原稿も、`--no-resource-limits` がなければ、変換を終えるか、fuel 3,000 億とメモリー 1 GiB の中で止まる。割り当てずに回り続ける処理も含む。
- I8: `--no-resource-limits` を付けても、I1 から I5 は成り立ち、[root ADR 0835](0835-limit-latex-import-to-counted-commands.md) の数の上限を超えた原稿は G10108 で止まる。

| 入力 | 期待 | 不変条件 |
| --- | --- | --- |
| 空のファイル | 空の `.gm` | I5 |
| `\write18`、`\directlua`、`\input{\|"…"}` を並べた原稿 | 何も起動せず、印にする | I1, I5 |
| 決めた 18 個にない import を持つモジュール | 組むときのエラー | I2 |
| `../secret`、絶対パス、外へのリンクを頼む試験用のモジュール | どれも「外にある」と答え、中身を渡さない | I3 |
| ちょうど 1,000 個のファイルを頼む試験用のモジュール | すべて渡す | I3 |
| 1,001 個目を頼む試験用のモジュール | 中身を渡さずに G10111 | I3, I4 |
| 一覧にない命令を `.gm` に書く試験用のモジュール | G10111。ファイルは変わらない | I4 |
| fuel がちょうど足りる変換 | 結果を返す | I5, I6 |
| fuel が 1 足りない変換 | G10110 | I4, I6 |
| 割り当てずに回り続ける試験用の関数 | G10110 | I7 |
| `\q` を並べた 9 KB の本文を写すマクロを 60 回 | G10110 | I4, I7 |
| 自分を呼ぶ定義と `--no-resource-limits` | G10108 | I8 |

## 受けいれ条件

- A1: [root ADR 0835](0835-limit-latex-import-to-counted-commands.md) の標本の 23 原稿の `.gm`、警告、diagnostics が、wasm に移す前と一致し、出力の検査に落ちない。
- A2: 30 万字の作った論文の取り込みが、Linux、macOS、Windows の CI のそれぞれで、CPU 時間 10 秒と最大の RSS 512 MB 以内に終わる。
- A3: 節「上限は外から止まる」の表の 12 個の入力が、三つの OS で同じ結果と同じ fuel になり、どれも CPU 時間 60 秒以内に終わる。
- A4: `golem-*.tar.gz` の大きさの増え方が、どの OS でも 8 MB 以内に収まる。
- A5: Linux の x86-64 で作った cwasm が、作ったマシンと CPU の型が違う x86-64 の runner でも動く。
- A6: 毎晩の fuzzing で、出力の検査に落ちる入力が見つからない。見つかれば issue で追う。

## テスト設計

I1 から I8 は golem-cli と golem-plugin のテストに入れ、名前を `root ADR 0883 I1: …` のように付ける。
この二つのテストは、CI では Linux と Windows で動く。

- 乗っ取られたモジュールは、wat で書いた小さなモジュールで代わりをさせる。I2、I3、I4 はこれで確かめる。
- fuel の境界は、小さな原稿の使った量を測り、その値と、一つ少ない値を渡して確かめる。
- I5 は、golem-markdown の LaTeX の fixture をすべて、ネイティブと wasm の両方で変換して比べる。
- I6 は、小さな原稿の fuel の値をテストに書き、Linux と Windows の両方で比べる。変換器を変えて値が動いたら、値を更新する。

重い入力の A3 は、プルリクエストでは動かさない。
Linux は毎晩の `latex-fuzz-nightly.yml`、Windows は `windows.yml` の定期実行で確かめる。
macOS では golem-cli のテストが CI で動かないので、A2 と A3 はリリースの `macos-15` のジョブで動かす。

fuzzing は、ネイティブの変換器に対して今のまま続ける。
加えて、毎晩一部の入力を wasm に通し、I5 と A6 を確かめる。

A1 は、雛形をリポジトリに置けないので、手元で比べて記録する。

## トレードオフ

### 前の案との比較

前の案は、変換を golem のプロセスの中に残し、`-M2g` と CPU 時間 60 秒の見張りを付けるものだった。

| 比べること | 前の案 | wasm |
| --- | --- | --- |
| 割り当てずに回り続ける処理 | 止まらない | 止まる |
| 止まる所 | マシンの速さと OS で変わる | どこでも同じ |
| 変換器に不具合があったとき | golem の権限がすべて使える | 渡したファイルと、`.gm` の中身に限られる |
| 30 万字の論文の CPU 時間 | 0.4 秒 | 1.9 秒から 3.4 秒 |
| 配布物の増え方 | なし | 圧縮して 3 MB から 5 MB、実行ファイルは 30 MB から 41 MB |
| ビルド | 変わらない | wasm の GHC と、wasm を先に組む段が要る |

wasm を選ぶのは、前の案が止められない処理を止め、変換器の不具合が利用者のファイルに及ばないようにできるからである。
代わりに増える数秒と数 MB は、めったに動かさない取り込みでは受け入れられる。

最も大きな代償は、ビルドが複雑になることである。
変換器を直すたびに、二つの GHC で組むことになる。
CI の冷えた状態では、道具の取得に約 1 分半、モジュールを 2 回組むのに約 5 分かかった。
手元で組むには、道具を展開する約 4 GB の空きも要る。

### 残る危険

wasm に分けても、次の危険は残る。

- wasmtime か、ホストの C のコードの不具合。隔離はその正しさに頼る。wasmtime の修正版が出たら、早く上げる必要がある。
- `.gm` の中身。検査は命令の名前までで、文章の正しさは見ない。
- golem の側のファイルの読み込みと検査。フォルダーの中にあるハードリンクは今と同じく読む。検査と読み込みの間に、利用者の権限で動くほかのプログラムがリンクを差し替える隙間も残る。ただし、原稿やモジュールには差し替える手段がない。
- フォルダーの中のファイルの中身。モジュールは、INPUT のフォルダーにあるどのファイルも頼めて、その中身を `.gm` に書ける。
- 上限の中の計算。悪意のある原稿は、試した入力で最大約 36 秒の CPU 時間と、約 1 GiB のメモリーを使えた。

### ほかの退けた案

別のプロセスに分け、外から終わらせる案は退けた。
割り当てずに回り続ける処理は止められるが、CPU 時間とメモリーを外から測るコードが OS ごとに要る。
macOS の `RLIMIT_AS` は、試した macOS で約 477 GB より小さい値を受け付けず、メモリーの上限に使えなかった。
子プロセスは golem と同じ権限を持つので、不具合があったときの守りにもならない。

OS のサンドボックスを使う案も退けた。
macOS の `sandbox-exec` は非推奨で、Linux の Landlock と Windows の AppContainer は別々の実装になる。
ファイルや通信は制限できるが、時間とメモリーは止められない。

wasm を毎回コンパイルする案は、実行ファイルの増え方を 8 MB に抑える。
しかし、取り込みのたびに 8 秒から 11 秒の CPU 時間を使い、混んだマシンでは長く待たせるので退けた。

wasmtime のインタープリター（Pulley）は、Hardened Runtime を付けても entitlement なしで動いた。
確かめたのは小さなモジュールである。
しかし、30 万字の論文に 22 秒から 53 秒かかったので退けた。

### 確かめていないこと

- 実物の学位論文での fuel とメモリー。
- 出力の検査と、その一覧。試作には入れていない。
- `--no-resource-limits` のときの大きなメモリー。`-M` を付けず、ホストの上限を 4 GiB にした試作では、`\q` を 1 MiB 並べた原稿が 2 兆の fuel を使っても終わらなかった。
- 共通の命令だけで作った cwasm を、別の CPU で動かすこと。手元の macOS では、小さなモジュールで動いた。
- Developer ID の署名と公証を付けた golem。
- Linux の arm64 と、配布に使う musl の静的なリンク。
- macOS arm64 の道具での、変換器の全体のビルド。小さなモジュールは組めた。

## 参考文献

- [golem-plugin ADR 0001](../golem-plugin/adr/0001-wasm-host-and-abi.md)
- [root ADR 0004](0004-binary-distribution-and-release.md)
- [root ADR 0202](0202-packages-that-do-not-build-for-wasm.md)
- [root ADR 0238](0238-build-golem-wasm-with-the-standard-exception-handling-and-run-it-under-wasmtime.md)
- [root ADR 0835](0835-limit-latex-import-to-counted-commands.md)
- [root ADR 0879](0879-lower-the-expansion-count-limit-of-latex-import.md)
- Wasmtime の文書の [Security](https://docs.wasmtime.dev/security.html)、[Interrupting Execution](https://docs.wasmtime.dev/examples-interrupting-wasm.html)、[Deterministic Execution](https://docs.wasmtime.dev/examples-deterministic-wasm-execution.html)、[Platform Support](https://docs.wasmtime.dev/stability-platform-support.html)、[Pulley](https://docs.wasmtime.dev/examples-pulley.html)
- Wasmtime の API の [`Module::deserialize`](https://docs.wasmtime.dev/api/wasmtime/struct.Module.html)（信頼できない cwasm を読んではならない理由）
- GHC 9.10.3 User's Guide の [Running a compiled program](https://downloads.haskell.org/ghc/9.10.3/docs/users_guide/runtime_control.html)（`-M`）
- Apple Developer Documentation の [Hardened Runtime](https://developer.apple.com/documentation/security/hardened-runtime) と [`allow-jit`](https://developer.apple.com/documentation/bundleresources/entitlements/com.apple.security.cs.allow-jit)
- Linux カーネルの文書の [Landlock](https://docs.kernel.org/userspace-api/landlock.html)
- Microsoft Learn の [AppContainer isolation](https://learn.microsoft.com/en-us/windows/win32/secauthz/appcontainer-isolation)
