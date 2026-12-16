# 数式と TikZ の組版のモジュール分割と実装の進め方

この文書は、数式と TikZ の図を Golem 自身の実装で組むための、モジュールの分け方と実装の順序の案である。
メンテナーは、2026-12-01 に、TeX の数式の記法、unicode-math、TikZ の一部を、リリースを遅らせても同時に入れると決めた。
どの版に入れるかは、メンテナーがリリースの見積もりを直してから決める。
ロードマップへの反映も、そのときに行う。
また、HarfBuzz と FreeType を置き換える sofer を、数式より先に完成させると決めた（「sofer との関係」の節）。
ここに書く分け方と順序は案であり、どれも着手するときに ADR で決める。

調べた版は origin/main の 9e69e59e9 である。
今の構造についての事実は、この版のファイルを読んで確かめた。
外部の仕様（TeX の数式の組み方、OpenType の MATH テーブル、MathML Core、TikZ、tikz-cd、unicode-math）の中身は、この文書を書くために読み直していないので、ADR を書くときに原典で確かめる。

## 範囲

扱うものは三つである。

- **TeX の数式の記法**：amsmath の主な命令（分数、添字、根号、大型演算子、伸びる括弧、行列、`align` などの揃え、数式の番号）を受け付ける。
- **unicode-math**：数式を Unicode の文字のまま書けること（`α`、`∑`、`→` など）と、`\symbf`、`\symbb`、`\symcal` などの書体の命令で Unicode の数学用の英数字を選ぶこと。数式のフォントは、OpenType の MATH テーブルを持つものに限る。
- **TikZ の一部**：パス、ノード、アンカー、矢印、座標の計算、`\foreach`、tikz-cd の可換図式、座標の図（関数のグラフと軸）。ロードマップの三冊のサンプル（論理と集合と写像、圏論入門、楕円曲線関数入門）が組める範囲を目安にする。座標の図に pgfplots を含めるか、TikZ の `plot` だけにするかは、段 0 で決める。

出力は、PDF では自前のエンジンで組み、HTML と EPUB では数式を MathML Core、TikZ の図を SVG にする。
プレーンテキストでは、数式は TeX の原文、TikZ の図は図版と同じ扱いにする。

## 今の構造で決まっていること

### 足りないもの

今の Golem には、数式と TikZ を組むための部品のうち、次のものが無い。

- **生の文字列を受け取るインラインの記法**：インラインの命令の散文スロットは、中身をインラインの記法として読む（`modules/golem-parser/grammar/Golem.hpeg:355`、`:428-438`）。ブロックで中身を解釈しないのはコードブロック（`Golem.hpeg:745-759`）だけで、インラインではコメント（`Golem.hpeg:346-350`）と文字列リテラル（`Golem.hpeg:416-417`）のほかに無い。数式のために `$` を予約するかは、決めていない（`docs/adr/0174-compatibility-promises-for-1-0.md:175`）。
- **MATH テーブルの読み込み**：golem-font は HarfBuzz 15.1.0 と FreeType 2.15.0 を同梱して FFI で使うが、HarfBuzz の MATH の API を呼んでいない。自前で読むテーブルは CFF だけである（`modules/golem-font/src/Golem/Font/Cff.hs:64-75`）。
- **高さと深さを持つ箱**：行分割の項目の箱は幅だけを持つ（`modules/golem-layout/src/Golem/Layout/KnuthPlass.hs:191-204`）。行送りは版面の `line-pitch` か、自由な配置では段落スタイルの `line-pitch` で決まる（`docs/specifications.md:2645`、`:3289`）。
- **インラインの図版**：図版はブロックだけで、`InlineF` の構成子に画像は無い（`modules/golem-doc/src/Golem/Doc/IR.hs:418-452`）。
- **任意の行列とクリップ**：golem-pdf の `Mark` の変換は、平行移動（`Translated`）、90 度の回転（`Turned`、`RotatedGlyphRun`）、字形ごとの行列（`TransformedGlyphRun`）だけで、任意の行列をかける構成子とクリップは無い（`modules/golem-pdf/src/Golem/Pdf/Writer.hs:138-193`）。TikZ の回転したノード、`sloped` のラベル、`scale`、`clip` には足りない。
- **MathML の出力**：`modules` の下で `git grep -il mathml` は一つも当たらない。

### 使えるもの

一方で、次のものはそのまま使えるか、広げれば使える。

