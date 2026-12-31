# ADR 0800: 書き出せた PDF を、次の失敗で失わないように `build` の外へ残す

Status: superseded [{"part":"残すとき","by":["docs/adr/0834-stop-builds-that-keep-unconverted-imports.md"],"kind":"supplement"},{"part":"実装すること の 置く場所（エディションの控えの場所）","by":["docs/adr/0848-build-editions-from-shared-sheets.md"],"kind":"supplement"}]

## 文脈

締め切りの直前に `golem build` が失敗すると、それまで `build/pdf` にあった入稿用の PDF が消える。
[root ADR 0326](0326-discard-stale-pdf-after-build-errors.md) が、prod の失敗で `build/pdf` を片付けると決めているためである。
0326 の理由は、失敗に気づかずに古い PDF を入稿する取り違えを防ぐことであり、この理由は今も正しい。
一方で 0326 は、過去の PDF を残すことを利用者の仕事とした。
控えを取っていない利用者は、直前まで手元にあった、刷れる PDF を失う。

メンテナーは、Golem の不具合で本が延期や頓挫になるのは絶対に避けたいとし、黙って変なことをしないほうが重要だとも述べた。
この ADR は、`build/pdf` の片付けを変えずに、書き出せた PDF を別の場所へ残し、失敗したときにその場所を知らせる。

この ADR では、`golem build` がエラー無しで書き出した PDF と、その隣に書いたファイルの組を**控え**と呼ぶ。

## 調査した事項

ソースは main の `23860d7d5` で読んだ。
実行は、2026-12-24 の main に近いビルドで、6 ページの本を使って確かめた。

### PDF が消える場面

| 場面 | `build/pdf` の前の PDF | 確かめ方 |
| --- | --- | --- |
| dev で書き出した後、原稿に未知のコマンドを足して dev で失敗 | 残る | 実行 |
| 同じ原稿のまま、続けて prod で失敗 | **dev で作った PDF が消える** | 実行 |
| 出力インテントのある本で、dev が G08100 で失敗 | 消える | 実行 |
| dev が G08113 か G07145 で失敗 | 消える | ソース |
| フォントの埋め込みの失敗（G08124、G08004、G03282、G03283） | プロファイルによらず消える | ソース |
| 次のビルドが成功 | 新しい PDF に替わる | ソース |
| 隠す範囲のある原稿での失敗 | 残る | ソース |
| `--check-font-licenses` のビルドの失敗 | 残る | 仕様書 |

二行めは、普段は dev で組み、締め切りの日に初めて prod で組む使い方で起きる。
最後の PDF が消えるのは失敗のときだけではない。
組めたが紙面が崩れていた場合も、成功したビルドが前の正しい PDF を置き換える。

Aleph の画面からのビルドは、作業先に書いてから `build` を入れ替えるので、失敗では前の PDF が消えない。
この ADR が主に対象とするのは、コマンドラインの `golem build` である。

### 使える処理

- `frozenFiles` は、ビルドが読んだファイルのパスと内容を、最初に読んだときに記録する。`--font-approval` のビルドが、途中で入力が変わったことを見つけるために使っている。
- `layout-map.json` も入力の SHA-256 を記録するが、図版と ICC プロファイルを含まない。
- 手元に入れた main のビルド（`ef4aa20d2`）の `golem --version` は、配布した rc4 と同じ `golem 0.1.0-rc4` を出す。
- `golem build` は、プロジェクトごとの排他のロックを取ってから `build` を書く。

## 実装すること

### 残すとき

`golem build` が `pdf` か `pdf:<name>` をエラー無しで書き出したら、dev でも prod でも、その出力のフォルダーの中身を控えに写す。
失敗したときに移すのではなく、成功したときに写す。
成功したビルドが前の PDF を置き換える場合と、Golem が途中で落ちた場合にも控えが残るためである。

