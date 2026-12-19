# ADR 0751: golem validate pdf-x4 の diagnostic コード番号を整合し、X4-IDX-6.4.2.1-11 の A2 fixture 扱いを定める

Status: proposed

## 文脈

v1.0.0 までに PDF/X-4 のファイル要件検査器を固定して `golem validate pdf-x4` を公開するうえで、モジュールにまたがる ADR と実装の食い違いが 2 点残っている（[ロードマップ](../roadmap.md)）。
第一に、[golem-cli ADR 0010](../golem-cli/adr/0010-golem-validate-pdf-x4.md) が指定した diagnostic コード `G03327` から `G03329` が、実装済みの別コマンドと衝突したため、実装は `G03341` から `G03343` を割り当てている。

第二に、[golem-pdf ADR 0017](../golem-pdf/adr/0017-determine-complete-pdf-x-4-file-conformance.md) の受けいれ条件 A2 は、台帳のファイルの規則ごとに「満たす fixture」「破る fixture」「非該当の fixture」の組を求めている。
しかし、[golem-pdf ADR 0021](../golem-pdf/adr/0021-check-registered-output-conditions-against-a-hand-written-list.md) は `X4-IDX-6.4.2.1-11` について、手書きの部分一覧に無い参照名を違反ではなく判定不能（「登録簿の一覧に無い」）にすると決めたため、破る fixture を作れない。

したがって、この ADR では `golem validate pdf-x4` の diagnostic コード番号を `G03341` から `G03343` として追認して `golem-cli ADR 0010` との整合を取り、`X4-IDX-6.4.2.1-11` に対する A2 の fixture 要件と CI 検査規則を定める。

## 調査した事項

`main`（`90c4c2ad4`）のコード、テスト、diagnostic 文書、および ADR から次の事実を確認した。

### diagnostic コードの衝突と現状の割り当て

| コード | 現在の使用者と定義箇所 | `golem-cli ADR 0010` での記載 |
| --- | --- | --- |
| `G03327` | `golem migrate` の未知規則（`modules/golem-cli/shared/Golem/Cli/Migrate.hs:80`、`docs/diagnostics/03.md:4870`、[root ADR 0657](0657-migrate-notation-with-named-rules.md)） | 読めないファイル（`docs/golem-cli/adr/0010-golem-validate-pdf-x4.md:59`） |
| `G03328` | `golem migrate` の対象外拡張子（`modules/golem-cli/shared/Golem/Cli/Migrate.hs:231`、`docs/diagnostics/03.md:4896`） | UTF-8 でない一覧ファイル（`0010-golem-validate-pdf-x4.md:60`） |
| `G03329` | `golem migrate` の読めないファイル（`modules/golem-cli/shared/Golem/Cli/Migrate.hs:106,154,240`、`docs/diagnostics/03.md:4924`） | 外部 ICC プロファイル不正（`0010-golem-validate-pdf-x4.md:61`） |
| `G03340` | `golem-evaluate` の `y-baseline` フレームへの図版配置（`modules/golem-evaluate/src/Golem/Evaluate.hs:650`、`docs/diagnostics/03.md:5229`） | 記載なし |
| `G03341` | `golem validate pdf-x4` の読めないファイル（`modules/golem-cli/shared/Golem/Cli/Validate.hs:112`、`ValidateSpec.hs:68,83`、`docs/diagnostics/03.md:5254`） | 記載なし |
| `G03342` | `golem validate pdf-x4` の UTF-8 でない一覧ファイル（`modules/golem-cli/shared/Golem/Cli/Validate.hs:128`、`ValidateSpec.hs:84,93`、`docs/diagnostics/03.md:5278`） | 記載なし |
| `G03343` | `golem validate pdf-x4` の外部 ICC プロファイル不正（`modules/golem-cli/shared/Golem/Cli/Validate.hs:120`、`ValidateSpec.hs:94,103`、`docs/diagnostics/03.md:5302`） | 記載なし |

`modules/golem-evaluate/src/Golem/Evaluate/Explain/Embedded.hs` の 13498、13524、13552、13857、13882、13906、13930 行にも上記 7 コードの説明が埋め込まれている。
`docs/golem-cli/adr/0010-golem-validate-pdf-x4.md` の現在のステータスは `accepted-pending` である。

