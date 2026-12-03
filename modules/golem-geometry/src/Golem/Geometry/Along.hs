{- | Lines drawn along a path (root ADR 0525): the polyline of a subpath,
its length, the lengths of dashes and dots made to fit it, the half
periods of a wave, the polylines of the lines of several lines shifted
toward the before side, and the before side of the border of a frame.

The before side of a path is the left hand of the way it goes, as seen
on the page: with y going up as in PDF, the side of (−dy, dx) for the
way (dx, dy). Every length is an 'Sp'; the rationals in between are
rounded to sp half to even, the integer square roots toward zero.
-}
module Golem.Geometry.Along
  ( roundHalfEven,
    roundHalfUp,
    isqrt,
    zeroLength,
    polylineOf,
    segmentLength,
    polylineLength,
    DashFit (..),
    dashFit,
    DotFit (..),
    dotFit,
    waveHalves,
    multiLines,
    offsetPolyline,
    outsideFirst,
    wavePath,
  )
where

import Data.Bifunctor (bimap)
import Data.Ratio ((%))
import Golem.Geometry (FillRule (..), Path (..), Point, Segment (..), SubPath (..))
import Golem.Geometry.Polygon (RPoint, coversPoint, flattenPath, flattenPathWith)
import Golem.Length (Sp (..))

-- | A rational of sp rounded to sp, half to even.
roundHalfEven :: Rational -> Sp
roundHalfEven = Sp . round

-- | a / b rounded to an integer, half up, for b greater than 0 (the "四捨五入" of the rules).
roundHalfUp :: Rational -> Integer
roundHalfUp x = floor (x + 1 / 2)

-- | The integer square root, toward zero, of a number not negative.
isqrt :: Integer -> Integer
isqrt n
  | n <= 0 = 0
  | otherwise = go n
  where
    go x =
      let y = (x + n `div` x) `div` 2
       in if y >= x then x else go y

-- | Whether every point of a subpath, its control points too, is at one place.
zeroLength :: SubPath -> Bool
zeroLength (SubPath s segs _) = all (all (== s) . pointsOf) segs
  where
    pointsOf = \case
      LineTo p -> [p]
      CurveTo a b e -> [a, b, e]

{- | The polyline of a subpath: its curves flattened ('flattenPath'),
each point rounded to sp, and the points that are then at the place of
the one before made one. A closed subpath does not repeat its start at
its end.
-}
polylineOf :: SubPath -> [Point]
polylineOf sub =
  let pts = case flattenPathWith toR (Path [sub]) of
        [ps] -> map toSp ps
        _ -> [subStart sub]
   in case dedupe pts of
        s : rest | subClosed sub -> s : reverse (dropWhile (== s) (reverse rest))
        merged -> merged
  where
    toR (Sp x, Sp y) = (toRational x, toRational y)
    toSp (x, y) = (roundHalfEven x, roundHalfEven y)

-- | Points next to one another at one place made one.
dedupe :: (Eq a) => [a] -> [a]
dedupe = \case
  a : b : rest | a == b -> dedupe (b : rest)
  a : rest -> a : dedupe rest
  [] -> []

-- | The length of a segment: the integer square root of the sum of the squares, toward zero.
segmentLength :: Point -> Point -> Sp
segmentLength (Sp ax, Sp ay) (Sp bx, Sp by) = Sp (isqrt ((bx - ax) ^ (2 :: Int) + (by - ay) ^ (2 :: Int)))

-- | The segments of a polyline, closed back to its start when the first argument is true.
segmentsOf :: Bool -> [Point] -> [(Point, Point)]
segmentsOf closed ps = case ps of
  [] -> []
  p : _ -> let ends = if closed then drop 1 ps <> [p] else drop 1 ps in [(a, b) | (a, b) <- zip ps ends, a /= b]

-- | The length of a polyline: the sum of the lengths of its segments, closed when the first argument is true.
polylineLength :: Bool -> [Point] -> Sp
polylineLength closed ps = sum [segmentLength a b | (a, b) <- segmentsOf closed ps]

