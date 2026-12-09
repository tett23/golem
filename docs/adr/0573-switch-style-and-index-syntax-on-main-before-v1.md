# ADR 0573: 表のスタイルと索引の記法を実装のマージ時に切り替える

Status: superseded [{"part":"golem fmt による @table-style の書き換えと I2 と境界の表の行、索引の旧記法を古いバイナリで移す手順","by":["docs/adr/0657-migrate-notation-with-named-rules.md"],"kind":"replace"}]

## 文脈

[root ADR 0542](0542-unify-block-styles-by-target-kind.md) の表のスタイルの統合と、[root ADR 0544](0544-retire-index-slash-migration-diagnostics-at-v1.md) の索引の移行用 diagnostic の廃止は、どちらも v1.0.0 の切り替えとして採択した。
二つの変更をリリース作業から先に `main` に入れれば、公開前に通常のビルドと CI で、仕様を組み合わせた出力を確かめられる。

## 調査した事項

main の [1e2edfcf](https://github.com/tett23/golem/commit/1e2edfcf6e530b951bf48ed2affcdc22e8c0f252) で、次のことを確かめた。

- [root ADR 0542](0542-unify-block-styles-by-target-kind.md) は、組み込みの `@style` が、後続の対象に対応するスタイル表を引くとした。`@table-style` は v1.0.0 で組み込みから外すとした。
- [root ADR 0262](0262-table-numbers-captions-column-widths-and-cell-styles.md) の「表の属性」は、従来の `@style 段落スタイル` を表のセルの段落スタイルとして扱う。
- [root ADR 0544](0544-retire-index-slash-migration-diagnostics-at-v1.md) は、v1.0.0 のリリースの変更で G02315 と G02316 を外すとした。
- `VERSION` は `0.1.0-rc4` であり、リリース時のバージョン更新とタグの手順がある。 [VERSION](../../VERSION) [タグとリリース](../../CONTRIBUTING.md#タグとリリース)

## 実装すること

### 切り替えの境界

二つの変更は、それぞれの実装 PR が `main` に入った時点から当てる。
`main` とその派生ブランチから組んだ開発用バイナリは、実装を含めば新しい規則を使う。
切り替えは `VERSION` の比較で分岐させず、実装の入ったコミットで決まる。
マージのために `VERSION` を変えたり、タグを付けたりする手順は設けない。
配布物への初回の取り込みは、予定どおり v1.0.0 とする。

### 表のスタイルの移行

[root ADR 0542](0542-unify-block-styles-by-target-kind.md) の実装で `@table-style` を組み込みから外し、表を対象にした組み込みの `@style` で表のスタイルを引く。
この時点で、旧 `@style 段落スタイル` をセルに当てる [root ADR 0262](0262-table-numbers-captions-column-widths-and-cell-styles.md) の規則も切り替わる。
表を対象に書いた名前が段落スタイルにだけある場合は、段落スタイルへ解決せず、表のスタイルの検査を使う。
セルの段落スタイルには既定の `table` を使う。

移行用の `golem fmt` は、旧 `@table-style` の自動変換を [root ADR 0542](0542-unify-block-styles-by-target-kind.md) の範囲で行う。
表のセルに段落スタイルを当てる用途や、旧指定と新指定が重なる用途は、原稿の書き手が一箇所ずつ確かめる手順を案内する。
同じ名前を持つ表スタイルへの置き換えは、セルの組み方を保つ変換にはならない。

### 索引の移行

[root ADR 0544](0544-retire-index-slash-migration-diagnostics-at-v1.md) の実装が入った時点で G02315 と G02316 を外す。
このコミット以降の `golem fmt` は、索引の裸の `/` を、旧記法の段として書き換えない。
旧記法で段を作っていた原稿は、その実装を含まないバイナリの `golem fmt` で、先に名前付きの段へ移す。
配布済みの旧バイナリから v1.0.0 に移る場合も、この順で行う。

各実装 PR は、切り替えた記法と移行の手順を、仕様書と README とマニュアルに書く。
ロードマップの対応する項目は、それぞれの実装が入ったときに消す。
採択時は、root [ADR 0542](0542-unify-block-styles-by-target-kind.md) と root [ADR 0544](0544-retire-index-slash-migration-diagnostics-at-v1.md) の切り替え時期、root [ADR 0262](0262-table-numbers-captions-column-widths-and-cell-styles.md) の「表の属性」の `@style` の規則に、この ADR への部分修正を記録する。

## 実装しないこと

二つの記法をバージョンや設定で切り替える実行時の互換モード。
表のセルごとに新しい段落スタイル指定を導入すること。
索引以外のスラッシュの意味を変えること。

## 不変条件

- I1: それぞれの実装が入った開発用ビルドは、`VERSION` が v1.0.0 より前でも、その実装の新しい規則を使う。
- I2: 表の `@style` は表のスタイルだけを解決し、表の前の旧 `@table-style` が安全に変換できるときは、変換前後で表のスタイルを保つ。
- I3: 索引の切り替え後は裸の `/` と `\/` が同じ字になり、その字を理由に段を増やさない。

| 入力 | 期待 | 不変条件 |
| --- | --- | --- |
| 表の実装を含み、`VERSION` が `0.1.0-rc4` のビルドで表の前に `@style` を書く | 表のスタイルを引く | I1, I2 |
| 表の前の `@style` に段落スタイルにしかない名前を書く | 表のスタイルに対するエラーになり、セルに段落スタイルを当てない | I2 |
| 安全に変換できる表の旧 `@table-style` | `golem fmt` で変換した後も同じ表のスタイルで組む | I2 |
| 索引の実装を含み、`VERSION` が `0.1.0-rc4` のビルドで `a/b` と `a\/b` を索引に書く | G02315 と G02316 を出さず、同じ語として扱う | I1, I3 |

## 受けいれ条件

なし。
切り替えは通常のビルドの自動テストで確かめる。

## テスト設計

二つの実装 PR では、`VERSION` を上げずに、それぞれの切り替え後の評価と整形のテストを実行する。
表の旧セル指定のテストでは、表の前で同じ名前を段落スタイルとして使っていた入力に、新しい表の名前の検査が当たることを確かめる。
索引の旧記法の移行は、切り替え前の `golem fmt` で直した原稿を切り替え後に組み、名前付きの段が維持されることを確かめる。

## トレードオフ

リリース時にまとめて切り替える方式では、公開前の `main` で二つの変更を適用した組版を使う期間が取れない。
実装のマージで切り替える方式では、同じバージョン表示の開発用ビルドでも、実装コミットの前後で振る舞いが違う。
開発中の再現手順では、バージョン表示に加えてビルド元のコミットを示す。

## 参考文献

- [root ADR 0174](0174-compatibility-promises-for-1-0.md)
- [root ADR 0262](0262-table-numbers-captions-column-widths-and-cell-styles.md)
- [root ADR 0542](0542-unify-block-styles-by-target-kind.md)
- [root ADR 0544](0544-retire-index-slash-migration-diagnostics-at-v1.md)
