# Golem suite のスライド

Golem suite を紹介する、エンジニア向けの勉強会のスライドである。
30 分ほどの発表を想定した 33 枚を、16:9 の横長の判型に一枚ずつ組む。
スライドの専用の機能は使わず、本と同じ原稿、スタイル、マスターページで組んでいる。

- [画面用の PDF](editions/golem-suite-slides.pdf)
- [表紙のプレビュー](previews/01-title.png)

## 組み方

判型は `style.toml` の `[page]` に寸法で書いた 320mm × 180mm である。
原稿の `slides.gm` は、スライドの終わりごとに `@page-break` で改ページし、次のスライドのマスターページを `@master` で選ぶ。
マスターページは表紙の `title`、章の扉の `section`、本文の `content` の三つである。

背景は `art/` の三つの SVG で、マスターページの画像のフレームに置く。
フレームは本文より先に描くので、背景の上に字が重なる。
SVG の色は sRGB のまま PDF に書かれるので、グラデーションの色は CMYK に変わらない。

白い字は、段落スタイル `body` の正規表現スタイル `.+` で、すべての字に文字スタイル `on-dark` を当てて塗る。
ほかの段落スタイルは `body` を引き継ぐので、見出しと表のセルも白くなる。
小見出しの上の英字や参考文献のように色を変えたい段落スタイルは、自分の `regex-styles` で並びを置き換える。
角の丸い枠は、段落スタイルの囲み（`background`、`border`、`border-radius`）である。

## 作り直す

このディレクトリで次を実行する。

```sh
./build.sh
```

`build.sh` は、`fonts/` か `icc/` が無ければ `prepare-fonts.sh` でマニュアルのフォントと ICC プロファイルを写し、`golem build --target pdf --target pdf-screen` を実行する。
画面用の PDF は `build/pdf-screen/`、印刷用の PDF は `build/pdf/` に書かれる。
別の Golem を使う場合は `GOLEM=/path/to/golem ./build.sh` とする。
フォントはどれも SIL Open Font License 1.1 である。

Aleph の画面を載せる二枚（「原稿とプレビュー」と「フォントの見本と字形」）は、まだ画面を撮っていないので、差し込む画面を書いた枠を置いている。