{- | The dashes made to fit a length: their number n, and the length of a
dash and of a gap, d' and g'.
-}
data DashFit = DashFit {dfCount :: !Integer, dfDash :: !Sp, dfGap :: !Sp}
  deriving stock (Eq, Show)

{- | The dashes of a dash d and a gap g fitted to a length L (root ADR
0525). Open (the first argument False), n is that of a rule spec, the
greater of 1 and (L + g) / (d + g) rounded half up, and the dashes and
gaps are scaled by L / (n × d + (n − 1) × g), so that both ends are
dashes. Closed, n is the greater of 1 and L / (d + g) rounded half up,
and they are scaled by L / (n × (d + g)).
-}
dashFit :: Bool -> Sp -> Sp -> Sp -> DashFit
dashFit closed (Sp len) (Sp d) (Sp g)
  | closed =
      let n = max 1 (roundHalfUp (len % (d + g)))
          total = n * (d + g)
       in DashFit n (scaled d total) (scaled g total)
  | otherwise =
      let n = max 1 (roundHalfUp ((len + g) % (d + g)))
          total = n * d + (n - 1) * g
       in DashFit n (scaled d total) (scaled g total)
  where
    scaled x total = roundHalfEven ((x * len) % max 1 total)

{- | The dots made to fit a length: their number n, the distance s between
their centres, and the phase of the dash array of dots (round dots,
dashes of no length) and of Japanese dots (square dots, dashes of the
weight).
-}
data DotFit = DotFit {dotCount :: !Integer, dotSpacing :: !Sp, dotPhaseRound :: !Sp, dotPhaseSquare :: !Sp}
  deriving stock (Eq, Show)

{- | The dots of a weight w and a gap g fitted to a length L (root ADR
0525). Open, n is that of a rule spec, (L − w) / (w + g) rounded half up
plus 1, at least 1; s = (L − w) / (n − 1), and the first centre is w/2
from the start; one dot is at the middle, s = L. Closed, n is the greater
of 1 and L / (w + g) rounded half up, s = L / n, and the phase is 0.
-}
dotFit :: Bool -> Sp -> Sp -> Sp -> DotFit
dotFit closed (Sp len) (Sp w) (Sp g)
  | closed =
      let n = max 1 (roundHalfUp (len % (w + g)))
       in DotFit n (roundHalfEven (len % n)) 0 0
  | otherwise =
      let n = max 1 (roundHalfUp ((len - w) % (w + g)) + 1)
       in if n == 1
            then DotFit 1 (Sp len) (roundHalfEven (len % 2)) (roundHalfEven ((len + w) % 2))
            else
              let s = roundHalfEven ((len - w) % (n - 1))
               in DotFit n s (s - roundHalfEven (w % 2)) 0

{- | The number of half periods of a wave of weight w along a length L
(root ADR 0525): that of a rule spec, the greater of 1 and L / (2 × w)
rounded half up; closed, made even by adding 1 to an odd one, so that the
wave meets itself where the path is closed.
-}
waveHalves :: Bool -> Sp -> Sp -> Integer
waveHalves closed (Sp len) (Sp w) =
  let m = max 1 (roundHalfUp (len % (2 * w)))
   in if closed && odd m then m + 1 else m

{- | The lines of a style of several lines of weight w and proportions
(line, gap, line, …, from the before side; root ADR 0525): each line's
distance from the path toward the before side to its centre, and its
weight, from the before side. The band of weight w is centred on the
path; its edges are at (c × w) div U from its before edge, as in a rule
spec.
-}
multiLines :: Sp -> [Int] -> [(Rational, Sp)]
multiLines (Sp w) ratios =
  let u = toInteger (sum ratios)
      edges = [(c * w) `div` max 1 u | c <- scanl (+) 0 (map toInteger ratios)]
   in [ (w % 2 - (a + b) % 2, Sp (b - a))
      | (i, a, b) <- zip3 [0 :: Int ..] edges (drop 1 edges),
        even i
      ]

