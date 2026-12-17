{- | The PDFs of Golem as Poppler reads them (docs/adr ADR 0232): the
transparent pixels of the PNGs with tRNS rendered by pdftoppm, the
links of the pages listed by pdfinfo -url, and the marks of IPA rendered
by pdftoppm and read back by pdftotext (root ADR 0597). Poppler is an executable CI
runs, never linked to Golem; without it these are SKIP, failures with
GOLEM_REQUIRE_EXTERNAL_TOOLS=1.
-}
module PopplerSpec (popplerTests) where

import Control.Monad (forM, forM_)
import Data.Bits (shiftL, shiftR, (.&.), (.|.))
import Data.ByteString qualified as BS
import Data.ByteString.Char8 qualified as BC
import Data.Char (isSpace)
import Data.Text qualified as T
import Data.Text.Encoding qualified as TE
import Data.Word (Word8)
import Golem.Driver
import Golem.Length (Sp (..))
import Golem.Pdf (Alpha (..), ColorSpace (..), FigureContent (..), ImageData (..))
import Golem.Pdf.Rect (Rect (..))
import Golem.Preflight.View (ImageView (..), PageView (..), View (..))
import Support
import System.Directory (copyFile, createDirectoryIfMissing)
import System.Exit (ExitCode (..))
import System.FilePath ((</>))
import System.IO.Temp (withSystemTempDirectory)
import System.Process (readProcessWithExitCode)
import Test.Tasty
import Test.Tasty.HUnit

popplerTests :: [TestTree]
popplerTests = [trnsTest, linkTest, ipaInkTest, ipaTextTest, hideTextTest, outlineTextTest]

-- ------------------------------------------------------------------ pixels

-- | The colour of each pixel of an image of PNG, row by row, in 8 bits.
pixelColours :: ImageData -> [(Int, Int, Int)]
pixelColours img =
  [ colour (rowSamples r)
  | r <- [0 .. imgHeight img - 1],
    colour <- [pixel . take comps . drop (c * comps) | c <- [0 .. imgWidth img - 1]]
  ]
  where
    bits = imgBits img
    comps = case imgColor img of
      CsRgb -> 3
      CsCmyk -> 4
      _ -> 1
    rowBytes = (imgWidth img * comps * bits + 7) `div` 8
    rowSamples r = samples bits (BS.take rowBytes (BS.drop (r * rowBytes) (imgData img)))
    maxV = (1 `shiftL` bits) - 1 :: Int
    to8 v = if bits == 16 then v `shiftR` 8 else v * 255 `div` maxV
    pixel ss = case (imgColor img, ss) of
      (CsGray, [g]) -> let x = to8 g in (x, x, x)
      (CsRgb, [r, g, b]) -> (to8 r, to8 g, to8 b)
      (CsIndexed pal, [i]) -> let at k = fromIntegral (BS.index pal (3 * i + k)) in (at 0, at 1, at 2)
      _ -> (-1, -1, -1)

-- | The samples of a row of the given bits each.
samples :: Int -> BS.ByteString -> [Int]
samples bits row
  | bits == 16 = pairs (BS.unpack row)
  | bits == 8 = map fromIntegral (BS.unpack row)
  | otherwise = concatMap unpackByte (BS.unpack row)
  where
    pairs (a : b : rest) = (fromIntegral a `shiftL` 8 .|. fromIntegral b) : pairs rest
    pairs _ = []
    unpackByte :: Word8 -> [Int]
    unpackByte w = [fromIntegral (w `shiftR` (8 - bits * (k + 1))) .&. ((1 `shiftL` bits) - 1) | k <- [0 .. 8 `div` bits - 1]]

-- | A P6 PPM: its width, height and the bytes of its pixels.
readPpm :: BS.ByteString -> Maybe (Int, Int, BS.ByteString)
readPpm b = do
  rest0 <- BS.stripPrefix "P6" b
  (w, rest1) <- BC.readInt (BC.dropWhile isSpace rest0)
  (h, rest2) <- BC.readInt (BC.dropWhile isSpace rest1)
  (_, rest3) <- BC.readInt (BC.dropWhile isSpace rest2)
  Just (w, h, BS.drop 1 rest3)

ptOf :: Sp -> Double
ptOf (Sp s) = fromIntegral s / 65536

