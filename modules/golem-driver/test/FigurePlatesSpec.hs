{- | The figures on their plates (root ADR 0837): TikZ pictures and the
figures of one colour under [figures] color, as the operators of the PDF for
print paint them, G08160 to G08162 and G09117. The numbers of the tests are
those of the invariants of the ADR.
-}
module FigurePlatesSpec (figurePlatesTests) where

import Codec.Picture qualified as Image
import Control.Monad (forM_, unless)
import Data.Bits (testBit)
import Data.ByteString qualified as BS
import Data.ByteString.Char8 qualified as BC
import Data.ByteString.Lazy qualified as BL
import Data.List (isSuffixOf, nub, sort)
import Data.Map.Strict qualified as Map
import Data.Set qualified as Set
import Data.Text qualified as T
import Data.Text.Encoding qualified as TE
import Golem.Driver
import Golem.Pdf (Paint (..), PaintSource (..), PaintSpace (..))
import Golem.Preflight.View (View (..))
import Golem.Syntax
import OutputGoldenSpec (epubDump, pdfDump)
import Support
import System.Directory (copyFile, createDirectoryIfMissing, doesDirectoryExist)
import System.FilePath ((</>))
import System.IO.Temp (withSystemTempDirectory)
import Test.Tasty
import Test.Tasty.Golden (goldenVsStringDiff)
import Test.Tasty.HUnit

-- | A project of one chapter, so that its figures take their numbers.
project :: FilePath -> BS.ByteString -> BS.ByteString -> T.Text -> [(FilePath, BS.ByteString)] -> IO ()
project tmp manifest style source = writeProject tmp manifest style ("# 章\n\n" <> source)

-- | A project with files, its diagnostics and its PDF for print, when there is one.
data Printed = Printed {pView :: Maybe View, pDiagnostics :: [Diagnostic]}

withRules :: Maybe BS.ByteString -> BS.ByteString -> T.Text -> [(FilePath, BS.ByteString)] -> IO Printed
withRules rules style source files = withSystemTempDirectory "golem-figure-plates" $ \tmp -> do
  project tmp miniManifest style source files
  forM_ rules (BS.writeFile (tmp </> "preflight.toml"))
  p <- preflight (defaultPreflightOptions tmp) {poFonts = fakeProvider}
  pure (Printed (prView p) (prDiagnostics p))

printed :: BS.ByteString -> T.Text -> [(FilePath, BS.ByteString)] -> IO Printed
printed = withRules Nothing

viewOf :: Printed -> IO View
viewOf p = maybe (assertFailure (show (pDiagnostics p))) pure (pView p)

-- | Three plates and swatches on them; [figures] color is the swatch given.
plateStyle :: Maybe BS.ByteString -> BS.ByteString
plateStyle figures =
  BS.concat
    [ horizontalStyle,
      maybe "" (\name -> "\n[figures]\ncolor = \"" <> name <> "\"\n") figures,
      "\n[color.swatches]\nred = { cmyk = [0, 100, 100, 0] }\n",
      swatch "gold" "\"P gold\" = 65535" "",
      swatch "silver" "\"P silver\" = 65535" "",
      swatch "pale" "\"P gold\" = 6555" "",
      swatch "both" "\"P gold\" = 32768, \"P silver\" = 65535" "",
      swatch "varnish" "\"P varnish\" = 65535" "overprint-fill = true\noverprint-stroke = true\n",
      plate "P gold",
      plate "P silver",
      plate "P varnish"
    ]
  where
    swatch name plates keys = "\n[color.swatches." <> name <> "]\nplates = { " <> plates <> " }\n" <> keys
    plate name = "\n[[plate]]\nname = \"" <> name <> "\"\nrole = \"spot\"\ncmyk = [0, 20000, 50000, 10000]\n"

tikz :: [T.Text] -> T.Text
tikz body = T.unlines (["@math", "```tikz alt=\"図\""] <> body <> ["```"])

-- | The paints on plates, with their operators.
platePaints :: View -> [(T.Text, PaintSpace, [T.Text])]
platePaints v = [(paOperator p, paSpace p, paComponents p) | p <- vwPaints v, onPlates (paSpace p)]
  where
    onPlates = \case
      PsSeparation _ -> True
      PsDeviceN _ -> True
      _ -> False

