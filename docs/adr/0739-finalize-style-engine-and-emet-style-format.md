# ADR 0739: スタイルとレイアウトエンジンの確定、Emet が出力するスタイル形式、および `@style` の Emet 移行方針を定める

Status: accepted-pending

## 文脈

[docs/roadmap.md](../roadmap.md) の「IR、ABI、レイアウトエンジンの基盤」は、v1.0.0 でスタイルとレイアウトエンジンの仕様を確定し、それに合わせて Emet 関数が返せるスタイルの形式を定めると記している。
さらに 2026-12-08 のメンテナーの決定により、`@style` 命令自体も v1.x の移行を待たずに v1.0.0 で Emet に移すことが求められている。
また、同じ項目は未決事項として言及されていた「Emet で書いた組み込みの命令をどの形で Golem に入れるか」の整理も要求している。

現在、組み込みの命令を Emet に書き換える形式については、すでに [root ADR 0611](0611-rewrite-built-in-commands-only-as-bundled-emet.md) が「Golem に同梱する Emet の形だけを使い、`manifest.toml` に上書き宣言キーを足さない」と決定済みである。
一方、Emet の実行基盤は [root ADR 0730](0730-update-emet-pin-and-embed-export-conventions.md)〜[root ADR 0734](0734-remove-legacy-haskell-emet-interpreter.md) によって旧 Haskell 製 Emet インタプリタから `tett23/emet` 組み込み（`Golem.Emet.Embed`）へ移行した。
本 ADR は、現在の `tett23/emet` 基盤の上でスタイルとレイアウトエンジンの境界を確定し、Emet が返せるスタイル表現の形式と、`@style` の段階的な同梱 Emet 移行方針を定める。

## 調査した事項

最新 `main`（`90c4c2ad4`）で次の事実を直接確認した。

- スタイル定義の正本データ型は `modules/golem-project/src/Golem/Project/Style/Types.hs` にあり、`CharStyleDef`（549 行）および `ParaStyleDef`（621 行）を定義する。
- 同ファイル群には `Schema.hs`、`Read.hs`、`Fonts.hs`、`Resolve.hs`、`PathAnchors.hs`、`Checks.hs`、`Local.hs` が存在し、`style.toml` と `@style-def` の検証と解決を担っている。
- `modules/golem-emet/src/Golem/Emet/Embed/Prelude.hs` は、Emet 側へ公開する型として `CharStyle Symbol (List Inline)`（72 行）、`KeyedParagraph Symbol (List StyleKey) Inlines`（133 行）、`KeyedTableBlock Table (List StyleKey)`（139 行）、`KeyedTheoremBlock String (List StyleKey) TheoremHead Inlines`（151 行）、`StyleKey = StyleKey String StyleValue`（161 行）、および `StyleValue = StyleWord String | StyleString String`（162 行）を定義する。
- 同 `Prelude.hs` は `style :: Symbol -> List Inline -> List Inline`（196-197 行）および `styled :: Symbol -> Inlines -> Blocks`（322-323 行）を提供し、名前参照とキー上書きを扱う構造を持つ。
- `modules/golem-eval/src/Golem/Eval/File/Block.hs:954` は組み込みの `@style` を `styleBody`（2804-2873 行）へ分岐させている。
- `styleBody` は対象ブロックの種類に応じて、`table`（表スタイル、`G02319`）、`path`（線スタイル、`G02328`、`G02161`）、Emet やプラグインの出力コマンド（`commandStyled`、2834-2840 行）、および段落群（`paragraphStyled`、2868-2873 行）の 4 経路に分かれる。
- `modules/golem-eval/src/Golem/Eval/Builtin.hs:324` と `355` により、ブロックの `style` は `OverridableBlock` に含まれる一方、`style-def` は `fixedBlockCommands`（392 行）に含まれる。
- 旧 Haskell 製 Emet の `Golem.Emet.Builtins` は [root ADR 0734](0734-remove-legacy-haskell-emet-interpreter.md) で削除され、`modules/golem-emet/src/Golem/Emet/Host.hs:44-55` の `BundledAction` 型と `HostEffect`（89-98 行）のみがアダプタ層に残っている。
- [root ADR 0611](0611-rewrite-built-in-commands-only-as-bundled-emet.md) は、組み込みコマンドの Emet 移行を同梱形式のみに限定し、書き換え前後で意味論 IR、diagnostics、依存関係、および出力バイト列を一致させると定めている。

## 実装すること

### 1. スタイルエンジンとレイアウトエンジンの責務境界の確定

