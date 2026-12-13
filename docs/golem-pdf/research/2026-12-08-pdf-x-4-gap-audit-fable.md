# PDF/X-4 の台帳と検査器の抜けの監査（Fable、2026-12-08）

- 日付：2026-12-08
- 読んだもの：worktree `.worktrees/proposal-pdf-x4-complete`（origin/main d50e9fc54 と、未コミットの [golem-pdf ADR 0017](../adr/0017-determine-complete-pdf-x-4-file-conformance.md) の草稿と `docs/golem-pdf/research/`）、ISO 15930-7:2010
- 使ったモデル：Fable（`auditor`）。推論の強さの指定：指定なし
- 以下は、`auditor` が返した指摘を変えずに貼ったものである。

---

推論量: 設定値は自分からは読めない。
低めの推論量で、原文の読取りとコマンドの実行による確認を中心に行った。
リポジトリのファイルは変更していない(`git status --short` は開始時と同じ `?? docs/golem-pdf/adr/0017-…`、`?? docs/golem-pdf/research/` の 2 行)。

略記: WT = `/Users/tett23/repositories/src/github.com/tett23/golem/.worktrees/proposal-pdf-x4-complete`、R = WT/docs/golem-pdf/research、X4 = WT/modules/golem-pdf/src/Golem/Pdf/X4、NORM = `/private/tmp/golem-pdfx4-normative`(Codex が取得した原典の写し)。
ISO 本文は pdftotext が無いため PDFKit で $TMPDIR に抽出して全 36 ページを読んだ。

## 1. 条項の網羅

- 1-1 重大度: 高。ISO 6.20 のファイル規則が無い。根拠: `awk -F'\t' 'NR>1{print $2}' R/../x4-ledger/iso-file-rules.tsv | sort | uniq -c` に 6.20 が出ない。他の台帳で 6.20 を引くのは R/../x4-ledger/pdf16-context-rules.tsv:41 (PDF16-GROUP-06、interpretation) だけ。R/../x4-ledger/pdf16-transparency-predicates.tsv:4 は「ISO の blend mode 制約があれば別途適用」と書くだけ。足りないものは「Group の CS は 6.4.3 に従う」「BM は PDF Reference が定める値だけ」の 2 規則。
- 1-2 重大度: 高。6.5.1〜6.5.3 は各 1 行しか無い (R/../x4-ledger/pdf16-context-rules.tsv:113-115)。6.5.1 の "related metrics, and font encodings" の埋め込みは規則になっていない。6.5.3 の PDF16-FONT-15 は「同一単位で整合する」とだけ書き、許容差も丸めも無い (ISO 自体も "consistent" としか書かない)。足りないもの: 幅の一致の判定式と、メトリクス、エンコーディングの埋め込みの規則。
- 1-3 重大度: 中。6.10.2 の「Info に表 3 の項目があれば XMP にも同等の値を埋め込む」の存在条件が規則に無い。PDF16-INFO-02 (context-rules.tsv:124) は「比較する」ときの一致だけ。表 3 の 10 行に対して規則は 5 行で、Trapped (name と Text) と Keywords などは行が無い。
- 1-4 重大度: 中。6.10.1 の「メタデータストリームは XMP Specification に適合する」「必須のメタデータは XMP パケットで埋め込む」に ISO 側の規則行が無い。X4-XMP-01 は「ストリームに解決される」だけ。R/../x4-ledger/supplement-xmp-storage.tsv の 18 行は列名が「判定条件候補」で、9 行が未検査の印を持つ。X4-XMP-02 (Filter 禁止) がどのメタデータストリームに及ぶかも決まっていない。
- 1-5 重大度: 中。勧告 (should) の行がほぼ無い。iso-file-rules.tsv の Kind の集計は `82 file / 19 interpretation / 9 external / 1 recommendation` で、勧告は X4-REV-04 だけ。ISO の勧告は少なくとも 5 条 (旧版機能)、6.4.2.1 (登録簿の利用、Custom の不使用、RegistryName の URL、OutputCondition)、6.4.3.4 (4 件)、6.6 末尾、6.10.4 (DocumentID の uuid、CreatorTool と Producer、ID の一意性)、6.10.6、6.12 (2 件)、6.19 にある。[ADR 0017](../adr/0017-determine-complete-pdf-x-4-file-conformance.md):124 は「勧告は別に表示」と決めている。
- 1-6 重大度: 中。附属書 A (規定) の行が無い。`grep -l 'PDF/X-4p' R/*.tsv` は 0 件、CheckSum、ProfileCS、ICCVersion は PDF16 のキー表にしか出ない。[ADR 0017](../adr/0017-determine-complete-pdf-x-4-file-conformance.md):174 は対象外とする。メンテナーの依頼は規定の附属書を含むので、対象外でよいかの判断が要る。
- 1-7 重大度: 中。5 条と 6.1.1 の境界に規則が無い。「ヘッダーと Catalog の Version は適合の指定に使わない」(版番号で不適合にしない)、「PDF Reference 1.6 に無い機能やキーを違反とするか」の規則行が無い (`grep 'PDF 1.6 より前\|旧版の機能'` は 0 件)。
- 1-8 重大度: 中。6.13 の X4-HALFTONE-03 (iso-file-rules.tsv:101) は「PDF Reference が課す条件を満たす」としか書かない。原典 (NORM/pdfreference1.6.txt:21505-21511) の条件は「type 5 の構成要素で、nonprimary か nonstandard primary のとき必須」。type 5 の子への HalftoneType 1/5 の再帰と、使われない ExtGState リソースへの適用範囲も未記載。
- 1-9 重大度: 中。ISO の規則が二つの台帳 (X4-* と PDF16-*) に分かれ、重複もある (X4-INTENT-01 と PDF16-X4-XREF-01、X4-FILES-01 と PDF16-IMG-14、X4-ANNO-01 と PDF16-ANN-028)。条項から規則への索引が一つも無い。
- 1-10 重大度: 低。6.25 は PDF16-LIMIT-01〜10 (R/../x4-ledger/pdf16-confirmed-rules.tsv:61-70) だけで、列は Requirement と「専用判定なし」。適用条件と失敗例が無い。表 C.1 の 10 行とは一致した (NORM/pdfreference1.6.txt:41315 以降)。
- 1-11 重大度: 低。附属書 B の表 B.1〜B.3 と規則を突き合わせた記録が無い (`grep '表 B\.'` は codec の台帳と gaps.md だけ)。[ADR 0017](../adr/0017-determine-complete-pdf-x-4-file-conformance.md):123 は「附属書 B は本文との照合に使う」とする。
- 1-12 確かめて行があったもの: 6.1.2、6.1.3、6.2、6.3、6.4.1〜6.4.3.4 の shall、6.6、6.7、6.8、6.9 (PCM は context-rules.tsv:73)、6.10.3〜6.10.6、6.11、6.12、6.13 の TR/HTP/TR2 (同 :51-53)、6.14、6.15 (Perms は :69)、6.16 (DefaultForPrinting は :64)、6.17、6.18、6.19、6.21〜6.24、6.26、6.27。

