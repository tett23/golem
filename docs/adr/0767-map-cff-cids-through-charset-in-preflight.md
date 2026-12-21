# ADR 0767: プリフライトは CID キーの CFF の使用 CID を charset で GID に引いてから CharStrings と FDSelect を調べる

Status: accepted

## 文脈

`golem preflight` の `font-subset` の規則（G09113）は、[root ADR 0676](0676-font-integrity-preflight.md) で入った。
0676 は、使用コードを Encoding で CID に変え、CID キーの CFF では charset を引いて実在するグリフまで追うと決めている（0676 の「アルゴリズム（実際に描く字と抽出する文字列）」の節）。
また、CID キーの CFF では、CharStrings の個数とインデックス、charset、FDSelect と FDArray の参照を確かめると決めている（0676 の「入力と埋め込みのテーブル」の節）。

しかし、下書きの時点の `origin/main`（`7474f2153`）の実装は、使用 CID をそのまま CharStrings の番号として扱う。
そのため、使用 CID が CharStrings の個数以上になる CID キーの CFF では、フォントが壊れていなくても G09113 の error を出す。
Golem が組んだ見本の `samples/kanikosen` の PDF では、この error が 1171 件出た。
`print` の既定では G09113 は error なので、`golem preflight` は 1 で終わり、入稿前の検査として使えない。

この ADR は、0676 の決定を変えずに、実装を 0676 のとおりに直す。
CID キーの CFF では、使用 CID を charset で GID に引き、その GID で CharStrings の範囲と FDSelect を調べる。

## 調査した事項

下書きの時点の `origin/main`（`7474f2153`）の作業木と、そこから作った `golem 0.1.0-rc4` の実行ファイルで、次のことを確かめた。

### 実装が CID を CharStrings の番号として扱っていること

