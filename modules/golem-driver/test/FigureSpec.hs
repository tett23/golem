{- | PDF figures and figures that cannot be placed (golem-pdf ADR 0008);
figures fitted to the column and turned onto a page of their own
(golem-driver ADR 0034); SVG active content in HTML and EPUB (docs/adr
ADR 0039).
-}
module FigureSpec (pdfFigureTests, svgFigureTests, fitFigureTests, figureWidthTests, turnedFigureTests, activeContentTests, zeroExtentFigureTests) where

import Codec.Archive.Zip (eRelativePath, fromEntry, toArchive, zEntries)
import Codec.Compression.Zlib qualified as Z
import Control.Monad (forM_)
import Data.Bits (shiftR)
import Data.ByteString qualified as BS
import Data.ByteString.Builder qualified as B
import Data.ByteString.Lazy qualified as BL
import Data.Containers.ListUtils (nubOrd)
import Data.List (isSuffixOf, sort)
import Data.Map.Strict qualified as Map
import Data.Maybe (isJust)
import Data.Ratio ((%))
import Data.Text qualified as T
import Data.Text.Encoding qualified as TE
import Data.Word (Word8)
import Golem.Driver
import Golem.Layout.KnuthPlass (BoxContent (..), Item (..), Line (..))
import Golem.Layout.PageLabel (PageLabel (..))
import Golem.Layout.Paginate (PageOut, PageOutAt (..), Slotted (..), labelPages)
import Golem.Layout.Wrap (Exclusion (..))
import Golem.LayoutSpec (PageGeometry (..), Rect (..), columnsFor, typeAreaFor)
import Golem.Length (Sp (..))
import Golem.Pdf (Digits (..), FigureContent (..), ImportedPage (..), Mark (..), Turn (..), markWithCarrier)
import Golem.Preflight.View (ImageView (..), LineView (..), PageView (..), View (..))
import Golem.Syntax
import Golem.Typeset (PartLine (..), PdfLayout (..), PlacedFigure (..), fitFigure)
import Golem.Typeset.Flow.Figures (figureRectAt)
import LinkSpec (annotations)
import Support
import System.Directory (createDirectoryIfMissing, doesDirectoryExist, doesFileExist)
import System.FilePath ((</>))
import System.IO.Temp (withSystemTempDirectory)
import Test.Tasty
import Test.Tasty.HUnit

-- | A PDF that Golem built: one A5 page.
golemPdf :: IO BS.ByteString
golemPdf = miniPdf fakeProvider False horizontalStyle "図の本文。\n" []

-- | A PNG of one pixel, interlaced or not (readImage refuses interlaced PNGs).
png :: Bool -> BS.ByteString
png interlaced =
  BS.pack [0x89, 0x50, 0x4E, 0x47, 0x0D, 0x0A, 0x1A, 0x0A]
    <> chunk "IHDR" (be32 1 <> be32 1 <> BS.pack [8, 0, 0, 0, if interlaced then 1 else 0])
    <> chunk "IDAT" (BS.pack [0x78, 0x9C, 0x63, 0x60, 0x00, 0x00, 0x00, 0x02, 0x00, 0x01])
    <> chunk "IEND" ""
  where
    be32 :: Int -> BS.ByteString
    be32 n = BS.pack [fromIntegral (n `shiftR` s) | s <- [24, 16, 8, 0 :: Int]]
    chunk name d = be32 (BS.length d) <> name <> d <> be32 0

{- | A 2×1 PNG of the given colour type, 8 bits, with a tRNS chunk; the
pixels are given as the bytes of the one row (golem-pdf ADR 0014).
-}
trnsPng :: Word8 -> [(BS.ByteString, BS.ByteString)] -> [Word8] -> BS.ByteString
trnsPng ctype extra row =
  BS.pack [0x89, 0x50, 0x4E, 0x47, 0x0D, 0x0A, 0x1A, 0x0A]
    <> chunk "IHDR" (be32 2 <> be32 1 <> BS.pack [8, ctype, 0, 0, 0])
    <> BS.concat [chunk n d | (n, d) <- extra]
    <> chunk "IDAT" (BL.toStrict (Z.compress (BL.fromStrict (BS.pack (0 : row)))))
    <> chunk "IEND" ""
  where
    be32 :: Int -> BS.ByteString
    be32 n = BS.pack [fromIntegral (n `shiftR` s) | s <- [24, 16, 8, 0 :: Int]]
    chunk name d = be32 (BS.length d) <> name <> d <> be32 0

-- | A palette PNG of red and blue whose red is transparent by tRNS.
trnsPalettePng :: BS.ByteString
trnsPalettePng = trnsPng 3 [("PLTE", BS.pack [255, 0, 0, 0, 0, 255]), ("tRNS", BS.pack [0])] [0, 1]

-- | An RGBA PNG of two pixels whose second has the given alpha.
rgbaPng :: Word8 -> BS.ByteString
rgbaPng a = trnsPng 6 [] [255, 0, 0, 255, 0, 0, 255, a]

-- | An RGBA PNG with a tRNS chunk, which the PNG specification forbids.
rgbaTrnsPng :: BS.ByteString
rgbaTrnsPng = trnsPng 6 [("tRNS", BS.pack [0, 0, 0, 0, 0, 0])] [255, 0, 0, 255, 0, 0, 255, 255]

-- | A build of the one-chapter project to the targets, in a profile: the error codes and whether a PDF was written.
buildIn :: Profile -> [Target] -> T.Text -> [(FilePath, BS.ByteString)] -> IO ([DiagnosticCode], Bool)
buildIn profile targets source files = withSystemTempDirectory "golem-figure" $ \tmp -> do
  writeProject tmp (miniManifest <> "\n[targets.html]\n") (figStyle horizontalStyle) source files
  r <- build (defaultOptions tmp) {optTargets = Just targets, optFonts = fakeProvider, optProfile = profile}
  pdf <- doesFileExist (tmp </> "build/a.pdf")
  pure (map diagCode (filter isError (brDiagnostics r)), pdf || any (".pdf" `isSuffixOf`) (brWritten r))

count :: BS.ByteString -> BS.ByteString -> Int
count needle hay = case BS.breakSubstring needle hay of
  (_, rest) | BS.null rest -> 0
  (_, rest) -> 1 + count needle (BS.drop (BS.length needle) rest)

{- | A PDF of one page of 200 by 100 pt, turned by Rotate, built here as
bytes: a catalog, a page tree, the page and its content.
-}
rotatedPdf :: Int -> BS.ByteString
rotatedPdf r =
  let content = "0 0 0 1 k 0 0 1 1 re f"
      objs =
        [ "<< /Type /Catalog /Pages 2 0 R >>",
          "<< /Type /Pages /Kids [3 0 R] /Count 1 >>",
          "<< /Type /Page /Parent 2 0 R /MediaBox [0 0 200 100] /Rotate " <> TE.encodeUtf8 (T.pack (show r)) <> " /Resources << >> /Contents 4 0 R >>",
          "<< /Length " <> TE.encodeUtf8 (T.pack (show (BS.length content))) <> " >>\nstream\n" <> content <> "\nendstream"
        ]
      header = "%PDF-1.4\n"
      bodies = [TE.encodeUtf8 (T.pack (show n)) <> " 0 obj\n" <> o <> "\nendobj\n" | (n, o) <- zip [1 :: Int ..] objs]
      offsets = scanl (+) (BS.length header) (map BS.length bodies)
      xrefAt = last offsets
      entry o = TE.encodeUtf8 (T.justifyRight 10 '0' (T.pack (show o))) <> " 00000 n \n"
   in header
        <> BS.concat bodies
        <> "xref\n0 5\n0000000000 65535 f \n"
        <> BS.concat (map entry (init offsets))
        <> "trailer\n<< /Size 5 /Root 1 0 R >>\nstartxref\n"
        <> TE.encodeUtf8 (T.pack (show xrefAt))
        <> "\n%%EOF\n"

{- | A PDF of one page of 200 by 100 pt, built here as bytes, whose
Contents is the array given; the objects from 4 are the content streams,
each a dictionary and its data (docs/adr ADR 0051).
-}
contentsPdf :: BS.ByteString -> [(BS.ByteString, BS.ByteString)] -> BS.ByteString
contentsPdf refs streams =
  let objs =
        [ "<< /Type /Catalog /Pages 2 0 R >>",
          "<< /Type /Pages /Kids [3 0 R] /Count 1 >>",
          "<< /Type /Page /Parent 2 0 R /MediaBox [0 0 200 100] /Resources << >> /Contents [" <> refs <> "] >>"
        ]
          <> ["<< /Length " <> showB (BS.length d) <> " " <> dict <> " >>\nstream\n" <> d <> "\nendstream" | (dict, d) <- streams]
      header = "%PDF-1.4\n"
      bodies = [showB n <> " 0 obj\n" <> o <> "\nendobj\n" | (n, o) <- zip [1 :: Int ..] objs]
      offsets = scanl (+) (BS.length header) (map BS.length bodies)
      entry o = TE.encodeUtf8 (T.justifyRight 10 '0' (T.pack (show o))) <> " 00000 n \n"
   in header
        <> BS.concat bodies
        <> "xref\n0 "
        <> showB (length objs + 1)
        <> "\n0000000000 65535 f \n"
        <> BS.concat (map entry (init offsets))
        <> "trailer\n<< /Size "
        <> showB (length objs + 1)
        <> " /Root 1 0 R >>\nstartxref\n"
        <> showB (last offsets)
        <> "\n%%EOF\n"
  where
    showB :: Int -> BS.ByteString
    showB = TE.encodeUtf8 . T.pack . show

