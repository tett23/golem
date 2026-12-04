-- | The strip calculation before root ADR 0535, kept as a differential oracle.
module PreviousStrip (previousStripInside) where

import Data.List (sort, sortOn)
import Golem.Geometry (FillRule (..))
import Golem.Geometry.Polygon (RPoint)
import Inside (edgesOfT)

covered :: FillRule -> Int -> Bool
covered NonZero w = w /= 0
covered EvenOdd w = odd w

previousStripInside :: FillRule -> [[RPoint]] -> Rational -> Rational -> [(Rational, Rational)]
previousStripInside rule polys y0 y1
  | y0 >= y1 = []
  | otherwise =
      let es = sortOn lowY [e | e@((_, ay), (_, by)) <- edgesOfT polys, ay /= by, max ay by > y0, min ay by < y1]
          inStrip y = y0 < y && y < y1
          cuts = dedupe (sort ([y0, y1] <> [y | ((_, ay), (_, by)) <- es, y <- [ay, by], inStrip y]))
       in complementOf (sweep es [] (zip cuts (drop 1 cuts)))
  where
    lowY ((_, ay), (_, by)) = min ay by
    highY ((_, ay), (_, by)) = max ay by
    -- the parts in order, with the edges that cross each: those that start
    -- at or below it and end above its bottom (no vertex is inside a part)
    sweep _ _ [] = []
    sweep pending active ((ya, yb) : parts) =
      let (starting, later) = span ((<= ya) . lowY) pending
          active' = [e | e <- active <> starting, highY e > ya]
          -- the edges of a part cross where they change their order: the
          -- part is cut there too
          inner = dedupe (sort [y | (e, f) <- pairs active', Just y <- [crossingY e f], ya < y, y < yb])
          pieces = let ys = ya : inner <> [yb] in zip ys (drop 1 ys)
       in concatMap (outsideIn rule active') pieces <> sweep later active' parts
    pairs xs = [(a, b) | (i, a) <- zip [0 :: Int ..] xs, b <- drop (i + 1) xs]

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
