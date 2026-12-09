# PDF のカラーグリフのテストデータ

PDF にカラーグリフを描く決まり（[root ADR 0594](../../../../../docs/adr/0594-draw-bitmap-emoji-in-pdf.md)、[root ADR 0596](../../../../../docs/adr/0596-draw-colr-glyphs-in-pdf.md)、[root ADR 0598](../../../../../docs/adr/0598-warn-and-preserve-non-outline-glyphs.md)）を確かめるためのフォントである。
どのフォントも、元のフォントのライセンスのまま再配布する。

| ファイル | 入手元 | ライセンス | SHA-256 |
| --- | --- | --- | --- |
| `test_glyphs-glyf_colr_1.ttf` | [googlefonts/color-fonts の e830e042b0e93fd5b0197a7fe9f0398f6d87f467](https://github.com/googlefonts/color-fonts/tree/e830e042b0e93fd5b0197a7fe9f0398f6d87f467/fonts) | Apache License 2.0（`LICENSE-color-fonts.txt`） | `8aa611b1ca97044ac6f13dc982fde29256612f0a5acc6ef47ca541a7a5b99b28` |
| `test_glyphs-glyf_colr_1_variable.ttf` | 同上 | 同上 | `ad575a09d6748aebcb3b90ffd384c64d5c64b5fd9927967e7cd7cc0d70c98d34` |
| `noto_handwriting-sbix.ttf` | 同上 | 同上 | `8d9d94e60e93b72ff53c4c249954aa333c764dc6e40301a87dfe16834c134e3b` |
| `samples-picosvg.ttf` | 同上 | 同上 | `c55758a47ce0c0493eed2ba4a7ec131eed44649ab38a22ce318371427f841470` |
| `NotoColorEmoji-subset.ttf` | [googlefonts/noto-emoji v2.051 の `fonts/NotoColorEmoji.ttf`](https://github.com/googlefonts/noto-emoji/blob/v2.051/fonts/NotoColorEmoji.ttf) のサブセット | SIL Open Font License 1.1（`OFL-NotoColorEmoji.txt`） | `0bd409fb863891b306a8994902ff40d9be78f810f50817ea057f597b2a6d59f4` |
| `NotoColorEmojiCOLRv1-subset.ttf` | [googlefonts/noto-emoji v2.051 の `fonts/Noto-COLRv1.ttf`](https://github.com/googlefonts/noto-emoji/blob/v2.051/fonts/Noto-COLRv1.ttf) のサブセット | 同上 | `5c108f689bed6a678baa8882c195cd8657c348802059d884f8f4dbfcf5e02d05` |
| `NotoColorEmoji-space-subset.ttf` | `NotoColorEmoji-subset.ttf` と同じ元のファイルのサブセット | 同上 | `44bc7f435cf5d3a573291ed1b8911fbd919f26e892086eb0c86d2dda411e5c22` |
| `NotoColorEmojiCOLRv1-text-subset.ttf` | `NotoColorEmojiCOLRv1-subset.ttf` と同じ元のファイルのサブセットを下のとおり変えたもの | 同上 | `dd19089160a58d5728da09d18183b721ed102fc65516e5ed2b966ab85e73f982` |
| `sbix-strikes.ttf` | `noto_handwriting-sbix.ttf` を下のとおり変えたもの | Apache License 2.0（`LICENSE-color-fonts.txt`） | `4352f856e8255891676aad2bc4ce8af79cee39277da95dbc3012ddbb305698af` |

`test_glyphs` の二つのフォントは、COLR のバージョン 0 と 1 の各ペイントを、私用領域の文字ごとに一つずつ収める。
バージョン 0 のレイヤーを持つ字は U+F0E00 の一つである。
`samples-picosvg.ttf` は、OpenType SVG のグリフ（`simple_linear` などの合字）を持つ fixture である。
文字とペイントの対応は、入手元の `glyph_descriptions.md` にある。

Noto Color Emoji の二つのサブセットは、FontTools 4.60.1 の `pyftsubset` で作る。
元のファイルの SHA-256 は、`NotoColorEmoji.ttf` が `72a635cb3d2f3524c51620cdde406b217204e8a6a06c6a096ff8ed4b5fd6e27b`、`Noto-COLRv1.ttf` が `0ae57fe58645638523ba35f388d93739d292539a9acb84df5700c81b1e1a28d2` である。

```sh
T='😀👩🏽‍💻👨‍👩‍👧‍👦🇯🇵1️⃣❤️❤︎'
pyftsubset NotoColorEmoji.ttf --text="$T" --layout-features='*' --name-IDs='*' --notdef-outline --output-file=NotoColorEmoji-subset.ttf
pyftsubset Noto-COLRv1.ttf --text="$T" --layout-features='*' --name-IDs='*' --notdef-outline --output-file=NotoColorEmojiCOLRv1-subset.ttf
```

U+FE0E のクラスタの描き方を確かめる二つのサブセット（[root ADR 0638](../../../../../docs/adr/0638-honour-text-presentation-in-colour-emoji-and-check-composite-fonts.md)）は、上の `T` に U+0020 を足した文字で、同じ FontTools 4.60.1 の `pyftsubset` で作る。
U+0020 が `space` のグリフを残し、U+FE0E がその送りが 0 のグリフに置き換わる。

```sh
T='😀👩🏽‍💻👨‍👩‍👧‍👦🇯🇵1️⃣❤️❤︎ '
pyftsubset NotoColorEmoji.ttf --text="$T" --layout-features='*' --name-IDs='*' --notdef-outline --output-file=NotoColorEmoji-space-subset.ttf
pyftsubset Noto-COLRv1.ttf --text="$T" --layout-features='*' --name-IDs='*' --notdef-outline --output-file=colr-text.ttf
```

`NotoColorEmojiCOLRv1-text-subset.ttf` は、`colr-text.ttf` に FontTools 4.60.1 で次の変更を加えたものである。
保存は `head` の更新日時を変えずに行う（`TTFont(..., recalcTimestamp=False)`）。

- U+2764 の COLR 版 1 のペイントを辿り、`PaintGlyph` が指すグリフのうち、ベースグリフのペイントを持たず、輪郭の外接矩形の面積が最も大きいもの（`glyph00298`）を選ぶ。
- cmap の format 14 の U+FE0E の記録に、（U+2764、`glyph00298`）を既定でない記録として足す。

元のファイルを googlefonts/noto-emoji の 2.057 版（99701e07d の `2D/fonts/`）に替えても、U+2764 の `❤`、`❤️`、`❤︎` と、`©︎`、`😀︎` のシェイピングの結果は同じだった（uharfbuzz 0.57.0）。
違いは、`Noto-COLRv1.ttf` の U+2764 のグリフ番号（v2.051 は 3721、v2.057 は 3740）だけである。

`sbix-strikes.ttf` は、`noto_handwriting-sbix.ttf` の sbix に FontTools 4.60.1 で次の変更を加えたものである。

- 元の 109 ppem のストライクの複製として、64 ppem のストライクを足す。そのストライクでは、U+1F3FF の画像を 64 × 64 ピクセルの赤一色の PNG にする。
- 109 ppem のストライクの U+1F3FF のグリフに、同じストライクの `glyph00008` の画像を写す。
- 109 ppem のストライクの U+1F3FB のグリフを、U+1F3FF のグリフを指す `dupe` にする。
- 109 ppem のストライクの U+1F3FC のグリフを、32 × 32 ピクセルの青一色の JPEG（macOS の `sips` で PNG から変換）にする。
- 109 ppem のストライクの U+270D のグリフを、PNG の署名の後に壊れたデータが続く `png ` にする。