## 2. 規範参照 (ISO 2 条の 16 件)

- 2-1 ISO/IEC 10646 (版指定なし): 未展開。台帳が認めている (R/pdf-x-4-normative-ledger.md:169-171)。
- 2-2 ISO/IEC 10918-1:1994: ITU-T T.81 で展開 (状態 28、フィールド、QM 113)。R/../x4-ledger/codec-decode-rules.tsv は 68 行が「未実装」。
- 2-3 ISO/IEC 14492:2001: T.88 で展開。ISO 6.8 の本文は年を付けずに引くが、台帳に扱いの記載は無い。
- 2-4 ISO/IEC 15444-2:2004: T.801 (08/2002) で展開。8 行が保留 ([ADR 0017](../adr/0017-determine-complete-pdf-x-4-file-conformance.md):27-28)。XML box、T.800 から継ぐ JP2 box、附属書 N の残りは件数の外 (R/pdf-x-4-codec-requirements.md の末尾)。
- 2-5 ISO 15076-1:2005、ICC.1:1998-09、2001-12、2003-09: 版別のタグ 168 行と型 107 行。型の内部の残りは台帳が認める (normative-ledger.md:164)。
- 2-6 PDF Reference 1.6: 辞書キー 1,280 行は `source-located` だけ、key-predicates 1,549 行は `derived-label` (表のラベルから自動で導出)、prose-locations 1,514 行は位置だけ、model-crosscheck 2,841 行は候補。本文と照合済みの規則は合計で千行弱。台帳が認める (同 :92-94)。
- 2-7 正誤表 2005-08-31、Blend Modes Addendum、Adobe Supplement EL5 §3: R/pdf-x-4-supplement-pdf-xml-text-rules.md の P-01〜06、B-01〜02、S-01〜04 の 12 行。TSV の規則にはなっていない。
- 2-8 XMP 2005-06: プロパティ 285 行は位置だけ、型 37、格納 18 は候補。XML 1.0 第 3 版と RDF/XML: 文法 156 行は「自動抽出とアンカー照合を終えた候補」(同 md:46)、具体条件は 18 件。RFC 3629: U-01 の 1 行。
- 2-9 台帳が認める未了 (normative-ledger.md:109、162-164): Type 1 の任意の PostScript 手続きと組み込み Flex、CMap の対象版の全コード表、継承の上限、Encoding のヘッダー、描画回復、TrueType 命令と残りのテーブル、CFF の残り、ICC の型の内部、画像の符号化、XMP と XML/RDF の残り。
- 2-10 重大度: 高 (台帳が認めていない)。ISO/IEC の版と ITU-T の版が同じ内容である根拠が台帳に無い (10918-1:1994 と T.81、14492:2001 と T.88、15444-2:2004 と T.801 08/2002、15076-1:2005 と ICC v4.2)。[ADR 0017](../adr/0017-determine-complete-pdf-x-4-file-conformance.md):24 は「同じ初版に当たる」と書くだけ。
- 2-11 重大度: 中 (認めていない)。Namespaces in XML が台帳に無い (`grep 'Namespaces in XML\|xml-names'` は 0 件)。RDF/XML と XMP の接頭辞の判定 (ISO 表 2) の前提である。ISO 6.10.2 が名指しする "Date and Time Formats" も原典として挙がっていない (`grep 'Date and Time\|NOTE-datetime'` は 0 件。XT-04 が XMP 経由で触れるだけ)。
- 2-12 重大度: 中 (認めていない)。再照合できる原典の写しが足りない。NORM にあるのは PDF Reference、XMP、T.800、TN5014、5176、5177、T1_SPEC、Type1_Supp だけ。T.81、T.88、T.801、ICC の 4 版、正誤表、Addendum、Supplement、XML、RDF は無い。SHA-256 を記録したのは 4 件 (normative-ledger.md:52、81、86、167)。
- 2-13 重大度: 低 (認めていない)。台帳の種別の語彙と列が TSV ごとに違う (file/interpretation/external、stream/decoder/evidence、明示規則/部分確認、confirmed、delegated、未実装)。必須条件の総数を自動で数えられない。

