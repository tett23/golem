# Emet プログラミング入門

『Emet プログラミング入門』は、関数型言語 Emet（tett23/emet）の入門書の見本である。
インストールと自前のビルド、値と型、関数、データ型、型クラス、エフェクト、型推論と型システムの背景、標準ライブラリ、テスト、Golem の関数とプラグイン、panini-lint のプラグイン、mimoid によるコンパイルを、16 章と付録で扱う。
判型は 182 × 232 mm（B5 変形）の横組みで、まえがき（ノンブルは小文字のローマ数字）、目次、部と章の扉、コラム、演習問題と解答、参考文献、索引、奥付を持つ。

## 体裁

章の扉と部の扉の図は、[functions/door.emet](functions/door.emet) の Emet の関数が、章や部の番号を種にして描く。
小口には部ごとに位置の違う爪（色の帯）を、マスターページのパスで置く。
コラムは藍の帯の見出しと淡い地の囲み、演習問題は行頭側の青緑の太い罫、章のまとめは角の丸い淡い地の囲みで示す。

カバーと表紙は、別の見本の本として組む。

| ディレクトリ | 中身 |
| --- | --- |
| [cover/jacket](cover/jacket) | カバー。袖 80 mm、表4、背、表1、袖 80 mm を一枚に並べ、[cover/jacket/functions/art.emet](cover/jacket/functions/art.emet) の図を全面に置く |
| [cover/case](cover/case) | 表紙。表4、背、表1 を一枚に並べ、[cover/case/functions/emblem.emet](cover/case/functions/emblem.emet) の λ の紋章を置く |

背幅は、本文のページ数と紙の厚さから求めた値を `style.toml` に書いている。
本文のページ数が変わったら、カバーと表紙の判型と背の位置も合わせて直す。

## 組み方

```sh
sh samples/emet-book/prepare-fonts.sh
cd samples/emet-book && golem build --target pdf
cd cover/jacket && golem build --target pdf
cd ../case && golem build --target pdf
```

`prepare-fonts.sh` は、マニュアルと同じ 6 書体を `scripts/manual/fetch-fonts.sh` で取得し、この本だけが使う Source Sans 3 Regular を同じタグから取得して、どれも SHA-256 を照合する。
カバーと表紙の `fonts/` には、本の `fonts/` の中身を写す。

## コードの例の確かめ方

本文に載せた Emet のコードと、その実行の結果として載せた出力は、すべて [examples](examples) の下のファイルで、原稿は `@listing` で取り込む。
例ごとに、`NAME.cmd`（そのディレクトリで動かす一行のコマンド）と `NAME.out`（標準出力と標準エラーをまとめた、期待する出力）を置く。

```sh
EMET=/path/to/emet GOLEM=/path/to/golem sh samples/emet-book/check-examples.sh
```

[check-examples.sh](check-examples.sh) は、すべての `NAME.cmd` を動かし、出力が `NAME.out` と一致しなければ差分を示して終了コード 1 で終わる。
例は、tett23/emet の main のコミット 692938f の処理系（peg-hs の libpeghs 6643a41 を使う）で確かめた。
Golem の例（`examples/ch13` など）は、Golem の 0.1.0-rc4 を名乗る 2026-12-10 のビルドで確かめた。