- **描画の命令**：`Mark` は、字形の並び、矩形の罫線、塗りと線のパス（ベジェを含む）、平行移動と 90 度の回転、色を持つ（`Writer.hs:138-193`）。分数の線と根号は、これで描ける。
- **描画の型が二つあること**：golem-svg は SVG を読んで、塗りと線のパス（`DPath`）と、行列とクリップを持つ入れ子のグループ（`DGroup`）の列にする（`modules/golem-svg/src/Golem/Svg.hs:65-69`）。色は sRGB の三つ組である（`Svg.hs:72`）。golem-pdf にも、SVG の図を Form XObject に描くための型がある（`modules/golem-pdf/src/Golem/Pdf/Drawing.hs:27-47`、`Writer.hs:1126-1140`）。golem-pdf は golem-svg に依存せず、golem-typeset が一方を他方に写す（`modules/golem-typeset/src/Golem/Typeset/Svg.hs:1-4`、`:31-36`）。どちらの型にも字形は無い。golem-svg の `src` は合わせて 2078 行で、依存は golem-color だけである。
- **字形の寸法**：golem-font は、字形の送り、外接の矩形（`gmBBox`）、縦書きの原点、フォントの高さを返す（`modules/golem-font/src/Golem/Font.hs:321-326`）。フォントのバイト列（`fontBytes`、`Font.hs:40`）と、sfnt から一つのテーブルを取り出す関数（`sfntCffTable`、`Cff.hs:64-75`）もある。シェイピングには script と feature を渡せる（`Font.hs:260-267`）。グリフの輪郭を取る API は無い。PDF では字形を GlyphId で描けば足りるが、HTML と EPUB の SVG には GlyphId を書けない。
- **数の扱い**：Golem は回り込みと図形の計算を有理数で行い、ネイティブと wasm で同じ結果になることを支えにしている（`docs/specifications.md:6254`、`:7748`）。golem-svg は有理数の平方根を自前で持つ（`modules/golem-svg/src/Golem/Svg/Number.hs:148-157`）。
- **番号と参照**：番号とラベルと参照は golem-assemble が決める（`modules/golem-assemble/src/Golem/Assemble.hs:1-3`、`IR.hs:554` の `RefKind`）。
- **テストの基盤**：tasty-golden の golden、shem で描いたページの SHA-256 を比べる visual のテスト（`scripts/visual/`）、hedgehog と自前の LeanCheck（`modules/golem-test-support/src/Golem/TestSupport/Enum.hs`）がある。Knuth-Plass には、TeX に測らせた値をコミットして比べる参照のテストがある（[golem-layout ADR 0007](../golem-layout/adr/0007-knuth-plass-reference-test.md)）。

### 依存の向きと IR の変更の広がり

依存の向きは、各 .cabal のとおり次のようになっている。

- golem-color と golem-length が根で、golem-pdf（golem-color、golem-geometry、golem-length、golem-syntax）と golem-svg（golem-color）はその上にある。
- golem-layout は golem-doc に、golem-html は golem-doc と golem-assemble に依存し、互いに依存しない。golem-layout と golem-html は、どちらも golem-font に依存しない（golem-layout はテストだけが golem-font に依存する）。
- golem-typeset が、golem-layout、golem-pdf、golem-svg、golem-font、golem-html をつなぐ。

次の図は、数式と TikZ に関わるパッケージのライブラリの依存を描いたもので、矢印は依存する側から依存される側へ向く。
依存の向きを示すのに要らないパッケージ（golem-geometry、golem-unicode など）と、ほかの経路でたどれる依存（golem-typeset から golem-color など）は省いた。

```mermaid
graph TD
  typeset[golem-typeset] --> layout[golem-layout]
  typeset --> pdf[golem-pdf]
  typeset --> svg[golem-svg]
  typeset --> font[golem-font]
  typeset --> html[golem-html]
  layout --> doc[golem-doc]
  html --> doc
  html --> assemble[golem-assemble]
  epub[golem-epub] --> html
  doc --> parser[golem-parser]
  pdf --> color[golem-color]
  pdf --> length[golem-length]
  svg --> color
  layout --> length
```

