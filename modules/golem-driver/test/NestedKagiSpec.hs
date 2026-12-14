{- | Nested kagi brackets set in short glyphs in the PDF (root ADR 0632):
the CIDs drawn, the positions against "normal", G08138 for a face without
the short glyphs, and the outputs other than the drawing kept as written.
The font of Adobe-Japan1-7 is HaranoAji Mincho (test/fixtures/aj1-fonts).
-}
module NestedKagiSpec (nestedKagiTests) where

import Control.Monad (forM, forM_)
import Data.Bits (shiftL, (.|.))
import Data.ByteString qualified as BS
import Data.ByteString.Char8 qualified as BC
import Data.List (isSuffixOf, sort)
import Data.Map.Strict qualified as Map
import Data.Maybe (fromMaybe)
import Data.Text qualified as T
import Data.Text.Encoding qualified as TE
import Golem.Driver
import Golem.Syntax
import Golem.TestSupport.Manifest (TestManifest (..), manifestToml, testManifest)
import PdfSpec (extractedText, toUnicodeEntries)
import Support
import System.Directory (doesDirectoryExist, listDirectory)
import System.FilePath ((</>))
import System.IO.Temp (withSystemTempDirectory)
import Test.Tasty
import Test.Tasty.HUnit

aj1Font :: IO BS.ByteString
aj1Font = BS.readFile "test/fixtures/aj1-fonts/HaranoAjiMincho-Regular.otf"

-- | A font of Adobe-Identity, without the short glyphs.
identityFont :: IO BS.ByteString
identityFont = BS.readFile "../../examples/driver/kanikosen/fonts/NotoSerifJP-Regular.otf"

verticalStyle :: BS.ByteString
verticalStyle = replaceIn "lines = 30" "lines = 20" (replaceIn "horizontal" "vertical" horizontalStyle)

-- | The style of a layout with the body font and nested-kagi; Nothing does not write the key.
styleWith :: BS.ByteString -> Maybe BS.ByteString -> BS.ByteString
styleWith layout nested =
  layout
    <> "\n[fonts.body]\nja = \"fonts/body.otf\"\n"
    <> maybe "" (\v -> "\n[composition]\nnested-kagi = \"" <> v <> "\"\n") nested

-- | What a build of a one-chapter PDF gave: the diagnostics, the drawn glyphs and the extracted text.
data Drawing = Drawing {dwDiagnostics :: [Diagnostic], dwGlyphs :: [Drawn], dwText :: T.Text}

buildWith :: (BuildOptions -> BuildOptions) -> BS.ByteString -> BS.ByteString -> T.Text -> IO Drawing
buildWith f font style source = withSystemTempDirectory "golem-nested-kagi" $ \tmp -> do
  writeProject tmp miniManifest style source [("fonts/body.otf", font)]
  r <- build (f (defaultOptions tmp)) {optTargets = Just [TargetPdf]}
  case filter (".pdf" `isSuffixOf`) (brWritten r) of
    [path] -> do
      pdf <- BS.readFile path
      streams <- inflateAll pdf
      let content = BS.concat [s | s <- streams, " Tf" `BS.isInfixOf` s]
      pure (Drawing (brDiagnostics r) (drawnGlyphs content) (extractedText (toUnicodeEntries streams) content))
    _ -> pure (Drawing (brDiagnostics r) [] "")

drawing :: BS.ByteString -> BS.ByteString -> T.Text -> IO Drawing
drawing = buildWith id

g08138 :: [Diagnostic] -> [Diagnostic]
g08138 = filter ((== DiagnosticCode "G08138") . diagCode)

errorsOf :: Drawing -> [Diagnostic]
errorsOf = filter isError . dwDiagnostics

shortCids :: [Int]
shortCids = [12123 .. 12126] <> [12133 .. 12136]

