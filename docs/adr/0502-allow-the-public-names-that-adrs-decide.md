# ADR 0502: ADR が公開を決めた名前を、テストのためだけの公開の名前の検査から外す

Status: superseded [{"part":"公開を決めていない名前","by":["docs/adr/0504-keep-fontcoordinatesfor-to-check-the-instance-coordinates.md"],"kind":"supplement"}]

## 文脈

[root ADR 0495](0495-no-src-code-only-for-tests.md) は、`src` の公開の名前がどれも製品のどこかで使われることを決めた（0495 I1）。
0495 は、I1 の検査を報告だけの形で動かし、報告が空になってから CI で落ちる形にすると決めた（0495 の「実装すること」の「ほかの候補」）。

0495 の実装の後、検査はまだ 19 行を報告する。
そのうち 7 つの名前は、製品のどこでも使われないが、ほかの ADR が公開の関数として決めたものである。
これらを消すと、その ADR の決定を変えることになり、残すと I1 の検査を CI で落ちる形にできない。

メンテナーは、2026-12-02 に、ADR が公開を決めた名前に限って、根拠の ADR と組にした一覧で I1 の検査から外すと決めた。
同じ日に、ADR が公開を決めていない残りの名前は、テストを製品の経路に移して消すと決めた。
移すときに、テストのための golem-* の依存は増やさない。
[root ADR 0494](0494-no-golem-dependency-only-in-tests.md) は、テストスイートが、ライブラリの依存の閉包の外の golem-* のパッケージに依存することを禁じる。
メンテナーは、閉包の内のパッケージでも、テストのための依存を増やさないと決めた。

## 調査した事項

