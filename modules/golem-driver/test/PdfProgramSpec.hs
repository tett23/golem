{- | The typed PDF drawing operators a public block function of Emet
returns as @Pdf.Program@ (root ADR 0580): their order in the content
stream, the graphics state they leave, the resources of each figure, the
returns that place no figure, and the outputs other than PDF.
-}
module PdfProgramSpec (pdfProgramTests) where

import Control.Monad (forM_)
import Data.ByteString qualified as BS
import Data.ByteString.Char8 qualified as BS8
import Data.Char (isSpace)
import Data.List (isSubsequenceOf, isSuffixOf)
import Data.Map.Strict qualified as Map
import Data.Text (Text)
import Data.Text qualified as T
import Data.Text.Encoding qualified as TE
import Golem.Doc.IR (Block (..), BlockBody (..), Document (..), Figure (..))
import Golem.Driver
import Golem.Eval.File.Context (EvalResult (..))
import Golem.Project (Project (..), ProjectFailure (..), SourceFile (..))
import Golem.Syntax
import Golem.TestSupport.Manifest (TestManifest (..), manifestToml, testManifest)
import Support
import System.Exit (ExitCode (..))
import System.FilePath ((</>))
import System.IO.Temp (withSystemTempDirectory)
import System.Process (readProcessWithExitCode)
import Test.Tasty
import Test.Tasty.HUnit

-- | The swatches and the gradient dawn of the projects of these tests.
paint :: BS.ByteString
paint =
  "\n[color.swatches.paper]\ncmyk = [0, 0, 0, 0]\n[color.swatches.ink]\ncmyk = [0, 0, 0, 100]\n[color.swatches.cyan]\ncmyk = [100, 0, 0, 0]\n"
    <> "[gradients.dawn]\nkind = \"linear\"\nfrom = [\"0pt\", \"0pt\"]\nto = [\"30pt\", \"30pt\"]\nstops = [{ at = 0, color = \"paper\" }, { at = 1, color = \"ink\" }]\n"

{- | A project of these chapters, each a file and its text, with f.emet,
the fake fonts and 'paint', for PDF, HTML and EPUB.
-}
withProgram :: [(FilePath, Text)] -> Text -> (FilePath -> IO a) -> IO a
withProgram chapters emet k = withSystemTempDirectory "golem-pdf-program" $ \tmp -> do
  BS.writeFile (tmp </> "manifest.toml") (TE.encodeUtf8 (manifestToml testManifest {tmChapters = map (T.pack . fst) chapters, tmTargets = ["pdf", "html", "epub"]}))
  BS.writeFile (tmp </> "style.toml") (withBodyFont horizontalStyle <> paint)
  forM_ chapters $ \(path, text) -> BS.writeFile (tmp </> path) (TE.encodeUtf8 text)
  writeFiles tmp (("f.emet", TE.encodeUtf8 emet) : fakeFontFiles)
  k tmp

-- | One chapter, a.gm, that calls fig of f.emet.
withFig :: Text -> (FilePath -> IO a) -> IO a
withFig = withProgram [("a.gm", "@import f.emet * as f\n\n@f.fig\n")]

-- | A .emet whose fig returns a program of this size, alt and operators.
programEmet :: Text -> Text -> Text
programEmet size ops = T.unlines ["import Golem.Pdf", "pub block fig :: Pdf.Program", "fig = Pdf.Program " <> size <> " \"Program alt\" [" <> ops <> "]"]

point :: Int -> Int -> Text
point x y = "(Pdf.Point " <> num x <> " " <> num y <> ")"

num :: Int -> Text
num n = if n < 0 then "(0 - " <> T.pack (show (negate n)) <> ")" else T.pack (show n)

-- | A clipped shading, then a line after the group.
clippedShading :: Text
clippedShading =
  T.intercalate
    ", "
    [ "Pdf.Group Nothing [Pdf.Rectangle " <> point 0 0 <> " 30 30, Pdf.ClipPath Pdf.NonZero, Pdf.Shade (Pdf.Gradient (:dawn))]",
      "Pdf.StrokeColor (:ink)",
      "Pdf.LineWidth 2",
      "Pdf.MoveTo " <> point 0 0,
      "Pdf.LineTo " <> point 60 40,
      "Pdf.StrokePath"
    ]

