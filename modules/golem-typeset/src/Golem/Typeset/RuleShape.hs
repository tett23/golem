{- | The shapes of the line styles of a rule (golem-driver ADR 0028): a
rule of length L and weight w is drawn inside its band as filled
rectangles, discs and closed curves, never stroked, so that golem
preflight sees the weights of filled shapes only. Every length is an
'Sp', each division done once (docs/adr/0002).
-}
module Golem.Typeset.RuleShape
  ( RuleShape (..),
    ruleShapes,
    ruleThinnest,
    ruleMarks,
    ShapeDrawn (..),
    shapeMarks,
    pathFillMarks,
    pathExtent,
    pdfSwatch,
    printInks,
    ruleShape,
    BandSide (..),
    bandShape,
  )
where

import Data.Bifunctor (bimap, first, second)
import Data.Foldable (toList)
import Data.List (mapAccumL)
import Data.Map.Strict qualified as Map
import Data.Text (Text)
import Golem.Doc.Drawing (PrintInks (..))
import Golem.Doc.Unconverted (unconvertedGround, unconvertedInk)
import Golem.Geometry (FillRule (..), LineCap (..), LineJoin (..), Path (..), Point, Segment (..), Stroke (..), SubPath (..))
import Golem.Geometry.Along
import Golem.Geometry.Polygon (flatPieces)
import Golem.LayoutSpec (Rect (..), Shape (..), ShapeContent (..))
import Golem.Length
  ( Sp (..),
    divSp,
  )
import Golem.Length qualified as L
import Golem.Pdf qualified as P
import Golem.Project.Style.Types (FrameXFrom (..), GradientDef (..), LineStyleDef (..), PrintPaint (..), PrintPlate (..), RuleStyle (..), Style (..), Swatch (..), gradientStops, swatchInput)

-- | A filled shape on the page.
data RuleShape
  = ShapeRect !Rect
  | -- | centre x, centre y, radius
    ShapeDisc !Sp !Sp !Sp
  | -- | a closed path of cubic curves (root ADR 0437)
    ShapePath !Path
  deriving stock (Eq, Show)

{- | A shape in the coordinates of the band: along the rule from its
start, and across it from its before edge (the top, the right in
vertical text).
-}
data Local
  = -- | from, length along; from, thickness across
    LRect !Sp !Sp !Sp !Sp
  | -- | centre along, centre across, radius
    LDisc !Sp !Sp !Sp
  | LCurve !(Sp, Sp) ![((Sp, Sp), (Sp, Sp), (Sp, Sp))]

{- | The shapes of a rule of a style in its band, in vertical text when
the first argument is true: the band then runs down from its top and its
before edge is the right.
-}
ruleShapes :: Bool -> Rect -> RuleStyle -> [RuleShape]
ruleShapes vertical band style = map place (localShapes len w style)
  where
    (len, w) = if vertical then (rectH band, rectW band) else (rectW band, rectH band)
    point (s, t)
      | vertical = (rectX band + w - t, rectY band + len - s)
      | otherwise = (rectX band + s, rectY band + w - t)
    place = \case
      LRect s ls t lt
        | vertical -> ShapeRect (Rect (rectX band + w - t - lt) (rectY band + len - s - ls) lt ls)
        | otherwise -> ShapeRect (Rect (rectX band + s) (rectY band + w - t - lt) ls lt)
      LDisc s t r -> let (x, y) = point (s, t) in ShapeDisc x y r
      LCurve start cs -> ShapePath (Path [SubPath (point start) [CurveTo (point a) (point b) (point c) | (a, b, c) <- cs] True])