[FontSubset.hs の `checkBareCff`](https://github.com/tett23/golem/blob/7474f2153/modules/golem-preflight/src/Golem/Preflight/FontSubset.hs#L475-L481) は、使用 CID の `c` が CharStrings の個数 `nGlyphs` 以上なら `使用 CID に対応する CharStrings が範囲外です` を出す。
比べる前に charset を引く処理は無い。
使用 CID の集まり `allCids` は、ページの使用コードと、組版の期待値の `egSubsetGid` を合わせたものである（[FontSubset.hs#L485-L487](https://github.com/tett23/golem/blob/7474f2153/modules/golem-preflight/src/Golem/Preflight/FontSubset.hs#L485-L487)）。
期待値の `egSubsetGid` には、組版が CID を入れている（[Draw.hs#L1224](https://github.com/tett23/golem/blob/7474f2153/modules/golem-typeset/src/Golem/Typeset/Draw.hs#L1224)）。

FDSelect の形式 0 の検査も、同じく CID を GID として使う。
[FontSubset.hs#L604-L613](https://github.com/tett23/golem/blob/7474f2153/modules/golem-preflight/src/Golem/Preflight/FontSubset.hs#L604-L613) は、ページの使用コードから得た CID（`usedCids`。期待値の CID は含まない）のうち `c < nGlyphs` のものだけを選び、FDSelect の `selOff + 1 + c` の位置の値を読む。
`nGlyphs` 以上の CID は調べずに飛ばす。
`nGlyphs` より小さい CID でも、CID と GID が異なれば、別のグリフの FD を読む。

charset の検査（[FontSubset.hs#L563-L582](https://github.com/tett23/golem/blob/7474f2153/modules/golem-preflight/src/Golem/Preflight/FontSubset.hs#L563-L582)）は、形式 0 の長さだけを確かめ、形式 1 と 2 は中を読まずに通す。

[FontSubsetSpec.hs の `minimalBareCff`](https://github.com/tett23/golem/blob/7474f2153/modules/golem-preflight/test/FontSubsetSpec.hs#L56) は、charset を「グリフ 1 が CID 1」とする。
CID と GID が等しいので、今のテストではこの誤りが表に出ない。

### 見本の PDF での再現

`sh samples/prepare.sh` を済ませた作業木の `samples/kanikosen` を一時ディレクトリに写し、`golem build --target pdf` で組み直してから `golem preflight` を走らせた。
`golem preflight` は 1 で終わり、G09113 を 1171 件出した。
1171 件はすべて `JHKEYV+NotoSerifJP-Regular` の「使用 CID に対応する CharStrings が範囲外です」で、たとえば次の行である。

```text
style.toml:1:1: error[G09113]: 埋め込みフォントが壊れています: JHKEYV+NotoSerifJP-Regular の CFF （使用 CID に対応する CharStrings が範囲外です、期待 <17895、実際 17926）
```

同じ PDF に埋め込んだ `JHKEYV+NotoSerifJP-Regular` の CFF（`FontFile3` の `CIDFontType0C`）を、外部のライブラリを使わない Python のスクリプトで読み、次の値を得た。

| 項目 | 値 |
| --- | --- |
| Top DICT の ROS | あり（CID キー） |
| CharStrings の個数 | 17895 |
| charset の形式 | 1 |
| charset が並べる CID の最大 | 65362 |
| charset のうち CID が 17895 以上のグリフ | 12381 |
| FDSelect の形式 | 3 |
| diagnostic が挙げた CID（重複なし） | 1171 個、最小 17926、最大 65362 |
| そのうち charset にある CID | 1171 個 |

diagnostic が挙げた CID は、どれも charset にあり、charset を引けば 17895 より小さい GID に当たる。
したがって、この 1171 件はどれもフォントの破損ではない。
同じ PDF のもう一つのサブセット `ODBGDQ+NotoSerifJP-Regular` は、charset に 17587 以上の CID を 12205 個持つが、G09113 は 0 件だった。

同じ版の機能の試験で一時ディレクトリに組んであった `samples/emet-book` と `samples/monet-catalog` の PDF でも、`golem preflight` は 1 で終わり、G09113 をそれぞれ 882 件と 99 件出した。
どちらも、すべてが「使用 CID に対応する CharStrings が範囲外です」だった。
この二つは組み直さずに、置いてあった PDF をそのまま検査した。

### 仕様書と diagnostic の一覧

仕様書の [`golem preflight` の節](../specifications.md#golem-preflight) は、`font-subset` が `FontFile3`（裸の CFF の `CIDFontType0C`）を照合すると書くが、charset で CID を引くことは書いていない（`docs/specifications.md` の 15670 行）。
仕様書は、CID キーのフォントの charset が字の名前ではなく CID を並べることを、seac の検査の説明で書いている（`docs/specifications.md` の 7136 行）。
golem-preflight のライブラリは golem-font に依存しないので、golem-font の CFF の読み取りをそのままは使えない（`modules/golem-preflight/golem-preflight.cabal` の `library` の `build-depends`）。

## 実装すること

### 1. charset を読んで CID から GID への対応を作る

`Golem.Preflight.FontSubset` に、CID キーの CFF の charset を読み、CID から GID への対応を返す関数を足す。
GID 0 は CID 0 とし、GID 1 から `nGlyphs - 1` までを charset の形式 0、1、2 に従って読む。
charset が `nGlyphs - 1` 個のグリフを並べる前にバイト列が尽きたときは、違反とする。
形式 0 の原因の文は今の `CFF の format 0 charset が短すぎます` のままとし、形式 1 と 2 には新しい原因 `CFF の charset が短すぎます` を使う。
同じ CID が二つ以上のグリフに現れるときは、最も小さい GID を使う。

### 2. charset を引けないときは今の扱いを残す

対応を作るのは、Top DICT の charset のオフセットが 3 以上で、形式が 0、1、2 のどれかで、charset が `nGlyphs - 1` 個のグリフを並べ終えるときだけとする。
次の二つのときは対応を作らず、今と同じく使用 CID を GID として扱う。
CharStrings の個数以上の使用 CID は、今の「使用 CID に対応する CharStrings が範囲外です」の違反とする。

一つ目は、Top DICT に charset のオフセットが無いときと、オフセットが 0 から 2 の定義済みの charset のときである。
今の検査はこれらを違反にしていない（[FontSubset.hs#L569-L572](https://github.com/tett23/golem/blob/2479fd9d0/modules/golem-preflight/src/Golem/Preflight/FontSubset.hs#L569-L572)）。
この ADR は charset で CID を引く誤りを直すだけなので、ここに新しい違反を足さない。

二つ目は、charset が短すぎるとき、範囲外のとき、読めないとき、形式が未対応のときである。
これらは、今の違反か 1 の新しい違反で一度報告する。
途中まで読んだ対応で CID を引くと、読めなかった残りのグリフの CID がすべて charset に無い違反になる。
一つの破損が使用 CID の数だけの違反に広がるので、途中まで読んだ対応は使わない。

### 3. 使用 CID を GID に引いてから CharStrings の範囲を調べる

CID キーの CFF で 1 の対応を作れたときは、`allCids` のどの CID も、まず 1 の対応で GID に引く。
対応に無い CID は、新しい原因「使用 CID が CFF の charset にありません」の違反とする。
対応にある CID は、その GID を CharStrings の個数と比べる。
facts の `cid` には CID を、`gid` には引いた GID を載せる。

CID キーでない CFF（Top DICT に ROS が無いもの）は、今の扱いを変えない。

### 4. FDSelect を GID で引く

FDSelect の形式 0 は、使用 CID ではなく、3 で引いた GID の位置を読む。
引いた GID は charset から作るので、いつも `nGlyphs` より小さく、`nGlyphs` 以上の CID を飛ばす今の条件は要らなくなる。
charset に無い CID は、3 の違反で報告するので、FDSelect では調べない。
2 で対応を作らないときは、今と同じく CID の位置を読み、`nGlyphs` 以上の CID を飛ばす。
形式 3 の扱いは変えない。

### 5. 仕様書を直す

仕様書の `golem preflight` の節の `font-subset` の段落（`docs/specifications.md` の 15670 行）に、CID キーの CFF では使用 CID を charset で GID に引き、CharStrings の範囲と FDSelect をその GID で調べることを書く。
diagnostic の一覧の G09113 の節（`docs/diagnostics/09.md`）の主な原因に、使用 CID が charset に無いことを足し、`scripts/gen-embedded.sh` で埋め込みの説明を作り直す。

## 実装しないこと

- [root ADR 0676](0676-font-integrity-preflight.md) の決定、規則の重大度、diagnostic のコードは変えない。
- 字の形の比較や、CharString の中身の検査は足さない。
- PDF の書き出しとフォントのサブセット化は変えない。
  `samples/kanikosen` で調べた範囲では、diagnostic が挙げた CID はどれも charset にあり、直すのは検査の側である。
- golem-preflight に golem-font への依存を足さない。
  charset の読み取りは `checkBareCff` が今読んでいるバイト列の中で閉じるので、パッケージの依存を変えずに直せるからである。

## 不変条件

- I1: CID キーの CFF で、charset にあり、引いた GID が CharStrings の個数より小さい使用 CID については、CID が CharStrings の個数以上であっても、G09113 の「使用 CID に対応する CharStrings が範囲外です」を出さない。
- I2: CID キーの CFF で、charset に無い使用 CID ごとに、G09113 の「使用 CID が CFF の charset にありません」をちょうど一つ出す。
- I3: CID キーの CFF の FDSelect の形式 0 の検査は、使用 CID を charset で引いた GID の位置の FD を読み、その FD が FDArray の個数以上のときだけ違反を出す。
- I4: CID と GID が等しい charset（形式 0 で GID `g` が CID `g`）の CFF で、使用 CID がどれも CharStrings の個数より小さいときは、この ADR の前と後で G09113 の結果が等しい。
- I5: charset の形式が 0、1、2 のどれでも、charset が `nGlyphs - 1` 個のグリフを並べる前に尽きるときは charset が短すぎる違反をちょうど一つ出し、尽きないときは一つも出さない。
- I6: CID キーの CFF で、charset のオフセットが無いか 0 から 2 のとき、または charset が短すぎるときは、CharStrings の個数以上の使用 CID ごとに「使用 CID に対応する CharStrings が範囲外です」をちょうど一つ出し、「使用 CID が CFF の charset にありません」を一つも出さない。

| 入力 | 期待 | 不変条件 |
| --- | --- | --- |
| 使用 CID が無い | G09113 なし | I1 |
| グリフ 2 個、charset がグリフ 1 を CID 1 に、使用 CID が 1 | G09113 なし | I1, I4 |
| グリフ 2 個、charset がグリフ 1 を CID 1000 に（形式 1）、使用 CID が 1000 | G09113 なし | I1 |
| グリフ 2 個、charset がグリフ 1 を CID 1000 に、使用 CID が 999 | charset に無い CID の違反が一つ | I2 |
| グリフ 2 個、charset がグリフ 1 を CID 1 に、使用 CID が 2 | charset に無い CID の違反が一つ（前は CharStrings が範囲外の違反） | I2 |
| グリフ 3 個、charset がグリフ 1 を CID 2、グリフ 2 を CID 1 に、FDSelect の形式 0 が GID 1 を FD 0、GID 2 を FD 5 に、FDArray が 1 個、使用 CID が 2 | FDSelect の違反なし | I3 |
| 上と同じで、使用 CID が 1 | FDSelect の違反が一つ | I3 |
| グリフ 3 個、形式 0 の charset が CID を 1 個だけ並べて尽きる | charset が短すぎる違反 | I5 |
| グリフ 3 個、形式 1 の charset が範囲を一つも持たずに尽きる | charset が短すぎる違反 | I5 |
| グリフ 3 個、形式 2 の charset がちょうど 2 個のグリフを並べる | charset の違反なし | I5 |
| グリフ 2 個、charset のオフセットが 0、使用 CID が 1 | G09113 なし | I6 |
| グリフ 2 個、charset のオフセットが 0、使用 CID が 2 | CharStrings が範囲外の違反が一つ | I6 |
| グリフ 3 個、形式 1 の charset が範囲を一つも持たずに尽きる、使用 CID が 5 | charset が短すぎる違反と、CharStrings が範囲外の違反が一つずつ | I5, I6 |

## 受けいれ条件

- A1: `samples/kanikosen`、`samples/emet-book`、`samples/monet-catalog` を組み直した PDF で、`golem preflight` が「使用 CID に対応する CharStrings が範囲外です」を一件も出さない。
- A2: `golem-preflight` と `golem-driver` の今のテストがすべて通る。

## テスト設計

`modules/golem-preflight/test/FontSubsetSpec.hs` の `minimalBareCff` を、charset の形式、並べる CID、FDSelect を引数で選べる形に広げ、不変条件の表の行ごとにテストを足す。
テストの名前は `root ADR 0767 I1: …` のように、この ADR の番号と不変条件の番号で始める。

- `root ADR 0767 I1, I4: …` は、表の 1 行目から 3 行目を確かめる。
- `root ADR 0767 I2: …` は、表の 4 行目と 5 行目で、違反の数と facts の `cid` を確かめる。
- `root ADR 0767 I3: …` は、表の 6 行目と 7 行目で、FDSelect の違反の有無を確かめる。
- `root ADR 0767 I5: …` は、表の 8 行目から 10 行目を確かめる。
- `root ADR 0767 I6: …` は、表の 11 行目から 13 行目を確かめる。
- A1 は手で確かめる。
  `sh samples/prepare.sh` の後に、三つの見本をそれぞれ一時ディレクトリに写して `golem build --target pdf` と `golem preflight` を走らせ、見本ごとの G09113 の件数を実装のプルリクエストに書く。
- A2 は CI の `build` ジョブで確かめる。

## トレードオフ

charset を読む分だけ、CID キーの CFF ごとの検査の時間が増える。
charset は一つのフォントにつき一度読めばよく、増える時間はグリフの数に比例する。

charset に無い CID を新しい原因として分けるので、今は「CharStrings が範囲外」として報告される本当の破損の一部が、別の原因の文で出る。
コードは G09113 のままなので、`preflight.toml` の設定と終了コードは変わらない。

## 参考文献

- [root ADR 0676](0676-font-integrity-preflight.md)
- [FontSubset.hs](https://github.com/tett23/golem/blob/7474f2153/modules/golem-preflight/src/Golem/Preflight/FontSubset.hs#L445-L488)
- [FontSubsetSpec.hs](https://github.com/tett23/golem/blob/7474f2153/modules/golem-preflight/test/FontSubsetSpec.hs#L24-L76)