messagesOf :: T.Text -> [Diagnostic] -> [T.Text]
messagesOf code ds = [diagMessage d | d <- ds, diagCode d == DiagnosticCode code]

-- | A figure of the text a in the order of the files, one per block.
figuresOf :: [T.Text] -> T.Text
figuresOf files = T.concat ["@figure images/" <> file <> (if ".pdf" `T.isSuffixOf` file then " web=images/a.svg" else "") <> " alt=\"t\"\n\n" | file <- files]

svg :: BS.ByteString -> BS.ByteString
svg body = "<svg xmlns=\"http://www.w3.org/2000/svg\" width=\"100\" height=\"50\">" <> body <> "</svg>"

-- | Black, a tone of 128 of 255 and white.
graySvg, redBlueSvg :: BS.ByteString
graySvg = svg "<rect width=\"30\" height=\"50\" fill=\"#000000\"/><rect x=\"30\" width=\"30\" height=\"50\" fill=\"#808080\"/><rect x=\"60\" width=\"30\" height=\"50\" fill=\"#ffffff\"/>"
redBlueSvg = svg "<rect width=\"30\" height=\"50\" fill=\"#ff0000\"/><rect x=\"30\" width=\"30\" height=\"50\" fill=\"#0000ff\"/>"

grayPdf, redBluePdf, tilingPdf :: BS.ByteString
grayPdf = figurePdf "<< >>" "0 g 0 0 50 50 re f 0.5 g 50 0 50 50 re f 1 g 100 0 50 50 re f" []
redBluePdf = figurePdf "<< >>" "1 0 0 rg 0 0 50 50 re f 0 0 1 rg 50 0 50 50 re f" []
tilingPdf = figurePdf "<< /Pattern << /P1 5 0 R >> >>" "/Pattern cs /P1 scn 0 0 100 50 re f" [cell]
  where
    cell = "<< /Type /Pattern /PatternType 1 /PaintType 1 /TilingType 1 /BBox [0 0 5 5] /XStep 10 /YStep 10 /Resources << >> /Length 17 >>\nstream\n0 g 0 0 5 5 re f \nendstream"

-- | A PDF of one page of 200 by 100 with resources, content and more objects from 5.
figurePdf :: BS.ByteString -> BS.ByteString -> [BS.ByteString] -> BS.ByteString
figurePdf resources body extra =
  header <> BS.concat bodies <> "xref\n0 " <> size <> "\n0000000000 65535 f \n" <> BS.concat (map entry (init offsets)) <> "trailer\n<< /Size " <> size <> " /Root 1 0 R >>\nstartxref\n" <> showB (last offsets) <> "\n%%EOF\n"
  where
    objects =
      [ "<< /Type /Catalog /Pages 2 0 R >>",
        "<< /Type /Pages /Kids [3 0 R] /Count 1 >>",
        "<< /Type /Page /Parent 2 0 R /MediaBox [0 0 200 100] /Resources " <> resources <> " /Contents 4 0 R >>",
        "<< /Length " <> showB (BS.length body) <> " >>\nstream\n" <> body <> "\nendstream"
      ]
        <> extra
    header = "%PDF-1.4\n"
    bodies = [showB n <> " 0 obj\n" <> o <> "\nendobj\n" | (n, o) <- zip [1 ..] objects]
    offsets = scanl (+) (BS.length header) (map BS.length bodies)
    size = showB (length objects + 1)
    entry at = TE.encodeUtf8 (T.justifyRight 10 '0' (T.pack (show at))) <> " 00000 n \n"
    showB = BC.pack . show :: Int -> BS.ByteString

grayPng, grayJpeg, redBluePng, clearPng :: BS.ByteString
grayPng = BL.toStrict (Image.encodePng (Image.generateImage (\x _ -> fromIntegral (x * 85) :: Image.Pixel8) 4 1))
grayJpeg = BL.toStrict (Image.encodeJpegAtQuality 100 (Image.generateImage (\_ _ -> Image.PixelYCbCr8 128 128 128) 8 8))
redBluePng = BL.toStrict (Image.encodePng (Image.generateImage (\x _ -> if x == 0 then Image.PixelRGB8 255 0 0 else Image.PixelRGB8 0 0 255) 2 1))
clearPng = BL.toStrict (Image.encodePng (Image.generateImage (\x _ -> Image.PixelYA8 0 (if x == 0 then 255 else 128)) 2 1))