### `X4-IDX-6.4.2.1-11` の現状と制約

- `docs/golem-pdf/adr/0017-determine-complete-pdf-x-4-file-conformance.md:284` は、受けいれ条件 A2 を「台帳のファイルの規則ごとに、その規則だけを満たす fixture と破る fixture の組があり、条件つきの規則には非該当の fixture もある」と定めている。
- 同 ADR の 296 行は、A2 を CI スクリプトで双方向に照合すると定めている。
- `docs/golem-pdf/x4-ledger/icc-registry-names.tsv:1-4` は `CGATS TR 001`、`FOGRA39`、`JC200103` の 3 件（いずれも確かめた日付は `未確認`）を持つ。
- `docs/golem-pdf/x4-ledger/index-gap-rules.tsv:22` および `decisions.tsv:27` は、`RegistryName` が `http://www.color.org` の出力インテントについて、一覧に無い参照名を違反にせず「登録簿の一覧に無い」の判定不能とすることを記録している。
- `modules/golem-pdf/test/X4ValidateSpec.hs:35-59` は `X4-IDX-6.4.2.1-11` を `completeRows` に含め、同ファイル 292 から 315 行で適合（`JC200103` および UTF-16BE `JC200103`）と判定不能（`Japan Web Coated (Ad)`、`jc200103`、`JC200103 `、いずれも理由「登録簿の一覧に無い」）を検証している。

## 実装すること

### 1. `golem validate pdf-x4` の diagnostic コード番号の整合

[golem-cli ADR 0010](../golem-cli/adr/0010-golem-validate-pdf-x4.md) の出力節および不変条件の境界表が指定する diagnostic コード番号を、次の表の番号で置き換える。

| 原因 | 旧番号（`golem-cli ADR 0010`） | 正番号（本 ADR で確定） |
| --- | --- | --- |
| `FILE` またはオプションに渡したファイルが無いか、通常のファイルでない | `G03002` | `G03002`（変更なし） |
| ファイルはあるが、権限などで読めない | `G03327` | `G03341` |
| `--spot-names` または `--spot-words` のファイルが UTF-8 でない | `G03328` | `G03342` |
| `--external-profile` のファイルを出力用 ICC プロファイルとして読めない | `G03329` | `G03343` |

`modules/golem-cli/shared/Golem/Cli/Validate.hs`、`modules/golem-cli/test/ValidateSpec.hs`、`docs/diagnostics/03.md`、`modules/golem-evaluate/src/Golem/Evaluate/Explain/Embedded.hs` のコード番号は既に正番号と一致しているため変更しない。
採択時のコミットで、`docs/golem-cli/adr/0010-golem-validate-pdf-x4.md` のステータス行を `superseded-pending` へ更新し、`実装すること の 出力` と `不変条件` の境界表が本 ADR で置き換えられたことを変更の JSON 配列に記録する。

### 2. `X4-IDX-6.4.2.1-11` の A2 fixture 要件の決定

[golem-pdf ADR 0021](../golem-pdf/adr/0021-check-registered-output-conditions-against-a-hand-written-list.md) が定めた「一覧に無い参照名を違反にしない」方針を維持したまま、[golem-pdf ADR 0017](../golem-pdf/adr/0017-determine-complete-pdf-x-4-file-conformance.md) の受けいれ条件 A2 を次のように補う。

- **部分知識規則の fixture 組**: 一覧に無い入力を違反にせず専用の判定不能理由（現在は「登録簿の一覧に無い」）で返すことが ADR で定められた規則については、「破る fixture」の代わりに「専用の判定不能理由を返す fixture」を求める。
- **`X4-IDX-6.4.2.1-11` の必須 3 組**:
  1. **満たす fixture**: `RegistryName` が `http://www.color.org` で、復号済み `OutputConditionIdentifier` が `icc-registry-names.tsv` にある PDF。
  2. **判定不能 fixture**: `RegistryName` が `http://www.color.org` で、復号済み `OutputConditionIdentifier` が `icc-registry-names.tsv` に無い PDF（大文字小文字の違いや末尾空白を含む境界を含む）。期待結果は理由「登録簿の一覧に無い」の判定不能である。
  3. **非該当 fixture**: `RegistryName` が無い PDF、`RegistryName` が `http://www.color.org` 以外の PDF（`X4-INTENT-05` の違反）、または `OutputConditionIdentifier` が無いかテキスト文字列でない PDF。