`build` への書き出しがすべて終わってから写す。
`--check-font-licenses` のビルドでは、許可を確かめ直して公開した後に写す。

次のビルドでは写さない。

- `--snapshot-stdin` か `--no-output` のビルド。保存した原稿から作った出力ではない。
- `--font-approval` のビルド。出力を公開するのは Golem ではなく、呼び出し側である。
- `pdf-screen` とゲラ。入稿に使わない。

### 置く場所

```text
.golem/kept-pdf/
  .gitignore            （中身は * の一行）
  pdf/
    0012-prod/
      <本の PDF>  pages.json  plates.json  layout-map.json
      kept.json
    0013-dev/
  pdf-outputs/<name>/
    0002-prod/
```

`build` の外に置く理由は二つある。
`build` は、組み直す前に丸ごと消してよいフォルダーとして扱われている。
また、控えは過去のビルドの履歴で中身が変わるので、同じ入力なら同じになるはずの `build` に混ぜると、`scripts/determinism.sh` のように `build` の全ファイルを比べる検査が壊れる。

フォルダーの名前は、出力ごとに増える番号とプロファイルにする。
PDF と隣のファイルの名前は変えない。
`plates.json` は PDF の SHA-256 を持つので、同じフォルダーにあれば、そのまま `shem rip` に渡せる。

`.gitignore` は `.golem/kept-pdf/` の中に Golem が書く。
既存の本の `.gitignore` に手を入れずに、PDF がリポジトリに入るのを防ぐためである。

### 残す数

出力ごとに、prod の新しいものから 3 件、dev の新しいものから 1 件を残し、ほかは消す。
prod と dev を分けて数えるので、dev を何度組んでも prod の控えは減らない。
同じプロファイルの最も新しい控えと、PDF と隣のファイルのバイト列がすべて等しければ、足さない。

prod を 1 件にしないのは、紙面の崩れに気づかずに一度か二度組み直した後でも戻れるようにするためである。
3 という数に計測の根拠は無い。

### 記録

`kept.json` に、どの Golem と入力から作ったかを書く。

```json
{
  "version": 1,
  "target": "pdf",
  "profile": "prod",
  "marks": "japanese",
  "golem": {"version": "0.1.0-rc4", "commit": "23860d7d5…"},
  "pdf": {"file": "book.pdf", "sha256": "…"},
  "inputs": [{"path": "01.gm", "sha256": "…"}]
}
```

- `inputs` は、ビルドが読んだすべてのファイルとし、原稿、設定、図版、ICC プロファイル、フォント、拡張を含む。`frozenFiles` と同じ仕組みで集める。
- プロジェクトの外のファイルは、パスを書かずにファイル名だけを書く。
- `commit` は、Golem をビルドしたソースのコミット ID である。main からビルドした Golem と配布した rc4 は、どちらも `0.1.0-rc4` を名乗るので、バージョンだけでは区別できない。
- コミット ID は、Golem をビルドするときに環境変数 `GOLEM_COMMIT` で渡し、実行ファイルに埋め込む。配布のワークフローは必ず渡す。渡さずにビルドした Golem では `null` とする。
- `golem --version` の一行の形は、[root ADR 0174](0174-compatibility-promises-for-1-0.md) が守ると決めているので変えない。
- 時刻は書かない。順番は番号で分かり、作った時刻はファイルの更新時刻で分かる。

### 知らせかた

`golem build` が `pdf` か `pdf:<name>` を書けず、その出力の控えがあるときは、警告の diagnostic を一つ、最後に出す。
`--no-notices` と、プロジェクトでの通知の抑制では消えない。
終了コードは変えない。
コードは、実装のときに空いている G08 の番号から一つ取る。

```text
warning[G08xxx]: 今回の PDF は書き出せませんでした。前に書き出せた PDF を残しています
  .golem/kept-pdf/pdf/0012-prod/book.pdf
  prod、トンボ japanese、golem 0.1.0-rc4（23860d7d5、今と同じ）
  その後に変わった入力: 03.gm、style.toml
  今の原稿の PDF ではありません。入稿に使うなら、全ページを見て確かめてください
```

