# ADR 0701: TikZ の原文を図版の意味論 IR に持つ

Status: superseded [{"part":"TikZ の原文を持つ場所","by":["docs/adr/0786-place-tikz-pictures-in-lines.md"],"kind":"supplement"}]

## 文脈

[root ADR 0642](0642-tikz-drawings.md) は、TikZ の囲みを図版として扱い、PDF と SVG を同じ図の IR から出すと定める。
図が配置されるまで原文と位置を保ち、TikZ の原文が画像ファイルのパスとして扱われないようにする必要がある。

## 調査した事項

`main` の `c292eb12d` では、意味論 IR の `Figure` の取得元を `figSource :: Text` に持つ。
CDDL の図版の取得元も文字列である。
driver はその値を画像ファイルのパスや既存のレイアウト描画の検索に使う。
既存のレイアウト描画には HTML と EPUB の出力で G08118 を出す。

## 実装すること

図版の取得元を、画像ファイルと TikZ の原文の直和型にする。
画像ファイルの取得元には既存の CBOR の文字列を使う。
TikZ の取得元には、囲みの中身と `options`、それぞれの原稿での位置を保持する。
図のラベル、代替テキスト、キャプション、幅、配置、番号は既存の図版の欄で扱う。
画像ファイルの読み込みとパスの検査は、取得元が画像ファイルの場合に行う。

原文の位置は原稿の UTF-8 バイト範囲で表す。
字下げを除く場合は、除いた後の各行を原稿の対応するバイト範囲と組にする。
構文解析が返す diagnostic は、この範囲を使って原稿上の位置に戻す。
囲みの文法と図のエラーの回復は [root ADR 0642](0642-tikz-drawings.md) に従う。

golem-typeset は採択済みの図の IR を使って、PDF 用のパスと文字、または SVG のバイト列を作る。
HTML と EPUB に使う SVG は、driver が生成した画像として渡す。
SVG の格納先には `images/golem-tikz/` の下で SVG の SHA-256 の小文字の 16 進表記に `.svg` を付けた名前を使う。
既存の資材の格納先を確定してから、図版の原稿順に SVG の格納先を決める。
同じ名前に異なる内容があるときは、空いている最小の正の整数を `-1` の形で拡張子の前に付ける。
同じバイト列を持つ TikZ の出力は、同じ SVG を使う。

## 型とデータ構造

CDDL の既存の `figure` の最初の欄を `figure-source` にする。
`span` は意味論 IR の既存の位置、`located-text` は文字列と原稿上の範囲を表す。
`body` の配列は原稿での順序を保つ。

```cddl
figure-source = tstr
              / [0, body: [* located-text], options: located-text / null]
located-text = [span, tstr]
```

Haskell、Emet、Rust SDK は同じ二つの取得元を持つ。
画像ファイルの取得元を含む既存の図版の CBOR のバイト列を維持する。
この変更の ABI の版は [root ADR 0052](0052-plugin-abi-version-bump-rule.md) に従う。

## 実装しないこと

図のパスと文字を持つ描画用の IR は [root ADR 0642](0642-tikz-drawings.md) に従い、組版で作る。
プラグインに渡す意味論 IR には図の原文を持つ。

## 不変条件

- I1: 画像ファイルを取得元とする既存の図版は、同じ設定で CBOR のバイト列と各出力の配置を保つ。
- I2: TikZ の取得元を意味論 IR の各境界で往復しても、その原文、位置と図版の属性が一致する。
- I3: TikZ の構文エラーは原稿を指し、ファイルの取得元を対象とする diagnostic を出さない。
- I4: 生成した SVG の格納先には当該 SVG のバイト列があり、同じ格納先を使う別の資材を上書きしない。

| 入力 | 期待 | 不変条件 |
| --- | --- | --- |
| 既存の JPEG を取得元とする図版 | CBOR と配置が一致する | I1 |
| ラベルと空でない `options` を持つ TikZ の囲み | 原文、位置、図版の属性を保つ | I2 |
| 字下げと日本語を含む行の未対応キー | キーを指す G08812 | I3 |
| 同じ SVG を出す二つの図と候補名を使う外部画像 | TikZ の二つの図が同じ SVG を使い、外部画像も保持する | I4 |

## 受けいれ条件

- A1: I1 から I4 のテストが通る。
- A2: キャプション付きの図を PDF、HTML、EPUB に出し、同じラベルで参照できること、代替テキストと図の形が一致することを確かめる。

## テスト設計

`root ADR 0701 I1, I2: preserve figure sources across IR boundaries` では、画像ファイルと TikZ の取得元を CDDL、Emet、Rust SDK で往復する。
`root ADR 0701 I3: locate a TikZ diagnostic in the manuscript` では、マルチバイトの文字に続くキーのバイト範囲と、後続の図も検査することを確かめる。
`root ADR 0701 I4: publish a generated SVG without replacing an asset` では、HTML と EPUB の資材一覧と SVG のバイト列を照合する。
A2 では、同じ原稿から三形式を生成し、キャプションの番号、参照先、代替テキストを確認する。

## トレードオフ

原文と位置を意味論 IR に持つ分、囲みの内容がプラグインへの入力に加わる。
代わりに、後の段階でもファイルの読み込みに頼らずに図を組み、原稿の位置でエラーを示せる。

## 参考文献

- [root ADR 0642](0642-tikz-drawings.md) の「記法」「図の IR」「HTML と EPUB」。
- [root ADR 0052](0052-plugin-abi-version-bump-rule.md) の ABI の版を決める規則。
- Golem の `c292eb12d` の [図版の意味論 IR](https://github.com/tett23/golem/blob/c292eb12d6bb1aeae3eeadc79fba0297ca1bd81f/modules/golem-doc/src/Golem/Doc/IR.hs) と [driver の図版処理](https://github.com/tett23/golem/blob/c292eb12d6bb1aeae3eeadc79fba0297ca1bd81f/modules/golem-driver/src/Golem/Driver.hs)。