-- | The streams of a PDF that draw a drawing ('Golem.Pdf.Drawing.drawingContent').
drawingStreams :: BS.ByteString -> IO [BS.ByteString]
drawingStreams pdf = filter ("/GolemSRGB cs /GolemSRGB CS" `BS.isInfixOf`) <$> inflateAll pdf

-- | The PDF of a build of a target and its diagnostics.
pdfOf :: Target -> FilePath -> IO (Maybe BS.ByteString, [Diagnostic])
pdfOf target tmp = do
  r <- build (defaultOptions tmp) {optFonts = fakeProvider, optTargets = Just [target]}
  pdf <- case filter (".pdf" `isSuffixOf`) (brWritten r) of
    [p] -> Just <$> BS.readFile p
    _ -> pure Nothing
  pure (pdf, brDiagnostics r)

-- | The PDF of a target without errors.
cleanPdf :: Target -> FilePath -> IO BS.ByteString
cleanPdf target tmp = do
  (pdf, ds) <- pdfOf target tmp
  filter isError ds @?= []
  maybe (assertFailure "no PDF") pure pdf

-- | The one stream that draws the figure.
figureStream :: BS.ByteString -> IO BS.ByteString
figureStream pdf =
  drawingStreams pdf >>= \case
    [s] -> pure s
    ss -> assertFailure ("drawing streams: " <> show ss)

streamLines :: BS.ByteString -> [BS.ByteString]
streamLines = filter (not . BS.null) . map (BS8.dropWhileEnd isSpace) . BS8.lines

-- | The depth of q and Q after each line; never below zero.
depths :: [BS.ByteString] -> [Int]
depths = scanl (\d l -> d + BS.length (BS8.filter (== 'q') (opsOf l)) - BS.length (BS8.filter (== 'Q') (opsOf l))) 0
  where
    opsOf l = BS8.unwords [w | w <- BS8.words l, w `elem` ["q", "Q"]]

evaluated :: FilePath -> IO Evaluated
evaluated tmp = evaluateProject Dev tmp >>= either (\f -> assertFailure (show (pfDiagnostics f)) >> fail "unreachable") pure

-- | The codes of the evaluation, without the notice of no style.toml.
codesIn :: Evaluated -> [Text]
codesIn e = [c | d <- evDiagnostics e, let DiagnosticCode c = diagCode d, c /= "G03023"]

-- | The figures of a file of the project.
figuresOf :: Evaluated -> FilePath -> [Figure]
figuresOf e path = [f | (fid, sf) <- Map.toList (projectSources (evProject e)), sfPath sf == path, Just r <- [Map.lookup fid (evResults e)], Block _ _ _ (FigureBlock f) <- docBlocks (erDocument r)]

-- | A P6 PPM: its width, height and the bytes of its pixels.
readPpm :: BS.ByteString -> Maybe (Int, Int, BS.ByteString)
readPpm b = do
  rest0 <- BS.stripPrefix "P6" b
  (w, rest1) <- BS8.readInt (BS8.dropWhile isSpace rest0)
  (h, rest2) <- BS8.readInt (BS8.dropWhile isSpace rest1)
  (_, rest3) <- BS8.readInt (BS8.dropWhile isSpace rest2)
  Just (w, h, BS.drop 1 rest3)