示すのは最も新しい prod の控えとする。
dev の控えのほうが新しいか、prod の控えが無ければ、dev の控えも示す。
控えの後に変わった入力は、`kept.json` のパスを今のファイルと比べて求める。
五つを超えたら五つと残りの数を書く。
プロジェクトの外のファイルは場所を記録しないので比べず、比べていないファイルの名前を書く。
変わった入力が無く、バージョンかコミット ID が違えば、`読んだ入力は同じで、golem だけが違います` と書く。
この一行があれば、Golem の側の変化を先に疑える。
どちらかのコミット ID が `null` なら、同じ Golem かどうかは分からないと書く。

`--format json` では、同じ内容を diagnostic の facts に入れる。

### 失敗の扱い

控えを書けなかったときは警告を出し、ビルドは成功のままとする。
控えは別の名前のフォルダーに書き、書き終えてから名前を変える。
古い控えを消すのは、新しい控えの名前を変えた後とする。
`.golem`、`.golem/kept-pdf`、出力ごとのフォルダーのどれかがシンボリックリンクか通常のファイルなら、書かずに警告する。

## 実装しないこと

- `build/pdf` を片付ける条件の変更。0326 の不変条件はそのまま守る。
- 控えを `build/pdf` に戻すコマンド。控えの PDF は、そのまま開けて、そのまま入稿できる。
- 控えを作るための Golem の実行ファイルや原稿の保存。原稿は Git で残す。
- Aleph の画面からのビルドの控え。`--font-approval` を使う側で決める必要があるので、aleph の ADR で決める。
- `golem cover` の出力の控え。

## 不変条件

- `I1`: `golem build` がどう失敗しても、控えのファイルのバイト列は変わらず、控えの数も減らない。
- `I2`: 控えの PDF と隣のファイルは、書き出したときの `build` の中のファイルとバイト単位で等しい。
- `I3`: `build` の下のファイルの一覧と中身は、控えの有無によらない。
- `I4`: 控えは、出力ごとに prod が 3 件以下、dev が 1 件以下である。
- `I5`: 控えがあり、選んだ `pdf` か `pdf:<name>` を書けなかった `golem build` は、控えのパスを必ず出力に含める。ただし `--no-output` のビルドを除く。
- `I6`: 控えを書けないことは、ビルドの終了コードを変えない。

| 前の状態と今回のビルド | 期待 | 不変条件 |
| --- | --- | --- |
| 控えなし、失敗 | 控えも警告も無い | I3 |
| dev が成功し、prod が失敗 | `build/pdf` は消え、dev の控えのパスが出る | I1, I5 |
| prod の控え 3 件、prod が成功 | 最も古い prod の控えだけが消える | I4 |
| prod の控え 3 件、dev が 10 回成功 | prod の控えは 3 件のまま、dev は 1 件 | I4 |
| 同じ入力で prod を二回 | 控えは増えない | I4 |
| `pdf:a` が成功し、`pdf:b` が失敗 | `pdf:a` の控えが増え、`pdf:b` の前の控えのパスが出る | I1, I5 |
| フォントの埋め込みの失敗 | `build/pdf` は消え、控えは残る | I1, I5 |
| `manifest.toml` を読めない | 控えは残り、`pdf` の控えのパスが出る | I1, I5 |
| `GOLEM_COMMIT` を渡さずに作った Golem | `commit` は `null` で、控えは残る | I2 |
| `.golem/kept-pdf` が外へのリンク | リンク先は変わらず、警告が出る | I6 |
| 控えを書く途中で容量が尽きる | 前の控えは残り、ビルドは成功 | I1, I6 |

## 受けいれ条件

