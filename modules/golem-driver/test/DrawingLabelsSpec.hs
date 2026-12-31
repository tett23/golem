{- | The labels of the drawings of Emet in books (root ADR 0808): the text
and the inks of the PDF, golem svg, the diagnostics of the build and those
of golem preflight.
-}
module DrawingLabelsSpec (drawingLabelsTests) where

import Control.Monad (forM_)
import Data.ByteString qualified as BS
import Data.ByteString.Char8 qualified as BS8
import Data.List (isSuffixOf, nub)
import Data.Map.Strict qualified as Map
import Data.Maybe (isJust)
import Data.Text (Text)
import Data.Text qualified as T
import Data.Text.Encoding qualified as TE
import Data.Text.IO qualified as TIO
import Golem.Doc.Drawing qualified as Drawing
import Golem.Driver
import Golem.Eval.File.Context (EvalResult (..))
import Golem.Evaluate (evaluateProjectWithCache)
import Golem.Font (GlyphOutline (..), NonOutlineGlyph (..), OutlineSegment (..))
import Golem.Project (ProjectFailure (..))
import Golem.Project.Files (diskFiles)
import Golem.Syntax
import Golem.TestSupport.Manifest (TestManifest (..), manifestToml, testManifest)
import Golem.Typeset (Shaped (..))
import MathPdfSpec (withCustomMathBook)
import Support
import System.Directory (copyFile, doesDirectoryExist, listDirectory)
import System.Exit (ExitCode (..))
import System.FilePath ((</>))
import System.IO.Temp (withSystemTempDirectory)
import System.Process (readProcessWithExitCode)
import Test.Tasty
import Test.Tasty.HUnit

