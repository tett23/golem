# ADR 0593: フォントの外部承認に対応した Golem CLI を配布する

Status: accepted-pending

## 文脈

Aleph はフォントの埋め込みや同梱に先立って、Golem から出力計画を受け取る。
Golem の開発用ビルドにはこの機能がある。
Aleph の本番版からも同じ出力手順を使うには、対応する Golem を通常の配布経路で入手できる必要がある。 [root ADR 0591](0591-build-with-externally-approved-font-inputs.md)

## 調査した事項

- Golem のコミット `9bfbdc95a` は、フォント計画、承認応答、完了通知を JSONL のバージョン 1 で交換する CLI を実装している。後続の単体ビルドの許諾検査も、外部承認の CLI を引き継いでいる。 [仕様書の外部承認モード](../specifications.md#外部からフォントの使用を確認するビルド) [root ADR 0592](0592-use-ktav-font-permissions-in-standalone-builds.md)
- Golem のリリースは、Apple Silicon の macOS と二つの Linux アーキテクチャ向けにネイティブ CLI のアーカイブを作る。リリースの smoke ジョブは、ビルドジョブが作ったアーカイブを展開し、中の実行ファイルを起動する。 [Installation](../../README.md#installation) [リリースワークフロー](../../.github/workflows/release.yml) [配布物の検査](../../scripts/release/smoke.sh)
- Aleph のコミット `05eb6ac` は、Golem を外部プロセスとして起動し、バージョン 1 の計画を承認した後に作業先から成果物を公開する。macOS の実行ファイル探索は `~/.local/bin/golem` を扱う。 [Aleph ADR 0178](https://github.com/tett23/aleph/blob/05eb6ac2164d3265b56114841a9ef27e608bd4d5/docs/adr/0178-check-font-licenses-and-digests-before-output.md) [Aleph の呼び出し実装](https://github.com/tett23/aleph/blob/05eb6ac2164d3265b56114841a9ef27e608bd4d5/src-tauri/src/font_output.rs) [実行ファイル探索のテスト](https://github.com/tett23/aleph/blob/05eb6ac2164d3265b56114841a9ef27e608bd4d5/src-tauri/src/process.rs)
- macOS で手元のコミット `9da63a991` からビルドして `~/.local/bin/golem` にインストールした実行ファイルは、`golem 0.1.0-rc4` を返す。この実行ファイルの `golem build --help` には外部承認のオプションがない。

## 実装すること

### 配布対象と確認方法

外部承認モードを取り込んだコミットから、通常のリリース手順で各プラットフォームのネイティブ CLI を配布する。
利用者は既存のアーカイブ名とインストール手順で対応する実行ファイルを取得する。
README のインストール案内に最初の対応リリースを記録し、macOS の Aleph で `~/.local/bin/golem` から使う場合の確認方法を示す。
対応リリースは、検査を通ったアーカイブのタグで記録する。 [root ADR 0004](0004-binary-distribution-and-release.md)

リリースの smoke に、展開した実行ファイルとフォントを含む検査用プロジェクトで外部承認を試す検査を加える。
`golem build --font-approval --staging-dir DIR --format json` に PDF、HTML、EPUB のターゲットを指定し、同じプロセスの標準入出力で計画、承認応答、完了通知を交換する。
対象プラットフォームのアーカイブがこの検査を通ることを公開条件とする。

### Aleph との互換性

配布版は、計画、承認応答、完了通知、diagnostics の取り扱いを root [ADR 0591](0591-build-with-externally-approved-font-inputs.md) と現行の仕様書に従わせる。
Aleph はバージョン 1 の計画と同じ計画 ID の完了通知を受け取り、Golem が正常終了した場合に公開へ進む。
JSONL のバージョンが 1 と一致しない場合や、外部承認に対応していない旧版では、Aleph が互換性の問題を示して処理を止める。
通常のビルドの引数と入出力は従来の仕様に従う。 [root ADR 0591](0591-build-with-externally-approved-font-inputs.md)

macOS の受けいれ確認では、候補アーカイブから検証用の `~/.local/bin/golem` に実行ファイルを置き、検証用プロジェクトを Aleph の本番版で開く。
Aleph が起動した実行ファイルのパスと SHA-256 を確認し、配布アーカイブと同じバイナリを使ったことを記録する。
既存成果物は、Aleph が出力を公開する先にあらかじめ置いた PDF、HTML、EPUB 一式を指す。

## 実装しないこと

対象範囲は、既存の外部承認モードのネイティブ配布と互換性の検査に限る。
JSONL 契約の改定、Wasm のインターフェイス、Aleph の配布経路と承認規則は別の決定で扱う。

## 不変条件

- I1: 公開するネイティブ CLI は root [ADR 0591](0591-build-with-externally-approved-font-inputs.md) のバージョン 1 の計画、承認応答、完了通知を扱う。
- I2: Aleph は一致する成功通知を受け取った許可済みの出力だけを公開する。
- I3: 選択不可、フォントの差し替え、旧版、互換性のない応答で停止した場合、Aleph の既存成果物のパスとバイト列は変わらない。
- I4: 外部承認を指定しない通常のビルドは、標準入力から承認を待たず、従来の出力先に書く。

| 入力 | 期待 | 不変条件 |
| --- | --- | --- |
| 配布版に三形式を指定し、一致する計画 ID で許可する | 作業先に三形式を生成し、一致する完了通知を返す | I1, I2 |
| 選択不可のフォントを含む計画 | Aleph が公開を止め、既存の三形式を保持する | I2, I3 |
| 計画通知後に同じパスのフォントを別のバイト列に差し替える | Aleph が公開を止め、既存の三形式を保持する | I2, I3 |
| 外部承認のない旧版、未知の JSONL バージョン、別の計画 ID の完了通知 | Aleph が互換性の問題を示し、既存の三形式を保持する | I2, I3 |
| 標準入力を閉じて通常のビルドを実行する | 承認を待たず従来の出力先に生成する | I4 |

## 受けいれ条件

- A1: macOS の Aleph 本番版が、配布アーカイブからインストールした `~/.local/bin/golem` を使い、許可したフォントで PDF、HTML、EPUB を生成して公開できる。
- A2: 同じ構成でフォントを選択不可にすると、Aleph が停止し、既存の PDF、HTML、EPUB 一式を保持する。
- A3: 同じ構成で計画通知後にフォントを同じパスの別のバイト列に差し替えると、Aleph が停止し、既存の PDF、HTML、EPUB 一式を保持する。

## テスト設計

リリースの smoke は、展開した CLI と検査用の許可済みフォントを使い、許可、拒否、差し替えを実行する。
許可時はバージョンと計画 ID の一致、標準出力の完了通知、作業先の相対パス、三形式のファイルを検査する。
拒否と差し替えでは、完了通知が出ず、終了コードが 0 以外で、作業先の外の既存成果物が更新されないことを検査する。
通常のビルドの検査は、承認を指定せず従来の出力先を検査する（I1 から I4）。
自動テスト名に `root ADR 0593` と対応する番号を付ける。

メンテナーは、macOS の Aleph 本番版で A1 から A3 を実行する。
許可時は PDF の埋め込みフォント、HTML の同梱ファイル、EPUB を展開した同梱ファイルを検査する（A1）。
拒否と差し替えの試行はそれぞれ既存の三形式がある状態から始め、対象の形式と停止理由を Aleph の通知で確認する。
差し替えは計画通知を受け取った後、承認応答を返す前に行う。
ビルド前後で公開先のファイル一覧と全ファイルの SHA-256 を比較する（A2、A3）。
使った Golem のリリースタグ、Golem バイナリの SHA-256、Aleph のバージョンを結果に記録する。
旧版と互換性のない応答の場合も、公開先が変わらないことを検査する（I3）。

## トレードオフ

アーカイブから起動する検査を公開条件に加えると、リリースの smoke で三形式のビルドが必要になる。
配布アーカイブへの CLI の収録と、実際に起動したときの JSONL 互換性を同じ検査で確認できる。

## 参考文献

- [root ADR 0591](0591-build-with-externally-approved-font-inputs.md)
- [root ADR 0592](0592-use-ktav-font-permissions-in-standalone-builds.md)
- [root ADR 0004](0004-binary-distribution-and-release.md)
- [root ADR 0080](0080-release-smoke-checks-diagnostics.md)
- [Aleph ADR 0178](https://github.com/tett23/aleph/blob/05eb6ac2164d3265b56114841a9ef27e608bd4d5/docs/adr/0178-check-font-licenses-and-digests-before-output.md)