IR の `InlineF` と `BlockBody` に構成子を足すと、パターンマッチを直す箇所が広い。
`Aki` を扱うモジュール（golem-doc、golem-doc-gen、golem-emet、golem-eval、golem-plugin、golem-layout、golem-html、golem-text、golem-typeset）に加えて、中身や番号を持つ構成子（`Note`、`IndexMark` など）を扱う golem-assemble、golem-epub、golem-driver も触る。
意味論 IR とプラグインの ABI は同じ CDDL（`modules/golem-doc/schema/golem-doc.cddl`）で定めているので、構成子を足すと ABI も変わる（`docs/specifications.md:678`、`:1145-1146`）。
ロードマップは、記法、IR、ABI を変える項目を「IR と ABI の設計と妥当性の検査」の後に扱うと決めている（`docs/roadmap.md:33`）。
golem-* のあいだの依存を足すにも ADR が要る。

## モジュールの分け方

### 分ける方針

数式と TikZ は、それぞれ「読む」「組む」を別のパッケージに分ける。
読む部分と組む部分は、IR、golem-layout、golem-pdf を知らない純粋な関数にする。
そうすれば、Golem の本体の変更と切り離してテストでき、Codex に任せる単位もはっきりする。
本体とつなぐのは、最後の統合の段だけにする。

### 新しいパッケージ

| パッケージ | 役目 | golem-* の依存 |
| --- | --- | --- |
| golem-opentype-math | MATH テーブルのバイト列を読み、定数、イタリック補正、アクセントの位置、カーン、大きさの異なる字形、組み立ての部品を返す | 無し（テーブルのバイト列を受け取る） |
| golem-math-syntax | TeX の数式の記法と unicode-math の文字を読み、数式の構文木にする。構文木の型と、記号の表（命令から Unicode、数学用の英数字の対応、原子の種類）を持つ | golem-syntax |
| golem-math-layout | 数式の構文木と、字形の寸法を返す関数の組を受け取り、TeX の数式の組み方の規則を MATH の定数に当てはめた形で、高さと深さを持つ箱の木を作る。行の中の数式の改行の候補も返す | golem-math-syntax、golem-opentype-math |
| golem-drawing | 描画の結果の型（パス、塗り、線、字形の葉、行列とクリップを持つグループ、色）を一つにまとめる | golem-color、golem-geometry（塗りの規則、線の端と角の型。[root ADR 0496](../adr/0496-share-the-paint-types-of-paths.md)） |
| golem-tikz-syntax | TikZ の一部を読み、図の構文木にする。ノードの中身は生の文字列のまま持つ | golem-syntax |
| golem-tikz-layout | 座標、パス、ノードの位置とアンカー、矢印、tikz-cd の格子を計算し、golem-drawing の型にする。ノードの中身は、受け取った関数で組む。その関数は、中身の文字列を受け取って、寸法と golem-drawing の型の描画を返す | golem-tikz-syntax、golem-drawing |

golem-drawing は、golem-svg の型を取り出すだけでは足りない。
字形の葉（字形の番号とフォントの参照）と、印刷の色（`Mark` の `SetColor` の色）を足す設計になる。
字形の番号とフォントの参照を golem-drawing のどの型で持つか、golem-pdf と golem-svg が golem-drawing に依存するか、今のように golem-typeset で写し続けるかは、段 0 で決める。
golem-layout と golem-typeset が組んだ結果は `Mark` なので、TikZ のノードの中身の関数を作るには、`Mark` から golem-drawing の型への変換か、字形の葉を型の引数にする設計が要る。

次の図は、新しいパッケージ（太い枠）と、それをつなぐ今のパッケージの依存の案である。
golem-pdf と golem-svg から golem-drawing への点線の矢印は、段 0 で決める依存を表す。
golem-typeset から golem-svg への今の依存は省いた。
golem-opentype-math と sofer の関係は、「sofer との関係」の節で書く。

```mermaid
graph TD
  classDef new stroke-width:3px
  mathsyntax[golem-math-syntax]:::new --> syntax[golem-syntax]
  mathlayout[golem-math-layout]:::new --> mathsyntax
  mathlayout --> otmath[golem-opentype-math]:::new
  tikzsyntax[golem-tikz-syntax]:::new --> syntax
  tikzlayout[golem-tikz-layout]:::new --> tikzsyntax
  tikzlayout --> drawing[golem-drawing]:::new
  drawing --> color[golem-color]
  drawing --> geometry[golem-geometry]
  typeset[golem-typeset] --> mathlayout
  typeset --> tikzlayout
  typeset --> drawing
  typeset --> font[golem-font]
  typeset --> pdf[golem-pdf]
  typeset --> layout[golem-layout]
  typeset --> html[golem-html]
  html --> mathsyntax
  pdf -.-> drawing
  svg[golem-svg] -.-> drawing
```

