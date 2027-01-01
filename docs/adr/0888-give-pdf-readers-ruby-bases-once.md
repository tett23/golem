# ADR 0888: PDF のルビは、親文字だけを読み上げのソフトに渡す

Status: superseded-pending [{"part":"「`\"base\"` の PDF」の節と、不変条件の I1 と I2（PDFKit が親文字を渡さないルビ）","by":["docs/adr/0891-keep-readings-where-pdfkit-drops-the-ruby-base.md"],"kind":"replace"}]

## 文脈

メンテナーは、2026-12-31 に、『蟹工船』の PDF をプレビュー.app で開いて VoiceOver で聞いた。
字の抜けはなかったが、ルビのある語は二回読まれた。
「蝸牛」に「かたつむり」と振った所では、親文字と読みが続けて読まれる。

この ADR では、親文字と読みの両方が読み上げられることを**二重読み**と呼ぶ。
二重読みは、ふりがなの多い本ほど文を聞き取りにくくする。

Golem は、ルビを `Ruby` の構造の要素にし、親文字を `RB`、読みを `RT` に入れる（[root ADR 0183](0183-tagged-pdf-and-pdf-a.md)）。
0183 は、読む順を親文字、読みの順と決めたが、二重読みは扱っていない。
[ロードマップ](../roadmap.md) の「タグ付き PDF の読み上げ」は、読み上げのソフトでの確かめを残している。

## 調査した事項

