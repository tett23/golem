# 詳しい計測を指定しないビルドの CPU 時間の再計測（2026-12-26）

[root ADR 0801](../adr/0801-record-build-stages-in-detail.md) の受けいれ条件 A3 は、計測を指定せずにマニュアルを五回ずつ組んだとき、CPU 時間の中央値の増加が 2% 以内であることを求める。
今回の再計測では、中央値が 30.694 秒から 30.707 秒に増え、増加は 0.043% だった。
A3 を満たした。
[issue #1853](https://github.com/tett23/golem/issues/1853) に記録された前回の揺れは、[前回の計測記録](2026-12-25-detailed-timings-pinned-wasmtime-perf.md) にある。

## 計測環境と手順

2026年12月26日 12:29–12:33 JST に、macOS 27.0（26A428）の Mac Studio（Apple M1 Max、10コア）で計測した。
バイナリは GHC 9.10.3 と Cabal 3.18.2.0 を使い、`MACOSX_DEPLOYMENT_TARGET=14.0 cabal build -j3 --offline exe:golem` で作った。
変更前は `e144dacf7df1f95dc20f34a01ad27de1141d3b3b`、変更後は `060f62fdfd44d77cec2355f6a0e2e37e6fbdb80f` である。
両方に固定版の Wasmtime 48.0.12 をリンクした。
リンク後に Cabal のログの書き込みが拒否されたため、リンクされた実行体を取り出し、埋め込まれたコミットと Wasmtime の版を確かめた。
原稿は前回と同じ `9654ef2c1df8c3e8f3c36bddbc7f0c46599a4605` の使い手のマニュアルで、フォントと奥付用の生成ファイルを同じ条件で置いた。

各回の前に、原稿の作業コピーの `build` と `.golem` を消し、`golem build --target pdf` を実行した。
各バイナリで一回ずつ慣らした後、変更前と変更後を一組とする比較を五組行った。
最初の組は変更前から始め、その後は組ごとに順序を入れ替えた。
子プロセスのユーザー時間とシステム時間の和を `getrusage(RUSAGE_CHILDREN)` から求めた。
CPU の空きは、直前の3秒間とビルド中のホストの CPU tick の差を、macOS の `host_statistics` から求めた。
計測の開始前と途中のプロセス確認では、GHC、Cabal、Cargo、rustc の並行ビルドは見つからなかった。

## 結果

| 指標 | 変更前 | 変更後 |
| --- | ---: | ---: |
| CPU 時間の中央値（秒） | 30.694 | 30.707 |
| CPU 時間の範囲（秒） | 30.268–31.211 | 29.662–31.590 |

比較に使った各回の直前の CPU の空きは 23.2–70.1%、ビルド中は 11.9–47.8% だった。
比較の十回と慣らしの二回はすべて終了コード 0 で、生成した PDF の SHA-256 はすべて一致した。
各回の時間、負荷、CPU の空き、PDF の SHA-256 は[計測の生データ](2026-12-26-detailed-timings-a3-remeasurement.tsv)に保存した。