golem-html が golem-math-syntax に依存するのは、MathML を構文木から作るためである。
TikZ の図の SVG を golem-html で作るか golem-typeset で作るかは、段 0 の「HTML と EPUB の図の文字」の決定による。

### 今のパッケージへの変更

- **golem-parser**：生の文字列を受け取る記法（インラインの数式、ディスプレイの数式、TikZ の図）を足す。
- **golem-doc**：`InlineF` に数式、`BlockBody` にディスプレイの数式と図を足す。数式の番号とラベルも持つ。CDDL と ABI のバージョンも上げる。
- **golem-assemble**：数式の番号の採番と、参照の解決を足す。
- **golem-font**：`sfntCffTable` を、テーブルのタグを受け取る形に広げる。MATH テーブルは golem-opentype-math が読むので、HarfBuzz の MATH の API は使わない。
- **golem-pdf**：`Mark` に、任意の行列とクリップを足す。
- **golem-layout**：箱に高さと深さを足し、行送りをどう扱うかを決める（「段 0 で決めること」）。ディスプレイの数式を、段落と同じくページに分けて置く。
- **golem-typeset**：数式の箱の木と、golem-drawing の描画を `Mark` にする。タグ付き PDF では、数式に代替の文字列か MathML を付ける。
- **golem-html** と **golem-epub**：数式を MathML Core、図を SVG にする。
- **golem-text**、**golem-emet**、**golem-plugin**、**golem-eval**、**golem-doc-gen**、**golem-driver**：新しい節を通す。
- **golem-lsp**、**golem-fmt**、**golem-lint**、エディタの文法：数式と TikZ の中身を生の文字列として扱い、色付けを足す。

### sofer との関係

メンテナーは、2026-12-01 に、HarfBuzz と FreeType を置き換える sofer（`docs/roadmap.md:165-170`）を、数式より先に完成させると決めた。
そのため、段 1 の MATH テーブルの読み取りと、段 2 から先は、sofer の後に始める。
段 1 の数式の構文と記号の表、TikZ の構文は、段 0 の後に sofer と並べて進められる。
段 0 の決定のうち、記法、IR、行送り、縦組みなど、フォントの層に触れないものは、sofer と並べて進められる。

sofer を先に作るなら、MATH テーブルの読み取りは、sofer の OpenType のテーブルの読み取りの一部にするのが自然である。
数式の字形の組み立てとカーンは、ほかのテーブル（GSUB、GPOS、glyf、CFF）と同じ読み取りの仕組みと、同じテストの仕組みを使えるからである。
新しいパッケージの表と「今のパッケージへの変更」の golem-font の項目は、golem-opentype-math を別のパッケージにする場合の案である。
golem-opentype-math を別のパッケージにするか、sofer の中に置くかは、sofer の ADR でパッケージの置き場所を決めるときに一緒に決める。
どちらにしても、MATH テーブルは HarfBuzz の API を通さずに読む。
数式の中の文字のシェイピング（上付きの字形の `ssty` など）も、sofer のシェイピングに feature を渡して行う。

## 実装の順序

### 段の分け方

実装は、段 0 の決定と、五つの実装の段に分ける。
段 1 の三つは、互いに依存しないので並べて進められる。
ただし、MATH テーブルの読み取りは sofer の後になる。
TikZ の構文がノードの中身を生の文字列で持つので、golem-tikz-syntax も golem-math-syntax と独立である。
段 4 の前半（golem-drawing）は、字形の葉の型を段 0 で決めた後なら、段 2 と並べられる。
なお、golem-drawing の取り出しは golem-svg と golem-typeset を変えるので、段 3 の統合とは同じファイルで衝突しうる。

次の図は、段の前後の関係である。
矢印の先の段は、元の段が終わってから始める。

```mermaid
graph LR
  sofer[sofer] --> s1font["段 1: MATH テーブル"]
  s0["段 0: 決定"] --> s1font
  s0 --> s1math["段 1: 数式の構文と記号の表"]
  s0 --> s1tikz["段 1: TikZ の構文"]
  s0 --> s4draw["段 4 前半: golem-drawing と行列とクリップ"]
  s1font --> s2["段 2: golem-math-layout"]
  s1math --> s2
  s2 --> s3["段 3: 数式の統合"]
  s1tikz --> s4tikz["段 4 後半: golem-tikz-layout と統合"]
  s4draw --> s4tikz
  s3 --> s4tikz
  s3 --> s5["段 5: サンプル、マニュアル、visual"]
  s4tikz --> s5
```

