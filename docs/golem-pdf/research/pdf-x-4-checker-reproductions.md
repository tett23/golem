# PDF/X-4 検査器の指摘の再現（2026-12-08）

この文書は、Fable の監査 [2026-12-08-pdf-x-4-gap-audit-fable.md](2026-12-08-pdf-x-4-gap-audit-fable.md) の 4-1、4-2、4-3、4-9 から 4-14 と、sRGB の ICC の版の問題を、最小の PDF と実際の検査器で確かめた記録である。
読み手は、[golem-pdf ADR 0017](../adr/0017-determine-complete-pdf-x-4-file-conformance.md) の草案で検査器の直し方を決める人である。
各項目には、入力、コマンド、検査器が出した行、判定、正しい振る舞いが従う条項を書く。
判定は、監査の述べた振る舞いが出たら「再現した」、出なかったら「再現しない」、確かめられなかったら「未確認」とする。

## 試した版と道具

作業ツリーは `.worktrees/proposal-pdf-x4-complete` で、HEAD は `d50e9fc5409158c03250b9a06031e4787ef2414d`（origin/main）である。
メインのチェックアウトから `dist-newstyle/src` と `cabal.project.local` を写し、作業ツリーで `cabal build exe:golem golem-pdf` を通した。
検査器の入り口は `Golem.Pdf.X4.verifyPdf` で、任意の PDF を読む CLI は無い。
そこで、`$TMPDIR/x4repro/Run.hs` に次の小さなプログラムを書き、作業ツリーで `cabal exec -- ghc -O0 -hide-all-packages -package base -package golem-pdf-0.1.0 -package text -package bytestring -o run Run.hs` でリンクした。

```haskell
{-# LANGUAGE OverloadedStrings #-}
import qualified Data.ByteString as BS
import qualified Data.Text as T
import qualified Data.Text.IO as TIO
import Golem.Pdf.X4
import System.Environment (getArgs)
import Control.Monad (forM_)

main :: IO ()
main = do
  paths <- getArgs
  forM_ paths $ \path -> do
    ps <- verifyPdf <$> BS.readFile path
    putStrLn ("== " <> path <> " (" <> show (length ps) <> ")")
    forM_ ps $ \p ->
      TIO.putStrLn $ T.intercalate "\t"
        [ x4Clause p, x4Rule p, if x4Unchecked p then T.pack "unchecked" else T.pack "violation"
        , T.pack (maybe "-" (\n -> "obj " <> show n) (x4Object p)), T.pack (maybe "-" (\n -> "page " <> show n) (x4Page p))
        , x4Requirement p, x4Detail p ]
```

出力の一行は、条項、規則名、違反か未検査か、オブジェクト番号、ページ、対象、理由をタブで区切ったものである。
`== ファイル名 (件数)` の行の件数が 0 なら、検査器は何も出していない。
コマンドはどの項目も `./run pdf/<名前>.pdf` である。

fixture の PDF は、`$TMPDIR/x4repro/gen.py` という使い捨てのスクリプトで手で組み立てた。
このスクリプトはコミットしない。
すべての fixture は、同じ土台から一か所だけを変えて作った。
土台は PDF 1.6 の一ページで、MediaBox `[0 0 200 200]`、TrimBox `[10 10 190 190]`、BleedBox `[5 5 195 195]` を持つ。
出力インテントは `/S /GTS_PDFX /OutputConditionIdentifier (JC200103) /Info (Japan Color 2001 Coated)` で、出力プロファイルは 132 バイトの ICC ヘッダーとタグ数 0 だけのもの（版 4.2、`prtr`、`CMYK`、PCS `Lab `）である。
XMP は Golem の `xmpPacket` と同じ項目を持ち、`rdf:about=""` の `rdf:Description` 一つに入れた。
トレーラーには `ID` を置き、内容は `0 0 0 1 k 10 10 50 50 re f` である。
土台 `00-baseline.pdf` に検査器は何も出さなかった（`== pdf/00-baseline.pdf (0)`）。
以下の各項目では、土台から変えたところだけを書く。

## 規格より厳しい判定（誤検出）

