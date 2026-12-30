{- | The figures block commands of .emet return with an SVG in a data:
source, and the benchmark of the drawing of paths that uses them (root
ADR 0439).
-}
module PathDrawingSpec (pathDrawingTests) where

import Codec.Archive.Zip (findEntryByPath, fromEntry, toArchive)
import Control.Monad (forM_)
import Data.ByteString qualified as BS
import Data.ByteString.Char8 qualified as BS8
import Data.ByteString.Lazy qualified as BL
import Data.List (isSuffixOf, nub, sort)
import Data.List.NonEmpty qualified as NE
import Data.Map.Strict qualified as Map
import Data.Maybe (isJust)
import Data.Text (Text)
import Data.Text qualified as T
import Data.Text.Encoding qualified as TE
import Data.Text.IO qualified as TIO
import Golem.Assemble (Book (..))
import Golem.Doc.IR (Block (..), BlockBody (..), Document (..), Figure (..), FigureSource (..), InlineF (Fill), pluginImagePrefix)
import Golem.Driver
import Golem.Eval.File.Context (EvalResult (..))
import Golem.Pdf (Paint (..), PaintSource (..), PaintSpace (..))
import Golem.Pdf.Rect (Rect (..))
import Golem.Preflight.View (ImageView (..), PageView (..), View (..))
import Golem.Project (Project (..), ProjectFailure (..), SourceFile (..))
import Golem.Syntax
import Golem.Syntax.Sha256 (sha256)
import Golem.TestSupport.Manifest (TestManifest (..), manifestToml, testManifest)
import Support
import System.Directory (listDirectory)
import System.FilePath ((</>))
import System.IO.Temp (withSystemTempDirectory)
import Test.Tasty
import Test.Tasty.HUnit
import Text.Printf (printf)

{- | A one-chapter project, a.gm, for PDF, HTML and EPUB with the fake
fonts, with more files and lines added to the manifest.
-}
withArt :: Text -> [(FilePath, BS.ByteString)] -> Text -> (FilePath -> IO a) -> IO a
withArt source files extra k = withSystemTempDirectory "golem-art" $ \tmp -> do
  BS.writeFile (tmp </> "manifest.toml") (TE.encodeUtf8 (manifestToml testManifest {tmTargets = ["pdf", "html", "epub"]} <> extra))
  BS.writeFile (tmp </> "style.toml") (withBodyFont horizontalStyle)
  TIO.writeFile (tmp </> "a.gm") source
  writeFiles tmp (files <> fakeFontFiles)
  k tmp

-- | A .emet whose block command fig returns a figure of the source.
figureEmet :: Text -> Text -> BS.ByteString
figureEmet name src = TE.encodeUtf8 ("import golem_host\n@block\npub " <> name <> " :: Blocks\n" <> name <> " = [" <> figureOf src <> "]\n")

{- | The plates and the swatches of root ADR 0792 A1, and a gradient. The
table of the swatches comes last, for a test to add its own.
-}
plateStyle :: BS.ByteString
plateStyle =
  TE.encodeUtf8 . T.unlines $
    [ "",
      "[[plate]]\nname = \"Leaf\"\nrole = \"spot\"\ncmyk = [39321, 0, 58982, 0]",
      "[[plate]]\nname = \"Moss \28145\"\nrole = \"spot\"\ncmyk = [55705, 19660, 62258, 26214]",
      "[gradients.fade]\nkind = \"linear\"\nfrom = [\"0pt\", \"0pt\"]\nto = [\"30pt\", \"0pt\"]\nstops = [{ at = 0, color = \"leaf\" }, { at = 1, color = \"mag\" }]",
      "[color.swatches]",
      "mag = { cmyk = [0, 50, 0, 0] }",
      "leaf = { plates = { Leaf = 65535 } }",
      "moss = { plates = { \"Moss \28145\" = 32768 } }",
      "mix = { plates = { \"Moss \28145\" = 65535, Leaf = 32768 } }",
      "over = { plates = { Leaf = 65535 }, overprint-fill = true }",
      "kover = { cmyk = [0, 0, 0, 100], overprint-fill = true, overprint-mode = 1 }"
    ]

-- | The parts of bytes between each occurrence of a separator.
splitOn :: BS.ByteString -> BS.ByteString -> [BS.ByteString]
splitOn sep bytes = case BS.breakSubstring sep bytes of
  (part, rest)
    | BS.null rest -> [part]
    | otherwise -> part : splitOn sep (BS.drop (BS.length sep) rest)

-- | A figure of Emet of the source, without a number.
figureOf :: Text -> Text
figureOf src = "FigureBlock (Figure (FigureFile " <> emetString src <> ") Nothing \"x\" Nothing Nothing [] Nothing False True)"

emetString :: Text -> Text
emetString s = "\"" <> T.replace "\"" "\\\"" s <> "\""

-- | Where HTML and EPUB put the image of these bytes, as for a plugin (docs/adr/0123).
imagePath :: BS.ByteString -> FilePath
imagePath bytes = "images/golem-plugin/" <> hexOf bytes <> ".svg"

hexOf :: BS.ByteString -> String
hexOf = concatMap (printf "%02x") . BS.unpack . sha256

triangle :: Text
triangle = "<svg xmlns=\"http://www.w3.org/2000/svg\" viewBox=\"0 0 100 100\" width=\"100\" height=\"100\"><path d=\"M 10 10 L 90 10 L 50 90 Z\" fill=\"#336699\" stroke=\"#000000\"/></svg>"

gradientSvg :: Text
gradientSvg =
  "<svg xmlns='http://www.w3.org/2000/svg' viewBox='0 0 100 100' width='100' height='100'>"
    <> "<defs><linearGradient id='wash' gradientUnits='userSpaceOnUse' x1='0' y1='0' x2='100' y2='0'>"
    <> "<stop offset='0%' stop-color='#000000'/><stop offset='50%' stop-color='#808080'/><stop offset='100%' stop-color='#ffffff'/>"
    <> "</linearGradient></defs><path d='M 10 10 L 90 10 L 90 90 L 10 90 Z M 30 30 L 70 30 L 70 70 L 30 70 Z' fill-rule='evenodd' fill='url(#wash)' stroke='#000000'/>"
    <> "<path d='M 0 92 L 100 92 L 100 100 Z' fill='#ffffff'/></svg>"

emptySvg :: Text
emptySvg = "<svg xmlns=\"http://www.w3.org/2000/svg\" viewBox=\"0 0 100 100\" width=\"100\" height=\"100\"></svg>"

-- | An SVG with an element out of golem-pdf ADR 0009.
outOfRange :: Text
outOfRange = "<svg xmlns=\"http://www.w3.org/2000/svg\" viewBox=\"0 0 100 100\" width=\"100\" height=\"100\"><foreignObject width=\"10\" height=\"10\"></foreignObject></svg>"

-- | The streams of a PDF that draw an SVG ('Golem.Pdf.Drawing.drawingContent').
drawingStreams :: BS.ByteString -> IO [BS.ByteString]
drawingStreams pdf = filter ("/GolemSRGB cs /GolemSRGB CS" `BS.isInfixOf`) <$> inflateAll pdf

