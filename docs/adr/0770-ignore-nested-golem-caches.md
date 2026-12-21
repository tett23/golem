# ADR 0770: 入れ子のプロジェクトの `.golem/cache/` も Git で無視する

Status: accepted-pending

## 文脈

golem のリポジトリの `.gitignore` は、リポジトリの直下の `.golem/cache/` だけを無視し、`samples/` や `examples/` の下のプロジェクトのキャッシュを無視しない。
Git の決まりでは、途中に `/` を含むパターンは、`.gitignore` のある場所からの相対のパスとして読むからである。

この穴は、Aleph の 1 日 1 回の自動コミットで表に出た。
Aleph は、登録したワークスペースに変更があれば `git add -A` して `Autosave YYYY-MM-DD` でコミットする（[tett23/aleph ADR 0011](https://github.com/tett23/aleph/blob/main/docs/adr/0011-saving-and-git.md)）。
そのため、無視されないキャッシュは自動コミットに入り、手元の main が origin/main から分かれる。

## 調査した事項

`origin/main`（`3d5f4ddd1`、2026-12-22）の作業木で、次のことを確かめた。

- `.gitignore` の 3 行目は `.golem/cache/` である。
- `git check-ignore -v samples/math/types/.golem/cache/x.bin` は何も返さず、終了コード 1 で終わる。
- `git check-ignore -v .golem/cache/x.bin` は `.gitignore:3:.golem/cache/` を返し、終了コード 0 で終わる。
- `modules/golem-preflight/test/fixtures/redlines/` の下に、`.golem/redlines/` の中のファイルがコミットされている（`git ls-files`）。

手元の main には「Autosave 2026-12-21」（`24bc76e33`）があり、`samples/math/types/.golem/cache/galley/` の `.bin` を 23 個と、三つの見本の `.aleph/font-approvals.json` を入れている（`git show --name-only 24bc76e33`）。
このコミットは origin/main に無く、手元の main は origin/main から分かれている。
golem の `samples/` を Aleph のワークスペースに登録していたことは、メンテナーの報告による（未確認）。

`**/.golem/cache/` の一行だけの `.gitignore` を置いた一時リポジトリで、`.golem/cache/x.bin` と `samples/math/types/.golem/cache/x.bin` は無視され（終了コード 0）、`modules/a/.golem/redlines/x.json` は無視されなかった（終了コード 1）。

## 実装すること

- `.gitignore` の `.golem/cache/` を `**/.golem/cache/` に変え、どの深さのプロジェクトのキャッシュも無視する。

## 実装しないこと

- `.aleph/font-approvals.json` を無視すること。フォントの承認は、プロジェクトに残す記録として扱う（[tett23/aleph ADR 0320](https://github.com/tett23/aleph/blob/main/docs/adr/0320-accept-fonts-verified-by-project-license-documents.md)）。
- Aleph の自動コミットの振る舞いを変えること。
- 手元の main の `24bc76e33` を消すこと。これはメンテナーが決める。

## 不変条件

- I1: リポジトリのどの深さの `.golem/cache/` の下のファイルも、`git check-ignore` で無視と判定される。
- I2: `.golem/` の下で `cache/` の外にあるファイル（`.golem/redlines/` など）は、`git check-ignore` で無視と判定されない。

| 入力 | 期待 | 不変条件 |
| --- | --- | --- |
| `git check-ignore .golem/cache/x.bin` | 終了コード 0 | I1 |
| `git check-ignore samples/math/types/.golem/cache/x.bin` | 終了コード 0 | I1 |
| `git check-ignore modules/golem-preflight/test/fixtures/redlines/broken/.golem/redlines/x.json` | 終了コード 1 | I2 |

## 受けいれ条件

- A1: `samples/` を登録した Aleph で一日使い、自動コミットに `.golem/cache/` の下のファイルが入らないことを確かめる。

## テスト設計

- I1 と I2 は、CI の `Docs` のワークフロー（`.github/workflows/docs.yml`）に `root ADR 0770 I1, I2: …` という名前の手順を足し、上の表の三つの `git check-ignore` の終了コードを確かめる。
- A1 は手で確かめる。`samples/` を登録した Aleph を一日使った後に、その日の自動コミットの `git show --name-only` に `.golem/cache/` が無いことを見る。

## トレードオフ

`**/` を付けると、どの深さの `.golem/cache/` も無視するので、キャッシュをテストの入力としてコミットしたいときは、`.gitignore` に否定のパターンを足す必要がある。
今のリポジトリには、`.golem/cache/` の下にコミットしたファイルは無い（`git ls-files` で `.golem/` の下は `redlines/` だけ）。

## 参考文献

- [gitignore のドキュメント](https://git-scm.com/docs/gitignore)
- [tett23/aleph ADR 0011](https://github.com/tett23/aleph/blob/main/docs/adr/0011-saving-and-git.md)
