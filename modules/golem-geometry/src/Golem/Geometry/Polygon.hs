{- | Paths made polygons, and the regions inside them (root ADR 0437), in
exact rationals: no floating point, so a native build and a wasm build
give the same intervals.

A cubic curve is halved by de Casteljau's construction until both of
its inner control points are within 1/4 sp of its chord, and then
replaced by the chord; a cubic curve lies in the convex hull of its
control points, so the chord is within 1/4 sp of the curve. A polygon
is closed as a filled path is: every subpath, closed or not.
-}
module Golem.Geometry.Polygon
  ( RPoint,
    Bezier,
    flattenTolerance2,
    chordDistance2,
    splitCurve,
    flatPieces,
    flattenPath,
    flattenPathWith,
    flattenPathWithin,
    stripInside,
    coversPoint,
    EdgeIndex,
    Keyed,
    indexPolygons,
    reachInIndex,
  )
where

import Data.Function (on)
import Data.List (groupBy, sort, sortOn, tails)
import Data.Ratio (denominator, numerator, (%))
import GHC.Generics (Generic)
import Golem.Geometry (FillRule (..), Path (..), Point, Segment (..), SubPath (..))
import Golem.Length (Sp (..))

-- | A point in rationals of sp.
type RPoint = (Rational, Rational)

-- | A cubic curve: its start, its two control points and its end.
type Bezier = (RPoint, RPoint, RPoint, RPoint)

-- | The square of the distance a control point may be from the chord: (1/4 sp)².
flattenTolerance2 :: Rational
flattenTolerance2 = 1 / 16

-- | The square of the distance of a point from the segment of its two ends (a point when they are one).
chordDistance2 :: RPoint -> RPoint -> RPoint -> Rational
chordDistance2 (ax, ay) (bx, by) (px, py) =
  let dx = bx - ax
      dy = by - ay
      len2 = dx * dx + dy * dy
      t = if len2 == 0 then 0 else max 0 (min 1 (((px - ax) * dx + (py - ay) * dy) / len2))
      qx = ax + t * dx - px
      qy = ay + t * dy - py
   in qx * qx + qy * qy

-- | The two halves of a curve at t = 1/2 (de Casteljau).
splitCurve :: Bezier -> (Bezier, Bezier)
splitCurve (p0, p1, p2, p3) =
  let mid (ax, ay) (bx, by) = ((ax + bx) / 2, (ay + by) / 2)
      a = mid p0 p1
      b = mid p1 p2
      c = mid p2 p3
      d = mid a b
      e = mid b c
      m = mid d e
   in ((p0, a, d, m), (m, e, c, p3))

{- | The pieces of a curve, in order, each flat within 'flattenTolerance2':
the curve itself when it is, or else the pieces of its two halves
('splitCurve', 'chordDistance2').

The coordinates are kept as integers over one denominator, which each
halving makes 8 times as large. The pieces are exactly those of the same
steps in rationals, without a greatest common divisor at each of them.
-}
flatPieces :: Bezier -> [Bezier]
flatPieces = flatPiecesWithin flattenTolerance2

-- | 'flatPieces' within another distance than 'flattenTolerance2', given by its square.
flatPiecesWithin :: Rational -> Bezier -> [Bezier]
flatPiecesWithin tolerance2 (a, b, c, d) = go unit (up a, up b, up c, up d)
  where
    unit = foldl' lcm 1 [denominator v | (x, y) <- [a, b, c, d], v <- [x, y]]
    up (x, y) = (whole x, whole y)
    whole v = numerator v * (unit `quot` denominator v)
    go s piece@(p0, p1, p2, p3)
      | near p1 && near p2 = [(down p0, down p1, down p2, down p3)]
      | otherwise = let (l, r) = halves piece in go (8 * s) l <> go (8 * s) r
      where
        down (x, y) = (x % s, y % s)
        near = nearChord (numerator tolerance2 * s * s) (denominator tolerance2) p0 p3

