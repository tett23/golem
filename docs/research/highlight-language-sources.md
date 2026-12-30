# コードの色分けの文法のもとにする資料

[root ADR 0856](../adr/0856-colour-code-with-peg-hs-grammars.md) の第二段で文法を書く言語ごとに、もとにできる公式の資料を調べた（2026-12-30）。
第一段の 26 言語の資料は、ADR の表にある。
対象は、今の色分けが持つ 195 件の定義から、第一段の 26 言語にあたる 31 件を除いた 164 件である。

色分けの道具の定義は、調べるときも開いていない。
「確かめ方」が「取得して確認」と「検索で URL を確認」の行は、資料があることを確かめた。
資料の全文は読んでいないので、予約語の一覧がそろうかは、文法を書くときに確かめる。

| 分け方 | 件数 |
| --- | ---: |
| 公式の仕様がある | 66 |
| 公式の文書がある | 84 |
| 予約語の一覧が公式の文書に無い | 5 |
| 言語ではない | 9 |

## 公式の仕様がある

| 名前 | 言語 | 資料 | 確かめ方 | 備考 |
| --- | --- | --- | --- | --- |
| `abc` | ABC 記譜法（楽譜のテキスト表記） | [The abc music standard（最新版への案内ページ。2.1 が 2011-12 の確定版）](https://abcnotation.com/wiki/abc:standard:v2.1) | 取得して確認 | wiki で current と表示 |
| `abnf` | ABNF（構文記述の記法） | [RFC 5234 (STD 68)、RFC 7405 で更新](https://www.rfc-editor.org/rfc/rfc5234) | 検索で URL を確認 |  |
| `actionscript` | ActionScript 3.0 | [ActionScript 3 Language Specification（Macromedia、Ecma の保管庫）](https://archives.ecma-international.org/2005/misc/as3lang.pdf) | 検索で URL を確認 | 予約語は Adobe の Learning ActionScript 3.0 にもある |
| `ada` | Ada | [Ada Reference Manual (Ada 2022) 第 2 章 Lexical Elements](https://ada-rapporteur-group.github.io/ARM/Ada_2022/RM-2.html) | 検索で URL を確認 |  |
| `asn1` | ASN.1 | [ITU-T X.680 (2008/11、2015/08、2021/02) 第 12 節 lexical items](https://www.itu.int/rec/T-REC-X.680-201508-S/en) | 検索で URL を確認 | 2015 年版のページに無料と明記。2021 年版のページは未確認 |
| `awk` | AWK | [POSIX.1-2024 (Issue 8) awk](https://pubs.opengroup.org/onlinepubs/9799919799/utilities/awk.html) | 検索で URL を確認 | gawk の拡張は GNU Awk マニュアルが別に要る |
| `commonlisp` | Common Lisp | [Common Lisp HyperSpec 第 2 章 Syntax](https://www.lispworks.com/documentation/HyperSpec/Body/02_.htm) | 検索で URL を確認 | ANSI 規格そのものは有料。HyperSpec は規格を元にした無料の公開版 |
| `csv` | CSV | [RFC 4180（Informational）](https://www.rfc-editor.org/rfc/rfc4180.txt) | 検索で URL を確認 | 標準ではなく現状の記述。ABNF がある |
| `curry` | Curry（関数型と論理型を合わせた言語） | [Curry Report 0.9.0 (2016-01-13)、付録 C.2 Lexicon](https://curry-lang.org/docs/report/curry-report.pdf) | 取得して確認 | PDF の本文を抜き出して節名を確認 |
| `d` | D | [D Language Specification, Lexical](https://dlang.org/spec/lex.html) | 検索で URL を確認 |  |
| `dart` | Dart | [Dart Programming Language Specification 5th ed. (2.10, 2021-04-09)、ECMA-408 4th ed.](https://www.dartlang.org/guides/language/specifications/DartLangSpec-v2.10.pdf) | 検索で URL を確認 | 2.10 より後の予約語は別に確かめる |
| `debiancontrol` | Debian の control ファイル | [Debian Policy Manual 4.7.4.1 第 5 章](https://www.debian.org/doc/debian-policy/ch-controlfields) | 検索で URL を確認 |  |
| `desktop` | freedesktop.org の Desktop Entry | [Desktop Entry Specification 1.5](https://specifications.freedesktop.org/desktop-entry/latest-single/) | 検索で URL を確認 |  |
| `dtd` | XML の DTD | [XML 1.0 (Fifth Edition), W3C](https://www.w3.org/TR/xml/) | 検索で URL を確認 |  |
| `eiffel` | Eiffel | [ECMA-367 2nd edition (2006-06)](https://www.ecma-international.org/wp-content/uploads/ECMA-367_2nd_edition_june_2006.pdf) | 検索で URL を確認 | 8.32 Lexical components。ISO/IEC 25436 と同文 |
| `email` | 電子メールのメッセージ | [RFC 5322](https://www.rfc-editor.org/rfc/rfc5322) | 検索で URL を確認 | MIME は別の RFC |
| `fortran-fixed` | Fortran 固定形式 | [J3/23-007r1（Fortran 2023 の草案、2023-06-13）](https://j3-fortran.org/doc/year/23/23-007r1.pdf) | 検索で URL を確認 | J3 の一覧ページを取得して確認。PDF は開いていない。規格本体 (ISO/IEC 1539-1) は有料 |
| `fortran-free` | Fortran 自由形式 | [J3/23-007r1（Fortran 2023 の草案、2023-06-13）](https://j3-fortran.org/doc/year/23/23-007r1.pdf) | 検索で URL を確認 | 同上 |
| `fsharp` | F# | [F# Language Specification 第 3 章 Lexical Analysis](https://fsharp.github.io/fslang-spec/lexical-analysis) | 検索で URL を確認 | PDF は 4.1 まで (fsharp.org/specs) |
| `glsl` | GLSL | [The OpenGL Shading Language 4.60](https://registry.khronos.org/OpenGL/specs/gl/GLSLangSpec.4.60.html) | 検索で URL を確認 | 3.5 Tokens、3.6 Keywords |
| `graphql` | GraphQL | [GraphQL Specification, September 2025 Edition, 2.1.5 Lexical Tokens](https://spec.graphql.org/September2025/) | 取得して確認 |  |
| `idl` | OMG IDL (CORBA) | [OMG IDL 4.2 (formal/18-01-05), 7.2 Lexical Conventions](https://www.omg.org/spec/IDL/4.2/PDF) | 検索で URL を確認 | 検索結果の本文中の URL。PDF は開いていない |
| `javadoc` | Javadoc の文書注釈 | [JavaDoc Documentation Comment Specification for the Standard Doclet (JDK 24)](https://docs.oracle.com/en/java/javase/24/docs/specs/javadoc/doc-comment-spec.html) | 検索で URL を確認 | 単独の言語ではなく注釈の中の記法 |
| `jsp` | Jakarta Server Pages | [Jakarta Server Pages 4.0](https://jakarta.ee/specifications/pages/4.0/jakarta-server-pages-spec-4.0) | 検索で URL を確認 | HTML と Java の規則も要る |
| `lex` | Lex/Flex | [POSIX.1-2024 (Issue 8) lex](https://pubs.opengroup.org/onlinepubs/9799919799/utilities/lex.html) | 検索で URL を確認 | 動作部は C。flex の拡張は flex のマニュアル |
| `literate-curry` | 文芸的 Curry | [Curry Report 0.9.0 第 10 章 Literate Programming](https://curry-lang.org/docs/report/curry-report.pdf) | 取得して確認 | curry の定義に重ねる |
| `literate-haskell` | 文芸的 Haskell | [Haskell 2010 Language Report 10.4 Literate comments](https://www.haskell.org/onlinereport/haskell2010/haskellch10.html) | 取得して確認 | haskell の定義に重ねる |
| `meson` | ビルド設定の言語 | [Meson Syntax (Grammar の節を含む)](https://mesonbuild.com/Syntax.html) | 取得して確認 | - |
| `metafont` | 字形の記述言語 | [The METAFONTbook の TeX 原稿 mfbook.tex (2021-02-05)](https://ctan.org/pkg/mfbook) | 検索で URL を確認 | 原稿は無料で読めるが、頒布と組版に制限がある。本文は取得できず未読 |
| `modula-3` | DEC SRC の言語 | [Modula-3 Language Definition (SRC Modula-3 3.6)](https://softwarepreservation.computerhistory.org/modula3/archive/DEC_SRC/release-3.6-html/m3defn/html/syntax.html) | 取得して確認 | - |
| `monobasic` | Mono の Visual Basic .NET | [Visual Basic Language Specification 11, Lexical Grammar](https://learn.microsoft.com/en-us/dotnet/visual-basic/reference/language-specification/lexical-grammar) | 取得して確認 | vbnc 固有の仕様ではない。vbnc は VB 8 相当で古い |
| `mustache` | テンプレート | [mustache(5)、mustache/spec 1.3.0](https://mustache.github.io/mustache.5.html) | 取得して確認 | - |
| `nim` | プログラミング言語 | [Nim Manual (Lexical Analysis)](https://nim-lang.org/docs/manual.html) | 取得して確認 | - |
| `ninja` | ビルドの記述 | [Ninja manual 1.13.1 (Lexical syntax)](https://ninja-build.org/manual.html) | 取得して確認 | - |
| `ocaml` | 関数型言語 | [The OCaml Manual 5.5, Lexical conventions](https://ocaml.org/manual/lex.html) | 取得して確認 | - |
| `odin` | システム言語 | [Odin's Grammar (Lexical Grammar)](https://odin-lang.org/spec/grammar/) | 取得して確認 | 旧 URL の docs/spec は転送のみ |
| `opencl` | OpenCL C | [OpenCL C Specification (unified, 3.0 系)](https://registry.khronos.org/OpenCL/specs/unified/html/OpenCL_C.html) | 取得して確認 | 土台は C99 |
| `orgmode` | Org の記法 | [Org Syntax (Worg)](https://orgmode.org/worg/org-syntax.html) | 取得して確認 | 公式の草案の扱い |
| `postscript` | ページ記述言語 | [PostScript Language Reference, third edition (Adobe)](https://ftp.math.utah.edu/u/ma/hohn/linux/PLRM.pdf) | 取得して確認 | 大学の写し。Adobe の原本の URL は確かめられず |
| `protobuf` | Protocol Buffers の定義 | [Protocol Buffers Language Specification (Proto3)](https://protobuf.dev/reference/protobuf/proto3-spec/) | 取得して確認 | 空白などの細部は不完全と自ら書く。proto2 と editions の仕様は別頁 |
| `r` | 統計の言語 | [The R Language Definition, 10 Parser](https://cran.r-project.org/doc/manuals/r-release/R-lang.html) | 取得して確認 | - |
| `racket` | Lisp 系の言語 | [The Racket Reference, The Reader](https://docs.racket-lang.org/reference/reader.html) | 取得して確認 | - |
| `relaxng` | XML のスキーマ (XML 形) | [RELAX NG Specification (OASIS, 2001-12-03)](https://relaxng.org/spec-20011203.html) | 取得して確認 | 字句は XML。要素名だけを足す |
| `relaxngcompact` | RELAX NG の短い書き方 | [RELAX NG Compact Syntax (OASIS, 2002-11-21)](https://relaxng.org/compact) | 取得して確認 | 字句の節あり |
| `rest` | reStructuredText | [reStructuredText Markup Specification (docutils)](https://docutils.sourceforge.io/docs/ref/rst/restructuredtext.html) | 取得して確認 | - |
| `rtf` | Rich Text Format | [RTF Specification 1.6 (Microsoft)、最終版は 1.9.1](https://msdn2.microsoft.com/library/aa140277) | 検索で URL を確認 | 1.9.1 の配布頁 https://www.microsoft.com/en-us/download/details.aspx?id=10725 は 403 で、今も取れるかは不明 |
| `sass` | Sass の字下げの書き方 | [Sass の仕様 spec/syntax.md](https://github.com/sass/sass/blob/main/spec/syntax.md) | 取得して確認 | 解説は https://sass-lang.com/documentation/syntax/ |
| `scala` | プログラミング言語 | [Scala Language Specification 3.4, Lexical Syntax](https://scala-lang.org/files/archive/spec/3.4/01-lexical-syntax.html) | 取得して確認 | 2.13 版も公開。3 系は作業中と自ら書く |
| `scheme` | Lisp 系の言語 | [R7RS small, 7.1.1 Lexical structure](https://small.r7rs.org/attachment/r7rs.pdf) | 取得して確認 | - |
| `scss` | Sass の CSS 風の書き方 | [Sass の仕様 spec/syntax.md](https://github.com/sass/sass/blob/main/spec/syntax.md) | 取得して確認 | 土台は CSS |
| `sed` | 行編集の命令 | [POSIX.1-2024, sed](https://pubs.opengroup.org/onlinepubs/9799919799/utilities/sed.html) | 取得して確認 | GNU の拡張は GNU sed のマニュアル |
| `sgml` | マークアップの規格 | [FIPS PUB 152 (ISO 8879-1986 の本文を収録)](https://nvlpubs.nist.gov/nistpubs/Legacy/FIPS/fipspub152.pdf) | 取得して確認 | ISO 版は有料。NIST の公開文書に生成規則まで入る |
| `sml` | Standard ML | [The Definition of Standard ML (Revised, 1997)](https://smlfamily.github.io/sml97-defn.pdf) | 取得して確認 | - |
| `sparql` | RDF の問い合わせ | [SPARQL 1.1 Query Language (W3C Recommendation, 2013), 19 Grammar](https://www.w3.org/TR/sparql11-query/) | 取得して確認 | 1.2 は草案 |
| `stan` | 統計モデルの言語 | [Stan Reference Manual (Comments, Variables)](https://mc-stan.org/docs/reference-manual/comments.html) | 取得して確認 | 予約名は https://mc-stan.org/docs/reference-manual/expressions.html の Variables の節 (検索の抜粋のみ) |
| `swift` | Apple の言語 | [The Swift Programming Language, Lexical Structure](https://github.com/swiftlang/swift-book/blob/main/TSPL.docc/ReferenceManual/LexicalStructure.md) | 取得して確認 | raw.githubusercontent.com の同じファイルで本文を確認 |
| `systemverilog` | ハードウェア記述言語 | [IEEE 1800-2023](https://standards.ieee.org/standard/1800-2023.html) | 検索で URL を確認 | IEEE GET Program で無料。入手に登録が要る可能性あり。本文は未読 |
| `tcl` | スクリプト言語 | [Tcl(n) 9.0, Summary of Tcl language syntax](https://www.tcl-lang.org/man/tcl9.0/TclCmd/Tcl.html) | 取得して確認 | 命令名は同じ場所の一覧 |
| `terraform` | HCL による基盤の設定 | [HCL Native Syntax Specification](https://github.com/hashicorp/hcl/blob/main/hclsyntax/spec.md) | 取得して確認 | ブロック名は https://developer.hashicorp.com/terraform/language/syntax/configuration ほか (検索のみ) |
| `tlaplus` | 仕様記述の言語 | [Specifying Systems (L. Lamport), 15 The Syntax of TLA+](https://lamport.azurewebsites.net/tla/book.html) | 取得して確認 | 案内の頁だけ取得し、15 章は検索の目次で確認。TLA+2 の追加は https://lamport.azurewebsites.net/tla/tla2.html (検索のみ) |
| `verilog` | ハードウェア記述言語 | [IEEE 1800-2023 (IEEE 1364-2005 を統合)](https://standards.ieee.org/standard/1800-2023.html) | 検索で URL を確認 | 1364-2005 の単体は有料。無料の 1800 で足りる見込み。本文は未読 |
| `vhdl` | ハードウェア記述言語 | [FIPS PUB 172-1 (IEEE 1076-1987 の本文を収録)](https://nvlpubs.nist.gov/nistpubs/Legacy/FIPS/fipspub172-1.pdf) | 取得して確認 | 1076-2008 と 2019 は有料。後の版で増えた予約語はここに無い |
| `xslt` | XML の変換 | [XSLT 3.0 (W3C Recommendation, 2017)](https://www.w3.org/TR/xslt-30/) | 取得して確認 | 式は XPath 3.1 https://www.w3.org/TR/xpath-31/ (検索のみ) |
| `xul` | Mozilla の画面記述 (XML) | [XML User Interface Language (XUL) 1.0](https://www-archive.mozilla.org/projects/xul/xul) | 取得して確認 | 廃れた技術の保存版。字句は XML |
| `yacc` | 構文解析器の生成 | [POSIX.1-2024, yacc (Lexical Structure of the Grammar)](https://pubs.opengroup.org/onlinepubs/9799919799/utilities/yacc.html) | 取得して確認 | 動作の中身は C |
| `zig` | システム言語 | [Zig Language Reference (master), Grammar と Keyword Reference](https://ziglang.org/documentation/master/) | 取得して確認 | 公式の文法が PEG の形で載る。「PEG 文法集を開かない」の決まりに当たるかは要判断。注釈、文字列、予約語の節だけでも書ける |

## 公式の文書がある

| 名前 | 言語 | 資料 | 確かめ方 | 備考 |
| --- | --- | --- | --- | --- |
| `agda` | Agda | [Agda User Manual, Lexical Structure](https://agda.readthedocs.io/en/latest/language/lexical-structure.html) | 検索で URL を確認 |  |
| `apache` | Apache HTTP Server の設定ファイル | [Apache HTTP Server 2.4, Configuration Files](https://httpd.apache.org/docs/2.4/configuring.html) | 検索で URL を確認 | ディレクティブ名は同じ文書の一覧から採る |
| `asciidoc` | AsciiDoc（軽量マークアップ） | [AsciiDoc Language Documentation](https://docs.asciidoctor.org/asciidoc/latest/) | 検索で URL を確認 | Eclipse の仕様は未批准で、この文書が現在の公式の定義 |
| `asp` | Classic ASP（VBScript を HTML に埋め込む） | [VBScript Language Reference（Microsoft Learn previous-versions）](https://learn.microsoft.com/en-us/previous-versions/d1wf56tt(v=vs.80)) | 検索で URL を確認 | <% %> は同じ Microsoft Learn の IIS 6.0 SDK「Creating Simple ASP Pages」に説明がある。HTML の規則も要る |
| `bibtex` | BibTeX の文献データベース | [BibTeXing (btxdoc)、Oren Patashnik](https://ctan.org/pkg/bibtex) | 検索で URL を確認 | 基本の .bib の形は LaTeX 本の付録 B が本体で、btxdoc はその更新。名前や @comment の細部は足りない可能性 |
| `boo` | Boo（.NET の Python 風言語） | [Boo wiki, Keywords with Examples](https://github.com/boo-lang/boo/wiki/Keywords-with-Examples) | 取得して確認 | 約 70 語の一覧がある。注釈と文字列は同じ wiki の Boo Primer と String Interpolation にある。保守が止まった wiki |
| `cabal` | Cabal のパッケージ記述 | [Cabal User Guide 3.12, Package Description](https://cabal.readthedocs.io/en/3.12/cabal-package-description-file.html) | 検索で URL を確認 | Field Syntax Reference の節がある |
| `changelog` | GNU 形式の ChangeLog | [GNU Coding Standards, Style of Change Logs](https://www.gnu.org/prep/standards/html_node/Style-of-Change-Logs) | 検索で URL を確認 | 字句の規則ではなく書式の説明 |
| `clojure` | Clojure | [Clojure Reference, The Reader](https://clojure.org/reader) | 検索で URL を確認 |  |
| `cmake` | CMake | [cmake-language(7)](https://cmake.org/cmake/help/v3.26/manual/cmake-language.7.html) | 検索で URL を確認 | 字句の文法が書いてある。コマンド名は cmake-commands(7) |
| `cobol` | COBOL | [GnuCOBOL Programmer's Guide](https://gnucobol.sourceforge.io/HTML/gnucobpg.html) | 検索で URL を確認 | ISO/IEC 1989:2023 は有料。予約語、注釈、リテラル、行の形の節がある |
| `coldfusion` | ColdFusion (CFML) | [Adobe Developing ColdFusion Applications, Reserved words in ColdFusion](https://helpx.adobe.com/coldfusion/developing-applications/the-cfml-programming-language/elements-of-cfml/reserved-words-in-coldfusion.html) | 検索で URL を確認 | タグ名は CFML Reference の一覧から採る。注釈の節は CFScript の説明にある |
| `context` | ConTeXt（TeX のマクロ集） | [ConTeXt Reference Manual (contextref)](https://www.sys.kth.se/docs/texlive/texmf-dist/doc/context/manuals/reference/en/contextref.pdf) | 検索で URL を確認 | URL は大学の複製。字句は TeX の規則に従う。コマンド一覧の付録がある |
| `crystal` | Crystal | [Crystal Language Reference, Syntax and semantics](https://crystal-lang.org/docs/syntax_and_semantics/) | 検索で URL を確認 | 予約語の一覧は同じ文書の Crystal for Rubyists にある |
| `djangotemplate` | Django テンプレート | [Django 文書, The Django template language](https://docs.djangoproject.com/en/4.0//ref/templates/language/) | 検索で URL を確認 | 検索で出た版は 4.0 まで。最新版の URL は未確認。タグの一覧は同じ文書の builtins |
| `dockerfile` | Dockerfile | [Dockerfile reference](https://docs.docker.com/reference/dockerfile) | 検索で URL を確認 |  |
| `dosbat` | Windows/DOS のバッチファイル | [Microsoft Learn, Windows commands](https://learn.microsoft.com/en-us/windows-server/administration/windows-commands/windows-commands) | 取得して確認 | コマンドの一覧 (rem、if、for、set、goto を含む)。引用と ^ の細かい規則は薄い |
| `dot` | Graphviz DOT | [Graphviz, DOT Language](https://graphviz.org/doc/info/lang.html) | 検索で URL を確認 | 文法と予約語と注釈がある |
| `doxygen` | Doxygen の文書注釈 | [Doxygen Manual, Special Commands と Documenting the code](https://www.doxygen.nl/manual/commands.html) | 検索で URL を確認 | 単独の言語ではなく注釈の中の記法 |
| `elixir-eex` | EEx テンプレート | [EEx モジュール文書](https://eex.hexdocs.pm/EEx.html) | 検索で URL を確認 | 中身は Elixir の規則が要る |
| `elixir-heex` | HEEx テンプレート (Phoenix) | [Phoenix.Component 文書 (LiveView 1.1)](https://phoenix-live-view.hexdocs.pm/Phoenix.Component.html) | 検索で URL を確認 | HTML と Elixir の規則も要る |
| `elixir` | Elixir | [Elixir, Syntax reference](https://elixir.hexdocs.pm/syntax-reference.html) | 検索で URL を確認 | 予約語の一覧がある |
| `erlang` | Erlang | [Erlang Reference Manual](https://www.erlang.org/doc/system/reference_manual.md) | 検索で URL を確認 | 予約語の一覧がある |
| `fasm` | flat assembler | [flat assembler 1.73 Programmer's Manual](https://flatassembler.net/docs.php?article=manual) | 取得して確認 | 命令、レジスタ、注釈、文字列、数の形がある |
| `gap` | GAP（計算代数） | [GAP Reference Manual 第 4 章 The Programming Language](https://docs.gap-system.org/doc/ref/chap4.html) | 検索で URL を確認 |  |
| `gd-script` | GDScript (Godot) | [Godot Docs, GDScript reference](https://docs.godotengine.org/en/stable/tutorials/scripting/gdscript/gdscript_basics.html) | 検索で URL を確認 |  |
| `gnuassembler` | GNU アセンブラ (gas) | [Using as, Syntax](https://sourceware.org/binutils/docs/as/Syntax.html) | 取得して確認 | 行の注釈の文字と命令名は CPU ごとに違う |
| `gpr` | GNAT のプロジェクトファイル | [GPR Reference Manual, Project File Language](https://docs.adacore.com/live/wave/gprbuild/html/gpr_reference/project_file_language.html) | 検索で URL を確認 |  |
| `groovy` | Groovy | [Apache Groovy, Syntax](https://docs.groovy-lang.org/next/html/documentation/core-syntax.html) | 検索で URL を確認 |  |
| `haml` | Haml | [Haml Reference](https://haml.info/docs/yardoc/file.REFERENCE.html) | 検索で URL を確認 | 中身は Ruby の規則が要る |
| `hamlet` | Yesod の Hamlet テンプレート | [Yesod Book, Shakespearean Templates](https://www.yesodweb.com/book/shakespearean-templates) | 検索で URL を確認 | 字句の規則としては薄い |
| `haxe` | Haxe | [Haxe Manual, Expressions（予約語 45 語）](https://haxe.org/manual/expression.html) | 取得して確認 | 注釈の形は規則としての記述が見つからず、マニュアルの例にだけ出る |
| `ini` | INI 設定ファイル | [Microsoft Learn, GetPrivateProfileString / GetPrivateProfileSection](https://learn.microsoft.com/en-us/windows/win32/api/winbase/nf-winbase-getprivateprofilestring) | 検索で URL を確認 | 正式な仕様は無い。節、キー、; の注釈は書いてある。# の注釈は方言 |
| `j` | J（配列言語） | [J Dictionary, Alphabet and Words](https://www.jsoftware.com/help/dictionary/dict1.htm) | 検索で URL を確認 |  |
| `jinja` | Jinja テンプレート | [Jinja, Template Designer Documentation](https://jinja.palletsprojects.com/templates/) | 検索で URL を確認 |  |
| `jira` | Jira の wiki 記法 | [Atlassian, Jira Cloud text editor formatting](https://confluence.atlassian.com/display/JIRAKB/Jira+Cloud+text+editor+formatting) | 検索で URL を確認 | 検索結果の要約では記法が載るが、2026-12-30 の取得ではログイン画面へ転送され、本文を確認できない |
| `julia` | Julia | [Julia Documentation, Essentials の Keywords と Punctuation](https://docs.julialang.org/en/v1/base/base/) | 取得して確認 | 注釈は base/punctuation にある |
| `k` | K（名前だけでは Kx の配列言語か K Framework か決まらない） | [K Reference Manual 2.0 (Kx Systems, 1998) / K User Manual (K Framework)](https://archive.org/download/kmanuals/kreflite.pdf) | 検索で URL を確認 | 配列言語なら第三者が上げた K-Lite 版の複製だけで、k4 の公開文書は見つからない。K Framework の側は検索では複製 https://kcatma.github.io/k/docs/user_manual/ だけを確認 |
| `lilypond` | LilyPond（楽譜） | [LilyPond Notation Reference](https://lilypond.org/doc/v2.26/Documentation/notation/) | 検索で URL を確認 | 文法は Contributor's Guide の付録 A LilyPond grammar。注釈の形は公式ページでは未確認 |
| `llvm` | LLVM IR | [LLVM Language Reference Manual](https://releases.llvm.org/3.6.1/docs/LangRef.html) | 検索で URL を確認 | 検索で出たのは旧版。現行は llvm.org/docs/LangRef.html と要約にあるが、開いていない |
| `m4` | m4 | [GNU M4 1.4.19 Manual, Lexical and syntactic conventions](https://www.gnu.org/software/m4/manual/html_node/Syntax.html) | 検索で URL を確認 |  |
| `makefile` | Makefile | [GNU Make Manual 0.77 (4.4.1)](https://www.gnu.org/software/make/manual/make.html) | 検索で URL を確認 | POSIX の make は別にある（URL は未確認） |
| `mandoc` | man ページの roff/mdoc 記法 | [OpenBSD roff(7)、mdoc(7)](https://man.openbsd.org/roff) | 検索で URL を確認 |  |
| `mathematica` | Wolfram Language | [Wolfram Language, Input Syntax](https://reference.wolfram.com/language/tutorial/InputSyntax.html) | 検索で URL を確認 | 組み込み関数の名前は別の一覧から採る |
| `matlab` | 数値計算の言語 | [MATLAB Help: Add Comments to Code、iskeyword、Text in String and Character Arrays](https://www.mathworks.com/help/matlab/matlab_prog/comments.html) | 検索で URL を確認 | 直接の取得は 403。予約語は https://ch.mathworks.com/help/matlab/ref/iskeyword.html 、文字列は https://ch.mathworks.com/help/matlab/matlab_prog/creating-character-arrays.html |
| `maxima` | 数式処理の言語 | [Maxima 5.49.0 Manual (Expressions, Identifiers, Strings, Comments)](https://maxima.sourceforge.io/docs/manual/Expressions.html) | 取得して確認 | 予約語はマニュアルに一覧があるかを未確認 |
| `mediawiki` | MediaWiki の wikitext | [Help:Formatting ほか mediawiki.org のヘルプ](https://www.mediawiki.org/wiki/Help:Formatting) | 検索で URL を確認 | 完全な文法は無い。公式は互換の基準を parser tests とする。見た目に要る記法はヘルプで足りる見込み |
| `mermaid` | 図の記述言語 | [Mermaid Diagram Syntax (v13.0.0)](https://mermaid.js.org/intro/syntax-reference.html) | 取得して確認 | 図の種類ごとに頁が分かれ、予約語の全一覧は未確認 |
| `mips` | MIPS のアセンブリ | [Assemblers, Linkers, and the SPIM Simulator (J. Larus) と MIPS32 Instruction Set Manual (MD00086 Rev 6.06)](https://pages.cs.wisc.edu/~larus/HP_AppA.pdf) | 取得して確認 | 構文は SPIM 作者の文書、命令名は https://www.ece.lsu.edu/ee4720/doc/mips32-r6-2a.pdf (検索のみ、大学の写し)。mips.com の原本には届いていない |
| `modula-2` | Wirth の言語 | [GNU Modula-2 マニュアル (EBNF of GNU Modula-2)](https://gcc.gnu.org/onlinedocs/gm2/EBNF.html) | 取得して確認 | 予約語は EBNF から拾える。注釈と文字列の形は未確認。Wirth の 1980 年の報告は https://www.research-collection.ethz.ch/bitstream/handle/20.500.11850/68683/eth-3135-01.pdf (検索のみ、自動の取得では本文を取れない)。ISO 10514 は有料 (記憶) |
| `nasm` | x86 のアセンブラー | [NASM Manual 第 3 章](https://nasm.us/doc/nasm03.html) | 取得して確認 | 命令の一覧は同じマニュアルの付録 |
| `nginx` | nginx の設定ファイル | [Beginner's Guide とディレクティブの索引](https://nginx.org/en/docs/beginners_guide.html) | 取得して確認 | 引用符の規則は薄い。索引は https://docs.nginx.com/nginx/directives (検索のみ) |
| `nix` | パッケージ記述の言語 | [Nix Reference Manual 2.35 (Syntax, Identifiers)](https://nix.dev/manual/nix/2.35/language/syntax) | 取得して確認 | 予約語は https://nix.dev/manual/nix/2.35/language/identifiers |
| `noweb` | 文芸的プログラミングの記法 | [noweb の公式ページと Hacker's Guide (N. Ramsey)](https://www.cs.tufts.edu/~nr/noweb/guide.html) | 取得して確認 | 記号は少ない。コードと文書の中身は別の言語 |
| `objectivec` | C の拡張 | [The Objective-C Programming Language (Apple、2013 年に退役) と Clang の Objective-C Literals](https://clang.llvm.org/docs/ObjectiveCLiterals.html) | 取得して確認 | 退役の知らせは https://developer.apple.com/library/archive/documentation/Cocoa/Conceptual/ObjectiveC/History/revisionObjectiveC.html (取得済み)。Apple の文法の付録の現在の URL は見つからない。土台は C の規格 |
| `objectivecpp` | Objective-C と C++ の混在 | [Clang の Objective-C Literals (Objective-C++ の記述を含む)](https://clang.llvm.org/docs/ObjectiveCLiterals.html) | 取得して確認 | 独自の仕様は無い。objectivec と C++ の合わせ |
| `ocamllex` | OCaml の字句解析器の生成 | [The OCaml Manual 5.5, Lexer and parser generators](https://ocaml.org/manual/lexyacc.html) | 取得して確認 | - |
| `ocamlyacc` | OCaml の構文解析器の生成 | [The OCaml Manual 5.5, Lexer and parser generators](https://ocaml.org/manual/lexyacc.html) | 取得して確認 | ocamllex と同じ章 |
| `octave` | 数値計算の言語 | [GNU Octave 11.3 マニュアル (Keywords, Comments)](https://docs.octave.org/latest/Keywords.html) | 取得して確認 | 注釈は https://docs.octave.org/latest/Single-Line-Comments.html と Block-Comments.html (取得済み) |
| `pascal` | Pascal | [Free Pascal Reference guide 3.2.4, Pascal Tokens](https://docs.freepascal.org/daily/doc/ref/refch1.html) | 取得して確認 | ISO 7185 が無料で読めるかは未確認 |
| `perl` | Perl 5 | [perlsyn, perlop, perldata, perlfunc](https://perldoc.perl.org/perlop) | 取得して確認 | 完全な字句解析は公式文書だけでは決まらない。引用形の演算子と予約語は書いてある |
| `pike` | プログラミング言語 | [Pike Reference Manual, 33. Pike BNF (9.0)](https://pike.lysator.liu.se/docs/man/chapter_33.html) | 取得して確認 | 自ら「規範の文法ではない」と書く。注釈は同マニュアルの Preprocessor の章 (検索のみ) |
| `povray` | 光線追跡の場面記述 | [POV-Ray 3.7 Reference, Language Basics](https://www.povray.org/documentation/view/3.70/226) | 検索で URL を確認 | 本文は MIT の写し https://web.mit.edu/povray_v3.7.0a/share/doc/povray-3.7/html/r3_3.html で確認。予約語の一覧あり |
| `prolog` | 論理型言語 | [SWI-Prolog Manual (Syntax) と SICStus Prolog マニュアル (Tokens)](https://www.swi-prolog.org/pldoc/man?section=syntax) | 取得して確認 | SICStus は https://www.complang.tuwien.ac.at/sicstus/sicstus_42.html (取得済み)。ISO 13211-1 は有料で、訂正票だけ無料 |
| `pure` | 項書き換えの言語 (A. Gräf) | [The Pure Manual (Lexical Matters)](https://agraef.github.io/pure-docs/pure.html) | 取得して確認 | 字句の節に予約語と注釈がある |
| `purebasic` | 商用の BASIC | [PureBasic Documentation, General Syntax Rules](https://www.purebasic.com/documentation/reference/general_rules.html) | 取得して確認 | 予約語は各章に散る。一覧は自分で拾う |
| `purescript` | Haskell 風の言語 | [purescript/documentation, language/Syntax.md](https://github.com/purescript/documentation/blob/master/language/Syntax.md) | 取得して確認 | 予約語の一覧は見当たらない。薄い側の manual |
| `q` | kdb+ の言語 (Kx) | [kdb+ and q documentation, Syntax と Reference card](https://code.kx.com/q/basics/syntax/) | 取得して確認 | 予約語は https://code.kx.com/q/ref/ |
| `qml` | Qt の画面記述 | [Qt 6, QML Syntax Basics と QML Object Attributes](https://doc.qt.io/qt-6/qtqml-syntax-basics.html) | 取得して確認 | 式の部分は ECMAScript |
| `quarto` | Markdown に実行コードを混ぜる記法 | [Quarto, Execution Options ほか](https://quarto.org/docs/computations/execution-options) | 取得して確認 | Markdown と埋め込み言語の合わせ。土台は Pandoc の Markdown |
| `raku` | 旧 Perl 6 | [Raku Documentation, Syntax と Quoting](https://docs.raku.org/language/syntax) | 取得して確認 | 引用は https://docs.raku.org/language/quoting (検索のみ) |
| `rdoc` | Ruby の文書の記法 | [RDoc Markup Reference (Ruby 3.4)](https://docs.ruby-lang.org/en/3.4/RDoc/MarkupReference.html) | 取得して確認 | - |
| `rhtml` | HTML に Ruby を埋める ERB | [Ruby の ERB クラスの文書](https://docs.ruby-lang.org/en/master/ERB.html) | 取得して確認 | HTML と Ruby の合わせ |
| `rmarkdown` | R を埋めた Markdown | [R Markdown: The Definitive Guide, 2.6](https://pkg.yihui.org/rmarkdown-book/r-code) | 取得して確認 | 作者による本。土台は Pandoc の Markdown |
| `roff` | troff 系の組版言語 | [groff(7) (GNU roff の言語リファレンス)](https://man7.org/linux/man-pages/man7/groff.7.html) | 取得して確認 | gnu.org の本体は取得が 403 |
| `sas` | 統計の言語 | [SAS 9.4 Language Reference: Concepts, Words in the SAS Language](https://support.sas.com/documentation/cdl/en/lrcon/65287/HTML/default/p1qge1g4ytqq41n1e8x8s7ugmyst.htm) | 取得して確認 | 字句の節あり。文とプロシージャの名前は別冊 |
| `sci` | Scilab | [Scilab Help 2026.0.1, Scilab keywords](https://help.scilab.org/docs/2026.0.1/en_US/comments.html) | 取得して確認 | sci を Scilab と読んだ |
| `stata` | 統計の言語 | [Stata Programming Reference Manual, comments ほか](https://www.stata.com/manuals/pcomments.pdf) | 取得して確認 | 引用は https://www.stata.com/manuals/pmacro.pdf (検索のみ)。命令名の一覧は自分で拾う |
| `tcsh` | C シェルの後継 | [tcsh(1) マニュアル (Lexical structure)](https://man.freebsd.org/cgi/man.cgi?query=csh) | 取得して確認 | FreeBSD が置く写し |
| `texinfo` | GNU の文書の記法 | [GNU Texinfo manual, @-Command List](https://www.gnu.org/software/emacs/manual/html_node/texinfo/Command-List.html) | 検索で URL を確認 | gnu.org は自動の取得が 403 になることがある |
| `textile` | 軽いマークアップ | [Textile Markup Language Documentation](https://textile-lang.com/) | 取得して確認 | 注釈は https://textile-lang.com/doc/textile-comments (検索のみ) |
| `typst` | 組版の言語 | [Typst Reference, Syntax](https://typst.app/docs/reference/syntax/) | 取得して確認 | 予約語は構文の表から拾う |
| `vue` | Vue の単一ファイル部品 | [Vue SFC Syntax Specification と Template Syntax](https://vuejs.org/api/sfc-spec) | 取得して確認 | HTML、CSS、JavaScript の合わせ |
| `xorg` | X サーバーの設定 | [xorg.conf(5) (X11R7.5)](https://xorg.freedesktop.org/archive/X11R7.5/doc/man/man5/xorg.conf.5.html) | 取得して確認 | 新しい版は https://man.archlinux.org/man/xorg.conf.5.en.txt (取得済み) |

## 予約語の一覧が公式の文書に無い

| 名前 | 言語 | 資料 | 確かめ方 | 備考 |
| --- | --- | --- | --- | --- |
| `ats` | ATS (ATS2) | [Introduction to Programming in ATS](https://ats-lang.sourceforge.net/DOCUMENT/INT2PROGINATS/HTML/book1.html) | 検索で URL を確認 | 注釈 4 種と文字列は書いてあるが、予約語の一覧が見つからない。例文から拾えるが網羅は保証できない |
| `coffee` | CoffeeScript | [CoffeeScript 2 公式文書](https://coffeescript.org/) | 取得して確認 | 注釈、文字列、ブロック正規表現は書いてあるが、予約語の一覧が無い。説明から拾えるが網羅は保証できない |
| `elm` | Elm | [Elm Syntax (elm-lang.org)](https://elm-lang.org/docs/syntax) | 検索で URL を確認 | 注釈とリテラルは書いてあるが、予約語の一覧が見つからない。例文から拾えるが網羅は保証できない |
| `gleam` | Gleam | [The Gleam Language Tour](https://tour.gleam.run/everything/) | 取得して確認 | 注釈、文字列、数は書いてあるが、予約語の一覧が無い。将来用の予約語 7 つは v0.33 の告知にある |
| `idris` | Idris | [Idris 2 文書, Reference](https://idris2.readthedocs.io/en/latest/reference/strings.html) | 検索で URL を確認 | 注釈、文字列、プラグマは書いてあるが、予約語の一覧が見つからない |

## 言語ではない

| 名前 | 言語 | 資料 | 確かめ方 | 備考 |
| --- | --- | --- | --- | --- |
| `alert` | 注釈の中の TODO、FIXME などの印 | なし | 記憶（未確認） | 名前からの判断。検索していない |
| `comments` | 注釈の部品（ほかの定義が取り込むもの） | なし | 記憶（未確認） | 名前からの判断。検索していない |
| `default` | 既定（色分けなし）の定義 | なし | 記憶（未確認） | 名前からの判断。検索していない |
| `doxygenlua` | Lua の注釈に Doxygen の記法を使う変種 | [なし（コマンドは Doxygen Manual）](https://www.doxygen.nl/manual/config.html) | 検索で URL を確認 | Doxygen の対応言語の一覧に Lua が無く、Lua 用の注釈の形を定めた公式文書は見つからない |
| `gcc` | C/C++ への GCC の拡張（C、C++ の定義の部品） | [GCC Manual, C Extensions](https://gcc.gnu.org/onlinedocs/gcc/Attribute-Syntax.html) | 検索で URL を確認 | 拡張の語は GCC のマニュアルから採れる |
| `logfile` | 各種のログ | なし | 記憶（未確認） | 道具の出力。名前からの判断。検索していない |
| `modelines` | 編集ソフトの設定を注釈に書く印 | - | 記憶（未確認） | ほかの定義の部品。名前からの判断 |
| `spdx-comments` | 注釈の中の SPDX の印 | [SPDX 2.3 Annex H](https://spdx.github.io/spdx-spec/v2.3/file-tags) | 検索で URL を確認 | ほかの定義の部品。印の形は公式の仕様にある |
| `todo` | 注釈の中の TODO や FIXME の印 | - | 記憶（未確認） | ほかの定義の部品。名前からの判断 |
