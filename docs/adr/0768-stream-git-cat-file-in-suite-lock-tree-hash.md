# ADR 0768: `golem suite-lock tree-hash` は `git cat-file --batch` への書き込みと読み出しを同時に進める

Status: accepted

## 文脈

`golem suite-lock tree-hash` は、[root ADR 0665](0665-suite-lock.md) のソースの SHA-256 を、Git のコミットツリーから求めるコマンドである。
仕様書の [`golem suite-lock` の節](../specifications.md#golem-suite-lock) は、指定したリポジトリとコミットのツリーの全ファイルからハッシュを求めて標準出力に返すと書く。
0665 は、suite の九つのツールのソースをこのハッシュで固定すると決めている。

しかし、下書きの時点の `origin/main`（`7474f2153`）の実装は、ファイルの多いリポジトリで終わらない。
Golem のリポジトリ自身のツリーでも終わらないので、0665 のとおりに golem のソースを固定できない。
この ADR は、コマンドの引数と出力を変えずに、終わらない原因の子プロセスとのやりとりを直す。

## 調査した事項

下書きの時点の `origin/main`（`7474f2153`）の作業木と、そこから作った `golem 0.1.0-rc4` の実行ファイルで、次のことを確かめた。
時間の上限は `perl -e 'alarm N; exec @ARGV'` で付け、上限に達した実行は終了コード 142（SIGALRM）で終わった。

### 実装の順序

[SuiteLock.hs の `readGitBlobs`](https://github.com/tett23/golem/blob/7474f2153/modules/golem-cli/app/Golem/Cli/SuiteLock.hs#L293-L311) は、`git cat-file --batch` を起動し、すべてのオブジェクト ID を標準入力に書いてから標準入力を閉じ、その後で標準出力を最後まで読む。
書き込みと読み出しは同じスレッドで順に行う（[SuiteLock.hs#L306-L308](https://github.com/tett23/golem/blob/7474f2153/modules/golem-cli/app/Golem/Cli/SuiteLock.hs#L306-L308)）。
標準エラー出力は、標準出力を読み終えてから読む（[SuiteLock.hs#L309](https://github.com/tett23/golem/blob/7474f2153/modules/golem-cli/app/Golem/Cli/SuiteLock.hs#L309)）。
`golem-cli` の `build-depends` に `async` は無い。

### 終わらない入力

ファイルを一つのコミットに入れた一時リポジトリで `golem suite-lock tree-hash --repo <ディレクトリ>` を走らせた結果は次のとおりである。
50 バイトのファイルは、内容がどれも異なる。

| ツリー | 上限 | 結果 |
| --- | --- | --- |
| 50 バイトのファイル 10 個 | 60 秒 | 0 で終わり、ハッシュを出した |
| 50 バイトのファイル 10 個と 1 MiB のファイル 1 個 | 60 秒 | 0 で終わり、ハッシュを出した |
| 50 バイトのファイル 3000 個 | 20 秒 | 0 で終わった |
| 50 バイトのファイル 3500 個 | 20 秒 | 上限に達した |
| 50 バイトのファイル 4000 個 | 60 秒 | 上限に達した |
| 50 バイトのファイル 4000 個と 1 MiB のファイル 1 個 | 60 秒 | 上限に達した |
| この作業木の `--commit 7474f2153`（`git ls-tree -r` で 7051 行） | 120 秒 | 上限に達した |

測った範囲では、止まるかどうかは、ファイルの大きさよりも数で決まった。
1 MiB のファイルがあっても、ファイルが 11 個なら止まらなかった。

### 止まる仕組み

書き込みと読み出しの順序だけで止まるかを、Golem を使わずに確かめた。
50 バイトのファイル 3500 個のリポジトリで、`git ls-tree -r HEAD` の 3500 個のオブジェクト ID（143500 バイト）を、Python の `subprocess` で `git cat-file --batch` に渡した。
すべてを書いてから読む順序では、書き込みが 10 秒たっても戻らなかった。
`communicate` で書き込みと読み出しを同時に進めると、標準出力の 350000 バイトを読んで終わった。

この二つの結果から、次のように止まると考える（推測）。
Golem は標準出力を読まないまま書き続け、`git` は読まれない標準出力への書き込みで止まり、標準入力のパイプも埋まって Golem の書き込みが止まる。
二つのパイプがどれだけ溜められるかで、止まり始めるファイルの数が決まる。
3000 個と 3500 個のあいだで止まり始めた理由を、パイプの容量の値から確かめてはいない（未確認）。

### 今の出力

小さな入力では、今の実装の出力は次のとおりである。
修正の後もこの値を変えない。

| ツリー | 出力 |
| --- | --- |
| ファイルの無いコミット（`--allow-empty`） | `e3b0c44298fc1c149afbf4c8996fb92427ae41e4649b934ca495991b7852b855` |
| モード 100644、パス `a`、内容が改行なしの `x` | `6a148624f32a48d25222df50253f1a06cd76a08f18dc683fb334043a40e1a3bf` |
| 内容がどちらも `x` のファイル `a` と `b` | `5a4781dd16ab0f6d55ae521900dba7201210cb06375bd8c8d52774c9dc75aa67` |

二つ目の値は、[SuiteLockCliSpec.hs](https://github.com/tett23/golem/blob/7474f2153/modules/golem-cli/test/SuiteLockCliSpec.hs#L63-L73) と 0665 のテスト設計の値と同じである。
今のテストはファイルが一つのツリーだけを使うので、止まる入力を試していない。

## 実装すること

### 1. 書き込みを別のスレッドで行う

`readGitBlobs` は、オブジェクト ID の書き込みと標準入力を閉じる処理を、`base` の `Control.Concurrent` の `forkIO` で起こしたスレッドで行う。
元のスレッドは、書き込みと同時に標準出力を最後まで読む。
標準エラー出力も別のスレッドで読み、標準出力と標準エラー出力のどちらかが埋まって止まることをなくす。
書き込みのスレッドで起きた `IOException` は `MVar` で元のスレッドに渡し、今の「git cat-file の実行に失敗しました」で始まるエラーの文で報告する。
新しいパッケージの依存は足さない。

### 2. 応答の読み方と出力は変えない

`git cat-file --batch` への引数、応答の読み方（`parseBatch`）、エラーの文、ハッシュの求め方は変えない。
コマンドの引数、ヘルプ、終了コードも変えないので、[root ADR 0508](0508-fixed-command-signatures.md) のコマンドのシグネチャは変わらない。
仕様書は、今の振る舞いをすでに書いているので直さない。

## 実装しないこと

- `runGitBytes`（[SuiteLock.hs#L259-L277](https://github.com/tett23/golem/blob/7474f2153/modules/golem-cli/app/Golem/Cli/SuiteLock.hs#L259-L277)）は変えない。
  この関数も標準出力を読み終えてから標準エラー出力を読むが、標準入力に書かないので、この ADR の止まり方は起きない。
  標準エラー出力が埋まって止まる入力は見つけていない。
- ブロブを一つずつ読む方式や、ブロブをすべてメモリに置かない方式には変えない。
  止まる原因は書き込みと読み出しの順序であり、読み方を変えなくても順序を直せば終わるからである。
- `git` を使わずにオブジェクトを読む実装には変えない。

## 不変条件

- I1: どのコミットツリーでも、`golem suite-lock tree-hash` の出力は、`git ls-tree -r -z` の各エントリの内容を `git cat-file blob <オブジェクト ID>` で一つずつ読んで [root ADR 0665](0665-suite-lock.md) の方法で求めた SHA-256 と等しい。
- I2: `git cat-file --batch` へのオブジェクト ID と応答がパイプの容量を超えるツリーでも、`golem suite-lock tree-hash` は止まらずに終わる。
- I3: 書き込みのスレッドが失敗したとき、`golem suite-lock tree-hash` はハッシュを出さずに 1 で終わる。

| 入力 | 期待 | 不変条件 |
| --- | --- | --- |
| ファイルの無いコミット | `e3b0c442…b855` を出して 0 で終わる | I1 |
| ファイル `a`（内容 `x`）一つ | `6a148624…a3bf` を出して 0 で終わる | I1 |
| 内容が同じファイル `a` と `b` | `5a4781dd…aa67` を出して 0 で終わる | I1 |
| 50 バイトのファイル 3000 個（今も終わる最大の測った数） | 30 秒以内に終わり、I1 の値と等しい | I1, I2 |
| 50 バイトのファイル 3500 個（今は止まる最小の測った数） | 30 秒以内に終わり、I1 の値と等しい | I1, I2 |
| 50 バイトのファイル 4000 個と 1 MiB のファイル 1 個 | 30 秒以内に終わり、I1 の値と等しい | I1, I2 |
| `git cat-file` が書き込みの途中で終わる | ハッシュを出さずに 1 で終わる | I3 |

## 受けいれ条件

- A1: Golem のリポジトリの作業木で `golem suite-lock tree-hash --repo . --commit 7474f2153` が終わり、0 で終わる。
- A2: `golem-cli` の今のテストがすべて通る。

## テスト設計

`modules/golem-cli/test/SuiteLockCliSpec.hs` にテストを足す。
テストの名前は `root ADR 0768 I1: …` のように、この ADR の番号と不変条件の番号で始める。
時間の上限は、[root ADR 0073](0073-time-bounds-in-tests.md) に従い、30 秒で止めて上限に達したことを失敗として断言する。

- `root ADR 0768 I1: …` は、表の 1 行目から 3 行目のリポジトリを一時ディレクトリに作り、出力を表の値と比べる。
- `root ADR 0768 I1, I2: …` は、表の 4 行目から 6 行目のリポジトリを作り、30 秒の上限の中で終わることと、`git cat-file blob` で一つずつ読んで求めた値と等しいことを確かめる。
- `root ADR 0768 I3: …` は、書き込みの途中で `git cat-file` が終わる状況を、`PATH` の先頭に置いた `git` の代わりのスクリプトで作り、終了コードが 1 で標準出力が空であることを確かめる。
- A1 は手で確かめ、かかった秒を実装のプルリクエストに書く。
- A2 は CI の `build` ジョブで確かめる。

## トレードオフ

スレッドを使うので、`readGitBlobs` の流れが今の一続きの手順より追いにくくなる。
代わりに、パイプの容量に左右されずに終わる。

書き込みのスレッドを `forkIO` で直に書くので、`async` のような例外の伝え方の決まった道具は使わない。
例外を `MVar` で渡す処理を自分で書く分だけ、誤りを入れる余地が増える。
I3 のテストで、その処理を確かめる。

## 参考文献

- [root ADR 0665](0665-suite-lock.md)
- [SuiteLock.hs](https://github.com/tett23/golem/blob/7474f2153/modules/golem-cli/app/Golem/Cli/SuiteLock.hs#L151-L338)
- [SuiteLockCliSpec.hs](https://github.com/tett23/golem/blob/7474f2153/modules/golem-cli/test/SuiteLockCliSpec.hs#L59-L73)