pdfFigureTests :: [TestTree]
pdfFigureTests =
  [ testCase "root ADR 0425 I2, root ADR 0547 I2: a PDF figure with a Separation colour is G08123, not G08113, when recolouring" $ do
      let spot = streamPdf "<< /ColorSpace << /S [/Separation /Spot /DeviceCMYK 5 0 R] >> >>" "/S cs 1 scn 0 0 10 10 re f" [(5, "<< /FunctionType 2 /Domain [0 1] /C0 [0 0 0 0] /C1 [0 1 0 0] /N 1 >>")]
      (codes, pdf, _) <- colorPdfWith "@figure images/f.pdf web=images/f.png alt=\"t\"\n" [("images/f.pdf", spot), ("images/f.png", png False)]
      codes @?= [DiagnosticCode "G08123"]
      pdf @?= Nothing,
    testCase "root ADR 0547 I2: a PDF figure with a feature Golem does not import is G08123 at the @figure, and no PDF is written" $ do
      let spot = streamPdf "<< /ColorSpace << /S [/Separation /Spot /DeviceCMYK 5 0 R] >> >>" "/S cs 1 scn 0 0 10 10 re f" [(5, "<< /FunctionType 2 /Domain [0 1] /C0 [0 0 0 0] /C1 [0 1 0 0] /N 1 >>")]
      (codes, pdf, messages) <- pdfWith Dev "@figure images/f.pdf web=images/f.png alt=\"t\"\n" [("images/f.pdf", spot), ("images/f.png", png False)]
      (codes, pdf, messages) @?= ([DiagnosticCode "G08123"], Nothing, ["図版を PDF に置けません: images/f.pdf（特色（Separation か DeviceN）があります）"]),
    testCase "root ADR 0547 I3: a PDF figure that cannot be read stays G08010" $ do
      (codes, pdf, _) <- pdfWith Dev "@figure images/f.pdf web=images/f.png alt=\"t\"\n" [("images/f.pdf", "%PDF-1.4\nbroken"), ("images/f.png", png False)]
      (codes, pdf) @?= ([DiagnosticCode "G08010"], Nothing),
    testCase "root ADR 0547 I2, I3: with a figure colour, a broken PNG, an interlaced PNG and a broken SVG are G08010, not G08113" $ do
      let src = "@figure images/a.png alt=\"t\"\n\n@figure images/b.png alt=\"t\"\n\n@figure images/c.svg alt=\"t\"\n"
      (codes, pdf, msgs) <- colorPdfWith src [("images/a.png", BS.take 20 (png False)), ("images/b.png", png True), ("images/c.svg", "<svg")]
      (codes, pdf) @?= (replicate 3 (DiagnosticCode "G08010"), Nothing)
      assertBool (show msgs) (all ("図版を PDF に置けません: " `T.isPrefixOf`) msgs),
    testCase "root ADR 0547 I2, I3: with a figure colour, an SVG without a size is G08137 and one with an element outside the subset G08011" $ do
      let src = "@figure images/n.svg alt=\"t\"\n\n@figure images/g.svg alt=\"t\"\n"
          gradient = "<svg xmlns=\"http://www.w3.org/2000/svg\" width=\"10\" height=\"10\"><linearGradient id=\"g\"/></svg>"
      (codes, pdf, msgs) <- colorPdfWith src [("images/n.svg", "<svg xmlns=\"http://www.w3.org/2000/svg\"/>"), ("images/g.svg", gradient)]
      (sort codes, pdf) @?= ([DiagnosticCode "G08011", DiagnosticCode "G08137"], Nothing)
      sort msgs @?= sort ["図版を PDF に置けません: images/n.svg（SVG の大きさがありません）", "SVG の図版に扱えないものがあります: images/g.svg:1:64（linearGradient）"],
    testCase "root ADR 0425 A1: the CalRGB gray, the Lab gray and the FunctionType 2 gray gradient of a PDF figure are tones of the swatch in the PDF output" $ do
      let figure =
            streamPdf
              "<< /ColorSpace << /CR [/CalRGB << /WhitePoint [0.9505 1 1.089] >>] /L [/Lab << /WhitePoint [0.9505 1 1.089] /Range [-100 100 -100 100] >>] >> /Shading << /Sh 5 0 R >> >>"
              "/CR cs 0.5 0.5 0.5 scn 0 0 50 50 re f /L cs 25 0 0 scn 50 0 50 50 re f 0 0 200 100 re W n /Sh sh"
              [(5, "<< /ShadingType 2 /ColorSpace /DeviceGray /Coords [0 0 200 0] /Function << /FunctionType 2 /Domain [0 1] /C0 [0] /C1 [1] /N 1 >> >>")]
      (codes, pdf, _) <- colorPdfWith "@figure images/f.pdf web=images/f.png alt=\"t\"\n" [("images/f.pdf", figure), ("images/f.png", png False)]
      codes @?= []
      out <- maybe (assertFailure "no PDF") pure pdf
      streams <- inflateAll out
      let everything = BS.concat (out : streams)
          has label needle = assertBool (label <> ": " <> show needle) (needle `BS.isInfixOf` everything)
      -- the swatch is C0 M100 Y100 K0: gray g paints (0, 1 - g, 1 - g, 0)
      has "CalRGB (0.5, 0.5, 0.5)" "0 0.5 0.5 0 k"
      has "Lab (25, 0, 0)" "0 0.75 0.75 0 k"
      has "the shading in DeviceCMYK" "/ColorSpace /DeviceCMYK"
      has "C0 black is the swatch" "/C0 [0 1 1 0]"
      has "C1 white is white" "/C1 [0 0 0 0]"
      assertBool "the CalRGB and Lab colours are not painted as they are" (not ("0.5 0.5 0.5 scn" `BS.isInfixOf` everything || "25 0 0 scn" `BS.isInfixOf` everything))
      qpdfCheck out,
    testCase "root ADR 0403 A1: an SVG line drawing of white, gray and black is drawn in tones of the swatch in the PDF output" $ do
      let svg =
            "<svg xmlns=\"http://www.w3.org/2000/svg\" width=\"10\" height=\"10\">"
              <> "<rect x=\"0\" y=\"0\" width=\"10\" height=\"10\" fill=\"#ffffff\"/>"
              <> "<path d=\"M 1 1 L 9 1\" fill=\"none\" stroke=\"#808080\"/>"
              <> "<path d=\"M 1 3 L 9 3 L 9 9 Z\" fill=\"#000000\"/></svg>"
      (codes, pdf, _) <- colorPdfWith "@figure images/f.svg alt=\"t\"\n" [("images/f.svg", svg)]
      codes @?= []
      out <- maybe (assertFailure "no PDF") pure pdf
      streams <- inflateAll out
      let everything = BS.concat (out : streams)
          has label needle = assertBool (label <> ": " <> show needle) (needle `BS.isInfixOf` everything)
      -- the swatch is C0 M100 Y100 K0: gray g paints (0, 1 - g, 1 - g, 0)
      has "white stays white" "0 0 0 0 k"
      has "gray 128 is the tone 127/255 of the swatch" "0 0.49803922 0.49803922 0 K"
      has "black is the swatch" "0 1 1 0 k"
      assertBool "no RGB paint is left" (not (any (`BS.isInfixOf` everything) [" sc\n", " SC\n", " rg\n", " RG\n"]))
      qpdfCheck out,
    testCase "a PDF figure whose content names a stream twice writes it once, as an inner Form (docs/adr ADR 0051)" $ do
      let figPdf = contentsPdf "4 0 R 4 0 R" [("", "q 0 0 0 1 k 0 0 100 50 re f Q")]
      (codes, pdf, _) <- pdfWith Dev "@figure images/f.pdf web=images/f.png alt=\"t\"\n" [("images/f.pdf", figPdf), ("images/f.png", png False)]
      codes @?= []
      out <- maybe (assertFailure "no PDF") pure pdf
      count "/Subtype /Form" out @?= 2
      count "/GolemC4 " out @?= 1
      qpdfCheck out
      -- docs/adr ADR 0076: the inner Form is in the Resources of the figure's Form
      innerFormNested out
      qpdfExpanded out >>= mapM_ innerFormNested,
    testCase "G08015: a stream that sets a colour at the top, named 40 times, at the @figure, not G08010 (docs/adr ADR 0051)" $ do
      let gray = BL.toStrict (Z.compress (BL.fromStrict (BS.concat (replicate (2 * 1024 * 1024) "0 g\n"))))
          figPdf = contentsPdf (BS.intercalate " " (replicate 40 "4 0 R")) [("/Filter /FlateDecode", gray)]
          src = "本文。\n\n@figure images/f.pdf web=images/f.png alt=\"t\"\n"
      (codes, pdf, messages) <- pdfWith Dev src [("images/f.pdf", figPdf), ("images/f.png", png False)]
      codes @?= [DiagnosticCode "G08015"]
      messages @?= ["図版の PDF のページの内容をつなぐと 256 MiB を超えます: images/f.pdf"]
      pdf @?= Nothing
      b <- buildMarksFilesWith src id (Just (withBodyFont (figStyle horizontalStyle))) (bodyFontFiles horizontalStyle <> [("images/f.pdf", figPdf), ("images/f.png", png False)])
      map (whereIs b) (bErrors b) @?= [(Just "a.gm", BS.length (TE.encodeUtf8 "本文。\n\n"))],
    testGroup
      "G08020: a stream numbered 2^31 or more that the page names twice, at the @figure, not G08010 (docs/adr ADR 0259)"
      [ testCase ("G08020: the stream " <> show k <> " named twice") $ do
          let figPdf = numberedPdf [(1, "<< /Type /Catalog /Pages 2 0 R >>"), (2, "<< /Type /Pages /Kids [3 0 R] /Count 1 >>"), (3, "<< /Type /Page /Parent 2 0 R /MediaBox [0 0 200 100] /Resources << >> /Contents [" <> ref <> " " <> ref <> "] >>"), (k, "<< /Length 20 >>\nstream\nq 0 g 0 0 1 1 re f Q\nendstream")]
              ref = TE.encodeUtf8 (T.pack (show k)) <> " 0 R"
          (codes, pdf, messages) <- pdfWith Dev "@figure images/f.pdf web=images/f.png alt=\"t\"\n" [("images/f.pdf", figPdf), ("images/f.png", png False)]
          if k > 2147483647
            then do
              codes @?= [DiagnosticCode "G08020"]
              messages @?= ["図版の PDF のページが二度以上名指すストリームのオブジェクトの番号が 2147483647 を超えます: images/f.pdf（" <> T.pack (show k) <> "）"]
              pdf @?= Nothing
            else codes @?= []
      | k <- [2147483647, 2147483648 :: Integer]
      ],
    testGroup
      "a PDF figure of 200 by 100 pt fills the measure of 240 pt, its height by its turned size; a tall one is fitted to the 29 lines its number leaves (golem-driver ADR 0034)"
      [ testCase ("Rotate " <> show r) $ do
          (_, pl) <- layoutOk horizontal24 "@figure images/f.pdf web=images/f.png alt=\"t\"\n" [("images/f.pdf", rotatedPdf r), ("images/f.png", png False)]
          (_, pf, _, _) <- theFigure pl
          (pfAlong pf, pfAcross pf) @?= (along, across * pt)
      | (r, along, across) <- [(0 :: Int, 240 * pt, 120), (90, Sp (unSp (435 * pt) `div` 2), 435), (180, 240 * pt, 120), (270, Sp (unSp (435 * pt) `div` 2), 435)]
      ],
    testCase "a PDF figure fills the measure, its height in the proportion of its crop box" $ do
      figPdf <- golemPdf
      (_, pl) <- layoutOk horizontal24 "@figure images/f.pdf web=images/f.png alt=\"t\"\n  キャプション。\n" [("images/f.pdf", figPdf), ("images/f.png", png False)]
      (_, pf, _, _) <- theFigure pl
      case pfContent pf of
        VectorFigure ip -> do
          let (w, h) = ipSize ip
          pfAlong pf @?= 240 * pt
          pfAcross pf @?= Sp (floor (fromInteger (unSp (240 * pt)) * h / w))
        other -> assertFailure (show other),
    testCase "the book's PDF has one Form XObject for a PDF figure placed twice" $ do
      figPdf <- golemPdf
      let one = "@figure images/f.pdf web=images/f.png alt=\"t\"\n  キャプション。\n\n"
      pdf <- miniPdf fakeProvider False (figStyle horizontalStyle) (one <> "本文。\n\n" <> one) [("images/f.pdf", figPdf), ("images/f.png", png False)]
      count "/Subtype /Form" pdf @?= 1,
    testCase "a broken PNG and an interlaced PNG are G08010, and no PDF is written, in dev and prod" $
      forM_ [Dev, Prod] $ \profile -> do
        let src = "@figure images/a.png alt=\"t\"\n\n@figure images/b.png alt=\"t\"\n"
        (codes, written) <- buildIn profile [TargetPdf] src [("images/a.png", BS.take 20 (png False)), ("images/b.png", png True)]
        codes @?= [DiagnosticCode "G08010", DiagnosticCode "G08010"]
        written @?= False,
    testCase "the message of G08010 has the path and the reason" $ withSystemTempDirectory "golem-figure" $ \tmp -> do
      writeProject tmp miniManifest (figStyle horizontalStyle) "@figure images/b.png alt=\"t\"\n" [("images/b.png", png True)]
      r <- build (defaultOptions tmp) {optTargets = Just [TargetPdf], optFonts = fakeProvider}
      map diagMessage (filter isError (brDiagnostics r)) @?= ["図版を PDF に置けません: images/b.png（インターレースの PNG は使えません）"],
    testCase "Golem ADR 0331 I1: an encrypted PDF figure is G08105" $ do
      figPdf <- golemPdf
      let (before, rest) = BS.breakSubstring "trailer\n<<" figPdf
          encrypted = before <> "trailer\n<< /Encrypt 1 0 R" <> BS.drop 10 rest
      (codes, written) <- buildIn Dev [TargetPdf] "@figure images/f.pdf web=images/f.png alt=\"t\"\n" [("images/f.pdf", encrypted), ("images/f.png", png False)]
      codes @?= [DiagnosticCode "G08105"]
      written @?= False,
    testCase "Golem ADR 0331 I1 and I2: a missing PDF page is G08106" $ do
      figPdf <- golemPdf
      (codes, written) <- buildIn Dev [TargetPdf] "@figure images/f.pdf page=2 web=images/f.png alt=\"t\"\n" [("images/f.pdf", figPdf), ("images/f.png", png False)]
      codes @?= [DiagnosticCode "G08106"]
      written @?= False,
    testCase "Golem ADR 0331 I1: qpdf-encrypted PDF is G08105" $ do
      encrypted <- BS.readFile "../../examples/driver/figures/images/chart-encrypted.pdf"
      (codes, written) <- buildIn Dev [TargetPdf] "@figure images/f.pdf web=images/f.png alt=\"t\"\n" [("images/f.pdf", encrypted), ("images/f.png", png False)]
      codes @?= [DiagnosticCode "G08105"]
      written @?= False,
    testCase "HTML does not read the images: a broken PNG is not G08010" $ do
      (codes, _) <- buildIn Dev [TargetHtml] "@figure images/a.png alt=\"t\"\n" [("images/a.png", BS.take 20 (png False))]
      codes @?= [],
    testCase "a palette PNG with tRNS is placed with a soft mask and a resolution notice (golem-pdf ADR 0014)" $ withSystemTempDirectory "golem-figure" $ \tmp -> do
      writeProject tmp miniManifest (figStyle horizontalStyle) "@figure images/t.png alt=\"t\"\n" [("images/t.png", trnsPalettePng)]
      r <- build (defaultOptions tmp) {optTargets = Just [TargetPdf], optFonts = fakeProvider}
      [(diagCode d, diagSeverity d) | d <- brDiagnostics r] @?= [(DiagnosticCode "G07151", Notice)]
      pdf <- case filter (".pdf" `isSuffixOf`) (brWritten r) of
        [p] -> BS.readFile p
        _ -> assertFailure "no PDF"
      count "/SMask " pdf @?= 1,
    testCase "an RGBA PNG with tRNS is G08010 at the @figure, and no PDF is written (golem-pdf ADR 0014)" $ do
      (codes, pdf, messages) <- pdfWith Dev "@figure images/t.png alt=\"t\"\n" [("images/t.png", rgbaTrnsPng)]
      (codes, pdf, messages) @?= ([DiagnosticCode "G08010"], Nothing, ["図版を PDF に置けません: images/t.png（アルファのある PNG に tRNS があります）"]),
    testCase "HTML copies an RGBA PNG with tRNS as it is, without G08010 (golem-pdf ADR 0014)" $ withSystemTempDirectory "golem-figure" $ \tmp -> do
      writeProject tmp (miniManifest <> "\n[targets.html]\n") (figStyle horizontalStyle) "@figure images/t.png alt=\"t\"\n" [("images/t.png", rgbaTrnsPng)]
      r <- build (defaultOptions tmp) {optTargets = Just [TargetHtml], optFonts = fakeProvider}
      map diagCode (filter isError (brDiagnostics r)) @?= []
      copied <- mapM BS.readFile (filter (".png" `isSuffixOf`) (brWritten r))
      copied @?= [rgbaTrnsPng],
    testCase "golem-pdf ADR 0025 I4: HTML and EPUB copy an RGBA PNG byte for byte, opaque or not" $
      forM_ [255, 128] $ \a -> withSystemTempDirectory "golem-figure" $ \tmp -> do
        writeProject tmp (miniManifest <> "\n[targets.html]\n\n[targets.epub]\n") (figStyle horizontalStyle) "@figure images/t.png alt=\"t\"\n" [("images/t.png", rgbaPng a)]
        r <- build (defaultOptions tmp) {optTargets = Just [TargetHtml, TargetEpub], optFonts = fakeProvider}
        map diagCode (filter isError (brDiagnostics r)) @?= []
        html <- mapM BS.readFile (filter (".png" `isSuffixOf`) (brWritten r))
        html @?= [rgbaPng a]
        epubs <- mapM BS.readFile (filter (".epub" `isSuffixOf`) (brWritten r))
        [BL.toStrict (fromEntry e) | epub <- epubs, e <- zEntries (toArchive (BL.fromStrict epub)), ".png" `isSuffixOf` eRelativePath e] @?= [rgbaPng a],
    testCase "golem-pdf ADR 0025 A2: with transparency as an error, golem preflight gives G09109 for a PNG only when a pixel is not opaque" $ do
      let codes image = withSystemTempDirectory "golem-figure" $ \tmp -> do
            writeProject tmp miniManifest (figStyle pdfStyle) "@figure images/t.png alt=\"t\"\n" [("images/t.png", image)]
            BS.writeFile (tmp </> "preflight.toml") "based-on = \"none\"\n\n[transparency]\nseverity = \"error\"\n"
            p <- preflight (defaultPreflightOptions tmp) {poFonts = fakeProvider}
            assertBool (show (prDiagnostics p)) (isJust (prView p))
            pure [(diagCode d, diagSeverity d) | d <- prDiagnostics p, diagCode d == DiagnosticCode "G09109"]
      codes (rgbaPng 255) >>= (@?= [])
      codes (rgbaPng 128) >>= (@?= [(DiagnosticCode "G09109", Error)])
  ]

