# ADR 0814: 成果物を作る脚を `build-outputs` に分け、成果物を待つだけのジョブを無くす

Status: accepted-pending

## 文脈

プルリクエストの CI では、四つのジョブが、実行機の枠を使ったまま成果物を待っている。
`visual`、`verapdf`、`editors-lsp`、`wasm` は `build` と同時に始まり、`build (ubuntu-24.04, outputs)` が成果物を上げるまで GitHub の API に問い合わせる（[root ADR 0099](0099-visual-job-waits-only-for-visual-pdfs.md)、[root ADR 0244](0244-take-verapdf-off-the-critical-path-of-ci.md)）。
枠に空きがあるとき、この形は最長の経路を縮める。
しかし枠が埋まると、待つジョブが、待たれている `outputs` の枠を奪う。

一方で、`outputs` の成果物しか使わない `parser-fmt-manuscripts` と `sample-papers` は `needs: build` を持ち、関係のないテストの脚が終わるまで始まらない。
GitHub の `needs` は、行列の一つの脚だけを指せないためである。

この ADR は、成果物を作る脚を別のジョブに分け、使う側がそれだけを `needs` に書く形にする。

## 調査した事項

次は、[2026-12-25 の調査](../research/2026-12-25-ci-speed-investigation.md) と、コミット `0e556463e` の [`ci.yml`](https://github.com/tett23/golem/blob/0e556463e3fe63d75223d5c7a9797fd79c9b7308/.github/workflows/ci.yml) で確かめた。

- 待つ手順の中央値は、`visual` 710 秒、`verapdf` 614 秒、`editors-lsp` 612 秒、`wasm` 216 秒である。
  1 回の CI の実行の合計約 12100 秒のうち、約 2480 秒を占める。
- 成功した全体の実行 63 回のうち 51 回で、最後に終わったのは `build` の全体を待つジョブだった。
- `outputs` が約 10 分以内にジョブの一覧へ現れず、[`wait-pdfs.sh`](https://github.com/tett23/golem/blob/0e556463e3fe63d75223d5c7a9797fd79c9b7308/scripts/visual/wait-pdfs.sh) が失敗した実行が 3 回あった。
- `determinism` は、x86-64 の `outputs-checks` と arm64 の `outputs` が上げる一覧だけを使う。
- `wait-pdfs.sh` と `download-artifact.sh` を呼ぶのは、`ci.yml` の上の四つのジョブだけである。
  [`github-api-read.sh`](https://github.com/tett23/golem/blob/0e556463e3fe63d75223d5c7a9797fd79c9b7308/scripts/ci/github-api-read.sh) は、`budget.yml`、`ci` ジョブ、`test-skips.sh`、`ci-critical-path.sh` も使う。
- GitHub Actions は 2025-09-18 から YAML のアンカーに対応している[^anchor]。
  文書の例はジョブ全体の別名で、`steps` だけの別名の例は無い。

### 見積もり

次の値は過去の記録からの計算で、CI では試していない。
「待ちを含む値」は、ジョブの中で成果物を待つ秒も数えた最長の経路で、`ci-critical-path.sh` が出す値と同じ数え方である。
待つ秒は実行機の混み具合で変わるので、この値は CI の中身が同じでも大きく動く。

| 値（秒） | 今の形、待ちを含む | 今の形、待ちを除く | この案 |
| --- | ---: | ---: | ---: |
| `ci-critical-path.sh`、2026-12-25 に走らせた直近 20 回の中央値 | 1407.5（643〜2598） | | |
| 同じ数え方、調査の 34 回の中央値 | 898 | | |
| 再現計算、プルリクエスト 41 回の中央値 | 989 | | 696 |
| 再現計算、41 回のうち連続する 20 回の中央値の幅 | 836.5〜1281 | | 672.5〜792.5 |
| 再現計算、`main` への push を含む 70 回の中央値（調査の表） | | 753 | 696 |

この案では待つ手順が無くなるので、待ちを含めても除いても同じ値になる。
したがって、待ちを除いた比べでの短縮は 753 秒から 696 秒の 57 秒で、残りの短縮は、混んだときに延びる待ちが無くなることによる。
再現計算の値とスクリプトの値は、両方にある 14 回で最大 95 秒違った。

順番待ちを含む全体の中央値は、1322 秒から 1059 秒になる。
これは `wasm` を今の形で残したときの、10 通りの計算の平均である。
下の `wasm-compare` を 15 秒の別のジョブと置いて 1 通りだけ計算すると、最長の経路は 696 秒のままで、全体は 1100 秒から 1034 秒になった。
この差は計算の揺れの中にある。

### 取り寄せを `actions/download-artifact` に戻せる理由

次は 2026-12-25 に確かめた。

- 使っている版の [`action.yml`](https://github.com/actions/download-artifact/blob/9000827ccba6bdab643e8b6fd33ac0654aef8333/action.yml) は、`digest-mismatch` の既定が `error` で、ダイジェストが合わなければ失敗する。
- 同じ版の [`download-artifact.ts`](https://github.com/actions/download-artifact/blob/9000827ccba6bdab643e8b6fd33ac0654aef8333/src/download-artifact.ts) は、名前で取り寄せるときに `getArtifact` を使う。
- `actions/toolkit` の `main` の [`get-artifact.ts`](https://github.com/actions/toolkit/blob/main/packages/artifact/src/internal/find/get-artifact.ts) は、同じ名前の成果物が二つ以上あれば、ID の最も新しいものを返す。
  固定した版が使う toolkit と同じかは確かめていない。

[root ADR 0442](0442-download-the-waited-artifacts-with-retries-checked-by-digest.md) が扱った競合は、上げた直後の成果物を、上げる側のジョブが動いているあいだに取り寄せることで起きた。
この案では上げる側のジョブが終わってから取り寄せるので、起きないと見込む。
これは推測である。

## 実装すること

### 実装の順

この ADR を、CI を速くする四つの ADR のうちで最初に入れる。
この ADR の後の 20 回がそろってから、[root ADR 0815](0815-share-emet-and-sofel-with-every-job-that-builds-golem.md)、[root ADR 0816](0816-skip-the-haskell-setup-when-ghc-is-cached.md)、[root ADR 0817](0817-run-the-macos-script-tests-only-for-script-changes.md) を入れる。
記録では、全体を走らせて成功したプルリクエスト 41 回が約 28 時間（2026-12-24T06:16Z から 12-25T10:06Z まで）に入っていたので、20 回は 1 日ほどでそろう見込みである。

### `build-outputs` を分ける

- `build` の行列から、x86-64 の `outputs`、`outputs-checks`、arm64 の `outputs` の三つの脚を、新しいジョブ `build-outputs` に移す。
  `needs`、`if`、`timeout-minutes` は `build` と同じにし、名前は `build-outputs (<runner>, <part>)` とする。
- 脚の中身と成果物の名前は変えない。
- `build` の手順に `steps: &build-steps` とアンカーを付け、`build-outputs` は `steps: *build-steps` で同じ手順を使う。
  `steps` だけの別名が動くことは、実装の最初に CI で確かめる。
  動かなければ手順を写し、二つのジョブの手順が等しいことを `scripts/ci/test.sh` で検査する。

### 使う側のジョブを直す

- `determinism`、`visual`、`editors-lsp`、`verapdf`、`parser-fmt-manuscripts`、`sample-papers` の `needs` を `[changes, build-outputs]` にする。
- 待つ手順を消し、取り寄せは `actions/download-artifact` で行う。
- `editors-lsp` と `verapdf` から `actions: read` を外す。
  `visual` は、失敗の報告で前の実行の画像を取るので残す。
- `timeout-minutes` を、`visual` は 75 から 40、`editors-lsp` は 75 から 40、`verapdf` は 75 から 20 に下げる。
  `visual` と `editors-lsp` は、待つ手順を除いた手順ごとの上限の和がどちらも 35 分（`visual` は失敗の報告の 10 分を含む）なので、5 分を足した。
  `verapdf` は、待った後の仕事の中央値が 35 秒なので、Nix の導入と取得が遅れる余裕を見て 20 分とした。

### `wasm` の比較を分ける

- `wasm` から、ネイティブの一覧を待ち、取り寄せ、比べる手順を外す。
- 新しいジョブ `wasm-compare` を足す。
  `needs` は `[changes, build-outputs, wasm]` とし、成果物 `golem-wasm` の `wasm-list.txt` と、成果物 `wasm-native-list` を取り寄せて、`compare.sh --check` で比べる。
- `wasm` から `actions: read` を外す。
  75 分の上限は、キャッシュの無いビルドの長さを測り直していないので変えない。

調査の文書は、`wasm` を今の形で残し、`wait-pdfs.sh` の許す回数を増やすことを勧めた。
この ADR はそれを採らない。
回数を増やすと、`native-deps` が落ちて `build-outputs` が省かれたとき、現れないジョブを長く待つおそれがあるからである。
省かれた行列のジョブが一覧にどう現れるかは確かめていない。

### 使わなくなるものを消し、名前を合わせる

- `wait-pdfs.sh`、`download-artifact.sh` と、そのテストを消す。
- [root ADR 0333](0333-wait-for-ci-artifacts-with-fewer-api-requests.md) の W1 から W6 のテストのうち、利用上限の読み方を確かめる W3、W4 と、W6 の読み取り側は、`github-api-read.sh` を直に呼ぶテストへ移す。
  残りは待ち方の検査なので消す。
- `experiments/ci-wait/` を消し、`scripts/visual/test.sh` からの呼び出しも消す。
  中身は Git の履歴に残る。
- `ci` の `needs` と `gate.sh` の `BUILD_JOBS` に、`build-outputs` と `wasm-compare` を足す。
- [`test-skips.sh`](https://github.com/tett23/golem/blob/0e556463e3fe63d75223d5c7a9797fd79c9b7308/scripts/ci/test-skips.sh#L63-L78) の、失敗した実行を除く条件（66 行）と、ログを数えるジョブの選び方（78 行）に、`build-outputs (` で始まる名前を足す。
  ビルドした実行かを見る条件（63 行）は、`build` と `build-outputs` の `if` が同じなので変えない。
- `scripts/ci/test.sh` の次の検査を、新しい形に直す。
  - `build` の行列の形と、ジョブの `needs` の一覧。
  - `actions: read` を持つジョブの一覧（`ci` と `visual` だけにする）。
  - `visual` と `verapdf` の 75 分の上限と、待つ手順の順。
  - `root ADR 0442 A1`（待つジョブの取り寄せ方。検査ごと消す）と、`root ADR 0749 I4`（待機先の名前の部分）。
- `README.md` の CI の節、`docs/specifications.md`、`manual-dev/part2/11-ci-jobs.gm` を直す。

## ステータスの行

採択したら、次の ADR のステータスの行に、この ADR を記録する。

| ADR | 種類 | 変わる部分 |
| --- | --- | --- |
| [0099](0099-visual-job-waits-only-for-visual-pdfs.md) | `replace` | `visual` の `needs`、待ち方、75 分の上限、成果物を組む脚を別のジョブにしない決定 |
| [0199](0199-pdf-typesetting-as-wasm-reactor.md) | `replace` | 「7. CI」の、`wasm` ジョブが一覧を比べること |
| [0211](0211-record-what-implementations-decided-found-by-the-review-of-2026-11-08.md) | `replace` | `wasm` ジョブの待ち方 |
| [0231](0231-run-the-lsp-and-the-editor-grammars-in-headless-neovim-and-helix.md) | `replace` | `editors-lsp` の待ち方 |
| [0244](0244-take-verapdf-off-the-critical-path-of-ci.md) | `replace` | `verapdf` の `needs` と待ち方、I1、I2、I4 |
| [0333](0333-wait-for-ci-artifacts-with-fewer-api-requests.md) | `replace` | 成果物の待ち方の全体。利用上限の読み方は `github-api-read.sh` に残る |
| [0165](0165-wait-pdfs-finds-the-job-under-a-caller-prefix.md) | `replace` | `wait-pdfs.sh` のジョブの探し方 |
| [0442](0442-download-the-waited-artifacts-with-retries-checked-by-digest.md)、[0446](0446-pick-the-newest-artifact-of-a-name-across-attempts.md) | `replace` | `download-artifact.sh` の全体と権限 |
| [0749](0749-share-emet-sofel-builds-and-rebalance-ci-legs.md) | `replace` | 「3. `outputs` 成果物の先出し」と I4 の、待機先の名前 |
| [0735](0735-budget-zero-test-skips.md) | `supplement` | skip を数えるジョブに `build-outputs` を含めること |
| [0750](0750-stabilize-enum-budget-and-audit-cache-growth.md) | `supplement` | 3 と I4 の対象のジョブに `build-outputs` を含めること |

[root ADR 0099](0099-visual-job-waits-only-for-visual-pdfs.md) が別のジョブに分けなかった理由は、golem をもう一度ビルドすることだった。
`outputs` は今は独立した脚なので、移してもビルドは増えない。
[root ADR 0244](0244-take-verapdf-off-the-critical-path-of-ci.md) の I3 のうち、`verapdf` が `build` を `needs` に持たないことは変わらない。
同じ ADR の I4 は、待つ間にネットワークから取る順を決めたもので、待ちが無くなれば要らない。

[root ADR 0333](0333-wait-for-ci-artifacts-with-fewer-api-requests.md) は、分割には公開の時刻とビルドの時間を測る必要があるとした。
公開までの時刻は調査の 63 回で測り、ビルドの時間は脚の中身を変えないので変わらないと見込む。

## 実装しないこと

- テストの脚の分け方と、検査の数を変えること。
- `outputs` の三つの脚を、使う側ごとのジョブに分けること。
- プルリクエストと同じ木の `main` の検査を省くこと（調査の案 6）。

## 不変条件

- I1: `build-outputs` の行列は上の三つの脚だけを持ち、`build` の行列はそのどれも持たない。
- I2: `build` と `build-outputs` の手順は等しい。
- I3: 同じ実行の成果物を取り寄せるジョブは、その成果物を上げるジョブを `needs` に持つ。
- I4: `ci.yml` に、ほかのジョブの成果物を問い合わせて待つ手順は無い。
- I5: `test-skips.sh` は、`build-outputs (` で始まるジョブが `failure` か `cancelled` の実行を選ばず、選んだ実行ではそのログの skip も数える。
- I6: `build-outputs` か `wasm-compare` が、失敗、中断、または文書だけの変更でないのに省かれたとき、`gate.sh` は失敗する。

| 入力 | 期待 | 不変条件 |
| --- | --- | --- |
| `outputs` の脚が `build` にも残るワークフロー | 検査が失敗 | I1 |
| `build-outputs` の手順を一つ変えたワークフロー | 検査が失敗 | I2 |
| `verapdf` の `needs` から `build-outputs` を外したワークフロー | 検査が失敗 | I3 |
| `wait-pdfs.sh` を呼ぶ手順を足したワークフロー | 検査が失敗 | I4 |
| `build=true` で `build-outputs` が `failure`、使う側が `skipped` | `gate.sh` が失敗 | I6 |
| `build=false` で両方が `skipped` | `gate.sh` が成功 | I6 |
| `build-outputs (` のジョブだけが `failure` の実行と、その前の全成功の実行 | 前の実行を数える | I5 |
| `build-outputs (` のログに `1 tests skipped:` が一つ | 1 件を足す | I5 |

## 受けいれ条件

- A1: I1 から I6 のテストが通る。
- A2: 実装のプルリクエストで、`build-outputs` と、それを `needs` に持つジョブがすべて成功する。
- A3: `release.yml` から `ci.yml` を呼ぶ形でも、成果物を取り寄せられる。
- A4: 下の「導入後に測ること」の記録がある。

A4 は結果を待たずに `accepted` にし、issue で追う（[dotfiles ADR 0166](https://github.com/tett23/dotfiles/blob/master/docs/adr/0166-accept-adrs-with-measured-conditions.md)）。

## 導入後に測ること

マージの後に成功したプルリクエストの 20 回がそろったら、`sh scripts/ci/ci-critical-path.sh` の中央値を測る。
値と経路の内訳を `docs/ci-timings/` に記録し、マージの直前の 20 回の値も並べる。
前の値は混み具合で動くので、前後の差ではなく、後の値で判定する。

| 後の 20 回の中央値 | 判断 | すること |
| --- | --- | --- |
| 850 秒以下 | 見積もりと合う | 次の ADR の実装に進む |
| 850 秒を超え、898 秒以下 | 見積もりが誤り | 変更は残し、外れた理由を同じ記録に書く |
| 898 秒を超える | 見積もりが誤りで、調査の 34 回の値より遅い | この変更を戻す ADR を書く |

850 秒は、計算した幅の上端 792.5 秒に、再現計算とスクリプトの差を考えた余裕を足して切り上げた値である。
898 秒以下で変更を残すのは、10 分で落ちる失敗が無くなる利点があるからである。

順番待ちを含む全体の時間も参考に記録する。
ほかのリポジトリの混み具合で変わるので、判定には使わない。

## テスト設計

- I1 から I6 を `scripts/ci/test.sh` に置き、名前を `root ADR 0814 I<番号>: ` で始める。
- 表の各行の誤ったワークフローは、`ci.yml` を書き換えた一時ファイルで作る。
- A3 は、次の RC のリリースの実行で確かめる。

## トレードオフ

- 枠が空いているとき、`visual` などは成果物ができてから順番に並ぶので、始まりが遅れる。
- `outputs-checks` か arm64 の `outputs` が落ちると、それを使わない `visual` なども省かれ、一度の実行でわかる失敗が減る。
- ジョブが一つ増え、`wasm` の比較は `wasm` の終わりにもう一度順番に並ぶ。

## 参考文献

- [2026-12-25 の CI の調査](../research/2026-12-25-ci-speed-investigation.md)

[^anchor]: GitHub、[Reusing workflow configurations](https://docs.github.com/en/actions/reference/workflows-and-actions/reusing-workflow-configurations#yaml-anchors-and-aliases) と [2025-09-18 の変更の告知](https://github.blog/changelog/2025-09-18-actions-yaml-anchors-and-non-public-workflow-templates/)。2026-12-25 に参照した。
