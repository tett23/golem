{- | PROTOTYPE (proto-math branch): the geometry of TikZ pictures in
points, y up: affine matrices, path segments, Bézier splits, node shapes
and their borders and anchors.
-}
module Golem.Tikz.Geometry
  ( P,
    M (..),
    idM,
    appM,
    linM,
    mulM,
    invM,
    translateM,
    rotateM,
    scaleM,
    add,
    sub,
    scaleP,
    norm,
    dist,
    angleOf,
    dirOf,
    cosD,
    sinD,
    Seg (..),
    segEnd,
    segPoints,
    mapSeg,
    Piece,
    along,
    tangentAt,
    bezier,
    splitBezier,
    shortenEnd,
    shortenStart,
    reverseSegs,
    circleSegs,
    ellipseSegs,
    arcSegs,
    smoothSegs,
    roundCorners,
    Shape (..),
    NodeGeom (..),
    pointGeom,
    borderToward,
    exitAlong,
    borderAngle,
    anchorPoint,
    compassAnchor,
    shapeSegs,
  )
where

import Data.Maybe (listToMaybe)
import Data.Text (Text)
import Data.Text qualified as T
import Golem.Tikz.Math (atan2D, cosDeg, piD, sinDeg, sqrtD, tanDeg)

type P = (Double, Double)

-- | x' = a x + c y + e, y' = b x + d y + f
data M = M !Double !Double !Double !Double !Double !Double
  deriving stock (Eq, Show)

idM :: M
idM = M 1 0 0 1 0 0

appM :: M -> P -> P
appM (M a b c d e f) (x, y) = (a * x + c * y + e, b * x + d * y + f)

linM :: M -> P -> P
linM (M a b c d _ _) (x, y) = (a * x + c * y, b * x + d * y)

-- | @mulM m n@ applies n first, then m.
mulM :: M -> M -> M
mulM (M a b c d e f) (M a' b' c' d' e' f') =
  M (a * a' + c * b') (b * a' + d * b') (a * c' + c * d') (b * c' + d * d') (a * e' + c * f' + e) (b * e' + d * f' + f)

invM :: M -> M
invM (M a b c d e f) =
  let det = a * d - b * c
      k = if abs det < 1e-12 then 0 else 1 / det
      a' = d * k
      b' = negate b * k
      c' = negate c * k
      d' = a * k
   in M a' b' c' d' (negate (a' * e + c' * f)) (negate (b' * e + d' * f))

translateM :: P -> M
translateM (x, y) = M 1 0 0 1 x y

rotateM :: Double -> M
rotateM t = M (cosD t) (sinD t) (negate (sinD t)) (cosD t) 0 0

scaleM :: Double -> Double -> M
scaleM sx sy = M sx 0 0 sy 0 0

add :: P -> P -> P
add (a, b) (c, d) = (a + c, b + d)

sub :: P -> P -> P
sub (a, b) (c, d) = (a - c, b - d)

scaleP :: Double -> P -> P
scaleP k (x, y) = (k * x, k * y)

norm :: P -> P
norm (x, y) = let l = sqrtD (x * x + y * y) in if l < 1e-12 then (1, 0) else (x / l, y / l)

dist :: P -> P -> Double
dist (a, b) (c, d) = sqrtD ((a - c) ^ (2 :: Int) + (b - d) ^ (2 :: Int))

-- | The angle in degrees of the vector from the first point to the second.
angleOf :: P -> P -> Double
angleOf (x0, y0) (x1, y1) = atan2D (y1 - y0) (x1 - x0) * 180 / piD

dirOf :: Double -> P
dirOf a = (cosD a, sinD a)

cosD, sinD :: Double -> Double
cosD = cosDeg
sinD = sinDeg

data Seg = SMove !P | SLine !P | SCurve !P !P !P | SClose
  deriving stock (Eq, Show)

segEnd :: P -> Seg -> P
segEnd cur = \case
  SMove p -> p
  SLine p -> p
  SCurve _ _ p -> p
  SClose -> cur

segPoints :: Seg -> [P]
segPoints = \case
  SMove p -> [p]
  SLine p -> [p]
  SCurve a b c -> [a, b, c]
  SClose -> []