{- | The swatches of root ADR 0794 after those of 'plateStyle': rich and
alike are of one colour, and the inline code is in rich.
-}
inkStyle :: BS.ByteString
inkStyle =
  plateStyle
    <> "rich = { cmyk = [100, 100, 100, 100] }\n"
    <> "alike = { cmyk = [100, 100, 100, 100] }\n"
    <> "most = { cmyk = [100, 100, 100, 50] }\n"
    <> "heavy = { cmyk = [100, 100, 100, 51] }\n"
    <> "dense = { plates = { Dense = 65535 } }\n"
    <> "[[plate]]\nname = \"Dense\"\nrole = \"spot\"\ncmyk = [65535, 65535, 65535, 65535]\n"
    <> "[gradients.deep]\nkind = \"linear\"\nfrom = [\"0pt\", \"0pt\"]\nto = [\"30pt\", \"0pt\"]\nstops = [{ at = 0, color = \"mag\" }, { at = 1, color = \"heavy\" }]\n"
    <> "[character-styles.code]\ncolor = \"rich\"\n"

-- | The G09008, G09015 and G09018 of golem preflight, by their codes and messages with FIG for the path of a figure.
reportedCodes :: PreflightResult -> [(Text, Text)]
reportedCodes p = [(c, foldr (`T.replace` "FIG") (diagMessage d) paths) | d <- prDiagnostics p, let DiagnosticCode c = diagCode d, c `elem` ["G09008", "G09015", "G09018"]]
  where
    paths = [ivPath iv | Just v <- [prView p], page <- vwPages v, iv <- pvImages page]

-- | 'reportedCodes' of a chapter with the file f.emet and the swatches of 'inkStyle', under the built-in print.
preflightOf :: Text -> Text -> IO [(Text, Text)]
preflightOf source emet = withArt source [("f.emet", TE.encodeUtf8 emet)] "" $ \tmp -> do
  BS.appendFile (tmp </> "style.toml") inkStyle
  p <- preflight (defaultPreflightOptions tmp) {poFonts = fakeProvider}
  assertBool (show (prDiagnostics p)) (isJust (prView p))
  pure (reportedCodes p)

-- | The PDF of a build of the project and its diagnostics.
pdfBuild :: FilePath -> IO (Maybe BS.ByteString, [Diagnostic])
pdfBuild tmp = do
  r <- build (defaultOptions tmp) {optFonts = fakeProvider, optTargets = Just [TargetPdf]}
  pdf <- case filter (".pdf" `isSuffixOf`) (brWritten r) of
    [p] -> Just <$> BS.readFile p
    _ -> pure Nothing
  pure (pdf, brDiagnostics r)

-- | The PDF and diagnostics of an SVG returned by a block command, and of it as a file of @figure.
bothWays :: Text -> IO ((Maybe BS.ByteString, [Diagnostic]), (Maybe BS.ByteString, [Diagnostic]))
bothWays svg = do
  fromData <- withArt "@import f.emet * as f\n\n@f.fig\n" [("f.emet", figureEmet "fig" ("data:image/svg+xml," <> svg))] "" pdfBuild
  fromFile <- withArt "@nonumber\n@figure ./images/a.svg alt=x\n" [("images/a.svg", TE.encodeUtf8 svg)] "" pdfBuild
  pure (fromData, fromFile)

evaluated :: FilePath -> IO Evaluated
evaluated tmp = evaluateProject Dev tmp >>= either (\f -> assertFailure (show (pfDiagnostics f)) >> fail "unreachable") pure

-- | The codes of the evaluation, without the notice of no style.toml.
codesIn :: Evaluated -> [Text]
codesIn e = [c | d <- evDiagnostics e, let DiagnosticCode c = diagCode d, c /= "G03023"]

-- | The figures of a file of the project.
figuresOf :: Evaluated -> FilePath -> [Figure]
figuresOf e path = [f | (fid, sf) <- Map.toList (projectSources (evProject e)), sfPath sf == path, Just r <- [Map.lookup fid (evResults e)], Block _ _ _ (FigureBlock f) <- docBlocks (erDocument r)]

{- | The .emet of Pdf.Program block commands of these operator lists, p1, p2
and on, and the calls of them all.
-}
programsEmet :: [[Text]] -> (Text, Text)
programsEmet programs =
  ( "@import f.emet * as f\n\n" <> T.concat ["@f." <> name <> "\n\n" | (name, _) <- named],
    T.unlines ("import golem::pdf::*" : ["@block\npub " <> name <> " :: Program\n" <> name <> " = Program 50 50 \"" <> name <> "\" [" <> T.intercalate ", " ops <> "]" | (name, ops) <- named])
  )
  where
    named = [("p" <> T.pack (show i), ops) | (i, ops) <- zip [1 :: Int ..] programs]

-- | A project of 'programsEmet' with the swatch mag and the gradient wash.
withPrograms :: [[Text]] -> (FilePath -> IO a) -> IO a
withPrograms programs k = withArt source [("f.emet", TE.encodeUtf8 emet)] "" $ \tmp -> do
  BS.appendFile (tmp </> "style.toml") "\n[gradients.wash]\nkind = \"linear\"\nfrom = [\"0pt\", \"0pt\"]\nto = [\"30pt\", \"0pt\"]\nstops = [{ at = 0, color = \"mag\" }, { at = 1, color = \"mag\" }]\n[color.swatches]\nmag = { cmyk = [0, 50, 0, 0] }\n"
  k tmp
  where
    (source, emet) = programsEmet programs

-- | Operator lists with one E06104 each, of this reason and at the call, and no figure (root ADR 0813).
rejectsPrograms :: [([Text], Text)] -> Assertion
rejectsPrograms cases = forM_ cases $ \(ops, reason) -> withPrograms [ops] $ \tmp -> do
  e <- evaluated tmp
  let label = show ops
  assertEqual label [("E06104", reason, 23)] [(c, diagMessage d, spanStart (diagSpan d)) | d <- filter isError (evDiagnostics e), let DiagnosticCode c = diagCode d]
  assertEqual label [] (figuresOf e "a.gm")

-- | Operator lists that the PDF for print draws as these operators (root ADR 0813).
drawsPrograms :: [([Text], BS.ByteString)] -> Assertion
drawsPrograms cases = withPrograms (map fst cases) $ \tmp -> do
  (mbPdf, diags) <- pdfBuild tmp
  [diagMessage d | d <- diags, isError d] @?= []
  contents <- maybe (assertFailure "no pdf") drawingStreams mbPdf
  contents @?= ["1 0 0 -1 0 50 cm\n/GolemSRGB cs /GolemSRGB CS\n" <> ops | (_, ops) <- cases]

-- | The reasons of root ADR 0813.
singularMatrix, insidePath :: Text
singularMatrix = "PDF の cm の行列は逆行列を持つものにします"
insidePath = "をパスの途中に置けません"

-- | The benchmark book of scripts/bench/path-drawing with fake fonts, this seed and this many shapes a page.
withBench :: Int -> Int -> (FilePath -> IO a) -> IO a
withBench seed count k = withSystemTempDirectory "golem-bench" $ \tmp -> do
  let bench = "../../scripts/bench/path-drawing"
  forM_ ["book.gm", "art.emet"] $ \f -> BS.readFile (bench </> f) >>= BS.writeFile (tmp </> f)
  manifest <- TIO.readFile (bench </> "manifest.toml")
  TIO.writeFile (tmp </> "manifest.toml") (T.replace "seed = 1\n" ("seed = " <> T.pack (show seed) <> "\n") (T.replace "shapes = 1000\n" ("shapes = " <> T.pack (show count) <> "\n") manifest))
  BS.writeFile (tmp </> "style.toml") (withBodyFont horizontalStyle)
  writeFiles tmp fakeFontFiles
  k tmp