v1.0.0 におけるスタイルとレイアウトのパイプラインを、次の 4 段階の責務境界で確定する。

1. **宣言と検証**（`golem-project` と `golem-eval`）: `style.toml` と `@style-def` が、名前付きスタイル（段落、文字、表、線、グラデーション、正規表現）の正本定義を保持し、型、範囲、および継承（`based-on`）を検証する。
2. **意味論 IR での参照**（`golem-doc`）: 意味論 IR は計算済みの寸法や色などの描画プロパティを直接持たず、スタイル名（`Symbol`）と明示的な上書きキー列（`style-ref`）のみを保持する。
3. **組版と配置**（`golem-typeset` と `golem-layout`）: 解決済みのスタイルを物理単位と格子制約へ変換し、行分割（Knuth-Plass）と改ページ（グリッドおよび自由配置）を行う。
4. **媒体描画**（`golem-driver`、`golem-pdf`、`golem-html`、`golem-epub`、`golem-text`）: レイアウト結果および意味論 IR を各媒体の表現へ変換する。

### 2. Emet 関数が返せるスタイル形式の確定

Emet 関数が原稿またはフィルタ経由で返せるスタイル表現を、`Golem.Emet.Embed.Prelude` の既存型を基礎とした次の閉じた形式に確定する。

- 名前のみの参照: `CharStyle Symbol Inlines`、`Paragraph (Maybe Symbol) Inlines`、`Table.style :: Maybe Symbol`（セルの段落スタイル名）。
- キー上書き付きの参照: `KeyedParagraph Symbol (List StyleKey) Inlines`、`KeyedTableBlock Table (List StyleKey)`、`KeyedTheoremBlock String (List StyleKey) TheoremHead Inlines`。
- 各 `StyleKey` の値は `StyleWord String` または `StyleString String` のみとし、Emet から未検証の計算済み幾何値（絶対座標やフォントポインタ）や新しいスタイル定義本体（`ParaStyleDef` 相当のレコード）を返すことは認めない。
- 名前参照の存在検査および `StyleKey` のキー名と値型の検査は、意味論 IR への変換時または組版前の既存 `golem-project` 検証器が担う。
- `StyleKey` の並び順、重複禁止、および正規化は [root ADR 0467](0467-override-paragraph-style-keys-with-style-arguments.md) と [root ADR 0583](0583-type-closed-choices-and-style-symbols.md) に従い、同じ入力から常に同じ `style-ref` CBOR を生成する。

### 3. 同梱方式の統一と `@style` 命令の Emet 移行方針

組み込み命令を Emet で実装する形式は、[root ADR 0611](0611-rewrite-built-in-commands-only-as-bundled-emet.md) に従い、`tett23/emet` 上の同梱 `.emet`（`Golem.Emet.Embed.Prelude` または同梱モジュール）のみとする。
`manifest.toml` に組み込みコマンドの上書き宣言キーは追加しない。

`@style` 命令の Emet 移行は、[root ADR 0611](0611-rewrite-built-in-commands-only-as-bundled-emet.md) の「書き換え前後で意味論 IR、diagnostics、依存関係、出力バイト列を一致させる」制約の下で、次の 3 段階で実施する。

1. **参照型と diagnostic 要求の整備**: `Golem.Emet.Host.HostRequest` および `Embed.hs` のブリッジに、`@style` の 4 経路（段落、表、パス、出力コマンド）で必要なスタイル種別照会、次スタイル適用情報、および diagnostic 報告の型付き要求を追加する。
2. **同梱 Emet への `@style` 移設**: `styleBody`（`Block.hs:2804-2873`）の分岐規則（`G02010`、`G02013`、`G02046`、`G02161`、`G02319`、`G02328` の判定順を含む）を同梱 Emet 関数として実装し、組み込みの `style` 呼び出しをそこへ委譲する。
3. **互換性と上書き挙動の固定**: 名前で `style` を上書きした場合の扱い（[root ADR 0471](0471-override-built-in-commands-except-mechanisms-and-frames.md)）と、次スタイル生成時に組み込み `@style` を直接呼ぶ規則（[root ADR 0471](0471-override-built-in-commands-except-mechanisms-and-frames.md) I8）を維持し、旧 Haskell 分岐コードを削除する。

### 4. `roadmap.md` 記述の整合

本 ADR を採択した後、`docs/roadmap.md:34` から解決済みの「組み込みのコマンドを Emet で書き換えること」の未決参照を外し、[root ADR 0611](0611-rewrite-built-in-commands-only-as-bundled-emet.md) への参照にそろえる。
また、本 ADR の実装完了後は、`docs/specifications.md` に Emet が返せるスタイル形式と `@style` の同梱 Emet 実装を反映する。

