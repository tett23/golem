# ADR 0020: seac の部品が無いことを G08115 だけで報告する

Status: accepted-pending

## 文脈

[golem-pdf ADR 0019](0019-meet-the-pdf-x-4-readings-of-0017-in-golem-output.md) は、名前キーの CFF をすべての PDF の出力で CID キーの CFF に直すと決めた。
同じ ADR は、seac の形の `endchar` が指すグリフが元のフォントに無いときを、新しいコードの G08135 のエラーとした。

ところが、この原因には、すでに [root ADR 0420](../../adr/0420-validate-the-seac-components-of-embedded-cff.md) の G08115 がある。
G08115 は、サブセットを作る前に、原稿が使うグリフの seac の部品がフォントにあるかを確かめるエラーである。
そのため、部品の無い seac を一つ使うと、同じ誤りで G08115 と G08135 の二つが出る。

仕様書は、一つの誤りから生じた派生エラーを重ねて、直すべき箇所の数を水増ししないと決めている（`docs/specifications.md` の「もぐらの数がわからないもぐら叩きをさせない」）。
二つのコードは、使い手に二つの別の誤りがあるように見せる。
メンテナーは、二つのうち自然なほうに寄せると決めた。

## 調査した事項

ローカルの main（`dfa398987aa533c400e53de44ca35c23c9e0149e`）で確かめた。

### 二つのコードの出どころ