-- | The shapes of a style for a band of length len and weight w.
localShapes :: Sp -> Sp -> RuleStyle -> [Local]
localShapes len w = \case
  RuleSolid -> [LRect 0 len 0 w]
  RuleMulti ratios ->
    let u = toInteger (sum ratios)
        edges = [(fromInteger c * w) `divSp` u | c <- scanl (+) 0 (map toInteger ratios)]
     in [LRect 0 len a (b - a) | (i, a, b) <- zip3 [0 :: Int ..] edges (drop 1 edges), even i]
  RuleDashed d g ->
    let n = max 1 (roundDiv (len + g) (d + g))
        total = fromInteger n * d + fromInteger (n - 1) * g
     in if n == 1
          then [LRect 0 len 0 w]
          else
            [ LRect a (b - a) 0 w
            | i <- [0 .. n - 1],
              let a = scaleSp len (fromInteger i * (d + g)) total
                  b = scaleSp len (fromInteger i * (d + g) + d) total
            ]
  RuleDotted g -> [LDisc c (w `divSp` 2) (w `divSp` 2) | c <- dots g]
  RuleJapaneseDots g -> [LRect (c - w `divSp` 2) w 0 w | c <- dots g]
  RuleWavy ->
    let t = w `divSp` 4
        a = (w - t) `divSp` 2
        m = max 1 (roundDiv len (2 * w))
        bounds = [(fromInteger j * len) `divSp` m | j <- [0 .. m]]
        centre = t `divSp` 2 + a
        lift = (4 * a) `divSp` 3
        -- the half periods of the centre line shifted across by off; crests toward the before edge
        edge off =
          [ ((s0 + h `divSp` 3, c - sign * lift), (s0 + (2 * h) `divSp` 3, c - sign * lift), (s1, c))
          | (j, s0, s1) <- zip3 [0 :: Integer ..] bounds (drop 1 bounds),
            let h = s1 - s0
                sign = if even j then 1 else -1
                c = centre + off
          ]
        upper = edge (negate (t `divSp` 2))
        lowerOff = t - t `divSp` 2
        lower = edge lowerOff
        reversed = reverseCurves (0, centre + lowerOff) lower
        line p q = (p, q, q)
     in [LCurve (0, centre - t `divSp` 2) (upper <> [line (len, centre + lowerOff) (len, centre + lowerOff)] <> reversed)]
  where
    -- the centres of the dots: the first and the last inside the ends
    dots g =
      let n = max 1 (roundDiv (len - w) (w + g) + 1)
       in if n == 1
            then [len `divSp` 2]
            else [w `divSp` 2 + (fromInteger i * (len - w)) `divSp` (n - 1) | i <- [0 .. n - 1]]

-- | The curves of a path from start, run backwards from its end.
reverseCurves :: (Sp, Sp) -> [((Sp, Sp), (Sp, Sp), (Sp, Sp))] -> [((Sp, Sp), (Sp, Sp), (Sp, Sp))]
reverseCurves start cs =
  let starts = start : [e | (_, _, e) <- cs]
   in reverse [(b, a, s) | (s, (a, b, _)) <- zip starts cs]

-- | How many times b goes into a, rounded half up, for positive b.
roundDiv :: Sp -> Sp -> Integer
roundDiv (Sp a) (Sp b) = (2 * a + b) `div` (2 * b)

-- | x × num / den in one division, rounded toward negative infinity.
scaleSp :: Sp -> Sp -> Sp -> Sp
scaleSp (Sp x) (Sp num) (Sp den) = Sp (num * x `div` den)

{- | The weight of the thinnest part of a rule of weight w, which golem
preflight checks (G09018).
-}
ruleThinnest :: Sp -> RuleStyle -> Sp
ruleThinnest w = \case
  RuleMulti ratios ->
    let u = toInteger (sum ratios)
        edges = [(fromInteger c * w) `divSp` u | c <- scanl (+) 0 (map toInteger ratios)]
     in minimum (w : [b - a | (i, a, b) <- zip3 [0 :: Int ..] edges (drop 1 edges), even i])
  RuleWavy -> w `divSp` 4
  _ -> w

{- | What the PDF for print paints a swatch with, by its name: its plates and
its overprint; nothing for a process colour whose overprint keys say no
(root ADR 0792).
-}
printInks :: Style -> Text -> Maybe PrintInks
printInks style name = do
  (_, paint) <- swatchInput style name
  PrintPaint tints stroke fill mode <- paint
  if Map.null tints && not stroke && not fill
    then Nothing
    else Just (PrintInks [(n, plateCmyk plate, tint) | (n, tint) <- Map.toAscList tints, Just plate <- [Map.lookup n (stPlates style)]] stroke fill mode)

{- | A swatch of the ink and graphics state used by PDF marks. The two of
the tag of what an import could not convert are those of Golem, whatever
the style has (root ADR 0834).
-}
pdfSwatch :: Style -> Text -> Maybe P.Swatch
pdfSwatch style name
  | name == unconvertedGround = Just (P.Swatch 0 0 0 100)
  | name == unconvertedInk = Just (P.Swatch 0 0 0 0)
  | otherwise = styleSwatch style name