pathDrawingTests :: TestTree
pathDrawingTests =
  testGroup
    "the figures of block commands of .emet and the benchmark of path drawing (root ADR 0439)"
    [ testCase "root ADR 0579 I5, A1: a layout drawing gives two PDF shading types and provides text alt" $ do
        let source =
              "@style-def gradient dusk kind=radial center=\"20pt,20pt\" radius=15pt stops=\"0:paper, 1:ink\"\n"
                <> "@import f.emet * as f\n\n@f.fig\n"
            emet =
              TE.encodeUtf8 $
                T.unlines
                  [ "import golem::layout::*",
                    "import golem::types::*",
                    "@block\npub fig :: Drawing",
                    "fig = drawing 50 50 \"Alt from Emet\" [pane, dome]",
                    "pane :: DrawingItem",
                    "pane = path (Just (gradientFill :dawn)) (Just (stroke :ink 1)) [moveTo 0 0, lineTo 30 0, lineTo 0 30, closePath]",
                    "dome :: DrawingItem",
                    "dome = group (rotate 15 20 20) [path (Just (gradientFill :dusk)) Nothing [moveTo 10 10, curveTo 40 10 40 40 10 40, closePath]]"
                  ]
        withArt source [("f.emet", emet)] "" $ \tmp -> do
          BS.appendFile (tmp </> "style.toml") "\n[color.swatches.paper]\ncmyk = [0, 0, 0, 0]\n[color.swatches.ink]\ncmyk = [0, 0, 0, 100]\n[gradients.dawn]\nkind = \"linear\"\nfrom = [\"0pt\", \"0pt\"]\nto = [\"30pt\", \"30pt\"]\nstops = [{ at = 0, color = \"paper\" }, { at = 1, color = \"ink\" }]\n"
          let options = (defaultOptions tmp) {optFonts = fakeProvider}
              checkPdf target = do
                built <- build options {optTargets = Just [target]}
                filter isError (brDiagnostics built) @?= []
                case filter (".pdf" `isSuffixOf`) (brWritten built) of
                  [p] -> do
                    pdf <- BS.readFile p
                    forM_ ["/ShadingType 2", "/ShadingType 3", "/Alt (Alt from Emet)", "/BBox [0 0 50 50]"] $ \needle ->
                      assertBool (show needle) (needle `BS.isInfixOf` pdf)
                    ops <- inflateAll pdf
                    -- the form is 50 by 50 at its own size, so the cm does not scale it (golem-pdf ADR 0022)
                    let atSize stream = any (\line -> "q 1 0 0 1 " `BS.isPrefixOf` line && " Do Q" `BS.isSuffixOf` line) (BS8.lines stream)
                    assertBool "place the figure at its declared physical size" (any atSize ops)
                    let afterFirst = snd . BS.breakSubstring "/Sh1 sh"
                    assertBool "draw both clipped shadings in order" (any (BS.isInfixOf "/Sh2 sh" . afterFirst) ops)
                  paths -> assertFailure (show paths)
          checkPdf TargetPdf
          checkPdf TargetPdfScreen
          webAndText <- build options {optTargets = Just [TargetHtml, TargetEpub, TargetText]}
          [code | d <- brDiagnostics webAndText, isError d, DiagnosticCode code <- [diagCode d]] @?= ["G08118"]
          texts <- traverse BS.readFile (filter (".txt" `isSuffixOf`) (brWritten webAndText))
          assertBool "plain text includes the alternate description" (any ("Alt from Emet" `BS.isInfixOf`) texts),
      testCase "root ADR 0792 I1, I2, A1, root ADR 0793 I1, I2, A1: the swatches of plates and overprint of the drawings of Emet paint on their plates, and a gradient of theirs and of @path on those of its stops" $ do
        let emet = TE.encodeUtf8 . T.unlines
            names = ["leaf", "moss", "mix", "mag", "over", "mag", "kover"]
            drawingFile =
              emet
                [ "import golem::layout::*",
                  "import golem::types::*",
                  "@block\npub fig :: Drawing",
                  "fig = drawing 90 40 \"fig\" [" <> T.intercalate ", " (["sq (solidFill :" <> n <> ")" | n <- names] <> ["sq (gradientFill :fade)"]) <> "]",
                  "sq :: Fill -> DrawingItem",
                  "sq f = path (Just f) Nothing [moveTo 0 0, lineTo 30 0, lineTo 0 30, closePath]"
                ]
            programFile =
              emet
                [ "import golem::pdf::*",
                  "@block\npub prog :: Program",
                  "prog = program 90 40 \"prog\" [" <> T.intercalate ", " (concat [["fillColor \"" <> n <> "\"", "rect 0 0 30 30", "PdfFill"] | n <- names] <> ["shading \"fade\""]) <> "]"
                ]
        withArt "@import f.emet * as f\n@import g.emet * as g\n\n@f.fig\n\n@g.prog\n\n@path d=\"M 20 20 L 80 20 L 80 50 Z\" fill=\"gradient:fade\"\n" [("f.emet", drawingFile), ("g.emet", programFile)] "" $ \tmp -> do
          BS.appendFile (tmp </> "style.toml") plateStyle
          p <- preflight (defaultPreflightOptions tmp) {poFonts = fakeProvider}
          v <- maybe (assertFailure (show (prDiagnostics p))) pure (prView p)
          let formPaints = nub [paSource q | q <- vwPaints v, paSource q /= PageContent]
              expected =
                [ (PsSeparation "Leaf", ["1"]),
                  (PsSeparation "Moss \28145", ["0.50000763"]),
                  (PsDeviceN ["Leaf", "Moss \28145"], ["0.50000763", "1"]),
                  (PsDeviceCmyk, ["0", "0.5", "0", "0"]),
                  (PsSeparation "Leaf", ["1"]),
                  (PsDeviceCmyk, ["0", "0.5", "0", "0"]),
                  (PsDeviceCmyk, ["0", "0", "0", "1"]),
                  -- the space of the gradient, with the colour it starts with
                  (PsDeviceN ["Cyan", "Magenta", "Yellow", "Black", "Leaf"], ["1", "1", "1", "1", "1"])
                ]
          length formPaints @?= 2
          forM_ formPaints $ \source -> [(paSpace q, paComponents q) | q <- vwPaints v, paSource q == source] @?= expected
          -- the text of the book uses no plate, and the process colorants of the gradient are none
          vwSpotColorants v @?= ["Leaf", "Moss \28145"]
          (mbPdf, _) <- pdfBuild tmp
          pdf <- maybe (assertFailure "no pdf") pure mbPdf
          contents <- drawingStreams pdf
          [map NE.head (NE.group (filter ("/PlateOP" `BS.isPrefixOf`) (BS8.lines content))) | content <- contents]
            @?= [ ["/PlateOP000 gs", "/PlateOP010 gs", "/PlateOP011 gs", "/PlateOP000 gs"],
                  ["/PlateOP000 gs", "/PlateOP010 gs", "/PlateOP000 gs", "/PlateOP011 gs", "/PlateOP000 gs"]
                ]
          -- on the page and in each of the two forms; the function is linear (N 1), so halfway it is Leaf 50% and magenta 25% alone
          let parts sep = drop 1 (splitOn sep pdf)
              shadings = parts "/ColorSpace [/DeviceN [/Cyan /Magenta /Yellow /Black /Leaf] /DeviceCMYK "
          (length (parts "/ShadingType "), length shadings) @?= (3, 3)
          forM_ shadings $ \s ->
            assertBool (BS8.unpack (BS.take 400 s)) ("/C0 [0 0 0 0 1] /C1 [0 0.5 0 0 0] /Domain [0 1] /FunctionType 2 /N 1 >> /ShadingType 2 " `BS.isInfixOf` BS.take 400 s),
      testCase "root ADR 0792 I3: a swatch whose overprint keys say no draws as one without them" $ do
        let emet = "import golem::layout::*\nimport golem::types::*\n@block\npub fig :: Drawing\nfig = drawing 90 40 \"fig\" [path (Just (solidFill :a)) (Just (stroke :a 1)) [moveTo 0 0, lineTo 30 0, lineTo 0 30, closePath]]\n"
            contentsWith keys = withArt "@import f.emet * as f\n\n@f.fig\n" [("f.emet", emet)] "" $ \tmp -> do
              BS.appendFile (tmp </> "style.toml") ("\n[color.swatches.a]\ncmyk = [0, 50, 0, 0]\n" <> keys)
              pdfBuild tmp >>= maybe (assertFailure "no pdf") drawingStreams . fst
        plain <- contentsWith ""
        length plain @?= 1
        contentsWith "overprint-fill = false\noverprint-stroke = false\noverprint-mode = 1\n" >>= (@?= plain),
      testCase "root ADR 0792 I6: the PDF for the screen of a drawing in plates is that of the alternate colours" $ do
        let emet = "import golem::layout::*\nimport golem::types::*\n@block\npub fig :: Drawing\nfig = drawing 90 40 \"fig\" [path (Just (solidFill :a)) (Just (stroke :b 1)) [moveTo 0 0, lineTo 30 0, lineTo 0 30, closePath]]\n"
            contentsWith swatches = withArt "@import f.emet * as f\n\n@f.fig\n" [("f.emet", emet)] "" $ \tmp -> do
              BS.appendFile (tmp </> "style.toml") (plateStyle <> swatches)
              built <- build (defaultOptions tmp) {optFonts = fakeProvider, optTargets = Just [TargetPdfScreen]}
              case filter (".pdf" `isSuffixOf`) (brWritten built) of
                [p] -> BS.readFile p >>= drawingStreams
                _ -> assertFailure (show (brDiagnostics built))
        plates <- contentsWith "a = { plates = { Leaf = 65535 }, overprint-fill = true }\nb = { plates = { Leaf = 0 } }\n"
        length plates @?= 1
        contentsWith "a = { cmyk = [60, 0, 90, 0] }\nb = { cmyk = [0, 0, 0, 0] }\n" >>= (@?= plates),
      testCase "root ADR 0794 I1, I2, I3: golem preflight reads the swatches and the lines of the drawings of Emet" $ do
        let drawingOf items = "import golem::layout::*\nimport golem::types::*\n@block\npub fig :: Drawing\nfig = drawing 90 40 \"fig\" [" <> T.intercalate ", " items <> "]\n"
            programOf ops = "import golem::pdf::*\n@block\npub fig :: Program\nfig = program 90 40 \"fig\" [" <> T.intercalate ", " ops <> "]\n"
            sq paint line = "path (" <> paint <> ") (" <> line <> ") [moveTo 0 0, lineTo 30 0, lineTo 0 30, closePath]"
            solid name = sq ("Just (solidFill :" <> name <> ")") "Nothing"
            checked body = preflightOf (body <> "@import f.emet * as f\n\n@f.fig\n")
            tooMuch name total = ("G09015", "色の総インキ量が多すぎます: " <> name <> "（" <> total <> "%、350% 超）")
            thin = [("G09018", "線が細すぎます: 図版の線 FIG（0.05mm、0.10mm 未満、PDF の 1 ページ目）")]
        checked "" (drawingOf []) >>= (@?= [])
        checked "" (programOf []) >>= (@?= [])
        checked "" (drawingOf [solid "mag", solid "leaf", solid "most"]) >>= (@?= [])
        -- the first name of the swatches of the colour
        checked "" (drawingOf [solid "rich", solid "rich"]) >>= (@?= [tooMuch "alike" "400"])
        checked "" (programOf ["fillColor \"rich\"", "rect 0 0 30 30", "PdfFill"]) >>= (@?= [tooMuch "alike" "400"])
        checked "" (programOf ["fillColor \"rich\"", "rect 0 0 30 30", "EndPath"]) >>= (@?= [])
        -- the text has the colour already, by its other name
        checked "本文の[code: x]。\n\n" (drawingOf [solid "alike"]) >>= (@?= [tooMuch "rich" "400"])
        checked "" (drawingOf [sq "Just (gradientFill :deep)" "Nothing"]) >>= (@?= [tooMuch "heavy" "351"])
        -- the alternate of a plate is no ink (root ADR 0838)
        checked "" (drawingOf [solid "dense"]) >>= (@?= [])
        checked "" (drawingOf [sq "Nothing" "Just (stroke :mag 0.1417)"]) >>= (@?= thin)
        checked "" (programOf ["strokeColor \"mag\"", "lineWidth 0.1417", "rect 0 0 30 30", "PdfStroke"]) >>= (@?= thin)
        checked "" (programOf ["FillColorSpace \"DeviceRGB\"", "rect 0 0 30 30", "PdfFill"])
          >>= (@?= [("G09008", "この設定では使えない色空間の図版です: FIG（rgb）。Golem は画像の色を変換しないので、CMYK に変換した画像に替えます")]),
      testCase "root ADR 0794 I4: a drawing split into two columns has one G09018, of its line on the paper" $
        withArt ("@import f.emet * as f\n\n" <> T.replicate 144 "あ" <> "\n\n@nonumber\n@figure split=2 width=12zw\n:::\n@f.fig\n\nキャプション。\n:::\n") [("f.emet", "import golem::layout::*\nimport golem::types::*\n@block\npub fig :: Drawing\nfig = drawing 120 360 \"fig\" [path Nothing (Just (stroke :mag 0.1417)) [moveTo 0 0, lineTo 120 360]]\n")] "" $ \tmp -> do
          BS.writeFile (tmp </> "style.toml") (withBodyFont horizontal2 <> plateStyle)
          p <- preflight (defaultPreflightOptions tmp) {poFonts = fakeProvider}
          v <- maybe (assertFailure (show (prDiagnostics p))) pure (prView p)
          case concatMap pvImages (vwPages v) of
            [a, b] -> do
              assertBool (show [(length (pvImages q), map ivRect (pvImages q)) | q <- vwPages v]) (rectX (ivRect a) /= rectX (ivRect b))
              -- each half as high as the figure whole, which is at its own size
              map (rectH . ivRect) [a, b] @?= [180 * 65536, 180 * 65536]
              map (rectH . ivPlaced) [a, b] @?= [360 * 65536, 360 * 65536]
            other -> assertFailure (show (map ivRect other))
          map snd (reportedCodes p) @?= ["線が細すぎます: 図版の線 FIG（0.05mm、0.10mm 未満、PDF の 1 ページ目）"],
      testCase "root ADR 0794 I6: the figures of SVG are rgb as before, and @hide has no G09008" $ do
        svg <- preflightOf "@import f.emet * as f\n\n@f.fig\n" (TE.decodeUtf8 (figureEmet "fig" ("data:image/svg+xml," <> triangle)))
        map fst svg @?= ["G09008"]
        hidden <- preflightOf "@hide height=18mm\n:::\n隠す文。\n:::\n" ""
        hidden @?= [],
      testCase "root ADR 0579 I5: a zero-height drawing reports E06104 at the call and places no figure" $
        withArt "@import f.emet * as f\n\n@f.fig\n" [("f.emet", "import golem::layout::*\n@block\npub fig :: Drawing\nfig = drawing 50 0 \"alt\" []\n")] "" $ \tmp -> do
          e <- evaluated tmp
          codesIn e @?= ["E06104"]
          map (spanStart . diagSpan) (filter isError (evDiagnostics e)) @?= [23]
          figuresOf e "a.gm" @?= [],
      testCase "root ADR 0580 I1, I2, A1: a Pdf.Program draws PDF operators, clips, and shadings in both PDF targets" $ do
        let source =
              "@style-def gradient dusk kind=radial center=\"20pt,20pt\" radius=15pt stops=\"0:paper, 1:ink\"\n"
                <> "@import f.emet * as f\n\n@f.prog\n"
            emet =
              TE.encodeUtf8 $
                T.unlines
                  [ "import golem::pdf::*",
                    "@block\npub prog :: Program",
                    "prog = program 50 50 \"PDF Program Alt\" ops",
                    "ops :: List Operator",
                    "ops =",
                    "  [ saveState,",
                    "    rect 5 5 40 40,",
                    "    clip,",
                    "    shading \"dusk\",",
                    "    restoreState,",
                    "    saveState,",
                    "    fillColor \"ink\",",
                    "    strokeColor \"ink\",",
                    "    lineWidth 2,",
                    "    lineCap 1,",
                    "    lineJoin 1,",
                    "    miterLimit 4,",
                    "    dash [2, 1] 0,",
                    "    moveTo 10 10,",
                    "    lineTo 40 40,",
                    "    stroke,",
                    "    restoreState",
                    "  ]"
                  ]
        withArt source [("f.emet", emet)] "" $ \tmp -> do
          BS.appendFile (tmp </> "style.toml") "\n[color.swatches.paper]\ncmyk = [0, 0, 0, 0]\n[color.swatches.ink]\ncmyk = [0, 0, 0, 100]\n"
          let options = (defaultOptions tmp) {optFonts = fakeProvider}
              checkPdf target = do
                built <- build options {optTargets = Just [target]}
                filter isError (brDiagnostics built) @?= []
                case filter (".pdf" `isSuffixOf`) (brWritten built) of
                  [p] -> do
                    pdf <- BS.readFile p
                    forM_ ["/ShadingType 3", "/Alt (PDF Program Alt)", "/BBox [0 0 50 50]"] $ \needle ->
                      assertBool (show needle) (needle `BS.isInfixOf` pdf)
                    ops <- inflateAll pdf
                    assertBool "writes W n clip" (any (BS.isInfixOf "W n") ops)
                    assertBool "writes /Sh1 sh" (any (BS.isInfixOf "/Sh1 sh") ops)
                  paths -> assertFailure (show paths)
          checkPdf TargetPdf
          checkPdf TargetPdfScreen
          webAndText <- build options {optTargets = Just [TargetHtml, TargetEpub, TargetText]}
          [code | d <- brDiagnostics webAndText, isError d, DiagnosticCode code <- [diagCode d]] @?= ["G08118"]
          texts <- traverse BS.readFile (filter (".txt" `isSuffixOf`) (brWritten webAndText))
          assertBool "plain text includes the alternate description" (any ("PDF Program Alt" `BS.isInfixOf`) texts),
      testCase "root ADR 0580 I1: an empty Pdf.Program operator list succeeds and draws nothing" $
        withArt "@import f.emet * as f\n\n@f.empty\n" [("f.emet", "import golem::pdf::*\n@block\npub empty :: Program\nempty = program 40 40 \"empty\" []\n")] "" $ \tmp -> do
          built <- build (defaultOptions tmp) {optFonts = fakeProvider, optTargets = Just [TargetPdf]}
          filter isError (brDiagnostics built) @?= [],
      testCase "root ADR 0580 I3, A2: invalid Pdf.Program operands report E06104 at the call and place no figure"
        $ forM_
          [ ("unbalanced q", "program 50 50 \"alt\" [saveState]"),
            ("line without moveto", "program 50 50 \"alt\" [lineTo 10 10, stroke]"),
            ("missing swatch", "program 50 50 \"alt\" [fillColor \"no-such\"]"),
            ("missing gradient", "program 50 50 \"alt\" [shading \"no-such\"]"),
            ("invalid line cap", "program 50 50 \"alt\" [lineCap 9]")
          ]
        $ \(label, expr) ->
          withArt "@import f.emet * as f\n\n@f.fig\n" [("f.emet", TE.encodeUtf8 ("import golem::pdf::*\n@block\npub fig :: Program\nfig = " <> expr <> "\n"))] "" $ \tmp -> do
            e <- evaluated tmp
            assertEqual label ["E06104"] (codesIn e)
            assertEqual label [23] (map (spanStart . diagSpan) (filter isError (evDiagnostics e)))
            assertEqual label [] (figuresOf e "a.gm"),
      testCase "root ADR 0803 I3: each constructor of Operator draws the same operators under golem_host and golem::pdf" $ do
        let header = "1 0 0 -1 0 50 cm\n/GolemSRGB cs /GolemSRGB CS\n"
            programs =
              [ (["PdfMoveTo 1 2", "EndPath"], "1 2 m\nn\n"),
                (["PdfMoveTo 1 2", "PdfLineTo 3 4", "PdfStroke"], "1 2 m\n3 4 l\nS\n"),
                (["PdfMoveTo 1 2", "PdfCurveTo 3 4 5 6 7 8", "PdfClosePath", "PdfFill"], "1 2 m\n3 4 5 6 7 8 c\nh\nf\n"),
                (["Rect 0 0 5 5", "PdfStroke"], "0 0 5 5 re\nS\n"),
                (["Rect 0 0 5 5", "FillEvenOdd"], "0 0 5 5 re\nf*\n"),
                (["Rect 0 0 5 5", "FillStroke"], "0 0 5 5 re\nB\n"),
                (["Rect 0 0 5 5", "FillStrokeEvenOdd"], "0 0 5 5 re\nB*\n"),
                (["SaveState", "Rect 0 0 5 5", "Clip", "RestoreState"], "q\n0 0 5 5 re\nW n\nQ\n"),
                (["Rect 0 0 5 5", "ClipEvenOdd"], "0 0 5 5 re\nW* n\n"),
                (["ConcatMatrix 1 0 0 1 2 3"], "1 0 0 1 2 3 cm\n"),
                (["LineWidth 2", "LineCap 1", "LineJoin 2", "MiterLimit 4", "Dash [2, 1] 0"], "2 w\n1 J\n2 j\n4 M\n[2 1] 0 d\n"),
                (["FillColorSpace \"DeviceGray\"", "StrokeColorSpace \"DeviceCMYK\""], "/DeviceGray cs\n/DeviceCMYK CS\n"),
                (["FillColor \"mag\"", "StrokeColor \"mag\""], "/DeviceCMYK cs 0 0.5 0 0 sc\n/DeviceCMYK CS 0 0.5 0 0 SC\n"),
                (["Shading \"wash\""], "/Sh1 sh\n"),
                ([], "")
              ]
            names = ["p" <> T.pack (show i) | i <- [1 .. length programs]]
            source = "@import f.emet * as f\n\n" <> T.concat ["@f." <> name <> "\n\n" | name <- names]
            emetOf header' = T.unlines (header' : ["@block\npub " <> name <> " :: Program\n" <> name <> " = Program 50 50 \"" <> name <> "\" [" <> T.intercalate ", " ops <> "]" | (name, (ops, _)) <- zip names programs])
        forM_ ["import golem_host", "import golem::pdf::*"] $ \line ->
          withArt source [("f.emet", TE.encodeUtf8 (emetOf line))] "" $ \tmp -> do
            BS.appendFile (tmp </> "style.toml") "\n[gradients.wash]\nkind = \"linear\"\nfrom = [\"0pt\", \"0pt\"]\nto = [\"30pt\", \"0pt\"]\nstops = [{ at = 0, color = \"mag\" }, { at = 1, color = \"cya\" }]\n[color.swatches]\nmag = { cmyk = [0, 50, 0, 0] }\ncya = { cmyk = [50, 0, 0, 0] }\n"
            (mbPdf, diags) <- pdfBuild tmp
            assertEqual (T.unpack line) [] (filter isError diags)
            pdf <- maybe (assertFailure "no pdf") pure mbPdf
            contents <- drawingStreams pdf
            assertEqual (T.unpack line) [header <> ops | (_, ops) <- programs] contents,
      testCase "root ADR 0813 I1: a ConcatMatrix without an inverse is E06104 at the call and places no figure" $
        rejectsPrograms
          [ (["ConcatMatrix 0 0 0 0 0 0"], singularMatrix),
            (["ConcatMatrix 1 2 2 4 0 0"], singularMatrix),
            (["ConcatMatrix 1 0 0 0 0 20"], singularMatrix),
            (["SaveState", "ConcatMatrix 1 2 2 4 0 0", "RestoreState"], singularMatrix)
          ],
      testCase "root ADR 0813 I2: each of the 13 operators that a path may not hold is E06104 at the call and places no figure" $
        rejectsPrograms
          [ (["Rect 0 0 5 5", op, "PdfStroke"], "PDF の " <> name <> " " <> insidePath)
          | (op, name) <-
              [ ("SaveState", "q"),
                ("RestoreState", "Q"),
                ("ConcatMatrix 1 0 0 1 2 3", "cm"),
                ("LineWidth 1", "w"),
                ("LineCap 1", "J"),
                ("LineJoin 1", "j"),
                ("MiterLimit 4", "M"),
                ("Dash [2, 1] 0", "d"),
                ("FillColorSpace \"DeviceGray\"", "cs"),
                ("StrokeColorSpace \"DeviceGray\"", "CS"),
                ("FillColor \"mag\"", "sc"),
                ("StrokeColor \"mag\"", "SC"),
                ("Shading \"wash\"", "sh")
              ]
          ],
      testCase "root ADR 0813 I2: the path of PdfMoveTo and the path that EndPath or a clip ends hold no other operator" $
        rejectsPrograms
          [ (["PdfMoveTo 0 0", "FillColor \"mag\"", "PdfLineTo 5 5", "PdfFill"], "PDF の sc " <> insidePath),
            (["Rect 0 0 5 5", "LineWidth 1", "EndPath"], "PDF の w " <> insidePath),
            (["Rect 0 0 5 5", "LineWidth 1", "Clip"], "PDF の w " <> insidePath),
            (["Rect 0 0 5 5", "LineWidth 1", "ClipEvenOdd"], "PDF の w " <> insidePath),
            (["PdfMoveTo 0 0", "PdfLineTo 5 5", "PdfClosePath", "LineWidth 1", "PdfStroke"], "PDF の w " <> insidePath)
          ],
      testCase "root ADR 0813 I3: a negative phase of Dash is raised by twice the sum of the lengths until it is not negative" $
        drawsPrograms
          [ (["Dash [6, 3] (0 - 2)"], "[6 3] 16 d\n"),
            (["Dash [6, 3] (0 - 18)"], "[6 3] 0 d\n"),
            (["Dash [6, 3] (0 - 19)"], "[6 3] 17 d\n"),
            (["Dash [6] (0 - 2)"], "[6] 10 d\n"),
            (["Dash [] (0 - 2)"], "[] 0 d\n"),
            (["Dash [6, 3] 20"], "[6 3] 20 d\n"),
            (["Dash [6, 3] (0 - 1800000000000000001)"], "[6 3] 17 d\n")
          ],
      testCase "root ADR 0813 I4: the operator lists without the two errors and a negative phase draw as before" $
        drawsPrograms
          [ ([], ""),
            (["ConcatMatrix 1 2 2 5 0 0"], "1 2 2 5 0 0 cm\n"),
            (["ConcatMatrix (0 - 1) 0 0 1 0 0"], "-1 0 0 1 0 0 cm\n"),
            (["LineWidth 1", "Rect 0 0 5 5", "PdfStroke", "LineWidth 2"], "1 w\n0 0 5 5 re\nS\n2 w\n"),
            (["SaveState", "Rect 0 0 5 5", "Clip", "Shading \"wash\"", "RestoreState"], "q\n0 0 5 5 re\nW n\n/Sh1 sh\nQ\n"),
            (["Rect 0 0 5 5", "PdfMoveTo 1 1", "PdfLineTo 2 2", "PdfFill"], "0 0 5 5 re\n1 1 m\n2 2 l\nf\n")
          ],
      testCase "root ADR 0813 I5: an operator list with many errors has one E06104, of the first error, and the path before the value" $
        rejectsPrograms
          [ (["Rect 0 0 5 5", "LineWidth (0 - 1)", "ConcatMatrix 0 0 0 0 0 0", "PdfStroke"], "PDF の w " <> insidePath),
            (["Rect 0 0 5 5", "ConcatMatrix 0 0 0 0 0 0", "PdfStroke"], "PDF の cm " <> insidePath),
            (["Rect 0 0 5 5", "FillColor \"no-such\"", "PdfStroke"], "PDF の sc " <> insidePath),
            (["ConcatMatrix 0 0 0 0 0 0", "Rect 0 0 5 5", "LineWidth 1", "PdfStroke"], singularMatrix),
            (["LineWidth (0 - 1)", "ConcatMatrix 0 0 0 0 0 0"], "PDF の線幅 w は 0 以上にします")
          ],
      testCase "root ADR 0813 A2: the seven operator lists of the ADR write no PDF and have one E06104 at the call"
        $ forM_
          [ ["ConcatMatrix 0 0 0 0 0 0", "Rect 5 5 40 30", "FillStroke"],
            ["ConcatMatrix 1 2 2 4 0 0", "Rect 5 5 40 30", "FillStroke"],
            ["Rect 5 5 40 30", "SaveState", "FillStroke", "RestoreState"],
            ["Rect 5 5 40 30", "ConcatMatrix 0.5 0 0 0.5 0 0", "FillStroke"],
            ["Rect 5 5 40 30", "LineWidth 4", "FillStroke"],
            ["Rect 5 5 40 30", "FillColor \"mag\"", "FillStroke"],
            ["Rect 5 5 40 30", "Shading \"wash\"", "FillStroke"]
          ]
        $ \ops -> withPrograms [ops] $ \tmp ->
          forM_ [TargetPdf, TargetPdfScreen] $ \target -> do
            r <- build (defaultOptions tmp) {optFonts = fakeProvider, optTargets = Just [target]}
            assertEqual (show ops) [("E06104", 23)] [(c, spanStart (diagSpan d)) | d <- filter isError (brDiagnostics r), let DiagnosticCode c = diagCode d]
            assertEqual (show ops) [] (filter (".pdf" `isSuffixOf`) (brWritten r)),
      testCase "root ADR 0813 A3: a negative phase is written as one that is not negative in both PDF targets" $
        withPrograms [["LineWidth 2", "Dash [6, 3] (0 - 2)", "Rect 5 5 40 30", "FillStroke"]] $ \tmp ->
          forM_ [TargetPdf, TargetPdfScreen] $ \target -> do
            r <- build (defaultOptions tmp) {optFonts = fakeProvider, optTargets = Just [target]}
            [diagMessage d | d <- brDiagnostics r, isError d] @?= []
            pdfs <- traverse BS.readFile (filter (".pdf" `isSuffixOf`) (brWritten r))
            contents <- concat <$> traverse inflateAll pdfs
            assertEqual (show target) 1 (length (filter ("2 w\n[6 3] 16 d\n5 5 40 30 re\nB\n" `BS.isInfixOf`) contents)),
      testCase "root ADR 0803 A2: Fill in Inlines, and MoveTo and Stroke in a drawing, load under golem_host" $ do
        let emet =
              TE.encodeUtf8 $
                T.unlines
                  [ "import golem_host",
                    "@inline\npub gap :: Inlines",
                    "gap = [Fill]",
                    "@block\npub fig :: Drawing",
                    "fig = Drawing 50 50 \"fig\" [Path Nothing (Just (Stroke :mag 1)) [MoveTo 0 0, LineTo 5 5, ClosePath]]"
                  ]
        withArt "@import f.emet * as f\n\nあ[f.gap]い\n\n@f.fig\n" [("f.emet", emet)] "" $ \tmp -> do
          BS.appendFile (tmp </> "style.toml") "\n[color.swatches]\nmag = { cmyk = [0, 50, 0, 0] }\n"
          e <- evaluated tmp
          codesIn e @?= []
          [() | r <- Map.elems (evResults e), Block _ _ _ (Paragraph _ inlines) <- docBlocks (erDocument r), Fill _ <- inlines] @?= [()]
          (mbPdf, diags) <- pdfBuild tmp
          filter isError diags @?= []
          contents <- maybe (assertFailure "no pdf") drawingStreams mbPdf
          assertBool (show contents) (any ("0 0 m\n5 5 l\nh\nS\n" `BS.isInfixOf`) contents),
      testCase "root ADR 0579 I2: an Emet path uses the call-site gradient in both PDF targets" $ do
        let source =
              "@style-def gradient dusk kind=radial center=\"20pt,20pt\" radius=15pt stops=\"0:paper, 1:ink\"\n"
                <> "@import f.emet * as f\n\n@f.draw\n"
            emet = "import golem_host\n@block\npub draw :: Blocks\ndraw = [PathBlock (PathPainted \"M 10 10 L 60 10 L 60 60 Z\" \"pt\" \"left\" Nothing (GradientFill :dusk))]\n"
        withArt source [("f.emet", emet)] "" $ \tmp -> do
          BS.appendFile (tmp </> "style.toml") "\n[color.swatches.paper]\ncmyk = [0, 0, 0, 0]\n[color.swatches.ink]\ncmyk = [0, 0, 0, 100]\n[gradients.dusk]\nkind = \"linear\"\nfrom = [\"0pt\", \"0pt\"]\nto = [\"30pt\", \"30pt\"]\nstops = [{ at = 0, color = \"paper\" }, { at = 1, color = \"ink\" }]\n"
          forM_ [TargetPdf, TargetPdfScreen] $ \target -> do
            built <- build (defaultOptions tmp) {optFonts = fakeProvider, optTargets = Just [target]}
            filter isError (brDiagnostics built) @?= []
            case filter (".pdf" `isSuffixOf`) (brWritten built) of
              [p] -> do
                pdf <- BS.readFile p
                assertBool "draw with the local radial gradient" ("/ShadingType 3" `BS.isInfixOf` pdf)
              paths -> assertFailure (show paths),
      testCase "root ADR 0576 I1, I2, A1: an Emet SVG and a manuscript path use clipped vector shading in print" $ do
        profile <- BS.readFile "../../scripts/ci/testdata/conformance/golem-test-cmyk.icc"
        let source =
              "@style-def gradient shade kind=radial center=\"45mm,35mm\" radius=25mm stops=\"0:paper,0.5:warm,1:ink\"\n"
                <> "@import f.emet * as f\n\n"
                <> "@path d=\"M 20 15 L 70 15 L 70 55 L 20 55 Z M 32 25 L 32 42 L 54 42 L 54 25 Z\" fill=\"gradient:shade\"\n\n"
                <> "@f.fig\n"
        withArt source [("f.emet", figureEmet "fig" ("data:image/svg+xml," <> gradientSvg)), ("press.icc", profile)] "" $ \tmp -> do
          BS.appendFile (tmp </> "style.toml") "\n[color]\nintent = \"press.icc\"\n[color.swatches.paper]\ncmyk = [0, 0, 0, 0]\n[color.swatches.warm]\ncmyk = [0, 65, 20, 0]\n[color.swatches.ink]\ncmyk = [80, 55, 0, 40]\n"
          (result, ds) <- pdfBuild tmp
          [d | d <- ds, isError d] @?= []
          pdf <- maybe (assertFailure "no print PDF") pure result
          forM_ ["/GTS_PDFX", "/ShadingType 2", "/ShadingType 3", "/FunctionType 3", "/Extend [true true]", "/DeviceCMYK", "/ICCBased"] $ \needle ->
            assertBool (show needle) (needle `BS.isInfixOf` pdf)
          streams <- inflateAll pdf
          assertBool "nonzero clip around the radial fill" (any ("h W n\n/Sh1 sh\nQ" `BS.isInfixOf`) streams)
          assertBool "even-odd clip around the SVG fill" (any ("h\nW* n\n/Sh1 sh\nQ" `BS.isInfixOf`) streams)
          assertBool "the stroke and following shapes paint after the clip" (any ("sh\nQ\nq\n" `BS.isInfixOf`) streams)
          (doAgain, _) <- pdfBuild tmp
          doAgain @?= Just pdf,
      testCase "root ADR 0439 I1: the same seed gives the same PDF, twice" $ do
        a <- withBench 1 4 pdfBuild
        b <- withBench 1 4 pdfBuild
        [d | d <- snd a, isError d] @?= []
        assertBool "a PDF" (isJust (fst a))
        fst a @?= fst b,
      testCase "root ADR 0439 I2: seeds 1 and 2 give different PDFs" $ do
        a <- withBench 1 4 pdfBuild
        b <- withBench 2 4 pdfBuild
        [d | d <- snd a <> snd b, isError d] @?= []
        assertBool "PDFs" (isJust (fst a) && isJust (fst b))
        assertBool "different PDFs" (fst a /= fst b),
      testCase "root ADR 0439 I1: the benchmark book has ten figures of the shapes" $
        withBench 1 4 $ \tmp -> do
          e <- evaluated tmp
          codesIn e @?= []
          let figures = figuresOf e "book.gm"
          length figures @?= 10
          assertBool "plugin images" (all (\f -> case figSource f of FigureFile s -> pluginImagePrefix `T.isPrefixOf` s; FigureTikz {} -> False) figures)
          case evBook e of
            Just b -> do
              Map.size (bookImages b) @?= 10
              map (length . occurrences "<path ") (Map.elems (bookImages b)) @?= replicate 10 4
            Nothing -> assertFailure "no book",
      testCase "root ADR 0439 I3: a triangle of a data: source draws as the same SVG as a file" $ do
        ((dataPdf, dataDiags), (filePdf, fileDiags)) <- bothWays triangle
        [d | d <- dataDiags <> fileDiags, isError d] @?= []
        a <- maybe (assertFailure "no PDF of data:") drawingStreams dataPdf
        b <- maybe (assertFailure "no PDF of the file") drawingStreams filePdf
        assertBool "a drawing" (not (null a))
        a @?= b,
      testCase "root ADR 0439 I3: an empty SVG of a data: source draws as the same SVG as a file" $ do
        ((dataPdf, _), (filePdf, _)) <- bothWays emptySvg
        a <- maybe (assertFailure "no PDF of data:") drawingStreams dataPdf
        b <- maybe (assertFailure "no PDF of the file") drawingStreams filePdf
        assertBool "a drawing" (not (null a))
        a @?= b,
      testCase "root ADR 0439 I3: an SVG out of golem-pdf ADR 0009 has the diagnostic of the file" $ do
        ((_, dataDiags), (_, fileDiags)) <- bothWays outOfRange
        let codes ds = sort [diagCode d | d <- ds, isError d]
        assertBool "an error" (not (null (codes fileDiags)))
        codes dataDiags @?= codes fileDiags,
      testCase "root ADR 0517 I2, root ADR 0568 I2: Emet figures report independent page and width errors (a page of an SVG is G02171, root ADR 0547)" $ do
        let emet = TE.encodeUtf8 ("import golem_host\n@block\npub fig :: Blocks\nfig = [FigureBlock (Figure (FigureFile " <> emetString ("data:image/svg+xml," <> triangle) <> ") Nothing \"x\" (Just WrapStart) Nothing [] (Just 1) False True)]\n")
            manuscript = "@import f.emet * as f\n\n@f.fig\n"
        withArt manuscript [("f.emet", emet)] "" $ \tmp -> do
          e <- evaluated tmp
          sort [(code, spanStart (diagSpan d)) | d <- evDiagnostics e, let DiagnosticCode code = diagCode d, code `elem` ["G02031", "G02075", "G02171"]]
            @?= [("G02031", 23), ("G02171", 23)]
          figuresOf e "a.gm" @?= [],
      testCase "root ADR 0439 I4: two figures of the same SVG point at one image" $
        withArt "@import f.emet * as f\n\n@f.fig\n\n@f.fig\n" [("f.emet", figureEmet "fig" ("data:image/svg+xml," <> triangle))] "" $ \tmp -> do
          e <- evaluated tmp
          codesIn e @?= []
          let figures = figuresOf e "a.gm"
              expected = pluginImagePrefix <> T.pack (hexOf (TE.encodeUtf8 triangle)) <> ".svg"
          map figSource figures @?= [FigureFile expected, FigureFile expected]
          fmap (Map.toList . bookImages) (evBook e) @?= Just [(expected, TE.encodeUtf8 triangle)],
      testCase "root ADR 0439 I6: HTML and EPUB have the image of a plugin's name and an <img> of it" $
        withArt "# 章\n\n@import f.emet * as f\n\n@f.fig\n" [("f.emet", figureEmet "fig" ("data:image/svg+xml," <> triangle))] "" $ \tmp -> do
          r <- build (defaultOptions tmp) {optFonts = fakeProvider}
          filter isError (brDiagnostics r) @?= []
          let svg = TE.encodeUtf8 triangle
              path = imagePath svg
          BS.readFile (tmp </> "build/html" </> path) >>= (@?= svg)
          page <- TIO.readFile (tmp </> "build/html/a.html")
          assertBool (T.unpack page) (("<img src=\"" <> T.pack path <> "\"") `T.isInfixOf` page)
          epubs <- filter (".epub" `isSuffixOf`) <$> listDirectory (tmp </> "build/epub")
          case epubs of
            [f] -> do
              a <- toArchive . BL.fromStrict <$> BS.readFile (tmp </> "build/epub" </> f)
              fmap (BL.toStrict . fromEntry) (findEntryByPath ("OEBPS/" <> path) a) @?= Just svg
              let pages = [BL.toStrict (fromEntry en) | Just en <- [findEntryByPath "OEBPS/a.xhtml" a]]
              assertBool (show pages) (any (TE.encodeUtf8 ("src=\"" <> T.pack path <> "\"") `BS.isInfixOf`) pages)
            other -> assertFailure (show other),
      testCase "root ADR 0439 I7: the figures a block command may not return are E06104"
        $ forM_
          [ ("a file of the project", figureEmet "fig" "images/a.svg"),
            ("a data: source of PNG", figureEmet "fig" "data:image/png,x"),
            ("a web image", TE.encodeUtf8 ("import golem_host\n@block\npub fig :: Blocks\nfig = [FigureBlock (Figure (FigureFile " <> emetString ("data:image/svg+xml," <> triangle) <> ") (Just \"images/a.png\") \"x\" Nothing Nothing [] Nothing False True)]\n")),
            ("a figure in a bulleted list", TE.encodeUtf8 ("import golem_host\n@block\npub fig :: Blocks\nfig = [BulletList [ListItem Nothing [" <> figureOf ("data:image/svg+xml," <> triangle) <> "]]]\n"))
          ]
        $ \(what, emet) ->
          withArt "@import f.emet * as f\n\n@f.fig\n" [("f.emet", emet), ("images/a.svg", TE.encodeUtf8 triangle), ("images/a.png", "\x89PNG\r\n\x1a\n")] "" $ \tmp -> do
            e <- evaluated tmp
            assertEqual what ["E06104"] (codesIn e)
            assertEqual what [] (figuresOf e "a.gm"),
      testCase "root ADR 0439 I7: a filter that makes a figure of a data: source is E06104"
        $ withArt
          "本文。\n"
          [("f.emet", TE.encodeUtf8 ("@filter\npub add :: Blocks -> Blocks\nadd bs = bs ++ [" <> figureOf ("data:image/svg+xml," <> triangle) <> "]\n"))]
          "\n[[filters]]\nfunction = \"f.emet\"\nfilter = \"add\"\nfiles = [\"a.gm\"]\n"
        $ \tmp -> do
          e <- evaluated tmp
          codesIn e @?= ["E06104"],
      testCase "root ADR 0439 I7: a data: source of @figure in the manuscript is a URL, G02060" $
        withArt "@figure \"data:image/svg+xml,<svg></svg>\" alt=x\n" [] "" $ \tmp -> do
          e <- evaluated tmp
          assertBool (show (codesIn e)) ("G02060" `elem` codesIn e && "G02033" `notElem` codesIn e)
          figuresOf e "a.gm" @?= []
    ]
