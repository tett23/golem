# ADR 0654: 本の終わりと改ページの前で、段の高さをそろえる

Status: accepted-pending

## 文脈

段組みの本の最後のページでは、前の段だけが埋まり、後ろの段が空のまま残る。
英語の 2 段組みの論文や事典では、最後のページの二つの段を同じ高さにそろえるのがふつうである。
TeX の `multicol` パッケージも、段組みの終わりで段の高さをそろえる。
この ADR は、段組みの流れが終わるページで、段の高さをそろえる。

## 調査した事項

確かめたコミットは、local main の `9d4802fa9cd52dcef9791d88844d2d744d521bcc` である。

- 仕様は「段の高さはそろえない」と決め、本の最後のページや改丁の前のページでは後ろの段が空のまま残ると書いている（docs/specifications.md の「版面と段組み」）。
  索引の段も、同じくそろえない（docs/specifications.md の「PDF の索引」）。
- [golem-layout ADR 0003](../golem-layout/adr/0003-pagination-and-s2.md) は、「段組みの段の高さをそろえる処理」を実装しないことに挙げている。
  ロードマップの「改ページの大域の最適化」は、段の高さの調整を含む。
- 改ページは、流れの要素を先頭から一つずつ置く一回の畳み込みである（[`placeAll`](https://github.com/tett23/golem/blob/9d4802fa9cd52dcef9791d88844d2d744d521bcc/modules/golem-layout/src/Golem/Layout/Paginate.hs#L159-L176)）。
  段は順に埋め、段の数に達したら次のページに進む（[`nextColumn`、`nextPage`、`advance`](https://github.com/tett23/golem/blob/9d4802fa9cd52dcef9791d88844d2d744d521bcc/modules/golem-layout/src/Golem/Layout/Paginate/State.hs#L324-L345)）。
- 格子モードの段は行の数で量り、段の残りは `cap - sUsed - sNoteLines` で、脚注の行を含む（[`free`](https://github.com/tett23/golem/blob/9d4802fa9cd52dcef9791d88844d2d744d521bcc/modules/golem-layout/src/Golem/Layout/Paginate/State.hs#L172-L177)）。
  自由な配置（`alignment = "free"`）は、別の実装 [`paginatePhysical`](https://github.com/tett23/golem/blob/9d4802fa9cd52dcef9791d88844d2d744d521bcc/modules/golem-layout/src/Golem/Layout/Paginate/Physical.hs) で、長さ（sp）で量る。
- 原稿の改ページ（改ページ、改丁、改段）は [`applyBreakKind`](https://github.com/tett23/golem/blob/9d4802fa9cd52dcef9791d88844d2d744d521bcc/modules/golem-layout/src/Golem/Layout/Paginate.hs#L487-L503) で扱う。
  本の最後のページは、流れが尽きたところで閉じる（[`paginateHardPrefixes`](https://github.com/tett23/golem/blob/9d4802fa9cd52dcef9791d88844d2d744d521bcc/modules/golem-layout/src/Golem/Layout/Paginate.hs#L126-L135)）。

## 実装すること

### 欄

- `style.toml` の `[composition]` に `balance-columns` を足す。
  値は真偽値で、既定は `true` とする。
  `false` の本は、この ADR の前と同じに組む。
- 段が一つの段の集まりでは、何もしない。
  一段組みの本でも、索引を二段以上で組むときは、索引の段の集まりをそろえる。

### そろえるページ

そろえるのは、段組みの流れがそのページで終わるページである。
次の三つがこれに当たる。

- 本の最後のページ。
- 原稿の改ページと改丁で閉じるページ。
  改段で閉じる段は、ページの途中なので対象にしない。
- 段の数が変わる前のページ（索引の前の本文の最後のページと、索引の最後のページ）。

### そろえ方

- そろえるページに置いた要素の集まりと順は変えない。
  その要素を、段の高さの上限 h のもとで、今と同じ規則（孤立行と寡婦行、見出しと後の段落、表と図版の置き方、脚注）で段に置き直す。
- h は、そのページの要素がそのページの段にすべて収まる最小の値とする。
  h の候補は、小さいほうから順に試し、最初に収まった値を選ぶ。
  格子モードでは、h を行の数で量り、本文の行の数を段の数で割った切り上げから、段の行の数までを候補とする。
  自由な配置では、そのページの本文の各行と各ブロックの下端の、段の始まりからの高さを候補とする。
  収まるかどうかは h について単調とは限らない（孤立行や見出しの決まりがあるため）ので、二分探索はしない。
- 置き直すと要素がページからあふれるか、ページの要素の集まりが変わる h は、使えない。
  使える h が段の高さより小さくなければ、そのページは今のとおりに組む。
- 脚注の位置は、段の終わりのまま変えない。
  段の上限 h は本文だけに当て、段に脚注があるときは、h と段の残りの小さいほうを本文の上限にする。
- 同じ入力からは、いつも同じ h を選ぶ。
- そろえるのは、改ページを選び終えた後である（[root ADR 0655](0655-choose-page-breaks-by-dynamic-programming.md)）。
  そろえてもページの要素は変わらないので、0655 のコストと選んだ改ページは変わらない。
  0655 のコストは、そろえる前の段の空きで量る。
- そろえて出る diagnostic は無い。
  置き直しで、そろえない置き方に無い diagnostic が出る h は、使えない h とする。

### 仕様の書き直し

- 仕様の「段の高さはそろえない」の二か所（段組みと索引）を、この ADR の規則に書き直す。
- この決定で、[golem-layout ADR 0003](../golem-layout/adr/0003-pagination-and-s2.md) の「実装しないこと」の「段組みの段の高さをそろえる処理」を置き換える。

## 実装しないこと

- 流れの途中のページで段の高さをそろえること。
- そろえるために、要素を前後のページに動かすこと。
- 見開きの左右のページの高さをそろえること（[root ADR 0656](0656-optimise-page-breaks-per-spread.md) で扱う）。

## 不変条件

- I1: `balance-columns = true` でそろえたページの要素の集まりと順は、`false` で組んだ同じページと同じである。
- I2: そろえたページの各段の本文の高さは h 以下で、h は、候補のうちそのページの要素を収められる最小の値である。
- I3: そろえるページに当たらないページと、`balance-columns = false` の本の組み方は、この ADR の前と同じである。
- I4: 段が一つの段の集まりの組み方は、この ADR の前と同じである。

| 入力 | 期待 | 不変条件 |
| --- | --- | --- |
| 2 段で、最後のページの本文が 10 行 | 5 行と 5 行 | I1, I2 |
| 2 段で、最後のページの本文が 11 行 | 6 行と 5 行 | I1, I2 |
| 2 段で、最後のページの本文が 1 行 | 1 行と 0 行 | I2 |
| 最後のページが 3 行の段落一つで、孤立行と寡婦行が 2 行 | 3 行と 0 行（2 行と 1 行には分けられない） | I2 |
| 2 段で、最後のページの段がどちらも満ちている | 今と同じ | I2 |
| 改丁の前のページ | そろえる | I1, I2 |
| 改段の前の段 | 今と同じ | I3 |
| 流れの途中のページ | 今と同じ | I3 |
| `balance-columns = false` | 今と同じ | I3 |
| 1 段の本の本文 | 今と同じ | I4 |
| 1 段の本の、2 段の索引の最後のページ | そろえる | I1, I2 |

## 受けいれ条件

- A1: I1 から I4 のテストが通る。
- A2: 仕様書、マニュアル、`[composition]` の欄の一覧に、`balance-columns` とそろえ方を書く。
- A3: 採択のときに、[golem-layout ADR 0003](../golem-layout/adr/0003-pagination-and-s2.md) のステータスに、置き換える部分を記録する。
- A4: [root ADR 0204](0204-pagination-invariants-by-exhaustive-small-inputs.md) の列挙のテストを、`balance-columns` の両方の値で回し、0204 の不変条件が成り立つことを確かめる。docs/budgets.md の列挙の予算を超えないこと。

## テスト設計

- I1 から I4：golem-layout の列挙のテスト（[root ADR 0204](0204-pagination-invariants-by-exhaustive-small-inputs.md) の形）で、2 段と 3 段の版面に小さな要素の並びを網羅して置き、そろえたページを確かめる。
  I2 の最小性は、h より小さいすべての候補で置き直すと収まらないことで確かめる。
- 格子モードと自由な配置の両方で確かめる。
- テストの名前は `root ADR 0654 I1: …` の形にする。

## トレードオフ

- 既定でそろえるので、今の段組みの本の最後のページが変わる。
  良い既定を優先し、そろえたくない本は `false` にする。
- h を一つずつ試すので、そろえるページの置き直しは、段の行の数の回数まで増える。
  対象は流れが終わるページだけなので、本の全体の時間への影響は小さいと見込む（未計測）。

## 参考文献

- Frank Mittelbach, The multicol package（CTAN）.
