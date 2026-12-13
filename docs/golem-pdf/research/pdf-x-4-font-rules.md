# PDF/X-4 のフォントの規則（ISO 15930-7 6.5.1 から 6.5.4）

## この文書の範囲

この文書は、ISO 15930-7:2010 の 6.5.1 から 6.5.4 を判定の規則に展開した [../x4-ledger/font-rules.tsv](../x4-ledger/font-rules.tsv) の説明である。
規則は F-01 から F-39 の 39 行で、ファイルで判定する file が 37 行、リーダーの振る舞いを定める external が 2 行である。
監査 [2026-12-08-pdf-x-4-gap-audit-fable.md](2026-12-08-pdf-x-4-gap-audit-fable.md) の 1-2、3-10、4-4、4-13、4-16、5-3 に答える。
既存の台帳の行（PDF-FONT-*、PDF16-FONT-*、PDF16-SFNT-*）と重なる規則は、Source の列にその ID を書いた。
前半に確かめた事実を、後半に推測と判断を置く。

## 確かめた事実

### ISO 15930-7 の本文

本文は `/Users/tett23/Downloads/ISO_15930-7_2010(en).pdf` を PDFKit で `$TMPDIR/iso159307.txt` に抜き出して読んだ。
6.5.2 の見出しは .notdef の使用であり、エンコーディングの規則は 6.5.4 だけにある。
6.5.1 は、使う文字すべてについて、グリフと "related metrics, and font encodings" を含むフォントの埋め込みを求める。
6.5.1 は、描画モード 3 だけで使うフォントを埋め込みから除く。
6.5.2 は、どの内容ストリームのテキスト表示演算子も .notdef を参照してはならないとし、描画モードによる除外を持たない。
6.5.3 は、フォント辞書の幅と埋め込んだプログラムの幅が "shall be consistent" であることを求め、許容差も丸めも書かない。
6.5.3 の第 2 段はリーダーに辞書の幅を優先させる規定で、ファイルの条件ではない。
6.5.4 は、非記号の TrueType に MacRomanEncoding か WinAnsiEncoding を求め、Encoding が辞書なら Differences を禁じる。
6.5.4 は、記号の TrueType に Encoding のキーを禁じ、cmap が "exactly one encoding" を持つことを求める。
6.5.4 の注は、これらが PDF Reference 5.5.5 の推奨を必須にしたものだと述べる。
ISO は記号と非記号の判定のしかたを定義しない。
6.2 は非印刷要素の外観ストリームとその専用のリソースを第 6 条の対象から除き、6.24 は任意内容の中のフォントにも 6.5 を当てる。
第 4 条は、PDF Reference を第 5 版 1.6 に正誤表、Blend Modes Addendum、Adobe Supplement の Section 3 を加えたものと定める。
附属書 B は、適合ファイルが PDF Reference の必須の項目を含むことを求める。

### PDF Reference 1.6 が持ち込む条件

本文は `/private/tmp/golem-pdfx4-normative/pdfreference1.6.txt` で読んだ。
5.8 の表 5.23 は、フォントの種類ごとに FontFile、FontFile2、FontFile3 と Subtype の組を定める（F-03）。
表 5.23 は CIDFontType0C を Type 0 CIDFont の CFF と書く。
5.6.3 の「Glyph Selection in CIDFonts」は、CIDFontType0 の FontFile3 を CIDFontType0C か OpenType とし、CFF が CID 演算子を持たない場合は CID を GID に使うと書く（F-04）。
表 5.24 は、Length1 を Type 1 と TrueType で必須とする（F-05）。
5.8 の 439 ページは、埋め込む TrueType について head、hhea、loca、maxp、cvt、prep、glyf、hmtx、fpgm を "always required" と書く（F-07、F-08）。
5.8 の 440 ページは、TrueType を基にした OpenType にも同じ 8 個の表を求める。
5.6.3 は、埋め込んだ TrueType を使う CIDFontType2 に CIDToGIDMap を求め、どの CIDFont にも CID 0 のグリフを求める（F-23、F-24）。
5.5.3 は、部分集合のタグを大文字 6 字と定め、同じファイルの別の部分集合に別のタグを求める（F-22）。
表 5.8 の注は、標準 14 フォントでは FirstChar、LastChar、Widths、FontDescriptor の四つがそろうか、すべて無いかを求める（F-16）。
表 5.20 は、Symbolic と Nonsymbolic の両方を立てることも、両方を下ろすことも禁じる（F-21）。
5.8 の注は、vhea と vmtx を PDF の処理系が使わないと書く（F-32）。

