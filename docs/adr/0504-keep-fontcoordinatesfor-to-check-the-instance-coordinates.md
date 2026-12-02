# ADR 0504: インスタンスの座標を確かめる fontCoordinatesFor を、公開の例外として残す

Status: accepted-pending

## 文脈

[root ADR 0358](0358-font-instance-selection.md) の不変条件 1 は、「計測、描画、サブセットに渡す軸座標は各軸で一致する」と決めた。
golem-font のテストは、この不変条件を `fontCoordinatesFor` で確かめる。
`fontCoordinatesFor` は、シェイピング（HarfBuzz の font）、メトリクス（FreeType の face）、サブセット（埋め込みの入力）の三つが持つ軸座標を読む。

[root ADR 0495](0495-no-src-code-only-for-tests.md) は、`src` にテストのための別の入り口を置かないと決めた。
`fontCoordinatesFor` は製品のどこでも使われず、0495 I1 の検査が挙げる。
[root ADR 0502](0502-allow-the-public-names-that-adrs-decide.md) の一覧には、ADR が公開を決めた名前だけを入れられる。

製品の出力（PDF の字の幅と組みの送り）から確かめる形も考えられる。
しかし、製品の出力の数は丸めた値なので、座標が少しずれても出力が変わらない見込みがある（未確認）。
出力から確かめる形は、今の検査より弱くなる見込みである。

メンテナーは、2026-12-02 に、`fontCoordinatesFor` を公開の名前として残し、0502 の一覧に入れると決めた。

## 調査した事項

origin/main（[a78bd7f](https://github.com/tett23/golem/commit/a78bd7f7498c03a6cb20ed0c372c9be01c0c46d6)）で、次のことを確かめた。

- `fontCoordinatesFor` は、`Golem.Font` で定義し、公開する（[Font.hs#L466-L478](https://github.com/tett23/golem/blob/a78bd7f7498c03a6cb20ed0c372c9be01c0c46d6/modules/golem-font/src/Golem/Font.hs#L466-L478)）。
  三つの持ち主は、型 `CoordinatesUse` で選ぶ（[Font.hs#L405-L413](https://github.com/tett23/golem/blob/a78bd7f7498c03a6cb20ed0c372c9be01c0c46d6/modules/golem-font/src/Golem/Font.hs#L405-L413)）。
- C の `golem_font_coords_for` は、シェイピングでは HarfBuzz の font の座標を、メトリクスでは FreeType の face の座標を読む（[golem_font.c#L398-L425](https://github.com/tett23/golem/blob/a78bd7f7498c03a6cb20ed0c372c9be01c0c46d6/modules/golem-font/cbits/golem/golem_font.c#L398-L425)）。
  サブセットでは、製品と同じ `pin_axes` で新しい入力を作り、その軸の既定値を読む。
- golem-font のテスト（`modules/golem-font/test/InstanceSpec.hs` の 28-55 行）は、三つの座標が `fontCoordinates` と一致することを、`ADR 0358 I1` を名前に入れて確かめる。
  比べる精度は、fvar の 16.16 の固定小数点の値を float にしたものである。
- `fontCoordinatesFor` は、0358 が名前を挙げる関数ではない。

## 実装すること

- `fontCoordinatesFor` と `CoordinatesUse` を、今のとおり `Golem.Font` から公開する。
- `scripts/ci/test-only-code-allow.tsv` に、次の行を足す。

| ファイル | 名前 | 根拠の ADR |
| --- | --- | --- |
| `modules/golem-font/src/Golem/Font.hs` | `fontCoordinatesFor` | `docs/adr/0504-keep-fontcoordinatesfor-to-check-the-instance-coordinates.md` |

- 一覧の行の前の注釈に、この名前はテストのための例外であり、0358 の不変条件 1 を確かめるために残すと書く。
- `fontCoordinatesFor` の Haddock に、テストが 0358 の不変条件 1 を確かめるための関数で、製品は使わないと書く。

この ADR は、`fontCoordinatesFor` の公開を決める ADR として、0502 の「一覧に足すときの決まり」に当たる。

### ステータスの記録

採択したら、[root ADR 0502](0502-allow-the-public-names-that-adrs-decide.md) のステータスを次にする。
0502 の「公開を決めていない名前」の節は、`fontCoordinatesFor` を含む名前を一覧に入れず、公開をやめると決めた。
この ADR は、そのうち `fontCoordinatesFor` だけを一覧に入れる。

```text
superseded [{"part":"公開を決めていない名前","by":["docs/adr/0504-keep-fontcoordinatesfor-to-check-the-instance-coordinates.md"],"kind":"supplement"}]
```

## 実装しないこと

- 0358 の不変条件 1 を、製品の出力から確かめる形に変えること。
- 三つの座標を製品の側で比べ、食い違えば diagnostic を出すこと。
- テストのための例外の名前を、ほかに足すこと。
  足すときは、名前ごとに新しい ADR で決める。

## 不変条件

- I1: `scripts/ci/test-only-code-allow.tsv` に、`modules/golem-font/src/Golem/Font.hs` と `fontCoordinatesFor` の組が、この ADR を根拠にしてちょうど一行ある。
- I2: 0495 I1 の検査は、`fontCoordinatesFor` を報告しない。
- I3: golem-font の `ADR 0358 I1` のテストは、今のとおり `fontCoordinatesFor` で三つの座標を比べる。

| 入力 | 期待 | 不変条件 |
| --- | --- | --- |
| `scripts/ci/test-only-code-allow.tsv` | `fontCoordinatesFor` の行が一行、根拠はこの ADR | I1 |
| `sh scripts/ci/test-only-code.sh --report` | `fontCoordinatesFor` の行が無い | I2 |
| golem-font-test | `ADR 0358 I1` のテストが通る | I3 |

## 受けいれ条件

なし。
不変条件の確かめで足りるためである。

## テスト設計

`scripts/ci/test.sh` のリポジトリに動かすテスト（今は一覧の 7 つの組を確かめる）に、`modules/golem-font/src/Golem/Font.hs: fontCoordinatesFor` の組を足し、名前に `root ADR 0504 I2` を入れる。
I1 は、`scripts/ci/test-only-code-allow.tsv` のこの組の行を数えて一行であることを確かめる検査を、`root ADR 0504 I1` の名前で `scripts/ci/test.sh` に足す。
I3 は、golem-font-test の既存のテストで確かめる。

## トレードオフ

`fontCoordinatesFor` は、製品が使わない公開の関数として残る。
0495 の決まりの例外を一つ認めることになる。
その代わりに、三つの座標が 16.16 の精度で一致するという強い検査を保つ。
製品の出力から同じ強さで確かめられるようになったら、この ADR を取りやめ、名前を消す。

## 参考文献

- [root ADR 0358](0358-font-instance-selection.md)
- [root ADR 0495](0495-no-src-code-only-for-tests.md)
- [root ADR 0502](0502-allow-the-public-names-that-adrs-decide.md)
