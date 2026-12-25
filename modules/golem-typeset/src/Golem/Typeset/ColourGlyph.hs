{- | Colour glyphs in the PDF (root ADR 0596): the paint of a COLR glyph,
as sofel gives it, drawn with vector marks where the PDF keeps its
meaning, else as one image of the whole glyph. A glyph of CBDT or sbix
is drawn as its PNG or JPEG of the largest strike (root ADR 0594).

The paint is read into a tree first ('paintNodes'): a cycle of glyphs,
a transform, clip or group that is not closed, a coordinate that is not
finite and a command Golem does not know make the paint unusable, and
the glyph is drawn by its outline then. A glyph is drawn with vector
marks when every fill is opaque, every group composites by source over,
and every gradient is linear, or radial with one centre under a
transform that keeps circles, with stops on [0, 1] and padded ends.
Any other glyph is painted whole into an image at 600 dpi for print
and 300 dpi for the screen, on a grid fixed at the origin of the glyph,
so that the same glyph at the same size gives the same image wherever
it is drawn. Colours are interpolated with premultiplied alpha, and
composite modes follow COLR, as HarfBuzz paints them.
-}
module Golem.Typeset.ColourGlyph
  ( ColourKind (..),
    ColourIssue (..),
    Placement (..),
    ColourDrawing (..),
    drawColourGlyph,
    colourDrawable,
    PaintNode (..),
    Clip (..),
    Fill (..),
    paintNodes,
    subpaths,
  )
where

