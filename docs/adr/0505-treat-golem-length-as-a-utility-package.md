# ADR 0505: golem-length をユーティリティのパッケージとして扱い、直に依存してよいことにする

Status: accepted-pending

## 文脈

[root ADR 0497](0497-split-flow-style-and-file-by-responsibility.md) は、大きなモジュールを役割で分け、窓口のモジュールを置かず、名前は定義したモジュールから import すると決めた。
`Golem.Project.Style` は、golem-length の `Sp` を再 export している。
0497 のとおり `Sp` を定義したモジュール（`Golem.Length`）から import させると、golem-eval と golem-layout-spec に、golem-length への直の依存を足すことになる。

golem-* のパッケージのあいだの依存を変えるには ADR が要る。
[root ADR 0494](0494-no-golem-dependency-only-in-tests.md) は、test-suite が、ライブラリの依存の閉包に無い golem-* に依存しないと決めた（golem-test-support と golem-doc-gen を除く）。

メンテナーは、2026-12-02 に、golem-length は長さの単位を扱うユーティリティなので、直に依存してよく、test-suite だけが依存してもよいと決めた。

## 調査した事項

origin/main（[caa2afe](https://github.com/tett23/golem/commit/caa2afe2064b9830b4f9e8ee130150274efb149d)）で、次のことを確かめた。

- golem-length のライブラリは、`base` と `text` だけに依存する（`modules/golem-length/golem-length.cabal` の 22-24 行）。
  [root ADR 0114](0114-sp-in-a-length-package.md) の 92 行が、golem のどのパッケージにも依存しないと決めている。
  golem-length の test-suite は、golem-test-support に依存する（同じファイルの 36 行）。
- `Golem.Project.Style` は、`Golem.Length` から `Sp (..)` を import して再 export する（[Style.hs#L7](https://github.com/tett23/golem/blob/caa2afe2064b9830b4f9e8ee130150274efb149d/modules/golem-project/src/Golem/Project/Style.hs#L7)、[#L183](https://github.com/tett23/golem/blob/caa2afe2064b9830b4f9e8ee130150274efb149d/modules/golem-project/src/Golem/Project/Style.hs#L183)）。
  golem-project は golem-length に依存するので、golem-project に依存するパッケージの依存の閉包には golem-length がある。
- golem-eval の `.cabal` と golem-layout-spec の `.cabal` は、golem-length を宣言していない。
  golem-eval の `Golem/Eval/File/Inline.hs` の 64 行は、`Sp (..)` を `Golem.Project.Style` から import する。
  golem-layout-spec は、`src/Golem/LayoutSpec.hs` とテストの四つのファイルで `Sp` を使う。
- golem-driver の `.cabal` は、ライブラリ（55 行）、test-suite が import する共通の節 `driver-suite`（107 行）、golem-driver-global-test（314 行）で golem-length を宣言している。
- 0494 の検査（`scripts/ci/test-only-deps.sh`）は、test-suite の golem-* の依存が、ライブラリの依存の閉包にあるか、golem-test-support と golem-doc-gen（60 行の `TEST_ONLY`）のどちらかであることを確かめる。
  検査は cabal の計画（`plan.json`）をコンポーネントごとの要素で読み、golem-test-support については、ライブラリの要素からだけ依存を辿る検査も持つ（89-98 行）。
- golem-eval と golem-layout-spec のライブラリは、golem-project を経て golem-length に届く。
  そのため、0497 の分割で両パッケージの test-suite に golem-length を足しても、今の 0494 の検査は通る。
  0494 の検査を変える理由は、0497 ではなく、メンテナーの決定（ライブラリの依存の閉包に golem-length が無いパッケージの test-suite も、golem-length に依存してよい）である。
- golem-length を使うパッケージの一覧は、`docs/specifications.md` の 562 行にあり、golem-eval と golem-layout-spec を含まない。

## 実装すること

### golem-length をユーティリティのパッケージにする

- golem-length を、ユーティリティのパッケージとする。
  ユーティリティのパッケージのライブラリは、ほかの golem-* に依存しない（0114 の決まり）。
  ユーティリティのパッケージの test-suite は、golem-test-support に依存してよい。
  どのパッケージのライブラリ、実行ファイル、test-suite も、ユーティリティのパッケージに ADR なしに直に依存してよい。
- 0494 の検査で、test-suite が golem-length に依存することを、ライブラリの依存の閉包に無くても違反にしない。
  `scripts/ci/test-only-deps.sh` に、ユーティリティのパッケージの一覧（今は `golem-length` だけ）を、`TEST_ONLY` と別に置く。
  `TEST_ONLY` には入れない（ライブラリも依存してよいため）。
- ユーティリティのパッケージのライブラリの要素（`lib` と `lib:*`）から辿った依存の閉包に、ほかの golem-* のパッケージがあると、同じ検査を落とす。
  0114 の決まりを、検査で保つためである。
- ユーティリティのパッケージを足すには、新しい ADR で決める。

### 0497 の分割での import

- `Golem.Project.Style` の分割では、`Sp` を再 export しない。
  `Sp` を使うファイルは、`Golem.Length` から直に import する。
- golem-eval のライブラリと test-suite、golem-layout-spec のライブラリと test-suite のうち、`Sp` を使うものの `.cabal` に golem-length を足す。
  [root ADR 0493](0493-use-every-declared-golem-dependency.md) のとおり、宣言した依存は使う。

### 文書

- `CONTRIBUTING.md` の、0494 の決まりを書いた段落（174-176 行）に、ユーティリティのパッケージの決まりを書く。
- `CONTRIBUTING.en.md` には 0494 の段落が無いので、0494 の決まりとあわせて英語で書き足す。
- `docs/specifications.md` の 562 行の、golem-length を使うパッケージの一覧に、golem-eval と golem-layout-spec を足す。
- `docs/specifications.md` の「テストと開発だけに使うパッケージ」の節に、golem-length はユーティリティのパッケージで、どこからも直に依存してよいと書く。

### ステータスの記録

採択したら、[root ADR 0494](0494-no-golem-dependency-only-in-tests.md) のステータスを、`accepted` から次にする。

```text
superseded [{"part":"不変条件の I1","by":["docs/adr/0505-treat-golem-length-as-a-utility-package.md"],"kind":"supplement"}]
```

## 実装しないこと

- golem-length のほかに、ユーティリティのパッケージを足すこと。
- 今ある `Sp` の再 export のうち、0497 で分けないモジュールにあるものを変えること。
- 0497 の分割の順序と境目を変えること。

## 不変条件

- I1: test-suite が golem-length に依存し、そのパッケージのライブラリの依存の閉包に golem-length が無くても、0494 の検査は終了コード 0 で終わる（ほかに違反が無いとき）。
- I2: ユーティリティのパッケージのライブラリの要素から辿った依存の閉包に、ほかの golem-* のパッケージがあると、0494 の検査はその組を一行書いて終了コード 1 で終わる。ユーティリティのパッケージの test-suite の依存は、この検査の対象にしない。
- I3: `scripts/ci/test.sh` の既存の `root ADR 0494` のテストは、変えずに通る。

| 入力 | 期待 | 不変条件 |
| --- | --- | --- |
| test-suite だけが golem-length に依存する | 終了コード 0 | I1 |
| test-suite だけが golem-length と golem-pdf に依存する | golem-pdf の一行、終了コード 1 | I1, I3 |
| golem-length のライブラリが golem-color に依存する | その組の一行、終了コード 1 | I2 |
| golem-length の test-suite が golem-test-support に依存する | 終了コード 0 | I2 |
| 今の origin/main に、この ADR の import の直しを足したもの | 終了コード 0 | I3 |

## 受けいれ条件

なし。
不変条件のテストで足りるためである。

## テスト設計

`scripts/ci/test.sh` の 0494 のテストと同じく、小さな `plan.json` を組み立てて検査を動かすテストを足す。
名前に `root ADR 0505 I1` から `I3` を入れ、境界の表の行ごとに、標準エラーの行と終了コードを確かめる。
テストを先に書き、今の検査で I1 と I2 の行が落ちることを確かめてから、検査を直す。

## トレードオフ

golem-length は、どのパッケージからも依存されうる。
長さの単位はどの段階でも使う値なので、依存の図に golem-length への辺が増えても、図の読みやすさは大きく損なわれない。
ユーティリティのパッケージがほかの golem-* に依存しないことを検査で保ち、閉包の中だけで済む依存にとどめる。

## 参考文献

- [root ADR 0114](0114-sp-in-a-length-package.md)
- [root ADR 0493](0493-use-every-declared-golem-dependency.md)
- [root ADR 0494](0494-no-golem-dependency-only-in-tests.md)
- [root ADR 0497](0497-split-flow-style-and-file-by-responsibility.md)
