# ADR 0737: `golem help` コマンドと引数なし起動時の人間向けおよび AI 向け構造化 JSON ヘルプ出力

Status: accepted-pending

## 文脈

現状、`golem` CLI（[modules/golem-cli/app/Main.hs](https://github.com/tett23/golem/blob/b806da518323ae091c0a0cece3e854e6d365f726/modules/golem-cli/app/Main.hs)）は `optparse-applicative` の `--help`/`-h` のみに依存しており、独立した `help` サブコマンドを持たない。
また、引数なしで `golem` を起動すると `showHelpOnEmpty` と `failureCode 2` の組み合わせにより標準エラー出力へヘルプを出して終了コード `2` で終了するため、利用者が案内を普通に確認する場合もエラー扱いとなる。

さらに、ネストしたサブコマンド（例: `golem import markdown` や `golem aleph anchor encode`）の引数、オプション、および使用例をプログラムが読める形式で取得する手段がなく、AI エージェントは日本語の人間向けヘルプテキストを解析せざるを得ない。
そこで本 ADR では、`golem help [<SUBCOMMAND>...] [--human | --ai]` を独立したサブコマンドとして追加し、あわせて引数なし起動時に標準出力へ人間向けヘルプと `--ai` 案内を返す仕様を定める。

## 調査した事項

`.worktrees/proposal-adrs` のコードベースを調査し、以下の事実を確認した。

- [modules/golem-cli/app/Main.hs](https://github.com/tett23/golem/blob/b806da518323ae091c0a0cece3e854e6d365f726/modules/golem-cli/app/Main.hs#L116-L128) では `execParserPure (prefs (showHelpOnEmpty <> noBacktrack)) cli args` を使って引数を解釈しており、`cli` に `failureCode 2` が設定されている。`Failure` 時は `renderFailure failure "golem"` の終了コードが `ExitSuccess` の場合のみ `stdout` へ書き、それ以外は `stderr` へ書くため、引数なし起動（`showHelpOnEmpty`）は終了コード `2` かつ標準エラー出力となる。
- [modules/golem-cli/app/Main.hs](https://github.com/tett23/golem/blob/b806da518323ae091c0a0cece3e854e6d365f726/modules/golem-cli/app/Main.hs#L276-L321) の `commands` には `new`、`build`、`specimen`、`check`、`preflight`、`plugin`（`fetch`、`lock`）、`lint`、`fmt`、`migrate`、`import`（`aozora`、`markdown`、`latex`、`tikz`、`bibtex`）、`cover`、`repl`（`emet`）、`lsp`、`stats`、`inspect`、`explain`、`svg`、`kinsoku`、`suite-lock`（`tree-hash`、`finalize`、`verify`）、`aleph`（`regex-matches`、`anchor` 配下の `encode` および `resolve`）が定義されているが、`help` サブコマンドは存在しない。
- [modules/golem-cli/test/Main.hs](https://github.com/tett23/golem/blob/b806da518323ae091c0a0cece3e854e6d365f726/modules/golem-cli/test/Main.hs#L219) には `exitsWith (ExitFailure 2) []` が、[modules/golem-cli/test/Main.hs](https://github.com/tett23/golem/blob/b806da518323ae091c0a0cece3e854e6d365f726/modules/golem-cli/test/Main.hs#L238-L244) には `"golem with no argument: 2, the usage of --help on stderr, nothing on stdout (golem-cli ADR 0001, 0004)"` テストがあり、引数なし起動が終了コード `2`、`stdout` 空、かつ `stderr` が `--help` と一致することを検証している。
- [modules/golem-cli/test/Main.hs](https://github.com/tett23/golem/blob/b806da518323ae091c0a0cece3e854e6d365f726/modules/golem-cli/test/Main.hs#L195-L202) と [modules/golem-cli/test/golden/help.stdout.txt](https://github.com/tett23/golem/blob/b806da518323ae091c0a0cece3e854e6d365f726/modules/golem-cli/test/golden/help.stdout.txt) は `golem ["--help"]` の標準出力を golden ファイルとして検証し、同ファイルの 245〜251 行目では出力に英語の語句が混入しない検査（`english` リストとの照合）を行っている。
- [modules/golem-cli/golem-cli.cabal](https://github.com/tett23/golem/blob/b806da518323ae091c0a0cece3e854e6d365f726/modules/golem-cli/golem-cli.cabal#L61) および 140 行目により、`golem-cli` の実行ファイルとテストスイートは既に `aeson` に依存している。

## 実装すること

### 1. 独立した `help` サブコマンドの追加

`commands`（[modules/golem-cli/app/Main.hs](https://github.com/tett23/golem/blob/b806da518323ae091c0a0cece3e854e6d365f726/modules/golem-cli/app/Main.hs#L276-L321)）に `help` サブコマンドを追加し、`golem help [<SUBCOMMAND>...] [--human | --ai]` を受け付ける。
`--human` と `--ai` は互いに排他なフラグとし、同時指定された場合は `optparse-applicative` のパースエラー（または明示エラー）として標準エラー出力へメッセージを出して終了コード `2` で終了する。

`--human` と `--ai` のどちらも指定しない場合は、`--human` が指定されたものとして扱う。
また、`golem help` の実行ではプロジェクトディレクトリや `manifest.toml` の存在を要求しない。

### 2. 引数なし起動時の振る舞い変更と `AI Help:` 案内

[modules/golem-cli/app/Main.hs](https://github.com/tett23/golem/blob/b806da518323ae091c0a0cece3e854e6d365f726/modules/golem-cli/app/Main.hs#L113-L122) において、`args` が空（`[]`）のときは `showHelpOnEmpty` による `ExitFailure 2` ではなく、ルートコマンドの人間向けヘルプを標準出力へ出して終了コード `0`（`ExitSuccess`）で終了する。
この変更に伴い、`golem` 引数なし起動時の終了コード `2` と標準エラー出力を規定していた既存の仕様（`golem-cli ADR 0001` および `golem-cli ADR 0004` の該当箇所）と [modules/golem-cli/test/Main.hs](https://github.com/tett23/golem/blob/b806da518323ae091c0a0cece3e854e6d365f726/modules/golem-cli/test/Main.hs#L219) および 238〜244 行目のテストを更新する。

ルートコマンドの人間向けヘルプ（`golem` 引数なし、`golem help`、`golem help --human`、`golem --help`、`golem -h`）の末尾には、`AI Help:` 節（日本語の既存テストの英語禁止検査に抵触しない見出しと文面、または `english` 検査対象の調整を含む）として `golem help [<SUBCOMMAND>...] --ai` の案内を含める。
また、ルート `help` およびサブコマンドを持つ親コマンド（`plugin`、`import`、`repl`、`suite-lock`、`aleph`、`aleph anchor` 等）の人間向けヘルプには、各サブコマンド名と概要を並べたサブコマンド一覧を含める。
既存の `golem --help`/`-h` および `golem <subcommand> --help`/`-h` は後方互換のため人間向けテキスト出力のまま維持する。

### 3. サブコマンドパス解決と `--ai` JSON 出力

`<SUBCOMMAND>...` が空の場合はルート `golem` の `ParserInfo` を対象とし、非空の場合は `cli`（`ParserInfo Command`）の `CmdReader` を先頭から順に辿って任意の深さのサブコマンドを解決する。
指定されたパスの途中に存在しないサブコマンド名が含まれる場合は、`--human` と `--ai` のいずれであっても標準出力へ何も出力せず、不明なサブコマンド名とパスを含むエラーメッセージを標準エラー出力へ出して終了コード `2` で終了する。

`--human` 時は対象サブコマンドの `optparse-applicative` ヘルプ文字列を `renderFailure` 相当（`localize` 済み）で生成して標準出力へ出し、終了コード `0` で終了する。
`--ai` 時は対象 `ParserInfo` のメタデータ（オプション、位置引数、サブコマンド一覧、説明文）とサブコマンドパス別の使用例テーブルから `HelpAiDocument` を構築し、`aeson` で単一の JSON オブジェクト（`schema_version: "1"`、`command`、`path`、`about`、`usage`、`args`、`options`、`subcommands`、`examples`）として標準出力へ出力して終了コード `0` で終了する。
`subcommands` 配列には、対象コマンド直下の全サブコマンド（ルート `golem help --ai` では `help` 自身を含む全トップレベルコマンド）の名前と概要を含める。

## 実装しないこと

- `help` 以外の通常コマンド（`build`、`check`、`aleph` 等）へ `--ai` 出力オプションを一括導入すること。
- `golem --help` や `golem <subcommand> --help` の出力形式を JSON へ変更すること。
- 外部配布用の独立した JSON Schema ファイルの自動生成。

## 型とデータ構造

`modules/golem-cli/`（`Main.hs` または新設する `Golem.Cli.Help` モジュール）に追加するデータ型を以下に示す。

```haskell
data HelpMode
  = HelpHuman
  | HelpAi
  deriving (Eq, Show)

data HelpOptions = HelpOptions
  { hoSubcommands :: [Text]
  , hoMode :: HelpMode
  }
  deriving (Eq, Show)

data HelpAiDocument = HelpAiDocument
  { haSchemaVersion :: Text -- "1"
  , haCommand :: Text
  , haPath :: [Text]
  , haAbout :: Maybe Text
  , haUsage :: Text
  , haArgs :: [HelpAiArg]
  , haOptions :: [HelpAiOption]
  , haSubcommands :: [HelpAiSubcommand]
  , haExamples :: [Text]
  }
  deriving (Eq, Show)

data HelpAiArg = HelpAiArg
  { haaName :: Text
  , haaValueName :: Maybe Text
  , haaRequired :: Bool
  , haaMultiple :: Bool
  , haaHelp :: Maybe Text
  , haaPossibleValues :: [Text]
  }
  deriving (Eq, Show)

data HelpAiOption = HelpAiOption
  { haoLong :: Maybe Text
  , haoShort :: Maybe Text
  , haoValueName :: Maybe Text
  , haoRequired :: Bool
  , haoTakesValue :: Bool
  , haoHelp :: Maybe Text
  , haoPossibleValues :: [Text]
  , haoEnv :: Maybe Text
  }
  deriving (Eq, Show)

data HelpAiSubcommand = HelpAiSubcommand
  { hasName :: Text
  , hasAbout :: Maybe Text
  }
  deriving (Eq, Show)
```

`ToJSON` インスタンスでは各フィールド名を [voxid ADR 0055](https://github.com/tett23/voxid/blob/main/docs/adr/0055-cli-help-human-and-ai-json.md) と同一の snake_case（`schema_version`、`command`、`path`、`about`、`usage`、`args`、`options`、`subcommands`、`examples` 等）へ写像する。

## CLI の呼び出しとヘルプ

呼び出し構文は `golem help [<SUBCOMMAND>...] [--human | --ai]` とする。
主な実行例は以下のとおりである。

- `golem`（引数なし起動: ルートの人間向けヘルプと `AI Help:` 案内を標準出力へ出力、終了コード `0`）
- `golem help`（同上）
- `golem help --human`（同上）
- `golem help --ai`（ルートの構造化 JSON ヘルプを標準出力へ出力、終了コード `0`）
- `golem help aleph anchor encode --ai`（ネストした `aleph anchor encode` の構造化 JSON ヘルプ）
- `golem build --help`（後方互換の人間向けヘルプ、終了コード `0`）

`golem` 引数なし、`golem help`、および `golem help --human` の標準出力イメージを以下に示す。

```text
使い方: golem COMMAND

  Golem の組版システム

オプション:
  -h,--help                このヘルプを表示する
  --version                バージョンを表示する

コマンド:
  new                      プロジェクトを作る
  build                    出力を build/ に書く
  check                    出力を書かずに検査する
  import                   外部の原稿と書誌を取り込む
  ...
  aleph                    Aleph 連携用の検査と補助情報を出力する
  help                     人間向けまたは AI 向けの構造化ヘルプを表示する

AI Help:
  AI エージェント向けの JSON ヘルプは `golem help [<SUBCOMMAND>...] --ai` で取得できる。
```

`golem help aleph anchor encode --ai` の標準出力 JSON イメージを以下に示す。

```json
{
  "schema_version": "1",
  "command": "encode",
  "path": ["golem", "aleph", "anchor", "encode"],
  "about": "原稿の範囲からアンカー JSON を出力する",
  "usage": "golem aleph anchor encode --start BYTES --end BYTES [FILE]",
  "args": [
    {
      "name": "FILE",
      "value_name": "FILE",
      "required": false,
      "multiple": false,
      "help": null,
      "possible_values": []
    }
  ],
  "options": [
    {
      "long": "start",
      "short": null,
      "value_name": "BYTES",
      "required": true,
      "takes_value": true,
      "help": "開始 UTF-8 バイト位置",
      "possible_values": [],
      "env": null
    }
  ],
  "subcommands": [],
  "examples": [
    "golem aleph anchor encode --start 0 --end 10 main.gm"
  ]
}
```

## 不変条件

- `I1`: `golem help` は `--human` と `--ai` の同時指定を排他エラーとして標準エラー出力で拒否し（非ゼロ終了コード `2`）、どちらも指定しない場合は `--human` 指定時と同一の人間向けヘルプ（ルートおよびサブコマンドを持つ親コマンドでは各サブコマンド名と概要の一覧を含む）を標準出力へ出力して終了コード `0` で終了する。
- `I2`: `golem`（引数なし）は、終了コード `0` でサブコマンド一覧（各サブコマンド名と概要）を含む人間向けルートヘルプを標準出力へ出力し（標準エラー出力は空）、その末尾に `AI Help:` 節と `--ai` の案内（`golem help [<SUBCOMMAND>...] --ai`）を含む。
- `I3`: `golem help [<SUBCOMMAND>...] --ai` は、存在する任意の深さのサブコマンドパスに対して `schema_version`（`"1"`）、`command`、`path`、`about`、`usage`、`args`、`options`、`subcommands`（対象コマンド直下の `help` 自身を含む全サブコマンド）、`examples` を含む単一の有効な JSON オブジェクトのみを標準出力へ出力して終了コード `0` で終了する。
- `I4`: `golem help <SUBCOMMAND>...` に存在しないサブコマンド名が含まれる場合、`--human` と `--ai` のいずれを指定しても標準出力へ何も出力せず、標準エラー出力へエラーを出力して終了コード `2`（非ゼロ）で終了する。
- `I5`: `golem --help`、`golem -h`、および各サブコマンドの `--help`/`-h` は、後方互換として人間向けヘルプを標準出力へ出して終了コード `0` で終了する。

| 入力 | 期待 | 不変条件 |
| --- | --- | --- |
| `golem`（引数なし） | サブコマンド一覧を含むルートの人間向けヘルプと `AI Help:` 案内を標準出力へ出し、終了コード `0` | `I2` |
| `golem help` | `--human` と同一のルート人間向けヘルプを標準出力へ出し、終了コード `0` | `I1` |
| `golem help --human --ai` | 排他エラーを標準エラーへ出し、終了コード `2` | `I1` |
| `golem help --ai` | `path: ["golem"]` かつ `subcommands` に `help` 自身を含む全トップレベルコマンドを含む有効な JSON を出力し、終了コード `0` | `I3` |
| `golem help aleph anchor encode --ai` | `path: ["golem", "aleph", "anchor", "encode"]` の有効な JSON を出力し、終了コード `0` | `I3` |
| `golem help unknown-cmd --ai` | 標準出力は空、標準エラーへエラーを出力し、終了コード `2` | `I4` |
| `golem help aleph unknown-sub --ai` | 2 段目が不明なため標準出力は空、標準エラーへエラーを出力し、終了コード `2` | `I4` |
| `golem build --help` | `build` の人間向けヘルプを標準出力へ出し、終了コード `0` | `I5` |

## 受けいれ条件

- `A1`: `cabal test golem-cli-test` で、`golem` 引数なし起動、`golem help` の `--human` 既定動作、`--human --ai` 排他、`--ai` 構造化 JSON 出力、ネストしたサブコマンド解決、不明サブコマンド時の終了コード `2`、および既存 `--help` 互換を検証するテストがすべてパスする。
- `A2`: `golem help` がプロジェクト外（`manifest.toml` 不在のディレクトリ）でも終了コード `0` で成功することがテストで検証される。

## テスト設計

[modules/golem-cli/test/Main.hs](https://github.com/tett23/golem/blob/b806da518323ae091c0a0cece3e854e6d365f726/modules/golem-cli/test/Main.hs)（または専用の Spec モジュール）に以下のテストを追加し、あわせて `help.stdout.txt` golden ファイルおよび引数なし起動テストを更新する。

- `root_adr0737_i1_help_defaults_to_human_and_rejects_conflicting_flags`: `golem help` と `golem help --human` の標準出力一致、および `golem help --human --ai` の終了コード `2` と標準出力空を検証する。
- `root_adr0737_i2_no_args_outputs_human_help_with_ai_guidance`: `golem`（引数なし）が終了コード `0`、標準エラー空で標準出力へ人間向けヘルプと `AI Help:` 案内を出力することを検証する。
- `root_adr0737_i3_help_ai_outputs_valid_json_for_root_and_nested_subcommands`: `golem help --ai`、`golem help build --ai`、`golem help import markdown --ai`、`golem help aleph anchor encode --ai` の標準出力を `aeson` でデコードし、`schema_version == "1"` と全必須フィールドの存在を検証する。
- `root_adr0737_i4_help_unknown_subcommand_fails_with_nonzero_exit`: `golem help unknown-cmd`、`golem help unknown-cmd --ai`、`golem help aleph unknown-sub --ai` が終了コード `2`、標準出力空、標準エラー非空になることを検証する。
- `root_adr0737_i5_a1_a2_legacy_help_and_outside_project`: プロジェクト外の空ディレクトリで `golem --help`、`golem build --help`、`golem help --ai` が終了コード `0` で成功することを検証する。

## トレードオフ

`showHelpOnEmpty` による引数なし時の終了コード `2` を終了コード `0` へ変更すると、引数なしで `golem` が失敗することを期待していた既存スクリプトやテストは更新が必要になる。
しかし、初めてツールを実行した人間や AI エージェントが正常にコマンド一覧と `--ai` ヘルプへの導線を得られる利点が上回る。

また、`optparse-applicative` の内部表現（`OptReader`/`CmdReader`）を走査して JSON を生成する方式は、コマンド定義とヘルプ出力の二重管理を防げる反面、使用例（`examples`）だけは `ParserInfo` から自動取得できないため、コマンドパスごとの静的テーブルで補う設計とする。

## 参考文献

- [voxid ADR 0055: `voxid help` コマンドによる人間向けと AI 向けの構造化 JSON ヘルプ出力](https://github.com/tett23/voxid/blob/main/docs/adr/0055-cli-help-human-and-ai-json.md)