mapSeg :: (P -> P) -> Seg -> Seg
mapSeg f = \case
  SMove p -> SMove (f p)
  SLine p -> SLine (f p)
  SCurve a b c -> SCurve (f a) (f b) (f c)
  SClose -> SClose

-- | A piece of a path that a node may sit on: its start and its segments (two for @-|@).
type Piece = (P, [Seg])

-- | The point at a fraction of a piece; a piece of several segments gives each an equal share.
along :: Piece -> Double -> P
along (p0, segs) t = case drawn of
  [] -> p0
  _ ->
    let n = length drawn
        k = min (n - 1) (max 0 (floor (t * fromIntegral n)))
        u = t * fromIntegral n - fromIntegral k
        (s0, s) = drawn !! k
     in at s0 s u
  where
    drawn = zip (scanl segEnd p0 segs) segs
    at s0 s u = case s of
      SLine p1 -> lerp s0 p1 u
      SCurve a b c -> bezier s0 a b c u
      SMove p -> p
      SClose -> s0
    lerp (x0, y0) (x1, y1) u = (x0 + (x1 - x0) * u, y0 + (y1 - y0) * u)

-- | The direction (a unit vector) of a piece at a fraction.
tangentAt :: Piece -> Double -> P
tangentAt pc t =
  let e = 1e-3
      a = along pc (max 0 (t - e))
      b = along pc (min 1 (t + e))
   in norm (sub b a)

bezier :: P -> P -> P -> P -> Double -> P
bezier (x0, y0) (x1, y1) (x2, y2) (x3, y3) t =
  let u = 1 - t
      f a b c d = u * u * u * a + 3 * u * u * t * b + 3 * u * t * t * c + t * t * t * d
   in (f x0 x1 x2 x3, f y0 y1 y2 y3)

-- | A cubic split at t: the control points of the first part and of the second.
splitBezier :: P -> P -> P -> P -> Double -> ((P, P, P), (P, P, P))
splitBezier p0 p1 p2 p3 t =
  let l a b = add a (scaleP t (sub b a))
      p01 = l p0 p1
      p12 = l p1 p2
      p23 = l p2 p3
      p012 = l p01 p12
      p123 = l p12 p23
      m = l p012 p123
   in ((p01, p012, m), (p123, p23, p3))

