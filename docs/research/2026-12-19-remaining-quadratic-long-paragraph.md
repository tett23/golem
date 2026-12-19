# 長い単一段落に残存する `pdf.prepare` の二乗計算調査（2026-12-19）

## 概要

[root ADR 0741](../adr/0741-eliminate-quadratic-layout-and-arguments-regression.md) で `Paginate` 内の 3 つの二乗計算（`fitting`、`State` 末尾連結、`pruneLayer`）を解消した後も、[root ADR 0617](../adr/0617-join-neighbouring-texts-in-one-pass.md) の 1024 文字 × n 行単一段落は `pdf.prepare` 内で時間とメモリが二乗に増加した（[ベンチマーク記録](../benchmarks/2026-12-19-paginate-and-arguments-perf.md)）。
`n=25` から `n=50` で `pdf.prepare` が `0.845s` から `3.277s`（約 3.9 倍）、最大常駐メモリが `1,453 MB` から `3,857 MB` へ増加した。

## 残存箇所の候補

`modules/golem-layout/src/Golem/Layout/Japanese.hs` のコード検索により、段落長に対して二乗になり得るリスト末尾連結と再走査の箇所を特定した（`rg` 確認、コミット `ad1a8d6da` 基準）。

- `Japanese.hs:544, 552`: `acc <> new` および `bounds <> [...]` の末尾連結。
- `Japanese.hs:718-719`: `(d <> [a]) : ds` および `lead <> [a]` の末尾連結。
- `Japanese.hs:1118, 1138`: `ns <> [...]`、`ps <> ...`、`nodes <> [...]`、`owners <> ...` の末尾連結。
- `Japanese.hs:1217`: `isLineEnd (drop k its)` の再走査。
- `Japanese.hs:1631`: `acc <> map restore new` の末尾連結。
- `Japanese.hs:2665`: `before <> [Box ...] <> drop (maximum ixs + 1) items` の再構築。

また、`modules/golem-typeset/src/Golem/Typeset/Flow/Heads.hs:154` の `Paragraphs` の `Semigroup` 実装（`init a <> [last a <> b] <> bs`）や、`Flow/Types.hs:608` の `shExtra <> [feature]` も末尾連結を使っている。

## 次の対応

これらの `Japanese.hs` 等の二乗候補は `root ADR 0741` の範囲外であるため、別 ADR でプロファイル特定と線形化（逆順蓄積や `Vector`/`Seq` 化）を扱う。
長い単一段落の性能を `docs/budgets.md` へ追加する判断は、この残存二乗を解消して線形化を確認した後に行う。
