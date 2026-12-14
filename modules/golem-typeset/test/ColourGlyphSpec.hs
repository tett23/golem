-- | The paint of colour glyphs in the PDF (root ADR 0596).
module ColourGlyphSpec (colourGlyphTests) where

import Data.ByteString qualified as BS
import Data.Either (isLeft)
import Data.Ratio ((%))
import Data.Text (Text)
import Golem.Font
import Golem.Length (Sp (..))
import Golem.Pdf qualified as P
import Golem.Pdf.Rect (Rect (..))
import Golem.Typeset.ColourGlyph
import Golem.Typeset.Fonts (ColourFace (..))
import Test.Tasty
import Test.Tasty.HUnit

colourGlyphTests :: TestTree
colourGlyphTests =
  testGroup
    "the colour glyphs of the PDF (root ADR 0596)"
    $ [ testCase "root ADR 0596 I2: a cycle, an unclosed transform, clip or group, and a coordinate that is not finite make the paint unusable" $ do
          let red = PaletteColour 255 0 0 255
              unusable =
                [ [PaintColourGlyphFailed 3],
                  [PushTransform (1, 0, 0, 1, 0, 0), FillSolid red],
                  [PushClipGlyph 1, FillSolid red],
                  [PushGroup, FillSolid red],
                  [PopClip],
                  [PushClipGlyph 1, FillSolid red, PopTransform],
                  [PushTransform (0 / 0, 0, 0, 1, 0, 0), FillSolid red, PopTransform],
                  [FillLinear (0, 0) (1 / 0, 0) (0, 1) ExtendPad [ColourStop 0 red]],
                  [PaintUnknown 99]
                ]
          map (isLeft . paintNodes) unusable @?= map (const True) unusable
          paintNodes [PushGroup, FillSolid red, PopGroup 3] @?= Right [Group 3 [Filled (Solid red)]],
        testCase "root ADR 0596 I2: the layers of a paint keep their order, their clips and their colours" $ do
          let red = PaletteColour 255 0 0 255
              green = PaletteColour 0 128 0 255
          paintNodes [PushClipGlyph 1, FillSolid red, PopClip, FillGlyph 2 green]
            @?= Right [ClippedBy (ClipGlyph 1) [Filled (Solid red)], ClippedBy (ClipGlyph 2) [Filled (Solid green)]],
        testCase "root ADR 0596 I2: gradients under a transform and a clip are vectors when the PDF keeps them, else one image" $ do
          let red = PaletteColour 255 0 0 255
              blue = PaletteColour 0 0 255 255
              stops = [ColourStop 0 red, ColourStop 1 blue]
              rotate = let (c, s') = (cos 0.3, sin 0.3) in (c, s', negate s', c, 10, 20)
              squash = (1, 0, 0, 0.5, 0, 0)
              kindOf commands =
                let face = ColourFace 1000 (const (GlyphPaint ColrV1 commands)) (const Nothing) (const (OutlinePath square)) (const 1)
                 in fmap (fmap cdKind) (drawColourGlyph 600 Nothing face 1 (Placement (Sp (10 * 65536)) (1, 0, 0, 1) (0, 0) (0, 0) False False))
              clipped t fill = [PushTransform t, PushClipGlyph 2, fill, PopClip, PopTransform]
          kindOf (clipped rotate (FillLinear (0, 0) (500, 0) (0, 500) ExtendPad stops)) @?= Just (Right VectorColour)
          kindOf (clipped rotate (FillLinear (0, 0) (500, 0) (0, 500) ExtendRepeat stops)) @?= Just (Right ImageColour)
          kindOf (clipped rotate (FillRadial (500, 500) 0 (500, 500) 400 ExtendPad stops)) @?= Just (Right VectorColour)
          kindOf (clipped squash (FillRadial (500, 500) 0 (500, 500) 400 ExtendPad stops)) @?= Just (Right ImageColour)
          kindOf (clipped rotate (FillRadial (400, 500) 0 (500, 500) 400 ExtendPad stops)) @?= Just (Right ImageColour)
          kindOf (clipped rotate (FillSolid (PaletteColour 255 0 0 128))) @?= Just (Right ImageColour)
          kindOf [PushGroup, FillSolid red, PopGroup 23] @?= Just (Right ImageColour),
        testCase "root ADR 0596 I1: the paint of a variable glyph follows the coordinates of its face" $ do
          bytes <- BS.readFile "../golem-driver/test/fixtures/colour-fonts/test_glyphs-glyf_colr_1_variable.ttf"
          plain <- loadFontAt defaultInstance bytes >>= either (assertFailure . show) pure
          moved <- loadFontAt (FontInstance Nothing [("SWPS", 45)]) bytes >>= either (assertFailure . show) pure
          let g = glyphOf plain "\xF0200"
          assertBool "a sweep glyph" (g > 0)
          assertBool "the axis moves the start of the sweep" (glyphPaint plain g /= glyphPaint moved g)
          glyphPaint plain g @?= glyphPaint plain g,
        testCase "root ADR 0596 I2, I4: a glyph that needs an image gives the same image wherever it is drawn at one size" $ do
          bytes <- BS.readFile "../golem-driver/test/fixtures/colour-fonts/test_glyphs-glyf_colr_1.ttf"
          f <- loadFontAt defaultInstance bytes >>= either (assertFailure . show) pure
          let face = faceOf f
              at x y = drawColourGlyph 600 Nothing face (glyphOf f "\xF0200") (Placement (Sp (10 * 65536)) (1, 0, 0, 1) (Sp x, Sp y) (0, 0) False False)
              refs d = case d of
                Just (Right (ColourDrawing ImageColour [P.Image r _] _)) -> Just r
                _ -> Nothing
          case (refs (at 0 0), refs (at 123457 98765)) of
            (Just a, Just b) -> a @?= b
            other -> assertFailure (show other)
          case at 0 0 of
            Just (Right (ColourDrawing kind _ _)) -> kind @?= ImageColour
            other -> assertFailure (show other)
          -- an image of more than 2^29 bytes of samples is not drawn (G08133)
          case drawColourGlyph 600 Nothing face (glyphOf f "\xF0200") (Placement (Sp (3000 * 65536)) (1, 0, 0, 1) (0, 0) (0, 0) False False) of
            Just (Left issue) -> issue @?= ImageTooLarge
            other -> assertFailure (show (fmap (fmap cdKind) other))
          -- a COLR v0 glyph is drawn in vectors
          case drawColourGlyph 600 Nothing face (glyphOf f "\xF0E00") (Placement (Sp (10 * 65536)) (1, 0, 0, 1) (0, 0) (0, 0) False False) of
            Just (Right (ColourDrawing kind marks _)) -> (kind, length marks) @?= (VectorColour, 8)
            other -> assertFailure (show other)
      ]
      <> exactEmTests
      <> fitTests

{- | The rows of the boundaries of root ADR 0629 where the bitmap is
exactly one em: the bitmap of the heart of Noto Color Emoji, its strike
made as large as its advance, width or height, whichever is largest.
-}
exactEmTests :: [TestTree]
exactEmTests =
  [ testCase "root ADR 0629 I1: a turned bitmap glyph of exactly one em turns its image, the size of horizontal text" $ do
      (face, g) <- exactEmHeart
      let flat = imageMatrixOf face g (Placement size (1, 0, 0, 1) (Sp 1000000, Sp 2000000) (0, 0) False False)
          turned = imageMatrixOf face g (Placement size (0, -1, 1, 0) (Sp 1000000, Sp 2000000) (0, 0) False False)
      case (flat, turned) of
        (Just h, Just v@(a, b, c, d, _, _)) -> do
          assertBool (show v) (abs a < tolerance && abs d < tolerance && b < 0 && c > 0)
          assertBool (show (h, v)) (and (zipWith (\x y -> abs (x - y) <= tolerance) (sides h) (sides v)))
          assertBool (show v) (abs (maximum (sides v) - em) <= tolerance)
        other -> assertFailure (show other),
    testCase "root ADR 0629 I2, I3: an upright bitmap glyph of exactly one em is within the em, its centre on the centre line" $ do
      (face, g) <- exactEmHeart
      case imageMatrixOf face g (Placement size (1, 0, 0, 1) (Sp 1000000, Sp 2000000) (1 / 2, 88 / 100) True False) of
        Just m@(a, _, c, _, e, _) -> do
          assertBool (show m) (abs (e + (a + c) / 2 - 1000000) <= tolerance)
          assertBool (show m) (all (<= em + tolerance) (sides m))
        other -> assertFailure (show other)
  ]
  where
    size = Sp (10 * 65536)
    em = 10 * 65536
    -- 0.01pt in sp
    tolerance = 0.01 * 65536
    sides (a, b, c, d, _, _) = [sqrt (a * a + b * b), sqrt (c * c + d * d)]

exactEmHeart :: IO (ColourFace, Int)
exactEmHeart = do
  bytes <- BS.readFile "../golem-driver/test/fixtures/colour-fonts/NotoColorEmoji-subset.ttf"
  f <- loadFontAt defaultInstance bytes >>= either (assertFailure . show) pure
  let g = glyphOf f "\x2764"
  bm <- maybe (assertFailure "no bitmap of the heart") pure (glyphBitmap f g)
  let px = maximum [gbAdvance bm, gbWidth bm, gbHeight bm]
      exact = bm {gbPpemX = px, gbPpemY = px}
  pure ((faceOf f) {cfBitmap = \h -> if h == g then Just exact else Nothing}, g)

-- | The matrix, in sp, that maps the unit square of the one image of a bitmap glyph onto the page.
imageMatrixOf :: ColourFace -> Int -> Placement -> Maybe (Double, Double, Double, Double, Double, Double)
imageMatrixOf face g placement = case drawColourGlyph 600 Nothing face g placement of
  Just (Right (ColourDrawing ImageColour marks _)) -> case concatMap (matrices (1, 0, 0, 1, 0, 0)) marks of
    [m] -> Just m
    _ -> Nothing
  _ -> Nothing
  where
    sp (Sp v) = fromIntegral v :: Double
    matrices m mark = case mark of
      P.Image _ (Rect x y w h) -> [times (sp w, 0, 0, sp h, sp x, sp y) m]
      P.Turned P.TurnedRight (Rect x y _ h) ms -> concatMap (matrices (times (0, -1, 1, 0, sp x, sp (y + h)) m)) ms
      P.Turned P.TurnedLeft (Rect x y w _) ms -> concatMap (matrices (times (0, 1, -1, 0, sp (x + w), sp y) m)) ms
      P.Saved ms -> concatMap (matrices m) ms
      _ -> []
    times (a, b, c, d, e, f) (a', b', c', d', e', f') =
      (a * a' + b * c', a * b' + b * d', c * a' + d * c', c * b' + d * d', e * a' + f * c' + e', e * b' + f * d' + f')

{- | The fit of a colour glyph of horizontal text into the advance of one em
and the virtual body (root ADR 0644), with the heart of Noto Color Emoji
(1.2477 em wide and 1.1743 em high, with an advance of 1.245 em) at 10pt,
its origin at (1000000, 2000000) sp.
-}
fitTests :: [TestTree]
fitTests =
  [ testCase "root ADR 0644 I1, I2: a bitmap larger than the em is shrunk to the em, centred in the advance and on the centre of the virtual body" $ do
      (face, g) <- heart
      case imageMatrixOf face g (fitted (1, 0, 0, 1)) of
        Just m@(a, b, c, d, e, f) -> do
          assertBool (show m) (b == 0 && c == 0 && near (max a d) em)
          assertBool (show m) (near (e + a / 2) (x0 + em / 2) && near (f + d / 2) (y0 + 0.38 * em))
          assertBool (show m) (within (corners m) (x0, y0 - 0.12 * em, x0 + em, y0 + 0.88 * em))
        other -> assertFailure (show other),
    testCase "root ADR 0644 I2: a turned bitmap maps the shrunk box of horizontal text through the matrix of the glyph" $ do
      (face, g) <- heart
      case (imageMatrixOf face g (fitted (1, 0, 0, 1)), imageMatrixOf face g (fitted (0, -1, 1, 0))) of
        (Just h, Just v@(a, b, c, d, _, _)) -> do
          assertBool (show v) (abs a < tolerance && abs d < tolerance && b < 0 && c > 0)
          assertBool (show (h, v)) (and (zipWith near (sides h) (sides v)))
          -- the box (0, -0.12) to (1, 0.88) em turned clockwise
          assertBool (show v) (within (corners v) (x0 - 0.12 * em, y0 - em, x0 + 0.88 * em, y0))
        other -> assertFailure (show other),
    testCase "root ADR 0644 I3: a bitmap within the em with an advance of one em is drawn as before" $ do
      (face, g) <- exactEmHeart
      let oneEm = face {cfAdvance = const 1}
      imageMatrixOf oneEm g (fitted (1, 0, 0, 1)) @?= imageMatrixOf oneEm g (unfitted (1, 0, 0, 1))
      imageMatrixOf oneEm g (fitted (0, -1, 1, 0)) @?= imageMatrixOf oneEm g (unfitted (0, -1, 1, 0)),
    testCase "root ADR 0644 I1, I2: a bitmap of 0.9 em with an advance of 1.1 em keeps its size, centred in one em and on the centre of the virtual body" $ do
      (face, g) <- exactEmHeart
      bm <- maybe (assertFailure "no bitmap") pure (cfBitmap face g)
      let px = maximum [gbAdvance bm, gbWidth bm, gbHeight bm]
          -- the strike scaled so that the largest side is 0.9 em
          small = bm {gbPpemX = round (fromIntegral px / (0.9 :: Double)), gbPpemY = round (fromIntegral px / (0.9 :: Double))}
          narrow = face {cfBitmap = \h -> if h == g then Just small else Nothing, cfAdvance = const (11 / 10)}
      case (imageMatrixOf narrow g (unfitted (1, 0, 0, 1)), imageMatrixOf narrow g (fitted (1, 0, 0, 1))) of
        (Just before, Just m@(a, _, _, d, e, f)) -> do
          assertBool (show (before, m)) (and (zipWith near (sides before) (sides m)))
          assertBool (show m) (maximum (sides m) < 0.95 * em)
          assertBool (show m) (near (e + a / 2) (x0 + em / 2) && near (f + d / 2) (y0 + 0.38 * em))
        other -> assertFailure (show other),
    testCase "root ADR 0644 I1, I2: a vector glyph of 1.5 em is shrunk to the em, centred in the advance and on the centre of the virtual body" $ do
      let red = PaletteColour 255 0 0 255
          big = [OutlineMove (0, 0), OutlineLine (3 / 2, 0), OutlineLine (3 / 2, 3 / 2), OutlineLine (0, 3 / 2), OutlineClose]
          face = ColourFace 1000 (const (GlyphPaint ColrV1 [FillGlyph 2 red])) (const Nothing) (const (OutlinePath big)) (const (3 / 2))
      case drawColourGlyph 600 Nothing face 1 (fitted (1, 0, 0, 1)) of
        Just (Right (ColourDrawing VectorColour _ (Rect (Sp x) (Sp y) (Sp w) (Sp h)))) -> do
          let r = (fromIntegral x, fromIntegral y, fromIntegral w, fromIntegral h) :: (Double, Double, Double, Double)
              (rx, ry, rw, rh) = r
          assertBool (show r) (near rw em && near rh em)
          assertBool (show r) (near (rx + rw / 2) (x0 + em / 2) && near (ry + rh / 2) (y0 + 0.38 * em))
        other -> assertFailure (show other)
  ]
  where
    size = Sp (10 * 65536)
    em = 10 * 65536 :: Double
    (x0, y0) = (1000000, 2000000) :: (Double, Double)
    fitted m = Placement size m (Sp 1000000, Sp 2000000) (0, 0) False True
    unfitted m = Placement size m (Sp 1000000, Sp 2000000) (0, 0) False False
    tolerance = 0.01 * 65536
    near a b = abs (a - b) <= tolerance
    sides (a, b, c, d, _, _) = [sqrt (a * a + b * b), sqrt (c * c + d * d)]
    corners (a, b, c, d, e, f) = [(e + a * u + c * v, f + b * u + d * v) | u <- [0, 1], v <- [0, 1]]
    within ps (l, b, r, t) = all (\(x, y) -> x >= l - tolerance && x <= r + tolerance && y >= b - tolerance && y <= t + tolerance) ps
    heart = do
      bytes <- BS.readFile "../golem-driver/test/fixtures/colour-fonts/NotoColorEmoji-subset.ttf"
      f <- loadFontAt defaultInstance bytes >>= either (assertFailure . show) pure
      pure (faceOf f, glyphOf f "\x2764")

-- | The colour face of a font, with the advances of its glyphs in em.
faceOf :: Font -> ColourFace
faceOf f =
  ColourFace
    (fontUnitsPerEm f)
    (glyphPaint f)
    (glyphBitmap f)
    (glyphLayerOutline f)
    (\g -> maybe 1 (\m -> toInteger (gmAdvance m) % toInteger (fontUnitsPerEm f)) (glyphMetrics f g))

-- | A square of the em, as the outline of a clip.
square :: [OutlineSegment]
square = [OutlineMove (0, 0), OutlineLine (1, 0), OutlineLine (1, 1), OutlineLine (0, 1), OutlineClose]

glyphOf :: Font -> Text -> Int
glyphOf f t = case shapeUnits f (shapeRequest t) of
  [(g, _, _)] -> g
  _ -> 0
