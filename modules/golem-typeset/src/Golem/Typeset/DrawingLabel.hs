{- | The labels of the drawings of Emet (root ADR 0808): their type set at a
point, the drawing cut at them for the PDF, and the drawing with their
outlines for an SVG.
-}
module Golem.Typeset.DrawingLabel
  ( SetLabel (..),
    PartText (..),
    Matrix6 (..),
    DrawingPart (..),
    drawingParts,
    placedLabels,
    labelPaints,
    labelGlyphs,
    labelOverflows,
    LabelGlyph (..),
    labelMarks,
    unoutlined,
    missingInLabels,
    outlinedDrawing,
  )
where

import Data.Function (on)
import Data.List (nub)
import Data.List.NonEmpty qualified as NonEmpty
import Data.Maybe (fromMaybe)
import Data.Ratio ((%))
import Data.Text (Text)
import Data.Text qualified as T
import GHC.Generics (Generic)
import Golem.Doc.Drawing qualified as D
import Golem.Doc.IR (MathExpr)
import Golem.Font (GlyphOutline (..), NonOutlineGlyph (..))
import Golem.Length (Sp (..))
import Golem.Length.Decimal (showRationalDigits)
import Golem.Math.Layout qualified as ML
import Golem.Math.Syntax (mathExprToTex)
import Golem.Pdf qualified as P
import Golem.Pdf.Rect (Rect (..))
import Golem.Project.Style.Types (Style)
import Golem.Syntax.SameKey (SameKey)
import Golem.Typeset.Fonts (LoadedFonts (..), bodyRole)
import Golem.Typeset.Label
import Golem.Typeset.Svg (Matrix6 (..), layoutDrawing, paintSwatch, transformMatrix)
import Golem.Typeset.TextLayer (ClusterPart (..))

identity :: Matrix6
identity = Matrix6 1 0 0 1 0 0

-- | The matrix of the inner one, then the outer one.
after :: Matrix6 -> Matrix6 -> Matrix6
after outer@(Matrix6 a b c d _ _) (Matrix6 a' b' c' d' e' f') =
  let (e, f) = apply outer (e', f')
   in Matrix6 (a * a' + c * b') (b * a' + d * b') (a * c' + c * d') (b * c' + d * d') e f

apply :: Matrix6 -> (Rational, Rational) -> (Rational, Rational)
apply (Matrix6 a b c d e f) (x, y) = (a * x + c * y + e, b * x + d * y + f)

{- | A label set: its colour, its role, its size and its baseline, its parts
from left to right with where they start and end in the drawing, before
its groups move it.
-}
data SetLabel = SetLabel
  { sbPaint :: !D.Paint,
    sbRole :: !Text,
    sbSize :: !Rational,
    sbBaseline :: !Rational,
    -- | the parts that draw something
    sbParts :: ![(PartText, PlacedPart Rational)],
    -- | the label as it is written, for messages
    sbSource :: !Text
  }
  deriving stock (Eq, Show, Generic)
  deriving anyclass (SameKey)

-- | The text a part stands for, and how far a part is above and below the baseline.
data PartText = PartText
  { ltText :: !Text,
    ltMath :: !Bool,
    ltAbove :: !Rational,
    ltBelow :: !Rational
  }
  deriving stock (Eq, Show, Generic)
  deriving anyclass (SameKey)