pdfProgramTests :: TestTree
pdfProgramTests =
  testGroup
    "typed PDF drawing operators returned from Emet (root ADR 0580)"
    [ testCase "root ADR 0580 A1: the path, clip, shading and line appear in the content stream in the order of the list" $
        withFig (programEmet "60 40" clippedShading) $ \tmp ->
          forM_ [(TargetPdf, "/DeviceCMYK CS"), (TargetPdfScreen, "/GolemSRGB CS")] $ \(target, space) -> do
            stream <- cleanPdf target tmp >>= figureStream
            let colorLines = map (\l -> if " SC" `BS.isSuffixOf` l then "SC" else l) (streamLines stream)
                expected = ["q", "q", "0 0 30 30 re", "W n", "/Sh1 sh", "Q", space, "SC", "2 w", "0 0 m", "60 40 l", "S", "Q"]
            assertBool (show (streamLines stream)) (expected `isSubsequenceOf` colorLines),
      testCase "root ADR 0580 I1: a transform and a clip nested in groups do not reach the shape after them" $ do
        let ops =
              T.intercalate
                ", "
                [ "Pdf.Group (Just (Pdf.Matrix 1 0 0 1 10 10)) [Pdf.Group Nothing [Pdf.Rectangle " <> point 0 0 <> " 10 10, Pdf.ClipPath Pdf.EvenOdd, Pdf.FillColor (:cyan), Pdf.Rectangle " <> point (-10) (-10) <> " 60 40, Pdf.FillPath Pdf.NonZero]]",
                  "Pdf.FillColor (:cyan)",
                  "Pdf.Rectangle " <> point 40 20 <> " 15 15",
                  "Pdf.FillPath Pdf.NonZero"
                ]
        withFig (programEmet "60 40" ops) $ \tmp -> do
          pdf <- cleanPdf TargetPdf tmp
          stream <- figureStream pdf
          let ds = depths (streamLines stream)
          assertBool ("balanced q and Q: " <> show ds) (all (>= 0) ds && last ds == 0)
          assertBool "the clip is W* n inside the inner group" ("W* n" `BS.isInfixOf` stream)
          tool <- pdftoppmTool
          forM_ tool $ \pdftoppm -> do
            BS.writeFile (tmp </> "out.pdf") pdf
            (code, out, err) <- readProcessWithExitCode pdftoppm ["-r", "72", "-f", "1", "-l", "1", "-singlefile", tmp </> "out.pdf", tmp </> "page"] ""
            assertEqual (out <> err) ExitSuccess code
            (w, _, px) <- maybe (assertFailure "not a PPM") pure . readPpm =<< BS.readFile (tmp </> "page.ppm")
            let at i k = fromIntegral (BS.index px (3 * i + k)) :: Int
                cyan = [(i `mod` w, i `div` w) | i <- [0 .. BS.length px `div` 3 - 1], at i 0 < 100, at i 2 > 150]
                xs = map fst cyan
                ys = map snd cyan
            assertBool "cyan pixels" (not (null cyan))
            -- the clipped square at (10, 10) of 10 by 10 and the later square at (40, 20) of 15 by 15
            assertBool ("width " <> show (maximum xs - minimum xs + 1)) (abs (maximum xs - minimum xs + 1 - 45) <= 1)
            assertBool ("height " <> show (maximum ys - minimum ys + 1)) (abs (maximum ys - minimum ys + 1 - 25) <= 1),
      testCase "root ADR 0580 I2: the same gradient name from two figures uses the resource of each figure" $ do
        let local = "@style-def gradient dawn kind=linear from=\"0pt,0pt\" to=\"30pt,0pt\" stops=\"0:paper, 1:cyan\"\n"
            ops = "Pdf.Rectangle " <> point 0 0 <> " 30 30, Pdf.ClipPath Pdf.NonZero, Pdf.Shade (Pdf.Gradient (:dawn))"
        withProgram [("a.gm", local <> "@import f.emet * as f\n\n@f.fig\n"), ("b.gm", "@import f.emet * as f\n\n@f.fig\n")] (programEmet "40 40" ops) $ \tmp -> do
          pdf <- cleanPdf TargetPdf tmp
          streams <- drawingStreams pdf
          length streams @?= 2
          forM_ streams $ \s -> assertBool (show s) ("/Sh1 sh" `BS.isInfixOf` s)
          forM_ ["/C1 [1 0 0 0]", "/C1 [0 0 0 1]"] $ \needle -> assertBool (show needle) (needle `BS.isInfixOf` pdf),
      testCase "root ADR 0580 I3: an invalid return is E06104 at the call and places no figure"
        $ forM_
          [ ("a gradient no style declares", "60 40", "Pdf.Rectangle " <> point 0 0 <> " 10 10, Pdf.ClipPath Pdf.NonZero, Pdf.Shade (Pdf.Gradient (:nowhere))"),
            ("a swatch no style declares", "60 40", "Pdf.FillColor (:nowhere)"),
            ("a line without a move", "60 40", "Pdf.LineTo " <> point 1 1 <> ", Pdf.StrokePath"),
            ("a paint without a path", "60 40", "Pdf.FillPath Pdf.NonZero"),
            ("a clip without a path", "60 40", "Pdf.ClipPath Pdf.EvenOdd"),
            ("a path left open at the end", "60 40", "Pdf.MoveTo " <> point 0 0 <> ", Pdf.LineTo " <> point 1 1),
            ("a path left open at the end of a group", "60 40", "Pdf.Group Nothing [Pdf.MoveTo " <> point 0 0 <> "], Pdf.StrokePath"),
            ("a state operator inside a path", "60 40", "Pdf.MoveTo " <> point 0 0 <> ", Pdf.LineWidth 1, Pdf.LineTo " <> point 1 1 <> ", Pdf.StrokePath"),
            ("a shading inside a path", "60 40", "Pdf.MoveTo " <> point 0 0 <> ", Pdf.Shade (Pdf.Gradient (:dawn)), Pdf.EndPath"),
            ("a line width of zero", "60 40", "Pdf.LineWidth 0"),
            ("a miter limit below one", "60 40", "Pdf.MiterLimit 0"),
            ("a dash of zeros", "60 40", "Pdf.Dash [0, 0] 0"),
            ("a negative dash", "60 40", "Pdf.Dash [2, 0 - 1] 0"),
            ("a negative dash phase", "60 40", "Pdf.Dash [2] (0 - 1)"),
            ("a singular matrix", "60 40", "Pdf.Group (Just (Pdf.Matrix 1 2 2 4 0 0)) []"),
            ("a coordinate out of range", "60 40", "Pdf.MoveTo " <> point 0 0 <> ", Pdf.LineTo (Pdf.Point 1000000000000000 0), Pdf.StrokePath"),
            ("a height of zero", "60 0", "")
          ]
        $ \(what, size, ops) ->
          withFig (programEmet size ops) $ \tmp -> do
            e <- evaluated tmp
            assertEqual what ["E06104"] (codesIn e)
            assertEqual what [23] (map (spanStart . diagSpan) (filter isError (evDiagnostics e)))
            assertEqual what [] (figuresOf e "a.gm"),
      testCase "root ADR 0580 I3: a program with an unknown gradient writes no PDF" $
        withFig (programEmet "60 40" "Pdf.Rectangle (Pdf.Point 0 0) 10 10, Pdf.ClipPath Pdf.NonZero, Pdf.Shade (Pdf.Gradient (:nowhere))") $ \tmp -> do
          (pdf, ds) <- pdfOf TargetPdf tmp
          [c | d <- ds, isError d, DiagnosticCode c <- [diagCode d]] @?= ["E06104"]
          maybe (pure []) drawingStreams pdf >>= (@?= []),
      testCase "root ADR 0580 I4: the same program and settings give the same PDF bytes, twice" $
        withFig (programEmet "60 40" clippedShading) $ \tmp -> do
          first' <- cleanPdf TargetPdf tmp
          second' <- cleanPdf TargetPdf tmp
          assertBool "the same bytes" (first' == second'),
      testCase "root ADR 0580 A2: the PDF/X-4 print PDF passes golem preflight and the screen PDF builds, with the alt text and the later line" $ do
        profile <- BS.readFile "../../scripts/ci/testdata/conformance/golem-test-cmyk.icc"
        withFig (programEmet "60 40" clippedShading) $ \tmp -> do
          BS.writeFile (tmp </> "press.icc") profile
          style <- BS.readFile (tmp </> "style.toml")
          BS.writeFile (tmp </> "style.toml") (replaceIn "size = \"A5\"" "size = \"A5\"\nbleed = \"3mm\"" style <> "\n[color]\nintent = \"press.icc\"\n")
          p <- preflight (defaultPreflightOptions tmp) {poFonts = fakeProvider}
          filter isError (prDiagnostics p) @?= []
          printPdf <- maybe (assertFailure "no print PDF") pure (prPdf p)
          screenPdf <- cleanPdf TargetPdfScreen tmp
          assertBool "/GTS_PDFX" ("/GTS_PDFX" `BS.isInfixOf` printPdf)
          printLines <- streamLines <$> figureStream printPdf
          screenLines <- streamLines <$> figureStream screenPdf
          assertBool "print strokes in DeviceCMYK" ("/DeviceCMYK CS" `elem` printLines)
          assertBool "the screen strokes in GolemSRGB" ("/GolemSRGB CS" `elem` screenLines && "/DeviceCMYK CS" `notElem` screenLines)
          forM_ [printPdf, screenPdf] $ \pdf -> do
            assertBool "the alt text" ("/Alt (Program alt)" `BS.isInfixOf` pdf)
            stream <- figureStream pdf
            assertBool "the line after the clipped group" ("60 40 l" `BS.isInfixOf` snd (BS.breakSubstring "/Sh1 sh" stream)),
      testCase "root ADR 0580: HTML and EPUB report a program as G08118 and the text output has its alt text" $
        withFig (programEmet "60 40" clippedShading) $ \tmp -> do
          r <- build (defaultOptions tmp) {optFonts = fakeProvider, optTargets = Just [TargetHtml, TargetEpub, TargetText]}
          [c | d <- brDiagnostics r, isError d, DiagnosticCode c <- [diagCode d]] @?= ["G08118"]
          texts <- traverse BS.readFile (filter (".txt" `isSuffixOf`) (brWritten r))
          assertBool "plain text includes the alt text" (any ("Program alt" `BS.isInfixOf`) texts),
      testCase "root ADR 0580: an empty program places its figure and draws none of its operators" $
        withFig (programEmet "60 40" "") $ \tmp -> do
          e <- evaluated tmp
          length (figuresOf e "a.gm") @?= 1
          stream <- cleanPdf TargetPdf tmp >>= figureStream
          streamLines stream @?= ["1 0 0 -1 0 40 cm", "/GolemSRGB cs /GolemSRGB CS"],
      testCase "root ADR 0580: golem svg of a project reports a program figure as G08122" $
        withProgram [("a.gm", "@import f.emet * as f\n\n# 章\n\n@label art\n@figure\n:::\n@f.fig\n\n:::\n")] (programEmet "60 40" clippedShading) $ \tmp -> do
          r <- projectFigureSvg (tmp </> "manifest.toml") "art"
          case r of
            Left f -> [c | d <- pfDiagnostics f, DiagnosticCode c <- [diagCode d]] @?= ["G08122"]
            Right svg -> assertFailure (T.unpack svg),
      testCase "root ADR 0580: golem svg of a .emet entry and of a .gm reports a program as G08122" $
        -- without --style there are no swatches or gradients, so the program names none
        withFig (programEmet "60 40" ("Pdf.MoveTo " <> point 0 0 <> ", Pdf.LineTo " <> point 60 40 <> ", Pdf.StrokePath")) $ \tmp -> do
          fromEntry <- standaloneSvg (tmp </> "f.emet") Nothing Nothing (Just "fig") Nothing
          fromManuscript <- standaloneSvg (tmp </> "a.gm") (Just "60pt") (Just "40pt") Nothing Nothing
          forM_ [fromEntry, fromManuscript] $ \case
            Left f -> [c | d <- pfDiagnostics f, DiagnosticCode c <- [diagCode d]] @?= ["G08122"]
            Right svg -> assertFailure (T.unpack svg)
    ]
