# PDF/X-4 の規範参照の版と公開の対応物

この文書は、ISO 15930-7:2010 の第 2 条が挙げる 16 件の規範参照について、引用された版、台帳が使った公開の対応物、両者が同じ本文である根拠を記す。
[監査](2026-12-08-pdf-x-4-gap-audit-fable.md) の 2-10、2-11、2-12 に答えるための調査であり、[規範参照台帳](pdf-x-4-normative-ledger.md) の版の前提を確かめる。
調べた日は 2026 年 12 月 8 日である。
各節では、URL か手元の写しで確かめた事実を先に書き、推論は「推論」の段落に分けて書く。

## 第 2 条の読み方

第 2 条の前文は、日付つきの参照では引用された版だけが当てはまり、日付の無い参照では追補を含む最新版が当てはまると定める。
第 2 条の 16 件のうち、日付の無い参照は ISO/IEC 10646 の 1 件だけである。
前文は日付つきの参照について訂正票 (Technical Corrigendum) の扱いを書いていない。
第 6.8 節は JBIG2Decode の規定で ISO/IEC 14492 を日付なしで引き、第 2 条の ISO/IEC 14492:2001 と食い違う。
第 6.10.2 節は文字の照合で ISO/IEC 10646 と ISO/IEC 10646-1 の二つの書き方を使い、日付の比較で XMP の Date 型を "Date and Time Formats" が定めると書く。
"Date and Time Formats" と Namespaces in XML は第 2 条に無い。

推論として、日付つきの参照に訂正票が含まれるかは ISO 15930-7 の本文だけでは決まらない。
ISO/IEC Directives Part 2 の該当規定は今回確かめていないので、訂正票の扱いは各行で「未決」とする。

## 16 件の一覧

| ID | 第 2 条の参照 | 台帳の公開の対応物 | 同一性の根拠 | 2010 年までの訂正と追補 |
| --- | --- | --- | --- | --- |
| N01 | ISO/IEC 10646 (日付なし) | ISO のカタログの状態だけ | 対応物なし | 2010 年時点の版は 2003 年版と追補 1〜7 |
| N02 | ISO/IEC 10918-1:1994 | ITU-T T.81 (09/92) | 確認済み (T.81 本文の共通本文の記載) | 訂正票 1:2005 (特許情報の更新) |
| N03 | ISO/IEC 14492:2001 | ITU-T T.88 (02/2000) | 確認済み (T.88 本文の同一本文の記載) | 追補 1:2004、追補 2:2003 |
| N04 | ISO 15076-1:2005 | ICC.1:2004-10 (v4.2.0.0、2006 年 5 月 22 日の正誤反映版) | 一部確認 (ICC は「ほぼ同じ」と書く) | ISO 側の訂正は無い。ICC の正誤表がある |
| N05 | ISO/IEC 15444-2:2004 | ITU-T T.801 (08/2002) | 確認済み (T.801 本文の同一本文の記載)。ただし版の年の差は未解消 | 訂正票 3:2005、訂正票 4:2007、追補 2:2006 |
| N06 | ICC.1:1998-09 | ICC の配布する同じ文書 | 原典そのもの | ICC.1A:1999-04 (Addendum 2) |
| N07 | ICC.1:2001-12 | ICC の配布する同じ文書 | 原典そのもの | 確認していない |
| N08 | ICC.1:2003-09 | ICC の配布する同じ文書 | 原典そのもの | 確認していない |
| N09 | Adobe PDF Reference 第 5 版 1.6 | Adobe の公開 PDF | 未確認 (ISBN の印刷版との照合が無い) | N10 の正誤表 |
| N10 | Adobe Supplement to ISO 32000-1、ExtensionLevel 5 | Adobe の公開 PDF | 原典そのもの (版の照合は未確認) | 確認していない |
| N11 | PDF Reference 1.6 の正誤表、2005 年 8 月 31 日 | Internet Archive の保存版 | 確認済み (冒頭の最終更新日) | 該当なし |
| N12 | PDF Blend Modes: Addendum 1、2006 年 1 月 23 日 | printtechnologies.org の PDF | 未確認 (日付の照合が無い) | 該当なし |
| N13 | XMP Specification、2005 年 6 月 | printtechnologies.org の PDF | 確認済み (表紙の日付) | 該当なし |
| N14 | XML 1.0 第 3 版、2004 年 2 月 4 日 | W3C の日付つき URL | 原典そのもの | W3C の正誤表 E01〜E14 |
| N15 | RDF/XML Syntax Specification (Revised)、2004 年 2 月 10 日 | W3C の日付つき URL | 原典そのもの | W3C の正誤表 5 件 |
| N16 | RFC 3629 | RFC Editor の本文 | 原典そのもの | 正誤の有無は未確認 |