段 4 の後半が段 3 の後になるのは、ノードと tikz-cd のセルの中の数式を、段 3 の統合した数式の組み方で組むためである。

| 段 | 中身 | ADR の数の見込み |
| --- | --- | --- |
| 0 | 決めること（下の一覧）を ADR にする | 6〜9 |
| 1 | golem-opentype-math、golem-math-syntax と記号の表、golem-tikz-syntax | 4〜7 |
| 2 | golem-math-layout（原子の種類と空き、分数、添字、根号、大型演算子、伸びる記号、アクセント、行列と揃え、行の中の改行） | 6〜10 |
| 3 | 統合（箱の高さと深さ、行の中の数式、ディスプレイの数式と番号と参照、MathML、タグ付き PDF、LSP と fmt） | 6〜10 |
| 4 | golem-drawing と `Mark` の行列とクリップ、golem-tikz-layout（パスとノード、アンカー、矢印、tikz-cd、座標の図）、統合 | 8〜15 |
| 5 | 三冊のサンプル、マニュアル、visual のテスト | 2〜4 |

合わせて 32〜55 本である。

### 段 0 で決めること

段 0 の決定は、後の段のすべてを左右するので、実装より先に済ませる。

- **入れる版と IR の検査**：どの版に入れるか。ロードマップの「IR と ABI の設計と妥当性の検査」との前後。CDDL と ABI のバージョンの上げ方。
- **記法**：インラインの数式を `$…$` にするか、生のスロットを持つ命令（`[math: …]` を生の文字列で読むか、文字列リテラルを引数にするか）にするか。ディスプレイの数式と TikZ の図を、コードブロックと同じ囲みにするか、`@math` と `@tikz` のブロックにするか。`$` を使うなら、[ADR 0174](../adr/0174-compatibility-promises-for-1-0.md) の約束（1.0.0 の前に予約しないと major になる）と、今の原稿の `$` の扱いも決める。
- **マクロ**：`\newcommand` と `\DeclareMathOperator` を受け付けるか、受け付けるなら本の全体で一度だけ書く場所（`style.toml` か専用のファイル）を決める。
- **行送り**：行の中の数式が行送りより高いとき、行の間を広げるか、版面の行の格子を保って重なりを許し warning を出すか。和文の組版は行の格子を保つことが多いので、ここが最も重い判断になる。
- **縦組み**：縦組みの中の数式を、欧文と同じく 90 度回して組むか、数式だけ横組みの塊にして立てて置くか。
- **番号と参照**：数式の番号の採番（章ごとか通しか）、`[ref-number]` との関係、`align` の行ごとの番号。
- **見出しと索引の中の数式**：目次、PDF のしおり、柱、HTML の題、索引の項目に数式が入るときの出し方。
- **Emet とプラグイン**：Emet とプラグインに渡す数式と図の形（構文木か、原文の文字列か）。
- **フォント**：同梱する数式のフォント（STIX Two Math、Latin Modern Math、New Computer Modern Math など）と、和文のフォントとの組み合わせ。今のリポジトリが持つフォントはテストの fixture だけなので、使い手に配る形でフォントを同梱するのは新しい方針になる。ライセンスも確かめる。
- **数の扱い**：TikZ の座標の計算の数の型と丸め、三角関数と平方根の実装（有理数の近似か浮動小数か）、`\foreach` の繰り返しの上限。ネイティブと wasm で同じ結果になることを保つ。
- **HTML と EPUB の図の文字**：TikZ の図の中の文字を、SVG の `<text>` にするか、フォントを埋め込むか、輪郭にするか。ノードの寸法を測るモジュール（golem-html と golem-epub は golem-font に依存しない）。
- **描画の型**：golem-drawing の字形の葉と色の型、golem-pdf と golem-svg との依存、PDF へ `Mark` と Form XObject のどちらで出すか。
- **範囲**：受け付ける TeX の命令の一覧と、TikZ の命令とライブラリの一覧（pgfplots を含めるか）。一覧に無い命令はエラーにする。
- **記号の表の出どころ**：unicode-math の記号の表（`unicode-math-table.tex`）を元にするか、Unicode の文字データベース（`MathClass` など）を元にするか。ライセンスとデータの生成の手順を確かめる。

### テストの方針