-- | An SVG of 200 by 100 with a red square (golem-pdf ADR 0009).
redSvg :: BS.ByteString
redSvg = "<svg xmlns=\"http://www.w3.org/2000/svg\" width=\"200\" height=\"100\"><rect x=\"10\" y=\"10\" width=\"50\" height=\"50\" fill=\"#ff0000\"/></svg>"

{- | Exactly one object names GolemC4 in its Resources: a Form, the figure's,
whose GolemC4 is a Form that names no GolemC4 itself (docs/adr ADR 0051,
ADR 0076). The objects are followed by their numbers.
-}
innerFormNested :: BS.ByteString -> Assertion
innerFormNested pdf = do
  let objs = pdfObjects pdf
      isForm v = pdfLookup objs "/Subtype" v == Just (PdfAtom "/Form")
      inner v =
        pdfLookup objs "/Resources" v >>= pdfLookup objs "/XObject" >>= \case
          PdfDict kvs -> lookup "/GolemC4" kvs
          _ -> Nothing
  case [(n, v) | (n, v) <- Map.toList objs, isJust (inner v)] of
    [(_, outer)] -> do
      assertBool ("the object that names GolemC4 is a Form: " <> show outer) (isForm outer)
      case inner outer of
        Just (PdfRef m) -> do
          form <- maybe (assertFailure ("no object " <> show m)) pure (Map.lookup m objs)
          assertBool ("GolemC4 is a Form: " <> show form) (isForm form)
          inner form @?= Nothing
        other -> assertFailure ("GolemC4 is not a reference: " <> show other)
    holders -> assertFailure ("the objects that name GolemC4 in their Resources: " <> show (map fst holders))

{- | A PDF of the objects given with their numbers, any numbers: a
cross-reference subsection of one entry for each object.
-}
numberedPdf :: [(Integer, BS.ByteString)] -> BS.ByteString
numberedPdf objs =
  let header = "%PDF-1.4\n"
      bodies = [showB n <> " 0 obj\n" <> o <> "\nendobj\n" | (n, o) <- objs]
      offsets = scanl (+) (BS.length header) (map BS.length bodies)
      entry n o = showB n <> " 1\n" <> TE.encodeUtf8 (T.justifyRight 10 '0' (T.pack (show o))) <> " 00000 n \n"
   in header
        <> BS.concat bodies
        <> "xref\n0 1\n0000000000 65535 f \n"
        <> BS.concat (zipWith entry (map fst objs) offsets)
        <> "trailer\n<< /Size "
        <> showB (maximum (map fst objs) + 1)
        <> " /Root 1 0 R >>\nstartxref\n"
        <> showB (toInteger (last offsets))
        <> "\n%%EOF\n"
  where
    showB :: (Show a) => a -> BS.ByteString
    showB = TE.encodeUtf8 . T.pack . show

{- | A PDF of one page of 200 by 100 pt whose Resources and content are
given, with further numbered objects from 5.
-}
streamPdf :: BS.ByteString -> BS.ByteString -> [(Integer, BS.ByteString)] -> BS.ByteString
streamPdf resources content extra =
  numberedPdf
    ( [ (1, "<< /Type /Catalog /Pages 2 0 R >>"),
        (2, "<< /Type /Pages /Kids [3 0 R] /Count 1 >>"),
        (3, "<< /Type /Page /Parent 2 0 R /MediaBox [0 0 200 100] /Resources " <> resources <> " /Contents 4 0 R >>"),
        (4, "<< /Length " <> TE.encodeUtf8 (T.pack (show (BS.length content))) <> " >>\nstream\n" <> content <> "\nendstream")
      ]
        <> extra
    )

-- | 'pdfWith' in the developer profile with the figures drawn in the swatch C0 M100 Y100 K0 (root ADR 0403).
colorPdfWith :: T.Text -> [(FilePath, BS.ByteString)] -> IO ([DiagnosticCode], Maybe BS.ByteString, [T.Text])
colorPdfWith source files = withSystemTempDirectory "golem-figure-color" $ \tmp -> do
  writeProject tmp (miniManifest <> "\n[targets.html]\n\n[targets.epub]\n") (figStyle horizontalStyle <> "color = \"accent\"\n[color.swatches.accent]\ncmyk = [0, 100, 100, 0]\n") source files
  r <- build (defaultOptions tmp) {optTargets = Just [TargetPdf], optFonts = fakeProvider, optProfile = Dev}
  pdf <- case filter (".pdf" `isSuffixOf`) (brWritten r) of
    [p] -> Just <$> BS.readFile p
    _ -> pure Nothing
  let errs = filter isError (brDiagnostics r)
  pure (map diagCode errs, pdf, map diagMessage errs)

-- | The PDF of a one-chapter project with files, or the error codes.
pdfWith :: Profile -> T.Text -> [(FilePath, BS.ByteString)] -> IO ([DiagnosticCode], Maybe BS.ByteString, [T.Text])
pdfWith profile source files = withSystemTempDirectory "golem-svg" $ \tmp -> do
  writeProject tmp (miniManifest <> "\n[targets.html]\n\n[targets.epub]\n") (figStyle horizontalStyle) source files
  r <- build (defaultOptions tmp) {optTargets = Just [TargetPdf], optFonts = fakeProvider, optProfile = profile}
  pdf <- case filter (".pdf" `isSuffixOf`) (brWritten r) of
    [p] -> Just <$> BS.readFile p
    _ -> pure Nothing
  let errs = filter isError (brDiagnostics r)
  pure (map diagCode errs, pdf, map diagMessage errs)

{- | Nine markers, each a path of 20 vertices whose marker-mid is the marker
below; what is given goes first (the security audit of 2026-10-24, C7).
-}
fanMarkers :: BS.ByteString -> BS.ByteString
fanMarkers before =
  "<svg xmlns=\"http://www.w3.org/2000/svg\" width=\"10\" height=\"10\">"
    <> before
    <> "<defs>"
    <> BS.concat [marker k | k <- [1 .. 9 :: Int]]
    <> "</defs><path d=\""
    <> pathD
    <> "\" marker-mid=\"url(#m9)\" stroke=\"#000\"/></svg>"
  where
    showB = TE.encodeUtf8 . T.pack . show :: Int -> BS.ByteString
    pathD = "M0 0" <> BS.concat [" L" <> showB i <> " 0" | i <- [1 .. 19]]
    marker k =
      "<marker id=\"m"
        <> showB k
        <> "\" markerWidth=\"1\" markerHeight=\"1\"><path d=\""
        <> pathD
        <> "\" stroke=\"#000\""
        <> (if k > 1 then " marker-mid=\"url(#m" <> showB (k - 1) <> ")\"" else "")
        <> "/></marker>"

-- | The segments the markers of 'fanMarkers' draw: 20 of each and 18 of the one below, m9 placed 18 times.
fanSegments :: Integer
fanSegments = 18 * (iterate (\below -> 20 + 18 * below) 20 !! 8)

-- | An SVG whose markers a and b place each other, the drawing placing a; what is given goes first.
markerSvg :: BS.ByteString -> BS.ByteString
markerSvg before =
  "<svg xmlns=\"http://www.w3.org/2000/svg\" width=\"10\" height=\"10\">\n<defs><marker id=\"a\"><path d=\"M0 0 L1 1\" marker-end=\"url(#b)\"/></marker><marker id=\"b\"><path d=\"M0 0 L1 1\" marker-end=\"url(#a)\"/></marker></defs>"
    <> before
    <> "<path d=\"M0 0 L10 0\" marker-end=\"url(#a)\"/></svg>"