### 4-9 rdf:about が URI の XMP

入力 `4-9a-about-uuid.pdf` は、土台の XMP の `rdf:about=""` を `rdf:about="uuid:00000000-0000-0000-0000-000000000001"` に変えたものである。
検査器の出力は次の一行である。

```text
6.10.6	xmp-rdf	violation	obj 6	-	XMP	文書を表す rdf:Description がありません
```

判定は再現した。
XMP Specification（2005 年 6 月版）の rdf:about の節は、値は空がふつうだが URI でもよいと書く（取得した原典のテキスト `xmp-jun2005.txt` の 785〜788 行）。
同じ節は、一つの rdf:RDF の中の rdf:Description がみな同じ rdf:about を持つことを求める。
したがって正しい振る舞いは、ISO 15930-7 の 6.10.6 と XMP Specification に従い、rdf:about の値をそろえた Description を文書の記述として読むことである。
今の検査器は空でない rdf:about の Description を捨てるので、文書の記述が無いと判定する（`Golem/Pdf/X4/Metadata.hs` の 87〜90 行）。

### 4-10 ICCBased の Lab のデータ色空間

入力は、ページの色空間に `[/ICCBased n 0 R]` を置き、`/CS0 cs 50 0 0 sc` で塗る PDF である。
ICC のヘッダーはデータ色空間を `Lab ` とし、`N` は 3 とした。
装置クラスを変えて三つ作り、対照としてデータ色空間だけを `RGB ` に変えたものも作った。

| fixture | 装置クラス | データ色空間 | 件数 |
| --- | --- | --- | --- |
| `4-10b-iccbased-lab-scnr.pdf` | `scnr` | `Lab ` | 1 |
| `4-10c-iccbased-lab-spac.pdf` | `spac` | `Lab ` | 1 |
| `4-10-iccbased-lab.pdf` | `abst` | `Lab ` | 1 |
| `4-10d-control-iccbased-rgb-spac.pdf` | `spac` | `RGB ` | 0 |

Lab の三つの fixture には、どれも次の一行が出た。

```text
6.4.3.3	print-icc-profile	violation	obj 7	page 1	印刷用の ICC プロファイル	ICC プロファイルのヘッダー又はタグ表が不正です
```

判定は再現した。
データ色空間を RGB に変えるだけで行が消えるので、理由はデータ色空間である。
PDF Reference 1.6 の表 4.18 は、ICCBased のプロファイルのデータ色空間として `GRAY`、`RGB `、`CMYK`、`Lab ` を認め、装置クラスとして `scnr`、`mntr`、`prtr`、`spac` を認める（`pdfreference1.6.txt` の 10733〜10744 行）。
正しい振る舞いは、ISO 15930-7 の 6.4.3.3 と PDF Reference の 4.5.4 に従い、`scnr` と `spac` の Lab のプロファイルを受け入れることである。
理由の文が「ヘッダー又はタグ表が不正」の一つに束ねられていることも、出力のとおり確かめた。

この試験で、監査に無い逆向きの抜けも見つかった。
装置クラスが `abst` で、データ色空間が `RGB ` の `4-10e-iccbased-rgb-abst.pdf` には、検査器は何も出さなかった（`(0)`）。
`abst` は表 4.18 に無いので、これは見逃しである。
検査器は描画に使う ICC の装置クラスを調べていない（`Golem/Pdf/X4/Color.hs` の 140 行は出力プロファイルのときだけ `prtr` を求める）。
`4-10-iccbased-lab.pdf` の `abst` の Lab は、正しい検査器でも違反になる fixture で、Lab の誤検出の根拠には使わない。

### 4-11 ソフトマスクの DeviceGray

入力 `4-11-smask-gray-rgb-intent.pdf` は、出力インテントを RGB（`prtr`、`RGB `、`/Info (RGB printer)`）に変え、画像を一つ描く PDF である。
画像は 1×1 の `[/ICCBased]` の RGB で、`/SMask` に 1×1 の `/ColorSpace /DeviceGray` の画像を持つ。
内容は `q 50 0 0 50 20 20 cm /Im0 Do Q` で、ページに DefaultGray は無い。
検査器の出力は次の一行で、obj 8 はソフトマスクの画像である。

