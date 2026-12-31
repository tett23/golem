module DiagnosticsSpec (explainTests, noticeTests, projectDiagnosticTests, readingTests, evalDiagnosticTests, outputDiagnosticTests) where

import Codec.Picture qualified as Image
import Codec.Picture.Jpg qualified as Jpeg
import Control.Monad (filterM, forM, forM_)
import Data.ByteString qualified as BS
import Data.ByteString.Char8 qualified as BC
import Data.Char (isDigit)
import Data.IORef (modifyIORef', newIORef, readIORef)
import Data.IntSet qualified as IntSet
import Data.List (isPrefixOf, isSuffixOf, nub, sort)
import Data.Map.Strict qualified as Map
import Data.Maybe (fromMaybe, isJust)
import Data.Text qualified as T
import Data.Text.Encoding qualified as TE
import Data.Text.IO qualified as TIO
import Golem.Driver
import Golem.Evaluate.Explain (Explanation (..), Status (..), catalog, codeDescriptionUrl, explainHint, lookupExplanation, parseCatalog, partFile)
import Golem.Evaluate.Explain.Embedded (documentTexts)
import Golem.Layout.Paginate (ColumnSetAt (..), PageOut, PageOutAt (..))
import Golem.Project (ProjectFailure (..))
import Golem.Syntax
import Golem.TestSupport.Manifest (TestManifest (..), manifestToml, testManifest)
import Golem.Typeset (Assumed (..), fixpointWith)
import Golem.Typeset.Flow.Types (emptyAssumed)
import Golem.Typeset.FontProvider (downgradedCffProgram, golemFontProvider)
import Support
import System.Directory (createDirectoryIfMissing, createFileLink, doesDirectoryExist, listDirectory)
import System.FilePath ((</>))
import System.IO.Temp (withSystemTempDirectory)
import Test.Tasty
import Test.Tasty.HUnit

-- | The reading stage of every file of a project (golem-parser ADR 0009).
readingTests :: [TestTree]
readingTests =
  [ testCase "an imported file with a bare CR is shown at its path (root ADR 0685)" $
      withChapters "" [("a.gm", "@import y.gm * as y\n\n一。\n")] [("y.gm", "a\rb\r\n")] $ \tmp -> do
        (codes, out) <- checked tmp
        codes @?= [DiagnosticCode "G01003"]
        assertBool (T.unpack out) ("y.gm:1:2:" `T.isPrefixOf` out),
    testCase "root ADR 0518 I1, I3: project names and profile are used in a chapter beside a syntax error"
      $ withChapters
        "\n[color.swatches]\nink = { cmyk = [0, 0, 0, 80] }\n\n[character-styles.project]\nunderline = true\n"
        [ ("a.gm", "[=]\n"),
          ("b.gm", "@style-def character local underline=true\n\n[color ink: 有][style project: 有][style local: 有]\n\n[color missing: 無][style missing: 無][kenten shape=star: 無][tcy: 12]%%= 確認 %%\n")
        ]
        []
      $ \tmp -> do
        let opts = (defaultOptions tmp) {optCheckOnly = True}
            selected = sort . filter (`elem` ["G01020", "G02005", "G02017", "G02018", "G02039", "G02063"]) . codesOf . brDiagnostics
        dev <- build opts {optProfile = Dev}
        prod <- build opts {optProfile = Prod}
        selected dev @?= ["G01020", "G02017", "G02018", "G02039", "G02063"]
        selected prod @?= ["G01020", "G02005", "G02017", "G02018", "G02039", "G02063"],
    testCase "root ADR 0518 I1, I3: paragraph styles and printings use project declarations beside a syntax error"
      $ withChapters
        (horizontalStyle <> "\n[paragraph-styles.project]\nline-breaks = \"join\"\n")
        [ ("a.gm", "[=]\n"),
          ("b.gm", "@style-def paragraph local based-on=body\n\n@style project\nKnown project style.\n\n@style local\nKnown file style.\n\n@style missing\nMissing style.\n\n@printings *[unknown]\n")
        ]
        []
      $ \tmp -> do
        result <- build (defaultOptions tmp) {optCheckOnly = True}
        sort (filter (`elem` ["G01020", "G02047", "G02076", "G02098"]) (codesOf (brDiagnostics result)))
          @?= ["G01020", "G02047", "G02098"],
    testCase "manifest.toml with CRLF is G01003 at manifest.toml" $
      withChapters "" [("a.gm", "一。\n")] [] $ \tmp -> do
        m <- BS.readFile (tmp </> "manifest.toml")
        BS.writeFile (tmp </> "manifest.toml") (BS.intercalate "\r\n" (BS.split 10 m))
        (codes, out) <- checked tmp
        codes @?= [DiagnosticCode "G01003"]
        assertBool (T.unpack out) ("manifest.toml:" `T.isPrefixOf` out),
    testCase "style.toml with a BOM is G01002, not G03006" $
      withChapters "\xEF\xBB\xBF[page]\n" [("a.gm", "一。\n")] [] $ \tmp -> do
        (codes, out) <- checked tmp
        codes @?= [DiagnosticCode "G01002"]
        assertBool (T.unpack out) ("style.toml:1:1:" `T.isPrefixOf` out),
    testCase "style.toml with CRLF is G01003, with no fix" $
      withChapters "[lists]\r\n" [("a.gm", "一。\n")] [] $ \tmp -> do
        r <- build (defaultOptions tmp) {optCheckOnly = True}
        map diagCode (brDiagnostics r) @?= [DiagnosticCode "G01003"]
        concatMap diagFixes (brDiagnostics r) @?= [],
    testCase "root_adr0713_i1_toml_has_no_fix: manifest.toml, style.toml and --style with CR have no fix" $
      withChapters "" [("a.gm", "一。\n")] [] $ \tmp -> do
        m <- BS.readFile (tmp </> "manifest.toml")
        BS.writeFile (tmp </> "manifest.toml") (BS.intercalate "\r\n" (BS.split 10 m))
        rm <- build (defaultOptions tmp) {optCheckOnly = True}
        map diagCode (brDiagnostics rm) @?= [DiagnosticCode "G01003"]
        concatMap diagFixes (brDiagnostics rm) @?= []
        BS.writeFile (tmp </> "manifest.toml") m
        BS.writeFile (tmp </> "style.toml") "[lists]\r\n"
        rs <- build (defaultOptions tmp) {optCheckOnly = True}
        map diagCode (brDiagnostics rs) @?= [DiagnosticCode "G01003"]
        concatMap diagFixes (brDiagnostics rs) @?= []
        let customStyle = tmp </> "custom.toml"
        BS.writeFile customStyle "[lists]\r\n"
        ro <- standaloneSvg (tmp </> "a.gm") (Just "10pt") (Just "10pt") Nothing (Just customStyle)
        case ro of
          Left (ProjectFailure ds _) -> do
            map diagCode ds @?= [DiagnosticCode "G01003"]
            concatMap diagFixes ds @?= []
          Right _ -> assertFailure "expected G01003 for --style",
    testCase "an empty expression is one G01020" $
      withChapters "" [("a.gm", "[=]\n")] [] $ \tmp -> do
        (codes, _) <- checked tmp
        codes @?= [DiagnosticCode "G01020"],
    testCase "ADR 0344 I2, I3: retired style forms stop every target even with --no-notices" $
      withChapters "[lists]\nnumbers = [\"{{{a}}}\"]\n[notes]\nmark-size = \"0.5zw\"\n[masters.book]\nrunning-head = { position = \"top-outside\", content = [\"{{x}}\"] }\n" [("a.gm", "一。\n")] [] $ \tmp ->
        forM_ [TargetPdf, TargetHtml, TargetEpub, TargetText] $ \target -> do
          r <- build (defaultOptions tmp) {optTargets = Just [target], optNoNotices = True}
          map diagCode (filter isError (brDiagnostics r)) @?= map DiagnosticCode ["G03250", "G03251", "G03252", "G03253"]
          brWritten r @?= []
  ]
  where
    checked tmp = do
      r <- build (defaultOptions tmp) {optCheckOnly = True}
      pure (map diagCode (brDiagnostics r), renderHuman (brSources r) (brDiagnostics r))

-- | G03007 once per name and the positions of a failed load (golem-project ADR 0006).
projectDiagnosticTests :: [TestTree]
projectDiagnosticTests =
  [ testCase "G03007 once per missing master page" $
      withEntries "" ["\"a.gm\"", "{ file = \"b.gm\", master = \"nope\" }", "{ file = \"c.gm\", master = \"nope\" }"] [("a.gm", "一。\n"), ("b.gm", "二。\n"), ("c.gm", "三。\n")] [] $ \tmp -> do
        ds <- g03007 tmp
        ds @?= ["style.toml にないマスターページです: nope"],
    testCase "no G03007 for a master page of style.toml" $
      withEntries "[masters.body]\n" ["{ file = \"a.gm\", master = \"body\" }"] [("a.gm", "一。\n")] [] $ \tmp ->
        g03007 tmp >>= (@?= []),
    testCase "no G03007 after a syntax error" $
      withEntries "" ["{ file = \"a.gm\", master = \"nope\" }"] [("a.gm", "[strong: 閉じない\n")] [] $ \tmp ->
        g03007 tmp >>= (@?= []),
    testCase "a failed style.toml is shown at style.toml" $
      withEntries "[page]\nunknown = 1\n" ["\"a.gm\""] [("a.gm", "一。\n")] [] $ \tmp -> do
        r <- build (defaultOptions tmp) {optCheckOnly = True}
        assertBool "style.toml is a source" (isJust (sourceFileId r "style.toml"))
        let out = renderHuman (brSources r) (brDiagnostics r)
        assertBool (T.unpack out) ("style.toml:" `T.isPrefixOf` out),
    testCase "a missing chapter is shown at manifest.toml, at its entry (root ADR 0609 I13)" $
      withEntries "" ["\"nope.gm\""] [] [] $ \tmp -> do
        r <- build (defaultOptions tmp) {optCheckOnly = True}
        let out = renderHuman (brSources r) (brDiagnostics r)
        assertBool (T.unpack out) ("manifest.toml:1:13:" `T.isPrefixOf` out)
  ]
  where
    g03007 tmp = do
      ev <- evaluateProject Dev tmp
      case ev of
        Left f -> assertFailure (show (pfDiagnostics f))
        Right e -> pure [diagMessage d | d <- evDiagnostics e, diagCode d == DiagnosticCode "G03007"]

-- | 'buildMarks' with extra files written.
buildMarksFiles :: (BuildOptions -> BuildOptions) -> Maybe BS.ByteString -> [(FilePath, BS.ByteString)] -> IO Built
buildMarksFiles = buildMarksFilesWith "本文。\n"

-- | The manifest of 'noticeProject' with the four targets and more text after it.
noticeManifest :: BS.ByteString -> BS.ByteString
noticeManifest extra = miniManifest <> "\n[targets.html]\n\n[targets.epub]\n\n[targets.text]\n" <> extra

-- | A source that gives every notice but G03023.
noticeSource :: BS.ByteString
noticeSource =
  "@style-def paragraph body indent=1zw\n\n# A\n\n[tcy: 10]\n\n@style verse\n  \\ x\n  y\n\n@listing code.hs\n\n@number 1\n+ a\n+ b\n\n@page-break\n"

noticeProject :: BS.ByteString -> BS.ByteString -> [(FilePath, BS.ByteString)]
noticeProject extra source =
  [("manifest.toml", noticeManifest extra), ("style.toml", withBodyFont horizontalStyle), ("a.gm", source), ("code.hs", "main = pure ()\n")] <> fakeFontFiles

-- | silence-info of every code of 'infoCodes' (docs/adr 0104).
silenceAllInfo :: BS.ByteString
silenceAllInfo = "\n[diagnostics]\nsilence-info = [" <> BS.intercalate ", " [TE.encodeUtf8 ("\"" <> c <> "\"") | DiagnosticCode c <- infoCodes] <> "]\n"

-- | silence-notices of every code of 'noticeCodes'.
silenceAllNotices :: BS.ByteString
silenceAllNotices = "\n[diagnostics]\nsilence-notices = [" <> BS.intercalate ", " [TE.encodeUtf8 ("\"" <> c <> "\"") | DiagnosticCode c <- noticeCodes] <> "]\n"

{- | Projects that together give every notice of 'noticeCodes' and, with
--verbose, every info of 'infoCodes' (docs/adr 0104), as functions
of more manifest text. The first builds the four targets. G03023 needs a
project without style.toml, which has no fonts for the PDF (G08007), and so
the second builds the other three.
-}
everyNoticeProjects :: [BS.ByteString -> [(FilePath, BS.ByteString)]]
everyNoticeProjects =
  [ \extra -> [("manifest.toml", noticeManifest extra), ("style.toml", withBodyFont style), ("a.gm", TE.encodeUtf8 source), ("code.hs", "main = pure ()\n"), ("images/tall.svg", tall), ("t.csv", "a\n1\n")] <> fakeFontFiles,
    -- G03120 too: no [source] (docs/adr/0193); the info G01031 of one block between ::: lines (root ADR 0459)
    \extra -> [("manifest.toml", replaceIn "\n[source]\nparagraph-separator = \"blank-line\"\n" "" (replaceIn "[targets.pdf]\n" "" (noticeManifest extra))), ("a.gm", "@style verse\n:::\nx\n:::\n")],
    -- the notice E02109 and the info E05108 of a .emet that a .gm calls (docs/adr/0162)
    \extra ->
      [ ("manifest.toml", replaceIn "[targets.pdf]\n" "" (noticeManifest extra) <> "\n[functions.requires]\nfile = [\"w.tsv\"]\n"),
        ("style.toml", horizontalStyle),
        ("a.gm", "@import f.emet * as f\n\n[f.x]\n"),
        ("f.emet", "import golem_host\n@inline\npub x :: <GolemFile> Inlines\nx = inline::text \"x\"\n  where {\n    unused = 1\n  }\n"),
        ("w.tsv", "w\n")
      ],
    -- root ADR 0401: a list item larger than the empty page (G07133).
    \extra ->
      [ ("manifest.toml", noticeManifest extra),
        ("style.toml", withBodyFont (replaceIn "lines = 30" "lines = 5" horizontalStyle <> "\n[composition]\nkeep-parts = \"page\"\n")),
        ("a.gm", TE.encodeUtf8 ("- " <> T.intercalate "\\\n  " (replicate 7 "x") <> "\n"))
      ]
        <> fakeFontFiles,
    -- root ADR 0646: a table of 8 body rows in columns of 5 lines, no break of which keeps 9 rows before it (G07171).
    \extra ->
      [ ("manifest.toml", noticeManifest extra),
        ("style.toml", withBodyFont (replaceIn "lines = 30" "lines = 5" horizontalStyle <> "\n[tables]\nkeep-first-rows = 9\n")),
        ("a.gm", "@column-widths 4zw\n| h |\n| --- |\n" <> BS.concat (replicate 8 "| r |\n"))
      ]
        <> fakeFontFiles,
    -- G07151 on the original pixels and G07153 on the C and M screens.
    \extra ->
      [ ("manifest.toml", noticeManifest extra),
        ("style.toml", withBodyFont (horizontalStyle <> halftoneStyle)),
        ("a.gm", "@nonumber\n@figure images/low.jpg width=18pt alt=\"low\" halftone=press\n"),
        ("images/low.jpg", BS.toStrict (Jpeg.encodeDirectJpegAtQualityWithMetadata 100 mempty (Image.generateImage (\_ _ -> Image.PixelCMYK8 128 128 0 0) 8 8)))
      ]
        <> fakeFontFiles,
    -- root ADR 0720: the box of a heading past the grid line it takes (G07170)
    \extra ->
      [ ("manifest.toml", noticeManifest extra),
        ("style.toml", withBodyFont (horizontalStyle <> "\n[color.swatches]\ngray = { cmyk = [0, 0, 0, 10] }\n\n[headings.2]\nbackground = \"gray\"\npadding = \"20pt\"\n")),
        ("a.gm", TE.encodeUtf8 "## 節\n\n本文。\n")
      ]
        <> fakeFontFiles,
    -- root ADR 0845: a shape over the trim line of an edge that is dyed (G08168)
    \extra ->
      [ ("manifest.toml", noticeManifest ("\n[production.edges]\nfinish = \"dye\"\nsides = [\"head\"]\ncolor = \"red\"\n" <> extra)),
        ("style.toml", withBodyFont (replaceIn "size = \"A5\"" "size = \"A5\"\nbleed = \"3mm\"" horizontalStyle <> "\n[color.swatches]\nk = { cmyk = [0, 0, 0, 100] }\n\n[gradients.g]\nkind = \"linear\"\nfrom = [\"0mm\", \"0mm\"]\nto = [\"100mm\", \"0mm\"]\nstops = [{ at = 0, color = \"k\" }, { at = 1, color = \"k\" }]\n")),
        ("a.gm", "x\n\n@path d=\"M 0 -3 L 50 -3 L 50 10 L 0 10 Z\" fill=\"gradient:g\"\n")
      ]
        <> fakeFontFiles
  ]
  where
    halftoneStyle =
      BC.unlines
        [ "",
          "[halftones.press]",
          "dpi = 864",
          "c = { lpi = 100, angle = 0 }",
          "m = { lpi = 108, angle = 0 }",
          "y = { lpi = 100, angle = 0 }",
          "k = { lpi = 100, angle = 0 }"
        ]
    -- five lines of 12 characters, a paragraph style with rules, and a zero indent of table (G03100)
    -- the role inkless of the fake fonts draws dashes without ink (G07101)
    style =
      replaceIn "lines = 30" "lines = 5" horizontalStyle
        <> "\n[paragraph-styles.sec]\nrule-before = { weight = \"0.5pt\" }\nrule-after = { weight = \"0.5pt\" }\n\n[paragraph-styles.table]\nindent = \"0zw\"\n"
        -- a paragraph style that is not broken (G07112, docs/adr/0261)
        <> "\n[paragraph-styles.kept]\nkeep-all-lines = true\n"
        <> fakeBody
        <> "\n[fonts.inkless]\nja = \"fonts/b.otf\"\n\n[character-styles.inkless]\nfont = \"inkless\"\n"
        -- the role overhang of the fake fonts draws ink past the box of ” (G07126, docs/adr/0302)
        <> "\n[fonts.overhang]\nja = \"fonts/b.otf\"\n\n[character-styles.overhang]\nfont = \"overhang\"\n"
        <> "\n[lists]\nnumbers = [\"{n:lower-alpha}.\"]\n\n[masters.extra]\nrunning-head = { position = \"top-outside\", content = [\"x\"] }\n"
    tall = "<svg xmlns=\"http://www.w3.org/2000/svg\" width=\"100\" height=\"300\"><rect width=\"100\" height=\"300\" fill=\"none\"/></svg>"
    source =
      T.concat
        [ TE.decodeUtf8 noticeSource,
          "\n本文。\n\n@blank-line 0\n\n", -- G02254 (an info)
          "@style verse\n  ab\\ \n  cd\n\n", -- G02079
          "[ruby かん: [kenten: 漢]]\n\n", -- G07045
          "あ[style inkless: ——]い\n\n", -- G07101
          "[style overhang: あ\x201Dい]\n\n", -- G07126 (docs/adr/0302)
          "a\xAD. [code: x[shy]y]\n\n", -- G07123 and G07124 (docs/adr ADR 0272)
          "```\nabcdefghijklmnopqrstuvwxyzabcd\n```\n\n", -- G07030
          "@figure images/tall.svg alt=\"t\"\n  キャプション。\n\n", -- G07039
          "@style sec\n  " <> T.replicate 96 "あ" <> "\n\n", -- G07046
          "a\n\n@page-break\n\n@blank-line\n\nb\n\n", -- G07047 (an info)
          "@blank-line\n@blank-line\n\nc\n\n", -- G02094
          "@blank-line 5\n\nd\n\n", -- G04011
          "@page-break\n\n@page-lines -4\n\n# H\n\ne\n\n", -- G07100
          "@style kept\n  " <> T.replicate 72 "あ" <> "\n\n", -- G07112 (docs/adr/0261)
          "@page-break\n\n@page-lines -4\n\n" <> T.replicate 36 "あ" <> "\n\n", -- G07113 (docs/adr/0261)
          "``` highlight=1...1\nx\n```\n\n",
          "@table t.csv\n\n",
          "@page-break\n\n@blank-line\n" -- G04008 and G04009
        ]

{- | A project that gives the notice G08139 (root ADR 0638) with the real
fonts: a heart with VS15 drawn in colour by the bitmap of Noto Color Emoji,
which has no glyph of the text presentation.
-}
colourNoticeProject :: IO (BS.ByteString -> [(FilePath, BS.ByteString)])
colourNoticeProject = do
  noto <- notoBytes
  emoji <- BS.readFile "test/fixtures/colour-fonts/NotoColorEmoji-space-subset.ttf"
  let style = horizontalStyle <> "\n[fonts.body]\nja = 'fonts/body.otf'\nunicode-fonts = [{match = ['U+2764'], font = 'fonts/colour.ttf'}]\n"
  pure $ \extra -> [("manifest.toml", noticeManifest extra), ("style.toml", style), ("a.gm", TE.encodeUtf8 "\x6D77\x2764\xFE0E\x6D77\n"), ("fonts/body.otf", noto), ("fonts/colour.ttf", emoji)]

-- | G07168 is emitted for the explicitly selected screen PDF target.
buildScreenPlateNotice :: BS.ByteString -> (BuildOptions -> BuildOptions) -> IO Notified
buildScreenPlateNotice extra configure =
  buildNotified files (\opts -> configure opts {optTargets = Just [TargetPdfScreen]})
  where
    files =
      [ ("manifest.toml", miniManifest <> extra),
        ("style.toml", withBodyFont (horizontalStyle <> "\n[[plate]]\nname = \"Spot\"\nrole = \"spot\"\ncmyk = [0, 50000, 20000, 0]\n[color.swatches.spot]\nplates = {Spot = 65535}\n")),
        ("a.gm", "[color spot: x]\n")
      ]
        <> fakeFontFiles

buildMathNotice :: BS.ByteString -> (BuildOptions -> BuildOptions) -> IO Notified
buildMathNotice extra configure = withSystemTempDirectory "golem-math-notice" $ \tmp -> do
  ja <- BS.readFile "../../samples/math/fonts/NotoSerifJP-Regular.otf"
  la <- BS.readFile "../../samples/math/fonts/SourceSerif4-Regular.otf"
  ma <- BS.readFile "../../samples/math/fonts/STIX2Math.otf"
  writeFiles
    tmp
    [ ("manifest.toml", miniManifest <> "\n" <> extra),
      ("style.toml", horizontalStyle <> "\n[fonts.body]\nja = \"fonts/ja.otf\"\nlatin = \"fonts/latin.otf\"\n[fonts.math]\nlatin = \"fonts/math.otf\"\n"),
      ("a.gm", "[math: \\frac{\\frac{a}{b}}{\\frac{c}{d}}]\n"),
      ("fonts/ja.otf", ja),
      ("fonts/latin.otf", la),
      ("fonts/math.otf", ma)
    ]
  r <- build (configure (defaultOptions tmp) {optFonts = realProvider, optTargets = Just [TargetPdf]})
  outs <- forM (sort (brWritten r)) $ \p -> (drop (length (tmp </> "build/")) p,) <$> BS.readFile p
  pure (Notified (brDiagnostics r) outs)

{- | The PDF without its instance ID, which is computed from the text of
manifest.toml, and the production instructions without the digest of the PDF.
-}
withoutInstanceId :: (FilePath, BS.ByteString) -> (FilePath, BS.ByteString)
withoutInstanceId (p, b)
  | ".pdf" `isSuffixOf` p =
      let (before, rest) = BS.breakSubstring "/ID [" b
       in (p, before <> BS.drop 1 (BC.dropWhile (/= ']') rest))
  | "production.json" `isSuffixOf` p = (p, withoutDigest "\"pdfSha256\":\"" b)
  | "production.txt" `isSuffixOf` p = (p, withoutDigest "SHA-256: " b)
  | otherwise = (p, b)
  where
    -- the 64 digits after the first key
    withoutDigest key bytes =
      let (before, rest) = BS.breakSubstring key bytes
       in before <> BS.drop (BS.length key + 64) rest

noticeTests :: TestTree
noticeTests =
  testGroup
    "notices (golem-syntax ADR 0002)"
    [ testCase "the notices of a project" $ do
        n <- buildNotified (noticeProject "" noticeSource) id
        -- the @listing is code and style.toml has no [fonts.code]: G08008 (golem-driver ADR 0017)
        codesOf (nDiagnostics n) @?= ["G02062", "G02063", "G02064", "G04007", "G04008", "G08008"]
        map diagSeverity (nDiagnostics n) @?= replicate 6 Notice,
      -- golem-driver ADR 0043
      testCase "G03100: a zero indent of table in style.toml is a notice at style.toml; silence-notices drops it (docs/adr/0367)" $ do
        let style = withBodyFont horizontalStyle <> "\n[paragraph-styles.table]\nindent = \"0zw\"\n"
            files extra = [("manifest.toml", noticeManifest extra), ("style.toml", style), ("a.gm", "abc\n")] <> fakeFontFiles
        n <- buildNotified (files "") id
        [(diagCode d, diagSeverity d, diagMessage d) | d <- nDiagnostics n]
          @?= [(DiagnosticCode "G03100", Notice, "表のセルは字下げを掛けないので、table.indent = \"0zw\" は効果がありません")]
        assertBool "outputs" (not (null (nOutputs n)))
        quiet <- buildNotified (files "\n[diagnostics]\nsilence-notices = [\"G03100\"]\n") id
        nDiagnostics quiet @?= [],
      testCase "root ADR 0744 I6: silence-notices drops those notices only" $ do
        n <- buildNotified (noticeProject "\n[diagnostics]\nsilence-notices = [\"G02063\", \"G04008\"]\n" noticeSource) id
        codesOf (nDiagnostics n) @?= ["G02062", "G02064", "G04007", "G08008"],
      -- golem-parser ADR 0012
      testCase "G02079: an escaped space at the end of a verse line is dropped, and silence-notices drops G02079" $ do
        let verse = "@style verse\n  ab\\ \n  cd\n"
        n <- buildNotified (noticeProject "" verse) id
        codesOf (nDiagnostics n) @?= ["G02079"]
        let texts = [t | (fp, t) <- nOutputs n, ".txt" `isSuffixOf` fp]
        [fp | (fp, _) <- nOutputs n, ".txt" `isSuffixOf` fp] @?= ["text/horizontal/a.txt", "text/vertical/a.txt"]
        assertBool (show texts) (all ("ab\ncd" `BS.isInfixOf`) texts)
        quiet <- buildNotified (noticeProject "\n[diagnostics]\nsilence-notices = [\"G02079\"]\n" verse) id
        codesOf (nDiagnostics quiet) @?= [],
      -- docs/adr ADR 0046, docs/adr 0104
      testCase "G07047 is an info at a blank line dropped at the top of a column, given with --verbose only" $ do
        let src = "a\n\n@page-break\n\n@blank-line\n\nb\n"
        quiet <- buildNotified (noticeProject "" src) id
        codesOf (nDiagnostics quiet) @?= []
        n <- buildNotified (noticeProject "" src) (\o -> o {optVerbose = True})
        [(c, diagSeverity d, spanStart (diagSpan d)) | d <- nDiagnostics n, let { DiagnosticCode c = diagCode d }] @?= [("G07047", Info, 16)]
        map withoutInstanceId (nOutputs n) @?= map withoutInstanceId (nOutputs quiet),
      testCase "silence-info drops G07047 even with --verbose (docs/adr 0104)" $ do
        let src = "a\n\n@page-break\n\n@blank-line\n\nb\n"
        n <- buildNotified (noticeProject "\n[diagnostics]\nsilence-info = [\"G07047\"]\n" src) (\o -> o {optVerbose = True})
        codesOf (nDiagnostics n) @?= [],
      testCase "root ADR 0547 I2: silence-notices with G07047 is G03159 (docs/adr 0104)" $ do
        let src = "a\n\n@page-break\n\n@blank-line\n\nb\n"
        n <- buildNotified (noticeProject "\n[diagnostics]\nsilence-notices = [\"G07047\"]\n" src) id
        codesOf (nDiagnostics n) @?= ["G03159"],
      testCase "--verbose with --no-notices gives the infos and no notice (docs/adr 0104)" $ do
        let src = noticeSource <> "\na\n\n@page-break\n\n@blank-line\n\nb\n"
        n <- buildNotified (noticeProject "" src) (\o -> o {optVerbose = True, optNoNotices = True})
        codesOf (nDiagnostics n) @?= ["G07047"]
        loud <- buildNotified (noticeProject "" src) (\o -> o {optVerbose = True})
        -- the notices first, the info last
        assertBool (show (codesOf (nDiagnostics loud))) (length (nDiagnostics loud) > 1)
        drop (length (nDiagnostics loud) - 1) (codesOf (nDiagnostics loud)) @?= ["G07047"]
        [diagSeverity d | d <- nDiagnostics loud, diagSeverity d /= Info] @?= replicate (length (nDiagnostics loud) - 1) Notice,
      testCase "root ADR 0546 I1, I3: check reports a definite heading jump once and only for PDF/UA" $ do
        let files =
              [ ("manifest.toml", miniManifest <> "pdfua = \"1\"\n"),
                ("style.toml", withBodyFont horizontalStyle),
                ("a.gm", "# One\n\n### Three\n")
              ]
                <> fakeFontFiles
            result target = buildNotified files (\opts -> opts {optCheckOnly = True, optTargets = Just [target]})
        pdf <- result TargetPdf
        html <- result TargetHtml
        mixed <- buildNotified files (\opts -> opts {optTargets = Just [TargetPdf, TargetHtml]})
        let jumps = filter ((== DiagnosticCode "G07103") . diagCode) . nDiagnostics
        map diagSeverity (jumps pdf) @?= [Error]
        jumps html @?= []
        jumps mixed @?= jumps pdf
        assertBool "HTML is still written" (any (isSuffixOf ".html" . fst) (nOutputs mixed)),
      testCase "root ADR 0546 I1, I3: check reports the missing code font only for PDF" $ do
        let files = noticeProject "" "```\ntext\n```\n"
            result target = buildNotified files (\opts -> opts {optCheckOnly = True, optTargets = Just [target]})
        pdf <- result TargetPdf
        html <- result TargetHtml
        built <- buildNotified files id
        silenced <- buildNotified files (\opts -> opts {optCheckOnly = True, optNoNotices = True, optTargets = Just [TargetPdf]})
        let fonts = filter ((== DiagnosticCode "G08008") . diagCode) . nDiagnostics
        map diagSeverity (fonts pdf) @?= [Notice]
        fonts html @?= []
        fonts built @?= fonts pdf
        fonts silenced @?= [],
      testCase "root ADR 0546 I1, I3: adjacent blank-line runs span manuscript boundaries" $ do
        let files =
              [ ("manifest.toml", TE.encodeUtf8 (manifestToml testManifest {tmChapters = ["a.gm", "b.gm"], tmTargets = ["html"]})),
                ("style.toml", horizontalStyle),
                ("a.gm", "First.\n\n@blank-line 15\n"),
                ("b.gm", "@blank-line 15\n\nSecond.\n")
              ]
        built <- buildNotified files id
        let spaces = [diagSpan d | d <- nDiagnostics built, diagCode d == DiagnosticCode "G04011"]
        length spaces @?= 2
        length (nub (map spanFile spaces)) @?= 2,
      testCase "root ADR 0546 I1: a syntax error in a later chapter leaves a delimited blank-line run known" $ do
        let files =
              [ ("manifest.toml", TE.encodeUtf8 (manifestToml testManifest {tmChapters = ["a.gm", "b.gm", "c.gm"], tmTargets = ["html"]})),
                ("style.toml", horizontalStyle),
                ("a.gm", "First.\n\n@blank-line 15\n"),
                ("b.gm", "@blank-line 15\n\nSecond.\n"),
                ("c.gm", "[=]\n")
              ]
        checked <- buildNotified files (\opts -> opts {optCheckOnly = True})
        let spaces = [(diagSeverity d, diagSpan d) | d <- nDiagnostics checked, diagCode d == DiagnosticCode "G04011"]
        map fst spaces @?= [Notice, Notice]
        length (nub (map (spanFile . snd) spaces)) @?= 2,
      testCase "root ADR 0546 I1: grouped page controls keep one reported blank-line run" $ do
        let before = "First.\n\n"
            files =
              [ ("manifest.toml", TE.encodeUtf8 (manifestToml testManifest {tmChapters = ["a.gm", "b.gm"], tmTargets = ["html"]})),
                ("style.toml", horizontalStyle),
                ("a.gm", before <> "@blank-line 15.0\n@need-lines 1\n@blank-line 15\n\nLast.\n"),
                ("b.gm", "[=]\n")
              ]
        n <- buildNotified files (\opts -> opts {optCheckOnly = True})
        let findings = filter ((== DiagnosticCode "G04011") . diagCode) (nDiagnostics n)
        map (spanStart . diagSpan) findings @?= [BS.length before],
      testCase "root ADR 0546 I1: a blank separator at the end does not delimit a long run" $ do
        let files =
              [ ("manifest.toml", TE.encodeUtf8 (manifestToml testManifest {tmTargets = ["html"]})),
                ("style.toml", horizontalStyle),
                ("a.gm", "First.\n\n@blank-line 100\n\n---\n")
              ]
        n <- buildNotified files (\opts -> opts {optCheckOnly = True})
        filter (`elem` ["G04009", "G04011"]) (codesOf (nDiagnostics n)) @?= ["G04009", "G04009"],
      testCase "root ADR 0546 I1, I3: the first directly written note identifies the warning" $ do
        let files =
              [ ("manifest.toml", TE.encodeUtf8 (manifestToml testManifest {tmChapters = ["a.gm", "b.gm"], tmTargets = ["html"]})),
                ("style.toml", horizontalStyle <> "\n[notes]\nnumbering = \"page\"\n"),
                ("a.gm", "First.\n"),
                ("b.gm", "Second[note: first] and[note: second].\n")
              ]
        built <- buildNotified files id
        let sites = [diagSpan d | d <- nDiagnostics built, diagCode d == DiagnosticCode "G03259"]
        map spanStart sites @?= [6],
      testCase "root ADR 0546 I1: the first direct note survives an independent syntax error" $ do
        let files =
              [ ("manifest.toml", TE.encodeUtf8 (manifestToml testManifest {tmChapters = ["a.gm", "b.gm"], tmTargets = ["html"]})),
                ("style.toml", horizontalStyle <> "\n[notes]\nnumbering = \"page\"\n"),
                ("a.gm", "First[note: directly written].\n"),
                ("b.gm", "[=]\n")
              ]
        n <- buildNotified files (\opts -> opts {optCheckOnly = True})
        let warnings = filter ((== DiagnosticCode "G03259") . diagCode) (nDiagnostics n)
        map (\d -> (diagSeverity d, spanStart (diagSpan d))) warnings @?= [(Warning, 5)],
      testCase "root ADR 0546 I2, I3: a generated note can be the first note in a book" $ do
        let files =
              [ ("manifest.toml", TE.encodeUtf8 (manifestToml testManifest {tmChapters = ["a.gm"], tmTargets = ["html"]})),
                ("style.toml", horizontalStyle <> "\n[notes]\nnumbering = \"page\"\n"),
                ("a.gm", "@import f.emet * as f\n\nFirst[f.mark] and[note: written].\n"),
                ("f.emet", "@inline\npub mark :: Inlines\nmark = inline::note (inline::text \"generated\")\n")
              ]
        n <- buildNotified files id
        let warnings = filter ((== DiagnosticCode "G03259") . diagCode) (nDiagnostics n)
        map (\d -> (diagSeverity d, spanStart (diagSpan d))) warnings @?= [(Warning, BS.length "@import f.emet * as f\n\nFirst")],
      testCase "root ADR 0546 I2, I3: a generated block defers the heading check to PDF layout" $ do
        let files =
              [ ("manifest.toml", miniManifest <> "pdfua = \"1\"\n"),
                ("style.toml", withBodyFont horizontalStyle),
                ("a.gm", "@import f.emet * as f\n\n# One\n\n@f.middle\n\n### Three\n"),
                ("f.emet", "@block\npub middle :: Blocks\nmiddle = block::paragraph (inline::text \"second\")\n")
              ]
                <> fakeFontFiles
            jumps = filter (== "G07103") . codesOf . nDiagnostics
        checked <- buildNotified files (\opts -> opts {optCheckOnly = True})
        built <- buildNotified files id
        jumps checked @?= []
        jumps built @?= ["G07103"],
      testCase "root ADR 0546 I2, I3: a generated separator can extend a written blank-line run" $ do
        let files =
              [ ("manifest.toml", TE.encodeUtf8 (manifestToml testManifest {tmTargets = ["html"]})),
                ("style.toml", horizontalStyle <> "\n[separators.default]\nfunction = \"f.emet\"\ncommand = \"gap\"\n"),
                ("a.gm", "First.\n\n@blank-line 15\n\n---\n\nLast.\n"),
                ("f.emet", "import golem_host\n@block\npub gap :: Blocks\ngap = [BlankLines 15]\n")
              ]
        checked <- buildNotified files (\opts -> opts {optCheckOnly = True})
        let spaces = [diagSpan d | d <- nDiagnostics checked, diagCode d == DiagnosticCode "G04011"]
        map spanStart spaces @?= [BS.length "First.\n\n", BS.length "First.\n\n@blank-line 15\n\n"],
      testCase "root ADR 0546 I2, I3: generated code uses the PDF diagnostic and direct code reaches preflight" $ do
        let generated =
              noticeProject "" "@import f.emet * as f\n\nCode: [f.snippet]\n"
                <> [("f.emet", "import golem_host\n@inline\npub snippet :: Inlines\nsnippet = inline::style :code (inline::text \"text\")\n")]
            codes = filter (== "G08008") . codesOf
        checked <- buildNotified generated (\opts -> opts {optCheckOnly = True})
        built <- buildNotified generated id
        codes (nDiagnostics checked) @?= []
        codes (nDiagnostics built) @?= ["G08008"]
        withSystemTempDirectory "golem-book-code-font" $ \tmp -> do
          writeFiles tmp (noticeProject "" "```\ntext\n```\n")
          preflightResult <- preflight (defaultPreflightOptions tmp) {poFonts = fakeProvider}
          codes (prDiagnostics preflightResult) @?= ["G08008"],
      testCase "root ADR 0514 I1, I4: golem check reports an unknown command in a rejected slot" $ do
        n <- buildNotified (noticeProject "" "[cite key: [unknown]]\n") (\opts -> opts {optCheckOnly = True, optNoNotices = True})
        codesOf (nDiagnostics n) @?= ["G02022", "G02038"],
      testCase "--no-notices drops every notice and keeps the errors" $ do
        n <- buildNotified (noticeProject "" (noticeSource <> "\n[unknown: x]\n")) (\o -> o {optNoNotices = True})
        codesOf (nDiagnostics n) @?= ["G02022"]
        n' <- buildNotified (noticeProject "" (noticeSource <> "\n[unknown: x]\n")) id
        take 1 (codesOf (nDiagnostics n')) @?= ["G02022"]
        assertBool "notices after the error" (length (nDiagnostics n') > 1),
      -- the spec: a notice or an info does not change the bytes of the outputs (docs/adr 0104)
      testCase "no notice of noticeCodes and no info of infoCodes changes the outputs of the four targets" $ do
        colour <- colourNoticeProject
        let builds = map (buildNotified .) everyNoticeProjects <> [buildNotifiedWith realProvider . colour, buildScreenPlateNotice, buildMathNotice]
        raised <- forM builds $ \buildProject -> do
          loud <- buildProject "" id
          [diagCode d | d <- nDiagnostics loud, diagSeverity d /= Notice] @?= []
          quiet <- buildProject silenceAllNotices id
          nDiagnostics quiet @?= []
          map withoutInstanceId (nOutputs quiet) @?= map withoutInstanceId (nOutputs loud)
          none <- buildProject "" (\o -> o {optNoNotices = True})
          nDiagnostics none @?= []
          nOutputs none @?= nOutputs loud
          verbose <- buildProject "" (\o -> o {optVerbose = True})
          [diagCode d | d <- nDiagnostics verbose, diagSeverity d `notElem` [Notice, Info]] @?= []
          [d | d <- nDiagnostics verbose, diagSeverity d /= Info] @?= nDiagnostics loud
          nOutputs verbose @?= nOutputs loud
          silencedInfo <- buildProject silenceAllInfo (\o -> o {optVerbose = True})
          nDiagnostics silencedInfo @?= nDiagnostics loud
          map withoutInstanceId (nOutputs silencedInfo) @?= map withoutInstanceId (nOutputs loud)
          pure (map diagCode (nDiagnostics loud), [diagCode d | d <- nDiagnostics verbose, diagSeverity d == Info], map fst (nOutputs loud))
        -- a new notice or info must be added to the projects; G03134 is a
        -- notice of golem new (docs/adr/0273), which builds nothing; G05101 is
        -- a notice of golem lint and golem check (root ADR 0647); G09122 is a
        -- notice of golem preflight (root ADR 0838); G03440 and G03441 are
        -- those of an edition (root ADR 0848, EditionsSpec of golem-cli)
        sort (nub (concatMap (\(n, _, _) -> n) raised)) @?= sort (filter (`notElem` map DiagnosticCode ["G03134", "G03440", "G03441", "G05101", "G09122"]) noticeCodes)
        -- G05100 belongs to golem lint, while these projects exercise golem build.
        sort (nub (concatMap (\(_, i, _) -> i) raised)) @?= sort (filter (/= DiagnosticCode "G05100") infoCodes)
        let written = concatMap (\(_, _, w) -> w) raised
        assertBool (show written) (all (\ext -> any (ext `isSuffixOf`) written) [".pdf", ".epub", ".html", ".txt"]),
      testCase "ADR 0341 I2: legacy listing path stops before reading its asset" $ do
        n <- buildNotified (noticeProject "" "@listing src=missing.hs\n") id
        codesOf (nDiagnostics n) @?= ["G02250"]
        both <- buildNotified (noticeProject "" "@listing missing-a.hs src=missing-b.hs\n") id
        codesOf (nDiagnostics both) @?= ["G02253"]
        positional <- buildNotified (noticeProject "" "@listing missing-a.hs missing-b.hs\n") id
        codesOf (nDiagnostics positional) @?= ["G02253"]
        twice <- buildNotified (noticeProject "" "@listing src=missing-a.hs src=missing-b.hs\n") id
        codesOf (nDiagnostics twice) @?= ["G02077"]
        quiet <- buildNotified (noticeProject "" "@listing src=missing.hs\n") (\o -> o {optNoNotices = True})
        codesOf (nDiagnostics quiet) @?= ["G02250"],
      testCase "ADR 0341 I2: --no-notices does not let a legacy listing path build" $
        forM_ ["@listing src=code.hs\n", "@listing code.hs src=code.hs\n", "@listing code.hs code.hs\n"] $ \src -> do
          n <- buildNotified (noticeProject "" src) (\o -> o {optNoNotices = True})
          map diagSeverity (nDiagnostics n) @?= [Error]
          nOutputs n @?= [],
      testCase "ADR 0341 I1: a positional @listing path builds with no path error" $ do
        n <- buildNotified (noticeProject "" "@listing code.hs\n") (\o -> o {optNoNotices = True})
        [c | c <- codesOf (nDiagnostics n), c `elem` ["G02250", "G02253"]] @?= []
        assertBool "outputs" (not (null (nOutputs n))),
      testCase "ADR 0341 I4: silence-notices with the retired G02065 is G03024" $ do
        n <- buildNotified (noticeProject "\n[diagnostics]\nsilence-notices = [\"G02065\"]\n" "@listing code.hs\n") id
        codesOf (nDiagnostics n) @?= ["G03024"]
        nOutputs n @?= [],
      testCase "ADR 0342 I2: --no-notices does not let a dash range build" $
        forM_ ["@listing code.hs lines=1-1\n", "@listing code.hs lines=\"1-1, 1-1\"\n", "``` highlight=1-2,4-5\na\nb\nc\nd\ne\n```\n"] $ \src -> do
          n <- buildNotified (noticeProject "" src) (\o -> o {optNoNotices = True})
          codesOf (nDiagnostics n) @?= ["G02251"]
          map diagSeverity (nDiagnostics n) @?= [Error]
          nOutputs n @?= [],
      testCase "ADR 0342 I1: a list of lines and ranges builds with no error" $
        forM_ ["@listing code.hs lines=\"1, 1...1\"\n", "``` highlight=\"1...2, 4\"\na\nb\nc\nd\ne\n```\n"] $ \src -> do
          n <- buildNotified (noticeProject "" src) id
          [diagCode d | d <- nDiagnostics n, diagSeverity d == Error] @?= []
          assertBool "outputs" (not (null (nOutputs n))),
      testCase "ADR 0342 I4: silence-notices with the retired G02108 is G03024" $ do
        n <- buildNotified (noticeProject "\n[diagnostics]\nsilence-notices = [\"G02108\"]\n" "@listing code.hs\n") id
        codesOf (nDiagnostics n) @?= ["G03024"]
        nOutputs n @?= [],
      testCase "ADR 0344 I4: silence-notices with each retired code of the style formats is G03024" $
        forM_ ["G03114", "G03115", "G03116", "G03117"] $ \code -> do
          n <- buildNotified (noticeProject ("\n[diagnostics]\nsilence-notices = [\"" <> code <> "\"]\n") "a.\n") id
          codesOf (nDiagnostics n) @?= ["G03024"]
          nOutputs n @?= [],
      testCase "ADR 0343 I2: --no-notices does not let a legacy or doubled table path build" $
        forM_ [("@table src=t.csv\n", "G02252"), ("@table t.csv src=t.csv\n", "G02130"), ("@table t.csv t.csv\n", "G02130")] $ \(src, code) -> do
          n <- buildNotified (noticeProject "" src <> [("t.csv", "a,b\nc,d\n")]) (\o -> o {optNoNotices = True})
          codesOf (nDiagnostics n) @?= [code]
          map diagSeverity (nDiagnostics n) @?= [Error]
          nOutputs n @?= [],
      testCase "ADR 0343 I1: a positional @table path builds with no diagnostics" $ do
        n <- buildNotified (noticeProject "" "@table t.csv\n" <> [("t.csv", "a,b\nc,d\n")]) id
        codesOf (nDiagnostics n) @?= []
        assertBool "outputs" (not (null (nOutputs n))),
      testCase "ADR 0343 I4: silence-notices with the retired G02129 is G03024" $ do
        n <- buildNotified (noticeProject "\n[diagnostics]\nsilence-notices = [\"G02129\"]\n" "@table t.csv\n" <> [("t.csv", "a,b\nc,d\n")]) id
        codesOf (nDiagnostics n) @?= ["G03024"]
        nOutputs n @?= [],
      testCase "ADR 0391 I4: silence-notices with the retired G02155 is G03024" $ do
        n <- buildNotified (noticeProject "\n[diagnostics]\nsilence-notices = [\"G02155\"]\n" "@set x = 1\n\n[= x]\n") id
        codesOf (nDiagnostics n) @?= ["G03024"]
        nOutputs n @?= [],
      testCase "ADR 0391 I3: @set builds with no diagnostics" $ do
        n <- buildNotified (noticeProject "" "@set x = 1\n\n[= x]\n") id
        codesOf (nDiagnostics n) @?= []
        assertBool "outputs" (not (null (nOutputs n))),
      testCase "G03023: no style.toml, at the start of manifest.toml" $ do
        let files = [("manifest.toml", TE.encodeUtf8 (manifestToml testManifest {tmTargets = ["html", "epub", "text"]})), ("a.gm", "x\n")]
        n <- buildNotified files id
        [(diagCode d, diagSeverity d, spanStart (diagSpan d), spanEnd (diagSpan d)) | d <- nDiagnostics n] @?= [(DiagnosticCode "G03023", Notice, 0, 0)]
        q <- buildNotified files (\o -> o {optNoNotices = True})
        nDiagnostics q @?= []
        nOutputs q @?= nOutputs n
        withStyle <- buildNotified (("style.toml", "") : files) id
        codesOf (nDiagnostics withStyle) @?= [],
      testCase "G03023 comes with G08007 when the PDF has no fonts" $ do
        n <- buildNotified [("manifest.toml", miniManifest), ("a.gm", "x\n")] id
        -- no page either (G07001); the notice comes after the errors
        let cs = codesOf (nDiagnostics n)
        assertBool (show cs) ("G08007" `elem` cs)
        drop (length cs - 1) cs @?= ["G03023"],
      testCase "G03120: no paragraph-separator in [source], at the start of manifest.toml (docs/adr/0193)" $ do
        n <- buildNotified (separatorProject id "") id
        [(diagCode d, diagSeverity d, spanStart (diagSpan d), spanEnd (diagSpan d)) | d <- nDiagnostics n] @?= [(DiagnosticCode "G03120", Notice, 0, 0)],
      testCase "G03120: none when [source] writes blank-line or line (docs/adr/0193)" $
        mapM_
          ( \v -> do
              n <- buildNotified (separatorProject id ("\n[source]\nparagraph-separator = \"" <> v <> "\"\n")) id
              codesOf (nDiagnostics n) @?= []
          )
          ["blank-line", "line"],
      testCase "G03120: a chapter entry alone still gives it (docs/adr/0193)" $ do
        let entry = replaceIn "chapters = [\"a.gm\"]" "chapters = [{ file = \"a.gm\", paragraph-separator = \"blank-line\" }]"
        n <- buildNotified (separatorProject entry "") id
        codesOf (nDiagnostics n) @?= ["G03120"],
      testCase "G03120: silence-notices silences it (docs/adr/0193)" $ do
        n <- buildNotified (separatorProject id "\n[diagnostics]\nsilence-notices = [\"G03120\"]\n") id
        codesOf (nDiagnostics n) @?= [],
      testCase "a paragraph of two lines is two paragraphs without paragraph-separator, one with blank-line (docs/adr/0193)" $ do
        let paragraphs n = length [() | (p, o) <- nOutputs n, ".html" `isSuffixOf` p, piece <- BC.split '<' o, "p>" `BS.isPrefixOf` piece || "p " `BS.isPrefixOf` piece, "line" `BS.isInfixOf` piece]
        byDefault <- buildNotified (separatorProject id "") id
        blank <- buildNotified (separatorProject id "\n[source]\nparagraph-separator = \"blank-line\"\n") id
        (paragraphs byDefault, paragraphs blank) @?= (2, 1)
    ]
  where
    -- a project with style.toml (no G03023) and a paragraph of two lines, to HTML
    separatorProject edit extra =
      [ ("manifest.toml", edit (TE.encodeUtf8 (manifestToml testManifest {tmExtra = extra, tmSource = Nothing}))),
        ("style.toml", ""),
        ("a.gm", "first line\nsecond line\n")
      ]

-- * golem explain (golem-cli ADR 0005)

explainTests :: TestTree
explainTests =
  testGroup
    "explanations of the diagnostic codes (golem-cli ADR 0005)"
    [ testGroup
        "the generated module of docs/diagnostics/ (docs/adr/0203)"
        [ testCase "documentTexts are the documents of docs/diagnostics/ byte for byte" $ do
            -- modules/golem-driver/diagnostics links to docs/diagnostics
            names <- sort . filter (".md" `isSuffixOf`) <$> listDirectory "diagnostics"
            files <- mapM (\n -> (,) ("docs/diagnostics/" <> n) <$> BS.readFile ("diagnostics" </> n)) names
            assertBool
              "Golem.Evaluate.Explain.Embedded differs from docs/diagnostics/; run sh scripts/gen-embedded.sh"
              ([(path, TE.encodeUtf8 doc) | (path, doc) <- documentTexts] == files),
          testCase "every document of documentTexts has the form of the catalog, with a section or more in all" $ do
            assertBool "no document" (not (null documentTexts))
            sections <- forM documentTexts $ \(path, doc) -> case parseCatalog path doc of
              Left e -> assertFailure (path <> " breaks the form of the catalog: " <> T.unpack e)
              Right es -> pure es
            assertBool "no section" (not (all null sections)),
          testCase "docs/diagnostics/diagnostics.md holds the rules and no section" $
            fmap (fmap length . parseCatalog "docs/diagnostics/diagnostics.md") (lookup "docs/diagnostics/diagnostics.md" documentTexts) @?= Just (Right 0)
        ],
      testGroup
        "docs/diagnostics/ covers the codes in the sources"
        [ testCase "every code in the sources is in the catalog and in use" $ do
            used <- sourceCodes
            assertBool "no code found in the sources" (not (null used))
            case [c | c <- used, fmap exStatus (Map.lookup c catalog) /= Just InUse] of
              [] -> pure ()
              missing -> assertFailure ("codes without an explanation in use: " <> unwords (map T.unpack missing)),
          testCase "every code in use is in the sources" $ do
            used <- sourceCodes
            case [c | (c, e) <- Map.toList catalog, exStatus e == InUse, c `notElem` used] of
              [] -> pure ()
              unused -> assertFailure ("codes in use but not in the sources (make them retired): " <> unwords (map T.unpack unused)),
          testCase "every code in the catalog is G or E, the two digits of a stage and three digits (docs/adr 0061, docs/adr/0160)" $ do
            let stages = \case
                  "G" -> ["01", "02", "03", "04", "05", "06", "07", "08", "09", "10"]
                  "E" -> ["01", "02", "03", "04", "05", "06", "07"]
                  _ -> []
                malformed c = T.length c /= 6 || T.take 2 (T.drop 1 c) `notElem` stages (T.take 1 c)
            assertBool "a catalog" (not (Map.null catalog))
            filter malformed (Map.keys catalog) @?= [],
          testCase "no code of four digits is in the sources (docs/adr 0061)" $ do
            dirs <- sourceDirs
            files <- concat <$> mapM haskellFiles dirs
            old <- concat <$> mapM (fmap (quotedCodesOf 4) . TIO.readFile) files
            old @?= [],
          testCase "no retired code is in the sources" $ do
            used <- sourceCodes
            [c | (c, e) <- Map.toList catalog, exStatus e == Retired, c `elem` used] @?= [],
          testCase "the profile-dependent codes, and only they, are a warning in dev and an error in prod" $ do
            let dependent = [c | DiagnosticCode c <- profileDependentCodes]
                isDependent e = "- 重大度: dev では警告、prod ではエラー" `elem` T.lines (exBody e)
            assertBool "some profile-dependent codes" (not (null dependent))
            sort [c | (c, e) <- Map.toList catalog, isDependent e] @?= sort dependent,
          testCase "ADR 0389 A1: the paragraph of the profile-dependent codes names every code of profileDependentCodes, G07127 and G07128 among them" $ do
            let dependent = [c | DiagnosticCode c <- profileDependentCodes]
                -- the line after the one that names profileDependentCodes
                listed = case dropWhile (not . ("重大度がプロファイルで変わるコードは" `T.isPrefixOf`)) (T.lines rules) of
                  _ : l : _ -> l
                  _ -> ""
            assertBool "G07127 and G07128 are profile-dependent" (all (`elem` dependent) ["G07127", "G07128"])
            [c | c <- dependent, not (("[" <> c <> "](" <> T.pack (partFile c) <> "#" <> T.toLower c <> ")") `T.isInfixOf` listed)] @?= []
            fmap exTitle (lookupExplanation "G07127") @?= Just "キャプションの字下げが行の幅を使い切ります"
            fmap exTitle (lookupExplanation "G07128") @?= Just "傍注の字下げが傍注の領域の幅を使い切ります",
          testCase "the infos of the catalog are infoCodes (docs/adr 0104)" $ do
            let isInfo e = "- 重大度: 情報" `elem` T.lines (exBody e)
            sort [c | (c, e) <- Map.toList catalog, exStatus e == InUse, isInfo e] @?= sort [c | DiagnosticCode c <- infoCodes],
          testCase "the notices of the catalog are noticeCodes (golem-syntax ADR 0002)" $ do
            let isNotice e = "- 重大度: お知らせ" `elem` T.lines (exBody e)
            sort [c | (c, e) <- Map.toList catalog, exStatus e == InUse, isNotice e] @?= sort [c | DiagnosticCode c <- noticeCodes],
          testCase "the preflight codes of the catalog are preflightCodes (golem-cli ADR 0006)" $ do
            let isPreflight e = any ("- 重大度: プリフライトの設定による" `T.isPrefixOf`) (T.lines (exBody e))
            sort [c | (c, e) <- Map.toList catalog, exStatus e == InUse, isPreflight e] @?= sort [c | DiagnosticCode c <- preflightCodes],
          testCase "root ADR 0544 I3: the embedded catalog retains both retired index codes" $
            map (fmap exStatus . lookupExplanation) ["G02315", "G02316"] @?= replicate 2 (Just Retired),
          testCase "the catalog has G02044 retired" $
            fmap exStatus (lookupExplanation "G02044") @?= Just Retired,
          testCase "golem explain G03029 explains it (golem-driver ADR 0041)" $
            fmap (\e -> (exStatus e, exTitle e)) (lookupExplanation "G03029") @?= Just (InUse, "隠しノンブルが仕上がりの線を越えます"),
          testCase "G02004 and G02095 are retired; G02101, G02102 and G06100 are in use and in the sources (docs/adr ADR 0101)" $ do
            map (fmap exStatus . lookupExplanation) ["G02004", "G02095"] @?= replicate 2 (Just Retired)
            map (fmap exStatus . lookupExplanation) ["G02101", "G02102", "G06100"] @?= replicate 3 (Just InUse)
            used <- sourceCodes
            [c | c <- ["G02101", "G02102", "G06100"], c `notElem` used] @?= [],
          testCase "golem explain G01100 explains the reserved syntax (docs/adr ADR 0115)" $ do
            fmap (\e -> (exStatus e, exTitle e)) (lookupExplanation "G01100") @?= Just (InUse, "予約された記法です")
            used <- sourceCodes
            assertBool "G01100 in the sources" ("G01100" `elem` used),
          testCase "G02096, G02097, G02098 and G02099 are in use and in the sources (docs/adr ADR 0056, ADR 0060)" $ do
            map (fmap exStatus . lookupExplanation) ["G02096", "G02097", "G02098", "G02099"] @?= replicate 4 (Just InUse)
            used <- sourceCodes
            [c | c <- ["G02096", "G02097", "G02098", "G02099"], c `notElem` used] @?= []
        ],
      testGroup
        "root ADR 0430: golem explain writes フォルダ"
        [ testCase "root ADR 0430 I2: no section golem explain shows has フォルダー" $
            [c | (c, e) <- Map.toList catalog, any ("フォルダー" `T.isInfixOf`) [exTitle e, exBody e]] @?= [],
          testCase "root ADR 0430 I2: golem explain G08102 and G08104 have no フォルダー" $ do
            let bodies = [fmap exBody (lookupExplanation c) | c <- ["G08102", "G08104"]]
            assertBool "G08102 or G08104 is missing" (all isJust bodies)
            [b | Just b <- bodies, "フォルダー" `T.isInfixOf` b] @?= []
        ],
      testGroup
        "root ADR 0428: the empty field of [printings] recommends {{ and }}"
        [ testCase "root ADR 0428 I1: golem explain G03269 recommends {{ and }}, not \\{ and \\}" $ do
            let causeAndFix = maybe [] (causeAndFixOf . exBody) (lookupExplanation "G03269")
            causeAndFix
              @?= [ "### 主な原因",
                    "",
                    "- 欄の名前を書き忘れた。",
                    "- 文字の `{}` を `{{}}` と書かなかった。",
                    "",
                    "### 直し方",
                    "",
                    "欄の名前を書くか、文字の `{` と `}` を `{{` と `}}` と書く。"
                  ]
            [l | l <- causeAndFix, any (`T.isInfixOf` l) ["\\{", "\\}"]] @?= [],
          testCase "root ADR 0428 I2: golem explain G03267 is as before" $
            maybe [] (causeAndFixOf . exBody) (lookupExplanation "G03267")
              @?= [ "### 主な原因",
                    "",
                    "- `{year` のように、欄の `}` を書き忘れた。",
                    "- 文字の `{` を `{{` と書かなかった。",
                    "",
                    "### 直し方",
                    "",
                    "欄を `}` で閉じるか、文字の `{` を `{{` と書く。"
                  ],
          testCase "root ADR 0428 I2: golem explain G03268 is as before" $
            maybe [] (causeAndFixOf . exBody) (lookupExplanation "G03268")
              @?= [ "### 主な原因",
                    "",
                    "- `year}` のように、欄の `{` を書き忘れた。",
                    "- 文字の `}` を `}}` と書かなかった。",
                    "",
                    "### 直し方",
                    "",
                    "欄の `{` を足すか、文字の `}` を `}}` と書く。"
                  ]
        ],
      testGroup
        "the form of the document"
        [ testCase "two good sections give their titles, statuses and bodies" $
            case parseCatalog part (T.unlines (preamble <> inUse "G01001" <> retired "G01044")) of
              Left e -> assertFailure (T.unpack e)
              Right es -> do
                map exCode es @?= ["G01001", "G01044"]
                map exTitle es @?= ["G01001 の題", "G01044 の題"]
                map exStatus es @?= [InUse, Retired]
                map exBody es @?= [T.intercalate "\n" (dropLast (inUse "G01001")), T.intercalate "\n" (dropLast (retired "G01044"))],
          bad "no 直し方" (preamble <> inUse "G01001" <> without "### 直し方" (inUse "G01002")) "## G01002",
          bad "no title" (preamble <> inUse "G01001" <> without "G01002 の題" (inUse "G01002")) "## G01002",
          bad "no status" (preamble <> inUse "G01001" <> without "- 状態: 使用中" (inUse "G01002")) "## G01002",
          bad "a bad severity" (preamble <> inUse "G01001" <> map (\l -> if l == "- 重大度: エラー" then "- 重大度: 致命的" else l) (inUse "G01002")) "- 重大度: 致命的",
          testCase "お知らせ is a severity (golem-syntax ADR 0002)" $
            fmap (map exCode) (parseCatalog part (T.unlines (preamble <> inUse "G01001" <> map (\l -> if l == "- 重大度: エラー" then "- 重大度: お知らせ" else l) (inUse "G01002")))) @?= Right ["G01001", "G01002"],
          testCase "a severity by the preflight rules, with the default of print (golem-cli ADR 0006)" $
            fmap (map exCode) (parseCatalog part (T.unlines (preamble <> inUse "G01001" <> map (\l -> if l == "- 重大度: エラー" then "- 重大度: プリフライトの設定による（print では警告）" else l) (inUse "G01002")))) @?= Right ["G01001", "G01002"],
          testCase "情報 is a severity (docs/adr 0104)" $
            fmap (map exCode) (parseCatalog part (T.unlines (preamble <> inUse "G01001" <> map (\l -> if l == "- 重大度: エラー" then "- 重大度: 情報" else l) (inUse "G01002")))) @?= Right ["G01001", "G01002"],
          bad "a severity that is none of the five" (preamble <> inUse "G01001" <> map (\l -> if l == "- 重大度: エラー" then "- 重大度: ヒント" else l) (inUse "G01002")) "- 重大度: ヒント",
          bad "out of order" (preamble <> inUse "G01002" <> inUse "G01001") "## G01001",
          bad "a code twice" (preamble <> inUse "G01001" <> inUse "G01001") "## G01001",
          testCase "a retired section without 主な原因 is accepted" $
            fmap (map exCode) (parseCatalog "docs/diagnostics/02.md" (T.unlines (preamble <> retired "G02044"))) @?= Right ["G02044"],
          bad "a section in the document of another stage" (preamble <> inUse "G01001" <> inUse "G02001") "## G02001",
          badAt "docs/diagnostics/diagnostics.md" "a section in the document of the rules" (preamble <> inUse "G01001") "## G01001",
          testCase "an E code is in e and the two digits of its stage, a G code in the two digits" $
            map partFile ["E01100", "E05108", "G01001", "G02003", "G10001"] @?= ["e01.md", "e05.md", "01.md", "02.md", "10.md"],
          testCase "an E code is in the document of its stage" $
            fmap (map exCode) (parseCatalog "docs/diagnostics/e05.md" (T.unlines (preamble <> inUse "E05108"))) @?= Right ["E05108"]
        ],
      testGroup
        "lookup, hint and URL"
        [ testCase "a code is explained whatever its case" $ do
            fmap exCode (lookupExplanation "g01017") @?= Just "G01017"
            fmap exCode (lookupExplanation "G01017") @?= Just "G01017"
            fmap exCode (lookupExplanation "G9999") @?= Nothing,
          testCase "the explain hint names the smallest documented code, once" $ do
            let d c = diagnostic c Error (SrcSpan (FileId 0) 0 0) "m"
            explainHint [d "G04003", d "G01017", d "X001"] @?= "コードの説明は golem explain <コード> で表示できます（例: golem explain G01017）"
            explainHint [d "X001"] @?= ""
            explainHint [] @?= "",
          testCase "a code's description URL points at its section on main" $ do
            codeDescriptionUrl (DiagnosticCode "G01017") @?= Just "https://github.com/tett23/golem/blob/main/docs/diagnostics/01.md#g01017"
            codeDescriptionUrl (DiagnosticCode "G02003") @?= Just "https://github.com/tett23/golem/blob/main/docs/diagnostics/02.md#g02003"
            codeDescriptionUrl (DiagnosticCode "E05108") @?= Just "https://github.com/tett23/golem/blob/main/docs/diagnostics/e05.md#e05108"
            codeDescriptionUrl (DiagnosticCode "X001") @?= Nothing
        ]
    ]
  where
    -- The rules, without the sections (docs/diagnostics/diagnostics.md).
    rules = fromMaybe "" (lookup "docs/diagnostics/diagnostics.md" documentTexts)
    -- The document of the stage 01, for the sections of the tests of the form.
    part = "docs/diagnostics/01.md"
    -- The lines of 主な原因 and 直し方 of a body, without the blank lines at the end (root ADR 0428).
    causeAndFixOf = reverse . dropWhile T.null . reverse . dropWhile (/= "### 主な原因") . T.lines
    preamble = ["# 診断のコード", "", "前書き。", "", "## 番号の区分", "", "表。", ""]
    inUse c = ["## " <> c, "", c <> " の題", "", "- 重大度: エラー", "- 状態: 使用中", "", "### 意味", "", "意味。", "", "### 主な原因", "", "- 原因。", "", "### 直し方", "", "直す。", ""]
    retired c = ["## " <> c, "", c <> " の題", "", "- 重大度: エラー", "- 状態: 廃止", "", "### 意味", "", "廃止した。", "", "### 直し方", "", "代わりに書く。", ""]
    dropLast xs = take (length xs - 1) xs
    without l = filter (/= l)
    bad = badAt part
    badAt path name ls at = testCase (name <> " is rejected with the line number") $
      case parseCatalog path (T.unlines ls) of
        Right _ -> assertFailure "accepted"
        Left e -> do
          let n = last [i | (i, l) <- zip [1 :: Int ..] ls, l == at]
          assertBool (T.unpack e) (T.pack (show n <> " 行目") `T.isInfixOf` e)

{- | The codes in the sources: the strings @"G@, five digits and @"@ in the
Haskell files under ../*/src and ../golem-cli/app (not the tests, which
write codes to cause errors).
-}
sourceCodes :: IO [T.Text]
sourceCodes = do
  dirs <- sourceDirs
  files <- concat <$> mapM haskellFiles dirs
  codes <- mapM (fmap (quotedCodesOf 5) . TIO.readFile) files
  pure (sort (nub (concat codes)))

{- | The folders of the sources of every package: src, and src-plugins and
src-no-plugins of golem-evaluate and golem-driver, which their flags
plugins choose between (docs/adr/0199, root ADR 0434); and the app of
golem-cli and the modules it shares with its tests (root ADR 0657).
-}
sourceDirs :: IO [FilePath]
sourceDirs = do
  pkgs <- listDirectory ".." >>= filterM doesDirectoryExist . map (".." </>)
  dirs <- concat <$> mapM (\p -> map (p </>) . filter isSourceDir <$> listDirectory p) pkgs
  filterM doesDirectoryExist (dirs <> ["../golem-cli/app", "../golem-cli/shared"])
  where
    isSourceDir d = d == "src" || "src-" `isPrefixOf` d

haskellFiles :: FilePath -> IO [FilePath]
haskellFiles dir = do
  entries <- map (dir </>) <$> listDirectory dir
  dirs <- filterM doesDirectoryExist entries
  nested <- concat <$> mapM haskellFiles dirs
  pure ([e | e <- entries, ".hs" `isSuffixOf` e, e `notElem` dirs] <> nested)

-- | The strings @"G@ or @"E@ (the codes of .emet, docs/adr/0160), @n@ digits and @"@ in a source.
quotedCodesOf :: Int -> T.Text -> [T.Text]
quotedCodesOf n src =
  [ code
  | prefix <- ["\"G", "\"E"],
    (_, rest) <- T.breakOnAll prefix src,
    let code = T.take (n + 1) (T.drop 1 rest),
    T.length code == n + 1,
    T.all isDigit (T.drop 1 code),
    T.take 1 (T.drop (n + 2) rest) == "\""
  ]

-- | The fixture copied to @root@ with @src@ after its chapter 02.
withChapter :: FilePath -> BS.ByteString -> IO Int
withChapter root src = do
  copyTree fixture root
  before <- BS.readFile (root </> "chapters/02.gm")
  BS.writeFile (root </> "chapters/02.gm") (before <> "\n" <> src)
  pure (BS.length before + 1)

-- | The diagnostics of evaluation (G02xxx) of a check of @root@.
evalDiags :: FilePath -> IO [(T.Text, T.Text, Int, Int)]
evalDiags root = do
  r <- build (defaultOptions root) {optCheckOnly = True}
  pure
    [ (c, diagMessage d, spanStart (diagSpan d), spanEnd (diagSpan d))
    | d <- brDiagnostics r,
      let DiagnosticCode c = diagCode d,
      "G02" `T.isPrefixOf` c
    ]

-- | golem-eval ADR 0003: the paths of assets and G02008 in S1.
evalDiagnosticTests :: TestTree
evalDiagnosticTests =
  testGroup
    "evaluation diagnostics (golem-eval ADR 0003)"
    [ -- docs/adr ADR 0102
      testCase "a number of digits that refers to doc is checked at S1: G02103 with three chapters, none with five" $ do
        let src = "[= round(1 / 3, doc.chapters.count - 5)]\n"
            chapters n = [("c" <> show i <> ".gm", "# h\n\n" <> (if i == (1 :: Int) then src else "a\n")) | i <- [1 .. n]]
        three <- withChapters "" (chapters 3) [] $ \tmp -> do
          r <- build (defaultOptions tmp) {optTargets = Just [TargetText]}
          pure [(diagCode d, diagMessage d, Just (spanFile (diagSpan d)) == sourceFileId r "c1.gm", spanStart (diagSpan d), spanEnd (diagSpan d)) | d <- brDiagnostics r, isError d]
        -- at the expression of the digits, doc.chapters.count - 5, as at S0 (the audit of 2026-10-28, F-13)
        three @?= [(DiagnosticCode "G02103", "round の桁数には 0 以上の整数を書きます（書かれた値は -2）", True, 21, 43)]
        five <- withChapters "" (chapters 5) [] $ \tmp -> do
          r <- build (defaultOptions tmp) {optTargets = Just [TargetText]}
          pure [diagCode d | d <- brDiagnostics r, isError d]
        five @?= [],
      testCase "absolute paths, URLs and paths outside the root are G02060" $ withSystemTempDirectory "golem-driver" $ \tmp -> do
        let root = tmp </> "book"
        at <- withChapter root "@figure /tmp/a.png alt=x\n\n@figure \"https://example.com/a.png\" alt=x\n\n@listing ../outside.txt\n"
        ds <- evalDiags root
        [(c, m) | (c, m, _, _) <- ds]
          @?= [ ("G02060", "絶対パスは使えません: /tmp/a.png"),
                ("G02060", "URL は使えません: https://example.com/a.png"),
                ("G02060", "プロジェクトルートの外を指しています: ../outside.txt")
              ]
        [s | (_, _, s, _) <- take 1 ds] @?= [at],
      testCase "a symbolic link out of the root is G02060" $ withSystemTempDirectory "golem-driver" $ \tmp -> do
        let root = tmp </> "book"
        _ <- withChapter root "@listing link.txt\n"
        BS.writeFile (tmp </> "outside.txt") "secret\n"
        createFileLink (tmp </> "outside.txt") (root </> "link.txt")
        ds <- evalDiags root
        [(c, m) | (c, m, _, _) <- ds] @?= [("G02060", "プロジェクトルートの外を指しています: link.txt")],
      testCase "a path both a figure and a listing refer to is read as text" $ withSystemTempDirectory "golem-driver" $ \tmp -> do
        -- a figure is PDF, PNG or JPEG by its extension (golem-pdf ADR 0008); plain text does not read images
        _ <- withChapter tmp "@listing notes.png\n\n@figure notes.png alt=x\n"
        BS.writeFile (tmp </> "notes.png") "hello listing\n"
        r <- build (defaultOptions tmp) {optTargets = Just [TargetText]}
        map diagCode (filter isError (brDiagnostics r)) @?= []
        t <- BS.readFile (tmp </> "build/text/horizontal/chapters/02.txt")
        assertBool "the listing" ("hello listing" `BS.isInfixOf` t),
      testCase "G02008 in S1 is at the inline" $ withSystemTempDirectory "golem-driver" $ \tmp -> do
        at <- withChapter tmp "[= doc.chapters]\n"
        ds <- evalDiags tmp
        ds @?= [("G02008", "連想配列 は本文に埋め込めません", at, at + 16)]
    ]

-- ------------------------------------------------------------------ golem-driver ADR 0016

-- | A copy of a font with the OS/2 fsType set.
withFsType :: Int -> BS.ByteString -> BS.ByteString
withFsType v font =
  let be16 i = fromIntegral (BS.index font i) * 256 + fromIntegral (BS.index font (i + 1)) :: Int
      be32 i = be16 i * 65536 + be16 (i + 2)
      records = [(BS.take 4 (BS.drop r font), be32 (r + 8)) | k <- [0 .. be16 4 - 1], let r = 12 + 16 * k]
   in case lookup "OS/2" records of
        Just off -> BS.take (off + 8) font <> BS.pack [fromIntegral (v `div` 256), fromIntegral (v `mod` 256)] <> BS.drop (off + 10) font
        Nothing -> font

-- | Pages with the labels and marks given, page n holding the nth list.
pagesWith :: [[T.Text]] -> [PageOut]
pagesWith ls = [PageOut n 0 False [] [] l [] [] (ColumnSet 1 0 0 0) [] 10 [] [] [] | (n, l) <- zip [1 ..] ls]

outputDiagnosticTests :: [TestTree]
outputDiagnosticTests =
  [ testCase "root ADR 0516 I1, I4: source PDF settings are checked with a separate evaluation error" $ do
      image <- tinyImage
      let frameStyle = horizontalStyle <> "\n[frames.side]\nx = \"20pt\"\ny = \"20pt\"\nwidth = \"100pt\"\nheight = \"25pt\"\nwrap = \"around\"\n"
          fitStyle = horizontalStyle <> "\n[paragraph-styles.title]\nfit-characters = 4\n"
          nextFitStyle = fitStyle <> "\n[paragraph-styles.lead]\nnext-style = \"title\"\n"
          cases =
            [ ("G07026", figStyle horizontal2, wrapped "start" "4zw"),
              ("G07032", pdfStyle, "文[sidenote: 注]。\n"),
              ("G07034", horizontalStyle, "文[sidenote: 注]。\n"),
              ("G07034", horizontalStyle, "@caption [sidenote: 注]\n```text\ncode\n```\n"),
              ("G07035", sidenoteStyle, "文[note: 本文[sidenote: 傍注]]。\n"),
              ("G07035", figStyle sidenoteStyle, "@figure images/tiny.jpg alt=図\n  説明[sidenote: 傍注]。\n"),
              ("G07137", frameStyle, "@frame side\n  一。\n"),
              ("G07147", fitStyle, "@style title\n目[fill]次\n"),
              ("G07147", nextFitStyle, "@style lead\n序文\n\n目[fill]次\n"),
              ("G07045", horizontalStyle, "[ruby かん: [kenten: 漢]]\n")
            ]
      forM_ cases $ \(code, style, src) ->
        withSystemTempDirectory "golem-pdf-static" $ \tmp -> do
          writeProject tmp miniManifest style ("[= missing]\n\n" <> src) image
          forM_ [False, True] $ \checkOnly -> do
            let opts = (defaultOptions tmp) {optCheckOnly = checkOnly, optFonts = fakeProvider}
            pdf <- build opts {optTargets = Just [TargetPdf]}
            html <- build opts {optTargets = Just [TargetHtml]}
            let codesFor want = filter (== want) . codesOf . brDiagnostics
            codesFor "G02002" pdf @?= ["G02002"]
            codesFor code pdf @?= [code]
            codesFor code html @?= [],
    testCase "root ADR 0516 I2, I3, I5: PDF output checks source and generated notes once and still writes HTML and EPUB"
      $ forM_
        [ ("文[sidenote: 注]。\n", False),
          ("@import f.emet * as f\n\n文[f.mark]。\n", True)
        ]
      $ \(source, generated) ->
        withSystemTempDirectory "golem-pdf-static-web" $ \tmp -> do
          let emet = [("f.emet", TE.encodeUtf8 "@inline\npub mark :: Inlines\nmark = [Sidenote [Paragraph Nothing [Text \"注\"]]]\n") | generated]
          writeProject tmp (miniManifest <> "\n[targets.html]\n\n[targets.epub]\n") pdfStyle source emet
          let opts = (defaultOptions tmp) {optFonts = fakeProvider}
              codes = map diagCode . filter (\d -> diagCode d == DiagnosticCode "G07032") . brDiagnostics
          checked <- build opts {optCheckOnly = True}
          codes checked @?= [DiagnosticCode "G07032" | not generated]
          built <- build opts
          map diagCode (filter isError (brDiagnostics built)) @?= [DiagnosticCode "G07032"]
          forM_ [".html", ".epub"] $ \ext ->
            assertBool (show (brWritten built)) (any (ext `isSuffixOf`) (brWritten built)),
    testCase "root ADR 0516 I3, I5: a wrapped figure has the same single PDF diagnostic in build and check" $
      withSystemTempDirectory "golem-pdf-static-figure" $ \tmp -> do
        image <- tinyImage
        writeProject tmp miniManifest (figStyle horizontal2) (wrapped "start" "4zw") image
        let opts = (defaultOptions tmp) {optFonts = fakeProvider}
            sites = map diagSpan . filter ((== DiagnosticCode "G07026") . diagCode) . brDiagnostics
        checked <- build opts {optCheckOnly = True}
        built <- build opts
        length (sites checked) @?= 1
        sites built @?= sites checked,
    testCase "root ADR 0516 I6: PDF/A without an intent is diagnosed even when evaluation fails" $
      withSystemTempDirectory "golem-pdfa-static" $ \tmp -> do
        let manifest = miniManifest <> "pdfa = \"2a\"\n"
        writeProject tmp manifest horizontalStyle "[= missing]\n" []
        forM_ [False, True] $ \checkOnly -> do
          r <- build (defaultOptions tmp) {optCheckOnly = checkOnly, optFonts = fakeProvider}
          let sites = [(spanFile sp, spanStart sp) | d <- brDiagnostics r, diagCode d == DiagnosticCode "G03113", let sp = diagSpan d]
          sites @?= [(FileId 0, BS.length (fst (BC.breakSubstring "\"2a\"" manifest)))],
    testCase "G07001 is at the top of style.toml, for the build and for golem check" $ do
      let noGrid = "[page]\nsize = \"A5\"\n" <> fakeBody
      b <- buildMarksFiles id (Just noGrid) fakeFontFiles
      map diagMessage (ofCode "G07001" b) @?= ["style.toml に [page.grid] がないため、版面を計算できません"]
      map (whereIs b) (ofCode "G07001" b) @?= [(Just "style.toml", 0)]
      bPdf b @?= Nothing
      c <- buildMarksFiles (\o -> o {optCheckOnly = True}) (Just noGrid) fakeFontFiles
      map (whereIs c) (ofCode "G07001" c) @?= [(Just "style.toml", 0)],
    testCase "without style.toml, G07001 is at the top of manifest.toml" $ do
      b <- buildMarksFiles id Nothing []
      map (whereIs b) (ofCode "G07001" b) @?= [(Just "manifest.toml", 0)],
    testCase "G07021: the labels that keep moving, at the block of the first (root ADR 0495 I3)" $ do
      calls <- newIORef (0 :: Int)
      let spanA = mkSpan (FileId 3) 10 20
          spanB = mkSpan (FileId 3) 30 40
          labelSpan l = if l == "a" then spanA else spanB
          flipping _ = do
            modifyIORef' calls (+ 1)
            n <- readIORef calls
            pure (Right ((), pagesWith (if odd n then [["a", "b"], []] else [[], ["a", "b"]])))
      r <- fixpointWith (\_ _ _ -> Nothing) emptyAssumed (const id) Map.empty labelSpan (const "") (\_ _ -> Map.empty) (\_ _ -> Map.empty) (const flipping)
      case r of
        Left [d] -> do
          diagCode d @?= DiagnosticCode "G07021"
          diagMessage d @?= "ページ番号の参照が収束しません: a, b"
          diagSpan d @?= spanA
          diagRelated d @?= [(spanB, "ページが定まりません")]
        other -> assertFailure (show (fmap fst other))
      readIORef calls >>= (@?= 5),
    testCase "G07021 is not reported when a round of the layout fails (root ADR 0495 I3)" $ do
      calls <- newIORef (0 :: Int)
      let failing _ = do
            modifyIORef' calls (+ 1)
            n <- readIORef calls
            pure $
              if n == 2
                then Left [diagnostic "G07022" Error (mkSpan (FileId 1) 0 0) "x"]
                else Right ((), pagesWith [["a"]])
      r <- fixpointWith (\_ _ _ -> Nothing) emptyAssumed (const id) Map.empty (const (mkSpan (FileId 0) 0 0)) (const "") (\_ _ -> Map.empty) (\_ _ -> Map.empty) (\_ a -> failing (a :: Assumed))
      either (map diagCode) (const []) r @?= [DiagnosticCode "G07022"],
    testCase "G07025: an indent that leaves exactly 8 characters is not G07025; one character more is" $ do
      -- 12 characters of 10pt
      let style indent = horizontalStyle <> fakeBody <> "\n[paragraph-styles.body]\nindent = \"" <> indent <> "\"\n"
      ok <- buildMarksFiles (\o -> o {optCheckOnly = True}) (Just (style "4zw")) fakeFontFiles
      map diagCode (bErrors ok) @?= []
      over <- buildMarksFiles (\o -> o {optCheckOnly = True}) (Just (style "5zw")) fakeFontFiles
      -- caption and sidenote do not take the indent of body (golem-driver ADR 0043)
      map diagMessage (bErrors over) @?= ["段落スタイルの字下げが大きすぎます。行長を段落の文字の大きさの 8 字分以上残してください: body"],
    testCase "G07025 counts the padding on both sides of a box (docs/adr/0271)" $ do
      -- 12 characters of 10pt: a padding of 2zw leaves 8, of 2.5zw 7
      let style pad = horizontalStyle <> fakeBody <> "\n[color.swatches]\npale = { cmyk = [8, 0, 0, 0] }\n\n[paragraph-styles.column]\nbackground = \"pale\"\npadding = \"" <> pad <> "\"\n"
      ok <- buildMarksFiles (\o -> o {optCheckOnly = True}) (Just (style "2zw")) fakeFontFiles
      map diagCode (bErrors ok) @?= []
      over <- buildMarksFiles (\o -> o {optCheckOnly = True}) (Just (style "2.5zw")) fakeFontFiles
      map diagMessage (bErrors over) @?= ["段落スタイルの字下げが大きすぎます。行長を段落の文字の大きさの 8 字分以上残してください: column"],
    testCase "G07121: not when 2k + 1 is the grid lines of a column; when it is one more, once at the first paragraph of the style (docs/adr/0271)" $ do
      -- a pitch of 15pt and a face of 10pt: half the leading is 2.5pt; a padding of 30pt is k = 2, of 33pt k = 3; 30 characters leave G07025 out
      let style ls pad = replaceIn "lines = 30" ("lines = " <> ls) (replaceIn "characters = 12" "characters = 30" horizontalStyle) <> fakeBody <> "\n[color.swatches]\npale = { cmyk = [8, 0, 0, 0] }\n\n[paragraph-styles.column]\nbackground = \"pale\"\npadding = \"" <> pad <> "\"\n"
          source = "前。\n\n@style column\n囲み。\n\n@style column\n二つめ。\n\n間。\n\n@style column\n三つめ。\n"
          g07121 b = [(diagMessage d, spanStart (diagSpan d)) | d <- ofCode "G07121" b]
      fits <- buildMarksFilesWith source id (Just (style "5" "30pt")) fakeFontFiles
      g07121 fits @?= []
      fits7 <- buildMarksFilesWith source id (Just (style "7" "33pt")) fakeFontFiles
      g07121 fits7 @?= []
      over <- buildMarksFilesWith source id (Just (style "6" "33pt")) fakeFontFiles
      (map diagCode (bErrors over), g07121 over) @?= ([DiagnosticCode "G07121"], [("段落スタイル column の囲みの一行と上下の padding が段に収まりません", 22)])
      bPdf over @?= Nothing,
    testCase "G07025 is about a paragraph style, at the top of style.toml, also in golem check" $ do
      let style = replaceIn "characters = 12" "characters = 10" horizontalStyle <> fakeBody <> "\n[paragraph-styles.body]\nindent = \"3zw\"\n"
      b <- buildMarksFiles id (Just style) fakeFontFiles
      assertBool "body" ("段落スタイルの字下げが大きすぎます。行長を段落の文字の大きさの 8 字分以上残してください: body" `elem` map diagMessage (ofCode "G07025" b))
      assertBool "style.toml" (all ((== (Just "style.toml", 0)) . whereIs b) (ofCode "G07025" b))
      bPdf b @?= Nothing
      c <- buildMarksFiles (\o -> o {optCheckOnly = True}) (Just style) fakeFontFiles
      nub (map diagCode (bErrors c)) @?= [DiagnosticCode "G07025"],
    testCase "G07028: beside a wrapped figure the indent leaves no line, at the paragraph" $ do
      img <- tinyImage
      let para = longPara 3
          src = wrapped "start" "12zw" <> para
      r <- layoutMini (horizontal24 <> "\n[paragraph-styles.body]\nindent = \"12zw\"\n") src img
      case r of
        Left [d] -> do
          diagCode d @?= DiagnosticCode "G07028"
          diagMessage d @?= "回り込む図版の脇で、字下げを引くと行が残りません"
          spanStart (diagSpan d) @?= BS.length (TE.encodeUtf8 (wrapped "start" "12zw"))
        other -> assertFailure (show (either (map diagCode) (const []) other)),
    testCase "root ADR 0547 I2, I3: a list item beside a wrapped figure that leaves no line is an error G07028 at the item, not G07027" $ do
      img <- tinyImage
      -- the bullet and a gap of 11zw leave 12 of 24 characters, not G07027; beside a figure of 12zw, none
      let src = wrapped "start" "12zw" <> "- " <> T.replicate 40 "あ" <> "\n"
          lists = horizontal24 <> "\n[lists]\ngap = \"11zw\"\n"
      alone <- layoutMini lists ("- " <> T.replicate 40 "あ" <> "\n") img
      either (map diagCode) (const []) alone @?= []
      r <- layoutMini lists src img
      case r of
        Left ds -> [(diagCode d, diagSeverity d, diagMessage d, spanStart (diagSpan d)) | d <- ds] @?= [(DiagnosticCode "G07028", Error, "回り込む図版の脇で、字下げを引くと行が残りません", BS.length (TE.encodeUtf8 (wrapped "start" "12zw")))]
        Right _ -> assertFailure "the list item unexpectedly fitted",
    testCase "G07032: every sidenote in vertical writing, captions and notes included" $ do
      a <- layoutMini pdfStyle "本文[sidenote: 注]。\n" []
      either (map diagMessage) (const []) a @?= ["縦組みの版面では傍注を使えません。脚注に替えてください"]
      b <- layoutMini pdfStyle "本文[note: 注の[sidenote: 傍注]本文]。\n" []
      either (map diagCode) (const []) b @?= [DiagnosticCode "G07032"]
      img <- tinyImage
      c <- layoutMini (figStyle pdfStyle) "@figure images/tiny.jpg alt=\"t\"\n  キャプション[sidenote: 傍注]。\n" img
      either (map diagCode) (const []) c @?= [DiagnosticCode "G07032"],
    testCase "G08007: a role without files names the role; golem check reports it without loading fonts" $ do
      calls <- newIORef (0 :: Int)
      let style = horizontalStyle <> "\n[fonts.mincho]\nfeatures = [\"palt\"]\n"
      b <- buildMarksFiles (\o -> o {optFonts = countingFonts calls}) (Just style) []
      map diagMessage (bErrors b) @?= ["[fonts.mincho] にフォントのファイルがありません"]
      map diagCode (bErrors b) @?= [DiagnosticCode "G08007"]
      map (whereIs b) (bErrors b) @?= [(Just "style.toml", 0)]
      c <- buildMarksFiles (\o -> o {optFonts = countingFonts calls, optCheckOnly = True}) (Just horizontalStyle) []
      map diagCode (bErrors c) @?= [DiagnosticCode "G08007"]
      readIORef calls >>= (@?= 0),
    testCase "G08003: a file that is no font, at the top of style.toml; each broken file once" $ do
      let broken = [("fonts/x.otf", "not a font"), ("fonts/y.otf", "not a font either")]
      b <- buildMarksFiles (\o -> o {optFonts = golemFontProvider}) (Just (horizontalStyle <> "\n[fonts.body]\nja = \"fonts/x.otf\"\n")) broken
      map diagMessage (bErrors b) @?= ["フォントを読み込めません: fonts/x.otf"]
      map (whereIs b) (bErrors b) @?= [(Just "style.toml", 0)]
      let two = horizontalStyle <> "\n[fonts.body]\nja = \"fonts/x.otf\"\n\n[fonts.gothic]\nja = \"fonts/y.otf\"\nlatin = \"fonts/x.otf\"\n\n[character-styles.g]\nfont = \"gothic\"\n"
      c <- buildMarksFiles (\o -> o {optFonts = golemFontProvider}) (Just two) broken
      map diagMessage (bErrors c) @?= ["フォントを読み込めません: fonts/x.otf", "フォントを読み込めません: fonts/y.otf"],
    testCase "G08004: fsType written as 0x and four hexadecimal digits" $ do
      noto <- notoBytes
      b <- buildMarksFiles (\o -> o {optFonts = golemFontProvider}) (Just (horizontalStyle <> "\n[fonts.body]\nja = \"fonts/r.otf\"\n")) [("fonts/r.otf", withFsType 0x0002 noto)]
      map diagCode (bErrors b) @?= [DiagnosticCode "G08004"]
      map diagMessage (bErrors b) @?= ["ライセンスが埋め込みを禁じているフォントです（fsType 0x0002）: fonts/r.otf"],
    testCase "root ADR 0745 I5, A1, A3: CFF2 converts to CFF for PDF, and failed conversion reports G08019" $ do
      cff2 <- BS.readFile "../golem-font/test/fonts/SourceSerif4Variable-Roman.otf"
      let style = horizontalStyle <> "\n[fonts.body]\nlatin = \"fonts/v.otf\"\n"
          files = [("fonts/v.otf", cff2)]
          expected = ["CFF2 のフォントを CFF へ変換できなかったため PDF に埋め込めません: fonts/v.otf"]
      b <- buildMarksFiles (\o -> o {optFonts = golemFontProvider}) (Just style) files
      map diagCode (bErrors b) @?= []
      case bPdf b of
        Nothing -> assertFailure "expected PDF bytes"
        Just pdf -> do
          assertBool "embedded as CIDFontType0C" ("/Subtype /CIDFontType0C" `BS.isInfixOf` pdf)
          assertBool "not embedded as CIDFontType2" (not ("/Subtype /CIDFontType2" `BS.isInfixOf` pdf))
      c <- buildMarksFiles (\o -> o {optFonts = golemFontProvider, optCheckOnly = True}) (Just style) files
      map diagCode (bErrors c) @?= []
      h <- buildMarksFiles (\o -> o {optFonts = golemFontProvider, optTargets = Just [TargetHtml]}) (Just style) files
      map diagCode (bErrors h) @?= []
      -- the pages and the style sheet, without the font: HTML names generic families by default (docs/adr/0423)
      length (bWritten h) @?= 3
      -- Direct failure check: raw CFF2 input (has CFF2/fvar, no CFF ) fails with G08019.
      case downgradedCffProgram (FileId 0) "fonts/v.otf" (IntSet.fromList [0]) cff2 of
        Left ds -> do
          map diagCode ds @?= [DiagnosticCode "G08019"]
          map diagMessage ds @?= expected
        Right _ -> assertFailure "expected G08019 for unconverted CFF2"
      withSystemTempDirectory "golem-cff2" $ \tmp -> do
        BS.writeFile (tmp </> "manifest.toml") miniManifest
        BS.writeFile (tmp </> "style.toml") style
        BS.writeFile (tmp </> "a.gm") "Text.\n"
        createDirectoryIfMissing True (tmp </> "fonts")
        BS.writeFile (tmp </> "fonts/v.otf") cff2
        p <- preflight (defaultPreflightOptions tmp)
        assertBool (show (map diagCode (filter isError (prDiagnostics p)))) (DiagnosticCode "G08019" `notElem` map diagCode (prDiagnostics p))
        assertBool "PDF written" (isJust (prPdf p))
  ]
