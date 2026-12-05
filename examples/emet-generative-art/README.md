# Generative Studies

Generative Studies は、Emet が生成した図版 100 点を、Golem で 1 ページに 1 点ずつ組んだ A4 の冊子である。
Aleph では、このディレクトリの `manifest.toml` をプロジェクトとして開く。
題、キャプション、代替テキスト、ページの順は `gallery.gm` に書く。
Emet のブロック関数は、図版の寸法と描画項目に原稿の代替テキストを添えた `Layout.Drawing` を返す。

| 作品 | 形を作る規則 | ページ |
| --- | --- | --- |
| Tidal Archive | ベジェ曲線で描く海流の等値線と測量点 | 01 |
| Meridian | 白地に黒の細線だけで描く、ねじれた曲面 | 02 |
| Equinox | 長さの異なる放射線と中心の食 | 03 |
| Dune Memory | ベタ色の層を重ねた砂丘 | 04 |
| Intertidal Cells | 4方向に回転する正方形タイル | 05 |
| Red Shift | 交差する曲線が作る赤い場 | 06 |
| Petal Relay | 共通の点を軸に回る花弁 | 07 |
| Night Transit | 街路の格子に重なる交通網 | 08 |
| Ledger of Rain | 長さと位置が異なる雨の軌跡 | 09 |
| Offset Quarry | 高さと色が異なる等角投影の石柱 | 10 |
| Fold Survey | 54本の明暗が変わる細いベジェ曲線 | 11 |
| Copper Halo | 中心の周りに角度をずらして並べた15本の三日月 | 12 |
| Fault Lines | 上下にうねる14層の地層 | 13 |
| Deep Lantern | 中心からの距離が異なる33個の灯 | 14 |
| Shutter Field | 上下の輪郭に沿って長さが変わる34本の細板 | 15 |
| Heliotrope | 共通の花芯を軸に回る26枚の花弁 | 16 |
| Prism Register | 格子の位置ごとに傾きが変わる25個のプリズム | 17 |
| Glissade | 終点の高さが異なる52本の軌跡 | 18 |
| Seed Atlas | 137度ずつ回して配置した176粒の種 | 19 |
| Loom Index | 切れ目のある25本の帯を重ねた織り模様 | 20 |

| ページ | シリーズ | 形を作る規則 |
| --- | --- | --- |
| 21–30 | Silver Thread | 極細の黒い曲線から作る織り目、同心円、方眼、扇、放射線 |
| 31–40 | Tidal Echo | 平行な波、波紋、狭まる流路、渦、斜めに傾く波 |
| 41–50 | Orbital Drift | 軌道を一つの中心、二つの中心、四隅に置く構図と、偏心した輪、衛星 |
| 51–60 | Folded Light | 帯を並べた層、面を分けたタイル、重なる円板、尾根、回転する刃 |
| 61–70 | Woven Crossing | 曲線の交差、方眼、編み紐、三角格子、二つの輪が重なる結び目 |
| 71–80 | Seed Rain | 種が散る、四か所に集まる、直線や曲線に並ぶ、扇状に広がる配置 |
| 81–90 | Hinged Tiles | 長方形や菱形を格子、千鳥、輪に置く構図と、寸法を混ぜた格子、寸法に勾配のある格子 |
| 91–100 | Petal Compass | 一輪、二輪、三輪、扇状に開く花、中央と四隅の五輪 |

Silver Thread の黒い曲線は、配置後の線幅を約 0.001 pt から 0.010 pt まで変えている。
通常の印刷や画面表示では、装置の解像度や処理によって線が消えたり、指定より太く見えたりする。
各ページの隅に、線の太さを比較するための印を置く。

### 出力で限界を確かめるページ

印刷用と画面用の PDF を同じ倍率で開く。
紙で試すときは印刷用 PDF を実寸で出力し、次の箇所と画面表示を比べる。
表中の pt はページに配置した後の値である。

| ページ | 条件 | 確かめる箇所 |
| --- | --- | --- |
| 22 | 下部の比較線は左から 0.002、0.2、1 pt | 等倍、拡大、印刷でどの線が見えるか。細い線が同じ太さに見える倍率も比べる |
| 56 | グラデーションの停止点の間隔は上が 0.20、下が 0.0002。色が変わる帯は約 82 pt と約 0.082 pt | 二つの帯の中央を拡大し、徐々に混ざる色と境目の位置を比べる |
| 58 | 半径約 35.8 pt の不透明な閉じた円を二つずつ重ね、左右で描画順を逆にした | 左右の重なりで上の色が入れ替わることと、縁にすき間が見えるかを確かめる |
| 67 | 下部は線幅約 0.20 pt、縦の間隔約 0.41 pt の平行線 360 本 | 拡大すると分かれる二色の線が、等倍や実寸印刷でも分かれるか。縞が出る倍率も比べる |

冊子を組むには、このディレクトリで次を実行する。

```sh
./build.sh
```

`build.sh` は `golem build --target pdf` を実行し、印刷用の冊子を `build/pdf/` に書く。
画面用は `golem build --target pdf-screen` で `build/pdf-screen/` に書く。
最初の 10 点の命令は `functions/gallery.emet`、グラデーションの 10 点は `functions/gradients.emet`、21 点目以降は `functions/series.emet` にある。
21 点目以降の描画規則は `functions/studies.emet` に書く。
原稿では `@gallery.meridian "Thin black curves on white paper."` や `@series.silver-thread-01 "Fine black curves crossing in a warped loom."` のように、命令に代替テキストを渡す。
グラデーションと色は `style.toml` で定義する。
別の Golem を使う場合は `GOLEM=/path/to/golem ./build.sh` とする。
Tidal Archive のモデル番号と図柄を変えるには、`.gm` の `tidalModel` を変更する。