-- | The figures given by name, always with the image that stands for a PDF figure on the web.
filesOf :: [(T.Text, BS.ByteString)] -> [(FilePath, BS.ByteString)]
filesOf files = Map.toList (Map.fromList (("images/a.svg", graySvg) : [("images/" <> T.unpack name, bytes) | (name, bytes) <- files]))

figurePlatesTests :: TestTree
figurePlatesTests = testGroup "figures on their plates (root ADR 0837)" (tikzPlates <> figurePlates <> plateRules <> unchanged)

tikzPlates :: [TestTree]
tikzPlates =
  [ testCase "root ADR 0837 I1, I2: TikZ colours are on their plates" $ do
      v <-
        viewOf
          =<< printed
            (plateStyle Nothing)
            ( tikz
                [ "\\fill[gold] (0,0) rectangle (1,1);",
                  "\\draw[both] (0,0) -- (1,1);",
                  "\\fill[gold!50] (0,0) rectangle (1,1);",
                  "\\fill[gold!50!white] (0,0) rectangle (1,1);",
                  "\\fill[gold!50!silver] (0,0) rectangle (1,1);",
                  -- 6555 * 0.33 is 2163.15, and 6555 is 0.10002... of the full amount
                  "\\fill[pale!33] (0,0) rectangle (1,1);",
                  "\\node[text=silver] at (0.5,0.5) {A};"
                ]
            )
            []
      let amount n = T.pack (showFixed n)
          showFixed :: Int -> String
          showFixed n = T.unpack (component n)
      [(op, sp, cs) | (op, sp, cs) <- platePaints v]
        @?= [ ("f", PsSeparation "P gold", [amount 65535]),
              ("S", PsDeviceN ["P gold", "P silver"], [amount 32768, amount 65535]),
              ("f", PsSeparation "P gold", [amount 32768]),
              ("f", PsSeparation "P gold", [amount 32768]),
              ("f", PsDeviceN ["P gold", "P silver"], [amount 32768, amount 32768]),
              ("f", PsSeparation "P gold", [amount 2163]),
              ("Tj", PsSeparation "P silver", [amount 65535])
            ]
      [p | p <- vwPaints v, paSpace p == PsDeviceCmyk, paComponents p /= ["0", "0", "0", "1"]] @?= [],
    testCase "root ADR 0837 I1: a TikZ paint has the overprint of its swatch, and a process colour after it has none" $ do
      p <- buildPdf (plateStyle Nothing) (tikz ["\\fill[varnish,draw=red] (0,0) rectangle (1,1);"]) []
      content <- BS.concat <$> inflateAll p
      let states = [l | l <- BC.lines content, l `elem` ["q", "Q"] || any (`BS.isInfixOf` l) ["PlateOP", " K"]]
      assertBool "the overprint of the varnish" ("/PlateOP110 << /OP true /OPM 0 /Type /ExtGState /op true >>" `BS.isInfixOf` p)
      states @?= ["q", "/PlateOP110 gs", "Q", "q", "0 1 1 0 k 0 1 1 0 K", "Q"],
    testCase "root ADR 0837 I1: a mix of plates with a process colour, or an opacity under 1, is G08160 and no PDF" $
      forM_ ["\\fill[gold!50!black] (0,0) rectangle (1,1);", "\\fill[gold,opacity=0.5] (0,0) rectangle (1,1);", "\\fill[gold!50!varnish] (0,0) rectangle (1,1);"] $ \line -> do
        p <- printed (plateStyle Nothing) (tikz [line]) []
        assertBool "no PDF" (maybe True (const False) (pView p))
        case messagesOf "G08160" (pDiagnostics p) of
          [m] -> assertBool (T.unpack m) ("P gold" `T.isInfixOf` m && "gold" `T.isInfixOf` m)
          other -> assertFailure (show (line, other, pDiagnostics p)),
    testCase "root ADR 0837 A1, I4: the web and the PDF for the screen take a mix that plates cannot have" $ do
      let build' targets = withSystemTempDirectory "golem-figure-plates" $ \tmp -> do
            project tmp (miniManifest <> "\n[targets.html]\n\n[targets.pdf-screen]\n") (plateStyle Nothing) (tikz ["\\fill[gold!50!black,opacity=0.5] (0,0) rectangle (1,1);"]) []
            r <- build (defaultOptions tmp) {optTargets = Just targets, optFonts = fakeProvider}
            pure [diagCode d | d <- brDiagnostics r, isError d]
      build' [TargetHtml] >>= (@?= [])
      build' [TargetPdfScreen] >>= (@?= [])
      build' [TargetPdf] >>= (@?= [DiagnosticCode "G08160"])
  ]