-- | The unit left normal of a segment, times a distance, in rationals (the length by 'segmentLength').
leftNormal :: Rational -> (Point, Point) -> RPoint
leftNormal dist ((Sp ax, Sp ay), (Sp bx, Sp by)) =
  let Sp len = segmentLength (Sp ax, Sp ay) (Sp bx, Sp by)
      l = toRational (max 1 len)
   in (fromInteger (ay - by) * dist / l, fromInteger (bx - ax) * dist / l)

toRP :: Point -> RPoint
toRP (Sp x, Sp y) = (toRational x, toRational y)

plus :: RPoint -> RPoint -> RPoint
plus (a, b) (c, d) = (a + c, b + d)

{- | A polyline shifted by a distance toward its before side (root ADR
0525), closed when the first argument is true: each segment moved along
its normal, and each corner the crossing of the two moved segments
next to it; when that crossing is farther than the limit (5 times the
weight) from the corner, or the segments are parallel, the ends of the
two moved segments are joined instead. The points are rounded to sp.
-}
offsetPolyline :: Bool -> Sp -> Rational -> [Point] -> [Point]
offsetPolyline closed (Sp limit) dist ps =
  let segs = segmentsOf closed ps
      moved = [(plus (toRP a) n, plus (toRP b) n, b) | s@(a, b) <- segs, let n = leftNormal dist s]
      corner (p0, p1, c) (q0, q1, _) = case crossing (p0, p1) (q0, q1) of
        Just x | dist2 x (toRP c) <= toRational (limit * limit) -> [x]
        _ -> if p1 == q0 then [p1] else [p1, q0]
      pts = case (moved, reverse moved) of
        ((f0, _, _) : _, l@(_, l1, _) : _)
          | closed -> concat [corner s t | (s, t) <- zip (l : moved) moved]
          | otherwise -> [f0] <> concat [corner s t | (s, t) <- zip moved (drop 1 moved)] <> [l1]
        _ -> []
   in dedupe [(roundHalfEven x, roundHalfEven y) | (x, y) <- pts]
  where
    dist2 (ax, ay) (bx, by) = (ax - bx) * (ax - bx) + (ay - by) * (ay - by)

-- | Where the lines through two segments cross, or Nothing when they are parallel.
crossing :: (RPoint, RPoint) -> (RPoint, RPoint) -> Maybe RPoint
crossing ((ax, ay), (bx, by)) ((cx, cy), (dx, dy)) =
  let rx = bx - ax
      ry = by - ay
      sx = dx - cx
      sy = dy - cy
      den = rx * sy - ry * sx
   in if den == 0
        then Nothing
        else
          let t = ((cx - ax) * sy - (cy - ay) * sx) / den
           in Just (ax + t * rx, ay + t * ry)

{- | The polyline of a closed subpath of the border of a frame, turned so
that its before side is the outside of the frame (root ADR 0525): for
each segment, the point 1 sp from its middle along its normal on either
side is tested against the shape of the frame (all its subpaths, by the
nonzero rule); the polyline is reversed when more segments find the
outside on their right than on their left.
-}
outsideFirst :: Path -> [Point] -> [Point]
outsideFirst shape ps =
  let polys = flattenPath shape
      outside p = not (coversPoint NonZero polys p)
      vote s@(a, b) =
        let mid = ((fst (toRP a) + fst (toRP b)) / 2, (snd (toRP a) + snd (toRP b)) / 2)
            n = leftNormal 1 s
            leftOut = outside (plus mid n)
            rightOut = outside (plus mid (bimap negate negate n))
         in case (leftOut, rightOut) of
              (True, False) -> 1
              (False, True) -> -1
              _ -> 0 :: Int
      score = sum (map vote (segmentsOf True ps))
   in if score < 0 then reverseClosed ps else ps
  where
    reverseClosed = \case
      p : rest -> p : reverse rest
      [] -> []

