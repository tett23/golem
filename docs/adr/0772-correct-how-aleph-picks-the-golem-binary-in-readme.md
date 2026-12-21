# ADR 0772: README の「Aleph のフォントの外部承認」で、Aleph が使う golem の選び方を直す

Status: accepted-pending

## 文脈

README の「Aleph のフォントの外部承認」の節は、Aleph が `~/.local/bin/golem` を起動すると書いているが、これは Aleph の今の振る舞いと合わない。
Aleph は、設定でパスを指定しないかぎり、アプリに同梱した golem を `~/.local/bin/golem` より先に選ぶ。
そのため、README の手順どおりに対応リリースを `~/.local/bin/golem` に置いても、Aleph は同梱の golem を起動しうる。

この食い違いは、外部承認の受けいれ確認の結果を誤らせる。
[root ADR 0593](https://github.com/tett23/golem/blob/main/docs/adr/0593-distribute-font-approval-cli.md) の A1 から A3 は、配布アーカイブから `~/.local/bin/golem` に置いた実行ファイルを Aleph の本番版で使うことを前提にしている。
Aleph が同梱の golem を選んでいると、確かめたのは配布アーカイブの golem ではなくなる。

## 調査した事項

Golem の `origin/main`（`3d5f4ddd1`、2026-12-22）の作業木で、次のことを確かめた。

- `README.md` の 95 行目と 96 行目は「対応リリースのアーカイブは、上の手順どおりに展開し、`~/.local/bin/golem` に置く。」「macOS の Aleph は、このパスの実行ファイルを起動する。」である（`grep -n` の結果）。
- 96 行目の文は `91f9a3a07`（「Clarify the docs of the font approval check ([root ADR 0593](0593-distribute-font-approval-cli.md))」）で入った（`git log -S'macOS の Aleph は、このパスの' -- README.md`）。
- `docs/roadmap.md` の 272 行目は、外部承認の受けいれについて「そのアーカイブの `golem` を `~/.local/bin/golem` に置き、macOS の Aleph の本番版で次を確かめ」と書いている。
- README の言語の版は `README.md` だけである（`ls README*`）。
- README には仕様書が書く内容（コマンド、オプション、設定、出力の振る舞いなど）を書かず、仕様書へリンクする（[root ADR 0704](https://github.com/tett23/golem/blob/main/docs/adr/0704-keep-the-specification-out-of-the-readme.md)、`CONTRIBUTING.md` の 338 行目と 339 行目）。

Aleph の `main` のコミット `9c02f2a`（2026-12-21）では、次のことを確かめた。

- `src-tauri/src/process.rs` の 134 行目から 140 行目は、探す順を `Bundled`、`LocalBin`、`Homebrew`、`Path` と定める（「`/// golem and shem: the setting, the bundled copy, ~/.local/bin, Homebrew, PATH (docs/adr/0008).`」）。
  [process.rs#L134-L140](https://github.com/tett23/aleph/blob/9c02f2ae7b9ecf9e5267b3bfdb8ba4a831af21e7/src-tauri/src/process.rs#L134-L140)
- 同じファイルの `find`（167 行目から 181 行目）は、設定のパスが空でなければそのパスだけを見て、空ならば上の順で最初に実行できるものを返す。
  [process.rs#L167-L181](https://github.com/tett23/aleph/blob/9c02f2ae7b9ecf9e5267b3bfdb8ba4a831af21e7/src-tauri/src/process.rs#L167-L181)
- 同じファイルのテスト `the_order_is_setting_bundled_localbin_homebrew_path` は、`home/.local/bin/golem` がある状態で `res/golem` を置くと、`find` が `res/golem` を返すことを確かめている（240 行目から 270 行目）。
- `src-tauri/src/lib.rs` の 3613 行目から 3623 行目の `resolve_tool_path` は、golem と shem を `process::find(name, bin.as_deref(), &process::TOOL_ORDER, &r)` で探す。
  同じファイルの `tool_now`（3654 行目から）は、`golem build` を `tool_path`（3606 行目から 3611 行目、golem と shem のほかを拒んでから `resolve_tool_path` を呼ぶ）で得たパスで、`font_output::build` に渡す（3660 行目から 3663 行目）。
- 仕様書の「Golem と shem」の節（`docs/specifications.md` の 476 行目から 493 行目）は、探す順を「設定の値、アプリに同梱したもの、`~/.local/bin`、Homebrew、PATH」と書き、設定の画面に使っているバイナリのパスを出すこと、「選択」で設定にパスを書くことを定める（[tett23/aleph ADR 0008](https://github.com/tett23/aleph/blob/main/docs/adr/0008-golem-and-shem-binaries.md)、[tett23/aleph ADR 0112](https://github.com/tett23/aleph/blob/main/docs/adr/0112-reload-golem-and-shem-binaries.md)）。
- `tools.versions` の 9 行目は、同梱する golem を `v0.1.0-rc4` に固定している。Golem の README の 92 行目によれば、`v0.1.0-rc4` までの `golem` は外部承認に対応していない。

## 実装すること

- `README.md` の 96 行目の文を消し、代わりに「Aleph で使うには、Aleph の設定で、この実行ファイルを Golem の実行ファイルとして選ぶ。」と書く。
  Aleph が実行ファイルを探す順は README に書かず、Aleph の仕様書の「Golem と shem」の節へリンクする（[root ADR 0704](https://github.com/tett23/golem/blob/main/docs/adr/0704-keep-the-specification-out-of-the-readme.md)）。
- `README.md` の 105 行目の確かめ方を、「Aleph の設定の画面に出るパスが `~/.local/bin/golem` であることを確かめ、`shasum -a 256 ~/.local/bin/golem` の値をアーカイブの `golem` の値と比べる」に直す。
- `docs/roadmap.md` の 272 行目の手順に、`~/.local/bin/golem` を Aleph の設定で選ぶ段を足す。

## 実装しないこと

- [root ADR 0593](https://github.com/tett23/golem/blob/main/docs/adr/0593-distribute-font-approval-cli.md) の本文を直すこと。コミットした ADR は変えない。A1 の「`~/.local/bin/golem` を使い」は、設定で選んだうえで使うことと読み、手順は roadmap に書く。
- Aleph の探す順を変えること。Aleph の決定（[tett23/aleph ADR 0008](https://github.com/tett23/aleph/blob/main/docs/adr/0008-golem-and-shem-binaries.md)）に属する。
- 外部承認に対応したリリースを作ること。

## 不変条件

なし。
README と roadmap の文を直すだけで、振る舞いを決めない。

## 受けいれ条件

- A1: `grep -n 'このパスの実行ファイルを起動する' README.md` が何も返さない。
- A2: README の「Aleph のフォントの外部承認」の節が、Aleph の仕様書の「Golem と shem」の節へリンクし、探す順の列挙を持たない。
- A3: メンテナーが、Aleph の本番版の設定で `~/.local/bin/golem` を選び、設定の画面に出るパスが `~/.local/bin/golem`（ホームディレクトリを展開した絶対パスで出るかは未確認）を指すことを確かめる。

## テスト設計

- A1 と A2 は、変更のプルリクエストで `grep` と目視で確かめる。README の文だけの変更なので、自動のテストは足さない。
- A3 は手で確かめる。[root ADR 0593](0593-distribute-font-approval-cli.md) の A1 から A3 を確かめるときに一緒に行い、記録を `docs/audits/` に残す。

## トレードオフ

README から探す順を除くと、読み手は Aleph の仕様書を開かないと、なぜ設定で選ぶ必要があるかを知らない。
その代わり、Aleph が探す順を変えても Golem の README を直さずに済む。
README に探す順を書き写すと、今回と同じ食い違いがまた起こる。

## 参考文献

- [tett23/aleph ADR 0008](https://github.com/tett23/aleph/blob/main/docs/adr/0008-golem-and-shem-binaries.md)
- [tett23/aleph ADR 0112](https://github.com/tett23/aleph/blob/main/docs/adr/0112-reload-golem-and-shem-binaries.md)
- [Aleph の `process.rs`（`9c02f2a`）](https://github.com/tett23/aleph/blob/9c02f2ae7b9ecf9e5267b3bfdb8ba4a831af21e7/src-tauri/src/process.rs)
- [root ADR 0593](https://github.com/tett23/golem/blob/main/docs/adr/0593-distribute-font-approval-cli.md)
- [root ADR 0704](https://github.com/tett23/golem/blob/main/docs/adr/0704-keep-the-specification-out-of-the-readme.md)
