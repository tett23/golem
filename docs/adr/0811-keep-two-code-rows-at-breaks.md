# ADR 0811: コードブロックを分けるとき、どの部分にもコードの行を二行以上置く

Status: accepted-pending

## 文脈

コードブロックを段やページの境で分けるとき、前後に残す行の数の下限が決まっていない。
[golem-driver ADR 0017](../golem-driver/adr/0017-pdf-code-blocks.md) は、段落の孤立行と寡婦行に当たる制御を「実装しないこと」に挙げ、一行から分けてよいと決めた。

しかし、改ページの最適化（[root ADR 0655](0655-choose-page-breaks-by-dynamic-programming.md)、[root ADR 0656](0656-optimise-page-breaks-per-spread.md)）は、空いた行の数の二乗の和を小さくするので、この自由を使う。
[PR 1831](https://github.com/tett23/golem/pull/1831) の作業で組んだ見本 complex-horizontal では、7 行のコードの最後の一行 `fi` だけが 14 ページから 15 ページに送られた。

一方、段落と表には下限がある。
段落は `keep-first-lines` と `keep-last-lines`（[root ADR 0261](0261-keep-options-of-paragraph-styles.md)）、表は `keep-first-rows` と `keep-last-rows`（[root ADR 0646](0646-keep-two-body-rows-at-table-breaks.md)）で決め、既定はどれも 2 である。
この ADR は、コードブロックにも同じ下限を置く。

## 調査した事項

ソースは origin/main の `d173c9b29` で読んだ。
ビルドとテストは動かしていない。

- **格子の配置**：最初の部分の下限は `fcFirst` 行、続きの部分の下限は 1 行であり、入るだけの行を置く（[`placeCodeFromStep`](https://github.com/tett23/golem/blob/d173c9b29771e1ffa4852a3e08dd373e671ab964/modules/golem-layout/src/Golem/Layout/Paginate.hs#L945-L986)）。後に残る行の数は見ない。
- **自由な配置**：下限は同じである（[`placeCodeStep`](https://github.com/tett23/golem/blob/d173c9b29771e1ffa4852a3e08dd373e671ab964/modules/golem-layout/src/Golem/Layout/Paginate/Physical.hs#L2311-L2386)）。この下限が段の高さを超えると、G07162 で組版を止める。
- **行の数え方**：折り返した続きの行と空行も一行と数える（docs/specifications.md の「コードブロック」）。ファイル名の行もコードの行の並びに入るので、`fcFirst` は「ファイル名の行の数 + 1」である（[`Figures.hs`](https://github.com/tett23/golem/blob/d173c9b29771e1ffa4852a3e08dd373e671ab964/modules/golem-typeset/src/Golem/Typeset/Flow/Figures.hs#L911)）。
- **padding と背景**：部分ごとに、行と上下の `padding` を収める最も少ない格子の行を占め、背景を塗る（[`codeSpan`](https://github.com/tett23/golem/blob/d173c9b29771e1ffa4852a3e08dd373e671ab964/modules/golem-layout/src/Golem/Layout/Code.hs#L142-L153)）。
- **部分ごとの付属物**：キャプションは最初の部分だけに、`[code].continued` の文言の一行は最後を除く部分に足す。行番号の列の幅はブロックの最大の番号で決まり、分ける位置は番号に影響しない（同じ節）。
- **見出しとの保持**：見出しは、キャプション、`fcFirst` 行、続きの文言の量と同じ段に置く（[`nextNeed`](https://github.com/tett23/golem/blob/d173c9b29771e1ffa4852a3e08dd373e671ab964/modules/golem-layout/src/Golem/Layout/Paginate/Decide.hs#L101-L103)、[`firstNeed`](https://github.com/tett23/golem/blob/d173c9b29771e1ffa4852a3e08dd373e671ab964/modules/golem-layout/src/Golem/Layout/Paginate/Physical.hs#L1242-L1249)）。`@no-page-break`、`keep-with-next`、可視の区切りの後にコードブロックが来るときも、この量を使う。前がコードブロックの `@no-page-break` は、置き方を変えない（docs/specifications.md の「改ページの手での制御」）。
- **段落の規則**：[`splitAtBreak`](https://github.com/tett23/golem/blob/d173c9b29771e1ffa4852a3e08dd373e671ab964/modules/golem-layout/src/Golem/Layout/Paginate/Decide.hs#L252-L259) が置く行の数を決め、空の段でも守れなければ入るだけ置いて G07113 の notice を出す。
- **設定**：段落スタイル `code` は `keep-first-lines` を受けず、書けば G03144 になる。`[code]` の表にも、分け方のキーは無い（docs/specifications.md の `code` と `[code]` の節）。
- **列挙のテスト**：[root ADR 0204](0204-pagination-invariants-by-exhaustive-small-inputs.md) の列挙はコードを含まない。[root ADR 0208](0208-widen-lightweight-formal-methods.md) は、コードを後から足す要素に挙げた。今あるコードの列挙（`PaginateElementsEnum.hs`）は一行のコードだけなので、分かれない。
- **Lean のモデル**：`experiments/pagination-proof/Physical.lean` の `placeCode` は、今の下限を写している。

### 影響を受ける見本とテスト

PR 1831 の作業で作られた、変更の前と後の PDF から文字を取り出し、原稿のコードブロックと照らした。
空行を数えていないので、数は目安である。
PDF を作ったコミットは未確認である。

| 見本 | 照らせたブロック | 分かれたもの（前、後） | 一行だけの端か、3 行以下の分割（前、後） |
| --- | --- | --- | --- |
| complex-horizontal | 5 のうち 3 | 0、1 | 0、1 |
| manual | 344 のうち 344 | 31、30 | 10、8 |
| manual-dev | 76 のうち 74 | 5、5 | 1、0 |

golden の `pdf-complex-horizontal.txt` は、前の PDF と同じ組み方なら、照らせた 3 つについては変わらない。
complex-vertical（4 行、17 行と `@listing` の 6 行）と、ほかの見本への影響は未確認である。
今の下限での分け方を期待値に持つ単体テストは、少なくとも `modules/golem-layout/test/Main.hs` の 2212〜2234 行、`PaginateSpec.hs` の 351〜354 行、`PhysicalPaginateSpec.hs` の 312〜315 行にある。

## 実装すること

この ADR で「コードの行」は、組んだ後の一行を指す。
折り返した続きの行と空行を含み、キャプション、ファイル名の行、続きの文言の行を含まない。

1. 分けたコードブロックのどの部分にも、コードの行を 2 行以上置く。したがって、3 行以下のブロックは分けない。
2. 段に入る行の数を今と同じに数え、後に 1 行だけが残るなら、置く行を一行減らす。減らした結果が 2 行に足りなければ、その部分を次の段から置く。最初の部分なら、キャプションとファイル名の行も共に送る。
3. 空の段か見出しだけの段でも 1 の規則を守れなければ、今と同じ置き方をする。このとき G07113 の notice をコードブロックごとに一度出す。文面は「段の行が足りないので、コードブロックを 2 行に満たない部分に分けました」とする。
4. 見出しなどが同じ段に保つ「コードブロックの最初の部分」は、コードの 2 行、3 行以下のブロックでは全体とする。
5. 格子の配置、自由な配置、改ページの最適化の候補、回り込みの図版の領域で切れる部分に、同じ規則を使う。
6. G07162 の判定は、今の下限（コードの 1 行）のまま変えない。
7. ゲラのキャッシュの版（`cacheMagic`、`physicalMagic`、`flowMagic`）を上げる。
8. Lean のモデルと照合の入力を、新しい規則に合わせる。
9. 仕様書の「コードブロック」と「改ページ」の節、マニュアル、docs/diagnostics/07.md の G07113 を直す。

下限は 2 に固定し、設定のキーを足さない。
`[code]` に `keep-first-lines` と `keep-last-lines` を足す案は、表の設定とそろい、値を 1 にすれば今の組み方に戻せる。
しかし、2 以外の値を求める要望は確かめておらず、二つのキーの検査、diagnostic、文書と、値の組み合わせのテストが増える。
キーは後から既定 2 で足せるので、必要になったときに足す。

採択のとき、[golem-driver ADR 0017](../golem-driver/adr/0017-pdf-code-blocks.md) の「改ページ」と、[golem-driver ADR 0023](../golem-driver/adr/0023-code-block-book-features.md) の「キャプション」と「続きの表示」の、一行で足りるとする部分を、この ADR が変えたと記録する。
実装は、ゲラのキャッシュの版と Lean の証明を同じく変える PR 1831 のマージの後に行う。

## 実装しないこと

- コードの構文のまとまりや、折り返す前の一行を単位にして分け目を選ぶこと。
- コードブロックを分けない指定や、`@no-page-break` の前のコードブロックの最後の行を送る規則を足すこと。
- HTML と EPUB のコードブロックの分け方を変えること。

## 型とデータ構造

`FCode` に、分け目の両側の下限を持つ欄 `fcKeep :: !Keep` を足し、値を `Keep (ファイル名の行の数 + 2) 2 False` とする。
今の `fcFirst` は、空の段に無理に置くときと G07162 の判定に使う下限として残す。

置く行の数は、段落と同じ `splitAtBreak` で決める。
段落では続きの部分に `kFirst` を当てないが、コードブロックでは、続きの部分の始めの下限として `kLast` の 2 を当てる。
回り込みの図版の領域の後では、続きの部分が空でない段から始まり、一行だけの部分ができうるからである。

## 不変条件

- I1: G07113 を出さないコードブロックが二つ以上の部分に分かれるとき、どの部分もコードの行を 2 行以上持つ。
- I2: コードの行が 3 行以下のブロックは、G07113 を出さない限り分かれない。
- I3: すべてのコードの行は、ちょうど一度、原稿の順に置かれる。
- I4: コードの行が 4 行以上あり、空の段に、最初の部分ならコードの 2 行、続きの部分ならコードの 3 行が入るブロックは、G07113 を出さない。
- I5: `page-breaking = "greedy"` で、今の組み方のすべてのコードブロックが I1 と I2 を満たす本は、配置が変わらない。
- I6: 脚注が無く、行送りがどれも版面の格子と等しい本では、格子の配置と自由な配置が同じ行で分ける。
- I7: 今 G07162 を出さない入力は、この ADR の後も G07162 を出さない。
- I8: 送った図版の無い本では、見出しの直後のコードブロックの最初の部分は、空の段に見出しと共に入るなら、見出しと同じ段にある。

次の表では、段の行の数を 10、`padding` を 0 とし、断りがなければ前に段落がある。
「残り」は、その段に残る格子の行の数である。

| 入力 | 期待 | 不変条件 |
| --- | --- | --- |
| 0 行 | 何も置かない | I3 |
| 1 行、残り 1 | 今の段に置く | I2, I5 |
| 2 行で残り 1、または 3 行で残り 2 | 全体を次の段に置く | I2 |
| 4 行、残り 3 | 2 行と 2 行に分ける | I1 |
| 21 行、空の段から | 10 行、9 行、2 行に分ける | I1, I3, I4 |
| 4 行、残り 4、`padding` で k 行が k + 1 行の格子を占める | 2 行と 2 行に分け、前の部分は格子の 3 行を占める | I1 |
| ファイル名の行と 3 行、残り 3 | 全体を次の段に置く | I2 |
| 5 行、`continued` あり、残り 4 | 3 行と文言、2 行に分ける | I1 |
| 見出し 1 行と 5 行、残り 2 | 見出しから次の段に置く | I8 |
| 3 行、段の行の数が 2、空の段から | 2 行と 1 行に分け、G07113 を一つ出す | I3, I7 |

## 受けいれ条件

- A1: I1 から I8 のテストが通る。
- A2: PR 1831 を含む版で組んだ complex-horizontal で、`fi` を含む 7 行のコードが I1 を満たす。
- A3: 変わった golden と、見た目の回帰テストの参照を PR の説明に挙げ、どの変化もコードブロックの分け方かその後の送りで説明できる。
- A4: `experiments/pagination-proof/check.sh` が終了コード 0 で終わる。

## テスト設計

- I1 から I5、I7、I8：golem-layout に、コードの行 0〜6、段の行の数 1〜8、前の行の数、`padding`、キャプション、ファイル名、`continued`、見出しの有無を変えた列挙を足す。[root ADR 0204](0204-pagination-invariants-by-exhaustive-small-inputs.md) の要素の候補には足さないので、その入力の数は変わらない。足す時間は未計測である。
- I5 は、今の下限（`fcKeep = Keep 1 1 False`）の結果と比べる。I6 は、同じ列挙を二つの配置で組んで比べる。
- 回り込みの図版で切れる部分は、`AvoidSpec.hs` に例を足す。最適化の候補は、`fi` の例を小さくした入力で確かめる。
- A2 と A3 は、PDF を組んで目で確かめる。

## トレードオフ

- 段の終わりの空きが増え、ページの数が増えることがある。manual での増減は未確認である。
- 見出しや可視の区切りが後のコードブロックと同じ段に保つ量が増える。段が極端に短い本では、区切りについて、今は組める原稿が G07134 で止まりうる。段落の規則でも同じことが起きる。
- 長い一行が二行に折り返すと、原稿では一行だけの部分ができうる。段落と同じく組んだ後の行で数え、規則を一つに保つ。
- G07113 を広げずに黙って分ける案は退けた。守れなかったことが利用者に見えず、最適化も、その分け方を避ける手がかりを失う。

## 参考文献

なし
