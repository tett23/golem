# qpdf の apt の再試行を入れた後の CI の結果

[root ADR 0522](../adr/0522-retry-the-apt-install-of-qpdf-in-ci.md) の受けいれ条件 A1 に従い、再試行を入れた後の CI で「qpdf is installed」の失敗を数えた。
集計日は 2026-12-04（日本時間）である。

## 対象と数え方

実装は [PR #1404](https://github.com/tett23/golem/pull/1404) で 2026-12-03 04:26:42 UTC に `main` へマージした。
その後に始まった `ci.yml` のうち、初回の試行で `build (ubuntu-24.04, tests-rest-a)` の「qpdf is installed」が完了した実行を、開始の古い順に 50 回取った。
ランナーは Ubuntu 24.04 の x86-64 で統一し、再実行の結果は数えない。
50 回の構成は `push` が 11 回、`pull_request` が 39 回だった。

50 回のすべてで、実行の先端コミットの `scripts/ci/apt-install.sh` が、[実装をマージしたコミット](https://github.com/tett23/golem/commit/eda02386f68ae8ecf051285be65f7598c285eaaa) と同じファイルであることを Git のオブジェクト ID で確認した。
各実行の先端コミットの `.github/workflows/ci.yml` に、qpdf と Poppler を入れるコマンド、外側の 300 秒の上限、「qpdf is installed」で終了を待つ処理があることも確認した。
50 回目までに同じ版の CI の候補は 62 回あり、対象のステップが記録にない 11 回と、飛ばした 1 回を数えなかった。

## 結果

| 対象 | CI の回数 | ステップの失敗 | 割合 |
| --- | ---: | ---: | ---: |
| 実装前の集計 | 432 | 11（すべて時間切れ） | 約 2.55% |
| 実装後の初回の試行、Ubuntu 24.04 x86-64 の `tests-rest-a` | 50 | 0 | 0% |

実装前の件数は root [ADR 0522](../adr/0522-retry-the-apt-install-of-qpdf-in-ci.md) の調査による。
今回の件数は固定した一つのランナーとジョブで、最初に実行した結果だけを数えている。
実装前の集計については同じ条件で切り出した件数がないため、表は各集計の観測値を示す。

## 集計コマンド

リポジトリの履歴と、GitHub の API で取得した実行とジョブの情報を使った。
次のコマンドは、対象の版のジョブから、下の表と同じ列を出す。

```sh
repo=tett23/golem
base=eda02386f68ae8ecf051285be65f7598c285eaaa
since=2026-12-03T04:26:42Z
job='build (ubuntu-24.04, tests-rest-a)'
step='qpdf is installed'
blob=$(git rev-parse "$base:scripts/ci/apt-install.sh")

gh api --paginate -X GET "repos/$repo/actions/workflows/ci.yml/runs" \
  -f "created=>$since" -f status=completed -F per_page=100 \
  --jq '.workflow_runs[] | {id, created_at, head_sha}' |
  jq -rs 'sort_by(.created_at, .id)[] | [.id, .created_at, .head_sha] | @tsv' |
  (
    tab=$(printf '\t')
    count=0
    while IFS=$tab read -r run started head; do
      actual=$(git rev-parse --verify "$head:scripts/ci/apt-install.sh" 2>/dev/null) || continue
      [ "$actual" = "$blob" ] || continue
      result=$(
        gh api --paginate -X GET "repos/$repo/actions/runs/$run/attempts/1/jobs" -F per_page=100 |
          jq -r --arg job "$job" --arg step "$step" '
            .jobs[] | select(.name == $job and .labels == ["ubuntu-24.04"]) |
            .id as $id | .steps[]? | select(.name == $step) |
            select(.conclusion == "success" or .conclusion == "failure" or .conclusion == "timed_out") |
            [$id, .conclusion] | @tsv
          '
      )
      [ -n "$result" ] || continue
      printf '%s\t%s\t%s\n' "$run" "$started" "$result"
      count=$((count + 1))
      [ "$count" -lt 50 ] || break
    done
    [ "$count" -eq 50 ]
  )
```

## 対象の 50 回

```text
実行ID 開始日時（UTC） ジョブID ステップの結果
47035302945 2026-12-03T04:26:45Z 144010068147 success
47035330485 2026-12-03T04:26:59Z 144010132877 success
47036400476 2026-12-03T04:35:38Z 144013724775 success
47036671232 2026-12-03T04:37:53Z 144014609399 success
47036788245 2026-12-03T04:38:52Z 144015039067 success
47037572232 2026-12-03T04:45:22Z 144018156475 success
47037851377 2026-12-03T04:47:40Z 144018627846 success
47037923958 2026-12-03T04:48:16Z 144019276368 success
47038708839 2026-12-03T04:54:47Z 144021508341 success
47039706652 2026-12-03T05:02:55Z 144025213795 success
47039710230 2026-12-03T05:02:57Z 144024854962 success
47041082806 2026-12-03T05:14:11Z 144029494739 success
47041132810 2026-12-03T05:14:36Z 144029623688 success
47041358819 2026-12-03T05:16:22Z 144031400437 success
47042118660 2026-12-03T05:22:34Z 144032981241 success
47043472044 2026-12-03T05:33:40Z 144037474372 success
47043526145 2026-12-03T05:34:07Z 144037685547 success
47046307532 2026-12-03T05:56:51Z 144046993676 success
47046399854 2026-12-03T05:57:36Z 144047319858 success
47047127376 2026-12-03T06:03:24Z 144049725217 success
47047639048 2026-12-03T06:07:31Z 144051849241 success
47050315082 2026-12-03T06:28:42Z 144060548556 success
47050434490 2026-12-03T06:29:39Z 144061210414 success
47050944792 2026-12-03T06:33:30Z 144062606608 success
47051435428 2026-12-03T06:37:18Z 144064559477 success
47051659871 2026-12-03T06:39:06Z 144065036795 success
47052971424 2026-12-03T06:49:17Z 144069447438 success
47053453151 2026-12-03T06:53:00Z 144071386881 success
47053863137 2026-12-03T06:56:10Z 144072450676 success
47054489850 2026-12-03T07:00:54Z 144075090851 success
47055856283 2026-12-03T07:11:05Z 144079085921 success
47056584626 2026-12-03T07:16:26Z 144081541443 success
47059606286 2026-12-03T07:38:35Z 144091702689 success
47059949733 2026-12-03T07:41:03Z 144093332777 success
47060979386 2026-12-03T07:48:26Z 144096796553 success
47061084134 2026-12-03T07:49:13Z 144096682503 success
47061394243 2026-12-03T07:51:24Z 144098180021 success
47062728281 2026-12-03T08:00:47Z 144102201123 success
47063192782 2026-12-03T08:03:56Z 144103792965 success
47063410103 2026-12-03T08:05:23Z 144105010278 success
47065608021 2026-12-03T08:20:18Z 144111942032 success
47067153346 2026-12-03T08:30:39Z 144117231808 success
47070464235 2026-12-03T08:52:08Z 144128496818 success
47071226862 2026-12-03T08:57:02Z 144131130448 success
47071503738 2026-12-03T08:58:49Z 144132102203 success
47072761342 2026-12-03T09:06:35Z 144136395412 success
47072908642 2026-12-03T09:07:28Z 144136904785 success
47074364307 2026-12-03T09:16:18Z 144141814546 success
47076435611 2026-12-03T09:28:53Z 144149013290 success
47077424961 2026-12-03T09:34:49Z 144152413816 success
```