```text
6.4.3.2	device-colour-space	violation	obj 8	page 1	デバイス色空間	DeviceGray は出力インテントの色空間と一致しません
```

対照の `4-11c-control-no-smask-rgb-intent.pdf` は、同じ RGB の出力インテントで `1 0 0 rg` の矩形を塗るだけのもので、何も出なかった（`(0)`）。
判定は再現した。
PDF Reference 1.6 の 7.5.4 は、ソフトマスクの画像の ColorSpace を DeviceGray に限る（`pdfreference1.6.txt` の 23946 行、「Required; must be DeviceGray.」）。
マスクの値は色ではないので、正しい振る舞いは、ISO 15930-7 の 6.4.3.2 をソフトマスクの画像に当てないことである。
今のままでは、RGB の出力条件で DefaultGray を持たない PDF は、ソフトマスク付きの画像があるだけで違反になる。

### 4-12 Movie 注釈、日付の構成要素、読めない XML

#### Movie 注釈の A

入力 `4-12a-movie-activation.pdf` は、土台のページに次の注釈を足したものである。
`<< /Type /Annot /Subtype /Movie /Rect [0 0 4 4] /Movie << /F (m.mov) >> /A << /ShowControls true >> /F 4 >>`
矩形は BleedBox の外に置いたので、6.17 には当たらない。
検査器の出力は次の一行である。

```text
6.18	action	violation	obj 7	page 1	アクション	A にアクションが指定されています
```

対照の `4-12a2-movie-without-A.pdf` は同じ注釈から `/A` だけを除いたもので、何も出なかった（`(0)`）。
判定は再現した。
PDF Reference 1.6 の表 8.33 は、Movie 注釈の A を真偽値か Movie の起動辞書と定める（`pdfreference1.6.txt` の 27372〜27376 行）。
起動辞書はアクション辞書ではないので、正しい振る舞いは、ISO 15930-7 の 6.18 のアクションの禁止をこの A に当てないことである。
なお、PDF/X-4 の文書に Movie 注釈を置いてよいかは、この試験では確かめていない。

#### 日付の構成要素の個数

入力 `4-12b-date-components.pdf` は、文書情報辞書 `<< /CreationDate (D:20261208000000Z) >>` を足し、XMP の `xmp:CreateDate` を `2026-12-08T00:00Z` にしたものである。
二つは同じ時刻を指し、秒の有無だけが違う。
検査器の出力は次の一行である。

```text
6.10.2	info-xmp-match	violation	obj 6	-	CreationDate	文書情報辞書と XMP の値が一致しません
```

対照の `4-12b2-date-same-components.pdf` は、XMP を `2026-12-08T00:00:00Z` にしたもので、何も出なかった（`(0)`）。
判定は再現した。
検査器は構成要素の個数まで比べている（`Golem/Pdf/X4/Metadata.hs` の 199 行のコメント「The component count is part of equivalence」）。
ISO 15930-7 の 6.10.2 は同等の値を求めるだけで、精度の違う同じ時刻を同等と見るかを、この試験では決められない。
したがって、この行が誤検出かどうかは 6.10.2 の読み方を決めてから判断する。

#### 読めない XML

入力 `4-12c-xmp-doctype.pdf` は、XMP の xpacket の処理命令の直後に `<!DOCTYPE x:xmpmeta>` の一行を足したものである。
この行は XML 1.0 の整形式の文書型宣言である。
検査器の出力は次の一行である。

```text
6.10.6	xmp-xml	violation	obj 6	-	XMP	要素の名前が不正です
```

判定は再現した。
検査器の XML の読み手は文書型宣言を扱わず、読めないことを未検査でなく違反として出す（`Golem/Pdf/X4/Metadata.hs` の 30 行）。
XMP Specification（2005 年 6 月版）の「Validation」の節は DTD での検証を勧めないが、文書型宣言を禁じる文はこの試験の範囲では見つけていない（`xmp-jun2005.txt` の 1106〜1114 行）。
正しい振る舞いは、ISO 15930-7 の 6.10.6 の整形式の条件を満たす XMP を、読み手が扱えないときに未検査として出すことである。