「原典そのもの」は、第 2 条が名指しした発行者が配布する文書を対応物にしたことを指す。
「確認済み」は、版の対応を書いた文を一次の文書か公式のページで読んだことを指す。

## 個別の根拠

### N01 ISO/IEC 10646

ISO のカタログでは、[ISO/IEC 10646:2003](https://committee.iso.org/standard/39921.html) は第 1 版で、2003 年 12 月に出て 2011 年 3 月 10 日に廃止された。
同じページは追補 1:2005、2:2006、3:2008、4:2008、5:2008、6:2009、7:2010 を挙げ、前の版として ISO/IEC 10646-1:2000、その追補 1:2002、ISO/IEC 10646-2:2001 を挙げる。
[ISO/IEC 10646:2020](https://committee.iso.org/standard/76835.html) は第 6 版で、追補 1:2023 と追補 2:2025 が出ている。
同じページは、2020 年版が改訂の段階 (90.92) にあると示す。
台帳の [補遺とテキスト形式の規則](pdf-x-4-supplement-pdf-xml-text-rules.md) は、2020 年版と二つの追補を最新版として記録している。

推論として、第 6.10.2 節の ISO/IEC 10646-1 は 2003 年版で単一の規格に統合された旧い部であり、日付なしの参照として最新版に読み替えるのが自然である。
ただし「最新版」を ISO 15930-7 の発行時 (2010 年の 2003 年版と追補 1〜7) で読むか、適用時 (2020 年版と追補 2 件) で読むかは本文から決まらない。
文字の符号位置を数値で比べる規定なので、版の差が合否を変えるのは新しく割り当てられた符号位置の扱いだけだと見込むが、確かめていない。
無償で読める対応物は特定していない。

### N02 ISO/IEC 10918-1:1994 と ITU-T T.81

ISO のカタログでは、[ISO/IEC 10918-1:1994](https://committee.iso.org/standard/18902.html) は第 1 版で 1994 年 2 月に出て、2017 年に確認されて今も有効である。
同じページは訂正票として ISO/IEC 10918-1:1994/Cor 1:2005 だけを挙げ、追補は挙げない。
[訂正票 1 の IEC のページ](https://webstore.iec.ch/publication/9561) は、その表題を特許情報の更新とする。
[ITU-T T.81 の一覧](https://www.itu.int/rec/T-REC-T.81) は T.81 (09/92) と T.81 (1992) Corrigendum 1 (01/04) を挙げ、どちらも有効で、後者の表題は特許情報の更新である。
同じ一覧は T.81 が ISO と IEC との共同作業で作られたと書くが、ISO/IEC の番号は書かない。
[Corrigendum 1 のページ](https://www.itu.int/rec/T-REC-T.81-200401-I!Cor1) は承認日を 2004 年 1 月 30 日とし、ISO/IEC の訂正票との対応を書かない。
手元の T.81 の写しは 1992 年 9 月 18 日の承認を記し、同じ本文が ISO/IEC 10918-1 としても出ると書き、共通本文の決まりに従うと書く。
手元の写しのページの柱は ISO/IEC 10918-1 : 1993(E) であり、ISO のカタログの 1994 年とは年が違う。
[W3C の Annex L](https://www.w3.org/Graphics/JPEG/AnnexL.html) は、特許の一覧が参考の附属書であることを示す。

推論として、柱の 1993 年は ISO の発行前の版の表示で、本文の差を示すものではないと考えるが、ISO 版と並べて照合していない。
訂正票 1 は参考の附属書 L の特許情報だけを直すので、適合の判定条件には影響しないと見込む。
T.81 Cor.1 と ISO の Cor 1:2005 が同じ本文である根拠は見つけていない。

### N03 ISO/IEC 14492:2001 と ITU-T T.88

ISO のカタログでは、[ISO/IEC 14492:2001](https://committee.iso.org/standard/22394.html) は第 1 版で 2001 年 12 月 13 日に出て、2019 年 3 月 13 日に廃止された。
同じページは追補 1:2004、追補 2:2003、追補 3:2012 を挙げ、いずれも廃止とし、改訂版を ISO/IEC 14492:2019 とする。
[ISO/IEC 14492:2019](https://committee.iso.org/standard/75396.html) は第 2 版で 2019 年 3 月 13 日に出て、今も有効である。
[ITU-T T.88 の一覧](https://www.itu.int/rec/T-REC-T.88) は、T.88 (02/00) を廃止とし、追補 1 (06/03、符号化器)、その正誤 1 (12/04)、追補 2 (06/03、ハーフトーンの適応テンプレートの拡張)、追補 3 (05/11、カラー符号化) を挙げ、T.88 (08/18) だけを有効とする。
[T.88 (08/18) の要約](https://itu.int/dms_pubrec/itu-t/rec/t/T-REC-T.88-201808-I!!SUM-HTM-E.htm) は T.88 と ISO/IEC 14492 を一組の勧告として名指しする。
手元の T.88 の写しは 2000 年 2 月 10 日の承認を記し、同じ本文が ISO/IEC 14492 として出ると書く。
手元の写しのページの柱は ISO/IEC 14492:2001 (E) である。

推論として、第 2 条の日付つきの参照を使うなら、2010 年までに出た追補 1 と追補 2 は当てはまらない。
第 6.8 節の日付なしの参照を前文どおりに読むと、最新版の 2019 年版 (追補 3 件を取り込んだ版と見込むが、取り込みの記載は公式のページで確かめていない) が当てはまる。
二つの読みは、追補 2 のハーフトーンの拡張テンプレートなどを含めるかで合否が分かれうる。
この食い違いは ISO の本文の内部の問題であり、golem-pdf ADR で読みを一つに決める必要がある。

### N04 ISO 15076-1:2005 と ICC.1:2004-10

ISO のカタログでは、[ISO 15076-1:2005](https://committee.iso.org/standard/40317.html) は第 1 版で 2005 年 11 月 24 日に出て、2010 年 11 月 26 日に廃止された。
表題は ICC.1:2004-10 に基づくと書き、ISO 側の訂正票と追補は挙げず、改訂版を ISO 15076-1:2010 とする。
[ICC の現行の仕様のページ](https://www.color.org/icc_specs2a/) は、v4.2 の版が ISO 15076-1:2005 と「ほぼ同じ」だと書く。
[ICC の過去の仕様のページ](https://www.color.org/past_icc_specs/) は、ICC.1:2004-10 の本体を [ICC1V42.pdf](https://archive.color.org/files/ICC1V42.pdf) として配り、[ICC.1:2004-10 の正誤表](https://archive.color.org/files/ICC1-2004-10-Errata.doc) を ISO 15076:2005 の発行で加えた変更の一覧と説明する。
[2008 年 5 月 15 日の W3C のメーリングリストの投稿](https://lists.w3.org/Archives/Public/www-style/2008May/0186.html) は、ISO 15076-1:2005 が 2006 年 5 月 22 日の正誤反映版の ICC.1:2004-10 と等価だと書く。
台帳が使った写しは [ICC1v42_2006-05.pdf](https://archive.color.org/files/ICC1v42_2006-05.pdf) で、手元の写しの表紙は 2006 年 5 月 22 日の正誤の反映を記す。
手元の写しの序文は、ISO 版の技術的な内容がこの文書と同じだと書くが、そこで名指す ICC の版と ISO の副題は ICC.1:2004-08 である。

推論として、ISO 15076-1:2005 の対応物には ICC1V42.pdf ではなく 2006 年の正誤反映版を使うのが妥当である。
ただし同一性の根拠は ICC の「ほぼ同じ」という表現と第三者の投稿であり、ISO の本文と並べた照合は無い。
序文の ICC.1:2004-08 と、ISO の表題の ICC.1:2004-10 の食い違いの理由は確かめていない。
ICC の正誤表 (.doc) は手元に無く、正誤反映版との差を照合していない。

### N05 ISO/IEC 15444-2:2004 と ITU-T T.801

ISO のカタログでは、[ISO/IEC 15444-2:2004](https://committee.iso.org/standard/33160.html) は第 1 版で 2004 年 5 月 18 日に出て、2021 年 11 月 12 日に廃止された。
同じページは訂正票 3:2005、訂正票 4:2007、追補 2:2006、追補 3:2015、追補 4:2015 を挙げ、訂正票 1、訂正票 2、追補 1 は挙げない。
[訂正票 3 のページ](https://committee.iso.org/standard/40827.html) は、その発行を 2005 年 6 月 23 日とする。
[ITU-T T.801 の一覧](https://www.itu.int/rec/T-REC-T.801) は、T.801 (08/02) に ISO/IEC 15444-2 の追補 1 と訂正票 1、2 が取り込み済みだと書く。
同じ一覧は、T.801 (2002) の Corrigendum 3 (01/05)、Amendment 2 (05/05)、Corrigendum 4 (05/06)、Amendment 4 (06/12)、Amendment 3 (03/13) を挙げる。
手元の T.801 の英語版の写しは 2002 年 8 月 29 日の承認を記し、同じ本文が ISO/IEC 15444-2 として出ると書く。
手元の写しのページの柱は ISO/IEC 15444-2:2003 (E) であり、ISO のカタログの 2004 年とは年が違う。

推論として、ISO の 2004 年版は T.801 (08/02) と同じ時点の本文で、訂正票 1、2 と追補 1 は 2004 年版の発行前に取り込まれたと読める。
2010 年までに出た訂正票 3 と訂正票 4、追補 2 が日付つきの参照に含まれるかは、前文からは決まらない。
訂正票 3 と 4 の扱いは [JPX のバイナリフィルターと訂正票](pdf-x-4-jpx-binary-filter-and-corrigenda.md) が既に一部を検討しているが、ITU の Corrigendum 3、4 と ISO の訂正票 3、4 が同じ本文である根拠は見つけていない。
手元の Amendment 3 (03/13) は ISO 15930-7 の発行より後の文書であり、日付つきの参照には当てはまらない。

### N06〜N08 ICC.1 の三つの版

[ICC の過去の仕様のページ](https://www.color.org/past_icc_specs/) は、ICC.1:1998-09 を [ICC-1_1998-09.PDF](https://archive.color.org/files/ICC-1_1998-09.PDF)、ICC.1:2001-12 を [newiccspec.pdf](https://archive.color.org/files/newiccspec.pdf)、ICC.1:2003-09 を [ICC1-V41.pdf](https://archive.color.org/files/ICC1-V41.pdf) として配る。
同じページは、V2 の文書として [ICC.1A:1999-04](https://archive.color.org/files/ICC-1A_1999-04.PDF) を ICC.1:1998-09 の Addendum 2 として挙げる。
手元の三つの写しの表紙は、それぞれ ICC.1:1998-09、ICC.1:2001-12 (ICC.1:2001-04 の改訂)、ICC.1:2003-09 と記す。

推論として、ICC.1A:1999-04 は第 2 条が名指ししない文書であり、日付つきの参照の ICC.1:1998-09 には含まれないと読む。
台帳がこの Addendum を使っていないことと合うが、Addendum の内容が適合の判定に関わるかは確かめていない。

### N09〜N13 Adobe の文書と XMP

台帳は PDF Reference 1.6 を [Adobe の公開 PDF](https://opensource.adobe.com/dc-acrobat-sdk-docs/pdfstandards/pdfreference1.6.pdf) で読み、SHA-256 を記録している。
手元の写しの表紙は第 5 版の 1.6 と記すが、本文から ISBN 0-321-30474-8 の記載は見つからなかった。
正誤表の写しは、冒頭で最終更新日を 2005 年 8 月 31 日と記し、第 2 条の日付と合う。
XMP の写しは表紙に 2005 年 6 月と記し、台帳が記録した二つの写しの SHA-256 は同じである。
Adobe Supplement と Blend Modes Addendum は、[補遺とテキスト形式の規則](pdf-x-4-supplement-pdf-xml-text-rules.md) が公開の URL で読んだと記すが、手元に写しが無い。

推論として、Adobe の公開 PDF と ISBN の印刷版が同じ本文かは、根拠が無く未確認である。
Blend Modes Addendum の 2006 年 1 月 23 日と、公開の PDF の日付が合うかも確かめていない。

### N14〜N16 W3C と IETF の文書

手元の XML 1.0 の写しの "This version" は `https://www.w3.org/TR/2004/REC-xml-20040204` で、第 2 条の URL と同じである。
手元の RDF/XML の写しの "This version" は `https://www.w3.org/TR/2004/REC-rdf-syntax-grammar-20040210/` で、第 2 条の URL と同じである。
[XML 1.0 第 3 版の正誤表](https://www.w3.org/XML/xml-V10-3e-errata) は E01〜E14 の 14 件を載せ、2004 年 6 月 23 日から 2006 年 8 月 9 日までに記録した。
[RDF Core の正誤表](https://www.w3.org/2001/sw/RDFCore/errata) は RDF/XML の 2004 年版について 5 件を載せる。
[RFC 3629 の情報ページ](https://www.rfc-editor.org/info/rfc3629) は、2003 年 11 月の発行、STD 63、RFC 2279 を廃止することを示す。
RFC 3629 の正誤の一覧ページは結果を返さず、正誤の有無は確かめられなかった。

推論として、W3C の正誤表は勧告の本文を変えないので、日付つきの参照には含まれないと読む。

## 監査の項目 2-11 の文書

### Namespaces in XML

[Namespaces in XML 1.0 の現行のページ](https://www.w3.org/TR/REC-xml-names/) は第 3 版で 2009 年 12 月 8 日の勧告であり、前の版として 2006 年 8 月 16 日の第 2 版を挙げる。
第 1 版は 1999 年 1 月 14 日の [REC-xml-names-19990114](https://www.w3.org/TR/1999/REC-xml-names-19990114/) である。
手元の RDF/XML 2004 の写しは、規範の参照に Namespaces in XML の 1999 年 1 月 14 日の版を挙げ、最新版の URL も添える。
RDF/XML 2004 の写しは、QName の定義を Namespaces in XML に委ね、Namespaces in XML に合わない文書を構文の対象から外す。
手元の XML 1.0 第 3 版の写しは、Namespaces in XML を規範の参照ではなく "Other References" に挙げ、日付の無い URL で示す。
XMP 2005 の写しは、序文の参照先の一覧で XML Namespaces を日付の無い `http://www.w3.org/TR/REC-xml-names/` で示す。

推論として、ISO 表 2 の接頭辞の判定に要る名前空間の規則は、RDF/XML 2004 の規範の参照を通じて 1999 年の第 1 版が当てはまると読むのが最も直接である。
XMP 2005 の日付の無い URL を重く見ると最新版 (第 3 版) が当てはまるが、XMP 2005 の一覧は参考の案内であり規範の参照ではないと読む。
第 1 版から第 3 版までの変更は正誤の取り込みであり、第 3 版は 2009 年までの既知の正誤を取り込んだと書く。
接頭辞と名前空間 URI の照合の結果が版で変わるかは確かめていない。

### Date and Time Formats

ISO 15930-7 の第 6.10.2 節は、XMP の Date 型を定める文書として "Date and Time Formats" を表題だけで名指しする。
XMP 2005 の写しは Date 型を ISO 8601 の部分集合とし、その説明に `http://www.w3.org/TR/NOTE-datetime` を示す。
[W3C の NOTE-datetime](https://www.w3.org/TR/NOTE-datetime) は M. Wolf と C. Wicksteed の Note で、"This version" は [NOTE-datetime-19980827](https://www.w3.org/TR/1998/NOTE-datetime-19980827) である。
同じページは、1997 年 9 月 15 日に Reuters が W3C に提出した文書で、W3C の勧告ではないと示す。

推論として、第 6.10.2 節の "Date and Time Formats" は XMP 2005 が示す NOTE-datetime であり、版は 1998 年 8 月 27 日の一つしかない。
第 2 条に無いので規範参照かは形式上はっきりしないが、Date 型の値の比較の規定はこの文書の書式に依存する。
台帳は NOTE-datetime を原典として挙げ、写しを残すべきである。

## 手元の写し

/private/tmp にある写しの SHA-256 を `shasum -a 256` で計った。

| 文書 | パス | SHA-256 |
| --- | --- | --- |
| ISO 15930-7:2010 (有償、リポジトリに入れない) | `/Users/tett23/Downloads/ISO_15930-7_2010(en).pdf` | `357830de1ee5320dfb0e7ca59a5ba68db003d056084c4c4ff578403693976123` |
| T.81 (09/92) | `/private/tmp/golem-pdfx4-t81.pdf` | `631031d4ba56b06abee3e312a0f235b9422da9c7267d1c8f7604418795768bf0` |
| T.88 (02/2000) | `/private/tmp/golem-pdfx4-t88.pdf` | `a94850aa659f4c5267051d1e17081dc4ffd04531c3d659c6bc2835802035ec69` |
| T.801 (08/2002) 英語版 | `/private/tmp/T-REC-T.801-200208.pdf` | `644bc4c41a6fb499482e560c0c9ad8da9f82621ab1971ce922aa5dc0bede21db` |
| T.801 (08/2002) フランス語版 | `/private/tmp/T-REC-T.801-200208-F.pdf` | `bb7519713530a2c8ca45e0bfb243bb2d6ce4fdddc4535f87a5310aa9cbbb34a7` |
| T.801 Amendment 3 (03/13) | `/private/tmp/T-REC-T.801-201303-Amd3.pdf` | `5e9685ebc5d6e4aec898c1c0293faa5cc6c8d302d2d5b4f606e45a743d896d54` |
| T.800 (08/2002)、T.801 が参照 | `/private/tmp/golem-pdfx4-normative/t800-2002.pdf` | `f6623d00cc7451c339db45dfcce3dd5d2524490e45e01f42e1eb5221cb4abf28` |
| ICC.1:1998-09 | `/private/tmp/golem-pdfx4-icc-0.pdf` | `a4b03e2083293f1144080016beb9b1b26ad07ac5c7cb10ce58ac8edd22f1cb6b` |
| ICC.1:2001-12 | `/private/tmp/golem-pdfx4-icc-1.pdf` | `3a83151c617f50f644e408fa472acb997a0917645ac1a1de172b323ab368b67a` |
| ICC.1:2003-09 | `/private/tmp/golem-pdfx4-icc-2.pdf` | `c1f35acf6601b85e3d7d8c60e600152102ef9cf64a611c6418686b5d2e4b253f` |
| ICC.1:2004-10、2006 年 5 月の正誤反映版 | `/private/tmp/golem-pdfx4-icc-3.pdf` | `68658b1112f8f5343221ea7fe36dfcff79775be60f5358bfad7c3f93c159d8c9` |
| PDF Reference 1.6 | `/private/tmp/golem-pdfx4-normative/pdfreference1.6.pdf` | `8ade80bb8bcc4f5aece6bb4c55ef76e583d21d564102d58a4021432949c95847` |
| PDF Reference 1.6 の正誤表、2005 年 8 月 31 日 | `/private/tmp/pdfx4-errata-2005.pdf` | `fb9bbeabe10aca912f54c5e3e24d1d1217b0e9311a8b661d3a3338a9d5fdc9c1` |
| XMP 2005 年 6 月 | `/private/tmp/pdfx4-xmp-2005.pdf`、`/private/tmp/golem-pdfx4-normative/xmp-jun2005.pdf` | `6b37c443a46786488428fbf5fa4d0c4201a328670b3f98d4a5d9a07a4cff4fa0` |
| XML 1.0 第 3 版 | `/private/tmp/pdfx4-xml-2004.html` | `a267cc198fd30063f58d3e628ba09b80cd58ce247d4914b13f13f7c5ca054079` |
| RDF/XML 2004 | `/private/tmp/pdfx4-rdf-2004.html` | `bf66e513b03a27a3743e75b848a9a69a1b56e3911854ce47ce285d89584dfc4e` |

ICC の四つの写しを配布の URL に結び付けたのは表紙の版の記載と台帳の URL によるもので、配布元の写しとハッシュを照合していない。
T.81 の写しが台帳の挙げる [W3C の写し](https://www.w3.org/Graphics/JPEG/itu-t81.pdf) と同じファイルかも照合していない。

## 手元に無い写し

次の文書は手元に無く、表の URL から得られる。

| 文書 | 入手先 |
| --- | --- |
| ISO/IEC 10646 (2003 年版と追補 1〜7、2020 年版と追補 2 件) | 有償。[2003 年版](https://committee.iso.org/standard/39921.html)、[2020 年版](https://committee.iso.org/standard/76835.html)。無償の対応物は特定していない |
| T.81 Corrigendum 1 (01/04) | [ITU のページ](https://www.itu.int/rec/T-REC-T.81-200401-I!Cor1) |
| T.88 Amendment 1、その正誤 1、Amendment 2 | [ITU の T.88 の一覧](https://www.itu.int/rec/T-REC-T.88) |
| T.88 (08/18)、第 6.8 節の日付なしの読みのとき | [ITU の T.88 の一覧](https://www.itu.int/rec/T-REC-T.88) |
| T.801 Corrigendum 3 (01/05)、Amendment 2 (05/05)、Corrigendum 4 (05/06) | [ITU の T.801 の一覧](https://www.itu.int/rec/T-REC-T.801) |
| ICC.1:2004-10 の正誤反映前の本体 | [ICC1V42.pdf](https://archive.color.org/files/ICC1V42.pdf) |
| ICC.1:2004-10 の正誤表 | [ICC1-2004-10-Errata.doc](https://archive.color.org/files/ICC1-2004-10-Errata.doc) |
| ICC.1A:1999-04 | [ICC-1A_1999-04.PDF](https://archive.color.org/files/ICC-1A_1999-04.PDF) |
| Adobe Supplement、ExtensionLevel 5 | [Adobe の PDF](https://www.adobe.com/content/dam/cc1/en/devnet/pdf/pdfs/adobe_supplement_iso32000_1.pdf) |
| PDF Blend Modes: Addendum 1 | [printtechnologies.org の PDF](https://printtechnologies.org/standards/files/pdf-reference-1.6-addendum-blend-modes.pdf) |
| RFC 3629 | [RFC Editor の本文](https://www.rfc-editor.org/rfc/rfc3629.txt) |
| Namespaces in XML 1.0 第 1 版 | [W3C の 1999 年版](https://www.w3.org/TR/1999/REC-xml-names-19990114/) |
| Date and Time Formats | [W3C の 1998 年版](https://www.w3.org/TR/1998/NOTE-datetime-19980827) |
| XML 1.0 第 3 版と RDF/XML 2004 の正誤表 | [XML の正誤表](https://www.w3.org/XML/xml-V10-3e-errata)、[RDF Core の正誤表](https://www.w3.org/2001/sw/RDFCore/errata) |

## 残る問い

ISO/IEC 10646 の「最新版」を発行時と適用時のどちらで読むかは、golem-pdf ADR で決める。
ISO/IEC 14492 は、第 2 条の 2001 年版と第 6.8 節の日付なしの参照のどちらに従うかを、golem-pdf ADR で決める。
日付つきの参照に訂正票を含めるかは、ISO/IEC Directives Part 2 を確かめてから決める。
ISO 15076-1:2005 と ICC.1:2004-10 の正誤反映版の同一性は、ICC の正誤表と照合するまで「ほぼ同じ」の根拠にとどまる。
