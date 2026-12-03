# ADR 0492: 見開きののどを越えるテキストのフレームを、隣のページにも描く

Status: superseded [{"part":"実装すること の 隣のページに描く","by":["docs/adr/0533-draw-frames-first-and-their-borders-across-the-gutter.md"],"kind":"supplement"}]

## 文脈

[root ADR 0438](0438-place-text-frames-anywhere-on-a-page.md) のテキストのフレームは、ページの上の任意の位置と形に置ける。
フレームがのどを越えて見開きの隣のページへはみ出しても、今は、はみ出した部分を自分のページの外に描くだけで、隣のページには描かない。
はみ出した部分は仕上がりで切り落とされる。
プリフライトの `live-area` の規則が有効なら、のどの外に出た行に G09012（文字が仕上がりの線に近すぎる）が出る。
見開きにまたがるタイトルのような組み方は、今はできない。

メンテナーは、2026-12-01 に、次のことを決めた。

- フレームがページの外に出るとき、出た側に見開きの隣のページがあれば、diagnostic を出さない。
- そのとき、はみ出した部分を隣のページにも描く。
- 見開きの隣のページがない辺（片ページの最初のページ、相手のない最後のページ、左右固定モード、天、地、小口）へのはみ出しには、今のとおり G09012 を出す。

## 調査した事項

