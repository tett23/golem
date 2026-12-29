# Generative Studies

Generative Studies は、Emet が生成した図版 100 点を、Golem で 1 ページに 1 点ずつ組んだ A4 の冊子である。
Aleph では、このディレクトリの `manifest.toml` をプロジェクトとして開く。
題、キャプション、代替テキスト、ページの順は `gallery.gm` に書く。
Emet のブロック関数は、図版の寸法と描画項目に原稿の代替テキストを添えた `Layout.Drawing` を返す。

21–30 ページは、織り目、同心円、方眼、扇、放射線、干渉縞、包絡線、段差、放物線、二枚貝を、配置後の線幅が約 0.001–0.010 pt の黒い線で描く。
通常の印刷や画面表示では、装置の解像度や処理によって線が消えたり、指定より太く見えたりする。

### 出力で限界を確かめるページ

印刷用と画面用の PDF を同じ倍率で開く。
紙で試すときは印刷用 PDF を実寸で出力し、次の箇所と画面表示を比べる。
表中の pt はページに配置した後の値である。

| ページ | 条件 | 確かめる箇所 |
| --- | --- | --- |
| 22 | Silver Thread 02 | CONCENTRIC RINGS / REFERENCE STROKES 0.002, 0.2, 1 PT |
| 56 | Folded Light 06 | COMPRESSED LAMINAE / GRADIENT STOP GAPS 0.20 AND 0.0002 |
| 58 | Overprint Order | CROSSED STRIPS / REVERSED PAINT ORDER |
| 67 | Woven Crossing 07 | DIAGONAL WARP / 360 STROKES AT APPROX. 0.40 PT PITCH |

冊子を組むには、このディレクトリで次を実行する。

```sh
./build.sh
```

`build.sh` は `golem build --target pdf` を実行し、印刷用の冊子を `build/pdf/` に書く。
画面用は `golem build --target pdf-screen` で `build/pdf-screen/` に書く。
最初の 10 点の命令は `functions/gallery.emet`、グラデーションの 10 点は `functions/gradients.emet`、21 点目以降は `functions/series.emet` にある。
21 点目以降の描画規則は `functions/studies.emet` と `functions/experiments.emet` に書く。
原稿では `@gallery.meridian [= vars.seed] "Thin black curves on white paper."` や `@series.silver-thread-01 [= vars.seed] "Fine black curves crossing in a warped loom."` のように、命令にシード値と代替テキストを渡す。
グラデーションと色は `style.toml` で定義する。
別の Golem を使う場合は `GOLEM=/path/to/golem ./build.sh` とする。

### シード値

100 点の図柄は、`manifest.toml` の `[vars]` の `seed` で決まる。
既定は 571 で、同じシード値からは同じ冊子ができる。
別の図柄にするには、`seed` を 0 から 999982 までの別の整数に書き換えて組み直す。
図版ごとの線の本数や線幅など、キャプションに書いた値はシード値で変わらない。
ただし、Tidal Archive のキャプションの MODEL には、シード値がそのまま入る。

原稿は `[= vars.seed]` で読んだシード値を各命令に渡す。
`functions/noise.emet` は、シード値、図版の番号、要素の番号から擬似乱数を作る。

### 全100点

ページ順に、各作品の生成規則か構図を記した。