-- | A point in integers over a denominator kept beside it.
type IPoint = (Integer, Integer)

-- | The halves of a curve as 'splitCurve' has them, over 8 times the denominator.
halves :: (IPoint, IPoint, IPoint, IPoint) -> ((IPoint, IPoint, IPoint, IPoint), (IPoint, IPoint, IPoint, IPoint))
halves ((x0, y0), (x1, y1), (x2, y2), (x3, y3)) = ((at a0, at a1, at a2, at m), (at m, at b2, at b1, at b0))
  where
    at f = (f x0 x1 x2 x3, f y0 y1 y2 y3)
    a0 p _ _ _ = 8 * p
    a1 p q _ _ = 4 * (p + q)
    a2 p q r _ = 2 * (p + 2 * q + r)
    m p q r t = p + 3 * (q + r) + t
    b2 _ q r t = 2 * (q + 2 * r + t)
    b1 _ _ r t = 4 * (r + t)
    b0 _ _ _ t = 8 * t

{- | Whether the square of the distance of a point from the segment of two
ends ('chordDistance2') is at most a tolerance. The first argument is the
numerator of the tolerance times the square of the denominator of the
points, and the second the denominator of the tolerance.
-}
nearChord :: Integer -> Integer -> IPoint -> IPoint -> IPoint -> Bool
nearChord limit unit (ax, ay) (bx, by) (px, py)
  | along <= 0 = within (ux * ux + uy * uy) 1
  | along >= len2 = within (vx * vx + vy * vy) 1
  | otherwise = let across = ux * dy - uy * dx in within (across * across) len2
  where
    dx = bx - ax
    dy = by - ay
    ux = px - ax
    uy = py - ay
    vx = px - bx
    vy = py - by
    len2 = dx * dx + dy * dy
    along = ux * dx + uy * dy
    -- the square n / d, over the square of the denominator of the points
    within n d = unit * n <= limit * d

{- | The polygons of a path: of each subpath, its start and the end of each
line and of each flat piece of each curve. A subpath of no segment is no
polygon.
-}
flattenPath :: Path -> [[RPoint]]
flattenPath = flattenPathWith (\(Sp x, Sp y) -> (toRational x, toRational y))

{- | The polygons of a path whose points are first mapped by an affine
function (root ADR 0464): an outline in the units of its image, scaled to
the size the image is placed at. An affine map takes a cubic curve to the
curve of the mapped control points, so the curves are flattened after the
map, within 'flattenTolerance2' of sp.
-}
flattenPathWith :: (Point -> RPoint) -> Path -> [[RPoint]]
flattenPathWith = flattenPathWithin flattenTolerance2

-- | 'flattenPathWith' within another distance than 'flattenTolerance2', given by its square.
flattenPathWithin :: Rational -> (Point -> RPoint) -> Path -> [[RPoint]]
flattenPathWithin tolerance2 rp (Path subs) = [polygon s | s <- subs, not (null (subSegments s))]
  where
    polygon (SubPath start segs _) = rp start : go (rp start) segs
    go _ [] = []
    go q (seg : rest) = case seg of
      LineTo p -> rp p : go (rp p) rest
      CurveTo a b e ->
        let ps = [p3 | (_, _, _, p3) <- flatPiecesWithin tolerance2 (q, rp a, rp b, rp e)]
         in ps <> go (rp e) rest

-- | The edges of polygons, each closed back to its start; edges of no length are left out.
edgesOf :: [[RPoint]] -> [(RPoint, RPoint)]
edgesOf polys = [(a, b) | poly@(_ : rest) <- polys, (a, b) <- zip poly (rest <> take 1 poly), a /= b]

covered :: FillRule -> Int -> Bool
covered rule w = case rule of
  NonZero -> w /= 0
  EvenOdd -> odd w

