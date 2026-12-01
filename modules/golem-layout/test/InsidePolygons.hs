{- | Whether a point is inside polygons, by the definition: the oracle the
tests check the product's outlines and boxes against (root ADR 0495). The
product finds what is inside by other means, and this is not part of it;
golem-geometry's tests hold the same oracle.
-}
module InsidePolygons (insidePolygons) where

import Golem.Geometry (FillRule (..))
import Golem.Geometry.Polygon (RPoint)

{- | Whether a point is inside polygons by the fill rule, the edges
included: a point on an edge or at a vertex is inside.
-}
insidePolygons :: FillRule -> [[RPoint]] -> RPoint -> Bool
insidePolygons rule polys p@(px, py) = elem p (concat polys) || any onEdge es || covers (sum (map crossing es))
  where
    es = [(a, b) | poly@(_ : rest) <- polys, (a, b) <- zip poly (rest <> take 1 poly), a /= b]
    covers w = case rule of
      NonZero -> w /= 0
      EvenOdd -> odd w
    onEdge ((ax, ay), (bx, by)) =
      (bx - ax) * (py - ay) == (by - ay) * (px - ax) && min ax bx <= px && px <= max ax bx && min ay by <= py && py <= max ay by
    -- upward edges to the right of the point count +1, downward ones -1
    crossing ((ax, ay), (bx, by))
      | ay <= py && py < by && side > 0 = 1 :: Int
      | by <= py && py < ay && side < 0 = -1
      | otherwise = 0
      where
        side = (bx - ax) * (py - ay) - (px - ax) * (by - ay)
