# ADR 0382: 図版のページ範囲、回り込み、キャプションを指定する

Status: superseded-pending [{"part":null,"by":[],"kind":"note","note":"パスの型は、パスとボックスモデルを決めた ADR で決めた。図版の輪郭の書き方と輪郭に沿う回り込みは別の ADR で決める"},{"part":"輪郭の指定","by":["docs/adr/0464-wrap-text-along-figure-outlines.md"],"kind":"supplement"},{"part":"実装すること","by":["docs/adr/0509-details-of-figure-extent-and-captions.md"],"kind":"replace"},{"part":"不変条件","by":["docs/adr/0509-details-of-figure-extent-and-captions.md"],"kind":"replace"},{"part":"テスト設計","by":["docs/adr/0509-details-of-figure-extent-and-captions.md"],"kind":"replace"}]

## 文脈

本の部品の拡張のうち、書き手が必要とする「図版とキャプションの拡張」の扱いを決める。

## 調査した事項

ロードマップの「本の部品の拡張」は「図版とキャプションの拡張」を v1.0.0 の対象に挙げている。

## 実装すること

複数ページの図は指定した境界で画像を順に切り出す。
見開き図は綴じ側で二分し、裁ち落とし指定なら塗り足し境界でクリップする。
キャプションを上、下、横から選び、揃えと画像との空きを指定する。
図番号と題には別々の文字スタイルを当てる。
輪郭指定を受け付ける段階にはパスの実装が必要である。
矩形図版とキャプションを先に実装できるが、この提案を実装済みとする条件には次の輪郭処理も含める。
パスの実装後は行帯と輪郭の交差区間を本文幅から差し引く。

図版の引数 caption-position は above、below、side、caption-align は start、center、end、caption-gap は非負の寸法とする。
ページ範囲は split（上下に分割）、spread（見開き）、extent は trim（仕上がり）と bleed（塗り足し）を選ぶ。
負の空きや両立しない分割と見開きの同時指定を拒む。

## 実装しないこと

パスの記法の定義は [ロードマップの「パス」](../roadmap.md#irabiレイアウトエンジンの基盤) で扱う。
その提案の番号はまだ決まっていない。

## 不変条件

1. 見開きに切り分けた左右の原画像範囲の和集合は指定した原画像範囲と一致し、内部は重ならない。

| 境界の入力 | 期待する結果 |
| --- | --- |
| 見開き図 | 原画像を重複なく2分 |
| 空き0 | 箱同士が接する |
| 輪郭と交差しない行 | 全幅 |

## テスト設計

- `inv1_figure_extent_and_captions_property` で次の述語を検査する。見開きに切り分けた左右の原画像範囲の和集合は指定した原画像範囲と一致し、内部は重ならない。
- `inv1_figure_extent_and_captions_case_1` は「見開き図」を入力とし、「原画像を重複なく 2 分」を確かめる。
- `inv1_figure_extent_and_captions_case_2` は「空き 0」を入力とし、「箱同士が接する」を確かめる。
- `inv1_figure_extent_and_captions_case_3` は「輪郭と交差しない行」を入力とし、「全幅」を確かめる。

## トレードオフ

輪郭の回り込みにはパスとの交差を各行で計算する費用がかかる。

## 参考文献

- [Golem のロードマップ「本の部品の拡張」](../roadmap.md)
- [golem-driver ADR 0010](../golem-driver/adr/0010-caption-style.md)
- [golem-driver ADR 0005](../golem-driver/adr/0005-pdf-wrapped-figures.md)
- [golem-pdf ADR 0004](../golem-pdf/adr/0004-crop-marks-and-bleed.md)
- [golem-layout ADR 0004](../golem-layout/adr/0004-wrapped-figures.md)
