# ADR 0615: golem-eval を一つのパッケージのまま保ち、値の核の境を CI で守る

Status: accepted-pending

## 文脈

[ロードマップ](../roadmap.md)の「未決事項」に、「golem-eval の責務」という項目がある。
golem-eval は、式文脈の評価、ファイル内評価、プラグインと Emet の関数の呼び出しを抱えている。
この項目は、golem-eval をこのまま広げるか、関数の呼び出しなどの責務を別のパッケージに分けるかを問う。
この ADR は、この項目を決める。

問いの出どころは [root ADR 0162](0162-calling-emet-functions-from-gm.md) である。
0162 は、Emet の関数の表を golem-eval の `EvalContext` に置き、型を golem-eval に、中身を作る側を golem-eval の外に置くと決めた。
同じ ADR の「決めたことの記録」と「メンテナーが決めること」の 8 は、golem-eval を後で広げるか、責務を分ける可能性を残した。
この ADR は、その可能性に答えを出す。
メンテナーは、この問いをまだ決めていない。
この ADR は、下の「実装すること」の決定を推奨し、メンテナーが決めることを末尾の節にまとめる。

パッケージの分け方には、すでにいくつかの決まりがある。
[root ADR 0173](0173-rc4-refactoring.md) は、モジュールと関数を行数ではなく責務で分けると決めた。
これまでにパッケージを分けた ADR（[root ADR 0114](0114-sp-in-a-length-package.md)、[root ADR 0192](0192-split-pdf-typesetting-from-golem-driver.md)、[root ADR 0434](0434-split-evaluation-from-golem-driver.md)）は、どれも、ある使い手の依存の閉包を縮めるか、責務の混ざりを解くという具体の理由を持つ。
パッケージを分けるときは、窓口のモジュール（ほかのモジュールの名前を再 export するだけのもの）を置かず、使う側が定義したモジュールを直に import する（[root ADR 0497](0497-split-flow-style-and-file-by-responsibility.md)）。
テストスイートが依存してよい golem-\* は、そのパッケージのライブラリの依存の閉包にあるものと、golem-test-support と golem-doc-gen に限る（[root ADR 0494](0494-no-golem-dependency-only-in-tests.md)）。
`src` には、テストのためだけのコードを置かない（[root ADR 0495](0495-no-src-code-only-for-tests.md)）。

## 調査した事項