drawingLabelsTests :: TestTree
drawingLabelsTests =
  testGroup
    "the labels of the drawings of Emet (root ADR 0808)"
    [ testCase "root ADR 0808 I2, I4: the type is of the page between two forms, on the plate of its swatch" $
        withDrawing [square "mag", label "leaf" "AnchorStart" 5 20 ["LabelText \"ab\""], square "kover"] $ \tmp -> do
          (written, ds) <- pdfOf tmp
          ds @?= []
          contents <- inflateAll (foldMap snd written)
          -- the page draws a form, the type in the plate of leaf, and the other form
          let page = [c | c <- contents, "/Fm" `BS.isInfixOf` c || " Do" `BS.isInfixOf` c, "BT" `BS.isInfixOf` c]
          length page @?= 1
          forM_ page $ \c -> do
            let (before, rest) = BS.breakSubstring " Do" c
                (between, rest') = BS.breakSubstring " Do" (BS.drop 3 rest)
            assertBool (BS8.unpack c) (" Do" `BS.isPrefixOf` rest')
            assertBool (BS8.unpack between) ("BT" `BS.isInfixOf` between && "scn" `BS.isInfixOf` between)
            assertBool (BS8.unpack between) (not (" k\n" `BS.isInfixOf` between))
            assertBool "the first form is before the type" (not (BS.null before)),
      testCase "root ADR 0808 I4: the glyphs and the rule of a fraction are on the plate of the swatch alone" $
        withRealDrawing [] [label "leaf" "AnchorStart" 5 20 ["LabelMath \"\\\\frac{1}{2}\""]] $ \tmp -> do
          (written, ds) <- pdfOfWith realProvider tmp
          [d | d <- ds, diagSeverity d == Error] @?= []
          contents <- inflateAll (foldMap snd written)
          let page = [c | c <- contents, "<< /ActualText" `BS.isInfixOf` c, " re" `BS.isInfixOf` c]
          length page @?= 1
          forM_ page $ \c -> do
            let label' = fst (BS.breakSubstring "EMC\nEMC" (snd (BS.breakSubstring "<< /ActualText" c)))
                paints = [l | l <- BS8.lines (fst (BS.breakSubstring "<< /ActualText" c)), any (`BS.isSuffixOf` l) [" scn", " k", " g"]]
            assertBool (BS8.unpack c) (" scn" `BS.isSuffixOf` last paints)
            [l | l <- BS8.lines label', any (`BS.isSuffixOf` l) [" scn", " k", " g", " rg"]] @?= [],
      testCase "root ADR 0828 I2, I3: pdftotext reads each drawing label once in item order" $
        withRealDrawing [] [label "ink" "AnchorStart" 5 30 ["LabelText \"Alpha\""], label "ink" "AnchorStart" 50 30 ["LabelText \"Beta \"", "LabelMath \"q_0\""]] $ \tmp -> do
          (written, ds) <- pdfOfWith realProvider tmp
          [d | d <- ds, diagSeverity d == Error] @?= []
          tool <- pdftotextTool
          forM_ tool $ \pdftotext -> forM_ written $ \(path, _) -> do
            (exit, out, err) <- readProcessWithExitCode pdftotext ["-enc", "UTF-8", path, tmp </> "out.txt"] ""
            assertEqual (out <> err) ExitSuccess exit
            text <- TE.decodeUtf8 <$> BS.readFile (tmp </> "out.txt")
            let (_, fromAlpha) = T.breakOn "Alpha" text
                (_, fromBeta) = T.breakOn "Beta" fromAlpha
            -- the italic q of the formula, as in the ActualText of a formula in the text
            assertBool (T.unpack text) ("\x1D45E_{0}" `T.isInfixOf` fromBeta)
            T.count "Alpha" text @?= 1
            T.count "Beta" text @?= 1
            T.count "\x1D45E_{0}" text @?= 1,
      testCase "root ADR 0808 I6: a character of a label without a glyph is G08100 once, as in the text" $ do
        inLabel <- withDrawing [label "ink" "AnchorStart" 5 20 ["LabelText \"a\x13000\""]] (fmap snd . pdfOf)
        inText <- withBook "\x13000\n" "" (fmap snd . pdfOf)
        map shownGlyph inLabel @?= map shownGlyph inText
        map code inLabel @?= ["G08100"],
      testCase "root ADR 0808 I6: a character of a formula of a label without a glyph is G08100 once" $
        withRealDrawing [] [label "ink" "AnchorStart" 5 20 ["LabelMath \"x + \x13000\""]] $ \tmp -> do
          (_, ds) <- pdfOfWith realProvider tmp
          map code ds @?= ["G08100"],
      testCase "root ADR 0808 I7: a value a label cannot have is E06104 at the call, and no PDF"
        $ forM_
          [ "Label (LabelStyle { font = Just (:nosuch), size = 10, fill = :ink, anchor = AnchorStart }) 5 20 [LabelText \"a\"]",
            label "nosuch" "AnchorStart" 5 20 ["LabelText \"a\""],
            "Label (LabelStyle { font = Nothing, size = 0, fill = :ink, anchor = AnchorStart }) 5 20 [LabelText \"a\"]",
            label "ink" "AnchorStart" 5 20 ["LabelText \"a\\nb\""]
          ]
        $ \item -> withDrawing [item] $ \tmp -> do
          (written, ds) <- pdfOf tmp
          (item, map code ds, map atCall ds, length written) @?= (item, ["E06104"], [True], 0),
      testCase "root ADR 0808 I7: a formula with an error has the code of [math: …] with its source, and no PDF" $
        withRealDrawing [] [label "ink" "AnchorStart" 5 20 ["LabelMath \"\\\\nosuch x\""]] $ \tmp -> do
          (written, ds) <- pdfOfWith realProvider tmp
          [code d | d <- ds, diagSeverity d == Error] @?= ["G02802"]
          assertBool (show ds) (any (("「\\nosuch x」" `T.isInfixOf`) . diagMessage) ds)
          length written @?= 0,
      testCase "root ADR 0808 I7: a glyph of colour is G08127, and no PDF and no SVG" $
        withDrawing [label "ink" "AnchorStart" 5 20 ["LabelText \"a😀\""]] $ \tmp -> do
          (written, ds) <- pdfOf tmp
          (map code ds, length written) @?= (["G08127"], 0)
          svg <- svgsOf tmp
          either (map code . pfDiagnostics) (const []) svg @?= ["G08127"],
      testCase "root ADR 0808 I7: golem svg of a project has the type as paths, and a character without a glyph is G08122" $ do
        withDrawing [square "mag", label "leaf" "AnchorMiddle" 30 20 ["LabelText \"ab\""]] $ \tmp -> do
          svg <- svgsOf tmp
          case svg of
            Right [(_, text)] -> do
              T.count "<path" text @?= 3
              T.count "<text" text @?= 0
            other -> assertFailure (show (either (map diagMessage . pfDiagnostics) (map (T.pack . fst)) other))
        withDrawing [label "ink" "AnchorStart" 5 20 ["LabelText \"\x13000\""]] $ \tmp -> do
          svg <- svgsOf tmp
          either (map code . pfDiagnostics) (const []) svg @?= ["G08122"],
      testCase "root ADR 0808 I7: golem svg of a file with a label is G08122, which has no fonts" $
        withDrawing [label "ink" "AnchorStart" 5 20 ["LabelText \"a\""]] $ \tmp -> do
          one <- standaloneSvg (tmp </> "f.emet") Nothing Nothing (Just "fig") (Just (tmp </> "style.toml"))
          either (map code . pfDiagnostics) (const []) one @?= ["G08122"],
      testCase "root ADR 0808: a formula without [fonts.math] is G08800 for the PDF and golem svg" $
        withDrawing [label "ink" "AnchorStart" 5 20 ["LabelMath \"x\""]] $ \tmp -> do
          (written, ds) <- pdfOf tmp
          (map code ds, length written) @?= (["G08800"], 0)
          svg <- svgsOf tmp
          either (map code . pfDiagnostics) (const []) svg @?= ["G08800"],
      testCase "root ADR 0808 I8: a label out of the drawing is one G08159 each, and is drawn whole" $ do
        withDrawing [label "ink" "AnchorEnd" 90 20 ["LabelText \"ab\""]] $ \tmp -> pdfOf tmp >>= (@?= []) . snd
        withDrawing [label "ink" "AnchorEnd" 93.2 20 ["LabelText \"ab\""], label "ink" "AnchorStart" 5 45 ["LabelText \"cd\""]] $ \tmp -> do
          (written, ds) <- pdfOf tmp
          length written @?= 1
          [(code d, diagSeverity d, diagMessage d) | d <- ds]
            @?= [ ("G08159", Warning, "図版のラベルが図版の外に出ています: 「ab」（右に 3.2pt）"),
                  ("G08159", Warning, "図版のラベルが図版の外に出ています: 「cd」（下に 6.2pt）")
                ],
      testCase "root ADR 0808 I9: G09004 is of the size on the paper, once for each drawing" $ do
        let sized size = "Label (LabelStyle { font = Nothing, size = " <> size <> ", fill = :rich, anchor = AnchorStart }) 5 20 [LabelText \"ab\"]"
        smallType "" [sized "5"] >>= (@?= [])
        smallType "" [sized "4.99", sized "4"] >>= \found -> (length found, all ("図版の字" `T.isInfixOf`) found) @?= (1, True)
        smallType "" ["group (Matrix 0.5 0 0 0.5 0 0) [" <> sized "9" <> "]"] >>= (@?= 1) . length
        -- a drawing set at half its size
        smallType "@nonumber\n@figure width=45pt\n:::\n" [sized "9"] >>= (@?= 1) . length,
      testCase "root ADR 0808: the ink of a label counts in golem preflight, and G09002 is of its missing glyphs" $ do
        ds <- withDrawing [label "rich" "AnchorStart" 5 20 ["LabelText \"a\x13000\""]] codesOfPreflight
        nub (filter (`elem` ["G09002", "G09015"]) ds) @?= ["G09002", "G09015"]
        none <- withDrawing [label "rich" "AnchorStart" 5 20 ["LabelText \"\""]] codesOfPreflight
        filter (`elem` ["G09002", "G09015"]) none @?= [],
      testCase "root ADR 0808 A1: the state diagrams of samples/regex-engine have no diagnostic, and all their labels" $ do
        let book = "../../samples/regex-engine/"
        chapters <- mapM (\name -> TIO.readFile (book <> "chapters/" <> name)) ["03-automata.gm", "05-thompson.gm", "06-dfa.gm"]
        let calls = concatMap (filter ("@dg.states " `T.isPrefixOf`) . T.lines) chapters
        length calls @?= 5
        withCustomMathBook (T.lines (TE.decodeUtf8 swatches) <> ["paper = { cmyk = [0, 0, 0, 0] }"]) [("ch01.gm", T.intercalate "\n\n" ("@import f.emet * as dg" : calls) <> "\n")] $ \tmp -> do
          copyFile (book <> "functions/diagram.emet") (tmp </> "f.emet")
          (written, ds) <- pdfOfWith realProvider tmp
          -- the page of the test is narrower than the book's, so each drawing is made smaller
          [(code d, diagMessage d) | d <- ds, code d /= "G07039"] @?= []
          length written @?= 1
          drawings <- evaluateProjectWithCache Nothing (diskFiles tmp) Map.empty Dev tmp >>= either (assertFailure . show . pfDiagnostics) (pure . concatMap (Map.elems . erDrawings) . Map.elems . evResults)
          -- two for the name of each state, one for each transition
          sum (map (length . Drawing.drawingLabels) drawings) @?= 2 * (4 + 4 + 2 + 7 + 6) + (8 + 4 + 4 + 7 + 11),
      testCase "root ADR 0808: the labels are the same from the kept result of the evaluation" $
        withRealDrawing [] ["group (Rotate 30 45 20) [" <> label "ink" "AnchorMiddle" 45 20 ["LabelText \"a\"", "LabelMath \"\\\\frac{q_0}{2}\""] <> "]", label "leaf" "AnchorEnd" 80 30 ["LabelText \"b\""]] $ \tmp -> do
          let once = evaluateProjectWithCache (Just (tmp </> "eval")) (diskFiles tmp) Map.empty Dev tmp >>= either (assertFailure . show . pfDiagnostics) (pure . map erDrawings . Map.elems . evResults)
          first' <- once
          kept <- listDirectory (tmp </> "eval")
          length kept @?= 1
          again <- once
          map (concatMap Drawing.drawingLabels . Map.elems) first' @?= map (concatMap Drawing.drawingLabels . Map.elems) again
          sum (map (length . concatMap Drawing.drawingLabels . Map.elems) first') @?= 2
          again @?= first',
      testCase "root ADR 0808 I5: a drawing on @hide does not keep the type of its labels" $
        withRealDrawing [] [label "ink" "AnchorStart" 5 30 ["LabelText \"SECRET\""]] $ \tmp -> do
          source <- TIO.readFile (tmp </> "ch01.gm")
          TIO.writeFile (tmp </> "ch01.gm") (source <> "\n@hide page=1 x=0mm y=0mm width=148mm height=210mm\n")
          (written, ds) <- pdfOfWith realProvider tmp
          [d | d <- ds, diagSeverity d == Error] @?= []
          tool <- pdftotextTool
          forM_ tool $ \pdftotext -> forM_ written $ \(path, _) -> do
            _ <- readProcessWithExitCode pdftotext ["-enc", "UTF-8", path, tmp </> "out.txt"] ""
            text <- TE.decodeUtf8 <$> BS.readFile (tmp </> "out.txt")
            assertBool (T.unpack text) (not ("SECRET" `T.isInfixOf` text))
    ]

-- | The fake fonts with an outline for each glyph, without a glyph for U+13000, and with one of colour for U+1F600.
provider :: FontProvider
provider = FontProvider (\_ _ _ _ -> pure (Right fonts))
  where
    fonts =
      fakeFonts
        { lfShape = \s t -> [if shText g == "\x13000" then g {shGlyph = 0} else g | g <- lfShape fakeFonts s t],
          lfGlyphOutline = \_ g ->
            if g == fromEnum '😀' `mod` 65536
              then OutlineUnconvertible ColorGlyph
              else OutlinePath [OutlineMove (0, 0), OutlineLine (1 / 2, 0), OutlineLine (1 / 2, 1 / 2), OutlineClose]
        }

imports, call :: Text
imports = "@import f.emet * as f\n\n"
call = "@f.fig\n"

drawingFile :: [Text] -> Text
drawingFile items =
  T.unlines
    [ "import golem::layout::*",
      "import golem::types::*",
      "@block\npub fig :: Drawing",
      "fig = drawing 90 40 \"fig\" [" <> T.intercalate ", " items <> "]"
    ]

square :: Text -> Text
square fill = "path (Just (solidFill :" <> fill <> ")) Nothing [moveTo 0 0, lineTo 30 0, lineTo 0 30, closePath]"

label :: Text -> Text -> Double -> Double -> [Text] -> Text
label fill anchor x y parts =
  "Label (LabelStyle { font = Nothing, size = 10, fill = :" <> fill <> ", anchor = " <> anchor <> " }) " <> number x <> " " <> number y <> " [" <> T.intercalate ", " parts <> "]"
  where
    number = T.pack . show

swatches :: BS.ByteString
swatches =
  "\n[[plate]]\nname = \"Leaf\"\nrole = \"spot\"\ncmyk = [39321, 0, 58982, 0]\n[color.swatches]\nink = { cmyk = [0, 0, 0, 100] }\nmag = { cmyk = [0, 50, 0, 0] }\nleaf = { plates = { Leaf = 65535 } }\nkover = { cmyk = [0, 0, 0, 100], overprint-fill = true, overprint-mode = 1 }\nrich = { cmyk = [100, 100, 100, 100] }\n"

-- | A chapter and its f.emet with the fake fonts and 'swatches'.
withBook :: Text -> Text -> (FilePath -> IO a) -> IO a
withBook source emet k = withSystemTempDirectory "golem-labels" $ \tmp -> do
  BS.writeFile (tmp </> "manifest.toml") (TE.encodeUtf8 (manifestToml testManifest {tmTargets = ["pdf"]}))
  BS.writeFile (tmp </> "style.toml") (withBodyFont horizontalStyle <> swatches)
  TIO.writeFile (tmp </> "a.gm") source
  writeFiles tmp ([("f.emet", TE.encodeUtf8 emet) | not (T.null emet)] <> fakeFontFiles)
  k tmp

withDrawing :: [Text] -> (FilePath -> IO a) -> IO a
withDrawing items = withBook (imports <> call) (drawingFile items)

-- | The same with the fonts of samples/math.
withRealDrawing :: [Text] -> [Text] -> (FilePath -> IO a) -> IO a
withRealDrawing style items k =
  withCustomMathBook (style <> T.lines (TE.decodeUtf8 swatches)) [("ch01.gm", imports <> call)] $ \tmp ->
    TIO.writeFile (tmp </> "f.emet") (drawingFile items) >> k tmp

pdfOf :: FilePath -> IO ([(FilePath, BS.ByteString)], [Diagnostic])
pdfOf = pdfOfWith provider

-- | The SVGs of the project with its drawing in a figure, which golem svg writes.
svgsOf :: FilePath -> IO (Either ProjectFailure [(FilePath, Text)])
svgsOf tmp = do
  TIO.writeFile (tmp </> "a.gm") (imports <> "@nonumber\n@figure\n:::\n" <> call <> "\n:::\n")
  projectFigureSvgsWith provider (tmp </> "manifest.toml")

{- | The PDFs that a build wrote, and its diagnostics. The style has a plate
that few of the drawings paint, so G08162 (root ADR 0837) is left out.
-}
pdfOfWith :: FontProvider -> FilePath -> IO ([(FilePath, BS.ByteString)], [Diagnostic])
pdfOfWith fonts tmp = do
  r <- build (defaultOptions tmp) {optFonts = fonts, optTargets = Just [TargetPdf]}
  let pdfs = filter (".pdf" `isSuffixOf`) (brWritten r)
  bytes <- mapM BS.readFile pdfs
  built <- doesDirectoryExist (tmp </> "build" </> "pdf")
  files <- if built then filter (".pdf" `isSuffixOf`) <$> listDirectory (tmp </> "build" </> "pdf") else pure []
  length files @?= length pdfs
  pure (zip pdfs bytes, filter ((/= DiagnosticCode "G08162") . diagCode) (brDiagnostics r))

codesOfPreflight :: FilePath -> IO [Text]
codesOfPreflight tmp = do
  p <- preflight (defaultPreflightOptions tmp) {poFonts = provider}
  assertBool (show (prDiagnostics p)) (isJust (prView p))
  pure (map code (prDiagnostics p))

-- | The messages of G09004 of a chapter of the drawing, in a figure that opens with the text.
smallType :: Text -> [Text] -> IO [Text]
smallType open items = withBook (imports <> open <> call <> (if T.null open then "" else "\n:::\n")) (drawingFile items) $ \tmp -> do
  p <- preflight (defaultPreflightOptions tmp) {poFonts = provider}
  assertBool (show (prDiagnostics p)) (isJust (prView p))
  pure [diagMessage d | d <- prDiagnostics p, code d == "G09004"]

code :: Diagnostic -> Text
code d = let DiagnosticCode c = diagCode d in c

-- | A diagnostic of a glyph without its place.
shownGlyph :: Diagnostic -> (Text, Severity, Text)
shownGlyph d = (code d, diagSeverity d, diagMessage d)

-- | Whether a diagnostic is at the call of the drawing.
atCall :: Diagnostic -> Bool
atCall d = spanStart (diagSpan d) == T.length imports
