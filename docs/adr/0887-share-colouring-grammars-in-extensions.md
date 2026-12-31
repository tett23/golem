# ADR 0887: 同梱しない言語の色分けの文法を `extensions/grammars/` で配る

Status: accepted-pending

## 文脈

[root ADR 0873](0873-read-colouring-grammars-at-run-time.md) は、コードの色分けの文法（`.hpeg`）を実行時に読むと決めた。
実行ファイルに同梱する言語は、第二段では 45 件に限る。
残りの 105 件は、使う人が文法のファイルをプロジェクトに置き、`style.toml` の `[code.grammars]` に書いて足す。

しかし、0873 は、その文法を手に入れる場所を決めていない。
今のままでは、使う人がそれぞれ同じ言語の文法を書くことになる。

採択のとき、メンテナーは、golem のプラグインの置き場所か独立したリポジトリに文法を置き、Aleph から参照させる方針を示した。
`style.toml` の項目が増えることは問題ないとした。
色分けが要る人は TOML を読み書きできるからである。

この ADR は、文法を配る場所、golem との版のそろえ方、受け入れの決まりを決める。
Aleph の画面と操作は [tett23/aleph ADR 0373](https://github.com/tett23/aleph/blob/main/docs/adr/0373-add-colouring-grammars-from-the-problem-list.md) の提案で決める。

## 調査した事項

golem は `b2d94205a`、Aleph は `a417c645` のソースで確かめた。

### 見本の置き場所

- 利用者が選んでプロジェクトに写す見本は、`extensions/` に集めてある（[root ADR 0604](0604-gather-samples-in-extensions-and-add-kunojiten.md)）。前にあった `plugins/` は、このとき `extensions/` に移した。
- `.emet` の見本には配布の仕組みが無く、手で写す（[extensions/README.md](https://github.com/tett23/golem/blob/b2d94205a/extensions/README.md#L14)）。
- リリースのアーカイブには、エディタ向けの構文の定義が `share/golem/editors/` に入る（[package.sh](https://github.com/tett23/golem/blob/b2d94205a/scripts/release/package.sh#L54-L62)）。`extensions/` は入らない。

### レシピの目録

[root ADR 0669](0669-emet-recipes.md) の `extensions/recipes.toml` は、Emet の見本の用途、ライセンス、SHA-256 を持つ。
読み込みと複製の関数は [Recipes.hs](https://github.com/tett23/golem/blob/b2d94205a/modules/golem-emet/src/Golem/Emet/Recipes.hs#L61-L183) にある。
しかし、この関数を呼ぶのはテストだけで、`golem` のコマンドからは使えない。
目録に知らない項目があると、読み込みはエラーになる。

Aleph のレシピの一覧は、この目録を読まず、[Aleph のソースに書いた仮の中身](https://github.com/tett23/aleph/blob/a417c645/src-tauri/src/publication_library.rs#L598-L655) を返す。

### 版の決まり方

- golem が使う peg-hs は、`cabal.project` がコミットで固定する（[cabal.project](https://github.com/tett23/golem/blob/b2d94205a/cabal.project#L10-L14)）。`.hpeg` の記法は、この固定を変えたときにだけ変わる。
- Aleph は、同梱する golem をタグとアーカイブの SHA-256 で固定する（[tools.versions](https://github.com/tett23/aleph/blob/a417c645/tools.versions)）。
- Aleph は、golem のマニュアルも同じタグから取る（[bundle-tools.sh](https://github.com/tett23/aleph/blob/a417c645/scripts/bundle-tools.sh#L187-L192)）。

## 実装すること

### 1. 置き場所

文法は、golem のリポジトリの `extensions/grammars/<名前>.hpeg` に置く。
`<名前>` は [資料の一覧](../research/highlight-language-sources.md) の名前とし、`[code.grammars]` に書くキーの見本にもなる。
一つの言語は一つのファイルで完結する。
0873 が、取り込めるものを組み込みの `Kinds.hpeg` に限るからである。

文法ごとに、見本のコードと期待する字句を `extensions/grammars/test/` に置く。
`extensions/README.md` と英語版に、文法の表と使い方を足す。

`extensions/recipes.toml` には載せない。
一つのファイルで完結するので依存を解く必要が無く、改変の検査はアーカイブの SHA-256 で足りる。

### 2. 配り方

リリースのネイティブのアーカイブに、`share/golem/grammars/` を足す。
中身は、`extensions/grammars/` のすべての `.hpeg` と、golem の `LICENSE` である。
1 件を 0873 の見積もりの 7 KB とすると、105 件がそろっても 0.8 MB に届かない見込みである。
実行ファイルには組み込まないので、0873 の 13 MB の上限には数えない。

使う人は、ファイルをプロジェクトに写し、`[code.grammars]` に一行を書く。
アーカイブを使わない人は、使っている golem と同じタグの GitHub から写す。

0873 のパスの決まりは変えない。
golem が読むのは、これまでどおりプロジェクトの中のファイルだけである。
文法が原稿と一緒に保管されるので、同じ版の golem で組めば、後でも別のマシンでも同じ色になる。

### 3. 版のそろえ方

文法には版の番号を付けず、golem のタグを版とする。
CI は、すべての文法を同じコミットの golem で読み、見本の字句を確かめる。
したがって、あるタグの文法は、同じタグの golem で必ず読める。

peg-hs の固定か `Kinds.hpeg` の変更で、文法を直さなければ読めなくなったときは、互換性を壊す変更として扱う。
同じプルリクエストで文法を直し、リリースノートに、写した文法を替える必要があることを書く。

本に写した文法が古いか新しすぎて読めないとき、0873 のとおり、文法のファイルの行と桁にエラーが出る。
そのメッセージの終わりに、次の文を続ける。

```text
この文法は golem <版> で読めません。golem と一緒に配られた文法なら、同じ版のものに替えてください
```

色なしで組み続ける形にはしない。
版を上げただけで本の見た目が黙って変わるからである。

### 4. 書く人と受け入れの決まり

文法は、その言語を使いたい人が書き、プルリクエストで寄せる。
メンテナーは受け入れを判断するが、105 件をそろえる約束はしない。
受け入れた後の不具合は、ほかの見本と同じく golem の issue で扱う。

寄せる文法には、[root ADR 0856](0856-colour-code-with-peg-hs-grammars.md) の 6 節の決まりをそのまま当てる。
公式の仕様と文書だけから書き、ほかの道具の定義は、ライセンスを問わず、見ることも写すこともしない。
プルリクエストには、参照した文書の一覧と、ほかの道具の定義を見ていないことを書く。
書いた人がこれを言えない文法は受け入れない。

ファイルの初めには、次の三つをコメントで書く。

```text
# SPDX-License-Identifier: MIT
# Copyright (c) <年> <書いた人>
# Source: <公式の文書の名前、版、URL>
```

CI は三つの行があることを確かめる。
定義を写していないことは CI では確かめられないので、レビューで資料と照らす。

この決まりが及ぶのは、golem のリポジトリに入る文法だけである。
使う人が自分の本にだけ置く文法のライセンスは、golem は検査しない。

### 5. 最初の一件

`nim` を最初に置き、写して組むまでの手順を確かめる。
もとにする資料は、[Nim Manual](https://nim-lang.org/docs/manual.html) の字句の章である。

### 6. [root ADR 0873](0873-read-colouring-grammars-at-run-time.md) の変更

0873 の 3 節の「第二段の残りの 105 件は、golem では書かない」を、「golem に同梱せず、寄せられたものを `extensions/grammars/` に置く」に替える。
3 節のほかの決まり（パス、取り込み、ネットワーク、同梱へ移す条件）は変えない。
4 節の表の、文法の誤りのメッセージに、上の一文を補う。

## 実装しないこと

- 文法を取得する `golem` のコマンドは作らない。
- プロジェクトの外の文法は読まない。
- wasm のアーカイブには文法を入れない。
- 文法ごとの版の番号と、古い文法を新しい記法に直す道具は作らない。

## 不変条件

- I1: `extensions/grammars/` のどの文法も、同じコミットの golem が `[code.grammars]` から誤りなく読める。
- I2: どの文法でも、見本の字句の文字をつなぐと見本と一致し、字句は期待するものと一致する。
- I3: どの文法も、4 節の三つの行を持つ。
- I4: アーカイブの `share/golem/grammars/` の `.hpeg` は、`extensions/grammars/` のものと名前も中身も一致する。
- I5: 読めない文法のエラーは、golem の版と、同じ版の文法に替える案内を含む。

| 入力 | 期待 | 不変条件 |
| --- | --- | --- |
| 文法が一つ | 読めて、アーカイブに入る | I1, I4 |
| 見本の無い文法 | CI が失敗する | I2 |
| `Source` の行が無い文法 | CI が失敗する | I3 |
| `Kinds.hpeg` に無い種類を使う文法 | 行と桁にエラーと案内 | I5 |

## 受けいれ条件

- A1: 空のプロジェクトにアーカイブの `nim.hpeg` を写し、`[code.grammars]` に一行を足すと、`nim` のコードに色が付き、G04109 が出ない。

## テスト設計

I1 と I2 は、golem-highlight に新しいテストのスイートを作って確かめる。
今のスイートは上限の 60 秒に近いので（0873）、そこには足さない。
I3 と I4 は `scripts/ci/test.sh` と `scripts/release/test.sh`、I5 は golem-evaluate のテストで確かめる。
A1 は、アーカイブを展開して組むテストにする。

## 案の比較

| 案 | 判断 |
| --- | --- |
| `extensions/grammars/` に置く | 採る。文法と golem が同じコミットで検査され、版の対応表が要らない |
| 独立したリポジトリに置く | golem のリリースを待たずに文法を直せる。代わりに、対応する golem の版の記録、別の CI とリリース、Aleph の固定の行が要る |
| 0669 の目録に載せる | 形は使えるが、読む製品の経路が無く、SHA-256 の検査がアーカイブと重なる |
| プロジェクトの外の文法を参照する | 写す手間は無い。別のマシンや後の版で色が変わりうるうえ、0873 のパスの決まりを変えることになる |

## トレードオフ

- 文法だけの直しも、次の golem のリリースまでアーカイブに入らない。急ぐ人は GitHub から写せるが、版の対応は保証されない。
- 寄せられる文法の数だけ、golem のレビューと CI が増える。負担が大きくなれば、独立したリポジトリに移せる。本に写した文法は、移した後も変わらず使える。
- 本に写した文法は、自動では新しくならない。色を変えないための代わりである。
- 誰も書かない言語には、色が付かないままである。

## 参考文献

- [root ADR 0604: 見本の関数とプラグインを extensions/ にまとめ、くの字点の命令を足す](0604-gather-samples-in-extensions-and-add-kunojiten.md)
- [root ADR 0669: 組み込んだ Emet で実用レシピを検査する](0669-emet-recipes.md)
- [root ADR 0856: コードの色分けを peg-hs の文法から生成し、skylighting を外す](0856-colour-code-with-peg-hs-grammars.md)
- [root ADR 0873: 色分けの文法を実行時に読み、使う人の少ない言語はプロジェクトに足せるようにする](0873-read-colouring-grammars-at-run-time.md)
- [色分けの文法のもとにする資料の一覧](../research/highlight-language-sources.md)
