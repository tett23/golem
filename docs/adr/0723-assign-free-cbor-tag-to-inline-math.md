# ADR 0723: インライン数式の CBOR タグを空いている 37 に移す

Status: accepted-pending

## 文脈

[root ADR 0700](0700-encode-math-and-theorem-nodes-in-plugin-abi.md) は、インライン数式に `inline-no-ruby` のタグ 36、ディスプレイ数式に `block-body` のタグ 37、定理の頭書きを持つ段落に `block-body` のタグ 38 を割り当てた。
しかし、`main` の現在の CDDL では、別の ADR がすでに `inline-no-ruby` のタグ 36 を使用している。
同じ直和型でタグが衝突すると CBOR の節点を一意にデコードできないため、インライン数式に空いているタグを割り当て直す必要がある。

## 調査した事項

`main` の `57e3bc625` における `modules/golem-doc/schema/golem-doc.cddl` を確認した。
`inline-no-ruby`（`modules/golem-doc/schema/golem-doc.cddl:70-100`）では、タグ 0、5 から 11、14、16 から 36 が使用中であり、12、13、15 は廃止済み（再利用不可）で、次の空きタグは 37 である。
`block-body`（`modules/golem-doc/schema/golem-doc.cddl:21-40`）では、タグ 1 から 4、6 から 8、10 から 19 が使用中であり、0、5、9 は廃止済みで、37 と 38 は空いている。
`inline-no-ruby` と `block-body` は別の直和型であり、両者はタグ空間を共有しない。

## 実装すること

[root ADR 0700](0700-encode-math-and-theorem-nodes-in-plugin-abi.md) の「実装すること」「型とデータ構造」「不変条件」「テスト設計」のうち、インライン数式 `math-inline` に割り当てる `inline-no-ruby` のタグを 36 から 37 に変更する。
ディスプレイ数式 `math-block-body` の `block-body` タグ 37 と、定理の頭書きを持つ段落 `theorem-body` の `block-body` タグ 38 は変更しない。
採択時は [root ADR 0700](0700-encode-math-and-theorem-nodes-in-plugin-abi.md) のステータスを `superseded-pending`（対象部分 `"インライン数式のタグ"`、修正先は本 ADR）に更新する。

## 実装しないこと

`math-inline` 以外の各節点の配列構造と欄の型、`block-body` のタグ 37 と 38、および ABI バージョンの規則は変更しない。

## 型とデータ構造

`inline-no-ruby` の直和型に、タグ 37 の `math-inline` を追加する。

```cddl
math-inline = [37, span, source: tstr, math-expr]
```

## 不変条件

- I1: `inline-no-ruby` のタグ 36（[root ADR 0661](0661-regex-style-boxes.md) のボックス）とタグ 37（`math-inline`）は、それぞれ独立にエンコード・デコードでき、互いに誤解釈されない。
- I2: `block-body` のタグ 37（`math-block-body`）およびタグ 38（`theorem-body`）は、ホスト、Emet、Rust SDK 間で往復できる。
- I3: `inline-no-ruby` に `block-body` 用の形式や型不一致の `math-inline` が置かれた場合、および `block-body` に `math-inline` の形式が置かれた場合、無効な意味論 IR として拒否される。

| 入力 | 期待 | 不変条件 |
| --- | --- | --- |
| タグ 36 の正規表現ボックスとタグ 37 のインライン数式を含む段落 | 両節点が元の型と値のまま往復する | I1 |
| タグ 37 のディスプレイ数式とタグ 38 の定理の段落 | ホスト、Emet、Rust SDK で同じ値にデコードされる | I2 |
| `block-body` 位置の `[37, span, "x", [0, "x"]]` や `inline-no-ruby` 位置の `[37, "x", "equation", ...]` | 無効な意味論 IR として拒否される | I3 |

## 受けいれ条件

- A1: I1 から I3 のテストと `scripts/ci/abi-version.sh` が通る。
- A2: `modules/golem-doc/schema/golem-doc.cddl` と SDK の利用者向け文書に `math-inline` のタグ 37 が記載される。

## テスト設計

`root ADR 0723 I1: distinguish regex box tag 36 and math-inline tag 37` で、タグ 36 とタグ 37 の往復と非干渉を照合する。
`root ADR 0723 I2, I3: round trip and reject misplaced math tags` で、`math-inline`（37）、`math-block-body`（37）、`theorem-body`（38）の往復と誤配置と型不一致の拒否を照合する。
A2 ではメンテナーが CDDL と SDK 文書のタグ番号を照合する。

## トレードオフ

`math-inline` と `math-block-body` が数値上同じ 37 になるが、両者は別の直和型に属するため曖昧さは生じない。
[root ADR 0700](0700-encode-math-and-theorem-nodes-in-plugin-abi.md) の `block-body` 側（37 と 38）を変更しないため、修正範囲が最小になる。

## 参考文献

- [root ADR 0700](0700-encode-math-and-theorem-nodes-in-plugin-abi.md)
- [root ADR 0661](0661-regex-style-boxes.md)
- `modules/golem-doc/schema/golem-doc.cddl`（`57e3bc625`）