setLabel :: LoadedFonts -> Style -> D.LabelStyle D.Paint -> (Rational, Rational) -> [D.LabelPart MathExpr] -> SetLabel
setLabel fonts style st (x, y) parts =
  SetLabel
    { sbPaint = D.lsFill st,
      sbRole = role,
      sbSize = size,
      sbBaseline = y,
      sbParts = [(of', part) | ((of', _), part) <- zip pieces (placedFrom left), not (null (ppItems part) && null (ppMissing part))],
      sbSource = T.concat [case p of D.LabelText t -> t; D.LabelMath source _ -> source | p <- parts]
    }
  where
    role = fromMaybe (bodyRole style) (D.lsFont st)
    size = D.lsSize st
    pieces = [(of', piece) | p <- parts, Just piece <- [setPiece fonts role (pieceOf p)], let of' = spanOf p piece]
    placedFrom start = placeParts start [((* size), piece) | (_, piece) <- pieces]
    width = sum [ppEnd part - ppStart part | part <- placedFrom 0]
    left = case D.lsAnchor st of
      D.AnchorStart -> x
      D.AnchorMiddle -> x - width / 2
      D.AnchorEnd -> x - width
    pieceOf = \case
      D.LabelText t -> TextPiece t
      D.LabelMath _ expr -> MathPiece expr
    spanOf p piece = case (p, piece) of
      (D.LabelMath _ expr, SetMath _ box) -> PartText (mathExprToTex expr) True (size * ML.bH box) (size * ML.bD box)
      (D.LabelMath source _, _) -> PartText source True (size * emAbove) (size * emBelow)
      (D.LabelText t, _) -> PartText t False (size * emAbove) (size * emBelow)

-- | The em box of a text about its baseline (root ADR 0808).
emAbove, emBelow :: Rational
emAbove = 88 % 100
emBelow = 12 % 100

-- | A drawing cut at its labels, in the order drawn: what is between them, and each label with the matrix of its groups.
data DrawingPart = PartItems !P.Drawing | PartLabel !Matrix6 !SetLabel
  deriving stock (Eq, Show)

{- | The parts of a drawing. The groups round a label are round each of the
pieces beside it; a label that draws nothing cuts nothing.
-}
drawingParts :: LoadedFonts -> Style -> D.ResolvedDrawing -> [DrawingPart]
drawingParts fonts style drawing = case drawing of
  D.PdfProgram {} -> [PartItems (layoutDrawing drawing)]
  D.Drawing w h alt items ->
    [ case piece of
        Left between -> PartItems (layoutDrawing (D.Drawing w h alt between))
        Right (m, label) -> PartLabel m label
    | piece <- cut identity items
    ]
  where
    cut m = joined . concatMap (one m)
    one m = \case
      item@D.Path {} -> [Left [item]]
      D.Group t children ->
        [either (\is -> Left [D.Group t is]) Right piece | piece <- cut (m `after` transformMatrix t) children]
      D.Label st at parts -> let label = setLabel fonts style st at parts in [Right (m, label) | not (null (sbParts label))]
    joined = \case
      Left a : Left b : rest -> joined (Left (a <> b) : rest)
      piece : rest -> piece : joined rest
      [] -> []

placedLabels :: [DrawingPart] -> [(Matrix6, SetLabel)]
placedLabels parts = [(m, label) | PartLabel m label <- parts]

-- | The colours of the labels that draw a glyph of a font (root ADR 0808).
labelPaints :: [DrawingPart] -> [P.Swatch]
labelPaints parts = [paintSwatch (sbPaint label) | (_, label) <- placedLabels parts, any ((/= 0) . pgGlyph) (labelGlyphs label)]

labelGlyphs :: SetLabel -> [Placed Rational]
labelGlyphs label = [g | (_, part) <- sbParts label, g@PlacedGlyph {} <- ppItems part]

-- | The labels out of a drawing of a size, each with how far it is out, for G08159 (root ADR 0808).
labelOverflows :: (Rational, Rational) -> [DrawingPart] -> [(Text, Text)]
labelOverflows (w, h) parts =
  [ (sbSource label, T.intercalate "、" [side <> "に " <> distance by <> "pt" | (side, by) <- sides, by > 0])
  | (m, label) <- placedLabels parts,
    let corners =
          [ apply m (x, y)
          | (of', part) <- sbParts label,
            x <- [ppStart part, ppEnd part],
            y <- [sbBaseline label - ltAbove of', sbBaseline label + ltBelow of']
          ]
        (xs, ys) = unzip corners
        sides = [("左", negate (minimum xs)), ("右", maximum xs - w), ("上", negate (minimum ys)), ("下", maximum ys - h)],
    any ((> 0) . snd) sides
  ]
  where
    -- up to the hundredth, so that no distance is written as 0
    distance by = showRationalDigits 2 (toRational (ceiling (by * 100) :: Integer) / 100)

-- | A glyph of a label on the paper.
data LabelGlyph = LabelGlyph
  { lgFace :: !Int,
    lgGlyph :: !Int,
    lgText :: !Text,
    lgCluster :: !ClusterPart,
    -- | its size on the paper, by the scale of the lines of root ADR 0794
    lgSize :: !Sp,
    lgBox :: !Rect
  }

{- | The marks of a label of a drawing of a size placed on a rectangle of the
page, and its glyphs. The function gives the font of a face. A text waits for
the ToUnicode entries in 'P.PendingText' (root ADR 0898).
-}
labelMarks :: LoadedFonts -> (Int -> P.FontRef) -> (Rational, Rational) -> Rect -> Matrix6 -> SetLabel -> ([P.Mark], [LabelGlyph])
labelMarks fonts fontOf (w, h) (Rect left bottom width height) m label =
  ([P.Saved (P.SetColor (paintSwatch (sbPaint label)) : concatMap partMarks (sbParts label))], concatMap partGlyphs (sbParts label))
  where
    size = sbSize label
    len (Sp v) = fromInteger v :: Rational
    (sx, sy) = (len width / w, len height / h)
    -- a point of the drawing on the page, in sp, y up
    page p = let (u, v) = apply m p in (len left + sx * u, len bottom + len height - sy * v)
    rounded (x, y) = (Sp (round x), Sp (round y))
    Matrix6 a b c d _ _ = m
    -- the axes of the type on the page: along the baseline, and up from it
    axes = (sx * a, negate (sy * b), negate (sx * c), sy * d)
    -- the matrix of the type written with four digits, its largest number 1
    largest = let (p, q, r, s) = axes in maximum (map abs [p, q, r, s])
    turned = let (p, q, r, s) = axes in (p / largest, q / largest, r / largest, s / largest)
    upright = let (p, q, r, s) = turned in map (round . (* 10000)) [p, q, r, s] == [10000, 0, 0, 10000 :: Integer]
    -- a point from the baseline of the label, y up, in points of the drawing
    onPage (x, up) = page (x, sbBaseline label - up)
    origin g = onPage (pgStart g + size * (fst (pgAt g) + fst (pgOffset g)), size * (snd (pgAt g) + snd (pgOffset g)))
    partMarks (of', part)
      | null marks = []
      | ltMath of' = if T.null (ltText of') then marks else [P.ActualText (ltText of') marks]
      | otherwise = [P.PendingText [P.TextCluster [(fontOf (pgFace g), pgGlyph g) | g@PlacedGlyph {} <- ppItems part] (ltText of')] marks]
      where
        marks = concatMap run (NonEmpty.groupBy ((==) `on` runKey) (ppItems part))
    runKey = \case
      g@PlacedGlyph {} -> Just (pgFace g, pgSize g)
      PlacedRule {} -> Nothing
    run items = case NonEmpty.head items of
      g@PlacedGlyph {} ->
        let glyphs = [(lfCode fonts (pgFace i) (pgGlyph i), rounded (origin i)) | i@PlacedGlyph {} <- NonEmpty.toList items]
            typeSize = Sp (max 1 (round (largest * size * pgSize g)))
         in [ if upright
                then P.GlyphRun (fontOf (pgFace g)) typeSize [(code, x, y) | (code, (x, y)) <- glyphs]
                else P.TransformedGlyphRun (fontOf (pgFace g)) typeSize 0 [(turned, code, x, y) | (code, (x, y)) <- glyphs]
            ]
      PlacedRule {} -> [ruleMark start x y rw rh | PlacedRule start x y rw rh <- NonEmpty.toList items]
    ruleMark start x y rw rh =
      let corner (u, up) = rounded (onPage (start + size * u, size * up))
          (first', others) = (corner (x, y), map corner [(x + rw, y), (x + rw, y + rh), (x, y + rh)])
       in if upright
            then P.Rule (boundsOf (first' : others))
            else P.FilledPath P.NonZero (P.Path [P.SubPath first' (map P.LineTo others) True])
    boundsOf ps =
      let (xs, ys) = unzip ps
       in Rect (minimum xs) (minimum ys) (maximum xs - minimum xs) (maximum ys - minimum ys)
    partGlyphs (_, part) =
      [ LabelGlyph (pgFace g) (pgGlyph g) (pgText g) (pgCluster g) (onPaper (size * pgSize g)) (boundsOf [rounded (onPage p) | p <- square (originEm g) (size * pgSize g)])
      | g@PlacedGlyph {} <- ppItems part
      ]
        <> [LabelGlyph face 0 (T.singleton ch) ClusterWhole (onPaper size) (boundsOf [rounded (onPage p) | p <- square (ppStart part, 0) size]) | (face, ch) <- ppMissing part]
    originEm g = (pgStart g + size * (fst (pgAt g) + fst (pgOffset g)), size * (snd (pgAt g) + snd (pgOffset g)))
    square (x, y) s = [(x, y), (x + s, y), (x + s, y + s), (x, y + s)]
    onPaper = P.weightOnPaper (a, b, c, d) (sx, sy)

-- | The reasons the glyphs of the labels have no outline, each once, for G08127 (root ADR 0808).
unoutlined :: LoadedFonts -> [DrawingPart] -> [Text]
unoutlined fonts parts =
  nub
    [ why
    | (_, label) <- placedLabels parts,
      g <- labelGlyphs label,
      pgGlyph g /= 0,
      Left why <- [outlineOf fonts label g]
    ]

outlineOf :: LoadedFonts -> SetLabel -> Placed Rational -> Either Text [D.Segment]
outlineOf fonts label = \case
  PlacedRule start x y w h ->
    let at = place start
     in Right [D.MoveTo (at (x, y)), D.LineTo (at (x + w, y)), D.LineTo (at (x + w, y + h)), D.LineTo (at (x, y + h)), D.ClosePath]
  g -> case lfGlyphOutline fonts (pgFace g) (pgGlyph g) of
    OutlinePath segments ->
      let (ax, ay) = pgAt g
          (ox, oy) = pgOffset g
       in Right (outlineSegments (\(x, y) -> place (pgStart g) (ax + ox + pgSize g * x, ay + oy + pgSize g * y)) segments)
    OutlineUnconvertible kind -> Left ((if kind == ColorGlyph then "カラーのグリフ" else "ビットマップのグリフ") <> "は輪郭を持たないため、図版のラベルに使えません: " <> pgText g)
    OutlineReadFailure -> Left ("図版のラベルのグリフの輪郭を読み取れません: " <> pgText g)
  where
    place start (x, y) = (start + sbSize label * x, sbBaseline label - sbSize label * y)

-- | The characters of the labels no font has, each once with the file of its font, in the order drawn.
missingInLabels :: LoadedFonts -> [DrawingPart] -> [(Text, FilePath)]
missingInLabels fonts parts =
  nub
    [ (t, fst (lfFaceFile fonts face))
    | (_, label) <- placedLabels parts,
      (_, part) <- sbParts label,
      (t, face) <- [(pgText g, pgFace g) | g@PlacedGlyph {} <- ppItems part, pgGlyph g == 0] <> [(T.singleton c, face) | (face, c) <- ppMissing part]
    ]

-- | The drawing with each label as the paths of its glyphs and rules; one that cannot be outlined is left out ('unoutlined').
outlinedDrawing :: LoadedFonts -> Style -> D.ResolvedDrawing -> D.ResolvedDrawing
outlinedDrawing fonts style = \case
  D.Drawing w h alt items -> D.Drawing w h alt (concatMap one items)
  program -> program
  where
    one = \case
      D.Group t children -> [D.Group t (concatMap one children)]
      D.Label st at parts ->
        let label = setLabel fonts style st at parts
         in [ D.Path (Just (D.SolidFill (sbPaint label))) Nothing segments
            | (_, part) <- sbParts label,
              item <- ppItems part,
              Right segments@(_ : _) <- [outlineOf fonts label item]
            ]
      item -> [item]
