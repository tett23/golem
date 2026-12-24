# ADR 0791: 柱に写した見出しの式を保つ

Status: accepted-pending

## 文脈

見出しに書いた数式は、柱では TeX の原文になる。
見出し `題の[tcy: SM]と[math: A \cap B]` の柱には、`題のSMとA \cap B` と出る。
目次と `[ref-title]` は同じ見出しの式を保つので、式を失うのは柱だけである。

見本の数学の本には、`有限体 [math: \mathbb{F}_p]` のように数式を持つ見出しがある。
このような見出しを柱に出すと、読者は TeX の命令を読むことになる。
そこで、[root ADR 0789](0789-read-inline-markup-in-index-terms.md) の共通の決まりを柱にも当てる。

## 調査した事項

確かめたのは、main のコミット `14947a091` のソースと、手元の `golem 0.1.0-rc4` で作った縦組みの PDF である。

- 柱は、見出しの題を `inlineText` で字にして組む（[Heads.hs の 128 行め](https://github.com/tett23/golem/blob/14947a09163a9814427fe6f2ce3b6164a82f4268/modules/golem-typeset/src/Golem/Typeset/Flow/Heads.hs#L128)）。
  柱の一行は `Text` であり（[同 104 行め](https://github.com/tett23/golem/blob/14947a09163a9814427fe6f2ce3b6164a82f4268/modules/golem-typeset/src/Golem/Typeset/Flow/Heads.hs#L104)）、描く関数も `Text` を受ける（[Draw.hs の 2717 行め](https://github.com/tett23/golem/blob/14947a09163a9814427fe6f2ce3b6164a82f4268/modules/golem-typeset/src/Golem/Typeset/Draw.hs#L2717)）。
- 番号つきの柱は、[root ADR 0463](0463-title-formats-for-numbered-headings-and-captions.md) の題の書式を字として組む。
  本文の見出しは、同じ書式を `formatTitle` でインラインのまま組む（[同 143 行め](https://github.com/tett23/golem/blob/14947a09163a9814427fe6f2ce3b6164a82f4268/modules/golem-typeset/src/Golem/Typeset/Flow/Heads.hs#L143)）。
- 柱は、縦組みの本でも横書きである（[仕様書の 6252 行め](https://github.com/tett23/golem/blob/14947a09163a9814427fe6f2ce3b6164a82f4268/docs/specifications.md#L6252)）。
- 柱はマスターページに属する PDF の要素である。
- 目次などへの写しは、`withoutAnchors` で索引の印とチャネル項目を除き、リンクを中の字にする（[IR.hs の 1159 行め](https://github.com/tett23/golem/blob/14947a09163a9814427fe6f2ce3b6164a82f4268/modules/golem-doc/src/Golem/Doc/IR.hs#L1159)、[root ADR 0145](0145-title-copies-drop-anchor-inlines.md)）。
  この関数は注を除かない。

## 実装すること

柱の `heading.<l>.short`、`heading.<l>.numbered`、柱の書式の見出しの差し込みは、見出しのインラインを保って組む。

見出しのインラインは、次のとおりに変えて柱へ写す。

| 見出しのインライン | 柱 |
| --- | --- |
| 数式、`tikz`、強調、圏点、色、文字スタイル | そのまま組む |
| 正立、縦中横 | 横書きの普通の字 |
| ルビ | 親文字だけ |
| リンク | 中の字 |
| 脚注、傍注、章末注、索引の印、チャネル項目 | 出さない |
| 改行 | 今と同じく出さない |

ルビを親文字だけにするのは、柱が本文より小さく、読みを添える場所が無いためである。

番号つきの題は、題の書式を `formatTitle` で組み、`{title}` の位置に見出しのインラインを置く。
`{meta.title}` などの `manifest.toml` の文字列と、`style.toml` の書式の文字は、字のまま組む。

柱の文字スタイルは外側に当て、見出しに書いた文字スタイルを内側に当てる。

柱が空かどうかと、前後の空白を除く範囲は、`inlineText` の字で判定する。
柱の位置と揃えは今の規則で決め、行の幅には式を組んだ幅を使う。

高い数式を柱に置いても、柱の位置は動かさず、版面も変えない。
柱から見出しを短く出したいときの別の題は、この ADR では足さない。

## 実装しないこと

- `manifest.toml` の題に、表示用の式の欄を足さない。
  題の式が要る見本は見つかっていない。
- ノンブルは変えない。
- 高い数式が版面や用紙の端に掛かることを知らせる警告は足さない。
  紙面を見れば分かるためである。
- PDF のしおりは文字列しか受けないので、今と同じく字にする。

## 型とデータ構造

```haskell
runningHeadLinesWith
  :: (HeadingInfo -> (Maybe Text, Maybe [TitlePiece]))
  -> Map Text Text -> Map [Text] Text -> Map [Text] Text
  -> RunningContent
  -> Map Int (Maybe HeadingInfo) -> [HeadingInfo]
  -> [[Inline]] -- 今は [Text]

-- 見出しのインラインを柱に写す形にする
runningHeadInlines :: [Inline] -> [Inline]
```

意味論 IR、CBOR、Emet の型は変えない。

## 不変条件

- I1: 柱のインラインを `inlineText` で落とした字は、今の柱の字に等しい。
- I2: 見出しが地の文、正立、縦中横、ルビだけからなる本の PDF は、今と同じである。
- I3: 柱に写した見出しは、注、索引の印、チャネル項目、リンク、ルビの読みを、どの深さにも含まない。
- I4: 柱に式を足しても、本文の行、頁の数、索引の頁は変わらない。
- I5: 番号つきの柱は、同じ題の書式で組んだ見出しのインラインを I3 の形にしたものに等しい。

| 入力 | 期待 | 不変条件 |
| --- | --- | --- |
| 見出しが `[math: A \cap B]` だけ | 柱に数式が出る | I1 |
| 見出しが `[upright: SM]` を含む | 柱は横書きの SM。今と同じ | I2 |
| 見出しが `[ruby 漢字: かんじ]` を含む | 柱は「漢字」。今と同じ | I2, I3 |
| `[strong: 題[note: 注]]` | 強調した「題」だけ | I3 |
| 見出しが索引の印だけ | 柱を出さない | I1, I3 |
| 行送りより高い分数を含む見出し | 本文と頁は変わらない | I4 |
| 番号つきで、題の書式が `{title}` を二度含む | 二か所とも式を保つ | I5 |

## 受けいれ条件

- A1: `有限体 [math: \mathbb{F}_p]` の柱に、TeX の命令でなく数式が出る。
- A2: 見出しに数式も強調も無い見本の PDF が、変わらない。

## テスト設計

| テストの名前 | 確かめること |
| --- | --- |
| `root ADR 0791 I1: keep the text of running heads` | インラインの種類ごとに字を比べる |
| `root ADR 0791 I2: keep books with plain headings` | 既存の golden |
| `root ADR 0791 I3: drop anchors from running heads` | 除くインラインを浅い所と深い所に置く |
| `root ADR 0791 I4: keep the pages of the body` | 高い数式の有無で版面を比べる |
| `root ADR 0791 I5: format numbered running heads` | 題の書式と区切りの組み合わせ |

## トレードオフ

見出しに強調、色、数式を持つ本では、柱の見た目が変わる。
どの見本が変わるかは、実装のときに PDF を比べて確かめる。
強調を柱に出したくない書き手には、切り替える設定が無い。
目次が同じ強調を保っているので、柱だけ別の規則にはしない。

## 参考文献

なし
