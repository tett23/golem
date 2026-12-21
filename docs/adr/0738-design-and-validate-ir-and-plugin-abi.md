# ADR 0738: 意味論 IR とプラグイン ABI の設計を確定し、妥当性の検査の手順を定める

Status: accepted-pending

## 文脈

ロードマップの項目「IR と ABI の設計と妥当性の検査」は、v1.0.0 の前に意味論 IR とプラグイン ABI の設計を確定し、その妥当性を検査すると定めている。
意味論 IR とプラグイン ABI は、v1.0.0 の後に変更すると配布済みのプラグインおよび外部ツールとの互換性を壊す。
そのため、記法、IR、ABI を変える残りの v1.0.0 作業より先に、設計の固定対象と妥当性検査の手順を確定する必要がある。

現在、Golem は `abiVersion` の更新規則（[root ADR 0052](0052-plugin-abi-version-bump-rule.md)）、v1.0.0 以降の互換性の約束（[root ADR 0174](0174-compatibility-promises-for-1-0.md)）、およびパッチリリースの判定（[root ADR 0212](0212-patch-release-check-on-the-inputs-of-the-previous-release.md)）を持つ。
しかし、CDDL、Haskell 型、CBOR 符号化と復号、`Golem.Doc.Validate`、およびプラグインの入出力契約の全体が整合して将来変更に耐えるかを、v1.0.0 リリース前に一括で検証して凍結する手順は定義されていない。
本 ADR は、凍結対象の境界、妥当性検査の項目、および凍結ゲートを通過しない場合の扱いを定める。

## 調査した事項

最新 `main`（`90c4c2ad4`）で次の事実を直接確認した。