-- | A component as Golem writes an amount.
component :: Int -> T.Text
component n = case n of
  65535 -> "1"
  32768 -> "0.50000763"
  2163 -> "0.03300526"
  _ -> T.pack (show n)

buildPdf :: BS.ByteString -> T.Text -> [(FilePath, BS.ByteString)] -> IO BS.ByteString
buildPdf style source files = withSystemTempDirectory "golem-figure-plates" $ \tmp -> do
  project tmp miniManifest style source files
  r <- build (defaultOptions tmp) {optTargets = Just [TargetPdf], optFonts = fakeProvider}
  case filter (".pdf" `isSuffixOf`) (brWritten r) of
    [path] -> BS.readFile path
    _ -> assertFailure (show (brDiagnostics r))

figurePlates :: [TestTree]
figurePlates =
  [ testCase "root ADR 0837 I1: single-colour figures are on their plates" $ do
      forM_ [("a.svg", graySvg), ("b.pdf", grayPdf)] $ \file -> do
        p <- printed (plateStyle (Just "gold")) (figuresOf [fst file]) (filesOf [file])
        v <- viewOf p
        let paints = [(paSpace q, map level (paComponents q)) | q <- vwPaints v, FormXObject _ <- [paSource q]]
        (fst file, nub (map fst paints)) @?= (fst file, [PsSeparation "P gold"])
        (fst file, map snd paints) @?= (fst file, [[100], [50], [0]])
        vwPaintedPlates v @?= Set.singleton "P gold"
      forM_ [("c.png", grayPng), ("d.jpg", grayJpeg)] $ \file -> do
        p <- printed (plateStyle (Just "gold")) (figuresOf [fst file]) (filesOf [file])
        v <- viewOf p
        vwPaintedPlates v @?= Set.singleton "P gold"
        pdf <- buildPdf (plateStyle (Just "gold")) (figuresOf [fst file]) (filesOf [file])
        assertBool (T.unpack (fst file)) ("/P#20gold" `BS.isInfixOf` pdf && not ("/ColorSpace /DeviceCMYK" `BS.isInfixOf` pdf)),
    testCase "root ADR 0837 I1: the samples of an image are the amounts of the plates, black full and white none" $ do
      pdf <- buildPdf (plateStyle (Just "both")) (figuresOf ["c.png"]) (filesOf [("c.png", grayPng)])
      streams <- inflateAll pdf
      -- the gold of both is half: 128, 85, 43, 0 of 255 beside 255, 170, 85, 0
      assertBool "samples" (any (`elem` streams) [BS.pack [128, 255, 85, 170, 43, 85, 0, 0]])
      assertBool "DeviceN" ("/DeviceN" `BS.isInfixOf` pdf),
    testCase "root ADR 0837 I1: a figure in one colour has the overprint of its swatch" $
      forM_ [("a.svg", graySvg), ("b.pdf", grayPdf), ("c.png", grayPng)] $ \file -> do
        pdf <- buildPdf (plateStyle (Just "varnish")) (figuresOf [fst file]) (filesOf [file])
        assertBool (T.unpack (fst file)) ("/op true" `BS.isInfixOf` pdf),
    testCase "root ADR 0837 I1: what plates cannot have in a figure of one colour is G08160 at the @figure, and no PDF" $ do
      let clear = figurePdf "<< /ExtGState << /G << /ca 0.5 >> >> >>" "/G gs 0 g 0 0 50 50 re f" []
          multiply = figurePdf "<< /ExtGState << /G << /BM /Multiply >> >> >>" "/G gs 0 g 0 0 50 50 re f" []
          files = [("p.png", clearPng), ("q.pdf", clear), ("r.pdf", multiply), ("s.pdf", tilingPdf)]
      forM_ files $ \file -> do
        p <- printed (plateStyle (Just "gold")) (figuresOf [fst file]) (filesOf [file])
        assertBool "no PDF" (maybe True (const False) (pView p))
        case [d | d <- pDiagnostics p, diagCode d == DiagnosticCode "G08160"] of
          [d] -> do
            assertBool (show d) (all (`T.isInfixOf` diagMessage d) [fst file, "P gold", "gold!50"])
            spanStart (diagSpan d) @?= 7
          other -> assertFailure (show (fst file, other, pDiagnostics p))
        -- in the process colour of a swatch without plates they are painted as before
        q <- printed (plateStyle (Just "red")) (figuresOf [fst file]) (filesOf [file])
        messagesOf "G08160" (pDiagnostics q) @?= [],
    testCase "root ADR 0837 I6: the figures of G08161 are those that kept their colours" $ do
      let files = [("a.svg", graySvg), ("b.pdf", grayPdf), ("c.png", grayPng), ("m.svg", redBlueSvg), ("n.pdf", redBluePdf), ("o.png", redBluePng)]
      p <- printed (plateStyle (Just "gold")) (figuresOf (map fst files <> ["m.svg"])) (filesOf files)
      v <- viewOf p
      let kept = [name | name <- ["m.svg", "n.pdf", "o.png", "m.svg"]]
          warned = [name | m <- messagesOf "G08161" (pDiagnostics p), (name, _) <- files, ("images/" <> name) `T.isSuffixOf` m]
      sort warned @?= sort kept
      vwPaintedPlates v @?= Set.singleton "P gold"
      -- without plates there is no warning
      q <- printed (plateStyle (Just "red")) (figuresOf (map fst files)) (filesOf files)
      messagesOf "G08161" (pDiagnostics q) @?= []
  ]
  where
    level t = case reads (if "." `T.isPrefixOf` t then '0' : T.unpack t else T.unpack t) of
      [(n, "")] -> round (n * 100 :: Double) :: Int
      _ -> -1