### 他の検証器の扱い

veraPDF の検証プロファイルの clone（`~/repositories/src/github.com/veraPDF/veraPDF-validation-profiles`、コミット fc5a92f2f）を読んだ。
PDF/A-1b の 6.3.6 と PDF/A-2b の 6.2.11.5 の規則は、どちらも幅の差の絶対値が 1 以下なら合格とする。
同じ規則は、描画モード 3 のグリフと、どちらかの幅が取れないグリフを除く。
PDF/A-2b の 6.2.11.4.1 は、描画モード 3 のグリフを除いてグリフの存在を求める。
PDF/A-1b の 6.3.7 は、記号の TrueType の cmap の数を 1 に限る。
PDF/A-2b の 6.2.11.6 は、記号の TrueType に cmap が 1 個か (3,0) があることを求め、PDF/A-1b より緩い。
プロファイルの全体を `rg -i "fpgm|'cvt|prep"` で探しても、該当する規則は無かった。
手元に PDF/X-4 の検証器は無い。

描画系の扱いも見た。
FreeType（コミット c4a3c188e）の `src/truetype/ttpload.c` は、cvt が無いと大きさ 0 として扱い、誤りにしない。
pdf.js（コミット 3b2422eb3）の `src/core/fonts.js` は、CFF を持つフォントから fpgm、prep、cvt を消して読む。

### Golem の出力

出力は、`/private/tmp/claude-501/s/414393320872/scratchpad/golem-path` が指す golem で `$TMPDIR` に作った。
原稿は和文に NotoSerifJP-Regular.otf、欧文に Georgia.ttf か SourceSerif4-Regular.otf を使い、`[color] intent` に Generic CMYK Profile を置いた。
検査のスクリプトは `$TMPDIR/x4scripts/` にあり、CFF の読み取りには手元のキャッシュの fontTools を使った。

FontFile2 のストリーム辞書に Length1 が無い（F-05）。
根拠は `insp.py x4-georgia.pdf` の出力 `FONTFILE obj 13 dict << /Filter /FlateDecode /Length 10298 >>` である。
元のフォントが cvt、prep、fpgm を持つとき、部分集合はそれらを残す（x4-georgia.pdf の `required missing []`）。
元のフォントが持たないとき、出力にも無い（tempest.pdf の SourceSerifVariable-Roman で `required missing ['cvt ', 'prep', 'fpgm']`）。
フォントにグリフの無い文字があると、`golem build` は warning G08100 を出し、CID 0 を `<0000> Tj` で描いた PDF を書く（F-25）。
同じ原稿で `golem preflight` は 6.5.2 の違反として error G09014 を出す。
TrueType の W と hmtx の差は 22 グリフすべてで 0 より大きく、最大は 0.484375/1000 em だった（F-27）。
CFF の W と charstring の幅の差は、CID キーの NotoSerifJP と名前キーの SourceSerif4 の両方で 0 だった（F-28）。
名前キーの SourceSerif4 は、ROS の無い CFF のまま FontFile3/CIDFontType0C に入る（F-04）。
表示した CID はすべて W に幅を持ち、グリフも部分集合にあった（F-11、F-12）。
Golem は単純フォント、Type 1、Type 3 を書かないので、F-09、F-13 から F-16、F-20、F-29、F-30、F-33、F-36 から F-39 は Golem 自身のフォントには当たらない。

## 推測と判断

### 幅の許容差（6.5.3）

候補は三つある。
読み方 A は、単位を換算した後の完全な一致を求める。
読み方 B は、辞書に書いた数の桁で丸めた差、つまり整数なら 0.5 以下を許す。
読み方 C は、固定の幅 ε を許す。
A では、upem が 1000 でない TrueType を整数の W で書くファイルのほとんどが違反になり、Golem の出力も 22 件すべてが違反になる。
B は、書いた数の桁から許容差が決まるので理屈は通るが、切り捨てで書く生成系の 0.5 から 1 の差を違反にする。
B は、実数で書いた幅や Type 3 の FontMatrix の換算で、桁をどう数えるかを別に決める必要がある。
推奨は C で、ε を 1/1000 em、境界を含み、有理数で計算する形である（F-31）。
理由の一つ目は、veraPDF の PDF/A の同じ文言の規則が同じ値を使い、結果を突き合わせられることである。
理由の二つ目は、1/1000 em の差は描画の差として読めず、1000 と 500 のような本当の食い違いは確実に捕まえることである。
理由の三つ目は、ISO が許容差を書かない以上、検証器の結果が読み方で変わらないよう、値を一つに固定する必要があることである（監査 5-3）。
Golem の writer は四捨五入で W を書くので、B と C の両方を満たし、変える必要は無い。
比べる出現は、描画モード 3 を除いた表示演算子のグリフとするのがよい。
6.5.3 の「描画に使う」という語と、veraPDF の除外の両方に合うからである。