styleSwatch :: Style -> Text -> Maybe P.Swatch
styleSwatch style name = do
  (Swatch cmyk@(c, m, y, k), paint) <- swatchInput style name
  pure $ case paint of
    Nothing -> P.Swatch c m y k
    Just (PrintPaint tints stroke fill mode) ->
      let inks = [(P.SpotInk n (plateCmyk plate), tint) | (n, tint) <- Map.toAscList tints, Just plate <- [Map.lookup n (stPlates style)]]
       in P.PrintSwatch cmyk inks (P.Overprint stroke fill mode)

-- | The marks of the shapes, filled with a swatch inside q and Q when there is one.
ruleMarks :: Maybe P.Swatch -> [RuleShape] -> [P.Mark]
ruleMarks sw shapes = maybe id (\c ms -> [P.Saved (P.SetColor c : ms)]) sw (map mark shapes)
  where
    mark = \case
      ShapeRect r -> P.Rule r
      ShapeDisc x y r -> P.Disc x y r
      ShapePath p -> P.FilledPath NonZero p

{- | What a shape draws (root ADR 0525): its marks, the weight of the
thinnest part of its line, which golem preflight checks (G09018), and the
rectangle round what it draws.
-}
data ShapeDrawn = ShapeDrawn {sdMarks :: ![P.Mark], sdThinnest :: !Sp, sdBounds :: !Rect}
  deriving stock (Eq, Show)

{- | The shape of a rule drawn in its band (root ADR 0525): one segment
along the middle of the band, the line style of the rule, nothing held.
The segment goes the way the band runs, so that the before side of the
band is the before side of the segment: to the right in horizontal text,
down in vertical text. 'shapeMarks' draws it as the band again.
-}
ruleShape :: Sp -> Bool -> Rect -> LineStyleDef -> Shape
ruleShape ph vertical (Rect x y bw bh) ls =
  let w = lsdWeight ls
      down (px, py) = (px, ph - py)
      (a, b)
        | vertical = let cx = x + w - w `divSp` 2 in ((cx, y + bh), (cx, y))
        | otherwise = let cy = y + w - w `divSp` 2 in ((x, cy), (x + bw, cy))
   in Shape (Path [SubPath (down a) [LineTo (down b)] False]) FromLeft (Just ls) NoContent

-- | The side of its band the before side of a rule is on (root ADR 0526).
data BandSide = BeforeTop | BeforeBottom | BeforeLeft | BeforeRight
  deriving stock (Eq, Show)

{- | The shape of a rule drawn in its band (root ADR 0526), as
'ruleShape', with its before side on the side given: a band across the
page for the top and the bottom, one down the page for the left and the
right. The segment goes so that the side is on its left hand.
-}
bandShape :: Sp -> BandSide -> Rect -> LineStyleDef -> Shape
bandShape ph side (Rect x y bw bh) ls =
  let w = lsdWeight ls
      down (px, py) = (px, ph - py)
      cy = y + w - w `divSp` 2
      cx = x + w - w `divSp` 2
      (a, b) = case side of
        BeforeTop -> ((x, cy), (x + bw, cy))
        BeforeBottom -> ((x + bw, cy), (x, cy))
        BeforeRight -> ((cx, y + bh), (cx, y))
        BeforeLeft -> ((cx, y), (cx, y + bh))
   in Shape (Path [SubPath (down a) [LineTo (down b)] False]) FromLeft (Just ls) NoContent

