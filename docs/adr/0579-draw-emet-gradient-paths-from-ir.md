# ADR 0579: Emet のパスとレイアウト IR の図版からグラデーションを描く

Status: superseded [{"part":"レイアウト IR の図版","by":["docs/adr/0616-import-the-golem-library-of-emet-explicitly.md"],"kind":"supplement"},{"part":"レイアウト IR の図版の描画項目","by":["docs/adr/0808-place-labels-in-emet-drawings.md"],"kind":"supplement"}]

## 文脈

ジェネラティブアートの見本を、Emet のブロック関数が返すパスから組みたい。
作品を構成する曲線と塗りを、原稿のパスと同じ経路で PDF に描く。

## 調査した事項

- Emet の `Block.PathBlock` は `PathNumber` または `PathDeclared` を受け取る。宣言にはパスデータ、単位、横の基準、任意の線のスタイルがある。 [Emet の組み込み型](../../modules/golem-emet/src/Golem/Emet/Builtins.hs)
- `takeDeclared` は宣言を `checkPath` で検査するとき、塗りの引数に `Nothing` を渡す。原稿の `@path` は、同じ検査に `fill` と原稿内のグラデーション定義を渡す。 [宣言の評価](../../modules/golem-eval/src/Golem/Eval/Paths.hs) [原稿の評価](../../modules/golem-eval/src/Golem/Eval/File/Block.hs)
- 意味論 IR の CBOR では、タグ 17 にパス番号と宣言を載せる。宣言の配列はタグに続けて四つの値を持つ。 [意味論 IR のスキーマ](../../modules/golem-doc/schema/golem-doc.cddl)
- 見本は 20 点の SVG を Emet の関数で生成し、原稿では一作品ずつ `@figure` で配置する。 [作品集の見本](../../examples/emet-generative-art/README.md)

## 実装すること

### 意味論 IR のパス

Emet の `Block.PathRef` に `PathPainted String String String (Maybe String) PathFill` を加える。
最初の四つの引数は `PathDeclared` と同じ順とする。
`PathFill` は塗りの型とし、`GradientFill String` にグラデーション名を渡す。
たとえば `Block.PathPainted "M 10 20 H 40 V 50 H 10 Z" "mm" "left" Nothing (Block.GradientFill "dusk")` を `Block.PathBlock` に渡す。

既存の宣言と同様に、塗り付きの宣言も意味論 IR に保持し、評価時に検査してファイル内のパス番号に変換する。
塗り付き宣言の CBOR は `[17, d, unit, x-from, line-style / null, gradient-name]` とする。
旧形式の配列と旧 Emet コンストラクタを引き続き受け付ける。
プラグインの ABI のバージョンは [root ADR 0052](0052-plugin-abi-version-bump-rule.md) に従う。

原稿内から呼び出す関数は、呼び出した原稿ファイルの定義を優先し、次に `style.toml` を引く。
ファイル内の定義を持たない入力の経路では `style.toml` を引く。
検査は `@path` と共通にし、未知の名前や開いた部分パスは呼び出し位置の G02326 とする。
塗りの座標、線を置く順序、PDF の色空間には [root ADR 0576](0576-fill-paths-with-linear-and-radial-gradients.md) を適用する。

### レイアウト IR の図版

Emet の公開ブロック関数は、通常の `Blocks` に加えて `Layout.Drawing` を返せる。
`Layout.Drawing` は図版の幅、高さ、代替テキスト、描画項目の列を持つ。
図版内の座標は仕上がり単位のポイントで表し、原点を左上に置いて右と下を正とする。
描画項目は直線と三次ベジェ曲線で組み立てたパス、単色の塗り、線、グラデーション、変換を持つグループとする。
グラデーションの名前とスウォッチの名前は、呼び出し位置でパスの定義と同じ優先順位で引く。

driver は図版の寸法を組版に使い、図版の描画項目をレイアウト IR に格納する。
図版を置く位置、改ページ、代替テキストを含む PDF の構造タグは driver が決める。
不正な寸法、座標、描画項目は呼び出し位置の E06104 とする。
呼び出した図版は PDF と `pdf-screen` に出力する。
同じ呼び出しが HTML と EPUB の対象に含まれる場合は、出力できない図版であることを呼び出し位置で報告する。
テキスト出力には代替テキストを渡す。

### 作品集

`examples/emet-generative-art/` は、原稿から Emet の公開ブロック関数を呼び、20 点の作品それぞれのレイアウト IR を受け取る。
塗りと線を元の作品の順序で返す。
作品名、掲載順、代替テキストを保ち、線形と放射状の新作を含む PDF とプレビューを作り直す。
この見本の生成物は PDF とプレビューとし、SVG の中間ファイルと、それを読み込む `@figure` を見本のビルドから外す。

## 実装しないこと

Emet がページ全体のレイアウトや PDF の描画命令を置き換える仕組み。
グラデーションのインライン定義、SVG の読み込み経路の変更、原稿のパスを描く出力形式の追加。

## 不変条件

- I1: 旧形式のパス宣言は従来と同じ線を描く。
- I2: 同じ原稿で同じグラデーション名を参照する描画用 IR と `@path` は同じ定義を引く。
- I3: 無効な塗り付き宣言は呼び出し位置で G02326 になり、描画するパスを作らない。
- I4: 有効な塗り付き宣言の列は、返り値の順に原稿の形の表に入る。
- I5: レイアウト IR の図版を描く順序は返り値の順序と一致し、図版の置き場所と構造タグは driver が決める。

| 入力 | 期待 | 不変条件 |
| --- | --- | --- |
| 線だけの旧宣言と、その CBOR | 従来と同じ線を描く | I1 |
| プロジェクトと原稿に同名の定義がある | 原稿の定義で塗る | I2 |
| 存在しない名前、または開いたパス | 呼び出し位置の G02326 になり、そのパスを置かない | I3 |
| 背景、塗り、線の三つのパスを返す | その順で重なる | I4, I5 |
| レイアウト IR の図版の高さが 0 | 呼び出し位置の E06104 になり、図版を置かない | I5 |

## 受けいれ条件

- A1: 原稿から Emet の関数を呼んで線形と放射状のパスを描くと、PDF に両方のシェーディングがある。
- A2: 見本を SVG 資材のないチェックアウトから組めて、従来の作品名と掲載順の 20 ページを得る。

## テスト設計

新旧の宣言を意味論 IR と Emet の値の間、および CBOR の間で往復させる。
評価のテストで原稿とプロジェクトの定義の優先順位、diagnostic の位置、パスの並びを確かめる。
CLI のテストで、Emet が返すパスとレイアウト IR の図版を印刷用と画面用の PDF に組む。
シェーディング、パスの順序、図版の位置、代替テキストを調べる。
見本を別ディレクトリにコピーして SVG 資材なしで組み、20 ページの見出しと新作の各ページが使うシェーディングを調べる。
テスト名には `root ADR 0579` と不変条件または受けいれ条件の番号を入れる。

## トレードオフ

既存の線だけの宣言と塗りを持つ宣言の二つを受け付けるため、型と CBOR の形式に選択肢が一つ増える。
見本の座標と塗りを原稿のパスとして表すため、フォントのあるページと同じ座標系で図柄を確認できる。
SVG 図版で使った sRGB と原稿のパスの色空間が異なる場合、元の作品の色をスウォッチで近似する。

## 参考文献

- [root ADR 0525](0525-shapes-paths-and-line-styles-in-the-layout-ir.md)
- [root ADR 0570](0570-use-typed-driver-effects-for-emet-commands.md)
- [root ADR 0576](0576-fill-paths-with-linear-and-radial-gradients.md)