## 検査も未検査の報告も出ない（見逃し）

### 4-1 条項ごとの見逃し

次の表の fixture は、どれも土台から一か所を変えて、各条項に反するようにしたものである。
表の「件数」は検査器が出した行の数である。

| fixture | 変えたところ | 反する規則 | 件数 |
| --- | --- | --- | --- |
| `4-1-6.21-printarea-trimbox.pdf` | カタログに `/ViewerPreferences << /PrintArea /TrimBox /ViewArea /ArtBox >>` | 6.21（X4-VIEW-01、X4-VIEW-03） | 0 |
| `4-1-6.24-oc-config-without-name.pdf` | カタログに `/OCProperties << /OCGs [g] /D << /Order [] >> >>`、D に Name が無い | 6.24（PDF16-OCG-06） | 0 |
| `4-1-6.25-q-depth-29.pdf` | 内容の `q` を 29 段に入れ子にする | 6.25（q の深さ 28 まで） | 0 |
| `4-1-6.25-name-200-bytes.pdf` | ExtGState の名前を `G` の 200 バイトにして `gs` で使う | 6.25（名前は 127 バイトまで） | 0 |
| `4-1-6.27-raw-codestream-jpx.pdf` | `/Filter /JPXDecode` の画像の中身を JP2 の箱でない生のバイト `FF4F FF51 ...` にする | 6.27（X4-JPX-01） | 0 |
| `4-1-6.16-alternates-different-master.pdf` | CMYK の画像に、別の色の画像を `/Alternates [<< /Image a /DefaultForPrinting true >>]` で付ける | 6.16（X4-ALTERNATES-01） | 0 |
| `4-1-6.1.2-preseparated-pages.pdf` | 二ページにし、各ページに `/SeparationInfo << /Pages [p1 p2] /DeviceColorant /Cyan >>`（二ページ目は Magenta）を置く | 6.1.2（PDF16-SEP-01） | 0 |
| `4-1-6.9-trapnet-trapped-false-fontfauxing.pdf` | ページに `/Subtype /TrapNet` の注釈を置き、`/FontFauxing` に一つのフォント辞書を入れる。XMP の Trapped は False のまま | 6.9（X4-TRAPPED-02、X4-TRAPPED-03） | 0 |

この八つの fixture には、検査器は一行も出さなかった。
判定は、8 件とも再現した。
6.16 の X4-ALTERNATES-01 は台帳で external（ファイルの外の情報が要る規則）なので、正しい振る舞いは違反ではなく未検査の報告である。
ほかの七つは台帳で file の規則なので、正しい振る舞いはファイルだけで違反を出すことである。
6.1.2 の fixture の対応の記録はファイルに無いので、PDF16-SEP-06 に従って未検査を出す読み方もありうる。

フォントの 6.5.3 と 6.5.4 は、埋め込みの TrueType を実際に持つ fixture で確かめた。
フォントプログラムは `/System/Library/Fonts/Supplemental/Arial.ttf`（773236 バイト）を `FontFile2` にそのまま入れ、単純フォント `/Subtype /TrueType` の `A` 一字を描いた。
Arial の `A` の送り幅は 1366/2048 em で、千分率では 667 である。

| fixture | Flags | Encoding | Widths | 反する規則 | 件数 |
| --- | --- | --- | --- | --- | --- |
| `4-1-6.5.3-width-mismatch.pdf` | 32（非シンボリック） | `/WinAnsiEncoding` | `[1000]` | 6.5.3（PDF16-FONT-15） | 1 |
| `4-1-6.5.3c-control-width-667.pdf` | 32 | `/WinAnsiEncoding` | `[667]` | なし（対照） | 1 |
| `4-1-6.5.4-nonsymbolic-tt-standardencoding.pdf` | 32 | `/StandardEncoding` | `[667]` | 6.5.4（PDF16-FONT-16） | 1 |
| `4-1-6.5.4-symbolic-tt-winansi.pdf` | 4（シンボリック） | `/WinAnsiEncoding` | `[667]` | 6.5.4（PDF16-FONT-19） | 1 |