数式の組版の正しさは、LuaTeX と比べる参照のテストで確かめる。
LuaTeX は OpenType の MATH テーブルで数式を組むので、同じフォントで組んだ箱の寸法を一度だけ測ってフィクスチャとしてコミットし、CI では TeX を動かさない。
Knuth-Plass の参照のテスト（[golem-layout ADR 0007](../golem-layout/adr/0007-knuth-plass-reference-test.md)）と同じ形である。
合わせる相手は、TeXbook の規則そのものではなく、LuaTeX の MATH の定数の解釈になる。
LuaTeX の箱の出力（`\showbox` など）が、組み立てた括弧と字形の位置を比べられる形で出すか、LuaTeX と unicode-math の版をどう固定するかは、段 2 の初めに確かめる。
TikZ は、座標とパスの計算を不変条件とプロパティテストで確かめ、見た目は visual のテストで確かめる。
TikZ の出力と点ごとに比べるテストは、TikZ の内部の丸めまで合わせることになるので作らない。

## Codex との分担

ADR を書くことと、段と段の境目の型を決めることは、Claude Code が受け持つ。
決めた後の実装のうち、仕様が外部の文書で閉じているものは Codex に任せやすい。

- **任せやすいもの**：golem-opentype-math（MATH テーブルの仕様で閉じる）、記号の表と数学用の英数字の対応（データの変換）、golem-math-syntax と golem-tikz-syntax の構文の受け付け（文法を ADR で決めた後）、golem-math-layout の構成ごとの実装（参照のテストのフィクスチャを先に作った後）、MathML の出力。
- **Claude Code が受け持つもの**：段 0 の ADR、IR と golem-layout の箱の変更、行送りと縦組みの扱い、golem-drawing と golem-tikz-layout の型の設計、統合の段の境目、精読と監査。

トークンを抑えるため、ADR は一本ずつ別のエージェントに任せ、文脈が大きくなる前に引き継ぐ。
テストとビルドの出力は、件数と失敗した箇所だけを返させる。

## 危うい点

次の点は、見込みを大きく外しうる。

- **行送り**：行の格子を保つ組み方と、高さのある行の中の数式は相性が悪い。どちらを選んでも、ページ分割と回り込みの既存の不変条件に手が入る。
- **TeX との互換の期待**：使い手は LaTeX の原稿をそのまま貼ることが多いので、受け付ける範囲の外の命令が多いと、使えないと受け取られる。範囲の一覧と、外れたときの diagnostic の文言が大事になる。
- **TikZ の広さ**：TikZ は PGF の上の大きな言語で、範囲を絞っても、ノードの形、矢印の種類、パスの演算の組み合わせが多い。サンプルの三冊を超える要望は、段 4 の後に別の ADR で扱う。
- **和文との混在**：数式と和文のあいだのアキ、行の中の数式の改行と禁則、ルビとの重なりは、JLReq の記述が薄く、決めることが多い。
- **IR と ABI**：IR の変更が広く、プラグインの ABI も変わるので、IR と ABI の検査の時期と重なると、どちらも組み直しになりうる。

## 確かめていないこと

次のことは、ADR を書くときに原典か実物で確かめる。

- unicode-math の記号の表のライセンス（LPPL と記憶している）と、派生したデータを同梱するときの条件。
- STIX Two Math が SIL Open Font License、Latin Modern Math と New Computer Modern Math が GUST Font License であること（記憶による）。
- MathML Core が `align` の揃えをどこまで表せるか、EPUB のリーダーがどこまで表示するか、epubcheck が通るか。
- 数学用の英数字のうち、U+1D400 からの区画の外にある字（U+210E など）の扱い。
- PDF/UA と PDF/X-4 で、数式に付けるもの（代替の文字列、MathML の添付）の要件。
- tikz-cd が、TikZ と PGF の手引きとは別のパッケージであること（記憶による）。

## 参考文献

- Donald E. Knuth, *The TeXbook*, Appendix G（数式の組み方の規則）
- OpenType の仕様の MATH テーブル（Microsoft Typography）
- LuaTeX のマニュアルの数式の章
- MathML Core（W3C）
- Till Tantau, *The TikZ and PGF Manual*
- tikz-cd のパッケージの文書
- unicode-math のパッケージの文書
- `docs/roadmap.md` の「v2 以降に回した事項」の数式の組版の項目
- [golem-layout ADR 0007](../golem-layout/adr/0007-knuth-plass-reference-test.md)（Knuth-Plass の参照のテスト）
- [golem-pdf ADR 0009](../golem-pdf/adr/0009-svg-figures.md)（SVG の図版）
