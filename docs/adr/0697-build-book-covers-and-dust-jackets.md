# ADR 0697: 用紙と背幅を指定して本体表紙とカバーを作る

Status: superseded [{"part":"「実装しないこと」のうち型抜きの曲線","by":["docs/adr/0843-cut-pages-to-a-die-shape.md"],"kind":"replace"}]

## 文脈

本文とは別に、本体表紙と、袖を持つ取り外し式のカバーの入稿用 PDF を作る。
用紙と斤量を発注先に渡せるようにし、背幅は指定寸法か、本文ページ数と用紙の厚さから決める。
カバーは印刷面の中で断裁する矩形と、グロス PP やマット PP などの表面加工を指定する。

## 調査した事項

大陽出版の本文用紙の表では、上質紙と塗工紙で、同じ 110 kg の表記でも異なる厚さを使う。
背幅は大陽出版と関西美術印刷で計算方法が異なり、表紙の紙厚を加えるかも入稿先によって異なる。
斤量を全判の紙の質量から坪量へ換算するには、原紙の寸法と一連の枚数が要る。

関西美術印刷は、カバーの表、背、裏と左右の袖を一枚に並べる。
印刷会社の PP 加工は、印刷後の表面にフィルムを貼る工程である。
グロス PP とマット PP は仕上げの指定であり、印刷するニス版の用途は [root ADR 0660](0660-print-plate-contract.md) で定めている。

