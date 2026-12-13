-- | The colour glyphs of emoji flattened for print (root ADR 0644), on hand-made marks.
module FlattenSpec (flattenTests) where

import Data.ByteString qualified as BS
import Data.Text (Text)
import Golem.Length (Sp (..))
import Golem.Pdf qualified as P
import Golem.Pdf.Rect (Rect (..))
import Golem.Pdf.Writer qualified as W
import Golem.Typeset.Flatten
import Test.Tasty
import Test.Tasty.HUnit

-- | 10pt in sp.
pt10 :: Sp
pt10 = Sp (10 * 65536)

-- | The glyph box at (1000000, 2000000), 10pt square.
box :: Rect
box = Rect (Sp 1000000) (Sp 2000000) pt10 pt10

key :: [(P.FontRef, Int, Text)]
key = [(P.FontRef 4, 7, "\x1F600")]

-- | An image of 2 by 2 sRGB pixels with alpha: red, opaque on the left column and transparent on the right.
halfRed :: P.ImageData
halfRed =
  P.ImageData
    { P.imgWidth = 2,
      P.imgHeight = 2,
      P.imgBits = 8,
      P.imgColor = P.CsRgb,
      P.imgIcc = Nothing,
      P.imgData = BS.pack [255, 0, 0, 0, 0, 0, 255, 0, 0, 0, 0, 0],
      P.imgDct = False,
      P.imgInvertedCmyk = False,
      P.imgAlpha = Just (P.Alpha 8 (BS.pack [255, 0, 255, 0]))
    }

transparent :: P.ImageData
transparent = halfRed {P.imgAlpha = Just (P.Alpha 8 (BS.pack [0, 0, 0, 0]))}

-- | The glyph box of an image glyph, drawn after the marks given.
page :: [P.Mark] -> P.ImageData -> [P.Content]
page under img = [P.Artifact P.Layout (under <> [P.ColourGlyphBox box key [P.Image (P.glyphImageRef img) box]])]

issuesOf :: [P.Mark] -> [GroundIssue]
issuesOf under = map snd (snd (flattenContents (page under halfRed)))

-- | The images of contents, with the rectangles they are drawn in.
imagesIn :: [P.Content] -> [(P.ImageData, Rect)]
imagesIn = concatMap (go . P.contentMarks)
  where
    go = concatMap $ \case
      P.Image (P.GlyphImageRef _ img) r -> [(img, r)]
      P.Clipped _ ms -> go ms
      P.Saved ms -> go ms
      P.ColourGlyphBox _ _ ms -> go ms
      _ -> []

