# ADR 0503: G08001 と、フォントを読まないテストのための FontProvider を退役させる

Status: accepted-pending

## 文脈

`noFontProvider` は、フォントを読まずに PDF の経路の手前までを確かめるための `FontProvider` である。
PDF を作ろうとすると、どの入力でも G08001 を一つ返す。
製品の `golem` のコマンドは、本物のフォントを読む `golemFontProvider` を使い、`noFontProvider` を使わない。

[root ADR 0495](0495-no-src-code-only-for-tests.md) は、`src` にテストのための別の実装を置かないと決めた。
`noFontProvider` はこれに当たり、0495 I1 の検査も、製品で使われない公開の名前として挙げる。
[root ADR 0502](0502-allow-the-public-names-that-adrs-decide.md) の一覧に入れる根拠も無い（ADR が公開を決めた名前ではない）。

`noFontProvider` を消すと、G08001 を出すコードが無くなる。
メンテナーは、2026-12-02 に、`noFontProvider` を消し、G08001 を退役させると決めた。

## 調査した事項

origin/main（[a78bd7f](https://github.com/tett23/golem/commit/a78bd7f7498c03a6cb20ed0c372c9be01c0c46d6)）で、次のことを確かめた。

- `noFontProvider` は golem-typeset の `Golem.Typeset.Fonts` で定義する（[Fonts.hs#L184-L187](https://github.com/tett23/golem/blob/a78bd7f7498c03a6cb20ed0c372c9be01c0c46d6/modules/golem-typeset/src/Golem/Typeset/Fonts.hs#L184-L187)）。
  `Golem.Typeset`（[Typeset.hs#L21](https://github.com/tett23/golem/blob/a78bd7f7498c03a6cb20ed0c372c9be01c0c46d6/modules/golem-typeset/src/Golem/Typeset.hs#L21)）と golem-driver の `Golem.Driver`（[Driver.hs#L42](https://github.com/tett23/golem/blob/a78bd7f7498c03a6cb20ed0c372c9be01c0c46d6/modules/golem-driver/src/Golem/Driver.hs#L42)）が再 export する。
- `git grep -n "G08001\|noFontProvider" -- modules` で、G08001 を出すのは `noFontProvider` だけであることを確かめた。
  ほかに出てくるのは、`docs/diagnostics.md` から作る埋め込みの説明（`Golem/Evaluate/Explain/Embedded.hs`）と、テストだけである。
- `noFontProvider` を使うテストは二つある。
  - golem-driver の `DiagnosticsSpec.hs` の 818-820 行：G08001 のメッセージを確かめる。
  - golem-driver の `PdfSpec.hs` の 62-63 行：本文のフォントが無いときの G08007 が、フォントを読む前に出ることを確かめる（[golem-driver ADR 0016](../golem-driver/adr/0016-output-and-layout-diagnostic-codes.md)）。
- `FontProvider` の型と値の構築子は、`Golem.Driver` が `FontProvider (..)` として公開する（Driver.hs の 40 行）。
  テストは、自分で `FontProvider` の値を作れる。
- [golem-driver ADR 0016](../golem-driver/adr/0016-output-and-layout-diagnostic-codes.md) は「コードは使い回さないので、G08001 はこのまま `noFontProvider` に残す」と決めた（0016 の 158 行）。
  `docs/diagnostics.md` の G08001 の節（14191 行から）は、状態を「使用中」と書く。
- `docs/diagnostics.md` の 36 行は、「使わなくなったコードは、節を消さずに状態を「廃止」にする」と決めている。

## 実装すること

- `noFontProvider` を、`Golem.Typeset.Fonts` から消す。
  `Golem.Typeset` と `Golem.Driver` の再 export も消す。
- G08001 を退役させる。
  `docs/diagnostics.md` の G08001 の節は、ほかの廃止したコードの節（たとえば 1985 行からの節）と同じ形に直す。
  - 状態を「廃止」にする。
  - 意味の段落を「廃止した。」で始め、「フォントを読まないテストのための設定で PDF を作ろうとしたときに出したが、その設定を消したので、このコードは出なくなった」と続ける。
  - 「主な原因」の小見出しを消す。
  - ADR の行に、この ADR を「（廃止した）」と添えて足す。
  - 直し方は「利用者が直すことはない」のまま残す。
  コードは使い回さない。
- 埋め込みの説明を、`scripts/gen-embedded.sh` で作り直す。
- テストを直す。
  - `DiagnosticsSpec.hs` の G08001 のテストを消す。
  - `PdfSpec.hs` の 62-63 行は、テストの中で、呼ばれたら `IORef` に印を付ける `FontProvider` の値を作り、それを渡して、G08007 が一つだけ出て、印が付いていないことを確かめる形にする。
    同じテストの前半（55-60 行、本物のフォントの読み込みでのメッセージの確認）は今のまま残す。
    フォントを読む前に G08007 が出るという性質は、今のとおり確かめる。
- golem-typeset の `Golem.Typeset` の冒頭の注釈（6-8 行）を直す。注釈は golem-font を未実装と書き、`noFontProvider` がそれを報告すると書くが、どちらも今の事実と違う。

### ステータスの記録

採択したら、次の二つの ADR のステータスの配列に、今の要素を残したまま、この ADR の要素を足す。

[golem-driver ADR 0016](../golem-driver/adr/0016-output-and-layout-diagnostic-codes.md)：

```text
superseded [{"by":["docs/adr/0061-five-digit-diagnostic-codes.md"],"part":"コードの形"},{"part":"G08001 のメッセージ","by":["docs/adr/0503-retire-g08001-and-the-font-provider-for-tests.md"],"kind":"replace"}]
```

[root ADR 0192](0192-split-pdf-typesetting-from-golem-driver.md)：

```text
superseded [{"by":["docs/adr/0196-pass-project-vars-to-golem-typeset.md"],"part":"`PdfInput` の `piProjectVars` と、`Golem.Driver` が export する `projectVarTexts`"},{"part":"2. golem-typeset を作る の noFontProvider の export","by":["docs/adr/0503-retire-g08001-and-the-font-provider-for-tests.md"],"kind":"replace"}]
```

## 実装しないこと

- G08001 の番号をほかの原因に使うこと。
- 本物のフォントを読まずに PDF を作る製品の経路を足すこと。
- テストのための `FontProvider` を、テストの補助のパッケージ（golem-test-support）に置くこと。
  使うテストは golem-driver の二つだけなので、それぞれのテストの中に書く。

## 不変条件

- I1: `modules/` の `src`、`src-*`、`app` に、`noFontProvider` の名前は、埋め込みの説明（`docs/diagnostics.md` から作るもの）のほかに無い。
- I2: `modules/` の `src`、`src-*`、`app` に、G08001 を出すコードは無い。
- I3: `docs/diagnostics.md` の G08001 の節は残り、状態は「廃止」である。
- I4: 本文のフォントを書かない `style.toml` で PDF を作ると、`FontProvider` を呼ぶ前に G08007 を一つだけ出す。

| 入力 | 期待 | 不変条件 |
| --- | --- | --- |
| `git grep -n noFontProvider -- 'modules/*/src*/*' 'modules/*/app/*'` | `Golem/Evaluate/Explain/Embedded.hs` のほかに何も出ない | I1 |
| `git grep -n G08001 -- 'modules/*/src*/*' 'modules/*/app/*'` | `Golem/Evaluate/Explain/Embedded.hs` のほかに何も出ない | I2 |
| `golem explain G08001` | 状態が「廃止」の説明 | I3 |
| 本文のフォントが無い `style.toml` と、呼ばれたら失敗する `FontProvider` | G08007 が一つ、`FontProvider` は呼ばれない | I4 |

## 受けいれ条件

なし。
不変条件のテストで足りるためである。

## テスト設計

I2 と I3 は、golem-driver の `DiagnosticsSpec.hs` の既存のテストで確かめる。
「every code in use is in the sources」（428-432 行）は、G08001 を「使用中」のまま残すと落ちる。
「no retired code is in the sources」（446-448 行）は、G08001 を出すコードが残ると落ちる。
I1 は、0495 I1 の検査（`scripts/ci/test-only-code.sh`）が `noFontProvider` を挙げなくなることと、`scripts/ci/test.sh` に足す `root ADR 0503 I1` の grep の検査で確かめる。
この grep の検査は、直す前の今の HEAD で落ちることを確かめてから、実装する。
I4 は、`PdfSpec.hs` の直したテストに `root ADR 0503 I4` を名前に入れる。

## トレードオフ

フォントを読まずに PDF の経路の手前までを確かめたいテストは、そのテストの中で `FontProvider` を作る。
同じ値が二つのテストに書かれることがあるが、テストのための実装を `src` に置かないほうを選んだ。

## 参考文献

- [golem-driver ADR 0016](../golem-driver/adr/0016-output-and-layout-diagnostic-codes.md)
- [root ADR 0192](0192-split-pdf-typesetting-from-golem-driver.md)
- [root ADR 0495](0495-no-src-code-only-for-tests.md)
- [root ADR 0502](0502-allow-the-public-names-that-adrs-decide.md)
