-- | The paint of colour glyphs in the PDF (root ADR 0596).
module ColourGlyphSpec (colourGlyphTests) where

import Data.ByteString qualified as BS
import Data.Either (isLeft)
import Data.Text (Text)
import Golem.Font
import Golem.Length (Sp (..))
import Golem.Pdf qualified as P
import Golem.Typeset.ColourGlyph
import Golem.Typeset.Fonts (ColourFace (..))
import Test.Tasty
import Test.Tasty.HUnit

colourGlyphTests :: TestTree
colourGlyphTests =
  testGroup
    "the colour glyphs of the PDF (root ADR 0596)"
    [ testCase "root ADR 0596 I2: a cycle, an unclosed transform, clip or group, and a coordinate that is not finite make the paint unusable" $ do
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
              let face = ColourFace 1000 (const (GlyphPaint ColrV1 commands)) (const Nothing) (const (OutlinePath square))
               in fmap (fmap cdKind) (drawColourGlyph 600 Nothing face 1 (Placement (Sp (10 * 65536)) (1, 0, 0, 1) (0, 0) (0, 0) False))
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
        let face = ColourFace (fontUnitsPerEm f) (glyphPaint f) (glyphBitmap f) (glyphLayerOutline f)
            at x y = drawColourGlyph 600 Nothing face (glyphOf f "\xF0200") (Placement (Sp (10 * 65536)) (1, 0, 0, 1) (Sp x, Sp y) (0, 0) False)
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
        case drawColourGlyph 600 Nothing face (glyphOf f "\xF0200") (Placement (Sp (3000 * 65536)) (1, 0, 0, 1) (0, 0) (0, 0) False) of
          Just (Left issue) -> issue @?= ImageTooLarge
          other -> assertFailure (show (fmap (fmap cdKind) other))
        -- a COLR v0 glyph is drawn in vectors
        case drawColourGlyph 600 Nothing face (glyphOf f "\xF0E00") (Placement (Sp (10 * 65536)) (1, 0, 0, 1) (0, 0) (0, 0) False) of
          Just (Right (ColourDrawing kind marks _)) -> (kind, length marks) @?= (VectorColour, 8)
          other -> assertFailure (show other)
    ]

-- | A square of the em, as the outline of a clip.
square :: [OutlineSegment]
square = [OutlineMove (0, 0), OutlineLine (1, 0), OutlineLine (1, 1), OutlineLine (0, 1), OutlineClose]

glyphOf :: Font -> Text -> Int
glyphOf f t = case shapeUnits f (shapeRequest t) of
  [(g, _, _)] -> g
  _ -> 0
