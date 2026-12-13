# ADR 0557: Emet のインラインコマンドを Wasm プラグインにコンパイルする

Status: accepted-pending

## 文脈

Golem の原稿から呼べる Emet の処理を、既存の Wasm プラグインと同じ形で配りたい。
初回の実装では、Emet のインラインコマンド一つを、原稿からプラグインとして呼べるところまで確かめる。

## 調査した事項

- Emet は、型を検査してから公開した関数を原稿から呼び出す。
  公開の種類には `pub inline` がある。
  [Emet の仕様](../golem-emet/specifications.md)
- Golem の Wasm プラグインは、名前の一覧と呼び出しを既定の ABI と CBOR で扱う。
  プロジェクト内の Wasm はマニフェストの `path` で読み込める。
  [golem-plugin ADR 0001](../golem-plugin/adr/0001-wasm-host-and-abi.md)、[root ADR 0109](0109-local-plugin-path.md)
- WebAssembly のバイナリには、型、関数、メモリ、公開名を記録するセクションがある。[WebAssembly Core Specification](https://www.w3.org/TR/2026/CRD-wasm-core-2-20261012/)

## 実装すること

Golem 全体で、公開された型と操作で表せる組版命令は Emet で実装する。
既存の命令を変更するときもこの基準を適用し、ホストには原稿の読み込み、組版の基本操作、資源制限と ABI の接続を残す。
標準命令は `root ADR 0659`（ローカルの `13acde283`、`docs/adr/0659-embed-tett23-emet.md`）の自動取り込みの対象となるライブラリ群（GolemPrelude）から提供し、通常の評価と Wasm へのコンパイルに同じ版を渡す。
明示的な取り込みで自動取り込みが止まる規則も両経路で共有する。

解析、型検査、評価とコード生成には [tett23/emet](https://github.com/tett23/emet) を使う。
組み込みに足りない機能や不一致は再現例を添えて tett23/emet 側で直し、Golem から呼べるまで修正と結合試験を続ける。
結合試験を通ったリビジョンを固定し、失敗時に別の処理系へ切り替えない。

`golem emet compile FILE --output FILE.wasm` は、Emet の入口ファイルを読み、固定した tett23/emet の解析器と型検査器を使う。
入口ファイルはインラインコマンドを一つだけ公開する。
コンパイラはそのコマンドを、既存のプラグイン ABI で呼べる Wasm モジュール一つに出力する。
最初の実装で受け付ける公開の型は `String -> Inlines` とし、一つの文字列引数と散文スロットの無い呼び出しを扱う。
出力名には Emet の公開名を使う。

次の Emet では、`prefix` が文字列の先頭に `前置き: ` を足す。
この関数を通常の Emet として原稿から呼び、`前置き: 本文` が出ることを確認した。

```haskell
pub inline prefix :: String -> Inlines
prefix message = Inline.text ("前置き: " ++ message)
```

型検査済みの定義から公開関数が参照する定義を集める。
最初の実装は、文字列のリテラルと引数、文字列の連結、プレーンテキストのインラインの構築、これらを使う再帰の無い補助関数を扱う。
コンパイラはこの集合を検査してから Wasm の整数演算と線形メモリの読み書きに変換する。
ホストから渡された UTF-8 を読み、既存の CDDL に従って応答を返す。
生成したインラインのソース位置は呼び出しの位置にする。

扱えない型、構文、要求、外部取り込みは、それを使う宣言の位置を示して終了コード 1 とする。
Wasm の生成と検証が終わってから出力先を置き換える。
既存のホストで Wasm を検証し、メモリと手数の上限を既存のプラグインと同じ方法で適用する。

## 実装しないこと

- ブロックコマンド、フィルタ、再帰、`lazy`、ファイル要求、WASI の取り込み。
- Golem 本体の Wasm 版や ABI の変更。

## CLI の呼び出しとヘルプ

次の例で実行し、最後の行でヘルプを表示する。

```sh
golem emet compile sample.emet --output sample.wasm
golem emet compile --help
```

ヘルプの文面を示す。

```text
使い方: golem emet compile FILE --output FILE.wasm

  FILE          インラインコマンドを一つ公開する Emet の入口
  --output FILE.wasm  出力する Wasm プラグイン
  -h, --help  このヘルプを表示する
```

## 型とデータ構造

コンパイル対象は型検査後の一つの公開関数に絞る。

```text
Entry = {name: Text, argument: StringType, result: InlinesType, body: TypedExpr}
Module = {abi: Nat, exports: List<Text>, wasm: Bytes}
```

## 不変条件

- I1: 対応する呼び出しの出力は、同じ引数で Emet 評価器が返すインラインと一致する。
- I2: 同じ入力から生成した Wasm のバイト列は一致し、モジュールはホスト関数を取り込まない。
- I3: 型エラー、対応しない定義、Wasm 検証の失敗では出力先を書き換えない。

| 入力 | 期待 | 不変条件 |
| --- | --- | --- |
| 空文字列と日本語を含む文字列 | Emet 評価器と同じインライン | I1 |
| 同じソースを二回コンパイル | バイト列が一致 | I2 |
| ファイルを要求する公開関数 | diagnostic と終了コード 1。既存出力を保つ | I3 |

## 受けいれ条件

- A1: 文字列に接頭辞を付ける Emet のコマンドをコンパイルし、生成した Wasm を `manifest.toml` に指定して原稿をビルドできる。

## テスト設計

同じ GolemPrelude を読み込んだ組み込み評価と生成した Wasm で接頭辞の例を比較し、未対応の入力では既存の出力が残ることを確かめる。

`root_adr0557_a1_help` は上の実行例とヘルプを検査し、引数の不足と未知のオプションを拒むことを確かめる。

`root ADR 0557 I1` は Emet 評価器と Wasm の応答を照合する。
`root ADR 0557 I2` はバイト列を比較し、既存のホストがモジュールを読み込めることを調べる。
`root ADR 0557 I3` は出力先に検査用の内容を書いてから、失敗後のバイト列を比較する。
`root ADR 0557 A1` は CLI で生成した Wasm を使い、組版される本文を比較する。

## トレードオフ

既存のプラグインホストを使うため、Emet の型と組版用の値を ABI の形に写す処理が要る。
最初の対象を一種類のコマンドに絞ると、型検査から配布と呼び出しまでを通して検証できる。
対象を広げるときは、型と評価結果の対応を追加の ADR で決める。

## 参考文献

- [root ADR 0160](0160-emet-function-language-core.md)
- [golem-plugin ADR 0001](../golem-plugin/adr/0001-wasm-host-and-abi.md)
- [WebAssembly Core Specification](https://www.w3.org/TR/2026/CRD-wasm-core-2-20261012/)
