# ADR 0704: README に仕様書の内容を書かない

Status: accepted

## 文脈

README.md は、Usage の節に CLI のコマンドの表と、原稿の記法、設定、diagnostics、出力の振る舞いを書いていた。
コミット `1795812` の README.md は 1447 行あり、Usage の節だけで約 430 行あった。
その内容は、[docs/specifications.md](../specifications.md)、[docs/markup.md](../markup.md)、[docs/diagnostics.md](../diagnostics/diagnostics.md) と重なる。
仕様書の「CLI」の節は、README と同じコマンドの表を持つ。

重なりが増え続けるのは、手順がそう求めているからである。
CONTRIBUTING.md の「変更の流れ」の 4 と「ドキュメント」の節は、ADR で仕様が変わったら、同じプルリクエストで仕様書と README を更新すると定めている。
開発者のマニュアルの「ドキュメントの決まり」の章も同じことを書く。
そのため、仕様を変える ADR を実装するたびに、同じ振る舞いが二か所に書かれる。
二か所に書くと、片方だけを直したときに食い違い、どちらが正しいかを README から判断できない。

メンテナーは 2026-12-13 に、README に仕様書が書く内容を書かないと決めた。

## 実装すること

1. README.md に書くものを、次の四つに限る。
   - Golem が何かの短い説明と、仕様書、記法、用語、ロードマップ、互換の約束、マニュアル、見本への案内。
   - 導入の手順（配布物の取得と検証、置き方、ソースからのビルド）。
   - 最初の使い方（`golem new` から `golem build` まで）と、仕様書へのリンク。
   - 開発の手順（Git のフック、ビルドとテスト、ゴールデン、生成したモジュール、マニュアル、CI のジョブ、リリース）。
2. コマンド、オプション、原稿の記法、設定、diagnostics、出力、`golem.wasm` の ABI の振る舞いは、仕様書（`docs/specifications.md`、`docs/markup.md`、`docs/diagnostics.md`、`docs/<モジュール>/specifications.md`）にだけ書く。
   README は、それらの節へリンクする。
3. CONTRIBUTING.md と CONTRIBUTING.en.md の「変更の流れ」の 4 と「ドキュメント」の節を、次の形に直す。
   仕様が変わったら、同じプルリクエストで仕様書を更新する。
   README は、1 の範囲（導入、最初の使い方、開発の手順）が変わったときに、同じプルリクエストで更新する。
4. 開発者のマニュアルの「ドキュメントの決まり」の章（`manual-dev/part2/10-docs.gm`）と第二部の冒頭（`manual-dev/part2/00-part.gm`）を、3 と同じ形に直す。
5. README.md から、仕様書と重なる記述を削る。

## 実装しないこと

- README の内容をスクリプトで検査すること。
  仕様書と重なるかは文の意味で決まり、行や語の一致では判定できない。
  レビューで確かめる。
- CI の各ジョブの説明を README から仕様書へ移すこと。
  仕様書と一部重なるが、`cabal sdist` の検査（[ADR 0452](0452-check-the-file-lists-of-the-packages-with-cabal-sdist-in-ci.md)）のように仕様書が書かない手順を含む。
  移すかどうかは、別の ADR で決める。
- 既存の ADR が README に書くと定めた開発の手順（[ADR 0452](0452-check-the-file-lists-of-the-packages-with-cabal-sdist-in-ci.md) の `build` ジョブの説明、[ADR 0680](0680-update-adr-guard-to-v0.14.0.md) の adr-guard のバージョン）を消すこと。
  これらは 1 の開発の手順に入る。

## 不変条件

なし。
文書に何を書くかを決める ADR であり、どの入力でも成り立つ性質を、テストの述語として書けない。

## テスト設計

自動のテストは足さない。
次のことを、実装のプルリクエストで確かめる。

- T1: `tools/textlint` の docs の設定で README.md と CONTRIBUTING.md を検査し、報告がない。
- T2: README.md から仕様書へのリンクのアンカー（`#cli`、`#golem-wasm`）が、仕様書の見出しに当たる。
- T3: CONTRIBUTING.md、CONTRIBUTING.en.md、`manual-dev/` に、仕様が変わったら README を更新するという記述が残っていない。
- T4: README の Usage の節から削った段落が参照していた ADR（128 件）が、どれも ADR 以外の `docs/` の文書から参照されている。

## トレードオフ

README だけを読む人は、機能の全体を知るために仕様書を開く必要がある。
仕様書は 1 万行を超え、README の Usage の節より探しにくい。
README から仕様書の節へ直にリンクすることで補う。

自動の検査を置かないので、レビューで見落とせば、仕様が README に戻る。
README を更新させていた手順のほうを直すことで、戻す理由をなくす。