四つの fixture には、どれも同じ次の一行だけが出た。

```text
6.5.2	glyph-resolution	unchecked	obj 9	page 1	欠落グリフ	単純フォントのグリフ名を検査できません
```

この行は対照にも出るので、6.5.3 と 6.5.4 に関わる行ではない。
判定は、6.5.3 と 6.5.4 とも再現した。
正しい振る舞いは、6.5.3 では PDF の幅とフォントプログラムの幅を比べること、6.5.4 では PDF Reference 5.5.5 の TrueType のエンコーディングの制約を当てることである。
6.5.3 の許容差は台帳に無いので（監査の 1-2）、1000 と 667 のような大きな違いでも今は判定の式が無い。

### 4-2 同じ色材名の Separation

入力 `4-2-separation-same-name-different-tint.pdf` は、ページの色空間に同じ色材名 `/Spot` の Separation を二つ置き、両方で塗ったものである。
代替色空間はどちらも DeviceCMYK で、tintTransform は C1 が `[0 0 0 1]` と `[1 0 0 0]` の type 2 関数である。
内容は `/S1 cs 1 sc 10 10 50 50 re f /S2 cs 1 sc 80 80 50 50 re f` である。
検査器は何も出さなかった（`(0)`）。
判定は再現した。
正しい振る舞いは、ISO 15930-7 の 6.4.3.4（X4-SPOT-03）に従い、同名の Separation の tintTransform が等価でないことを違反として出すことである。

### 4-3 Type 3 の CharProcs

入力 `4-3-type3-rgb-charproc.pdf` は、Type 3 のフォントで `A` を一字描く PDF である。
グリフ `a` の CharProcs は `1000 0 d0 1 0 0 rg 0 0 1000 1000 re f` で、CMYK の出力インテントの下で DeviceRGB を塗る。
ページの内容は `0 0 0 1 k BT /F0 12 Tf 20 20 Td (A) Tj ET` である。
検査器は何も出さなかった（`(0)`）。
対照の `4-3c-control-rgb-in-page.pdf` は、同じ `1 0 0 rg` をページの内容で直に塗るもので、次の一行が出た。

```text
6.4.3.2	device-colour-space	violation	obj 7	page 1	デバイス色空間	DeviceRGB は出力インテントの色空間と一致しません
```

判定は再現した。
`d0` のグリフは色を自分で決めるので、正しい振る舞いは、ISO 15930-7 の 6.4.3.2 に従い、CharProcs の中の DeviceRGB も違反として出すことである。

## sRGB の ICC の版

Golem の `Golem.Pdf.Srgb.srgbProfile` は 628 バイトで、ヘッダーの版のバイトは `04300000`（4.3）、装置クラスは `mntr` である。
この値は、`srgbProfile` をファイルに書き出す小さなプログラムで確かめた。

入力 `srgb-v43-iccbased.pdf` は、土台のページで `srgbProfile` のバイトそのままを `[/ICCBased n 0 R]` にして塗ったものである。
対照の `srgb-patched-v42-iccbased.pdf` は、同じバイトの 9 バイト目だけを `0x20` に変えて版を 4.2 にしたものである。
前者には次の一行が出て、後者には何も出なかった（`(0)`）。

```text
6.4.3.3	print-icc-profile	violation	obj 7	page 1	印刷用の ICC プロファイル	ICC プロファイルのヘッダー又はタグ表が不正です
```

出力インテントでも同じで、版 4.3 の `icc-v43-output-intent.pdf` には次の一行が出て、版 4.2 の `icc-v42-output-intent.pdf` には何も出なかった。

```text
6.4.2.1	output-profile-icc	violation	obj 4	-	出力インテントの ICC プロファイル	ICC プロファイルのヘッダー又はタグ表が不正です
```

判定は再現した。
検査器は版 4 では副版を `0x20` 以下に限る（`Golem/Pdf/X4/Color.hs` の 136〜139 行）。
ISO 15930-7 は ICC の参照を 4.2 までとするので、検査器が版 4.3 を受け入れないこと自体は規格に沿う。
問題は Golem の出力の側で、正しい振る舞いは、6.4.3.3 に従って版 4.2 までのプロファイルを埋め込むことである。

