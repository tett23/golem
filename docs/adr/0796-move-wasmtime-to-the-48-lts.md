# ADR 0796: wasmtime を LTS の 48.0.12 に移す

Status: accepted-pending

## 文脈

Golem が固定する wasmtime 50.0.1 は、公開済みの 30 件のアドバイザリの範囲に入っている。
そのうち 3 件は、Golem がプラグインを動かすときの設定に当たる。
プラグインのホストは、import の禁止、fuel、メモリの上限で信頼できない wasm を閉じ込めるので（[ADR 0035](0035-security-hardening.md)）、この 3 件はその前提を崩しうる。

版を上げるときは ADR を書く（[CONTRIBUTING.md](../../CONTRIBUTING.md)）。
この ADR は、移る先の版、同時に変えるもの（取得の SHA-256、ライセンスの文書、版の表記、テスト）、48 系の修正版に上げるときの手順を決める。

## 調査した事項

調査は 2026-12-24 に、`main` の 9654ef2c1 に対して行った。

### 固定した版に当たるアドバイザリ

`sh scripts/wasmtime-advisories.sh` は 30 件を出力し、終了コード 1 で終わった。
重大度の内訳は、critical が 2 件、high が 4 件、medium が 11 件、low が 13 件である。

届くかどうかは、プラグインのホストの設定で決まる。
ホストは [golem_plugin.c](https://github.com/tett23/golem/blob/9654ef2c1df8c3e8f3c36bddbc7f0c46599a4605/modules/golem-plugin/cbits/golem_plugin.c#L56-L65) で、次のように wasmtime を使う。

- コンパイラーを指定しないので、既定の Cranelift を使う。Winch は使わない。
- fuel を有効にし、threads、共有メモリ、relaxed SIMD を無効にする。
- import を一つも渡さずに、インスタンスを作る（同 L177）。ホスト関数がないので、wasm からホストへの呼び出しも、ホストからの再入もない。
- コアの wasm の API だけを使う。component model、WASI、wasi-http、async、call hook、GC の参照を扱う API は呼ばない。
- GC、memory64 などの提案は指定しないので、wasmtime の既定のままである。

ホストは、プラグインの宣言を読む前にコンパイルする（[Plugin.hs](https://github.com/tett23/golem/blob/9654ef2c1df8c3e8f3c36bddbc7f0c46599a4605/modules/golem-plugin/src/Golem/Plugin.hs#L268-L270)）。
したがって、コンパイラーの欠陥には、プロジェクトがプラグインを宣言しているだけで届く。

### critical と high の 6 件

| アドバイザリ | 重大度 | 内容 | 判定 | 根拠 |
| --- | --- | --- | --- | --- |
| GHSA-wpp4-fx5c-2pjv | critical | Cranelift の分岐先の計算が 2 GiB 付近であふれ、別の機械語に飛ぶ | 届く（実現性は未確認） | Cranelift を使う。機械語の大きさを制限していない |
| GHSA-grwg-pjfq-cww7 | critical | 2^24 を超える spill slot の番号が重なり、値を取り違える | 届く（実現性は未確認） | Cranelift を使う。関数の大きさを制限していない |
| GHSA-pv4f-cfmc-gph7 | high | ループの外に移した計算が fuel に数えられない | 届く（再現した） | Cranelift と fuel を使う（L58） |
| GHSA-2w65-gj86-pqc2 | high | `memory.copy` と `memory.fill` の境界の検査に Spectre の対策がない | 届かない | 成立には高精度の時計が要る。import も threads もないので、プラグインは時刻を得られない |
| GHSA-pjcp-54pf-p75p | high | Winch の `table.copy` などがスタックを壊す | 届かない | Winch を使わない |
| GHSA-f2pq-268w-886c | high | Windows で WASI のファイルの隔離を抜ける | 届かない | WASI を渡さない |

critical の 2 件は、当たる設定であることだけを確かめた。
巨大な機械語や関数を作る wasm が、コンパイル中のメモリや wasmtime 自身の上限に先に当たるかは確かめていない。

### fuel の上限を抜ける再現

GHSA-pv4f-cfmc-gph7 は、Golem のホストのコードで再現した。
再現には、`golem_plugin.c` と各版の `libwasmtime.a`（aarch64-macos）をリンクした小さなプログラムを使った。
wasm は、一度も実行されない分岐の中に、ループの中で変わらない `f64.sqrt` と `f64.add` の組を k 個置いたものである。
この分岐を 20 万回のループの中に置き、fuel の上限を既定の 10^9 にして `golem_invoke` を呼んだ。

| k | wasm の大きさ | 使った fuel | 50.0.1 の CPU 時間 | 48.0.12 | 52.0.1 |
| --- | --- | --- | --- | --- | --- |
| 0 | 201 バイト | 4,400,008 | 0.003 秒 | 0.003 秒 | 0.002 秒 |
| 200 | 2,403 バイト | 4,400,008 | 0.725 秒 | 0.003 秒 | 0.003 秒 |
| 2000 | 22,205 バイト | 4,400,008 | 7.650 秒 | 0.003 秒 | 0.003 秒 |

50.0.1 では、使った fuel が同じでも CPU 時間が k に比例して伸びる。
したがって、50.0.1 の fuel は、信頼できないプラグインの実行時間を抑えない。
48.0.12 と 52.0.1 は、fuel が有効なときにこの最適化を止めるので、CPU 時間が伸びない。

### medium と low の 24 件

24 件はどれも、プラグインのホストには届かないと判定した。
判定は、アドバイザリの本文が挙げる条件と、ホストの設定の照合による。

| 成立の条件 | アドバイザリ | 届かない根拠 |
| --- | --- | --- |
| WASI、wasi-http | GHSA-w2v8-7333-jx5p、GHSA-f8mm-ggr3-89wh、GHSA-5m8g-xhq4-4h93、GHSA-gwgc-gc57-mv5f、GHSA-hp5q-cm98-8mcj | 使わない |
| component model | GHSA-m52w-cccm-qw7c、GHSA-ww46-ggg6-p7m4、GHSA-6gh3-x826-qmwh、GHSA-5gh2-8r5m-vwxm、GHSA-f3r3-8j58-f227、GHSA-2r66-xccj-ch65、GHSA-fc7q-w4mv-833p、GHSA-68w3-gjjh-vrrc、GHSA-xrvr-8678-5wp8 | 使わない |
| ホスト関数、async、call hook | GHSA-gcf4-4grr-pjg8、GHSA-43j2-gcp4-m22g、GHSA-2fwf-9c8x-wc25、GHSA-3w86-2w25-m799、GHSA-6f38-8qp3-g7gf、GHSA-hj27-mpw9-ff4c | import を渡さず、async も hook も使わない |
| ホストによる GC の参照の変換 | GHSA-5465-gf7f-ghgp | その API を呼ばない |
| GC のヒープの予約の変更 | GHSA-wvgq-g5hf-6gm6 | 予約もメモリの移動も設定しない |
| `threads` か `gc` を外したビルド | GHSA-2674-w29h-wqvj、GHSA-rc4p-x33f-vpr2 | 配布物の `conf.h` は両方を定義している |

### もう一つのホスト

`scripts/wasm/run-wasmtime.c` は WASI を使うが、信頼できない wasm を動かさない。
このホストは、`browser.yml` がリポジトリ自身の `golem.wasm` を確かめるためのものである（[ADR 0238](0238-build-golem-wasm-with-the-standard-exception-handling-and-run-it-under-wasmtime.md)）。

### 公開済みの配布物

公開済みの Golem の四つのリリースには、50.0.1 とリンクしたものはない。
タグの `scripts/fetch-wasmtime.sh` の版は、v0.1.0-rc1 から rc3 が 49.0.2、rc4 が 49.0.5 である。

しかし、四つのリリースのどれも、届く 3 件の範囲に入る。
3 件の範囲は、どれも `>= 49.0.0, < 50.0.4` を含む。
49 系での再現は確かめていない。

Aleph は Golem の実行ファイルを同梱するので、同じ影響を受ける。
Aleph の `tools.versions` は、v1.0.0-rc1 で Golem v0.1.0-rc3 を、rc2 から rc7 で v0.1.0-rc4 を指す。
`main` からビルドした Golem は 50.0.1 とリンクする。

### 選べる版

候補の三つの版は、30 件のどれにも当たらない。
確かめには、50.0.1 のクレートの一覧の版だけを置き換えた仮の `MANIFEST.tsv` と、同じ日のアドバイザリの一覧（118 件）を使った。
`wasmtime-advisories.sh` は、三つの版のどれでも終了コード 0 で終わった。

| 版 | 公開 | サポートの終わり（上流の規則から計算） | 次にメジャー版を選び直す時期 |
| --- | --- | --- | --- |
| 48.0.12（LTS） | 2026-12-17 | 2028-08-20 ごろ | 2028-08 まで |
| 50.0.5 | 2026-12-17 | 2026-12-20 ごろ（過ぎた） | 今 |
| 52.0.1 | 2026-12-22 | 2027-02-20 ごろ | 2 か月ごと |

上流の規則は、[stability-release.md](https://github.com/bytecodealliance/wasmtime/blob/v52.0.1/docs/stability-release.md) にある。
LTS について「LTS releases are supported for 24 months」、ほかの版について「Normal releases are supported for 2 months」と定める。
48.0.0 の公開は 2026-08-20 である。

LTS に戻るのは、セキュリティの修正と、既定で有効な振る舞いの重大な誤りの修正である。
原文は「Patch releases of Wasmtime will only be issued for security and critical correctness issues for on-by-default behavior in supported releases」と述べる。
セキュリティの修正の移植は保証し（「guarantees backports」）、ほかの修正は有志による。
修正版は「guaranteed to maintain API and behavior backwards-compatibility」とされる。

### 48.0.12 に入った修正

届く 3 件の修正は、48 系に移植されている。
3 件とも、範囲は `>= 37.0.0, < 48.0.11` を含み、直した版の欄は 48.0.11 である。
48.0.11 のリリースノートは、3 件の番号を「Fixed」に挙げる。
移植のコミットは [3b00a3c405](https://github.com/bytecodealliance/wasmtime/commit/3b00a3c405) である。
このコミットは、fuel が有効なときに最適化を止める変更と、回帰テスト `tests/disas/fuel-licm.wat` を含む。
分岐先と spill slot の修正は、同じコミットの `machinst/buffer.rs`、`machinst/abi.rs`、各 `isa/*/inst/mod.rs` の変更に当たると読める。
この二つは、再現して確かめてはいない。
残る 27 件のうち 26 件も、48.0.9 から 48.0.12 のリリースノートに修正として載っている。
GHSA-2r66-xccj-ch65 だけは載っていないが、範囲が `>= 50.0.0, < 50.0.4` なので、48 系は対象ではない。

### 50.0.1 から 48.0.12 に移したときの差

Golem が使う C API は変わらない。
`wasm.h`、`wasi.h`、`instance.h`、`module.h`、`memory.h`、`error.h`、`extern.h`、`func.h`、`val.h`、`linker.h`、`conf.h` は同じ内容だった。
`config.h` と `trap.h` の差は、Golem が使わない関数とコードが 48 系にないことだけである。
`store.h` の差は、Golem が使わないコールバックの引数の `const` だけである。
`golem_plugin.c` と `run-wasmtime.c` は、どちらも 48.0.12 のヘッダーで `-Wall -Wextra` の警告なしに構文検査を通った。

既定で有効な提案のうち、失うのは wide-arithmetic だけである。
14 の提案の小さなモジュールを、プラグインのホストで読み込んで比べた。
memory64、table64、GC、例外処理、multi-memory、tail call、extended const、function references、SIMD は、48.0.12、50.0.1、52.0.1 のどれでも読み込めた。
wide-arithmetic は [49.0.0](https://github.com/bytecodealliance/wasmtime/releases/tag/v49.0.0) から既定で有効になったので、48.0.12 は拒む。
threads、relaxed SIMD、custom page sizes、stack switching は、どの版も拒む。

`golem.wasm` は 48.0.12 でも動く。
標準の例外処理で組んだ CI の `golem.wasm`（`browser.yml` の実行 51565070875 の成果物）を、`run-wasmtime.c` でコンパイルして動かした。
kanikosen の PDF と diagnostics の SHA-256 は、同じ成果物にあるネイティブの一覧と一致した。
ほかの入力は確かめていない。

リポジトリのプラグインも、結果を変えずに動く。
`extensions/` の九つは、どれも 48.0.12 で読み込みと `golem_describe` に成功した。
bar-chart、glossary、kansuji、auto-tcy の `golem_invoke` は、三つの版で同じバイト列を返した。
golem-plugin のテストは、期待する値を変えずに通る。
テストを 48.0.12、50.0.1、52.0.1 のそれぞれとリンクすると、どれも 172 件すべてが通った。

使った fuel は、48.0.12 のほうがわずかに少ない。
`golem_describe` では 1 少ない。
`golem_invoke` での差の最大は、auto-tcy の 1,231,517,998 に対する 1,489（0.0002% 未満）だった。
[ADR 0124](0124-filter-fuel-by-document-size.md) の上限を選び直す差ではない。

### 49 と 50 に上げた理由

49 以降の機能を必要とした記録はない。
49.0.5 への変更は、脆弱性の修正のためである（[ADR 0156](0156-wasmtime-49-0-5.md)）。
50.0.1 への変更（プルリクエスト 857）は、固定した道具をすべて最新の安定版にそろえる作業の一部だった。
[ADR 0156](0156-wasmtime-49-0-5.md) が LTS に下げなかった理由は、fuel の値と C API の動きを確かめ直す手間であり、上の調査がそれに当たる。

### 速さと大きさ

50.0.1 と 48.0.12 で、プラグインの速さの差は 3% 以内だった。
三つの版を交互に 15 回ずつ動かし、CPU 時間の中央値を比べた。
計測の間、マシンにはほかの処理があり、load average は 100 から 156 だった。

| 計測 | 50.0.1 | 48.0.12 | 52.0.1 |
| --- | --- | --- | --- |
| glossary の読み込み | 0.252 秒 | 0.246 秒 | 0.249 秒 |
| glossary の `golem_invoke`（4000 語） | 0.0749 秒 | 0.0747 秒 | 0.0650 秒 |
| auto-tcy の `golem_invoke`（600 段落） | 0.211 秒 | 0.217 秒 | 0.212 秒 |

52.0.1 は glossary の `golem_invoke` で 13% 速いが、差は 0.01 秒である。

aarch64-macos の `libwasmtime.a` は、39,316,568 バイトから 41,489,576 バイトに増える（5.5%）。

### ライセンスの文書

配布物の rustc は、50.0.1 が 1.99.0、48.0.12 が 1.97.0、52.0.1 が 1.100.1 である。
rustc 1.97.0 の LLVM は 22.1.6 で、`compiler-rt/LICENSE.TXT` の blob は今と同じ `5a79a1b9d5cb0af9a779751f07033e44ca3b14d8` だった。

### 配布物の SHA-256

次の値は、配布物を取得して `shasum -a 256` で計算したもので、GitHub の API が返す `digest` と一致した。
`tar.xz` の五つの `libwasmtime.a` は、どれも rustc 1.97.0 で作られている。

| 配布物（`wasmtime-v48.0.12-` に続く名前） | SHA-256 |
| --- | --- |
| `aarch64-macos-c-api.tar.xz` | `68d78134443917d4b57c32c5c899f48a78d0c0916c82f12e448ee52ada45876d` |
| `x86_64-linux-c-api.tar.xz` | `90dc896b79480ac4725cad43cb2a3b9173eaf7501e3bdae919dc1c285723455c` |
| `aarch64-linux-c-api.tar.xz` | `2c2407ed739838156898a7b07f66ff79785a50ecf05340e942b3ea5f29057423` |
| `x86_64-musl-c-api.tar.xz` | `e5582b14fa50da122321c42cb3d51c6d2d321ccd49e04aa184fa70de51d129d1` |
| `aarch64-musl-c-api.tar.xz` | `cd028a58b77486ee628033aa02be77965f7e91b3105eb089db22afcefa3938d8` |
| `x86_64-windows-c-api.zip` | `80895ddec6efef0d59efb3ea0cb5faac0d726d3c48f7e7fe800d0820bfbbfbdd` |

タグ `v48.0.12` のコミットは `41bebab129cd4beef397c702738ac0685c6b63d1` である。

## 実装すること

### 版と取得

wasmtime を 48.0.12 に移す。

- `scripts/fetch-wasmtime.sh` の `VERSION` を `48.0.12` にし、五つの SHA-256 を上の表の値にする。
- `scripts/windows/fetch-deps.ps1` の `$WasmtimeSha` の行を、48.0.12 の版と SHA-256 に替える。
- SHA-256 は、実装者が配布物から計算し直し、この ADR の値と一致することを確かめてから書く。
- ホストの設定（`new_engine`）は変えない。

### ライセンスの文書

[ADR 0007](0007-third-party-licenses.md) の手順で `licenses/wasmtime-v48.0.12/` を作り、`licenses/wasmtime-v50.0.1/` を消す。

- `scripts/wasmtime-licenses.sh` の `VERSION`、`COMMIT`、配布物の SHA-256 をこの ADR の値にし、`RUSTC_VERSION` を `1.97.0` にする。
- `COMPILER_RT_LICENSE_SHA256` は変えず、LLVM の版の注釈を 22.1.6 に直す。
- `c-objects.tsv` の構成要素の列は、今の行を引き継ぎ、新しい行を手で埋める。

### 版の表記

次の箇所の 50.0.1 を 48.0.12 にする。

- `README.md`、`docs/specifications.md`、`scripts/wasm/README`
- `manual-dev/part1/05-plugins.gm`、`manual-dev/part2/07-modules.gm`、`manual-dev/part2/08-build-test.gm`
- `modules/golem-plugin/golem-plugin.cabal`、`modules/golem-plugin/src/Golem/Plugin.hs`、`scripts/fetch-wasmtime.sh`、`scripts/wasm/run-wasmtime.c` の注釈
- `scripts/release/test.sh` の `check-wasmtime-linked.sh` のテストが期待する版

`docs/specifications.md` と `run-wasmtime.c` にある「memory64 が既定で有効である」の記述は、48.0.12 でも成り立つので、版だけを書き換える。

### 修正版への更新

48 系の修正版（48.0.x）に上げるときは、ADR を書かない。
修正版は API と振る舞いの互換を保証され、変えるものは版の表記、SHA-256、ライセンスの文書に限られるからである。

- `CONTRIBUTING.md` の「バージョンを上げるときは、ADR を書く」に、wasmtime の LTS の系列の中の修正版は除くと書き足す。
- [golem-plugin ADR 0001](../golem-plugin/adr/0001-wasm-host-and-abi.md) の「版を上げるときは ADR を作成する」も同じく変える。本文は書き換えず、ステータスの行にこの変更を記録する。
- 修正版への更新でも、SHA-256 の計算、ライセンスの文書の作り直し、`wasmtime-advisories.sh` の出力の貼り付けを省かない。
- A1 から A4 のどれかを満たさないとき、またはホストのコード、設定、テストの期待する値を変えるときは、ADR を書く。
- 48 系から別の系列に移るときは、ADR を書く。48 系のサポートが終わる 2028-08-20 ごろより前に、次の LTS（60 系の見込み）への移行を決める。

### 回帰テスト

fuel の上限を抜ける wasm を、golem-plugin のテストに足す。
テストは `modules/golem-plugin/test/FuelSpec.hs` に置き、wasm は上の再現と同じ形をテストの中で作る。

## 実装しないこと

- 52.0.1 に上げること。サポートが 2027-02-20 ごろに終わるので、修正を受け続けるには 2 か月ごとにメジャー版を上げ、そのたびに ADR と互換の調査が要る。Golem が 49 以降の機能を使わない今は、その手間に見合う利点がない。
- 50.0.5 に上げること。変更は最も小さいが、50 系のサポートは終わっている。
- wide-arithmetic を設定で有効にすること。使うプラグインはリポジトリにない。必要になったときに決める。
- GC、memory64 などの使わない提案を無効にすること。攻撃の面は減るが、今動くプラグインを拒む可能性がある。必要なら別の ADR で決める。
- 公開済みのリリースの配布物を差し替えること。[ADR 0156](0156-wasmtime-49-0-5.md) と同じく、来歴の証明と合わなくなる。
- Golem と Aleph の新しいリリースの時期を決めること。
- `samples/emet-book/chapters/03-first-steps.gm`、`scripts/test.sh`、`scripts/testdata/` の 50.0.1 を変えること。著者の環境の記録、過去の一覧、偽の入力であり、固定した版ではない。

## 不変条件

- I1: 一度も実行されない分岐に置いた計算の量を変えても、同じ回数のループを回すプラグインの呼び出しは、使った fuel が等しく、CPU 時間が 1 秒を超えない。

1 秒は、直った版の 0.003 秒と 50.0.1 の 7.650 秒のあいだに、混んだマシンでの揺れを見込んで置いた値である。

| 入力 | 期待 | 不変条件 |
| --- | --- | --- |
| 分岐の中の計算が 0 個、ループが 20 万回 | fuel は 4,400,008、CPU 時間は 1 秒以下 | I1 |
| 分岐の中の計算が 1 個、ループが 20 万回 | 0 個のときと同じ fuel、CPU 時間は 1 秒以下 | I1 |
| 分岐の中の計算が 2000 個、ループが 20 万回 | 0 個のときと同じ fuel、CPU 時間は 1 秒以下 | I1 |

## 受けいれ条件

- A1: `sh scripts/wasmtime-advisories.sh` が、作り直した `MANIFEST.tsv` に対して終了コード 0 で終わる。
- A2: `cabal build` の後の `golem` に対して、`scripts/check-wasmtime-linked.sh` が終了コード 0 で終わる。
- A3: golem-plugin のテストが、期待する値を変えずにすべて通る。
- A4: `scripts/ci/test.sh` が通り、`browser.yml` を手で起動した実行で `run-wasmtime.c` の手順が通る。
- A5: `CONTRIBUTING.md` が、LTS の修正版への更新に ADR が要らないことと、その条件を述べている。

## テスト設計

- I1 のテストは、`ADR 0796 I1: …` の名前で `FuelSpec.hs` に置く。CPU 時間は `getCPUTime` の差で計る。この値はプロセス全体の時間なので、ほかのテストと同時に走らせない。先に 50.0.1 で動かし、2000 個の場合が失敗することを確かめる。
- A1 は手元で実行し、出力と終了コードをプルリクエストの説明に貼る。その後は `advisories.yml` が毎日確かめる。
- A2 と A3 は `ci.yml` で確かめる。
- A4 の `browser.yml` はプルリクエストでは走らないので、マージの前にブランチで起動する。
- A5 は、精読で確かめる。

## トレードオフ

- 48 系には新しい機能と速さの改善が入らない。その代わり、2028-08 ごろまで、互換を保った修正版への更新だけで済む。
- wide-arithmetic を使う第三者のプラグインがあれば、読み込めなくなる。リポジトリの外のプラグインは調べていない。
- 次の LTS に移るときは、12 のメジャー版の差を一度に調べる。

## 参考文献

- Bytecode Alliance, wasmtime Security Advisories, https://github.com/bytecodealliance/wasmtime/security/advisories
- Bytecode Alliance, GHSA-pv4f-cfmc-gph7, https://github.com/bytecodealliance/wasmtime/security/advisories/GHSA-pv4f-cfmc-gph7
- Bytecode Alliance, wasmtime 48.0.11, https://github.com/bytecodealliance/wasmtime/releases/tag/v48.0.11
- Bytecode Alliance, Release Process, https://github.com/bytecodealliance/wasmtime/blob/v52.0.1/docs/stability-release.md