{- | The segments without the last @d@ points of their last drawn
segment, and the point where they now end.
-}
shortenEnd :: Double -> P -> [Seg] -> [Seg]
shortenEnd d start segs
  | d <= 0 = segs
  | otherwise = case lastDrawn of
      Nothing -> segs
      Just i ->
        let s0 = starts !! i
            s' = case segs !! i of
              SLine p ->
                let l = dist s0 p
                 in SLine (if l <= d then s0 else add p (scaleP (d / l) (sub s0 p)))
              SCurve a b c ->
                let t = paramAtDistance (\u -> bezier s0 a b c u) c d
                    ((a', b', m), _) = splitBezier s0 a b c t
                 in SCurve a' b' m
              other -> other
         in take i segs <> [s'] <> drop (i + 1) segs
  where
    starts = scanl segEnd start segs
    lastDrawn = listToMaybe (reverse [i | (i, s) <- zip [0 ..] segs, isDrawn s])

-- | The segments without the first @d@ points of their first drawn segment.
shortenStart :: Double -> P -> [Seg] -> [Seg]
shortenStart d start segs
  | d <= 0 = segs
  | otherwise = case firstDrawn of
      Nothing -> segs
      Just i ->
        let s0 = starts !! i
            new = case segs !! i of
              SLine p ->
                let l = dist s0 p
                 in if l <= d then (p, SLine p) else (add s0 (scaleP (d / l) (sub p s0)), SLine p)
              SCurve a b c ->
                let t = 1 - paramAtDistance (\u -> bezier c b a s0 u) s0 d
                    (_, (a', b', c')) = splitBezier s0 a b c t
                 in (bezier s0 a b c t, SCurve a' b' c')
              other -> (s0, other)
            before = take i segs
            movedBefore = case reverse before of
              SMove _ : rest -> reverse rest
              _ -> before
         in movedBefore <> [SMove (fst new), snd new] <> drop (i + 1) segs
  where
    starts = scanl segEnd start segs
    firstDrawn = listToMaybe [i | (i, s) <- zip [0 ..] segs, isDrawn s]

isDrawn :: Seg -> Bool
isDrawn = \case
  SLine _ -> True
  SCurve {} -> True
  _ -> False

-- | The parameter (from 1 down) where a curve is @d@ away from a point.
paramAtDistance :: (Double -> P) -> P -> Double -> Double
paramAtDistance f end d = go 0 1 (40 :: Int)
  where
    go lo hi 0 = (lo + hi) / 2
    go lo hi n =
      let mid = (lo + hi) / 2
       in if dist (f mid) end > d then go mid hi (n - 1) else go lo mid (n - 1)

reverseSegs :: P -> [Seg] -> [Seg]
reverseSegs start segs =
  let pts = scanl segEnd start segs
      pairs = reverse (zip pts segs)
   in case pairs of
        [] -> []
        ((_, lastS) : _) -> SMove (segEnd (last pts) lastS) : concatMap back pairs
  where
    back (s0, s) = case s of
      SLine _ -> [SLine s0]
      SCurve a b _ -> [SCurve b a s0]
      _ -> []

-- | A circle as four curves, through a matrix's linear part.
circleSegs :: P -> (P -> P) -> Double -> [Seg]
circleSegs c lin r = ellipseSegs c lin r r

ellipseSegs :: P -> (P -> P) -> Double -> Double -> [Seg]
ellipseSegs c lin rx ry =
  let pt t = add c (lin (rx * cosD t, ry * sinD t))
   in SMove (pt 0) : arcSegs c lin rx ry 0 360 <> [SClose]

-- | An arc of an ellipse from one angle to another, in curves of at most 90 degrees.
arcSegs :: P -> (P -> P) -> Double -> Double -> Double -> Double -> [Seg]
arcSegs c lin rx ry a b =
  let n = max 1 (ceiling (abs (b - a) / 90 - 1e-9) :: Int)
      step = (b - a) / fromIntegral n
      local (x, y) = add c (lin (x, y))
      piece k =
        let t0 = a + step * fromIntegral k
            t1 = t0 + step
            h = 4 / 3 * tanDeg ((t1 - t0) / 4)
            p0 = (rx * cosD t0, ry * sinD t0)
            p1 = (rx * cosD t1, ry * sinD t1)
            c1 = (fst p0 - h * rx * sinD t0, snd p0 + h * ry * cosD t0)
            c2 = (fst p1 + h * rx * sinD t1, snd p1 - h * ry * cosD t1)
         in SCurve (local c1) (local c2) (local p1)
   in map piece [0 .. n - 1]

-- | Curves through the points, as TikZ's @smooth@ (tension 0.55).
smoothSegs :: [P] -> [Seg]
smoothSegs ps =
  let n = length ps
      at i = ps !! max 0 (min (n - 1) i)
      k = 0.55 / 3 * 2
      seg i =
        let p0 = at (i - 1)
            p1 = at i
            p2 = at (i + 1)
            p3 = at (i + 2)
            c1 = add p1 (scaleP (k / 2) (sub p2 p0))
            c2 = sub p2 (scaleP (k / 2) (sub p3 p1))
         in SCurve c1 c2 p2
   in case ps of
        [] -> []
        p : _ -> SMove p : map seg [0 .. n - 2]

-- | Polylines with their corners rounded by a radius (curves are kept).
roundCorners :: Double -> [Seg] -> [Seg]
roundCorners r segs0 = concatMap sub' (splitSub segs0)
  where
    splitSub = go [] []
      where
        go acc cur = \case
          [] -> reverse (finish cur acc)
          s@(SMove _) : rest -> go (finish cur acc) [s] rest
          s : rest -> go acc (cur <> [s]) rest
        finish cur acc = if null cur then acc else cur : acc
    sub' = \case
      SMove p0 : rest
        | all isLine rest || closedLines rest ->
            let closed = any isClose rest
                pts = p0 : [p | SLine p <- rest]
                pts' = if closed && length pts > 1 && last pts /= p0 then pts else if closed then init pts else pts
             in rounded closed pts'
      other -> other
    isLine = \case SLine _ -> True; _ -> False
    isClose = \case SClose -> True; _ -> False
    closedLines rest = all (\s -> isLine s || isClose s) rest
    rounded closed pts
      | length pts < 3 && not closed = SMove (head' pts) : map SLine (drop 1 pts)
      | otherwise =
          let n = length pts
              idx i = pts !! (i `mod` n)
              corner i =
                let p = idx i
                    a = idx (i - 1)
                    b = idx (i + 1)
                    da = dist p a
                    db = dist p b
                    ra = min r (da / 2)
                    rb = min r (db / 2)
                    pa = add p (scaleP (ra / da) (sub a p))
                    pb = add p (scaleP (rb / db) (sub b p))
                    ca = add pa (scaleP 0.5523 (sub p pa))
                    cb = add pb (scaleP 0.5523 (sub p pb))
                 in (pa, SCurve ca cb pb)
           in if closed
                then
                  let cs = map corner [0 .. n - 1]
                   in SMove (snd' (last cs)) : concat [[SLine pa, c] | (pa, c) <- cs] <> [SClose]
                else
                  let cs = map corner [1 .. n - 2]
                   in SMove (head' pts) : concat [[SLine pa, c] | (pa, c) <- cs] <> [SLine (last pts)]
    head' = \case
      p : _ -> p
      [] -> (0, 0)
    snd' (_, s) = case s of
      SCurve _ _ p -> p
      _ -> (0, 0)

data Shape = ShRect | ShCircle | ShEllipse | ShDiamond | ShPolygon !Int | ShCoordinate
  deriving stock (Eq, Show)

{- | A node placed: its centre, its extents to the left, right, top and
bottom of the centre, its shape, the y of its baseline, and the x of the
left of its text.
-}
data NodeGeom = NodeGeom
  { ngC :: !P,
    ngL :: !Double,
    ngR :: !Double,
    ngT :: !Double,
    ngB :: !Double,
    ngShape :: !Shape,
    ngBase :: !Double
  }
  deriving stock (Eq, Show)

pointGeom :: P -> NodeGeom
pointGeom p = NodeGeom p 0 0 0 0 ShCoordinate (snd p)

-- | Where the ray from the centre in a direction meets the border.
borderDir :: NodeGeom -> P -> P
borderDir g v@(vx, vy)
  | abs vx < 1e-12 && abs vy < 1e-12 = ngC g
  | otherwise = add (ngC g) (scaleP k v)
  where
    hw = ngR g
    hh = ngT g
    k = case ngShape g of
      ShCoordinate -> 0
      ShRect ->
        minimum
          ( [(if vx > 0 then ngR g else ngL g) / abs vx | abs vx > 1e-12]
              <> [(if vy > 0 then ngT g else ngB g) / abs vy | abs vy > 1e-12]
          )
      ShCircle -> hw / sqrtD (vx * vx + vy * vy)
      ShEllipse -> 1 / sqrtD ((vx / hw) ^ (2 :: Int) + (vy / hh) ^ (2 :: Int))
      ShDiamond -> 1 / (abs vx / hw + abs vy / hh)
      ShPolygon n ->
        let corners = [dirOf (90 + 360 * fromIntegral i / fromIntegral n) | i <- [0 .. n]]
            pts = map (scaleP hw) corners
            hits = [t | (a, b) <- zip pts (drop 1 pts), Just t <- [rayHit v a b]]
         in if null hits then 0 else minimum hits
    rayHit (dx, dy) (ax, ay) (bx, by) =
      let ex = bx - ax
          ey = by - ay
          den = dx * ey - dy * ex
       in if abs den < 1e-12
            then Nothing
            else
              let t = (ax * ey - ay * ex) / den
                  s = (ax * dy - ay * dx) / den
               in if t > 0 && s >= -1e-9 && s <= 1 + 1e-9 then Just t else Nothing

-- | Whether a point is inside a node's shape.
inside :: NodeGeom -> P -> Bool
inside g p =
  let (dx, dy) = sub p (ngC g)
   in case ngShape g of
        ShCoordinate -> False
        ShRect -> dx >= negate (ngL g) && dx <= ngR g && dy >= negate (ngB g) && dy <= ngT g
        _ -> dist (borderDir g (dx, dy)) (ngC g) >= sqrtD (dx * dx + dy * dy)

-- | Where the segment from a point inside a node toward another point leaves the node.
exitAlong :: NodeGeom -> P -> P -> P
exitAlong g a b
  | not (inside g a) = a
  | otherwise = go 0 1 (50 :: Int)
  where
    at t = add a (scaleP t (sub b a))
    go lo hi 0 = at ((lo + hi) / 2)
    go lo hi n = let mid = (lo + hi) / 2 in if inside g (at mid) then go mid hi (n - 1) else go lo mid (n - 1)

-- | The border point on the line toward another point.
borderToward :: NodeGeom -> P -> P
borderToward g p = borderDir g (sub p (ngC g))

borderAngle :: NodeGeom -> Double -> P
borderAngle g a = borderDir g (dirOf a)

-- | The compass anchor (south, north east, ...) nearest to an angle.
compassAnchor :: Double -> Text
compassAnchor a0 =
  let a = a0 - 360 * fromIntegral (floor (a0 / 360) :: Integer)
      names = ["east", "north east", "north", "north west", "west", "south west", "south", "south east"]
   in names !! (round (a / 45) `mod` 8)

-- | A named anchor or an angle.
anchorPoint :: Double -> NodeGeom -> Text -> Maybe P
anchorPoint ex g a0 = case T.strip a0 of
  "center" -> Just c
  "base" -> Just (cx, ngBase g)
  "base west" -> Just (cx - ngL g, ngBase g)
  "base east" -> Just (cx + ngR g, ngBase g)
  "mid" -> Just (cx, ngBase g + ex / 2)
  "mid west" -> Just (cx - ngL g, ngBase g + ex / 2)
  "mid east" -> Just (cx + ngR g, ngBase g + ex / 2)
  "text" -> Just (cx - ngL g, ngBase g)
  "north" -> Just (dirPt (0, 1))
  "south" -> Just (dirPt (0, -1))
  "east" -> Just (dirPt (1, 0))
  "west" -> Just (dirPt (-1, 0))
  "north east" -> Just (corner 1 1)
  "north west" -> Just (corner (-1) 1)
  "south east" -> Just (corner 1 (-1))
  "south west" -> Just (corner (-1) (-1))
  t -> case reads (T.unpack t) :: [(Double, String)] of
    [(v, "")] -> Just (borderAngle g v)
    _ -> Nothing
  where
    c@(cx, cy) = ngC g
    dirPt v = case ngShape g of
      ShRect -> case v of
        (0, 1) -> (cx, cy + ngT g)
        (0, _) -> (cx, cy - ngB g)
        (1, _) -> (cx + ngR g, cy)
        _ -> (cx - ngL g, cy)
      _ -> borderDir g v
    corner sx sy = case ngShape g of
      ShRect -> (cx + (if sx > 0 then ngR g else negate (ngL g)), cy + (if sy > 0 then ngT g else negate (ngB g)))
      ShDiamond -> borderDir g (sx * ngR g, sy * ngT g)
      _ -> borderDir g (sx, sy)

-- | The outline of a node's shape.
shapeSegs :: NodeGeom -> [Seg]
shapeSegs g =
  let (cx, cy) = ngC g
   in case ngShape g of
        ShCoordinate -> []
        ShRect ->
          let x0 = cx - ngL g
              x1 = cx + ngR g
              y0 = cy - ngB g
              y1 = cy + ngT g
           in [SMove (x0, y0), SLine (x1, y0), SLine (x1, y1), SLine (x0, y1), SClose]
        ShCircle -> circleSegs (cx, cy) id (ngR g)
        ShEllipse -> ellipseSegs (cx, cy) id (ngR g) (ngT g)
        ShDiamond -> [SMove (cx + ngR g, cy), SLine (cx, cy + ngT g), SLine (cx - ngL g, cy), SLine (cx, cy - ngB g), SClose]
        ShPolygon n ->
          let pts = [add (cx, cy) (scaleP (ngR g) (dirOf (90 + 360 * fromIntegral i / fromIntegral n))) | i <- [0 .. n - 1]]
           in case pts of
                p : more -> SMove p : map SLine more <> [SClose]
                [] -> []
