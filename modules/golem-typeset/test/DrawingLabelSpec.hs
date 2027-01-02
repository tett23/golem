{- | The labels of the drawings of Emet (root ADR 0808): the order drawn, the
places, the inks and the outlines, over all short lists of paths and labels.
-}
module DrawingLabelSpec (drawingLabelTests) where

import Control.Monad (forM_, replicateM)
import Data.List (isInfixOf)
import Data.Text qualified as T
import Golem.Doc.Drawing qualified as D
import Golem.Doc.IR (MathExpr (..))
import Golem.Font (GlyphOutline (..), OutlineSegment (..))
import Golem.Length (Sp (..))
import Golem.Pdf qualified as P
import Golem.Pdf.Rect (Rect (..))
import Golem.Project.Style.Types (Style, defaultStyle)
import Golem.Typeset.DrawingLabel
import Golem.Typeset.Fonts (LoadedFonts (..), Shaped (..))
import Golem.Typeset.Label (Placed (..))
import Golem.Typeset.Svg (paintSwatch)
import Golem.Typeset.TextLayer (ClusterPart (..))
import Test.Tasty
import Test.Tasty.HUnit

drawingLabelTests :: TestTree
drawingLabelTests =
  testGroup
    "labels of drawings (root ADR 0808)"
    [ testCase "root ADR 0808 I2: the forms and the labels are in the order of the items" $
        forM_ drawings $ \(order, drawing) -> do
          let parts = drawingParts fonts style drawing
          (drawing, concatMap partOrder parts) @?= (drawing, order)
          -- no two forms follow each other
          assertBool (show drawing) (not ([True, True] `isInfixOf` [case p of PartItems _ -> True; PartLabel {} -> False | p <- parts])),
      testCase "root ADR 0808 I2: a label that draws nothing cuts nothing" $ do
        length (drawingParts fonts style (D.Drawing 90 40 "" [pathOf 1, D.Label (styleOf 2 D.AnchorStart) (0, 0) [], D.Label (styleOf 2 D.AnchorStart) (0, 0) [D.LabelText ""], pathOf 3])) @?= 1
        drawingParts fonts style (D.Drawing 90 40 "" []) @?= [],
      testCase "root ADR 0808 I3: the anchors put the left end at x, x - w/2 and x - w, on the baseline y" $
        [ (pgStart g, sbBaseline label)
        | at <- [D.AnchorStart, D.AnchorMiddle, D.AnchorEnd],
          (_, label) <- placedLabels (drawingParts fonts style (D.Drawing 90 40 "" [D.Label (styleOf 1 at) (30, 20) [D.LabelText "ab", D.LabelText "c"]])),
          g <- take 1 (labelGlyphs label)
        ]
          -- three characters of half an em of 10pt
          @?= [(30, 20), (45 / 2, 20), (15, 20)],
      testCase "root ADR 0808 I3, I10: the glyphs of the page are where the outlines of the SVG are, under every group" $
        forM_ drawings $ \(order, drawing) -> do
          let labels = placedLabels (drawingParts fonts style drawing)
              pageGlyphs = concat [markGlyphs ms | (m, label) <- labels, let (ms, _) = labelMarks fonts P.FontRef (90, 40) page m label]
              svgCorners = outlineCorners (outlinedDrawing fonts style drawing)
          -- two glyphs in each label
          (length pageGlyphs, length svgCorners) @?= (2 * length (filter fst order), 2 * length (filter fst order))
          forM_ (zip pageGlyphs svgCorners) $ \(ps, qs) ->
            forM_ (zip ps qs) $ \((x, y), (u, v)) -> do
              near drawing x (len 100 + 2 * u * 65536)
              near drawing y (len 50 + 2 * (40 - v) * 65536),
      testCase "root ADR 0808 I4: the type and the rules of a label are in its paint" $
        forM_ drawings $ \(order, drawing) ->
          [ T.pack (show swatch)
          | (m, label) <- placedLabels (drawingParts fonts style drawing),
            P.Saved (P.SetColor swatch : rest) <- fst (labelMarks fonts P.FontRef (90, 40) page m label),
            null [() | P.SetColor _ <- rest]
          ]
            @?= [T.pack (show (paintSwatch (D.processPaint (inkOf n)))) | (True, n) <- order],
      testCase "root ADR 0808 I8: a label at the edge is in, and one over it by a hundredth of a point is out" $ do
        let over x = labelOverflows (90, 40) (drawingParts fonts style (D.Drawing 90 40 "" [D.Label (styleOf 1 D.AnchorEnd) (x, 20) [D.LabelText "ab"]]))
        over 90 @?= []
        over (90 + 1 / 100) @?= [("ab", "右に 0.01pt")]
        over (90 + 1 / 100000) @?= [("ab", "右に 0.01pt")]
        labelOverflows (90, 40) (drawingParts fonts style (D.Drawing 90 40 "" [D.Label (styleOf 1 D.AnchorEnd) (5, 5) [D.LabelText "ab"]])) @?= [("ab", "左に 5pt、上に 3.8pt")]
    ]

near :: (Show a) => a -> Rational -> Rational -> Assertion
near what x y = assertBool (show what <> ": " <> show (fromRational x :: Double, fromRational y :: Double)) (abs (x - y) <= 65536 / 100)

len :: Rational -> Rational
len = (* 65536)

page :: Rect
page = Rect (Sp (100 * 65536)) (Sp (50 * 65536)) (Sp (180 * 65536)) (Sp (80 * 65536))