コードは origin/main の [9563e94](https://github.com/tett23/golem/commit/9563e94729c0d8895a374d3b658ae9cc7af9d80f) で読んだ。
PDF は、手元の `golem` 0.1.0-rc4 で組み、2026-12-31 に macOS 27.0 で調べた。

### Golem が書くタグ

『蟹工船』の PDF の構造の木では、`Ruby` の子が `RB`、`RT` の順に並ぶ。
`RB` は親文字の印付きの内容だけを、`RT` は読みの印付きの内容だけを指す。
0183 が決めたとおりであり、タグの誤りは見つからなかった。

### プレビュー.app が VoiceOver に渡すもの

プレビュー.app の代わりに、同じ PDFKit の `PDFView` を自作の小さなプログラムに置き、支援技術に公開される要素を列挙した。
VoiceOver は動かしていない。
プレビュー.app も同じ要素を公開するというのは推測だが、メンテナーが聞いた結果と一致する。

PDFKit は、`Ruby` を一つのグループにし、その中に親文字と読みを別々の `AXStaticText` として置いた。
どちらがルビの読みかを示す値は、調べた属性（役割、ラベル、題、ヘルプ、値）にはなかった。
小さい字の読みには、字の間に空白が入ることもあった（「サイド」が `サ イ ド` になる）。

次に、一ページの PDF のタグを書き換えて、公開される要素の変化を調べた。

| 書き換え | PDFKit が公開した要素 |
| --- | --- |
| `Ruby` に、読みの `ActualText` か `Alt` を付ける | 親文字と読み |
| `RB` に、読みの `ActualText`、`Alt`、`E`、または空の `ActualText` を付ける | 親文字と読み |
| `RT` に、空の `ActualText`、空白の `ActualText`、または空の `Alt` を付ける | 親文字と読み |
| 内容のストリームで、親文字か読みを `ActualText` の `Span` で囲む | 親文字と読み |
| `RT` を `Private`、`NonStruct`、`RP` に変える | 親文字と読み |
| 読みの字形をアーティファクトにし、`RT` を消す | 親文字だけ |
| 読みの字形をアーティファクトにし、`RT` に読みの `ActualText` だけを残す | 親文字だけ |

PDFKit は、字の並びに付けた `ActualText` と `Alt` を使わなかった。
PDFKit の文字の抽出が `ActualText` を使わないことは、[root ADR 0605](0605-do-not-require-ipa-extraction-from-pdfkit.md) も記録している。
調べた範囲で二重読みを防げたのは、読みの字形をアーティファクトにする方法だけだった。

### コピーと検索への影響

読みの字形をアーティファクトにしても、抽出した文字列は変わらなかった。
上の一ページの PDF から、PDFKit、PDFium、MuPDF、pdfminer.six の四つで抽出し、書き換えの前後が一致することを確かめた。
Poppler と Acrobat Reader では確かめていない。
PDFKit の検索では、親文字の「蝸牛」も、読みの「かたつむり」も、前と同じく一件ずつ見つかった。

一方、`ActualText` で文字を置き換える案は、抽出の結果を変えた。
親文字を囲む `Span` に読みの `ActualText` を付けると、PDFium と MuPDF の結果から「蝸牛」が消えた。

### 規格

PDF/X-4 は、構造の木とアーティファクトの分け方を印刷の条件にしていない（私見。規格の本文は、この ADR のためには読んでいない）。

PDF/UA-1 は、すべての内容をタグ付けするか、アーティファクトにすることを求める（0183 の「文脈」）。
原稿にある読みをアーティファクトにしてよいかは、確かめられなかった。
PDF Association の Matterhorn Protocol、Tagged PDF Best Practice Guide、Well-Tagged PDF は、サイトが自動の取得を拒んだので本文を読めていない。
検索結果に出た Well-Tagged PDF の抜粋では、`Ruby` は `RB` と `RT` を一つずつ持ち、`RT` の `ActualText` は省かれた読みの字を補うために使う。
読みの字形をアーティファクトにした PDF は、veraPDF でも検査していない。

### 読み上げの要求をまとめた文書

W3C の *Text-to-Speech Rendering of Electronic Documents Containing Ruby*（2026-04-25 のノートの草案）は、HTML と EPUB のルビの読み上げを扱う。
この文書は、読み上げのソフトの多くが二重読みしか持たないとし、読み方ごとに次の得失を挙げる。

| 読み方 | ふりがな | 義訓（親文字と違う意味の語を読みに振るもの） |
| --- | --- | --- |
| 両方 | 害がある | 妥当 |
| 読みだけ | アクセントを失い、助詞の「は」と「へ」の読み分けを誤りやすい | 親文字の意味が伝わらない |
| 親文字だけ | 読み上げのソフトの辞書しだいで、読み誤る | 著者の読みが伝わらない |

『蟹工船』の原稿には、`[ruby 読み: 親文字]` の形のルビが 814 個ある。
そのうち読みが片仮名だけのものは 22 個で、「船腹（サイド）」「海霧（ガス）」のような義訓や当て字と、「硝子（ガラス）」「独逸（ドイツ）」のようなふつうの読みが混ざっていた。
字の種類だけでは、義訓とふりがなを分けられない。

### HTML と EPUB

HTML と EPUB は、`<ruby>蝸牛<rp>（</rp><rt>かたつむり</rt><rp>）</rp></ruby>` を書く。
これは HTML の標準の書き方で、読みを `rt` で示している。

WebKit は、読みに専用の副役割 `AXRubyText` を付けて公開する（検索結果で読んだ WebKit の変更の記録による）。
そのため、読み上げのソフトは、読みを親文字と区別できる。
WebKit の課題 277990 は、親文字の辞書の読みと一致する読みを省くなど、二重読みを減らす処理を提案しているが、2024-08-12 から動きがない。
Safari や電子書籍のソフトで実際に二重読みになるかは、確かめていない。

### Golem の誤りと、読み上げのソフトの限界

以上から、原因を次のように分ける。

- Golem の誤りは見つからなかった。PDF のタグも、HTML と EPUB の要素も、標準の形である（確信度は高い）。
- PDF の二重読みは、PDFKit が `RB` と `RT` を区別せずに渡すために起こる（確信度は高い）。
- Acrobat Reader と NVDA でも二重読みになるかは、未確認である。

## 実装すること

### 読み方の設定

`manifest.toml` の `[targets.pdf]`、`[targets.pdf-screen]`、`[pdf-outputs.<name>]` に、キー `ruby-speech` を加える。

```toml
[targets.pdf]
ruby-speech = "base"
```

| 値 | 意味 |
| --- | --- |
| `"base"` | 親文字だけを読み上げの対象にする |
| `"both"` | 親文字と読みの両方を対象にする。今の PDF と同じ |

キーを省いたときの値は、適合の宣言で決まる。

- `pdfa` も `pdfua` も宣言していない PDF では `"base"` とする。
- `pdfa` か `pdfua` を宣言した PDF では `"both"` とする。

`pdfa` か `pdfua` を宣言した PDF に `ruby-speech = "base"` を書けば、新しいコードのエラーとし、PDF を書かない。
読みをアーティファクトにした PDF が適合すると確かめられていないので、Golem は適合の宣言と組み合わせない。
コードの番号は、実装のときに空いている番号を取る。
メッセージは「pdfa か pdfua を宣言した PDF では、ruby-speech に "base" を書けません」とし、位置は `ruby-speech` の値とする。

`"base"` と `"both"` のほかの値と、文字列でない値は、`color-glyphs` と同じく G03137 とする。
`[pdf-outputs.<name>]` でキーを省けば、`from` のターゲットに書かれた値を継承する。
どちらにも書かれていなければ、継承と解除を適用した後の適合の宣言から、上の規則で決める。
エラーの検査も、継承と解除を適用した後に行う。

### `"base"` の PDF

`"base"` では、ルビを次のように書く。

- `Ruby` と `RB` は、今のままとする。
- 読みの字形は、`Layout` のアーティファクトの中に描く。反対側の読み（`other=`）も同じとする。
- `RT` は残し、子を持たせず、読みの文字列を `ActualText` に入れる。反対側の読みがあれば、読み、空白一つ、反対側の読みの順につなぐ。

`RT` を残すのは、構造をたどるソフトが、読みと親文字の対応を引けるようにするためである。
`RT` の `ActualText` を読むソフトでは、二重読みが残る。

描画では、読みの葉を決めている所（[Draw.hs#L2771](https://github.com/tett23/golem/blob/9563e94729c0d8895a374d3b658ae9cc7af9d80f/modules/golem-typeset/src/Golem/Typeset/Draw.hs#L2771)）で葉を無しにすれば、今の仕組みが読みをアーティファクトにする。
構造の木では、`RT` を作る所（[Japanese.hs#L1199](https://github.com/tett23/golem/blob/9563e94729c0d8895a374d3b658ae9cc7af9d80f/modules/golem-layout/src/Golem/Layout/Japanese.hs#L1199)）から読みの文字列を渡す。

### 文書

- [仕様書](../specifications.md) の「タグ付き PDF」の表のルビの行とアーティファクトの表、「PDF/A と PDF/UA の宣言」「画面で読む PDF」「名前付き PDF」の節に、この決定を書く。
- 仕様書に、VoiceOver とプレビュー.app の組み合わせでは、`"both"` のルビが二重読みになることを書く。
- ロードマップの「タグ付き PDF の読み上げ」のルビの項を、確かめた組み合わせと残った組み合わせに合わせて直す。

## 実装しないこと

- HTML と EPUB の出力を変えること。`rt` に `aria-hidden` を付ければ読みを隠せるが、読みを区別できるソフトの選択まで奪う。
- 義訓だけを両方読ませる記法。意味論の IR とプラグインの ABI の変更が要るので、求めが出てから別の ADR で決める。
- 読みだけを読ませる値。
- 圏点の読み上げ。印は今もアーティファクトで、二重読みにならない。
- PDFKit、VoiceOver、WebKit の側の修正。

## 型とデータ構造

golem-project の PDF の設定に、読み方の型を加える。

```haskell
data RubySpeech = SpeakRubyBase | SpeakRubyBoth
```

設定の値は `Maybe RubySpeech` として読み、適合の宣言と合わせて `RubySpeech` に決めてから組版に渡す。
構造の木の `StructElem` は、すでに `ActualText` を持つので変えない。

## 不変条件

- I1: `"base"` の PDF では、読みのあるルビごとに、`Ruby` が `RB`、`RT` の順の子を持ち、`RT` は子を持たず、その `ActualText` が原稿の読み（反対側の読みがあれば、空白一つでつないだもの）と一致する。
- I2: `"base"` の PDF では、読みの字形がすべて `Layout` のアーティファクトの中にあり、親文字の字形はすべて `RB` から引ける。
- I3: `"both"` の PDF は、構造の木とページの内容が、この ADR の前と一致する。
- I4: `"base"` と `"both"` の PDF は、字形の位置と色が一致し、Poppler の `pdftotext` で抽出した文字列も一致する。
- I5: キーを省いた PDF は、`pdfa` も `pdfua` も無ければ `"base"` と、どちらかがあれば `"both"` と書いた PDF と、文書 ID、インスタンス ID、日時を除いて一致する。
- I6: `pdfa` か `pdfua` の宣言と `"base"` を合わせて書いた本は、エラーになり、PDF を書かない。
- I7: `ruby-speech` は、HTML、EPUB、プレーンテキストの出力を変えない。

| 入力 | 期待 | 不変条件 |
| --- | --- | --- |
| ルビの無い段落 | `"base"` と `"both"` で構造の木が一致する | I3, I4 |
| 読みのあるルビ一つ | `RT` が `ActualText` だけを持つ | I1, I2 |
| 読みの無い区切り | `Ruby` を作らず、親文字は親の要素に入る | I1, I2 |
| 隣り合うルビを一つのグループルビに組み直したもの | `Ruby` は一つで、`ActualText` はつないだ読み | I1 |
| `other=` のあるルビ | 二つの読みの字形がアーティファクトになり、`ActualText` は空白でつないだ読み | I1, I2 |
| 親文字に参照かリンクを含むルビ | `RB` の中の `Reference` と `Link` は変わらない | I2 |
| 読みに圏点のあるルビ | `ActualText` は読みだけで、圏点の印を含まない | I1, I2 |
| `pdfua = "1"` で、キーを省いた本 | `"both"` になる | I5 |
| `pdfua = "1"` の `pdf` を継承し、`pdfua = "none"` を書いた名前付き PDF | `"base"` になる | I5 |
| `pdfua = "1"` と `ruby-speech = "base"` | エラー | I6 |

## 受けいれ条件

- A1: 組んだ『蟹工船』の PDF を `PDFView` に置くと、公開される文字の要素に、ルビの親文字が一度ずつ現れ、読みが現れない。
- A2: プレビュー.app と VoiceOver で『蟹工船』の最初のページを聞き、ルビの語が一度だけ読まれる。
- A3: プレビュー.app で、親文字と読みのどちらでも検索でき、ルビを含む行のコピーがこの ADR の前と一致する。
- A4: Acrobat Reader で A2 と A3 と同じことを試し、結果を記録する。二重読みが残っても、この ADR は受けいれる。
- A5: CI の `verapdf` ジョブが、`conformance` の fixture を今までどおり PDF/A-2a と PDF/UA-1 に適合とする。

## テスト設計

- `root ADR 0888 I1`、`I2`：表の入力を横組みと縦組みで組み、構造の木と内容のストリームを読んで照らす。
- `root ADR 0888 I3`、`I5`、`I7`：同じ原稿を設定だけ変えて組み、出力を比べる。`"both"` は、この ADR の前に作った参照とも比べる。
- `root ADR 0888 I4`：二つの PDF の字形の列と、`pdftotext` の出力を比べる。
- `root ADR 0888 I6`：宣言と値の組み合わせをすべて並べ、diagnostic と PDF の有無を照らす。
- `root ADR 0888 A1`：macOS の実機で、`PDFView` の要素を列挙するスクリプトを動かし、記録を `docs/research/` に置く。
- `root ADR 0888 A2`、`A3`、`A4`：メンテナーが聞くか、画面で操作して確かめ、結果をロードマップに反映する。
- `root ADR 0888 A5`：CI の `verapdf` ジョブの結果を見る。

字形の描画は変わらないので、見た目の参照は変わらない見込みである。
ルビのある PDF のバイト列は変わるので、PDF のハッシュの参照は作り直す。

## トレードオフ

`"base"` では、著者が振った読みがプレビュー.app の VoiceOver に伝わらない。
「船腹（サイド）」は、親文字の読みだけになる。
人名や難しい漢字は、読み上げのソフトが読み誤ることもある。
それでも既定にするのは、ふりがなの二重読みが文の聞き取りを妨げ、『蟹工船』ではふりがなが義訓よりはるかに多いからである（私見）。
義訓を聞かせたい本は、`"both"` を選べる。

原稿の内容をアーティファクトにするのは、タグ付き PDF の考えかたからは外れうる。
この弱さがあるので、適合を宣言する PDF には使わない。
その結果、支援技術のために PDF/UA を宣言した本では、二重読みが残る。
規格の本文で許されると確かめられれば、後の ADR でこの制限を外せる。

次の案は退けた。

- **今のままにし、限界を仕様書に書くだけにする**：タグは正しいままで、将来 PDFKit が直れば自然に解決する。しかし、macOS の標準のソフトで読みにくい状態が、いつまで続くか分からない。
- **`ActualText` か `Alt` で一方だけを渡す**：PDFKit が使わないので、二重読みは直らない。親文字を置き換える形では、ほかのソフトで親文字を検索できなくなる。
- **読みだけを渡す**：親文字をアーティファクトにすればできる。しかし、PDFKit は読みの字の間に空白を入れることがあり、助詞とアクセントの誤りも増える。
- **`RT` を消す**：構造から読みが失われる。残しても PDFKit の結果は変わらない。
- **読みの字の種類で、義訓を見分ける**：「硝子（ガラス）」のようなふつうの読みと、「船腹（サイド）」のような義訓を分けられない。

## 参考文献

- [root ADR 0183](0183-tagged-pdf-and-pdf-a.md)、[root ADR 0511](0511-ruby-with-one-reading-and-index-levels-by-name.md)、[root ADR 0605](0605-do-not-require-ipa-extraction-from-pdfkit.md)、[root ADR 0689](0689-build-multiple-named-pdf-outputs.md)
- W3C. *Text-to-Speech Rendering of Electronic Documents Containing Ruby: User Requirements*. Group Note Draft, 2026-04-25. https://www.w3.org/TR/2026/DNOTE-ruby-tts-req-20260425/
- WebKit Bugzilla. *277990: AX: Improve WebKit accessibility output of ambiguous Ruby*. https://bugs.webkit.org/show_bug.cgi?id=277990
- WebKit の変更の記録（`AXRubyInline` と `AXRubyText`）. https://lists.webkit.org/pipermail/webkit-changes/2024-October/308395.html 。検索結果の要約だけを読んだ。
- PDF Association. *Tagged PDF School*（`Ruby`、`RB`、`RT` の頁）. https://taggedpdfschool.pdfa.org/tags/RT
- PDF Association. *Well-Tagged PDF (WTPDF) 1.0*, 8.2.5.23. https://pdfa.org/wp-content/uploads/2024/02/Well-Tagged-PDF-WTPDF-1.0.pdf 。検索結果の抜粋だけを読んだ。