{- | The centre line of a wave of weight w along a polyline (root ADR
0525), closed when the first argument is true: m half periods
('waveHalves') with their bounds at equal lengths along the polyline,
each a cubic curve from bound to bound whose control points are moved
from the places at 1/3 and 2/3 of the half period by 4a/3 along the
normal there, a = (w − w div 4) div 2; the first half period toward the
before side. The normal inside a segment is that of the segment; at a
corner, the way of the sum of the unit normals of the two segments.
-}
wavePath :: Bool -> Sp -> [Point] -> Path
wavePath closed w ps =
  let segs = segmentsOf closed ps
      lens = [segmentLength a b | (a, b) <- segs]
      Sp total = sum lens
      m = waveHalves closed (Sp total) w
      t = w `quotSp` 4
      amp = (w - t) `quotSp` 2
      lift = toRational (unSp (4 * amp)) / 3
      starts = scanl (+) 0 [toRational l | Sp l <- lens]
      at = placeAt segs lens starts
      bound j = toRational total * fromInteger j / fromInteger m
      half j =
        let s0 = bound j
            s1 = bound (j + 1)
            h = s1 - s0
            sign = if even j then 1 else -1
            ctrl s = let (p, n) = at s in plus p (scaleBy (sign * lift) n)
         in CurveTo (rnd (ctrl (s0 + h / 3))) (rnd (ctrl (s0 + 2 * h / 3))) (rnd (fst (at s1)))
   in if null segs || m <= 0
        then Path []
        else Path [SubPath (rnd (fst (at 0))) [half j | j <- [0 .. m - 1]] closed]
  where
    quotSp (Sp x) n = Sp (x `div` n)
    rnd (x, y) = (roundHalfEven x, roundHalfEven y)
    scaleBy k (x, y) = (k * x, k * y)

{- | The place at a length along the segments, and the unit normal there:
inside a segment, that of the segment; at a corner, the way of the sum
of the unit normals of the two segments, made a unit through 'isqrt'.
-}
placeAt :: [(Point, Point)] -> [Sp] -> [Rational] -> Rational -> (RPoint, RPoint)
placeAt segs lens starts s =
  let indexed = zip3 segs lens starts
      inside = [(seg, l, s0) | (seg, Sp l, s0) <- indexed, s0 <= s, s <= s0 + toRational l]
   in case inside of
        [] -> case reverse indexed of
          (seg@(_, b), _, _) : _ -> (toRP b, leftNormal 1 seg)
          [] -> ((0, 0), (0, 0))
        (seg@(a, b), l, s0) : rest ->
          let f = if l == 0 then 0 else (s - s0) / toRational l
              (ax, ay) = toRP a
              (bx, by) = toRP b
              p = (ax + f * (bx - ax), ay + f * (by - ay))
           in case rest of
                (seg', _, _) : _ | f == 1 -> (p, cornerNormal seg seg')
                _ -> (p, leftNormal 1 seg)

{- | The unit normal at the corner of two segments: the way of the sum of
their unit normals, (−dy₁, dx₁) × |s₂| + (−dy₂, dx₂) × |s₁| in integers,
divided by the integer square root of its square.
-}
cornerNormal :: (Point, Point) -> (Point, Point) -> RPoint
cornerNormal s1 s2 =
  let normalOf ((Sp ax, Sp ay), (Sp bx, Sp by)) = (ay - by, bx - ax)
      lenOf (a, b) = unSp (segmentLength a b)
      (n1x, n1y) = normalOf s1
      (n2x, n2y) = normalOf s2
      vx = n1x * lenOf s2 + n2x * lenOf s1
      vy = n1y * lenOf s2 + n2y * lenOf s1
      len = isqrt (vx * vx + vy * vy)
   in if len == 0 then leftNormal 1 s2 else (vx % len, vy % len)