## 実装しないこと

- `manifest.toml` の `[functions]` 等に、Emet 関数で組み込みコマンドを上書きする宣言キーを追加しない（[root ADR 0611](0611-rewrite-built-in-commands-only-as-bundled-emet.md)）。
- Emet から `style.toml` に未登録の動的スタイル定義（`ParaStyleDef` や `CharStyleDef` の丸ごとのオブジェクト）を返す機能は v1.0.0 に入れない。
- スタイルの記法そのものの原則整理（`docs/roadmap.md:57` の「スタイルの記法の原則」）は本 ADR では決めず、別の ADR で扱う。
- `@style` 以外の組み込みコマンドの Emet 移行は本 ADR の対象外とする。
- 本 ADR で `golem-doc.cddl` の `style-ref` の定義は変更しない（[root ADR 0738](0738-design-and-validate-ir-and-plugin-abi.md) 草案の凍結範囲を保つ）。

## 型とデータ構造

Emet が返せるスタイル表現（`modules/golem-emet/src/Golem/Emet/Embed/Prelude.hs:72,133,139,151,161-162` にある既存定義）と、意味論 IR（`modules/golem-doc/schema/golem-doc.cddl:10`）との対応は次のとおりである。

```haskell
-- 意味論 IR 側の正本 (golem-doc.cddl:10)
-- style-ref = tstr / [name: tstr, keys: [+ [key: tstr, value: [0 / 1, tstr]]]]
```

| Emet 側の構成子 | 意味論 IR 側の対応 | 検証責務 |
| --- | --- | --- |
| `CharStyle Symbol Inlines` | `inline-no-ruby` タグ `7` | `golem-project` / `golem-eval` の文字スタイル存在検査 |
| `Paragraph (Maybe Symbol) Inlines` | `block-body` タグ `10`（名前のみ） | 段落スタイル存在検査 |
| `KeyedParagraph Symbol (List StyleKey) Inlines` | `block-body` タグ `10`（`style-ref`） | キー名、重複、および値型の検査 |
| `KeyedTableBlock Table (List StyleKey)` | `block-body` タグ `14`（`table` の `style: style-ref / null`） | 表のセル段落スタイル存在検査とキー検査 |
| `KeyedTheoremBlock String (List StyleKey) TheoremHead Inlines` | `theorem-body`（タグ `38`） | 定理スタイル存在検査とキー検査 |
| `StyleKey String (StyleWord / StyleString)` | `[key: tstr, value: [0 / 1, tstr]]` | `StyleWord` を `0`、`StyleString` を `1` に写像 |

## 不変条件

- I1: Emet 関数が返すスタイル値は、`Symbol` による名前参照および `StyleKey` 列（値は `StyleWord` または `StyleString` のみ）で表現され、未定義の動的スタイルレコードを IR に混入させない。
- I2: 同じ原稿、`style.toml`、および Emet 入力について、`@style` を同梱 Emet へ移行する前と後で、意味論 IR、diagnostics の列（コード、重大度、位置、メッセージ）、依存関係、および全ターゲットの出力バイト列が一致する。
- I3: `StyleKey` のキー名重複、未知キー、未知のスタイル名、および値型違反は、Emet 経由の返り値であっても `style.toml` または `.gm` の `@style` と同じ diagnostic コードで検出される。
- I4: `style` を名前付き `@import` またはプラグインで上書きした場合、同梱 Emet の `@style` 入口は一度も実行されず、次スタイルによる暗黙のスタイル適用は引き続き組み込み `@style` を使う。
- I5: 同梱 Emet ソースは Golem のビルドに固定され、プロジェクトのファイル、`[functions.requires]`、または利用者の `.emet` によって置き換えられない。

| 入力 | 期待 | 不変条件 |
| --- | --- | --- |
| `styled :body xs` を返す Emet 関数 | `Paragraph (Just "body") xs` と等価な IR になる | I1 |
| `KeyedParagraph` に `StyleWord` と `StyleString` のキーを含む返り値 | `style-ref` の `[0, ...]` と `[1, ...]` へ決定的に写像される | I1 |
| 未知のスタイル名または不正な `StyleKey` を返す Emet 関数 | 既存 `@style` と同じ diagnostic コードでエラーまたはフォールバックになる | I3 |
| 段落、表、パス、出力コマンドの 4 経路を使う `@style` 原稿 | 移行前後で IR、diagnostics、出力バイト列が一致する | I2 |
| `G02010`、`G02013`、`G02046`、`G02161`、`G02319`、`G02328` を起こす `@style` | 移行前後でコード、位置、メッセージが一致する | I2 |
| `@import x.emet { style }` で `style` を上書きしたファイル | 同梱 `@style` は呼ばれず、次スタイルは組み込みで動作する | I4 |
| `manifest.toml` の `[functions]` に未知の `overrides` を記述 | `G03001` になり、同梱 `@style` の挙動は変わらない | I5 |

