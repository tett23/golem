# Actions キャッシュ増加要因の調査（2026-12-19）

## 概要

[root ADR 0750](../adr/0750-stabilize-enum-budget-and-audit-cache-growth.md) の受けいれ条件 `A2` に基づき、ライブの GitHub Actions キャッシュ一覧を取得して `refs/heads/main` とプルリクエスト側の内訳を記録した。
調査時点（`2026-12-19`）の全キャッシュ合計は 7,053,551,151 バイト（43 件）であり、`scripts/ci/pr-caches.sh` の上限 9 GB（9,000,000,000 バイト）に対する空きは約 1.95 GB である。

## ライブ集計

`gh api "repos/tett23/golem/actions/caches?per_page=100"` の応答を `ref` 別およびキー接頭辞別に集計した結果を次の表に示す。

### ref 別

| ref | 件数 | 合計バイト |
| --- | ---: | ---: |
| `refs/heads/main` | 37 | 5,061,029,268 |
| `refs/pull/1727/merge` | 6 | 1,992,521,883 |
| 合計 | 43 | 7,053,551,151 |

### `refs/heads/main` の接頭辞別

| 接頭辞 | 件数 | 合計バイト |
| --- | ---: | ---: |
| `dist-Linux` | 2 | 1,858,916,194 |
| `ghc-wasm` | 1 | 1,207,720,056 |
| `cabal-store` | 3 | 682,275,590 |
| `ghc-9.10.3` | 2 | 311,192,708 |
| `dist-wasm` | 1 | 264,123,868 |
| `downloads-chromium` | 1 | 185,223,268 |
| `downloads-build` | 4 | 173,970,190 |
| `hackage-index` | 1 | 114,973,461 |
| `downloads-windows` | 2 | 101,041,859 |
| `manual-fonts` | 2 | 41,220,431 |
| `epubcheck-5.4.0` | 1 | 33,094,592 |
| `textlint-Linux` | 1 | 30,385,105 |
| `downloads-editors` | 2 | 28,024,861 |
| `downloads-format` | 1 | 14,615,625 |
| `editors-Linux` | 1 | 8,832,775 |
| `cddl-0.10.7` | 2 | 3,152,912 |
| `hosttools-alex` | 1 | 1,578,438 |
| `downloads-visual` | 1 | 642,350 |
| `textlint-clean` | 8 | 44,985 |

## `dist-*` キャッシュの内訳と増加要因

`refs/heads/main` の `dist-*` キャッシュ 3 件の内訳は次のとおりである。

| キー接頭辞 | サイズ（バイト） | [root ADR 0228](../adr/0228-keep-the-ci-caches-under-the-10-gb-limit.md) 時点比 |
| --- | ---: | --- |
| `dist-Linux-ARM64-ghc-9.10.3-...` | 1,076,953,602 | 約 1.97 倍（546 MB から増加） |
| `dist-Linux-X64-ghc-9.10.3-...` | 781,962,592 | 約 2.28 倍（343 MB から増加） |
| `dist-wasm-...` | 264,123,868 | 約 2.26 倍（117 MB から増加） |

`main` の `dist-` 合計は約 2.12 GB（2,123,040,062 バイト）であり、`ghc-wasm`（1.21 GB）および `cabal-store`（0.68 GB）と合わせて `main` の 79% を占める。
なお、GitHub Actions の `cache-dist` ジョブが保存する `dist-newstyle` アーカイブの個別ファイル一覧は REST API から直接取得できないため、ARM64 が X64 より約 295 MB 大きい具体的なファイル単位の内訳は未確認である。

## 継続監視と次の一手

[root ADR 0750](../adr/0750-stabilize-enum-budget-and-audit-cache-growth.md) により、`budget.yml` の `collect` ジョブで `scripts/ci/cache-breakdown.sh` を毎回実行し、`refs/heads/main` が 5.5 GB を超えた場合または `ghc-wasm-` のキーが複数存在した場合に警告を出すようにした。
今回は不要なビルド生成物の確定的な切り分けが未確認のため、`dist-newstyle` 保存対象を絞る別 ADR は起案せず、実機の `dist-newstyle` 内訳計測（あるいは `cache-dist` 側での上位ディレクトリ容量ダンプ）が取れた時点で判断する。

## 参考文献

- [2026-12-19 の予算超過調査](2026-12-19-budget-overrun-investigation.md)
- [root ADR 0228](../adr/0228-keep-the-ci-caches-under-the-10-gb-limit.md)
- [root ADR 0750](../adr/0750-stabilize-enum-budget-and-audit-cache-growth.md)