## 3. 台帳の品質 (標本 40 行超)

- 3-1 ISO 本文と突き合わせて一致した行: X4-INTENT-01/02/06/07/08/10、X4-COLOUR-06〜09、X4-SPOT-01〜05/07/08、X4-FILES-01/02/04、X4-FILTER-01、X4-TRAPPED-01〜03、X4-XMP-02〜05、X4-DECL-01〜03、X4-PAGE-01〜05、X4-ANNO-01〜03、X4-VIEW-01〜04、X4-JPX-02〜07、X4-HALFTONE-01/02。
- 3-2 PDF Reference の写しで一致した行: PDF16-OCG-09 (pdfreference1.6.txt:16163 の Note)、PDF16-OCG-02 (表 4.50)、PDF16-GP-19 (:11620-11622)、PDF16-DICT-039 (:19769)、PDF-FONT-13/15 (:20293-20295、20317-20319)、CM-S09 (:19531-19536)、PDF16-SYN-079 (:25545)、PDF16-T8.55-S-PRESENT (:28494)、PDF16-ANN-149 (:33744-33746)、PDF16-LIMIT-01〜10、X4-INTENT-14 (:40404)。XMP の写しで XS-02 (xmp-jun2005.txt:785-791)。
- 3-3 重大度: 中。判定できない合格条件。X4-XMP-07/08/09 (iso-file-rules.tsv:86 ほか) は「DocumentID が文書を識別する」で、存在と型の条件になっていない。
- 3-4 重大度: 中。原典に無い読み。X4-SPOT-06 (同 :33) は ISO の "consistent with each other" を「先後関係に循環ができない」と読む。根拠の記載が無い。
- 3-5 重大度: 中。Kind の誤り。X4-INTENT-05 (同 :15) と X4-INTENT-14 (同 :80) は `file` だが、適用条件 (登録簿にある印刷条件か、標準の印刷条件か) は登録簿の照合が要る。
- 3-6 重大度: 低。X4-FILES-03 (同 :38) は「指定されたファイルが EF で得られる」と書くが、ISO 6.7 は EF キーの存在だけを求める。PDF16-OCG-05 (context-rules.tsv:12) の「一つのバリアントを定める」は判定式が無い。
- 3-7 重大度: 中。PDF16-DICT-039 は原文どおりだが「Latin 文字を持つフォント」の判定法が無い。PDF16-LIMIT-02〜04 は原文が approximate で境界値が決まらない。
- 3-8 重大度: 中。演算子の目録 73 行 (R/../x4-ledger/pdf16-operator-predicates.tsv の Kind=inventory) の合格条件は全行「表の operand と実行文脈に従って解釈する」で規則になっていない。個別の条件は 33 行。
- 3-9 重大度: 低。PDF16-FDEC-02 (FDICT=0) は PDF Reference に明文が無く、RFC 1950 からの推論である。
- 3-10 重大度: 高。原文どおりだが実害が出る規則。PDF-FONT-13 と PDF16-SFNT-63767420/70726570/6670676d は cvt、prep、fpgm を常に必須とする (原文 "always required")。ヒント無しの TrueType はすべて違反になる。Golem の出力が該当する (4-12)。

