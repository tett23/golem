# 組み込みの命令を Emet に移すために driver から渡す関数

[root ADR 0471](../adr/0471-override-built-in-commands-except-mechanisms-and-frames.md) と [ロードマップの v1.x](../roadmap.md#v1x) は、組み込みの命令の多くを Emet へ移すために基礎の IR を定め、`@import` も移せるかを調べるとしている。
Emet の命令実装が意味論 IR を返すことを前提に、現行の命令が使うデータと状態を調べ、driver に要求する効果を挙げる。
効果の名称、型、公開範囲は設計案であり、命令を移す範囲と合わせて着手時に決める。

## 現行の境界

調査対象は main の `7ae527e5d17ab6f8a0d62b6a980f0f67b1051607`。
`Golem.Evaluate` がプロジェクトと入力を読み、原稿の評価に `EvalContext` を渡す。
`EvalContext` には書誌情報、プロジェクトの変数、取り込み済みの値、体裁、素材、プラグイン、Emet の関数がある。
`St` は原稿の評価中に作る束縛、注、診断、パスなどを持つ。
以下では、このプロジェクト読み込みと原稿評価の両側を Golem 側と呼ぶ。
[プロジェクト評価](../../modules/golem-evaluate/src/Golem/Evaluate.hs#L185) [評価コンテキスト](../../modules/golem-eval/src/Golem/Eval/File/Context.hs#L105) [評価中の状態](../../modules/golem-eval/src/Golem/Eval/File/Context.hs#L224)

現行の Emet から呼べる外部の要求は `File.read` である。
Golem は `[functions.requires]` に列挙されたパスのファイルをプロジェクトの読み込み時に検査し、`handleFile` がその UTF-8 テキストを返す。
`File.read` は読み込んでいない名前を E05104 として扱う。
[root ADR 0161](../adr/0161-emet-requirements-and-driver-handlers.md) [Emet のハンドラ](../../modules/golem-emet/src/Golem/Emet/Eval.hs#L137) [テキストの読み込み](../../modules/golem-evaluate/src/Golem/Evaluate/Functions.hs#L53) [File.read の評価](../../modules/golem-emet/src/Golem/Emet/Eval.hs#L350)

`.gm` から呼ぶ Emet の関数には、引数、評価済みの散文スロットや本体を渡す。
Emet が返した値は意味論 IR に戻して検査する。
`Inline` と `Block` の組み込みモジュールは、ルビ、参照、注、表、図版、フレームなどのデータ型を公開している。
既存のノードの位置、ラベル、注番号などは変換時に内部情報として引き継ぐ。
[Emet の組み込みモジュール](../../modules/golem-emet/src/Golem/Emet/Builtins.hs#L29) [命令の呼び出し](../../modules/golem-emet/src/Golem/Emet/Gm.hs#L55) [IR 変換で引き継ぐ情報](../../modules/golem-emet/src/Golem/Emet/IR.hs#L1)

## driver が扱うエフェクトの候補

評価中に Golem 側の情報を読んだり状態を変えたりする操作は、Emet の関数の型に要求を記し、driver のハンドラで処理する案とする。
以下の操作名と要求名は仮名である。
一つの要求は、同じ種類の状態や入力に対する複数の操作を持てる。
IR の構築と、手元にすでにある値の変換には純粋な関数を使える。

ハンドラは呼び出し元の原稿、許可された入力、実行段階を保持する。
`@import` や `@table` が原稿から受け取ったパスを使う場合は、原稿の事前検査で解決した取り込みサイトや素材参照を引数にする案がある。
現行の文字列リテラルを要求する `File.read` はこの経路と分けて扱う。
[root ADR 0161](../adr/0161-emet-requirements-and-driver-handlers.md) は v1 で使える要求を `file` に限り、本の文脈、`meta`、組み立てや組版の値を読む要求も対象から外している。
以下の要求を導入するときは、追加の ADR で、各ハンドラを使える段階、同梱の命令だけに与えるか一般の Emet に公開するかを決める。

| 要求の案 | 操作 | ハンドラを使う段階 |
| --- | --- | --- |
| `import` | `declareImport` | プロジェクトの依存関係を収集する段階で、原稿に書いた取り込み先と位置を記録する。 |
| `import` | `lookupImportExports`、`bindImport` | 依存関係の収集を終えた後、取り込みを評価する位置で公開名を取得し、以後の環境へ登録する。 |
| `bindings` | `bindVariable`、`lookupValue` | 原稿の評価で使う束縛を読み書きし、定義と参照の位置を記録する。 |
| `body` | `evaluateBody` | 命令が選ぶ体裁、言語、束縛の範囲で本体を評価する。本体を評価する前の入口と、本体の参照を表す型が必要になる。 |
| `context` | `readContext`、`lookupStyle` | 適用済みの読み取り専用コンテキストを問い合わせる。 |
| `asset` | `resolveAsset`、`readAssetText` | 原稿の位置から追跡できる素材の解決結果やテキストを問い合わせる。 |
| `notes` | `registerNote`、`referenceNote` | 原稿内の注の定義や参照を登録する。 |
| `path` | `registerPath` | 必要なら原稿評価でパスを登録する。番号が返り値の中だけで使われる場合は、`PathDeclared` を返して後で登録する現行方式で足りる。 |
| `fileSettings` | `applyFileSettings` | 原稿の先頭を処理する段階に限り、型付きの設定変更を登録する。設定変更の値を返して Golem 側が一括適用する実装も可能である。 |
| `diagnostics` | `reportDiagnostic` | 位置付きの診断を追加する。処理を続けられる場合は IR と診断を同じ実行から返せる。 |

| 操作 | 対象の命令 | 受け取る値と返す値、または更新する状態 | 現行の根拠 |
| --- | --- | --- | --- |
| `declareImport` | `@import` | 原稿に記した位置、相対パス、名前空間または列挙した名前を、依存関係の収集に渡す。処理系が読み込み順と循環を確定する。 | [取り込みサイト](../../modules/golem-project/src/Golem/Project/Imports.hs#L81)、[読み込み順と循環](../../modules/golem-project/src/Golem/Project.hs#L123) |
| `lookupImportExports` | `@import` | 収集済みの取り込みサイトから、解決した `.gm` の公開変数か、検査済み `.emet` の公開名を得る。解決済み、未解決、読み込み失敗を区別し、分かる場合は元の定義位置も返す。 | [取り込み先の値を渡す処理](../../modules/golem-evaluate/src/Golem/Evaluate.hs#L677)、[公開名の種類](../../modules/golem-eval/src/Golem/Eval/File/Block.hs#L773) |
| `bindImport` | `@import` | `* as` の名前空間か、列挙した元の名前と別名を、取り込み行より後の環境へ加える。式、インライン、ブロックの別、予約名、衝突、組み込みの上書きの可否、失敗後の名前解決を Golem 側の記録とそろえる。 | [`builtinBlock` の取り込み](../../modules/golem-eval/src/Golem/Eval/File/Block.hs#L683)、[公開名の種類](../../modules/golem-eval/src/Golem/Eval/File/Block.hs#L773)、[上書きの位置](../../modules/golem-eval/src/Golem/Eval/File/Context.hs#L203) |
| `bindVariable` / `lookupValue` | `@set`、`@frame` の内容変数 | 値を現在の原稿の環境に登録し、定義位置を記録する。予約名、重複、失敗時の束縛の有無を保つ。参照は現在の位置で見える値を返し、参照位置を記録する。 | [値と本体の評価](../../modules/golem-eval/src/Golem/Eval/File/Block.hs#L531)、[変数の登録](../../modules/golem-eval/src/Golem/Eval/File/Block.hs#L565)、[フレームの参照](../../modules/golem-eval/src/Golem/Eval/File/Block.hs#L2032) |
| `evaluateBody` | `@style`、`@lang`、`@frame`、内容の `@set`、複数段落の注 | 本体を、命令の引数から決まる体裁、言語、許されるブロック、束縛の範囲のもとで評価する。内容変数の本体では図版か段落を返し、注の番号を消費しない。命令が本体の体裁や評価範囲を選ぶときに使う。 | [段落スタイルの本体](../../modules/golem-eval/src/Golem/Eval/File/Block.hs#L2384)、[言語の本体](../../modules/golem-eval/src/Golem/Eval/File/Block.hs#L1791)、[再利用する内容](../../modules/golem-eval/src/Golem/Eval/File/Block.hs#L2052) |
| `readContext` / `lookupStyle` | `@printings`、`@channel`、`@style`、`@master`、`@frame`、`@separator`、`[cite]` など | 書誌情報、プロファイル、引用キー、チャネルの宣言、段落、文字、表、線、フレーム、親ページなど種別を指定した体裁を問い合わせる。ファイル内の体裁がプロジェクトの体裁に重なる場合は、現在の原稿に適用される値を返す。 | [評価コンテキスト](../../modules/golem-eval/src/Golem/Eval/File/Context.hs#L105)、[チャネルと刷](../../modules/golem-eval/src/Golem/Eval/File/Block.hs#L1329)、[親ページ](../../modules/golem-eval/src/Golem/Eval/File/Block.hs#L725) |
| `resolveAsset` / `readAssetText` | `@figure`、`@table`、`@listing` | 用途とプロジェクト相対パスを受け取り、解決結果、外部ファイルの `FileId`、表や一覧に必要なテキストを返す。編集中の内容、依存ファイルの記録、用途別のサイズと読み込み検査を保つ。同じファイルでも、表として拒否した後に一覧として読める場合がある。 | [素材の読み込み](../../modules/golem-evaluate/src/Golem/Evaluate.hs#L967)、[素材の型](../../modules/golem-eval/src/Golem/Eval/File/Context.hs#L149)、[表と一覧の入力](../../modules/golem-eval/src/Golem/Eval/File/Table.hs#L333) |
| `registerNote` / `referenceNote` | `@note`、`@endnote`、`[note]`、`[sidenote]`、`[endnote]` | 注の種類、本体、任意の名前やラベル、出現位置を受け取る。名前付きの定義と参照を保持し、前方参照を本体へ結ぶ。原稿内で必要な番号と、本や章で振り直す番号は別の段階で扱う。 | [インラインの注](../../modules/golem-eval/src/Golem/Eval/File/Inline.hs#L769)、[注の定義](../../modules/golem-eval/src/Golem/Eval/File/Block.hs#L1974)、[名前付きの注の対応](../../modules/golem-eval/src/Golem/Eval/File/Block.hs#L2196)、[本の番号](../../modules/golem-assemble/src/Golem/Assemble.hs#L919) |
| `registerPath` | `@path` | 位置付きのパスデータ、座標の単位、横方向の基準、線のスタイルを検査し、原稿内の番号に対応するパスを登録する。Emet が `PathDeclared` を返し、Golem 側が番号を割り当てる現行の経路を再利用できる。 | [原稿のパスと生成されたパス](../../modules/golem-eval/src/Golem/Eval/File/Block.hs#L2155) |
| `applyFileSettings` | `@manifest`、`@style-def`、`@hyphenation-exceptions` | 原稿の先頭にある宣言から、読み方、ファイル内のスタイル、ハイフネーションの例外を得る。命令実装を移す場合は、評価前の専用の入口から型付きの変更を返し、Golem 側で適用する。 | [ファイル設定の適用順](../../modules/golem-eval/src/Golem/Eval/File/Block.hs#L95)、[設定を読む処理](../../modules/golem-eval/src/Golem/Eval/Settings.hs#L129) |
| `reportDiagnostic` | 引数、本体、参照等を検査するすべての命令 | コード、重大度、入力位置、関連位置を持つ診断を Golem 側へ返す。複数の独立した原因と、診断後にも使える結果を表せるようにする。共有の静的検査も同じ位置と規則で報告できるようにする。 | [診断を含む評価結果](../../modules/golem-eval/src/Golem/Eval/File/Context.hs#L183)、[独立した図版の検査](../adr/0517-check-every-figure-argument-independently.md) |

### `@import` の二つの段階

`.gm` の取り込みは、Golem が `importsOf` と `importSite` で原稿からサイトを集め、依存順と循環を確定してから評価する。
`.emet` の取り込みでは、Golem が対象のモジュールを先に読み、その公開関数と要求を検査する。
通常の命令呼び出しの段階には、解析した取り込みサイトと、利用可能な値や関数がそろっている。
[取り込みの解析](../../modules/golem-project/src/Golem/Project/Imports.hs#L81) [プロジェクトの読み込み](../../modules/golem-project/src/Golem/Project.hs#L109) [Emet の読み込み](../../modules/golem-evaluate/src/Golem/Evaluate/Functions.hs#L106)

Emet に移す場合は、依存関係を先に宣言する入口と、その行から有効になる束縛を作る入口が要る。
先行する `declareImport` で依存関係を登録し、原稿の評価で `lookupImportExports` と `bindImport` を使う。
定義ジャンプや改名が使う宣言位置と別名の位置も、この経路で渡す必要がある。
[使用箇所と取り込み記録](../../modules/golem-eval/src/Golem/Eval/File/Context.hs#L169) [位置付きの列挙 import](../../modules/golem-project/src/Golem/Project/Imports.hs#L117)

## 基礎の IR に必要な表現

命令の仕事の一部は、型付きの IR を返すことで表せる。
次の表の構築操作は、構築子または純粋な関数で提供できる。
返り値の IR は Golem 側の入口で検査し、効果として問い合わせた素材の参照や原稿位置と結び付ける。

| 対象 | Emet が作る値 | Golem 側の受け入れと後続処理 |
| --- | --- | --- |
| ルビ、圏点、縦中横、文字スタイル、リンク、言語、字間やカーニング | `Inline` の各構築子。体裁を参照する場合は対象の種別と名前を持たせる。 | 位置を付け、使える体裁や書き方を検査する。静的な引数検査と LSP で使える形で命令の署名を持つ。[インラインの型](../../modules/golem-emet/src/Golem/Emet/Builtins.hs#L52) [命令の署名](../../modules/golem-eval/src/Golem/Eval/Builtin.hs#L214) |
| 図版、表、コード一覧 | 素材の参照や取得済みテキスト、キャプションから `FigureBlock`、`TableBlock`、`CodeBlock` を構築する。CSV や TSV の解析やコードの行範囲の選択は取得済みデータから行える。 | プロジェクト図版を解決済みの素材として受け入れ、原稿上の図版検査を共用する。`alt`、`web`、PDF のページ、回り込みやキャプションの配置も IR に渡す必要がある。[図版の検査と構築](../../modules/golem-eval/src/Golem/Eval/File/Block.hs#L2547) [CSV や TSV の表](../../modules/golem-eval/src/Golem/Eval/File/Table.hs#L88) [コード一覧](../../modules/golem-eval/src/Golem/Eval/File/Table.hs#L365) |
| 参照、索引の印、引用、目次や索引などの一覧出力 | `Ref`、`IndexMark`、`Cite`、`ChannelOutput` を置く。引用キーなどの検査には読み込み済みのコンテキストを使う。 | ラベルの解決、索引の範囲、引用順と書誌、目次の項目は本を組み立てる段階で決まる。ページ参照の番号は配置後に確定する。[本の組み立て](../../modules/golem-assemble/src/Golem/Assemble.hs#L575) [参照解決](../../modules/golem-assemble/src/Golem/Assemble.hs#L876) [索引の範囲](../../modules/golem-assemble/src/Golem/Assemble.hs#L1059) |
| 改ページ、改段、改ページの制御、行アキ、区切り、フレーム、親ページ | `ForcedBreak`、`PageControl`、`BlankLines`、`Separator`、`FrameBlock`、`MasterBlock` に当たるブロックを返す。 | グループから取り出す順、本文やフレームで使える位置、後続の配置に与える効果を共有の規則で扱う。[ブロックの IR](../../modules/golem-doc/src/Golem/Doc/IR.hs#L157) [改ページと行数の評価](../../modules/golem-eval/src/Golem/Eval/File/Block.hs#L1542) |
| ラベル、番号、目次題、目次除外、キャプション、表の列幅とスタイル | 対象ブロックと位置付きの属性を返す。属性を当てられるブロックの種類と、属性同士の順序を表す。 | 属性を命令グループの対象へ付ける。ラベルの位置、目次の属性、表の列数に応じた幅など、既存の適用と検査を共用する。[属性の適用](../../modules/golem-eval/src/Golem/Eval/File/Block.hs#L1844) |

### 現行の返り値で不足する箇所

通常の `pub block` の返り値の検査では、新しく作った一覧出力、改ページ、改ページの制御と行アキが拒否される。
区切りの定義では、最上位の行アキを返せる。
生成する図版は、出力の最上位にある data SVG に限り、`web` 画像を持てない。
命令移行には、Golem が同梱する命令実装について、位置と素材の参照を検査して受け入れる経路が要る。
[区切りの定義の検査](../../modules/golem-emet/src/Golem/Emet/Gm.hs#L117) [返り値の検査](../../modules/golem-emet/src/Golem/Emet/Gm.hs#L159)

`MasterBlock` は Haskell の意味論 IR の `BlockBody` の構築子である。
現行の Emet 組み込み宣言が `PathRef` に定義しているため、`Blocks` の要素には使えない。
`@master` を移す際は、返り値を渡せる型にそろえる。
図版の輪郭と配置や表の罫のスタイルは、既存ノードの変換時には内部情報として引き継がれるため、新規ノードの構築でも指定できる表現を要する。
[Emet の宣言](../../modules/golem-emet/src/Golem/Emet/Builtins.hs#L169) [Haskell の IR](../../modules/golem-doc/src/Golem/Doc/IR.hs#L183) [図版と表の内部情報](../../modules/golem-emet/src/Golem/Emet/IR.hs#L265)

### 静的検査と LSP が使う情報

静的検査や LSP が参照する命令の署名、取り込みサイト、別名と定義の位置は、動的な Emet 評価の前に取得できる形で持つ。
Golem 側でファイルの初期設定を適用し、依存関係と呼び出し先を集めたうえで、確定している引数や素材を検査する。
組み込み名が上書きされた箇所では、元の組み込み命令の素材検査などを適用しない。
[命令の署名](../../modules/golem-eval/src/Golem/Eval/Builtin.hs#L365) [評価前の処理](../../modules/golem-eval/src/Golem/Eval/File/Block.hs#L95) [素材の参照と上書き](../../modules/golem-evaluate/src/Golem/Evaluate.hs#L1014)

## 実 CLI で確認した例

`8918d37d8` からビルドした CLI で、[functions フィクスチャ](../../modules/golem-driver/test/fixtures/functions/manifest.toml) を一時ディレクトリに複製し、`golem build --target text --format json` を実行した。
各変更はフィクスチャを別に複製して加えた。

| 入力 | 結果 |
| --- | --- |
| `File.read` で宣言済みの `data/words.tsv` を読み、`Block.table` を返す既存の命令 | 終了コード 0。テキスト出力に「語」「読み」の見出しを持つ表が出た。 |
| `[functions.requires]` の `file` を空にする | 終了コード 1。Emet の要求に E05104 が出た。 |
| `pub block` から `[Block.ChannelOutput Block.IndexOutput]` を返す | 終了コード 1。`.gm` の命令呼び出しに E06104 が出た。 |
| `pub block` から `[Block.MasterBlock "default"]` を返す | 終了コード 1。`.emet` の返り値に、`Block` を求める位置に `PathRef` があるという E02101 が出た。 |