### TrueType の必須テーブル（PDF-FONT-13、監査 3-10、4-13）

PDF Reference 1.6 の字義では、cvt、prep、fpgm の無い TrueType の埋め込みは違反である。
この字義は、ヒントを持たないフォントを埋め込めないという結果を生み、作れるファイルの範囲から見て不自然である。
ISO 32000-1 がこの文を「元のフォントにあれば」と弱めたと記憶しているが、手元に原典が無く、確かめていない。
仮に弱めていても、ISO 15930-7 が引くのは PDF Reference 1.6 と正誤表であり、正誤表が 5.8 を変えたかも確かめていない。
veraPDF のプロファイルはこの表を検査せず、FreeType と pdf.js は無くても読む。
提案は二つある。
台帳では F-08 を読み方の割れる必須条件として残し、読み方を ADR で決めるまで、無い場合を「違反」ではなく「判定不能」として報告するのがよい。
Golem の writer では、元のフォントに無い cvt、prep、fpgm を空の表として足すのが最も安い対処である。
空の cvt と fpgm と prep は TrueType の命令として何もしないので、描画は変わらないと考える。
ただし空の表が字義を満たすかは、表の存在だけを見る読み方に頼るので、ADR の判断に含める。

### そのほかの読み方の割れ

名前キーの CFF を CIDFontType0C に入れる形は、表 5.23 の字義では違反、5.6.3 の記述では適合である（F-04）。
5.6.3 が CIDFontType0 の FontFile3 の場合として名前キーの CFF を明示するので、適合と読むのが自然だと考える。
Golem の writer を変えずに済むのもこの読み方である。
描画モード 3 と他のモードの両方で使うフォントで、モード 3 だけで使うグリフの存在を 6.5.1 が求めるかは、字義では求める。
veraPDF の PDF/A-2b はモード 3 のグリフを除くので、どちらを採るかを ADR で決める必要がある。
6.5.4 の記号と非記号は、記述子の Flags の bit 3 と bit 6 で判定するのがよい（F-21、F-36、F-38）。
PDF Reference 5.5.5 の推奨が Symbolic の旗で書かれているからである。
cmap の「エンコーディングの数」は、エンコーディングの記録の数（numTables）と読むのがよい（F-39）。
6.5.3 が Type 3 に及ぶかは、CharProcs を「埋め込んだプログラム」と読むかで割れる（F-30）。
6.5.3 は縦の寸法に触れず、PDF Reference が vmtx を使わないとするので、W2 と vmtx は比べないのがよい（F-32）。

### Golem の writer への提案

FontFile2 に Length1（フィルターを解く前のプログラムの長さ）を書く（F-05）。
PDF/X-4 の出力では、グリフの無い文字の warning G08100 を error にするか、CID 0 を描かない（F-25）。
今は preflight でしか止まらないので、`golem build` だけでは 6.5.2 の違反の PDF が残る。
部分集合のタグを、グリフの集合に加えてフォントの名前からも作る（F-22）。
今のタグはグリフ番号の集合だけで決まるので、別のフォントで同じ集合を使うと同じタグになりうる。
cvt、prep、fpgm の扱いは、前の節の ADR の判断を待つ。

## 未確認

ISO 32000-1 と PDF Reference 1.6 の正誤表が 5.8 の表の一覧を変えたかは、原典が手元に無く確かめていない。
veraPDF が幅を 1000 分の 1 em に換算してから比べるかは、実装（veraPDF-library）が手元に無く確かめていない。
F-22 のタグの重なりは、コードから起こりうると読んだだけで、出力で再現していない。
F-06 の CFF のフォント数は数えていない。
取り込んだ PDF 図版が運ぶフォントに F-09 から F-39 が当たるかは、fixture を作っていない（監査 4-3、4-15）。
この文書は close-reading スキルによる精読をまだ受けていない。
