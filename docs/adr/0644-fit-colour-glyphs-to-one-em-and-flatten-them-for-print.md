# ADR 0644: 絵文字のカラーグリフを横組みでも 1 em に収め、入稿のために平坦にできるようにする

Status: accepted-pending

## 文脈

Golem は、`unicode-fonts` の指定に一致した絵文字を、一つの正立した箱に置き、カラーグリフとして PDF に描く（[root ADR 0549](0549-compose-pdf-fonts-by-unicode-class.md)）。
CBDT と sbix のビットマップは画像として（[root ADR 0594](0594-draw-bitmap-emoji-in-pdf.md)）、COLR は輪郭のパスか画像として描く（[root ADR 0596](0596-draw-colr-glyphs-in-pdf.md)）。
この ADR は、入稿の前に確かめて見つかった三つの問題を扱う。
一つめは、横組みの絵文字が 1 em より広く組まれ、和文の字詰めの格子からずれることである。
二つめは、絵文字のカラーグリフが sRGB の色と透明を持つため、PDF/X-1a や GWG のような CMYK を前提にした入稿の規定で指摘されることである。
三つめは、Golem の `preflight` が、図版の外の RGB を見逃すことである。

## 調査した事項

確かめたコミットは、local main の `fde8d3a8a09349fc964e661af696e83e27c65414` である。
fixture は、noto-emoji 2.057 の Noto Color Emoji（CBDT）と Noto-COLRv1、harfbuzz のテストの TwemojiMozilla.subset.ttf（COLR v0、㊗ と ㊙ の 2 字）、macOS の Apple Color Emoji（sbix、比較のためだけに使い、リポジトリには入れない）である。
出力インテントは Japan Color 2001 Coated である。
四つのフォント、横組みと縦組み、9pt と 20pt の本文の組み合わせで 16 の PDF を `golem build` で作り、どの PDF にも白地の段落と色の地の段落を組んだ。

### 横組みの幅

- Noto Color Emoji の 😀 と 🍣 と 👍 は、どれも CBDT のストライク ppem 109 に、幅 136、高さ 128 の画素の画像を持ち、hmtx の送りは 2550/2048 em（1.2451 em）である。
- 横組みの 20pt の本文では、画像は 24.9541 × 23.4862pt に描かれ、送りは 1 字 24.9023pt である。
  行は絵文字一字ごとに 0.245 em 伸び、画像は次の字に 0.052pt 重なる。
- 縦組みで正立する字は、画像が 1 em に縮められ、送りは 1 em である。
  sbix の Apple Color Emoji は、横組みの 20pt でも画像が 20 × 20pt、送りが 1 em だった。
- 大きさは、ストライクの画素を ppem で割って決める（<https://github.com/tett23/golem/blob/fde8d3a8a09349fc964e661af696e83e27c65414/modules/golem-typeset/src/Golem/Typeset/ColourGlyph.hs#L218-L227>）。
  縮めるのは、縦組みで正立する字だけである。
- 横組みの送りは、次の三つの決めごとによる。
  [root ADR 0549](0549-compose-pdf-fonts-by-unicode-class.md) の「実装すること」は、横組みの進み量にシェイピングの結果を使うと決めている。
  [root ADR 0594](0594-draw-bitmap-emoji-in-pdf.md) の「実装すること」は、横組みではシェイピングの送りを使うと決めている。
  [root ADR 0629](0629-place-colour-bitmap-glyphs-in-vertical-writing.md) の「実装すること」は、横組みの置き方を変えないと決めている。
  したがって、この振る舞いは実装の誤りではない。
- 縦組みで横に倒して組む字は、横組みの箱を字の行列で写し、縮めない（[root ADR 0629](0629-place-colour-bitmap-glyphs-in-vertical-writing.md)）。
- HarfBuzz（4cbeba18e の src/OT/Color/CBDT/CBDT.hh:1001-1008）は、送りを hmtx から取り、画像の範囲を CBDT の値の upem/ppem 倍で出す。
  ブラウザで同じ幅になるかは、確かめていない。

### 入稿の規定での指摘

