# シェイピングのロケール回帰テストと CI の監査

- 日付 2026-12-06
- 監査対象 18c1b962439bccdc344403018a9762867e1ee472 と 8adefb50fd642d620095dc1b24d9f17f7ae56549
- 範囲 追加したシェイピングの回帰テスト、通常 CI、開発者マニュアルの CI 手順
- モデル gpt-6-astra（auditor）。推論強度の指定なし。auditor の設定は medium
- 監査前後の作業ツリーに差分なし

## 12. ローカルの CI スクリプト検査

1. **追加検査のスキップなし**: `/tmp/golem-0585-ci-scripts-local.log:1–9` は1444件、失敗0、スキップ59件。内訳は timeout 不在39件、PDF ツール不在9件、プロセス列挙1件、配布資材関連10件で合計59件。`scripts/ci/test.sh:2056–2061` の追加検査にはスキップ分岐がなく、今回の59件に含まれない。
2. **CI 接続を実行確認**: `sh scripts/ci/ci-checks.sh | rg 'Test shaping'` は `ubuntu-24.04` の1行を返し、`GOLEM_REQUIRE_LOCALES="1"`、`TASTY_PATTERN="root ADR 0585"`、`cabal test golem-font-test` を含む。root [ADR 0585](../adr/0585-keep-shaping-language-independent-of-process-locale.md)（`docs/adr/0585-keep-shaping-language-independent-of-process-locale.md`）の I1/I2 を選ぶ接続は確認できる。
3. **中・Manual: unchanged は再検討が必要**: `manual-dev/part2/12-determinism.gm:20,122–124` の環境非依存・必須ロケールの契約は今回の変更と一致する。一方、CI 手順を説明する `manual-dev/part2/11-ci-jobs.gm:132` は env レーンのロケール生成、フォント取得、環境検査だけを列挙し、新設の必須ロケール付き golem-font 試験（`.github/workflows/ci.yml:732–737`）を説明していない。CI 手順の記述として、この追加を反映する必要がある。
4. **確認範囲**: HEAD は `18c1b962439bccdc344403018a9762867e1ee472`、作業ツリーは clean。`scripts/ci/test.sh:5843` の除外は過去の検査一覧との比較用であり、追加検査そのものの無効化ではない。textlint・docs-refs の成功ログと Linux PR CI の結果は今回未確認。監査による編集なし。

## 13. Linux の回帰テストとマニュアルの精読

1. **Linux の対象試験を確認**: `rg -n '0585|All 2' /tmp/golem-0585-pr-first-env.log` は I1/I2 とも成功（`:828–831`）。`:814–815` は必須ロケール設定と対象パターンを示す。root [ADR 0585](../adr/0585-keep-shaping-language-independent-of-process-locale.md)（`docs/adr/0585-keep-shaping-language-independent-of-process-locale.md`）の2試験が初回 head `18c1b9624` で実行された証拠である。
2. **quick の範囲を確認**: Python のログ集計は環境比較126件成功、FAIL 0、SKIP 0。ログ `:879` は `QUICK: --quick`、`:1001–1006` の combined は小入力6件だけ。『春と修羅』『牛山ホテル』を含む完全環境検査140件の成功とは区別する。
3. **前回の記述漏れは解消**: `git diff 18c1b9624 HEAD -- README.md manual-dev/part2/11-ci-jobs.gm` を前後の契約と照合した。README `:1086–1087` とマニュアル `:132` にロケール変更時のシェイピング検査が加わり、後者は必須ロケール不足を失敗させることも記す。workflow `:729–737` と一致し、環境検査の必須フォント契約も `manual-dev/part2/12-determinism.gm:122–124` に残る。
4. **版の区別**: 現在の HEAD は `8adefb50fd642d620095dc1b24d9f17f7ae56549`、初回版との差分は上記文書2件だけ、作業ツリーは clean。更新後 visual・通常 CI は今回の成功証拠に含めていない。監査による編集なし。

## 14. 開発者マニュアルの描画差分

1. **差分範囲を確認**: `diff -rq scripts/visual/pages /tmp/golem-0585-visual/pages` は `manual-dev.txt` だけを検出。Python 集計は双方24入力、manual-dev は双方249ページ、変更行は168・169・170の3件。`diff -u` でもこの3ハッシュ以外の差はない。
2. **成果物との整合を確認**: `/tmp/golem-0585-visual/summary.md:7–9` は同じ3ページを列挙し、`:13` は旧 PDF の起点を `dca926e0` と記録する。3ページすべての before・after・diff 画像が存在する。画像自体の独立した目視確認は今回未実施。
3. **限定した反映は規定に合う**: root [ADR 0096](../adr/0096-before-and-after-images-of-changed-pages.md)（`docs/adr/0096-before-and-after-images-of-changed-pages.md:70,74`）は成果物の一覧を `--accept` と同等とし、画像確認後の受け入れを定める。親による3画像の確認結果を根拠に、生成済み `pages/manual-dev.txt` だけを反映する範囲は妥当。他23入力の更新は不要。
4. **範囲の限界**: この監査は head `8adefb50f` の参照更新範囲を確認したもので、更新後 CI 成功を示すものではない。監査による編集なし。終了時の未追跡ファイルは親の監査記録1件のみ。

描画差分は [CI の成果物](https://github.com/tett23/golem/actions/runs/47566076390/job/145818369933) から取った。
