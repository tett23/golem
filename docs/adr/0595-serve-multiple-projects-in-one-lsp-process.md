# ADR 0595: 一つの Golem LSP プロセスで複数のプロジェクトを扱う

Status: accepted-pending

## 文脈

Aleph は複数の Golem プロジェクトの原稿や設定を同時に開く。
編集用の LSP の接続を一つにまとめ、補完、定義ジャンプ、型表示、diagnostics などは文書の属するプロジェクトから返す。
LSP のワークスペースフォルダーはクライアントが登録するディレクトリであり、Golem のプロジェクトルートは `manifest.toml` があるディレクトリである。

## 調査した事項

- `Golem.Lsp.Server` は初期化時に `resRootPath` から一つのルートを決め、`initialized` で一つの `Workspace` を開く。変更待ち、評価の世代、監視登録、送信済みの diagnostics も接続に一つずつあり、文書の URI はそのルートからの相対パスに変換する。 [Server.hs](../../modules/golem-lsp/src/Golem/Lsp/Server.hs)
- `Workspace` はルート、評価結果、開いている文書のテキスト、ソースと行インデックスのキャッシュを保持する。LSP ライブラリの VFS は、接続内の文書を URI で保持する。 [Workspace.hs](../../modules/golem-lsp/src/Golem/Lsp/Workspace.hs) [golem-lsp ADR 0005](../golem-lsp/adr/0005-keystroke-latency-and-ordered-evaluation.md)
- LSP は初期化時の `workspaceFolders` と、追加と削除を通知する `workspace/didChangeWorkspaceFolders` を定めている。クライアントとサーバーの双方がワークスペースフォルダーへの対応を capability で示す。 [LSP のワークスペースフォルダー](https://microsoft.github.io/language-server-protocol/specifications/lsp/3.17/specification/#workspace_workspaceFolders)

## 実装すること

### 初期化と互換性

`capabilities.workspace.workspaceFolders` が `true` のクライアントでは、`initialize.workspaceFolders` の配列を登録フォルダーの初期状態とする。
空配列はフォルダーが一つもない状態とする。
配列が省略されるか `null` の場合は、`rootUri` または `rootPath` の有効な値を一件分の登録として使い、それらもなければ空で始める。
capability を送らないクライアントは、これまでどおり `rootUri`、`rootPath`、起動ディレクトリから従来の一ルートを決める。

初期化結果の `capabilities.workspace.workspaceFolders` は `supported: true` と `changeNotifications: true` を返す。
Golem のプロジェクト単位の振り分けを識別するため、`capabilities.experimental.golem.multiRoot: 1` も返す。
位置エンコーディングの交渉と既存の実験的 capability は維持する。
Aleph は両方の capability を確認できる接続で複数フォルダーを使う。
旧版とは従来の一プロジェクトずつの接続を使う。

### URI をプロジェクトに振り分ける

登録フォルダーは `file:` URI を正規化したパスで保持し、同じディレクトリは一件として扱う。
フォルダーがプロジェクトの中にあれば、そのフォルダーを含む直近のプロジェクトを登録対象にする。
フォルダーに複数のプロジェクトがあれば、文書を開くかリクエストの対象になった時点で、そのパスから上向きに `manifest.toml` を探す。
親フォルダーを登録するだけで、配下の全プロジェクトの評価を始めることはない。

文書の担当は、有効な登録範囲で文書を含む最も深いプロジェクトルートとする。
子プロジェクトに属する文書を、親プロジェクトのソースや diagnostics としても取り込むことはできない。
同じルートに二つの登録フォルダーから到達できる場合も、ルートと評価状態は一つとする。
プロジェクト内のサブフォルダーから登録した場合は、そのプロジェクトのルート配下を登録範囲に含める。
パスの境界はディレクトリ構成要素で判定し、実在する部分を正規化してシンボリックリンクの参照先が登録範囲から外れないことを確認する。

登録範囲内で担当の `manifest.toml` がない `.gm` と `.emet` は、既存の単体文書の規則で扱う。
登録範囲の外にある URI や処理できない URI には、編集機能の空の結果を返す。
補完、定義、リネーム、補助資材の変更など、対象の URI を持つ機能は同じ振り分けを使う。
URI が複数あるファイル移動では、プロジェクト境界をまたぐ要求に既存の移動計画の規則を適用し、一つのルートに相対化してまとめる処理を避ける。 [root ADR 0399](0399-plan-moves-across-project-boundaries.md)

### プロジェクトの状態を分ける

接続は登録フォルダーの集合、正規化したプロジェクトルートをキーとするプロジェクト表、編集中の文書を元の URI で参照するための索引を持つ。
各プロジェクトでは、`Workspace`、評価の世代、変更待ち、監視登録、未保存テキストの参照、送信済み diagnostics、キャッシュを保持する。
相対パスと `FileId` は、そのプロジェクトの状態の中で使う。
単体文書の状態も文書ごとに持つ。
組版の設定、マニフェスト、Emet のプログラムとその未保存のテキストは、担当プロジェクトから読む。

Aleph のプロットや Wiki 用のメタデータも、担当ルートごとに受け取る。
一ルートで使う既存の `initializationOptions.aleph` は従来どおり解釈する。
マルチルート接続で追加の設定を受け取る場合は、クライアントが対応する標準の `workspace/configuration` を使い、`scopeUri` に対象のプロジェクトルート、`section` に `golem` を渡す。
ルートに対応する設定が得られない場合は、そのプロジェクトの該当機能に既定値を使う。

### フォルダーの追加と削除

`workspace/didChangeWorkspaceFolders` の一件を、削除と追加の順で登録フォルダーの集合に適用し、適用後の状態から担当を再計算する。
重複した追加と未知の削除は、登録状態を変えない。
追加で担当が変わる編集中の文書は、最新のバージョンと未保存のテキストを新しい担当へ渡し、編集中の文書または読み込む設定が変わったプロジェクトを評価する。
マニフェストの作成、削除、移動も担当の見直しに使う。
ファイル監視に対応しないクライアントでは、文書を開いたときと、編集機能で担当を決めるときに再確認する。

削除後も別の登録フォルダーが同じプロジェクトを含んでいれば、そのプロジェクトとキャッシュを維持する。
登録対象から外れたプロジェクトでは、変更待ち、監視登録、評価結果、補助資材とソースのキャッシュを解放する。
閉じていない文書のテキストは接続で保持し、新たな担当があれば渡す。
旧担当が送っていた diagnostics は、該当する URI に空の配列を送って取り消す。
新たな担当がある文書には、その担当から改めて diagnostics を送る。
評価中に登録や担当が変わった場合は、旧世代の結果を返したり配信したりせず、現在の担当と文書のバージョンに合う結果だけを使う。

### 移行手順

初めに、現在のルートと `Workspace` の状態を、単一ルートの結果を変えずにプロジェクト単位の構造へまとめる。
次に、URI の解決を共通の入口に移し、各ハンドラーに担当プロジェクトを渡す。
最後に、複数フォルダーの初期化と追加と削除を有効にし、実プロセスの統合テストに通った時点で capability を公開する。

## 実装しないこと

対象は編集用 LSP の接続とプロジェクトの状態管理である。
組版ビルドは既存の Golem CLI 契約に従う。

## 不変条件

- I1: 正規化した文書 URI の担当は一つで、複数のプロジェクトが文書を含むときは最も深いルートになる。
- I2: 同じ相対パスの文書でも、設定、未保存テキスト、評価結果、diagnostics、キャッシュは担当プロジェクトをまたいで参照されない。
- I3: フォルダーを削除すると登録対象から外れたプロジェクトの diagnostics と監視登録を取り消し、存続するプロジェクトの状態を維持する。
- I4: 結果を返す時点で担当、世代、文書バージョンが変わっていれば、旧状態の結果を使わない。
- I5: ワークスペースフォルダーの capability を送らないクライアントは、既存と同じ一ルートの選択と編集機能を使える。

| 入力 | 期待 | 不変条件 |
| --- | --- | --- |
| 能力を宣言したクライアントから空配列で初期化する | フォルダーなしで開始し、追加通知から使える | I1, I3 |
| 一つの登録フォルダーに二つのプロジェクトがある | 文書ごとに担当が決まる | I1, I2 |
| 親と子のプロジェクトを登録し、子の中の文書を開く | 子だけが担当し、親の変更で子の diagnostics が変わらない | I1, I2 |
| 二つの登録から同じルートに到達し、一方を外す | 状態を共有し、残った登録から使い続けられる | I1, I3 |
| A と B の同名原稿を未保存のまま編集し、A を外す | A の diagnostics が消え、B の編集と補完が続く | I2, I3, I4 |
| ルート指定だけを送る既存クライアント | 従来の一ルートに接続する | I5 |

## 受けいれ条件

- A1: 一つの `golem lsp` プロセスが同じ相対パスの二つの原稿に応答し、補完候補、定義先の URI、diagnostics が混ざらない。
- A2: A のフォルダーを外した後、同じプロセスで B の補完、定義、diagnostics が使え、A の diagnostics が再配信されない。
- A3: 一ルートの初期化を使う既存のクライアントで、補完、定義、diagnostics の結果が維持される。

## テスト設計

一つのテストで `golem lsp` の実プロセスを一回起動する。
同名の `chapters/01.gm` と `style.toml` を持つ A と B を使い、両方の文書を開く。
各プロジェクトだけにある補完候補、同じ相対パスを持つ別々の定義、片方だけのエラーを用意する。
応答の URI と diagnostics を比較し、A への未保存編集が B の補完、定義、diagnostics に影響しないことを確かめる（A1）。

その接続で `workspace/didChangeWorkspaceFolders` を送り、A の解除後も B に編集を続ける。
A に対する空の diagnostics と、B の新しいバージョンに対する diagnostics を検査する。
その後 A を追加し直し、同じプロセスで両方に応答することを確かめる（A2）。
単体テストでは、担当変更の途中に旧世代の評価が完了する順序を再現する。
別の実プロセスで従来の一ルートの初期化と応答を確認する（A3）。
テスト名に `root ADR 0595` と不変条件または受けいれ条件の番号を付ける。

## トレードオフ

プロセスの起動とプロセス単位のメモリは共有する。
編集中の各プロジェクトの評価結果とキャッシュは個別に必要になる。
最初の文書を開く時点までプロジェクト評価を遅らせることで、親フォルダーを登録した直後に使わないプロジェクトまで読むことを避けられる。

## 参考文献

- [LSP のワークスペースフォルダー](https://microsoft.github.io/language-server-protocol/specifications/lsp/3.17/specification/#workspace_workspaceFolders)
- [LSP のフォルダー変更通知](https://microsoft.github.io/language-server-protocol/specifications/lsp/3.17/specification/#workspace_didChangeWorkspaceFolders)
- [LSP のスコープ付き設定](https://microsoft.github.io/language-server-protocol/specifications/lsp/3.17/specification/#workspace_configuration)
- [root ADR 0399](0399-plan-moves-across-project-boundaries.md)