- 絵文字のカラーグリフの色は、どの種類も sRGB の ICCBased である（CBDT は、基底が sRGB の ICCBased の Indexed）。
  CBDT と sbix の画像と、COLR v1 の一部の字（Noto-COLRv1 では、cmap の基底グリフ 1469 個のうち 477 個）の画像は、半透明の画素を持つ SMask を持つ。
  ベクトルで描く COLR のグリフは、不透明で SMask を持たない（docs/specifications.md の「PDF のカラーグリフ」）。
  ExtGState の透明、透明のグループ、ページの `/Group` は無い。
- 画像の実効の解像度は、CBDT が 392 ppi 以上、sbix が 576 ppi 以上、COLR v1 の画像が 600 ppi だった。
- Golem の `preflight --marks japanese` は、16 の PDF のすべてでエラーも警告も出さず、PDF/X-4 の検査（G09014）も通った。
- Acrobat のプリフライトの結果は、次のとおりである（CBDT と COLR v1 の横組みの 9pt で確かめた。COLR v0 と sbix は確かめていない）。

  | プロファイル | CBDT | COLR v1 |
  | --- | --- | --- |
  | PDF/X-4 への準拠 | 指摘なし | 指摘なし |
  | PDF/X-1a への準拠 | デバイスに依存しない色 9、透明（画像のソフトマスク）9 | デバイスに依存しない色 117、透明 6 |
  | シートフィードオフセット（CMYK）（GWG 2015） | ICC の RGB 9 | 確かめていない |

  どのプロファイルでも、解像度の指摘は無かった。
- 日本の印刷所の入稿の手引きには、PDF/X-1a を推すもの、透明を避けるよう求めるもの、RGB を受けて印刷所で CMYK にするものがある（参考文献）。

### Golem の色の決まりと検査

- 仕様は、PDF の色をプロセスカラーに限り、例外の一つをカラーグリフの sRGB としている（docs/specifications.md の「色」の節）。
- [root ADR 0408](0408-preserve-rgb-and-distinguish-explicit-figure-recoloring.md) は、出力インテントが CMYK であることだけを理由に、RGB を CMYK にしないと決めている。
  [root ADR 0474](0474-centralize-color-conversions-with-a-fixed-approximation.md) は、色の変換を golem-color の固定の近似に集め、呼び出す側が CMYK を要して明示的に選ぶときに限り、RGB を CMYK に変えることを認めている。
  golem-color は ICC の色変換を持たない（https://github.com/tett23/golem/blob/fde8d3a8a09349fc964e661af696e83e27c65414/modules/golem-color/src/Golem/Color.hs#L109-L110）。
- `preflight` の G09008（許さない色空間の図版）は、ページの図版の一覧だけを検査する（docs/specifications.md の「golem preflight」の節）。
  G09021 は、ページの内容のストリームの C、M、Y の版に出る色を数えるが、画像は G09008 に任せて数えない。
  そのため、図版の外の sRGB の画像（絵文字のカラーグリフ）は、どの検査にも出ない。
  透明を検査するものは無い。
- golem-preflight のライブラリは、golem-color、golem-length、golem-pdf、golem-project、golem-syntax に依存し、golem-typeset には依存しない。
  検査は、書き出した PDF を読んで行う。
- 背景を塗るものは、段落スタイルの囲みの `background`、コードブロックの背景、強調と差分の帯、行の中のコードの背景、`[paths]` の `fill` である（docs/specifications.md の各節）。
  表のセルには背景を当てない。

## 実装すること

この ADR では、`unicode-fonts` の指定に一致して一つの正立した箱に置き、カラーで描くグリフを、絵文字のカラーグリフと呼ぶ。
[root ADR 0638](0638-honour-text-presentation-in-colour-emoji-and-check-composite-fonts.md) の G08139 の場合（U+FE0E を付けたが、カラーで描いた場合）も含む。
U+FE0E で輪郭のグリフを選び、通常の文字として描いたものは含まない。
`unicode-fonts` に一致しない文字の COLR のグリフ（欧文の書体の色の字など）も含まない。

### 横組みの絵文字を 1 em に収める

