{- | Whether a point is inside a region, by the definition: the oracles the
tests check the product's regions against (root ADR 0495). The product
finds what is inside by other means ('Golem.Geometry.Polygon.stripInside',
'Golem.Geometry.Polygon.reachInIndex'), and these are not part of it.
-}
module Inside (insidePolygons, insideEdges, edgesOfT, insideRect) where

import Golem.Geometry (FillRule (..), Rect (..))
import Golem.Geometry.Polygon (RPoint)
import Golem.Length (Sp (..))

{- | Whether a point is inside polygons by the fill rule, the edges
included: a point on an edge or at a vertex is inside.
-}
insidePolygons :: FillRule -> [[RPoint]] -> RPoint -> Bool
insidePolygons rule polys = insideEdges rule (concat polys) (edgesOfT polys)

-- | 'insidePolygons' on the vertices and the edges of the polygons, found once.
insideEdges :: FillRule -> [RPoint] -> [(RPoint, RPoint)] -> RPoint -> Bool
insideEdges rule vertices es p@(px, py) = elem p vertices || any onEdgeT es || covers (sum (map crossing es))
  where
    covers w = case rule of
      NonZero -> w /= 0
      EvenOdd -> odd w
    onEdgeT ((ax, ay), (bx, by)) =
      (bx - ax) * (py - ay) == (by - ay) * (px - ax) && min ax bx <= px && px <= max ax bx && min ay by <= py && py <= max ay by
    crossing ((ax, ay), (bx, by))
      | ay <= py && py < by && side > 0 = 1 :: Int
      | by <= py && py < ay && side < 0 = -1
      | otherwise = 0
      where
        side = (bx - ax) * (py - ay) - (px - ax) * (by - ay)

-- | The edges of polygons, each closed back to its start; edges of no length are left out.
edgesOfT :: [[RPoint]] -> [(RPoint, RPoint)]
edgesOfT polys = [(a, b) | poly@(_ : rest) <- polys, (a, b) <- zip poly (rest <> take 1 poly), a /= b]

-- | Whether a point is in the rectangle, its edges included.
insideRect :: Rect -> RPoint -> Bool
insideRect (Rect x y w h) (px, py) =
  let x0 = toRational (unSp (min x (x + w)))
      x1 = toRational (unSp (max x (x + w)))
      y0 = toRational (unSp (min y (y + h)))
      y1 = toRational (unSp (max y (y + h)))
   in x0 <= px && px <= x1 && y0 <= py && py <= y1
