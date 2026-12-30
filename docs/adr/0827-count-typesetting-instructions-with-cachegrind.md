# ADR 0827: 組版の比較 CI で Cachegrind の命令数を採る

Status: accepted-pending

## 文脈

[root ADR 0824](0824-run-typesetting-comparison-benchmarks-in-ci.md) は、組版の変更前後を CI で比較し、出力や性能が条件を満たさないときに Issue で追う。
命令数は、仮想マシンで動く GitHub ホステッドランナーでも取得できる方法で採る必要がある。

## 調査した事項

初回の比較では、macOS ホステッドランナーの `/usr/bin/time -l` が最大 RSS を出したが、命令数の行を出さなかった。
比較は最初の原稿の計測で停止し、報告ジョブが計測失敗を Issue に記録した。
[初回の実行](https://github.com/tett23/golem/actions/runs/51929599626) と [Issue #1881](https://github.com/tett23/golem/issues/1881) に、失敗箇所と報告が残っている。

Cachegrind は、対象プログラムが実行したユーザー空間の命令をソフトウェアで計数し、イベント `Ir` として記録する。
命令数だけを採る場合は、キャッシュと分岐予測のシミュレーションを無効にできる。
[Valgrind のマニュアル](https://valgrind.org/docs/manual/cg-manual.html) は、ハードウェアの計数と結果の意味が異なる場合も説明している。

## 実装すること

比較は、GitHub ホステッドの Ubuntu 24.04 x86-64 ランナー 1 台で実行する。
両コミットを同じ設定でビルドし、比較対象の変更後コミットで固定した原稿、フォント、ICC プロファイルを両版で共有する。
4 冊を各版で 3 回ずつ処理し、対ごとに実行順を交替する。

各回の経過時間、CPU 時間、最大 RSS は GNU time で採り、最大生存ヒープと割り当て量は GHC のランタイム統計から採る。
この実行では Cachegrind を介さず、出力の照合にもこの実行の結果を使う。
GNU time の最大 RSS は KiB からバイトに換算する。

各回の命令数は、同じ実行ファイル、入力、組版設定を使った別の実行で採る。
Valgrind の Cachegrind を使い、キャッシュと分岐予測のシミュレーションを無効にする。
出力は計測ごとに初期化し、計装実行で作ったファイルを後続の実行に持ち込まない。
計測結果には命令数の採取方法と Valgrind のバージョンを残す。

出力と性能の判定、および Issue への報告は [root ADR 0824](0824-run-typesetting-comparison-benchmarks-in-ci.md) に従う。
すべての計測が完了したら、[root ADR 0822](0822-reuse-grid-pagination-between-s2-rounds.md) と [root ADR 0823](0823-release-per-page-glyph-records-after-compaction.md) の A1 を出力から判定し、A2 を各版の 3 回の中央値から判定する。
計測の異常終了、命令数の欠落、または正の整数として読めない命令数は、比較条件の未達と区別して計測失敗として報告する。

## 不変条件

- I1: すべての実行が正常終了し、全 24 回に正の整数の命令数と必要な測定値が揃った場合にだけ、性能の閾値を判定する。
- I2: 経過時間、CPU 時間、最大 RSS、ヒープ統計、および照合用の出力は、Cachegrind を介さずに実行した結果から得る。

| 入力 | 期待 | 不変条件 |
| --- | --- | --- |
| 全回が正常終了し、命令数がすべて正の整数 | 性能の閾値を判定する | I1 |
| 1 回分の命令数が欠けるか、0 が記録される | 計測失敗を報告する | I1 |
| Cachegrind で計装した実行からも時間と出力が得られる | 照合と時間の計測には計装を介さない実行の結果を使う | I2 |

## 受けいれ条件

- A1: 修正を既定ブランチに入れた後、初回に指定した 2 コミットで比較し、4 冊の出力照合と、両版各 3 回の命令数、時間、メモリの測定値を確認できる。
- A2: 計測を完了できない場合は計測失敗として報告され、出力または性能の条件を満たさなかった場合は該当する条件が Issue で追跡される。

## テスト設計

命令数の読み取りを、正の整数、欠落、0、不正な形式の入力で確かめる（I1）。
比較を再実行し、両版の Golem が Cachegrind の計装下で組版を完了するかを確かめる。
実行ログとアーティファクトを照合し、計測方法、命令数、時間とメモリの測定値、出力と閾値の判定、および該当する Issue 報告を確認する（I2、A1、A2）。

## トレードオフ

ソフトウェアで命令を数えるため、ランナーにハードウェアカウンターが公開されている必要はない。
一方、各回に計装実行を加えるため、比較には組版を 48 回実行する時間がかかる。
Ubuntu 上の Cachegrind の値は同じ CI 実行内の相対比較に使い、従来の macOS ARM のハードウェアカウンターの値は計測時の環境とともに扱う。

## 参考文献

- [GitHub ホステッドランナー](https://docs.github.com/en/actions/reference/runners/github-hosted-runners)
- [Valgrind User Manual, Cachegrind](https://valgrind.org/docs/manual/cg-manual.html)
- [GNU Time User's Manual](https://www.gnu.org/software/time/manual/html_node/Memory-Resources.html)
