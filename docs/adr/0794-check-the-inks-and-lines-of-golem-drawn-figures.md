# ADR 0794: 入稿前の検査で、Emet の図版の中の色と線を調べる

Status: superseded [{"part":"調べる色と線 の ラベルの色","by":["docs/adr/0808-place-labels-in-emet-drawings.md"],"kind":"supplement"},{"part":"G09015 のうち、plates のスウォッチで代替色の和を調べる部分","by":["docs/adr/0838-check-finishing-plates-by-role.md"],"kind":"replace"}]

## 文脈

`golem preflight` は、Emet の図版の中で使った色も線の太さも読まない。
Emet の図版とは、原稿から呼んだ Emet の関数が `Layout.Drawing` か `Pdf.Program` で返す図版である（[root ADR 0579](0579-draw-emet-gradient-paths-from-ir.md)、[root ADR 0580](0580-return-typed-pdf-drawing-operators-from-emet.md)）。
このため、検査の結果は二つの向きに誤る。

一つめに、許した色空間だけの図版に警告が出る。
G09008 は、許さない色空間の図版を知らせる検査である。
CMYK か特色のスウォッチだけを使う図版にも、`rgb` の警告を出す。
メッセージは CMYK に変換した画像に替えるよう求めるが、替える画像は無い。

二つめに、同じ色と線を `@path` で描けば出る警告が、図版では出ない。
総インキ量の G09015 と、細すぎる線の G09018 がこれにあたる。
書き手は、図版の色と線も検査に通ったと受け取る。

原因は、図版を中身の分からない画像として扱うことにある。
G09008 の `rgb` は、[golem-pdf ADR 0009](../golem-pdf/adr/0009-svg-figures.md) が SVG の図版について決めた。
SVG の色は sRGB なので、SVG では正しい。
その後に加わった Emet の図版は、SVG と同じ `SvgFigure` の型を通るので、同じ扱いになった。

そこで、この ADR は、Emet の図版を、`@path` の線と同じように、中の色と線で検査すると決める。

## 調査した事項

ソースは、main のコミット `9654ef2c1df8c3e8f3c36bddbc7f0c46599a4605` を読んだ。
出力は、手元に入れた `golem 0.1.0-rc4` で、図版を一つだけ置いた本を `print` の設定で検査して調べた。

### 今の出力

| 置いたもの | G09008 | G09015 | G09018 |
| --- | --- | --- | --- |
| `Layout.Drawing` の、墨の 0.05mm の線 | `rgb` | 出ない | 出ない |
| `@path` の、墨の 0.05mm の線 | 出ない | 出ない | 出る |
| `Layout.Drawing` の、400% のスウォッチの塗り | `rgb` | 出ない | 出ない |
| `@path` の、400% のスウォッチの線 | 出ない | 出る | 出ない |
| TikZ の、CMYK の塗り | `rgb` | 出ない | 出ない |
| TikZ の、墨の 0.1pt（0.035mm）の線 | `rgb` | 出ない | 出ない |
| `@hide height=18mm` の黒塗り | `rgb` | 出ない | 出ない |

`@hide` の警告は、図版のパスが空のまま出る。
TikZ の塗りは、C、M、Y の版を調べる G09021 を有効にすると、ページの色として出る。

### 今の実装

