# Generative Studies

Emet で作った図版20点を、Golem で A4 のギャラリーに組みました。
後半の10点は、SVG の閉じたパスを線形または放射状のグラデーションで塗っています。
Aleph では、このディレクトリの `manifest.toml` をプロジェクトとして開いてください。
原稿の `gallery.gm` は1ページに1点を置きます。
SVG とフォントを同梱しているので、図版を生成し直さずに組めます。

[ギャラリー PDF](editions/generative-studies.pdf) / [Meridian の単独 PDF](editions/meridian.pdf) / [初版の Tidal Archive](editions/tidal-archive.pdf)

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

図版から作り直すには、このディレクトリで次を実行してください。

```sh
./build.sh
```

`build.sh` は `golem repl emet` に `functions/gallery.emet` と `functions/gradients.emet` を読み込ませて、20点の SVG を `images/` に書きます。
次に `golem build --target pdf` で PDF を `build/pdf/` に書きます。
別の Golem を使う場合は `GOLEM=/path/to/golem ./build.sh` とします。
`functions/tide.emet` の `edition` を変更すると、シード値を読む作品の図柄と Tidal Archive のモデル番号が変わります。
