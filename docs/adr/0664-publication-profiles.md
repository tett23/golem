# ADR 0664: 出版プロファイルから組版と検査の入力を一組に固定する

Status: superseded [{"part":"実装すること の アルゴリズム（選択と解決）のキーと、選んだファイルの読み方","by":["docs/adr/0848-build-editions-from-shared-sheets.md"],"kind":"supplement"},{"part":"実装すること の 固定した入力のファイル名と、照合するコマンド","by":["docs/adr/0848-build-editions-from-shared-sheets.md"],"kind":"supplement"},{"part":"型とデータ構造","by":["docs/adr/0848-build-editions-from-shared-sheets.md"],"kind":"supplement"},{"part":"CLI の呼び出しとヘルプ","by":["docs/adr/0848-build-editions-from-shared-sheets.md"],"kind":"supplement"}]

## 文脈

同じシリーズの判型を共通にしながら、個別の書籍で使うフォントや著者向けの校正設定を選びたい。

## 調査した事項

[仕様書](../specifications.md) は style.toml と preflight.toml を区別する。
`root ADR 0603`（ローカルの `13acde283`、`docs/adr/0603-move-sugar-syntax-into-emet-filters.md`）の糖衣構文は Emet フィルタで扱う。

## 実装すること

### アルゴリズム（選択と解決）

`--publication FILE` で版 1 の TOML を指定する。
未指定なら従来のプロジェクトをそのまま読む。
`label, series, book, role, author` に各一つまでの ID を指定し、同じファイルの `[profiles.<ID>]` に階層と資源を定義する。
ID は `[a-z][a-z0-9_-]*` に全体が一致するものに限る。
レーベル、シリーズ、書籍、役割、著者の順に読み、後の層に値があれば下表の単位で置き換える。
省略層は飛ばし、ID の重複、種類違い、未定義の参照は解決前に拒む。

| キー | 置き換える単位 |
| --- | --- |
| trim | 幅と高さの組 |
| style | style.toml 全体 |
| fonts | フォントの役割ごとの ktav レシピ、素材と生成済みフォント |
| preflight | preflight.toml 全体 |
| lint | panini-lint の設定一式 |
| extensions | Emet 関数、糖衣構文フィルタ、Wasm の順序付き一覧 |
| regex | 段落スタイル名ごとの規則列 |

プロジェクトの既存設定を初期値とする。
選択後の style に trim、fonts、regex の順に解決値を重ね、設定の型と相互参照を検査する。
配列の空指定は明示的な解除とする。

上位層の `locked` に列挙したキーは後の層で異なる指定を拒む。
ロックは解決済みの値にも適用し、style の置換による間接的な変更も検査する。

役割は執筆、編集、校閲、組版などの作業を表し、著者は原稿ごとの著者向け設定を表す。
一回の解決で役割と著者を各一つまで選び、同じ著者の本でも担当する作業を切り替えられるようにする。
役割を省いた場合は書籍から著者へ直接継承する。
選択から操作者の本人性や権限を推定せず、Git の作者や赤字の起票者を変更しない。

### 固定した入力

`publication.lock.json` に版、各層の名前と選んだ ID、各キーの出所、相対パスとファイルの SHA-256、[root ADR 0665](0665-suite-lock.md) の検査用ロックの SHA-256、ツールの版、ABI と拡張の実行順を記録する。
パスはプロジェクト内に限定し、内容と一覧を検証してから渡す。
JSON はキーの UTF-8 順、配列は意味のある順を保ち、日時と絶対パスを除く。
組版とプリフライトは同じ固定結果を読み、外部の校正には lint と原稿のハッシュを返す。
不一致は対象と差分を報告し、再固定を明示的に求める。

## 実装しないこと

組版中に ktav のカタログを更新せず、校正ツールを暗黙に実行しない。

## 型とデータ構造

階層の選択と、ファイルを解決した後の固定結果を分ける。

```text
Layer = label | series | book | role | author
Key = trim | style | fonts | preflight | lint | extensions | regex
Profile = {kind: Layer, locked: List<Key>, resources: Map<Key, Resource>}
Resource = File(path: Text) | Size(width: Length, height: Length)
         | ByRole(Map<Text, FontRecipe>) | Ordered(List<Extension>)
         | ByParagraph(Map<Text, List<RegexRule>>)
Publication = {version: 1, selection: Map<Layer, Text>, profiles: Map<Text, Profile>}
Lock = {version: 1, selection: Map<Layer, Text>, origins: Map<Key, List<Text>>,
        files: Map<Text, Hex64>, suiteSha256: Hex64, tools: Map<Text, Text>,
        abi: Map<Text, Nat>, extensions: List<Text>}
```

## CLI の呼び出しとヘルプ

次の例で実行し、最後の行でヘルプを表示する。

```sh
golem build --publication publication.toml
golem preflight --publication publication.toml
golem build --help
golem preflight --help
```

ヘルプの追加部分をコマンド別に示す。
`…` は既存のオプションを省略した箇所である。

```text
使い方: golem build … [--publication FILE]

  --publication FILE  出版プロファイルを指定し、固定した入力を照合する
  -h, --help  このヘルプを表示する
```

```text
使い方: golem preflight … [--publication FILE]

  --publication FILE  出版プロファイルを指定し、固定した入力を照合する
  -h, --help  このヘルプを表示する
```

## 不変条件

- I1: 同じ選択と素材ならライブラリの位置によらず固定結果がバイト一致する。
- I2: 未解決の参照、ロック違反、素材の不一致があれば組版を開始しない。

| 入力 | 期待 | 不変条件 |
| --- | --- | --- |
| `a` と `a.b` | 前者だけ有効 | I2 |
| 指定なし | 従来の入力 | I1 |
| シリーズなし | 書籍がレーベルを継承 | I1 |
| 校閲の lint と著者の lint | 固定がなければ著者を優先 | I1 |
| 書籍で固定した lint を役割で変更 | 拒否 | I2 |
| 著者が規則を空にする | 該当段落だけ解除 | I1 |
| 固定した判型を変更 | 拒否 | I2 |

## 受けいれ条件

- A1: 別の端末に複製しても同じ PDF、検査設定、校正設定を得る。

## テスト設計

`root_adr0664_a1_help` は上の実行例とヘルプを検査し、引数の不足と未知のオプションを拒むことを確かめる。

`root_adr0664_i1_resolve` は役割の省略を含む五層の組み合わせと空配列を比較する。
`root_adr0664_i2_lock` は素材の一バイトの差と style 経由の変更を試す。
`root_adr0664_a1_replay` は二つの作業場所で出力と設定のハッシュを比較する。

## トレードオフ

全体単位で設定を置き換えると継承の追跡は容易になるが、部分差分だけの style は指定できない。

## 参考文献

なし
