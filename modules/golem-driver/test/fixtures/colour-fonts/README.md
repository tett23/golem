# PDF のカラーグリフのテストデータ

PDF にカラーグリフを描く決まり（[root ADR 0596](../../../../../docs/adr/0596-draw-colr-glyphs-in-pdf.md)、[root ADR 0598](../../../../../docs/adr/0598-warn-and-preserve-non-outline-glyphs.md)）を確かめるためのフォントである。
どのフォントも、元のフォントのライセンスのまま再配布する。

| ファイル | 入手元 | ライセンス | SHA-256 |
| --- | --- | --- | --- |
| `test_glyphs-glyf_colr_1.ttf` | [googlefonts/color-fonts の e830e042b0e93fd5b0197a7fe9f0398f6d87f467](https://github.com/googlefonts/color-fonts/tree/e830e042b0e93fd5b0197a7fe9f0398f6d87f467/fonts) | Apache License 2.0（`LICENSE-color-fonts.txt`） | `8aa611b1ca97044ac6f13dc982fde29256612f0a5acc6ef47ca541a7a5b99b28` |
| `test_glyphs-glyf_colr_1_variable.ttf` | 同上 | 同上 | `ad575a09d6748aebcb3b90ffd384c64d5c64b5fd9927967e7cd7cc0d70c98d34` |
| `samples-picosvg.ttf` | 同上 | 同上 | `c55758a47ce0c0493eed2ba4a7ec131eed44649ab38a22ce318371427f841470` |
| `NotoColorEmojiCOLRv1-subset.ttf` | [googlefonts/noto-emoji v2.051 の `fonts/Noto-COLRv1.ttf`](https://github.com/googlefonts/noto-emoji/blob/v2.051/fonts/Noto-COLRv1.ttf) のサブセット | SIL Open Font License 1.1（`OFL-NotoColorEmoji.txt`） | `5c108f689bed6a678baa8882c195cd8657c348802059d884f8f4dbfcf5e02d05` |

`test_glyphs` の二つのフォントは、COLR のバージョン 0 と 1 の各ペイントを、私用領域の文字ごとに一つずつ収める。
文字とペイントの対応は、入手元の `glyph_descriptions.md` にある。

Noto Color Emoji のサブセットは、FontTools 4.60.1 の `pyftsubset` で作る。
元のファイル `Noto-COLRv1.ttf` の SHA-256 は `0ae57fe58645638523ba35f388d93739d292539a9acb84df5700c81b1e1a28d2` である。

```sh
T='😀👩🏽‍💻👨‍👩‍👧‍👦🇯🇵1️⃣❤️❤︎'
pyftsubset Noto-COLRv1.ttf --text="$T" --layout-features='*' --name-IDs='*' --notdef-outline --output-file=NotoColorEmojiCOLRv1-subset.ttf
```
