# ADR 0638: PDF のカラーの絵文字で U+FE0E の文字の表示を守り、ktav の合成フォントで確かめる

Status: accepted

## 文脈

Golem の印刷用 PDF と画面で読む PDF は、カラーの絵文字を描く。
CBDT と sbix のビットマップは [root ADR 0594](0594-draw-bitmap-emoji-in-pdf.md) で、COLR のバージョン 0 と 1 のペイントは [root ADR 0596](0596-draw-colr-glyphs-in-pdf.md) で描く。
縦組みの置き方とアウトライン化の扱いは、[root ADR 0598](0598-warn-and-preserve-non-outline-glyphs.md)、[root ADR 0600](0600-give-the-non-outline-glyph-warning-its-own-code.md)、[root ADR 0629](0629-place-colour-bitmap-glyphs-in-vertical-writing.md) が決めた。
HTML と EPUB の絵文字の扱いは、[root ADR 0621](0621-set-emoji-upright-in-vertical-html-and-epub.md) と [root ADR 0622](0622-give-emoji-boxes-the-class-of-an-ideograph.md) が決めた。

Aleph のエディターは、ktav でフォントを合成する。
ktav 1.0.0-rc7 の合成は、六つの文字種に加えて絵文字の文字種 `emoji` を受け付け、カラーグリフのテーブル（COLR と CPAL、CBDT と CBLC、sbix、SVG）を合成フォントに写す。
そのため、和文の CFF の輪郭とカラーの絵文字のテーブルを一つのフォントに持つ合成フォントができる。
Aleph は、この合成フォントを `[fonts.<役割>]` のフェイスや `unicode-fonts` のフェイスに当てて Golem で組み、PDF にカラーの絵文字を描くことを求めている。

この依頼を受けて今の振る舞いを確かめたところ、三つの問題が残っていた。
一つ目は、文字の表示を選ぶ U+FE0E（VS15）を含むクラスタを PDF でどう描くかを、仕様書が決めていないことである。
仕様書が決めているのは、`unicode-fonts` の `emoji` の条件がそのクラスタに一致しないことだけである。
二つ目は、同じ U+FE0E の字が、COLR のフォントではカラーで描かれ、CBDT のフォントでは警告とともに空白や代わりの字形になることである。
三つ目は、ktav の合成フォントを Golem で組めることを、確かめた記録が無いことである。
この ADR は、U+FE0E の字の描き方を決め、CBDT のフォントで字が消える誤りを直し、合成フォントの確かめ方を決める。

この ADR では、次の語を使う。

- **文字の表示を選んだクラスタ**：U+FE0E を含む拡張書記素クラスタ。仕様書が `emoji` の条件から明示して除くクラスタである。
- **カラーで描けるグリフ**：仕様書の「PDF のカラーグリフ」の節が、PDF でカラーで描くグリフ。COLR のバージョン 0 か 1 の読めるペイント、または CBDT か sbix の読める画像を持つグリフである。OpenType SVG のグリフは含まない。
- **文字の字形**：文字の表示を選んだクラスタで、シェイピングが基底の字に選んだグリフが、カラーで描けないグリフであるとき、そのグリフ。format 14 の（基底の字、U+FE0E）の記録があればそれが指すグリフ、無ければ基底の字の cmap のグリフが、シェイピングの選ぶグリフである。U+FE0E そのものが置き換わる、送りが 0 のグリフ（`space` など）は含まない。

## 調査した事項

### 今のコード

local main の 0d12baa67 のコードを読んだ。

