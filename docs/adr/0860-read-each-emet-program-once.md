# ADR 0860: Emet の関数のファイルを一度だけ読み込み、文法は要るときに準備する

Status: accepted-pending

## 文脈

golem は、本が取り込む `.emet` のファイルを、組版のたびに `tett23/emet` で読み込む。
この読み込みは、本文の組版に比べて大きな費用になっている。
マニュアルの関数のファイル 14 個を取り込むだけの本では、組版の命令数が 26.7 から 27.7 G（G は 10 億）であった。
同じ本から取り込みを除くと、0.98 G であった。

費用が大きい理由の一つは、golem が同じことを emet に 3 回尋ねることである。
golem は関数のファイルごとに、プログラムの読み込み、公開関数の一覧の問い合わせ、lint の問い合わせを順に行う。
emet は、そのたびにプロジェクトの全体を検査し直す。

もう一つの理由は、使わない文法を毎回準備することである。
golem は、プロセスの中の peg-hs に emet の文法を読ませ、その文法で `.emet` のソースを解析する。
ソースを解析した結果はディスクに残るので（[f1a8aca09](https://github.com/tett23/golem/commit/f1a8aca09)）、2 回目以降の組版では、文法を使わないことが多い。

そこで、本 ADR は、読み込んだプログラムから一覧と diagnostic を受け取り、文法を要るときにだけ準備することを決める。
読み込みそのものを速くする変更は、emet の提案中の `emet ADR 0180` で決める。

## 用語

- **根**: `.gm` が直接取り込む `.emet` のファイル。`loadEntry` は、根ごとに一度呼ばれる。
- **構文木のキャッシュ**: `.emet` のソースを peg-hs で解析した結果の控え。
  メモリーと、`$XDG_CACHE_HOME/golem/emet-cst-v1/` の下のファイルの二段で持つ。
- **interpreter**: 文法から作る、ソースを解析できる状態の peg-hs の値。
- **外部の `peg-hs`**: golem のプロセスの外で動かす `peg-hs` コマンド。

## 調査した事項

### 今の読み込み

基準の [b159f2bfe](https://github.com/tett23/golem/commit/b159f2bfe119d5fe0c35e9721ef2ec4c7d5902b2) のコードを読んで、次のことを確かめた。
`modules/golem-emet` は、2026-12-30 の origin/main でもこの版と同じである。

- [`loadEntry`](https://github.com/tett23/golem/blob/b159f2bfe119d5fe0c35e9721ef2ec4c7d5902b2/modules/golem-emet/src/Golem/Emet/Embed.hs#L410) は、読み込みに成功すると、続けて `exports` の問い合わせを送る。
- ソースのどれかに `where` の文字があれば、さらに `lint` の問い合わせを送り、使われていない `where` の束縛（E02109）だけを取り出す。
- [`ensureInProcessParser`](https://github.com/tett23/golem/blob/b159f2bfe119d5fe0c35e9721ef2ec4c7d5902b2/modules/golem-emet/src/Golem/Emet/Embed.hs#L1409) は、構文木のキャッシュを調べる前に、文法を解析して interpreter を作る。

### 文法が壊れているときの今の振る舞い

emet が返す文法から interpreter を作れないとき、今の golem は、emet にコールバックを登録しない。
代わりに [`ensurePegHsEnv`](https://github.com/tett23/golem/blob/b159f2bfe119d5fe0c35e9721ef2ec4c7d5902b2/modules/golem-emet/src/Golem/Emet/Embed.hs#L1435) が、cabal のビルドの出力先から `peg-hs` を探し、環境変数 `PEG_HS` に入れる。
コールバックが無い emet は、libpeghs を探し、無ければ外部の `peg-hs` を動かす。

外部の `peg-hs` が使えるのは、開発の作業ツリーで組んだ golem か、使い手が自分で `peg-hs` を入れた環境だけである。
しかも、外部の `peg-hs` が読むのも、同じ壊れた文法である。
そのため、この経路が役に立つのは、golem に組み込んだ peg-hs と外部の `peg-hs` の版が違い、外部のほうだけが文法を読めるときに限られる。
この段落の後半は、コードから導いた推測で、動かして確かめてはいない。

### 試作の計測

試作は、golem の枝 `poc/emet-parse-cache` と、emet の枝 `poc/module-parse-cache` にある。
計測は 2026-12-30 に Apple M1 Max（10 コア、64 GB）の macOS 27.0 で行った。
ロードアベレージが 180 から 550 の間だったので、時間ではなく、`/usr/bin/time -l` の `instructions retired` で比べる。

次の表は、`manual/functions/` の `book.emet`、`logo.emet`、`intro/` の 12 個を取り込み、本文が一行だけの本の値である。
構文木のキャッシュはディスクにあり、範囲はすべての回の最小と最大である。
基準は 8 回測った。
そのうち最初の 2 回の CPU 時間は 7.1 秒と 7.2 秒で、のちの 6 回と離れているので、CPU の列から除いた。

| 版 | 命令数（G） | CPU（秒） | 最大の常駐メモリー（MB） |
| --- | --- | --- | --- |
| 基準 | 26.7–27.7 | 3.6–4.4 | 941–981 |
| emet の側の変更だけ | 5.4–6.8 | 0.9–1.4 | 899–939 |
| 加えて文法の準備の遅延（[5ba5af01a](https://github.com/tett23/golem/commit/5ba5af01a3aa947affb5d74808daeec68c946654)） | 5.0–5.2 | 0.7–0.8 | 889 |
| 加えて一度だけの読み込み（[4be5f2e55](https://github.com/tett23/golem/commit/4be5f2e55a359d84ff378a60adbe56802e76a6c7)） | 3.1–3.3 | 0.5–0.6 | 863–864 |
| 加えて emet の中での構文木の共有 | 3.0–3.1 | 0.5–0.6 | 864–865 |

構文木のキャッシュが空のときは、基準の 41.9 G に対して、最後の版が 18.1 G であった。
この二つは、続けて 1 回ずつ測った値である。

使い手のマニュアルでは、基準が 252.0 と 260.3 G、最後の版が 227.4 と 227.9 G であった。
`--timings-detail` の `evaluate.extensions` の CPU 時間は、基準の 6.6 秒と 3.5 秒が、0.32 秒と 0.45 秒になった。
しかし、組版の全体の CPU 時間は揺れが大きく、差を言えない。
経過時間は 118 と 124 秒から 139 と 150 秒になり、短くならなかった。

### 出力と diagnostic の一致

PDF の SHA-256 は、再現の本では表のすべての版で一致した。
マニュアルでは、PDF、`layout-map.json`、`pages.json` をつないだものの SHA-256 が、基準と最後の版で一致した。

diagnostic は、誤りのある `.emet` を取り込む本の `golem build` と `golem lint` の出力 169 行を比べた。
入力は、構文、型、字句、`import` の誤りと、使われていない `where` の束縛である。
最後の版の出力は、基準とバイト単位で一致した。

### 測っていないこと

- 本 ADR の変更だけを入れ、emet の側の変更を入れない版の費用。
- マニュアルで減った命令数のうち、本 ADR の変更による分。
  emet の側の変更だけの版は 1 回だけ測り、225.7 G であった。
  最後の版との差は揺れに隠れ、見えない。
- 壊れた文法を持つ emet をリンクした golem の実際の出力。
- Linux、Windows、wasm32 での費用。

## 実装すること

### 根を一度だけ読み込む

`loadEntry` は、読み込んだプログラムを `emet_program_exports_cbor` に渡し、公開関数の一覧と diagnostic を受け取る。
`exports` と `lint` の問い合わせは送らない。
受け取った diagnostic からは、今と同じく、使い手のファイルの E02109 だけを取り出し、位置を元のファイルに合わせる。

`queryEntryExports` は消す。
エディターのための `golem lsp` の問い合わせは変えない。

### 文法を要るときに準備する

`ensureInProcessParser` は、文法を解析せずに、コールバックを登録する。
interpreter は遅延評価の値としてコールバックに渡し、メモリーにもディスクにも構文木が無いソースが来たときに初めて作る。
一度作った interpreter は、プロセスが終わるまで使い回す。

### 壊れた文法では E01014 を返す

コールバックは、interpreter を作れないとき、失敗の状態を emet に返す。
emet は、そのソースに E01014 を報告する。
外部の `peg-hs` は使わない。

この変更は、文法の準備を遅らせることから生じる。
登録した後では、emet はほかの構文解析の手段に移らないからである。

文法を UTF-8 として読めないときと、コールバックを登録できないときは、今と同じく外部の `peg-hs` を探す。
どちらも、文法を解析する前に分かるからである。

### emet の固定を上げる

`scripts/fetch-emet.sh` の固定を、`emet_program_exports_cbor` を持つ版に上げる。
そのため、本 ADR の実装は、`emet ADR 0180` の実装の後に行う。

### 仕様書

`docs/golem-emet/specifications.md` に、一度だけの読み込み、文法を準備する時点、壊れた文法での E01014 を書く。

## 実装しないこと

- 根をまたいで型の検査の結果を共有しない。
  すべての変更の後に残る費用の中では、golem のプレリュードの検査を根ごとに繰り返す分が大きい。
  しかし、共有できる条件を調べていない。
- 14 個の根を一つのプログラムにまとめない。
  根ごとの名前空間と diagnostic の位置が変わるからである。
- 構文木のキャッシュの形式と場所は変えない。

## 型とデータ構造

```haskell
-- 読み込んだプログラムの公開関数の一覧と diagnostic。
programExports :: Ptr EmetProgram -> IO ([EmbedExport], [EmbedDiagnostic])

-- コールバックの状態。interpreter は遅延評価の値で、作れなければ Nothing になる。
globalParserState ::
  IORef (Maybe (Maybe Interpreter, Maybe FilePath, IORef (Map ByteString (Int, ByteString))))

-- 構文木のキャッシュに無いソースを解析する。
-- interpreter が Nothing なら、失敗の状態 2 と空のバイト列を返す。
parseSource :: Maybe Interpreter -> ByteString -> (Int, ByteString)
```

`parseSource` は、コールバックの中の式を名前のある関数に分けたもので、製品の経路が使う。

## 不変条件

- I1: 一つの根の読み込みは、emet の読み込みの関数を一度だけ呼び、`exports` と `lint` の問い合わせを送らない。
- I2: 根の公開関数の一覧は、`exports` の問い合わせで得る一覧と等しい。
- I3: 根の diagnostic は、読み込みの diagnostic と `lint` の問い合わせの E02109 を合わせたものと等しい。
- I4: すべてのソースの構文木がキャッシュにあるとき、interpreter を作らない。
- I5: interpreter を作れないとき、キャッシュに無いソースには E01014 を返し、外部の `peg-hs` を動かさない。

| 入力 | 期待 | 不変条件 |
| --- | --- | --- |
| 根が無い本 | emet を呼ばず、文法も準備しない | I1, I4 |
| 公開関数が無い根 | 空の一覧 | I2 |
| `where` の無い根 | E02109 は無い | I3 |
| 使われていない `where` の束縛が一つある根 | E02109 が一つ、元のファイルの位置に出る | I3 |
| 取り込んだ先のファイルに、使われていない `where` の束縛がある根 | E02109 が、取り込んだ先のファイルの位置に出る | I3 |
| 型の誤りがある根 | 読み込みの diagnostic だけが出る | I1, I3 |
| すべてのソースがキャッシュにある | interpreter を作らない | I4 |
| 一つのソースだけがキャッシュに無い | interpreter を一度だけ作る | I4 |
| 作れない interpreter と、キャッシュにあるソース | キャッシュの構文木を返す | I5 |
| 作れない interpreter と、キャッシュに無いソース | 失敗の状態 2 を返し、E01014 になる | I5 |

## 受けいれ条件

- A1: 不変条件の表の行が、期待のとおりになる。
- A2: `emet ADR 0180` を実装した emet と合わせると、関数のファイル 14 個を取り込む本の命令数が、構文木のキャッシュがあるときに、基準の 15% 以下になる。
- A3: 同じ本と使い手のマニュアルで、PDF と diagnostic が基準と一致する。
- A4: 固定した emet の文法から、CI で interpreter を作れる。
- A5: `golem-driver`、`golem-cli`、`golem-lsp` のテストと、wasm32 のビルドが CI で通る。

A2 は、試作の計測で満たしている。
最も大きい 3.3 G と、最も小さい基準の 26.7 G を比べても、13% である。
A3 も、「出力と diagnostic の一致」に書いた範囲で満たしている。

A5 は未確認である。
試作で動かして通ったのは、`golem-emet-test` の 37 件と `golem-evaluate-test` の 2 件だけである。

## テスト設計

- `root ADR 0860 I2, I3`: 不変条件の表の根を `loadEntry` で読み込み、一覧と diagnostic を、書いておいた期待の値と比べる。
- `root ADR 0860 I4`: 一時のキャッシュの場所に、構文木をすべて置いてから、評価すると失敗する interpreter を渡し、構文木を得られることを確かめる。
- `root ADR 0860 I5`: `parseSource` に `Nothing` を渡し、失敗の状態 2 を返すことを確かめる。
  状態 2 が E01014 になることは、emet のコールバックのテストで確かめる。
- `root ADR 0860 A4`: 空のキャッシュで一つのソースを読み込み、成功することを確かめる。
- I1 は、`loadEntry` から問い合わせの呼び出しが消えたことを、コードのレビューで確かめる。
  呼び出しの回数を数えるには、テストのためだけのコードが要り、[root ADR 0495](0495-no-src-code-only-for-tests.md) に反するからである。
- A2 と A3 は、手で計って記録する。

## トレードオフ

壊れた文法を持つ emet をリンクすると、外部の `peg-hs` で動いていた環境でも、`.emet` を使う本が組めなくなる。
代わりに、原因は E01014 としてすぐに見える。
A4 のテストがあるので、そのような golem は CI で止まり、使い手には届かない。

登録の前に文法だけを検査する案は採らない。
検査には文法の解析が要り、減らしたい費用がそのまま残るからである。

文法の誤りは、構文木のキャッシュに無いソースが来るまで見つからない。
キャッシュのキーは文法のハッシュを含むので、初めて使う文法では、どのソースもキャッシュに無い。
そのため、壊れた文法は最初の組版で見つかる。

golem は、emet の新しい関数の無い版とは組み合わせられなくなる。
emet の版は golem が固定しているので、組み合わせがずれるのは、手で emet を差し替えたときだけである。

## 参考文献

- [root ADR 0495: テストのためだけの本体のコードを置かない](0495-no-src-code-only-for-tests.md)
- [root ADR 0659: Golem の Emet を tett23/emet の埋め込みに替え、Golem のライブラリを emet のソースの prelude で渡す](0659-embed-tett23-emet.md)
- [root ADR 0732: 通常組版の Emet 評価経路を tett23/emet へ切り替える](0732-switch-normal-typesetting-to-tett23-emet.md)
- [emet ADR 0063: ソースの構文解析を peg-hs に置き換える](https://github.com/tett23/emet/blob/03351bf/docs/adr/0063-parse-sources-with-peg-hs.md)
