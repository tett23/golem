{- | The colour glyphs of emoji flattened for print (root ADR 0644): with
@color-glyphs = "flatten"@, each emoji colour glyph of the PDF for print
is drawn in process colour without transparency. Its vector marks keep
their paths, their colours of sRGB turned to CMYK by the fixed
approximation of golem-color (root ADR 0474); its images are composited
onto the colour under its glyph box into DeviceCMYK images without a soft
mask.

The colour under a glyph box, its ground, is found on the drawn page, in
the order the page is painted: the last thing painted before the glyph
that meets the box decides it. A fill of process colour that covers the
whole box is the ground; nothing at all is the white of the paper. A
fill or a line of process colour that meets only part of the box, a
figure, a gradient or another glyph under the box, and a paint of a
spot colour leave no one ground, and the glyph is an error of its cause.
-}
module Golem.Typeset.Flatten
  ( GroundIssue (..),
    Ground,
    flattenContents,
    groundOf,
    flattenMarks,
    flattenImage,
    Relation (..),
    relation,
  )
where

import Data.ByteString qualified as BS
import Data.Text (Text)
import Golem.Color qualified as Color
import Golem.Geometry qualified as G
import Golem.Length (Sp (..))
import Golem.Pdf qualified as P
import Golem.Pdf.Rect (Rect (..))
import Golem.Pdf.Writer qualified as W
import Golem.Typeset.FigureColor (decodeDct, sampleAt)

-- | Why the ground of a glyph box is not one colour (root ADR 0644).
data GroundIssue
  = -- | a fill or a line of process colour meets only part of the box (G08140)
    GroundEdge
  | -- | a figure, a gradient or another glyph is under the box (G08141)
    GroundOverlap
  | -- | the ground is a spot colour (G08142)
    GroundSpot
  deriving stock (Eq, Ord, Show)

-- | The colour under a glyph box: cyan, magenta, yellow and black, each from 0 to 1.
type Ground = (Double, Double, Double, Double)

-- | How a painted region meets a box.
data Relation = Disjoint | Covers | Partial
  deriving stock (Eq, Show)

-- | xx, yx, xy, yy, dx, dy on sp as doubles.
type Affine = (Double, Double, Double, Double, Double, Double)

-- | A box on the page: left, bottom, right, top.
type Box = (Double, Double, Double, Double)

-- | Where a paint is on the page.
data Region
  = -- | polygons filled by the nonzero rule
    Filled ![[(Double, Double)]]
  | -- | lines of a width
    Lines !Double ![[(Double, Double)]]
  | -- | the intersection of regions
    Within !Region !Region
  | -- | a paint whose extent is not known
    Anywhere
  deriving stock (Show)

-- | What a paint is to a glyph box over it.
data Paint
  = -- | process colour
    ProcessPaint !P.Swatch
  | -- | a colour of sRGB, a figure, a gradient or a glyph
    CoveringPaint
  | -- | a spot colour
    SpotPaint
  deriving stock (Show)

data FillColour = FillProcess !P.Swatch | FillOther
  deriving stock (Show)

data State = State
  { stTransform :: !Affine,
    stClip :: !(Maybe Region),
    stFill :: !FillColour
  }