## 受けいれ条件

- A1: `docs/specifications.md` に、スタイルとレイアウトエンジンの 4 段階境界と、Emet が返せるスタイル形式（表の全構成子）が明記される。
- A2: `@style` の同梱 Emet 移行のプルリクエストで、既存の全 `@style` テストおよび golden 出力（IR、diagnostics、PDF、HTML、EPUB、プレーンテキスト）が移行前と一致する。
- A3: [root ADR 0611](0611-rewrite-built-in-commands-only-as-bundled-emet.md) の決定に従い、`@style` 上書き時に同梱入口が呼ばれないことが自動テストで証明される。

## テスト設計

- `root ADR 0739 I1: Emet style constructors map only to style-ref without raw layout data`: `golem-emet` のテストで、`CharStyle`、`Paragraph`、`KeyedParagraph`、`KeyedTableBlock`、`KeyedTheoremBlock` の変換結果が `Golem.Doc.IR` の期待形に写像されることを確認する。
- `root ADR 0739 I2: bundled Emet @style preserves IR, diagnostics, and output bytes`: 段落、表、パス、出力コマンド、および `G02010`、`G02013`、`G02046`、`G02161`、`G02319`、`G02328` を含む fixture 群の移行前スナップショットと移行後出力を `golem-driver` で比較する。
- `root ADR 0739 I3: invalid StyleKey and unknown style names from Emet match @style diagnostics`: `golem-eval` および `golem-emet` で不正なキー、重複キー、未知スタイル名を返し、diagnostic コードの一致を確認する。
- `root ADR 0739 I4: overriding style skips bundled entry and keeps next-style built-in`: `golem-evaluate` と `golem-eval` で操作記録ハンドラを使い、上書き時の同梱入口の未実行と次スタイル適用を確認する。
- `root ADR 0739 I5: bundled @style ignores project files and manifest overrides`: `golem-project` と `golem-emet` で未知キー `G03001` およびプロジェクト差分非依存を確認する。

## トレードオフ

Emet から返せるスタイル表現を名前参照と `StyleKey` のみに制限したため、Emet 関数の中で新しい段落スタイルを動的に組み立てることはできない。
その代わり、スタイル定義の正本が `style.toml` と `@style-def` に一本化され、詳細度や未定義属性の混入、および意味論 IR への幾何漏洩を防げる。

また、`@style` の 4 経路を `tett23/emet` 側へ移す際、`HostRequest` の型付き要求がわずかに増え、`styleBody` の diagnostic メッセージと順序をそのまま再現する手間がかかる。
しかし、[root ADR 0611](0611-rewrite-built-in-commands-only-as-bundled-emet.md) の移行手順を v1.0.0 時点で `@style` に適用しておくことで、残りの組み込み命令を v1.x で Emet に移すための実装実績と検証基盤が確立される。

## 参考文献

- [docs/roadmap.md](../roadmap.md)（「IR、ABI、レイアウトエンジンの基盤」）
- [root ADR 0467](0467-override-paragraph-style-keys-with-style-arguments.md)（`@style` の名前付き引数による段落スタイルキー上書き）
- [root ADR 0471](0471-override-built-in-commands-except-mechanisms-and-frames.md)（組み込みコマンドの上書きと次スタイル）
- [root ADR 0583](0583-type-closed-choices-and-style-symbols.md)（`Symbol` によるスタイル参照）
- [root ADR 0611](0611-rewrite-built-in-commands-only-as-bundled-emet.md)（同梱 Emet のみによる組み込みコマンド書き換え）
- [root ADR 0730](0730-update-emet-pin-and-embed-export-conventions.md)〜[root ADR 0734](0734-remove-legacy-haskell-emet-interpreter.md)（`tett23/emet` 組み込み移行と旧処理系撤去）
- `modules/golem-project/src/Golem/Project/Style/Types.hs`、`modules/golem-emet/src/Golem/Emet/Embed/Prelude.hs`、`modules/golem-emet/src/Golem/Emet/Host.hs`、`modules/golem-eval/src/Golem/Eval/File/Block.hs`、`modules/golem-eval/src/Golem/Eval/Builtin.hs`（コミット `90c4c2ad4`）
