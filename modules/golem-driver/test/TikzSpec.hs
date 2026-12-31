-- | Integration tests for TikZ drawings in PDF and HTML/EPUB outputs (root ADR 0642, 0690, 0692, 0701).
module TikzSpec (tikzTests) where

import Data.ByteString qualified as BS
import Data.ByteString.Char8 qualified as BC
import Data.Char (toUpper)
import Data.List (groupBy, isSuffixOf)
import Data.Set qualified as Set
import Data.Text (Text)
import Data.Text qualified as T
import Data.Text.Encoding qualified as TE
import Golem.Driver
import Golem.Preflight.View (PageView (..), View (..))
import Golem.Syntax (Diagnostic (..), DiagnosticCode (..), Fact (..), Profile (..), Severity (..), SrcSpan (..))
import PdfSpec (fontResources)
import Support
import System.Directory (copyFile, createDirectoryIfMissing, doesFileExist, listDirectory)
import System.FilePath ((</>))
import System.IO.Temp (withSystemTempDirectory)
import Test.Tasty
import Test.Tasty.HUnit
import Text.Printf (printf)

tikzTests :: TestTree
tikzTests =
  testGroup
    "TikZ drawings integration (root ADR 0642, 0690, 0692, 0701)"
    [ testCase "root ADR 0642 I3, I4, I5, I7: PDF DeviceCMYK, page-local ExtGState opacity, text layer, Figure structure, and [tikz.styles]"
        $ withTikzBook
          [ "[tikz.styles]",
            "mybox = \"draw=red!50, fill={cmyk:cyan,0;magenta,0;yellow,0;black,1}\""
          ]
          ( T.unlines
              [ "# 第一章",
                "",
                "@math",
                "```tikz alt=\"不透明度の図\"",
                "\\fill[opacity=0.5, blue] (0,0) rectangle (1,1);",
                "\\node at (0.5,0.5) {$x$ と A};",
                "```",
                "",
                "@math",
                "```tikz alt=\"黒箱\"",
                "\\draw[mybox] (0,0) rectangle (1,1);",
                "```",
                "",
                "@page-break",
                "",
                "二ページ目の本文です。"
              ]
          )
        $ \dir -> do
          r <- build (defaultOptions dir) {optTargets = Just [TargetPdf], optFonts = realProvider}
          [d | d <- brDiagnostics r, diagSeverity d == Error] @?= []
          pdfPath <- findPdf "build/pdf/" (brWritten r)
          pdfRaw <- BS.readFile pdfPath
          -- I3, I4: ExtGState ca/CA 0.5 is emitted on page 1 only, with no transparency group
          assertBool "pdf has ExtGState with /ca 0.5" ("/ca 0.5" `BS.isInfixOf` pdfRaw)
          assertBool "pdf has ExtGState with /CA 0.5" ("/CA 0.5" `BS.isInfixOf` pdfRaw)
          assertBool "pdf has no transparency group" (not ("/Type /Group" `BS.isInfixOf` pdfRaw))
          streams <- pageContents pdfRaw
          let gsStreams = filter ("/GsAlpha5000 gs" `BS.isInfixOf`) streams
              joined = BS.concat streams
          assertBool ("expected at least 2 pages, got " <> show (length streams)) (length streams >= 2)
          assertBool ("expected exactly 1 page with GsAlpha5000 gs, got " <> show (length gsStreams)) (length gsStreams == 1)
          -- I7: DeviceCMYK (0 0 0 1 k for black-only fill)
          assertBool "black fill uses 0 0 0 1 k" ("0 0 0 1 k" `BS.isInfixOf` joined)
          -- I5: text layer contains glyphs (Tj) for node text
          assertBool "node text drawn as PDF glyphs" (" Tj" `BS.isInfixOf` joined)
          -- Figure structure without Formula for TikZ math nodes
          length (occurrences "/S /Figure" pdfRaw) @?= 2
          length (occurrences "/S /Formula" pdfRaw) @?= 0,
      testCase "root ADR 0828 A3: figure and labels precede the caption and following body in PDF content" $
        withTikzBook [] (T.unlines ["# 第一章", "", "図の前。", "", "@math", "```tikz alt=\"説明\" caption=\"キャプション\"", "\\node at (0,0) {EnergyLabel};", "```", "", "図の後。"]) $ \dir -> do
          pdf <- pdfOf dir
          streams <- pageContents pdf
          let roles = [role | stream <- streams, line <- BC.lines stream, [role, "<<", "/MCID", _, ">>", "BDC"] <- [BC.words line], role `elem` ["/H1", "/P", "/Figure", "/Caption"]]
              (beforeFigure, fromFigure) = break (== "/Figure") roles
              afterFigure = drop 1 fromFigure
              (beforeCaption, fromCaption) = break (== "/Caption") afterFigure
          assertBool (show roles) ("/H1" `elem` beforeFigure && "/P" `elem` beforeFigure)
          assertBool (show roles) (not (null fromCaption) && "/P" `notElem` beforeCaption && "/P" `elem` drop 1 fromCaption)
          assertBool "the figure label has a replacement text in the structure" ("/ActualText (EnergyLabel)" `BS.isInfixOf` pdf),
      testCase "root ADR 0642 I6, ADR 0701 I4: HTML SVG output deduplicates identical figures and outlines glyphs"
        $ withTikzBook
          []
          ( T.unlines
              [ "# 第一章",
                "",
                "@math",
                "```tikz alt=\"線1\"",
                "\\draw (0,0) -- (2,0);",
                "```",
                "",
                "@math",
                "```tikz alt=\"線1\"",
                "\\draw (0,0) -- (2,0);",
                "```",
                "",
                "@math",
                "```tikz alt=\"数式ノード\"",
                "\\node at (0,0) {$x$};",
                "```"
              ]
          )
        $ \dir -> do
          r <- build (defaultOptions dir) {optTargets = Just [TargetHtml], optFonts = realProvider}
          [d | d <- brDiagnostics r, diagSeverity d == Error] @?= []
          let svgDir = dir </> "build/html/images/golem-tikz"
          svgs <- filter (".svg" `isSuffixOf`) <$> listDirectory svgDir
          length svgs @?= 2
          contents <- mapM (\f -> TE.decodeUtf8 <$> BS.readFile (svgDir </> f)) svgs
          let lineSvgs = [c | c <- contents, "<desc>線1</desc>" `T.isInfixOf` c]
          case lineSvgs of
            [s] -> length (T.breakOnAll "<path " s) @?= 1
            other -> assertFailure ("expected 1 line svg, got " <> show (length other))
          let mathSvgs = [c | c <- contents, "<desc>数式ノード</desc>" `T.isInfixOf` c]
          case mathSvgs of
            [s] -> assertBool "math node outlined as <path>" ("<path " `T.isInfixOf` s)
            other -> assertFailure ("expected 1 math svg, got " <> show (length other)),
      testCase "root ADR 0690, 0692: tikzcd double lines and named endpoints build in PDF and HTML"
        $ withTikzBook
          []
          ( T.unlines
              [ "# 圏論",
                "",
                "@math",
                "```tikz alt=\"自然変換\"",
                "\\begin{tikzcd}",
                "A \\ar[r, bend left=30, \"F\", \"\"{name=U, below}]",
                "  \\ar[r, bend right=30, \"G\"', \"\"{name=D, above}]",
                "& B",
                "\\ar[Rightarrow, from=U, to=D, \"\\alpha\"]",
                "\\ar[equal, from=U, to=D]",
                "\\end{tikzcd}",
                "```"
              ]
          )
        $ \dir -> do
          r <- build (defaultOptions dir) {optTargets = Just [TargetPdf, TargetHtml], optFonts = realProvider}
          [d | d <- brDiagnostics r, diagSeverity d == Error] @?= []
          _ <- findPdf "build/pdf/" (brWritten r)
          svgs <- filter (".svg" `isSuffixOf`) <$> listDirectory (dir </> "build/html/images/golem-tikz")
          length svgs @?= 1,
      testCase "root ADR 0794 I6: golem preflight gives a TikZ picture no G09008 and no G09018"
        $ withTikzBook
          []
          ( T.unlines
              [ "# 図",
                "",
                "@math",
                "```tikz alt=\"線\"",
                "\\draw[line width=0.1pt] (0,0) -- (1,0);",
                "```"
              ]
          )
        $ \dir -> do
          p <- preflight (defaultPreflightOptions dir) {poFonts = realProvider}
          v <- maybe (assertFailure (show (prDiagnostics p))) pure (prView p)
          length (concatMap pvImages (vwPages v)) @?= 1
          [d | d <- prDiagnostics p, diagCode d `elem` map DiagnosticCode ["G09008", "G09018"]] @?= [],
      testCase "root ADR 0642: TikZ diagnostics stop output and report exact codes"
        $ withTikzBook
          []
          ( T.unlines
              [ "# エラー",
                "",
                "@math",
                "```tikz alt=\"誤り\"",
                "\\foo (0,0);",
                "\\draw[color={rgb:red,1}] (0,0) -- (1,0);",
                "```"
              ]
          )
        $ \dir -> do
          r <- build (defaultOptions dir) {optTargets = Just [TargetPdf, TargetHtml], optFonts = realProvider}
          let codes = [diagCode d | d <- brDiagnostics r, diagSeverity d == Error]
          assertBool ("expected G08811 in " <> show codes) (DiagnosticCode "G08811" `elem` codes)
          assertBool ("expected G08815 in " <> show codes) (DiagnosticCode "G08815" `elem` codes)
          pdfExists <- doesFileExist (dir </> "build/pdf/book.pdf")
          assertBool "PDF should not be published on error" (not pdfExists),
      testCase "root ADR 0885 I2: a style that has ended is an error with the place of its definition"
        $ withTikzBook
          []
          (T.unlines ["# 誤り", "", "@math", "```tikz alt=\"誤り\"", "\\foreach \\x in {1,2} {", "  \\tikzset{edge/.style={line width=3pt}}", "  \\draw[edge] (\\x,0) -- (\\x,1);", "}", "\\draw[edge] (3,0) -- (3,1);", "```"])
        $ \dir -> do
          r <- build (defaultOptions dir) {optTargets = Just [TargetPdf], optFonts = realProvider}
          source <- BS.readFile (dir </> "ch01.gm")
          let at (SrcSpan _ s e) = T.strip (TE.decodeUtf8 (BS.take (e - s) (BS.drop s source)))
          [(diagCode d, at (diagSpan d), [(at sp, what) | (sp, what) <- diagRelated d]) | d <- brDiagnostics r, diagSeverity d == Error]
            @?= [(DiagnosticCode "G08812", "\\draw[edge] (3,0) -- (3,1);", [("\\tikzset{edge/.style={line width=3pt}}", "この定義は、書いた \\foreach の一回、scope、axis の中だけで適用されます")])],
      testCase "root ADR 0639: an error of a formula in a node is the error of a formula, where it is written, once in a loop"
        $ withTikzBook
          []
          (T.unlines ["# 誤り", "", "@math", "```tikz alt=\"誤り\"", "\\node {$x$ $\\nosuch$};", "\\foreach \\x in {1,2} { \\node at (\\x,0) {$\\color$}; \\node at (\\x,1) {$\\other_\\x$}; }", "```", "", "[math alt=\"図\": \\tikz \\node {$\\nosuch$};]"])
        $ \dir -> do
          r <- build (defaultOptions dir) {optTargets = Just [TargetPdf], optFonts = realProvider}
          source <- BS.readFile (dir </> "ch01.gm")
          let at (SrcSpan _ s e) = TE.decodeUtf8 (BS.take (e - s) (BS.drop s source))
          [(diagCode d, at (diagSpan d)) | d <- brDiagnostics r, diagSeverity d == Error]
            @?= [(DiagnosticCode "G02802", "\\node {$x$ $\\nosuch$};"), (DiagnosticCode "G02802", "\\nosuch"), (DiagnosticCode "G02802", "\\nosuch"), (DiagnosticCode "G02803", "\\color")],
      testCase "root ADR 0884 I1: a definition in a node is for its own formula, and a macro of [math.macros] with arguments is for all of them"
        $ withTikzBook
          ["[math.macros]", "pair = \"\\\\langle #1,#2\\\\rangle\""]
          (T.unlines ["# 範囲", "", "[math: \\newcommand{\\b}{x}\\b]", "", "@math", "```tikz alt=\"範囲\"", "\\node {$\\newcommand{\\a}{x}\\a$ $\\pair{a}{b}$};", "\\node at (1,0) {$\\a$};", "\\node at (2,0) {$\\b$};", "\\node at (3,0) {$y {\\newcommand{\\c}{x}\\c}$};", "```"])
        $ \dir -> do
          r <- build (defaultOptions dir) {optTargets = Just [TargetPdf], optFonts = realProvider}
          source <- BS.readFile (dir </> "ch01.gm")
          let at (SrcSpan _ s e) = TE.decodeUtf8 (BS.take (e - s) (BS.drop s source))
          [(diagCode d, at (diagSpan d), length (diagRelated d)) | d <- brDiagnostics r, diagSeverity d == Error]
            @?= [(DiagnosticCode "G02802", "\\a", 0), (DiagnosticCode "G02802", "\\b", 0), (DiagnosticCode "G02829", "\\newcommand", 0)],
      testCase "root ADR 0806 I4: \\ce in a node is the formula it is elsewhere, and what it cannot read is G02826 there" $ do
        let page node para = withTikzBook [] (T.unlines ["# 化学式", "", "@math", "```tikz alt=\"化学式\"", "\\node {$" <> node <> "$};", "```", "", para]) $ \dir -> do
              r <- build (defaultOptions dir) {optTargets = Just [TargetPdf], optFonts = realProvider}
              source <- BS.readFile (dir </> "ch01.gm")
              let at (SrcSpan _ s e) = TE.decodeUtf8 (BS.take (e - s) (BS.drop s source))
                  errors = [(diagCode d, at (diagSpan d)) | d <- brDiagnostics r, diagSeverity d == Error]
              contents <- if null errors then findPdf "build/pdf/" (brWritten r) >>= BS.readFile >>= pageContents else pure []
              pure (errors, contents)
        written <- page "\\ce{H2O}" "[math: \\ce{H2O}]"
        byHand <- page "\\mathrm{H}_2\\mathrm{O}" "[math: \\mathrm{H}_2\\mathrm{O}]"
        fst written @?= []
        length (snd written) @?= 1
        assertBool "the pages have the same glyphs at the same places" (drawingLines (snd written) == drawingLines (snd byHand))
        page "\\ce{NO_x}" "本文" >>= \r -> fst r @?= [(DiagnosticCode "G02826", "x")],
      testCase "docs/adr/0081: a character of a picture without a glyph is G08100 with that character"
        $ withTikzBook
          []
          (T.unlines ["# 欠けた字", "", "@math", "```tikz alt=\"欠けた字\"", "\\node {a⁻ $\\text{b₍}$};", "```", "", "[math: \\text{c₎}]"])
        $ \dir -> do
          r <- build (defaultOptions dir) {optTargets = Just [TargetPdf], optFonts = realProvider}
          [f | d <- brDiagnostics r, diagCode d == DiagnosticCode "G08100", ("code-point", FactText f) <- diagFacts d] @?= ["U+207B", "U+208D", "U+208E"],
      testCase "root ADR 0804 I4: the colour of a node is that of its type and its formula, in PDF and in SVG" $
        withTikzBook [] ("# 図\n\n" <> picture "\\node[red] {Aあ $\\frac{x}{2}$};") $ \dir -> do
          drawing <- figureOf dir
          assertBool "the PDF sets red once" (length (occurrences "0 1 1 0 k" drawing) == 1)
          assertBool "and no black" (null (occurrences "0 0 0 1 k" drawing))
          svg <- svgOf dir
          let fills = map (T.takeWhile (/= '"') . T.drop 6 . snd) (T.breakOnAll "fill=\"" svg)
          -- A, あ, x, 2 and the bar of the fraction
          length fills @?= 5
          assertBool (show fills) (Set.size (Set.fromList fills) == 1 && "rgb(0,0,0)" `notElem` fills),
      testCase "root ADR 0804: the opacity, the turn and the clip of a node reach its type, in PDF and in SVG" $
        withTikzBook [] ("# 図\n\n" <> picture "\\clip (0,0) circle (1); \\node[rotate=90, opacity=0.5] {A $\\frac{x}{2}$};") $ \dir -> do
          drawing <- figureOf dir
          assertBool "opacity" ("/GsAlpha5000 gs" `BS.isInfixOf` drawing)
          assertBool "clip" ("W n" `BS.isInfixOf` drawing)
          -- A, the space after it, x and 2
          length (occurrences "\n0 1 -1 0 " drawing) @?= 4
          -- the bar of the fraction is turned with it, so it is no upright rectangle
          assertBool "the bar" (not (" re f" `BS.isInfixOf` drawing))
          svg <- svgOf dir
          assertBool "opacity in SVG" ("fill-opacity=\"0.5\"" `T.isInfixOf` svg)
          assertBool "clip in SVG" ("clip-path=" `T.isInfixOf` svg)
          assertBool "the bar in SVG" (not ("<rect" `T.isInfixOf` svg)),
      testCase "root ADR 0804 I7: a picture without a key or a command of its type is drawn as before it" $ do
        let plain = "\\node[draw] {Aあ $\\frac{x}{2}$};"
            keyed = "\\node[draw, rotate=0, scale=1, text=black, opacity=1, font=\\normalsize, align=left] {Aあ $\\frac{x}{2}$};"
        drawn <- mapM (\src -> withTikzBook [] ("# 図\n\n" <> picture src) figureOf) [plain, keyed]
        -- what Golem wrote before root ADR 0804
        let before =
              BC.unlines
                [ "q",
                  "0 0 0 1 k 0 0 0 1 K",
                  "2.3528 w",
                  "46.6372 343.0422 m",
                  "222.6542 343.0422 l",
                  "222.6542 462.1817 l",
                  "46.6372 462.1817 l",
                  "h S",
                  "Q",
                  "q",
                  "0 0 0 1 k 0 0 0 1 K",
                  "BT /F1 54.1897 Tf",
                  "1 0 0 1 64.7004 392.8064 Tm <0002> Tj",
                  "ET",
                  "BT /F2 54.1897 Tf",
                  "1 0 0 1 100.6823 392.8064 Tm <05BC> Tj",
                  "ET",
                  "BT /F1 54.1897 Tf",
                  "1 0 0 1 154.872 392.8064 Tm <0001> Tj",
                  "ET",
                  "BT /F3 37.9328 Tf",
                  "1 0 0 1 174.0009 424.5073 Tm <1162> Tj",
                  "ET",
                  "BT /F3 37.9328 Tf",
                  "1 0 0 1 176.1062 361.1054 Tm <10B3> Tj",
                  "ET",
                  "174.0009 404.9448 24.0873 3.6849 re f",
                  "Q"
                ]
        drawn @?= [before, before],
      testCase "root ADR 0804 I8: the text of the PDF has the type of the nodes in the order of the source" $
        withTikzBook [] ("# 図\n\n" <> picture "\\node[rotate=90, red] {あい\\\\う{\\small え}}; \\node at (2,0) {50\\%\\{x\\}}; \\node[opacity=0.5] at (4,0) {おわり};") $ \dir -> do
          drawing <- figureOf dir
          pdf <- pdfOf dir
          resources <- fontResources pdf
          let hex c = BC.pack (printf "%04X" (fromEnum c))
              charOf d =
                [ c
                | (n, _, cmap) <- resources,
                  n == dFont d,
                  c <- "あいうえおわり50%{x}",
                  ("<" <> BC.pack (printf "%04X" (dGlyph d)) <> "> <" <> hex c <> ">") `BS.isInfixOf` BC.map toUpper cmap
                ]
          concatMap charOf (drawnGlyphs drawing) @?= "あいうえ50%{x}おわり",
      testGroup
        "root ADR 0804 I9: a character of a picture without a glyph is one G08100 for HTML and EPUB"
        [ testCase (show targets) $
            withTikzBook [] (T.unlines ["# 図", "", "本文の⁻は読書環境が描く。", ""] <> picture "\\node {a⁻⁻ $\\text{b₍}$}; \\node at (1,0) {⁻};" <> "\n行の中の [math alt=\"図\": \\tikz \\node {⁻};] も。\n") $ \dir -> do
              r <- build (defaultOptions dir) {optTargets = Just targets, optFonts = realProvider}
              [(diagSeverity d, f, n) | d <- missing r, ("code-point", FactText f) <- diagFacts d, ("count", FactInt n) <- diagFacts d] @?= [(Warning, "U+207B", 4), (Warning, "U+208D", 1)]
              written <- mapM (doesFileExist . (dir </>)) [out | (t, out) <- [(TargetHtml, "build/html/index.html"), (TargetMarkdown, "build/markdown/ch01.md")], t `elem` targets]
              assertBool "written in dev" (and written)
              p <- build (defaultOptions dir) {optTargets = Just targets, optFonts = realProvider, optProfile = Prod}
              map diagSeverity (missing p) @?= [Error, Error]
              brWritten p @?= []
        | targets <- [[TargetHtml], [TargetEpub], [TargetHtml, TargetEpub], [TargetMarkdown]]
        ],
      testCase "root ADR 0805 I3: a node of text width breaks where a paragraph of the body does" $
        mapM_
          ( \(body, label) -> do
              paragraph <- withTikzBook plainBody ("# 図\n\n" <> body <> "\n") paragraphOf
              node <- withTikzBook plainBody ("# 図\n\n" <> picture ("\\node[text width=184.25201416pt] {" <> label <> "};")) figureOf
              let broken = rowsOf paragraph
              assertBool (T.unpack body) (length broken > 1)
              rowsOf node @?= broken
          )
          [ (t, t)
          | t <-
              [ "吾輩は猫である。名前はまだ無い。どこで生れたかとんと見当がつかぬ。何でも薄暗いじめじめした所でニャーニャー泣いていた事だけは記憶している。",
                "行末に始めの括弧が来ないように、ここで改行の位置を（かっこ）で確かめ、句点が行頭に来ないことを見る場所。",
                "The incomprehensibility of international standardization characteristically frustrates everyone.",
                "日本語と English を混ぜた文で、typesetting の hyphenation と「約物」、（括弧）、2026年の数字を確かめる。"
              ]
          ]
          >> do
            let (body, label) = ("これは長い式の前の文で [math: a+b+c+d+e+f=g+h+i+j+k] と続き、最後に文が残る。", "これは長い式の前の文で $a+b+c+d+e+f=g+h+i+j+k$ と続き、最後に文が残る。")
            paragraph <- withTikzBook plainBody ("# 図\n\n" <> body <> "\n") paragraphOf
            node <- withTikzBook plainBody ("# 図\n\n" <> picture ("\\node[text width=184.25201416pt] {" <> label <> "};")) figureOf
            rowsOf node @?= rowsOf paragraph,
      testCase "root ADR 0805 I5: bold and italic of a node are those of the body" $
        mapM_
          ( \(command, name) -> do
              body <- withTikzBook [] ("# 図\n\n[" <> name <> ": 太字 bold] end\n") paragraphOf
              node <- withTikzBook [] ("# 図\n\n" <> picture ("\\node {" <> command <> "{太字 bold}};")) figureOf
              let styled content = [d | d <- drawnGlyphs content, dGlyph d /= 1]
                  strokes content = [w / size | (size, w) <- zip (map (number . dSize) (styled content)) (map number (strokesOf content))]
                  slants content = map (take 4 . dMatrix) (styled content)
                  glyphs = take 6
              glyphs (map dGlyph (styled node)) @?= glyphs (map dGlyph (styled body))
              glyphs (slants node) @?= glyphs (slants body)
              assertBool (show (strokes node, strokes body)) (and (zipWith (\a b -> abs (a - b) < 1e-3) (strokes node) (strokes body)))
              length (strokesOf node) > 0 @?= command == "\\textbf"
          )
          [("\\textbf", "bold"), ("\\textit", "italic")],
      testCase "root ADR 0805 I5: the font, the size and the colour of a character style are in a node, and not in its formula" $
        withTikzBook ["[character-styles.bold]", "size = \"0.5zw\"", "color = \"red\"", "", "[color.swatches]", "red = { cmyk = [0, 100, 100, 0] }"] ("# 図\n\n" <> picture "\\node[blue] {あ\\textbf{い$x$}う};") $ \dir -> do
          drawing <- figureOf dir
          let sizes = map (number . dSize) (drawnGlyphs drawing)
          case sizes of
            [a, i, x, u] -> do
              assertBool (show sizes) (abs (a / i - 2) < 1e-3)
              (x, u) @?= (a, a)
            _ -> assertFailure (show sizes)
          length (occurrences "0 1 1 0 k" drawing) @?= 1
          length (occurrences "1 1 0 0 k" drawing) @?= 2,
      testCase "root ADR 0805 I6: a picture with text width={} is drawn as one without it" $ do
        drawn <- mapM (\src -> withTikzBook [] ("# 図\n\n" <> picture src) figureOf) ["\\node[draw] {Aあ $\\frac{x}{2}$};", "\\node[draw, text width={}] {Aあ $\\frac{x}{2}$};"]
        case drawn of
          [plain, keyed] -> keyed @?= plain
          _ -> assertFailure "two pictures",
      testCase "root ADR 0820 I1 I3 I6: tall math separates neighboring baselines in PDF and SVG" $
        mapM_
          ( \(options, formula, widens) ->
              withTikzBook [] ("# 図\n\n" <> picture ("\\node" <> options <> " {漢 $" <> formula <> "$\\\\漢\\\\漢};")) $ \dir -> do
                pdf <- drawnGlyphs <$> figureOf dir
                svg <- svgOf dir
                let svgMoves = [read (T.unpack y) :: Double | part <- drop 1 (T.splitOn "<path d=\"M " svg), _ : y : _ <- [T.words part]]
                case (pdf, reverse pdf, svgMoves, reverse svgMoves) of
                  (first : _, lastLine : middle : _, syFirst : _, syLast : syMiddle : _) -> do
                    let pdfTall = abs (number (dY first) - number (dY middle))
                        pdfPlain = abs (number (dY middle) - number (dY lastLine))
                        svgTall = syMiddle - syFirst
                        svgPlain = syLast - syMiddle
                    assertBool "ordinary gaps are positive" (pdfPlain > 0 && svgPlain > 0)
                    assertBool (show (formula, pdfTall, pdfPlain)) (if widens then pdfTall > pdfPlain else abs (pdfTall - pdfPlain) < 1e-4)
                    assertBool (show (pdfTall, pdfPlain, svgTall, svgPlain)) (abs (pdfTall / pdfPlain - svgTall / svgPlain) < 1e-4)
                  _ -> assertFailure "expected three lines of glyphs"
          )
          [(options, formula, widens) | options <- ["", "[text width=70pt]"], (formula, widens) <- [("\\frac{1}{2}", True), ("\\sum_{i=1}^{n} a_i", True), ("x_1^2", False)]],
      testCase "root ADR 0805 I2: a word longer than text width is one G07105 of the PDF" $
        withTikzBook [] ("# 図\n\n" <> picture "\\node[text width=1cm] {WWWWWWWWWW あ};") $ \dir -> do
          r <- build (defaultOptions dir) {optTargets = Just [TargetPdf, TargetHtml], optFonts = realProvider}
          [diagSeverity d | d <- brDiagnostics r, diagCode d == DiagnosticCode "G07105"] @?= [Warning]
          drawing <- figureOf dir
          length (rowsOf drawing) @?= 2,
      testCase "root ADR 0805 I2: so is one in a picture in a line" $
        withTikzBook [] "# 図\n\n行の中の [math alt=\"図\": \\tikz \\node[text width=5mm] {WWWWWWWWWW};] も。\n" $ \dir -> do
          r <- build (defaultOptions dir) {optTargets = Just [TargetPdf], optFonts = realProvider}
          [diagSeverity d | d <- brDiagnostics r, diagCode d == DiagnosticCode "G07105"] @?= [Warning],
      testCase "root ADR 0805: a turned node keeps its bold, whose stroke grows with its scale" $ do
        let strokeIn o = withTikzBook [] ("# 図\n\n" <> picture ("\\useasboundingbox (0,0) rectangle (3,3); \\node[" <> o <> "] at (1.5,1.5) {\\textbf{\\textit{A}}};")) $ \dir -> do
              drawing <- figureOf dir
              svg <- svgOf dir
              assertBool "a stroke in SVG" ("stroke-width=" `T.isInfixOf` svg)
              pure (map number (strokesOf drawing), map (map number . take 4 . dMatrix) (drawnGlyphs drawing))
        upright <- strokeIn "draw=none"
        doubled <- strokeIn "rotate=90, scale=2"
        case (upright, doubled) of
          (([w], [m]), ([w2], [m2])) -> do
            assertBool (show (w, w2)) (abs (w2 / w - 2) < 1e-2)
            m @?= [1, 0, 0.2, 1]
            m2 @?= [0, 2, -2, 0.4]
          other -> assertFailure (show other)
    ]
  where
    plainBody = ["[paragraph-styles.body]", "align = \"left\"", "first-line-indent = \"0\""]
    number = read . BC.unpack . leading :: BS.ByteString -> Double
    leading t
      | "." `BS.isPrefixOf` t = "0" <> t
      | otherwise = t
    strokesOf content = concat [replicate (length gs) w | (_, Just w, gs) <- strokeRuns content]
    missing r = [d | d <- brDiagnostics r, diagCode d == DiagnosticCode "G08100"]

