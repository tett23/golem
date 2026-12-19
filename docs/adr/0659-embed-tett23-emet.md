# ADR 0659: Golem の Emet を tett23/emet の埋め込みに替え、Golem のライブラリを emet のソースの prelude で渡す

Status: superseded [{"part":"CI での emet のビルド共有","by":["docs/adr/0749-share-emet-sofel-builds-and-rebalance-ci-legs.md"],"kind":"supplement","note":"native-deps でアーキテクチャごとに 1 回ビルドし SHA256SUMS 検証付きで配布する"},{"part":"golem explain emet/ とプラグイン名 emet の予約","by":["docs/adr/0752-explain-emet-diagnostic-codes.md"],"kind":"supplement","note":"emet/ の中継、重複除去、およびプラグイン宣言名 emet の予約を定めた"}]

## 文脈

Golem は、関数を書く言語 Emet を、Haskell で自前に実装している。
実装は golem-emet のパッケージにあり、構文の解析、型の検査、評価、整形、lint、エディタの問い合わせまでを持つ（[root ADR 0160](0160-emet-function-language-core.md)、[root ADR 0161](0161-emet-requirements-and-driver-handlers.md)、[root ADR 0162](0162-calling-emet-functions-from-gm.md)）。

一方で、Emet の言語は、別のリポジトリ [tett23/emet](https://github.com/tett23/emet) で、Rust の独立した実装として作られている。
tett23/emet は、ホストに埋め込むためのライブラリと C の入り口を持ち、Golem を埋め込みの先として想定している（[tett23/emet ADR 0024](https://github.com/tett23/emet/blob/b9149dc98cbc9089d61926e72de8b57df2bd574f/docs/adr/0024-embeddable-library-api-vfs-and-golem-c-abi.md)）。
Golem と tett23/emet の二つの実装を並べて持つと、言語の仕様が二つに分かれ、同じ機能を二度作ることになる。

そのため、この ADR は、Golem の Emet を tett23/emet の埋め込みに替える方針と、その骨組みを決める。
骨組みは、emet の側に求める変更、emet の取り込みとビルド、C の入り口を包む層、Golem のライブラリの渡し方、diagnostic のコードの形、移る順序である。
今の Golem の Emet の機能を一つずつ emet の何に移すか（棚卸し）と、古い書き方を書き換える `golem migrate` の規則は、続きの ADR で決める。
棚卸しには注釈の具体の構文が要り、それは emet の側の変更（下の P2）で決まるためである。

指示者（tett23）は、2026-12-10 のチャットで次のことを決めた。

- Golem の側を emet の書き方に寄せ、古い書き方は `golem migrate`（[root ADR 0657](0657-migrate-notation-with-named-rules.md)）で書き換える。
- 足りない標準ライブラリの関数は、emet の側で書く。
- Golem のライブラリは、`Golem.Prelude` として利用者のファイルに読み込ませる。Golem が自動で読み込み、外す書き方も持つ。
- ホストの操作は、emet のホストモジュールの登録を C の入り口に出して渡す。テストなどで環境そのものを差し替えたいときにも使えるためである。
- 命令の種類、引用符つきの命令名、引数の既定値は、emet に汎用の注釈の構文を足して書く。
- 調べで見つかった emet の不具合は、emet の側で直す。

## 調査した事項

調べは、tett23/emet の [b9149dc98cbc9089d61926e72de8b57df2bd574f](https://github.com/tett23/emet/tree/b9149dc98cbc9089d61926e72de8b57df2bd574f)（2026-12-09 の main）と、Golem の local main の 12c462f87 で行った。
12c462f87 は、まだ GitHub に push していない。
そのため、Golem のコードの位置は、ファイルの名前で書く。

### tett23/emet の埋め込みの仕組み

- emet は、crates.io のクレートに依存しない。依存は、rev を固定した git の依存 [tett23/mimoid](https://github.com/tett23/mimoid) の一つだけである（[Cargo.toml#L13-L14](https://github.com/tett23/emet/blob/b9149dc98cbc9089d61926e72de8b57df2bd574f/Cargo.toml#L13-L14)）。
- `cargo build --release` で、cdylib と staticlib を作れた。cdylib は 7.3 MB だった。テストは 203 件すべて通った（`cargo test --release --locked --all-targets`）。
- C の入り口は [include/emet.h](https://github.com/tett23/emet/blob/b9149dc98cbc9089d61926e72de8b57df2bd574f/include/emet.h) の 9 個の関数である。ソースは、パスからソースへの CBOR の map として `emet_load_memory_project` に渡す。関数は `emet_call_cbor` で呼び、値は CBOR で受け取る。
- 値の CBOR は、整数と文字列は素のまま、ほかは `$rat`、`$char`、`$tuple`、`$data` などのタグを付けた map である。`$data` の型名は修飾されない（[src/ffi.rs#L851-L872](https://github.com/tett23/emet/blob/b9149dc98cbc9089d61926e72de8b57df2bd574f/src/ffi.rs#L851-L872)）。
- ホストの型、関数、エフェクトを登録する口は、Rust の `EmbedEngine::register_host_module` にしかない（[src/embed.rs#L253-L270](https://github.com/tett23/emet/blob/b9149dc98cbc9089d61926e72de8b57df2bd574f/src/embed.rs#L253-L270)）。C の入り口で届くのは、`File` などの組み込みのエフェクトだけである。
- 呼べるのは、プロジェクトの entry のモジュールの関数だけである（[src/embed.rs#L602-L610](https://github.com/tett23/emet/blob/b9149dc98cbc9089d61926e72de8b57df2bd574f/src/embed.rs#L602-L610)）。
- `emet_buffer_free` は構造体を値で受け取るので、GHC の FFI からは直に呼べない。数行の C の中継が要る。
- 評価の乱数のシードは、設定で決まり、既定は 1 である（[src/eval.rs#L51](https://github.com/tett23/emet/blob/b9149dc98cbc9089d61926e72de8b57df2bd574f/src/eval.rs#L51)）。
- emet の diagnostic のコードは、Golem の Emet のコードと同じ番号を別の意味に使っている。たとえば E02102 は、Golem では「シグネチャのない最上位の関数」、emet では「束縛されていない修飾名」である。番号の範囲も、E02101 から E02115、E04100 から E04107、E07100 から E07103 で Golem と重なる。
- emet の staticlib を `wasm32-wasip1` に向けて作れるかは、確かめていない。

### Golem に固有の書き方の扱い

- emet は、`pub inline`、`pub block`、`pub filter`、`pub fn` を、Golem に固有の修飾として E01013 で拒む（[src/syntax.rs#L1869-L1880](https://github.com/tett23/emet/blob/b9149dc98cbc9089d61926e72de8b57df2bd574f/src/syntax.rs#L1869-L1880)）。
- emet が名前を予約して拒むのは、先頭が `Inline` か `Block` の修飾名、`Layout.Drawing`、型の名前の `Host` だけである（[src/typesys.rs#L5645-L5655](https://github.com/tett23/emet/blob/b9149dc98cbc9089d61926e72de8b57df2bd574f/src/typesys.rs#L5645-L5655)）。修飾しない `data Inline` や `data Block` は通る。
- [tett23/emet ADR 0001](https://github.com/tett23/emet/blob/b9149dc98cbc9089d61926e72de8b57df2bd574f/docs/adr/0001-language-core-syntax-and-evaluation.md) は、Golem に固有の語と IR の型を言語の核から外している。[tett23/emet ADR 0024](https://github.com/tett23/emet/blob/b9149dc98cbc9089d61926e72de8b57df2bd574f/docs/adr/0024-embeddable-library-api-vfs-and-golem-c-abi.md) は、それらをホストの定義の登録で Golem の側から入れる方針を書いている。[tett23/emet ADR 0028](https://github.com/tett23/emet/blob/b9149dc98cbc9089d61926e72de8b57df2bd574f/docs/adr/0028-empty-import-syntax-and-semantics.md) は、`Golem.Prelude` の自動の取り込みを Golem の責務としている。
- 名前付きの引数と既定値、引用符つきの公開名、引数を持つ要求（`<file "p">`）を決めた emet の ADR は無い。

### 試した結果

以下は、エージェントが scratch のクローンで emet を動かして確かめた。

- Golem の `.emet` 60 本のうち、手を加えずに emet の型検査を通るのは 1 本だった。
- Golem のライブラリを emet のソースの依存パッケージ `golem` として置き、型を `golem::types` に、関数をモジュールごとに置くと、利用者のファイルから読み込み、呼び、`$data` の値を受け取れた。
- prelude の取り込みの行を、利用者のファイルの末尾に足すと、diagnostic の行番号はずれなかった。prelude のソースを文字列として前につなぐと、型の重複（E02104）になり、行番号もずれた。
- 同じモジュールを、名前の並びと修飾の二つの形で取り込むと、emet は取り込みの重複として拒んだ。コードが E03009 か E03010 かは、確かめていない。
- emet のコメントは、`--` で始まる一行のコメントだけである。
- emet は、`File` のほかに `Env`、`Process`、`Time`、`Net`、`Clock` などの組み込みのエフェクトを持つ（[src/effects.rs#L9-L11](https://github.com/tett23/emet/blob/b9149dc98cbc9089d61926e72de8b57df2bd574f/src/effects.rs#L9-L11)）。許すエフェクトの設定 `allowed_effects` は、既定で制限しない。読み込みの設定で渡せる。
- 60 本を一律の規則で書き換えると、通るのは 6 本になった。残りの主な原因は、Nat と Int の演算、取り込んだ `data` の網羅性の検査、ハイフンを含むシンボル、三項演算子 `c ? a : b` だった。それぞれ十数本、十数本、7 本、6 本で、数え方によって 1 本ほど違う。
- Haskell から cdylib を動的に結んで C の入り口を通して呼ぶ試作で、呼び出しが動いた。読み込みと呼び出しの時間は、ms と数十 µs の桁だった。staticlib を静的に結ぶ形は、まだ試していない。

### Golem の側の実装と依存

- golem-emet の `src/Golem/Emet/` は 22 のモジュール、15246 行である。
- golem-emet をライブラリで使うのは、golem-cli、golem-evaluate、golem-lsp である。golem-driver のテストスイートも使う。
- Golem のビルドは、sofel の静的ライブラリのために、すでに Rust のツールチェーンを使う。取得するコミット、ソースの SHA-256、Rust の版は、`scripts/fetch-sofel.sh` に固定してある（[root ADR 0581](0581-use-sofel-for-shaping-and-font-processing.md)）。
- golem-emet は、`golem.wasm` のビルド（`cabal.project.wasm`）にも入っている。
- PDF のトレーラーの `/ID` の第二要素は、入力の全体のハッシュから作る（`docs/specifications.md` の「文書 ID」と「インスタンス ID」）。

## 前提（emet の側に求める変更）

実装は、次の変更が tett23/emet に入ってから始める。
どれも emet の側で行い、Golem はその版を固定して使う。
入ったかどうかは、それぞれの判定の文で確かめる。

- P1：C の入り口で、ホストモジュール（不透明な型、関数、エフェクト）を登録できる。判定：C の入り口の関数だけで、`register_host_module` と同じ登録ができる。Golem のエフェクトは、emet の組み込みのエフェクトの名前（`File` など）と重ならない名前で登録する。
- P2：汎用の注釈の構文を足す。判定：宣言に付けた注釈を、C の入り口の IDE の問い合わせで読める。
- P3：`$data` の値から、型を定義したモジュールが分かる。判定：`$data` の CBOR に、定義したモジュールの欄がある。
- P4：調べで見つかった不具合を直す。
  - 取り込んだ `data` に対する `case` の網羅性を、すべてのコンストラクタを覆っても足りないと報告する。判定：その入力で diagnostic が出ない。
  - entry を経由して呼んだ関数の中で、取り込み先の名前が実行時に解決されない。判定：その入力で呼び出しが値を返す。
  - glob の取り込みが、前に取り込んだ名前を diagnostic なしに隠す。判定：その入力で diagnostic が出る。
  - ファイルの中の定義と、glob で取り込んだ名前が重なるときの振る舞いが決まっていない。判定：その入力で diagnostic が出る。
  - entry のディレクトリの下の `.emet` をすべて検査する。判定：取り込みの閉包だけを検査する設定がある。
- P5：Golem の `.emet` が使う標準ライブラリの関数を足す（`List.at`、`List.foldl`、`List.isEmpty`、`List.range`、`String.fromChar`、`String.fromInt`、`String.fromNat`、`String.fromRat`、`String.join`、`String.map`、`String.toNat`）。判定：それぞれを呼ぶ式が型検査を通る。
- P6：diagnostic のコードの説明を、C の入り口で引ける。判定：コードを渡すと説明の文が返る。
- P7：公開の関数のシグネチャ（引数と戻り値の型、エフェクト）と、ファイルの取り込みの一覧を、C の入り口で構造として読める。判定：IDE の問い合わせが、それらを CBOR の構造で返す。
- P8：staticlib を `wasm32-wasip1` に向けて作れる。判定：`cargo build --target wasm32-wasip1` が staticlib を作る。golem.wasm に結んで呼び戻しが動くかは、順序の 2 の試作で確かめる。
- P9：`allowed_effects` に無いエフェクトを使う関数を、読み込みの時点の検査で拒む。判定：使わない枝に許さないエフェクトを書いた関数でも、読み込みが diagnostic を返す。

## 実装すること

### emet の取り込みとビルド

- Golem は、tett23/emet の決まったコミットの staticlib を、golem の実行ファイルと `golem.wasm` に静的に結ぶ。実行ファイルは一つのままにする。
- 取得とビルドは、`scripts/fetch-sofel.sh` と同じ形のスクリプトで行う。スクリプトは、emet と mimoid のコミット、ソースの SHA-256、Rust の版を固定し、配布の対象（ネイティブと `wasm32-wasip1`）ごとに staticlib を作る。
- CI は、固定したコミットと Rust の版をキーにして、emet のビルドの成果物をキャッシュする。
- 使っている emet の版は README に書く。版を上げるときは ADR を作る。
- emet と mimoid のライセンスを、配布物の第三者のライセンスの一覧に足す。
- C の入り口を包む層は、golem-emet のパッケージに新しいモジュール `Golem.Emet.Embed` として足す。今の Haskell の実装は残す。golem-* のパッケージの依存は変えない。
- `Golem.Emet.Embed` が公開する名前は、次の五つと、それらの引数と戻り値の型である。
  - `loadEntry`：entry のファイルの名前と、取り込みの閉包のソースを受け取り、prelude を足し、`emet.toml` を合成して読み込む。
  - `callEntry`：読み込んだものと関数の名前と引数を受け取り、関数を呼んで値か diagnostic を返す。
  - `appendPrelude`：一つのファイルのソースと、その取り込みの一覧を受け取り、prelude の行を足したソースを返す。
  - `relocateDiagnostic`：emet の diagnostic の位置を、利用者のファイルの位置に写す。
  - `closeEntry`：読み込んだものを解放する。

### Golem のライブラリ（prelude）

- Golem のライブラリを、emet のソースで書いた依存パッケージ `golem` として golem の実行ファイルに同梱する。
  - 型は `golem::types` に置く。互いを参照する Inline と Block は、同じモジュールに置く。
  - 関数は、今の Golem のライブラリのモジュールに合わせて、`golem::inline`、`golem::block`、`golem::layout`、`golem::pdf`、`golem::file`、`golem::setting` に置く。
  - 純粋に書ける関数は、emet のソースで書く。ホストが要る操作（設定、命令の呼び出し、位置、注、diagnostic、ファイル）は、P1 で登録するホストモジュールのエフェクトにする。
- Golem は、emet に渡す利用者の `.emet` の一つずつについて、P7 の取り込みの一覧で、`golem::` で始まるモジュールを取り込んでいるかを調べる。取り込みの閉包のファイルも、一つずつ別に調べる。取り込みは推移しないので、ファイルごとに決める。
  - どれも取り込んでいないときは、prelude の行をファイルの末尾に足してから emet に渡す。足す行は、`import golem::types::*` と、関数の六つのモジュールを修飾して取り込む行である。末尾に足すので、利用者の行の番号は変わらない。
  - 利用者のソースが LF で終わらないときは、LF を一つ足してから行を足す。最終行の `--` のコメントや閉じていない文字列が、足した行を飲まないようにするためである。
  - 一つでも取り込んでいるときは、何も足さない。利用者が自分で書いた取り込みだけが有効になる。
  - `import golem::prelude ()` は、`golem::` で始まる取り込みの一つとして扱う。prelude を外すには、この行を書く。`golem::prelude` は、このための空のモジュールとして同梱する。emet の空の取り込みは、そのモジュールを検査するだけで名前を取り込まない（[tett23/emet ADR 0028](https://github.com/tett23/emet/blob/b9149dc98cbc9089d61926e72de8b57df2bd574f/docs/adr/0028-empty-import-syntax-and-semantics.md)）。
- 足した行に emet が diagnostic を出したときは、その位置を、利用者のファイルの末尾の空の範囲に写す。利用者の型の名前が `golem::types` の型の名前と重なったときの diagnostic（P4 の glob の取り込みの diagnostic）も、この形で出る。

### 呼び出し

- `loadEntry` は、受け取ったファイルを entry にした `emet.toml` を合成して読み込む。渡すのは、そのファイルの取り込みの閉包と prelude のパッケージだけである。
- `allowed_effects` は、Golem が P1 で登録したホストモジュールのエフェクトだけにする。emet の組み込みのエフェクト（`File`、`Env`、`Process`、`Time`、`Net`、`Clock` など）は許さない。利用者の関数が読めるものを Golem のホストの操作に限り、同じ入力から同じ出力を出すためである。
- `callEntry` は、戻り値の `$data` を、P3 で分かる定義元が `golem::types` のときだけ Golem の IR に戻す。ほかの定義元の `$data` は、IR に戻せない値として誤りを返す。
- 評価の乱数のシードは、emet の既定の 1 に固定する。
- 一つの読み込みを、複数のスレッドから同時には呼ばない。

### diagnostic のコードの形

- emet の diagnostic は、コードの頭に `emet/` を付けて出す（例：`emet/E02102`）。Golem の E のコードと区別するためである。`golem explain emet/E02102` は、P6 で emet から説明を引く。
- 今の golem-emet が出す E のコードは、emet に替わった後も番号を使い回さない。どのコードをいつ廃止にするかは、続きの ADR で決める。この ADR の範囲では、今の golem-emet が評価を続けるので、廃止にするコードは無い。

### この ADR の範囲と、包む層の置き場所

- この ADR が実装するのは、emet のビルドと静的な結びつけ、C の入り口を包む層、prelude、prelude の行を足す処理、diagnostic のコードの形、`allowed_effects` の制限までである。
- この段では、`.gm` から呼ぶ関数は、まだ今の golem-emet が評価する。包む層と prelude は、続きの ADR の実装で製品の経路に入る。
- そのため、`Golem.Emet.Embed` の五つの名前は、この ADR が公開を決める名前として `scripts/ci/test-only-code-allow.tsv` に書く（[root ADR 0502](0502-allow-the-public-names-that-adrs-decide.md)）。製品の経路に入った名前は、その実装で一覧から消す。
- 包む層と、同梱する prelude のソースと、C の中継は、テストのための別の実装ではない（[root ADR 0495](0495-no-src-code-only-for-tests.md)）。続きの ADR の実装で製品の経路になる実装を、先に置くものである。

### 続きの ADR で決めること

次のことは、P2 と P7 の形が決まってから、続きの ADR で決める。

- 今の Golem の Emet の機能の棚卸し。`docs/golem-emet/specifications.md` の節ごとに、emet の何に替わるか、Golem の層に残るか、やめるかを決める。宣言の種類（`fn`、`inline`、`block`、`filter`、`book`）、キーワード引数と既定値、可変長引数、要求（`file`、`setting`、`command`）、手数と深さと値の大きさの上限、同梱の命令（Host.emet と Commands.emet）を含む。
- Golem の層が出す E のコードと、廃止するコードの表と、廃止にする時点。`emet/` のコードの、LSP の `codeDescription` と `silence-notices` での扱いと、プラグインのコードの形 `<名前>/<列>` と重ならないための決まり（プラグインの名前 `emet` の予約など）も含む。
- `golem fmt`、`golem lint`、`golem check`、`golem repl emet`、LSP、エディタの文法（[root ADR 0170](0170-emet-editor-support.md) と [root ADR 0171](0171-neovim-setup-from-github-and-emet-lsp.md)）の `.emet` の扱い。
- `golem migrate` に足す規則。対象の `.emet` の集め方、古い書き方を読む方法、書き換える形、書き換えられない形の diagnostic を含む。[root ADR 0657](0657-migrate-notation-with-named-rules.md) は対象を `.gm` に限っているので、それを広げる。
- 今の golem-emet と emet で組んだ本の PDF を比べる方法と、golem-emet の Haskell の実装を消す時期。
- マニュアルの本を組む時間の予算。
- 変える文書（`docs/specifications.md`、`docs/golem-emet/`、README、ロードマップ、マニュアル）の範囲。
- 置き換える ADR の一覧。

### 順序

1. P1 から P9 が emet に入るのを待つ。
2. ネイティブと `wasm32-wasip1` のそれぞれで、emet の staticlib を golem に静的に結び、P1 のホストモジュールの呼び戻し（C から Haskell の関数を呼ぶこと）を一つ通す試作を作る。GHC の wasm で呼び戻しが動かないときは、この ADR の wasm の扱いを新しい ADR で決め直す。
3. この ADR の範囲を実装する。
4. 続きの ADR を書き、採択し、実装する。

### [root ADR 0658](0658-golem-prelude-for-emet.md) の草案

未コミットの草案 [root ADR 0658](0658-golem-prelude-for-emet.md)（`.worktrees/adr-emet-prelude`）は、今の Golem の Emet に prelude を足す案だった。
この ADR は、同じ考えを emet の書き方で決め直す。
一方で、[tett23/emet ADR 0028](https://github.com/tett23/emet/blob/b9149dc98cbc9089d61926e72de8b57df2bd574f/docs/adr/0028-empty-import-syntax-and-semantics.md) は、[root ADR 0658](0658-golem-prelude-for-emet.md) を根拠に引いている。
そのため、0658 の草案は `proposed` でコミットし、次のコミットで `discarded` にして、理由を `docs/specifications.md` に書く。

### 置き換える ADR

この ADR は、ほかの ADR を置き換えない。
この ADR の範囲では、利用者の `.emet` は今の golem-emet が読み、[root ADR 0616](0616-import-the-golem-library-of-emet-explicitly.md) の取り込みの決まりはそのまま適用されるためである。
0616 を含む置き換えは、評価を emet に替える続きの ADR で記録する。

## 実装しないこと

- emet の言語そのものの変更。足りないものは前提として emet の側に求める。
- 標準ライブラリの関数の実装（P5）。
- emet の diagnostic のメッセージの翻訳。
- 古い書き方の `.emet` を、書き換えずに読む互換の層。
- emet の WebAssembly やネイティブのコンパイル（`emet_compile_cbor`）の利用。
- `.gm` から呼ぶ関数の評価を emet に替えること。続きの ADR で行う。

## 不変条件

- I1：`golem::` で始まる取り込みを書かない利用者のファイルでは、`golem::types` のすべての型と、関数の六つのモジュールが見える。
- I2：`golem::` で始まる取り込みを一つでも書いた利用者のファイルでは、prelude の名前は、そのファイルが自分で取り込んだものだけが見える。
- I3：利用者のソースに原因がある diagnostic の位置（ファイル、行、列）は、prelude の行を足しても変わらない。
- I4：足した行に出た diagnostic の位置は、利用者のファイルの末尾の空の範囲である。
- I5：同じ入力からは、同じ値と同じ diagnostics の列が出る。
- I6：利用者が `golem::types` の型と同じ名前の型を定義して返すと、`callEntry` は IR に戻せない値として誤りを返す。
- I7：`golem::<m>` の純粋な関数 `f` と、今の golem-emet の `Golem.<M>` の `f`（`<m>` は `<M>` の小文字）を対にし、同じ引数で呼ぶと、`callEntry` が IR に戻した値と、今の golem-emet の値が等しい。
- I8：emet の diagnostic のコードは `emet/` で始まり、Golem の E のコードと同じ文字列にならない。
- I9：emet の組み込みのエフェクトを使う利用者の関数は、使わない枝に書いたものでも、`loadEntry` の時点で拒まれる。

| 入力 | 期待 | 不変条件 |
| --- | --- | --- |
| 空の `.emet` | prelude が見え、diagnostic は無い | I1 |
| `import golem::prelude ()` だけの `.emet` | prelude の名前は見えない | I2 |
| `import golem::prelude ()` と `import golem::inline` | `inline` の関数だけ見える | I2 |
| `import golem::inline::{text}` だけの `.emet` | `text` だけ見え、ほかの prelude の名前は見えない | I2 |
| prelude を外したファイルが、外していないファイルを取り込む | 取り込まれた側では prelude が見え、取り込んだ側では見えない | I1, I2 |
| 1 行目に型の誤りがある `.emet` | diagnostic は 1 行目 | I3 |
| 最終行に型の誤りがある `.emet` | diagnostic は最終行 | I3 |
| 最終行が改行なしの `--` のコメントで終わる `.emet` | prelude が見え、diagnostic は無い | I1, I3 |
| 閉じていない文字列で終わる `.emet` | 文字列の diagnostic は利用者のファイルの中に出る | I3 |
| prelude が足されるファイルで、`data Inline = …` を定義する | diagnostic が一つ出て、位置はファイルの末尾の空の範囲 | I4 |
| `import golem::prelude ()` を書いたファイルで、`data Inline = …` を定義して返す | IR に戻せない値として誤り | I6 |
| 同じ関数を同じ引数で二度呼ぶ | 同じ値 | I5 |
| `golem::inline` の純粋な関数と、golem-emet の同じ関数 | 同じ値 | I7 |
| emet の型の誤り | コードが `emet/E` で始まる | I8 |
| `Time` や `Net` を使う `.emet` | `loadEntry` が拒む | I9 |
| 使わない枝で `Time` を使う `.emet` | `loadEntry` が拒む | I9 |

## 受けいれ条件

- A1：不変条件 I1 から I9 を確かめるテストが通る。
- A2：CI が、ネイティブと `wasm32-wasip1` の両方で、固定したコミットから emet をビルドする。キャッシュに当たったときは、emet のビルドを省く。
- A3：`Golem.Emet.Embed` の五つの名前が `scripts/ci/test-only-code-allow.tsv` にあり、`scripts/ci/test-only-code.sh` が通る。

## テスト設計

- I1、I2：prelude のモジュールごとに名前が見えるかを、`golem::` の取り込みの有無と形（修飾、glob、名前の並び、空）の組み合わせで網羅して確かめる。取り込みの閉包の二つのファイルで、片方だけが prelude を外す組み合わせも確かめる。
- I3、I4：誤りの位置を、ファイルの先頭、途中、最終行、最終行に改行が無い場合、`--` のコメントで終わる場合、閉じていない文字列で終わる場合で確かめる。
- I5：同じ読み込みと呼び出しを繰り返し、値と diagnostics の列を比べる。
- I6：小さな作例で、`callEntry` が誤りを返すことを確かめる。
- I7：対にした関数ごとに、境界の入力（空のリスト、空の文字列、一つ、二つ）で、`callEntry` が IR に戻した値と今の golem-emet の値を比べる。
- I8：emet の diagnostic を出す作例で、コードの形を確かめる。
- I9：組み込みのエフェクトごとに、それを使う小さな作例と、使わない枝で使う作例で確かめる。

## トレードオフ

- emet と mimoid のビルドの時間が、Golem のビルドと CI に足される。Rust のツールチェーンは、sofel のためにすでに要る。そのかわりに、言語の仕様と実装が一つになり、emet の検査器、型、LSP の改善がそのまま Golem に届く。
- emet の diagnostic のメッセージは英語で、Golem のマニュアルの日本語と合わない。翻訳は、この ADR では扱わない。
- 利用者の `.emet` は書き換えが要る。
- 前提の P1 から P9 がそろうまで、実装を始められない。
- 利用者が prelude のモジュールを一つでも取り込むと、ほかの prelude の自動の取り込みも止まる。取り込みの形ごとに足す行を変える形は、emet が同じモジュールを二つの形で取り込むことを拒むので選ばなかった。
- 文字列としてつなぐ形の prelude は、diagnostic の行がずれ、型の重複も起きるので選ばなかった。
- C の入り口を使わず、Rust の層を Golem の中に書く形は、Golem の中に Rust のコードを持つことになるので選ばなかった。

## 参考文献

- [tett23/emet](https://github.com/tett23/emet)（[b9149dc98cbc9089d61926e72de8b57df2bd574f](https://github.com/tett23/emet/tree/b9149dc98cbc9089d61926e72de8b57df2bd574f)）
- [tett23/emet ADR 0001](https://github.com/tett23/emet/blob/b9149dc98cbc9089d61926e72de8b57df2bd574f/docs/adr/0001-language-core-syntax-and-evaluation.md)
- [tett23/emet ADR 0024](https://github.com/tett23/emet/blob/b9149dc98cbc9089d61926e72de8b57df2bd574f/docs/adr/0024-embeddable-library-api-vfs-and-golem-c-abi.md)
- [tett23/emet ADR 0028](https://github.com/tett23/emet/blob/b9149dc98cbc9089d61926e72de8b57df2bd574f/docs/adr/0028-empty-import-syntax-and-semantics.md)