## Golem の出力の確かめ（4-13、4-14、sRGB）

実際の Golem の PDF は、`scripts/ci/conformance-pdfs.sh` の写しで作った。
写しは `$TMPDIR` で `mktemp -d` が拒まれたので、`HERE` を作業ツリーの `scripts/ci` に、`WORK` を `$TMPDIR/x4repro/work` に固定し、`trap` を外したものである。
コマンドは作業ツリーで `GOLEM=$(cabal list-bin exe:golem) sh $TMPDIR/x4repro/conformance-pdfs.sh $TMPDIR/x4repro/golem` である。
このスクリプトは CI の fixture と同じく、出力インテントに `scripts/ci/testdata/conformance/golem-test-cmyk.icc` を使い、PDF/A-2a と PDF/UA-1 も宣言する。
できた六本（`kanikosen`、`tempest`、`figures`、`conformance-horizontal`、`conformance-vertical`、`languages`）を、`./run golem/*.pdf` と、ストリームを展開して表を数える使い捨てのスクリプトで調べた。

### 4-13 埋め込んだ TrueType のテーブル

`tempest.pdf` の `FontFile2`（obj 182、`HCITJL+SourceSerifVariable-Roman`）を展開した sfnt のテーブルは次のとおりである。

```text
font HCITJL+SourceSerifVariable-Roman FontFile2 obj 182 sfnt 00010000 ['BASE', 'GDEF', 'GPOS', 'GSUB', 'OS/2', 'STAT', 'cmap', 'glyf', 'head', 'hhea', 'hmtx', 'loca', 'maxp', 'name', 'post']
```

`cvt `、`prep`、`fpgm` は無い。
ほかの五本のフォントは、どれも `FontFile3` の `CIDFontType0C` で、TrueType ではない。
検査器は `tempest.pdf` にこの件の行を出さなかった（出た行は 4-14 の一行だけである）。
判定は再現した。
PDF Reference 1.6 の 5.8 は、TrueType のフォントプログラムに `head`、`hhea`、`loca`、`maxp`、`cvt `、`prep`、`glyf`、`hmtx`、`fpgm` を常に求める（`pdfreference1.6.txt` の 20292〜20294 行）。
ISO 15930-7 の 6.5.1 はこの埋め込みの規則に従うことを求めるので、字義どおりならこれは違反である。
なお、元のフォント `modules/golem-font/test/fonts/SourceSerifVariable-Roman.ttf` もこの三つのテーブルを持たないことを、テーブルの一覧で確かめた。
Golem が落としたのではなく、元に無いものである。

### 4-14 出力インテントの Info、RegistryName、OutputCondition

六本とも、カタログの OutputIntents は次の形だった（`tempest.pdf` の例）。

```text
/OutputIntents [<< /DestOutputProfile 184 0 R /OutputConditionIdentifier (golem-test-cmyk) /S /GTS_PDFX /Type /OutputIntent >> << /DestOutputProfile 184 0 R /OutputConditionIdentifier (golem-test-cmyk) /S /GTS_PDFA1 /Type /OutputIntent >>]
```

`Info`、`RegistryName`、`OutputCondition` はどれも無い。
検査器は六本ともに次の一行を出した。

```text
6.4.2.1	output-condition-info	violation	obj 1	-	出力インテントの Info	登録先を指定しない印刷条件には Info のテキスト文字列が必要です
```

判定は再現した。
この件は検査器が正しく検出しており、直すのは Golem の書き手（`Golem/Pdf/Writer.hs` の 753〜759 行）である。
正しい振る舞いは、ISO 15930-7 の 6.4.2.1 に従い、登録先の無い印刷条件には Info を書くことである。
出力プロファイル `golem-test-cmyk.icc` の版のバイトは `0210`（2.1）で、検査器はこれを受け入れた。

### sRGB を埋め込んだ Golem の PDF