-- | The page contents without the lines of ActualText, which holds the TeX of a formula.
drawingLines :: [BS.ByteString] -> [[BS.ByteString]]
drawingLines = map (filter (not . BS.isInfixOf "ActualText") . BS.split 10)

{- | The glyphs of the lines of a drawing, from the top: those at one height
from left to right, without the spaces, which the body does not draw, and
without the sizes, as a picture is drawn as wide as its page.
-}
rowsOf :: BS.ByteString -> [[Int]]
rowsOf content = [[dGlyph d | d <- row, dGlyph d /= 1] | row <- groupBy (\a b -> dY a == dY b) (drawnGlyphs content)]

-- | What is after each occurrence of a text, the first part before it.
splitOnBytes :: BS.ByteString -> BS.ByteString -> [BS.ByteString]
splitOnBytes at content = case BS.breakSubstring at content of
  (before, rest)
    | BS.null rest -> [before]
    | otherwise -> before : splitOnBytes at (BS.drop (BS.length at) rest)

-- | A chapter part with one picture.
picture :: Text -> Text
picture body = T.unlines ["@math", "```tikz alt=\"字\"", body, "```"]

pdfOf :: FilePath -> IO BS.ByteString
pdfOf dir = do
  r <- build (defaultOptions dir) {optTargets = Just [TargetPdf], optFonts = realProvider}
  [d | d <- brDiagnostics r, diagSeverity d == Error] @?= []
  findPdf "build/pdf/" (brWritten r) >>= BS.readFile

