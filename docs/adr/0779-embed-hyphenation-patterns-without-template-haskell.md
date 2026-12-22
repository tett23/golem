# ADR 0779: 分綴のパターンを、Template Haskell でなく、生成してコミットしたモジュールで埋め込む

Status: accepted-pending

## 文脈

golem のソースを、GHC のほかに mimoid でもコンパイルして動かすことを目指す。
mimoid は、Haskell を含むいくつかの言語を読み、実行ファイルを作るコンパイラである。

golem が使う GHC の拡張のうち、Template Haskell は、コンパイル中に Haskell のコードを実行する。
mimoid で支えるには、Haskell の評価器と、GHC の構文木のライブラリが要る。
一方で、golem が Template Haskell を使うのは、分綴のパターンのファイルを埋め込む所だけである。

指示者は、2026-12-22 に、mimoid では Template Haskell を支えず、golem の埋め込みを専用の仕組みに置き換えると決めた。
この ADR は、その仕組みを決める。
mimoid が支える拡張は、`tett23/mimoid ADR 0183` で決める。

## 調査した事項

調べた版は、golem の [22a95e2](https://github.com/tett23/golem/commit/22a95e26a28d63637f7709bf3b1bc9136aaeb898) と mimoid の `469abcf`、GHC 9.10.3 である。

### 今の埋め込み

Template Haskell を使うのは、golem-layout の次の 8 モジュールである。
`Golem.Layout.Hyphenation` の下の、`De1996`、`EnGb`、`EnUs`、`Es`、`Fr`、`It`、`Nl`、`Pt` である。
[`EnUs`](https://github.com/tett23/golem/blob/22a95e26a28d63637f7709bf3b1bc9136aaeb898/modules/golem-layout/src/Golem/Layout/Hyphenation/EnUs.hs) は splice を直接に書き、ほかの 7 つは [`Golem.Layout.Hyphenation.Embed`](https://github.com/tett23/golem/blob/22a95e26a28d63637f7709bf3b1bc9136aaeb898/modules/golem-layout/src/Golem/Layout/Hyphenation/Embed.hs) の `embedText` を使う。
どちらも、`addDependentFile` でファイルを依存に加え、中身を一つの文字列リテラルにする。

埋め込むファイルは、[`modules/golem-layout/data/hyphenation/`](https://github.com/tett23/golem/tree/22a95e26a28d63637f7709bf3b1bc9136aaeb898/modules/golem-layout/data/hyphenation) の `.pat.txt` と `.hyp.txt` の 12 個で、合わせて 495,667 バイト、69,683 行である。
どのファイルも改行で終わり、制御文字、`\`、`"` を含まない。

golem の製品の 348 モジュールのうち、import をたどってこの 8 モジュールに依存するものは、自分を含めて 32 個である。
`template-haskell` に依存するパッケージは [golem-layout](https://github.com/tett23/golem/blob/22a95e26a28d63637f7709bf3b1bc9136aaeb898/modules/golem-layout/golem-layout.cabal#L81) だけである。

### 今ある、生成してコミットする仕組み

golem は、`VERSION`、[`docs/diagnostics/`](https://github.com/tett23/golem/tree/22a95e26a28d63637f7709bf3b1bc9136aaeb898/docs/diagnostics) の文書、参考文献のスタイルの宣言を、[`scripts/gen-embedded.sh`](https://github.com/tett23/golem/blob/22a95e26a28d63637f7709bf3b1bc9136aaeb898/scripts/gen-embedded.sh) が生成したモジュールで埋め込む（[root ADR 0203](0203-generated-modules-instead-of-template-haskell-in-golem-driver.md)、[root ADR 0434](0434-split-evaluation-from-golem-driver.md)、[root ADR 0470](0470-bibliography-styles-by-name-and-by-declaration.md)）。
[CI の `build` ジョブ](https://github.com/tett23/golem/blob/22a95e26a28d63637f7709bf3b1bc9136aaeb898/.github/workflows/ci.yml#L722-L726) は、`tests-rest-a` のランナーで生成し直し、差分が無いことを確かめる。

[root ADR 0203](0203-generated-modules-instead-of-template-haskell-in-golem-driver.md) は、golem-layout の `EnUs` を対象から外した。
wasm の GHC でも Template Haskell が通ったからである。
[root ADR 0276](0276-hyphenate-words-by-the-patterns-of-their-language.md) は、ほかの 7 言語も `EnUs` と同じ形で、コンパイルのときに埋め込むと決めた。

今の生成物は、ファイルの 1 行を一つの文字列リテラルにし、そのリストを `T.intercalate "\n"` で結ぶ。
この形をドイツ語のパターン（36,709 行）に使うと、GHC のコンパイルは 240 秒で終わらなかった。
ほかの作業で負荷の高いマシンで計ったので、時間は目安である。

### 一つのリテラルにする形の試作

Haskell 2010 の、行をまたぐ文字列リテラルを使う形を試した。

```haskell
patternsText :: Text
patternsText =
  T.pack
    "\
    \.ach4\n\
    \.ad4der\n\
    \"
```

結果は次のとおりである。

| 見たもの | 結果 |
| --- | --- |
| 生成した 8 モジュールの大きさ | 1,055,828 バイト（ドイツ語が 565,618 バイト） |
| 埋め込んだ文字列を UTF-8 で書き出したもの | GHC でも mimoid でも、12 ファイルの全てが元とバイト単位で一致した |
| ドイツ語のモジュールの `.o` の大きさ | 273,488 バイト（Template Haskell では 273,480 バイト） |
| ドイツ語のモジュールの GHC の CPU 時間 | 約 0.17 秒（Template Haskell では約 0.27 秒） |
| `-Wall` の警告 | 無い |
| GNU awk と macOS の awk での生成物 | 一致した |

確かめたのは、生成したモジュールだけである。
golem-layout のパッケージの全体は組んでいない。

## 実装すること

### 生成するモジュール

8 言語のそれぞれに、`Golem.Layout.Hyphenation.<言語>.Embedded` を生成してコミットする。
このモジュールは、`.pat.txt` の中身を `patternsText :: Text` で公開する。
`.hyp.txt` がある `EnGb`、`EnUs`、`Nl`、`Pt` では、その中身を `exceptionsText :: Text` でも公開する。

生成は [`scripts/gen-embedded.sh`](https://github.com/tett23/golem/blob/22a95e26a28d63637f7709bf3b1bc9136aaeb898/scripts/gen-embedded.sh) に足す。
生成したモジュールの先頭の注釈には、生成したスクリプトの名前、元のファイルのパス、その言語の `LICENSE-hyph-*.txt` のパスを書く。
中身は、試作の形の、行をまたぐ一つの文字列リテラルにする。
ファイルの 1 行の変更は、生成したモジュールの 1 行の変更になる。

`\` と `"` の逃がしかたと、制御文字を行の番号つきで拒むことは、今の生成と同じにする。
どれか一つの入力が誤っていれば、どのモジュールも書き換えない。

今ある `VERSION`、diagnostics の文書、参考文献のスタイルの生成物の形は変えない。

### 言語ごとのモジュール

8 つの言語のモジュールは、splice の代わりに、生成したモジュールの値を使う。
たとえば `De1996` は次のようになる。

```haskell
german :: Patterns
german = parsePatterns 2 2 Embedded.patternsText
```

公開する名前と型は変えない。
言語のモジュールの説明にある「コンパイルのときに埋め込む」という文は、生成したモジュールを使うという文に直す。

`Golem.Layout.Hyphenation.Embed` を消す。
golem-layout の `build-depends` から `template-haskell` を除く。
生成した 8 モジュールを、golem-layout の `exposed-modules` に足す。
テストが中身を直接に確かめるためで、`Golem.Driver.Version.Embedded` と同じ扱いである。

### ビルドのやり直し

パターンのファイルを変えたら、[`scripts/gen-embedded.sh`](https://github.com/tett23/golem/blob/22a95e26a28d63637f7709bf3b1bc9136aaeb898/scripts/gen-embedded.sh) を走らせ、生成したモジュールも同じ変更でコミットする。
Cabal と GHC は、生成したモジュールをふつうのソースとして追うので、`addDependentFile` は要らない。

生成し直すのを忘れたときは、ビルドは古い中身で成功する。
この誤りは、テストと CI で見つける。

`.txt` のファイルは、生成の入力と、テストと、ライセンスの確認のために残す。
`extra-source-files` の指定も残す。

### CI と文書

CI の次の所に、生成した 8 モジュールを足す。

- `build` ジョブの、生成し直して差分を確かめる段
- `format` ジョブの、fourmolu と hlint の対象外の一覧
- [`scripts/ci/test.sh`](https://github.com/tett23/golem/blob/22a95e26a28d63637f7709bf3b1bc9136aaeb898/scripts/ci/test.sh) の、この二つの一覧を確かめる検査

次の文書を直す。

- [`docs/specifications.md`](https://github.com/tett23/golem/blob/22a95e26a28d63637f7709bf3b1bc9136aaeb898/docs/specifications.md): 埋め込みの説明に golem-layout を足し、golem のどのパッケージも Template Haskell を使わないと書く。
- [`README.md`](https://github.com/tett23/golem/blob/22a95e26a28d63637f7709bf3b1bc9136aaeb898/README.md)、[`CONTRIBUTING.md`](https://github.com/tett23/golem/blob/22a95e26a28d63637f7709bf3b1bc9136aaeb898/CONTRIBUTING.md)、[`CONTRIBUTING.en.md`](https://github.com/tett23/golem/blob/22a95e26a28d63637f7709bf3b1bc9136aaeb898/CONTRIBUTING.en.md): 生成し直す対象に、分綴のパターンを足す。
- [`modules/golem-layout/data/hyphenation/README.md`](https://github.com/tett23/golem/blob/22a95e26a28d63637f7709bf3b1bc9136aaeb898/modules/golem-layout/data/hyphenation/README.md): ファイルを変えたときの手順に、生成を足す。
- [`cabal.project.wasm`](https://github.com/tett23/golem/blob/22a95e26a28d63637f7709bf3b1bc9136aaeb898/cabal.project.wasm): golem-layout の Template Haskell に触れた注釈を直す。
  設定の値は変えない。

### 前の ADR との関係

採択したら、次の二つの ADR のステータスの行に、この ADR が決め直した所を書く。

- [root ADR 0203](0203-generated-modules-instead-of-template-haskell-in-golem-driver.md): golem-layout の `EnUs` の Template Haskell を変えないという決定を置き換える。
- [root ADR 0276](0276-hyphenate-words-by-the-patterns-of-their-language.md): 言語のモジュールの埋め込みの方法を置き換える。
  言語の選びかたとパターンの中身は変えない。

## 実装しないこと

- パターンの中身と、分綴の結果を変えること。
- 今ある生成物の形を、行をまたぐリテラルに変えること。
- golem のほかの部分を mimoid に合わせて変えること。

## 型とデータ構造

```haskell
-- Golem.Layout.Hyphenation.De1996.Embedded, .Es, .Fr and .It
patternsText :: Text

-- Golem.Layout.Hyphenation.EnGb.Embedded, .EnUs, .Nl and .Pt
patternsText :: Text
exceptionsText :: Text
```

## CLI の呼び出しとヘルプ

`golem` のコマンドとヘルプは変わらない。
生成のコマンドも、今と同じである。

```
sh scripts/gen-embedded.sh
```

## 不変条件

- I1: 生成した各定数を UTF-8 で書き出したものは、元のファイルとバイト単位で等しい。
- I2: コミットした生成物は、[`scripts/gen-embedded.sh`](https://github.com/tett23/golem/blob/22a95e26a28d63637f7709bf3b1bc9136aaeb898/scripts/gen-embedded.sh) を走らせた結果とバイト単位で等しい。
- I3: 8 言語の `Patterns` の値は、この変更の前と等しい。
- I4: golem のどの cabal ファイルも `template-haskell` に依存せず、どのモジュールも `TemplateHaskell` を宣言しない。
- I5: 生成が失敗したとき、コミットした生成物は一つも変わらない。

| 入力 | 期待 | 不変条件 |
| --- | --- | --- |
| 改行で終わるファイル | 最後の改行まで一致する | I1 |
| 改行で終わらないファイル | 改行を足さない | I1 |
| 空のファイル | 空の文字列 | I1 |
| `ß` や `é` を含む行 | 同じバイト列 | I1 |
| `\` と `"` を含む行 | 同じバイト列 | I1 |
| 数字で始まる行 | 前の行の逃がしと混ざらない | I1 |
| 空の行 | 改行だけが入る | I1 |
| タブを含む行 | 行の番号つきの誤り | I5 |
| 入力のファイルが無い | 誤り | I5 |

## 受けいれ条件

- A1: golem-layout のテストが、12 個の定数と元のファイルの一致を確かめて通る。
- A2: 今ある分綴のテスト（各ファイルの SHA-256 を確かめる `F6` を含む）が、期待の値を変えずに通る。
- A3: CI の `build` ジョブが、生成し直して差分が無いことを確かめて通る。
- A4: CI の wasm のジョブが通り、ネイティブとの出力の比較に違いが無い。
- A5: 生成した 8 モジュールと `Golem.Layout.Hyphenation` を mimoid でコンパイルし、A1 と同じ一致を手元で確かめる。
  `Golem.Layout.Hyphenation` に要る mimoid の機能がそろうまでは、生成した 8 モジュールだけで確かめる。

## テスト設計

- golem-layout のテストに、`root ADR 0779 I1: the embedded patterns are the files byte for byte` を足す。
- 同じテストに、`root ADR 0779 I3: every bundled language hyphenates as before` を足す。
  言語ごとに数語の分綴の位置を、変更の前の golem で求めた定数と比べる。
- [`scripts/ci/test.sh`](https://github.com/tett23/golem/blob/22a95e26a28d63637f7709bf3b1bc9136aaeb898/scripts/ci/test.sh) で、生成したモジュールの先頭が、元のファイルと `LICENSE-hyph-*.txt` のパスを含むことを確かめる。
- [`scripts/ci/test.sh`](https://github.com/tett23/golem/blob/22a95e26a28d63637f7709bf3b1bc9136aaeb898/scripts/ci/test.sh) に、`root ADR 0779 I2`（CI の段と対象外の一覧が 8 モジュールを含む）と、`root ADR 0779 I4`（cabal ファイルとソースの検索）を足す。
- 同じスクリプトに、表の入力を一時的な木に置いて生成を走らせる `root ADR 0779 I1` と `root ADR 0779 I5` を足す。

## トレードオフ

### 増える大きさ

リポジトリには、約 1.06 MB の生成物が増える。
sdist には、元のファイルと生成物の両方が入る。
`golem` の実行ファイルに入る文字列は、今と同じである。

### mimoid が `$(embedText ...)` を特別に扱う案

mimoid が、`embedText` の splice の形だけを見分けて、ファイルを読む案がある。
golem の 7 モジュールは変えずに済む。
しかし、`EnUs` の形も別に見分ける必要があり、GHC の意味と違う偽の Template Haskell を mimoid が持つことになる。
`Embed.hs` は Template Haskell のライブラリを import するので、それも特別に扱う必要がある。

### ビルドのときに生成する案

Cabal の `build-type: Hooks` か `Custom`、または前処理のコマンドで、ビルドのたびに生成する案がある。
生成物をコミットせずに済み、忘れることも無い。
しかし、mimoid は Cabal のビルドを実行しないので、mimoid のために同じ生成を別に走らせることになる。
wasm のクロスコンパイルでは、生成のプログラムをビルドの環境で動かす設定も要る。

### 実行のときにファイルを読む案

埋め込みをやめて、実行のときに読む案がある。
生成が要らない。
しかし、`golem` の実行ファイル一つで動くことと、ファイルの無い wasm で動くことが壊れる。

### C の配列にする案

パターンを C の配列にして、FFI で読む案がある。
GHC のコンパイルは最も軽い見込みである。
しかし、mimoid の C の関数の呼び出しはまだ無く、純粋な値を読むために番地と長さを扱うことになる。

### `MultilineStrings` を使う案

GHC 9.12 からの `MultilineStrings` なら、生成したモジュールが読みやすくなる。
golem の GHC は 9.10.3 なので、使えない。

## 参考文献

- [Haskell 2010 Report: 2.6 Character and String Literals](https://www.haskell.org/onlinereport/haskell2010/haskellch2.html)
- [GHC 9.10.3 User's Guide: Template Haskell](https://downloads.haskell.org/ghc/9.10.3/docs/users_guide/exts/template_haskell.html)