- `A1`: dev で組み、原稿に誤りを入れて prod で組むと、`build/pdf` は無く、画面に出たパスの PDF が、dev で組んだ PDF と等しい。
- `A2`: 特色のある見本で、控えの PDF と `plates.json` を `shem rip` に渡すと通る。
- `A3`: `scripts/determinism.sh` のハッシュの一覧が、この変更で変わらない。

## テスト設計

I1 から I6 は golem-driver のテストで、一時フォルダーの小さな本を組んで、境界の表の行ごとに確かめる。
容量が尽きる場合は、控えを書く処理に失敗を差し込んで確かめる。
A1 は golem-cli の実行のテストに、A2 は CI で `shem` を使う既存のジョブに足す。
控えの分だけ延びたビルドの時間を、`golem build --timings` に区間を足して計り、`docs/benchmarks/` に記録する。
時間の上限は、計測してから決める。

## トレードオフ

控えは、今の原稿の PDF ではない。
取り違えの危険が増えるので、`build` とは別の場所に置き、知らせる文に、変わった入力の名前を書く。
0326 のトレードオフのうち「必要な過去の版は、利用者がビルドの出力先とは別の場所に保存する」という部分だけを、この ADR が改める。

控えには、後から隠した文や、使用をやめたフォントを含む PDF が残ることがある。
`.golem/kept-pdf` を消せば取り除けることを、仕様書に書く。

ディスクは、PDF の大きさの 4 倍まで使う。
手元で最も大きい `manual` の PDF は 8.8 MB なので、35 MB ほどになる。
写真の多い本では、数百 MB になりうる。

この変更で救えるのは、前に書き出せた PDF がそのまま刷れる場合である。
一度も組めていない本と、直前の修正を必ず入れたい本は救えない。
前者は [root ADR 0798](0798-write-pdfs-stopped-only-by-golems-own-checks.md) が一部を、後者は控えを元の PDF として使う [root ADR 0799](0799-replace-pages-of-finished-pdfs.md) が受け持つ。

採らない案は次のとおりである。

- **`build/pdf` を消さずに残す**：失敗に気づかずに入稿する取り違えが戻る。
- **失敗して片付けるときに、消さずに移す**：成功したビルドが正しい PDF を置き換える場合を救えない。失敗してからでは、どの入力から作ったかも記録できない。
- **Golem の実行ファイルの SHA-256 を記録する**：手元の実行ファイルは 324 MB あり、`shasum` で 1.7 秒の CPU 時間がかかった。6 ページの本の dev のビルドより長い。
- **prod の控えだけを残す**：dev で組んだ PDF が prod の失敗で消える場面を救えない。

次のどれかが分かれば、この決定を見直す。

- 控えを写す時間が、dev の組み直しで気になるほど長い。その場合は、dev の `inputs` の記録を省く。
- 控えを今の PDF と取り違えた入稿が起きる。

## 参考文献

- [root ADR 0174](0174-compatibility-promises-for-1-0.md)（`golem --version` の形）
- [root ADR 0326](0326-discard-stale-pdf-after-build-errors.md)（失敗したビルドの片付け）
- [root ADR 0429](0429-clear-the-target-output-before-writing.md)（書く前の片付け）
- [root ADR 0591](0591-build-with-externally-approved-font-inputs.md)（`--font-approval`）
- [root ADR 0592](0592-use-ktav-font-permissions-in-standalone-builds.md)（`--check-font-licenses`）
- [Driver.hs の片付け](https://github.com/tett23/golem/blob/23860d7d5/modules/golem-driver/src/Golem/Driver.hs#L525-L564)
- [Driver.hs の PDF の書き出し](https://github.com/tett23/golem/blob/23860d7d5/modules/golem-driver/src/Golem/Driver.hs#L2262-L2320)
- [FontApproval.hs の `frozenFiles`](https://github.com/tett23/golem/blob/23860d7d5/modules/golem-driver/src/Golem/Driver/FontApproval.hs#L42-L68)