-- | Every list of paths and labels to the length of three, alone and in a group with each transform; labels with True.
drawings :: [([(Bool, Integer)], D.ResolvedDrawing)]
drawings =
  [ (zip kinds [1 ..], D.Drawing 90 40 "" items)
  | n <- [0 .. 3],
    kinds <- replicateM n [False, True],
    let made = zipWith one [1 ..] kinds,
    items <- made : [take k made <> [D.Group t (drop k made)] | t <- transforms, k <- [0 .. n]]
  ]
  where
    one i label = if label then D.Label (styleOf i (toEnum (fromInteger (i `mod` 3)))) (20 + 5 * fromInteger i, 20) [D.LabelText "ab"] else pathOf i

transforms :: [D.Transform]
transforms = [D.Translate 3 4, D.Rotate 30 45 20, D.Matrix (1 / 2) 0 0 (1 / 2) 0 0]

pathOf :: Integer -> D.Item D.Paint D.Shading MathExpr
pathOf i = D.Path (Just (D.SolidFill (D.processPaint (inkOf i)))) Nothing [D.MoveTo (0, 0), D.LineTo (9, 0), D.LineTo (0, 9), D.ClosePath]

inkOf :: Integer -> D.ProcessColor
inkOf i = (fromInteger i, 0, 0, 0)

styleOf :: Integer -> D.LabelAnchor -> D.LabelStyle D.Paint
styleOf i = D.LabelStyle Nothing 10 (D.processPaint (inkOf i))

-- | The items of a part: a label with True, by its cyan.
partOrder :: DrawingPart -> [(Bool, Integer)]
partOrder = \case
  PartLabel _ label -> [(True, i) | i <- [1 .. 3], D.processPaint (inkOf i) == sbPaint label]
  PartItems drawing -> concatMap item (P.drItems drawing)
  where
    item = \case
      P.DrawGroup _ _ children -> concatMap item children
      P.DrawProcessPath (Just swatch) _ _ -> [(False, i) | i <- [1 .. 3], paintSwatch (D.processPaint (inkOf i)) == swatch]
      _ -> []

-- | The origin of each glyph and the end of its em along the baseline, on the page.
markGlyphs :: [P.Mark] -> [[(Rational, Rational)]]
markGlyphs = concatMap $ \case
  P.Saved ms -> markGlyphs ms
  P.ActualText _ ms -> markGlyphs ms
  P.PendingText _ ms -> markGlyphs ms
  P.GlyphRun _ size gs -> [[at x y, at (x + size) y] | (_, x, y) <- gs]
  P.TransformedGlyphRun _ (Sp size) _ gs -> [[at x y, (sp x + a * fromInteger size, sp y + b * fromInteger size)] | ((a, b, _, _), _, x, y) <- gs]
  _ -> []
  where
    at x y = (sp x, sp y)
    sp (Sp v) = fromInteger v

-- | The first two corners of each outline: the origin of the glyph and the end of its em, with the groups applied.
outlineCorners :: D.ResolvedDrawing -> [[(Rational, Rational)]]
outlineCorners = \case
  D.Drawing _ _ _ items -> concatMap (go id) items
  D.PdfProgram {} -> []
  where
    go f = \case
      D.Path _ _ [D.MoveTo p, D.LineTo q, D.LineTo _, D.ClosePath, D.MoveTo _] -> [[f p, f q]]
      D.Path {} -> []
      D.Group t children -> concatMap (go (f . moved t)) children
      D.Label {} -> []
    moved t (x, y) = case t of
      D.Translate dx dy -> (x + dx, y + dy)
      D.Matrix a b c d e f' -> (a * x + c * y + e, b * x + d * y + f')
      D.Rotate deg cx cy ->
        let angle = fromRational deg * pi / 180 :: Double
            (c, s) = (toRational (cos angle), toRational (sin angle))
         in (cx + c * (x - cx) - s * (y - cy), cy + s * (x - cx) + c * (y - cy))

style :: Style
style = defaultStyle

-- | Half an em a character, and an outline that starts along the baseline.
fonts :: LoadedFonts
fonts =
  LoadedFonts
    { lfAdvance = \_ _ -> 1 / 2,
      lfWordAdvance = \_ t -> fromIntegral (T.length t) / 2,
      lfPairKern = \_ _ _ -> 0,
      lfShape = \_ t -> [Shaped 0 (fromEnum c) (1 / 2) (T.singleton c) False i (0, 0) ClusterWhole 1 | (i, c) <- zip [0 ..] (T.unpack t)],
      lfGlyphOutline = \_ _ -> OutlinePath [OutlineMove (0, 0), OutlineLine (1, 0), OutlineLine (0, 1), OutlineClose, OutlineMove (0, 0)],
      lfColour = const Nothing,
      lfUnicodeFont = Nothing,
      lfCode = const id,
      lfEmbed = unused,
      lfEmBoxCentral = const (38 / 100),
      lfCapHeight = const (7 / 10),
      lfFaceDigest = const "",
      lfFaceFile = const ("a.otf", "cff"),
      lfInkBox = \_ _ -> Nothing,
      lfRoleFeatures = const [],
      lfPunctuationProportional = const False,
      lfHasFeature = \_ _ -> False,
      lfFontOf = const Nothing,
      lfGeneration = 0
    }
  where
    unused = error "lfEmbed is not used"