- G09008 は、`SvgFigure` の中身を見ずに `rgb` を返す（[Preflight.hs の 360 行め](https://github.com/tett23/golem/blob/9654ef2c1df8c3e8f3c36bddbc7f0c46599a4605/modules/golem-preflight/src/Golem/Preflight.hs#L356-L360)）。
  SVG のファイル、Emet の図版、文字で描いた絵、TikZ、`@hide` は、どれも `SvgFigure` になる。
- `SvgFigure` の描画項目は、sRGB の項目と CMYK の項目に型で分かれている（[Drawing.hs の 45 行め](https://github.com/tett23/golem/blob/9654ef2c1df8c3e8f3c36bddbc7f0c46599a4605/modules/golem-pdf/src/Golem/Pdf/Drawing.hs#L45-L84)）。
  SVG のファイルは sRGB の項目だけを、`Layout.Drawing` は CMYK の項目だけを作る。
- 文字で描いた絵は、墨 100% で塗る `Layout.Drawing` として組む（[TextArt.hs の 66 行め](https://github.com/tett23/golem/blob/9654ef2c1df8c3e8f3c36bddbc7f0c46599a4605/modules/golem-typeset/src/Golem/Typeset/TextArt.hs#L66)）。
- TikZ と `@hide` の `SvgFigure` は、描画項目を持たない（[Figures.hs の 1010 行め](https://github.com/tett23/golem/blob/9654ef2c1df8c3e8f3c36bddbc7f0c46599a4605/modules/golem-typeset/src/Golem/Typeset/Flow/Figures.hs#L1010)、[Build.hs の 1661 行め](https://github.com/tett23/golem/blob/9654ef2c1df8c3e8f3c36bddbc7f0c46599a4605/modules/golem-typeset/src/Golem/Typeset/Flow/Build.hs#L1661-L1662)）。
- G09015 が読むスウォッチの表は、文字の色と、背景、罫線、パスの色から作る（[Draw.hs の 1201 行め](https://github.com/tett23/golem/blob/9654ef2c1df8c3e8f3c36bddbc7f0c46599a4605/modules/golem-typeset/src/Golem/Typeset/Draw.hs#L1200-L1206)、[同 3180 行め](https://github.com/tett23/golem/blob/9654ef2c1df8c3e8f3c36bddbc7f0c46599a4605/modules/golem-typeset/src/Golem/Typeset/Draw.hs#L3180)）。
  G09021 も、この表からスウォッチの名前を引く。
- G09018 が読む線の一覧は、罫線、下線などの行の飾り、パス、枠から作る（[Draw.hs の 3176 行め](https://github.com/tett23/golem/blob/9654ef2c1df8c3e8f3c36bddbc7f0c46599a4605/modules/golem-typeset/src/Golem/Typeset/Draw.hs#L3176)）。
  仕上がりの線への近さを調べる G09012 も、同じ一覧を読む。
- 検査に渡す図版の矩形は、ページや段で切った後のものである（[Draw.hs の 1191 行め](https://github.com/tett23/golem/blob/9654ef2c1df8c3e8f3c36bddbc7f0c46599a4605/modules/golem-typeset/src/Golem/Typeset/Draw.hs#L1191)）。

## 実装すること

この ADR は、[root ADR 0792](0792-paint-emet-drawings-on-their-plates.md) の後に実装する。
0792 が、図版の色に版を持たせるためである。

### 調べる色と線

調べるのは、図版の描画で実際に使う色と線である。

- `Layout.Path` の塗りと線。
- グラデーションのすべての停止点。
- `Pdf.Program` の、描画命令とシェーディングの時点の色と線幅。

色や線幅を設定しただけで描かなければ、数えない。

文字で描いた絵（[root ADR 0602](0602-kaomoji-ascii-art-and-emoji-shortcodes-in-emet.md)）も `Layout.Drawing` なので、Emet の図版と同じ規則で調べる。
塗りは墨だけなので、`print` の設定では警告が出なくなる。

### G09008（図版の色空間）

Emet の図版の色空間は、使う色から次のとおり決める。

| 使う色 | 色空間 |
| --- | --- |
| `cmyk` のスウォッチ | `cmyk` |
| `plates` のスウォッチ | 数えない |
| 色空間だけを指定した色 | `DeviceGray` は `gray`、`DeviceCMYK` は `cmyk`、`DeviceRGB` と `GolemSRGB` は `rgb` |
| 色も色空間も指定しない `Pdf.Program` の描画 | `rgb`（描画の初めの色空間が `GolemSRGB` のため） |

`plates` のスウォッチを数えないのは、特色と加工版を G09020 が受け持つためである。
許さない色空間が二つ以上あれば、PDF の図版と同じく、一つの diagnostic に並べる。

TikZ と `@hide` は、G09008 の対象から外す。
どちらもページの内容として描くので、色は G09021 と、ページの RGB を調べる G09108 が受け持つ。

SVG のファイルの図版は、これまでどおり `rgb` とする。

### G09015（総インキ量）

Emet の図版で使うスウォッチを、総インキ量の検査に加える。
総インキ量は、文字や背景と同じく、スウォッチの CMYK の和とする。
`plates` のスウォッチでは、代替色の和である。

メッセージには、色が等しいスウォッチの名前を書く。
等しいスウォッチがいくつもあれば、名前の順で最初のものとする。
図版の外で使った等しいスウォッチがすでに検査の対象なら、図版の色を足さない。

G09021 が引くスウォッチの表には、図版の色を加えない。

### G09018（細すぎる線）

Emet の図版の線を、紙面での太さで検査する。
紙面での太さは、線幅に、グループの変換と図版の配置による縮みを掛けた値である。

diagnostic は図版ごとに一つとし、最も細い線の太さを示す。
位置は図版とする。
線を直す場所が、`style.toml` ではなく図版にあるためである。

```text
線が細すぎます: 図版の線 <図版のパス>（0.05mm、0.10mm 未満、PDF の 14 ページ目）
```

重大度としきい値は、`[stroke-weight]` の設定をそのまま使う。
図版の線は、G09012 の対象に加えない。

### 仕様書と diagnostics の説明

仕様書の「図版の検査」の表に、Emet の図版の列を加える。
`docs/diagnostics/09.md` の G09008、G09015、G09018 の説明も改める。

### ステータスの記録

採択したら、次の二つの ADR のステータスの配列に要素を足す。

[golem-pdf ADR 0009](../golem-pdf/adr/0009-svg-figures.md):

```text
{"part":"プリフライト の G09008 の Emet の図版、文字で描いた絵、TikZ、`@hide`","by":["docs/adr/0794-check-the-inks-and-lines-of-golem-drawn-figures.md"],"kind":"supplement"}
```

[golem-cli ADR 0006](../golem-cli/adr/0006-preflight.md):

```text
{"part":"G09015 と G09018 の Emet の図版","by":["docs/adr/0794-check-the-inks-and-lines-of-golem-drawn-figures.md"],"kind":"supplement"}
```

## 実装しないこと

- SVG と PDF のファイルの図版では、線の太さと総インキ量を調べない。
- TikZ の図の線の太さと総インキ量は、この ADR では扱わない。
  今は検査から漏れているので、別に決める。
- 重ね刷りで重なった色の総量は計算しない。
  G09015 は、これまでどおりスウォッチ一つずつの値を調べる。
- 細い塗りの形は、線として数えない。

## 型とデータ構造

図版の描画項目から、検査に要る値を取り出す。

```text
DrawingUse = {spaces: Set<gray | rgb | cmyk>,
              paints: List<Paint>,
              thinnest: Rational?}
```

`Paint` は 0792 の型である。
`thinnest` は、最も細い線の紙面での太さであり、線が無ければ持たない。

検査に渡す写しには、次の二つを加える。
どちらも遅延して作り、`golem build` では計算しない。

```text
ImageView += {placed: Rect}                            -- 切る前の図版の矩形
View      += {figureSwatches: Map<Text, Percent × 4>}  -- 図版で使うスウォッチ
```

## アルゴリズム

紙面での太さは、線幅に、変換の最小の特異値を掛けて求める。
変換は、図版の配置の倍率と、線を引く時点までのグループの行列の積である。
その 2 × 2 の部分を `a b c d` とすると、最小の特異値 `σ` は次の式になる。

```text
S = a² + b² + c² + d²
D = ad − bc
σ = √((S − √(S² − 4D²)) / 2)
```

`σ` は、変換が線を最も細くする向きの倍率である。
縦横の倍率が等しければ、その倍率に一致し、回転では変わらない。

配置の倍率は、切る前の矩形を図版の寸法で割って求める。
回した図版では、矩形の幅と高さを入れ替える。

太さは sp の整数に丸めてから、しきい値と比べる。
浮動小数点数は使わない。

## 不変条件

- I1: Emet の図版の G09008 は、描画に使う色の色空間のうち `allowed` に無いものがあるときに限り出て、それをすべて並べる。
- I2: 図版で使うスウォッチの総インキ量が `max` を超えるとき、かつそのときに限り、そのスウォッチか、色の等しいスウォッチの G09015 が出る。
- I3: Emet の図版の G09018 は、紙面での太さが `min` 未満の線が図版にあるときに限り、図版ごとに一つ出る。
- I4: 図版に回転を加えても、ページや段で図版を切っても、G09018 の有無と太さは変わらない。
- I5: 描画に使わない色と線幅を加えても、どの検査の結果も変わらない。
- I6: Emet の図版、文字で描いた絵、TikZ、`@hide` を持たない本では、すべての検査の結果がこの変更の前と一致する。

| 入力 | 期待 | 不変条件 |
| --- | --- | --- |
| 空の命令列 | どれも出ない | I1, I2, I3 |
| `cmyk` のスウォッチだけ | `print` の設定で G09008 なし | I1 |
| `plates` のスウォッチだけで、`allowed` が `["gray"]` | G09008 なし | I1 |
| `cmyk` と `plates` で、`allowed` が `["gray"]` | G09008 が `cmyk` で一つ | I1 |
| `DeviceRGB` を指定し、色を指定せずに塗る | G09008 が `rgb` で一つ | I1, I5 |
| `DeviceRGB` を指定し、何も描かない | G09008 なし | I5 |
| 総インキ量が 350% と 351% のスウォッチ | 後だけ G09015 | I2 |
| 351% の停止点を持つグラデーション | G09015 が一つ | I2 |
| 本文と図版で同じ 400% のスウォッチ | G09015 が一つ | I2 |
| ちょうど 0.1mm の線と、それより 1sp 細い線 | 後だけ G09018 | I3 |
| 0.15mm の線を、0.5 倍に縮めて置く | G09018 が 0.08mm で一つ | I3 |
| 0.15mm の線を、30 度回して置く | G09018 なし | I4 |
| 0.05mm の線を持つ図版を、二つの段に分ける | G09018 が 0.05mm で一つ | I4 |
| SVG のファイルの図版 | G09008 が `rgb` で一つ | I6 |

## 受けいれ条件

- A1: `samples/green-inks` の検査で、G09008 が出ず、`total-360` と `total-400` の G09015 と、0.05mm の線を持つ図版の G09018 が出る。

## テスト設計

I1、I2、I3、I5 は、golem-preflight のテストで確かめる。
`Layout.Drawing` と `Pdf.Program` に、表の色と線を一つずつ置き、出た diagnostics を比べる。

I3 の太さと I4 は、倍率 0.5、1、2、角度 0、30、90 度、縦横の違う拡大の組み合わせで、求めた太さを期待値と比べる。
I4 の切った図版は、golem-driver のテストで、二つの段に分かれる図版を組んで確かめる。

I6 は、今あるプリフライトのテストが変わらず通ることで確かめる。
TikZ、`@hide`、文字で描いた絵の G09008 が出ないことは、golem-driver のテストで確かめる。

A1 は、`samples/green-inks/` で `golem preflight` を動かして確かめる。

## トレードオフ

墨だけの `cmyk` のスウォッチも、色空間は `cmyk` とする。
このため、`allowed` を `["gray"]` にした墨一色の本では、墨だけの図版にも G09008 が出る。
墨だけなら `gray` とする案は、PDF の図版の扱いと食い違うので採らない。

縦横の倍率が違う図版では、線の向きによらず、最も細くなる向きの太さで判定する。
細くならない向きの線にも警告が出ることがある。
代わりに、曲線の向きを調べずに済み、細い線を見落とさない。

図版で使ったスウォッチの名前を、評価の結果に残す案もある。
書き手が書いた名前を必ず示せるが、評価の結果の形式を変えることになる。
色の等しい別の名前が出ても、直す色は分かるので採らない。

## 参考文献

- ISO 32000-1:2008, 8.4.3.2 Line Width, 8.6.8 Colour Operators
