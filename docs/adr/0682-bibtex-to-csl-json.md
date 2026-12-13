# ADR 0682: BibTeX の書誌を CSL-JSON に変換する

Status: accepted-pending

## 文脈

論文を移す著者が既存の引用キーを保ち、書誌だけを先に変換して確認できるようにする。

## 調査した事項

[現行仕様](../specifications.md) は manifest.toml の bibliography で CSL-JSON を指定し、本文から cite でキーを参照する。
[root ADR 0385](0385-bibliography-and-citation-styles.md) は BibTeX のスタイルプログラムの実行を対象外とする。
Patashnik は複数の名前を波括弧の外で空白に囲まれた and で区切ると説明している。

## 実装すること

### アルゴリズム（書誌の取り込み）

`golem import bibtex` は UTF-8 の .bib 一件を peg-hs で生成したパーサーで読み、各項目とフィールドの元のバイト範囲を保持する。
項目は `@種別{キー, フィールド=値, ...}` とし、末尾のコンマを許す。
種別とフィールド名は ASCII の大文字小文字を同一視し、空白と区切り記号を含まない空でないキーの綴りと項目の出現順は保つ。
値は十進数字、入れ子を許す波括弧列、または波括弧の外で閉じる二重引用符列とする。
`@comment{...}` は読み飛ばし、`@string`、`@preamble`、裸のマクロ、連結、crossref と未知の種別は位置付きエラーにする。

| BibTeX の項目またはフィールド | CSL-JSON の格納先 |
| --- | --- |
| article、book、incollection、inproceedings | 順に article-journal、book、chapter、paper-conference を type に設定 |
| phdthesis、mastersthesis | type を thesis、genre を元の種別に設定 |
| techreport、misc | 順に report、document を type に設定 |
| キー、title、volume、publisher | id、title、volume、publisher |
| journal または booktitle、number、pages | container-title、issue、page |
| school または institution、address | publisher、publisher-place |
| doi、url、isbn、issn | DOI、URL、ISBN、ISSN |
| year | 1〜9999 の十進年を issued.date-parts の二重配列に格納 |
| author、editor | 入力順の名前の配列 |

名前は値の外側の区切りを外してから and で分ける。
全体をさらに波括弧で囲んだ団体は literal とし、`姓, 名` は family と given に分ける。
コンマがなく空白区切りで二語のときは名、姓の順で読み、それ以外の曖昧な形は literal に保って警告する。
名前の分割後に保護用の波括弧を外し、文字の大小を変えない。
TeX の制御綴りは原文のまま文字列に残して警告する。
値がないフィールドと同じフィールド名の再出現は拒否する。
未対応フィールドは名前と位置を警告して省き、変換先が重なるフィールド、重複キー、空の名前、不正な年と構文エラーは拒否する。

変換結果を [root ADR 0089](0089-csl-json-decoding-in-golem-doc.md) の読込処理に通し、[root ADR 0159](0159-unwritable-characters-in-csl-json.md) の禁止文字も検査する。
読み戻した ID の列が入力と異なる場合は欠落として拒否する。
全件が通った場合だけ、オブジェクトのキーを UTF-8 バイト順にし、余分な空白を入れず UTF-8 と末尾の LF 一つで保存する。
文字列は引用符と逆斜線を逆斜線でエスケープし、制御文字は小文字の四桁の Unicode エスケープにする。
警告だけなら終了 0、変換失敗は終了 1 とし、diagnostic を入力位置順で標準エラー出力に書く。
既存の出力先と入力自身への書き込みは拒否する。

## 実装しないこと

.bst の実行、BibLaTeX の全構文、外部への DOI 照会、本文とマニフェストの書き換えは扱わない。

## 型とデータ構造

```text
Span = {startByte: Nat, endByteExclusive: Nat}
Field = {name: Text, raw: Text, span: Span}
Entry = {kind: Text, key: Text, fields: List<Field>, span: Span}
Result = Success(List<JsonObject>, List<Warning>) | Failure(NonEmpty<Diagnostic>)
```

## CLI の呼び出しとヘルプ

```sh
golem import bibtex paper.bib --output refs.json
golem import bibtex --help
```

```text
使い方: golem import bibtex INPUT --output OUTPUT
  INPUT            UTF-8 の BibTeX ファイル
  --output OUTPUT  新規の CSL-JSON ファイル
```

`@book{a,title={A},year=2026}` の出力は次の一行となる。

```json
[{"id":"a","issued":{"date-parts":[[2026]]},"title":"A","type":"book"}]
```

## 不変条件

- I1: 成功した出力から読み戻した ID の列は入力キーの列に等しい。
- I2: 失敗時に入力と既存の出力は変わらず、新しい出力も残らない。
- I3: 同じ有効な入力に対する出力バイト列は OS によらず一致する。

| 入力 | 期待 | 不変条件 |
| --- | --- | --- |
| 空 | 空配列と LF | I1, I3 |
| 著者が `{A and B} and Doe, J` | 団体一件と個人一件 | I1 |
| 二件目が同じキー | 二件目でエラー | I2 |
| year が 10000 | エラー | I2 |

## 受けいれ条件

- A1: 変換した書誌を指定して `[cite a]` を含む原稿を組み、対応する題名と年を文献一覧で確認できる。

## テスト設計

`root_adr0682_i1_fields` は全種別、複数著者、団体名、日本語、未知のフィールドと空入力を往復させる。
`root_adr0682_i2_atomic` は重複、閉じ忘れ、禁止文字、年の境界、既存の出力先と未対応構文で出力先を調べる。
`root_adr0682_i3_bytes` は Linux と Windows でエスケープを含む同じ例を固定バイト列と比較する。
`root_adr0682_a1_cite` は変換先をマニフェストで指定し、引用と文献一覧の IR を照合する。

## トレードオフ

単純な書誌を独立して移せる一方、マクロを共有する書誌は変換前に展開する手間が残る。

## 参考文献

- Oren Patashnik, [BIBTeXing](https://tug.ctan.org/biblio/bibtex/base/btxdoc.pdf), 1988, pp. 15–16.
- Citation Style Language, [CSL 1.0.2 Specification](https://docs.citationstyles.org/en/stable/specification.html), Appendix III, Appendix IV.