| ページ | 作品 | 構成 |
| --- | --- | --- |
| 01 | Tidal Archive | BENTHIC SURVEY / MODEL 571 / 36 CONTOURS |
| 02 | Meridian | UMBRA STUDY / 73 BLACK LINES |
| 03 | Equinox | SOLAR REGISTER / 96 RADIAL MARKS |
| 04 | Dune Memory | SEDIMENT PROFILE / 13 OPAQUE BANDS |
| 05 | Intertidal Cells | TIDAL LATTICE / 48 ROTATING TILES |
| 06 | Red Shift | SPECTRAL FIELD / 48 CURVE TRAJECTORIES |
| 07 | Petal Relay | POLAR SPECIMEN / 24 LOBES |
| 08 | Night Transit | NETWORK SURVEY / FOUR ROUTES |
| 09 | Ledger of Rain | WEATHER TALLY / 151 MARKS |
| 10 | Offset Quarry | QUARRY SCAN / 48 SOLID BLOCKS |
| 11 | Fold Survey | CONTOUR SURVEY / 54 BÉZIER RIBBONS |
| 12 | Copper Halo | ORBITAL STUDY / 15 CRESCENTS |
| 13 | Fault Lines | GEOLOGICAL SECTION / 14 STRATA |
| 14 | Deep Lantern | PELAGIC SIGNAL / 33 LANTERNS |
| 15 | Shutter Field | APERTURE SERIES / 34 SHUTTERS |
| 16 | Heliotrope Folds | FOLDED PETAL FACETS |
| 17 | Prism Register | OPTICAL REGISTER / 25 PRISMS |
| 18 | Glissade Arcs | ACCELERATING GRADIENT ARCS |
| 19 | Seed Atlas | PHYLLOTAXIS / 176 SEEDS |
| 20 | Loom Index | WOVEN SECTION / 25 RIBBONS |
| 21 | Silver Thread 01 | WARPED LOOM / PLACED STROKE 0.001 PT |
| 22 | Silver Thread 02 | CONCENTRIC RINGS / REFERENCE STROKES 0.002, 0.2, 1 PT |
| 23 | Silver Thread 03 | ORTHOGONAL GRID / PLACED STROKE 0.003 PT |
| 24 | Silver Thread 04 | OPPOSED FANS / PLACED STROKE 0.004 PT |
| 25 | Silver Thread 05 | RADIAL SPOKES / PLACED STROKE 0.005 PT |
| 26 | Moiré Fences | DRIFTING FENCES / PLACED STROKE 0.006 PT |
| 27 | Caustic | CAUSTIC CHORDS / PLACED STROKE 0.007 PT |
| 28 | Switchbacks | ORTHOGONAL TERRACES / PLACED STROKE 0.008 PT |
| 29 | Parabola Net | PARABOLIC ENVELOPE / PLACED STROKE 0.009 PT |
| 30 | Split Shell | MIRRORED CUBIC SHELLS / PLACED STROKE 0.010 PT |
| 31 | Tidal Echo 01 | PARALLEL TIDE |
| 32 | Tidal Echo 02 | CONCENTRIC RIPPLES |
| 33 | Tidal Echo 03 | OPPOSED CHANNELS |
| 34 | Tidal Echo 04 | EDDY |
| 35 | Tidal Echo 05 | STANDING SHOAL |
| 36 | River Branches | CONFLUENT STREAMS |
| 37 | Rain Shadows | DROPS AND BROKEN SHADOWS |
| 38 | Ice Fractures | BRANCHING FRACTURES |
| 39 | Delta Banks | SOLID BANKS IN A DELTA |
| 40 | Tidal Windows | WAVE PANELS |
| 41 | Orbital Drift 01 | SINGLE SYSTEM |
| 42 | Orbital Drift 02 | BINARY SYSTEM |
| 43 | Orbital Crossfeed | CROSS-CONNECTED SENSOR CABLES |
| 44 | Orbital Drift 04 | ECCENTRIC SHELLS |
| 45 | Orbital Drift 05 | SATELLITE CHAIN |
| 46 | Transit Chords | ROTATING TRANSIT CHORDS |
| 47 | Eclipse Steps | TWELVE OCCULTATION STAGES |
| 48 | Lunar Dial | RADIAL DIAL AND MARKERS |
| 49 | Drift Lattice | EXPANDING GRID WITH TAILS |
| 50 | Broken Orbit | INTERRUPTED ARC FAMILIES |
| 51 | Folded Light 01 | LAMINATED BANDS |
| 52 | Folded Light 02 | FACETED PANELS |
| 53 | Folded Light 03 | NESTED DISCS |
| 54 | Folded Light 04 | SAWTOOTH RIDGES |
| 55 | Folded Light 05 | CLOCKWISE BLADES |
| 56 | Folded Light 06 | COMPRESSED LAMINAE / GRADIENT STOP GAPS 0.20 AND 0.0002 |
| 57 | Crease Map | FACING PAPER CREASES |
| 58 | Folded Light 08 | OFFSET DISCS / OPAQUE OVERLAPS IN REVERSE PAINT ORDER |
| 59 | Fan Hinges | LOCAL FAN HINGES |
| 60 | Paper Stair | THREE FACES PER STEP |
| 61 | Woven Crossing 01 | CURVED CROSSING |
| 62 | Woven Crossing 02 | SQUARE WARP |
| 63 | Woven Crossing 03 | BRAID |
| 64 | Woven Crossing 04 | TRIANGULAR MESH |
| 65 | Woven Crossing 05 | DOUBLE KNOT |
| 66 | Linked Ribbons | INTERLEAVED RIBBON LINKS |
| 67 | Woven Crossing 07 | DIAGONAL WARP / 360 STROKES AT APPROX. 0.40 PT PITCH |
| 68 | Bias Ladder | SKEWED LADDER |
| 69 | Knot Ledger | CLOSED CROSSING CURVES |
| 70 | Spaced Pickets | SLATTED PANE |
| 71 | Seed Rain 01 | FREE DISPERSAL |
| 72 | Seed Rain 02 | FOUR COLONIES |
| 73 | Particle Front | PHASE LINE BETWEEN RINGS AND SQUARES |
| 74 | Seed Rain 04 | CURVED ROWS |
| 75 | Seed Rain 05 | SEED FAN |
| 76 | Seed Spiral | GOLD COIL |
| 77 | Paired Spores | CONNECTED SPORE PAIRS |
| 78 | Seed Comb | RAKED DOT ROWS |
| 79 | Seed Rings | PHASED DOT ORBITS |
| 80 | Seed Dust | CURVED DUST BAND |
| 81 | Hinged Tiles 01 | HINGED GRID |
| 82 | Hinge Cascade | ROTATING JOINTS ON A PARABOLA |
| 83 | Hinged Tiles 03 | HINGE WHEEL |
| 84 | Hinged Tiles 04 | ALTERNATING SCALE |
| 85 | Hinged Aperture | OPPOSED FACETS AND A CENTRAL OPENING |
| 86 | Domino Walls | INLAID RECTANGULAR COURSES |
| 87 | Isometric Pavers | TWO-PLANE PAVING |
| 88 | Radial Keystones | STAGGERED RADIAL JOINTS |
| 89 | Stacks | STEPPED COLUMN HEIGHTS |
| 90 | Tiled Mirror | MIRRORED TRIANGULAR FACETS |
| 91 | Germination | SHOOTS AND ROOTS ACROSS A SEAM |
| 92 | Flower Cross Section | PAIRED CUTS AND FIBERS |
| 93 | Leaf Veins | MIDRIB AND ASYMMETRIC VEINS |
| 94 | Petal Compass 04 | OPEN SPRAY |
| 95 | Floating Sepals | DISJOINT HOOKED SILHOUETTES |
| 96 | Wild Iris | OVERLAID CURVED FLAGS |
| 97 | Stem Fork | ALTERNATING STEM BRANCHES |
| 98 | Rosette Chain | STAGGERED ROSETTE CHAIN |
| 99 | Plume | DIAGONAL FEATHER BARBS |
| 100 | Canopy | BRANCHED SILHOUETTE CANOPY |