## 4. 実装と規格

### 検査していない (未検査の報告も出ない)
- 4-1 重大度: 高。6.21、6.24、6.25、6.27、6.16、6.1.2、6.5.3、6.5.4、6.9 の TrapNet (Trapped=True、FontFauxing、PCM) は検査も未検査の報告も無い。X4/X4.hs:167-186 の呼び出しに該当が無い。WT/docs/golem-pdf/specifications.md:28-32 は「該当する検査なし」と明記している。
- 4-2 重大度: 高。Separation の同名の整合 (6.4.3.4) を調べず、未検査も出さない (X4/Draw.hs:268)。DeviceN は未検査を出す (同 :270)。
- 4-3 重大度: 中。Type 3 の CharProcs を実行しない (Draw.hs:304 で埋め込みを免除するだけ)。中の色と画像は検査されない。
- 4-4 重大度: 中。6.5.1 はフォントプログラムが空でないことだけ (Draw.hs:318-330)。使用グリフの有無は見ない。6.5.2 は Identity-H/V と Differences だけ (同 :331-362) で、ほかは未検査を出す。
- 4-5 重大度: 中。6.6 は UTF-8 だけ (Draw.hs:364-366)。`#xx` の字句の条件は無い。対象は描画したフォントの BaseFont と色材名だけ。
- 4-6 重大度: 中。ハーフトーンは `gs` で使った ExtGState の HT だけ (X4/Structure.hs:262-269)。type 5 の子と TransferFunction は見ない。
- 4-7 重大度: 中。6.10.1 の Filter は Catalog の Metadata だけ (X4/Metadata.hs:27)。接頭辞は最上位の Description の直下だけ (同 :71、81-95)。表 3 に無い Info の項目の禁止は無い。
- 4-8 重大度: 低。Filespec は Type=Filespec のものだけ (Structure.hs:203)。アクションは Type=Action と A/AA/OpenAction だけ (同 :202、211-222)。JPX で ColorSpace の無い画像は未検査になる (Draw.hs:225)。

### 規格より厳しい、または誤り
- 4-9 重大度: 高。rdf:about が空でない Description を文書の記述と見なさず、6.10.6 の違反にする (Metadata.hs:69、87-90)。XMP 2005 は URI を許す (NORM/xmp-jun2005.txt:785-788 "Otherwise it may be a URI")。他社製の PDF で誤検出になる。
- 4-10 重大度: 中。ICCBased のデータ色空間を GRAY、RGB、CMYK に限り、ほかを違反にする (X4/Color.hs:142、124)。Lab のプロファイルは違反になる。ICC の失敗理由は一つの文に束ねられている (同 :124)。
- 4-11 重大度: 中。SMask 画像の DeviceGray に 6.4.3.2 を当てる (Draw.hs:211、218、256)。RGB の出力条件で DefaultGray が無いと、ソフトマスク付きの画像がすべて違反になる。マスクの値は色ではない。
- 4-12 重大度: 低。Movie 注釈の A (起動辞書) をアクションと見なす (Structure.hs:213-221)。日付は構成要素の個数まで一致を求める (Metadata.hs:199-215)。XML は独自の読み手で、読めない構文は未検査でなく違反になる (同 :30)。

