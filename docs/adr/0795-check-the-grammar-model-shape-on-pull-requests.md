# ADR 0795: 文法と証明のモデルの形の食い違いをプルリクエストの CI で止める

Status: accepted-pending

## 文脈

[root ADR 0484](0484-run-the-grammar-proof-only-at-night.md) は、15〜55 分かかる文法の証明を、プルリクエストの CI から夜間の実行に移した。
代わりに、文法の証明の入力を変えるプルリクエストでは、作業者がそのブランチで `workflow_dispatch` を一度動かし、結果を本文に書くと決めた。
入力は `modules/golem-parser/grammar/Golem.hpeg` と `experiments/parser-fmt-proof/grammar/` である。
0484 は、この手順を CI で強制しないとも決めた。

この手順は守られなかった。
`Golem.hpeg` を変えた #1795、#1798、#1800、#1805 は、どれも `workflow_dispatch` の記録を本文に持たずにマージされた。
ワークフローの実行の一覧にも、この 4 件のブランチで動かした `workflow_dispatch` は無い。
#1795 と #1798 を含む main の夜間の証明は失敗し（[実行 51458344164](https://github.com/tett23/golem/actions/runs/51458344164)、[issue 1616](https://github.com/tett23/golem/issues/1616)）、#1800 と #1805 はその失敗の後にマージされた。

指示者は、文法を変えるプルリクエストで同じ見落としが起きないよう、食い違いに気づける軽い検査をプルリクエストの CI に足せるかを尋ねた。
この ADR は、その検査を一つ足す。

用語を二つ決める。

- **形の検査**: `check-deferred.mjs` を動かし、`Golem.hpeg` の規則が、Lean のモデルを作る `generate.mjs` の期待する形と合うかを調べること。Lean は使わない。
- **証明の全体**: 証明のワークフローの `grammar` のジョブ。形の検査のほかに、Lean での証明、証明を壊す変異の検査、実物のパーサーとの照合を含む。

## 調査した事項