-- | What the PDF of a book draws in its one figure.
figureOf :: FilePath -> IO BS.ByteString
figureOf dir = do
  content <- BS.concat <$> (pdfOf dir >>= pageContents)
  let figure = snd (BS.breakSubstring "/Figure << " content)
      body = BC.lines (BS.drop 1 (BC.dropWhile (/= '\n') figure))
      inside _ [] = []
      inside depth (line : rest) =
        let wordsOnLine = BC.words line
            opened = length (filter (`elem` ["BDC", "BMC"]) wordsOnLine)
            closed = length (filter (== "EMC") wordsOnLine)
            next = depth + opened - closed
         in if next <= 0 then [] else line : inside next rest
  pure (BC.unlines (inside (1 :: Int) body))

-- | What the PDF of a book draws in its paragraphs, whose heading and folio are not among them.
paragraphOf :: FilePath -> IO BS.ByteString
paragraphOf dir = fst . BS.breakSubstring "/H1" . BS.concat . drop 1 . splitOnBytes "/P <<" . BS.concat <$> (pdfOf dir >>= pageContents)

-- | The one SVG image of the pictures of a book in HTML.
svgOf :: FilePath -> IO Text
svgOf dir = do
  r <- build (defaultOptions dir) {optTargets = Just [TargetHtml], optFonts = realProvider}
  [d | d <- brDiagnostics r, diagSeverity d == Error] @?= []
  let svgDir = dir </> "build/html/images/golem-tikz"
  svgs <- filter (".svg" `isSuffixOf`) <$> listDirectory svgDir
  case svgs of
    [svg] -> TE.decodeUtf8 <$> BS.readFile (svgDir </> svg)
    other -> assertFailure (show other)