import Control.DeepSeq (NFData)
import Control.Monad (forM_, unless, when)
import Control.Monad.ST (runST)
import Data.ByteString qualified as BS
import Data.List (sortOn)
import Data.Maybe (fromMaybe)
import Data.STRef (modifySTRef', newSTRef, readSTRef)
import Data.Text (Text)
import Data.Text qualified as T
import Data.Vector.Unboxed qualified as U
import Data.Vector.Unboxed.Mutable qualified as MU
import GHC.Generics (Generic)
import Golem.Color qualified as Color
import Golem.Font (ColourFormat (..), ColourStop (..), Extend (..), GlyphBitmap (..), GlyphOutline (..), GlyphPaint (..), OutlineSegment (..), PaintColour (..), PaintCommand (..))
import Golem.Geometry qualified as G
import Golem.Length (Sp (..))
import Golem.Pdf qualified as P
import Golem.Pdf.Rect (Rect (..))
import Golem.Typeset.Fonts (ColourFace (..))

-- | How a colour glyph is drawn (root ADR 0596).
data ColourKind = VectorColour | ImageColour
  deriving stock (Eq, Ord, Show, Generic)
  deriving anyclass (NFData)

{- | Why a colour glyph is not drawn in colour: its paint is unusable
(G08129, root ADR 0596), its image is larger than an image may be
(G08133, root ADR 0596), or its bitmap cannot be read (G08131, root ADR
0594).
-}
data ColourIssue = PaintIssue !Text | ImageTooLarge | BitmapIssue !Text
  deriving stock (Eq, Ord, Show, Generic)
  deriving anyclass (NFData)

{- | Where a glyph is drawn, as its glyph run draws it: the size, the a,
b, c and d of its text matrix, its origin, the point of the glyph (in em)
that goes to the origin (the vertical origin of Identity-V, or (0, 0)),
whether it stands upright in vertical text, and whether it is fitted into
the advance of one em and the virtual body (a glyph of horizontal
shaping, turned in vertical text or not, root ADR 0644).
-}
data Placement = Placement
  { plSize :: !Sp,
    plMatrix :: !(Rational, Rational, Rational, Rational),
    plOrigin :: !(Sp, Sp),
    plAnchor :: !(Rational, Rational),
    plUpright :: !Bool,
    plFit :: !Bool
  }
  deriving stock (Eq, Show)

-- | The marks of a colour glyph and the box they paint in.
data ColourDrawing = ColourDrawing
  { cdKind :: !ColourKind,
    cdMarks :: ![P.Mark],
    cdBounds :: !Rect
  }
  deriving stock (Eq, Show)

data Clip = ClipGlyph !Int | ClipBox !(Double, Double, Double, Double)
  deriving stock (Eq, Show)

data Fill
  = Solid !PaintColour
  | Linear !(Double, Double) !(Double, Double) !(Double, Double) !Extend ![ColourStop]
  | Radial !(Double, Double) !Double !(Double, Double) !Double !Extend ![ColourStop]
  | Sweep !(Double, Double) !Double !Double !Extend ![ColourStop]
  deriving stock (Eq, Show)

-- | The paint of a glyph as a tree, in font units (y up).
data PaintNode
  = Transformed !Affine ![PaintNode]
  | ClippedBy !Clip ![PaintNode]
  | Group !Int ![PaintNode]
  | Filled !Fill
  deriving stock (Eq, Show)

-- | xx, yx, xy, yy, dx, dy: x' = xx x + xy y + dx, y' = yx x + yy y + dy.
type Affine = (Double, Double, Double, Double, Double, Double)

{- | The tree of the paint commands of a glyph, or why it cannot be painted
(root ADR 0596).
-}
paintNodes :: [PaintCommand] -> Either Text [PaintNode]
paintNodes commands = case go commands of
  Right (nodes, []) -> Right nodes
  Right (_, _ : _) -> Left unclosed
  Left why -> Left why
  where
    unclosed = "閉じていない変形、クリップまたはグループがあります"
    go [] = Right ([], [])
    go cs@(c : rest) = case c of
      PopTransform -> Right ([], cs)
      PopClip -> Right ([], cs)
      PopGroup _ -> Right ([], cs)
      PushTransform t@(a, b, cc, d, e, f)
        | all finite [a, b, cc, d, e, f] -> open (Transformed t) (== PopTransform) rest
        | otherwise -> Left infinite
      PushClipGlyph g -> open (ClippedBy (ClipGlyph g)) (== PopClip) rest
      PushClipRectangle box@(x0, y0, x1, y1)
        | all finite [x0, y0, x1, y1] -> open (ClippedBy (ClipBox box)) (== PopClip) rest
        | otherwise -> Left infinite
      PushGroup -> do
        (kids, after) <- go rest
        case after of
          PopGroup mode : more
            | mode >= 0 && mode <= 27 -> do
                (siblings, rest') <- go more
                Right (Group mode kids : siblings, rest')
            | otherwise -> Left unknown
          _ -> Left unclosed
      FillSolid colour -> leaf (Filled (Solid colour)) rest
      FillGlyph g colour -> leaf (ClippedBy (ClipGlyph g) [Filled (Solid colour)]) rest
      FillLinear p0 p1 p2 extend stops
        | all finitePoint [p0, p1, p2] && all (finite . csOffset) stops -> leaf (Filled (Linear p0 p1 p2 extend stops)) rest
        | otherwise -> Left infinite
      FillRadial c0 r0 c1 r1 extend stops
        | all finitePoint [c0, c1] && all finite [r0, r1] && all (finite . csOffset) stops -> leaf (Filled (Radial c0 r0 c1 r1 extend stops)) rest
        | otherwise -> Left infinite
      FillSweep centre start end extend stops
        | finitePoint centre && all finite [start, end] && all (finite . csOffset) stops -> leaf (Filled (Sweep centre start end extend stops)) rest
        | otherwise -> Left infinite
      PaintImage {} -> Left "グリフの中の画像を描けません"
      PaintColourGlyphFailed _ -> Left "グリフの参照が循環しています"
      PaintUnknown _ -> Left unknown
    open build closes rest = do
      (kids, after) <- go rest
      case after of
        p : more | closes p -> do
          (siblings, rest') <- go more
          Right (build kids : siblings, rest')
        _ -> Left unclosed
    leaf node rest = do
      (siblings, rest') <- go rest
      Right (node : siblings, rest')
    infinite = "有限でない座標があります"
    unknown = "Golem の知らないペイントの命令があります"
    finite x = not (isNaN x || isInfinite x)
    finitePoint (x, y) = finite x && finite y

{- | Whether a glyph of a face can be drawn in colour: its paint is COLR
and can be read (root ADR 0596), or its bitmap can be read (root ADR
0594).
-}
colourDrawable :: ColourFace -> Int -> Bool
colourDrawable face g = case cfPaint face g of
  GlyphPaint _ commands | colr face g -> either (const False) (const True) (paintNodes commands)
  _ -> maybe False (either (const False) (const True) . P.readImage . gbData) (cfBitmap face g)

colr :: ColourFace -> Int -> Bool
colr face g = case cfPaint face g of
  GlyphPaint format _ -> format == ColrV0 || format == ColrV1
  _ -> False

{- | A glyph drawn in colour, from its placement, the colour of the text
(Nothing: black) and the resolution of images in dots per inch; Nothing
for a glyph that is not drawn in colour.
-}
drawColourGlyph :: Int -> Maybe P.Swatch -> ColourFace -> Int -> Placement -> Maybe (Either ColourIssue ColourDrawing)
drawColourGlyph dpi foreground face g placement = case cfPaint face g of
  GlyphPaint _ commands | colr face g -> Just $ case paintNodes commands of
    Left why -> Left (PaintIssue why)
    Right nodes ->
      let placed = placementAffine (cfUnitsPerEm face) placement
          u = fromIntegral (cfUnitsPerEm face)
          -- the box the paint covers, in font units
          extent = do
            Rect (Sp bx) (Sp by) (Sp bw) (Sp bh) <- paintBox (PaintEnv face foreground identity (defaultBox face)) identity Nothing nodes
            pure (fromIntegral bx, fromIntegral by, fromIntegral (bx + bw), fromIntegral (by + bh))
          toPage
            | plFit placement, Just box <- extent = compose placed (fitAffine u (fromRational (cfAdvance face g) * u) box)
            | otherwise = placed
          env = PaintEnv face foreground toPage (defaultBox face)
       in case vectorMarks env toPage Nothing nodes of
            Just (marks, Just bounds) -> Right (ColourDrawing VectorColour marks bounds)
            Just (_, Nothing) -> Right (ColourDrawing VectorColour [] (emptyAt (plOrigin placement)))
            Nothing -> rasterDrawing dpi env placement nodes
  _ -> bitmapDrawing face g placement
  where
    emptyAt (x, y) = Rect x y 0 0

{- | The image of a bitmap glyph in the box of its strike's metrics, on the
page (root ADR 0594). A glyph upright in vertical text is shrunk about its
centre to the em when its advance, width or height is larger, and the
centre of its box goes to the centre line of the line, the x of its
vertical origin (root ADR 0629). A glyph turned in vertical text turns its
image with it, by the 90 degrees of its matrix, without shrinking it
(root ADR 0629). The image is drawn without the slant of the run.
-}

{- | From the drawing of a glyph to the drawing fitted into the advance of
one em and the virtual body (root ADR 0644), in units of u to the em, from
its advance and the box of its drawing (left, bottom, right, top): when the
advance or the larger side of the box is more than the em, the drawing is
scaled uniformly so that its larger side is at most the em, its centre
moved to the middle of the advance of at most one em and to the centre of
the virtual body, 0.38 em above the baseline. Otherwise it stays.
-}
fitAffine :: Double -> Double -> (Double, Double, Double, Double) -> Affine
fitAffine u advance (l, b, r, t)
  | advance <= u && largest <= u = identity
  | otherwise = (s, 0, 0, s, min advance u / 2 - s * (l + r) / 2, 0.38 * u - s * (b + t) / 2)
  where
    largest = max (r - l) (t - b)
    s = if largest > u then u / largest else 1

identity :: Affine
identity = (1, 0, 0, 1, 0, 0)

bitmapDrawing :: ColourFace -> Int -> Placement -> Maybe (Either ColourIssue ColourDrawing)
bitmapDrawing face g placement = do
  raw <- cfBitmap face g
  let decoded = P.readImage (gbData raw)
      -- sofel gives no size for a JPEG of sbix: its size is the image's, its origin the bottom left corner
      bm = case decoded of
        Right img
          | gbWidth raw == 0 || gbHeight raw == 0 ->
              raw {gbWidth = P.imgWidth img, gbHeight = P.imgHeight img, gbBearingY = gbBearingY raw + P.imgHeight img}
        _ -> raw
      ppemX = fromIntegral (if gbPpemX bm > 0 then gbPpemX bm else gbPpemY bm) :: Double
      ppemY = fromIntegral (if gbPpemY bm > 0 then gbPpemY bm else gbPpemX bm) :: Double
      left = fromIntegral (gbBearingX bm) / ppemX
      top = fromIntegral (gbBearingY bm) / ppemY
      w = fromIntegral (gbWidth bm) / ppemX
      h = fromIntegral (gbHeight bm) / ppemY
      advance = fromIntegral (gbAdvance bm) / ppemX
      vertical = plUpright placement
      largest = maximum [advance, w, h]
      scale = if vertical && largest > 1 then 1 / largest else 1
      (cx, cy) = (left + w / 2, top - h / 2)
      -- upright in vertical text: the centre on the vertical origin, the centre line of the line
      across = case plAnchor placement of
        (ax, _) | vertical && ax /= 0 -> fromRational ax
        _ -> cx
      corner (px, py) = (across + scale * (px - cx), cy + scale * (py - cy))
      u = fromIntegral (cfUnitsPerEm face)
      fit
        | plFit placement && not vertical = fitAffine u (fromRational (cfAdvance face g) * u) (left * u, (top - h) * u, (left + w) * u, top * u)
        | otherwise = identity
      m = compose (placementAffine (cfUnitsPerEm face) placement) fit
      points = [toSp (apply m (x * u, y * u)) | (x, y) <- map corner [(left, top - h), (left + w, top)]]
      rect = case points of
        [(x0, y0), (x1, y1)] -> Rect (min x0 x1) (min y0 y1) (abs (x1 - x0)) (abs (y1 - y0))
        _ -> Rect 0 0 0 0
      -- turned 90 degrees in vertical text: the image turned into the rectangle, as wide as it is high
      draw ref = case plMatrix placement of
        (0, b, _, _)
          | b < 0 -> P.Turned P.TurnedRight rect [P.Image ref (Rect 0 0 (rectH rect) (rectW rect))]
          | b > 0 -> P.Turned P.TurnedLeft rect [P.Image ref (Rect 0 0 (rectH rect) (rectW rect))]
        _ -> P.Image ref rect
  pure $ case decoded of
    Left why -> Left (BitmapIssue (T.pack why))
    Right img -> Right (ColourDrawing ImageColour [draw (P.glyphImageRef img)] rect)

data PaintEnv = PaintEnv
  { peFace :: ColourFace,
    peForeground :: Maybe P.Swatch,
    peToPage :: Affine,
    -- | the box an unclipped fill paints, in font units
    peDefault :: (Double, Double, Double, Double)
  }

-- | The em box of a face in font units, from the baseline down 0.12 em.
defaultBox :: ColourFace -> (Double, Double, Double, Double)
defaultBox face = let u = fromIntegral (cfUnitsPerEm face) in (0, -(0.12 * u), u, 0.88 * u)

{- | From font units to the page in sp: the matrix of the glyph run, scaled
by the size over the units per em, about the anchor.
-}
placementAffine :: Int -> Placement -> Affine
placementAffine upem (Placement size (a, b, c, d) (x, y) (ax, ay) _ _) =
  let s = fromIntegral (unSp size) / fromIntegral upem
      sz = fromIntegral (unSp size)
      r = fromRational :: Rational -> Double
   in ( s * r a,
        s * r b,
        s * r c,
        s * r d,
        fromIntegral (unSp x) - sz * (r a * r ax + r c * r ay),
        fromIntegral (unSp y) - sz * (r b * r ax + r d * r ay)
      )

compose :: Affine -> Affine -> Affine
compose (a, b, c, d, e, f) (a', b', c', d', e', f') =
  (a * a' + c * b', b * a' + d * b', a * c' + c * d', b * c' + d * d', a * e' + c * f' + e, b * e' + d * f' + f)

apply :: Affine -> (Double, Double) -> (Double, Double)
apply (a, b, c, d, e, f) (x, y) = (a * x + c * y + e, b * x + d * y + f)

invert :: Affine -> Maybe Affine
invert (a, b, c, d, e, f)
  | abs det < 1e-12 = Nothing
  | otherwise =
      let ia = d / det
          ib = negate b / det
          ic = negate c / det
          id' = a / det
       in Just (ia, ib, ic, id', negate (ia * e + ic * f), negate (ib * e + id' * f))
  where
    det = a * d - b * c

-- | The page path of a clip under a transform, in sp.
clipPath :: ColourFace -> Affine -> Clip -> G.Path
clipPath face m = \case
  ClipGlyph g -> case cfLayerOutline face g of
    OutlinePath segments ->
      let u = fromIntegral (cfUnitsPerEm face)
       in G.Path (subpaths (\(px, py) -> toSp (apply m (fromRational px * u, fromRational py * u))) segments)
    _ -> G.Path []
  ClipBox (x0, y0, x1, y1) ->
    let corners = map (toSp . apply m) [(x0, y0), (x1, y0), (x1, y1), (x0, y1)]
     in case corners of
          p : ps -> G.Path [G.SubPath p (map G.LineTo ps) True]
          [] -> G.Path []

toSp :: (Double, Double) -> (Sp, Sp)
toSp (x, y) = (Sp (round x), Sp (round y))

pathBox :: G.Path -> Maybe Rect
pathBox (G.Path subs) = case concatMap points subs of
  [] -> Nothing
  ps ->
    let xs = map fst ps
        ys = map snd ps
        x = minimum xs
        y = minimum ys
     in Just (Rect x y (maximum xs - x) (maximum ys - y))
  where
    points s = G.subStart s : concatMap seg (G.subSegments s)
    seg (G.LineTo p) = [p]
    seg (G.CurveTo p q r) = [p, q, r]

boxPath :: Rect -> G.Path
boxPath (Rect x y w h) = G.Path [G.SubPath (x, y) [G.LineTo (x + w, y), G.LineTo (x + w, y + h), G.LineTo (x, y + h)] True]

unionBox :: Maybe Rect -> Maybe Rect -> Maybe Rect
unionBox Nothing r = r
unionBox r Nothing = r
unionBox (Just (Rect x y w h)) (Just (Rect u v a b)) =
  let l = min x u
      bot = min y v
   in Just (Rect l bot (max (x + w) (u + a) - l) (max (y + h) (v + b) - bot))

-- | The page box an unclipped fill paints under a transform.
defaultRegion :: PaintEnv -> Affine -> Rect
defaultRegion env m = fromMaybe (Rect 0 0 0 0) (pathBox (clipPath (peFace env) m (ClipBox (peDefault env))))

{- | The vector marks of a paint and the box they paint in, or Nothing when
the PDF cannot keep its meaning (root ADR 0596). The region is the box of
the innermost clip.
-}
vectorMarks :: PaintEnv -> Affine -> Maybe Rect -> [PaintNode] -> Maybe ([P.Mark], Maybe Rect)
vectorMarks env m region nodes = do
  parts <- traverse one nodes
  pure (concatMap fst parts, foldr (unionBox . snd) Nothing parts)
  where
    face = peFace env
    one = \case
      Transformed t kids -> vectorMarks env (compose m t) region kids
      ClippedBy clip [Filled (Solid colour)] -> do
        let path = clipPath face m clip
        set <- solidColour colour
        pure ([P.Saved (set <> [P.FilledPath G.NonZero path]) | not (emptyPath path)], pathBox path)
      ClippedBy clip kids -> do
        let path = clipPath face m clip
        (inner, box) <- vectorMarks env m (pathBox path) kids
        pure ([P.ClippedPath path inner | not (emptyPath path), not (null inner)], if emptyPath path then Nothing else intersectBox (pathBox path) box)
      Group 3 kids -> do
        (inner, box) <- vectorMarks env m region kids
        pure ([P.Saved inner | not (null inner)], box)
      Group _ _ -> Nothing
      Filled fill -> do
        let area = fromMaybe (defaultRegion env m) region
        marks <- fillMarks env m area fill
        pure (marks, Just area)
    emptyPath (G.Path ps) = null ps
    intersectBox (Just (Rect x y w h)) (Just (Rect u v a b)) =
      let l = max x u
          bot = max y v
          r = min (x + w) (u + a)
          t = min (y + h) (v + b)
       in if r < l || t < bot then Nothing else Just (Rect l bot (r - l) (t - bot))
    intersectBox _ _ = Nothing
    solidColour = \case
      PaletteColour r g b 255 -> Just [P.SetRgbColor (fromIntegral r) (fromIntegral g) (fromIntegral b)]
      PaletteColour {} -> Nothing
      ForegroundColour alpha
        | alpha >= 1 -> Just []
        | otherwise -> Nothing

fillMarks :: PaintEnv -> Affine -> Rect -> Fill -> Maybe [P.Mark]
fillMarks env m area = \case
  Solid (PaletteColour r g b 255) -> Just [P.Saved [P.SetRgbColor (fromIntegral r) (fromIntegral g) (fromIntegral b), P.FilledPath G.NonZero (boxPath area)]]
  Solid (ForegroundColour alpha) | alpha >= 1 -> Just [P.Saved [P.FilledPath G.NonZero (boxPath area)]]
  Solid _ -> Nothing
  Linear p0 p1 p2 ExtendPad stops -> do
    colours <- opaqueStops env stops
    let (q0, q1, q2) = (apply m p0, apply m p1, apply m p2)
        (a0, a1) = reduceLinear q0 q1 q2
    if distance a0 a1 < 1e-6 then Nothing else Just ()
    pure [P.GradientPath G.NonZero (boxPath area) (P.Gradient (P.Axial (pt a0) (pt a1)) (P.RgbGradient colours))]
  Radial c0 r0 c1 r1 ExtendPad stops
    | distance c0 c1 < 1e-9,
      r1 > r0,
      r0 >= 0 -> do
        scale <- similarity m
        sorted <- traverse (\s -> Just s {csOffset = (r0 + csOffset s * (r1 - r0)) / r1}) stops
        colours <- opaqueStops env sorted
        let centre = apply m c0
        pure [P.GradientPath G.NonZero (boxPath area) (P.Gradient (P.Concentric (pt centre) (toRational (scale * r1 / 65536))) (P.RgbGradient colours))]
  _ -> Nothing
  where
    pt (x, y) = (toRational x / 65536, toRational y / 65536)

-- | The scale of a transform that keeps circles, or Nothing.
similarity :: Affine -> Maybe Double
similarity (a, b, c, d, _, _)
  | close a d && close b (negate c) = Just (sqrt (abs (a * d - b * c)))
  | close a (negate d) && close b c = Just (sqrt (abs (a * d - b * c)))
  | otherwise = Nothing
  where
    close x y = abs (x - y) <= 1e-9 * max 1 (max (abs x) (abs y))

distance :: (Double, Double) -> (Double, Double) -> Double
distance (x, y) (u, v) = sqrt ((x - u) ^ (2 :: Int) + (y - v) ^ (2 :: Int))

-- | The axis of a linear gradient of COLR: p1 moved to the line through p0 perpendicular to p2 - p0.
reduceLinear :: (Double, Double) -> (Double, Double) -> (Double, Double) -> ((Double, Double), (Double, Double))
reduceLinear p0@(x0, y0) (x1, y1) (x2, y2) =
  let (qx, qy) = (x2 - x0, y2 - y0)
      s = qx * qx + qy * qy
   in if s < 1e-12
        then (p0, (x1, y1))
        else
          let k = (qx * (x1 - x0) + qy * (y1 - y0)) / s
           in (p0, (x1 - k * qx, y1 - k * qy))

{- | The stops of a gradient the PDF draws: opaque, on [0, 1], strictly
increasing, with the ends at 0 and 1 (the colour of the nearest stop).
-}
opaqueStops :: PaintEnv -> [ColourStop] -> Maybe [(Rational, Color.Rgb8)]
opaqueStops env stops = do
  let sorted = sortOn csOffset stops
  colours <- traverse (\s -> (,) (csOffset s) <$> opaque (csColour s)) sorted
  ((lo, first), (hi, final)) <- case colours of
    [] -> Nothing
    c : _ -> Just (c, last colours)
  let offsets = map fst colours
  if all (\o -> o >= 0 && o <= 1) offsets && and (zipWith (<) offsets (drop 1 offsets)) then Just () else Nothing
  let padded = [(0, first) | lo > 0] <> colours <> [(1, final) | hi < 1]
  pure [(toRational o, c) | (o, c) <- padded]
  where
    opaque = \case
      PaletteColour r g b 255 -> Just (Color.rgb8Clamped (fromIntegral r) (fromIntegral g) (fromIntegral b))
      PaletteColour {} -> Nothing
      ForegroundColour alpha
        | alpha >= 1 -> let (r, g, b) = foregroundRgb (peForeground env) in Just (Color.rgb8Clamped r g b)
        | otherwise -> Nothing

foregroundRgb :: Maybe P.Swatch -> (Int, Int, Int)
foregroundRgb = \case
  Just (P.Swatch c m y k) -> P.cmykToRgb (c, m, y, k)
  Just (P.PrintSwatch alternate _ _) -> P.cmykToRgb alternate
  Nothing -> (0, 0, 0)

-- | Segments in em to subpaths of the page, quadratic curves raised to cubic ones.
subpaths :: ((Rational, Rational) -> G.Point) -> [OutlineSegment] -> [G.SubPath]
subpaths point = start
  where
    start [] = []
    start (OutlineMove p : rest) = go p p [] rest
    start (_ : rest) = start rest
    go p _ ss (OutlineClose : rest) = G.SubPath (point p) (reverse ss) True : start rest
    go p _ ss rest@(OutlineMove _ : _) = G.SubPath (point p) (reverse ss) False : start rest
    go p _ ss [] = [G.SubPath (point p) (reverse ss) False]
    go p _ ss (OutlineLine q : rest) = go p q (G.LineTo (point q) : ss) rest
    go p prev ss (OutlineQuad c q : rest) =
      go p q (G.CurveTo (point (control prev c)) (point (control q c)) (point q) : ss) rest
    go p _ ss (OutlineCubic a b q : rest) = go p q (G.CurveTo (point a) (point b) (point q) : ss) rest
    control (x, y) (u, v) = ((x + 2 * u) / 3, (y + 2 * v) / 3)

-- * The image of a glyph

{- | One image of the whole paint (root ADR 0596): the pixels of the grid at
the resolution, from the origin of the glyph, that the boxes of its fills
cover.
-}
rasterDrawing :: Int -> PaintEnv -> Placement -> [PaintNode] -> Either ColourIssue ColourDrawing
rasterDrawing dpi env placement nodes =
  let m = peToPage env
      area = fromMaybe (defaultRegion env m) (paintBox env m Nothing nodes)
      pixel = 65536 * 72 / fromIntegral dpi :: Double
      (ox, oy) = plOrigin placement
      fx = fromIntegral (unSp ox)
      fy = fromIntegral (unSp oy)
      Rect (Sp rx) (Sp ry) (Sp rw) (Sp rh) = area
      i0 = floor ((fromIntegral rx - fx) / pixel) :: Int
      i1 = max (i0 + 1) (ceiling ((fromIntegral (rx + rw) - fx) / pixel))
      j0 = floor ((fromIntegral ry - fy) / pixel) :: Int
      j1 = max (j0 + 1) (ceiling ((fromIntegral (ry + rh) - fy) / pixel))
      w = i1 - i0
      h = j1 - j0
      -- the page point of a pixel's corner: column i, row j from the top
      grid = Grid w h (\i j -> (fx + fromIntegral (i0 + i) * pixel, fy + fromIntegral (j1 - j) * pixel)) pixel
      at n = Sp (round (fromIntegral n * pixel))
      rect = Rect (ox + at i0) (oy + at j0) (at i1 - at i0) (at j1 - at j0)
   in if toInteger h * (4 * toInteger w + 1) > 2 ^ (29 :: Int)
        then Left ImageTooLarge
        else
          let surface = render env grid m Nothing nodes (U.replicate (4 * w * h) 0)
              img = imageOf w h surface
           in Right (ColourDrawing ImageColour [P.Image (P.glyphImageRef img) rect] rect)

-- | The box the fills of a paint cover on the page.
paintBox :: PaintEnv -> Affine -> Maybe Rect -> [PaintNode] -> Maybe Rect
paintBox env m region = foldr (unionBox . one) Nothing
  where
    one = \case
      Transformed t kids -> paintBox env (compose m t) region kids
      ClippedBy clip kids ->
        let box = pathBox (clipPath (peFace env) m clip)
         in box >>= \b -> paintBox env m (Just b) kids
      Group _ kids -> paintBox env m region kids
      Filled _ -> Just (fromMaybe (defaultRegion env m) region)

{- | The grid of an image: its width and height in pixels, the page point
of the top left corner of a pixel, and the side of a pixel in sp.
-}
data Grid = Grid !Int !Int (Int -> Int -> (Double, Double)) !Double

-- | Premultiplied RGBA, four values a pixel, rows from the top.
type Surface = U.Vector Double

-- | Coverage, one value a pixel.
type Mask = U.Vector Double

render :: PaintEnv -> Grid -> Affine -> Maybe Mask -> [PaintNode] -> Surface -> Surface
render env grid m mask nodes dst = foldl (flip one) dst nodes
  where
    Grid w h _ _ = grid
    one node s = case node of
      Transformed t kids -> render env grid (compose m t) mask kids s
      ClippedBy clip kids ->
        let cover = coverage grid (clipPath (peFace env) m clip)
            mask' = maybe cover (U.zipWith (*) cover) mask
         in render env grid m (Just mask') kids s
      Group mode kids ->
        let src = render env grid m Nothing kids (U.replicate (4 * w * h) 0)
         in composite mode mask src s
      Filled fill -> composite 3 mask (fillSurface env grid m fill) s

-- | The colours of a fill at the centres of the pixels.
fillSurface :: PaintEnv -> Grid -> Affine -> Fill -> Surface
fillSurface env (Grid w h corner pixel) m fill = U.generate (4 * w * h) component
  where
    inverse = fromMaybe (0, 0, 0, 0, 0, 0) (invert m)
    centre k =
      let (row, col) = k `quotRem` w
          (x, y) = corner col row
       in apply inverse (x + pixel / 2, y - pixel / 2)
    pixels = U.generate (w * h) (colourAt . centre)
    component k = let (p, c) = k `quotRem` 4 in let (r, g, b, a) = pixels U.! p in [r, g, b, a] !! c
    colourAt (x, y) = case fill of
      Solid colour -> premultiplied (paintColour env colour)
      Linear p0 p1 p2 extend stops ->
        let (lo, hi, normal) = normalised stops
            ((ax, ay), (bx, by)) = reduceLinear p0 p1 p2
            (gx0, gy0) = (ax + lo * (bx - ax), ay + lo * (by - ay))
            (gx1, gy1) = (ax + hi * (bx - ax), ay + hi * (by - ay))
            (dx, dy) = (gx1 - gx0, gy1 - gy0)
            len2 = dx * dx + dy * dy
         in if len2 < 1e-12 then transparent else line env normal extend (((x - gx0) * dx + (y - gy0) * dy) / len2)
      Radial (x0, y0) r0 (x1, y1) r1 extend stops ->
        let (lo, hi, normal) = normalised stops
            (cx0, cy0, cr0) = (x0 + lo * (x1 - x0), y0 + lo * (y1 - y0), r0 + lo * (r1 - r0))
            (cx1, cy1, cr1) = (x0 + hi * (x1 - x0), y0 + hi * (y1 - y0), r0 + hi * (r1 - r0))
         in maybe transparent (line env normal extend) (radialT (cx0, cy0, cr0) (cx1, cy1, cr1) (x, y))
      Sweep (cx, cy) start end extend stops ->
        let (lo, hi, normal) = normalised stops
            a0 = start + lo * (end - start)
            a1 = start + hi * (end - start)
            angle = let t = atan2 (y - cy) (x - cx) in if t < 0 then t + 2 * pi else t
         in if abs (a1 - a0) < 1e-10 then transparent else line env normal extend ((angle - a0) / (a1 - a0))
    transparent = (0, 0, 0, 0)

-- | The larger parameter whose circle has a radius of no less than 0 and passes through the point.
radialT :: (Double, Double, Double) -> (Double, Double, Double) -> (Double, Double) -> Maybe Double
radialT (cx0, cy0, r0) (cx1, cy1, r1) (px, py) =
  let (cdx, cdy, dr) = (cx1 - cx0, cy1 - cy0, r1 - r0)
      (dpx, dpy) = (px - cx0, py - cy0)
      a = cdx * cdx + cdy * cdy - dr * dr
      b = -(2 * (dpx * cdx + dpy * cdy + r0 * dr))
      c = dpx * dpx + dpy * dpy - r0 * r0
      valid t = r0 + t * dr >= 0
   in if abs a > 1e-10
        then
          let disc = b * b - 4 * a * c
           in if disc < 0
                then Nothing
                else case filter valid [(-b + sqrt disc) / (2 * a), (-b - sqrt disc) / (2 * a)] of
                  [] -> Nothing
                  ts -> Just (maximum ts)
        else if abs b < 1e-10 then Nothing else let t = negate c / b in if valid t then Just t else Nothing

-- | The stops sorted and scaled to [0, 1], and the offsets they had at 0 and 1.
normalised :: [ColourStop] -> (Double, Double, [ColourStop])
normalised stops =
  let sorted = sortOn csOffset stops
      offsets = map csOffset sorted
      lo = if null offsets then 0 else minimum offsets
      hi = if null offsets then 0 else maximum offsets
   in (lo, hi, if lo == hi then sorted else [s {csOffset = (csOffset s - lo) / (hi - lo)} | s <- sorted])

-- | The premultiplied colour of a colour line at a parameter.
line :: PaintEnv -> [ColourStop] -> Extend -> Double -> (Double, Double, Double, Double)
line env stops extend t0 = case stops of
  [] -> (0, 0, 0, 0)
  [s] -> premultiplied (paintColour env (csColour s))
  first : _ ->
    let t = case extend of
          ExtendPad -> max 0 (min 1 t0)
          ExtendRepeat -> t0 - fromIntegral (floor t0 :: Integer)
          ExtendReflect -> let u = t0 - 2 * fromIntegral (floor (t0 / 2) :: Integer) in if u > 1 then 2 - u else u
        final = last stops
     in if t <= csOffset first
          then premultiplied (paintColour env (csColour first))
          else
            if t >= csOffset final
              then premultiplied (paintColour env (csColour final))
              else case [(a, b) | (a, b) <- zip stops (drop 1 stops), t < csOffset b] of
                (a, b) : _ ->
                  let range = csOffset b - csOffset a
                      k = if range > 0 then (t - csOffset a) / range else 0
                      (r0, g0, b0, a0) = premultiplied (paintColour env (csColour a))
                      (r1, g1, b1, a1) = premultiplied (paintColour env (csColour b))
                      mix u v = u + k * (v - u)
                   in (mix r0 r1, mix g0 g1, mix b0 b1, mix a0 a1)
                [] -> premultiplied (paintColour env (csColour final))

-- | A colour of a paint, not premultiplied, each part on [0, 1].
paintColour :: PaintEnv -> PaintColour -> (Double, Double, Double, Double)
paintColour env = \case
  PaletteColour r g b a -> (byte r, byte g, byte b, byte a)
  ForegroundColour alpha ->
    let (r, g, b) = foregroundRgb (peForeground env)
     in (fromIntegral r / 255, fromIntegral g / 255, fromIntegral b / 255, max 0 (min 1 alpha))
  where
    byte v = fromIntegral v / 255

premultiplied :: (Double, Double, Double, Double) -> (Double, Double, Double, Double)
premultiplied (r, g, b, a) = (r * a, g * a, b * a, a)

{- | The coverage of a path by the nonzero winding rule, from 4 × 4 samples
a pixel; curves are cut into 16 lines.
-}
coverage :: Grid -> G.Path -> Mask
coverage (Grid w h corner pixel) (G.Path subs) = runST $ do
  acc <- MU.replicate (w * h) 0
  let edges = concatMap subEdges subs
      (left, top) = corner 0 0
      samples = 4 :: Int
      step = pixel / fromIntegral samples
  forM_ [0 .. h * samples - 1] $ \row -> do
    let y = top - (fromIntegral row + 0.5) * step
        crossings = sortOn fst [(x0 + (y - y0) * (x1 - x0) / (y1 - y0), if y1 > y0 then 1 else -1 :: Int) | (x0, y0, x1, y1) <- edges, y0 /= y1, y >= min y0 y1, y < max y0 y1]
        j = row `quot` samples
    unless (null crossings) $ do
      wind <- newSTRef (0 :: Int, crossings)
      forM_ [0 .. w * samples - 1] $ \col -> do
        let x = left + (fromIntegral col + 0.5) * step
        modifySTRef' wind (advance x)
        (n, _) <- readSTRef wind
        when (n /= 0) $ do
          let k = j * w + col `quot` samples
          v <- MU.read acc k
          MU.write acc k (v + 1 / fromIntegral (samples * samples))
  U.freeze acc
  where
    advance x (n, cs) = case cs of
      (cx, d) : rest | cx < x -> advance x (n + d, rest)
      _ -> (n, cs)
    subEdges (G.SubPath start segs _) =
      let pts = start : concatMap expand (zip (start : map G.segmentEnd segs) segs)
          closed = pts <> [start]
       in [(fx x0, fy y0, fx x1, fy y1) | ((x0, y0), (x1, y1)) <- zip closed (drop 1 closed)]
    expand (_, G.LineTo q) = [q]
    expand (p, G.CurveTo a b q) = [cubicAt p a b q (fromIntegral k / 16 :: Double) | k <- [1 .. 16 :: Int]]
    cubicAt (x0, y0) (x1, y1) (x2, y2) (x3, y3) t =
      let u = 1 - t
          f a b c d = round (u * u * u * fromIntegral (unSp a) + 3 * u * u * t * fromIntegral (unSp b) + 3 * u * t * t * fromIntegral (unSp c) + t * t * t * fromIntegral (unSp d))
       in (Sp (f x0 x1 x2 x3), Sp (f y0 y1 y2 y3))
    fx = fromIntegral . unSp :: Sp -> Double
    fy = fx

{- | A source composited onto a backdrop by a mode of COLR (0 to 27), each
pixel moved toward the result by the coverage of the mask.
-}
composite :: Int -> Maybe Mask -> Surface -> Surface -> Surface
composite mode mask src dst = U.generate (U.length dst) pick
  where
    n = U.length dst `quot` 4
    results = U.generate n (\p -> blendPixel mode (px src p) (px dst p))
    px v p = (v U.! (4 * p), v U.! (4 * p + 1), v U.! (4 * p + 2), v U.! (4 * p + 3))
    pick k =
      let (p, c) = k `quotRem` 4
          (r, g, b, a) = results U.! p
          out = [r, g, b, a] !! c
          cov = maybe 1 (U.! p) mask
       in dst U.! k + cov * (out - dst U.! k)

type Pixel = (Double, Double, Double, Double)

-- | Porter-Duff and the blend modes of COLR on premultiplied colours.
blendPixel :: Int -> Pixel -> Pixel -> Pixel
blendPixel mode s@(sr, sg, sb, sa) d@(dr, dg, db, da) = case mode of
  0 -> (0, 0, 0, 0)
  1 -> s
  2 -> d
  3 -> lin (\x y -> x + y * (1 - sa))
  4 -> lin (\x y -> y + x * (1 - da))
  5 -> lin (\x _ -> x * da)
  6 -> lin (\_ y -> y * sa)
  7 -> lin (\x _ -> x * (1 - da))
  8 -> lin (\_ y -> y * (1 - sa))
  9 -> lin (\x y -> x * da + y * (1 - sa))
  10 -> lin (\x y -> y * sa + x * (1 - da))
  11 -> lin (\x y -> x * (1 - da) + y * (1 - sa))
  12 -> lin (\x y -> min 1 (x + y))
  _ | mode >= 13 && mode <= 23 -> separable (separableBlend mode)
  _ | mode >= 24 && mode <= 27 -> nonSeparable mode
  _ -> d
  where
    lin f = (f sr dr, f sg dg, f sb db, f sa da)
    ao = sa + da - sa * da
    unpre c a = if a > 0 then c / a else 0
    mixWith (br, bg, bb) =
      ( sr * (1 - da) + dr * (1 - sa) + sa * da * br,
        sg * (1 - da) + dg * (1 - sa) + sa * da * bg,
        sb * (1 - da) + db * (1 - sa) + sa * da * bb,
        ao
      )
    cs = (unpre sr sa, unpre sg sa, unpre sb sa)
    cb = (unpre dr da, unpre dg da, unpre db da)
    separable f = let ((x1, y1, z1), (x2, y2, z2)) = (cs, cb) in mixWith (f x1 x2, f y1 y2, f z1 z2)
    nonSeparable m' = mixWith (hsl m' cs cb)

separableBlend :: Int -> Double -> Double -> Double
separableBlend mode s b = case mode of
  13 -> s + b - s * b
  14 -> hard b s
  15 -> min s b
  16 -> max s b
  17 -> if b == 0 then 0 else if s >= 1 then 1 else min 1 (b / (1 - s))
  18 -> if b >= 1 then 1 else if s <= 0 then 0 else 1 - min 1 ((1 - b) / s)
  19 -> hard s b
  20 ->
    if s <= 0.5
      then b - (1 - 2 * s) * b * (1 - b)
      else
        let dd = if b <= 0.25 then ((16 * b - 12) * b + 4) * b else sqrt b
         in b + (2 * s - 1) * (dd - b)
  21 -> abs (b - s)
  22 -> b + s - 2 * b * s
  23 -> s * b
  _ -> s
  where
    hard x y = if x <= 0.5 then y * 2 * x else let t = 2 * x - 1 in y + t - y * t

hsl :: Int -> (Double, Double, Double) -> (Double, Double, Double) -> (Double, Double, Double)
hsl mode s b = case mode of
  24 -> setLum (setSat s (sat b)) (lum b)
  25 -> setLum (setSat b (sat s)) (lum b)
  26 -> setLum s (lum b)
  _ -> setLum b (lum s)
  where
    lum (r, g, bl) = 0.3 * r + 0.59 * g + 0.11 * bl
    sat (r, g, bl) = maximum [r, g, bl] - minimum [r, g, bl]
    clipColour c@(r, g, bl) =
      let l = lum c
          n = minimum [r, g, bl]
          x = maximum [r, g, bl]
          lowered v = if n < 0 then l + (v - l) * l / (l - n) else v
          raised v = if x > 1 then l + (v - l) * (1 - l) / (x - l) else v
       in (raised (lowered r), raised (lowered g), raised (lowered bl))
    setLum c l = let d = l - lum c; (r, g, bl) = c in clipColour (r + d, g + d, bl + d)
    setSat (r, g, bl) sv =
      let x = maximum [r, g, bl]
          n = minimum [r, g, bl]
          scale v = if x > n then (v - n) * sv / (x - n) else 0
       in (scale r, scale g, scale bl)

-- | The image of a surface: 8-bit sRGB samples and their alpha, not premultiplied.
imageOf :: Int -> Int -> Surface -> P.ImageData
imageOf w h surface =
  let n = w * h
      at p c = surface U.! (4 * p + c)
      alpha p = max 0 (min 1 (at p 3))
      channel p c = let a = alpha p in if a <= 0 then 0 else max 0 (min 1 (at p c / a))
      byte v = fromIntegral (round (v * 255) :: Int)
      rgb = BS.pack [byte (channel p c) | p <- [0 .. n - 1], c <- [0, 1, 2]]
      alphas = BS.pack [byte (alpha p) | p <- [0 .. n - 1]]
   in P.ImageData
        { P.imgWidth = w,
          P.imgHeight = h,
          P.imgBits = 8,
          P.imgColor = P.CsRgb,
          P.imgIcc = Nothing,
          P.imgData = rgb,
          P.imgDct = False,
          P.imgInvertedCmyk = False,
          P.imgAlpha = Just (P.Alpha 8 alphas)
        }