svgFigureTests :: [TestTree]
svgFigureTests =
  [ testCase "an SVG figure fills the measure, its height in the proportion of its root, as one Form XObject" $ do
      (_, pl) <- layoutOk horizontal24 "@figure images/f.svg alt=\"t\"\n  キャプション。\n" [("images/f.svg", redSvg)]
      (_, pf, _, _) <- theFigure pl
      (pfAlong pf, pfAcross pf) @?= (240 * pt, 120 * pt)
      (codes, pdf, _) <- pdfWith Dev "@figure images/f.svg alt=\"t\"\n" [("images/f.svg", redSvg)]
      codes @?= []
      bytes <- maybe (assertFailure "no PDF") pure pdf
      count "/Subtype /Form" bytes @?= 1
      count "DeviceRGB" bytes @?= 0,
    testCase "the paint of an SVG reaches the PDF: sRGB sc and SC, caps, joins and the even-odd rule" $ do
      let svg = "<svg xmlns=\"http://www.w3.org/2000/svg\" width=\"10\" height=\"10\"><path d=\"M0 0 L10 10\" fill=\"none\" stroke=\"#ff0000\" stroke-linecap=\"round\" stroke-linejoin=\"bevel\"/><rect width=\"5\" height=\"5\" fill=\"#00ff00\" fill-rule=\"evenodd\" stroke=\"#0000ff\" stroke-linecap=\"square\" stroke-linejoin=\"round\"/></svg>"
      (codes, pdf, _) <- pdfWith Dev "@figure images/p.svg alt=\"t\"\n" [("images/p.svg", svg)]
      codes @?= []
      streams <- maybe (assertFailure "no PDF") inflateAll pdf
      let content = BS.concat streams
      -- stroke colour, width 1, cap (round 1, square 2), join (bevel 2, round 1), miter limit 4, no dash
      assertBool (show content) ("1 0 0 SC 1 w 1 J 2 j 4 M [] 0 d\n0 0 m\n10 10 l\nS\n" `BS.isInfixOf` content)
      assertBool (show content) ("0 1 0 sc\n0 0 1 SC 1 w 2 J 1 j 4 M [] 0 d\n" `BS.isInfixOf` content)
      assertBool (show content) ("h\nB*\n" `BS.isInfixOf` content),
    testCase "two builds of an SVG figure give the same bytes" $ do
      (_, a, _) <- pdfWith Dev "@figure images/f.svg alt=\"t\"\n" [("images/f.svg", redSvg)]
      (_, b, _) <- pdfWith Dev "@figure images/f.svg alt=\"t\"\n" [("images/f.svg", redSvg)]
      assertBool "same" (a == b && isJust a),
    testCase "a gradient is G08011 and no PDF is written, in dev and prod; a broken SVG is G08010" $ do
      forM_ [Dev, Prod] $ \profile -> do
        (codes, pdf, msgs) <- pdfWith profile "@figure images/g.svg alt=\"t\"\n" [("images/g.svg", "<svg xmlns=\"http://www.w3.org/2000/svg\" width=\"10\" height=\"10\"><linearGradient id=\"g\"/></svg>")]
        (codes, pdf, msgs) @?= ([DiagnosticCode "G08011"], Nothing, ["SVG の図版に扱えないものがあります: images/g.svg:1:64（linearGradient）"])
      (codes, _, msgs) <- pdfWith Dev "@figure images/b.svg alt=\"t\"\n" [("images/b.svg", "<svg")]
      (codes, msgs) @?= ([DiagnosticCode "G08010"], ["図版を PDF に置けません: images/b.svg（開始のタグが壊れています: svg）"]),
    testCase "root ADR 0547 I2: an SVG without a size, or with a number of its size out of range, is G08137, and no PDF is written"
      $ forM_
        [ ("<svg xmlns=\"http://www.w3.org/2000/svg\"/>", "SVG の大きさがありません"),
          ("<svg xmlns=\"http://www.w3.org/2000/svg\" width=\"1e9999\" height=\"10\"/>", "大きさの数が大きすぎます"),
          ("<svg xmlns=\"http://www.w3.org/2000/svg\" width=\"1e-10\" height=\"1\"/>", "大きさの数が小さすぎます")
        ]
      $ \(svg, why) -> do
        (codes, pdf, msgs) <- pdfWith Dev "@figure images/n.svg alt=\"t\"\n" [("images/n.svg", svg)]
        (codes, pdf, msgs) @?= ([DiagnosticCode "G08137"], Nothing, ["図版を PDF に置けません: images/n.svg（" <> why <> "）"]),
    testCase "text is G08011, asking for outlines" $ do
      (codes, _, msgs) <- pdfWith Dev "@figure images/t.svg alt=\"t\"\n" [("images/t.svg", "<svg xmlns=\"http://www.w3.org/2000/svg\" width=\"10\" height=\"10\">\n<text>a</text><use/></svg>")]
      codes @?= [DiagnosticCode "G08011"]
      msgs @?= ["SVG の図版に扱えないものがあります: images/t.svg:2:1（text: 文字は輪郭にして書き出してください）ほか 1 件"],
    testCase "G08016: two markers that place each other, at the first reference, not G08011 (docs/adr ADR 0054)" $ do
      (codes, pdf, msgs) <- pdfWith Dev "@figure images/m.svg alt=\"t\"\n" [("images/m.svg", markerSvg "")]
      (codes, pdf) @?= ([DiagnosticCode "G08016"], Nothing)
      msgs @?= ["SVG の図版の marker が循環しています: images/m.svg:2:22（b）ほか 1 件"],
    testCase "G08017: a chain of 10 markers, not G08011 (docs/adr ADR 0054)" $ do
      let chain =
            "<svg xmlns=\"http://www.w3.org/2000/svg\" width=\"10\" height=\"10\"><defs><marker id=\"c1\"><path d=\"M0 0 L1 1\" stroke=\"#000\"/></marker>"
              <> BS.concat ["<marker id=\"c" <> showB k <> "\"><path d=\"M0 0 L1 0\" stroke=\"#000\" marker-end=\"url(#c" <> showB (k - 1) <> ")\"/></marker>" | k <- [2 .. 10]]
              <> "</defs><path d=\"M0 0 L10 0\" stroke=\"#000\" marker-end=\"url(#c10)\"/></svg>"
          showB = TE.encodeUtf8 . T.pack . show :: Int -> BS.ByteString
      (codes, pdf, msgs) <- pdfWith Dev "@figure images/c.svg alt=\"t\"\n" [("images/c.svg", chain)]
      (codes, pdf) @?= ([DiagnosticCode "G08017"], Nothing)
      msgs @?= ["SVG の図版の marker の入れ子が 9 段を超えます: images/c.svg:1:146（c1）"],
    testCase "text and a cycle of markers are G08011 and G08016, in this order, and no PDF is written (docs/adr ADR 0054)" $ do
      (codes, pdf, _) <- pdfWith Dev "@figure images/m.svg alt=\"t\"\n" [("images/m.svg", markerSvg "<text>a</text>")]
      (codes, pdf) @?= ([DiagnosticCode "G08011", DiagnosticCode "G08016"], Nothing),
    testCase "one problem that is not text is G08011 without the request for outlines and without ほか" $ do
      (codes, _, msgs) <- pdfWith Dev "@figure images/g.svg alt=\"t\"\n" [("images/g.svg", "<svg xmlns=\"http://www.w3.org/2000/svg\" width=\"10\" height=\"10\">\n  <use/></svg>")]
      codes @?= [DiagnosticCode "G08011"]
      msgs @?= ["SVG の図版に扱えないものがあります: images/g.svg:2:3（use）"],
    testCase "an arc of a radius of 1e-9999 is one G08011, d（読めない数）, and no PDF is written (docs/adr ADR 0083)" $ do
      let arc = "<svg xmlns=\"http://www.w3.org/2000/svg\" width=\"10\" height=\"10\">\n<path d=\"M0 0 A 1e-9999 1e-9999 0 0 1 10 0\" stroke=\"#000\" fill=\"none\"/></svg>"
      (codes, pdf, msgs) <- pdfWith Dev "@figure images/a.svg alt=\"t\"\n" [("images/a.svg", arc)]
      (codes, pdf) @?= ([DiagnosticCode "G08011"], Nothing)
      msgs @?= ["SVG の図版に扱えないものがあります: images/a.svg:2:7（d（読めない数））"],
    testCase "G08101: markers that draw more than 1,000,000 segments, with the path and the count, and no PDF is written (docs/adr ADR 0084)" $ do
      (codes, pdf, msgs) <- pdfWith Dev "@figure images/f.svg alt=\"t\"\n" [("images/f.svg", fanMarkers "")]
      (codes, pdf) @?= ([DiagnosticCode "G08101"], Nothing)
      msgs @?= ["SVG の図版の marker が描くパスの区間が 1000000 を超えます: images/f.svg（" <> T.pack (show fanSegments) <> "）"],
    testCase "text and markers over the limit are G08011 and G08101, in this order (docs/adr ADR 0084)" $ do
      (codes, pdf, _) <- pdfWith Dev "@figure images/f.svg alt=\"t\"\n" [("images/f.svg", fanMarkers "<text>a</text>")]
      (codes, pdf) @?= ([DiagnosticCode "G08011", DiagnosticCode "G08101"], Nothing),
    testCase "HTML and EPUB place an SVG with text as it is, or its web image" $ withSystemTempDirectory "golem-svg" $ \tmp -> do
      BS.writeFile (tmp </> "manifest.toml") (miniManifest <> "\n[targets.html]\n\n[targets.epub]\n")
      BS.writeFile (tmp </> "style.toml") (figStyle horizontalStyle)
      BS.writeFile (tmp </> "a.gm") "@figure images/t.svg alt=\"t\"\n\n@figure images/u.svg web=images/u.png alt=\"u\"\n"
      createDirectoryIfMissing True (tmp </> "images")
      BS.writeFile (tmp </> "images/t.svg") "<svg xmlns=\"http://www.w3.org/2000/svg\" width=\"10\" height=\"10\"><text>a</text></svg>"
      BS.writeFile (tmp </> "images/u.svg") "<svg xmlns=\"http://www.w3.org/2000/svg\" width=\"10\" height=\"10\"><text>b</text></svg>"
      BS.writeFile (tmp </> "images/u.png") (png False)
      r <- build (defaultOptions tmp) {optTargets = Just [TargetHtml, TargetEpub]}
      brDiagnostics r @?= []
      page <- BS.readFile (tmp </> "build/html/a.html")
      assertBool "t.svg" ("src=\"images/t.svg\"" `BS.isInfixOf` page)
      assertBool "u.png" ("src=\"images/u.png\"" `BS.isInfixOf` page)
  ]

-- | A build of a one-chapter project with files to the targets: the errors (code, message, line of the span) and the files under build.
activeBuild :: Profile -> [Target] -> T.Text -> [(FilePath, BS.ByteString)] -> IO ([(DiagnosticCode, T.Text)], [Diagnostic], Bool, Bool, Bool)
activeBuild profile targets source files = withSystemTempDirectory "golem-active" $ \tmp -> do
  writeProject tmp (miniManifest <> "\n[targets.html]\n\n[targets.epub]\n") (figStyle horizontalStyle) source files
  r <- build (defaultOptions tmp) {optTargets = Just targets, optFonts = fakeProvider, optProfile = profile}
  html <- doesDirectoryExist (tmp </> "build/html")
  epub <- doesDirectoryExist (tmp </> "build/epub")
  let errs = filter isError (brDiagnostics r)
  pure ([(diagCode d, diagMessage d) | d <- errs], errs, html, epub, any (".pdf" `isSuffixOf`) (brWritten r))

scriptSvg :: BS.ByteString
scriptSvg = "<svg xmlns=\"http://www.w3.org/2000/svg\" width=\"10\" height=\"10\">\n<script/></svg>"

-- | The SVG of the CLI probe of the security audit of 2026-11-05 (V-02).
auditSvg :: BS.ByteString
auditSvg = "<?xml-stylesheet type=\"text/css\" href=\"https://example.invalid/a.css\"?><svg xmlns=\"http://www.w3.org/2000/svg\" width=\"10\" height=\"10\"><rect width=\"10\" height=\"10\" fill=\"url(https://example.invalid/a#g)\"/></svg>"

