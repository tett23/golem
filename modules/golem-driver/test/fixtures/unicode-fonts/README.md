# PDF の文字や文字種ごとのフォントのテストデータ

フォントの差し替えを確かめるためのサブセットである。
元のフォントと同じ SIL Open Font License 1.1 を適用する。

| フォント | 入手元 | 元のファイルの SHA-256 |
| --- | --- | --- |
| Noto Sans JP Regular 2.004 | [Noto CJK Sans2.004](https://github.com/notofonts/noto-cjk/blob/Sans2.004/Sans/SubsetOTF/JP/NotoSansJP-Regular.otf) | `dff723ba59d57d136764a04b9b2d03205544f7cd785a711442d6d2d085ac5073` |
| Noto Emoji | [Google Fonts の 8b0a1d0f5983c89bc2b93f1b5fb55f9e252744b5](https://github.com/google/fonts/tree/8b0a1d0f5983c89bc2b93f1b5fb55f9e252744b5/ofl/notoemoji) | `de6c18832938afc99caf132b39d6a30a19bac7f2e812e28db2535b4608d27551` |

FontTools 4.60.1 の `pyftsubset` で作る。
合字に必要なグリフを残すため、OpenType の機能も保持する。

```sh
pyftsubset NotoSansJP-Regular.otf --text='、？?！' --layout-features='*' --name-IDs='*' --notdef-outline --output-file=NotoSansJP-subset.otf
pyftsubset 'NotoEmoji[wght].ttf' --text='😀1️⃣❤️🇯🇵👩‍👩‍👧‍👦👍🏽' --layout-features='*' --name-IDs='*' --notdef-outline --output-file=NotoEmoji-subset.ttf
```

生成した `NotoSansJP-subset.otf` の SHA-256 は `ebd3eeefcdd49964319d120690676eab02b0e844a9680c6c4de6c09c97073a69` である。
`NotoEmoji-subset.ttf` の SHA-256 は `6744c6cf01a91a686ae23ff6a61adabe4cd638c0bf23fef8fce75560ead37add` である。