{- | The marks of a shape on a page of a size (root ADR 0525), mirrored
when the second argument is true, with the swatch of its line style;
nothing without a line style. The before side of each subpath is the
left hand of the way it goes, decided before the mirroring; that of the
border of a text frame, its outside ('outsideFirst').

An open subpath of one segment parallel to an axis is drawn in its band
as a rule ('ruleShapes'); any other subpath is stroked: a solid line
along the path itself, the other styles along its polyline
('polylineOf'), the dashes and the dots fitted to its length, the lines
of several lines moved toward the before side, a wave of curves. A
subpath of no length draws nothing.
-}
shapeMarks :: (Sp, Sp) -> Bool -> Maybe P.Swatch -> Shape -> Maybe ShapeDrawn
shapeMarks (pw, ph) mirrored sw shape = do
  ls <- shLineStyle shape
  let w = lsdWeight ls
      st = lsdStyle ls
      outline@(Path subs) = upPath (shPath shape)
      frame = shContent shape /= NoContent
      bandRendering = case sw of
        Just P.PrintSwatch {} -> False
        _ -> True
      parts = [subpathParts bandRendering w st frame outline sub | sub <- subs, isBand sub || not (zeroLength sub)]
      mirrorX x = pw - x
      mirrorPart = \case
        Left shapes -> Left (map (mirrorShape mirrorX) shapes)
        Right strokes -> Right [(stroke, mapPoints (first mirrorX) p) | (stroke, p) <- strokes]
      placed = if mirrored then map mirrorPart parts else parts
      marks = concatMap (either (ruleMarks sw) (strokeMarks sw)) placed
      bounds = boundsOf (concatMap (either (concatMap shapePoints) (concatMap strokePoints)) placed)
  case marks of
    [] -> Nothing
    _ -> Just (ShapeDrawn marks (ruleThinnest w st) bounds)
  where
    upPath = mapPoints (second (ph -))
    strokeMarks c strokes = [P.Saved (maybe id (\x -> (P.SetColor x :)) c [P.StrokedPath stroke p | (stroke, p) <- strokes]) | not (null strokes)]
    shapePoints = \case
      ShapeRect (Rect x y rw rh) -> [(x, y), (x + rw, y + rh)]
      ShapeDisc x y r -> [(x - r, y - r), (x + r, y + r)]
      ShapePath p -> pathPoints p
    strokePoints (P.LineStroke (Stroke sw' _ _) _ _, p) =
      let h = (sw' + 1) `divSp` 2
       in concat [[(x - h, y - h), (x + h, y + h)] | (x, y) <- pathPoints p]
    boundsOf = \case
      [] -> Rect 0 0 0 0
      ps ->
        let xs = map fst ps
            ys = map snd ps
         in Rect (minimum xs) (minimum ys) (maximum xs - minimum xs) (maximum ys - minimum ys)

-- | The path and its shading use the same page coordinates (root ADR 0576).
pathFillMarks :: (Sp, Sp) -> Bool -> Style -> Shape -> GradientDef -> [P.Mark]
pathFillMarks (pw, ph) mirrored style shape gradient =
  [ P.GradientPath NonZero (mapPoints place (shPath shape)) (P.Gradient geometry (P.swatchGradient stops))
  | Just stops <- [traverse stop (toList (gradientStops gradient))]
  ]
  where
    place (x, y) = (if mirrored then pw - x else x, ph - y)
    point = bimap pt pt . place
    pt = L.fromSp L.Pt
    geometry = case gradient of
      LinearGradient (start, end) _ -> P.Axial (point start) (point end)
      RadialGradient center radius _ -> P.Concentric (point center) (pt radius)
    stop (at, name) = (at,) <$> pdfSwatch style name

{- | The rectangle round a path: a curve reaches as far as it goes and not
as far as its control points, to a quarter of a sp (root ADR 0845).
-}
pathExtent :: Path -> Maybe Rect
pathExtent (Path subs) = case concatMap points subs of
  [] -> Nothing
  ps ->
    let (xs, ys) = unzip ps
        (left, bottom) = (whole (minimum xs), whole (minimum ys))
     in Just (Rect left bottom (whole (maximum xs) - left) (whole (maximum ys) - bottom))
  where
    whole = Sp . round
    exact (Sp x, Sp y) = (toRational x, toRational y)
    points (SubPath start segs _) = exact start : concat (snd (mapAccumL segment (exact start) segs))
    segment from = \case
      LineTo p -> (exact p, [exact p])
      CurveTo a b p -> (exact p, [end | (_, _, _, end) <- flatPieces (from, exact a, exact b, exact p)])

-- | The points of a path, its control points too.
pathPoints :: Path -> [Point]
pathPoints (Path subs) = concat [s : concatMap segPoints segs | SubPath s segs _ <- subs]
  where
    segPoints = \case
      LineTo p -> [p]
      CurveTo a b e -> [a, b, e]

-- | A path with each of its points moved.
mapPoints :: (Point -> Point) -> Path -> Path
mapPoints f (Path subs) = Path [SubPath (f s) (map seg segs) c | SubPath s segs c <- subs]
  where
    seg = \case
      LineTo p -> LineTo (f p)
      CurveTo a b e -> CurveTo (f a) (f b) (f e)

-- | A filled shape with its x mirrored.
mirrorShape :: (Sp -> Sp) -> RuleShape -> RuleShape
mirrorShape m = \case
  ShapeRect (Rect x y rw rh) -> ShapeRect (Rect (m (x + rw)) y rw rh)
  ShapeDisc x y r -> ShapeDisc (m x) y r
  ShapePath p -> ShapePath (mapPoints (first m) p)

{- | What a subpath draws (root ADR 0525), y going up: the filled shapes
of a band, or the strokes along it.
-}
subpathParts :: Bool -> Sp -> RuleStyle -> Bool -> Path -> SubPath -> Either [RuleShape] [(P.LineStroke, Path)]
subpathParts bands w st frame outline sub = case sub of
  SubPath a [LineTo b] False | bands, isBand sub -> Left (bandShapes w st a b)
  _ ->
    let closed = subClosed sub
        pts0 = polylineOf sub
        pts = if frame && closed then outsideFirst outline pts0 else pts0
        len = polylineLength closed pts
        polyline ps = Path [SubPath p (map LineTo rest) closed | p : rest <- [ps]]
        line width cap join' = P.LineStroke (Stroke width cap join')
     in Right $ case st of
          RuleSolid -> [(line w ButtCap MiterJoin [] 0, Path [sub])]
          RuleMulti ratios -> [(line lw ButtCap MiterJoin [] 0, polyline (offsetPolyline closed (5 * w) off pts)) | (off, lw) <- multiLines w ratios]
          RuleDashed d g ->
            let DashFit _ d' g' = dashFit closed len d g
             in [(line w ButtCap MiterJoin [d', g'] 0, polyline pts) | d' > 0]
          RuleDotted g ->
            let DotFit _ s phase _ = dotFit closed len w g
             in [(line w RoundCap RoundJoin [0, s] phase, polyline pts) | s > 0]
          RuleJapaneseDots g ->
            let DotFit _ s _ phase = dotFit closed len w g
             in [(line w ButtCap MiterJoin [w, max 0 (s - w)] phase, polyline pts) | s > 0]
          RuleWavy -> [(line (w `divSp` 4) ButtCap RoundJoin [] 0, wavePath closed w pts)]

-- | Whether a subpath is drawn in its band: open, of one segment parallel to an axis.
isBand :: SubPath -> Bool
isBand = \case
  SubPath a [LineTo b] False -> fst a == fst b || snd a == snd b
  _ -> False

{- | The filled shapes of a segment parallel to an axis drawn in its band
of weight w (root ADR 0525), as a rule: the band centred on the segment,
its before edge w div 2 from it on the left hand of the way it goes. A
segment going right or down is the band of a rule of horizontal or of
vertical text; one going left or up, that band turned round its centre.
-}
bandShapes :: Sp -> RuleStyle -> Point -> Point -> [RuleShape]
bandShapes w st (ax, ay) (bx, by)
  | ay == by && ax <= bx = ruleShapes False (Rect ax (ay + w `divSp` 2 - w) (bx - ax) w) st
  | ay == by = turned (Rect bx (ay - w `divSp` 2) (ax - bx) w) (ruleShapes False (Rect bx (ay - w `divSp` 2) (ax - bx) w) st)
  | ay > by = ruleShapes True (Rect (ax + w `divSp` 2 - w) by w (ay - by)) st
  | otherwise = turned (Rect (ax - w `divSp` 2) ay w (by - ay)) (ruleShapes True (Rect (ax - w `divSp` 2) ay w (by - ay)) st)
  where
    turned (Rect rx ry rw rh) = map $ \case
      ShapeRect (Rect x y sw' sh) -> ShapeRect (Rect (2 * rx + rw - x - sw') (2 * ry + rh - y - sh) sw' sh)
      ShapeDisc x y r -> ShapeDisc (2 * rx + rw - x) (2 * ry + rh - y) r
      ShapePath p -> ShapePath (mapPoints (bimap (2 * rx + rw -) (2 * ry + rh -)) p)
