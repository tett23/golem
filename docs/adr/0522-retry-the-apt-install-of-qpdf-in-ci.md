# ADR 0522: CI の qpdf と Poppler の apt のインストールを、時間を区切って繰り返す

Status: accepted-pending

## 文脈

CI のビルドのジョブ（`build`）は、qpdf と Poppler を apt でインストールする。
2026-12-03 に `gh run list` で集めたところ、2026-11-30 から 12-03 の CI の 432 回の実行のうち、このインストールが時間切れで落ちたものが 11 件あった（集計の記録はコミットしていない。例は PR #1401 の一回目の実行の job 143959268034）。
落ちたのは、Azure の apt のミラーの遅さによるもので、テストとは関係が無い。
それでも、ジョブが落ちるので、再実行の手間と、プルリクエストのマージの遅れが生じる。

メンテナーは、2026-12-03 に、インストールを時間で区切って繰り返すと決めた。

## 調査した事項

origin/main（[8285b88](https://github.com/tett23/golem/commit/8285b88eb4faeee1dbde7ebac8426e11a10ff847)）で、次のことを確かめた。

- ビルドのジョブは、`timeout -k 10 300 sh scripts/ci/apt-install.sh qpdf poppler-utils` を、`bg.sh` で裏で走らせる（[ci.yml#L277-L279](https://github.com/tett23/golem/blob/8285b88eb4faeee1dbde7ebac8426e11a10ff847/.github/workflows/ci.yml#L277-L279)）。
  「qpdf is installed」の段は、5 分の時間切れで、その終わりを待つ（同じファイルの 487-490 行）。
- `apt-install.sh` は、apt の各ダウンロードを 30 秒で打ち切り、3 回まで取り直す（[apt-install.sh#L1-L15](https://github.com/tett23/golem/blob/8285b88eb4faeee1dbde7ebac8426e11a10ff847/scripts/ci/apt-install.sh#L1-L15)、[root ADR 0062](0062-epubcheck-from-release-with-cache.md)）。
  `apt-get update` と `install` の全体を繰り返すことはしない。
- 落ちた 11 件は、どれも 300 秒の `timeout` の終了コード 124 で終わった（同じ集計）。
- 成功したインストールの所要時間の分布は、集めていない（未確認）。

## 実装すること

- `apt-install.sh` に、`apt-get update` と `install` の組を、一回 `timeout -k 5 80` で打ち切って、3 回まで繰り返す処理を足す。
  三回とも時間切れか失敗なら、今と同じく正常でない終了コードで終わる。
- 二回目と三回目の前に、`sudo dpkg --configure -a` を走らせ、打ち切りで中断した dpkg の状態を戻す。
- ビルドのジョブの外側の `timeout` は、今の 300 秒のままとする。
  一回は最長 85 秒で、3 回で 255 秒になる。
  `debconf-set-selections` と `dpkg --configure -a` に残りの 45 秒を当てる。
- 繰り返したときは、何回目に成功したかを標準エラーに一行書く。

## 実装しないこと

- apt のパッケージを、actions/cache で保つこと。
  ミラーの遅さの頻度が繰り返しで下がらなければ、別の ADR で考える。
- テストのジョブのほかの apt のインストールを変えること。

## 不変条件

- I1: 三回目までのどれかが成功すれば、`apt-install.sh` は終了コード 0 で終わる。
- I2: 三回とも失敗すれば、`apt-install.sh` は正常でない終了コードで終わる。
- I3: 一回目で成功すれば、出力と終了コードはこの ADR の前と等しい。

| 入力 | 期待 | 不変条件 |
| --- | --- | --- |
| 一回目で成功する `apt-get` の代わり | 終了コード 0、繰り返しの行なし | I3 |
| 一回目だけ時間切れになる代わり | 終了コード 0、二回目に成功した行 | I1 |
| 二回とも時間切れで、三回目に成功する代わり | 終了コード 0、三回目に成功した行 | I1 |
| 一回目が時間切れでない失敗で、二回目に成功する代わり | 終了コード 0、二回目に成功した行 | I1 |
| 三回とも失敗する代わり | 正常でない終了コード | I2 |

## 受けいれ条件

- A1: マージの後の CI の 50 回で、「qpdf is installed」の段の失敗の数を数え、実装の前の頻度（432 回中 11 件）と比べて、`docs/ci-timings/` に記録する。

## テスト設計

`scripts/ci/test.sh` に、`apt-get` と `sudo` の代わりのスクリプトを `PATH` に置いて `apt-install.sh` を走らせるテストを、`root ADR 0522 I1` から `I3` の名前で足す。
繰り返しの時間は、テストのために環境変数で短くできるようにする。
A1 は、CI の記録で確かめる。

## トレードオフ

ミラーが遅い間は、繰り返しの分だけ、ジョブの時間が延びる。
外側の 300 秒の時間切れは変えないので、延びるのは、今なら落ちていた実行だけである。

## 参考文献

- [root ADR 0062](0062-epubcheck-from-release-with-cache.md)
