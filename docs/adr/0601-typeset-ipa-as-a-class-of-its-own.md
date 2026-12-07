# ADR 0601: IPA を和文でも欧文でもない文字の種類として組む

Status: accepted-pending

## 文脈

[root ADR 0597](0597-typeset-complex-ipa-in-pdf.md) は、IPA の補助記号とタイバーを PDF に組む方法を決めた。
ただし、IPA の文字をどの文字の種類として扱うかは決めていない。

今の Golem では、IPA の文字は和文として扱われる。
そのため、IPA の文字には和文のフォントが当たり、文字のあいだで行が分かれる。
0597 の実装のブランチは、IPA の文字を欧文に含めて、この問題を避けようとした。
しかし、文字の種類を参照実装と照らすテストが落ちた。
また、欧文に含めると、欧文の分綴と欧文のフォントの選択も IPA に当たる。

メンテナーは、2026-12-07 に、IPA を和文でも欧文でもない文字の種類として扱うと決めた。
この ADR は、その文字の種類の範囲、フォント、行分割、字間を決める。

## 調査した事項

手元の main（abf25bac1f3cf6762191999bd57472e9a01a9efe）で、次のことを確かめた。
このコミットは、まだ GitHub に push していない。

- 文字の種類は `CharClass` で、JLReq の文字クラスに対応する 14 の構成子と、欧文の `Western` からなる（[CharClass.hs#L29-L45](https://github.com/tett23/golem/blob/abf25bac1f3cf6762191999bd57472e9a01a9efe/modules/golem-unicode/src/Golem/Unicode/CharClass.hs#L28-L44)）。
  欧文の種類は `Western` の一つだけである。
- `charClass` は、ASCII、U+00A0 から U+024F まで、U+0370 から U+04FF までを `Western` とし、どの表にも当たらない文字を `Ideograph` とする（[CharClass.hs#L70-L86](https://github.com/tett23/golem/blob/abf25bac1f3cf6762191999bd57472e9a01a9efe/modules/golem-unicode/src/Golem/Unicode/CharClass.hs#L72-L86)）。
  そのため、U+0250 から U+02FF までの IPA の文字は `Ideograph`、つまり和文になる。
- 文字の種類の範囲は [golem-layout ADR 0049](../golem-layout/adr/0049-align-the-character-classes-and-unbreakable-pairs-with-jlreq.md) が決め、その表の持ち方と、参照実装との一致は [root ADR 0250](0250-character-class-tables-instead-of-list-membership.md) が決めている。
- 欧文かどうかは、`Western` との比較だけで決まる。
  フォントの選択（golem-typeset の `isLatin`）、欧文の語の中で行を分けないこと、和欧間の字間のどれも、この比較を使う。
  比較している箇所は、golem-layout、golem-typeset、golem-html に約 30 ある。
  この数は、サブエージェントが `== Western` と `/= Western` を検索して数えた値で、一つずつ読んではいない。
- フォントの役割は、`[fonts.<名前>]` の `ja` と `latin` の二つである（`docs/specifications.md` の「フォント」の節）。
  本文の役割に `ja` も `latin` も無いときは、PDF は G08007 のエラーになる。
- 欧文の分綴は [root ADR 0272](0272-discretionary-hyphens-hyphenation-exceptions-and-no-break.md) が決めている。
- 0597 の実装のブランチ（`codex/implement-root-0597`）は、`isPhoneticLetter` を足し、U+0250 から U+02AF まで、U+02B0 から U+02FF までの修飾文字（Lm）、U+02E5 から U+02E9 までの声調記号を `Western` に含めた。
  この変更で、golem-layout の `CharClassSpec` の I1 と I2、`UnbreakablePairsSpec` の B1、`adjust-order-items.tsv` の比較が落ちた。

## 実装すること

### 文字の種類

`CharClass` に、IPA の文字の種類 `Phonetic` を足す。
`Phonetic` に入る文字は、次のとおりとする。

- U+0250 から U+02AF まで（IPA Extensions）
- U+02B0 から U+02FF までのうち、一般カテゴリが修飾文字（Lm）のもの
- U+02E5 から U+02E9 まで（声調記号）
- U+1D00 から U+1DBF まで（Phonetic Extensions と Phonetic Extensions Supplement）のうち、一般カテゴリが文字（L で始まるもの）のもの

結合記号（U+0300 から U+036F までなど）は、今と同じく前の基底文字と一つの書記素にまとまり、書記素の種類は基底文字の種類に従う。
JLReq の文字クラスの表と参照実装は、`Phonetic` を足した形に直す（0250 の決まり）。

### IPA の語

IPA の語を、空白を含まない欧文の文字と `Phonetic` の文字の連なりのうち、`Phonetic` の文字を一つ以上含むもの、と定める。
例えば `ˈfoʊnətɪk` は、`f`、`o`、`n`、`t`、`k` が欧文で、`ˈ`、`ʊ`、`ə`、`ɪ` が `Phonetic` なので、全体で一つの IPA の語になる。

### フォント

フォントの役割に、新しいキー `ipa` を足す。
IPA の語は、語全体を `ipa` のフォントで組む。
語の中の欧文の文字も `ipa` のフォントで組むので、一つの語の中でフォントが変わらない。
`ipa` が無い役割では、`latin` を使い、`latin` も無ければ `ja` を使う。
選んだフォントに字形が無い文字は、今のフォールバックと `unicode-fonts`（[root ADR 0549](0549-compose-pdf-fonts-by-unicode-class.md)）に従う。

### 行分割と分綴

IPA の語の中では、行を分けない。
IPA の語には、欧文の分綴を適用しない。
IPA の語の前後では、欧文の語と同じ規則で行を分ける。

### 字間

和文の文字と `Phonetic` の文字のあいだの字間は、和文と欧文のあいだの字間と同じにする。
欧文の文字と `Phonetic` の文字のあいだには、字間を入れない。

### HTML と EPUB

HTML と EPUB では、IPA の語を `ipa` の役割のフォントの指定を持つ要素で囲む。
本文の文字は変えない。

### 0597 の実装との関係

0597 の実装は、IPA の文字を `Western` に含める変更をやめ、この ADR の `Phonetic` を使う。

### ステータスの記録

採択したら、次の ADR のステータスに、この ADR を記録する。

- [golem-layout ADR 0049](../golem-layout/adr/0049-align-the-character-classes-and-unbreakable-pairs-with-jlreq.md): 文字クラスの範囲に `Phonetic` を足す補足（`kind` は `supplement`）。
- [root ADR 0250](0250-character-class-tables-instead-of-list-membership.md): 表と参照実装に `Phonetic` を足す補足（`kind` は `supplement`）。
- [root ADR 0597](0597-typeset-complex-ipa-in-pdf.md): 文字の種類を決める補足（`kind` は `supplement`）。

## 実装しないこと

- IPA の文字を縦組みで横転させるか正立させるかの決まり。
  縦組みの IPA は、今の欧文と同じ扱いにする。
- `Phonetic` に、上に挙げた範囲のほかの文字（例えば、数学の記号や、他の言語の音声記号）を含めること。
- IPA の語の中の字間の調整（トラッキングやカーニングの規則の追加）。

## 不変条件

- I1: `charClass c == Phonetic` は、`c` が「文字の種類」の節の範囲にあるときに限り成り立つ。
- I2: IPA の語の中のどの位置にも、改行の機会と分綴の位置は無い。
- I3: IPA の語のすべての字形は、`ipa` の役割のフォントで描かれる。`ipa` が無ければ `latin`、`latin` も無ければ `ja` のフォントで描かれる。
- I4: 和文の文字と `Phonetic` の文字のあいだの字間は、同じ位置に欧文の文字を置いたときの和文と欧文のあいだの字間に等しい。
- I5: `Phonetic` の文字を含まない原稿の PDF、HTML、EPUB の出力は、この ADR の実装の前と等しい。

| 入力 | 期待 | 不変条件 |
| --- | --- | --- |
| `ʃ`（U+0283）一字 | `Phonetic` | I1 |
| `z`（U+007A）一字 | `Western` | I1 |
| `ȳ`（U+0233、U+024F 以下） | `Western` | I1 |
| `ʰ`（U+02B0、Lm） | `Phonetic` | I1 |
| `˘`（U+02D8、Sk） | `Phonetic` ではない | I1 |
| `ˈfoʊnətɪk` を行末に置き、語の途中で行があふれる | 語の前で改行し、語の中で分けない | I2 |
| `ˈfoʊnətɪk` が行にちょうど収まる | 一行に収まり、分綴しない | I2 |
| `ipa` を指定した本文の役割で `ˈfoʊnətɪk` | 九字すべてが `ipa` のフォント | I3 |
| `ipa` が無く `latin` がある本文の役割で `ʃ` | `latin` のフォント | I3 |
| `ipa` も `latin` も無い本文の役割で `ʃ` | `ja` のフォント | I3 |
| `発音ʃを` の `音` と `ʃ` のあいだ、`ʃ` と `を` のあいだ | `ʃ` を欧文の `s` にした `発音sを` の同じ位置と同じ字間 | I4 |
| IPA を含まない既存の見本と golden | 実装の前と同じ出力 | I5 |

## 受けいれ条件

- A1: IPA を含む見本を PDF と HTML に組み、IPA の語が一つのフォントで組まれ、語の途中で行が分かれないことを目で確かめる。

## テスト設計

- I1: golem-layout の `CharClassSpec` の参照実装に `Phonetic` を足し、全コードポイントで `charClass` と一致することを確かめる（0250 の決まり）。境界の表の文字を個別のテストにする。
- I2: golem-layout のテストで、IPA の語を含む段落を短い行長で組み、語の途中に改行と分綴が無いことを確かめる。行にちょうど収まる場合と、一字あふれる場合を含める。
- I3: golem-driver の PDF のテストで、`ipa` を指定した場合、`latin` だけの場合、`ja` だけの場合のそれぞれで、IPA の語の字形が期待のフォントで描かれることを確かめる。
- I4: golem-layout のテストで、`Phonetic` の文字と欧文の文字を同じ位置に置いた二つの段落の字間を比べる。
- I5: 既存の golden、見た目の参照、決定性のハッシュが変わらないことを、既存のテストで確かめる。`UnbreakablePairsSpec` と `adjust-order-items.tsv` は、IPA の文字を含む項目が無ければ変わらない。変わる場合は、その項目が IPA の文字を含むことを確かめてから直す。
- A1: 手で確かめる。

## トレードオフ

文字の種類が一つ増えるので、`Western` との比較を持つ箇所のすべてで、`Phonetic` の扱いを決める必要がある。
その代わりに、IPA に欧文の分綴やフォントの選択が当たらず、和文としても扱われない。

IPA の語の中の欧文の文字も `ipa` のフォントで組むので、同じ文字が地の文と IPA の語で違うフォントになる。
その代わりに、一つの語の中でフォントが混ざらない。

## 参考文献

- [root ADR 0250](0250-character-class-tables-instead-of-list-membership.md)
- [root ADR 0272](0272-discretionary-hyphens-hyphenation-exceptions-and-no-break.md)
- [root ADR 0549](0549-compose-pdf-fonts-by-unicode-class.md)
- [root ADR 0597](0597-typeset-complex-ipa-in-pdf.md)
- [golem-layout ADR 0049](../golem-layout/adr/0049-align-the-character-classes-and-unbreakable-pairs-with-jlreq.md)
- [Unicode の IPA Extensions](https://www.unicode.org/charts/PDF/U0250.pdf)
- [Unicode の Spacing Modifier Letters](https://www.unicode.org/charts/PDF/U02B0.pdf)
- [Unicode の Phonetic Extensions](https://www.unicode.org/charts/PDF/U1D00.pdf)
