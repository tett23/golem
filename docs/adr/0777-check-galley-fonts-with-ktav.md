# ADR 0777: ゲラのフォントを ktav で確かめてから書く

Status: accepted-pending

## 文脈

ゲラは、`golem build --galley` が本組とは別の割り付けで組み、`build/galley/` に書く校閲用の PDF である（[root ADR 0662](0662-galley-output.md)）。
フォントの使用を確かめてから成果物を書くビルドは二つあり、この ADR では [root ADR 0773](0773-write-the-source-map-in-font-checked-builds.md) と同じ名前で呼ぶ。
どちらにも当たらない `golem build` は「確かめないビルド」と呼ぶ。

- 許可を経るビルド: `golem build --font-approval --staging-dir DIR`。フォントの計画を出し、呼び出し側が許可してから作業先に書く（[root ADR 0591](0591-build-with-externally-approved-font-inputs.md)）。
- ktav で確かめるビルド: `--check-font-licenses` か、`manifest.toml` の `check = "ktav"` で選ぶ。同じ計画の各フェイスを ktav に問い合わせてから `build/` に書く（[root ADR 0592](0592-use-ktav-font-permissions-in-standalone-builds.md)）。

許可を経るビルドは、ゲラのフォントも計画に載せ、許可を待つ。
しかし、ktav の検査を求めたビルドに `--galley` を付けると、ktav を呼ばずにゲラを書く。
そのため、使用を許されていないフォントを埋め込んだ PDF が、検査を求めた本から出る。
この ADR は、ゲラにも ktav の検査を通すことを決める。

## 調査した事項

