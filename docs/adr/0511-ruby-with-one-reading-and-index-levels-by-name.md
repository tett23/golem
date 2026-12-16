# ADR 0511: ルビは親文字一つと読み一つにし、索引の段を名前で書く

Status: superseded [{"part":"実装すること の 旧記法の [ruby: 東/京|とう/きょう] の diagnostic と、不変条件 の境界の表のその行","by":["docs/adr/0534-report-both-codes-for-the-old-ruby-notation.md"],"kind":"replace"},{"part":"索引の旧記法の検査 G02315・G02316 と、それに伴う golem fmt の移行規則","by":["docs/adr/0544-retire-index-slash-migration-diagnostics-at-v1.md"],"kind":"replace"},{"part":"golem fmt による旧記法のルビと索引の書き換え","by":["docs/adr/0657-migrate-notation-with-named-rules.md"],"kind":"replace"}]

## 文脈

ルビは、散文スロットの 0 番に親文字を、1 番に読みを書き、それぞれを `/` でモノルビのセグメントに分ける（`[ruby: 東/京|とう/きょう]`）。
`side=both` では、三つめのスロットを反対側の読みにする。
索引は、一つの散文スロットを `/` で段に分け、`reading=` と `see=` の値も `/` で分ける。
どちらも、[root ADR 0508](0508-fixed-command-signatures.md) の原則（引数や散文スロットの数と、中の字で役割を変えない）に反する。

ロードマップの「ルビの区切りの記法」は、区切りの記法を、ほかの記法と同じ規則で読める形に改めるとし、記法が変わるので v1.0.0 までに仕様を決めるとしている。
メンテナーは、2026-12-03 に、次のことを決めた。

- 一つのルビのコマンドは、親文字一つと読み一つを持つ。
  親文字は散文スロットに、読みは位置引数に書く。
- 一つの語に字ごとに振ったルビを熟語ルビの規則で組むため、隣り合うルビをまとめるのを既定とし、`style.toml` で変えられるようにする。
- 意味論の IR の読みは、文字列のまま保つ。
- 隣り合うルビをまとめるのは、同じ入れ子の中で直に並んだものだけとする。
- Emet の `ruby` の関数の引数は、コマンドに合わせて、読み、親文字の順にする。
- 糖衣構文と短い名前は足さない。
  青空文庫の記法は、本文の記法に足さず、取り込むときに変換する（ロードマップの「青空文庫の記法の取り込み」）。

## 調査した事項

