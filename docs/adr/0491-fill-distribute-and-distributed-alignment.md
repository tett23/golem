# ADR 0491: 行の中の寄せ、均等割り付け、行ごとの均等配置

Status: accepted-pending

## 文脈

段落の行の揃えは、段落スタイルの `align` で決める（[root ADR 0189](0189-paragraph-alignment-spacing-and-end-indent.md)）。
`@style` の名前付き引数（[root ADR 0467](0467-override-paragraph-style-keys-with-style-arguments.md)）で、一つの段落の `align` と `end-indent` を原稿の中で変えられるので、段落の地付き、字上げ、中央寄せ、天付きは、今の記法で書ける。

しかし、次の三つは書けない。

- 行の中の一部だけを、行末か中央に寄せること（同じ行の右端に署名を置くなど）。
- 行の中の語句を、指定した幅に均等に割り付けること（`東京都` を 5 字分に割り付けるなど）。
- 複数行の段落で、最後の行も含めて、各行の字のあいだを均等に空けて行いっぱいに配ること。

また、青空文庫の変換は、地付きと字上げの注記を捨てている。

メンテナーは、2026-12-01 に、右寄せ（縦組みでは下寄せ）、中央寄せ、均等割り付けを扱うと決め、この ADR の範囲を承認した。

## 調査した事項

