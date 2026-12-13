# ADR 0677: Aleph の見本と同じ組版と校正を公式 Docker イメージで実行する

Status: accepted-pending

## 文脈

編集者が見本から起こした本を共同編集に移すとき、CI でフォント、校正辞書や入稿条件を選び直すと結果の差を追えない。
Aleph で確認した入力をそのまま Docker と GitHub Actions で検査できるようにする。

## 調査した事項

[root ADR 0009](0009-ci-speed.md) で検討した GHC を含む開発用の CI と、出版者が原稿を組むための実行環境は用途が異なる。
[root ADR 0296](0296-pin-every-github-action-by-commit-sha.md) は GitHub Actions の参照をコミットに固定する。
[root ADR 0664](0664-publication-profiles.md) と [root ADR 0665](0665-suite-lock.md) の固定方法は提案中である。

## 実装すること

### 配布と固定

Golem のリリースから Linux の amd64 向けに `ghcr.io/tett23/golem-publication` を発行する。
ベースをダイジェストで固定し、検査用 suite.lock.toml にある Linux 用の Golem、panini、ktav、sofel、shem、Emet と必要な実行時ライブラリと、以下の手順を呼び出す実行部を組み込む。
各配布物のハッシュを照合し、校正プロファイルを扱える panini が未配布の間は公式版を発行しない。
フォント、辞書と素材は再配布を許されたものだけを本に添え、端末の探索結果を持ち込まない。

候補をダイジェストで取得して十一冊の照合を終えた後に、リリースのタグとダイジェスト、検査用ロックの SHA-256、対応する見本の版を配布目録に記録する。
イメージ自身にそのダイジェストを含めない。
目録の公開はリリースジョブに限り、原稿の検査ジョブに公開権限を渡さない。
Aleph は検証済みの目録から一致する一件を選び、タグの最新値に追従しない。

### 共通の実行手順

`publication.lock.json`、検査用の `suite.lock.toml`、使用時の `plugins.lock`、原稿、設定、辞書、フォントと拡張をプロジェクト相対パスで渡す。
Aleph とイメージの実行部は固定結果、各ファイル、ツールの版と ABI を照合する。
ロックの更新、ネットワークからの取得、許可されていない拡張の実行は行わない。
[root ADR 0678](0678-redline-preflight.md) の入稿検査には `.golem/redlines/` も含め、外部の成果物にはチケット本文や返信を含めない。
初回の見本は外部プラグインを必要としない。

組版、panini の校正、`golem preflight` を同じ入力の独立した工程として実行する。
本組の PDF と EPUB、校正とプリフライトの UTF-8 JSON を出力し、各工程の成否を記録する。
パスは最初からプロジェクト相対で出力し、実行時刻や一時パスを含めない。
校正の対象と重大度は本の lint 設定に従い、未解決の赤字、エラー、未実行の必須工程、出力の欠落があれば失敗とする。
一つの工程が失敗しても得られた diagnostic を残し、入稿可能とは表示しない。

### Docker と GitHub Actions への書き出し

Aleph は同じ固定参照を入れたローカル用のコマンドと `.github/workflows/publication.yml` を生成する。
macOS と Linux では次のシェルコマンドを使う。
次の IMAGE は目録の `ghcr.io/tett23/golem-publication@sha256:` に続けてダイジェストを入れた完全な参照に置き換える。
INPUT と OUTPUT は重ならない絶対パスに展開し、出力先を空にしておく。

```sh
docker run --rm --network none --read-only --tmpfs /tmp \
  --user "$(id -u):$(id -g)" \
  --mount "type=bind,src=$INPUT,dst=/book,readonly" \
  --mount "type=bind,src=$OUTPUT,dst=/out" "$IMAGE"
```

Windows では Docker Desktop の Linux コンテナ向けに PowerShell 用の引数を出力する。
入力と出力に別のホストディレクトリを指定し、イメージ側の既定の非特権ユーザーを使う。

```powershell
docker run --rm --network none --read-only --tmpfs /tmp `
  --mount "type=bind,src=$BookDir,dst=/book,readonly" `
  --mount "type=bind,src=$OutputDir,dst=/out" $Image
```

イメージの既定コマンドは/book から必要な入力だけを一時領域へ複製し、/out に結果を置く。
プロジェクト外への参照と出力先を越えるリンクは拒む。

ワークフローでは push、pull_request と手動実行で Linux ランナーを使い、権限を contents の read に限る。
認証情報を残さずチェックアウトし、イメージを取得後に上と同じ引数で実行する。
秘密情報や Docker ソケットをコンテナに渡さない。
使用するアクションはすべて完全なコミット SHA に固定し、失敗時にも diagnostic を成果物に残す。
原稿のハッシュを見本の値に固定せず、利用者の編集後はそのコミットを新しい入力とする。

## 実装しないこと

Aleph からリポジトリへの push やワークフローの有効化を行わない。
利用者の本の実行に GHC、Rust のビルド環境や Aleph 自体を要求しない。

## 型とデータ構造

配布目録のハッシュを照合してから工程を実行する。

```text
Image = {repository: Text, tag: Text, digest: Text, suiteSha256: Hex64, samples: Text}
Step = {kind: build | lint | preflight, result: passed | failed | skipped,
        outputs: List<{path: RelativePath, length: Nat, sha256: Hex64}>}
```

## 不変条件

- I1: 同じ入力では Aleph、Docker と GitHub Actions の必須出力の相対パス、長さと SHA-256 が一致する。
- I2: 実行中に原稿と固定結果を更新せず、欠けた入力を別の版で補わない。

| 入力 | 期待 | 不変条件 |
| --- | --- | --- |
| 十一冊の見本 | 三経路で全出力が一致 | I1 |
| 辞書を一バイト変更 | 組版前に固定結果の不一致 | I2 |
| 校正だけがエラー | diagnostic を保存して失敗 | I1, I2 |
| 対応イメージなし | 書き出しを止める | I2 |

## 受けいれ条件

- A1: 初回起動で複製した本を設定の再入力なしで二つの経路に渡し、校正箇所と入稿検査の結果を再現できる。

## テスト設計

`root_adr0677_i1_outputs` は見本ごとに三経路の成果物を読み直し、比較前に正規化せず空集合と一バイトの差を拒む。
`root_adr0677_i2_inputs` はフォントの欠落、辞書の変更、ロックの版違い、外部へのリンクで停止し、入力のハッシュが変わらないことを調べる。
`root_adr0677_a1_handoff` は配布候補から作った本で校正用の誤りを直す前後を実行し、両経路で同じ diagnostic だけが消えることを確かめる。

## トレードオフ

対応するイメージの発行まで CI への書き出しを待つ必要がある。
本の担当者は端末と CI の設定を別々に保守せずに済む。

## 参考文献

- [root ADR 0668](0668-native-windows-ci.md)
