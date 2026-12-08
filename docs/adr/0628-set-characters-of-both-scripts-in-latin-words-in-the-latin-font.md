# ADR 0628: 区間の外で欧文の語に入った両用の字を、欧文のフォントで組む

Status: accepted-pending

## 文脈

2026-12-09 の調べで、日本語の本の欧文の文の引用符が、言語の区間の外では和文のフォントで組まれていた。
`He said “Tokyo” and ‘yes’.` の `“”‘’` は、和文のフォントの字形で描かれる。

引用符やダッシュのように、和文にも欧文にも使う字を、仕様書は両用の文字と呼ぶ。
両用の文字の役割は、言語の区間の中では区間の言語で決まる。
欧文の区間では欧文の字とし、役割の欧文のフォントで組む。
区間の外では、どちらかの側の最も近い字が欧文の字なら、欧文の語に含める（[root ADR 0283](0283-decide-the-roles-of-characters-of-both-scripts-across-inline-boundaries.md)）。
しかし、区間の外で欧文の語に入った両用の字を、どのフォントで組むかを、仕様書は決めていない。

この点は、前の ADR が別の ADR に回した点である。
[root ADR 0222](0222-line-breaking-points-the-invariants-did-not-decide.md) の「メンテナーが決めること」の 6 は、語の最初の字が両用の字である語の書体を、調べて別の ADR にすると決めた。
[golem-layout ADR 0030](../golem-layout/adr/0030-apostrophes-at-word-starts-are-not-closing-brackets.md) と root [ADR 0283](0283-decide-the-roles-of-characters-of-both-scripts-across-inline-boundaries.md) は、「実装しないこと」で両用の字の書体を変えないとした。
この ADR は、その書体を決める。

## 調査した事項

インストールした golem（local main の edfc4cbe1）で、日本語の本（`language = "ja"`）を組んだ。
本のフォントは、和文に NotoSerifJP、欧文に SourceSerif4 を当てた。
PDF のフォントの ToUnicode を読み、引用符 `‘’“”` を持つフォントを数えた。

| 原稿 | 引用符を持つフォント |
| --- | --- |
| `He said “Tokyo” and ‘yes’.`（区間の外） | NotoSerifJP だけ（`‘’“”`） |
| `[lang en: He said “Tokyo” and ‘yes’.]`（欧文の区間） | SourceSerif4 だけ（`‘’“”`） |
| `“東京”と言った。`（区間の外、隣は和文の字） | NotoSerifJP だけ（`“”`） |

区間の外の引用符が和文のフォントになるのは、字の書体を選ぶ関数が、区間の外では字の既定のクラスを使うためである。