origin/main（[82bcaea](https://github.com/tett23/golem/commit/82bcaea4db215b48c752449f2b6543a8fa85841b)）のコードと文書を読んで確かめた。
行番号は、どれもこのコミットのものである。

### 揃えとグルー

- 段落スタイルの `align` の値は九つで、仕様書は「値は InDesign の行揃えの名前」と書く。
  `right` は縦組みでは地付きになる（[specifications.md#L4368-L4383](https://github.com/tett23/golem/blob/82bcaea4db215b48c752449f2b6543a8fa85841b/docs/specifications.md#L4368-L4383)）。
  値の一覧は `alignValues` にある（[Style.hs#L4684](https://github.com/tett23/golem/blob/82bcaea4db215b48c752449f2b6543a8fa85841b/modules/golem-project/src/Golem/Project/Style.hs#L4684)）。
- `fully-justified` は、最後の行も、語や字のあいだのグルーを伸ばして揃える。
  伸びるグルーを持たない最後の行は、行の始まりに寄せる（[specifications.md#L4400-L4403](https://github.com/tett23/golem/blob/82bcaea4db215b48c752449f2b6543a8fa85841b/docs/specifications.md#L4400-L4403)）。
- グルーの伸びは、`stretch-order` の段の順に、アキ量のセットの上限まで配り、すべての段を超えた余りは、伸びるグルーに伸びの大きさに比例して配る（[KnuthPlass.hs#L703-L756](https://github.com/tett23/golem/blob/82bcaea4db215b48c752449f2b6543a8fa85841b/modules/golem-layout/src/Golem/Layout/KnuthPlass.hs#L703-L756)）。
  ただし、行に無限の伸び（`filStretch`、2 の 50 乗）のグルーがあれば、段を使わず、すべての伸びるグルーに伸びの大きさに比例して配る（[#L719-L726](https://github.com/tett23/golem/blob/82bcaea4db215b48c752449f2b6543a8fa85841b/modules/golem-layout/src/Golem/Layout/KnuthPlass.hs#L719-L727)）。
- 無限の伸びの位は一つしか無い（[KnuthPlass.hs#L279](https://github.com/tett23/golem/blob/82bcaea4db215b48c752449f2b6543a8fa85841b/modules/golem-layout/src/Golem/Layout/KnuthPlass.hs#L279)）。
  それを使うのは、段落の終わりと強制改行の行末のグルー（[Japanese.hs#L853-L855](https://github.com/tett23/golem/blob/82bcaea4db215b48c752449f2b6543a8fa85841b/modules/golem-layout/src/Golem/Layout/Japanese.hs#L853-L855)）と、寄せる段落の行末だけである。
- 寄せる段落（`left`、`center`、`right`、ノド側、小口側）は、すべてのグルーの伸びを 0 にしてから行に分け、行の余り（`lineSlack`）で行の位置を動かす（[Align.hs#L39-L80](https://github.com/tett23/golem/blob/82bcaea4db215b48c752449f2b6543a8fa85841b/modules/golem-layout/src/Golem/Layout/Align.hs#L39-L80)）。
- 改行した後の行は、箱か強制改行のペナルティまでのグルーとペナルティを捨てて始まる。
  段落の先頭だけは捨てない（[KnuthPlass.hs#L441-L458](https://github.com/tett23/golem/blob/82bcaea4db215b48c752449f2b6543a8fa85841b/modules/golem-layout/src/Golem/Layout/KnuthPlass.hs#L441-L458)）。
- `[aki 量]` は幅の決まった空きで、伸び縮みせず、前後で改行しない。
  誤った書き方は一つのコード（G02055）で、理由ごとに文言を分ける（[markup.md#L1610-L1629](https://github.com/tett23/golem/blob/82bcaea4db215b48c752449f2b6543a8fa85841b/docs/markup.md#L1610-L1629)、[diagnostics.md#L3269-L3296](https://github.com/tett23/golem/blob/82bcaea4db215b48c752449f2b6543a8fa85841b/docs/diagnostics.md#L3269-L3296)）。
  HTML と EPUB では `zw` を `em`、絶対の寸法を `pt` で書き、プレーンテキストでは全角の空白を出す。

### 字取り

- 字取り（[root ADR 0466](0466-fit-characters.md)）は、一行の段落を n 字分の幅に組み、書記素のあいだに均等に空きを配る。
  両端には空きを置かず、sp の余りは始めのあいだから 1 sp ずつ足し、書記素が一つなら中央に置く（0466 の 33 行から 38 行）。
- 収まらない段落と改行を含む段落には、警告 G07144 を段落の位置に出す。
  組版の段の diagnostic で、PDF をターゲットに含むビルドと `golem check` で出す（0466 の 45 行から 48 行）。
- PDF の実装は golem-typeset の `fitItems` である（[Flow.hs#L3917-L3993](https://github.com/tett23/golem/blob/82bcaea4db215b48c752449f2b6543a8fa85841b/modules/golem-typeset/src/Golem/Typeset/Flow.hs#L3917-L3993)）。
  `fitItems` は、幅が 0 以下のグルーとペナルティを捨て、約物のアキや和欧のあいだの空きは前の書記素に自然な幅で付ける（[#L3921-L3923](https://github.com/tett23/golem/blob/82bcaea4db215b48c752449f2b6543a8fa85841b/modules/golem-typeset/src/Golem/Typeset/Flow.hs#L3921-L3923)、[#L3944-L3948](https://github.com/tett23/golem/blob/82bcaea4db215b48c752449f2b6543a8fa85841b/modules/golem-typeset/src/Golem/Typeset/Flow.hs#L3944-L3948)）。
  HTML は `text-justify: inter-character` を使い、幅は `em` で書く（[Html.hs#L2131-L2135](https://github.com/tett23/golem/blob/82bcaea4db215b48c752449f2b6543a8fa85841b/modules/golem-html/src/Golem/Html.hs#L2131-L2135)）。

### 記法と diagnostic

- `@style` は、段落スタイルの名前と、ほかの段落スタイルのキーを名前付き引数として受け取る（[File.hs#L2358-L2412](https://github.com/tett23/golem/blob/82bcaea4db215b48c752449f2b6543a8fa85841b/modules/golem-eval/src/Golem/Eval/File.hs#L2358-L2412)、[specifications.md#L3697-L3748](https://github.com/tett23/golem/blob/82bcaea4db215b48c752449f2b6543a8fa85841b/docs/specifications.md#L3697-L3748)）。
  `docs/markup.md` は、「`@style` の引数は段落スタイルの名前一つである」と書いたままである（[markup.md#L684](https://github.com/tett23/golem/blob/82bcaea4db215b48c752449f2b6543a8fa85841b/docs/markup.md#L684)）。
- 組み込みのインラインの命令の名前に、`fill` と `distribute` は無い（[Builtin.hs#L31-L93](https://github.com/tett23/golem/blob/82bcaea4db215b48c752449f2b6543a8fa85841b/modules/golem-eval/src/Golem/Eval/Builtin.hs#L31-L93)）。
  散文スロットを取らない組み込みの命令に散文を書くと、G02038 になる（[Builtin.hs#L102-L133](https://github.com/tett23/golem/blob/82bcaea4db215b48c752449f2b6543a8fa85841b/modules/golem-eval/src/Golem/Eval/Builtin.hs#L102-L133)）。
- G02301 から G02303 と、G07146、G07147 は使われていない（`rg -n "G0230[1-3]|G0714[67]"` は、この ADR のほかに 0 件）。
- インラインの `Aki` は、golem-doc、golem-doc-gen、golem-emet、golem-eval、golem-plugin、golem-text、golem-html、golem-layout、golem-typeset が扱う。

### 青空文庫の変換

- 変換は `aozora`（Classic）、`aozora-prose`、`aozora-verse` の三つである。
  Classic は元のスクリプトと同じバイトを出す（[Aozora.hs#L7-L17](https://github.com/tett23/golem/blob/82bcaea4db215b48c752449f2b6543a8fa85841b/modules/golem-fixtures/src/Golem/Fixtures/Aozora.hs#L7-L17)）。
  0026 は、『テンペスト』と『蟹工船』の変換の規則を変えないと決めている（[root ADR 0026](0026-ten-public-domain-fixtures.md) の 136 行と 137 行）。
- どの変換も、地付きと字上げの注記を捨てる（Aozora.hs の 7 行、0026 の 119 行）。
- `aozora-prose` は字下げを `@style indent-F-R` の段落にし、`aozora-verse` は連を一つの `@style verse` の段落にして行を強制改行でつなぐ（[Aozora.hs#L208-L209](https://github.com/tett23/golem/blob/82bcaea4db215b48c752449f2b6543a8fa85841b/modules/golem-fixtures/src/Golem/Fixtures/Aozora.hs#L208-L209)、[#L354](https://github.com/tett23/golem/blob/82bcaea4db215b48c752449f2b6543a8fa85841b/modules/golem-fixtures/src/Golem/Fixtures/Aozora.hs#L354)、[#L362](https://github.com/tett23/golem/blob/82bcaea4db215b48c752449f2b6543a8fa85841b/modules/golem-fixtures/src/Golem/Fixtures/Aozora.hs#L362)）。
- 変換した `.gm` は、リポジトリにコミットしてあり、原文はコミットしていない。

## 実装すること

### 行の中で伸びる空き `[fill]`

インラインの命令 `[fill]` を足す。
`[fill]` は、行の中で無限に伸びる空き（以下、フィル）を一つ置く。
IR には、インラインの節 `Fill` を足す。
golem-doc-gen、golem-emet、golem-plugin は、`Fill` と `Distribute` を `Aki` と同じ形で通し、プラグインと Emet にもそのまま見せる。

フィルの規則は次のとおりである。

- 同じ行にフィルが k 個あれば、行の余り（行の長さから、行の内容の自然な幅を引いたもの）を k 等分してフィルに配る。
  sp の余りは、始めのフィルから 1 sp ずつ足す。
- フィルのある行では、ほかのグルー（段落の終わりと強制改行の行末のグルーを含む）は伸ばさない。
  行の内容の自然な幅が行の長さを超えるときは、フィルの幅は 0 で、ほかのグルーを今の規則で縮める。
- フィルは、KnuthPlass の項目で、ほかのグルーと見分けられる種類にする。
  行の伸びの配り方は、フィルのある行ではフィルにだけ配る。
- フィルの前後では改行しない。
- 改行した後の行の頭にあるフィルも捨てない（強制改行の直後、`line-breaks = "keep"` の行の頭を含む）。
- 縦組みでは、行末は地の側になる。

この規則で、行の一部を行末に寄せる（`本文[fill]署名`）、行の中央に置く（`[fill]中央[fill]`）ことができる。

フィルは、揃えによらず、上の規則で組む。
寄せる段落（`left`、`center`、`right`、ノド側、小口側）でも、フィルのある行は行いっぱいに組み、行の位置は動かさない。
`distributed` の段落でも、フィルのある行は上の規則で組み、書記素のあいだに空きを配らない。

`[fill]` を置けない位置は、ルビの親文字と読み、割注、縦中横、`[distribute]` の語句、字取り（`fit-characters`）の段落である。
字取りの段落のほかの位置の `[fill]` は、評価の段のエラー G02303 にし、何も置かない。
字取りの段落の `[fill]` は、段落スタイルを組版の段で解くので、組版の段のエラー G07147 `fit-characters の段落には fill を置けません` にし、幅 0 で置く。
G07147 は、G07144 と同じく、PDF をターゲットに含むビルドと `golem check` で出し、位置は `[fill]` の命令である。

`[fill]` は引数と散文を取らない。
引数を書くと、エラー G02301 `fill は引数を取りません` にする。
散文を書くと、ほかの組み込みの命令と同じく G02038 にする。

HTML と EPUB では、`[fill]` を一つの空白（U+0020）として出す。
行の中の寄せは、HTML と EPUB では再現しない。
プレーンテキストでも、一つの空白を出す。

### 均等割り付け `[distribute 幅: 語句]`

インラインの命令 `[distribute 幅: 語句]` を足す。
IR には、インラインの節 `Distribute`（幅と、語句のインライン）を足す。
語句を、幅の長さの箱に組み、書記素のあいだに均等に空きを配る。
配り方は字取りと同じで、PDF では `fitItems` を使う。
両端には空きを置かず、sp の余りは始めのあいだから 1 sp ずつ足し、書記素が一つなら箱の中央に置く。
配る空きのほかの空き（約物のアキ、和欧のあいだの空き）は、字取りと同じく前の書記素に自然な幅で付ける。

箱は、外から見て一つの和文の字（`[aki]` と同じく、前後のアキ量のセットの空きを置かない字）として扱い、箱の前後の改行は、和文の字の前後と同じ規則による。
箱の中では改行しない。
語句には、ルビ、縦中横、文字スタイル、注の印を置ける。
語句の中の強制改行、`[fill]`、`[distribute]` は、エラー G02303 にし、何も置かない。
ルビの親文字と読み、割注、縦中横の中の `[distribute]` も、エラー G02303 にし、語句を割り付けずに置く。
字取りの段落と `distributed` の段落では、`[distribute]` の箱を一つの書記素として数え、箱の中には空きを配り直さない。

G02303 のメッセージは、理由ごとに次のどれかである。

- `<位置> には fill を置けません`（位置は `ルビの親文字`、`ルビの読み`、`割注`、`縦中横`、`distribute の語句`）
- `<位置> には distribute を置けません`（位置は `ルビの親文字`、`ルビの読み`、`割注`、`縦中横`、`distribute の語句`）
- `distribute の語句には強制改行を置けません`

幅は寸法で書き、`zw` はその位置の文字の大きさを一字とする。
`[distribute]` の書き方の誤りは、エラー G02302 にし、語句を割り付けずに自然な長さで置く。
メッセージは `<理由>。[distribute 5zw: 語句] のように、幅を一つと語句を書きます` で、理由は次のどれかである。

- `distribute には幅を一つ書きます`（幅が無い、二つ以上、名前付き引数）
- `幅を読めません: <値>`
- `幅は 0 より大きくします: <値>`
- `distribute には語句を書きます`（散文スロットが無い、二つ以上、空の語句）

語句の自然な長さが幅を超えるときは、語句を自然な長さで組み、警告 G07146 `語句が distribute の幅 <幅> に収まらないので、割り付けません` を出す。
位置は `[distribute]` の命令で、同じ命令の G07146 は一つだけ出す。
G07146 は組版の段の diagnostic で、G07144 と同じく、PDF をターゲットに含むビルドと `golem check` で出す。

HTML と EPUB では、`width` と `text-align-last: justify` と `text-justify: inter-character` を持つ `inline-block` の `span`（`class="distribute"`）として出す。
幅は、`zw` を `em`、絶対の寸法を `pt` で書く。
語句が収まるかは組版でしか分からないので、字取りと同じく、収まるかによらず `width` を出す。
プレーンテキストでは、語句をそのまま出す。

### 行ごとの均等配置 `align = "distributed"`

段落スタイルの `align` に、値 `distributed` を足す。
`distributed` は InDesign の行揃えの名前ではないので、仕様書の「値は InDesign の行揃えの名前」を、この値を除く形に直す。

`distributed` の段落は、字形の伸縮（`pExpansion`）を使わずに、`justified` と同じ方法で行に分ける。
そのうえで、各行の余り（行の長さから、行の内容の自然な幅を引いたもの）が 0 以上の行は、余りを書記素のあいだに均等に配る。
自然な幅は、行末のハイフンの幅とぶら下げた約物の突き出しを含めて、`lineSlack` と同じく数える。
最後の行と強制改行の行も配る。
配り方は字取りの `fitItems` と同じで、配る処理は golem-typeset で行ごとに行う。
書記素が一つの行は、行の中央に置く。
余りが負の行（行分けで縮めた行）は、`justified` と同じく縮めて組み、空きを配らない。
今の `fitItems` と違い、次の二つを行う。

- 行末のハイフン（行末のペナルティの幅）は捨てずに、一つの書記素として数える。
- ぶら下げた約物の突き出しは 0 にせず保ち、突き出した約物を除く書記素で配る。

`distributed` は、ほかの `align` の値と同じ箇所で使い、`align` を使わない箇所（フレーム、脚注、傍注、キャプションなど、行分けを直に呼ぶ箇所）では使わない。
`fit-characters` を持つ段落では、`fit-characters` を先に適用し、`distributed` は字取りに組んだ行の置き方として `left` と同じに扱う。

HTML と EPUB では、`text-align: justify`、`text-align-last: justify`、`text-justify: inter-character` を出す。

### 青空文庫の変換

`aozora-prose` と `aozora-verse` は、次の注記を捨てずに写す。
Classic（`aozora`）は、0026 のとおり変えない。

| 注記 | 写し方 |
| --- | --- |
| 行の頭の `［＃地付き］` | 行の頭に `[fill]` を置く |
| 行の途中の `［＃地付き］` | 注記の位置に `[fill]` を置く |
| 行の頭か途中の `［＃地からN字上げ］` | 注記の位置に `[fill]` を、行末に `[aki Nzw]` を置く |
| `［＃ここから地付き］` から `［＃ここで地付き終わり］` まで | 範囲の各行の頭に `[fill]` を置く |
| `［＃ここから地からN字上げ］` から `［＃ここで字上げ終わり］` まで | 範囲の各行の頭に `[fill]` を、行末に `[aki Nzw]` を置く |

N は、全角の数字も半角の数字も読む。
段落の字下げ（`@style indent-F-R`）と連の段落（`@style verse`）は、今のまま保つ。
地付きの行が行の長さを超えて折り返すときは、最初の行だけが寄る。

コミット済みの `.gm` は作り直さない。
原文の取得が要るので、作り直しはロードマップの項目にする。

### 文書

次の文書を直す。

- `docs/specifications.md`：`[fill]`、`[distribute]`、`align = "distributed"`、青空文庫の写し方、揃えの値の表と「値は InDesign の行揃えの名前」の文。
- `docs/markup.md`：`@style` の名前付き引数（684 行）、`[fill]` と `[distribute]` の節。
- `docs/diagnostics.md`：G02301、G02302、G02303、G07146、G07147。
- `README.md`：`align` の値の一覧（298 行）。
- `manual/`：記法の章と付録（`chapters/03-markup.gm`、`appendices/a-markup.gm`）、スタイルの章と付録の `align`（`chapters/05-style.gm`、`appendices/c-style.gm`）、エラーの付録（`appendices/e-errors.gm`）、「はじめに」の中央や地付きの指定が足りないと書く文（`preface.gm` の 282 行）。
- `modules/golem-driver/test/fixtures/README.md` と `manual-dev/part2/14-fixtures.gm` の、青空文庫の変換が地付きを捨てるという記述と、`Aozora.hs` の 7 行のコメント。
- `docs/roadmap.md`：青空文庫の `.gm` の作り直し、天地の向きの中央寄せ、青空文庫の字詰めと罫囲みの項目。

## 実装しないこと

天地の向きの中央寄せ（ページやフレームの上下の中央に段落を置くこと）は、別の ADR で扱う。
青空文庫の字詰めと罫囲みの注記は、別の ADR で扱う。
段落の地付き、字上げ、中央寄せ、天付きの新しい記法は足さない（`@style` の名前付き引数で書く）。
HTML と EPUB で、`[fill]` による行の中の寄せは再現しない。
`fully-justified` の振る舞いは変えない。
Classic の青空文庫の変換は変えない。

## 不変条件

ここで、行の「配った空き」は、`[distribute]` と `distributed` が書記素のあいだに配った空きだけを指し、約物のアキや和欧のあいだの空きを含まない。

- I1: フィルを k 個（k ≥ 1）含み、内容の自然な幅の和が行の長さ以下の行では、フィルの幅の差は 1 sp 以下で、フィルの幅と内容の自然な幅の和は行の長さに等しく、ほかのグルーは自然な幅である。
- I2: 改行した後の行の頭のフィルは、行頭で捨てられず、I1 のとおりに幅を持つ。
- I3: `[distribute w: s]`（w > 0）で s の自然な長さが w 以下なら、箱の長さは w に等しく、書記素が二つ以上なら配った空きの差は 1 sp 以下で、書記素が一つなら箱の中央に置く（差は 1 sp 以下）。
- I4: `[distribute w: s]` で s の自然な長さが w を超えるとき、警告 G07146 がちょうど一つ出て、s は自然な長さで組まれる。
- I5: `align = "distributed"` の段落で、余りが 0 以上の行は、内容の長さが行の長さに等しく、書記素が二つ以上なら配った空きの差は 1 sp 以下で、書記素が一つなら行の中央に置く。
- I6: `[fill]`、`[distribute]`、`distributed` を使わない原稿の PDF、HTML、EPUB、プレーンテキストの出力は、この ADR の前と同じである。
- I7: HTML と EPUB では、`[fill]` は一つの U+0020 になり、`[distribute]` は収まるかによらず `width` を持つ `class="distribute"` の `span` になり、`distributed` の段落は `text-align-last: justify` を持つ。
- I8: `aozora-prose` と `aozora-verse` は、地付きと字上げの注記を表のとおりに写し、Classic の出力は変わらない。
- I9: プレーンテキストでは、`[fill]` は一つの U+0020 になり、`[distribute]` は語句だけになる。

| 入力 | 期待 | 不変条件 |
| --- | --- | --- |
| `本文[fill]署名`（一行の段落） | 署名が行末に接し、段落の終わりのグルーは 0 | I1 |
| `[fill]中央[fill]`（段落の先頭） | 中央の前後のフィルの差は 1 sp 以下 | I1 |
| 縦組みの `本文[fill]署名` | 署名が地に接する | I1 |
| `[fill]` だけの段落 | 一つの行で、フィルが行いっぱい | I1 |
| 自然な幅がちょうど行の長さの行の `[fill]` | フィルの幅は 0 | I1 |
| 自然な幅が行の長さを一字超える段落の `[fill]` | 行を分け、フィルのある行は I1 のとおり | I1 |
| 二行目にフィルがある複数行の段落 | 二行目だけ I1 のとおり、一行目は今の組み方 | I1 |
| `本文\` の次の行の頭の `[fill]署名` | 署名が行末に接する | I2 |
| `line-breaks = "keep"` の行の頭の `[fill]` | 捨てられない | I2 |
| `align = "right"` の段落の中の `本文[fill]署名` | 行いっぱいで、署名が行末に接する | I1 |
| `[fill 1zw]` | G02301 | なし |
| `[fill: 本文]` | G02038 | なし |
| ルビの親文字の中の `[fill]` | G02303 | なし |
| `[distribute 5zw: 東京都]` | 長さ 5 字、配った空きの差は 1 sp 以下 | I3 |
| `[distribute 3zw: 東京都]`（ちょうど） | 配った空きは 0 | I3 |
| `[distribute 2zw: 東京都]`（一字あふれる） | 自然な長さ、G07146 を一つ | I4 |
| `[distribute 4zw: 東]`（一字） | 箱の中央に置く | I3 |
| `[distribute 4zw: 東京]`（二字） | 両端に字、あいだに 2 字分 | I3 |
| `[distribute 6zw: 「東京」]`（約物を含む） | 約物のアキは自然な幅、配った空きの差は 1 sp 以下 | I3 |
| 縦組みの `[distribute 5zw: 東京都]` | 天地の向きに長さ 5 字 | I3 |
| `[distribute 0zw: 東京都]`、`[distribute -1zw: 東京都]` | G02302 | なし |
| `[distribute: 東京都]`、`[distribute 5zw]`、`[distribute 5zw: ]` | G02302 | なし |
| `[distribute 5zw: 東[fill]京]` | G02303 | なし |
| ルビの親文字の中の `[distribute 3zw: 東京]` | G02303、語句を割り付けずに置く | なし |
| `[distribute 4zw: 本文]` を含む字取りの段落 | 箱は一つの書記素で、箱の長さは 4 字のまま | I3 |
| `[distribute 4zw: 本文]` を含む `distributed` の段落 | 箱は一つの書記素で、箱の長さは 4 字のまま | I3, I5 |
| 字取りの段落の `[fill]` | G07147、幅 0 | なし |
| 行末でハイフンを入れた `distributed` の行 | ハイフンを一つの書記素として配る | I5 |
| 行末の約物をぶら下げた `distributed` の行 | 突き出しを保ち、残りの書記素で配る | I5 |
| `align = "distributed"` の三行の段落 | 余りが 0 以上のどの行も行いっぱい | I5 |
| `align = "distributed"` の一行の段落 | 行いっぱい | I5 |
| `align = "distributed"` で最後の行が一字 | 一字を行の中央に置く | I5 |
| `align = "distributed"` で最後の行が二字 | 両端に字 | I5 |
| `align = "distributed"` の空の段落 | 行を作らない（今と同じ） | I6 |
| `align = "distributed"` の縦組みの段落 | 天地の向きに I5 のとおり | I5 |
| 新しい命令と値を使わない本 | 出力は前と同じ | I6 |
| HTML の `本文[fill]署名`、`[distribute 5zw: 東京都]`、`distributed` | 表の I7 のとおり | I7 |
| 行の頭の `［＃地付き］` と `［＃地から３字上げ］`（prose と verse） | `[fill]` と `[aki 3zw]` | I8 |
| 同じ注記を Classic で変換 | 今と同じバイト | I8 |
| プレーンテキストの `本文[fill]署名` と `[distribute 5zw: 東京都]` | `本文 署名` と `東京都` | I9 |

## 受けいれ条件

なし。
HTML と EPUB とプレーンテキストの出力と青空文庫の変換も、I7 から I9 の不変条件のテストで確かめるためである。

## テスト設計

root ADR 0491 I1 から I9 を名前の先頭に置いたテストを、次のモジュールに足す。

- golem-project：`align = "distributed"` を `style.toml` で読むこと。
- golem-eval：`[fill]` と `[distribute]` の書き方の誤り（G02301、G02302、G02303、G02038）の境界の行。
- golem-layout：フィルの配り方と行頭で捨てないこと（I1、I2）。行と項目の幅を sp で確かめる。
- golem-typeset と golem-driver：`[distribute]` と `distributed` の PDF の組み方と G07146（I3 から I5）、`golem check` での G07146 と G07147。
- golem-html：HTML と EPUB の出力（I7）。
- golem-text：プレーンテキストの出力（I9）。
- golem-fixtures：青空文庫の注記を含む短い原稿の三つの変換の結果（I8）。

I6 は、既存のゴールデンとフィクスチャの出力が変わらないことで確かめる。
テストは、実装の前に書いて落ちることを確かめる。

## トレードオフ

`[fill]` の行の中の寄せは、HTML と EPUB では再現しない。
`[distribute]` の語句が幅に収まらないとき、PDF は自然な長さで組むが、HTML と EPUB は `width` の箱に詰めて出すので、見え方が違う。

`distributed` は、和文の字のあいだと欧文の書記素のあいだを区別せずに空けるので、欧文の語の中も空く。
字取りと同じ配り方にそろえ、規則を一つに保つことを選んだ。
`justified` と同じ行分けでは、途中の短い行で字のあいだが大きく空くことがある。

青空文庫の地付きを段落の `align = "right"` ではなく `[fill]` で写すのは、連を一つの段落にする `aozora-verse` と、字下げを段落スタイルにする `aozora-prose` の両方で、行ごとに同じ写し方ができるためである。
その代わり、行の長さを超えて折り返す地付きの行は、最初の行だけが寄る。

## 参考文献

- [root ADR 0026](0026-ten-public-domain-fixtures.md)
- [root ADR 0189](0189-paragraph-alignment-spacing-and-end-indent.md)
- [root ADR 0466](0466-fit-characters.md)
- [root ADR 0467](0467-override-paragraph-style-keys-with-style-arguments.md)
