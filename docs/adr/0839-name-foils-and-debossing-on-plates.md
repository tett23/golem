# ADR 0839: 箔の種類とデボスを版に書く

Status: accepted-pending

## 文脈

箔押しの入稿では、箔を押す場所に加えて、どの箔を使うかを伝える。
Golem の `[[plate]]` に書けるのは、版の名前、用途、代替色、高さだけである。
箔の色名や番号を書く欄が無いので、書き手は版の名前に混ぜるか、別の紙で伝える。

型押しの向きも書けない。
用途の `emboss` は、紙を浮き出させる加工か、沈める加工かを決めていない。
沈める加工（デボス）を頼むときに `emboss` と書くと、逆向きに仕上がるおそれがある。

そこで、この ADR は、版に材料の名前を書く欄と、デボスの用途を足す。

## 調査した事項

ソースは、Golem の main のコミット `256b29947` 、Shem のコミット `a59c2b1`、Aleph のコミット `627661ac` で読んだ。

### 今の版の宣言

- 用途は `spot`、`white`、`varnish`、`op-varnish`、`high-uv`、`emboss`、`pseudo-emboss`、`foil`、`height` の九つである（[Types.hs の 2509 行め](https://github.com/tett23/golem/blob/256b299475ba1dd848f0217714d71f3bf87b36ad/modules/golem-project/src/Golem/Project/Style/Types.hs#L2509-L2510)）。
- 版の欄は、`name`、`role`、`cmyk`、`maxUm` の四つである（[同 2491 行め](https://github.com/tett23/golem/blob/256b299475ba1dd848f0217714d71f3bf87b36ad/modules/golem-project/src/Golem/Project/Style/Types.hs#L2491-L2496)）。
- `plates.json` は `version` が 1 で、版ごとに同じ四つの欄を書く（[Driver.hs の 2707 行め](https://github.com/tett23/golem/blob/256b299475ba1dd848f0217714d71f3bf87b36ad/modules/golem-driver/src/Golem/Driver.hs#L2707-L2724)）。
- [root ADR 0660](0660-print-plate-contract.md) は、疑似エンボスを型押しや高さ版に変換しないと決めた。
  `emboss` の向きは決めていない。

### plates.json を読む側

- Shem は、`version` が 1 でないファイル、知らない用途、知らないキーを拒む（[plates.rs の 34 行め](https://github.com/tett23/shem/blob/a59c2b108558687c55dcbbd9c232f13ceeef1ce4/src/rip/plates.rs#L34)、[58 行め](https://github.com/tett23/shem/blob/a59c2b108558687c55dcbbd9c232f13ceeef1ce4/src/rip/plates.rs#L58)、[81 行め](https://github.com/tett23/shem/blob/a59c2b108558687c55dcbbd9c232f13ceeef1ce4/src/rip/plates.rs#L81-L82)）。
- Aleph は、`version` が 1 でないファイルを「形が違います」のエラーにする（[plates.ts の 70 行め](https://github.com/tett23/aleph/blob/627661ac7f76b2ccc8d7e4de0efd1fed21776bf7/app/preview/proof/plates.ts#L70)）。
  知らない用途の版は、エラーを出さずに特色として扱う（[view.ts の 141 行め](https://github.com/tett23/aleph/blob/627661ac7f76b2ccc8d7e4de0efd1fed21776bf7/app/preview/proof/view.ts#L141)）。
- `golem pdf replace` は、`plates.json` の `pdfSha256` の値だけを書き換え、ほかの欄を読まない（[Replace.hs の 630 行め](https://github.com/tett23/golem/blob/256b299475ba1dd848f0217714d71f3bf87b36ad/modules/golem-pdf/src/Golem/Pdf/Replace.hs#L630-L635)）。

### 印刷所の案内

- 複数の箔を使うときは、箔ごとにレイヤーかファイルを分ける（[浅田屋](https://haku-asadaya.com/contents/data-guide/)、[STARBOOKS](https://www.starbooks.jp/lp/etching/)）。
- 栄光は、浮き出しとデボスを別の加工として案内する（[栄光](https://www.eikou.com/commodity/option/hakuoshi/)）。

## 実装すること

### 用途 `deboss`

用途に `deboss` を足す。
型押しの二つの用途は、次のとおり定義する。

| 用途 | 加工 |
| --- | --- |
| `emboss` | 塗った場所を、読む面から見て浮き出させる |
| `deboss` | 塗った場所を、読む面から見て沈める |

向きは用途だけで表す。
`maxUm` に負の値を許したり、濃度の大小を向きとして読んだりしない。
`deboss` は加工版であり、スウォッチに `overprint-stroke` と `overprint-fill` を書くことなど、`emboss` と同じ規則に従う。
`preflight.toml` の `[spot-colors]` の `allowed` でも、`role` に `deboss` を書ける。

### 欄 `material`

`[[plate]]` に、省ける欄 `material` を足す。
値は、箔の色名、品番、インキの名前など、印刷所に伝える文字列である。

```toml
[[plate]]
name = "Foil Gold"
role = "foil"
cmyk = [0, 19660, 52428, 0]
material = "ツヤ消し金 No.8"

[[plate]]
name = "Title Deboss"
role = "deboss"
cmyk = [0, 0, 0, 13107]
```

Golem は `material` を解釈しない。
代替色を選ばず、紙面も diagnostic も変えず、書いた文字列をそのまま `plates.json` に渡す。
どの用途にも書ける。
正規化はせず、空の文字列と、改行を含む制御文字は、`name` の誤りと同じく `style.toml` のエラーとする。

版は、これまでどおり `name` で区別する。
`material` が同じ二つの版をまとめず、二種類の箔は二つの版として宣言する。

### `plates.json` の version 2

次のどれかに当たる本では、`plates.json` を version 2 で書く。

- `material` を書いた版がある。
- 用途が `deboss` の版がある。
- root [ADR 0843](0843-cut-pages-to-a-die-shape.md) が足す用途の版がある。

version 2 では、版の項目を `name`、`role`、`cmyk`、`maxUm`、`material` の順に書く。
`material` を書かない版の値は `null` とする。
配列の順、ハッシュ、空白の規則は version 1 と同じである。

どれにも当たらない本では、version 1 を今と同じバイト列で書く。
新しい機能を使わない本を、古い Shem でも読めるようにするためである。

```json
{"version":2,"pdfSha256":"…","plates":[{"name":"Foil Gold","role":"foil","cmyk":[0,19660,52428,0],"maxUm":null,"material":"ツヤ消し金 No.8"}]}
```

### 入れる順

Shem と Aleph が version 2 と `deboss` を読めるようになってから、Golem に入れる。
Shem の側は [shem ADR 0145](https://github.com/tett23/shem/blob/main/docs/adr/0145-read-plates-json-version-2.md) で決める。
Aleph の側は [aleph ADR 0367](https://github.com/tett23/aleph/blob/main/docs/adr/0367-read-version-2-of-the-finishing-files.md) で決める。

### 変える決定

root [ADR 0660](0660-print-plate-contract.md) の「版の宣言」のうち用途の一覧と、「アルゴリズム（PDF と加工指示）」のうち `plates.json` の形式を変える。
仕様書は、「特色と加工版」の節を直す。

## 実装しないこと

- `material` から色や質感を推定せず、プレビューの見え方も変えない。
- 箔や型の品番の一覧を持たず、綴りの誤りも調べない。
- 箔押しと型押しを同時にする加工は、一つの用途にせず、二つの版として宣言する。
- 沈める深さは表さず、`maxUm` は `height` の版だけの欄とする。

## 型とデータ構造

```text
Role      = spot | white | varnish | op-varnish | high-uv | emboss | deboss
          | pseudo-emboss | foil | height
Plate     = {name: Text, role: Role, cmyk: UInt16 × 4, maxUm: PositiveInt?, material: Text?}
PlateFile = {version: 1, pdfSha256: Hex64, plates: List<PlateV1>}
          | {version: 2, pdfSha256: Hex64, plates: List<Plate>}
```

`PlateV1` は、`material` の欄を持たない `Plate` である。

## 不変条件

- I1: `material` も新しい用途も使わない本では、`plates.json` のバイト列がこの変更の前と一致する。
- I2: `plates.json` の `version` が 2 であるのは、`material` か新しい用途を使う本のとき、かつそのときに限る。
- I3: version 2 の `material` を JSON として読んだ文字列は、`style.toml` に書いた文字列に等しい。
- I4: `material` を足す、変える、消すだけでは、印刷用 PDF のページの内容が変わらない。

| 入力 | 期待 | 不変条件 |
| --- | --- | --- |
| 版の宣言なし | `plates.json` を書かない | I1 |
| `foil` 一つ、`material` なし | version 1 | I1, I2 |
| `foil` 二つ、一つだけに `material` | version 2。もう一つは `null` | I2, I3 |
| `deboss` 一つ、`material` なし | version 2。`material` は `null` | I2 |
| `material` が空、または改行を含む | エラー | I3 |
| 引用符と漢字を含む `material` | JSON のエスケープを通して同じ文字列 | I3 |

## 受けいれ条件

- A1: 箔とデボスの版を持つ本の PDF と `plates.json` が、version 2 に対応した `shem rip` を通る。
- A2: `golem pdf replace` に version 2 の `plates.json` を渡すと、`pdfSha256` だけが変わったファイルを書く。
- A3: version 2 を書く Golem の変更は、Aleph の対の ADR を作り、Aleph と Shem の対応がどちらも main に入った後に、main に入れる。

## テスト設計

`root ADR 0839 I1, I2: plates.json version` は、今の九つの用途と `deboss`、`material` の有無を総当たりにし、`version` と、version 1 のバイト列を確かめる。
`root ADR 0839 I3: material is kept as written` は、引用符、逆スラッシュ、結合文字、前後の空白を含む文字列を往復させる。
`root ADR 0839 I4: material does not change the pages` は、`material` だけが違う二つの本の、ページの内容のストリームを比べる。
A1 は Shem にかけて手で確かめ、A2 は golem-pdf のテストで確かめる。
A3 は、Golem の PR に、Aleph と Shem の対応をマージしたコミットを書いて確かめる。

## トレードオフ

箔の名前を自由な文字列にすると、書き間違いを見つけられない。
しかし、品番の体系は印刷所ごとに違い、Golem が一覧を持つと、古い一覧が正しい品番を拒むことになる。

`plates.json` をいつも version 2 で書けば、形式は一つで済む。
代わりに、加工版を使う本がすべて、新しい Shem を必要とするようになる。

## 参考文献

- [root ADR 0660](0660-print-plate-contract.md)、[shem ADR 0087](https://github.com/tett23/shem/blob/main/docs/adr/0087-planar-rip-and-tiff.md)
- [浅田屋「データ作成ガイド」](https://haku-asadaya.com/contents/data-guide/)、[STARBOOKS](https://www.starbooks.jp/lp/etching/)、[栄光「箔押し」](https://www.eikou.com/commodity/option/hakuoshi/)（どれも 2026-12-30 確認）