origin/main（[34c17a1](https://github.com/tett23/golem/commit/34c17a14f7dece00d6912fa13e8bdeaf27cd93b5)）で、`sh scripts/ci/test-only-code.sh --report` は終了コード 0 で 19 行を出した。
名前ごとに、`git grep -n -w <名前> -- 'docs/adr/*.md' 'docs/*/adr/*.md'` で ADR の記述を読んだ。

### ADR が公開を決めた名前

| ファイル | 名前 | 根拠 |
| --- | --- | --- |
| `modules/golem-plugin/src/Golem/Plugin.hs` | `filterRequest` | [root ADR 0105](0105-plugin-data.md) の 125 行が「`filterRequest` を新たに公開する」と決め、148 行が型を決める |
| `modules/golem-color/src/Golem/Color.hs` | `rgbToCmyk`、`rgb8ToCmyk8`、`rgb16ToCmyk16` | [root ADR 0474](0474-centralize-color-conversions-with-a-fixed-approximation.md) の 114 行が「変換の向きが型で分かる RGB から CMYK への関数を v1.0.0 から公開する」と決める |
| `modules/golem-evaluate/src/Golem/Evaluate/Explain.hs` | `lookupExplanation` | [golem-cli ADR 0005](../golem-cli/adr/0005-explain-diagnostic-codes.md) の 92 行が公開の関数として型を決める。[root ADR 0434](0434-split-evaluation-from-golem-driver.md) の 61 行がモジュールを `Golem.Evaluate.Explain` に移した |
| `modules/golem-project/src/Golem/Project.hs` | `loadProject` | [golem-project ADR 0001](../golem-project/adr/0001-manifest-and-import-graph.md) の 56 行が公開の関数として決める。失敗の型は [golem-project ADR 0006](../golem-project/adr/0006-project-diagnostic-codes.md) が置き換えたが、関数の公開は置き換えていない |
| `modules/golem-syntax/src/Golem/Syntax/Diagnostic.hs` | `preflightCodes` | [golem-cli ADR 0006](../golem-cli/adr/0006-preflight.md) の 425 行が「`Golem.Syntax.Diagnostic` に `preflightCodes :: [DiagnosticCode]` を置き」と決め、429 行と 571 行が、`docs/diagnostics.md` との一致をこの名前で確かめると決める |

製品は `loadProject` を呼ばず、`loadProjectWith` を呼ぶ（`modules/golem-cli/app/Main.hs` の 567 行と 629 行）。

### ADR が公開を決めていない名前

- golem-color の `rgbComponents`、`cmykComponents`、`cmyk16Components`：[root ADR 0445](0445-keep-the-cmyk-recoloring-of-pdf-figures-in-pdf-screen.md) と 0474 が挙げる `rgbComponents` は、golem-typeset の `FigureColor.hs` の同じ名前の別の関数である。
  0474 の 49 行は型を分けると決めるだけで、成分を取り出す関数の公開は決めていない。
- `checkRegistration`（golem-pdf）：[golem-pdf ADR 0007](../golem-pdf/adr/0007-registration-crop-marks.md) の 113 行は、この検査をビルドの中で走らせないと決めた。
  テストだけが使う検査である。
- `noFontProvider`（golem-typeset）：[golem-driver ADR 0016](../golem-driver/adr/0016-output-and-layout-diagnostic-codes.md) の 99-101 行は、テストがフォントなしで PDF の経路の手前までを確かめるために使うと書く。
  [root ADR 0192](0192-split-pdf-typesetting-from-golem-driver.md) の 164 行は、分けるときに export を保つと決めただけである。
  0495 の決まりの「テストのための別の実装」に当たる。
- `fontCoordinatesFor`（golem-font）：どの ADR も名前を挙げない。
  golem-font のテストが、[root ADR 0358](0358-font-instance-selection.md) の不変条件 1（計測、描画、サブセットに渡す軸座標は各軸で一致する）を確かめるために使う。
  埋め込んだサブセットはインスタンスごとに固定したフォントなので、PDF の字の幅と組みの送りを比べれば、製品の出力から確かめられる見込みがある（未確認）。
- golem-eval の `validateCitationLocatorArguments`、`figureChecks`、`emptyNamespace`、`noParams` と、golem-lsp の `commandBytes`：どの ADR も公開を決めていない。

### 今の検査とテスト

- 検査は、報告の行を `ファイル: 名前` の形で書く。
  `noFontProvider` は、定義した `Golem/Typeset/Fonts.hs` と、再 export する `Golem/Typeset.hs` の二行に出る。
- `scripts/ci/test.sh` の 0495 のテストは、`$WORK` の下にパッケージを組み立てて検査を動かす（`toc` と `tc_pkg`）。
- 0495 の決まりは、リポジトリの `CLAUDE.md` の 24 行と、`CONTRIBUTING.md` の 178 行からの段落にある。
  `CONTRIBUTING.en.md` には、0495 の段落が無い。

## 実装すること

### 外す名前の一覧

`scripts/ci/test-only-code-allow.tsv` を足す。
検査は、リポジトリのルート（検査に渡す `ROOT`）からこのパスで読み、ファイルが無いときは空の一覧とする。
一行に一つの組を書き、列はタブで区切る。

1. ファイル（リポジトリのルートからのパス）
2. 名前
3. 根拠の ADR（リポジトリのルートからの ADR のファイルのパス。二つ以上は `,` で区切る）

空の行と `#` で始まる行は読み飛ばす。

最初の一覧は、次の 7 行とする。

| ファイル | 名前 | 根拠の ADR |
| --- | --- | --- |
| `modules/golem-plugin/src/Golem/Plugin.hs` | `filterRequest` | `docs/adr/0105-plugin-data.md` |
| `modules/golem-color/src/Golem/Color.hs` | `rgbToCmyk` | `docs/adr/0474-centralize-color-conversions-with-a-fixed-approximation.md` |
| `modules/golem-color/src/Golem/Color.hs` | `rgb8ToCmyk8` | 上と同じ |
| `modules/golem-color/src/Golem/Color.hs` | `rgb16ToCmyk16` | 上と同じ |
| `modules/golem-evaluate/src/Golem/Evaluate/Explain.hs` | `lookupExplanation` | `docs/golem-cli/adr/0005-explain-diagnostic-codes.md,docs/adr/0434-split-evaluation-from-golem-driver.md` |
| `modules/golem-project/src/Golem/Project.hs` | `loadProject` | `docs/golem-project/adr/0001-manifest-and-import-graph.md` |
| `modules/golem-syntax/src/Golem/Syntax/Diagnostic.hs` | `preflightCodes` | `docs/golem-cli/adr/0006-preflight.md` |

### 検査

`scripts/ci/test-only-code.sh` は、一覧にある組（ファイルと名前）と同じ I1 の行を、報告から除く。
次のときは、一覧の誤りとして、一覧の行を一行ずつ標準エラーに書き、終了コード 1 で終わる。
`--report` のときも同じとする。

- 列が三つでない行がある。
- 根拠の ADR のファイルが一つでも無い。
- 一覧の組を、検査が報告しない（もう使われているか、名前かファイルが無い）。

古い行を一覧に残さないためである。

### 一覧に足すときの決まり

一覧に行を足すのは、採択した ADR が、その名前、またはその名前を含む関数の集まりを公開すると決めているときだけとする。
採択した ADR とは、ステータスが `accepted` か `accepted-pending` の ADR と、公開を決めた節が `replace` で置き換えられていない `superseded [...]`、`superseded-pending [...]` の ADR である。
一覧の名前は、0495 の決まりの例外とする。

この決まりを、リポジトリの `CLAUDE.md` の 24 行の項目と、`CONTRIBUTING.md` の 178 行からの段落に書く。
`CONTRIBUTING.en.md` には、0495 の決まりの段落とこの決まりを、英語で足す。

### 公開を決めていない名前

「ADR が公開を決めていない名前」の節の 11 の名前は、一覧に入れない。
0495 の実装の続きで、テストを製品の経路に移し、公開をやめる。
移すときに、テストのための golem-* の依存を増やさない。
移すと確かめる性質が弱まる（比べる diagnostic のコードが減るなど）ときは、製品の経路で同じ性質を確かめる形を探し、見つからなければ止めて報告する。

### ステータスの記録

採択したら、[root ADR 0495](0495-no-src-code-only-for-tests.md) のステータスを次にする（`by` はどれもこの ADR、`kind` はどれも `supplement`）。

```text
superseded-pending [{"part":"決まり","by":["docs/adr/0502-allow-the-public-names-that-adrs-decide.md"],"kind":"supplement"},{"part":"製品の関数を公開して確かめ直すもの の ほかの候補","by":["docs/adr/0502-allow-the-public-names-that-adrs-decide.md"],"kind":"supplement"},{"part":"不変条件 の I1","by":["docs/adr/0502-allow-the-public-names-that-adrs-decide.md"],"kind":"supplement"}]
```

## 実装しないこと

- 公開を決めていない名前を一覧に入れること。
- I1 の検査を CI で落ちる形に変えること。0495 の実装の最後のプルリクエストで行う。
- 一覧の名前を、製品から使うように変えること。

## 不変条件

- I1: 一覧にある組（ファイルと名前）は、検査の I1 の報告に出ない。
- I2: 一覧に無い組の I1 の行は、今のとおりに出る。
- I3: `--report` のとき、検査が終了コード 1 で終わるのは、一覧の行の列が三つでないとき、根拠の ADR のファイルが一つでも無いとき、組を検査が報告しないときに限る。そのとき、検査は誤りの一覧の行を一行ずつ標準エラーに書く。

| 入力 | 期待 | 不変条件 |
| --- | --- | --- |
| 一覧のファイルが無い | 今の検査と同じ報告 | I2 |
| 一覧が注釈の行だけ | 今の検査と同じ報告 | I2 |
| 使われない名前が一つあり、一覧にその組がある | 報告にその行が無い、終了コード 0 | I1 |
| 使われない名前が二つあり、一覧に一つだけ組がある | 報告に残りの一行だけがある | I1, I2 |
| 同じ名前が二つのファイルで報告され、一覧に一つのファイルの組だけがある | 報告にもう一つのファイルの行だけがある | I1, I2 |
| 根拠の ADR を二つ書き、二つとも有る | 誤りにしない | I3 |
| 根拠の ADR を二つ書き、一つが無い | その行を一行書いて終了コード 1 | I3 |
| 列が二つの行 | その行を一行書いて終了コード 1 | I3 |
| 一覧の名前が、もう使われている | その行を一行書いて終了コード 1 | I3 |
| 一覧の名前を、ソースから消した | その行を一行書いて終了コード 1 | I3 |

## 受けいれ条件

なし。
不変条件のテストで足りるためである。

## テスト設計

`scripts/ci/test.sh` の 0495 のテストと同じく、`$WORK` の下にパッケージと一覧を組み立てて検査を動かすテストを足す。
名前に `root ADR 0502 I1` から `I3` を入れ、境界の表の行ごとに、報告の行と終了コードを確かめる。
リポジトリそのものに検査を動かすテスト（今の `root ADR 0495 I1: the report of the repository exits 0`）に、報告に最初の一覧の 7 つの組が無いことを確かめる行を足す。
テストを先に書き、今の検査で落ちることを確かめてから、検査を直す。

## トレードオフ

一覧は、I1 の例外を一か所に集める。
例外が増えると I1 の意味が薄まるので、足す決まりを、ADR が公開を決めたことに結び付けた。
製品が使わない公開の関数（`loadProject` など）は残るが、それは ADR の決定であり、変えるなら新しい ADR で決める。

## 参考文献

- [root ADR 0105](0105-plugin-data.md)
- [root ADR 0434](0434-split-evaluation-from-golem-driver.md)
- [root ADR 0474](0474-centralize-color-conversions-with-a-fixed-approximation.md)
- [root ADR 0494](0494-no-golem-dependency-only-in-tests.md)
- [root ADR 0495](0495-no-src-code-only-for-tests.md)
- [golem-cli ADR 0005](../golem-cli/adr/0005-explain-diagnostic-codes.md)
- [golem-cli ADR 0006](../golem-cli/adr/0006-preflight.md)
- [golem-project ADR 0001](../golem-project/adr/0001-manifest-and-import-graph.md)