plateRules :: [TestTree]
plateRules =
  [ testCase "root ADR 0837 I5: unused-plates is the declared plates without those painted, for every set of the plates and in the warnings of the build" $ do
      let names = [("gold", "P gold"), ("silver", "P silver"), ("varnish", "P varnish")]
          subsets = [[pair | (i, pair) <- zip [0 ..] names, testBit (n :: Int) i] | n <- [0 .. 7]]
      forM_ subsets $ \used -> do
        let source = "一二\n\n" <> T.concat ["[color " <> swatch <> ": 三]" | (swatch, _) <- used] <> "\n"
            unused = [name | (_, name) <- names, name `notElem` map snd used]
        forM_ [("basic", unused), ("print", unused), ("screen", []), ("none", [])] $ \(rules, expected) -> do
          p <- withRules (Just ("based-on = \"" <> rules <> "\"\n")) (plateStyle Nothing) source []
          (rules, plateNames "G09117" (pDiagnostics p)) @?= (rules, expected)
        built <- diagnosticsOfBuild (plateStyle Nothing) source
        plateNames "G08162" built @?= unused
        [diagSeverity d | d <- built, diagCode d == DiagnosticCode "G08162"] @?= map (const Warning) unused,
    testCase "root ADR 0837 A1, A2: golem preflight passes the plate of a TikZ picture, and stops on its name without the picture" $ do
      let style = horizontalStyle <> "\n[color.swatches.gold]\nplates = { \"P gold\" = 65535 }\noverprint-fill = false\noverprint-stroke = false\n\n[[plate]]\nname = \"P gold\"\nrole = \"foil\"\ncmyk = [0, 19660, 52428, 0]\n"
      drawn <- printed style ("一\n\n" <> tikz ["\\fill[gold] (0,0) rectangle (3,3);"]) []
      platePaints <$> viewOf drawn >>= (@?= [("f", PsSeparation "P gold", ["1"])])
      messagesOf "G09117" (pDiagnostics drawn) @?= []
      empty <- printed style "一\n" []
      [(diagSeverity d, diagMessage d) | d <- pDiagnostics empty, diagCode d == DiagnosticCode "G09117"] @?= [(Error, "どのページも塗らない版があります: P gold")],
    testCase "root ADR 0837 I5: a plate only at 0 is not painted, one in a figure is" $ do
      p <- printed (plateStyle (Just "silver")) (tikz ["\\fill[gold!0] (0,0) rectangle (1,1);"] <> "\n" <> figuresOf ["c.png"]) (filesOf [("c.png", grayPng)])
      plateNames "G09117" (pDiagnostics p) @?= ["P gold", "P varnish"]
  ]
  where
    plateNames code ds = [T.drop 1 (T.dropWhile (/= ' ') (T.dropWhile (/= ':') m)) | m <- messagesOf code ds]
    diagnosticsOfBuild style source = withSystemTempDirectory "golem-figure-plates" $ \tmp -> do
      project tmp miniManifest style source []
      brDiagnostics <$> build (defaultOptions tmp) {optTargets = Just [TargetPdf], optFonts = fakeProvider}

