# ADR 0567: 組み込みのキーワード引数に対する既存の diagnostic のコードを維持する

Status: accepted-pending

## 文脈

[root ADR 0545](0545-reject-unknown-built-in-keyword-arguments.md) は、組み込みコマンドのシグネチャにないキーワードに G02339 を出すと決めた。
既存のコマンドには、同じ原因を固有のコードで報告し、修正方法を案内するものがある。
例えば、`@manifest title=x` に出る G02050 は、上書きできる設定を示す。
既存の diagnostic のコードを使う条件を明らかにし、これまで報告されなかったキーワードも検査する。

## 調査した事項

`@manifest` は、設定の読み取りで上書きできないキーを G02050 にする。
未知のキーと、マニフェストにはあるが上書きできないキーのどちらにも、この diagnostic が出る。
`@hyphenation-exceptions` にはキーワードを使えないため、キーワードの出現に G02153 が出る。
正規表現を宣言する `@style-def regex` では、未知のキーに G03006 が出る。
[root ADR 0014](0014-in-file-settings.md)、[root ADR 0272](0272-discretionary-hyphens-hyphenation-exceptions-and-no-break.md)、[root ADR 0015](0015-regex-styles.md)

`@style` で段落スタイルに指定できないキーには G02288 が出る。
`@path` 用の `@style` でキーワードを使った場合は G02328 が出る。
`@path` は、キーワード引数の `d`、`unit`、`x-from` を取る。
これら以外の引数には、引数ごとに G02324 が出る。
`[cite]` のロケータとして扱えない未知のキーには G02297 が出る。
[root ADR 0467](0467-override-paragraph-style-keys-with-style-arguments.md)、[root ADR 0525](0525-shapes-paths-and-line-styles-in-the-layout-ir.md)、[G02297](../diagnostics.md#g02297)

`@table` と `@listing` の旧記法 `src=` は、現在も位置引数に移す方法を案内する diagnostic の対象である。
使い方によってコードは異なり、位置引数を併記したときと `src=` だけのときも区別する。
[root ADR 0341](0341-revise-retire-listing-src.md)、[root ADR 0343](0343-revise-retire-table-src.md)

従来の `golem check --format json` で、`[strong typo=1: 本文]` の `typo` に対する diagnostic は出なかった。
同じキーを二度書くと、二つ目の指定で G02077 が出た。
`@toc typo=1 depth=7` では `depth` の値に対する G02025 が出た。
`@manifest title=x title=x` には G02077 だけが出た。
`@style` を当てない `@path` に `d`、`unit`、`x-from` を指定すると G02322 が出た。
この `@path` に `typo=1` を足すと、G02324 も出た。

## 実装すること

[root ADR 0545](0545-reject-unknown-built-in-keyword-arguments.md) の G02339 は、組み込みに解決した呼び出しで、シグネチャにないキーの指定を従来の diagnostic が扱わない場合に出す。
呼び出しの解決には、インラインかブロックか、ブロックの対象、名前を並べた取り込みとプラグインの上書きを考慮する。
Emet またはプラグインに解決した呼び出しは、解決先が定めた規則で引数を検査する。

キーを指定できないこと自体を従来の diagnostic が扱う場合は、そのコード、報告する単位、範囲、報告後の動作を引き継ぐ。
例えば、解決した `@style` の対象に応じて G02288 または G02328 を使う。
呼び出しに型や位置引数の誤りがある場合も、どの diagnostic がキーの指定を扱うかはそのキーごとに判定する。
別の原因の diagnostic が出ることを理由に、G02339 の対象からキーを外さない。

従来の diagnostic が扱うことを仕様と回帰テストで確かめた書き方に限って、その diagnostic を優先する。
下表は維持する diagnostic の例を示す。
組み込みコマンドの名前だけで一括して検査対象から外すと、同じコマンドで従来報告されなかったキーを検出できない。
`@path` の G02324 や `@listing` の G02069 が位置引数や既知の値の誤りに出る場合も、従来の条件で報告する。

| 書き方 | 維持する diagnostic |
| --- | --- |
| `@manifest title=x`、`@manifest paragraph-separater=line` | G02050 |
| `@style-def regex` に未知のキー | G03006 |
| `@hyphenation-exceptions` にキーワード | G02153 |
| `@style body based-on=caption` など、段落スタイルに指定できないキー | G02288 |
| `@path` 用の `@style` にキーワード | G02328 |
| `@path` に `d`、`unit`、`x-from` 以外のキー | G02324 |
| `[cite key pages=1]` | G02297 |
| `[kern 0 typo=1]` | G02339 |
| `@listing` のコードブロック用オプションに未知のキー | G02069 |
| `@table src=table.csv`、`@table table.csv src=another.tsv` | 順に G02252、G02130 |
| `@listing src=code.hs`、`@listing code.hs src=another.hs` | 順に G02250、G02253 |

G02339 の対象になる明示のキーは、展開を評価する前にキーの範囲で報告する。
展開で得たキーは、展開一つにつき、その展開が持つ対象のキーごとに展開元の範囲で報告する。
いずれも各出現の G02339 は一つとし、G02077 を重ねない。
既知のキーおよび専用の diagnostic が扱う書き方の重複は、既存の規則を適用する。
例えば、`@manifest title=x title=x` と `@style-def` の同じキーの繰り返しには、現行どおり G02077 が出る。
廃止済みの `src=` に対する移行案内と、同じ `src=` を繰り返したときの diagnostic も維持する。

## 実装しないこと

diagnostic のコードの付け直し、廃止記法の再導入、解決先の優先順の変更は扱わない。

## 不変条件

- I1: 従来の diagnostic がキーを指定できないことを扱う場合は、その diagnostic が従来の単位と範囲で出る。同じ原因の G02339 は出ない。
- I2: ほかの未知のキーには、その出現ごとに G02339 が一つ出る。同じキーの出現に G02077 は出ない。
- I3: 値、位置引数、スロット、本体の独立した誤りの diagnostic は、従来の規則で出る。G02339 の対象になる明示のキーは、展開の失敗で失われない。
- I4: Emet またはプラグインに解決した呼び出しには、組み込みの G02339 は出ない。
- I5: 廃止記法の移行 diagnostic とその重複の diagnostic は、従来のコードと範囲で出る。

| 入力 | 期待 | 不変条件 |
| --- | --- | --- |
| `@manifest paragraph-separater=line` | G02050 だけが 1 件 | I1 |
| `@manifest title=x title=x` | 二つ目の引数の範囲に G02077 だけが 1 件 | I1 |
| 段落とパスにそれぞれ `@style body typo=1` を付ける | 順に G02288 と G02328。G02339 は 0 件 | I1 |
| `@style` を当てない `@path d="M 0 0 L 1 1" unit=mm x-from=left` | G02322 だけが 1 件 | I1、I3 |
| 上の `@path` に `typo=1` を足す | G02322 と G02324 が各 1 件。G02339 は 0 件 | I1、I3 |
| `[cite key pages=1]` | G02297 が 1 件。G02339 は 0 件 | I1 |
| `[kern 0 typo=1]` | 従来のメッセージの G02339 がキーの範囲に 1 件 | I2 |
| `[strong typo=1 typo=2: 本文]` | G02339 がキーの範囲に 2 件。G02077 は 0 件 | I2 |
| `@toc typo=1 depth=7` | G02339 と G02025 が各 1 件 | I2、I3 |
| 明示の未知のキー、失敗する展開、別の未知のキーを含む成功する展開がある | G02339 が明示のキーと成功する展開の範囲に各 1 件。失敗する展開の diagnostic も出る | I2、I3 |
| Emet とプラグインが、それぞれ上書きした組み込み名の同じキーを受け取る | G02339 は 0 件。解決先の引数の規則を使う | I4 |
| `@table src=table.csv`、`@listing code.hs src=another.hs`、`@listing src=a.hs src=b.hs` | 順に G02252、G02253、G02077。G02339 は 0 件 | I5 |

## 受けいれ条件

なし。
diagnostic のコード、件数、範囲は自動テストで確かめる。

## テスト設計

テスト名を `root ADR 0567` で始め、不変条件の表に示した入力を評価器の自動テストで確かめる。
既存の diagnostic を対象にするテストは、変更前に成功することを確かめる。
G02339 を新たに出すテストは、変更前に失敗させる。

CLI と LSP のテストには、既存の diagnostic が出る入力と、新たに G02339 が出る入力を一つの原稿に入れる。
両方の入口で同じコードと範囲が返り、一つの誤りが重複して報告されないことを照合する。

## トレードオフ

利用者は既存のコードと修正案内を使い続けられる。
実装は、実際に解決した引数の契約と従来の diagnostic を照合する必要がある。
G02339 に統一するとコードの種類は減るが、専用の diagnostic を定めた ADR と既存のテストを更新する必要があり、利用者は従来のコードで同じ問題を調べられなくなる。

## 参考文献

- [root ADR 0545](0545-reject-unknown-built-in-keyword-arguments.md)
- [root ADR 0515](0515-command-signature-table-and-static-arity-checks.md)
- [root ADR 0132](0132-setting-command-codes-by-cause.md)
- [root ADR 0471](0471-override-built-in-commands-except-mechanisms-and-frames.md)

採択時に、この ADR による変更を [root ADR 0545](0545-reject-unknown-built-in-keyword-arguments.md) のステータスに記録する。
