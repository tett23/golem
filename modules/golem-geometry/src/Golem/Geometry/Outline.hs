{- | The outlines a die cuts (root ADR 0843), decided on polygons in exact
rationals: whether a closed outline crosses or touches itself, whether two
of them touch, and how far a rectangle is from their edges. A curve is
halved until its two control points are within 0.001 mm of the chord, so
that the polygon is within 0.001 mm of the curve.
-}
module Golem.Geometry.Outline
  ( dieTolerance,
    outlinePolygon,
    Edge,
    polygonEdges,
    simplePolygon,
    polygonsTouch,
    insidePolygon,
    roundedRect,
    Corner (..),
    rectDistance2,
    edgeDistance2,
    entersRect,
  )
where

import Data.List (sortOn, tails)
import Golem.Geometry
import Golem.Geometry.Polygon
import Golem.Length (Sp (..))

-- | 0.001 mm in sp.
dieTolerance :: Rational
dieTolerance = 72 * 65536 / 25400

{- | The polygon of a closed subpath: its start and the ends of its lines
and of the flat pieces of its curves. The vertices are on the outline.
-}
outlinePolygon :: SubPath -> [RPoint]
outlinePolygon sub = concat (flattenPathWithin (dieTolerance * dieTolerance) point (Path [sub]))
  where
    point (Sp x, Sp y) = (toRational x, toRational y)

type Edge = (RPoint, RPoint)

-- | The edges of a polygon closed back to its start, without those of no length.
polygonEdges :: [RPoint] -> [Edge]
polygonEdges poly = [(a, b) | (a, b) <- zip poly (drop 1 poly <> take 1 poly), a /= b]

-- | Whether the polygon neither crosses nor touches itself but where an edge starts at the end of the one before.
simplePolygon :: [RPoint] -> Bool
simplePolygon poly = count >= 3 && not (any fold following) && not (any meet (near (zip [0 ..] es)))
  where
    es = polygonEdges poly
    count = length es
    following = zip es (drop 1 es <> take 1 es)
    -- the edge goes back over the one before
    fold ((a, b), (_, c)) = cross a b c == 0 && dot b a c > 0
    meet ((i, e), (j, f)) = not (adjacent i j) && edgesTouch e f
    adjacent i j = abs (i - j) `elem` [1, count - 1 :: Int]

-- | Whether the edges of two polygons cross or touch.
polygonsTouch :: [RPoint] -> [RPoint] -> Bool
polygonsTouch a b = or [edgesTouch e f | ((s, e), (t, f)) <- near (map (False,) (polygonEdges a) <> map (True,) (polygonEdges b)), s /= t]

