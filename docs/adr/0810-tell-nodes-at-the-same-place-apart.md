# ADR 0810: 同じ位置のノードを順番で区別し、番号と目次の取り違えをなくす

Status: accepted-pending

## 文脈

Golem は、見出しや式の番号を、そのノードの原稿の範囲をキーにした表に入れる。
同じ範囲に同じ種類のノードが二つあると、後のノードが前のノードの番号を上書きする。
その結果、二つの見出しがどちらも「1.2」になり、ビルドは警告もエラーも出さずに成功する。

重なりは、原稿の一か所から二つ以上のノードを作ると起きる。
フィルタが足したノードは、[root ADR 0609](0609-report-filter-emet-and-manifest-diagnostics-at-their-source.md) の規則で、最も近い原稿のノードの範囲を借りる。
ブロックコマンドが作ったノードは、どれも呼び出しの範囲を持つ。
フィルタの出力を読み戻す処理（[Gm.hs の `restoreBlocks`](https://github.com/tett23/golem/blob/b267ed8e542f4daf4da0e09209af4bd16224b39e/modules/golem-emet/src/Golem/Emet/Gm.hs#L140-L142)）は、出力の見出しと式を入力のものと照らし、中身だけを変えたものに元の範囲を戻す。
[PR 1836](https://github.com/tett23/golem/pull/1836) は、この処理が戻せる場合を広げた。
この処理は、足したノードの重なりを直さない。

メンテナーは、黙って変なことをしないことを求めている。
この ADR は、重なったノードを区別する方法と、それを入れるまで重なりを知らせる方法を決める。

## 調査した事項

ソースは main の `b267ed8e5` で読んだ。
実行は、`b267ed8e5` のビルドと配布済みの 0.1.0-rc4 で行った。
次の節の原稿のうち、一覧を作るものを除く五つでは、二つの HTML とプレーンテキストが一致した。

### 重なりを起こす書き方

次の六つの原稿は、どれも警告とエラーなしで組めた。

| 原稿 | 結果 | 正しい結果 |
| --- | --- | --- |
| フィルタが章の末尾に、節の見出し、表、コード、式、定理を二つずつ足す | 節はどちらも 1.2、表は 1-2、リストは 1-2、式は (1.2)、定理は 1.2 | それぞれ 1 番と 2 番 |
| 一つのブロックコマンドが、表、コード、式、定理を二つずつ返す | 表はどちらも 1-2、リストは 1-2、式は (1.2)、定理は 1.2 | それぞれ 1 番と 2 番 |
| 原稿の式の後に、フィルタが式を一つ足す | 原稿の式も足した式も (1.2) | 原稿の式は (1.1) |
| フィルタが 2 ページと 3 ページに見出しを、1 ページと 2 ページに索引の印を作る | 目次の二項目がどちらも「1.2　節の乙」の 3 ページ、索引の二項目がどちらも 2 ページ | 目次は「1.1　節の甲」の 2 ページと「1.2　節の乙」の 3 ページ、索引は 1 ページと 2 ページ |
| フィルタが、甲の索引の印、一覧、乙の索引の印、一覧をこの順に作る | HTML の二つの索引がどちらも「甲」だけ | 一つめは「甲」、二つめは「乙」 |
| 同じファイルを `[[chapters]]` に二度並べる | PDF の章はどちらも「第 2 章」 | 第 1 章と第 2 章 |

HTML では、重なった見出しと索引の印が同じ `id` を持ち、目次と索引のリンクも同じ行先になる。
脚注の番号と、番号で示す引用の印は、同じ原稿で正しく 1 と 2 になった。

表を一つだけ返すブロックコマンドを二度呼ぶと、番号は 1-1 と 1-2 になった。
フィルタが足すノードには、同じような避け方が無い。

段落の重なりでは、紙面の違いが出なかった。
フィルタが同じ範囲に足した三行ほどの段落三つは、原稿に書いた同じ三つの段落と、PDF のページの画像が一致した。
確かめたのは、横組みの一例だけである。

### 範囲をキーにする箇所

`SrcSpan` の等価と順序は、ファイル、始まり、終わりだけを比べる（[Span.hs の 89–93 行](https://github.com/tett23/golem/blob/b267ed8e542f4daf4da0e09209af4bd16224b39e/modules/golem-syntax/src/Golem/Syntax/Span.hs#L89-L93)）。
次の箇所は、その等価でノードを引く。

| 使い道 | 箇所 | 重なったとき |
| --- | --- | --- |
| 見出し、図版、コード、表、定理、式の行の番号 | [Assemble.hs の 597–643 行](https://github.com/tett23/golem/blob/b267ed8e542f4daf4da0e09209af4bd16224b39e/modules/golem-assemble/src/Golem/Assemble.hs#L597-L643) | 最後の番号になる |
| 目次の番号と題 | [Assemble.hs の 707–711 行](https://github.com/tett23/golem/blob/b267ed8e542f4daf4da0e09209af4bd16224b39e/modules/golem-assemble/src/Golem/Assemble.hs#L707-L711) | 最後の見出しになる |
| 目次のページ | [Heads.hs の `headingPages`](https://github.com/tett23/golem/blob/b267ed8e542f4daf4da0e09209af4bd16224b39e/modules/golem-typeset/src/Golem/Typeset/Flow/Heads.hs#L83-L85) | 最後のページになる |
| PDF の見出しと索引の印への行先 | [Look.hs の `DestHeading` と `DestIndexMark`](https://github.com/tett23/golem/blob/b267ed8e542f4daf4da0e09209af4bd16224b39e/modules/golem-layout/src/Golem/Layout/Look.hs#L289-L297) | 行先が一つになる（ソースを読んだだけで、PDF のリンクは試していない） |
| 索引の印、チャンネルの項目、ラベル付きの注のページ | [Paginate.hs の `markPages`](https://github.com/tett23/golem/blob/b267ed8e542f4daf4da0e09209af4bd16224b39e/modules/golem-layout/src/Golem/Layout/Paginate.hs#L1383-L1386) | 最後のページになる |
| 目次以外の一覧（索引、参考文献、チャンネル）の中身 | [Assemble.hs の 409–420 行](https://github.com/tett23/golem/blob/b267ed8e542f4daf4da0e09209af4bd16224b39e/modules/golem-assemble/src/Golem/Assemble.hs#L409-L420) | 索引と参考文献は最初の一覧の中身、チャンネルは重なった一覧の中身をつないだものになる（索引だけ実行して確かめた） |
| HTML の見出しの `id` | [Assemble.hs の `headingAnchor`](https://github.com/tett23/golem/blob/b267ed8e542f4daf4da0e09209af4bd16224b39e/modules/golem-assemble/src/Golem/Assemble.hs#L512-L514) | 同じ `id` が二つできる |
| HTML の索引の印の `id` | [Html.hs の `spanAnchor`](https://github.com/tett23/golem/blob/b267ed8e542f4daf4da0e09209af4bd16224b39e/modules/golem-html/src/Golem/Html.hs#L1537-L1538) | 同じ `id` が二つできる |
| HTML のチャンネルの項目の `id` | [Html.hs の `channelAnchor`](https://github.com/tett23/golem/blob/b267ed8e542f4daf4da0e09209af4bd16224b39e/modules/golem-html/src/Golem/Html.hs#L1529-L1531) | 同じ `id` が二つできる |
| 引用が属する参考文献の一覧 | [Assemble.hs の `bookCiteMarks`](https://github.com/tett23/golem/blob/b267ed8e542f4daf4da0e09209af4bd16224b39e/modules/golem-assemble/src/Golem/Assemble.hs#L288) | 最初の印の値になる |
| 区切りの見た目 | [Assemble.hs の `bookSeparators`](https://github.com/tett23/golem/blob/b267ed8e542f4daf4da0e09209af4bd16224b39e/modules/golem-assemble/src/Golem/Assemble.hs#L258-L259) | 区切りの名前もキーに入れて避けてある |

索引の印、チャンネルの項目、ラベル付きの注は、PDF では種類を持たない同じ `AnchorIndex` で表す（[Japanese.hs の 1410–1412 行](https://github.com/tett23/golem/blob/b267ed8e542f4daf4da0e09209af4bd16224b39e/modules/golem-layout/src/Golem/Layout/Japanese.hs#L1410-L1412)、[1458–1460 行](https://github.com/tett23/golem/blob/b267ed8e542f4daf4da0e09209af4bd16224b39e/modules/golem-layout/src/Golem/Layout/Japanese.hs#L1458-L1460)）。
したがって、種類が違っても範囲が同じなら、ページは一つになる。

自動の `id` は範囲の始まりだけを使うので、始まりが同じで終わりが違う範囲でも重なる。

0609 の本文が比較から外すと決めたのは、出どころの表だけである。
借りた位置の印も比較に入らないことは、Span.hs の注釈と実装が決めている。
どちらも、範囲が等しい二つのノードを区別しないとは決めていない。

### 区切りの関数が返すブロック

区切りに Emet の関数を使うと、`resolveSeparators` が、その関数の返したブロックを文書に入れる（[Evaluate.hs の 792–797 行](https://github.com/tett23/golem/blob/b267ed8e542f4daf4da0e09209af4bd16224b39e/modules/golem-evaluate/src/Golem/Evaluate.hs#L792-L797)）。
返せるブロックには、表、コード、式、定理がある（[Gm.hs の 83–112 行](https://github.com/tett23/golem/blob/b267ed8e542f4daf4da0e09209af4bd16224b39e/modules/golem-emet/src/Golem/Emet/Gm.hs#L83-L112)）。
したがって、表を二つ返す区切りの関数でも重なりが起きる。
これはソースを読んだ結果で、実行しては確かめていない。

### プロファイルによる重大度

prod でだけエラーにするコードは、[`adjustForProfile`](https://github.com/tett23/golem/blob/b267ed8e542f4daf4da0e09209af4bd16224b39e/modules/golem-syntax/src/Golem/Syntax/Diagnostic.hs#L240-L245) が `profileDependentCodes` の一覧で決める。
文書の組み立て（S1）はプロファイルを受け取らず、警告として出せばよい。
重大度はコードごとに決まるので、一つのコードの中で種類によって変えることはできない。

### 今ある本の重なり

重なりを数える計測用のビルドで、リポジトリの 87 冊に `golem check` をかけた。
数えた種類には、キャプションの無い図版、文字スタイルや注の中の索引の印、一覧の出力も含めた。
チャンネルの項目とラベル付きの注は数えていない。
80 冊は組み立てまで進み、重なりは『安定から考える化学入門』（`samples/chemistry`）の索引の印の 3 か所だけだった。
その 3 か所で、索引のページが実際にずれているかは確かめていない。

残る 7 冊は、計測の環境に足りないファイルや原稿の側のエラーのため組み立てまで進まず、重なりの有無は分からない。
その中には `manual` と `manual-dev` がある。

## 実装すること

実装は二段に分ける。
第一段は重なりを知らせるだけで、重なりの無い本の出力を変えない。
第二段は重なったノードを区別し、第一段の diagnostic を消す。

### 第一段：重なりを知らせる

S1 で、組み立てる文書を調べ、種類と範囲がともに等しいノードが二つ以上あれば、範囲と種類ごとに一件出す。
検出は、文書を受け取って diagnostic を返す純粋な関数とし、`assemble` が呼ぶ。
種類によって重大度が違うので、コードを二つに分ける。

| コード | 種類 | 重大度 |
| --- | --- | --- |
| G04015 | 見出し、一覧の出力、S1 が番号を振る図版、コード、表、定理、式の行 | dev では警告、prod ではエラー |
| G04016 | ページをたどる印（索引の印、チャンネルの項目、ラベル付きの注） | 警告 |

「S1 が番号を振る」の条件は、`numberDocs`（[Assemble.hs の 599–645 行](https://github.com/tett23/golem/blob/b267ed8e542f4daf4da0e09209af4bd16224b39e/modules/golem-assemble/src/Golem/Assemble.hs#L599-L645)）と同じとする。
図版は、キャプションが無くても、`@nonumber` が無ければ番号を持つ。
コードと表は、キャプションがあり、`@nonumber` が無いときだけ番号を持つ。
見出しは番号が無くても数える。
目次の題とページが取り違えられるからである。

ページをたどる印の三つは、PDF で同じ表に入るので、合わせて一つの種類として数える。
この重なりは、二つが同じページにあればページは正しいので、警告にとどめる。
引用とラベルの無い注は、番号が正しく出るので数えない。

位置は重なった範囲とし、最初のノードが借りた位置を持つときは、0609 のとおり構成の位置を副の位置に添える。
文言は次のとおりとする。

```text
同じ位置に<種類>が <数> 個あり、番号、目次、一覧を区別できません。ブロックコマンドなら、一回の呼び出しで一つだけ返すように分けてください
同じ位置に、ページをたどる印（索引の印、チャンネルの項目、ラベル付きの注）が <数> 個あり、ページを区別できません
```

G04015 は、[root ADR 0798](0798-write-pdfs-stopped-only-by-golems-own-checks.md) の `--force-print` で通せるコードに加えない。
紙面の番号が誤っているからである。

### 第二段：順番で区別する

`SrcSpan` に、同じ範囲の中の順番 `spanNth` を足す。
順番は 0 から数え、既定は 0 である。
等価と順序は、ファイル、始まり、終わり、順番をこの順に比べる。
`Show` は、順番が 0 なら今と同じ文字列を返し、0 でなければ順番を添える。

順番を振る場所は一つとする。
golem-assemble に関数 `tellApart` を置き、[Evaluate.hs の `assembleResults`](https://github.com/tett23/golem/blob/b267ed8e542f4daf4da0e09209af4bd16224b39e/modules/golem-evaluate/src/Golem/Evaluate.hs#L643-L644) で、`assemble` に渡す文書の全体へ一度だけ当てる。
本のフィルタと `resolveSeparators` の後なので、区切りの関数が返したブロックにも順番が付く。
すべての章を文書の順にたどり、対象のノードに、範囲ごとに一つの通し番号を 0 から振る。
種類が違っても、範囲が同じなら続けて数える。
PDF では、種類の違うノードが範囲だけの同じ表に入るからである。
同じファイルを二度並べた章も、続けて数える。

対象は、見出し、一覧の出力、図版、コード、表、定理の段落、式のブロック、段落の中のディスプレイ数式、式の行、索引の印、チャンネルの項目、引用、注である。
ほかのノードの順番は 0 のままにする。
区切りも対象にしない。
`bookSeparators` は、`resolveSeparators` が作った範囲と名前の組で引く。
区切りの順番は 0 のままなので、今のキーでそのまま引ける。

順番は、ノードの区別だけに使う。

- diagnostic の位置は、出口で順番を 0 に戻す。範囲は変えない。
- S0 の範囲をキーにする表（G04007 の位置の `acNumberSites`）は、順番を 0 にして引く。
- 原稿の位置を外へ渡す出力（ソースマップ、LSP）は、今のとおり範囲だけを渡す。

### diagnostic の出口

golem-syntax に、diagnostic の主の位置、副の位置、直しかたの範囲の順番をすべて 0 に戻す関数 `plainRanges` を置く。
副の位置は diagnostic を作った後に足すことがあるので（[G04001](https://github.com/tett23/golem/blob/b267ed8e542f4daf4da0e09209af4bd16224b39e/modules/golem-assemble/src/Golem/Assemble.hs#L984-L986) と [G04106](https://github.com/tett23/golem/blob/b267ed8e542f4daf4da0e09209af4bd16224b39e/modules/golem-assemble/src/Golem/Assemble.hs#L1361)）、作るときに戻すだけでは足りない。
CLI は `finishDiagnostics`（[Diagnostic.hs の 254–260 行](https://github.com/tett23/golem/blob/b267ed8e542f4daf4da0e09209af4bd16224b39e/modules/golem-syntax/src/Golem/Syntax/Diagnostic.hs#L254-L260)）で、LSP は `adjustForProfile` を当てる所（[Workspace.hs の 471 行](https://github.com/tett23/golem/blob/b267ed8e542f4daf4da0e09209af4bd16224b39e/modules/golem-lsp/src/Golem/Lsp/Workspace.hs#L471)）で、すべての diagnostic に当てる。

### 自動のアンカー

対象は、見出しの `id`（`h-<ファイル>-<始まり>`）、索引の印の `id`（`i-<ファイル>-<始まり>`）、チャンネルの項目の `id`（`c-<チャンネル>-<ファイル>-<始まり>`）である。
一つの文書の中で同じ名前の二つめから、`-2`、`-3` と続ける。
S1 が、文書ごとに、範囲と順番の組から `id` を引く表を作る。
`id` を書く所と、目次、索引、一覧からリンクを書く所は、どちらもこの表を引く。

数えるのは文書の中だけなので、同じファイルを二度並べた本の `id` は今と変わらない。
HTML はファイルごとに一つのページを書くので、二つの章の目次の項目は今と同じくそのページを指す。
ラベルから作る `id` は変えない。

### キャッシュ

golem-evaluate、golem-layout、golem-typeset のキャッシュは、範囲とともに順番を読み書きする。
形が変わるので、`evalMagic`、`cacheMagic`、`physicalMagic`、`flowMagic` の版を一つずつ上げる。

### 仕様書、diagnostic の一覧、マニュアル

- `docs/specifications.md` の「差し込みのある書式」の節：第一段で、番号のコードの表の後に G04015 と G04016 を足し、第二段で除く。
- 同じ仕様書の「意味論 IR のデータ型」の節：第二段で、データ型の欄に出さないものに順番を足す。
- 同じ仕様書の「フィルタが作ったノードの位置」の節：第二段で、同じ範囲を借りたノードも、それぞれの番号、目次の項目、ページを持つことを書く。
- `docs/diagnostics/04.md`：第一段で二つのコードを足す。第二段で状態を廃止にする。番号は再利用しない。
- 使い手のマニュアルの Emet の章：第一段で、一回の呼び出しで同じ種類の番号のある要素を二つ以上返すと番号が重なることと、コマンドを要素ごとに呼び分ければ避けられることを書く。フィルタが足す要素には避け方が無いことも書く。第二段でこの記述を消す。
- `samples/chemistry`：第一段では G04016 が 3 件出る。本は直さず、第二段で消えることを確かめる。

### ステータスの記録

第二段を実装したら、0609 のステータスの配列に、次の要素を足す。
0609 の位置の規則は変わらず、同じ範囲を借りたノードの区別が加わるので、補足とする。

```text
{"part":"実装すること の フィルタが作ったノードの位置","by":["docs/adr/0810-tell-nodes-at-the-same-place-apart.md"],"kind":"supplement"}
```

## 実装しないこと

- フィルタが足したノードに、原稿の新しい範囲を与えること。
- 段落に順番を振ること。段落は番号、目次、一覧のキーにならず、試した一例では、範囲が重なっても紙面は変わらなかった。
- 一回の呼び出しが返せるノードの数を制限すること。
- 同じファイルを二度並べた本の HTML を、章ごとの二つのページに分けること。
- プラグインの ABI と Emet のプログラムに順番を見せること。

## 型とデータ構造

```haskell
data SrcSpan = MkSrcSpan
  { spanFile :: !FileId,
    spanStart :: !Int,
    spanEnd :: !Int,
    -- | the order among the nodes at one range, from 0
    spanNth :: !Int,
    spanMade :: !Made,
    spanOrigins :: !(Maybe [Segment]),
    spanSourceNode :: !(Maybe SourceNode)
  }

-- golem-assemble

-- | G04015 and G04016, of the first stage alone.
overlapDiagnostics :: [Document] -> [Diagnostic]

-- | Numbers the nodes of a book that share a range.
tellApart :: [Document] -> [Document]

-- golem-syntax

-- | The diagnostic with every range at the order 0.
plainRanges :: Diagnostic -> Diagnostic
```

`mkSpan`、`SrcSpan` のパターンで作った値、`plainSpan` の結果は、順番が 0 である。

## 不変条件

I1 から I3 は第一段だけに、I4 から I10 は第二段に当てはまる。

- I1: G04015 と G04016 は、種類と範囲の組ごとに、その組の数えるノードが二つ以上あるときに限り一つ出る。
- I2: G04015 の重大度は dev で警告、prod でエラーであり、G04016 の重大度はどちらでも警告である。
- I3: 重なりの無い本では、第一段は、書き出される出力のバイトを変えない。
- I4: `tellApart` の後、どの二つの対象のノードも、範囲と順番の組が等しくない。
- I5: `tellApart` は、順番のほかの値を変えない。
- I6: 対象のノードの範囲がすべて違う本では、`tellApart` の後の順番はすべて 0 である。
- I7: 見出し、図版、コード、表、定理、式の行の番号は、同じノードをすべて違う範囲に書いた本の番号と等しい。
- I8: 目次の項目の番号、題、ページは、その見出しのものと等しい。索引とチャンネルの項目のページは、その印のあるページと等しい。一覧の中身は、その一覧の範囲に属するものと等しい。
- I9: 一つの HTML のページの中で、自動のアンカーは重ならず、目次、索引、一覧のリンクは、その項目の見出しか印のアンカーを指す。
- I10: CLI と LSP が出す diagnostic の主の位置、副の位置、直しかたの範囲の順番は、すべて 0 である。

| 入力 | 期待 | 不変条件 |
| --- | --- | --- |
| 章のない本 | diagnostic は無し。順番を振るノードも無し | I1, I4 |
| 表を一つ返すコマンドを一度呼ぶ | diagnostic は無し。順番は 0 | I1, I6 |
| 表を二つ返すコマンドを一度呼ぶ | 第一段で G04015 が一つ。第二段で番号は 1 と 2 | I1, I4, I7 |
| 表を二つ返す区切りの関数 | 第一段で G04015 が一つ。第二段で番号は 1 と 2 | I1, I4, I7 |
| 表とコードを一つずつ返すコマンドを一度呼ぶ | 種類が違うので diagnostic は無し。順番は 0 と 1 で、番号はどちらも 1 | I1, I4, I7 |
| キャプションの無い図版を、フィルタが同じ位置に二つ置く | 第一段で G04015 が一つ。後に続く図版の番号は今と同じ | I1, I7 |
| 番号のない見出しを、フィルタが同じ位置に二つ作る | 第一段で G04015 が一つ。第二段で目次の題が別々 | I1, I8 |
| 番号のない表を二つ返すコマンド | G04015 は無し | I1 |
| 原稿の式の後に、フィルタが式を一つ足す | 原稿の式が 1、足した式が 2 | I7 |
| 違うページに作った二つの索引の印 | それぞれのページとアンカー | I8, I9 |
| 同じ位置の索引の印とラベル付きの注が、違うページにある | 第一段で G04016 が一つ。第二段でそれぞれのページ | I1, I8 |
| 甲の印、一覧、乙の印、一覧を同じ位置に作る | 第一段で一覧に G04015、印に G04016 が一つずつ。第二段で索引は「甲」と「乙」 | I1, I8 |
| 始まりが同じで終わりが違う範囲の見出しが二つ | 順番は 0 のまま、アンカーの二つめに `-2` | I6, I9 |
| 同じファイルを二度並べた本 | PDF で第 1 章と第 2 章 | I4, I7 |
| 重なった二つの索引の印が G04106 の主の位置と副の位置になる | 範囲は今と同じ、順番はどちらも 0 | I10 |

## 受けいれ条件

- A1: 第一段の後、「重なりを起こす書き方」の六つの原稿で、dev の `golem check` が G04015 を出し、prod の `golem check` が非ゼロで終わる。
- A2: 第二段の後、同じ六つの原稿が、表の「正しい結果」のとおりに組める。
- A3: 第二段の後、重なりのないリポジトリの見本の本で、HTML、EPUB、プレーンテキスト、Markdown、PDF のバイトが、第二段の前と等しい。`manual` と `manual-dev` も、重なりが無ければこれに含める。
- A4: `samples/chemistry` の重なった 3 か所の索引のページが、印のあるページと等しい。
- A5: 第二段の後、PDF の目次と索引のリンクが、重なった見出しと印のそれぞれの位置へ移る。

## テスト設計

どのテストも、直す前に失敗することを確かめてから実装する。

- I1、I2：golem-driver のテストで、境界の表の原稿を組む。名前は `root ADR 0810 I1: one diagnostic for each kind and range` と `root ADR 0810 I2: the overlap is an error in prod` とする。
- I3：実装の前後のビルドで重なりの無い見本の本を組み、バイトを比べる。検出を切るテスト用の切り替えは、[root ADR 0495](0495-no-src-code-only-for-tests.md) に反するので置かない。結果は PR に書く。
- I4 から I6：golem-assemble のテストで、`tellApart` に無作為の文書を与えて確かめる。
- I7、I8：golem-driver のテストで、フィルタとコマンドの原稿を PDF、HTML、プレーンテキスト、Markdown に組み、番号と目次と索引を読む。
- I9：golem-html のテストで、一つのページの `id` を集めて重なりを調べ、目次、索引、チャンネルのリンクの行先を、項目の見出しか印と照らす。
- I10：golem-syntax のテストで `plainRanges` を確かめる。golem-driver と golem-lsp のテストで、同じ位置に作った二つの索引の印から G04106 を出し、主の位置と副の位置の順番を見る。
- A1、A2、A5：六つの原稿を golem-driver のテストの入力に置き、I1、I7、I8 のテストと同じ仕組みで確かめる。
- A3、A4：実装の前後のビルドで見本の本を組み、バイトとページを比べる。結果は PR に書く。

範囲をキーにする箇所を取りこぼすと、順番の付いたノードが引けず、番号が消える。
I7 と I8 のテストは、この消えかたも失敗として拾う。

## トレードオフ

`SrcSpan` の等価を変えるので、影響は範囲を比べるすべての箇所に及ぶ。
その代わりに、番号、目次、索引、リンクのキーが一度に直り、後から足す表も同じ誤りをしない。
種類の違うノードが同じ範囲を持つだけの本でも、順番は 0 でなくなることがある。
順番は出力に書かないので、今正しく組める本の出力は変わらない見込みであり、A3 で確かめる。

比べた案は次のとおりである。

| 案 | 採らない理由 |
| --- | --- |
| 番号の表ごとに、範囲と順番の組をキーの型にする | 等価は変わらないが、番号、目次、索引、リンク、アンカーの表を一つずつ直す。直し忘れた表は、今と同じく黙って重なる |
| 順番を種類ごとに数える | 索引の印、チャンネルの項目、ラベル付きの注は PDF で同じ表に入るので、種類が違っても重なる |
| 番号をノードそのものに入れる | 表は要らなくなるが、番号の無い索引の印、一覧の中身、目次のページは直らない |
| 借りる範囲を少しずつずらす | 0609 I7 に反し、diagnostic が原稿の誤った場所を指す |
| `restoreBlocks` の推測を広げる | 元のノードに対応しない、足されたノードには戻す範囲が無い |
| 一回の呼び出しで二つ以上返すことをエラーにする | 正しい使い方を禁じる。フィルタが足すノードには避け方が無い |

第一段だけの間は、フィルタで見出しを二つ以上足す本が、prod で組めなくなることがある。
今はその本が誤った番号のまま入稿できるので、止めるほうを選ぶ。

## メンテナーが決めること

- 二段に分けるか、第二段だけを入れるか。勧めは二段である。第一段は番号の振りかたを変えず小さいので、誤った番号の入稿を先に止められる。
- 第一段の G04015 を prod でエラーにするか、警告にとどめるか。勧めはエラーである。

## 参考文献

- [root ADR 0495](0495-no-src-code-only-for-tests.md)（テストのためだけのコードを置かない）
- [root ADR 0609](0609-report-filter-emet-and-manifest-diagnostics-at-their-source.md)（フィルタが作ったノードの位置）
- [root ADR 0610](0610-emet-book-filters-over-the-whole-document.md)（本のフィルタと段階）
- [root ADR 0641](0641-theorems-and-number-formats.md)（定理と式の番号）
- [root ADR 0798](0798-write-pdfs-stopped-only-by-golems-own-checks.md)（`--force-print` で通せるコード）
- [PR 1836](https://github.com/tett23/golem/pull/1836)（フィルタが中身を変えた見出しと式の範囲を戻した直し）