`figures.pdf` には、`/N 3 /Filter /FlateDecode` の ICC が obj 46 にある。
これを展開したバイトは `srgbProfile` とバイトごとに一致した。
検査器は `figures.pdf` に次の 9 行を出した。

```text
6.4.2.1	output-condition-info	violation	obj 1	-	出力インテントの Info	登録先を指定しない印刷条件には Info のテキスト文字列が必要です
6.4.3.3	print-icc-profile	violation	obj 46	page 1	印刷用の ICC プロファイル	ICC プロファイルのヘッダー又はタグ表が不正です
6.4.3.3	print-icc-profile	violation	obj 46	page 2	印刷用の ICC プロファイル	ICC プロファイルのヘッダー又はタグ表が不正です
6.4.3.3	print-icc-profile	violation	obj 46	page 4	印刷用の ICC プロファイル	ICC プロファイルのヘッダー又はタグ表が不正です
6.4.3.3	print-icc-profile	violation	obj 37	page 5	印刷用の ICC プロファイル	ICC プロファイルのヘッダー又はタグ表が不正です
6.4.3.3	print-icc-profile	violation	obj 46	page 6	印刷用の ICC プロファイル	ICC プロファイルのヘッダー又はタグ表が不正です
6.4.3.3	print-icc-profile	violation	obj 46	page 7	印刷用の ICC プロファイル	ICC プロファイルのヘッダー又はタグ表が不正です
6.4.3.3	print-icc-profile	violation	obj 46	page 8	印刷用の ICC プロファイル	ICC プロファイルのヘッダー又はタグ表が不正です
6.4.3.3	print-icc-profile	violation	obj 46	page 9	印刷用の ICC プロファイル	ICC プロファイルのヘッダー又はタグ表が不正です
```

obj 37 は 364 バイトの版 4.3 の `mntr`、`GRAY` のプロファイルである。
これは fixture の画像 `examples/driver/figures/images/gray-icc.png` の iCCP チャンクの `Gray 2.2`（364 バイト、版 `04300000`）で、Golem のものではない。
判定は再現した。
Golem 自身の sRGB の版 4.3 が、Golem の検査器に 6.4.3.3 の違反とされる。
加えて、利用者の画像が持ち込む版 4.3 の ICC も、そのまま違反になる。

## まとめ

| 項目 | 判定 | 正しい振る舞いの根拠 |
| --- | --- | --- |
| 4-9 rdf:about の URI | 再現した | ISO 6.10.6、XMP 2005 の rdf:about の節 |
| 4-10 ICCBased の Lab | 再現した | ISO 6.4.3.3、PDF Reference 1.6 の表 4.18 |
| 4-10 の追加：`abst` の ICC | 見逃しを見つけた | PDF Reference 1.6 の表 4.18 |
| 4-11 ソフトマスクの DeviceGray | 再現した | ISO 6.4.3.2、PDF Reference 1.6 の 7.5.4 |
| 4-12 Movie 注釈の A | 再現した | ISO 6.18、PDF Reference 1.6 の表 8.33 |
| 4-12 日付の構成要素 | 再現した（誤りかは未決） | ISO 6.10.2 の「同等」の読み方による |
| 4-12 読めない XML | 再現した | ISO 6.10.6 |
| 4-1 6.21、6.24、6.25（二つ）、6.27、6.16、6.1.2、6.9 TrapNet | 再現した | 各条項。6.16 と 6.1.2 は未検査の報告が正しい振る舞いになりうる |
| 4-1 6.5.3、6.5.4 | 再現した | ISO 6.5.3、6.5.4、PDF Reference 1.6 の 5.5.5 |
| 4-2 同名の Separation | 再現した | ISO 6.4.3.4 |
| 4-3 Type 3 の CharProcs | 再現した | ISO 6.4.3.2 |
| 4-13 TrueType の cvt、prep、fpgm | 再現した | ISO 6.5.1、PDF Reference 1.6 の 5.8 |
| 4-14 出力インテントの Info | 再現した | ISO 6.4.2.1 |
| sRGB の版 4.3 | 再現した | ISO 6.4.3.3（ICC は 4.2 まで） |
