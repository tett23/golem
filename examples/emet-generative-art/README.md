# Generative Studies

Generative Studies は、Emet が生成した図版 100 点を、Golem で 1 ページに 1 点ずつ組んだ A4 の冊子である。
Aleph では、このディレクトリの `manifest.toml` をプロジェクトとして開く。
題、キャプション、代替テキスト、ページの順は `gallery.gm` に書く。
Emet のブロック関数は、図版の寸法と描画項目に原稿の代替テキストを添えた `Layout.Drawing` を返す。

- [冊子の PDF](editions/generative-studies.pdf)
- [Meridian の単独 PDF](editions/meridian.pdf)
- [Tidal Archive の単独 PDF](editions/tidal-archive.pdf)

| 作品 | 形を作る規則 | プレビュー |
| --- | --- | --- |
| Tidal Archive | ベジェ曲線で描く海流の等値線と測量点 | [01](previews/01-tidal-archive.png) |
| Meridian | 白地に黒の細線だけで描く、ねじれた曲面 | [02](previews/02-meridian.png) |
| Equinox | 長さの異なる放射線と中心の食 | [03](previews/03-equinox.png) |
| Dune Memory | ベタ色の層を重ねた砂丘 | [04](previews/04-dune-memory.png) |
| Intertidal Cells | 4方向に回転する正方形タイル | [05](previews/05-intertidal-cells.png) |
| Red Shift | 交差する曲線が作る赤い場 | [06](previews/06-red-shift.png) |
| Petal Relay | 共通の点を軸に回る花弁 | [07](previews/07-petal-relay.png) |
| Night Transit | 街路の格子に重なる交通網 | [08](previews/08-night-transit.png) |
| Ledger of Rain | 長さと位置が異なる雨の軌跡 | [09](previews/09-ledger-of-rain.png) |
| Offset Quarry | 高さと色が異なる等角投影の石柱 | [10](previews/10-offset-quarry.png) |
| Fold Survey | 54本の明暗が変わる細いベジェ曲線 | [11](previews/11-fold-survey.png) |
| Copper Halo | 中心の周りに角度をずらして並べた15本の三日月 | [12](previews/12-copper-halo.png) |
| Fault Lines | 上下にうねる14層の地層 | [13](previews/13-fault-lines.png) |
| Deep Lantern | 中心からの距離が異なる33個の灯 | [14](previews/14-deep-lantern.png) |
| Shutter Field | 上下の輪郭に沿って長さが変わる34本の細板 | [15](previews/15-shutter-field.png) |
| Heliotrope | 共通の花芯を軸に回る26枚の花弁 | [16](previews/16-heliotrope.png) |
| Prism Register | 格子の位置ごとに傾きが変わる25個のプリズム | [17](previews/17-prism-register.png) |
| Glissade | 終点の高さが異なる52本の軌跡 | [18](previews/18-glissade.png) |
| Seed Atlas | 137度ずつ回して配置した176粒の種 | [19](previews/19-seed-atlas.png) |
| Loom Index | 切れ目のある25本の帯を重ねた織り模様 | [20](previews/20-loom-index.png) |

| ページ | シリーズ | 形を作る規則 |
| --- | --- | --- |
| 21–30 | Silver Thread | 極細の黒いベジェ曲線と、比較用の外枠 |
| 31–40 | Tidal Echo | 高さと色を変えた波線 |
| 41–50 | Orbital Drift | 角度を変えて重ねた閉曲線 |
| 51–60 | Folded Light | 粘土色と灰色の帯を扇状に並べた層 |
| 61–70 | Woven Crossing | 直角に交差する藍と橙の線 |
| 71–80 | Seed Rain | 位置と大きさを変えた種の粒 |
| 81–90 | Hinged Tiles | 留め具の周りで傾く色タイル |
| 91–100 | Petal Compass | 長さを変えて一周させた花弁 |

Silver Thread の黒い曲線は、配置後の線幅を約 0.001 pt から 0.010 pt まで変えている。
通常の印刷や画面表示では、装置の解像度や処理によって線が消えたり、指定より太く見えたりする。
外枠には比較用に別の線幅を使う。

冊子を作り直すには、このディレクトリで次を実行する。

```sh
./build.sh
```

`build.sh` は `golem build --target pdf` を実行し、PDF を `build/pdf/` に書く。
最初の 10 点の命令は `functions/gallery.emet`、グラデーションの 10 点は `functions/gradients.emet`、21 点目以降は `functions/series.emet` にある。
原稿では `@gallery.meridian "Thin black curves on white paper."` や `@series.silver-thread-01 "Fine black curves inside a reference frame."` のように、命令に代替テキストを渡す。
グラデーションと色は `style.toml` で定義する。
別の Golem を使う場合は `GOLEM=/path/to/golem ./build.sh` とする。
Tidal Archive のモデル番号と図柄を変えるには、`.gm` の `tidalModel` を変更する。