調べたコミットは、ローカルの main の [d1c48f0b6](https://github.com/tett23/golem/commit/d1c48f0b6469225ad47fc21ae5baec72c272a783) である。
このコミットは、この ADR を書いた時点で origin にまだ push していない。
この ADR のリンクは、push した後に開ける。
数は、下に示すコマンドを worktree で動かして出した。
ビルドは動かしていない。

### golem-eval の大きさと中身

golem-eval のライブラリは 20 のモジュール（`exposed-modules` が 16、`other-modules` が 4）、10,122 行である。

```sh
find modules/golem-eval/src -name '*.hs' | xargs wc -l | sort -n
```

大きいモジュールは、`Golem.Eval.File.Block`（3,088 行）、`Golem.Eval.File.Inline`（2,159 行）、`Golem.Eval.Expr`（578 行）である。
`Golem.Eval.File.*` の八つのうち七つは、[root ADR 0497](0497-split-flow-style-and-file-by-responsibility.md) が 2026-12-02 に `Golem.Eval.File` を責務で分けてできた。
残りの `Golem.Eval.File.Drawing` は、2026-12-05 に [root ADR 0579](0579-draw-emet-gradient-paths-from-ir.md) の実装で別に足された。

golem-eval のライブラリの行数は、タグごとに次のとおり増えた。

| タグかコミット | モジュール | 行 |
| --- | --- | --- |
| v0.1.0-rc1 | 4 | 1,111 |
| v0.1.0-rc2 | 7 | 2,155 |
| v0.1.0-rc3 | 7 | 2,946 |
| v0.1.0-rc4 | 9 | 4,602 |
| d1c48f0b6 | 20 | 10,122 |

```sh
for ref in $(git tag --sort=creatordate | tail -6) HEAD; do
  git ls-tree -r --name-only $ref -- modules/golem-eval/src | grep '\.hs$' |
    while read f; do git show $ref:$f | wc -l; done | awk '{s+=$1} END{print s}'
done
```

### golem-eval の中の import の向き

この ADR では、golem-emet と golem-plugin（ライブラリとテストスイート）が import する golem-eval のモジュールと、それらが golem-eval の中で import するモジュールを辿って閉じた集まりを、**値の核**と呼ぶ。
golem-emet と golem-plugin が import するのは `Value`、`Expr`、`Functions`、`Number`、`Analysis` である（「外から golem-eval のどこを使うか」）。
`src` の各モジュールの `import Golem.*` の行を拾って辿ると、値の核は次の七つになる。
ほかの golem-eval のモジュールを import しないモジュール（`Settings`、`Paths`、`RegexStyle`、`File.Drawing`、`File.Text`）や、値の核だけを import するモジュール（`CitationArgument`）もあるが、golem-emet と golem-plugin がそれらを使わないので、値の核に入れない。

| モジュール | 行 | import する golem-eval のモジュール |
| --- | --- | --- |
| `Golem.Eval.Value` | 322 | `Builtin` |
| `Golem.Eval.Builtin` | 442 | `LiteralChecks` |
| `Golem.Eval.LiteralChecks` | 42 | なし |
| `Golem.Eval.Number` | 4 | なし |
| `Golem.Eval.Functions` | 336 | `Value` |
| `Golem.Eval.Expr` | 578 | `Functions`、`Number`、`Value` |
| `Golem.Eval.Analysis` | 195 | `Expr`、`Functions`、`Value` |

値の核は、合わせて 1,919 行である。
ほかの 13 のモジュール（`Golem.Eval.File.*`、`Settings`、`PdfStatic`、`RegexStyle`、`Paths`、`CitationArgument`）は、合わせて 8,203 行である。
この 13 を、この ADR では**ファイルの評価**と呼ぶ。

```sh
cd modules/golem-eval/src
for f in $(find . -name '*.hs' | sort); do
  m=$(echo $f | sed 's|^\./||;s|\.hs$||;s|/|.|g')
  echo "$m: $(grep -oE '^import +(qualified +)?Golem\.[A-Za-z.]+' $f | awk '{print $NF}' | sort -u | tr '\n' ' ')"
done
```

### 関数とプラグインの呼び出しの置き場

golem-eval が持つのは、関数とプラグインを呼ぶための型と、呼ぶ箇所である。
Emet の関数を実行する仕組みとプラグインのランタイムは、golem-eval に無い。

- `Golem.Eval.Functions` は、インラインのコマンド、ブロックコマンド、式の関数を、Haskell の関数を持つレコードとして表し、`FunctionTable` にまとめる（[Functions.hs#L77-L182](https://github.com/tett23/golem/blob/d1c48f0b6469225ad47fc21ae5baec72c272a783/modules/golem-eval/src/Golem/Eval/Functions.hs#L77-L182)）。
- プラグインのコマンドとフィルタは、`Golem.Eval.File.Context` の `PluginHook` が同じく関数のレコードとして持つ。`EvalContext` は、`ctxPlugins` と `ctxFunctions` でこの二つを持つ（[Context.hs#L90-L135](https://github.com/tett23/golem/blob/d1c48f0b6469225ad47fc21ae5baec72c272a783/modules/golem-eval/src/Golem/Eval/File/Context.hs#L90-L135)）。
- 表の中身は、golem-emet の `Golem.Emet.Gm.functionNamespaces` が作り、golem-evaluate の `functionTableOf` が `FunctionTable` に入れる（[Evaluate.hs#L1045-L1052](https://github.com/tett23/golem/blob/d1c48f0b6469225ad47fc21ae5baec72c272a783/modules/golem-evaluate/src/Golem/Evaluate.hs#L1045-L1052)）。
- `Golem.Eval.Functions` の冒頭の注釈は、表を埋めるのを golem-driver と書いている（[Functions.hs#L1-L11](https://github.com/tett23/golem/blob/d1c48f0b6469225ad47fc21ae5baec72c272a783/modules/golem-eval/src/Golem/Eval/Functions.hs#L1-L11)）。表を埋める処理は、[root ADR 0434](0434-split-evaluation-from-golem-driver.md) で golem-evaluate に移っており、注釈は古い。

関数の呼び出しは、ファイルの評価と互いに呼び合う。
インラインのコマンドを呼ぶ `callInline` は、散文スロットを `evalInlines` で評価してから、関数を呼ぶ（[Inline.hs#L258-L272](https://github.com/tett23/golem/blob/d1c48f0b6469225ad47fc21ae5baec72c272a783/modules/golem-eval/src/Golem/Eval/File/Inline.hs#L258-L272)）。
`evalInlines` は、散文の中のコマンドの呼び出しをまた `callInline` に渡す。
式の関数は、`Golem.Eval.Expr` の `importedExpression` が名前を解決する（[Expr.hs#L475-L482](https://github.com/tett23/golem/blob/d1c48f0b6469225ad47fc21ae5baec72c272a783/modules/golem-eval/src/Golem/Eval/Expr.hs#L475-L482)）。

### パッケージの依存

各 `.cabal` の stanza の `build-depends` から golem-\* を拾うと、golem-eval のライブラリは golem-doc、golem-length、golem-numerals、golem-parser、golem-project、golem-regex、golem-syntax、golem-unicode に依存する（[golem-eval.cabal#L40-L53](https://github.com/tett23/golem/blob/d1c48f0b6469225ad47fc21ae5baec72c272a783/modules/golem-eval/golem-eval.cabal#L40-L53)）。
golem-eval に依存するライブラリは、golem-emet、golem-plugin、golem-lint、golem-evaluate、golem-lsp、golem-driver の六つである。
実行ファイルでは、golem-cli の `golem` が golem-eval に依存する。
golem-eval は、golem-emet にも golem-plugin にも依存しない。
golem-emet と golem-plugin が golem-eval に依存するので、cabal は逆向きの依存を循環として拒む。

```sh
for c in modules/*/*.cabal; do p=$(basename $c .cabal)
  awk -v p=$p '/^(library|test-suite|executable|benchmark)/{sec=$1" "$2}
    /^ *(,)? *golem-[a-z-]+/{ if (match($0,/golem-[a-z-]+/) && sec!="") print p"\t"sec"\t"substr($0,RSTART,RLENGTH)}' $c
done | sort -u
```

golem-project のライブラリは、golem-bibliography、golem-geometry、golem-length、golem-numerals、golem-parser、golem-regex、golem-syntax、golem-unicode に依存する。
値の核が import する golem-\* のモジュールは、golem-doc（`Golem.Doc.IR`、`Golem.Doc.Drawing`）、golem-numerals、golem-parser、golem-project（`Golem.Project.Manifest`、`Golem.Project.Style.Local`）、golem-syntax のものである。
このため、値の核だけを一つのパッケージにしても、その golem-\* の依存の閉包は golem-eval のライブラリの閉包と同じ 10 のパッケージになる。
ファイルの評価だけが直に使う golem-length、golem-regex、golem-unicode も、golem-project の依存として閉包に入る。

### 外から golem-eval のどこを使うか

golem-eval の外のライブラリが import する golem-eval のモジュールは、次のとおりである（括弧の中はファイルの数）。

| 使う側 | 値の核 | ファイルの評価 |
| --- | --- | --- |
| golem-emet の `src` | `Value`（10）、`Expr`（3）、`Functions`（2）、`Number`（1） | なし |
| golem-plugin の `src` | `Value`（1） | なし |
| golem-lint の `src` | なし | `File.Context`（1） |
| golem-evaluate の `src`、`src-plugins`、`src-no-plugins` | `Builtin`、`Expr`、`Functions`、`Value` | `File.Block`、`File.Context`、`File.Drawing`、`File.Table`、`PdfStatic` |
| golem-lsp の `src` | `Builtin`、`Expr`、`Functions`、`Value` | `File.Block`、`File.Context`、`Settings` |
| golem-driver の `src` | なし | `File.Block`、`File.Context`、`Settings` |
| golem-cli の `app` | `Expr`、`Value` | `File.Context` |

```sh
rg -o --no-heading "^import +(qualified +)?Golem\.Eval\.[A-Za-z.]+" --glob '*.hs' --glob '!golem-eval/**' modules
```

golem-emet と golem-plugin は、値の核だけを使い、ファイルの評価を使わない。
golem-emet は、`.gm` の式と同じ算術を使うために、`Golem.Eval.Expr` の `binaryAt`、`divAt`、`overLimit` を呼ぶ（[Emet/Eval.hs#L55-L57](https://github.com/tett23/golem/blob/d1c48f0b6469225ad47fc21ae5baec72c272a783/modules/golem-emet/src/Golem/Emet/Eval.hs#L55-L57)、[Emet/Prim.hs#L20-L22](https://github.com/tett23/golem/blob/d1c48f0b6469225ad47fc21ae5baec72c272a783/modules/golem-emet/src/Golem/Emet/Prim.hs#L20-L22)、[Expr.hs#L290-L295](https://github.com/tett23/golem/blob/d1c48f0b6469225ad47fc21ae5baec72c272a783/modules/golem-eval/src/Golem/Eval/Expr.hs#L290-L295)）。
golem-emet のテストは、値の核の `Golem.Eval.Analysis` も import する。

### 変更の頻度

`modules/golem-eval/src` を変えたマージでないコミットは 259 あり、最も古いものは 2026-10-12 である。
そのうち、値の核のどれかを変えたものは 88、ファイルの評価だけを変えたものは 171 である。

```sh
core='Value|Builtin|LiteralChecks|Functions|Expr|Number|Analysis'
for h in $(git log --no-merges --format=%H -- modules/golem-eval/src); do
  git show --name-only --format= $h -- modules/golem-eval/src | grep -qE "Golem/Eval/($core)\.hs$" && echo core || echo file
done | sort | uniq -c
```

### 測っていないこと

ビルドの時間は測っていない。
同じ時期に、ほかのセッションがビルドしていたためである。
パッケージを分けたときに、golem-emet を作り直す時間と、何も無い状態からのビルドの最長の経路がどれだけ縮むかは、未確認である。
GHC は、モジュールのインターフェースのハッシュが変わらなければ再コンパイルを省くので、ファイルの評価だけを変えたときに golem-emet のモジュールが再コンパイルされるかどうかも、未確認である。

## 実装すること

### 決定

golem-eval は、一つのパッケージのまま保つ。
関数とプラグインの呼び出しを、別のパッケージに分けない。
どの golem-\* のパッケージの `build-depends` も、この ADR では変えない。

その代わりに、golem-eval の中に値の核の境を決め、CI で守る。
値の核は、上の七つのモジュールである。
値の核は、golem-eval の中ではほかの値の核のモジュールだけを import する。
golem-emet と golem-plugin のライブラリは、golem-eval のうち値の核のモジュールだけを import する。

このように決める理由は三つある。

第一に、関数とプラグインの呼び出しは、分けられる責務になっていない。
呼び出しの箇所は散文スロットをファイルの評価で評価し、ファイルの評価は散文の中の呼び出しをまた呼び出しの箇所に渡す。
呼び出しの箇所だけを別のパッケージに移すと、二つのパッケージが互いに依存する。
循環を避けて分けられるのは、呼び出しの型（`Golem.Eval.Functions`）だけであり、それはすでに値の核の中で、ファイルの評価より下にある。
関数を実行する仕組み（golem-emet）とプラグインのランタイム（golem-plugin）は、すでに golem-eval の外にあり、golem-eval はそれらに依存しない。
0162 が決めた依存の向きは、今のコミットでも保たれている。

第二に、値の核をパッケージに分けても、依存の閉包は縮まない。
値の核は golem-project の型を使うので、分けたパッケージの golem-\* の閉包は golem-eval と同じ 10 のパッケージである。
これまでにパッケージを分けた ADR は、どれも閉包を縮めるか、責務の混ざりを解くという理由を持っていた。
値の核を分けて得られる見込みがあるのは、ビルドの時間だけであり、それは測っていない。

第三に、値の核は、`.gm` の式と Emet の関数が共有する値の意味である。
golem-emet は、`.gm` の式と同じ算術にするために、golem-eval の `Expr` の関数を直に呼ぶ。
値の核を golem-eval の中に置いたままでも、境を CI で守れば、golem-emet と golem-plugin がファイルの評価に絡むことは無い。
境が守られていれば、後で分けるときも、七つのモジュールを移して import の行を変えるだけで済む。

### パッケージを分けるきっかけ

次のどれかが起きたら、値の核を別のパッケージに分けるかを、新しい ADR で決め直す。

- 値の核が使う golem-\* のパッケージが変わり、値の核だけの依存の閉包が golem-eval の閉包より小さくなった。
- ビルドの時間を `docs/benchmarks/` に測って記録し、値の核を分けると、何も無い状態からのビルドの最長の経路か、golem-eval だけを変えたときのビルドの時間が縮むと示せた。

### 値の核の境の検査

`scripts/ci/test.sh` に、値の核の境を確かめる関数 `eval_value_core` を足す。
引数はリポジトリのルートで、[root ADR 0497](0497-split-flow-style-and-file-by-responsibility.md) の `split_modules` と同じ形で書く。

値の核のモジュールの一覧は、関数の中に一つだけ書く。
一覧は `Golem.Eval.Value`、`Golem.Eval.Builtin`、`Golem.Eval.LiteralChecks`、`Golem.Eval.Number`、`Golem.Eval.Functions`、`Golem.Eval.Expr`、`Golem.Eval.Analysis` である。

関数は、次の三つを確かめる。

1. 一覧のモジュールは、どれも `modules/golem-eval/golem-eval.cabal` の `library` の `exposed-modules` か `other-modules` にあり、ソースのファイルがある。
2. 一覧のモジュールのソースが import する `Golem.Eval.` で始まるモジュールは、どれも一覧にある。
3. golem-emet と golem-plugin の `library` の `hs-source-dirs` のすべて（フラグの `if` の中のものを含む）の `.hs` が import する `Golem.Eval.` で始まるモジュールは、どれも一覧にある。

import の行は、`import` と `import qualified` の両方と、モジュールの名前の後ろに `qualified` を置く書き方を拾う。
反するものごとに、標準出力に次の形の一行を書き、一つでもあれば終了コード 1 で終わる。

- 1 に反するもので、`.cabal` に無いとき：`root ADR 0615 I1: <モジュール> is not in golem-eval.cabal`
- 1 に反するもので、ソースのファイルが無いとき：`root ADR 0615 I1: <モジュール> has no source`
- 2 と 3 に反するもの：`root ADR 0615 I<番号>: <ファイル> imports <モジュール>`

反するものが無ければ、何も書かずに終了コード 0 で終わる。

### 注釈と文書

- `Golem.Eval.Functions` の冒頭の注釈を、表を埋めるのは golem-evaluate が golem-emet の `functionNamespaces` で行う、と直す。振る舞いは変えない。
- [docs/specifications.md](../specifications.md) の「モジュール構成」の依存の図の golem-eval の説明を「式の評価とプラグインの展開」から、Emet の関数の呼び出しを含む説明に直す。同じ節に、値の核とファイルの評価の境と、golem-emet と golem-plugin が値の核だけを使うことを書き、この ADR へのリンクを付ける。
- [docs/roadmap.md](../roadmap.md) の「未決事項」から「golem-eval の責務」の項目を消す（`roadmap` スキルの手順に従う）。

### ステータスの記録

採択したら、[root ADR 0162](0162-calling-emet-functions-from-gm.md) のステータスの配列に、次の要素を足す。
0162 は関数の表を golem-eval に置くと決め、golem-eval を後で広げるか責務を分ける可能性を残した。
この ADR は、その決定を変えずに、残した可能性に答えるので、補足（`supplement`）とする。

```text
{"part":"メンテナーが決めること の 8","by":["docs/adr/0615-keep-golem-eval-one-package-and-fence-its-value-core.md"],"kind":"supplement"}
```

## 実装しないこと

- golem-eval のモジュールの移動と名前の変更。
- どの golem-\* のパッケージの `build-depends` の変更。
- golem-eval のテストスイートの依存の変更。
- golem-lint、golem-evaluate、golem-lsp、golem-driver、golem-cli が golem-eval のどのモジュールを使うかの制限。これらはファイルの評価の使い手であり、使う範囲を絞る理由が無い。
- テストスイートの import の制限。テストが依存してよいパッケージは [root ADR 0494](0494-no-golem-dependency-only-in-tests.md) が決めている。
- ファイルの評価の中の分け方の変更。分け方は [root ADR 0497](0497-split-flow-style-and-file-by-responsibility.md) が決めた。
- ビルドの時間の計測。

## 不変条件

- I1: 値の核の一覧のどのモジュールも、golem-eval の `.cabal` の `library` の `exposed-modules` か `other-modules` にあり、ソースのファイルがある。
- I2: 値の核の一覧のどのモジュールのソースも、`Golem.Eval.` で始まるモジュールのうち、一覧に無いものを import しない。
- I3: golem-emet と golem-plugin の `library` の `hs-source-dirs` のどの `.hs` も、`Golem.Eval.` で始まるモジュールのうち、値の核の一覧に無いものを import しない。
- I4: `eval_value_core` は、I1 から I3 に反するものごとに標準出力にちょうど一行を書いて終了コード 1 で終わり、反するものが無ければ何も書かずに終了コード 0 で終わる。

| 入力 | 期待 | 不変条件 |
| --- | --- | --- |
| 今のリポジトリ | 何も書かず、終了コード 0 | I1, I2, I3, I4 |
| golem-emet と golem-plugin に `Golem.Eval.` の import が一つも無い木 | 何も書かず、終了コード 0 | I3, I4 |
| `Golem.Eval.Value` が `Golem.Eval.File.Context` を import する木 | 一行、終了コード 1 | I2, I4 |
| `Golem.Eval.Expr` が `import qualified Golem.Eval.Settings as S` と書く木 | 一行、終了コード 1 | I2, I4 |
| golem-emet の `src` のファイルが `Golem.Eval.File.Block qualified` と書く木 | 一行、終了コード 1 | I3, I4 |
| golem-plugin のフラグの `if` の中の `hs-source-dirs` のファイルが `Golem.Eval.PdfStatic` を import する木 | 一行、終了コード 1 | I3, I4 |
| `Golem.Eval.Analysis` を `.cabal` からだけ消した木 | `is not in golem-eval.cabal` の一行、終了コード 1 | I1, I4 |
| `Golem.Eval.Analysis` のソースのファイルだけを消した木 | `has no source` の一行、終了コード 1 | I1, I4 |
| I2 の違反と I3 の違反を一つずつ持つ木 | 二行、終了コード 1 | I2, I3, I4 |
| golem-emet のテストが `Golem.Eval.File.Context` を import する木 | 何も書かず、終了コード 0 | I3, I4 |

## 受けいれ条件

- A1: この ADR を実装したコミットで、`.cabal` のファイルの差分は無い。`git diff --stat <実装の前> <実装の後> -- 'modules/*/*.cabal'` が何も出さないことで確かめる。
- A2: 実装したコミットで、`docs/roadmap.md` に「golem-eval の責務」の項目が無く、`docs/specifications.md` の「モジュール構成」にこの ADR へのリンクがある。手で確かめる。

## テスト設計

I1 から I4 は、`scripts/ci/test.sh` の `eval_value_core` のテストで確かめる。
テストの名前は `root ADR 0615 I<番号>: …` とし、不変条件の境界の表の行ごとに一つ置く。
今のリポジトリの行は、`eval_value_core "$HERE/../.."` で、テストを動かした時点のリポジトリを確かめる。
ほかの行は、`split_modules` のテストと同じく、一時の木に最小の `.cabal` と `.hs` を書いて確かめる。

A1 と A2 は、実装のプルリクエストで手で確かめ、結果をプルリクエストの説明に書く。

## トレードオフ

パッケージを分けないので、golem-emet と golem-plugin は、使わないファイルの評価（8,203 行）を含む golem-eval のパッケージに依存し続ける。
何も無い状態からのビルドでは、golem-emet は golem-eval のすべてのモジュールを待ってからビルドを始める。
ファイルの評価だけを変えたときに、golem-emet のモジュールが再コンパイルされるかどうかは未確認である。
これらの時間は測っておらず、分けたときに縮む量も未確認である。

その代わりに、新しいパッケージと、六つのパッケージの `build-depends` の変更と、値の核の import の行を書き換える手間が要らない。
値の核の境を CI で守るので、後で測った結果が分けることを支持したときも、移すモジュールと書き換える import の行は決まっている。

境の検査は、値の核の一覧という保守するものを一つ増やす。
値の核にモジュールを足すときは、一覧も変える。
一覧を変えずにモジュールを足すと、I2 の検査が、そのモジュールを import する値の核のモジュールを違反として報告するので、変え忘れは CI で見つかる。

### 採らなかった案

- **値の核を新しいパッケージに分ける**：七つのモジュールを、例えば golem-value という新しいパッケージに移し、golem-eval、golem-emet、golem-plugin がそれに依存する案である。golem-emet と golem-plugin の依存の閉包は縮まない（「調査した事項」の「パッケージの依存」）。golem-evaluate、golem-lsp、golem-cli も値の核を import するので、少なくとも六つのパッケージの `build-depends` が変わる。モジュールの名前を `Golem.Eval.*` のまま別のパッケージに置くと、名前と置き場が食い違い、名前を変えると、golem-eval の `src` の外で値の核を import する 59 のファイル（golem-eval のテストと `experiments` を含む）の行が変わる。得られる見込みがあるのはビルドの時間だけで、それを測っていないので採らない。測った結果がこの案を支持したら、上の「パッケージを分けるきっかけ」に当たる。
- **ファイルの評価を新しいパッケージに分け、値の核を golem-eval に残す**：上の案と同じ境で分け、名前の付け方だけが違う。`Golem.Eval.File.*` などの 13 のモジュールが golem-eval でないパッケージに置かれ、golem-driver、golem-lint、golem-evaluate、golem-lsp、golem-cli の依存が変わる。上の案と同じ理由で採らない。
- **関数とプラグインの呼び出しを新しいパッケージに分ける**：呼び出しの箇所は、散文スロットをファイルの評価で評価し、ファイルの評価は呼び出しの箇所を呼ぶので、二つのパッケージが循環する。循環を避けて分けられるのは呼び出しの型だけであり、それは値の核の案に帰着する。
- **関数の表を golem-emet に移し、golem-eval が golem-emet に依存する**：golem-emet は `.gm` と同じ算術のために golem-eval の `Expr` を使うので、循環する。0162 が決めた依存の向き（評価は関数の言語に依存しない）にも反する。
- **何も決めずに、今のまま広げる**：値の核の境は今は保たれているが、守る仕組みが無い。golem-emet や golem-plugin がファイルの評価を import し始めると、後で分ける手間が増え、分けるかを決め直すための前提も崩れる。

## メンテナーが決めること

1. **golem-eval を分けるか**：推奨は、一つのパッケージのまま保つこと（「実装すること」の「決定」）。ほかの選び方は、ビルドの時間を先に `docs/benchmarks/` に測ってから決めることと、値の核を新しいパッケージに分けること（「採らなかった案」）である。分けて得られる見込みがあるのはビルドの時間だけで、それを測っていないので、今は保つことを推奨する。
2. **値の核の境を CI で検査するか**：推奨は、検査すること（「値の核の境の検査」）。値の核の一覧を一つ保守する手間が増えるが、golem-emet と golem-plugin がファイルの評価を import し始めることを防ぎ、後で分けるときに移すものを七つのモジュールに留める。検査しない場合は、「不変条件」の節を「なし」にする。
3. **値の核に `Analysis` を入れるか**：推奨は、入れること。`Analysis` を import するのは golem-emet のテストだけだが、値の核を後でパッケージに分けたとき、golem-emet のテストが golem-eval に依存できなくなる（[root ADR 0494](0494-no-golem-dependency-only-in-tests.md)）ので、`Analysis` も一緒に移す必要がある。

## 参考文献

- [root ADR 0114](0114-sp-in-a-length-package.md)
- [root ADR 0160](0160-emet-function-language-core.md)
- [root ADR 0162](0162-calling-emet-functions-from-gm.md)
- [root ADR 0173](0173-rc4-refactoring.md)
- [root ADR 0192](0192-split-pdf-typesetting-from-golem-driver.md)
- [root ADR 0434](0434-split-evaluation-from-golem-driver.md)
- [root ADR 0494](0494-no-golem-dependency-only-in-tests.md)
- [root ADR 0495](0495-no-src-code-only-for-tests.md)
- [root ADR 0497](0497-split-flow-style-and-file-by-responsibility.md)
- [パッケージの分け方の見直し](../research/package-structure-review.md)