{- | I11: the figures fixture as pdftoppm renders it at 72 dpi: each pixel
of the four PNGs with tRNS that is transparent is white, and one that is
partly transparent (the half-transparent green) is its colour mixed with
white by its alpha, within 2. The places come from the rectangles of the
view of golem preflight and the pixels of the PNGs.
-}
trnsTest :: TestTree
trnsTest = testCase "I11: the transparent pixels of the PNGs with tRNS are the white of the paper in pdftoppm (golem-pdf ADR 0014)" $ do
  tool <- pdftoppmTool
  forM_ tool $ \pdftoppm -> withSystemTempDirectory "golem-trns" $ \tmp -> do
    copyTree "../../examples/driver/figures" tmp
    createDirectoryIfMissing True (tmp </> "fonts")
    copyFile "../../samples/kanikosen/fonts/NotoSerifJP-Regular.otf" (tmp </> "fonts/ja.otf")
    copyFile "../golem-font/test/fonts/SourceSansPro-Regular.otf" (tmp </> "fonts/latin.otf")
    p <- preflight (defaultPreflightOptions tmp)
    v <- maybe (assertFailure (show (prDiagnostics p))) pure (prView p)
    pdf <- maybe (assertFailure "no PDF") pure (prPdf p)
    BS.writeFile (tmp </> "out.pdf") pdf
    let trns =
          [ (pv, iv, img, a)
          | pv <- vwPages v,
            iv <- pvImages pv,
            "trns-" `T.isInfixOf` ivPath iv,
            RasterFigure img <- [ivContent iv],
            Just a <- [imgAlpha img]
          ]
    length trns @?= 4
    checked <- forM trns $ \(pv, iv, img, a) -> do
      let page = pvIndex pv
          base = tmp </> ("page-" <> show page)
      (code, out, err) <- readProcessWithExitCode pdftoppm ["-r", "72", "-f", show page, "-l", show page, "-singlefile", tmp </> "out.pdf", base] ""
      assertEqual (out <> err) ExitSuccess code
      (pw, ph, px) <- maybe (assertFailure "not a PPM") pure . readPpm =<< BS.readFile (base <> ".ppm")
      let Rect x y w h = ivRect iv
          Rect _ _ _ th = pvTrim pv
          iw = imgWidth img
          ih = imgHeight img
          renderedAt col row =
            let cx = ptOf x + (fromIntegral col + 0.5) * ptOf w / fromIntegral iw
                cy = ptOf th - (ptOf y + ptOf h - (fromIntegral row + 0.5) * ptOf h / fromIntegral ih)
                (ix, iy) = (floor cx, floor cy) :: (Int, Int)
                at k = fromIntegral (BS.index px (3 * (iy * pw + ix) + k)) :: Int
             in if ix < 0 || iy < 0 || ix >= pw || iy >= ph then Nothing else Just (at 0, at 1, at 2)
          alphas = map fromIntegral (samples (alphaBits a) (alphaSamples a)) :: [Int]
          pixels = zip3 [(col, row) | row <- [0 .. ih - 1], col <- [0 .. iw - 1]] (pixelColours img) alphas
      forM [(cr, c, al) | (cr, c, al) <- pixels, al < 255] $ \((col, row), (r, g, b), al) -> do
        got <- maybe (assertFailure ("outside the page: " <> show (ivPath iv, col, row))) pure (renderedAt col row)
        let mix c = (c * al + 255 * (255 - al) + 127) `div` 255
            expected = (mix r, mix g, mix b)
            close (p1, p2, p3) (q1, q2, q3) = all (<= 2) [abs (p1 - q1), abs (p2 - q2), abs (p3 - q3)]
        if al == 0
          then assertEqual (show (ivPath iv, col, row)) (255, 255, 255) got
          else assertBool (show (ivPath iv, col, row, al, expected, got)) (close expected got)
        pure al
    let alphas = concat checked
    assertBool "transparent pixels" (0 `elem` alphas)
    assertBool "half-transparent pixels" (any (\al -> al > 0 && al < 255) alphas)

-- ------------------------------------------------------------------ links