- **A2 双方向 CI 検査の例外一覧**: A2 を双方向照合する CI 検査では、破る fixture を持たないファイルの規則を一般には許さない。
  例外一覧に載せる規則は、受け入れ済み ADR によって「違反を作れない理由」が明示された規則（初期状態では `X4-IDX-6.4.2.1-11` のみ、根拠は [golem-pdf ADR 0021](../golem-pdf/adr/0021-check-registered-output-conditions-against-a-hand-written-list.md) と本 ADR）に限る。
  例外一覧に載る規則に対しても、満たす fixture、判定不能 fixture、非該当 fixture の 3 組が存在することを検査で要求する。

採択時のコミットで、すでに `superseded-pending` である `docs/golem-pdf/adr/0017-determine-complete-pdf-x-4-file-conformance.md` のステータス行の JSON 配列に、`受けいれ条件` の A2 と `テスト設計` の A2 照合手順を本 ADR で置き換える要素を足す。
あわせて `docs/roadmap.md` の 80 行と 83 行から、本 ADR で決着する未決事項の記述を更新または取り除く。

## 実装しないこと

- `golem migrate` に割り当て済みの `G03327` から `G03329` や、`golem-evaluate` に割り当て済みの `G03340` の変更。
- `icc-registry-names.tsv` に無い参照名を違反として扱うこと（[golem-pdf ADR 0021](../golem-pdf/adr/0021-check-registered-output-conditions-against-a-hand-written-list.md) の決定を維持）。
- メンテナーによるブラウザでの `icc-registry-names.tsv` 参照名 3 件の確認（[golem-pdf ADR 0021](../golem-pdf/adr/0021-check-registered-output-conditions-against-a-hand-written-list.md) A1 のまま）。
- 台帳を固定する golem-pdf の ADR（[golem-pdf ADR 0017](../golem-pdf/adr/0017-determine-complete-pdf-x-4-file-conformance.md) A3）の作成、および A3 採択前の `golem validate pdf-x4` の `docs/specifications.md` とマニュアルへの公開。
- コミット済みの `docs/golem-cli/adr/0010-golem-validate-pdf-x4.md` や `docs/golem-pdf/adr/0017-determine-complete-pdf-x-4-file-conformance.md` の本文の書き換え（ステータス行のみ更新する）。

## 不変条件

- `I1`: `golem validate pdf-x4` の引数ファイル誤りの diagnostic は、存在しないまたは通常ファイルでない場合に `G03002`、読めない場合に `G03341`、UTF-8 でない一覧ファイルに `G03342`、ICC プロファイルとして読めない外部プロファイルに `G03343` を返し、`G03327` から `G03329` を返さない。
- `I2`: `docs/diagnostics/03.md` において、`G03341` から `G03343` の定義は `golem validate pdf-x4` だけを指し、`G03327` から `G03329` は `golem migrate` の定義のまま保たれる。
- `I3`: `X4-IDX-6.4.2.1-11` は、`RegistryName` が `http://www.color.org` で復号済み識別子が `icc-registry-names.tsv` に無いとき、違反ではなく理由「登録簿の一覧に無い」の判定不能を返す。
- `I4`: A2 の双方向 fixture 検査は、破る fixture を持たないファイルの規則を、根拠 ADR 付きの例外集合（初期は `X4-IDX-6.4.2.1-11` のみ）に含まれるものに限り許可し、例外規則には満たす fixture、専用理由の判定不能 fixture、非該当 fixture の 3 組を必須とする。

