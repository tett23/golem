# ADR 0890: `.emet` の `import` のパスを、書いたファイルから数える

Status: accepted-pending

## 文脈

`.emet` のファイルは、`import "パス"` でほかの `.emet` を取り込む。
[root ADR 0160](0160-emet-function-language-core.md) は、このパスを、プロジェクトのルートからの相対パスと決めた。

今の golem は、`import` を書いたファイルのあるディレクトリから数える。
golem が自前の評価器をやめて [tett23/emet](https://github.com/tett23/emet) を呼ぶようになり、emet の決まりに従うようになったからである。
この違いを決めた ADR は無い。
仕様書は、コミット `5a5aa952e`（2026-12-31）で今の動きに合わせて直した。

この ADR は、今の動きを正式な決まりにするか、前の決まりに戻すかを決める。

## 調査した事項

golem の `main` のコミット `9563e9472` を調べた。

### 今の動き

`fn/a.emet` に書いた `import` を、golem で組んで確かめた。

| 書いたパス | ファイルの場所 | 結果 |
| --- | --- | --- |
| `"lib.emet"`、`"./lib.emet"` | `fn/lib.emet` | 取り込む |
| `"../lib/lib.emet"` | `lib/lib.emet` | 取り込む |
| `"fn/lib.emet"`（ルートから数えた形） | `fn/lib.emet` | G03002「ファイルがありません: fn/fn/lib.emet」と `emet/E03006` |
| `"../../out.emet"`、`"/tmp/x.emet"` | ルートの外 | `emet/E03006` |

### 書かれている `import`

リポジトリの `.emet` 202 個に、`import "パス"` は 31 行ある。

| 形 | 行数 | 今の決まりで | ルートからの決まりで |
| --- | ---: | --- | --- |
| `"./x.emet"` | 23 | 取り込める | 書き直しが要る |
| `"x.emet"` | 7 | 取り込める | 書き直しが要る |
| `"fn/lib.emet"` | 1 | 取り込めない | 取り込める |

取り込める 30 行は、すべて同じディレクトリのファイルを指す。
残りの 1 行は、エディタの色分けの見本 `tools/editors/test/sample.emet` にあり、組むことはない。

この 30 行のうち 5 行は、`extensions/` の配布用の関数にある。
リファレンスは、これらをダウンロードして、本の `functions` フォルダに一緒に置くよう案内している。

### 前の決まりが残っているところ

- Emet の文法の文書と、マニュアルの付録 J は、ルートから数えると書いている（`docs/golem-emet/grammar.md` の 277 行め、`manual/appendices/j-emet.gm` の 280 行め）。
- 二つの見本の `lib.emet` の注釈は、`import "fn/lib.emet"` と書いている。
- 言語サーバーは、ファイルを改名したとき、`import` のパスをルートからの相対パスとして書き換える（[FileRename.hs の 148 行め](https://github.com/tett23/golem/blob/9563e94729c0d8895a374d3b658ae9cc7af9d80f/modules/golem-lsp/src/Golem/Lsp/FileRename.hs#L147-L167)）。取り込む側のファイルの場所を受け取らないので、`import "lib.emet"` は書き換わらない。これはコードを読んで分かったことで、動かして確かめてはいない。

公開した版では、ルートから数えるのは `v0.1.0-rc4` までである。
今の決まりを含む版は、まだ公開していない。

### ほかのパスの決まり

`.gm` の `@import`、図版、`manifest.toml` の章のパスは、どれもプロジェクトのルートから数える。
`.emet` の中の `file::read` のパスも、ルートから数える。

## 比べた案

| 案 | 良い点 | 欠点 | 判断 |
| --- | --- | --- | --- |
| 1. 書いたファイルから数える（今の動き） | 今ある 30 行がそのまま動く。関数のフォルダごと、別の本へ移せる | `.gm` の `@import` と数え方が違う | 採る |
| 2. ルートから数える（前の決まり） | 本の中のパスの決まりが一つになる | 30 行を書き直す。配布用の関数は、`functions` のほかに置くと書き直しが要る | 採らない |
| 3. 両方を順に試す | どちらの書き方も動く | 同じ行の指すファイルが、ほかのファイルの有無で変わる | 採らない |

案 2 には、もう一つ費用がある。
emet の仕様は、書いたファイルから数える（[仕様書の 34 行め](https://github.com/tett23/emet/blob/bfa49e0f21c6788ad16b9b8d7877b921278bcab7/docs/specifications.md#L34)）。
golem だけを戻すには、golem がソースのパスを書き換えて渡すか、emet に設定を足す必要がある。
同じ `.emet` を `emet check` や `emet test` で確かめることも、できなくなる。

## 実装すること

### 決まり

`.emet` の `import "パス"` は、その行を書いたファイルのディレクトリから数える。
`./` は付けても付けなくてもよい。
`..` を書いてよいが、プロジェクトのルートの外へは出られない。

0160 の「実装から分かったこと」にある、`import` のパスの決まりを、これに置き換える。
ルートの外を指すときと、ファイルが無いときの diagnostic も、今の動きのとおり `emet/E03006` と、G03002 と `emet/E03006` の組とする。

### 前の書き方への案内

取り込み先が無く、同じパスをルートから数えるとファイルがあるとき、G03002 に次の行を足す。

```text
fn/a.emet:1:1: error[G03002]: ファイルがありません: fn/fn/lib.emet
  = import のパスは、書いたファイルから数えます。"lib.emet" と書きます
```

案内に出すパスは、書いたファイルからの最も短い相対パスとする。

### 言語サーバーの改名

`.emet` のファイルを改名するか移したとき、それを指す `import` を、書いたファイルから数えて書き換える。
`import` を書いた側のファイルを別のディレクトリへ移したときも、そのファイルの中のパスを、同じファイルを指すように直す。
`./` の付いたパスは、付いたままにする。

### 文書

「前の決まりが残っているところ」に挙げた、文法の文書、付録 J、二つの注釈、色分けの見本を直す。

## 実装しないこと

- `.gm` の `@import` と `file::read` のパスの数え方を変えること。
- `import package::…` の決まりを変えること。
- 前の書き方を、自動で書き換えるコマンドを足すこと。

## 不変条件

- I1: `import` が指すファイルは、書いたファイルのディレクトリとパスだけで決まり、ほかのファイルの有無によらない。
- I2: 互いに取り込む `.emet` だけのディレクトリを、プロジェクトの中の別の場所へ移しても、その中の `import` は同じファイルを指す。
- I3: 言語サーバーの改名の前と後で、どの `import` も同じ中身のファイルを指す。
- I4: G03002 の案内の行は、ルートから数えたファイルがあるとき、かつそのときに限って出る。

| 入力 | 期待 | 不変条件 |
| --- | --- | --- |
| `fn/a.emet` の `"lib.emet"`、`"./lib.emet"` | `fn/lib.emet` | I1 |
| `fn/sub/a.emet` の `"../lib.emet"` | `fn/lib.emet` | I1 |
| ルートの `a.emet` の `"fn/lib.emet"` | `fn/lib.emet` | I1 |
| `fn/a.emet` の `"fn/lib.emet"` で、`fn/lib.emet` だけがある | G03002 と案内 | I1, I4 |
| 同じ行で、`fn/fn/lib.emet` もある | `fn/fn/lib.emet` | I1, I4 |
| どちらにも無い | G03002。案内は無い | I4 |
| `fn/` を `functions/` に改名 | `.emet` の中の `import` は変わらない | I2, I3 |
| `fn/lib.emet` だけを `lib/lib.emet` に移す | `"../lib/lib.emet"` になる | I3 |

## 受けいれ条件

- A1: リポジトリの、組む対象の `.emet` の `import` 30 行を変えずに、見本とマニュアルの出力が同じである。
- A2: 文書とマニュアルに、ルートから数えるという記述が残っていない。

## テスト設計

- `root ADR 0890 I1: an import counts from the file that writes it`: 表の前の三行を組む。
- `root ADR 0890 I2: a folder of functions moves without changes`: 二つの場所に置いて、同じ値になることを確かめる。
- `root ADR 0890 I3: renaming keeps the target of every import`: 取り込む側、取り込まれる側、フォルダの三つの移しかたを確かめる。
- `root ADR 0890 I4: the hint appears only for a path from the root`: 表の三つの場合を確かめる。

## トレードオフ

一つの本の中に、二つのパスの数え方が残る。
原稿の `@import functions/a.emet` はルートから、`a.emet` の中の `import "b.emet"` は `a.emet` から数える。

`v0.1.0-rc4` までの版でルートから書いた `.emet` は、書き直しが要る。
案内の行で直し方を示す。

## 参考文献

- [tett23/emet の仕様書](https://github.com/tett23/emet/blob/bfa49e0f21c6788ad16b9b8d7877b921278bcab7/docs/specifications.md)
- [tett23/emet ADR 0009](https://github.com/tett23/emet/blob/bfa49e0f21c6788ad16b9b8d7877b921278bcab7/docs/adr/0009-sandbox-path-containment-and-recursion-bounds.md)