- `unicode-fonts` の `emoji` の条件は、U+FE0E を含むクラスタに一致しない（[FontMatch.hs#L69-L71](https://github.com/tett23/golem/blob/0d12baa673d191648c85eaddaf97ce6d8089cf81/modules/golem-unicode/src/Golem/Unicode/FontMatch.hs#L69-L71)）。
- 役割のフォントでも `unicode-fonts` のフォントでも、シェイピングで選んだグリフがカラーで描ければ、そのクラスタをカラーで描く（[Draw.hs#L1198-L1221](https://github.com/tett23/golem/blob/0d12baa673d191648c85eaddaf97ce6d8089cf81/modules/golem-typeset/src/Golem/Typeset/Draw.hs#L1198-L1221)）。
クラスタが U+FE0E を含むかは見ない。
- 同じクラスタのカラーで描けないグリフは輪郭で描き、その輪郭を読めなければ、クラスタ全体を通常の文字として描いて G08129 を出す（[Draw.hs#L1212-L1216](https://github.com/tett23/golem/blob/0d12baa673d191648c85eaddaf97ce6d8089cf81/modules/golem-typeset/src/Golem/Typeset/Draw.hs#L1212-L1216)）。
- グリフの輪郭は sofel の `sofel_outline_load` で読み、失敗すれば読めない輪郭とする（[golem_font.c#L380-L427](https://github.com/tett23/golem/blob/0d12baa673d191648c85eaddaf97ce6d8089cf81/modules/golem-font/cbits/golem/golem_font.c#L380-L427)、[Font.hs#L480](https://github.com/tett23/golem/blob/0d12baa673d191648c85eaddaf97ce6d8089cf81/modules/golem-font/src/Golem/Font.hs#L480)）。
ただし、ビットマップを持つグリフは、輪郭を読めないか空なら、ビットマップのグリフとして返す（[golem_font.c#L416-L419](https://github.com/tett23/golem/blob/0d12baa673d191648c85eaddaf97ce6d8089cf81/modules/golem-font/cbits/golem/golem_font.c#L416-L419)）。
- フォントがカラーのグリフを持つかは、sofel の `sofel_color_formats` で COLR、CBDT、sbix のテーブルから決める（[golem_font.c#L855-L859](https://github.com/tett23/golem/blob/0d12baa673d191648c85eaddaf97ce6d8089cf81/modules/golem-font/cbits/golem/golem_font.c#L855-L859)）。
輪郭の形式（glyf か CFF か）は見ず、sfnt に包まれていない裸の CFF だけを除く。
- フォントを選ぶときの欠字の判定は、描くときの輪郭の読みを使わない。
U+FE0E のクラスタが通る経路はグリフ番号 0 を欠字とし（[FontProvider.hs#L541](https://github.com/tett23/golem/blob/0d12baa673d191648c85eaddaf97ce6d8089cf81/modules/golem-typeset/src/Golem/Typeset/FontProvider.hs#L541)）、`emoji` に一致したクラスタの経路はグリフの計量の輪郭の有無とカラーの有無を見る（[FontProvider.hs#L565-L571](https://github.com/tett23/golem/blob/0d12baa673d191648c85eaddaf97ce6d8089cf81/modules/golem-typeset/src/Golem/Typeset/FontProvider.hs#L565-L571)、[golem_font.c#L586-L609](https://github.com/tett23/golem/blob/0d12baa673d191648c85eaddaf97ce6d8089cf81/modules/golem-font/cbits/golem/golem_font.c#L586-L609)）。
- Golem が使う sofel v1.0.0-rc4 は、基底の字と異体字セレクタの組のグリフを、cmap の format 15 か format 14 から引く（[sofel の lib.rs#L827-L837](https://github.com/tett23/sofel/blob/v1.0.0-rc4/crates/sofel-font/src/lib.rs#L827-L837)）。
既定の記録なら基底の字の cmap のグリフを、既定でない記録なら記録が指すグリフを返す。

### 実フォントのテーブル

FontTools 4.60.1 と uharfbuzz 0.57.0 で、次のフォントのテーブルとシェイピングを調べた。
Noto の二つは、googlefonts/noto-emoji の 99701e07d の `2D/fonts/` のもの（版 2.057）である。

| フォント | 輪郭のテーブル | カラーのテーブル | U+2764 のグリフの輪郭 | format 14 の U+FE0E |
| --- | --- | --- | --- | --- |
| `NotoColorEmoji.ttf` | 無い | CBDT | 無い | 無い（U+FE0F の既定の記録だけ） |
| `Noto-COLRv1.ttf` | glyf | COLR 版 1 | 空 | 無い（U+FE0F の既定の記録だけ） |
| macOS の `Apple Color Emoji.ttc` | glyf | sbix | 1 点だけの輪郭が二つ（面積が無い） | 無い |
| googlefonts/color-fonts の `test_glyphs-glyf_colr_1.ttf`（テストのフィクスチャ） | glyf | COLR 版 1 | （U+2764 は無い。カラーの字は矩形の輪郭を持つ） | 無い |

カラーのグリフ自身の glyf の輪郭は、空か、面積の無い点か、矩形だった。
どれも、その字の単色の字形ではない。

394 個のフォントのファイルで、cmap の format 14 を調べた。
内訳は、`/System/Library/Fonts` の 369 個、`/Library/Fonts` の 1 個、noto-emoji の `2D/fonts/` の 8 個、Golem のテストのフィクスチャの 16 個である。
U+FE0E の記録を持つフォントは一つも無かった。
U+FE0F の記録を持つのは Noto の絵文字のフォントだけで、どれも既定の記録だった。

sofel v1.0.0-rc3 を使う ktav 1.0.0-rc7 の `ktav font shape` で、`NotoColorEmoji.ttf` の U+2764 を組んだ。
`❤` と `❤️` はグリフ 168 だけになった。
`❤︎` は、グリフ 168 と、送りが 0 のグリフ 3（`space`）になった。
`Noto-COLRv1.ttf` の `❤︎` も、グリフ 3740 と送りが 0 のグリフ 1（`space`）になった。
U+FE0E に format 14 の記録が無いので、基底のグリフは変わらず、U+FE0E は送りが 0 の空白のグリフに置き換わる。
uharfbuzz でも同じグリフになった。
Golem がリンクする sofel v1.0.0-rc4 で同じグリフになることは、次の節の振る舞いからの推論であり、シェイピングの結果を直に見てはいない。

### 今の振る舞い

インストールした golem（`golem 0.1.0-rc4`、2026-12-09 にビルドしたもの）で、横組みの原稿を印刷用 PDF に組んだ。
ビルドしたコミットは記録していないが、G08129 の理由の文言と経路は 0d12baa67 のコードと合う。
本文は Noto Serif JP で、絵文字のフォントは `unicode-fonts` の `{ match = ["emoji"] }` と `{ match = ["U+2764", "U+00A9", "U+1F600"] }` に当てた。
原稿は「海❤海」「海❤️海」「海❤︎海」「海©海」「海©️海」「海©︎海」「海😀︎海」の段落である。
PDF を pypdfium2 でページの画像にして見た。

| 字 | `NotoColorEmoji.ttf`（CBDT） | `Noto-COLRv1.ttf`（COLR 版 1） |
| --- | --- | --- |
| `❤`、`❤️`、`©`、`©️` | カラー | カラー |
| `❤︎` | G08129、空白 | カラー、diagnostic なし |
| `©︎` | G08129、閲覧ソフトが代わりの字形で描いた小さな © と点 | カラー、diagnostic なし |
| `😀︎` | G08129、空白 | カラー、diagnostic なし |

CBDT の G08129 の理由は「同じクラスタのほかのグリフの輪郭を読み取れません」だった。
`NotoColorEmoji.ttf` は glyf も CFF も持たないので、U+FE0E が置き換わった `space` の輪郭を `sofel_outline_load` で読めない。
そのため、クラスタ全体を通常の文字として描き、輪郭の無い字形は何も描かない。
COLR 版 1 のフォントは glyf を持ち、`space` の輪郭は空として読めるので、カラーで描かれる。

同じ golem で、ほかの三つのフォントの U+FE0E の字も組んだ。

- U+FE0E に文字の字形を持つフォント：noto-emoji の `Noto-COLRv1.ttf` を pyftsubset で `❤️❤︎😀 ` に絞り、format 14 に（U+2764、U+FE0E）の記録を足した。記録が指すのは、U+2764 のペイントのレイヤーのグリフのうち、外接矩形の面積が最も大きいもの（輪郭を持ち、カラーの記録を持たない）である。このフォントでは、`❤︎` は黒い単色のハートになり、`❤` と `❤️` はカラーになった。シェイピングが format 14 から文字の字形を選べば、今の Golem はそれを通常の文字として描く。
- `NotoColorEmoji.ttf` を `❤️❤︎😀 ` に絞ったフォント：`❤︎` と `😀︎` が G08129 と空白になった。U+0020 を含めて絞ると `space` が残り、CBDT の誤りを小さなフォントで再現できる。
- テストのフィクスチャの `test_glyphs-glyf_colr_1.ttf` の COLR 版 0 の字 U+F0E00 と、`modules/golem-driver/test/fixtures/unicode-fonts/NotoEmoji-subset.ttf`（単色の glyf だけのフォント）の U+2764：U+FE0E を付けても付けなくても、前者はカラー、後者は輪郭で描かれ、diagnostic は出なかった。どちらのフォントも `space` を持たない。

### ktav の合成フォント

ktav 1.0.0-rc7 の仕様書の「合成フォント」「絵文字の文字種」「カラーグリフ」の節を読んだ（[v1.0.0-rc7 の docs/specifications.md#L121-L289](https://github.com/tett23/ktav/blob/v1.0.0-rc7/docs/specifications.md#L121-L289)）。

- CFF を含む合成は OTF を、含まない合成は TTF を書く。
- 一つの合成設定に使えるカラーの書体は一つまでである。
- CBDT か sbix を持つ書体は glyf も CFF も持たなくてよく、そのグリフは出力で輪郭の無いグリフになる。
- COLR の可変の値（ItemVariationStore、DeltaSetIndexMap、可変の描画の指示、ClipBox の形式 2）を持つ書体では、合成を止める。
- 出力の format 14 には、絵文字の書体に字形がある `Emoji` の字について、U+FE0F との組を載せる。`emoji` の設定を当てた字（ktav の言う「絵文字の文字」）は既定の記録に、ほかの字は絵文字の書体の字形を指す既定でない記録にする。U+FE0E との組は載せない。

最後の項目からの推論として、`emoji` の設定を当てなかった字（たとえば半角欧文の書体に割り当てた ©）は、合成フォントの中で、基底の字と U+FE0E の字が文字の字形に、U+FE0F の字がカラーの字形になる。
`emoji` の設定を当てた字は、U+FE0E を付けてもカラーの字形になる。
この推論は、受けいれ条件の A2 で確かめる。

合成フォントを Golem で組む確かめは、まだできていない。
取り込んだ Noto Color Emoji と原ノ味明朝で `ktav compose` を動かすと、原ノ味明朝の取り込みに確認済みの埋め込みの条件が無いとして止まった（`The imported font does not have verified embedded terms for composition.`）。
カタログの書体で合成するため `ktav catalog update 2` を動かしたが、カタログの ZIP が 9 GB を超えても取り終わらず、手元のディスクの空きが足りなくなるので止めた。
そのため、合成フォントは受けいれ条件の A2 で手で確かめ、手元で作れないときは Aleph の側から受け取る。

### PDF/X-4

ISO 15930-7（PDF/X-4）の本文で、カラーで描く方式に関わる箇所を確かめた。

- 透明は 6.20 の条件の下で使える。
- 6.4.3.2 は DeviceRGB を許さない。Golem は sRGB の色を ICCBased の色空間で書いている（仕様書の「PDF のカラーグリフ」の節）。
- 6.5.2 は、文字を描く演算子から .notdef を参照することを禁じる。
- 本文に Type 3 のフォントを名指す規定は無い。

## 実装すること

### U+FE0E の字の描き方

印刷用 PDF と画面で読む PDF で、文字の表示を選んだクラスタを次のように描く。
フォントの選び方（役割の `ja` と `latin`、`unicode-fonts`、`emoji` の条件）とシェイピングは変えない。

1. シェイピングが選んだグリフを、そのまま使う。
フォントの format 14 が U+FE0E の組に文字の字形を指していれば、シェイピングがその字形を選ぶ。
この字形はカラーで描けないので、今のとおり通常の文字として描く。
2. シェイピングが選んだグリフにカラーで描けるグリフがあれば、今のとおりクラスタをカラーで描き、クラスタの位置に G08139 を出す。
3. カラーのグリフ自身の glyf や CFF の輪郭を、文字の字形として描かない。
調べた実フォントでは、この輪郭は空か、面積の無い点か、矩形であり、その字の単色の字形ではなかった。
4. 文字の字形を探すために、ほかのフェイスでクラスタを組み直さない。
ほかのフェイスを探すことは、ロードマップの「フォントのフォールバック」の範囲である。

U+FE0E を含まないクラスタの描き方は、次の小節の「輪郭のテーブルを持たないフォントの空のグリフ」のほかは変えない。

### G08139

G08139 は、文字の表示を選んだクラスタを、フォントに文字の字形が無いためにカラーで描いたことを知らせる。
重大度は notice とし、`docs/diagnostics.md` の「お知らせ」の表での種類は「処理系による調整」、段階は「出力」とする。
書き手が直す必要は無く、カラーで描いた出力も誤りではないからである。

G08139 は、文字の表示を選んだクラスタをカラーで描くたびに一つずつ出し、同じフォントや同じ字でもまとめない。
メッセージには、クラスタ先頭の符号位置と字、フォントのプロジェクト相対パスを示す。
たとえば「U+FE0E で文字の表示を選んだ字を、フォントに文字の字形が無いため、カラーで描きます: U+2764「❤」（fonts/NotoColorEmoji.ttf）」とする。
G08139 は、カラーのグリフの diagnostic（G08129、G08131）と同じく、PDF 出力（golem-typeset）で出す。
HTML、EPUB、プレーンテキストの出力は G08139 を出さない。

### 輪郭のテーブルを持たないフォントの空のグリフ

glyf、CFF、CFF2 のどれも持たないフォントでは、ビットマップを持たないグリフの輪郭を空とする。
読めない輪郭とはせず、G08129 の理由にしない。
空の輪郭のグリフは何も描かない。
CBDT や sbix だけのフォントは輪郭のテーブルを持たなくてよく、ktav の合成も同じ扱いをしているからである。

この変更で、CBDT のフォントの文字の表示を選んだクラスタは、`space` を何も描かないグリフとして扱い、カラーで描いて G08139 を出す。
U+FE0E を含まないクラスタでも、輪郭のテーブルを持たないフォントでビットマップの無いグリフを含むものは、G08129 と通常の文字から、カラーの描画に変わる。
ビットマップを持つグリフは、今のとおりビットマップのグリフとして扱う。
フォントを選ぶときの欠字の判定は描くときの輪郭の読みを使わないので、この変更で欠字の報告（G08100）は変わらない。

### OpenType SVG

OpenType SVG のグリフは、この ADR でもカラーで描かず、今のとおり通常の文字として描く。
SVG を描くには SVG の描画器が要り、主な絵文字のフォント（Noto Color Emoji など）は COLR か CBDT の版も配っているからである。
SVG のグリフはカラーで描けるグリフに入らないので、文字の表示を選んだクラスタでも G08139 を出さない。
SVG を描くことは、ロードマップの「OpenType の SVG のカラーグリフ」で扱う。

### カラーのグリフを直に描く方式を保つ

カラーのグリフは、今のとおりページの内容に直に描く。
パス、クリップ、ICCBased の sRGB の塗り、シェーディング、画像と soft mask を使い、Type 3 のフォントにしない。
理由は次の三つである。

- この方式はすでに実装してあり、golem-driver のテスト（[PdfSpec.hs#L2742](https://github.com/tett23/golem/blob/0d12baa673d191648c85eaddaf97ce6d8089cf81/modules/golem-driver/test/PdfSpec.hs#L2742) の `root ADR 0596 A3` のテスト）が PDF/X-4 の検査を通している。
- 画像で描くグリフは、画素の格子をグリフの原点にそろえ、同じ大きさと向きなら同じ画像になる（仕様書の「PDF のカラーグリフ」の節）。Type 3 の字形の手続きは大きさによらず使い回すので、この格子を大きさごとに保てない。
- クラスタの元の文字列をテキスト層に一度だけ入れ、黒塗りで描画とテキスト層を一つの単位として除く今の仕組みは、描画と文字を分けていることに依っている。

PDF/X-4 は Type 3 のフォントを名指して禁じていないので、これは適合のための選択ではない。

### ktav の合成フォント

ktav の合成フォントのために、上の「輪郭のテーブルを持たないフォントの空のグリフ」のほかにコードを変えることは、今は無い。
Golem はカラーのテーブルを輪郭の形式によらず sofel で読み、合成フォントの format 14 の U+FE0F の記録もシェイピングが引くからである。
合成フォントを `[fonts.<役割>]` の `ja` と `unicode-fonts` のフェイスに当てて組めることは、受けいれ条件の A2 で手で確かめる。
確かめて組めない箇所が見つかれば、その直し方を別の ADR で決める。

### 文書

- 仕様書の「PDF のカラーグリフ」の節に、文字の表示を選んだクラスタの描き方、G08139、輪郭のテーブルを持たないフォントの空のグリフを書く。
- 仕様書の「文字や文字種ごとのフォント」の節の `emoji` の行は変えず、文字の表示を選んだクラスタの描き方として「PDF のカラーグリフ」の節への参照を足す。
- `docs/diagnostics.md` に G08139 の項を足し、「お知らせ」の表に G08139 の行（種類は「処理系による調整」、段階は「出力」）を足して、notice の数を二十七に直す。
- `Golem.Syntax.Diagnostic.noticeCodes` に G08139 を足す。
- ロードマップの手で確かめる項目に、A1 と A2 を足す。

## 実装しないこと

- **HTML と EPUB**：`unicode-fonts` のフォントの選択と同梱を含めて、ロードマップの「HTML と EPUB の文字や文字種ごとのフォント」で扱う。
- **フォントのフォールバック**：文字の字形を持つほかのフォントを探すことは、ロードマップの「フォントのフォールバック」で扱う。
- **ZWJ の並びと国旗の中の行分割**：`unicode-fonts` に一致しない ZWJ の並びや地域指示子の組の行分割は、ロードマップの「箱の単位と書記素クラスタの食い違い」で扱う。
- **可変の COLR と ktav の違い**：ktav は可変の値を持つ COLR の書体の合成を止めるので、合成フォントは可変の COLR を持たない。Golem が単体の可変の COLR のフォントを描く規則（[root ADR 0596](0596-draw-colr-glyphs-in-pdf.md)）は変えない。
- **OpenType SVG の描画**：上の「OpenType SVG」の小節のとおりである。
- **カラーのグリフの単色の輪郭を使う指定**：カラーのグリフ自身の輪郭を文字の字形として使う指定は足さない。調べたフォントに、その輪郭を単色の字形として持つものが無かったからである。

## 不変条件

- I1: U+FE0E を含まないクラスタで、どのグリフも輪郭を読めるかカラーで描ける場合は、PDF の描画、テキスト層、diagnostics がこの ADR の前と同じである。
- I2: 文字の表示を選んだクラスタで、シェイピングが選んだグリフにカラーで描けるグリフがあれば、そのクラスタはカラーで描かれ、そのクラスタの位置に G08139 がちょうど一つ出る。
- I3: 文字の表示を選んだクラスタで、シェイピングが選んだグリフにカラーで描けるグリフが無ければ、そのクラスタはカラーの描画（COLR の塗り、シェーディング、ビットマップの画像）を含まず、G08139 は出ない。
- I4: G08139 の数は、PDF に組んだ文字の表示を選んだクラスタのうち、カラーで描いたものの数に等しい。
- I5: glyf、CFF、CFF2 のどれも持たないフォントのグリフで、ビットマップを持たないものの輪郭は空であり、その輪郭を理由に G08129 は出ない。
- I6: 文字の表示を選んだクラスタの元の文字列（U+FE0E を含む）は、カラーで描いても文字の字形で描いても、テキスト層に一度だけ入る。
- I7: OpenType SVG のグリフを含むクラスタの描画と diagnostics は、U+FE0E の有無によらず、この ADR の前と同じである。

| 入力 | 期待 | 不変条件 |
| --- | --- | --- |
| 単色の絵文字のフォント（`unicode-fonts/NotoEmoji-subset.ttf`）の `❤` と `❤︎` | 輪郭で描く。G08139 は無い | I1, I3, I6 |
| COLR 版 0 の字（`test_glyphs` の U+F0E00） | 今のとおりカラーで描く | I1 |
| COLR 版 0 の字と U+FE0E | カラーで描き、G08139 が一つ | I2, I4, I6 |
| ZWJ の並び（`👨‍👩‍👧‍👦`）と国旗（`🇯🇵`） | 今のとおりカラーで描く。G08139 は無い | I1 |
| `❤️`（U+FE0F） | 今のとおりカラーで描く。G08139 は無い | I1 |
| `❤`（異体字セレクタ無し） | 今のとおりカラーで描く | I1 |
| `❤︎` で、format 14 の U+FE0E が文字の字形を指すフォント | 文字の字形を輪郭で描く。G08139 は無い | I3, I6 |
| `❤︎` で、カラーの字形だけの COLR 版 1 のフォント | カラーで描き、G08139 が一つ | I2, I4, I6 |
| `❤︎` で、カラーの字形だけの CBDT のフォント（`space` を持つ） | カラーで描き、G08139 が一つ。G08129 は無い | I2, I4, I5, I6 |
| `❤︎` と `😀︎` の二つの段落 | G08139 が二つ | I4 |
| `unicode-fonts` に `emoji` だけを指定し、本文のフォントが © を持つ場合の `©︎` | 本文のフォントの文字の字形で描く。G08139 は無い | I3 |
| SVG のグリフだけのフォント（`samples-picosvg`）の字と、その字と U+FE0E | どちらも今のとおり通常の文字として描く。カラーの描画も G08139 も無い | I3, I7 |
| CBDT のフォントの `space`（ビットマップを持たない） | 輪郭は空 | I5 |

ktav の合成フォント（CFF と CBDT、または glyf と COLR 版 1）は、テストのフィクスチャに置かず、受けいれ条件の A2 で手で確かめる。

## 受けいれ条件

- A1:「調査した事項」の「今の振る舞い」の原稿を、`NotoColorEmoji.ttf` と `Noto-COLRv1.ttf` のそれぞれで印刷用 PDF と画面で読む PDF に組む。`❤︎`、`©︎`、`😀︎` がカラーで見え、それぞれに G08139 が一つずつ出て、G08129 が出ないことを確かめる。
- A2: ktav の合成フォントを組めることを確かめる（手順は「テスト設計」にある）。合成フォントは、`emoji` に Noto Color Emoji（CBDT）を当てたものと、Noto Color Emoji の COLRv1 版を当てたものの二つである。それぞれを `[fonts.<役割>]` の `ja` と `unicode-fonts` のフェイスに当てて組み、PDF のカラーの絵文字と、`golem preflight` の PDF/X-4 の検査の結果を確かめる。
- A3: 自動のテストの PDF が、golem-driver の PDF/X-4 の検査を通る。

## テスト設計

### 自動のテスト

テストの名前には `root ADR 0638` と不変条件の番号を付ける。
新しい golem-\* のパッケージへのテストの依存は足さない（[root ADR 0494](0494-no-golem-dependency-only-in-tests.md)）。

- **golem-font のテスト**（`modules/golem-font/test/`）：I5 を確かめる。下の CBDT のフィクスチャの `space` の輪郭が空の `OutlinePath` になり、U+2764 のグリフがビットマップのグリフになることを確かめる。
- **golem-driver の PDF のテスト**（`golem-driver-pdf-test`）：I1 から I4、I6、I7、A3 を確かめる。境界の表の原稿を組み、PDF の内容ストリームの塗り、シェーディング、画像と、diagnostics の一覧と、テキスト層の文字列を読む。golem-driver のライブラリはすでに golem-font と golem-typeset に依存しているので、依存は増えない。
- **diagnostics の一覧のテスト**（golem-driver の `test/Main.hs`）：G08139 が `docs/diagnosticss.md` に状態「使用中」で載り、重大度が `noticeCodes` と合うことを、今のテストがそのまま確かめる。

フィクスチャは、今の `modules/golem-driver/test/fixtures/colour-fonts/` のフォントに、次の二つを足す。
どちらも、今の subset と同じ googlefonts/noto-emoji v2.051 の元のファイルから FontTools 4.60.1 で作り、作り方と SHA-256 を同じ README に書く。
調査で使ったのは版 2.057 のファイルなので、v2.051 から作ったフィクスチャでも同じ振る舞いになることを、次の段落の「失敗を確かめる」手順で確かめる。

- `NotoColorEmoji-space-subset.ttf`：`NotoColorEmoji.ttf` を、今の subset の `T` に U+0020 を足した文字で絞る。U+0020 が `space` を残し、CBDT の誤りを再現する。
- `NotoColorEmojiCOLRv1-text-subset.ttf`：`Noto-COLRv1.ttf` を、今の subset の `T` に U+0020 を足した文字で絞り、format 14 に（U+2764、U+FE0E）から U+2764 のペイントのレイヤーのグリフのうち外接矩形の面積が最も大きいものへの記録を足す。

テストを書いて失敗を確かめてから実装する。
I2、I4、I5 のテストは、今の Golem で失敗する（CBDT のフォントで G08129 が出て、どのフォントでも G08139 が出ない）。
I1、I3、I6、I7 のテストは、今の Golem でも通り、変えないことを確かめる。

### 手で確かめること

- A1：上の原稿を組み、ページの画像にして見る。
- A2：次の手順で確かめる。合成フォントを手元で作れないときは、Aleph の側で同じ手順で作った合成フォントを受け取って、3 から行う。
  1. ktav 1.0.0-rc7 以降で、Aleph が使うカタログを選ぶ（`ktav catalog update <版>`）。
  2. 六つの文字種に Noto Serif JP（カタログにあれば。無ければカタログの和文の書体）を、`emoji` にカタログの Noto Color Emoji を当てた合成設定と、`emoji` に Noto Color Emoji の COLRv1 版を当てた合成設定を書き、`ktav compose <設定> --to <ディレクトリ>` で合成する。
  3. 合成フォントを `[fonts.body]` の `ja` に当てたプロジェクトと、本文は Noto Serif JP のまま `unicode-fonts` の `{ match = ["emoji"] }` に当てたプロジェクトを作る。
  4. 原稿は、「今の振る舞い」の段落に、ZWJ の並び（`👨‍👩‍👧‍👦`）、修飾子付きの字（`👩🏽‍💻`）、国旗（`🇯🇵`）、キーキャップ（`1️⃣`）、漢字と仮名の段落を足したものとする。横組みと縦組みの両方で組む。
  5. `golem build` で印刷用 PDF と画面で読む PDF を書き、絵文字がカラーで見えること、和文が合成フォントの字形で見えること、G08100 と G08129 が出ないこと、G08139 が U+FE0E の段落にだけ出ることを確かめる。`©︎` と `©️` が、「ktav の合成フォント」の節の推論のとおり、文字の字形とカラーの字形に分かれることも確かめる。
  6. `golem preflight` で、印刷用 PDF が PDF/X-4 の検査を通ることを確かめる。

## トレードオフ

- カラーのグリフ自身の輪郭を文字の字形に使わないので、その輪郭に単色の字形を持たせたフォントがあっても、U+FE0E の字はカラーで描き、G08139 を出す。調べた 394 個のファイルにそのようなフォントは無く、空や矩形の輪郭を描いて字を消したり黒い四角を描いたりするほうが害が大きいと判断した。そのようなフォントが見つかれば、別の ADR で決め直す。
- 文字の字形を持たないフォントでも、U+FE0E の字をカラーで描く。字を描かないことや .notdef を描くこと（PDF/X-4 の 6.5.2 が禁じる）よりも、字が読めることを選んだ。書き手が選んだ表示と違うことは、G08139 で知らせる。
- G08139 を notice にしたので、`silence-notices` と `--no-notices` で止められ、終了コードにも響かない。U+FE0E を多く使う原稿で、文字の字形を持たないフォントを意図して使う書き手の邪魔をしないためである。
- 輪郭のテーブルを持たないフォントのグリフを空として扱うので、描くときには、そのフォントのビットマップの無いグリフは何も描かない。そのようなグリフを含むクラスタは、今は G08129 で知らされるが、この ADR の後は知らされない。欠字の判定は変えないので、字そのものが無い場合の G08100 は残る。
- 合成フォントの確かめを手で行うので、ktav や sofel の版が上がったときに、合成フォントを組めなくなっても自動のテストでは気付かない。合成フォントは和文の書体を含んで大きく、テストのフィクスチャに置かないことを選んだ。

## 参考文献

- [root ADR 0594](0594-draw-bitmap-emoji-in-pdf.md)：ビットマップの絵文字を PDF に描く
- [root ADR 0596](0596-draw-colr-glyphs-in-pdf.md)：COLR と CPAL のカラーグリフを PDF に描く
- [root ADR 0598](0598-warn-and-preserve-non-outline-glyphs.md)：輪郭にできないグリフを警告して残す
- [root ADR 0600](0600-give-the-non-outline-glyph-warning-its-own-code.md)：輪郭にできないグリフの警告に専用のコードを与える
- [root ADR 0621](0621-set-emoji-upright-in-vertical-html-and-epub.md)：縦組みの HTML と EPUB で絵文字を正立させる
- [root ADR 0622](0622-give-emoji-boxes-the-class-of-an-ideograph.md)：絵文字の箱に漢字のクラスを与える
- [root ADR 0629](0629-place-colour-bitmap-glyphs-in-vertical-writing.md)：縦組みのビットマップのカラーのグリフを置く
- [root ADR 0494](0494-no-golem-dependency-only-in-tests.md)：テストだけの golem-\* の依存を持たない
- [ktav v1.0.0-rc7 の仕様書](https://github.com/tett23/ktav/blob/v1.0.0-rc7/docs/specifications.md#L121-L289)：「合成フォント」「絵文字の文字種」「カラーグリフ」の節
- [sofel v1.0.0-rc4 の `Font::variation_glyph`](https://github.com/tett23/sofel/blob/v1.0.0-rc4/crates/sofel-font/src/lib.rs#L827-L837)
- [OpenType の cmap の format 14](https://learn.microsoft.com/typography/opentype/spec/cmap#format-14-unicode-variation-sequences)
- [Unicode Technical Standard #51 Unicode Emoji](https://www.unicode.org/reports/tr51/)：表示の選び方（VS15 と VS16）
- [googlefonts/noto-emoji](https://github.com/googlefonts/noto-emoji)：`NotoColorEmoji.ttf` と `Noto-COLRv1.ttf`
- `ISO 15930-7:2010 Graphic technology — Prepress digital data exchange using PDF — Part 7: Complete exchange of printing data (PDF/X-4) and partial exchange of printing data with external profile reference (PDF/X-4p) using PDF 1.6`：6.4.3.2、6.5.2、6.20