### Golem の出力が今破りうる要件
- 4-13 重大度: 高。埋め込んだ TrueType に cvt、prep、fpgm が無い。確かめ: `/private/tmp/golem-0016-conformance/tempest.pdf` のストリームを展開して sfnt のテーブルを列挙した。出力は `sfnt 24620 ['BASE','GDEF','GPOS','GSUB','OS/2','STAT','cmap','glyf','head','hhea','hmtx','loca','maxp','name','post']`。PDF Reference 5.8 の字義 (3-10) では違反で、今の検査は見ない。
- 4-14 重大度: 中 (既知)。出力インテントに Info、RegistryName、OutputCondition を書かない (WT/modules/golem-pdf/src/Golem/Pdf/Writer.hs:753-759)。識別子は UTF-8 のまま OStr に入れる (同 :757)。N は 4 に固定 (同 :760)。照合記録 WT/docs/audits/2026-12-05-pdf-x-4-iso-15930-7.md:12-14 と同じ。
- 4-15 重大度: 中。取り込んだ PDF 図版が持ち込むもの。同名の Separation で tintTransform が違う二つの図版、Type 3 の中身、単純 TrueType のエンコーディング (6.5.4)、幅 (6.5.3)、q の深さ 28 超と 127 バイト超の名前 (6.25) は、4-1〜4-3 のとおり検出されない。
- 4-16 重大度: 低。W の幅は整数の千分率 (Writer.hs:1258) で、hmtx との差は丸めの分だけ出る。照合記録 :83 は 1 フォントで 0.5/1000 em 以内と記す。6.5.3 の許容差が決まらないので合否は決まらない (1-2)。
- 4-17 確かめて問題が無かったもの: PDF/X-4 ではリンク注釈を消す (Writer.hs:685-691)。ViewerPreferences は DisplayDocTitle だけ (同 :805)。ヘッダーは 1.6 (同 :853)。XMP に Filter 無し (同 :748)。TrimBox と BleedBox (同 :827)。インライン画像の省略キーは展開してから検査する (WT/modules/golem-pdf/src/Golem/Pdf/Import.hs:497-498)。

## 5. [ADR 0017](../adr/0017-determine-complete-pdf-x-4-file-conformance.md) の草案 (WT/docs/golem-pdf/adr/0017-determine-complete-pdf-x-4-file-conformance.md)

- 5-1 重大度: 高。純粋なファイル検査では適合を返せない。X4-PRINT-07 (適用条件が常に成立)、X4-TRAPPED-04、X4-REV-01〜05 は external で、I1 (ADR :179) と結論の表 (:155-159) により、証拠が無ければどのファイルも判定不能 (終了値 2) になる。改訂の有無はファイルから分からないので、REV は適用の有無も未確定になる。
- 5-2 重大度: 高。A1 (:197) は「必須条件の未実装、展開を終えていない候補は残っていない」を求め、:162 は満たすまで公開しないとする。台帳は Type 1 の任意の PostScript 手続きの評価を残件に挙げる (normative-ledger.md:109)。停止性を決められないので、打ち切りの決まりが無いと A1 は満たせない。
- 5-3 重大度: 高。6.5.3 の幅の許容差が無いまま :121-122 (読み方で合否が変わる必須条件は判定不能) を当てると、フォントを使うファイルがすべて判定不能になりうる。採る読み方を ADR で決めていない。
- 5-4 重大度: 中。:124 は「機器や実装に課された振る舞いは判定から外す」とするが、ISO 6.10.5 の第 2 段は "the PDF/X-4 writer shall modify" で、台帳は X4-REV-05 を必須の external にしている。:102 と :137 も同じ扱い。ADR の中で食い違う。
- 5-5 重大度: 中。[ADR 0016](../adr/0016-check-generated-pdf-x-4-against-iso-15930-7.md) と 0003 との関係を書いていない。0016:69-70 は「任意の PDF の適合認証は対象外」、0003 は範囲を Golem が生成しうる要素とする。0017:107-108 は他社製の PDF を評価する。置き換えるのか併存するのかの記載が無い。
- 5-6 重大度: 中。結果の状態が違う。0016:35-36 は違反と未検査の二つ、0017:150 は四つ。:109 は規則を共用するとするが、今の規則の識別子 (`output-condition-info` など) と台帳の ID の対応が無い。
- 5-7 重大度: 中。終了値が仕様書の慣例と違う。0017:155-164 は 2 を判定不能、3 を誤用とする。WT/docs/specifications.md:11246 と :12311 は引数の誤りを 2 とする。
- 5-8 重大度: 中。判定規則が ADR に無い。:112-116 は規則を変更できる research の台帳に置くとし、ADR は 90 行の調査の列挙とテスト設計だけ。コミット後に規則が ADR の外で変わる。メンテナーの依頼は「規則を ADR に反映」。
- 5-9 重大度: 中。:146 は「個々の証拠の受理条件を台帳に定義する」とするが、台帳に受理条件は無い (`rg '受理|確認者|ポリシー' R` は無関係の 7 行だけ)。:144 の検査ポリシーの形式も未定義。
- 5-10 重大度: 中。非印刷要素の範囲が未決。ISO 6.2 は外観ストリームと専用のリソースを第 6 条から外すが、台帳はアウトラインの Count、測定辞書、記事、3D、Movie まで必須の file 規則にしている。ADR はどこまでを PDF/X-4 の違反とするか書いていない。
- 5-11 重大度: 低。CLI の入口 `golem pdf-x4 validate` (:107) を golem-pdf の ADR で決めている。golem-cli の ADR と docs/specifications.md への反映の記載は A5 (:201) の一語だけ。
- 5-12 確かめて食い違いが無かったもの: Author と dc:creator の一要素の読み (:99-101) は ISO 本文と今の検査 (Metadata.hs:180-185) に合う。PDF/X-4p を対象外とする点 (:174) は 0016:70 と合う。