- 描画の範囲は、CBDT と sbix では画像を置く矩形、COLR v1 では ClipBox があればその矩形、無ければ描くパスと画像の外接矩形、COLR v0 では層のグリフの外接矩形とする。
- 横組みの絵文字のカラーグリフで、描画の範囲の幅か高さが 1 em を超えるものは、大きいほうが 1 em になるように、描画を一様に縮める。
- 横組みの絵文字のカラーグリフの送りが 1 em を超えるときは、送りを 1 em とする。
  描画の範囲が 1 em に収まるグリフは、送りだけを変え、描画は縮めない。
  送りを変えたグリフの描画は、送りの幅の中央に置き、高さの方向は、描画の範囲の中心を和文の字の仮想ボディの中心に合わせる。
- 縦組みで横に倒して組む絵文字のカラーグリフも、縮めた横組みの箱を字の行列で写す。
- 送りを変えるのは、行分割と行の長さの計算の前とする。
  行分割と描画で、同じ送りを使う。
- 1 em を超えない絵文字のカラーグリフは、今と同じに組む。
- この決定で、次の部分を置き換える。
  採択するときに、それぞれのステータスに記録する。
  - [root ADR 0549](0549-compose-pdf-fonts-by-unicode-class.md) の「実装すること」のうち、横組みの進み量にシェイピングの結果を使う部分と、I4 のうち横組みの絵文字の送りにシェイピングの結果を使う部分
  - [root ADR 0594](0594-draw-bitmap-emoji-in-pdf.md) の「実装すること」のうち、横組みではシェイピングの送りを使う部分
  - [root ADR 0629](0629-place-colour-bitmap-glyphs-in-vertical-writing.md) の「実装すること」のうち、横組みの置き方と、横に倒す字を縮めない部分

### 入稿のためにカラーグリフを平坦にする

- `manifest.toml` の `[targets.pdf]` に `color-glyphs` を足す。
  値は `keep`（既定）と `flatten` である。
- `keep` は今と同じく、sRGB の色と SMask のまま描く。
- `flatten` は、絵文字のカラーグリフを CMYK にし、透明を無くして描く。
  - 色の変換は、[root ADR 0474](0474-centralize-color-conversions-with-a-fixed-approximation.md) の固定の近似で行う。
    書き手が `flatten` を選ぶことが、[root ADR 0474](0474-centralize-color-conversions-with-a-fixed-approximation.md) の、呼び出す側が明示的に選ぶ場合にあたる。
  - ベクトルで描くグリフは、パスと形のまま、塗りの色だけを CMYK にする。
  - 画像で描くグリフ（CBDT、sbix、画像にした COLR）は、600 ppi の画像にし、画素の色を CMYK にしてから、地の CMYK と合成し、SMask の無い DeviceCMYK の画像にする。
    画素の格子は、描画の範囲の左下の角にそろえる。
    CBDT と sbix の画像は、アルファを掛けた sRGB の画素を双線形で補間して 600 ppi にする。
    画像にする COLR は、はじめから 600 ppi で描く。
  - グリフの箱は、送りの幅と、和文の字の仮想ボディの高さの矩形とする。
  - 地の CMYK は、グリフの箱の全体を覆う背景のうち最も後に塗るものの色（プロセスカラーのスウォッチか、強調の帯の既定の墨の網のようなプロセスカラーの網）とし、背景が無ければ紙の白（0, 0, 0, 0）とする。
    背景は、段落スタイルの囲みの `background`、コードブロックの背景、強調と差分の帯、行の中のコードの背景、`[paths]` の一色の `fill` とする。
- `flatten` で、地の CMYK を一つに決められない絵文字のカラーグリフは、エラーにする。
  原因ごとに一つのコードを当て、グリフごとに一つ出す。
  ほかのエラーと同じく、組版を最後まで進めて diagnostics を集め、PDF は書き出さない。
  - グリフの箱が、背景の端にかかる。
  - グリフの箱の下に、図版、グラデーションの塗り、ほかのグリフの描画が重なる。
  - 地が特色のスウォッチである。