Golem の PDF writer は印刷用ページごとに `MediaBox`、`TrimBox`、`BleedBox` を持ち、既存の PDF を図版として配置できる。
shem は PDF の `TrimBox` と `BleedBox` で描画する経路と、描画座標を呼び出し側へ返す仕組みを持つ。[shem ADR 0088](https://github.com/tett23/shem/blob/main/docs/adr/0088-page-coordinate-map.md)

## 実装すること

本体表紙とカバーは本文とは別に一枚ずつ作る。
表紙は表、背、裏を、カバーはその両端に表側と裏側の袖を並べる。
右綴じと左綴じで表と裏の左右を入れ替える。
用紙は本文用と出力対象用を別々に指定できる。
名称、坪量または斤量、紙厚を記録し、斤量には原紙の幅、高さと一連の枚数を添える。
坪量と斤量は厚さとは別に保持する。

### 算出する寸法と絵柄

背幅を明示したときはその寸法を使う。
自動では `ceil(本文ページ数 / 2) × 本文用紙の紙厚 + 補正量` とする。
本文ページ数は、ノンブルの最大値でなく、前付けと白ページを含む入稿する本文の物理ページ数である。
片面が白い最後の一枚も数える。
表紙の厚さなどを足す場合は、印刷所に合わせた補正量を指定する。
重量しか分からない場合には計算を始めず、紙厚か指定背幅を求める。

カバーでは、用紙の左上からの距離と幅、高さで断裁矩形を指定できる。
幅は表、裏、背と両袖の幅の和で、高さは仕上がりの高さである。
指定した断裁矩形からパネルの境界を計算する。
断裁矩形は `TrimBox` に、断裁矩形に指定の塗り足しを足した範囲は `BleedBox` に、用紙の全体は `MediaBox` に記録する。
断裁矩形を省いた場合は、塗り足しを起点とする既定の位置を使う。
実寸と座標は有理数で計算し、writer に渡すときに既存の単位へ変換する。

外側全体の絵柄は、用紙と同じ寸法の一ページの PDF を使える。
絵柄のページを実寸で配置し、塗り足し矩形でクリップする。
絵柄がない場合は、パネルの境界が見える設計用テンプレートを出力し、その用途を加工情報に記録する。

### 表面加工と shem

外面の表面加工として `none`、`pp-gloss`、`pp-matte` を指定できる。
認める範囲は仕上がり全面とし、加工は印刷用 PDF の色材を変えない。
フィルムの厚さは背幅の自動計算に加えず、印刷所が求める補正量で指定する。

加工情報は、印刷用 PDF と同じ出力ディレクトリの `finishing.json` に置く。
形式の版、PDF の SHA-256、ページ番号、PDF の左下原点の pt で表した裁断と塗り足しの矩形、パネルの矩形、用紙、背幅の根拠、表面加工、テンプレートかどうかを記録する。
矩形は `[left,bottom,right,top]` の順で書き、PDF に書いた座標と一致させる。
加工情報は印刷所の発注とプレビューに使う。
shem 側への依頼内容は、[実装プロンプト](../coordination/shem-cover-finishing-prompt.md) に示す。

## 実装しないこと

印刷所固有の製本補正、フィルムの製品名からの光学特性の推定、型抜きの曲線、複数枚の面付けには個別の仕様が要る。
PDF/X 規格への適合は既存の適合検査で判定する。

## 型とデータ構造

```text
Paper = {name: Text, weight: GrammageGsm | Ream(kg, widthMm, heightMm, sheets),
         thicknessMm: Rational?}
Spine = Explicit(widthMm) | Automatic(bodyPages, adjustmentMm)
Cover = {kind: cover | jacket, binding: left | right, widthMm: Rational,
         heightMm: Rational, bodyPaper: Paper, outputPaper: Paper, spine: Spine,
         frontFlapMm: Rational?, backFlapMm: Rational?, bleedMm: Rational,
         media: Size?, trim: TopLeftRect?, artwork: RelativePath?,
         finish: none | pp-gloss | pp-matte}
```

## CLI の呼び出しとヘルプ

```sh
golem cover jacket.json --plan
golem cover jacket.json --output build/jacket
golem cover --help
```

`--plan` は確定した寸法と加工指定を JSON で標準出力へ書く。
`--output` は、PDF と `finishing.json` を同じディレクトリに発行する。
既存の出力を誤って上書きしないように、新しい出力ディレクトリを指定する。
エラーが一件でもあれば発行しない。

```text
golem cover CONFIG (--plan | --output DIR)
  CONFIG         表紙またはカバーの設定を記した JSON
  --plan         寸法と加工指定を標準出力に表示する
  --output DIR   PDF と加工情報を新しいディレクトリに書く
```

## 不変条件

- I1: 明示の背幅は設定した寸法となり、自動の背幅は物理ページ数と指定紙厚から求める。
- I2: 綴じ方向を変えると表と裏、それぞれの袖は左右を交換する。
- I3: 裁断と塗り足しの矩形を包含できない用紙を指定すると出力しない。
- I4: PP の種類を変えても、同じ絵柄の印刷用 PDF のバイト列は同じになる。
- I5: 加工情報のページ矩形と PDF のページ矩形が一致し、SHA-256 で PDF と照合できる。

| 入力 | 期待 | 不変条件 |
| --- | --- | --- |
| 97 ページ、紙厚 0.1 mm、補正なし | 4.9 mm | I1 |
| 坪量のみ、背幅が自動 | 紙厚の不足を知らせる | I1 |
| 右綴じから左綴じに変更 | パネルの左右を交換 | I2 |
| 用紙の端より 1 mm 外へ出る塗り足し | 出力なし | I3 |
| 同じカバーでグロス PP とマット PP | PDF 一致、加工指定は異なる | I4, I5 |

## 受けいれ条件

- A1: 本体表紙と、断裁位置を指定したカバーの PDF を CLI から生成できる。
- A2: 出力の PDF を別の検査器で読み、物理寸法、矩形の関係、意図した位置の絵柄を確認できる。
- A3: shem で仕上がり範囲と塗り足しを見比べ、PP を切り替えた前後で製版データが一致することを確かめる。

## テスト設計

`root ADR 0697 I1: calculate the spine from physical leaves` で、偶数、奇数、補正量、紙厚の不足、明示した背幅を確かめる。
`root ADR 0697 I2, I3: resolve panels and validate trim boxes` で、左右の綴じと、原点をずらした望ましい断裁矩形および範囲外の指定を確かめる。
`root ADR 0697 I4, I5: keep lamination out of print marks` で、加工情報、PDF のバイト列と SHA-256 を照合する。
A2 は qpdf の構造検査と、既知の色をパネル境界の両側に置く画像の比較で確かめる。

## トレードオフ

紙厚と補正量を設定に書くと、印刷所が変わった場合も同じ式と異なる入力で再計算できる。
加工情報を PDF と対にして扱うことで、印刷用の画素と加工のプレビューを独立して検査できる。

## 参考文献

- [日本印刷産業連合会「印刷に使われる紙の基礎知識」](https://www.jfpi.or.jp/printpia4/part2_06-05.html)。
- [大陽出版「背幅の計算方法」](https://www.taiyoushuppan.co.jp/doujin/howto/thickness.php) と [関西美術印刷「基本」](https://kanbi-comic.com/guide/order/base/)。
- [関西美術印刷「カバー原稿と背幅」](https://comic.kanbi-comic.com/data-guide/making/basic/)。
- [BRO’S「PP 加工」](https://www.bros-comic.co.jp/ryokin/options/pp.html)。
- [root ADR 0660](0660-print-plate-contract.md)。