## 未確認

- T.81、T.88、T.801、ICC の各版、正誤表、Addendum、Supplement、XML、RDF に基づく行 (codec、ICC、supplement の台帳) は、手元に原典が無く突き合わせていない。S-01〜S-04 が Supplement §3 の中身と合うかも未確認。
- ICC v2 のタグデータの 4 バイト整列が必須か (Color.hs:148 が違反にする根拠)。
- PDF16-DICT-004 (RunLength と DCT は 8 ビット) は記憶との一致だけで、写しでは引いていない。
- CIDFontType0C に入れる CFF が CID キーかどうか (Writer.hs:1240)。CI の PDF の CFF は先頭 4 バイトしか見ていない。
- tempest.pdf は `/private/tmp` に残っていた 0016 の作業時の出力で、今の main で組み直していない。
- OpenType 1.4 を参照版に選んだ根拠 (PDF Reference の参考文献の版との一致)。

## 残る調査 (優先順、各 1 サブエージェント)

1. 条項から規則への索引を一つ作る。ISO の全 shall、should、may を一文ずつ列挙し、X4-* と PDF16-* の行を対応づけ、欠け (1-1〜1-8) と重複 (1-9) を埋める。
2. 6.5.1〜6.5.4 を規則に展開する。幅の許容差の読み方の候補、メトリクスとエンコーディングの埋め込み、TrueType の必須テーブルの扱い (3-10、4-13) を根拠付きで出す。
3. 外部証拠と writer 要件の仕分け。6.3、6.4.1、6.9、6.10.5、6.16、6.1.2 の各文を、ファイル、writer、reader、証拠に分類し、5-1 と 5-4 の決定案を作る。
4. 勧告の全件 (1-5) と附属書 A (1-6) の行を作り、表 B.1〜B.3 との突き合わせ表 (1-11) を残す。
5. 規範参照の版の同一性 (2-10) を、ISO のカタログと ITU の記載で裏取りする。原典の写しと SHA-256 を全件そろえる (2-12)。
6. PDF Reference の key-predicates 1,549 行を章ごとに本文と照合し、derived-label を確定か除外に分ける (第 3〜4 章、第 5 章、第 7〜8 章、第 9〜10 章の 4 分割)。
7. 演算子の目録 73 行を、オペランドの型と個数、許される文脈の判定式に書き換える (3-8)。
8. XML 1.0、RDF/XML、Namespaces、XMP の格納と型を、候補から判定規則に確定する (1-4、2-8、2-11)。
9. 6.10.2 の表 3 を 10 行の規則にし、存在条件、型の対応、日付の構成要素の比較を決める (1-3)。
10. 今の検査の誤検出 (4-9〜4-12) と、黙って通す項目 (4-1〜4-3) を、fixture を作って再現する。
11. 判定不能の打ち切りの決まり (Type 1 の PostScript、TrueType 命令、BiM、DES) と非印刷要素の範囲 (5-2、5-10) の選択肢を整理する。
12. 終了値、結果の状態、規則 ID の対応、[ADR 0003](../adr/0003-pdf-x-4-validator.md) と 0016 との関係 (5-5〜5-7) を、仕様書の該当行と並べて決定案にする。