- 正本スキーマである [golem-doc.cddl](https://github.com/tett23/golem/blob/90c4c2ad4220b3a987e3e9893039d8bb30932ac3/modules/golem-doc/schema/golem-doc.cddl)（236 行）の [5 行目](https://github.com/tett23/golem/blob/90c4c2ad4220b3a987e3e9893039d8bb30932ac3/modules/golem-doc/schema/golem-doc.cddl#L5) は `document = [abi-version: 9, file: uint64, blocks: [* block]]` を定義する。
- `abiVersion` は [IR.hs](https://github.com/tett23/golem/blob/90c4c2ad4220b3a987e3e9893039d8bb30932ac3/modules/golem-doc/src/Golem/Doc/IR.hs#L150-L151) と [Plugin.hs](https://github.com/tett23/golem/blob/90c4c2ad4220b3a987e3e9893039d8bb30932ac3/modules/golem-plugin/src/Golem/Plugin.hs#L105-L106) の両方で `9` に設定されている。
- [Cbor.hs の 104 行目](https://github.com/tett23/golem/blob/90c4c2ad4220b3a987e3e9893039d8bb30932ac3/modules/golem-doc/src/Golem/Doc/Cbor.hs#L104) が `abiVersion` を符号化し、[Cbor.hs の 508 行目](https://github.com/tett23/golem/blob/90c4c2ad4220b3a987e3e9893039d8bb30932ac3/modules/golem-doc/src/Golem/Doc/Cbor.hs#L508) および [Plugin.hs の 282 行目](https://github.com/tett23/golem/blob/90c4c2ad4220b3a987e3e9893039d8bb30932ac3/modules/golem-plugin/src/Golem/Plugin.hs#L282) が不一致を拒否する。
- [abi-version.sh](https://github.com/tett23/golem/blob/90c4c2ad4220b3a987e3e9893039d8bb30932ac3/scripts/ci/abi-version.sh#L37-L40)（180 行）は、直近の `v*` タグと現在の作業ツリーの間で `golem-doc.cddl` および `Validate.hs`（コメントと空白を除外）を比較し、`IR.hs` の `abiVersion` の増やし方を検査する。
  `Plugin.hs` の `abiVersion` と、`golem-doc.cddl` の `abi-version` のリテラルは、このスクリプトの比較の対象に入っていない。
- 既存の CDDL 検証テストは `golem-doc` のテストスイートの `Main.hs`、`IndexSpec.hs`、`NoteSpec.hs`、`CiteSpec.hs`、`TableSpec.hs` に分散し、個別のノードや拒否ケースを `cddl` CLI で検証している。
  `golem-doc-gen` のテストスイートの `CborSpec.hs` は、生成した文書の CBOR 往復、正規の符号化、`cddl` CLI の受理を確かめ、同じスイートの別のテストが、生成器が IR のすべてのコンストラクタを作ることを確かめている。
- [golem-doc.cddl の 38〜40 行目](https://github.com/tett23/golem/blob/90c4c2ad4220b3a987e3e9893039d8bb30932ac3/modules/golem-doc/schema/golem-doc.cddl#L38-L40) では `block-body` のタグ `17` が 3 通りの要素数（`[17, number]`、`[17, d, unit, x-from, line-style, gradient-name]`、`[17, d, unit, x-from, line-style]`）を共有している。
- [golem-doc.cddl の 46〜47 行目](https://github.com/tett23/golem/blob/90c4c2ad4220b3a987e3e9893039d8bb30932ac3/modules/golem-doc/schema/golem-doc.cddl#L46-L47) および [227〜236 行目](https://github.com/tett23/golem/blob/90c4c2ad4220b3a987e3e9893039d8bb30932ac3/modules/golem-doc/schema/golem-doc.cddl#L227-L236) は数式と定理ノード（[root ADR 0700](0700-encode-math-and-theorem-nodes-in-plugin-abi.md)、[root ADR 0723](0723-assign-free-cbor-tag-to-inline-math.md)）を定義している。
- [golem-doc.cddl の 180〜221 行目](https://github.com/tett23/golem/blob/90c4c2ad4220b3a987e3e9893039d8bb30932ac3/modules/golem-doc/schema/golem-doc.cddl#L180-L221) はプラグイン要求（`command-request`、`filter-request`、`block-command-request`、`check-data-request`）、応答（`response`、`check-data-response`）、および `description` を定義している。
- プラグインの応答の形の誤り（要素の数が違う応答、余分なバイトなど）は、ホストが `BadOutput` として拒み、diagnostic の G06009 になる。

## 実装すること

### 1. v1.0.0 凍結対象と ABI 境界の明文化

v1.0.0 で固定する ABI 契約は、`golem-doc.cddl` の全規則、`Golem.Doc.IR` の意味論 IR 型、`Golem.Doc.Cbor` の CBOR 符号化と復号規則、`Golem.Doc.Validate` の検証述語、および `Golem.Plugin` のホスト側エントリ規約とする。
これらに加えて、`abiVersion` の定数定義が `Golem.Doc.IR`、`Golem.Plugin`、`golem-doc.cddl` の三か所で必ず一致することを凍結条件に含める。
一方、組版幾何やレイアウト IR など `golem-doc` の外にある内部表現は、本契約の凍結対象に含めない（[golem-doc ADR 0001](../golem-doc/adr/0001-semantic-ir-in-cddl.md)）。

### 2. タグと形状の一意性検査

`block-body` と `inline-no-ruby` のタグについて、retired タグの復活が無いことと、同じタグの複数の形状が復号で一意に区別されることを検査する。
`golem-doc.cddl` の注釈が示す retired タグ（ブロックの `0`、`5`、`9`、インラインの `1`、`2`、`3`、`12`、`13`、`15`）は、新規ノードに割り当てない。
タグ `17` の 3 形状は、要素の数で区別する。
曖昧さや拡張性の欠陥が見つかったときは、v1.0.0 の凍結の前にタグを分ける ADR を別に起こす。

### 3. 全バリアントの網羅的な妥当性検査スイート

次の検査を、`golem-doc`、`golem-doc-gen`、`golem-plugin` のテストスイートで常に実行する。

1. 生成器が作るすべての `BlockBody` と `Inline` のコンストラクタについて、CBOR の往復一致と `cddl` CLI の受理を確かめる（`golem-doc-gen`）。
2. retired タグと、`abiVersion` の前後の版を持つ CBOR を、`Golem.Doc.Cbor` と `cddl` CLI がともに拒むことを確かめる（`golem-doc`）。
3. `Validate.hs` が拒む配置違反（箇条書きの項目の中の `PageControl` と `BlankLines`）を含む文書を、`Golem.Doc.Validate` と、プラグインのフィルタの応答の経路がともに拒むことを確かめる（`golem-doc`、`golem-plugin`）。
4. タグ `17` の 3 形状がそれぞれ一つのコンストラクタに復号され、ほかの要素の数が拒まれることを確かめる（`golem-doc`）。
5. `Golem.Doc.IR.abiVersion`、`Golem.Plugin.abiVersion`、`golem-doc.cddl` の `abi-version` のリテラルが同じ整数であることを確かめる（`golem-plugin`）。

### 4. スキーマ凍結ゲートと CI

`scripts/ci/abi-version-agree.sh` を足し、`IR.hs`、`Plugin.hs`、`golem-doc.cddl` の `abiVersion` の三点一致を CI で常に検査する。
`v*` のタグが無くても検査する点で、`abi-version.sh` と分ける。

`scripts/ci/abi-version.sh` の比較の対象に `Cbor.hs` は加えない。
符号化の変更は、上の 1 と 2 の往復と拒否のテストで守る。
`Cbor.hs` はコメントや内部の関数の整理でも変わるので、ファイルの比較では ABI の変更と区別できないためである。

v1.0.0 以降は、[root ADR 0052](0052-plugin-abi-version-bump-rule.md)、[root ADR 0174](0174-compatibility-promises-for-1-0.md)、[root ADR 0212](0212-patch-release-check-on-the-inputs-of-the-previous-release.md) に従い、パッチリリースで ABI 構成ファイルを変更しない。

### 5. 未解決の IR 変更項目との順序関係

採択済みの [root ADR 0739](0739-finalize-style-engine-and-emet-style-format.md)（accepted-pending）と [root ADR 0740](0740-general-rules-for-stacked-layout-commands.md) の残りの実装が IR や ABI に変更を要求する場合、それらを本 ADR の最終凍結ゲート（受けいれ条件 A2）より前に反映する。
最終凍結ゲートを通過した後に IR または ABI の破壊的変更が必要になった場合は、v1.0.0 のタグ作成を止め、変更用の ADR を採択してから再検査する。

## 実装しないこと

- 本 ADR では `golem-doc.cddl` の既存タグ番号やフィールド構造を書き換えない。タグ `17` の分離や個別ノードの整理が必要な場合は、独立した ADR で実施する。
- レイアウト IR、PDF 描画命令、および `style.toml` のキー体系の凍結は扱わない（スタイルエンジンは [root ADR 0739](0739-finalize-style-engine-and-emet-style-format.md) で扱う）。
- Emet から WebAssembly プラグインへ変換するコンパイラの設計は扱わない。
- `abiVersion` を現在の `9` から上げるかどうかは本 ADR では決めない。実際の変更有無に応じて [root ADR 0052](0052-plugin-abi-version-bump-rule.md) の規則で判定する。

## 型とデータ構造

凍結と検査の対象になる主要定義の対応を次の表に示す。
コードの変更は検査ハーネスの追加にとどめ、製品側の定義は維持する。

| 層 | 正本ファイル | 凍結する主な定義 |
| --- | --- | --- |
| スキーマ | `modules/golem-doc/schema/golem-doc.cddl` | `document`、`block-body`、`inline-no-ruby`、`page-control`、`expr`、`command-request`、`filter-request`、`block-command-request`、`response`、`description` |
| Haskell IR | `modules/golem-doc/src/Golem/Doc/IR.hs` | `abiVersion`、`Document`、`Block`、`BlockBody`、`Inline`、`PageControl`、`BreakKind`、`ChannelBlock` |
| 符号化と復号 | `modules/golem-doc/src/Golem/Doc/Cbor.hs` | `documentTerm`、各バリアントの CBOR タグおよび `abiVersion` 検証 |
| 意味論検証 | `modules/golem-doc/src/Golem/Doc/Validate.hs` | `validateDocument`、`validateBlocks`、`validateInlines`、`validateCommandBlocks` |
| プラグイン境界 | `modules/golem-plugin/src/Golem/Plugin.hs` | `abiVersion`、`AbiMismatch`、要求と応答の CBOR 契約 |

## 不変条件

- I1: `Golem.Doc.IR.abiVersion`、`Golem.Plugin.abiVersion`、および `golem-doc.cddl` の `abi-version` は常に同じ整数値を持つ。
- I2: 生成器が作るすべての正当な `Document` 値（全 `BlockBody` と `Inline` のコンストラクタを含む）は、`Golem.Doc.Cbor` で往復一致し、`cddl` CLI による `golem-doc.cddl` 検証を通過する。
- I3: retired タグ（ブロック `0`、`5`、`9`、インライン `1`、`2`、`3`、`12`、`13`、`15`）および異なる `abi-version` を持つ CBOR 入力は、`Golem.Doc.Cbor` と `cddl` CLI の双方で拒否される。
- I4: `Golem.Doc.Validate` が拒否する構造違反（箇条書きの項目の中の `PageControl` や `BlankLines` など）を含む `Document` は、プラグインのフィルタが返しても受理されない。
- I5: タグ `17` の要素数 2、5、6 の形状は、それぞれちょうど一つの `PathRef` のコンストラクタへ復号され、ほかの要素数は拒否される。
- I6: `scripts/ci/abi-version.sh` は、`golem-doc.cddl` または `Validate.hs` が直近 `v*` タグと異なる場合に、規則どおりの `abiVersion` でなければ非 0 で終了する。

| 入力 | 期待 | 不変条件 |
| --- | --- | --- |
| `abiVersion` が `IR.hs`、`Plugin.hs`、および `golem-doc.cddl` で一致する状態 | 三点一致検査が成功する | I1 |
| `Plugin.hs` の `abiVersion` だけが異なる状態 | 三点一致検査が 1 で終わる | I1 |
| `golem-doc.cddl` の `abi-version` だけが異なる状態 | 三点一致検査が 1 で終わる | I1 |
| 全 `BlockBody` と `Inline` のコンストラクタを含む生成した `Document` | CBOR 往復が等しく、`cddl` CLI が受理する | I2 |
| 不正な `abi-version`（`abiVersion - 1`、`abiVersion + 1`）の CBOR | `Golem.Doc.Cbor` と `cddl` CLI が拒否する | I3 |
| retired タグ 9 種それぞれの CBOR | `Golem.Doc.Cbor` と `cddl` CLI が拒否する | I3 |
| `ListItem` 内に配置された `PageControl` または `BlankLines` | `Golem.Doc.Validate` がエラーを返し、フィルタの応答なら拒否される | I4 |
| タグ `17` の 3 形状（要素数 2、5、6）の CBOR | 各形状が別の `PathRef` のコンストラクタへ復号される | I5 |
| タグ `17` の要素数 3、4、7 の CBOR | 復号が拒否する | I5 |
| 直近 `v*` タグから `golem-doc.cddl` のみ変更して `abiVersion` 未更新 | `scripts/ci/abi-version.sh` が終了コード 1 を返す | I6 |

## 受けいれ条件

- A1: `golem-doc`、`golem-doc-gen`、`golem-plugin` のテストスイートに I1 から I5 を確かめるテストがあり、CI ですべて通過する。
- A2: `golem-doc.cddl` の全タグと全形状、retired タグの検査結果、タグ `17` の扱いの判定、および `golem-doc.cddl` の SHA-256 を、`docs/audits/` の新しい監査記録として保存する。
  この記録は、v1.0.0-rc を切るときに、そのときの `main` で作る。
  IR と ABI の検査はすべての実装の後に行うので（[root ADR 0438](0438-place-text-frames-anywhere-on-a-page.md) の注記）、ほかの v1.0.0 の実装が済む前に作った記録は凍結の根拠にならないためである。
- A3: `scripts/ci/abi-version.sh` と `scripts/ci/abi-version-agree.sh` が CI で常時実行され、`scripts/ci/test.sh` で意図的な不一致で失敗することを確認する。

## テスト設計

テストの名前は `root ADR 0738` と不変条件の番号で始める。

- I1: `golem-plugin` のテストで、`IR.hs` と `Plugin.hs` の定数と、`golem-doc.cddl` を読んで取り出した `abi-version` を比べる。`scripts/ci/test.sh` で、三点一致検査が一致で 0、一か所の不一致で 1 を返すことを確かめる。
- I2: `golem-doc-gen` の CBOR の往復と `cddl` CLI のテストに番号を付ける。生成器がすべてのコンストラクタを作ることは、同じスイートの網羅のテストが確かめる。
- I3: retired タグ 9 種と `abiVersion - 1`、`abiVersion + 1` の CBOR を `Golem.Doc.Cbor` と `cddl` CLI に渡して拒否を確認する。
- I4: 配置規則違反を含む `Document` を `Golem.Doc.Validate` と `golem-plugin` のフィルタ応答経路に通して拒否を確認する。
- I5: タグ `17` の 3 形状それぞれの CBOR 復号結果を確かめ、要素数 3、4、7 が拒否されることを確認する。
- I6: `scripts/ci/test.sh` の `abi-version.sh` の既存のテストケースに番号を付ける。
- A2: `docs/audits/` に追加した監査記録の目視と、`adr-guard` による記録の変更不可検査で確認する。

## トレードオフ

全バリアントを生成器の網羅に頼ると、新しいノードを追加するたびに生成器と網羅のテストの更新が必要になる。
しかし、この制約は `Golem.Doc.IR` と `golem-doc.cddl` の乖離をリリース前に確実に捕まえる安全網として機能する。

タグ `17` の 3 形状統合を本 ADR で解消しないため、スキーマ上は一つのタグ番号に複数意味が同居したまま残る。
その代わり、既存の CBOR データやテストの互換性を維持しつつ、まずは現在の設計の曖昧さとリスクを監査で可視化できる。

`Cbor.hs` をファイルの比較に加えないので、符号化の変更をテストが捕まえない場合は、`abiVersion` の更新を忘れうる。
その危険は、往復と拒否のテストと、v1.0.0-rc の監査記録で抑える。

## 参考文献

- [docs/roadmap.md](../roadmap.md)（項目「IR と ABI の設計と妥当性の検査」）
- [golem-doc ADR 0001](../golem-doc/adr/0001-semantic-ir-in-cddl.md)（CDDL による意味論 IR の正本定義）
- [golem-doc ADR 0006](../golem-doc/adr/0006-integer-range-in-ir.md)（IR の整数範囲）
- [golem-plugin ADR 0001](../golem-plugin/adr/0001-wasm-host-and-abi.md)（Wasm ホストと ABI）
- [root ADR 0052](0052-plugin-abi-version-bump-rule.md)（ABI バージョン更新規則）
- [root ADR 0174](0174-compatibility-promises-for-1-0.md)（v1.0.0 以降の互換性の約束）
- [root ADR 0212](0212-patch-release-check-on-the-inputs-of-the-previous-release.md)（パッチリリースの判定）
- [root ADR 0438](0438-place-text-frames-anywhere-on-a-page.md)（IR と ABI の検査の時期の注記）
- [root ADR 0700](0700-encode-math-and-theorem-nodes-in-plugin-abi.md)、[root ADR 0723](0723-assign-free-cbor-tag-to-inline-math.md)（数式と定理ノードの符号化）
- [root ADR 0739](0739-finalize-style-engine-and-emet-style-format.md)、[root ADR 0740](0740-general-rules-for-stacked-layout-commands.md)