コードは origin/main（[9654ef2](https://github.com/tett23/golem/commit/9654ef2c1df8c3e8f3c36bddbc7f0c46599a4605)）で確かめた。
実行の時間は、2026-12-24 に `gh api repos/tett23/golem/actions/runs/<実行>/jobs` で得た開始と終了の時刻の差である。

### 夜間の失敗は、すべて形の食い違いだった

2026-11-30 から 2026-12-23 までの、証明のワークフローの 24 回の実行（夜間 23 回、`workflow_dispatch` 1 回）を調べた。
`grammar` のジョブは 17 回成功し、7 回失敗した。
失敗した 7 回は、どれも手順「Check grammar proofs, mutations and native parser examples」に入って 1 秒以内に終わった。
ログの失敗は、`generate.mjs` が取り込めない選択肢を報告したことによる `test.mjs` の表明の失敗で、Lean での証明には進んでいない（[test.mjs#L51-L60](https://github.com/tett23/golem/blob/9654ef2c1df8c3e8f3c36bddbc7f0c46599a4605/experiments/parser-fmt-proof/grammar/test.mjs#L51-L60)）。

同じ実行のコミットの文法、`generate.mjs`、`deferred-choices.txt` を取り出し、手元の Mac で形の検査を動かした。
結果は、夜間の成否とすべて一致した。

| 実行の成否 | 実行の数 | コミットの数 | 形の検査の終了コード |
| --- | ---: | ---: | --- |
| 失敗（47186063642、47458238285、49556754806、49754698293、49937892771、50168984234、51458344164） | 7 | 7 | すべて 1 |
| 成功（46458516948 から 51193974486 までの残り） | 17 | 11 | すべて 0 |

この再現には、当時の道具ではなく、今の peg-hs、`plan.json`、GHC 9.10.3 を使った。

main が合う状態から合わない状態に変わったのは 3 度で、どれも `Golem.hpeg` を変え、証明のディレクトリを変えていないプルリクエストのマージだった。
形の検査は、3 件とも、マージの直前の main で 0、マージのコミットで 1 を返した。

| 壊したマージ | 合う状態に戻したマージ | 合わなかった期間 |
| --- | --- | --- |
| #1418（2026-12-03） | #1491（2026-12-05） | 1.8 日 |
| #1570（2026-12-15） | #1719（2026-12-19） | 4.1 日 |
| #1795（2026-12-23） | まだない | 続いている |

### 時間

| 測ったもの | 値 | 根拠 |
| --- | --- | --- |
| 証明の全体のジョブ（成功した 17 回） | 3040〜7350 秒、中央値 3976 秒（51〜122 分、中央値 66 分） | 最短 47721041159、中央 46458516948、最長 51193974486 |
| そのうち道具のビルド | 175〜354 秒 | 同じ 17 回 |
| 形の検査と、続く二つの Lean の実行を合わせた手順（ubuntu-24.04） | 3〜10 秒 | 同じ 17 回の「Require the full grammar model but the deferred choices」 |
| 形の検査だけ（混んだ Mac） | 2〜6 秒 | 上の再現の壁時計 |
| x86-64 の `tests-rest-a` の脚 | 228〜388 秒 | 下の 10 回 |
| `tests-rest-a` が、最後に終わる `build` の脚より早く終わる秒 | 126〜346 秒 | 下の 10 回 |

下の二行は、2026-12-23 と 12-24 の、成功したプルリクエストの CI の 10 回である（51320129208、51337357032、51359196632、51482247523、51490158349、51525036835、51551586388、51556908433、51557945140、51565072294）。
証明の全体の時間は、0484 が書いた 15〜55 分より延びている。

### 文法の入力を変えるプルリクエストの数

`git log --first-parent origin/main` で数えた。
2026-12-24 までの 14 日のマージは 262 件で、入力を変えたものは 12 件だった（`Golem.hpeg` が 10 件、証明のディレクトリが 3 件、両方が 1 件）。
30 日では、634 件のうち 33 件だった。

### 検査を置く場所

- 形の検査は、peg-hs、`plan.json`、store の peg-grammar と aeson、runghc が要る（[generate.mjs#L17-L44](https://github.com/tett23/golem/blob/9654ef2c1df8c3e8f3c36bddbc7f0c46599a4605/experiments/parser-fmt-proof/grammar/generate.mjs#L17-L44)）。道具の場所は、環境変数 `PEG_HS` と `RUNGHC` で渡せる。
- `tests-rest-a` の脚は peg-hs をビルドする（[build-targets.sh#L29-L30](https://github.com/tett23/golem/blob/9654ef2c1df8c3e8f3c36bddbc7f0c46599a4605/scripts/ci/build-targets.sh#L29-L30)）。`plan.json` は `all` と peg-hs の計画である（[ci.yml#L598-L603](https://github.com/tett23/golem/blob/9654ef2c1df8c3e8f3c36bddbc7f0c46599a4605/.github/workflows/ci.yml#L598-L603)）。
- この脚の依存には、aeson と peg-grammar がある。手元の `plan.json` で依存をたどると、aeson は golem-emet-test と golem-typeset-test から、peg-grammar は peg-hs と golem-emet-test から届く。実行 51556908433 のログにも、peg-grammar を store に入れた行がある。
- `build` のジョブに `actions/setup-node` は無い。証明のワークフローは、`grammar` の脚でこれを使う（[parser-fmt-proofs.yml#L40-L43](https://github.com/tett23/golem/blob/9654ef2c1df8c3e8f3c36bddbc7f0c46599a4605/.github/workflows/parser-fmt-proofs.yml#L40-L43)）。
- `scripts/ci/test.sh` は、「Generated parser matches the grammar」のすぐ次の手順が「Generated modules match VERSION and docs/diagnostics/」であることを確かめる（[test.sh#L2226](https://github.com/tett23/golem/blob/9654ef2c1df8c3e8f3c36bddbc7f0c46599a4605/scripts/ci/test.sh#L2226)）。

### 形の検査で分からないこと

形の検査は、文法、`plan.json`、`deferred-choices.txt` だけを読み、証明の `.lean` を読まない（[check-deferred.mjs#L15-L45](https://github.com/tett23/golem/blob/9654ef2c1df8c3e8f3c36bddbc7f0c46599a4605/experiments/parser-fmt-proof/grammar/check-deferred.mjs#L15-L45)）。
そのため、`generate.mjs` の期待する形だけを直し、証明を直さない変更は通る。

## 検討した案

| 案 | 過去の 3 度の破損 | 形は合うが証明が壊れる変更 | 入力を変えるプルリクエストの待ち時間 | ほかのプルリクエストの待ち時間 |
| --- | --- | --- | --- | --- |
| (a) 形の検査を足す | 3 度とも止まる | 夜間に分かる | 10 秒以下。最も長い道は延びない見込み | 同じ |
| (b) 入力が変わったときだけ証明の全体を動かす | 3 度とも止まる | 止まる | 形が合えば 51〜122 分、合わなければ 340〜438 秒 | 0 |
| (c) 同じ内容の `workflow_dispatch` の成功を CI で求める | 3 度とも止まる | 止まる | (b) と同じ時間に、手で始める手間と CI のやり直しが加わる | 0 |
| (d) 今のまま | 止まらなかった | 夜間に分かる | 手順を守れば 51〜122 分 | 0 |

この ADR は (a) を選ぶ。
記録のある 7 回の失敗をすべて捕まえ、待ち時間をほぼ増やさないからである。

(b) は、(a) が見逃す変更も止める。
しかし、その種類の失敗は、調べた 24 回に一度も無い。
費用は、14 日に 12 件のプルリクエストで、CI を 1 回ずつ動かすとしても中央値で計 13 時間になる。
押し直すたびに、同じ待ち時間がもう一度かかる。

(a) と (b) の組み合わせも、同じ理由で今は選ばない。
ただし、(a) を入れると、文法を変える作業者は `generate.mjs` を直すことになり、(a) が見逃す変更は今より起きやすくなる（推測）。
形の検査を通ったプルリクエストのマージが夜間の証明を失敗させたら、証明のディレクトリを変えたプルリクエストに限って (b) を足す ADR を書く。

(c) は、(b) と同じ証明を待つうえに、次の仕組みが要る。
一つは、Actions の実行の一覧から、入力の内容が同じ実行を探す処理である。
もう一つは、`workflow_dispatch` が終わった後に CI をもう一度動かす手順である。
同じ強さなら、(b) のほうが単純である。

形の検査の結果を警告にとどめ、CI を通す形も選ばない。
0484 の手順が守られなかったのは、守らなくても CI が通ったからである（推測）。
警告も、同じように見落とせる。

## 実装すること

### ci.yml

`build` のジョブで、「Generated modules match VERSION and docs/diagnostics/」のすぐ後に、次の二つの手順を足す。
動かすのは x86-64 の `tests-rest-a` の脚だけにする。
検査の結果は文法の文字列で決まり、CPU の種類で変わらないからである。

```yaml
      # the rules of Golem.hpeg have the shapes that the Lean model of the
      # grammar expects; the proofs themselves run at night (root ADR 0795)
      - name: Node for the shape of the grammar model (root ADR 0795)
        if: matrix.tests && matrix.suites == 'rest-a' && matrix.runner == 'ubuntu-24.04'
        uses: actions/setup-node@949feb2413d6458794dcd2491c4babbbce0c15c1 # v7.1.0
        with:
          node-version: lts/*
      - name: The grammar has the shape of its Lean model (root ADR 0795)
        if: matrix.tests && matrix.suites == 'rest-a' && matrix.runner == 'ubuntu-24.04'
        run: |
          grammar=experiments/parser-fmt-proof/grammar
          PEG_HS=$(cabal list-bin -v0 peg-cli:exe:peg-hs)
          export PEG_HS RUNGHC="$GHC_DIR/bin/runghc"
          if ! node "$grammar/check-deferred.mjs" modules/golem-parser/grammar/Golem.hpeg "$grammar/deferred-choices.txt" "$RUNNER_TEMP/Generated.lean"; then
            echo "::error::Golem.hpeg does not match the Lean model. Update $grammar in this pull request, then run parser-fmt-proofs.yml by hand (root ADR 0484, root ADR 0795)"
            exit 1
          fi
```

`setup-node` のハッシュは、実装のときに `ci.yml` のほかの手順が使う版に合わせる。

### 実装の順番

今の main は形の検査に通らない（9654ef2 で終了コード 1）。
この手順を先に入れると、ビルドを省かないすべてのプルリクエストの CI が失敗する。
そのため、main の文法と証明のモデルを合わせる直し（ブランチ `fix/lean-grammar-model`）をマージした後に、この ADR を実装する。

### 夜間の証明の決定から変えること

[root ADR 0484](0484-run-the-grammar-proof-only-at-night.md) の「実装すること」のうち、次の一点だけを補う。

- 「これは CI で強制しない」を、「形の検査は CI で強制する。`workflow_dispatch` を動かすことと、その結果を本文に書くことは、CI で強制しない」に変える。

次の決定は変えない。

- 証明の全体は、`schedule`、`workflow_dispatch`、入力 `grammar` が真のときだけ動かす。
- `ci.yml` は、入力 `grammar` を渡さずに証明のワークフローを呼ぶ。
- 入力を変えるプルリクエストでは、作業者が `workflow_dispatch` を一度動かし、結果を本文に書く。
- 夜間の実行が失敗したら、直すまで文法の入力を変える新しいプルリクエストを出さない。

採択したら、0484 のステータスに `{"part":"実装すること","by":["docs/adr/0795-check-the-grammar-model-shape-on-pull-requests.md"],"kind":"supplement"}` を記録する。

### 仕様書

`docs/specifications.md` の文法の証明の段落に、形の検査を動かす脚と、形の検査が見逃すものを足す。
「CI は、これを強制しない」の文は、上の 0484 の変更に合わせて直す。

## 実装しないこと

- 証明の全体を、プルリクエストの CI で動かすこと。
- `workflow_dispatch` の記録があるかを CI で確かめること。
- `check-deferred.mjs`、`generate.mjs`、`deferred-choices.txt`、Lean の証明を変えること。
- 証明の全体を速くすること。
- 予算の値を変えること。プルリクエストの CI の時間の予算は 300 秒のままで（[ADR 0392](0392-budget-the-pull-request-ci-at-five-minutes.md)）、`docs/budgets.md` は変えない。

## 不変条件

- `I1`: `ci.yml` の `build` のジョブは、形の検査の手順をちょうど一つ持ち、その条件は `matrix.tests && matrix.suites == 'rest-a' && matrix.runner == 'ubuntu-24.04'` に等しい。
- `I2`: 形の検査が 0 でない終了コードを返したとき、手順は失敗する。手順は `continue-on-error` を持たず、`check-deferred.mjs` の失敗の後に `exit 1` を実行する。
- `I3`: 形の検査の手順が `check-deferred.mjs` に渡す文法と一覧のパスは、`parser-fmt-proofs.yml` の `grammar` のジョブが渡すパスと等しい。

0484 の行列と呼び出しの条件は、今ある `scripts/ci/test.sh` の検査が引き続き確かめる（[test.sh#L2861-L2874](https://github.com/tett23/golem/blob/9654ef2c1df8c3e8f3c36bddbc7f0c46599a4605/scripts/ci/test.sh#L2861-L2874)）。

| 入力（`ci.yml` の写し） | 期待 | 不変条件 |
| --- | --- | --- |
| 実装した `ci.yml` そのまま | 通る | I1, I2, I3 |
| 形の検査の手順が無い | 失敗する | I1 |
| 形の検査の手順が二つある | 失敗する | I1 |
| 条件が `rest-b` の脚を指す | 失敗する | I1 |
| 手順に `continue-on-error: true` がある | 失敗する | I2 |
| `exit 1` の行が無い | 失敗する | I2 |
| 一覧のパスが別のファイルを指す | 失敗する | I3 |

## 受けいれ条件

- `A1`: 実装のプルリクエストの CI で、形の検査の手順が成功し、ログに `deferred choices, as listed in` の行がある。
- `A2`: `Golem.hpeg` の規則の形を変え、生成したパーサーも更新し、証明のモデルを変えないコミットで、形の検査の手順と `ci` のジョブが失敗する。
- `A3`: A1 の実行で、足した二つの手順の合計が 30 秒以下であり、`tests-rest-a` の脚が、最後に終わる `build` の脚ではない。

## テスト設計

`scripts/ci/test.sh` に、`ci.yml` を引数に取って I1 から I3 を調べる関数を足す。
境界の表の行ごとに、`ci.yml` の写しを `$WORK` に作って書き換え、関数の成否を確かめる。
テストの名前は `root ADR 0795 I1: …` の形にする。
形の検査の中身は CI の手順が毎回動かすので、`test.sh` では動かさない。

A1 と A3 は、実装のプルリクエストの実行の記録（`gh api` のジョブの一覧とログ）で確かめ、実行の番号と秒をプルリクエストの本文に書く。
A2 は、実装のブランチに一時のコミットを積んで一度だけ確かめ、実行の番号を本文に書いてから、そのコミットを除く。

## トレードオフ

文法を変えるプルリクエストは、証明のモデルを直すまでマージできなくなる。
過去の二度の直しは、破損のマージから 1.8 日と 4.1 日かかった。
この ADR の後は、その間、main ではなく文法を変えるプルリクエストが待つ。
モデルに無い形を `deferred-choices.txt` に足して先に進む道は使わない。
この一覧は減らすだけのものと決めてあり、`unsupported production` などの報告は一覧に書いても消えないからである。

形が合っていて証明だけが壊れる変更は、`workflow_dispatch` を省くと、これまでどおり夜間まで分からない。
過去の 7 回の失敗は形の段階で止まったので、そのときに証明も壊れていたかは分からない。

検査は、ビルドを省かない `ci.yml` の実行なら、文法を変えないプルリクエストでも毎回動く。
費用は一つの脚の 10 秒以下で、入力の変更を判定する仕組みを足すより単純である。
ただし、main が形の検査に通らなくなると、文法と関係のないプルリクエストと、`ci.yml` を呼ぶリリースのワークフローも止まる。
別々に検査を通った二つのプルリクエストが、合わさって形を崩したときに起きうる。

store の aeson と peg-grammar は、`tests-rest-a` のテストの依存として入る。
脚の分け方を変えてこの依存が外れると、形の検査は `peg-hs AST:` で始まる誤りで失敗する。
検査が黙って通ることはない。

## 確かめていないこと

- 形の検査を、`tests-rest-a` の脚で実際に動かすこと。特に、キャッシュから戻した GHC に `bin/runghc` があることは、Linux では確かめていない。A1 で確かめる。
- 形は合うが証明が壊れる変更が、これからどれだけ起きるか。

## 参考文献

- [root ADR 0351](0351-prove-parser-formatter-round-trips.md)
- [ADR 0392](0392-budget-the-pull-request-ci-at-five-minutes.md)
- [root ADR 0457](0457-split-the-tests-rest-runner-in-two.md)
- [root ADR 0484](0484-run-the-grammar-proof-only-at-night.md)
- [issue 1616](https://github.com/tett23/golem/issues/1616)