{- | The font with the Supplement of the ROS of its Top DICT set to a
number below 7 (one byte, so that nothing moves).
-}
withSupplement :: Int -> BS.ByteString -> BS.ByteString
withSupplement n font =
  let u16 p = fromIntegral (BS.index font p) `shiftL` 8 .|. fromIntegral (BS.index font (p + 1)) :: Int
      u32 p = u16 p `shiftL` 16 .|. u16 (p + 2)
      tables = [(BS.take 4 (BS.drop r font), u32 (r + 8)) | i <- [0 .. u16 4 - 1], let r = 12 + 16 * i]
      cff = fromMaybe (error "no CFF table") (lookup "CFF " tables)
      offsetAt size p = foldl (\acc k -> acc `shiftL` 8 .|. fromIntegral (BS.index font (p + k))) 0 [0 .. size - 1] :: Int
      -- the start of the data of an INDEX, its offsets and where it ends
      index p =
        let count = u16 p
            size = fromIntegral (BS.index font (p + 2))
            offs = [offsetAt size (p + 3 + k * size) | k <- [0 .. count]]
            base = p + 3 + (count + 1) * size - 1
         in (base, offs, base + last offs)
      (_, _, afterNames) = index (cff + fromIntegral (BS.index font (cff + 2)))
      (topBase, topOffs, _) = index afterNames
      (dictStart, dictEnd) = case topOffs of
        start : end : _ -> (topBase + start, topBase + end)
        _ -> error "no Top DICT"
      -- the position of the last operand before the ROS operator (12 30)
      ros p lastOperand
        | p >= dictEnd = error "no ROS"
        | otherwise = case BS.index font p of
            12 | BS.index font (p + 1) == 30 -> lastOperand
            12 -> ros (p + 2) lastOperand
            b | b <= 21 -> ros (p + 1) lastOperand
            28 -> ros (p + 3) p
            29 -> ros (p + 5) p
            30 -> ros (realEnd (p + 1)) p
            b | b <= 246 -> ros (p + 1) p
            _ -> ros (p + 2) p
      realEnd p = let b = BS.index font p in if b `div` 16 == 15 || b `mod` 16 == 15 then p + 1 else realEnd (p + 1)
      at = ros dictStart (-1)
   in if BS.index font at /= 139 + 7
        then error "the Supplement is not 7 in one byte"
        else BS.take at font <> BS.singleton (fromIntegral (139 + n)) <> BS.drop (at + 1) font

-- | The files a build writes under build/ for the targets other than the PDF, by their paths.
webOutputs :: BS.ByteString -> BS.ByteString -> T.Text -> IO (Map.Map FilePath BS.ByteString)
webOutputs font style source = withSystemTempDirectory "golem-nested-kagi-web" $ \tmp -> do
  writeProject tmp (TE.encodeUtf8 (manifestToml testManifest {tmTargets = ["pdf", "html", "epub", "text"]})) style source [("fonts/body.otf", font)]
  r <- build (defaultOptions tmp) {optTargets = Just [TargetHtml, TargetEpub, TargetText]}
  assertEqual "no errors" [] (filter isError (brDiagnostics r))
  let walk dir = do
        names <- sort <$> listDirectory dir
        concat <$> forM names (\n -> let p = dir </> n in doesDirectoryExist p >>= \d -> if d then walk p else pure [p])
  paths <- walk (tmp </> "build")
  Map.fromList <$> forM paths (\p -> (drop (length tmp) p,) <$> BS.readFile p)