origin/main（[82bcaea](https://github.com/tett23/golem/commit/82bcaea4db215b48c752449f2b6543a8fa85841b)）のコードと文書を読んで確かめた。
行番号は、どれもこのコミットのものである。

### フレームの位置と描き方

- フレームの位置は、仕上がりの寸法の左上を原点に、`x`、`y`、`width`、`height` か `path` で書く。
  `x-from` が `inside` か `outside` のときは、左右のページで鏡に映す（[Flow.hs#L2358-L2371](https://github.com/tett23/golem/blob/82bcaea4db215b48c752449f2b6543a8fa85841b/modules/golem-typeset/src/Golem/Typeset/Flow.hs#L2358-L2371)）。
  外接矩形は `frameBounds` が求める（[Flow.hs#L2376-L2386](https://github.com/tett23/golem/blob/82bcaea4db215b48c752449f2b6543a8fa85841b/modules/golem-typeset/src/Golem/Typeset/Flow.hs#L2376-L2386)）。
- フレームの位置がページの中にあるかを調べる diagnostic は無い（[Style.hs#L4269-L4287](https://github.com/tett23/golem/blob/82bcaea4db215b48c752449f2b6543a8fa85841b/modules/golem-project/src/Golem/Project/Style.hs#L4269-L4287)）。
  矩形の `x` と `y` の寸法は負号を読まない（[Style.hs#L220-L226](https://github.com/tett23/golem/blob/82bcaea4db215b48c752449f2b6543a8fa85841b/modules/golem-project/src/Golem/Project/Style.hs#L220-L226)）が、仕上がりの幅を超える `x + width` は受けつける。
  そのため、のどが右にあるページでは `x-from = "left"` か `"outside"` で、のどが左にあるページでは `x-from = "outside"` で、矩形のフレームをのどの外へ伸ばせる。
  `path` の座標が負の値を受けつけるかは、確かめていない。
- `placeFrame` は、一つのページに一つの `PlacedFrame` を作り、ページの番号ごとにまとめる。
  同じページに同じ名前のフレームが二つ置かれると G07140 にする（[Flow.hs#L2079-L2093](https://github.com/tett23/golem/blob/82bcaea4db215b48c752449f2b6543a8fa85841b/modules/golem-typeset/src/Golem/Typeset/Flow.hs#L2079-L2093)、[#L2120-L2137](https://github.com/tett23/golem/blob/82bcaea4db215b48c752449f2b6543a8fa85841b/modules/golem-typeset/src/Golem/Typeset/Flow.hs#L2120-L2137)）。
- 描くときは、そのページのフレームの行だけを、そのページの内容に、種類 `フレームの行` のアーティファクトとして入れる（[Draw.hs#L1876-L1891](https://github.com/tett23/golem/blob/82bcaea4db215b48c752449f2b6543a8fa85841b/modules/golem-typeset/src/Golem/Typeset/Draw.hs#L1876-L1891)）。
  行の記録は、プリフライトの行の検査とリンクの注釈にも使われる。
  ページはページごとに `drawPage` で描き（[Draw.hs#L610](https://github.com/tett23/golem/blob/82bcaea4db215b48c752449f2b6543a8fa85841b/modules/golem-typeset/src/Golem/Typeset/Draw.hs#L610)）、描く段では、ほかのページのフレームと、本のページの数を引ける。
  段を一つも持たないページは、何も描かずに返す（[Draw.hs#L1861](https://github.com/tett23/golem/blob/82bcaea4db215b48c752449f2b6543a8fa85841b/modules/golem-typeset/src/Golem/Typeset/Draw.hs#L1861)）。
  行の下線と打ち消し線は、罫線としてプリフライトに渡り、罫線の記録は、どの行のものかを持たない（[Draw.hs#L1894](https://github.com/tett23/golem/blob/82bcaea4db215b48c752449f2b6543a8fa85841b/modules/golem-typeset/src/Golem/Typeset/Draw.hs#L1894)、[View.hs#L137-L141](https://github.com/tett23/golem/blob/82bcaea4db215b48c752449f2b6543a8fa85841b/modules/golem-preflight/src/Golem/Preflight/View.hs#L137-L141)）。
  行の記録（`pdLines`）は、字の検査（G09004 など）、行長のあふれ（G09013、G07105、G07122）、リンクの注釈と飛び先、罫線の検査（G09018）に使われ、字の使い方（`pdUses`）は、フォントの埋め込みと G08103 のページの一覧に使われる。
- 行の範囲（行頭の字から行末の字まで、文字の大きさの高さ）は `lineFace` が求め、字の無い行は範囲を持たない（[Draw.hs#L1319-L1332](https://github.com/tett23/golem/blob/82bcaea4db215b48c752449f2b6543a8fa85841b/modules/golem-typeset/src/Golem/Typeset/Draw.hs#L1319-L1332)）。
- PDF のページの内容は、仕上がりの左下を原点に置き直し、クリップしない。
  MediaBox、TrimBox、BleedBox は、塗り足しとトンボから決まり、MediaBox は BleedBox よりトンボの領域の分だけ広い（[Marks.hs#L59-L67](https://github.com/tett23/golem/blob/82bcaea4db215b48c752449f2b6543a8fa85841b/modules/golem-pdf/src/Golem/Pdf/Marks.hs#L59-L67)）。
  クリップは、SVG の図版の描画（`Drawing` の `DrawGroup`）にはあるが（[Drawing.hs#L34-L38](https://github.com/tett23/golem/blob/82bcaea4db215b48c752449f2b6543a8fa85841b/modules/golem-pdf/src/Golem/Pdf/Drawing.hs#L34-L38)）、ページの内容の `Mark` と `Content` には無い（[Writer.hs#L138-L219](https://github.com/tett23/golem/blob/82bcaea4db215b48c752449f2b6543a8fa85841b/modules/golem-pdf/src/Golem/Pdf/Writer.hs#L138-L219)）。
  塗り足しは PDF の種類で決まり、画面用の PDF では 0 である（[Draw.hs#L620](https://github.com/tett23/golem/blob/82bcaea4db215b48c752449f2b6543a8fa85841b/modules/golem-typeset/src/Golem/Typeset/Draw.hs#L620)）。
- 見開きを一つの面として扱う仕組みは、PDF の組版には無い。
  見開きに置く図版と、塗り足しまで伸ばす図版は、ロードマップの未実装の項目である（[roadmap.md#L76](https://github.com/tett23/golem/blob/82bcaea4db215b48c752449f2b6543a8fa85841b/docs/roadmap.md#L76)）。

### 見開き

- のどの側は `gutterSideFor` で決まる。
  左右固定モードでは `Nothing` で、そうでなければ、右綴じの奇数ページと左綴じの偶数ページは、のどが右にある（[LayoutSpec.hs#L103-L115](https://github.com/tett23/golem/blob/82bcaea4db215b48c752449f2b6543a8fa85841b/modules/golem-layout-spec/src/Golem/LayoutSpec.hs#L103-L115)）。
- 見開きは物理ページの 2 と 3、4 と 5 の組であり、ノンブルの表記や付け直しでは変わらない。
  最初のページと、相手がない最後のページは、一ページの単位である（[specifications.md#L6874-L6875](https://github.com/tett23/golem/blob/82bcaea4db215b48c752449f2b6543a8fa85841b/docs/specifications.md#L6874-L6875)、[BookParts.hs#L46](https://github.com/tett23/golem/blob/82bcaea4db215b48c752449f2b6543a8fa85841b/modules/golem-layout/src/Golem/Layout/Paginate/BookParts.hs#L46)）。
  見開きの相手のページの番号を返す関数は無い。

### 回り込み

- `wrap = "around"` を使えるのは、マスターページのフレームだけである（`@frame` では G07137）。
- 本文の切り取りは、そのページのマスターページのフレームの外接矩形と、そのページの段の重なりだけで決まる（[Flow.hs#L2154-L2230](https://github.com/tett23/golem/blob/82bcaea4db215b48c752449f2b6543a8fa85841b/modules/golem-typeset/src/Golem/Typeset/Flow.hs#L2154-L2230)）。
  表、コードブロック、図版などの短くできないブロックは、フレームと重ならない位置へ送り、置けなければ G07142 とする（[root ADR 0456](0456-keep-every-block-off-around-frames.md)）。
  送りの置けない範囲は、ページ n のマスターページのフレームだけから求める（[Flow.hs#L2313-L2335](https://github.com/tett23/golem/blob/82bcaea4db215b48c752449f2b6543a8fa85841b/modules/golem-typeset/src/Golem/Typeset/Flow.hs#L2313-L2335)）。
- ページのマスターページは、前の組み直しの結果（`asMasters`）を前提に組み、定まるまで組み直す（[Flow.hs#L820-L826](https://github.com/tett23/golem/blob/82bcaea4db215b48c752449f2b6543a8fa85841b/modules/golem-typeset/src/Golem/Typeset/Flow.hs#L820-L826)）。
  定まらなければ G07141 になる。
- 隣のページへ伸びた部分は、隣のページの本文を切らない。

### プリフライト

- G09012 は、ページの行（フレームの行を含む）の範囲と罫線について、天、地、左右（見開きでは小口とのど）の辺から内側への距離を、この順に測る。
  `live-area` の規則が有効なら、安全域の距離より小さい最初の一辺を報告する（[Preflight.hs#L367-L410](https://github.com/tett23/golem/blob/82bcaea4db215b48c752449f2b6543a8fa85841b/modules/golem-preflight/src/Golem/Preflight.hs#L367-L410)、[Draw.hs#L699-L708](https://github.com/tett23/golem/blob/82bcaea4db215b48c752449f2b6543a8fa85841b/modules/golem-typeset/src/Golem/Typeset/Draw.hs#L699-L708)）。
  ページの外に出た行は、距離が負になる。
  のどは最後に測るので、のどを測らなくても、天、地、小口の報告は変わらない。
- golem-preflight は golem-layout-spec に依存しない。
  ページの見開きの情報は、`PageView` の `pvGutterLeft` だけである。
- G09012 は、マニュアルの付録（`manual/appendices/d-preflight.gm`、`manual/appendices/e-errors.gm`）にも書かれている。
- HTML と EPUB は、フレームの位置と形を使わない（0438 の 123 行から 127 行）。

## 実装すること

### 言葉

この ADR で、行の範囲は、`lineFace` が求める範囲（行頭の字から行末の字まで、文字の大きさの高さ）を指す。
行がのどを越えるとは、行の範囲の一部が、のどの辺より外にあることを指す。
字の無い行は、のどを越えない。

### 見開きの相手のページ

物理ページ n（1 から数える）の見開きの相手のページを、次のとおり決める関数を、golem-layout-spec に足す。
本の物理ページの数を N とする。

- 左右固定モードでは、相手のページは無い。
- n が偶数で n + 1 ≤ N なら、相手は n + 1 である。
- n が奇数で n ≥ 3 なら、相手は n − 1 である。
- ほか（n = 1、n が偶数で n = N）は、相手のページは無い。

相手のページは、のどの側（`gutterSideFor`）にある。
のどが右にあるページの相手は右に、のどが左にあるページの相手は左にある。

### 隣のページに描く

物理ページ n のフレームの行がのどを越え、n に相手のページ m があるとき、その行を m にも描く。
m に描く位置は、n の座標を水平に動かしたものである。
相手が右にあるなら仕上がりの幅 w を引き、左にあるなら w を足す。
m に描くのは、のどを越え、かつ動かした行の範囲が m の BleedBox（塗り足しが 0 なら TrimBox）と重なる行だけである。
字、字形の向き、大きさ、色と、行の下線、打ち消し線、インラインのコードの背景は、n と同じにする。
m が段を一つも持たないページでも、m に描く。
n には、今のとおり、フレームのすべての行を描く。

のどを越える行（下線などの装飾を含む）は、n でも m でも、そのページの BleedBox でクリップして描く。
トンボの領域に字を描かないためである。
のどを越えない行は、今のとおりクリップしない。
そのため、golem-pdf のページの内容の `Mark` に、矩形でクリップする構成子を足す。
クリップの矩形は、PDF の種類ごとの塗り足しから求めて `drawPage` に渡す。
画面用の PDF（塗り足しが 0）では TrimBox になる。

m に描いた行は、m のフレームの行と同じく、アーティファクトとして描く。
m に描いた行は、次のとおり扱う。

- m に置いたフレームとしては数えず、どのページの G07140 も変えない。
- リンクの注釈を付けず、リンクの飛び先にもしない（どちらも n の行に付ける）。
- 行の記録は、G09012 だけで測る。字の検査（G09004 など）、行長のあふれ（G09013、G07105、G07122）、罫線の検査（G09018）には入れない。
- 字の使い方は、フォントの埋め込みのために m の分も数える。そのため、G08103 のページの一覧には m も入る。

### 回り込み

`wrap = "around"` のフレームが相手のページ m へ伸びるときは、m の座標に動かした外接矩形を、m のフレームと同じく扱う。
m の本文の行の切り取り、短くできないブロックの送りと G07142、脇の段落の扱い、G07136 と G07138 は、[root ADR 0456](0456-keep-every-block-off-around-frames.md) の規則を n と同じく m に当てる。

相手のページのマスターページと、相手のページがあるか（N）は、自分のページのマスターページと同じく、前の組み直しの結果を前提にする。
組み直しで定まらなければ、今のとおり G07141 とする。

### プリフライト

`PageView` に、相手のページがあるかを表す欄を足し、golem-typeset が golem-layout-spec の関数で埋める。
golem-preflight は golem-layout-spec に依存しない。

G09012 で、フレームの行（n に描いた行と、m に描いた行の両方）のうち、のどを越える行は、そのページに相手のページがあれば、のどの辺を測らない。
のどを越えないフレームの行、天、地、小口の辺、相手のページのないページの行、フレームの行でない行（本文、柱、ノンブル、傍注など）は、今のとおり測る。
m に描いた行の天、地、小口の辺は、m のページの行として測る。
のどを越えるフレームの行の下線と打ち消し線も、行と同じく扱う。
そのため、プリフライトの罫線の記録（`RuleView`）に、のどを越えるフレームの行の装飾であることを表す欄を足す。

### 文書

- 仕様書のテキストフレームの節に、見開きの相手のページの決め方、隣のページに描く規則、クリップ、回り込みとプリフライトの扱いを書く。
- `docs/diagnostics.md` の G09012 に、のどを越えるフレームの行の扱いを書く。
- マニュアル：`manual/chapters/05-style.gm` のフレームの説明に、見開きにまたがるフレームの書き方の例を書き、付録（`manual/appendices/d-preflight.gm`、`manual/appendices/e-errors.gm`）の G09012 の説明を直す。
- `docs/roadmap.md` の「手で確かめる項目」に A1 を足す。

採択したら、次のステータスを記録する。

- [root ADR 0438](0438-place-text-frames-anywhere-on-a-page.md) に `{"part":"実装すること","by":["docs/adr/0492-draw-text-frames-across-the-gutter-of-a-spread.md"],"kind":"supplement"}`。
- [root ADR 0456](0456-keep-every-block-off-around-frames.md) に `{"part":"実装すること","by":["docs/adr/0492-draw-text-frames-across-the-gutter-of-a-spread.md"],"kind":"supplement"}`。
- [golem-cli ADR 0006](../golem-cli/adr/0006-preflight.md) に `{"part":null,"by":["docs/adr/0492-draw-text-frames-across-the-gutter-of-a-spread.md"],"kind":"supplement"}`。

## 実装しないこと

矩形の `x` と `y` の負の寸法は受けつけない（のどの外へは `x-from` と `width` で伸ばす）。
見開きでない辺（天、地、小口）へのはみ出しを、隣の面に描くことはしない。
相手のページの無いページで、のどの外へのはみ出しを新しいコードで報告することはしない（G09012 のまま）。
フレームの中身を、見開きの二つのページに流し分けることはしない（行を分けずに、同じ行を両方に描く）。
画像のフレームと、見開きに置く図版は扱わない。
HTML と EPUB の出力は変えない。

## 不変条件

- I1: 左右固定モードでない N ページの本で、ページ n の相手のページは、n が偶数で n + 1 ≤ N なら n + 1、n が奇数で n ≥ 3 なら n − 1 で、ほかは無い。左右固定モードでは、どのページにも相手は無い。
- I2: 相手のページ m を持つページ n のフレームの行のうち、のどを越え、かつ m の座標に動かした範囲が m の BleedBox と重なる行は、m にちょうど一度、動かした位置に、n と同じ字形の並びで描かれ、ほかの行は m に描かれない。
- I3: 相手のページの無いページのフレームの行は、そのページのほかに描かれない。
- I4: のどを越えるフレームの行の字と装飾は、n でも m でも、そのページの BleedBox の矩形のクリップの中にあり、のどを越えない行はクリップの中に無い。
- I5: 相手のページを持つページで、のどを越えるフレームの行とその装飾は、のどの辺について G09012 を出さない。
- I6: n に描いた行のうち、相手のページの無いページの行、のどを越えないフレームの行、フレームの行でない行の G09012 と、天、地、小口の辺の G09012 は、この ADR の前と同じである。m に描いた行の天、地、小口の辺の G09012 は、m のページとして報告される。
- I7: m に描いた行は、どのページの G07140、G07105、G07122、G09004、G09013、G09018、リンクの注釈と飛び先も変えない。
- I8: diagnostic のエラーが無い本で、m の本文の行と短くできないブロックは、m に動かした `wrap = "around"` のフレームの外接矩形と重ならない（0456 の I1 と同じ規則）。
- I9: のどを越えるフレームの無い本の PDF とプリフライトの結果は、この ADR の前と同じである。

| 入力 | 期待 | 不変条件 |
| --- | --- | --- |
| 1 ページの本 | 相手は無い | I1 |
| 2 ページの本の 2 ページ | 相手は無い（相手の無い最後のページ） | I1 |
| 3 ページの本の 2 ページと 3 ページ | 互いに相手 | I1 |
| 左右固定モードの 2 ページ | 相手は無い | I1 |
| 左綴じの 2 ページ（のどが右）で、のどを 10mm 越えるフレーム | 3 ページの左端から 10mm の範囲に同じ行が描かれ、のどについて G09012 は出ない | I2, I5 |
| 右綴じの 2 ページ（のどが左）で、`x-from = "outside"` でのどを越えるフレーム | 3 ページの右端の側に描かれる | I2, I5 |
| のどにちょうど接する（越えない）フレームの行 | 相手のページに描かず、のどについて今のとおり G09012 | I2, I6 |
| 相手のあるページで、のどの 1mm 手前で止まるフレームの行 | 相手のページに描かず、のどについて今のとおり G09012 | I2, I6 |
| のどを 1sp 越える行 | 相手のページに描く | I2 |
| のどを越え、天の塗り足しの帯の中だけにある行 | 相手のページに描く | I2 |
| のどを越え、天の塗り足しより外にある行 | 相手のページに描かない | I2 |
| 塗り足しが 3mm で、のどを 10mm 越える行 | n でも m でも、BleedBox の外の字は描かれない | I4 |
| 1 ページ目で、のど（左綴じでは左）を越えるフレーム | 隣には描かず、G09012 を出す | I3, I6 |
| 相手の無い最後のページで、のどを越えるフレーム | 隣には描かず、G09012 を出す | I3, I6 |
| 小口を越えるフレーム | 隣には描かず、小口について G09012 を出す | I6 |
| のどと天の両方を越えるフレーム | 相手に描き、天について n と m の両方のページで G09012 を出す | I2, I6 |
| のどを越える行に下線がある | 下線も相手に描き、下線についてのどの G09012 は出ない | I2, I4, I5 |
| 相手のページが段の無いページ（空白のページ） | 相手のページに描く | I2 |
| 画面用の PDF（塗り足し 0） | TrimBox でクリップする | I4 |
| 縦組みのフレームがのどを越える | 縦組みのまま相手に描く | I2 |
| 相手のページにも同じ名前のフレームがあるマスターページ | G07140 にならず、両方を描く | I7 |
| 二つのページが、`x-from = "outside"` で互いにのどを越えるフレームを持つ | どちらのページにも、両方のフレームの行が描かれ、G07140 にならない | I2, I7 |
| のどを越える `wrap = "around"` のフレーム | 相手のページの本文と表が、動かした外接矩形を避ける | I8 |
| 偶数ページで終わる章と、のどを越える `around` のフレームを持つマスターページで始まる次の章 | 組み直しで定まれば I8 のとおり、定まらなければ G07141 | I8 |
| のどを越えるフレームの無い本 | 出力とプリフライトの結果は前と同じ | I9 |

## 受けいれ条件

- A1: 左綴じと右綴じの見本の本で、のどを越える横組みと縦組みのフレームを持つ見開きを組み、二つのページを並べた画像で、行がのどで途切れずにつながって見えることを、メンテナーが目で確かめる。

## テスト設計

root ADR 0492 I1 から I9 を名前の先頭に置いたテストを足す。

- golem-layout-spec：相手のページの関数の境界（I1）。N を 1 から 6、左綴じ、右綴じ、左右固定モードの組み合わせをすべて並べる。
- golem-driver：PDF のレイアウトと PDF の内容から読んだ字（`drawnGlyphs`）で、相手のページに描いた行の位置と字形を確かめ、クリップは内容のストリームの `re W n` と字の位置の包含で確かめる（I2、I3、I4、I7、I8、I9）。
- golem-preflight：相手のページの欄を持つ `PageView` を直接作り、G09012 の辺を確かめる（I5、I6）。
- golem-driver：組んだ本のプリフライトの結果（I5、I6、I9）。

A1 の手順は、`golem build` で見本の PDF を作り、見開きの二つのページを画像にして左右に並べ、のどの部分を拡大して見ることである。
結果は実装のプルリクエストに書く。

## トレードオフ

のどを越える行は、両方のページに同じ行を丸ごと描き、それぞれの BleedBox でクリップする。
行を分けて流し分けるより単純で、PDF の内容が少し増える。
PDF からテキストを取り出すと、のどを越える行は二度出る。
製本ののどの食い込みは考えないので、のどに掛かる字は読みにくくなりうる。
その配置を選ぶのは、組む人である。

相手のページの本文を切るために、ページの組みが隣のページのマスターページに依存する。
組み直しで定まらない本は、今のマスターページと同じく G07141 になる。

## 参考文献

- [root ADR 0400](0400-single-page-layout-with-fixed-left-and-right.md)
- [root ADR 0438](0438-place-text-frames-anywhere-on-a-page.md)
- [root ADR 0456](0456-keep-every-block-off-around-frames.md)
- [golem-cli ADR 0006](../golem-cli/adr/0006-preflight.md)