- pdf-screen の `[targets.pdf-screen]` は `color-glyphs` を受け付けず、今の規則のとおり未知のキーになる。
- `golem preflight` は、`[targets.pdf]` の `color-glyphs` を読み、その値で PDF を組んでから検査する。
  `[targets.*]` の有無を見ない今の決まりは変えない。

### `preflight` で図版の外の色と透明を検査する

- 新しい検査 `page-image-color-space` を足す。
  ページの内容のストリームに直に置いた画像（図版の一覧に無いもの）のうち、許さない色空間のものを出す。
  許す色空間は、`image-color-space` の `allowed` をそのまま使い、新しい欄を足さない。
  Indexed の画像は、基底の色空間で判定する。
  G09008 の Indexed の扱いは、この ADR では変えない。
  重大度は、`basic` で off、`print` で warning（`cmyk` と `gray` を許す）とする。
- 新しい検査 `page-rgb-paint` を足す。
  ページの内容のストリームの塗りと線のうち、DeviceRGB、CalRGB、3 成分の ICCBased の色空間のものを出す。
  図版の Form XObject の中は G09008 の検査の対象なので、この検査では見ない。
  G09021 が数える版の色とは原因が違うので、両方を出す。
  重大度は、`basic` で off、`print` で warning とする。
- 新しい検査 `transparency` を足す。
  SMask、1 より小さい `ca` と `CA`、`normal` のほかの合成のモードを、図版とページの内容のどちらにあっても出す。
  重大度は、`basic` と `print` のどちらでも off とする。
- 三つの検査は、それぞれ新しいコードとし、仕様書の検査の表に行を足す。
  検査は、今の検査と同じく、書き出した PDF を読んで行い、golem-preflight の依存は変えない。

## 実装しないこと

- ICC のプロファイルによる色の変換。
  必要になったら、[root ADR 0474](0474-centralize-color-conversions-with-a-fixed-approximation.md) を置き換える別の ADR で決める。
- 透明の平坦化を、絵文字のカラーグリフのほか（図版の PNG のアルファ、TikZ の不透明度）に広げること。
- PDF/X-1a の出力。
- `flatten` の解像度を書き手が選ぶ欄。
- HTML と EPUB の絵文字の幅と色を変えること。

## 不変条件

- I1: 横組みの絵文字のカラーグリフの送りは、1 em を超えない。
- I2: 縮めた絵文字のカラーグリフの描画は、その字の送りと仮想ボディの高さの箱からはみ出さない。
- I3: 送りも描画の範囲も 1 em を超えない絵文字のカラーグリフの位置と大きさは、この ADR の前と同じである。
- I4: `color-glyphs = "flatten"` の PDF で、エラーの出なかった絵文字のカラーグリフは、DeviceCMYK のパスか、SMask を持たない DeviceCMYK の画像である。
- I5: `flatten` の画像の、アルファが 0 の画素の色は、地の CMYK に等しい。
- I6: `flatten` で地の CMYK を一つに決められない絵文字のカラーグリフは、それぞれ原因のコードのエラーをちょうど一つ出し、PDF は書き出されない。
- I7: `keep` の PDF の画像の絵文字のカラーグリフは、`print` の設定の `preflight` で `page-image-color-space` の警告になる。
- I8: 送りか描画の範囲が 1 em を超える絵文字のカラーグリフを含まず、`color-glyphs` を書かない本の PDF は、この ADR の前と同じである。

