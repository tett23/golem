# ADR 0897: 本の全体の PDF を `golem lsp` が組み、変わったページを挙げる

Status: accepted-pending

## 文脈

本の全体のプレビューは、変更のたびに `golem build` を新しく起動し、全ページを画像にしている。
ユーザーマニュアル（582 ページ、以下「マニュアル」）では、`golem build` に 138 G、`shem render` に 47 G の命令がかかる。
G は 10 億を表す。
1 文字を足したときに画像が変わるのは、多くの場合 1 ページだけである。

[root ADR 0896](0896-reuse-the-last-build-of-a-book-in-memory.md) は、前のビルドの結果を使って、本の全体を速く組み直す関数を決める。
この関数を使うには、ビルドの間で終わらないプロセスと、変わったページを知らせる応答が要る。

この ADR は、言語サーバー `golem lsp` に、本の全体を組む要求を足すことを決める。
v3 の GUI での編集（図版の移動とフィット、フレーム、段組み、文字、段落）も、同じ要求で画面に反映する。

## 調査した事項

コードは [`2bccb82e8`](https://github.com/tett23/golem/tree/2bccb82e8) で読んだ。
計測の条件とすべての値は、[計測の記録](../benchmarks/2027-01-02-resident-incremental-build.md) にある。

### 言語サーバーがすでに持つもの

`golem lsp` は、本の評価の結果と、保存していない本文をメモリに持つ。
開いているシートだけを組む要求 `golem/sheetPdf`（[root ADR 0830](0830-build-only-the-open-sheet-in-the-language-server.md)）は、この結果から PDF を組む。
組版の関数は golem-cli が渡すので、golem-lsp は golem-driver に依存しない。
そのため、本の全体を組む要求も、評価をやり直さずに同じ形で足せる。

### 変わったページを挙げられるか

試作は、ビルドごとに、前のビルドから変わったページの番号を挙げた。
4 冊の 60 組の状態を 72 dpi の画像で比べると、画像が変わったのに挙がらなかったページはなかった。

画像が同じなのに挙がったページは、13 組にあった。
マニュアルの前のほうに段落を足したときは、画像が変わったのは 6 ページだが、606 ページのすべてが挙がった。
試作が、ページの中身のほかに、フォントや画像の PDF の中での番号も比べたためである。

試作のコードには、挙げ漏れの恐れが二つある。
どちらも、変えて試してはいない。

- 網点にした画像は、比べる一覧から除いてある（[Draw.hs](https://github.com/tett23/golem/blob/75009d766d79c597b53d122c1c820f624cc43b39/modules/golem-typeset/src/Golem/Typeset/Draw.hs#L1450)）。
- フォントの中身だけを替えても、字形の番号が同じなら、ページの命令列は変わらない。

### ページを選んで描けるか

`shem render` と `shem separate` は、`--pages 1,3,5-7` の形で、描くページを選べる（[shem の仕様書](https://github.com/tett23/shem/blob/f37c758/docs/specifications.md)）。
マニュアルを 156 dpi で描く命令数は、全ページで 46.6 G、3 ページで 1.1 G だった。

Aleph が `shem render` に渡せるのは、今は `1-N` の形だけである（[guard.rs](https://github.com/tett23/aleph/blob/75b536b8/src-tauri/src/guard.rs#L333-L345)）。

## 実装すること

### 1. 要求 `golem/bookPdf` を足す

`golem lsp` に、独自の要求 `golem/bookPdf` を足す。
この要求は、プロジェクトの本の全体を印刷用の PDF に組み、4 つのファイルを指定されたフォルダに書く。
4 つとは、PDF、`layout-map.json`、`pages.json`、`page-values.json` である。
中身は、同じ原稿と同じ出版プロファイルで `golem build --target pdf --no-notices --source-map` を、プロファイル dev、トンボなしで動かしたときと同じである。

本文には、エディタの保存していない内容を使う。
評価を待っている変更があれば、待ち時間を置かずに評価してから組む。
本の全体の評価が終わる前に来た要求は、終わるのを待ってから組む。
`golem/sheetPdf` のように仮の番号で先に答えること（[root ADR 0872](0872-set-the-open-sheet-before-the-whole-book-is-evaluated.md)）はしない。
組むときは、プロジェクトの前の状態を渡し、できた状態を残す（[root ADR 0896](0896-reuse-the-last-build-of-a-book-in-memory.md)）。

サーバーは、対応していることを、初期化の応答の `experimental.golem.bookPdf` を `1` にして知らせる。
[golem-lsp ADR 0001](../golem-lsp/adr/0001-language-server.md) が言語サーバーでしないと決めた S2 の実行とプレビューを、この要求に限って行う。
採択するときに、同 ADR の Status に、置き換えた部分を書く。

### 2. 変わったページを、中身で比べて挙げる

応答の `changed` に、`since` で指定されたビルドから変わったページの番号を並べる。
クライアントは、`changed` にないページの画像を描き直さない。

ページが変わったかは、次のものを前と比べて決める。

- ページの大きさと箱（仕上がり、塗り足し）。
- 描いた中身。フォント、画像、図版は、PDF の中での番号の代わりに、次の二つのハッシュで書く。
- そのページが使うフォントごとに、元のフォントのファイルとフェイスと軸の値のハッシュ。
- そのページが使う画像と図版ごとに、XObject の全体のハッシュ。

XObject の全体とは、その辞書とストリームと、そこから参照でたどれるすべてのオブジェクトである。
色空間、ICC プロファイル、`SMask`、特色の定義、フォームの `BBox` と `Matrix` と `Group` と `Resources` を含む。
オブジェクトの番号は、たどった順の番号に替えてから直列化し、そのバイト列のハッシュを取る。
網点にした画像は、変換した後の XObject で比べる。

この四つから、ページごとに一つの SHA-256 を作る。
`changed` は、前のビルドのハッシュと違うページの一覧である。

次のものは、変わっても紙面の画像が変わらないので、`changed` に入れない。

- フォントや画像の、PDF の中での番号。
- 構造木の番号、しおり、リンクの行き先、`/ActualText`。
- サブセットに入った、そのページが使わない字形。

本の全体の描き方に関わる値が変わったときは、`changed` を `all` とする。
出力インテント、特色の定義、PDF の版がこれに当たる。
これらの値のハッシュも、ページごとのハッシュと一緒に残す。

### 3. どのビルドからの変更かを、クライアントが指定する

応答は、そのビルドの名前 `revision` を持つ。
クライアントは、画像を持っているビルドの `revision` を、次の要求の `since` で渡す。
サーバーは、最後に応答したビルドの名前と、ページごとのハッシュを残す。
残した名前と `since` が違うか、`since` がないときは、`changed` を `all` とする。

ハッシュは、組むための状態（[root ADR 0896](0896-reuse-the-last-build-of-a-book-in-memory.md)）とは別に残す。
1 ページ 32 バイトなので、マニュアルでも 20 KB に届かない。
そのため、メモリの上限で状態を捨てた本でも、次の応答は変わったページだけを挙げる。
ハッシュは、プロジェクトを外したときに捨てる。

これで、応答を受け取る前に取り消した要求があっても、クライアントの画像は古いまま残らない。

### 4. 走る組版を一つにする

一つのプロジェクトで同時に走る `golem/bookPdf` は、多くて一つとする。
新しい要求が来たら、走っている組版を止め、古い要求には `RequestCancelled` を返す。
止めた組版は、前の状態も、ページごとのハッシュも、`outputDir` のファイルも変えない。
止まった理由ごとの状態の扱いは、[root ADR 0896](0896-reuse-the-last-build-of-a-book-in-memory.md) の表に従う。

`golem/sheetPdf` とは別に数え、互いに止めない。
組版は別のスレッドで行い、diagnostics と補完を待たせない。

### 5. フォントの許可とエラーは `golem/sheetPdf` に合わせる

許可のないフォントが一つでもあれば、何も書かず、足りないフォントの計画を返す（[root ADR 0591](0591-build-with-externally-approved-font-inputs.md)）。
組めない本では、何も書かず、`RequestFailed` を返す。
組めたときに出た警告は、応答の `diagnostics` に、`golem --json build` と同じ形で並べる。
応答の `publication` と、選び直したときの扱いも `golem/sheetPdf` と同じにする（[root ADR 0848](0848-build-editions-from-shared-sheets.md)）。

4 つのファイルは、一時フォルダに書き終えてから置き換える。
途中で失敗したら、4 つとも前のものに戻す。

## Aleph と shem に必要になる変更

Aleph では、「全体」のプレビューを `golem build` の起動から `golem/bookPdf` に替え、`changed` のページだけを描いて画像を差し替え、`shem render` に渡す `--pages` の形を `1,3,5-7` まで広げる変更が要る。
今の「全体」は保存した後に組む（[aleph ADR 0056](https://github.com/tett23/aleph/blob/main/docs/adr/0056-wait-before-building-pages.md)）ので、組み始める時機も決め直す。
shem は、今の `--pages` で足り、必ず要る変更はない。
プロセスの起動と PDF の解析が残るが、3 ページで 0.08 秒だった。
くわしい設計は、この ADR を採択した後に、Aleph の ADR で決める。

## 実装しないこと

- **見えているページを先に返すこと。** 後の ADR で決める。前の番号から始めた試作では、原稿の評価と割り付けが終わるまでが CPU 時間の 30% なので、先に返せば待ちを 3 割ほどにできる見込みがある。ただし、数ページだけの PDF と対応表を返す別の応答が要る。書いているあいだの速い表示には、`golem/sheetPdf` が使える。直した本文を送ってから応答までの中央値は、5 枚のシートで 0.75 秒から 1.16 秒だった（[計測の記録](../benchmarks/2026-12-31-sheet-pdf-time.md)）。
- **`pdf` のほかの出力を組むこと。** `pdf-screen`、名前付きの PDF 出力、ゲラ、HTML は、これまでどおり `golem build` で組む。
- **`golem build` と入稿用の書き出しを、この要求に替えること。** 書き出しは、必ず一から組む。
- **PDF と対応表を、変わった分だけ書くこと。** 対応表はマニュアルで 99.6 MB あり（試作の出力の大きさ、[sizes.txt](https://github.com/tett23/golem/blob/2a44b8cf28c7c7555981aadeca0ffc974115b68e/poc-results/resident/data/sizes.txt)）、毎回すべてを書く。形を変えるなら、読む側の Aleph と一緒に決める。

## 型とデータ構造

```typescript
type BookPdfParams = {
  root: string; // プロジェクトの URI
  outputDir: string; // 4 つのファイルを書くフォルダ（絶対パス）
  approvedFonts: { sha256: string; face: number }[]; // 許可を得たフォント
  since?: string; // クライアントが画像を持っているビルドの revision
};
type BookPdfResult =
  | {
      kind: "built";
      publication: string | null; // 組むのに使った出版プロファイル
      revision: string; // このビルドの名前。サーバーを起動し直しても重ならない
      pdf: string;
      layoutMap: string;
      pages: string;
      pageValues: string;
      pageCount: number;
      changed: "all" | number[]; // 1 から数えたページの番号。小さい順で、重ならない
      diagnostics: Diagnostic[]; // golem --json build と同じ形
    }
  | { kind: "font-approval"; publication: string | null; fonts: FontPlan["fonts"] };
```

ページの数が減ったときは、`pageCount` より後ろの画像を捨てる。
増えたページは `changed` に入れる。

```haskell
-- golem-lsp。golem-cli が関数を渡す。状態の中身は、golem-lsp からは見えない
data BookSetter = forall state. BookSetter
  { bkSet :: Reuse state -> BookAsk -> IO (Either [Text] (BookAnswer, Maybe state)),
    bkLiveLimit :: !LiveBytes
  }

data BookAnswer
  = BookBuilt !BookFiles ![PageHash] ![Diagnostic]
  | BookFontApproval !FontPlan

changedPages :: [PageHash] -> [PageHash] -> [Int] -- 前、今
```

`Reuse` は [root ADR 0896](0896-reuse-the-last-build-of-a-book-in-memory.md) の型で、golem-lsp と golem-driver の両方が依存するパッケージに置く。
`revision` は、golem-lsp が付ける。

## 不変条件

- `I1`: `changed` にないページを、shem が描いた画像は、`since` のビルドの同じ番号のページの画像とバイト単位で同じである。
- `I2`: `since` が、サーバーが最後に応答したビルドの名前と違うとき、`changed` は `all` である。
- `I3`: `built` の応答を返した時点で、`outputDir` の 4 つのファイルは、応答したビルドのものである。置き換えているあいだの並びは保証しない。
- `I4`: 取り消した要求、失敗した要求、`font-approval` を返した要求は、`outputDir` のファイルと残した状態を変えない。
- `I5`: サーバーは、`outputDir` の外にファイルを作らず、変えず、消さない。
- `I6`: 一つのプロジェクトで同時に走る `golem/bookPdf` は、多くて一つである。
- `I7`: 組版が走っているあいだも、補完の応答と diagnostics は、組版の終わりを待たずに返る。GC の止まりは待つ。
- `I8`: 応答の `diagnostics` は、同じ原稿の `golem --json build` のものと、順と位置を含めて同じである。

| 入力 | 期待 | 不変条件 |
| --- | --- | --- |
| `since` がない最初の要求 | `changed` は `all` | I2 |
| サーバーを起動し直した後に、前の `since` で要求する | `changed` は `all` | I2 |
| 何も変えずに、続けて要求する | `changed` は空 | I1 |
| 1 ページだけの本で 1 文字を変える | `changed` は `[1]` | I1 |
| 最後のページがちょうど埋まる | ページの数は変わらず、`changed` にそのページがある | I1 |
| 最後のページから 1 行あふれる | `pageCount` が 1 増え、増えたページが `changed` にある | I1 |
| 終わりの章を消す | `pageCount` が減り、`changed` に `pageCount` を超える番号がない | I1 |
| 名前を変えずに、網点の画像の中身だけを替える | その画像のあるページが `changed` にある | I1 |
| 名前と字形の番号を変えずに、フォントの中身だけを替える | そのフォントを使うページが `changed` にある | I1 |
| 図版の中身が同じまま、フォントの並びだけが変わる | 画像の同じページは `changed` にない | I1 |
| 組んでいるあいだに次の要求 | 前の要求は取り消し、後の要求だけが書く | I4, I6 |
| 取り消した要求の後に、前の `since` で要求する | 前のビルドからの変更を返す | I1, I4 |
| メモリの上限で状態を捨てた後に、前の `since` で要求する | 変わったページだけを返す | I1, I2 |
| 名前と画素を変えずに、画像の `SMask` か ICC プロファイルだけを替える | その画像のあるページが `changed` にある | I1 |
| 本の全体の評価が終わる前に要求する | 評価の終わりを待ち、仮の番号のない PDF を返す | I3 |
| 警告のある本で、変わらない所に警告がある | 一から組んだときと同じ警告を返す | I8 |
| 原稿のエラーの後に直して要求する | 最後に組めたビルドからの変更を返す | I1, I4 |
| 4 つのうち三つ目のファイルを置き換えられない | 4 つとも前のものに戻る | I3, I4 |

## 受けいれ条件

- `A1`: マニュアルで、[計測の記録](../benchmarks/2027-01-02-resident-incremental-build.md) の `char`、`para-add`、`heading`、`figure` の変更をしたとき、`changed` のページの数が、72 dpi の画像が変わったページの数の 3 倍に 5 を足した数以下である。
- `A2`: マニュアルの `para-early` の変更で、`changed` のページの数が 100 以下である。試作は 606 だった。
- `A3`: マニュアルで 1 文字を足した後、要求を受けてから応答を返すまでの経過時間を、空いた M1 Max で 5 回測り、中央値が 8 秒以下である。計測の記録を `docs/benchmarks/` に、予算を `docs/budgets.md` の「手元のマシンで測る予算」に足す。
- `A4`: マニュアルで、状態を残した `golem lsp` に、`golem/bookPdf` が走っているあいだと、応答の後の 5 秒のあいだ、100 ミリ秒ごとに補完を要求する。応答までの時間の中央値が 100 ミリ秒以下、最大が 1 秒以下である。GC の止まりを含めて測る。
- `A5`: `docs/specifications.md` に、要求と応答の節を足す。

A1 と A2 の上限は、試作の値ではなく、中身で比べる形に替えた後の見込みである。
A3 の 8 秒は、`golem lsp` と同じ `-N2` で、いつもの番号から始める試作を動かした値から決めた。
1 文字を足したときの経過時間は 6.8 秒から 15.0 秒、CPU 時間は 6.8 秒から 7.7 秒だった（load average 24 から 33）。
混んだマシンの値なので、空いたマシンでは短くなると見込む。
届かないときは、計測を記録し、組むあいだだけ使うコアを増やすかを後の ADR で決める。

A4 の 1 秒は、混んだマシンの試作で大きな GC が止めた時間（199 ミリ秒から 2,129 ミリ秒、中央値 393 ミリ秒）から決めた。
最大の 2,129 ミリ秒は load average が高いときの値なので、空いたマシンでは 1 秒に収まると見込む。
届かないときは、止まりの短い GC（`--nonmoving-gc`）を試す。

## テスト設計

- I1 は、golem-cli のテストで確かめる。一つの小さい本に、文字、段落、見出し、図の幅、画像の中身、網点の画像の中身、フォントの中身、スタイルの値、行数、ノンブル、特色の定義の変更を順に重ねる。段階ごとに全ページを `shem render` で描き、`changed` にないページの画像を前と比べる。
- フォントの中身だけを替える fixture は、OFL の小さいフォントの字形の輪郭を一つ変えて作る。
- 番号の並びだけが変わる場合は、前のページで使うフォントの順が入れ替わる原稿で確かめる。
- I2 から I6 は、言語サーバーに要求を送るテストで、境界の表の行ごとに一つ以上書く。
- I7 は、終わる時機をテストが決められる偽の関数を渡して確かめる。
- I8 は、警告の出る本の変更の列で、`golem --json build` の diagnostics と比べる。
- A1 から A4 は、`scripts/samples/book-pdf.sh` を足して手元で測る。

## 採らなかった案

- **`golem build --watch` のような、別の常駐のコマンド**: 評価の結果と保存していない本文を、言語サーバーと二重に持つことになる。メモリも二重に要る。
- **サーバーが、直前の応答からの変更だけを返す**: クライアントが応答を一つ取りこぼすと、画像が古いまま残る。`since` があれば、取りこぼしても正しい。
- **クライアントが、二つの PDF を比べて変わったページを探す**: PDF の中の番号が動くと、中身の同じページも違って見える。ページを作った golem のほうが、正しく安く比べられる。
- **shem が、ページの画像のハッシュを返す**: 全ページを描いてからしか分からないので、描く時間が減らない。

## トレードオフ

- 言語サーバーのメモリが増える。大きさと上限は [root ADR 0896](0896-reuse-the-last-build-of-a-book-in-memory.md) で決める。
- 独自の要求が一つ増え、`golem/sheetPdf` と似た引数と応答を二つ保守する。
- ページを比べる範囲を広げるので、画像が同じでも挙がるページが少し残る。描き直しが増えるだけで、画面は正しい。
- 大きな GC のあいだ、補完も止まる。状態が大きいほど長くなる。
- プレビューの PDF は、エディタの保存していない内容から組む。保存したファイルから組む `golem build` の出力とは、保存するまで一致しない。

## 参考文献

- [計測の記録（2027-01-02）](../benchmarks/2027-01-02-resident-incremental-build.md)
- [試作の調査の記録（2027-01-02）](../research/2027-01-02-resident-incremental-build-trials.md)
- [root ADR 0830: 開いているシートだけの PDF を、`golem lsp` が組む](0830-build-only-the-open-sheet-in-the-language-server.md)
- [root ADR 0872: 本の全体の評価を待たずに、開いているシートの PDF を返す](0872-set-the-open-sheet-before-the-whole-book-is-evaluated.md)
- [root ADR 0896: 前のビルドから変わらない所を使い回して、本の全体を組む](0896-reuse-the-last-build-of-a-book-in-memory.md)
- [aleph ADR 0361: ページのプレビューを、本の全体と開いているシートで切り替える](https://github.com/tett23/aleph/blob/main/docs/adr/0361-preview-only-the-open-sheet.md)
