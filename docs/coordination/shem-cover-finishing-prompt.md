# shem への実装依頼案

`tett23/shem` に、Golem が出力した本体表紙とブックカバーの断裁確認および PP 加工のプレビューを追加する。
利用者は、断裁後の仕上がり、塗り足しを含む原稿、袖と背の位置を見比べ、外面のグロス PP とマット PP の指定を確認する。
[Golem root ADR 0697 の案](../adr/0697-build-book-covers-and-dust-jackets.md) と、shem の既存のデータ型、CLI、テストを確認してから、変更内容を shem の ADR にまとめる。

## Golem からの入力

印刷用の一ページ PDF と、同じ出力ディレクトリに置く `finishing.json` を入力にする。
既存の [shem ADR 0087](https://github.com/tett23/shem/blob/main/docs/adr/0087-planar-rip-and-tiff.md) の `plates.json` は、白版、ニス版、箔版などの色材の検査に使う。
`finishing.json` は断裁と加工指示を持つ。
PP は加工指示から読み、製版は既存の色材を使う。

共同検証用の形式案を次に示す。
実装時は Golem の ADR と合意したキーにそろえ、双方のテストで同じ入力例を使う。

| キー | 用途 |
| --- | --- |
| `version` | 形式の版。初版は整数の `1` |
| `pdfSha256` | 入力 PDF の SHA-256。小文字の十六進64桁 |
| `kind` | `cover` または `jacket` |
| `page` | PDF の 1 始まりのページ番号 |
| `trimBox`、`bleedBox` | PDF の左下原点の座標を pt で表した `[left,bottom,right,top]` |
| `panels` | 各パネルの `kind` と `box` を持つオブジェクトの配列。`kind` は `front`、`spine`、`back`、`frontFlap`、`backFlap` のいずれかで、`box` は仕上がりと同じ座標系の矩形 |
| `paper` | `body` と `output` の各用紙の名前、坪量または斤量と必要な寸法、指定された紙厚 |
| `spine` | 確定した背幅と、明示指定か自動計算かの区分 |
| `finish` | 外面の仕上げ。`none`、`pp-gloss`、`pp-matte` |
| `template` | 設計用テンプレートかどうか |

## 表示と診断

1. 既存の `render --box trim` と `--box bleed` を使い、仕上がりと塗り足しの表示を切り替える。断裁線と、袖や背の境界の重ね表示には、[shem ADR 0088](https://github.com/tett23/shem/blob/main/docs/adr/0088-page-coordinate-map.md) の `geometry-v1` が返す座標変換を使う。
2. `finishing.json` を明示してプレビューに適用できる経路を設ける。PDF の SHA-256、ページ番号、矩形の包含と PDF のページボックスとの一致を先に検査する。版番号、加工種別、座標やハッシュの異常は、どの項目が原因か分かる diagnostic にする。
3. グロスとマットの違いは、照明と視点を固定したときに比較できる概算表示にする。[shem ADR 0097](https://github.com/tett23/shem/blob/main/docs/adr/0097-share-relief-lighting-rules-with-aleph.md) に従い、加工面の見え方を確定校正の画素から独立させる。実測値や印刷会社による仕上がりの保証は別途扱う。
4. 断裁や折り線のオーバーレイと PP の表示を切り替え、通常の `render`、分版、RIP TIFF、確定校正 PNG の出力がバイト一致することを確かめる。背や袖の位置、坪量、背幅の再計算は Golem が受け持つ。

## 受け入れテスト

- 同じサイズの右綴じと左綴じで、表と裏および左右の袖の位置が入れ替わること。
- 原点がずれた `TrimBox`、`BleedBox`、90 度回転と、端数が出る dpi でガイドが実際の画素の境界に一致すること。
- ハッシュ不一致、範囲外のページ、重なったパネル、範囲外の裁断、未対応の加工を検出すること。
- `none` で加工前のプレビューと一致し、同じ原稿のグロスとマットを区別できること。
- プレビューの設定を切り替えても、色材の一覧、分版、RIP TIFF、確定校正の画像がバイト一致すること。
- Golem の実装と合意した fixture を共有し、PDF と加工情報の対応を自動で確かめられること。

既存のコマンドと出力を比較し、互換性を変える場合や出力形式を追加する場合は、先に ADR に根拠を書く。
実装の報告には、使った Golem のコミット、fixture のハッシュ、検査コマンド、結果と未確認事項を添える。