| 入力 | 期待 | 不変条件 |
| --- | --- | --- |
| 横組みの Noto Color Emoji の 😀（送り 1.245 em） | 送り 1 em、描画が箱に収まる | I1, I2 |
| 横組みの Apple Color Emoji の 😀（送り 1 em） | 今と同じ | I3 |
| 縦組みで正立する Noto Color Emoji の 😀 | 今と同じ | I3 |
| 縦組みで横に倒す Noto Color Emoji の 😀 | 縮めた横組みの箱を写す | I2 |
| U+FE0E で輪郭のグリフを選んだ ☺︎ | 今と同じ | I3 |
| 行長にちょうど収まる、絵文字を含む行 | 1 em の送りで収まる | I1 |
| `flatten` で白地の CBDT の 😀 | SMask の無い CMYK の画像、透明だった画素は (0,0,0,0) | I4, I5 |
| `flatten` で `background` のある段落の 😀 | 透明だった画素は背景の CMYK | I4, I5 |
| `flatten` でベクトルの COLR の ㊗ | CMYK のパス | I4 |
| `flatten` で背景の端にかかる 😀 | エラー一つ | I6 |
| `flatten` で図版に重なる 😀 | エラー一つ | I6 |
| `flatten` で特色の背景の 😀 | エラー一つ | I6 |
| `keep` の PDF を `print` の設定で検査 | `page-image-color-space` の警告 | I7 |
| 1 em を超える絵文字のカラーグリフを含まず、`color-glyphs` を書かない本 | 今と同じ | I8 |
| 送りが 1.1 em で描画が 0.9 em の絵文字 | 送り 1 em、描画は縮めない | I1, I2 |

## 受けいれ条件

- A1: I1 から I8 のテストが通る。
- A2: 仕様書、diagnostics の一覧、マニュアルの入稿の節に、横組みの 1 em、`color-glyphs`、三つの検査を書く。
  仕様書の、横組みの絵文字の箱にシェイピングで得た量を使うという記述と、字幅にシェイピングの結果をそのまま使うという記述、回した画像を縮めないという記述を直す。
  雛形の `preflight.toml` のコメントに、三つの検査の `print` の値を書き写す。
- A3: `flatten` の PDF を Acrobat の PDF/X-4 と PDF/X-1a のプリフライトにかけ、絵文字のカラーグリフについて、デバイスに依存しない色と透明の指摘が無いことを確かめる。
- A4: 採択のときに、[root ADR 0549](0549-compose-pdf-fonts-by-unicode-class.md)、[0594](0594-draw-bitmap-emoji-in-pdf.md)、[0629](0629-place-colour-bitmap-glyphs-in-vertical-writing.md) のステータスに、置き換える部分を記録する。

## テスト設計

- I1 から I3、I8：golem-driver の PDF のテストで、内容のストリームの行列と送りを確かめる。
- I4 から I6：golem-driver の PDF のテストで、画像の辞書、画素、diagnostics を確かめる。
- I7：golem-preflight のテストで確かめる。
- A3：Acrobat を手で動かし、結果を記録する。
- テストの名前は `root ADR 0644 I1: …` の形にする。

## トレードオフ

- 横組みの絵文字を 1 em に縮めると、Noto Color Emoji の絵文字は今より約 2 割小さくなり、ブラウザで同じフォントを組んだときの幅とも変わる。
  縮めないと、和文の行が字詰めの格子からずれる。
- `flatten` を既定にすれば、どの印刷所にもそのまま入稿できる。
  しかし、画面で見る PDF の色と透明が失われ、地の色を決められない組み方がエラーになる。
  既定は今のままとし、書き手が選ぶ形にする。
- 色の変換を [root ADR 0474](0474-centralize-color-conversions-with-a-fixed-approximation.md) の固定の近似で行うと、出力インテントの色とは合わない。
  ICC のプロファイルで変換すれば合うが、ICC の読み取りと変換を新しく実装することになり、[root ADR 0474](0474-centralize-color-conversions-with-a-fixed-approximation.md) の決定も変える。
  まず固定の近似で入稿できる形を作り、色の合いが問題になったら別の ADR で ICC を決める。

## 参考文献

- OpenType specification, CBDT, CBLC, sbix, COLR.
- ISO 15930-7:2010（PDF/X-4）、ISO 15930-4:2003（PDF/X-1a）。
- 解説の記事：
  - Adobe, PDF プリセットの解説, https://www.adobe.com/jp/jos/designmagazine/howto/print/pdf_preset.html
  - JAGAT, https://www.jagat.or.jp/past_archives/content/view/2517.html
- 印刷所の入稿の手引き：
  - グラフィック, https://www.graphic.jp/popup/data_guide/data_submission/smart_check/alert_and_point
  - ねこのしっぽ, https://www.shippo.co.jp/neko/making/word2pdf.shtml
  - 太陽出版, https://www.taiyoushuppan.co.jp/doujin/howto/data.php
