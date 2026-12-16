# ADR 0594: カラー絵文字のビットマップを PDF に描く

Status: superseded-pending [{"part":"実装すること の縦組みの画像の置き方","by":["docs/adr/0629-place-colour-bitmap-glyphs-in-vertical-writing.md"],"kind":"supplement"},{"part":"実装すること の横組みの送り","by":["docs/adr/0644-fit-colour-glyphs-to-one-em-and-flatten-them-for-print.md"],"kind":"replace"}]

## 文脈

本文のフォントに絵文字のグリフがなくても、本文と絵文字を同じ行に組めるようにする。
Golem の合成フォントでは絵文字に使うフォントを指定できる。
現在は、そこから選んだグリフがカラー画像だけを持つ場合、その画像を PDF に描けない。 [root ADR 0549](0549-compose-pdf-fonts-by-unicode-class.md) [root ADR 0598](0598-warn-and-preserve-non-outline-glyphs.md)

## 調査した事項

- 現行の `unicode-fonts` は、拡張書記素クラスタ全体で `emoji` と照合する。PDF で採用する絵文字は、既存の描画で使えるアウトライン付きの一グリフに限る。 [root ADR 0549](0549-compose-pdf-fonts-by-unicode-class.md)
- Noto Color Emoji の通常版は CBDT/CBLC を使う。検査した macOS の `Apple Color Emoji.ttc` は、収録した二つのフェイスの両方に `sbix` と `glyf` を持っていた。 [Noto Emoji の README](https://github.com/googlefonts/noto-emoji#using-notocoloremoji) [OpenType の sbix 仕様](https://learn.microsoft.com/typography/opentype/spec/sbix)
- Golem がリンクする sofel の実体で `Apple Color Emoji.ttc` の第 0 フェイスを開き、`😀` の PNG を取得できた。取得した画像は 160 × 160 ピクセルだった。
- 同じ sofel で `👩🏽‍💻` と `👨‍👩‍👧‍👦` をそれぞれシェイピングした。Apple Color Emoji と Noto Color Emoji v2.051 の両方で、各入力は先頭のクラスタに属する一つのグリフになった。そのグリフから、Apple Color Emoji では 160 × 160、Noto Color Emoji では 136 × 128 ピクセルの PNG を取得した。 [Noto Color Emoji v2.051](https://github.com/googlefonts/noto-emoji/releases/tag/v2.051)
- Golem が採用している sofel v1.0.0-rc1 の C API では、選択済みのグリフから CBDT や sbix の画像データとメトリクスを読める。PDF ライターは画像の色情報とアルファチャンネルを書き出せる。 [sofel の C API](https://github.com/tett23/sofel/blob/v1.0.0-rc1/crates/sofel-capi/include/sofel.h) [PDF ライター](../../modules/golem-pdf/src/Golem/Pdf/Writer.hs)

## 実装すること

### 絵文字のフォントを選ぶ

PDF と閲覧用 PDF では、既存の `unicode-fonts` による選択を使う。
本文フォントとは別に、プロジェクトに置いたカラー絵文字フォントを指定できる。

```toml
[fonts.body]
ja = "fonts/NotoSerifJP-Regular.otf"
latin = "fonts/SourceSerif4-Regular.otf"
unicode-fonts = [
  { match = ["emoji"], font = "fonts/NotoColorEmoji.ttf" },
]
```

文字や役割に対する個別のフォント指定は、これまでと同じ順序で評価する。
選んだフェイスで絵文字の並びを一度にシェイピングする。
グリフ ID が 0 以外の一つのグリフを返し、対応するビットマップまたは通常の輪郭を描ける場合は、そのグリフを採用する。
選んだフェイスで組めなければ従来の役割のフォントで並び全体を試す。
最後まで組めない場合は、既存の欠字の規則を使う。
同じフェイスに適用可能なカラー画像と単色輪郭がある場合は、絵文字表示にはカラー画像を優先する。
VS15 付きの文字は従来のテキスト表示を使う。 [root ADR 0549](0549-compose-pdf-fonts-by-unicode-class.md) [Unicode Emoji の表示選択子](https://www.unicode.org/reports/tr51/#Emoji_and_Text_Presentation_Selectors)

### 画像を組版に載せる

第一段階で扱うカラー画像は、CBDT/CBLC の PNG と sbix の PNG、JPEG、および画像があるグリフへの `dupe` 参照とする。
画像の取得には既存の sofel C API を使う。
同じグリフを描けるストライクが複数あるときは、同じ入力から同じ結果になるよう、利用できる最大のストライクを選ぶ。
PNG と JPEG の読み込み、色プロファイル、アルファチャンネルの出力、PDF/X-4 の検査は、既存の画像出力と同じ処理を通す。

グリフの位置と寸法は、シェイピング結果とビットマップの原点、ストライクの解像度から求める。
横組みではシェイピングの送りを使う。
縦組みでは正立の一つの箱に入れ、進み量を 1 em とする。
本文中の文字サイズと位置に合わせて画像を配置する。
色はフォントの画像から得る。
同じ画像を繰り返し描く場合は PDF の画像リソースを共有する。

画像で描いても、PDF のコピー、検索、アクセシビリティ用の文字列は、VS16、ZWJ、地域指示子、修飾子、タグ文字を含む元の並びとする。
同じクラスタの描画とテキスト層は、一つの文字として扱う。
`[outline: …]` に含まれる場合は、単色のパスで再現できない旨の warning を出し、通常のカラー画像として描画する。
座標で黒塗りする場合は、交差する絵文字の画像と文字列を一つの描画単位として処理する。 [root ADR 0588](0588-outline-inline-text-in-pdf.md) [root ADR 0589](0589-hide-manuscript-and-pdf-content.md) [root ADR 0598](0598-warn-and-preserve-non-outline-glyphs.md)

カラー画像にも、元のフォントに適用する利用条件を適用する。
外部承認付きで出力する場合に使う元のバイト列は、外部から承認した入力の範囲に含める。
既存の承認契約で画像に使うフォントを表せない場合は、そのモードで承認なしに画像を出さず、契約の対応を別の ADR で決める。 [root ADR 0587](0587-select-fonts-by-output-embedding-permissions.md)

## 実装しないこと

この段階の対象は PDF と閲覧用 PDF でのビットマップ絵文字の描画とする。
COLR/CPAL や OpenType SVG の描画、ビットマップのベクトル化、HTML と EPUB の文字種別フォント、システムフォントの探索と自動取得は、ロードマップの後続項目で扱う。 [ロードマップ](../roadmap.md#v1x)

## 不変条件

- I1: 絵文字に指定したフェイスの対応画像が描ける場合は、既存のフォント選択を保ってカラーで描く。
- I2: 絵文字の並びを途中で分けず、行分割と描画は同じシェイピング結果を使う。
- I3: カラー画像に対応する元の Unicode の並びは、PDF のテキスト層に一度だけ入る。
- I4: 同じ入力とフォントファイルで同じ画像と位置を選び、書き出す PDF はシステムフォントに依存しない。
- I5: アウトライン指定、座標の黒塗り、フォントの利用条件を、画像を選んだ場合にも適用する。

| 入力 | 期待 | 不変条件 |
| --- | --- | --- |
| Noto Serif JP の本文に `😀`、`👩🏽‍💻`、`👨‍👩‍👧‍👦`、`🇯🇵`、`1️⃣` を置き、Noto Color Emoji を指定する | 絵文字の並びごとにカラーの一つの箱で描く。抽出したテキストは ZWJ と肌色の修飾子を含めて原稿と一致する | I1, I2, I3 |
| `❤️` と `❤︎` を並べる | VS16 の並びは絵文字、VS15 の並びはテキスト表示になる | I1, I2 |
| 横組みの行末に一つ分だけ入る場合と、少し足りない場合 | 前者は行末に入り、後者は絵文字の箱ごと送られる | I2 |
| 同じ sbix グリフの複数のストライクと `dupe` | 固定した規則で画像を選び、同じ入力から同じ PDF を書く | I1, I4 |
| 指定フェイスに並び全体のグリフがない | 従来の役割のフォントを試し、最後に残った欠字だけを報告する | I1, I2 |
| カラー絵文字をアウトライン指定と一緒に組み、別の絵文字を座標で黒塗りする | 前者は warning とカラー画像を出し、後者の描画と抽出用文字列を除去する | I3, I5 |

## 受けいれ条件

- A1: Noto Serif JP の原稿に混ぜた単体の絵文字、修飾子付きの絵文字、ZWJ の並び、旗の絵文字を、Noto Color Emoji で PDF と閲覧用 PDF にカラー描画し、G08100 を出さず、元の文字列をコピーできる。
- A2: 配布可能な sbix の fixture で、横組みと縦組みの画像位置を確かめ、画像の透明部分が保たれることを確認できる。
- A3: 絵文字がある PDF/X-4 の書き出しと既存の検査が通り、同じ入力の PDF を macOS と Linux で比較できる。

## テスト設計

実際の Noto Color Emoji と再配布可能な sbix fixture を固定し、両方向の組版で文字の位置と抽出を検査する。
生成した PDF は qpdf で構文、Poppler と PDFKit で抽出、レンダリング結果で色と透明部分、既存の PDF/X-4 検査で色の扱いを確かめる。
G08100 の有無、テキスト層の一意性、同じ入力の決定性、画像リソースの再利用を検査する。
黒塗りの検査では、対象の文字列と画像が成果物の内容や未使用リソースに残っていないことを確かめる。
テスト名に `root ADR 0594` と不変条件または受けいれ条件の番号を付ける。

## トレードオフ

ビットマップの絵文字はフォントに収録された解像度で描く。
拡大したときの輪郭の品質はストライクの解像度に依存する。
カラー画像を PDF リソースとして共有することで、繰り返し出現する絵文字の分だけ画像が増えることを防ぐ。

## 参考文献

- [root ADR 0549](0549-compose-pdf-fonts-by-unicode-class.md)
- [root ADR 0598](0598-warn-and-preserve-non-outline-glyphs.md)
- [Unicode Emoji](https://www.unicode.org/reports/tr51/tr51-31.html)
- [OpenType の CBDT 仕様](https://learn.microsoft.com/typography/opentype/spec/cbdt)
- [OpenType の sbix 仕様](https://learn.microsoft.com/typography/opentype/spec/sbix)
- [Noto Emoji の README](https://github.com/googlefonts/noto-emoji#using-notocoloremoji)
