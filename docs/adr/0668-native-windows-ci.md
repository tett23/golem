# ADR 0668: Windows ネイティブで suite を検査し Linux の出力と照合する

Status: accepted-pending

## 文脈

出版社で使う Windows の実行ファイルが Linux と同じ原稿から同じ入稿物を作ることをリリース前に確かめる。

## 調査した事項

[ロードマップ](../roadmap.md) は Windows でのビルドを未実装としている。
[root ADR 0001](0001-haskell-workspace-and-ci.md) の CI 対象と [root ADR 0004](0004-binary-distribution-and-release.md) の配布対象を拡張する提案である。
[root ADR 0581](0581-use-sofel-for-shaping-and-font-processing.md) は sofel との境界を定める。

## 実装すること

### GitHub Actions の実行単位

Golem の統合ジョブで [root ADR 0665](0665-suite-lock.md) の検査用ロックと試験入力を一度確定する。
`windows-latest` の x64 と `ubuntu-24.04` の x64 を独立に走らせる。
各製品の PR は対象 SHA と固定した依存で担当分を検査する。
統合ジョブは Golem の PR、main 更新、夜間、配布候補の作成時と手動実行で九製品を検査する。

文書だけの PR と main 更新はビルド入力を含まない場合に限りビルドとテストを省く。
文書と記録の検査は残す。
Actions は Node 24 以降に対応する最新メジャーの完全なコミット ID で固定する。
ランナーのイメージ版と実際のツールチェーンの版を記録する。

### ビルドの境界

Windows は PowerShell 7 からネイティブ実行ファイルを呼ぶ。
WSL、Linux コンテナ、Wine とクロスビルドによる代替を認めない。
Visual Studio の x64 ビルド環境、Windows SDK、Rust、GHC、Cabal と必要な Wasmtime を固定する。

Rust は `x86_64-pc-windows-msvc` を指定し、C と C++ の依存は対応する x64 の ABI で作る。
GHC には Rust のターゲット名を渡さず、Windows x64 版の GHC が報告したターゲットとリンカーを記録する。

C ABI の DLL 境界を使う場合は DLL を作った側で確保と解放を対にし、GHC 用の import library を同じ公開シンボルから作る。

C ABI の呼び出し、所有権、エラーの往復を小さな実行ファイルで先に試す。
未対応なら失敗を明示し、別ターゲットへ切り替えない。

| 対象 | 検査するもの |
| --- | --- |
| sofel、shem、ktav | Cargo のロック付きビルドとテスト、フォント処理、PDF 描画、フォント生成 |
| mimoid、Emet | ロック付きビルドとテスト、同じ式の評価、生成 Wasm、ホストとの C ABI |
| peg-hs、Golem | Cabal の固定した依存でビルドとテスト、生成パーサーと golem.exe による組版 |
| panini-lint | 固定した PoC のビルドとテスト、配布を許された辞書による校正 |
| Aleph | `Aleph ADR 0250` のアプリ、同梱ツールと書き出し |

ソースまたは試験に必要な辞書が取得できない項目は未検証として統合成功を止める。
Megillah は Aleph のソース依存として単体の試験も走らせる。
起動する Windows バイナリは PE の AMD64 と依存 DLL を検査し、開発環境の PATH からツールを拾わない隔離先でも動かす。

### 比較するバイト列

Git の改行変換を止め、試験用アーカイブの SHA-256 を両 OS で照合する。
フォント、ICC、辞書、拡張、ビルド引数と時刻入力を固定する。
パスに空白、日本語、補助平面の文字を含む二つの作業場所で実行する。
区切り、ドライブ名、大文字小文字の衝突、読取り専用と長いパスを試す。
LF と CRLF は別入力とし、それぞれ同じバイトの組を両 OS で試す。
出力の改行、時刻、メタデータ、ZIP の順序を比較前に加工しない。

各ジョブは相対パス、長さ、元のバイト列の SHA-256 の一覧と成果物を保存する。
比較対象は生成ソース、Wasm、校正の構造化した検査結果、フォント、PDF、EPUB、HTML、テキスト、Markdown、対応表、PNG、分版 TIFF と確定校正画像のうち対象版が提供する形式とする。
各形式の必須ファイルは実行前に見本ごとに固定する。
独立の比較ジョブが同一 run の Linux 基準と Windows の一覧を再計算し、集合の差、欠落、空の一覧、一バイトの差でも失敗にする。
差があれば最初の相違位置と両ハッシュを示す。
両 OS が同時に変わった場合も既存の固定ハッシュの回帰検査を残す。
比較成功を配布ジョブの依存にする。

## 実装しないこと

PE と ELF、署名とタイムスタンプを含むインストーラー、GPU の概算表示を OS 間で同一バイトにすることは求めない。

## 型とデータ構造

比較ジョブでは対象ごとに同じ形の一覧を読む。

```text
Output = {path: RelativePath, length: Nat, sha256: Hex64}
Result = {runId: Text, target: Text, inputsSha256: Hex64, outputs: List<Output>}
```

## 不変条件

- I1: 同一試験入力の必須出力はすべて Linux の長さと SHA-256 に一致する。
- I2: 一方の検査が欠けた run から配布へ進めない。

| 入力 | 期待 | 不変条件 |
| --- | --- | --- |
| 同名で一バイト違う | 比較失敗 | I1 |
| 両方で同じ一件が欠ける | 必須一覧の検査失敗 | I2 |
| CRLF 入力 | Linux の同じ CRLF 入力と一致 | I1 |
| Windows のみ取消 | 配布不可 | I2 |

## 受けいれ条件

- A1: WSL のない Windows で suite の各試験と Aleph からの出力比較が通る。

## テスト設計

`root_adr0668_i1_raw` は改行だけと ZIP 内の時刻だけを変えた負例を使う。
`root_adr0668_i2_missing` は片方の成果物欠落と別 run の混入を試す。
A1 はメンテナーが新規の x64 端末で配布候補を展開し、CI と同じ見本を実行してハッシュを照合する。

## トレードオフ

統合の失敗箇所を OS と製品別に追えるが、公開前に複数のツールチェーンをそろえる必要がある。

## 参考文献

[GitHub ホストランナー](https://docs.github.com/en/actions/reference/runners/github-hosted-runners) と [Rust のターゲット](https://doc.rust-lang.org/rustc/platform-support.html)