flattenTests :: TestTree
flattenTests =
  testGroup
    "the colour glyphs flattened for print (root ADR 0644)"
    [ testCase "root ADR 0644 I4: an image glyph becomes an 8-bit DeviceCMYK image without a soft mask, on a grid of 600 pixels an inch from its lower left corner" $
        case imagesIn (fst (flattenContents (page [] halfRed))) of
          [(img, Rect x y w h)] -> do
            (P.imgColor img, P.imgBits img, P.imgAlpha img, P.imgIcc img) @?= (P.CsCmyk, 8, Nothing, Nothing)
            -- 10pt is 83.3 pixels: 84 of them, past the box on the right and the top, clipped away
            (P.imgWidth img, P.imgHeight img) @?= (84, 84)
            (x, y) @?= (Sp 1000000, Sp 2000000)
            assertBool (show (w, h)) (w >= pt10 && h >= pt10)
            BS.length (P.imgData img) @?= 84 * 84 * 4
          other -> assertFailure (show (map snd other)),
      testCase "root ADR 0644 I4: the colours of sRGB of vector marks become process colours" $ do
        let square = P.Path [P.SubPath (Sp 1000000, Sp 2000000) [P.LineTo (Sp 1600000, Sp 2000000), P.LineTo (Sp 1600000, Sp 2600000)] True]
            marks = [P.SetRgbColor 255 0 0, P.FilledPath P.NonZero square]
            (out, issues) = flattenContents [P.Artifact P.Layout [P.ColourGlyphBox box key marks]]
        issues @?= []
        [m | P.SetColor m <- concatMap P.contentMarks out] @?= [P.Swatch 0 100 100 0],
      testCase "root ADR 0644 I5: the pixels of alpha 0 are the ground, white with nothing under the box" $ do
        case imagesIn (fst (flattenContents (page [] transparent))) of
          [(img, _)] -> assertBool "all white" (BS.all (== 0) (P.imgData img))
          other -> assertFailure (show (map snd other)),
      testCase "root ADR 0644 I5: the pixels of alpha 0 are the process colour painted under the whole box, the opaque ones the colour of the image" $ do
        let under = [P.SetColor (P.Swatch 10 20 30 40), P.Rule (Rect (Sp 0) (Sp 0) (Sp 100000000) (Sp 100000000))]
        case imagesIn (fst (flattenContents (page under halfRed))) of
          [(img, _)] -> do
            let px col row = BS.unpack (BS.take 4 (BS.drop ((row * 84 + col) * 4) (P.imgData img)))
            -- the far right column: transparent, the ground; 30% of 255 is 76.5, rounded half to even
            px 83 40 @?= [26, 51, 76, 102]
            -- the far left column: opaque red
            px 0 40 @?= [0, 255, 255, 0]
          other -> assertFailure (show (map snd other)),
      testCase "root ADR 0644 I6: a fill of process colour over part of the box is the edge, G08140" $
        issuesOf [P.SetColor (P.Swatch 10 0 0 0), P.Rule (Rect (Sp 0) (Sp 0) (Sp 1300000) (Sp 100000000))] @?= [GroundEdge],
      testCase "root ADR 0644 I6: a line across the box is the edge, one that only passes near it not" $ do
        let line x = P.StrokedPath (P.LineStroke (P.solidStroke (Sp 65536)) [] 0) (P.Path [P.SubPath (Sp x, Sp 0) [P.LineTo (Sp x, Sp 100000000)] False])
        issuesOf [line 1300000] @?= [GroundEdge]
        issuesOf [line 900000] @?= [],
      testCase "root ADR 0644 I6: a figure, a gradient or another glyph under the box is the overlap, G08141" $ do
        issuesOf [P.Image (P.ImageRef 1) (Rect (Sp 0) (Sp 0) (Sp 100000000) (Sp 100000000))] @?= [GroundOverlap]
        issuesOf [P.OutlineCluster P.OutlineHorizontal (Rect (Sp 1300000) (Sp 2100000) pt10 pt10) "x" []] @?= [GroundOverlap]
        issuesOf [P.GlyphRun (P.FontRef 2) pt10 [(1, Sp 1100000, Sp 2100000)]] @?= [GroundOverlap],
      testCase "root ADRs 0644 and 0660: a named plate cannot serve as a process ground" $ do
        let fill inks op = issuesOf [P.SetColor (P.PrintSwatch (10, 0, 0, 0) inks (P.Overprint False op 0)), P.Rule (Rect (Sp 0) (Sp 0) (Sp 100000000) (Sp 100000000))]
        fill [(P.SpotInk "Gold" (0, 0, 0, 0), 65535)] False @?= [GroundSpot]
        fill [] True @?= [GroundOverlap]
        fill [] False @?= [],
      testCase "root ADR 0644 I6: the registration colour under the box is a spot colour, G08142" $
        issuesOf [W.RegistrationRules [Rect (Sp 0) (Sp 0) (Sp 100000000) (Sp 100000000)]] @?= [GroundSpot],
      testCase "root ADR 0644 I6: what is painted after the box, or apart from it, does not count" $ do
        issuesOf [P.Rule (Rect (Sp 0) (Sp 0) (Sp 900000) (Sp 900000))] @?= []
        -- touching the box at its side
        issuesOf [P.SetColor (P.Swatch 10 0 0 0), P.Rule (Rect (Sp 0) (Sp 0) (Sp 1000000) (Sp 100000000))] @?= [],
      testCase "root ADR 0644 I6: each glyph is one issue, with the keys of its glyphs, in the order drawn" $ do
        let other = Rect (Sp 2000000) (Sp 2000000) pt10 pt10
            key2 = [(P.FontRef 4, 8, "\x1F601")]
            under = [P.SetColor (P.Swatch 10 0 0 0), P.Rule (Rect (Sp 0) (Sp 0) (Sp 1300000) (Sp 100000000)), P.Rule (Rect (Sp 1800000) (Sp 0) (Sp 500000) (Sp 100000000))]
            contents = [P.Artifact P.Layout (under <> [P.ColourGlyphBox box key [], P.ColourGlyphBox other key2 []])]
        snd (flattenContents contents) @?= [(key, GroundEdge), (key2, GroundEdge)]
    ]