{- | The outputs of test/fixtures/figure-plates/ as Golem wrote them before
root ADR 0837: the PDF for print with swatches without plates, and the PDF for
the screen, HTML and EPUB with swatches of plates.
-}
unchanged :: [TestTree]
unchanged =
  [ baseline "root ADR 0837 I3: the PDF for print without plates is as before" "adr-0837-i3-print.txt" ".pdf" pdfDump $ \dir -> do
      copyFile (dir </> "process.toml") (dir </> "style.toml")
      pure TargetPdf,
    baseline "root ADR 0837 I4: the PDF for the screen of single-colour figures is as before" "adr-0837-i4-screen-figures.txt" ".pdf" pdfDump $ \dir -> do
      BS.writeFile (dir </> "b.gm") "# sample\n"
      pure TargetPdfScreen,
    baseline "root ADR 0837 I4: the PDF for the screen of TikZ is as before" "adr-0837-i4-screen-tikz.txt" ".pdf" pdfDump $ \dir -> do
      BS.writeFile (dir </> "a.gm") "# sample\n"
      style <- BS.readFile (dir </> "style.toml")
      BS.writeFile (dir </> "style.toml") (BC.unlines (filter (/= "color = \"gold\"") (BC.lines style)))
      pure TargetPdfScreen,
    -- the EPUB has the HTML of the chapters and the images of the web
    baseline "root ADR 0837 I4: the EPUB is as before" "adr-0837-i4-epub.txt" ".epub" epubDump (const (pure TargetEpub)),
    testCase "root ADR 0837 I4: the HTML is the same with the plates and with their process colours" $ do
      let html style = withFixture $ \dir -> do
            unless style (copyFile (dir </> "process.toml") (dir </> "style.toml"))
            r <- build (defaultOptions dir) {optTargets = Just [TargetHtml], optFonts = realProvider}
            [d | d <- brDiagnostics r, isError d] @?= []
            exists <- doesDirectoryExist (dir </> "build" </> "html")
            assertBool "html" exists
            buildFiles (dir </> "build" </> "html")
      plated <- html True
      process <- html False
      plated @?= process
  ]
  where
    baseline name file extension dump prepare = goldenVsStringDiff name (\ref new -> ["diff", "-u", ref, new]) ("test/golden" </> file) $ withFixture $ \dir -> do
      target <- prepare dir
      r <- build (defaultOptions dir) {optTargets = Just [target], optFonts = realProvider}
      case filter (extension `isSuffixOf`) (brWritten r) of
        [path] -> dump <$> BS.readFile path
        _ -> assertFailure (show (brDiagnostics r))
    withFixture k = withSystemTempDirectory "golem-figure-plates" $ \dir -> do
      copyTree "test/fixtures/figure-plates" dir
      createDirectoryIfMissing True (dir </> "fonts")
      copyFile "../golem-font/test/fonts/SourceHanSans-Regular_subset.otf" (dir </> "fonts/ja.otf")
      k dir