nestedKagiTests :: TestTree
nestedKagiTests =
  testGroup
    "nested kagi brackets in short glyphs (root ADR 0632)"
    [ testCase "root ADR 0632 I2, I3: the nested brackets are drawn in the CIDs of the table, horizontal and vertical; the others as with normal" $ do
        font <- aj1Font
        forM_ [(horizontalStyle, (12125, 12126)), (verticalStyle, (12135, 12136))] $ \(layout, (open, close)) -> do
          normal <- drawing font (styleWith layout Nothing) "「彼は『海』と言った」\n"
          short <- drawing font (styleWith layout (Just "short")) "「彼は『海』と言った」\n"
          (errorsOf normal, errorsOf short, g08138 (dwDiagnostics short)) @?= ([], [], [])
          let expected = [if i == 3 then open else if i == 5 then close else dGlyph d | (i, d) <- zip [0 :: Int ..] (dwGlyphs normal)]
          length (dwGlyphs normal) @?= 11
          map dGlyph (dwGlyphs short) @?= expected
          [g | g <- map dGlyph (dwGlyphs normal), g `elem` shortCids] @?= [],
      testCase "root ADR 0632 I2: three levels, unpaired closing brackets and brackets in parentheses" $ do
        font <- aj1Font
        let shortOf source = do
              d <- drawing font (styleWith horizontalStyle (Just "short")) (source <> "\n")
              errorsOf d @?= []
              pure [(i, g) | (i, g) <- zip [0 :: Int ..] (map dGlyph (dwGlyphs d)), g `elem` shortCids]
        shortOf "「a『b「c」』」" >>= (@?= [(2, 12125), (4, 12123), (6, 12124), (7, 12126)])
        shortOf "」「東京」" >>= (@?= [])
        shortOf "「東京』」" >>= (@?= [])
        shortOf "（「東京」）" >>= (@?= [])
        shortOf "東京は晴れ" >>= (@?= []),
      testCase "root ADR 0632 I2: the brackets [q] places count as written ones: [q: 東京と[q: 大阪]] and 「東京と[q: 大阪]」" $ do
        font <- aj1Font
        let shortOf source = do
              d <- drawing font (styleWith horizontalStyle (Just "short")) (source <> "\n")
              (errorsOf d, g08138 (dwDiagnostics d)) @?= ([], [])
              pure [(i, g) | (i, g) <- zip [0 :: Int ..] (map dGlyph (dwGlyphs d)), g `elem` shortCids]
        shortOf "[q: 東京と[q: 大阪]]" >>= (@?= [(4, 12125), (7, 12126)])
        shortOf "「東京と[q: 大阪]」" >>= (@?= [(4, 12123), (7, 12124)])
        shortOf "[q: 東京]" >>= (@?= []),
      testCase "root ADR 0632 I1, I4: with the advances of the short glyphs equal to the others, the lines and every position are those of normal" $ do
        font <- aj1Font
        let source = T.replicate 3 "「あいうえお『かきくけこ』あいうえお「かきくけこ」あいうえお」" <> "\n"
        forM_ [horizontalStyle, verticalStyle] $ \layout -> do
          unwritten <- drawing font (styleWith layout Nothing) source
          normal <- drawing font (styleWith layout (Just "normal")) source
          short <- drawing font (styleWith layout (Just "short")) source
          map dGlyph (dwGlyphs normal) @?= map dGlyph (dwGlyphs unwritten)
          let place d = (dMatrix d, dX d, dY d)
          assertBool "some are short" (any ((`elem` shortCids) . dGlyph) (dwGlyphs short))
          map place (dwGlyphs short) @?= map place (dwGlyphs normal)
          map place (dwGlyphs normal) @?= map place (dwGlyphs unwritten),
      testCase "root ADR 0632 I5: a face of Adobe-Identity, or of Adobe-Japan1-3, draws the brackets as they are, with one G08138 at each, in build and check" $ do
        identity <- identityFont
        aj1 <- aj1Font
        forM_ [identity, withSupplement 3 aj1] $ \font -> do
          let source = "「彼は『海』と言った」\n"
          normal <- drawing font (styleWith horizontalStyle Nothing) source
          short <- drawing font (styleWith horizontalStyle (Just "short")) source
          errorsOf short @?= []
          map diagSeverity (g08138 (dwDiagnostics short)) @?= [Warning, Warning]
          map (spanStart . diagSpan) (g08138 (dwDiagnostics short)) @?= [BS.length (TE.encodeUtf8 "「彼は"), BS.length (TE.encodeUtf8 "「彼は『海")]
          map dGlyph (dwGlyphs short) @?= map dGlyph (dwGlyphs normal)
          checked <- buildWith (\o -> o {optCheckOnly = True}) font (styleWith horizontalStyle (Just "short")) source
          map (spanStart . diagSpan) (g08138 (dwDiagnostics checked)) @?= map (spanStart . diagSpan) (g08138 (dwDiagnostics short))
          g08138 (dwDiagnostics normal) @?= [],
      testCase "root ADR 0632 I5: G08138 for a bracket [q] places is at the opening or the closing delimiter of the [q]" $ do
        identity <- identityFont
        let source = "「東京と[q: 大阪]」\n"
            opening = BS.length (TE.encodeUtf8 "「東京と")
            closing = BS.length (TE.encodeUtf8 "「東京と[q: 大阪")
        short <- drawing identity (styleWith horizontalStyle (Just "short")) source
        errorsOf short @?= []
        [(diagSeverity d, spanStart (diagSpan d), spanEnd (diagSpan d)) | d <- g08138 (dwDiagnostics short)] @?= [(Warning, opening, opening + 1), (Warning, closing, closing + 1)],
      testCase "root ADR 0632 I5: a font of Adobe-Japan1-4 has no G08138" $ do
        aj1 <- aj1Font
        short <- drawing (withSupplement 4 aj1) (styleWith horizontalStyle (Just "short")) "「彼は『海』と言った」\n"
        (errorsOf short, g08138 (dwDiagnostics short)) @?= ([], [])
        [g | g <- map dGlyph (dwGlyphs short), g `elem` shortCids] @?= [12125, 12126],
      testCase "root ADR 0632 I6: the extracted text, HTML, EPUB and plain text are those of normal" $ do
        font <- aj1Font
        let source = "「彼は『海』と言った」\n"
        forM_ [horizontalStyle, verticalStyle] $ \layout -> do
          normal <- drawing font (styleWith layout Nothing) source
          short <- drawing font (styleWith layout (Just "short")) source
          dwText short @?= "「彼は『海』と言った」"
          dwText normal @?= dwText short
        normalWeb <- webOutputs font (styleWith horizontalStyle Nothing) source
        shortWeb <- webOutputs font (styleWith horizontalStyle (Just "short")) source
        assertBool "HTML, EPUB and text are written" (length (Map.keys shortWeb) >= 3)
        Map.keys shortWeb @?= Map.keys normalWeb
        forM_ (Map.toList shortWeb) $ \(path, bytes) -> (path, bytes) @?= (path, Map.findWithDefault "" path normalWeb)
        assertBool "the plain text keeps the brackets" (any (BC.isInfixOf (TE.encodeUtf8 "『海』")) (Map.elems shortWeb))
    ]
