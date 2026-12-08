{- | The widths and the vertical metrics of the embedded fonts (golem-pdf ADR
0019), compared as rationals with the values the tests read from hmtx,
vmtx, VORG and glyf on their own (Golem.TestSupport.Sfnt), and from the
outlines sofel reads for the top of a CFF glyph.
-}
module FontMetricsSpec (fontMetricsTests) where

import Data.ByteString (ByteString)
import Data.ByteString qualified as BS
import Data.Map.Strict qualified as Map
import Data.Maybe (fromMaybe)
import Data.Ratio (denominator)
import Data.Text qualified as T
import Golem.Font (Font, GlyphOutline (..), OutlineSegment (..), glyphOutline, loadFont)
import Golem.Pdf qualified as P
import Golem.Project.Files (memoryFiles)
import Golem.Project.Style.Checks (parseStyle)
import Golem.Syntax (FileId (..))
import Golem.TestSupport.Sfnt
import Golem.Typeset (FontProvider (..), LoadedFonts (..))
import Golem.Typeset.FontProvider (golemFontProvider)
import Test.Tasty
import Test.Tasty.HUnit

fontMetricsTests :: TestTree
fontMetricsTests =
  testGroup
    "exact widths and vertical metrics (golem-pdf ADR 0019)"
    [ testCase "golem-pdf ADR 0019 I4, I7: W of a TrueType font of unitsPerEm 2048 is 1000/2048 of hmtx, a terminating decimal" $ do
        andika <- BS.readFile "../golem-font/test/fonts/Andika-Regular.ttf"
        unitsPerEm andika @?= 2048
        let gids = [1 .. 60]
        f <- embedded andika False gids
        P.fontWidths f @?= [(fromIntegral g, exact andika (advanceOf andika g)) | g <- gids]
        assertBool "terminating" (all (terminating . snd) (P.fontWidths f)),
      testCase "golem-pdf ADR 0019 I4, I7: W of a CFF font of unitsPerEm 1000 is hmtx, an integer" $ do
        sans <- BS.readFile "../golem-font/test/fonts/SourceSansPro-Regular.otf"
        f <- embedded sans False [1 .. 40]
        P.fontWidths f @?= [(fromIntegral g, fromIntegral (advanceOf sans g)) | g <- [1 .. 40 :: Int]],
      testCase "golem-pdf ADR 0019 I4: W of unitsPerEm 1536 is the exact rational, not a terminating decimal" $ do
        sans <- setUnitsPerEm 1536 <$> BS.readFile "../golem-font/test/fonts/SourceSansPro-Regular.otf"
        f <- embedded sans False [1 .. 10]
        P.fontWidths f @?= [(fromIntegral g, exact sans (advanceOf sans g)) | g <- [1 .. 10 :: Int]]
        assertBool "a value that is not a terminating decimal" (any (not . terminating . snd) (P.fontWidths f)),
      testCase "golem-pdf ADR 0019 I6: W2 and DW2 of a CFF font with VORG are vmtx, half the advance, and VORG" $ do
        noto <- BS.readFile "../../examples/driver/kanikosen/fonts/NotoSerifJP-Regular.otf"
        (lf, face) <- loaded noto
        let gids = [1, 2, 100, 1000, 5000]
        f <- embedWith lf face True gids
        P.fontVerticalMetrics f @?= [(fromIntegral (lfCode lf face g), expectedVertical noto (vorgOrigin noto g) g) | g <- gids]
        P.fontDefaultVertical f @?= (exact noto (fromMaybe 0 (vorgOrigin noto 0)), negate (exact noto (vadvOf noto 0))),
      testCase "golem-pdf ADR 0019 I6: W2 of a CFF font without VORG has the top of the control box and the top side bearing" $ do
        noto <- renameTable "VORG" "XORG" <$> BS.readFile "../../examples/driver/kanikosen/fonts/NotoSerifJP-Regular.otf"
        font <- loadFont noto >>= either (assertFailure . show) pure
        (lf, face) <- loaded noto
        let gids = [1, 2, 100, 1000, 5000]
            origin g = (\tsb -> toRational tsb + outlineTop font noto g) <$> topSideBearing noto g
        f <- embedWith lf face True gids
        P.fontVerticalMetrics f @?= [(fromIntegral (lfCode lf face g), expectedVerticalR noto (origin g) g) | g <- gids]
        P.fontDefaultVertical f @?= (fromMaybe 0 ((\o -> o * 1000 / fromIntegral (unitsPerEm noto)) <$> origin 0), negate (exact noto (vadvOf noto 0))),
      testCase "golem-pdf ADR 0019 I6: W2 of a TrueType font without VORG has the yMax of glyf and the top side bearing" $ do
        emoji <- BS.readFile "../golem-driver/test/fixtures/unicode-fonts/NotoEmoji-subset.ttf"
        assertBool "vmtx" (tableRange "vmtx" emoji /= Nothing)
        assertBool "no VORG" (tableRange "VORG" emoji == Nothing)
        (lf, face) <- loaded emoji
        let gids = [1, 2, 3, 4, 5]
            origin g = (+) <$> topSideBearing emoji g <*> glyfYMax emoji g
        f <- embedWith lf face True gids
        P.fontVerticalMetrics f @?= [(fromIntegral (lfCode lf face g), expectedVertical emoji (origin g) g) | g <- gids],
      testCase "golem-pdf ADR 0019: a vertical font without vmtx keeps its W2 and DW2" $ do
        sans <- BS.readFile "../golem-font/test/fonts/SourceSansPro-Regular.otf"
        f <- embedded sans True [1, 2]
        map (\(_, (_, vx, vy)) -> (vx, vy)) (P.fontVerticalMetrics f) @?= [(500, 880), (500, 880)]
        assertBool "integers" (all (\(_, (w, _, _)) -> denominator w == 1) (P.fontVerticalMetrics f))
        P.fontDefaultVertical f @?= (880, -1000)
    ]
  where
    advanceOf font g = fromMaybe (error "hmtx") (advanceWidth font g)
    vadvOf font g = fromMaybe (error "vmtx") (verticalAdvance font g)
    exact :: ByteString -> Int -> Rational
    exact font v = fromIntegral v * 1000 / fromIntegral (unitsPerEm font)
    expectedVertical font origin g = expectedVerticalR font (fromIntegral <$> origin) g
    expectedVerticalR font origin g =
      ( negate (exact font (vadvOf font g)),
        exact font (advanceOf font g) / 2,
        fromMaybe (error "no origin") origin * 1000 / fromIntegral (unitsPerEm font)
      )
    terminating v = go (denominator v)
      where
        go d
          | even d = go (d `div` 2)
          | d `mod` 5 == 0 = go (d `div` 5)
          | otherwise = d == 1
    -- the top of the control box of the outline sofel reads, in whole font units (the outlines of Noto
    -- Serif JP have integer coordinates); 0 without an outline
    outlineTop :: Font -> ByteString -> Int -> Rational
    outlineTop font bytes g = case glyphOutline font g of
      OutlinePath segs | ys@(_ : _) <- concatMap segmentYs segs -> fromInteger (round (maximum ys * fromIntegral (unitsPerEm bytes)))
      _ -> 0
    segmentYs = \case
      OutlineMove (_, y) -> [y]
      OutlineLine (_, y) -> [y]
      OutlineQuad (_, a) (_, b) -> [a, b]
      OutlineCubic (_, a) (_, b) (_, c) -> [a, b, c]
      OutlineClose -> []

-- | The fonts of a style whose body is the font, and the number of its face.
loaded :: ByteString -> IO (LoadedFonts, Int)
loaded bytes = do
  let fid = FileId 0
  style <- either (assertFailure . show) pure (parseStyle fid "[fonts.body]\nja = 'body.otf'\nlatin = 'body.otf'\n")
  lf <- loadFonts golemFontProvider (memoryFiles (Map.fromList [("body.otf", bytes)])) fid style [] >>= either (assertFailure . show) pure
  case [ix | ix <- [0 .. 8], fst (lfFaceFile lf ix) == "body.otf"] of
    ix : _ -> pure (lf, ix)
    [] -> assertFailure "no face of body.otf"

embedWith :: LoadedFonts -> Int -> Bool -> [Int] -> IO P.Font
embedWith lf face vertical gids =
  lfEmbed lf face vertical (const Nothing) [(g, T.empty) | g <- gids] >>= either (assertFailure . show) (pure . fst)

embedded :: ByteString -> Bool -> [Int] -> IO P.Font
embedded bytes vertical gids = do
  (lf, face) <- loaded bytes
  embedWith lf face vertical gids