{- | The links of a source, horizontal and vertical, as pdfinfo -url lists
them: the page and the URL of each link annotation, as the source writes
them.
-}
linkTest :: TestTree
linkTest = testCase "the link annotations as pdfinfo -url lists them: the URLs of the source and their pages, horizontal and vertical (docs/adr ADR 0182)" $ do
  tool <- pdfinfoTool
  forM_ tool $ \pdfinfo -> forM_ [horizontalStyle, pdfStyle] $ \style -> withSystemTempDirectory "golem-links" $ \tmp -> do
    let source = "一つめは[link \"https://example.com/a\": リンク]。\n\n二つめは[link \"https://example.org/b?x=1\": 別の]。\n\n" <> fillers 60 <> "三つめは[link \"https://example.com/c\": 次の]。\n"
    pdf <- miniPdf fakeProvider True style source []
    BS.writeFile (tmp </> "out.pdf") pdf
    (code, out, err) <- readProcessWithExitCode pdfinfo ["-url", tmp </> "out.pdf"] ""
    assertEqual (out <> err) ExitSuccess code
    let listed = [(page, url) | l <- drop 1 (lines out), [page, _, url] <- [words l]]
        pages = length (occurrences "/Type /Page " pdf)
    assertBool (show pages) (pages >= 2)
    let pageOf u = [p | (p, u') <- listed, u' == u]
    -- the first two on the first page, the third after the fillers on the last
    (length listed, pageOf "https://example.com/a", pageOf "https://example.org/b?x=1", pageOf "https://example.com/c")
      @?= (3, ["1"], ["1"], [show pages])

-- ------------------------------------------------------------------ IPA

-- | A horizontal page whose Latin face is Andika (root ADR 0597).
ipaStyle :: BS.ByteString
ipaStyle = replaceIn "characters = 12" "characters = 30" horizontalStyle <> "\n[fonts.body]\nlatin = \"fonts/andika.ttf\"\n"

ipaFiles :: IO [(FilePath, BS.ByteString)]
ipaFiles = (\andika -> [("fonts/andika.ttf", andika)]) <$> BS.readFile "../golem-font/test/fonts/Andika-Regular.ttf"

{- | The rows of the dark pixels of the first page as pdftoppm renders
it at 600 dpi: the top, the bottom and how many there are.
-}
inkRows :: FilePath -> FilePath -> BS.ByteString -> IO (Int, Int, Int)
inkRows pdftoppm tmp pdf = do
  BS.writeFile (tmp </> "ipa.pdf") pdf
  (code, out, err) <- readProcessWithExitCode pdftoppm ["-r", "600", "-f", "1", "-l", "1", "-singlefile", tmp </> "ipa.pdf", tmp </> "ipa"] ""
  assertEqual (out <> err) ExitSuccess code
  (w, _, px) <- maybe (assertFailure "not a PPM") pure . readPpm =<< BS.readFile (tmp </> "ipa.ppm")
  let dark i = sum [fromIntegral (BS.index px (3 * i + k)) | k <- [0 .. 2]] < (384 :: Int)
      rows = [i `div` w | i <- [0 .. BS.length px `div` 3 - 1], dark i]
  case rows of
    [] -> assertFailure "nothing is drawn"
    _ -> pure (minimum rows, maximum rows, length rows)

{- | I1, A1: each IPA sample rendered by pdftoppm against its bases alone:
the marks above reach higher and those below lower, so the glyphs of the
marks are drawn with their outlines where the font places them.
-}
ipaInkTest :: TestTree
ipaInkTest = testCase "root ADR 0597 I1, A1: the marks above and below the IPA bases and the ties are drawn in pdftoppm" $ do
  tool <- pdftoppmTool
  forM_ tool $ \pdftoppm -> withSystemTempDirectory "golem-ipa" $ \tmp -> do
    files <- ipaFiles
    let rowsOf source = miniPdf realProvider False ipaStyle (source <> "\n") files >>= inkRows pdftoppm tmp
        -- the sample, its bases, whether a mark is above and whether one is below
        samples' =
          [ ("ã", "a", True, False),
            ("t̪", "t", False, True),
            ("n̩", "n", False, True),
            ("ã̰", "a", True, True),
            ("ḁ̈", "a", True, True),
            ("t͡ʃ", "tʃ", True, False),
            ("t͜s", "ts", False, True)
          ]
    forM_ samples' $ \(sample, bases, above, below) -> do
      (top, bottom, n) <- rowsOf sample
      (top0, bottom0, n0) <- rowsOf bases
      let what = T.unpack sample <> " against " <> T.unpack bases <> ": " <> show ((top, bottom, n), (top0, bottom0, n0))
      assertBool ("more ink, " <> what) (n > n0)
      assertBool ("a mark above, " <> what) (not above || top < top0)
      assertBool ("a mark below, " <> what) (not below || bottom > bottom0)

{- | I3, A3: the text pdftotext reads from IPA beside plain Latin: the
words of the source with their marks in order and the spaces between
them, the plain Latin as it is.
-}
ipaTextTest :: TestTree
ipaTextTest = testCase "root ADR 0597 I3, A3: pdftotext reads IPA and the plain Latin beside it as the source, with the spaces" $ do
  tool <- pdftotextTool
  forM_ tool $ \pdftotext -> withSystemTempDirectory "golem-ipa-text" $ \tmp -> do
    files <- ipaFiles
    let source = "ˈkʰæ̃t͡ʃ kʷ a˥˧˩ t̪ n̩ ã̰ n̪̩ ḁ̈ t͜s\n\nthe cat sat\n"
    pdf <- miniPdf realProvider False ipaStyle source files
    BS.writeFile (tmp </> "ipa.pdf") pdf
    (code, out, err) <- readProcessWithExitCode pdftotext ["-enc", "UTF-8", tmp </> "ipa.pdf", tmp </> "ipa.txt"] ""
    assertEqual (out <> err) ExitSuccess code
    text <- TE.decodeUtf8 <$> BS.readFile (tmp </> "ipa.txt")
    filter (not . null) (map T.words (T.lines text)) @?= filter (not . null) (map T.words (T.lines source))

{- | I1, I3, A1, A2: pdftotext cannot extract text suppressed by [hide] or
removed by @hide page=..., while non-overlapping lines stay extractable.
-}
hideTextTest :: TestTree
hideTextTest = testCase "root ADR 0589 I1, I3, A1, A2: pdftotext cannot extract concealed manuscript or page-coordinate text" $ do
  tool <- pdftotextTool
  forM_ tool $ \pdftotext -> withSystemTempDirectory "golem-hide-text" $ \tmp -> do
    files <- ipaFiles
    let source = "Public above [hide width=2zw: INLINESECRET].\n\nGEOMETRICSECRET\n\nPublic below.\n\n@hide page=1 x=18mm y=24mm width=72mm height=1mm\n"
    pdf <- miniPdf realProvider False ipaStyle source files
    BS.writeFile (tmp </> "hide.pdf") pdf
    (code, out, err) <- readProcessWithExitCode pdftotext ["-enc", "UTF-8", tmp </> "hide.pdf", tmp </> "hide.txt"] ""
    assertEqual (out <> err) ExitSuccess code
    text <- TE.decodeUtf8 <$> BS.readFile (tmp </> "hide.txt")
    assertBool "inline secret absent" (not ("INLINESECRET" `T.isInfixOf` text))
    assertBool "geometric secret absent" (not ("GEOMETRICSECRET" `T.isInfixOf` text))
    assertBool "public text present" ("Public above" `T.isInfixOf` text && "Public below." `T.isInfixOf` text)

{- | I4, A2: pdftotext reads outlined mixed Japanese/Latin, manual kern,
and written spaces without inserting extra spaces at script or kern
boundaries (root ADR 0588).
-}
outlineTextTest :: TestTree
outlineTextTest = testCase "root ADR 0588 I4, A2: pdftotext reads outlined Japanese, Latin, kern, and written spaces without extra spaces" $ do
  tool <- pdftotextTool
  forM_ tool $ \pdftotext -> withSystemTempDirectory "golem-outline-text" $ \tmp -> do
    ja <- BS.readFile "../../samples/kanikosen/fonts/NotoSerifJP-Regular.otf"
    latin <- BS.readFile "../golem-font/test/fonts/SourceSansPro-Regular.otf"
    let style =
          "[page]\nsize = \"A5\"\nbinding = \"left\"\nwriting-mode = \"horizontal\"\n\n[page.grid]\nfont-size = \"10pt\"\ncharacters = 16\nlines = 20\nline-pitch = \"16pt\"\nposition = { top = \"20mm\", gutter = \"20mm\" }\n\n[fonts.body]\nja = \"fonts/ja.otf\"\nlatin = \"fonts/latin.otf\"\n"
        source = "[outline: 和文と欧文Officeを続けます。]\n\n[outline: 左右[kern +0.5zw]試験]\n\n[outline: 和文 欧文]\n\n[outline: これは長い日本語とEnglishを含む行をまたぐテストです。]\n"
        expected = ["和文と欧文Officeを続けます。", "左右試験", "和文 欧文", "これは長い日本語とEnglishを含む行をまたぐテストです。"]
    pdf <- miniPdf realProvider False style source [("fonts/ja.otf", ja), ("fonts/latin.otf", latin)]
    BS.writeFile (tmp </> "outline.pdf") pdf
    (code, out, err) <- readProcessWithExitCode pdftotext ["-enc", "UTF-8", tmp </> "outline.pdf", tmp </> "outline.txt"] ""
    assertEqual (out <> err) ExitSuccess code
    text <- TE.decodeUtf8 <$> BS.readFile (tmp </> "outline.txt")
    let extractedLines = filter (not . T.null) (map T.strip (T.lines text))
    take 3 extractedLines @?= take 3 expected
    T.concat (drop 3 extractedLines) @?= (expected !! 3)