- G08115 は、サブセットの前の確かめ `checkCffReferences` が返す `SeacMissingComponent` から出る（[FontProvider.hs#L718-L721](https://github.com/tett23/golem/blob/dfa398987aa533c400e53de44ca35c23c9e0149e/modules/golem-typeset/src/Golem/Typeset/FontProvider.hs#L718-L721)、[FontProvider.hs#L765-L771](https://github.com/tett23/golem/blob/dfa398987aa533c400e53de44ca35c23c9e0149e/modules/golem-typeset/src/Golem/Typeset/FontProvider.hs#L765-L771)）。
  確かめるのは、原稿が使うグリフと .notdef だけである（[FontProvider.hs#L715](https://github.com/tett23/golem/blob/dfa398987aa533c400e53de44ca35c23c9e0149e/modules/golem-typeset/src/Golem/Typeset/FontProvider.hs#L715)）。
  条件は、seac のコードに StandardEncoding の字が無いか、その字の名前が charset に無いことである（[Cff.hs#L689-L705](https://github.com/tett23/golem/blob/dfa398987aa533c400e53de44ca35c23c9e0149e/modules/golem-font/src/Golem/Font/Cff.hs#L689-L705)）。
- G08135 は二か所から出る。
  - 一つは、同じ `SeacMissingComponent` から、G08115 と並べて出す（[FontProvider.hs#L722-L725](https://github.com/tett23/golem/blob/dfa398987aa533c400e53de44ca35c23c9e0149e/modules/golem-typeset/src/Golem/Typeset/FontProvider.hs#L722-L725)）。
  - もう一つは、CID キーに直す `cidKeyedCff` が返す `CidKeyedMissingComponent` を、`cffFontProgram` が G08135 にする（[FontProvider.hs#L799-L800](https://github.com/tett23/golem/blob/dfa398987aa533c400e53de44ca35c23c9e0149e/modules/golem-typeset/src/Golem/Typeset/FontProvider.hs#L799-L800)）。
    直す処理は、確かめと同じ `standardEncoding` と `sidGlyph` で部品を引く（[CidKeyed.hs#L245-L252](https://github.com/tett23/golem/blob/dfa398987aa533c400e53de44ca35c23c9e0149e/modules/golem-font/src/Golem/Font/CidKeyed.hs#L245-L252)）。

### 二か所目に届く入力

- 確かめにエラーがあると、PDF を書く処理はそこで止まり、CID キーに直す処理は動かない（[FontProvider.hs#L737-L738](https://github.com/tett23/golem/blob/dfa398987aa533c400e53de44ca35c23c9e0149e/modules/golem-typeset/src/Golem/Typeset/FontProvider.hs#L737-L738)）。
  そのため、原稿が使うグリフの部品の無い seac は、二か所目に届かない。
- 一方で、直す処理は、渡された CFF のすべてのグリフを見る（[CidKeyed.hs#L646-L650](https://github.com/tett23/golem/blob/dfa398987aa533c400e53de44ca35c23c9e0149e/modules/golem-font/src/Golem/Font/CidKeyed.hs#L646-L650)）。
  サブセットを作れないとき（`subsetFont` が `Nothing` を返すとき）は、元のフォントの全体が渡る（[FontProvider.hs#L742-L743](https://github.com/tett23/golem/blob/dfa398987aa533c400e53de44ca35c23c9e0149e/modules/golem-typeset/src/Golem/Typeset/FontProvider.hs#L742-L743)、[Font.hs#L675-L687](https://github.com/tett23/golem/blob/dfa398987aa533c400e53de44ca35c23c9e0149e/modules/golem-font/src/Golem/Font.hs#L675-L687)）。
  このとき、原稿が使わないグリフの部品の無い seac は、二か所目に届きうる。
  `subsetFont` が `Nothing` を返す CFF のフォントを実際に作れるかは、未確認である。

### テストと読み方

- 今のテストは、部品の無い seac で二つのコードが出ることを期待している（[PdfSpec.hs#L357-L361](https://github.com/tett23/golem/blob/dfa398987aa533c400e53de44ca35c23c9e0149e/modules/golem-driver/test/PdfSpec.hs#L357-L361)、[PdfX4FontsSpec.hs#L74-L81](https://github.com/tett23/golem/blob/dfa398987aa533c400e53de44ca35c23c9e0149e/modules/golem-driver/test/PdfX4FontsSpec.hs#L74-L81)）。
  [golem-pdf ADR 0019](0019-meet-the-pdf-x-4-readings-of-0017-in-golem-output.md) I8 の名前のテストは、ほかに golem-font の [CffSpec.hs#L412](https://github.com/tett23/golem/blob/dfa398987aa533c400e53de44ca35c23c9e0149e/modules/golem-font/test/CffSpec.hs#L412) にある。
- CID キーに直す処理は、壊れた CFF を FreeType と同じように読む（[CidKeyed.hs#L148](https://github.com/tett23/golem/blob/dfa398987aa533c400e53de44ca35c23c9e0149e/modules/golem-font/src/Golem/Font/CidKeyed.hs#L148)、[CidKeyed.hs#L235](https://github.com/tett23/golem/blob/dfa398987aa533c400e53de44ca35c23c9e0149e/modules/golem-font/src/Golem/Font/CidKeyed.hs#L235)、[CidKeyed.hs#L292](https://github.com/tett23/golem/blob/dfa398987aa533c400e53de44ca35c23c9e0149e/modules/golem-font/src/Golem/Font/CidKeyed.hs#L292)）。
  この読み方は `docs/golem-pdf/specifications.md` にすでに書いてあり、[root ADR 0420](../../adr/0420-validate-the-seac-components-of-embedded-cff.md) の確かめも同じく FreeType の読み方に合わせている。
- G08115 と G08135 は、どちらもまだリリースに入っていない（`git grep -c '^## G08115' v0.1.0-rc4 -- docs/diagnostics.md` が 0 件、`git tag --contains 088a56e08` が 0 件）。

## 実装すること

### 使うグリフ

この ADR で「使うグリフ」は、原稿が使うグリフと .notdef（グリフの番号 0）を指す。
サブセットの前の確かめも、サブセットも、この集合を見るからである（[FontProvider.hs#L715](https://github.com/tett23/golem/blob/dfa398987aa533c400e53de44ca35c23c9e0149e/modules/golem-typeset/src/Golem/Typeset/FontProvider.hs#L715)、[Font.hs#L680](https://github.com/tett23/golem/blob/dfa398987aa533c400e53de44ca35c23c9e0149e/modules/golem-font/src/Golem/Font.hs#L680)）。
「使わないグリフ」は、それ以外のグリフを指す。

### G08115 に寄せる

使うグリフの seac の部品がフォントに無いことは、G08115 だけで報告する。
G08115 に寄せるのは、G08115 がサブセットの前に出て、同じ確かめの G08107、G08108、G08114 から G08117 と同じ位置と並べ方を持つからである。
使うグリフについては、G08135 は G08115 と同じ条件でしか出ず、別の誤りを表さない。
使わないグリフについては、次の節で diagnostic を出さないと決める。

G08115 の位置、出す単位（フォントとグリフの番号の組ごとに一度）、並べ方、ほかの原因との順序、プリフライトでの扱いは、[root ADR 0420](../../adr/0420-validate-the-seac-components-of-embedded-cff.md) のままとする。

### 使わないグリフ

CID キーに直す `cidKeyedCff` は、使うグリフの集合を受け取る。

- 使わないグリフの seac の部品が無いとき、または使わないグリフの seac を読めない（`CidKeyedUnreadable` になる）ときは、そのグリフの CharString を長さ 0 にして書き、diagnostic を出さない。
  長さ 0 の CharString は、`docs/golem-pdf/specifications.md` の、オフセットが戻る項目と同じ形である。
  そのグリフは PDF のどこにも描かれないので、誤りとして使い手に直させる理由が無い。
  使わないグリフの seac を確かめないことは、[root ADR 0420](../../adr/0420-validate-the-seac-components-of-embedded-cff.md) の決まり（`docs/specifications.md` の「使わないグリフの seac は確かめない」）とも合う。
- 使うグリフの seac の部品が無いときは、`cidKeyedCff` はそのグリフの `CidKeyedMissingComponent` を返し、`cffFontProgram` はそれを G08115 にする。
  メッセージは G08115 の今のメッセージ（「CFF の seac の部品のグリフがフォントにありません: 」の後にパスとグリフ）、位置は `cffFontProgram` に渡したファイルの先頭（ビルドでは `style.toml` の先頭）とする。
  この経路は、確かめが先に止めるので、確かめと直す処理の判定がずれたときにだけ通る。
  ずれたときに、使う字を黙って空にしないための守りである。
- 使うグリフの seac を読めないときは、今のまま G08108 とする。

`cffFontProgram` の、グリフから最初の文字の位置を引く引数は、使うグリフの集合に置き換える。

### G08135 を廃止する

G08135 は、どこからも出さない。

- `docs/diagnostics.md` の G08135 の節は、状態を「廃止」にする。
  「意味」に G08115 に寄せたことをこの ADR へのリンクと書き、「直し方」に G08115 を見るよう書く。
- G08115 の節の ADR の欄にこの ADR を、段階とモジュールの欄に golem-font の `Golem.Font.CidKeyed` を足す。
- [Embedded.hs](https://github.com/tett23/golem/blob/dfa398987aa533c400e53de44ca35c23c9e0149e/modules/golem-evaluate/src/Golem/Evaluate/Explain/Embedded.hs) は、[gen-embedded.sh](https://github.com/tett23/golem/blob/dfa398987aa533c400e53de44ca35c23c9e0149e/scripts/gen-embedded.sh) で作り直す。

### FreeType と同じ読み方を続ける

CID キーに直す処理が壊れた CFF を FreeType と同じように読むことは、今のまま続ける。
厳しく読むと、世に出回るフォントには埋め込めないものがあるとメンテナーは判断した。
[root ADR 0420](../../adr/0420-validate-the-seac-components-of-embedded-cff.md) の確かめも同じ読み方なので、確かめと直す処理の読み方がそろう。

### 文書

- `docs/specifications.md` と `docs/golem-pdf/specifications.md` の、部品の無い seac を G08135 とする文を、G08115 とする文に直す。
  `docs/golem-pdf/specifications.md` には、使わないグリフの部品の無い seac と読めない seac を長さ 0 の CharString にして書くことを足す。
- `manual/appendices/e-errors.gm` の G08135 の項を除く。
  G08114 などの項は、今のままでよい。

### ステータスの記録

採択したら、[golem-pdf ADR 0019](0019-meet-the-pdf-x-4-readings-of-0017-in-golem-output.md) のステータスを、次の要素を持つ `superseded-pending [...]` にする。

```text
{"part":"実装すること の CID キーの CFF","by":["docs/golem-pdf/adr/0020-report-a-missing-seac-component-once-as-g08115.md"],"kind":"replace"}
{"part":"実装すること の diagnostic","by":["docs/golem-pdf/adr/0020-report-a-missing-seac-component-once-as-g08115.md"],"kind":"replace"}
{"part":"不変条件 の I8","by":["docs/golem-pdf/adr/0020-report-a-missing-seac-component-once-as-g08115.md"],"kind":"replace"}
{"part":"テスト設計 の I8","by":["docs/golem-pdf/adr/0020-report-a-missing-seac-component-once-as-g08115.md"],"kind":"replace"}
```

置き換えるのは、これらの部分のうち G08135 と I8 についての決定だけである。
CID キーへの直し方と G08134 は変えない。

## 実装しないこと

- G08115 の位置を、そのグリフを使った最初の文字に変えること。位置は [root ADR 0420](../../adr/0420-validate-the-seac-components-of-embedded-cff.md) の決まりのままとする。
- G08107、G08108、G08114、G08116、G08117 の条件、順序、位置を変えること。
- CFF を FreeType より厳しく読むこと。

## 不変条件

- I1: どの入力でも、G08135 は出ない。
- I2: G08115 の数は、使うグリフのうち、[root ADR 0420](../../adr/0420-validate-the-seac-components-of-embedded-cff.md) の確かめで最初に当たる原因が「seac の部品が無い」であるものの、フォントとグリフの番号の組の数に等しい。
- I3: G08115 が一つでも出たときは、PDF は書かれない。G08115 も、ほかの PDF を止めるエラーも出ないときは、PDF が書かれる。
- I4: `cidKeyedCff` は、使わないグリフの seac の部品が無いか読めないとき、`Right` を返し、そのグリフの CharString を長さ 0 にする。
- I5: `cffFontProgram` は、使うグリフの `CidKeyedMissingComponent` を、G08115、渡したファイルの先頭、G08115 のメッセージで返す。
- I6: `cidKeyedCff` は、使うグリフの seac の部品が無いとき、そのグリフの `CidKeyedMissingComponent` をグリフの番号の順に返す。

| 入力 | 期待 | 不変条件 |
| --- | --- | --- |
| seac を使わない名前キーの CFF | G08115 も G08135 も無い、PDF あり | I1, I2, I3 |
| 部品がある seac を一つ使う | G08115 も G08135 も無い、PDF あり | I1, I2, I3 |
| 基の部品が無い seac を一つ使う | G08115 が一つ、PDF なし | I1, I2, I3 |
| 基とアクセントの両方の部品が無い seac を一つ使う | G08115 が一つ、PDF なし | I1, I2, I3 |
| 部品の無い seac を二つのグリフで使う | G08115 が二つ、PDF なし | I1, I2, I3 |
| 部品の無い seac の同じグリフを原稿で二度使う | G08115 が一つ、PDF なし | I2, I3 |
| .notdef が部品の無い seac で、原稿はほかのグリフだけを使う | G08115 が一つ、PDF なし | I2, I3 |
| `bchar` に字が無く、`achar` が 256 の seac を一つ使う | G08114 が一つ、G08115 は無い | I1, I2 |
| 部品が seac で、その部品の部品が無い | G08116 が一つ、G08115 は無い | I1, I2 |
| 使わないグリフが部品の無い seac で、`cidKeyedCff` に渡す | `Right`、そのグリフの CharString の長さが 0 | I4 |
| 使わないグリフの seac の部品がまた seac で、`cidKeyedCff` に渡す | `Right`、そのグリフの CharString の長さが 0 | I4 |
| 使うグリフ二つが部品の無い seac で、`cidKeyedCff` に渡す | `CidKeyedMissingComponent` が二つ、番号の順 | I6 |
| 部品の無い seac を使うグリフを `cffFontProgram` に直に渡す | G08115、渡したファイルの先頭 | I5 |
| プリフライトで部品の無い seac を一つ使う | G08115 が一つ | I1, I2 |
| PDF/X-4 の出力で部品の無い seac を一つ使う | G08115 が一つ、PDF なし | I1, I2, I3 |

## 受けいれ条件

- A1: I1 から I6 のテストが通る。
- A2: `docs/diagnostics.md` で G08135 の状態が「廃止」になり、`Embedded.hs` がその文書から作り直されている。

## テスト設計

- テストの名前は `golem-pdf ADR 0020 I<番号>: …` とする。
  `golem-pdf ADR 0019 I8` の名前の二つのテストは、golem-driver の `PdfX4FontsSpec.hs` のものを `golem-pdf ADR 0020 I2, I3` に、golem-font の `CffSpec.hs` のものを `golem-pdf ADR 0020 I6` に付け直す。
- I1 から I3 は、golem-driver の `PdfSpec.hs` と `PdfX4FontsSpec.hs` の今のテストの期待から G08135 を除き、表の入力を足して確かめる。プリフライトの行は、今の [root ADR 0420](../../adr/0420-validate-the-seac-components-of-embedded-cff.md) のプリフライトのテストに足す。
- I4 と I6 は、golem-font の `CffSpec.hs` で `cidKeyedCff` に表の入力を渡して確かめる。
- I5 は、golem-driver のテストで `cffFontProgram` を直に呼んで確かめる（今の呼び出しと同じ置き場所）。
- A2 は、`sh scripts/gen-embedded.sh` を動かした後に差分が無いことと、ソースで使うコードと「使用中」の状態の対応を確かめる今の diagnostics のテストが通ることで確かめる。

## トレードオフ

- G08115 の位置は `style.toml` の先頭で、G08135 の「そのグリフを使った最初の文字」より粗い。
  位置を細かくするには [root ADR 0420](../../adr/0420-validate-the-seac-components-of-embedded-cff.md) の位置の決まりを変える必要があり、G08107、G08108、G08114 から G08117 の仲間と位置がずれる。
  この ADR では、コードを一つにすることだけを決める。
- 使わないグリフを黙って空にするのは、出力を黙って変えることに見える。
  ただし、そのグリフは PDF のどこにも描かれないので、描かれる結果は変わらない。
  使うグリフを空にすることは、G08115 で止める。
- FreeType と同じ読み方は、壊れたフォントを埋め込む。
  厳しく読むと、世に出回るフォントが埋め込めなくなるので、この読み方を選ぶ。

## 参考文献

- [golem-pdf ADR 0019](0019-meet-the-pdf-x-4-readings-of-0017-in-golem-output.md)
- [root ADR 0420](../../adr/0420-validate-the-seac-components-of-embedded-cff.md)
- Adobe Technical Note #5177, The Type 2 Charstring Format（seac の形の `endchar`）