activeContentTests :: [TestTree]
activeContentTests =
  [ testCase "an SVG figure with a script is G08014 for HTML and for EPUB, in dev and prod, and neither is written" $
      forM_ [Dev, Prod] $ \profile -> forM_ [TargetHtml, TargetEpub] $ \t -> do
        (errs, _, html, epub, _) <- activeBuild profile [t] "@figure images/s.svg alt=\"t\"\n" [("images/s.svg", scriptSvg)]
        errs @?= [(DiagnosticCode "G08014", "SVG の図版に、HTML と EPUB に写せない動的なコンテンツがあります: images/s.svg:2:1（script）")]
        (html, epub) @?= (False, False),
    testCase "the web SVG of a PNG figure is checked for HTML" $ do
      (errs, _, html, _, _) <- activeBuild Dev [TargetHtml] "@figure images/f.png web=images/s.svg alt=\"t\"\n" [("images/f.png", png False), ("images/s.svg", scriptSvg)]
      map fst errs @?= [DiagnosticCode "G08014"]
      html @?= False,
    testCase "root ADR 0547 I2: a broken SVG is G08010 for HTML, as for the PDF, and HTML is not written" $ do
      (errs, _, html, _, _) <- activeBuild Dev [TargetHtml] "@figure images/b.svg alt=\"t\"\n" [("images/b.svg", "<svg")]
      (errs, html) @?= ([(DiagnosticCode "G08010", "SVG の図版を読めません: images/b.svg（開始のタグが壊れています: svg）")], False)
      (errs2, _, _, _, _) <- activeBuild Dev [TargetHtml] "@figure images/s.svg alt=\"t\"\n" [("images/s.svg", "<svg xmlns=\"http://www.w3.org/2000/svg\" width=\"10\" height=\"10\"><rect onclick=\"\"/><script/></svg>")]
      map snd errs2 @?= ["SVG の図版に、HTML と EPUB に写せない動的なコンテンツがあります: images/s.svg:1:70（onclick）ほか 1 件"],
    testCase "two @figure of one SVG, one in a list, give one G08014 each, at their blocks" $ do
      (errs, ds, _, _, _) <- activeBuild Dev [TargetHtml] "@figure images/s.svg alt=\"t\"\n\n- 項目\n\n  @figure images/s.svg alt=\"u\"\n" [("images/s.svg", scriptSvg)]
      map fst errs @?= [DiagnosticCode "G08014", DiagnosticCode "G08014"]
      length (nubOrd (map diagSpan ds)) @?= 2,
    testCase "the PDF and plain text are still written when HTML has G08014" $ do
      (errs, _, html, _, pdf) <- activeBuild Dev [TargetHtml, TargetPdf] "@figure images/f.png web=images/s.svg alt=\"t\"\n" [("images/f.png", png False), ("images/s.svg", scriptSvg)]
      map fst errs @?= [DiagnosticCode "G08014"]
      (html, pdf) @?= (False, True),
    testCase "an SVG figure with xml-stylesheet and a url() in fill is G08014 for HTML and for EPUB, and neither is written (docs/adr/0158)" $
      forM_ [TargetHtml, TargetEpub] $ \t -> do
        (errs, _, html, epub, _) <- activeBuild Dev [t] "@figure images/s.svg alt=\"t\"\n" [("images/s.svg", auditSvg)]
        errs @?= [(DiagnosticCode "G08014", "SVG の図版に、HTML と EPUB に写せない動的なコンテンツがあります: images/s.svg:1:1（xml-stylesheet）ほか 1 件")]
        (html, epub) @?= (False, False),
    testCase "processing instructions do not change the PDF of an SVG figure (docs/adr/0158)" $ do
      let withInstructions = "<?xml-stylesheet href=\"a.css\"?>" <> BS.take 65 redSvg <> "<?pi x?>" <> BS.drop 65 redSvg
      (codes, plain, _) <- pdfWith Dev "@figure images/f.svg alt=\"t\"\n" [("images/f.svg", redSvg)]
      (codes', with, _) <- pdfWith Dev "@figure images/f.svg alt=\"t\"\n" [("images/f.svg", withInstructions)]
      (codes, codes') @?= ([], [])
      assertBool "a PDF" (isJust plain)
      with @?= plain,
    testCase "an SVG that passes is copied byte for byte, with text and @font-face" $ withSystemTempDirectory "golem-active" $ \tmp -> do
      let ok = "<svg xmlns=\"http://www.w3.org/2000/svg\" width=\"10\" height=\"10\"><style>@font-face { font-family: a }</style><use href=\"#a\"/><text>a</text></svg>"
      BS.writeFile (tmp </> "manifest.toml") (miniManifest <> "\n[targets.html]\n\n[targets.epub]\n")
      BS.writeFile (tmp </> "style.toml") (figStyle horizontalStyle)
      BS.writeFile (tmp </> "a.gm") "@figure images/t.svg alt=\"t\"\n"
      createDirectoryIfMissing True (tmp </> "images")
      BS.writeFile (tmp </> "images/t.svg") ok
      r <- build (defaultOptions tmp) {optTargets = Just [TargetHtml, TargetEpub]}
      brDiagnostics r @?= []
      copied <- BS.readFile (tmp </> "build/html/images/t.svg")
      copied @?= ok
  ]

-- ------------------------------------------------------------------ golem-driver ADR 0034

-- | An SVG of w by h with an unpainted frame.
boxSvg :: Int -> Int -> BS.ByteString
boxSvg w h = TE.encodeUtf8 (T.pack ("<svg xmlns=\"http://www.w3.org/2000/svg\" width=\"" <> show w <> "\" height=\"" <> show h <> "\"><rect width=\"" <> show w <> "\" height=\"" <> show h <> "\" fill=\"none\"/></svg>"))

-- | The images of these tests: wide (3:1), tall (1:3) and square.
boxes :: [(FilePath, BS.ByteString)]
boxes = [("images/wide.svg", boxSvg 300 100), ("images/tall.svg", boxSvg 100 300), ("images/square.svg", boxSvg 100 100)]

-- | A figure of one of 'boxes', with more arguments and a caption (none when empty).
fig :: T.Text -> T.Text -> T.Text -> T.Text
fig name extra caption = "@figure images/" <> name <> ".svg alt=\"t\"" <> extra <> "\n" <> (if T.null caption then "" else "  " <> caption <> "\n") <> "\n"

tshow :: Int -> T.Text
tshow = T.pack . show

{- | A page of 300 by 400 pt: 10pt on a 15pt pitch, the writing mode, the
binding, the characters of a column, the lines, the columns (10pt
apart), and the top and gutter of the type area in pt. The captions are
at the start of their lines (root ADR 0645), as these tests measure them.
-}
pageStyle :: T.Text -> T.Text -> Int -> Int -> Int -> Int -> Int -> BS.ByteString
pageStyle mode binding chars lines' cols top gutter =
  (<> "caption-align = \"start\"\n") . figStyle . TE.encodeUtf8 . T.concat $
    [ "[page]\nsize = { width = \"300pt\", height = \"400pt\" }\nbinding = \"",
      binding,
      "\"\nwriting-mode = \"",
      mode,
      "\"\n\n[page.grid]\nfont-size = \"10pt\"\ncharacters = ",
      tshow chars,
      "\nlines = ",
      tshow lines',
      "\nline-pitch = \"15pt\"\ncolumns = ",
      tshow cols,
      if cols > 1 then "\ncolumn-gap = \"10pt\"" else "",
      "\nposition = { top = \"",
      tshow top,
      "pt\", gutter = \"",
      tshow gutter,
      "pt\" }\n"
    ]

-- | Vertical, 24 characters (240pt) and 10 lines (145pt), the type area from the top.
vertical10 :: Int -> BS.ByteString
vertical10 top = pageStyle "vertical" "right" 24 10 1 top 40

-- | Horizontal, 24 characters (240pt) and 20 lines (295pt), with the binding and the gutter.
horizontal20 :: T.Text -> Int -> BS.ByteString
horizontal20 binding = pageStyle "horizontal" binding 24 20 1 20

-- | Every figure of a layout: its figure, its page and its first grid line, in the order of the pages.
figuresIn :: PdfLayout -> [(PlacedFigure, PageOut, Int)]
figuresIn pl =
  [ (pf, p, slot)
  | p <- gridPages pl,
    (slot, s) <- poSlots p,
    fid <- case s of
      SFigure f -> [f]
      SWrapped f -> [f]
      SPageFigure f -> [f]
      _ -> [],
    Just pf <- [Map.lookup fid (plFigures pl)]
  ]

-- | The column of a page.
columnOf :: PageGeometry -> PageOut -> Rect
columnOf geom p = columnsFor geom (poNumber p) !! poColumn p

-- | The rectangle of the image of each figure, with its column.
placedRects :: PageGeometry -> PdfLayout -> [(Rect, Rect)]
placedRects geom pl = [(figureRectAt geom (poNumber p) col (fromIntegral slot * pgLinePitch geom) pf, col) | (pf, p, slot) <- figuresIn pl, let col = columnOf geom p]

inside :: Rect -> Rect -> Bool
inside (Rect x y w h) (Rect cx cy cw ch) = x >= cx && y >= cy && x + w <= cx + cw && y + h <= cy + ch

notices :: T.Text -> PdfLayout -> [Diagnostic]
notices code pl = [d | d <- plNotices pl, diagCode d == DiagnosticCode code]

-- | The text of a line of a caption.
captionText :: Line -> T.Text
captionText l = T.concat [bcText c | Box _ c <- lineItems l]

-- | The byte offsets of the @figure blocks of a source.
figureOffsets :: T.Text -> [Int]
figureOffsets = offsetsIn "@figure"

-- | The start of the turn of a rectangle as the content stream writes it: "q a b c d e f cm".
turnPrefix :: Turn -> Rect -> BS.ByteString
turnPrefix t r = fst (BS.breakSubstring "\n" (BL.toStrict (B.toLazyByteString (markWithCarrier Written Map.empty Map.empty Map.empty Map.empty Map.empty (Turned t r [])))))

-- | The view of golem preflight of a one-chapter project.
viewOf :: BS.ByteString -> T.Text -> [(FilePath, BS.ByteString)] -> IO View
viewOf style source files = withSystemTempDirectory "golem-fit" $ \tmp -> do
  writeProject tmp miniManifest style source files
  p <- preflight (defaultPreflightOptions tmp) {poFonts = fakeProvider}
  maybe (assertFailure (show (prDiagnostics p))) pure (prView p)

-- | The diagnostics and outputs of a build with more manifest lines.
notifiedWith :: BS.ByteString -> BS.ByteString -> T.Text -> (BuildOptions -> BuildOptions) -> IO Notified
notifiedWith manifestExtra style source =
  buildNotified ([("manifest.toml", miniManifest <> manifestExtra), ("style.toml", withBodyFont style), ("a.gm", TE.encodeUtf8 source)] <> fakeFontFiles <> boxes)

fitFigureTests :: [TestTree]
fitFigureTests =
  [ testGroup
      "the size: within the measure and the depth of the column"
      [ testCase "Golem ADR 0352 I1/I2: real fonts change caption breaks and the fitted image size" $ do
          (sans, serif) <- realLatinFonts
          let style = pageStyle "horizontal" "left" 12 4 1 20 20 <> "\n[fonts.body]\nlatin = \"fonts/latin.otf\"\n\n[fonts.caption]\nlatin = \"fonts/latin.otf\"\n\n[paragraph-styles.caption]\nfont = \"caption\"\n"
              observe font mAdvance captionLength = do
                r <- layoutMiniFonts realProvider miniManifest style (fig "tall" "" (T.replicate captionLength "M")) (boxes <> [("fonts/latin.otf", font)])
                case r of
                  Left ds -> assertFailure (show ds) >> pure ([], 0, 0, 0, 0)
                  Right (_, pl) -> do
                    (pf, _, _) <- single (figuresIn pl)
                    let advances = [w | line <- pfCaption pf, Box w c <- lineItems (ptLine line), bcText c == "M"]
                    nubOrd advances @?= [mAdvance]
                    pure (map (captionText . ptLine) (pfCaption pf), pfCaptionSpan pf, pfImageLines pf, pfAlong pf, pfAcross pf)
          actual <- sequence [observe sans 476447 12, observe serif 591135 12]
          let sansExpected = (["F1\x3000MMMMMMMMMMMM"], 1, 3, 15 * pt, 45 * pt)
              serifExpected = (["F1\x3000MMMMMMMMM", "MMM"], 2, 2, 10 * pt, 30 * pt)
          actual @?= [sansExpected, serifExpected]
          boundary <- mapM (observe serif 591135) [10, 11, 12]
          boundary
            @?= [ (["F1\x3000MMMMMMMMMM"], 1, 3, 15 * pt, 45 * pt),
                  (["F1\x3000MMMMMMMMMMM"], 1, 3, 15 * pt, 45 * pt),
                  serifExpected
                ],
        testCase "Golem ADR 0352 I1/I2: the same numbered real-font caption either leaves one image line or gives G07038" $ do
          (sans, serif) <- realLatinFonts
          let probe font capacity = do
                let style = pageStyle "horizontal" "left" 12 capacity 1 20 20 <> "\n[fonts.body]\nlatin = \"fonts/latin.otf\"\n\n[fonts.caption]\nlatin = \"fonts/latin.otf\"\n\n[paragraph-styles.caption]\nfont = \"caption\"\n"
                result <- layoutMiniFonts realProvider miniManifest style (fig "tall" "" (T.replicate 12 "M")) (boxes <> [("fonts/latin.otf", font)])
                pure (either (Left . map diagCode) (Right . map (\(pf, _, _) -> (pfCaptionSpan pf, pfImageLines pf, pfAlong pf, pfAcross pf)) . figuresIn . snd) result)
              full = Left [DiagnosticCode "G07038"]
          mapM (probe sans) [1, 2] >>= (@?= [full, Right [(1, 1, 5 * pt, 15 * pt)]])
          mapM (probe serif) [1, 2, 3] >>= (@?= [full, full, Right [(2, 1, 5 * pt, 15 * pt)]]),
        testCase "Golem ADR 0352 I2: the Lean captioned fit fixture has the same rounded dimensions" $
          fitFigure 3 (240 * pt) 10 (15 * pt) (10 * pt) (Just 1) @?= (45 * pt, 135 * pt, True),
        testCase "without a caption a figure is as deep as the column: (L - 1) p + h, its height in proportion" $
          fitFigure 3 (240 * pt) 10 (15 * pt) (10 * pt) Nothing @?= (Sp (floor (145 * unSp pt % 3)), 145 * pt, True),
        testCase "a figure that fits keeps the measure" $
          fitFigure (1 / 3) (240 * pt) 10 (15 * pt) (10 * pt) Nothing @?= (240 * pt, 80 * pt, False),
        testCase "vertical: a wide figure with only its number is as deep as the lines the number leaves, its height in proportion (root ADR 0495 I3)" $ do
          (geom, pl) <- layoutOk (vertical10 60) (fig "wide" "" "") boxes
          (pf, p, slot) <- single (figuresIn pl)
          pfCaptionSpan pf @?= 1
          pfAcross pf @?= 9 * 15 * pt
          pfAlong pf @?= Sp (floor (fromInteger (unSp (pfAcross pf)) * 100 / 300 :: Rational))
          pfFullAlong pf @?= 240 * pt
          assertBool "inside the column" (inside (figureRectAt geom (poNumber p) (columnOf geom p) (fromIntegral slot * pgLinePitch geom) pf) (columnOf geom p)),
        testCase "vertical: with a caption, the image takes the lines the caption leaves" $ do
          (geom, pl) <- layoutOk (vertical10 60) (fig "wide" "" "キャプション。") boxes
          (pf, _, slot) <- single (figuresIn pl)
          let s = pfCaptionSpan pf
          assertBool "a caption" (s > 0)
          pfImageLines pf @?= 10 - s
          pfAcross pf @?= fromIntegral (10 - s) * pgLinePitch geom
          assertBool "the caption in the column" (slot + pfImageLines pf + pfCaptionSpan pf <= 10),
        testCase "vertical: a tall figure (2 by 3) that fits keeps the measure" $ do
          img <- tinyImage
          (_, pl) <- layoutOk (pageStyle "vertical" "right" 24 12 1 60 40) "@figure images/tiny.jpg alt=\"t\"\n" img
          (pf, _, _) <- single (figuresIn pl)
          pfAlong pf @?= 240 * pt,
        testCase "horizontal: a tall figure is as deep as the type area and does not go below the column" $ do
          (geom, pl) <- layoutOk (horizontal20 "left" 20) (fig "tall" "" "") boxes
          (r, col) <- single (placedRects geom pl)
          (pf, _, _) <- single (figuresIn pl)
          pfAcross pf @?= 19 * 15 * pt
          assertBool "not below the column" (rectY r >= rectY col),
        testCase "horizontal: a wide figure keeps the measure" $ do
          (_, pl) <- layoutOk (horizontal20 "left" 20) (fig "wide" "" "") boxes
          (pf, _, _) <- single (figuresIn pl)
          pfAlong pf @?= 240 * pt,
        testCase "vertical, two columns: a wide figure in the second column is inside it" $ do
          (geom, pl) <- layoutOk (pageStyle "vertical" "right" 12 10 2 75 40) (fig "wide" "" "" <> fig "wide" "" "") boxes
          map (\(_, p, _) -> poColumn p) (figuresIn pl) @?= [0, 1]
          forM_ (placedRects geom pl) $ \(r, col) -> assertBool (show (r, col)) (inside r col),
        testCase "a fitted figure after text that leaves too few lines goes to the top of the next page" $ do
          (geom, pl) <- layoutOk (vertical10 60) ("あ\n\n" <> fig "wide" "" "") boxes
          (_, p, slot) <- single (figuresIn pl)
          (poNumber p, slot) @?= (2, 0)
          forM_ (placedRects geom pl) $ \(r, col) -> assertBool (show (r, col)) (inside r col)
      ],
    testGroup
      "the side: to the edge nearer the edge of the paper"
      [ testCase "vertical, the head margin smaller: to the top, on odd and even pages" $ do
          (geom, pl) <- layoutOk (vertical10 60) (fig "wide" "" "" <> fig "wide" "" "") boxes
          [rectY r + rectH r - (rectY col + rectH col) | (r, col) <- placedRects geom pl] @?= [0, 0],
        testCase "vertical, the head margin larger: to the bottom" $ do
          (geom, pl) <- layoutOk (vertical10 100) (fig "wide" "" "" <> fig "wide" "" "") boxes
          [rectY r - rectY col | (r, col) <- placedRects geom pl] @?= [0, 0],
        testCase "horizontal, bound on the left, the gutter smaller: odd pages to the left, even pages to the right" $ do
          (geom, pl) <- layoutOk (horizontal20 "left" 20) (fig "tall" "" "" <> fig "tall" "" "") boxes
          sides (placedRects geom pl) @?= ["left", "right"],
        testCase "horizontal, bound on the left, the gutter larger: odd pages to the right, even pages to the left" $ do
          (geom, pl) <- layoutOk (horizontal20 "left" 40) (fig "tall" "" "" <> fig "tall" "" "") boxes
          sides (placedRects geom pl) @?= ["right", "left"],
        testCase "horizontal, bound on the right: the sides change places" $ do
          (geom, pl) <- layoutOk (horizontal20 "right" 20) (fig "tall" "" "" <> fig "tall" "" "") boxes
          sides (placedRects geom pl) @?= ["right", "left"]
          (geom', pl') <- layoutOk (horizontal20 "right" 40) (fig "tall" "" "" <> fig "tall" "" "") boxes
          sides (placedRects geom' pl') @?= ["left", "right"],
        testCase "the same margins: to the start of the line" $ do
          (geom, pl) <- layoutOk (horizontal20 "left" 30) (fig "tall" "" "" <> fig "tall" "" "") boxes
          sides (placedRects geom pl) @?= ["left", "left"]
          (geom', pl') <- layoutOk (vertical10 80) (fig "wide" "" "" <> fig "wide" "" "") boxes
          [rectY r + rectH r - (rectY col + rectH col) | (r, col) <- placedRects geom' pl'] @?= [0, 0],
        testCase "two columns: the left column to the left, the right to the right; the upper to the top, the lower to the bottom" $ do
          (geom, pl) <- layoutOk (pageStyle "horizontal" "left" 12 20 2 20 25) (fig "tall" "" "" <> fig "tall" "" "") boxes
          sides (placedRects geom pl) @?= ["left", "right"]
          (geom', pl') <- layoutOk (pageStyle "vertical" "right" 12 10 2 75 40) (fig "wide" "" "" <> fig "wide" "" "") boxes
          case placedRects geom' pl' of
            [(r1, c1), (r2, c2)] -> do
              rectY r1 + rectH r1 @?= rectY c1 + rectH c1
              rectY r2 @?= rectY c2
            other -> assertFailure (show other),
        testCase "the caption starts at the start of the line of the column" $ do
          v <- viewOf (horizontal20 "left" 40) (fig "tall" "" "キャプション。") boxes
          (geom, _) <- layoutOk (horizontal20 "left" 40) (fig "tall" "" "キャプション。") boxes
          [rectX (lvRect l) | pv <- vwPages v, l <- pvLines pv, lvKind l == "キャプションの行"] @?= [rectX (typeAreaFor geom 1)],
        testCase "a figure that is not fitted stays where it was" $ do
          (geom, pl) <- layoutOk (horizontal20 "left" 40) (fig "wide" "" "") boxes
          (r, col) <- single (placedRects geom pl)
          (rectX r, rectW r, rectY r + rectH r) @?= (rectX col, 240 * pt, rectY col + rectH col)
      ],
    testGroup
      "the notice G07039 and the error G07038"
      [ testCase "one G07039 for each fitted figure, at the @figure, with the percentage and the hint of rotate" $ do
          let source = fig "wide" "" "" <> fig "wide" "" ""
          (_, pl) <- layoutOk (vertical10 60) source boxes
          [(diagMessage d, diagSeverity d) | d <- notices "G07039" pl] @?= replicate 2 ("図版を段に収めるため 18% に縮めました。rotate=true で回して一ページに置くと、より大きく置けます", Notice)
          map (spanStart . diagSpan) (notices "G07039" pl) @?= figureOffsets source,
        testCase "no hint when turning it would not make it larger" $ do
          (_, pl) <- layoutOk (horizontal20 "left" 20) (fig "tall" "" "") boxes
          map diagMessage (notices "G07039" pl) @?= ["図版を段に収めるため 39% に縮めました"],
        testCase "no G07039 for a figure that is not fitted" $ do
          (_, pl) <- layoutOk (horizontal20 "left" 20) (fig "wide" "" "キャプション。") boxes
          notices "G07039" pl @?= [],
        testCase "silence-notices silences G07039 and the PDF stays the same" $ do
          let source = fig "wide" "" ""
          loud <- notifiedWith "" (vertical10 60) source id
          quiet <- notifiedWith "\n[diagnostics]\nsilence-notices = [\"G07039\"]\n" (vertical10 60) source id
          length [d | d <- nDiagnostics loud, diagCode d == DiagnosticCode "G07039"] @?= 1
          [d | d <- nDiagnostics quiet, diagCode d == DiagnosticCode "G07039"] @?= []
          -- the manifests differ, and so the IDs of the PDF; the content streams are the same
          quietStreams <- maybe (assertFailure "no PDF") inflateAll (lookup pdfName (nOutputs quiet))
          loudStreams <- maybe (assertFailure "no PDF") inflateAll (lookup pdfName (nOutputs loud))
          quietStreams @?= loudStreams
          assertBool "a PDF" (isJust (lookup pdfName (nOutputs loud))),
        testCase "no hint to turn when the frame is the column turned: a square type area gives the same size" $ do
          -- 22 characters of 10pt and 15 lines of 15pt: 220pt each way, the frame as large as the column
          (_, pl) <- layoutOk (pageStyle "horizontal" "left" 22 15 1 20 20) (fig "tall" "" "") boxes
          map diagMessage (notices "G07039" pl) @?= ["図版を段に収めるため 31% に縮めました"],
        testCase "a square figure exactly as deep as the column above its number is set at full size, with no G07039" $ do
          -- 21 characters (210pt) and 15 lines: the number takes one line, 14 pitches of 15pt are left
          (_, pl) <- layoutOk (pageStyle "horizontal" "left" 21 15 1 20 20) (fig "square" "" "") boxes
          [(pfAlong pf, pfAcross pf) | (pf, _, _) <- figuresIn pl] @?= [(210 * pt, 210 * pt)]
          notices "G07039" pl @?= [],
        testCase "G07038 at the boundary: a caption one line short of the column is fitted; as deep as the column is G07038" $ do
          -- 24 characters: 22 あ and the number of the figure take one line, 23 take two, the depth of the column
          -- (no aki between the number and the ideographic space after it, golem-layout ADR 0041)
          let column k = do
                r <- layoutMini (pageStyle "horizontal" "left" 24 2 1 20 20) ("前の段落。\n\n" <> fig "wide" "" (T.replicate k "あ")) boxes
                pure (either (map (\d -> (diagCode d, diagMessage d))) (map (\d -> (diagCode d, diagMessage d)) . notices "G07039" . snd) r)
          column 22 >>= (@?= [(DiagnosticCode "G07039", "図版を段に収めるため 18% に縮めました")])
          column 23 >>= (@?= [(DiagnosticCode "G07038", "図版のキャプションが段の行数に達します（2 行。段は 2 行）")]),
        testCase "G07038: a caption as deep as the column, at the figure, in dev and prod" $ do
          let source = "前の段落。\n\n" <> fig "wide" "" (T.replicate 70 "あ")
          r <- layoutMini (pageStyle "horizontal" "left" 24 2 1 20 20) source boxes
          layoutErrors r @?= [("G07038", "図版のキャプションが段の行数に達します（3 行。段は 2 行）", FileId 1, 17, 262)]
          forM_ [Dev, Prod] $ \profile -> do
            n <- notifiedWith "" (pageStyle "horizontal" "left" 24 2 1 20 20) source (\o -> o {optTargets = Just [TargetPdf], optProfile = profile})
            [diagCode d | d <- nDiagnostics n, isError d] @?= [DiagnosticCode "G07038"]
      ],
    testCase "fitted and turned figures: parallel and sequential, and two builds, give the same bytes" $ do
      let source = "本文。\n\n" <> fig "wide" "" "キャプション。" <> fig "wide" " rotate=true" "回した図。" <> "後の本文。\n"
      a <- miniPdf fakeProvider True (vertical10 60) source boxes
      b <- miniPdf fakeProvider False (vertical10 60) source boxes
      c <- miniPdf fakeProvider True (vertical10 60) source boxes
      a @?= b
      a @?= c
      qpdfCheck a
  ]
  where
    sides rs = [if rectX r == rectX col then "left" else if rectX r + rectW r == rectX col + rectW col then "right" else "neither" :: T.Text | (r, col) <- rs]

-- ------------------------------------------------------------------ docs/adr/0190

figureWidthTests :: [TestTree]
figureWidthTests =
  [ testCase "root ADR 0548 I1, I2, I3: print checks each placement without changing the PDF" $ do
      let source = T.unlines ["@nonumber", "@figure images/gray.png width=72pt alt=\"low\"", "", "@nonumber", "@figure images/gray.png width=36pt alt=\"high\"", "", "本文。"]
          files extra = [("manifest.toml", miniManifest <> extra), ("style.toml", withBodyFont horizontalStyle), ("a.gm", TE.encodeUtf8 source), ("images/gray.png", grayPng 599 599)] <> fakeFontFiles
          imageNotices n = [d | d <- nDiagnostics n, diagCode d == DiagnosticCode "G07151"]
          targets ts opts = opts {optTargets = Just ts}
          printOnly = targets [TargetPdf]
      loud <- buildNotified (files "") printOnly
      [(diagSeverity d, lookup "ppi" (diagFacts d), lookup "limit" (diagFacts d)) | d <- imageNotices loud] @?= [(Notice, Just (FactInt 599), Just (FactInt 600))]
      assertBool "print output" (any ((".pdf" `isSuffixOf`) . fst) (nOutputs loud))
      quiet <- buildNotified (files "\n[diagnostics]\nsilence-notices = [\"G07151\"]\n") printOnly
      imageNotices quiet @?= []
      let streams n = mapM (inflateAll . snd) (filter ((".pdf" `isSuffixOf`) . fst) (nOutputs n))
      streams loud >>= \expected -> streams quiet >>= (@?= expected)
      hidden <- buildNotified (files "") (\opts -> (printOnly opts) {optNoNotices = True})
      nOutputs hidden @?= nOutputs loud
      screen <- buildNotified (files "") (targets [TargetPdfScreen])
      imageNotices screen @?= []
      assertBool "screen output" (any ((".pdf" `isSuffixOf`) . fst) (nOutputs screen))
      both <- buildNotified (files "") (targets [TargetPdf, TargetPdfScreen])
      imageNotices both @?= imageNotices loud,
    testCase "root ADR 0548 I1: color, gray and bilevel images use their own boundary" $
      forM_ [(8, 2, 300), (8, 0, 600), (1, 0, 1200)] $ \(bits, color, limit) ->
        forM_ [limit - 1, limit, limit + 1] $ \pixels -> do
          let src = "@nonumber\n@figure images/x.png width=72pt alt=\"x\"\n\n本文。\n"
              bytes = solidPng bits color pixels pixels
              files = [("manifest.toml", miniManifest), ("style.toml", withBodyFont horizontalStyle), ("a.gm", TE.encodeUtf8 src), ("images/x.png", bytes)] <> fakeFontFiles
          result <- buildNotified files (\o -> o {optTargets = Just [TargetPdf]})
          assertBool (show (map diagCode (nDiagnostics result))) (any ((".pdf" `isSuffixOf`) . fst) (nOutputs result))
          let ppis = [lookup "ppi" (diagFacts d) | d <- nDiagnostics result, diagCode d == DiagnosticCode "G07151"]
          ppis @?= [Just (FactInt (toInteger pixels)) | pixels < limit],
    testCase "root ADR 0548 I1: a frame is checked at its fitted image size" $ do
      let style = horizontalStyle <> "\n[frames.photo]\nx = \"20pt\"\ny = \"20pt\"\nwidth = \"72pt\"\nheight = \"72pt\"\nfit = \"fit-content\"\n"
          src = "@frame photo\n  @figure images/frame.png alt=\"frame\"\n\n本文。\n"
          files = [("manifest.toml", miniManifest), ("style.toml", withBodyFont style), ("a.gm", TE.encodeUtf8 src), ("images/frame.png", grayPng 599 599)] <> fakeFontFiles
      result <- buildNotified files (\o -> o {optTargets = Just [TargetPdf]})
      [lookup "ppi" (diagFacts d) | d <- nDiagnostics result, diagCode d == DiagnosticCode "G07151"] @?= [Just (FactInt 599)],
    testGroup
      "the size"
      [ testCase "horizontal: width=10zw is 10 characters along the lines, its height in proportion, with no G07039" $ do
          (_, pl) <- layoutOk (horizontal20 "left" 20) (fig "wide" " width=10zw" "") boxes
          (pf, _, _) <- single (figuresIn pl)
          (pfAlong pf, pfAcross pf) @?= (100 * pt, Sp (floor (fromInteger (unSp (100 * pt)) / 3 :: Rational)))
          notices "G07039" pl @?= [],
        testCase "vertical: width=10zw is 10 characters down the lines, its width in proportion, with no G07039" $ do
          (_, pl) <- layoutOk (vertical10 60) (fig "tall" " width=10zw" "") boxes
          (pf, _, _) <- single (figuresIn pl)
          (pfAlong pf, pfAcross pf) @?= (100 * pt, Sp (floor (fromInteger (unSp (100 * pt)) / 3 :: Rational)))
          notices "G07039" pl @?= [],
        testCase "width=50% is half the measure, and 33% is truncated to sp" $ do
          (_, pl) <- layoutOk (horizontal20 "left" 20) (fig "wide" " width=50%" "" <> fig "wide" " width=33%" "") boxes
          map (\(pf, _, _) -> pfAlong pf) (figuresIn pl) @?= [120 * pt, Sp (unSp (240 * pt) * 33 `div` 100)]
          notices "G07039" pl @?= [],
        testCase "a turned figure: width=50% is half the line of the frame" $ do
          (geom, pl) <- layoutOk (horizontal20 "left" 20) (fig "wide" " rotate=true width=50%" "") boxes
          (pf, _, _) <- single (figuresIn pl)
          pfAlong pf @?= Sp (unSp (rectH (pgTypeArea geom)) * 50 `div` 100)
          pfFullAlong pf @?= rectH (pgTypeArea geom)
          notices "G07039" pl @?= [],
        testCase "a width beyond the measure is fitted to it, with G07039 for the share of the width" $ do
          (_, pl) <- layoutOk (horizontal20 "left" 20) (fig "wide" " width=40zw" "") boxes
          (pf, _, _) <- single (figuresIn pl)
          (pfAlong pf, pfAcross pf) @?= (240 * pt, 80 * pt)
          map diagMessage (notices "G07039" pl) @?= ["図版を段に収めるため 60% に縮めました。rotate=true で回して一ページに置くと、より大きく置けます"]
          (_, pl') <- layoutOk (horizontal20 "left" 20) (fig "wide" " width=150%" "") boxes
          map diagMessage (notices "G07039" pl') @?= ["図版を段に収めるため 66% に縮めました。rotate=true で回して一ページに置くと、より大きく置けます"],
        testCase "a tall figure made narrower by width that is still deeper than the column is fitted again, with G07039" $ do
          (_, pl) <- layoutOk (horizontal20 "left" 20) (fig "tall" " width=20zw" "") boxes
          (pf, _, _) <- single (figuresIn pl)
          pfAcross pf @?= 19 * 15 * pt
          pfAlong pf @?= Sp (floor (fromInteger (unSp (19 * 15 * pt)) / 3 :: Rational))
          map diagMessage (notices "G07039" pl) @?= ["図版を段に収めるため 47% に縮めました"],
        testCase "the caption is set to the measure, whatever the width" $ do
          (_, pl) <- layoutOk (horizontal20 "left" 20) (fig "wide" " width=10zw" (T.replicate 30 "あ")) boxes
          (pf, _, _) <- single (figuresIn pl)
          length (pfCaption pf) @?= 2
          map (lineTarget . ptLine) (pfCaption pf) @?= [240 * pt, 240 * pt]
          v <- viewOf (horizontal20 "left" 40) (fig "wide" " width=10zw" "キャプション。") boxes
          (geom, _) <- layoutOk (horizontal20 "left" 40) (fig "wide" " width=10zw" "キャプション。") boxes
          [rectX (lvRect l) | pv <- vwPages v, l <- pvLines pv, lvKind l == "キャプションの行"] @?= [rectX (typeAreaFor geom 1)],
        testCase "a wrapped figure of width=50% excludes half the measure" $ do
          (_, pl) <- layoutOk (horizontal20 "left" 20) (fig "square" " wrap=end width=50%" "" <> "本文。\n") boxes
          (_, pl') <- layoutOk (horizontal20 "left" 20) (fig "square" " wrap=end width=12zw" "" <> "本文。\n") boxes
          (pf, _, _) <- single (figuresIn pl)
          (pf', _, _) <- single (figuresIn pl')
          pfAlong pf @?= 120 * pt
          fmap exWidth (pfExclusion pf) @?= fmap exWidth (pfExclusion pf')
          assertBool "an exclusion" (isJust (pfExclusion pf))
      ],
    testGroup
      "the side: to the edge nearer the edge of the paper"
      [ testCase "horizontal, bound on the left: odd pages to the left, even pages to the right; the gutter larger, the other way" $ do
          let source = fig "wide" " width=10zw" "" <> "@page-break\n\n" <> fig "wide" " width=10zw" ""
          (geom, pl) <- layoutOk (horizontal20 "left" 20) source boxes
          map (\(_, p, _) -> poNumber p) (figuresIn pl) @?= [1, 2]
          sides (placedRects geom pl) @?= ["left", "right"]
          (geom', pl') <- layoutOk (horizontal20 "left" 40) source boxes
          sides (placedRects geom' pl') @?= ["right", "left"],
        testCase "vertical: to the top when the head margin is smaller, to the bottom when larger" $ do
          let source = fig "tall" " width=10zw" "" <> "@page-break\n\n" <> fig "tall" " width=10zw" ""
          (geom, pl) <- layoutOk (vertical10 60) source boxes
          [rectY r + rectH r - (rectY col + rectH col) | (r, col) <- placedRects geom pl] @?= [0, 0]
          (geom', pl') <- layoutOk (vertical10 100) source boxes
          [rectY r - rectY col | (r, col) <- placedRects geom' pl'] @?= [0, 0],
        testCase "two columns: the left column to the left, the right to the right; the upper to the top, the lower to the bottom" $ do
          let source name = fig name " width=5zw" "" <> "@column-break\n\n" <> fig name " width=5zw" ""
          (geom, pl) <- layoutOk (pageStyle "horizontal" "left" 12 20 2 20 25) (source "wide") boxes
          map (\(_, p, _) -> poColumn p) (figuresIn pl) @?= [0, 1]
          sides (placedRects geom pl) @?= ["left", "right"]
          (geom', pl') <- layoutOk (pageStyle "vertical" "right" 12 10 2 75 40) (source "tall") boxes
          map (\(_, p, _) -> poColumn p) (figuresIn pl') @?= [0, 1]
          case placedRects geom' pl' of
            [(r1, c1), (r2, c2)] -> do
              rectY r1 + rectH r1 @?= rectY c1 + rectH c1
              rectY r2 @?= rectY c2
            other -> assertFailure (show other)
      ],
    testCase "figures with a width: parallel and sequential, and two builds, give the same bytes" $ do
      let source = "本文。\n\n" <> fig "wide" " width=10zw" "キャプション。" <> fig "wide" " width=150%" "" <> fig "wide" " rotate=true width=50%" "回した図。" <> "後の本文。\n"
      a <- miniPdf fakeProvider True (vertical10 60) source boxes
      b <- miniPdf fakeProvider False (vertical10 60) source boxes
      c <- miniPdf fakeProvider True (vertical10 60) source boxes
      a @?= b
      a @?= c
      qpdfCheck a
  ]
  where
    sides rs = [if rectX r == rectX col then "left" else if rectX r + rectW r == rectX col + rectW col then "right" else "neither" :: T.Text | (r, col) <- rs]

-- | The PDF of the one-chapter project, under build/.
pdfName :: FilePath
pdfName = "pdf/urn-uuid-11111111-2222-4333-8444-555555555555.pdf"

-- | The only element of a list.
single :: [a] -> IO a
single = \case
  [x] -> pure x
  other -> assertFailure ("not one but " <> show (length other))

turnedFigureTests :: [TestTree]
turnedFigureTests =
  [ testCase "vertical: a turned figure is turned right into the type area, on odd and even pages" $ do
      let source = fig "wide" " rotate=true" "" <> fig "wide" " rotate=true" ""
      (geom, pl) <- layoutOk (vertical10 60) source boxes
      [poNumber p | (_, p, _) <- figuresIn pl] @?= [1, 2]
      content <- miniPdf fakeProvider True (vertical10 60) source boxes >>= fmap BS.concat . inflateAll
      forM_ [1, 2] $ \n -> assertBool (show n) (turnPrefix TurnedRight (typeAreaFor geom n) `BS.isInfixOf` content)
      count "q 0 1 -1 0 " content @?= 0,
    testCase "horizontal: a turned figure is turned left" $ do
      let source = fig "wide" " rotate=true" "" <> fig "wide" " rotate=true" ""
      (geom, _) <- layoutOk (horizontal20 "left" 20) source boxes
      content <- miniPdf fakeProvider True (horizontal20 "left" 20) source boxes >>= fmap BS.concat . inflateAll
      forM_ [1, 2] $ \n -> assertBool (show n) (turnPrefix TurnedLeft (typeAreaFor geom n) `BS.isInfixOf` content)
      count "q 0 -1 1 0 " content @?= 0,
    testCase "the caption of a turned figure is set to the height of the type area, or its width in vertical text" $ do
      (geom, pl) <- layoutOk (horizontal20 "left" 20) (fig "wide" " rotate=true" (T.replicate 40 "あ")) boxes
      (pf, _, _) <- single (figuresIn pl)
      length (pfCaption pf) @?= 2
      map (lineTarget . ptLine) (pfCaption pf) @?= map (const (rectH (pgTypeArea geom))) (pfCaption pf)
      (geom', pl') <- layoutOk (vertical10 60) (fig "wide" " rotate=true" (T.replicate 40 "あ")) boxes
      (pf', _, _) <- single (figuresIn pl')
      map (lineTarget . ptLine) (pfCaption pf') @?= map (const (rectW (pgTypeArea geom'))) (pfCaption pf')
      length (pfCaption pf') @?= 3,
    testCase "the frame has (Fd - h) / p + 1 lines; a figure that does not fit it is fitted with G07039 for the page" $ do
      -- horizontal24: Fm 445pt, Fd 240pt, 16 lines
      (_, pl) <- layoutOk horizontal24 (fig "square" " rotate=true" "") boxes
      (pf, _, _) <- single (figuresIn pl)
      -- the number of the figure takes one line
      (pfCaptionSpan pf, pfImageLines pf, pfAcross pf, pfAlong pf) @?= (1, 15, 225 * pt, 225 * pt)
      map diagMessage (notices "G07039" pl) @?= ["図版をページに収めるため 50% に縮めました"],
    testCase "G07038: a caption as deep as the frame" $ do
      r <- layoutMini (pageStyle "horizontal" "left" 3 20 1 20 20) (fig "wide" " rotate=true" (T.replicate 70 "あ")) boxes
      layoutErrors r @?= [("G07038", "図版のキャプションがページの行数に達します（3 行。ページは 2 行）", FileId 1, 0, 257)],
    -- docs/adr ADR 0182
    testCase "a link in the caption of a turned figure: its annotation is on the turned caption line of the page" $
      forM_ [vertical10 60, horizontal20 "left" 20] $ \style -> do
        let source = fig "wide" " rotate=true" "[link \"https://example.com/\": キャプション]。"
        v <- viewOf style source boxes
        pdf <- miniPdf fakeProvider True style source boxes
        let caps = [lvRect l | pv <- vwPages v, l <- pvLines pv, lvKind l == "キャプションの行"]
            pt' (Sp n) = fromIntegral n / 65536 :: Double
        case (caps, annotations pdf) of
          ([Rect x y w h], [(_, [a0, b0, a1, b1])]) -> do
            let (cx0, cy0, cx1, cy1) = (pt' x, pt' y, pt' (x + w), pt' (y + h))
                e = 0.01
            assertBool (show ((a0, b0, a1, b1), (cx0, cy0, cx1, cy1))) (a0 >= cx0 - e && b0 >= cy0 - e && a1 <= cx1 + e && b1 <= cy1 + e && a1 > a0 && b1 > b0)
            -- the caption line runs the same way as the annotation on the page
            (h > w) @?= (b1 - b0 > a1 - a0)
          other -> assertFailure (show other),
    testCase "the image and the caption of a turned figure are inside the type area on the page; the caption is text" $ do
      let style = vertical10 60
          source = fig "wide" " rotate=true" "キャプション。"
      (geom, _) <- layoutOk style source boxes
      v <- viewOf style source boxes
      let ta = typeAreaFor geom 1
          ivs = concatMap pvImages (vwPages v)
          caps = [lvRect l | pv <- vwPages v, l <- pvLines pv, lvKind l == "キャプションの行"]
      map ivTurned ivs @?= [True]
      forM_ (map ivRect ivs <> caps) $ \r -> assertBool (show (r, ta)) (inside r ta)
      length caps @?= 1
      content <- miniPdf fakeProvider True style source boxes >>= fmap BS.concat . inflateAll
      assertBool "caption glyphs" (fromEnum 'キ' `elem` map dGlyph (drawnGlyphs content)),
    testCase "vertical: the lines of the frame advance from the bottom of the page to the top (golem-driver ADR 0038)" $ do
      -- 20 characters do not fit the frame line of 145pt: two lines of the caption
      (img, caps) <- turnedParts (vertical10 60) (fig "wide" " rotate=true" (T.replicate 20 "あ"))
      length caps @?= 2
      forM_ caps $ \c -> assertBool (show (c, img)) (rectY c >= rectY img + rectH img)
      case caps of
        (first : second : _) -> assertBool (show (first, second)) (rectY second > rectY first)
        _ -> assertFailure (show caps),
    testCase "horizontal: the lines of the frame advance from the left of the page to the right (golem-driver ADR 0038)" $ do
      (img, caps) <- turnedParts (horizontal20 "left" 20) (fig "wide" " rotate=true" "キャプション。")
      length caps @?= 1
      forM_ caps $ \c -> assertBool (show (c, img)) (rectX c >= rectX img + rectW img),
    testCase "two columns: a turned figure spans the type area of both" $ do
      let style = pageStyle "horizontal" "left" 12 20 2 20 25
      (geom, _) <- layoutOk style (fig "wide" " rotate=true" "") boxes
      content <- miniPdf fakeProvider True style (fig "wide" " rotate=true" "") boxes >>= fmap BS.concat . inflateAll
      assertBool "turned" (turnPrefix TurnedLeft (typeAreaFor geom 1) `BS.isInfixOf` content),
    testCase "the page of a turned figure has its folio" $ do
      v <- viewOf (vertical10 60 <> "\n[masters.body]\nfolio = { position = \"bottom-outside\", format = \"{n}\" }\n") (fig "wide" " rotate=true" "") boxes
      [any ((== "ノンブル") . lvKind) (pvLines pv) | pv <- vwPages v, not (null (pvImages pv))] @?= [True],
    testCase "a turned figure keeps its number in the order written; ref-page names its page" $ do
      let source = "本文。\n\n@label turned\n" <> fig "wide" " rotate=true" "回した図。" <> fig "wide" "" "後の図。" <> "参照は[ref-page turned]ページ。\n"
      (_, pl) <- layoutOk (horizontal20 "left" 20) source boxes
      let placed = figuresIn pl
          turnedPage = [poNumber p | (_, p, _) <- placed, (_, SPageFigure _) <- poSlots p]
      [T.take 2 (captionText (ptLine l)) | (pf, _, _) <- placed, l <- take 1 (pfCaption pf)] @?= ["F1", "F2"]
      turnedPage @?= [2]
      fmap plIndex (Map.lookup "turned" (labelPages Map.empty (gridPages pl))) @?= Just 2,
    testCase "HTML and EPUB place a turned figure as any other" $ do
      let build' r = notifiedWith "\n[targets.html]\n\n[targets.epub]\n" (horizontal20 "left" 20) (fig "wide" r "キャプション。") (\o -> o {optTargets = Just [TargetHtml, TargetEpub]})
      turned <- build' " rotate=true"
      plain <- build' ""
      -- no font: HTML names generic families by default (docs/adr/0423)
      map fst (nOutputs plain) @?= ["epub/book.epub", "html/a.html", "html/images/wide.svg", "html/index.html", "html/style.css"]
      nOutputs turned @?= nOutputs plain,
    testCase "golem-driver ADR 0034, root ADR 0397: in the free placement a turned figure waits after a waiting figure and takes a page of its own" $ do
      let free = replaceIn "[page.grid]" "[page.grid]\nalignment = \"free\"" (pageStyle "horizontal" "left" 24 8 1 20 20)
          source = "一。\n\n二。\n\n三。\n\n四。\n\n" <> fig "wide" "" "" <> fig "wide" " rotate=true" "" <> "後の本文。\n"
      (_, pl) <- layoutOk free source boxes
      let kinds slot = case slot of
            SLine _ -> "line"
            SFigure _ -> "figure"
            SPageFigure _ -> "turned"
            _ -> "other" :: T.Text
      [(poNumber p, map (kinds . snd) (poSlots p)) | p <- plPages pl]
        @?= [(1, ["line", "line", "line", "line", "line"]), (2, ["figure"]), (3, ["turned"])]
  ]

{- | The rectangle of the image of the only turned figure and those of the
lines of its caption, in the order of the lines, on the page in PDF
coordinates (golem-driver ADR 0038).
-}
turnedParts :: BS.ByteString -> T.Text -> IO (Rect, [Rect])
turnedParts style source = do
  v <- viewOf style source boxes
  img <- single [ivRect i | pv <- vwPages v, i <- pvImages pv, ivTurned i]
  pure (img, [lvRect l | pv <- vwPages v, l <- pvLines pv, lvKind l == "キャプションの行"])

-- ------------------------------------------------------------------ figures of zero extent across the lines (root ADR 0440)

-- | A grey PNG of w by h pixels, 8 bits; readImage does not check the CRC.
grayPng :: Int -> Int -> BS.ByteString
grayPng = solidPng 8 0

-- | A zero-filled grayscale or RGB PNG, including one-bit grayscale.
solidPng :: Word8 -> Word8 -> Int -> Int -> BS.ByteString
solidPng bits color w h =
  BS.pack [0x89, 0x50, 0x4E, 0x47, 0x0D, 0x0A, 0x1A, 0x0A]
    <> chunk "IHDR" (be32 w <> be32 h <> BS.pack [bits, color, 0, 0, 0])
    <> chunk "IDAT" (BL.toStrict (Z.compress (BL.fromStrict (BS.pack (concat (replicate h (replicate (1 + rowBytes) 0)))))))
    <> chunk "IEND" ""
  where
    channels = if color == 2 then 3 else 1
    rowBytes = (w * channels * fromIntegral bits + 7) `div` 8
    be32 :: Int -> BS.ByteString
    be32 n = BS.pack [fromIntegral (n `shiftR` s) | s <- [24, 16, 8, 0 :: Int]]
    chunk name d = be32 (BS.length d) <> name <> d <> be32 0

-- | The images of these tests: PNGs of w by h pixels at images/pWxH.png, and a long SVG.
zeroImages :: [(FilePath, BS.ByteString)]
zeroImages = [("images/p" <> show w <> "x" <> show h <> ".png", grayPng w h) | (w, h) <- pngSizes] <> [("images/long.svg", boxSvg 100000000 1)]

pngSizes :: [(Int, Int)]
pngSizes = [(1, 1), (1, 2), (2, 1), (1, 1000), (1000, 1)]

-- | A figure of a PNG of 'zeroImages' with more arguments and a caption (none when empty), with no number unless asked.
pngFig :: Bool -> (Int, Int) -> T.Text -> T.Text -> T.Text
pngFig numbered (w, h) extra caption =
  (if numbered then "" else "@nonumber\n") <> "@figure images/p" <> tshow w <> "x" <> tshow h <> ".png alt=\"t\"" <> extra <> "\n" <> (if T.null caption then "" else "  " <> caption <> "\n") <> "\n"

-- | A page style laid out freely (root ADR 0397).
freely :: BS.ByteString -> BS.ByteString
freely = TE.encodeUtf8 . T.replace "[page.grid]\n" "[page.grid]\nalignment = \"free\"\n" . TE.decodeUtf8

zeroMessage :: T.Text
zeroMessage = "図版の行の方向の長さと画像の縦横の比から求めた、行の送りの方向の長さが 0 になります"

-- | The rows a figure gives the pagination: those of its exclusion when it wraps, of its image and caption otherwise; none for a turned one.
figureRows :: PlacedFigure -> Maybe Int
figureRows pf
  | isJust (pfTurn pf) = Nothing
  | Just e <- pfExclusion pf = Just (exLines e)
  | otherwise = Just (pfImageLines pf + pfCaptionSpan pf)

-- | The layout errors as code and message, and whether a PDF build of the same source writes the PDF.
zeroOutcome :: BS.ByteString -> T.Text -> IO ([(T.Text, T.Text)], Bool)
zeroOutcome style source = do
  r <- layoutMini style source zeroImages
  pdf <- withSystemTempDirectory "golem-zero" $ \tmp -> do
    writeProject tmp miniManifest style source zeroImages
    b <- build (defaultOptions tmp) {optTargets = Just [TargetPdf], optFonts = fakeProvider}
    w <- doesFileExist (tmp </> "build/a.pdf")
    pure (w || any (".pdf" `isSuffixOf`) (brWritten b))
  pure ([(c, m) | (c, m, _, _, _) <- layoutErrors r], pdf)

zeroExtentFigureTests :: [TestTree]
zeroExtentFigureTests =
  [ testCase "root ADR 0440 I1: whatever the width and the pixels, a figure gives the pagination one row or more, or the layout fails" $
      forM_ [(mode, wrap', width, size) | mode <- ["vertical", "horizontal"], wrap' <- ["", " wrap=start"], width <- ["0.00001pt", "0.00002pt", "0.0001pt", "1pt", "10zw"], size <- pngSizes] $ \(mode, wrap', width, size) -> do
        let style = pageStyle mode "left" 24 20 1 20 20
            source = "前の段落。\n\n" <> pngFig False size (wrap' <> " width=" <> width) "" <> "後の段落。\n"
        r <- layoutMini style source zeroImages
        case r of
          Left ds -> assertBool ("an error: " <> show ds) (any isError ds)
          Right (_, pl) -> forM_ (figuresIn pl) $ \(pf, _, _) ->
            assertBool (show (mode, wrap', width, size, figureRows pf)) (maybe True (>= 1) (figureRows pf)),
    testCase "root ADR 0440 I1, I2: vertical, a 1 by 2 PNG, no number, width=0.00001pt is the new error, with no PDF" $ do
      (errs, pdf) <- zeroOutcome (vertical10 60) (pngFig False (1, 2) " width=0.00001pt" "")
      errs @?= [("G07135", zeroMessage)]
      pdf @?= False,
    testCase "root ADR 0440 I1, I2: horizontal, a 2 by 1 PNG, no number, width=0.00001pt is the new error, with no PDF" $ do
      (errs, pdf) <- zeroOutcome (horizontal20 "left" 20) (pngFig False (2, 1) " width=0.00001pt" "")
      errs @?= [("G07135", zeroMessage)]
      pdf @?= False,
    testCase "root ADR 0440 I2: with a number and a caption, the same figure is the new error, at the figure" $ do
      let source = "前の段落。\n\n" <> pngFig True (2, 1) " width=0.00001pt" "キャプション。"
      r <- layoutMini (horizontal20 "left" 20) source zeroImages
      [(c, f, s) | (c, _, f, s, _) <- layoutErrors r] @?= [("G07135", FileId 1, s) | s <- take 1 (figureOffsets source)]
      (errs, pdf) <- zeroOutcome (horizontal20 "left" 20) (pngFig True (2, 1) " width=0.00001pt" "")
      errs @?= [("G07135", zeroMessage)]
      pdf @?= False,
    testCase "root ADR 0440 I1, I2: a wrapped figure of zero extent across the lines is the new error" $ do
      (errs, pdf) <- zeroOutcome (horizontal20 "left" 20) (pngFig False (2, 1) " wrap=start width=0.00001pt" "" <> "脇の段落。\n")
      errs @?= [("G07135", zeroMessage)]
      pdf @?= False,
    testCase "root ADR 0440 I2: a turned figure whose frame line by its ratio is less than 1 sp is the new error" $ do
      (errs, pdf) <- zeroOutcome (horizontal20 "left" 20) "@nonumber\n@figure images/long.svg alt=\"t\" rotate=true\n\n"
      errs @?= [("G07135", zeroMessage)]
      pdf @?= False,
    testCase "root ADR 0440 I1, I2: laid out freely, a figure of zero extent across the lines is the new error" $ do
      (errs, pdf) <- zeroOutcome (freely (horizontal20 "left" 20)) (pngFig False (2, 1) " width=0.00001pt" "")
      errs @?= [("G07135", zeroMessage)]
      pdf @?= False,
    testCase "root ADR 0440 I1, I3: a figure exactly 1 sp across the lines takes one row, with no error" $
      forM_ [vertical10 60, horizontal20 "left" 20] $ \style -> do
        (_, pl) <- layoutOk style (pngFig False (1, 1) " width=0.00001pt" "") zeroImages
        (pf, _, _) <- single (figuresIn pl)
        pfAcross pf @?= 1
        figureRows pf @?= Just 1,
    testCase "root ADR 0440 I2: a figure whose caption fills the column is G07038 alone" $ do
      r <- layoutMini (pageStyle "horizontal" "left" 24 2 1 20 20) ("前の段落。\n\n" <> pngFig True (2, 1) " width=0.00001pt" (T.replicate 70 "あ")) zeroImages
      [c | (c, _, _, _, _) <- layoutErrors r] @?= ["G07038"],
    testCase "root ADR 0440 I2: laid out freely on a column shorter than a pitch, a figure is G07131 alone" $ do
      let style = TE.encodeUtf8 (T.replace "lines = 30" "lines = 1" (TE.decodeUtf8 (freely horizontalStyle)))
      r <- layoutMini (figStyle style) (pngFig False (2, 1) " width=0.00001pt" "") zeroImages
      [c | (c, _, _, _, _) <- layoutErrors r] @?= ["G07131"],
    testCase "root ADR 0440 I4: golem check and the HTML build give no new error, and the HTML is written" $
      withSystemTempDirectory "golem-zero" $ \tmp -> do
        let source = pngFig False (2, 1) " width=0.00001pt" ""
        writeProject tmp (miniManifest <> "\n[targets.html]\n") (horizontal20 "left" 20) source zeroImages
        c <- build (defaultOptions tmp) {optTargets = Just [TargetPdf, TargetHtml], optFonts = fakeProvider, optCheckOnly = True}
        [diagCode d | d <- brDiagnostics c, diagCode d == DiagnosticCode "G07135"] @?= []
        h <- build (defaultOptions tmp) {optTargets = Just [TargetHtml], optFonts = fakeProvider}
        [diagCode d | d <- brDiagnostics h, isError d] @?= []
        assertBool (show (brWritten h)) (any (".html" `isSuffixOf`) (brWritten h))
  ]