-- | Whether a point is on the segment.
onEdge :: RPoint -> (RPoint, RPoint) -> Bool
onEdge (px, py) ((ax, ay), (bx, by)) =
  (bx - ax) * (py - ay) == (by - ay) * (px - ax)
    && min ax bx <= px
    && px <= max ax bx
    && min ay by <= py
    && py <= max ay by

-- | The winding number of the edges round a point: upward edges to its right count +1, downward ones −1.
winding :: [(RPoint, RPoint)] -> RPoint -> Int
winding es (px, py) = sum (map at es)
  where
    at ((ax, ay), (bx, by))
      | ay <= py && py < by && side > 0 = 1
      | by <= py && py < ay && side < 0 = -1
      | otherwise = 0
      where
        side = (bx - ax) * (py - ay) - (px - ax) * (by - ay)

{- | Whether polygons cover a point by the fill rule, by the winding number
of their edges round it (a point on an edge counts as the winding number
gives it); the side of the border of a frame (root ADR 0525).
-}
coversPoint :: FillRule -> [[RPoint]] -> RPoint -> Bool
coversPoint rule polys p = covered rule (winding (edgesOf polys) p)

{- | The intervals of x whose points are inside the polygons by the fill
rule at every y from the first to the second (the strip), in order;
closed, and of no length where the inside narrows to a point (root ADR
0447).

The strip is cut at the vertices in it and where edges cross in it. In
each part, the edges that cross the part keep their order, so each gap
between two of them is inside or outside over the whole part; an outside
gap rules out the x it covers anywhere in the part, from the leftmost to
the rightmost place of its two edges. What no part rules out is inside
over the whole strip.
-}
stripInside :: FillRule -> [[RPoint]] -> Rational -> Rational -> [(Rational, Rational)]
stripInside rule polys y0 y1
  | y0 >= y1 = []
  | otherwise =
      let es = sortOn lowY [e | e@((_, ay), (_, by)) <- edgesOf polys, ay /= by, max ay by > y0, min ay by < y1]
          inStrip y = y0 < y && y < y1
          cuts = dedupe (sort ([y0, y1] <> [y | ((_, ay), (_, by)) <- es, y <- [ay, by], inStrip y]))
          crossings =
            dedupe
              ( sort
                  [ y
                  | e : later <- tails es,
                    f <- takeWhile ((< highY e) . lowY) later,
                    Just y <- [crossingY e f],
                    inStrip y
                  ]
              )
       in complementOf (sweep es [] crossings (zip cuts (drop 1 cuts)))
  where
    lowY ((_, ay), (_, by)) = min ay by
    highY ((_, ay), (_, by)) = max ay by
    -- the parts in order, with the edges that cross each: those that start
    -- at or below it and end above its bottom (no vertex is inside a part)
    sweep _ _ _ [] = []
    sweep pending active crossings ((ya, yb) : parts) =
      let (starting, later) = span ((<= ya) . lowY) pending
          active' = [e | e <- active <> starting, highY e > ya]
          -- the edges of a part cross where they change their order: the
          -- part is cut there too
          (inner, remaining) = span (< yb) (dropWhile (<= ya) crossings)
          pieces = let ys = ya : inner <> [yb] in zip ys (drop 1 ys)
       in concatMap (outsideIn rule active') pieces <> sweep later active' remaining parts

{- | The x ruled out in a part of the strip, given the edges that cross the
whole part and no other: open intervals, Nothing for no bound. The
winding number of a gap is that of the edges to its left, negated: left
of all the edges it is 0.
-}
outsideIn :: FillRule -> [(RPoint, RPoint)] -> (Rational, Rational) -> [(Maybe Rational, Maybe Rational)]
outsideIn rule es (ya, yb) =
  let ym = (ya + yb) / 2
      crossing = sortOn (`xAt` ym) es
      dir ((_, ay), (_, by)) = if ay < by then 1 else -1 :: Int
      ends e = (min (xAt e ya) (xAt e yb), max (xAt e ya) (xAt e yb))
      -- each gap with the edges on its sides and the winding number in it
      lefts = Nothing : map Just crossing
      rights = map Just crossing <> [Nothing]
      windings = scanl (\w e -> w - dir e) 0 crossing
      width l r = case (l, r) of
        (Just a, Just b) -> xAt a ym /= xAt b ym
        _ -> True
   in [ (fmap (fst . ends) l, fmap (snd . ends) r)
      | (l, r, w) <- zip3 lefts rights windings,
        width l r,
        not (covered rule w)
      ]

-- | The x of an edge at a y it reaches.
xAt :: (RPoint, RPoint) -> Rational -> Rational
xAt ((ax, ay), (bx, by)) y
  | ay == by = min ax bx
  | otherwise = ax + (bx - ax) * (y - ay) / (by - ay)

-- | The y where two edges cross at one point, inside both.
crossingY :: (RPoint, RPoint) -> (RPoint, RPoint) -> Maybe Rational
crossingY ((ax, ay), (bx, by)) ((cx, cy), (dx, dy)) =
  let rx = bx - ax
      ry = by - ay
      sx = dx - cx
      sy = dy - cy
      den = rx * sy - ry * sx
   in if den == 0
        then Nothing
        else
          let t = ((cx - ax) * sy - (cy - ay) * sx) / den
              u = ((cx - ax) * ry - (cy - ay) * rx) / den
           in if 0 <= t && t <= 1 && 0 <= u && u <= 1 then Just (ay + t * ry) else Nothing

-- | What open intervals leave: the closed intervals between them, in order.
complementOf :: [(Maybe Rational, Maybe Rational)] -> [(Rational, Rational)]
complementOf ruled
  | any (\(l, r) -> null l && null r) ruled = []
  | otherwise =
      let -- every interval ruled out has a bound on at least one side
          lowest = maximum' [r | (Nothing, Just r) <- ruled]
          highest = minimum' [l | (Just l, Nothing) <- ruled]
          inner = sort [(l, r) | (Just l, Just r) <- ruled, l < r]
       in case (lowest, highest) of
            (Just lo, Just hi) | lo <= hi -> sweep lo hi inner
            _ -> []
  where
    maximum' = \case
      [] -> Nothing
      zs -> Just (maximum zs)
    minimum' = \case
      [] -> Nothing
      zs -> Just (minimum zs)
    -- the closed intervals of [from, to] that no open (l, r) covers, the (l, r) in the order of l
    sweep from to = \case
      [] -> [(from, to)]
      (l, r) : rest
        | r <= from -> sweep from to rest
        | l >= to -> [(from, to)]
        | l < from -> after r rest
        | otherwise -> (from, l) : after r rest
      where
        after r rest = if r > to then [] else sweep r to rest

dedupe :: (Eq a) => [a] -> [a]
dedupe = \case
  a : b : rest | a == b -> dedupe (b : rest)
  a : rest -> a : dedupe rest
  [] -> []

{- | The edges and vertices of polygons by where they are across the
lines (y), so that 'reachInIndex' looks only at those near a box: a curve
flattened within 1/4 sp has many short edges.
-}
data EdgeIndex = EdgeIndex
  { -- | the edges by their lowest y
    eiEdges :: !(Keyed (RPoint, RPoint)),
    -- | the most an edge spans in y
    eiSpan :: !Rational,
    -- | the vertices by their y
    eiVertices :: !(Keyed Rational)
  }
  deriving stock (Generic)

-- | The index of the edges and the vertices of polygons.
indexPolygons :: [[RPoint]] -> EdgeIndex
indexPolygons polys =
  let es = edgesOf polys
      lowY ((_, ay), (_, by)) = min ay by
      highY ((_, ay), (_, by)) = max ay by
   in EdgeIndex
        (keyed [(lowY e, e) | e <- es])
        (maximum (0 : [highY e - lowY e | e <- es]))
        (keyed [(y, x) | poly <- polys, length poly > 1, (x, y) <- poly])

{- | The furthest x of the region inside the polygons of an index by the
fill rule within the box from x0 to x1 and from y0 to y1, edges included
(root ADR 0464): Nothing when the region does not meet the box.

The furthest point of the region in the box is on the boundary of their
common part: a vertex in the box, a point where an edge crosses a side of
the box, or a corner of the box inside the region. Along an edge the x is
furthest at an end of the part of the edge in the box, and along a side of
the box inside the region at an edge or at a corner, so these points are
all that need looking at.
-}
reachInIndex :: FillRule -> EdgeIndex -> (Rational, Rational) -> (Rational, Rational) -> Maybe Rational
reachInIndex rule ix (x0, x1) (y0, y1)
  | x0 > x1 || y0 > y1 = Nothing
  | null candidates = Nothing
  | otherwise = Just (maximum candidates)
  where
    -- the edges that reach the box across the lines: those from y0 less the longest span to y1 that end at y0 or after
    es =
      [ e
      | e@((_, ay), (_, by)) <- inRange (y0 - eiSpan ix) y1 (eiEdges ix),
        max ay by >= y0
      ]
    verticesIn = inRange y0 y1 (eiVertices ix)
    vertices = [x | x <- verticesIn, x0 <= x, x <= x1]
    -- the part of each edge on a side of the box across the lines: its furthest x within the box
    onSideY y =
      [ x
      | ((ax, ay), (bx, by)) <- es,
        min ay by <= y,
        y <= max ay by,
        x <- if ay == by then [min x1 (max ax bx) | max ax bx >= x0, min ax bx <= x1] else [ax + (bx - ax) * (y - ay) / (by - ay)],
        x0 <= x,
        x <= x1
      ]
    -- an edge that meets a side of the box along the lines there
    onSideX x =
      [ x
      | ((ax, ay), (bx, by)) <- es,
        min ax bx <= x,
        x <= max ax bx,
        let (lo, hi) = if ax == bx then (min ay by, max ay by) else let y = ay + (by - ay) * (x - ax) / (bx - ax) in (y, y),
        lo <= y1,
        hi >= y0
      ]
    -- a corner inside the region: on an edge, at a vertex, or covered; the edges that matter reach its y, so are in es
    inside p@(px, py) =
      elem px (inRange py py (eiVertices ix)) || any (onEdge p) es || covered rule (winding es p)
    corners = [x | x <- [x0, x1], y <- [y0, y1], inside (x, y)]
    candidates = vertices <> onSideY y0 <> onSideY y1 <> onSideX x0 <> onSideX x1 <> corners

{- | Values by a rational key, for the values of the keys within a closed
range: a search tree built once from the sorted keys (base has no map).
-}
data Keyed a = KLeaf | KNode !(Keyed a) !Rational [a] !(Keyed a)
  deriving stock (Generic)

-- | The tree of values by their keys, balanced by splitting the sorted keys in the middle.
keyed :: [(Rational, a)] -> Keyed a
keyed kvs = build [(fst (head' g), map snd g) | g <- groupBy ((==) `on` fst) (sortOn fst kvs)]
  where
    head' g = case g of
      x : _ -> x
      [] -> error "keyed: an empty group"
    build xs = case splitAt (length xs `div` 2) xs of
      (_, []) -> KLeaf
      (l, (k, vs) : r) -> KNode (build l) k vs (build r)

-- | The values whose keys are from lo to hi, both included.
inRange :: Rational -> Rational -> Keyed a -> [a]
inRange lo hi = go
  where
    go KLeaf = []
    go (KNode l k vs r) =
      (if lo < k then go l else [])
        <> (if lo <= k && k <= hi then vs else [])
        <> (if k < hi then go r else [])