-- | The pairs of edges whose boxes meet, each once.
near :: [(a, Edge)] -> [((a, Edge), (a, Edge))]
near es =
  [ (e, f)
  | e@(_, a) : later <- tails (sortOn (lowX . snd) es),
    f@(_, b) <- takeWhile ((<= highX a) . lowX . snd) later,
    lowY b <= highY a,
    lowY a <= highY b
  ]
  where
    lowX ((x, _), (x', _)) = min x x'
    highX ((x, _), (x', _)) = max x x'
    lowY ((_, y), (_, y')) = min y y'
    highY ((_, y), (_, y')) = max y y'

-- | Whether two closed segments share a point.
edgesTouch :: Edge -> Edge -> Bool
edgesTouch (a, b) (c, d) = (opposite (cross a b c) (cross a b d) && opposite (cross c d a) (cross c d b)) || on a b c || on a b d || on c d a || on c d b
  where
    opposite s t = (s > 0 && t < 0) || (s < 0 && t > 0)
    on p@(px, py) q@(qx, qy) r@(rx, ry) = cross p q r == 0 && min px qx <= rx && rx <= max px qx && min py qy <= ry && ry <= max py qy

-- | Twice the area of the triangle: positive when the third point is on the left of the line from the first to the second.
cross :: RPoint -> RPoint -> RPoint -> Rational
cross (ax, ay) (bx, by) (cx, cy) = (bx - ax) * (cy - ay) - (by - ay) * (cx - ax)

-- | The product of the vectors from the first point to the two others.
dot :: RPoint -> RPoint -> RPoint -> Rational
dot (ox, oy) (ax, ay) (bx, by) = (ax - ox) * (bx - ox) + (ay - oy) * (by - oy)

insidePolygon :: [RPoint] -> RPoint -> Bool
insidePolygon poly = coversPoint NonZero [poly]

-- | The corners of a page, in the order production.json lists them.
data Corner = TopLeft | TopRight | BottomRight | BottomLeft
  deriving stock (Eq, Ord, Show, Enum, Bounded)

{- | A rectangle with some of its corners rounded by a radius: each quarter
of a circle is one cubic curve, which is within 0.03% of the radius. The
checks of a die alone use it.
-}
roundedRect :: Rect -> Sp -> [Corner] -> SubPath
roundedRect (Rect x y w h) r corners = case concatMap corner [TopLeft, TopRight, BottomRight, BottomLeft] of
  LineTo start : rest -> SubPath start rest True
  rest -> SubPath (x, y) rest True
  where
    (right, top) = (x + w, y + h)
    k = Sp (round (0.5522847498 * toRational (unSp r)))
    corner c = case c of
      TopLeft -> turn c (x, top - r) (x, top - r + k) (x + r - k, top) (x + r, top) (x, top)
      TopRight -> turn c (right - r, top) (right - r + k, top) (right, top - r + k) (right, top - r) (right, top)
      BottomRight -> turn c (right, y + r) (right, y + r - k) (right - r + k, y) (right - r, y) (right, y)
      BottomLeft -> turn c (x + r, y) (x + r - k, y) (x, y + r - k) (x, y + r) (x, y)
    turn c from a b to square
      | c `elem` corners = [LineTo from, CurveTo a b to]
      | otherwise = [LineTo square]

-- | The square of the distance of a segment from a rectangle, 0 when they touch.
rectDistance2 :: Rect -> Edge -> Rational
rectDistance2 rect e
  | insideOf (fst e) || any (edgesTouch e) sides = 0
  | otherwise = minimum (map (edgeDistance2 e) sides)
  where
    (x0, y0, x1, y1) = sidesOf rect
    sides = polygonEdges [(x0, y0), (x1, y0), (x1, y1), (x0, y1)]
    insideOf (x, y) = x0 <= x && x <= x1 && y0 <= y && y <= y1

-- | The square of the distance of two segments, 0 when they touch.
edgeDistance2 :: Edge -> Edge -> Rational
edgeDistance2 e@(a, b) f@(c, d)
  | edgesTouch e f = 0
  | otherwise = minimum [chordDistance2 a b c, chordDistance2 a b d, chordDistance2 c d a, chordDistance2 c d b]

-- | Whether a segment goes through the inside of a rectangle, more than along its sides.
entersRect :: Rect -> Edge -> Bool
entersRect rect ((ax, ay), (bx, by)) = case (,) <$> open ax bx x0 x1 <*> open ay by y0 y1 of
  Just ((lo, hi), (lo', hi')) -> let (l, h) = (max lo lo', min hi hi') in l < h && l < 1 && h > 0
  Nothing -> False
  where
    (x0, y0, x1, y1) = sidesOf rect
    -- the open interval of t where the point of the line is strictly between two values
    open p q low high
      | p == q = if low < p && p < high then Just (-1, 2) else Nothing
      | q > p = Just ((low - p) / (q - p), (high - p) / (q - p))
      | otherwise = Just ((high - p) / (q - p), (low - p) / (q - p))

sidesOf :: Rect -> (Rational, Rational, Rational, Rational)
sidesOf (Rect (Sp x) (Sp y) (Sp w) (Sp h)) = (toRational x, toRational y, toRational (x + w), toRational (y + h))
