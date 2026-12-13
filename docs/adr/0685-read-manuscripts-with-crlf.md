# ADR 0685: CRLF の原稿を読み、元のバイト位置を保つ

Status: accepted-pending

## 文脈

[root ADR 0663](0663-layout-source-map.md) の配置対応表は、CRLF を一つの改行として扱い、変換前の原稿のバイト位置を返す。
現行の読み込み規則では CRLF のある原稿が構文解析に進まないため、その原稿を組んで対応表を出せない。
[root ADR 0668](0668-native-windows-ci.md) でも、同じ CRLF 入力を Windows と Linux で組んだ結果を照合する。

## 調査した事項

[golem-parser ADR 0002](../golem-parser/adr/0002-parser-on-peg-hs.md) と [golem-parser ADR 0009](../golem-parser/adr/0009-syntax-diagnostic-codes.md) は、原稿の CRLF を拒む。
[原稿の読み込み処理](../../modules/golem-parser/src/Golem/Parser/Read.hs) は、BOM、不正な UTF-8、CR の順に検査し、最初の CR で G01003 を返す。
[構文解析](../../modules/golem-parser/src/Golem/Parser.hs) は読み込みの後に進む。
`golem fmt` は CRLF を LF に書き換えられるため、整形した後の原稿では、CRLF があったファイルのバイト位置をそのまま使えない。

`golem 0.1.0-rc4` の `golem new DIR --no-fonts` で fixture を作り、指定されたフォントを置いた。
`chapters/01.gm` に `printf '絵😀\n二行目\n'` の出力を書き、`golem check --format json` を実行すると、終了コードは 0 で diagnostic は `[]` だった。
一つ目の改行を CRLF にした場合も単独の CR にした場合も、終了コードは 1 で、G01003 がバイト区間 `[7,8)` を示した。

## 実装すること

`.gm` の章、取り込んだ原稿、エディタの原稿バッファは、LF と CRLF を行末として受け付ける。
一つの原稿に両方があっても、読み込みと組版は行末ごとに同じ規則を適用する。
既存のコマンドと LSP が共通の読み込み規則を使い、`--source-map` の有無で原稿の受理や組版結果が変わらないようにする。
単独の CR と先頭の BOM および不正な UTF-8 は、従来の優先順で diagnostic する。
G01003 の範囲は最初の単独の CR の一バイトとし、`golem fmt` の修正案を残す。

### アルゴリズム

復号した原稿で、CR の直後に LF があれば二文字を一つの改行として読む。
CST の改行トークンは読んだ LF または CRLF を持ち、CST を元に戻すと復号直後の原稿になる。
改行を含むトークンから AST の値を作るときは、値の CRLF を LF として扱う。
文法上の改行の判定や段落、コメント、コードの行分割も同じ規則を使う。

構文と評価が付ける範囲は、CRLF の二バイトを含めて元の UTF-8 で数える。
配置対応表と `anchor-v1` は同じ範囲を使い、入力の SHA-256 はそのままのバイトから求める。
行と UTF-16 列では CRLF で一行進み、直後を次行の列 0 とする。
本文の開始位置は表示文字の先頭から求めるため、改行の途中を指さない。

`golem fmt` は引き続き行末を LF にそろえる。
採択時には [golem-parser ADR 0002](../golem-parser/adr/0002-parser-on-peg-hs.md) と [golem-parser ADR 0009](../golem-parser/adr/0009-syntax-diagnostic-codes.md) のうち、原稿の CRLF を拒む箇所を置き換える。
仕様書、README、原稿の記法、G01003 の説明と CLI および LSP のテストを合わせて更新する。

## 実装しないこと

対象は `.gm` の原稿に限る。
TOML、Emet ソース、CSV と TSV、外部の掲載用ファイルはそれぞれの読み込み規則に従う。
単独の CR は改行として受理しない。

## 不変条件

- I1: LF を CRLF に置き換えた原稿から、原文位置を除けば同じ AST の値と組版結果を得る。
- I2: CST の再構成は元の UTF-8 と一致し、diagnostic、配置対応表、アンカーのバイト範囲は元の UTF-8 を指す。
- I3: CRLF を含む原稿の G01003 は、最初の単独の CR の一バイトを指す。

| 入力 | 期待 | 不変条件 |
| --- | --- | --- |
| `絵😀\r\n二行目\n` | 二行目の先頭はバイト 9、行 1、列 0 | I1, I2 |
| `あ\r\n\r\n` | 段落の後の空行を扱い、CST の再構成で二つの CRLF を保つ | I1, I2 |
| `あ\r\nい\rう` | G01003 のバイト区間は `[8,9)` | I3 |

## 受けいれ条件

- A1: CRLF と LF の混じる章と取り込んだ原稿を `golem check` と `golem build --source-map` で読める。配置対応表の開始位置と `anchor-v1` の逆引きから、CRLF の後の最初の本文文字を原稿の UTF-8 で取り出せる。
- A2: 同じ原稿の CRLF と LF の版で、改行に続く構文エラーの LSP の範囲は等しく、JSON diagnostic のバイト位置には元の改行の長さが反映される。

## テスト設計

`root_adr0685_i1_newlines` は同じ原稿の LF、CRLF、混在を解析して、位置を除いた AST、縦組みと横組みの最終配置を照合する。
段落、強制改行、複数行のコメントとコードを含める。
`root_adr0685_i2_cst` は CST から同じバイト列を再構成できることと、UTF-8 の多バイト文字を含むアンカー範囲を検査する。

`root_adr0685_i3_bare_cr` は先行する CRLF、末尾の単独の CR、BOM、不正な UTF-8 を組み合わせて diagnostic を確かめる。
原稿以外の読み込みと `golem fmt` の LF 出力は既存のテストで確かめる。

`root_adr0685_a1_project` は章と取り込み先から二段以上にわたる PDF を組み、JSON に記録した位置を実際に原稿から切り出す。
同じ原稿について `--source-map` の有無で PDF と `pages.json` のバイト列を比較する。
`root_adr0685_a2_diagnostics` は CRLF の後に同じエラーを置き、ディスクのファイルと LSP のバッファの範囲を比較する。

## トレードオフ

原稿の読み込み側で CRLF を受理すれば、チェックアウト後の改行を書き換えずに配置対応表と原稿を照合できる。
CST、意味上の値、diagnostic で改行をそれぞれどう扱うかをテストする必要がある。
`golem fmt` で先に LF にそろえる方法では、整形前の原稿のバイト区間を復元するために別の対応表が要る。

## 参考文献

- [原稿の記法](../markup.md)
- [golem-parser ADR 0002](../golem-parser/adr/0002-parser-on-peg-hs.md)
- [golem-parser ADR 0009](../golem-parser/adr/0009-syntax-diagnostic-codes.md)