| 入力 | 期待 | 不変条件 |
| --- | --- | --- |
| `golem validate pdf-x4` に読めないファイル | `G03341` が標準エラー出力に出て終了コード 1、標準出力は空 | `I1` |
| `golem validate pdf-x4` に UTF-8 でない `--spot-names` または `--spot-words` | `G03342` が標準エラー出力に出て終了コード 1、標準出力は空 | `I1` |
| `golem validate pdf-x4` に不正な `--external-profile` | `G03343` が標準エラー出力に出て終了コード 1、標準出力は空 | `I1` |
| `docs/diagnostics/03.md` の `G03327` から `G03329` と `G03341` から `G03343` | 前者は `golem migrate`、後者は `golem validate pdf-x4` に紐付く | `I2` |
| `RegistryName` が `http://www.color.org`、識別子が一覧外の `Japan Web Coated (Ad)` | `X4-IDX-6.4.2.1-11` は理由「登録簿の一覧に無い」の判定不能 | `I3` |
| 例外集合に無い規則が破る fixture を欠く場合 | A2 の双方向検査が失敗する | `I4` |
| `X4-IDX-6.4.2.1-11` が判定不能 fixture を欠く場合 | A2 の双方向検査が失敗する | `I4` |
| `X4-IDX-6.4.2.1-11` が満たす、判定不能、非該当の 3 組を持つ場合 | A2 の双方向検査が通る | `I4` |

## 受けいれ条件

- `A1`: `modules/golem-cli/test/ValidateSpec.hs` の `G03341` から `G03343` のテストがすべて通り、`docs/diagnostics/03.md` と `modules/golem-evaluate/src/Golem/Evaluate/Explain/Embedded.hs` が一致している。
- `A2`: `X4-IDX-6.4.2.1-11` の満たす fixture、判定不能 fixture（理由「登録簿の一覧に無い」）、非該当 fixture の 3 組が存在し、A2 の双方向検査が `I4` を満たす。
- `A3`: 採択コミットで `docs/golem-cli/adr/0010-golem-validate-pdf-x4.md` と `docs/golem-pdf/adr/0017-determine-complete-pdf-x-4-file-conformance.md` のステータス行が更新され、`docs/roadmap.md` の 80 行と 83 行から本 ADR の決定待ち項目が更新または解消されている。

## テスト設計

- `I1` は `modules/golem-cli/test/ValidateSpec.hs` の既存テスト（68 から 103 行）で検証済みであり、本 ADR 採択時に [golem-cli ADR 0010](../golem-cli/adr/0010-golem-validate-pdf-x4.md) と本 ADR（`root ADR 0751 I1`）の対応が明確になるように保つ。
- `I2` は `docs/diagnostics/03.md` と埋め込み説明データ生成検査（`scripts/gen-embedded.sh`）で確かめる。
- `I3` は `modules/golem-pdf/test/X4ValidateSpec.hs` の既存 `registryTests`（292 から 315 行）で検証する。
- `I4` は、A2 の双方向 fixture 検査スクリプトまたはテストを実装する際、例外集合に無い規則が破る fixture を欠くケースと、`X4-IDX-6.4.2.1-11` が判定不能 fixture を欠くケースが失敗することを確かめる（テスト名は `root ADR 0751 I4: ...`）。

## トレードオフ

- `golem-cli ADR 0010` の当初番号と異なる `G03341` から `G03343` を追認するため、過去のチャットや古い ADR 本文を読むと旧番号を目にする。
  しかし、`golem migrate` の `G03327` から `G03329` を再採番すると既存利用者と公開済み仕様を壊す一方、`golem validate pdf-x4` は未公開のため追認が最も安全である。
- `X4-IDX-6.4.2.1-11` に破る fixture を求めない例外を設けると、例外集合の肥大化で A2 の厳格さが薄まる恐れがある。
  そのため、例外集合には根拠 ADR 付きの登録を必須とし、3 組の fixture（満たす、専用理由の判定不能、非該当）をそのまま要求して抜け穴を防ぐ。

## 参考文献

- [ロードマップ](../roadmap.md)
- [golem-cli ADR 0010](../golem-cli/adr/0010-golem-validate-pdf-x4.md)
- [golem-pdf ADR 0017](../golem-pdf/adr/0017-determine-complete-pdf-x-4-file-conformance.md)
- [golem-pdf ADR 0021](../golem-pdf/adr/0021-check-registered-output-conditions-against-a-hand-written-list.md)
- [root ADR 0657](0657-migrate-notation-with-named-rules.md)