findPdf :: Text -> [FilePath] -> IO FilePath
findPdf sub ws = case [p | p <- ws, sub `T.isInfixOf` T.pack p, ".pdf" `T.isSuffixOf` T.pack p] of
  (p : _) -> pure p
  [] -> assertFailure ("missing pdf for " <> T.unpack sub <> " in " <> show ws) >> pure ""

withTikzBook :: [Text] -> Text -> (FilePath -> IO a) -> IO a
withTikzBook extraStyle chapterSrc action =
  withSystemTempDirectory "golem-tikz-0642" $ \dir -> do
    createDirectoryIfMissing True (dir </> "fonts")
    copyFile "../../samples/math/fonts/NotoSerifJP-Regular.otf" (dir </> "fonts/ja.otf")
    copyFile "../../samples/math/fonts/SourceSerif4-Regular.otf" (dir </> "fonts/latin.otf")
    copyFile "../../samples/math/fonts/STIX2Math.otf" (dir </> "fonts/math.otf")
    BS.writeFile
      (dir </> "manifest.toml")
      ( TE.encodeUtf8
          ( T.replace "chapters = [\"a.gm\"]" "chapters = [\"ch01.gm\"]" (TE.decodeUtf8 miniManifest)
              <> "\n[targets.html]\n"
          )
      )
    BS.writeFile
      (dir </> "style.toml")
      ( TE.encodeUtf8
          ( T.unlines
              ( [ "[page]",
                  "size = \"A5\"",
                  "binding = \"left\"",
                  "writing-mode = \"horizontal\"",
                  "",
                  "[page.grid]",
                  "font-size = \"13Q\"",
                  "characters = 20",
                  "lines = 15",
                  "line-pitch = \"22H\"",
                  "columns = 1",
                  "position = { top = \"18mm\", gutter = \"15mm\" }",
                  "",
                  "[fonts.body]",
                  "ja = \"fonts/ja.otf\"",
                  "latin = \"fonts/latin.otf\"",
                  "",
                  "[fonts.math]",
                  "latin = \"fonts/math.otf\"",
                  ""
                ]
                  <> extraStyle
              )
          )
      )
    BS.writeFile (dir </> "ch01.gm") (TE.encodeUtf8 chapterSrc)
    action dir