コードは `c2393f890` を読み、[8b67d9a7a](https://github.com/tett23/golem/commit/8b67d9a7a99b7aa81cbea145d421d487b136ce85) をビルドした golem を動かした。
使った本のフォントは、Source Sans Pro だけである。
「失敗する ktav」は必ず終了コード 1 で終わるスクリプトを指す。

| 指定 | 終了コード | ktav の呼び出し | 書いた先 |
| --- | --- | --- | --- |
| `check = "ktav"`、失敗する ktav、`--target pdf` | 1 | 1 回 | なし |
| `check = "ktav"`、失敗する ktav か存在しない ktav のパス、`--galley` | 0 | 0 回 | `build/galley/` |
| `--check-font-licenses`、失敗する ktav、`--galley` | 0 | 0 回 | `build/galley/` |
| `--font-approval --staging-dir DIR --galley` に `approved: true` を返す | 0 | 0 回 | 作業先の `build/galley/` |
| 同じ指定に `approved: false` を返す | 1 | 0 回 | なし |

- 手元の `golem 0.1.0-rc4` でも、この表と同じ結果だった。ゲラの PDF には、サブセットにした SourceSansPro-Regular が埋め込まれていた。
- 許可を経るビルドの計画は、`targets` が `pdf`、`fonts` が `target` を `pdf` とする一件だった。作業先に書いた PDF と `layout-map.json` は、確かめないビルドのものとバイト列が等しかった。
- ビットマップの絵文字を足すと、確かめないビルドはゲラを書き、許可を経るビルドは計画を出さずに G08132 で止まった。

原因は、CLI が、ktav の検査を求められたかを見る前にゲラの分岐を選ぶことである（[Main.hs:521-528](https://github.com/tett23/golem/blob/c2393f8905d617cc15f494fb10f4fed37f138549/modules/golem-cli/app/Main.hs#L521-L528)）。
ドライバーは、ゲラの計画を出して許可を待つ処理をすでに持つ（[Driver.hs:2354-2368](https://github.com/tett23/golem/blob/c2393f8905d617cc15f494fb10f4fed37f138549/modules/golem-driver/src/Golem/Driver.hs#L2354-L2368)）。

これは意図した例外ではない。
[root ADR 0592](0592-use-ktav-font-permissions-in-standalone-builds.md) は、`check = "ktav"` を設定すると「通常の `golem build` で ktav による出力前チェックを行う」と決め、ゲラを除いていない。
[root ADR 0591](0591-build-with-externally-approved-font-inputs.md)、[root ADR 0662](0662-galley-output.md)、[root ADR 0773](0773-write-the-source-map-in-font-checked-builds.md) と仕様書にも、ゲラを検査から除く記述は無い。

ただし、ゲラの分岐に検査を足すだけでは足りない。
ktav で確かめるビルドは、残す出力をターゲットの名前で見分け、`build/` の全体を入れ替える（[FontLicense.hs:199-218](https://github.com/tett23/golem/blob/c2393f8905d617cc15f494fb10f4fed37f138549/modules/golem-cli/app/Golem/Cli/FontLicense.hs#L199-L218)）。
ゲラの計画の `targets` は `pdf` なので、ゲラをこの処理にそのまま渡すと、前の `build/pdf/` は写されずに消える。
前の `build/galley/` があれば、作業先の同じフォルダとぶつかって止まる。
この二つはコードから読み取った結果で、動かして確かめてはいない。

## 案の比較

| 案 | 判断 |
| --- | --- |
| (a) ゲラも ktav で確かめるビルドに通し、計画の `targets` は `pdf` のままにする | 採る |
| (b) 同じ検査を通し、計画の `targets` を新しい値 `galley` にする | Aleph はゲラの計画に `pdf` があることを求めるので（[publish.rs:143-149](https://github.com/tett23/aleph/blob/079ea463b8b56536304012a09c9dc879ff11d2be/src-tauri/src/font_output/publish.rs#L143-L149)）、採らない |
| (c) ktav の検査を求めたビルドで `--galley` を拒む | 許されたフォントだけの本でもゲラを作れなくなるので採らない |
| (d) ゲラを検査の例外と決め、仕様書に書く | ゲラもフォントを埋め込んだ PDF で、人に渡せる。許可を経るビルドとも食い違うので採らない |

## 実装すること

- `--galley` のビルドは、`--check-font-licenses` か `check = "ktav"` があれば、ktav で確かめるビルドとして動く。`--font-approval` があるときは、今と同じく呼び出し側の許可だけを使う。
- 計画は、許可を経るビルドのゲラと同じものを使う。ktav には、ゲラのフェイスを `pdf` の用途で問い合わせる。G08132 の検査も当てはめる。
- 公開では、選んだ出力のフォルダを `build/galley` とし、そのフォルダだけを入れ替える。[root ADR 0775](0775-list-named-pdfs-in-the-font-plan.md) が決める、出力をフォルダで見分ける公開の処理を使う。二つの ADR のうち先に実装するほうで、`preparePublication` がターゲットの名前の代わりにフォルダのパスの一覧を受け取るように変える。
- `--show-redlines`、`--galley-redlines`、`--publication`、`--timings` は、検査の有無によらず同じようにゲラに適用する。
- `docs/specifications.md` の「ゲラ」と「単体ビルドのフォント許諾」の節に、ゲラも検査を通ることを書く。「外部からフォントの使用を確認するビルド」の節には、ゲラの計画の `targets` が `pdf` であることを書く。

## 実装しないこと

- 計画の JSON の形と、許可を経るビルドのゲラの書き方を変えること。
- ゲラだけ検査を省くオプションや設定を足すこと。
- 検査を通るまで、ゲラのキャッシュ `.golem/cache/galley/` を書かないようにすること。許可を経るビルドでも、計画を拒んだ後にこのキャッシュが残った。
- ktav で確かめる本組のビルドが `--publication` を読まないことを直すこと。存在しないファイルを渡しても、終了コード 0 で PDF を書いた。別の ADR で扱う。

## 不変条件

- I1: ktav で確かめるゲラのビルドは、許可を経るビルドが同じ引数で出す計画の `fonts` のすべての項目を、ktav に問い合わせる。
- I2: 許されない項目が一つでもあるか、ビルドがエラーで終われば、`build/` は前とバイト列が等しく、終了コードは 0 でない。
- I3: ktav で確かめるゲラのビルドが成功したとき、`build/galley/` のファイルの集合とバイト列は、確かめないビルドが同じ引数で書くものと等しい。
- I4: I3 のとき、`build/` のうち `build/galley/` の外は、前とバイト列が等しい。
- I5: ktav の検査を求めないゲラのビルドと、許可を経るゲラのビルドは、ktav を呼ばず、この変更の前と同じ成果物を書く。

| 入力 | 期待 | 不変条件 |
| --- | --- | --- |
| フェイスが一つの本と二つの本を、すべてを許す ktav で組む | 問い合わせは計画の `fonts` と同じ一件と二件 | I1, I3 |
| 二つのフェイスの片方だけを拒む、失敗する ktav、存在しない ktav のパス | G08126 で止まり、`build/` は変わらない | I1, I2 |
| ビットマップの絵文字を使うゲラ | ktav を呼ばず、G08132 で止まる | I2 |
| `build/` が無い | `build/galley/` だけができる | I3, I4 |
| `build/pdf/` と前の `build/galley/` がある | `build/galley/` だけが新しくなる | I3, I4 |
| `build/galley` が通常のファイル | G08126 で止まり、`build/` は変わらない | I2 |
| `--show-redlines` か `--publication FILE` を付ける | 確かめないビルドと同じゲラ | I3 |
| `check = "ktav"` の本を `--font-approval --staging-dir DIR --galley` で組む | 呼び出し側の応答だけで決まる | I5 |

## 受けいれ条件

- A1: `check = "ktav"` のある本を、失敗する ktav と `--galley` でビルドすると、終了コード 1 で終わり、`build/galley/` はできない。
- A2: 実物の ktav が PDF への埋め込みを許すフォントだけの本を、`check = "ktav"` と `--galley` でビルドすると、`build/galley/` に PDF と `layout-map.json` ができる。

## テスト設計

- I1 から I4 は、`modules/golem-cli/test/CommandsSpec.hs` の偽の ktav のテストに、表の行ごとに足す（`root_adr0777_i1_i3_checked_galley` など）。I1 は ktav に渡した引数の記録を計画の `fonts` と比べ、I2 から I4 は `build/` の全ファイルの SHA-256 を比べる。
- I5 は、`modules/golem-cli/test/GalleySpec.hs` の許可のテストに `check = "ktav"` のある本を足し、確かめないビルドは同じファイルの今のテストで確かめる。
- A1 は `root_adr0777_a1_…` として自動で確かめ、A2 は macOS で手で確かめる。

## トレードオフ

- 検査を通らずにゲラを作れていた本は、フォントの許可が無ければ止まる。検査を求めた設定のとおりに動くようになった結果なので、移行の期間は置かない。許可を得る前のフォントでゲラを試すには、`manifest.toml` の `check = "ktav"` を外す必要がある。
- ktav で確かめるビルドは Windows に対応していないので、`check = "ktav"` の本のゲラは、本組と同じく Windows では作れなくなる。
- diagnostic は、ゲラのフォントのターゲットも `pdf` と示す。`--galley` は `--target` と一緒に使えないので、本組の PDF と取り違えることはない。

## 参考文献

なし