- `charClassIn` は、言語の区間の外（言語が `Nothing`）では、両用の字にも `charClass` を返す（[CharClass.hs#L245-L249](https://github.com/tett23/golem/blob/edfc4cbe13e23246618dbe2331c7e70cb465c24d/modules/golem-unicode/src/Golem/Unicode/CharClass.hs#L245-L249)）。
`charClass` は、引用符を欧文の字としない。
- 描くときは、テキストを欧文の字と和文の字の連なりに分け、連なりごとにフォントを選ぶ（[Fonts.hs#L493](https://github.com/tett23/golem/blob/edfc4cbe13e23246618dbe2331c7e70cb465c24d/modules/golem-typeset/src/Golem/Typeset/Fonts.hs#L493) の `runsOf`、[Fonts.hs#L513-L514](https://github.com/tett23/golem/blob/edfc4cbe13e23246618dbe2331c7e70cb465c24d/modules/golem-typeset/src/Golem/Typeset/Fonts.hs#L513-L514) の `latinIn`）。
字が欧文かどうかは、上のクラスで決まる。
- シェイピングの設定も、同じクラスで欧文のフォントか和文のフォントを選ぶ（[Fonts.hs#L945-L950](https://github.com/tett23/golem/blob/edfc4cbe13e23246618dbe2331c7e70cb465c24d/modules/golem-typeset/src/Golem/Typeset/Fonts.hs#L945-L950) の `shapingWith`）。
欧文の区間の中の両用の字だけが、欧文の字として扱われる。

行分割で欧文の語の箱の幅を測る関数は、語の最初の字のシェイピングの設定で、語の全体を測る（[Types.hs#L535](https://github.com/tett23/golem/blob/edfc4cbe13e23246618dbe2331c7e70cb465c24d/modules/golem-typeset/src/Golem/Typeset/Flow/Types.hs#L535) の `ceWordAdvance`）。
そのため、`“Tokyo”` の箱は、和文のフォントで測られる。
一方で、描くときは `“` と `”` を和文のフォントで、`Tokyo` を欧文のフォントで組む。
測った幅と描いた幅が食い違うかは、確かめていない（未確認）。

## 実装すること

PDF で、区間の外の両用の字が欧文の語に入るときは、その字を役割の欧文のフォントで組む。
欧文の語に入るかどうかは、今の規則（どちらかの側の最も近い字が欧文の字か）で決める。
欧文の区間の中の両用の字と同じ組み方になる。

- **描く書体**：欧文の語に入った両用の字は、`runsOf` で欧文の連なりに入れ、欧文のフォントとその設定でシェイピングする。
- **測る書体**：欧文の語の箱の幅は、描く連なりと同じフォントで測る。語の最初の字が両用の字でも、和文のフォントで語を測らない。
- **`‹›`**：区間の外の `‹›` は、今の仕様のとおり漢字等のまま組み、和文のフォントで描く。
- **欧文の語に入らない両用の字**：両側の最も近い字が和文の字か、両側に字が無い両用の字は、今のまま `charClass` で選んだフォントで組む。
- **縦組み**：欧文の語の箱は、今のとおり横に倒して組む。欧文の語に入った両用の字も、その箱の中で欧文のフォントで組む。
- **仕様書**：「原稿の中の言語」の節の「区間の外」の項に、欧文の語に入った両用の字を役割の欧文のフォントで組むことを書く。

## 実装しないこと

- **HTML と EPUB**：閲覧環境が字を組むので、変えない。
- **本の言語で区間の外を決めること**：[root ADR 0187](0187-inline-language-switch.md) と root [ADR 0283](0283-decide-the-roles-of-characters-of-both-scripts-across-inline-boundaries.md) のとおり、本の言語は見ない。英語の本でも、区間の外の字は字の並びで決める。
- **対の引用符をそろえること**：`“Tokyo、東京”` の `“` は隣の `T` で欧文の語に入り、`”` は隣の `京` で和文のまま組む。開きと閉じの引用符の書体が違っても、対を探してそろえない。対を探すには段落をまたいだ照合が要り、引用符の入れ子や省略で誤りうるからである。
- **欧文のフォントに無い字**：欧文のフォントに両用の字の字形が無いときの扱いは、今の字形の無い字の扱いに従い、ここでは変えない。

## 不変条件

- I1: PDF で、言語の区間の外の両用の字（`‹›` を除く）のうち、どちらかの側の最も近い字が欧文の字であるものは、役割の欧文のフォントで描かれる。
- I2: PDF で、言語の区間の外の両用の字のうち、両側の最も近い字が和文の字であるか、両側に字が無いものは、この ADR の前と同じフォントで描かれる。
- I3: 言語の区間の中の字と、両用の字でない字は、この ADR の前と同じフォントで描かれる。
- I4: 区間の外の欧文の語の箱の幅は、その箱の字を描くときの連なりとフォントで測った送りの和に等しい。

| 入力 | 期待 | 不変条件 |
| --- | --- | --- |
| 日本語の本の `He said “Tokyo” and ‘yes’.` | `‘’“”` はすべて欧文のフォント | I1, I4 |
| `“Tokyo”` だけの段落 | `“”` は欧文のフォント | I1, I4 |
| `’tis`（語の最初の字が両用の字） | `’` は欧文のフォント、箱の幅は欧文のフォントの送りの和 | I1, I4 |
| `“[lang en: Tokyo]”` | 区間の外の `“”` は欧文のフォント | I1 |
| `“東京”と言った。` | `“”` は和文のフォント（今と同じ） | I2 |
| `“` だけの段落 | 今と同じフォント | I2 |
| `“Tokyo、東京”` | `“` は欧文のフォント、`”` は和文のフォント | I1, I2 |
| `‹Tokyo›` | `‹›` は和文のフォント（今と同じ） | I2 |
| `[lang en: “Tokyo”]` と `[lang ja: “Tokyo”]` | 今と同じフォント | I3 |
| 縦組みの `He said “Tokyo”.` | `“”` は横に倒した欧文の語の中で欧文のフォント | I1 |

## 受けいれ条件

- A1: 調べた原稿（`He said “Tokyo” and ‘yes’.`）を日本語の本で組み、引用符が欧文のフォントの字形で組まれ、隣の欧文の字と字形の大きさと太さがそろっていることを目で確かめる。

## テスト設計

- I1 から I3：golem-driver の PDF のテストで、境界の表の原稿を組み、PDF のフォントの ToUnicode から、各引用符がどのフォントにあるかを確かめる。
今あるフォントの判定の道具があれば、それを使う。
- I4：golem-typeset のテストで、区間の外の欧文の語の箱について、行分割で測った幅と、描く連なりの送りの和が等しいことを確かめる。境界の表の語と、Hedgehog で選んだ欧文の字と両用の字の並びで確かめる。
- A1：手で確かめる。組んだ PDF をページの画像にして見る。

## トレードオフ

- 開きと閉じの引用符の書体が、隣の字によって違うことがある（「実装しないこと」の `“Tokyo、東京”`）。対をそろえない代わりに、規則は字の並びだけで決まる。
- 日本語の本で、欧文の語に付けた引用符を和文の字形にしたい書き手は、和文の区間（`[lang ja: …]`）で書く必要がある。今は区間の外のまま和文の字形になるので、書き方を変えないと見た目が変わる。
- 欧文の語の箱の幅を描く連なりで測るので、語ごとに連なりを分けて測る手間が増える。

## 参考文献

- [root ADR 0187](0187-inline-language-switch.md)：言語の区間と両用の文字の役割
- [root ADR 0222](0222-line-breaking-points-the-invariants-did-not-decide.md)：「メンテナーが決めること」の 6
- [root ADR 0283](0283-decide-the-roles-of-characters-of-both-scripts-across-inline-boundaries.md)：区間の外の両用の字の役割
- [golem-layout ADR 0030](../golem-layout/adr/0030-apostrophes-at-word-starts-are-not-closing-brackets.md)：語の頭のアポストロフィ