origin/main（[9645e56](https://github.com/tett23/golem/commit/9645e563aea9426d675a5726df2d5a27378c916f)）で、次のことを確かめた。

### ルビ

- 評価は、散文スロットを二つ、`side=both` では三つとり、各スロットを `/` で分ける（[Inline.hs#L787-L818](https://github.com/tett23/golem/blob/9645e563aea9426d675a5726df2d5a27378c916f/modules/golem-eval/src/Golem/Eval/File/Inline.hs#L787-L818)、[#L819](https://github.com/tett23/golem/blob/9645e563aea9426d675a5726df2d5a27378c916f/modules/golem-eval/src/Golem/Eval/File/Inline.hs#L819) の `splitSlot`）。
  スロットの数が違えば G02038、セグメントの数が違えば G02015、`side=both` の空の読みは G02157 である。
- 読みは、地の文と `[kenten]` だけを書け、圏点は読みの字ごとの印として個別の指定（`roReadingKenten`、`roOtherKenten`）に持つ（[Inline.hs#L745-L755](https://github.com/tett23/golem/blob/9645e563aea9426d675a5726df2d5a27378c916f/modules/golem-eval/src/Golem/Eval/File/Inline.hs#L745-L755)、`docs/specifications.md` の 5307 行）。
  読みにほかのインラインを書くと G02043 である（[Inline.hs#L813](https://github.com/tett23/golem/blob/9645e563aea9426d675a5726df2d5a27378c916f/modules/golem-eval/src/Golem/Eval/File/Inline.hs#L813)）。
- 位置引数を書くと G02157 である（[Inline.hs#L565-L567](https://github.com/tett23/golem/blob/9645e563aea9426d675a5726df2d5a27378c916f/modules/golem-eval/src/Golem/Eval/File/Inline.hs#L565-L567)）。
  キーワード引数は `side`（`before`、`after`、`both`）、`overhang-side`、`size`、`align` で、ほかのキーと許されない値も G02157 である（[Inline.hs#L763-L768](https://github.com/tett23/golem/blob/9645e563aea9426d675a5726df2d5a27378c916f/modules/golem-eval/src/Golem/Eval/File/Inline.hs#L763-L768)、`docs/diagnostics.md` の 6180 行からの G02157 の節）。
- 意味論の IR は、ルビをセグメントの列として持ち、各セグメントは親文字のインライン、読みの文字列（`Maybe`）、反対側の読み、個別の指定を持つ（[IR.hs#L419](https://github.com/tett23/golem/blob/9645e563aea9426d675a5726df2d5a27378c916f/modules/golem-doc/src/Golem/Doc/IR.hs#L419)、[#L508](https://github.com/tett23/golem/blob/9645e563aea9426d675a5726df2d5a27378c916f/modules/golem-doc/src/Golem/Doc/IR.hs#L508)）。
  プラグインに渡す CBOR も同じ形である（[golem-doc.cddl#L60-L62](https://github.com/tett23/golem/blob/9645e563aea9426d675a5726df2d5a27378c916f/modules/golem-doc/schema/golem-doc.cddl#L60-L62)）。
- 組版は、セグメントが二つ以上の `Ruby` をモノルビ（熟語ルビの規則で組む）とし、セグメントが一つで親文字が一字のものもモノルビ、二字以上のものをグループルビとする（[golem-layout ADR 0009](../golem-layout/adr/0009-ruby-placement.md) の「モノルビとグループルビの区別」）。
  熟語の読みが収まらなければ一つのグループルビに組み直す（[root ADR 0379](0379-extended-ruby-placement.md)）。
- 読みの無いセグメントを持つ部分ルビは、そのセグメントの参照を `Ruby` の外に置く（[root ADR 0393](0393-references-in-ruby-segments-without-readings.md)）。
- プレーンテキストは、読みのあるセグメントの並びをつないで「東京（とうきょう）」と書く（[Text.hs#L284-L296](https://github.com/tett23/golem/blob/9645e563aea9426d675a5726df2d5a27378c916f/modules/golem-text/src/Golem/Text.hs#L284-L296)）。
- Emet は、`Ruby (List RubySegment)` と `RubySegment (List Inline) (Maybe String)` を持ち、関数 `ruby :: String -> String -> List Inline` は親文字、読みの順に受け取る（[Builtins.hs#L57](https://github.com/tett23/golem/blob/9645e563aea9426d675a5726df2d5a27378c916f/modules/golem-emet/src/Golem/Emet/Builtins.hs#L57)、[#L106](https://github.com/tett23/golem/blob/9645e563aea9426d675a5726df2d5a27378c916f/modules/golem-emet/src/Golem/Emet/Builtins.hs#L106)）。
  Emet の省けるキーワード引数は、リテラルの既定値を持つ（[root ADR 0162](0162-calling-emet-functions-from-gm.md) の「キーワード引数」）。
- ルビのプラグイン（[root ADR 0130](0130-sou-ruby-plugin.md)、[root ADR 0131](0131-first-occurrence-ruby-plugin.md)）は、辞書の TSV の `/` でモノルビのセグメントを書き、セグメントの列の `Ruby` を作る（[lib.rs#L47-L53](https://github.com/tett23/golem/blob/9645e563aea9426d675a5726df2d5a27378c916f/plugins/ruby-common/src/lib.rs#L47-L53)、[#L229-L231](https://github.com/tett23/golem/blob/9645e563aea9426d675a5726df2d5a27378c916f/plugins/ruby-common/src/lib.rs#L229-L231)）。
- テストの fixture を作る青空文庫の変換は、旧記法のルビを書き出す（[Aozora.hs#L270-L283](https://github.com/tett23/golem/blob/9645e563aea9426d675a5726df2d5a27378c916f/modules/golem-fixtures/src/Golem/Fixtures/Aozora.hs#L270-L283)）。

### 索引

- 評価は、散文スロットを `/` で 2 段までに分け、`reading=` を `/` で分ける（[Inline.hs#L547-L560](https://github.com/tett23/golem/blob/9645e563aea9426d675a5726df2d5a27378c916f/modules/golem-eval/src/Golem/Eval/File/Inline.hs#L547-L560)）。
  段の数と読みの数が違うか、空の段があれば G02042、語が地の文でなければ G02041 である。
- `see=` も `/` で 2 段までに分け、違えば G02146 である（[Inline.hs#L1025-L1036](https://github.com/tett23/golem/blob/9645e563aea9426d675a5726df2d5a27378c916f/modules/golem-eval/src/Golem/Eval/File/Inline.hs#L1025-L1036)、[root ADR 0265](0265-index-cross-references-page-ranges-and-section-headings.md) の「記法」）。

### `golem fmt`

- 仕様書は「fmt は出力を変えない」と定め、整形の前と後で AST が同じであることを不変条件とする（`docs/specifications.md` の 8519-8522 行）。
  `@import` の書き方の書き換えだけを、AST を変える例外とし、語のあいだにコメントのある `@import` は書き換えない（同じファイルの 8548-8554 行、[root ADR 0451](0451-import-listed-names-without-a-namespace.md)）。

## 実装すること

### ルビの記法

```
[ruby さみだれ: 五月雨]
[ruby とう: 東][ruby きょう: 京]
お[ruby とう: 父]さん
[ruby とうきょう other=Tokyo: 東京]
[ruby "Tokyo Tower": 東京タワー]
[ruby [kenten: とう]: 東]
[ruby とう side=after size=0.5: 東]
```

シグネチャは次のとおりである。

| 位置 | 役割 | 書けるもの |
| --- | --- | --- |
| 位置引数 1 | 読み | 語、文字列、式文脈、`[kenten]` |
| キーワード引数 `other` | 反対側の読み（省ける） | 語、文字列、式文脈、`[kenten]` |
| キーワード引数 `side`、`overhang-side`、`size`、`align` | 今の個別の指定 | 今のまま |
| 散文スロット 1 | 親文字 | インライン |

- 読みは、位置引数をちょうど一つ書く。
  位置引数が 0 か 2 以上なら、G02304（エラー）とし、そのルビを組まない。
  旧記法の `[ruby: 東/京|とう/きょう]` は、位置引数が無いので G02304 になる。
  メッセージは、読みを位置引数に、親文字を `:` の後に書くことと、`golem fmt` で書き換えられることを示す。
- 読みと `other=` には、今の読みと同じく、地の文と `[kenten]` を書ける。
  式文脈は、地の文に書いたときと同じ規則で地の文にする。
  圏点は、今のとおり、読みの字ごとの印として個別の指定に持つ。
  ほかのインラインを書くと、今のとおり G02043 とする。
- 親文字は、散文スロットをちょうど一つ書く。
  0 か 2 以上なら、今のとおり G02038 とする。
  親文字の中のルビ（G02016）と、`[fill]` と `[distribute]` を入れられない規則（[root ADR 0491](0491-fill-distribute-and-distributed-alignment.md)）は、今のとおり当てる。
- 位置引数の数と散文スロットの数がどちらも誤っていれば、G02304 と G02038 を両方出す。
- 空の読み（`[ruby "": 漢字]`）は、今のグループルビの空の読みと同じく組む。
- 反対側の読みは、`other=` に書く。
  `other=` を書いたルビは、`side` の側と反対側の両方に読みを置く。
  `other=` が空なら、G02317（エラー）とする。
- `side` の値は `before` と `after` とする。
  `side=both` は、今の許されない値と同じく G02157 とし、メッセージで `other=` を示す。
- 位置引数を G02157 にする今の条件は外す。
- ルビは、`/` の字でスロットも引数も分けない。
  `/` は、ルビの中でもほかの散文と同じく、ふつうの字になる。

### 熟語ルビ

- 意味論の IR の同じインラインの列の中で、あいだにほかのインラインを挟まずに隣り合う `Ruby` の並びを、隣り合うルビの組とする。
  - 空白の字、改行を空白にした字、索引の印、ラベルなど、字を持たないものも含め、インラインを一つでも挟めば組を切る。
  - コメントは IR に残らないので、組を切らない。
  - 文字スタイルや圏点などの入れ子をまたぐ `Ruby` は、組にしない。
  - 空の読みのルビは、組に入れない。
  - 個別の指定（`side`、`overhang-side`、`size`、`align`）と、`other=` を書いたかどうかが等しい `Ruby` だけを、組にする。
    指定の違う `Ruby` は、そこで組を切る。
- 見出しの題を目次と `[ref-title]` に写すときは、写した題の IR で組を作る。
  写した題から索引の印が除かれるので、本文と写しで組が違いうる。
- `[composition.ruby]` に欄 `adjacent` を足す。
  値は `"jukugo"`（既定）と `"separate"` で、ほかの値は、今の `[composition.ruby]` の欄と同じく G03006 とする。
- `"jukugo"` では、二つ以上の `Ruby` の組を、今のセグメントが二つ以上の `Ruby` と同じく、熟語ルビの規則で組む。
  組の i 番目の `Ruby` が、今の i 番目のセグメントに当たり、組の個別の指定は、組の `Ruby` が共有する指定とする。
  0379 の組み直しの規則も、今のとおり組に当てる。
- `"separate"` では、`Ruby` を一つずつ組む。
- 組にならない `Ruby` は、今のセグメントが一つの `Ruby` と同じく、親文字が一字ならモノルビ、二字以上ならグループルビとして組む。
- HTML と EPUB、プレーンテキスト、タグ付き PDF の `Ruby` の要素（[root ADR 0360](0360-ruby-base-references.md)）は、組を、今のセグメントが二つ以上の `Ruby` と同じ形で書く。

### 部分ルビ

読みを振らない字は、ルビの外に書く（`お[ruby とう: 父]さん`）。
読みの無いセグメントは無くなり、0393 の、読みの無いセグメントの参照を外に置く規則は要らなくなる。
ルビの外の字は、ルビの組に入らないので、熟語ルビの組み直しの対象にならない。
ルビの読みは、今のとおり `overhang-onto` の規則で、外の仮名にかけられる。

### 意味論の IR

```haskell
data InlineF r
  = ...
  | Ruby !SrcSpan !r !RubyAnnotation

data RubyAnnotation = RubyAnnotation
  { raBase :: [InlineNoRuby],
    raReading :: !Text,
    raOtherReading :: !(Maybe Text),
    raOptions :: !RubyOptions
  }
```

- `RubySegment` を消し、`Ruby` は `RubyAnnotation` を一つ持つ。
- `RubyOptions` は今のままとし、`RubySide` から `RubyBoth` を消す。
  両側に置くかは、`raOtherReading` で決まる。
  読みの圏点（`roReadingKenten`、`roOtherKenten`）は、今のとおり読みの字ごとに持つ。
- 隣り合うルビの組は IR に持たず、組版と各出力が、`adjacent` の欄に従って組を作る。
- `golem-doc.cddl` の `ruby` を、次にする。

  ```
  ruby = [4, span, base: inlines-no-ruby, reading: tstr, other-reading: tstr / null, options: ruby-options]
  ```

  ABI のバージョンの 9 はまだどのリリースにも含まれていないので、[root ADR 0052](0052-plugin-abi-version-bump-rule.md) のとおり 9 のままとする。

### Emet とプラグイン

```haskell
pub data Inline = ... | Ruby RubyAnnotation | ...
pub data RubyAnnotation = RubyAnnotation (List Inline) String (Maybe String)
pub ruby :: String -> List Inline -> List Inline
ruby reading base = [Ruby (RubyAnnotation base reading Nothing)]
```

- Emet の関数 `ruby` は、読み、親文字の順に受け取る。
- Emet の関数でルビのコマンドを上書きするときは、位置引数の読みを `String` で、散文スロットの親文字を `Inlines` で受け取る。
  `other` は、既定値を空の文字列とするキーワード引数で受け取り、空の文字列を反対側の読みが無いことと読む。
  読みの圏点は、上書きした関数には渡さない。
- プラグインでルビを上書きするときは、読みを `args` で、親文字を `slots` で受け取る。
- ルビのプラグイン（`plugins/ruby-common` と、それを使う 0130 と 0131 のプラグイン）は、辞書の TSV の形を変えずに、セグメントごとに一つの `Ruby` を作り、隣り合わせて置く。
  読みの無いセグメントは、`Ruby` の外の字にする。
- テストの fixture を作る青空文庫の変換（golem-fixtures の `Aozora.hs`）は、新しい記法を書き出す。

### 索引

```
[index reading=くみはん: 組版]
[index reading=くみはん sub=和文組版 sub-reading=わぶんくみはん: 組版]
[index reading=たいぷせってぃんぐ see=組版: タイプセッティング]
[index reading=わぶんくみはん see=組版 see-sub=和文組版: 和文組版]
```

| 位置 | 役割 | 書けるもの |
| --- | --- | --- |
| キーワード引数 `reading` | 主項目の読み | 語、文字列、式文脈 |
| キーワード引数 `sub`、`sub-reading` | 副項目の語と読み（省ける） | 語、文字列、式文脈 |
| キーワード引数 `see`、`see-sub` | 参照先の主項目と副項目（省ける） | 語、文字列、式文脈 |
| キーワード引数 `range` | 今のまま | 今のまま |
| 散文スロット 1 | 主項目の語 | 地の文 |

- `sub` と `sub-reading` は、両方を書くか、両方を書かない。
  片方だけなら、今の段と読みの誤りと同じく G02042 とする。
- `see-sub` は `see` と一緒に書く。
  `see-sub` だけなら、今の参照先の誤りと同じく G02146 とする。
- 索引は、`/` の字でスロットも引数も分けない。
- 旧記法の原稿が黙って意味を変えないよう、次の二つを足す。
  - 索引の散文スロットの、入れ子のコマンドの外にある地の文に、エスケープしていない `/` があれば、G02315（エラー）とし、その索引を作らない。
  - `reading=`、`sub-reading=`、`see=`、`see-sub=` の値に `/` があれば、G02316（エラー）とする。
  - どちらのメッセージも、新しい書き方と、`golem fmt` で書き換えられることを示す。
  - この二つは、後の ADR で外すまで残す。
    外す時期は、v1.0.0 のリリースより後に決める。

### `golem fmt`

- `golem fmt` は、旧記法のルビと索引を、新しい記法に書き換える。
  `@import` の書き換えと同じく、AST を変える例外とし、前処理の後、ほかの規則の前に行う。
  旧記法を diagnostic で止めるだけでは、利用者がすべての原稿を手で書き直すことになるためである。
- ルビの書き換えは、次のとおりとする。
  - 今の評価の区切りの規則で旧記法を読む。
    今の区切りの規則は、スロットの、入れ子のコマンドの外にある地の文を、エスケープしていない `/` で分ける。
  - セグメントごとに、読みのあるものは一つのルビに、読みの無いものはルビの外の字にし、セグメントの順に、あいだを空けずに並べる。
  - `side=both` のルビは、`side` を書かず、第 3 スロットのセグメントの読みを、同じ位置のルビの `other=` に写す。
  - ほかの個別の指定は、各ルビのキーワード引数に写す。
  - 読みは、語に書ける字だけなら語で、そうでなければ文字列で書き、文字列の中の `"` と `\` をエスケープする。
    読みの `[kenten]` は、そのまま位置引数に写す。
- 索引の書き換えは、二段の語と読みを `sub` と `sub-reading` に、二段の参照先を `see` と `see-sub` に写す。
- 次の旧記法は、書き換えない。
  - スロットか引数の中にコメントのあるもの。
  - `ruby` か `index` の名前を、Emet の関数かプラグインで上書きしているファイルのもの。
  - 字の並びだけで今の評価の誤りと分かるもの（セグメントの数の不一致、読みの中の `[kenten]` のほかのインライン、親文字の中のルビ、`[fill]`、`[distribute]`）。
- 書き換えたルビは、既定の `adjacent = "jukugo"` では、今と同じく熟語ルビの組になる。
  今の記法で別々に書いた隣り合うルビ（`[ruby: 東|とう][ruby: 京|きょう]`）も、書き換えの後は組になるので、出力が変わりうる。
  仕様書の「fmt は出力を変えない」に、この書き換えを例外として書く。

### 文書

- `docs/markup.md` のルビの節（1540 行から）と索引の節（1805 行から）を、この記法に書き直す。
- エスケープの一覧から、ルビの親文字と読みと、索引の語の `/` を外す。
  G02315 がある間の索引の `\/` の扱いを書く。
- 仕様書のルビの配置の節（5258 行から）と、`golem fmt` の節（8519 行から）を直す。
  G02315 がある間は、索引の中の `\/` と `/` で評価が変わるので、`/` はエスケープを外してはいけない字に残る。
- `docs/diagnostics.md` に、G02304、G02315、G02316、G02317 の節を足し、G02038、G02042、G02157 の条件を直し、G02015 の状態を「廃止」にする。
- 利用者向けのマニュアルのルビと索引の節と、Emet とプラグインの節を直す。
- ロードマップの「ルビの区切りの記法」の項目を消す。

### リポジトリの原稿

- `manual/`、`modules/` のテストと fixture、`samples/`、`docs/` の旧記法のルビと索引を、`golem fmt` で書き換える。
- コミット済みの ADR（`docs/adr/`、`docs/*/adr/`）と、記録（`docs/audits/`、`docs/benchmarks/` など）は変えない。
  そこには、旧記法が、書いた時点の記法として残る。

### ステータスの記録

採択したら、次の ADR のステータスを変える。

- [golem-parser ADR 0010](../golem-parser/adr/0010-ruby-slash-escape-and-table-cell-breaks.md) を、`accepted` から次にする。

  ```text
  superseded [{"part":"評価：区切りを読んでからエスケープを戻す","by":["docs/adr/0511-ruby-with-one-reading-and-index-levels-by-name.md"],"kind":"replace"}]
  ```

- [root ADR 0379](0379-extended-ruby-placement.md) を、`accepted` から次にする。
  0379 の「実装すること」のうち、`side=both` と第 3 スロットと例の記法を、「実装しないこと」の自動変換を設けないことを置き換える。

  ```text
  superseded [{"part":"実装すること の side=both と例の記法","by":["docs/adr/0511-ruby-with-one-reading-and-index-levels-by-name.md"],"kind":"replace"},{"part":"実装しないこと","by":["docs/adr/0511-ruby-with-one-reading-and-index-levels-by-name.md"],"kind":"replace"}]
  ```

- [root ADR 0393](0393-references-in-ruby-segments-without-readings.md) を、`accepted` から次にする。
  読みの無いセグメントは無くなるが、ルビの参照の扱い（参照は一つの `Reference` になり、親文字の字は一度ずつ現れる）は、ルビの外の字にも当てはまるので残す。

  ```text
  superseded [{"part":"読みの無いセグメント","by":["docs/adr/0511-ruby-with-one-reading-and-index-levels-by-name.md"],"kind":"replace"}]
  ```

- 次の ADR を、`accepted` から `superseded [<要素>]` にする。
  - [golem-layout ADR 0009](../golem-layout/adr/0009-ruby-placement.md)：`{"part":"モノルビとグループルビの区別","by":["docs/adr/0511-ruby-with-one-reading-and-index-levels-by-name.md"],"kind":"replace"}`
  - [root ADR 0265](0265-index-cross-references-page-ranges-and-section-headings.md)：`{"part":"記法","by":["docs/adr/0511-ruby-with-one-reading-and-index-levels-by-name.md"],"kind":"replace"}`
- 次の ADR のステータスの配列に、今の要素を残したまま、それぞれの要素を足す。
  - [golem-eval ADR 0003](../golem-eval/adr/0003-evaluation-diagnostic-codes.md)：`{"part":"変更 6：読みだけを `/` で区切ったルビも G02015 にする","by":["docs/adr/0511-ruby-with-one-reading-and-index-levels-by-name.md"],"kind":"replace"},{"part":"インラインのコマンド（`Golem.Eval.File`）の G02038 と G02042","by":["docs/adr/0511-ruby-with-one-reading-and-index-levels-by-name.md"],"kind":"supplement"}`
  - [root ADR 0162](0162-calling-emet-functions-from-gm.md)：`{"part":"意味論 IR を表すデータ型","by":["docs/adr/0511-ruby-with-one-reading-and-index-levels-by-name.md"],"kind":"supplement"}`
  - [root ADR 0130](0130-sou-ruby-plugin.md) と [root ADR 0131](0131-first-occurrence-ruby-plugin.md)：`{"part":"実装すること","by":["docs/adr/0511-ruby-with-one-reading-and-index-levels-by-name.md"],"kind":"supplement"}`

## 実装しないこと

- ルビの読みに、地の文と `[kenten]` のほかのインラインを書けるようにすること。
- 入れ子をまたいで隣り合うルビを、熟語ルビの組にすること。
- 個々の隣り合うルビを、組から外す引数を足すこと。
  要れば、別の ADR で足す。
- ルビの配置の規則（中付き、肩付き、熟語ルビの組み直し、はみ出し）を変えること。
- ルビのプラグインの辞書の TSV の形を変えること。
- 糖衣構文と短い名前を足すこと（[root ADR 0508](0508-fixed-command-signatures.md)）。

## 不変条件

- I1: 位置引数がちょうど一つで散文スロットがちょうど一つのルビは、親文字がその散文スロット、読みがその位置引数の `Ruby` を一つ作る。
- I2: 位置引数が 0 か 2 以上のルビは G02304 を一つ出し、散文スロットが 0 か 2 以上のルビは G02038 を一つ出し、どちらかを出したルビは組まない。
- I3: 読みか `other=` に地の文と `[kenten]` のほかのインラインがあれば G02043 を、`other=` が空なら G02317 を一つ出す。
- I4: `adjacent = "jukugo"` のとき、隣り合う k 個（k ≥ 2）のルビの組の PDF、HTML、プレーンテキストの出力は、この ADR の実装の前のコミットで、同じ親文字と読みを k 個のセグメントで書いた一つのルビの出力と等しい。
- I5: `adjacent = "separate"` のとき、隣り合うルビの組の出力は、ルビを一つずつ組んだ出力と等しい。
- I6: 隣り合わないルビ（インラインを挟む、入れ子をまたぐ、個別の指定が違う、空の読み）は、`adjacent` の値によらず、一つずつ組む。
- I7: ルビと索引の評価は、`/` の字で散文スロットも引数も分けない。
- I8: 索引の散文スロットの、入れ子のコマンドの外にある地の文のエスケープしていない `/` ごとに G02315 を、`/` を持つ `reading=`、`sub-reading=`、`see=`、`see-sub=` の値ごとに G02316 を一つ出す。
- I9: `golem fmt` が書き換えた旧記法のルビと索引は、書き換えた後の原稿を評価すると、読みの無いセグメントを除いて、書き換える前の原稿をこの ADR の実装の前の規則で読んだときと同じ親文字、読み、圏点、段、個別の指定を持つ。

| 入力 | 期待 | 不変条件 |
| --- | --- | --- |
| `[ruby さみだれ: 五月雨]` | グループルビ | I1 |
| `[ruby じ: 字]` | モノルビ | I1 |
| `[ruby [kenten: とう]: 東]` | 読みに圏点 | I1 |
| `[ruby とう: 東][ruby きょう: 京]` | 熟語ルビの組 | I1, I4 |
| `adjacent = "separate"` と隣り合う二つのルビ | 一つずつ組む | I5 |
| `[ruby とう: 東] [ruby きょう: 京]`（あいだに空白） | 組にしない | I6 |
| `[bold: [ruby とう: 東]][ruby きょう: 京]` | 組にしない | I6 |
| `[ruby とう size=0.5: 東][ruby きょう: 京]` | 組にしない | I6 |
| `[ruby: 東/京|とう/きょう]` | G02304 が一つ | I2, I7 |
| `[ruby とう きょう: 東京]` | G02304 が一つ | I2 |
| `[ruby とう: 東|京]` | G02038 が一つ | I2 |
| `[ruby: 東|京]` | G02304 と G02038 が一つずつ | I2 |
| `[ruby [bold: とう]: 東]` | G02043 が一つ | I3 |
| `[ruby とうきょう other="": 東京]` | G02317 が一つ | I3 |
| `[ruby えー: a/b]` | 親文字「a/b」のグループルビ | I7 |
| `[index reading=くみはん sub=和文組版 sub-reading=わぶんくみはん: 組版]` | 二段の索引 | I7 |
| `[index reading=くみはん: 組版/和文組版]` | G02315 が一つ | I8 |
| `[index reading=くみはん/わぶん: 組版]` | G02316 が一つ | I8 |
| 旧記法の `[ruby: 東/京|とう/きょう]` を `golem fmt` | `[ruby とう: 東][ruby きょう: 京]` | I9 |
| 旧記法の `[ruby side=both: 東/京|とう/きょう|Tō/kyō]` を `golem fmt` | `[ruby とう other=Tō: 東][ruby きょう other=kyō: 京]` | I9 |
| 旧記法の `[ruby: お/父/さん|/とう/]` を `golem fmt` | `お[ruby とう: 父]さん` | I9 |
| 旧記法の `[ruby: 東/京|とう]` を `golem fmt` | 書き換えない | I9 |
| コメントを含む旧記法のルビを `golem fmt` | 書き換えない | I9 |

## 受けいれ条件

- A1: リポジトリの原稿を `golem fmt` で書き換えた前と後で、golem-driver の PDF と HTML の出力のテストを比べる。
  部分ルビを含む fixture と、今の記法で別々に書いた隣り合うルビを含む fixture のほかは、同じ出力になることを、実装のプルリクエストで確かめる。
  出力の違う fixture は、違いをプルリクエストに一覧にして示す。

## テスト設計

golem-eval のテストに、`root ADR 0511 I1` から `I3`、`I7`、`I8` を名前に入れたテストを足す。
I1 と I2 は、位置引数の数を 0 から 3、散文スロットの数を 0 から 3 にした組をすべて列挙し、`Ruby` の数と diagnostic を確かめる。
I4 は、この ADR の実装の前のコミットで、k 個（2 から 4）のセグメントのルビの PDF、HTML、プレーンテキストの出力を golden として記録し、実装の後の隣り合うルビの組の出力と比べる。
I5 と I6 は、golem-layout と golem-html のテストで確かめる。
I9 は、golem-fmt のテストで、旧記法の入力を書き換え、書き換えた後の原稿を評価した結果と、実装の前の規則で読んだ結果を、golden で比べる。
テストを先に書き、今の実装で落ちることを確かめてから実装する。

## トレードオフ

モノルビは字ごとにルビを書くので、今の記法より長くなる。
入力の手間は、言語に足さず、LSP の補完とコードアクションで減らす（ロードマップの「ルビの入力の補助」）。

隣り合うルビは、既定で熟語ルビにまとまる。
別の語にそれぞれ振ったルビがたまたま隣り合うと、熟語の組になる。
個々に外す手段は、この ADR では足さない。

部分ルビの読みの無い字は、ルビの組の外に出るので、熟語ルビの組み直しで、今と違う組みになりうる。

`golem fmt` には、`@import` に続いて二つめの、AST を変える書き換えが入り、これは出力も変えうる。

## 参考文献

- [golem-parser ADR 0010](../golem-parser/adr/0010-ruby-slash-escape-and-table-cell-breaks.md)
- [golem-layout ADR 0009](../golem-layout/adr/0009-ruby-placement.md)
- [golem-eval ADR 0003](../golem-eval/adr/0003-evaluation-diagnostic-codes.md)
- [root ADR 0052](0052-plugin-abi-version-bump-rule.md)
- [root ADR 0130](0130-sou-ruby-plugin.md)
- [root ADR 0131](0131-first-occurrence-ruby-plugin.md)
- [root ADR 0162](0162-calling-emet-functions-from-gm.md)
- [root ADR 0265](0265-index-cross-references-page-ranges-and-section-headings.md)
- [root ADR 0360](0360-ruby-base-references.md)
- [root ADR 0379](0379-extended-ruby-placement.md)
- [root ADR 0393](0393-references-in-ruby-segments-without-readings.md)
- [root ADR 0451](0451-import-listed-names-without-a-namespace.md)
- [root ADR 0491](0491-fill-distribute-and-distributed-alignment.md)
- [root ADR 0508](0508-fixed-command-signatures.md)