{- | The contents of a page with every emoji colour glyph flattened onto its
ground, and the glyphs whose ground is not one colour with their cause,
each with the keys of its glyphs, in the order drawn.
-}
flattenContents :: [P.Content] -> ([P.Content], [([(P.FontRef, Int, Text)], GroundIssue)])
flattenContents contents =
  let initial = State (1, 0, 0, 1, 0, 0) Nothing (FillProcess (P.Swatch 0 0 0 100))
      (_, out, issues) = foldl' (content initial) ([], [], []) contents
   in (reverse out, reverse issues)
  where
    content st (painted, out, issues) = \case
      P.Tagged leaf ms -> let (p', ms', is) = marks st painted ms in (p', P.Tagged leaf ms' : out, reverse is <> issues)
      P.Artifact kind ms -> let (p', ms', is) = marks st painted ms in (p', P.Artifact kind ms' : out, reverse is <> issues)
      P.Moved move cs ->
        let st' = st {stTransform = compose (stTransform st) (moveAffine move)}
            (p', inner, is) = foldl' (content st') (painted, [], []) cs
         in (p', P.Moved move (reverse inner) : out, is <> issues)

{- | The marks of a scope: the paints so far (the last first), the marks
flattened, and the issues in order.
-}
marks :: State -> [(Region, Paint)] -> [P.Mark] -> ([(Region, Paint)], [P.Mark], [([(P.FontRef, Int, Text)], GroundIssue)])
marks st0 painted0 ms0 = let (_, p, out, is) = foldl' step (st0, painted0, [], []) ms0 in (p, reverse out, reverse is)
  where
    step (st, painted, out, is) m = case m of
      P.SetColor sw -> (st {stFill = FillProcess sw}, painted, m : out, is)
      P.SetRgbColor {} -> (st {stFill = FillOther}, painted, m : out, is)
      P.Saved ms -> scoped st ms P.Saved
      P.Clipped r ms -> scoped st {stClip = clipWith st (Filled [rectPoly (stTransform st) r])} ms (P.Clipped r)
      P.ClippedPath p ms -> scoped st {stClip = clipWith st (Filled (pathPolys (stTransform st) p))} ms (P.ClippedPath p)
      P.Translated x y ms -> scoped st {stTransform = compose (stTransform st) (1, 0, 0, 1, sp x, sp y)} ms (P.Translated x y)
      P.Turned turn r ms -> scoped st {stTransform = compose (stTransform st) (turnAffine turn r)} ms (P.Turned turn r)
      P.ActualText t ms -> scoped st ms (P.ActualText t)
      P.ColourGlyphBox box keys ms ->
        let b = rectBox (stTransform st) box
            drawn = case groundOf b painted of
              Right ground -> (flattenMarks ground ms, Nothing)
              Left issue -> (ms, Just issue)
            region = within st (Filled [boxPoly b])
         in ( st,
              (region, CoveringPaint) : painted,
              reverse (fst drawn) <> out,
              maybe is (\issue -> (keys, issue) : is) (snd drawn)
            )
      _ -> (st, [(within st r, p) | (r, p) <- paintsOf st m] <> painted, m : out, is)
      where
        scoped st' ms build =
          let (p', ms', is') = marks st' painted ms
           in (st, p', build ms' : out, reverse is' <> is)

-- | The paints of a mark that paints, in the transform of a state.
paintsOf :: State -> P.Mark -> [(Region, Paint)]
paintsOf st = \case
  P.Rule r -> [(Filled [rectPoly t r], fillPaint)]
  P.Disc x y r -> [(Filled [[apply t (sp x + sp r * cos a, sp y + sp r * sin a) | k <- [0 .. 31 :: Int], let a = 2 * pi * fromIntegral k / 32]], fillPaint)]
  P.FilledPath _ p -> [(Filled (pathPolys t p), fillPaint)]
  P.StrokedPath stroke p -> [(Lines (scaleOf t * sp (G.strokeWidth (P.lsStroke stroke))) (pathLines t p), fillPaint)]
  P.GradientPath _ p _ -> [(Filled (pathPolys t p), CoveringPaint)]
  P.Image _ r -> [(Filled [rectPoly t r], CoveringPaint)]
  P.Form _ r -> [(Filled [rectPoly t r], CoveringPaint)]
  W.RegistrationRules rs -> [(Filled [rectPoly t r], SpotPaint) | r <- rs]
  P.ConcealableGlyphs (Just r) _ _ -> [(Filled [rectPoly t r], CoveringPaint)]
  P.ConcealableGlyphs Nothing _ _ -> [(Anywhere, CoveringPaint)]
  P.OutlineCluster _ r _ _ -> [(Filled [rectPoly t r], CoveringPaint)]
  P.PdfKitFormula _ r _ _ -> [(Filled [rectPoly t r], CoveringPaint)]
  -- a glyph run that carries no extent may be anywhere
  P.GlyphRun {} -> [(Anywhere, CoveringPaint)]
  P.ScaledGlyphRun {} -> [(Anywhere, CoveringPaint)]
  P.RotatedGlyphRun {} -> [(Anywhere, CoveringPaint)]
  P.StyledGlyphRun {} -> [(Anywhere, CoveringPaint)]
  P.TransformedGlyphRun {} -> [(Anywhere, CoveringPaint)]
  P.GlyphSlice {} -> [(Anywhere, CoveringPaint)]
  _ -> []
  where
    t = stTransform st
    fillPaint = case stFill st of
      FillProcess sw -> ProcessPaint sw
      FillOther -> CoveringPaint

within :: State -> Region -> Region
within st r = maybe r (Within r) (stClip st)

clipWith :: State -> Region -> Maybe Region
clipWith st r = Just (maybe r (Within r) (stClip st))

{- | The ground of a box from the paints before it, the last first (root ADR
0644): the swatch of the last paint that meets the box when it is a fill
of process colour over the whole box, the white of the paper when no paint
meets it, else the cause that leaves no one ground.
-}
groundOf :: Box -> [(Region, Paint)] -> Either GroundIssue Ground
groundOf b = \case
  [] -> Right (0, 0, 0, 0)
  (region, paint) : rest -> case (relation region b, paint) of
    (Disjoint, _) -> groundOf b rest
    (_, SpotPaint) -> Left GroundSpot
    (_, CoveringPaint) -> Left GroundOverlap
    (_, ProcessPaint (P.PrintSwatch _ (_ : _) _)) -> Left GroundSpot
    (_, ProcessPaint (P.PrintSwatch _ [] (P.Overprint _ True _))) -> Left GroundOverlap
    (Covers, ProcessPaint (P.PrintSwatch (c, m, y, k) [] _)) -> Right (percent c, percent m, percent y, percent k)
    (Covers, ProcessPaint (P.Swatch c m y k)) -> Right (percent c, percent m, percent y, percent k)
    (Partial, ProcessPaint _) -> Left GroundEdge
  where
    percent v = fromIntegral v / 100

{- | How a region meets the open inside of a box: a fill whose edges do not
cross the inside covers the whole box or none of it, as its winding at the
centre says; lines meet the box where they pass within half their width of
it.
-}
relation :: Region -> Box -> Relation
relation region b@(x0, y0, x1, y1) = case region of
  Anywhere -> Partial
  Filled polys
    | any (crosses inner) (edges polys) -> Partial
    | winding polys ((x0 + x1) / 2, (y0 + y1) / 2) /= 0 -> Covers
    | otherwise -> Disjoint
  Lines w ls ->
    let h = w / 2
     in if any (any (crosses (x0 - h, y0 - h, x1 + h, y1 + h)) . segmentsOf) ls then Partial else Disjoint
  Within a c -> case (relation a b, relation c b) of
    (Disjoint, _) -> Disjoint
    (_, Disjoint) -> Disjoint
    (Covers, Covers) -> Covers
    _ -> Partial
  where
    -- two sp inside, so that a paint that only touches the box does not meet it
    inner = (x0 + 2, y0 + 2, x1 - 2, y1 - 2)
    edges = concatMap (\p -> segmentsOf (p <> take 1 p))
    segmentsOf ps = zip ps (drop 1 ps)

-- | Whether a segment passes through the open inside of a box (Liang and Barsky).
crosses :: Box -> ((Double, Double), (Double, Double)) -> Bool
crosses (bx0, by0, bx1, by1) ((ax, ay), (cx, cy))
  | bx1 <= bx0 || by1 <= by0 = False
  | otherwise = go [(negate dx, ax - bx0), (dx, bx1 - ax), (negate dy, ay - by0), (dy, by1 - ay)] 0 1
  where
    dx = cx - ax
    dy = cy - ay
    go [] t0 t1 = t0 < t1
    go ((p, q) : rest) t0 t1
      | p == 0 = q > 0 && go rest t0 t1
      | p < 0 = let r = q / p in go rest (max t0 r) t1
      | otherwise = let r = q / p in go rest t0 (min t1 r)

-- | The winding number of polygons around a point.
winding :: [[(Double, Double)]] -> (Double, Double) -> Int
winding polys (px, py) = sum [w | p <- polys, ((ax, ay), (bx, by)) <- zip p (drop 1 p <> take 1 p), w <- [cross ax ay bx by]]
  where
    cross ax ay bx by
      | ay <= py && by > py && side ax ay bx by > 0 = 1
      | ay > py && by <= py && side ax ay bx by < 0 = -1
      | otherwise = 0
    side ax ay bx by = (bx - ax) * (py - ay) - (px - ax) * (by - ay)

-- * Flattening

{- | The marks of a glyph in process colour on a ground (root ADR 0644): an
sRGB colour turned to CMYK, a gradient of sRGB to one of CMYK, and an
image to a DeviceCMYK image without a soft mask, composited onto the
ground.
-}
flattenMarks :: Ground -> [P.Mark] -> [P.Mark]
flattenMarks ground = map one
  where
    one = \case
      P.SetRgbColor r g b -> P.SetColor (swatchOf (cmykOf (byte r, byte g, byte b)))
      P.GradientPath rule p (P.Gradient geometry (P.RgbGradient stops)) ->
        P.GradientPath rule p (P.Gradient geometry (P.CmykGradient [(o, percents (cmykOf (rgbOf c))) | (o, c) <- stops]))
      P.Image (P.GlyphImageRef _ img) r -> case flattenImage ground r img of
        Right (flat, covered) -> P.Clipped r [P.Image (P.glyphImageRef flat) covered]
        -- an image that cannot be read again is kept, and the checks of preflight see it
        Left _ -> P.Image (P.glyphImageRef img) r
      P.Saved ms -> P.Saved (map one ms)
      P.Clipped r ms -> P.Clipped r (map one ms)
      P.ClippedPath p ms -> P.ClippedPath p (map one ms)
      P.Translated x y ms -> P.Translated x y (map one ms)
      P.Turned t r ms -> P.Turned t r (map one ms)
      P.ActualText t ms -> P.ActualText t (map one ms)
      P.OutlineCluster d r t ms -> P.OutlineCluster d r t (map one ms)
      P.PdfKitFormula d r t ms -> P.PdfKitFormula d r t (map one ms)
      P.ConcealableGlyphs r keys ms -> P.ConcealableGlyphs r keys (map one ms)
      P.ColourGlyphBox r keys ms -> P.ColourGlyphBox r keys (map one ms)
      m -> m
    byte v = fromIntegral v / 255
    rgbOf c = let (r, g, b) = Color.rgb8Components c in (byte r, byte g, byte b)
    swatchOf c = let (a, b, d, e) = percents c in P.Swatch a b d e
    percents (c, m, y, k) = (pc c, pc m, pc y, pc k)
    pc v = max 0 (min 100 (round (v * 100)))

{- | The fixed approximation of sRGB to CMYK of golem-color (root ADR 0474),
on doubles from 0 to 1.
-}
cmykOf :: (Double, Double, Double) -> (Double, Double, Double, Double)
cmykOf (r, g, b)
  | v <= 0 = (0, 0, 0, 1)
  | otherwise = ((v - r) / v, (v - g) / v, (v - b) / v, 1 - v)
  where
    v = max r (max g b)

{- | An image of a glyph in a rectangle as a DeviceCMYK image without a soft
mask, and the rectangle it is drawn in (root ADR 0644): its grid of 600
pixels an inch starts at the lower left corner of the rectangle and covers
it, the last column and row past its right and top sides, which the
drawing clips away. The colour at the centre of each pixel, interpolated
bilinearly from the pixels of the image with their alpha premultiplied, is
turned to CMYK and composited onto the ground.
-}
flattenImage :: Ground -> Rect -> P.ImageData -> Either Text (P.ImageData, Rect)
flattenImage ground (Rect rx ry (Sp rw) (Sp rh)) original = do
  img <- if P.imgDct original then decodeDct original else Right original
  let sw = P.imgWidth img
      sh = P.imgHeight img
      w = fromIntegral rw :: Double
      h = fromIntegral rh :: Double
      cols = max 1 (ceiling (w / pitch)) :: Int
      rows = max 1 (ceiling (h / pitch)) :: Int
      source = pixelsOf img
      at i j = source (max 0 (min (sw - 1) i)) (max 0 (min (sh - 1) j))
      -- the colour at a point of the source, in its pixels from its top left corner
      sample u v =
        let fx = u - 0.5
            fy = v - 0.5
            i0 = floor fx :: Int
            j0 = floor fy :: Int
            tx = fx - fromIntegral i0
            ty = fy - fromIntegral j0
            mix (a1, b1, c1, d1) (a2, b2, c2, d2) k = (a1 + k * (a2 - a1), b1 + k * (b2 - b1), c1 + k * (c2 - c1), d1 + k * (d2 - d1))
         in mix (mix (at i0 j0) (at (i0 + 1) j0) tx) (mix (at i0 (j0 + 1)) (at (i0 + 1) (j0 + 1)) tx) ty
      pixel col row =
        let -- the centre of the pixel from the lower left corner of the rectangle, in sp
            cx = (fromIntegral col + 0.5) * pitch
            cy = (fromIntegral (rows - 1 - row) + 0.5) * pitch
            (r, g, b, a) = sample (cx / w * fromIntegral sw) ((h - cy) / h * fromIntegral sh)
            alpha = clamp01 a
            (c, m, y, k) = if alpha <= 0 then (0, 0, 0, 0) else cmykOf (clamp01 (r / a), clamp01 (g / a), clamp01 (b / a))
            (gc, gm, gy, gk) = ground
            over s d = alpha * s + (1 - alpha) * d
         in [over c gc, over m gm, over y gy, over k gk]
      bytes = BS.pack [fromIntegral (round (255 * clamp01 v) :: Int) | row <- [0 .. rows - 1], col <- [0 .. cols - 1], v <- pixel col row]
      side n = Sp (round (fromIntegral n * pitch))
  if sw <= 0 || sh <= 0 || rw <= 0 || rh <= 0
    then Left "画像の大きさがありません"
    else
      Right
        ( P.ImageData
            { P.imgWidth = cols,
              P.imgHeight = rows,
              P.imgBits = 8,
              P.imgColor = P.CsCmyk,
              P.imgIcc = Nothing,
              P.imgData = bytes,
              P.imgDct = False,
              P.imgInvertedCmyk = False,
              P.imgAlpha = Nothing
            },
          Rect rx ry (side cols) (side rows)
        )
  where
    clamp01 = max 0 . min 1
    -- 1/600 inch in sp
    pitch = 65536 * 72 / 600 :: Double

{- | The premultiplied sRGB colour and alpha of a pixel of an image, each from
0 to 1, by column and row from the top.
-}
pixelsOf :: P.ImageData -> Int -> Int -> (Double, Double, Double, Double)
pixelsOf img i j =
  let w = P.imgWidth img
      bits = P.imgBits img
      top = fromIntegral (2 ^ bits - 1 :: Int) :: Double
      p = j * w + i
      at channels c = fromIntegral (sampleAt (P.imgData img) w channels bits p c) / top
      (r, g, b) = case P.imgColor img of
        P.CsGray -> let v = at 1 0 in (v, v, v)
        P.CsRgb -> (at 3 0, at 3 1, at 3 2)
        P.CsInks {} -> (1, 1, 1) -- of a figure, never of a glyph
        P.CsCmyk ->
          let (c, m, y, k) = (at 4 0, at 4 1, at 4 2, at 4 3)
              inv v = if P.imgInvertedCmyk img then 1 - v else v
           in ((1 - inv c) * (1 - inv k), (1 - inv m) * (1 - inv k), (1 - inv y) * (1 - inv k))
        P.CsIndexed palette ->
          let index = sampleAt (P.imgData img) w 1 bits p 0 * 3
              entry k = if index + k < BS.length palette then fromIntegral (BS.index palette (index + k)) / 255 else 0
           in (entry 0, entry 1, entry 2)
      a = case P.imgAlpha img of
        Just alpha -> fromIntegral (sampleAt (P.alphaSamples alpha) w 1 (P.alphaBits alpha) p 0) / fromIntegral (2 ^ P.alphaBits alpha - 1 :: Int)
        Nothing -> 1
   in (r * a, g * a, b * a, a)

-- * Geometry

sp :: Sp -> Double
sp (Sp v) = fromIntegral v

compose :: Affine -> Affine -> Affine
compose (a, b, c, d, e, f) (a', b', c', d', e', f') =
  (a * a' + c * b', b * a' + d * b', a * c' + c * d', b * c' + d * d', a * e' + c * f' + e, b * e' + d * f' + f)

apply :: Affine -> (Double, Double) -> (Double, Double)
apply (a, b, c, d, e, f) (x, y) = (a * x + c * y + e, b * x + d * y + f)

scaleOf :: Affine -> Double
scaleOf (a, b, c, d, _, _) = sqrt (abs (a * d - b * c))

-- | The transform of 'P.Turned': the frame turned into the rectangle (golem-driver ADR 0034).
turnAffine :: P.Turn -> Rect -> Affine
turnAffine turn (Rect x y w h) = case turn of
  P.TurnedRight -> (0, -1, 1, 0, sp x, sp (y + h))
  P.TurnedLeft -> (0, 1, -1, 0, sp (x + w), sp y)

moveAffine :: P.Move -> Affine
moveAffine = \case
  P.MoveBy x y -> (1, 0, 0, 1, sp x, sp y)
  P.MoveTurn turn r -> turnAffine turn r

rectPoly :: Affine -> Rect -> [(Double, Double)]
rectPoly t (Rect x y w h) = map (apply t) [(sp x, sp y), (sp (x + w), sp y), (sp (x + w), sp (y + h)), (sp x, sp (y + h))]

rectBox :: Affine -> Rect -> Box
rectBox t r = let ps = rectPoly t r in (minimum (map fst ps), minimum (map snd ps), maximum (map fst ps), maximum (map snd ps))

boxPoly :: Box -> [(Double, Double)]
boxPoly (x0, y0, x1, y1) = [(x0, y0), (x1, y0), (x1, y1), (x0, y1)]

-- | The subpaths of a path as polygons, each curve cut into 16 lines.
pathPolys :: Affine -> G.Path -> [[(Double, Double)]]
pathPolys t (G.Path subs) = [ps | s <- subs, let ps = subPoints t s, length ps > 2]

-- | The subpaths of a path as lines, closed ones back to their starts.
pathLines :: Affine -> G.Path -> [[(Double, Double)]]
pathLines t (G.Path subs) = [if G.subClosed s then ps <> take 1 ps else ps | s <- subs, let ps = subPoints t s]

subPoints :: Affine -> G.SubPath -> [(Double, Double)]
subPoints t (G.SubPath start segments _) = map (apply t) (point start : go start segments)
  where
    point (x, y) = (sp x, sp y)
    go _ [] = []
    go _ (G.LineTo q : rest) = point q : go q rest
    go p (G.CurveTo a b q : rest) = [cubic (point p) (point a) (point b) (point q) (fromIntegral k / 16) | k <- [1 .. 16 :: Int]] <> go q rest
    cubic (x0, y0) (x1, y1) (x2, y2) (x3, y3) u =
      let v = 1 - u
          f a b c d = v * v * v * a + 3 * v * v * u * b + 3 * v * u * u * c + u * u * u * d
       in (f x0 x1 x2 x3, f y0 y1 y2 y3)
