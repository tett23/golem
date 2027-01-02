{- | What a painting operator covers (root ADR 0838): the outline of a fill,
of a stroke with its width, or of a clip, and what several of them cover
together. All in exact rationals of sp, as 'Golem.Geometry.Polygon': two
regions overlap when they share a positive area, not when they touch.

A point is moved to the nearest eighth of a sp. The operators of a figure
are scaled by a decimal of ten digits, so an edge on a whole sp comes back
a hair off it; an eighth puts it back, and keeps an overlap of 1 sp.
-}
module Golem.Geometry.Painted
  ( Affine (..),
    transform,
    andThen,
    inverse,
    Box (..),
    Shape,
    filled,
    boxes,
    shapeBox,
    Pen (..),
    Line (..),
    flatCurve,
    stroked,
    Region,
    region,
    overlap,
    regionParts,
    regionReach,
  )
where

import Data.List (sort, sortOn, tails)
import Data.Maybe (fromMaybe)
import Data.Ratio (denominator, numerator, (%))
import Golem.Geometry (FillRule (..), LineCap (..), LineJoin (..))
import Golem.Geometry.Polygon (Bezier, RPoint, chordDistance2, flatPieces, splitCurve)

-- | The matrix [a b c d e f] of a PDF: (x, y) goes to (ax + cy + e, bx + dy + f).
data Affine = Affine !Rational !Rational !Rational !Rational !Rational !Rational
  deriving stock (Eq, Show)

transform :: Affine -> RPoint -> RPoint
transform (Affine a b c d e f) (x, y) = (a * x + c * y + e, b * x + d * y + f)

-- | The inner matrix, then the outer one.
andThen :: Affine -> Affine -> Affine
andThen (Affine a b c d e f) (Affine a' b' c' d' e' f') =
  Affine (a * a' + b * c') (a * b' + b * d') (c * a' + d * c') (c * b' + d * d') (e * a' + f * c' + e') (e * b' + f * d' + f')

-- | Nothing for a matrix that flattens the plane.
inverse :: Affine -> Maybe Affine
inverse (Affine a b c d e f)
  | det == 0 = Nothing
  | otherwise = Just (Affine (d / det) (negate b / det) (negate c / det) (a / det) ((c * f - d * e) / det) ((b * e - a * f) / det))
  where
    det = a * d - b * c

-- | The left, the bottom, the right and the top.
data Box = Box !Rational !Rational !Rational !Rational
  deriving stock (Eq, Show)

hasArea :: Box -> Bool
hasArea (Box x0 y0 x1 y1) = x0 < x1 && y0 < y1

common :: Box -> Box -> Box
common (Box a b c d) (Box a' b' c' d') = Box (max a a') (max b b') (min c c') (min d d')

around :: Box -> Box -> Box
around (Box a b c d) (Box a' b' c' d') = Box (min a a') (min b b') (max c c') (max d d')

within :: Box -> Box -> Bool
within (Box a b c d) (Box a' b' c' d') = a >= a' && b >= b' && c <= c' && d <= d'

boxOf :: [RPoint] -> Maybe Box
boxOf [] = Nothing
boxOf ((x, y) : rest) = Just (foldl' (\b (u, v) -> around b (Box u v u v)) (Box x y x y) rest)

-- ------------------------------------------------------------------ shapes

{- | What one path covers. 'Pieces' are convex and counterclockwise, and
cover what any of them covers; the first box is around them, and the second
holds the first, and is known without working them out.
-}
data Shape
  = Filled !FillRule ![[RPoint]] !(Maybe Box)
  | Pieces [([RPoint], Box)] (Maybe Box) (Maybe Box)
  deriving stock (Eq, Show)

snap :: RPoint -> RPoint
snap (x, y) = (eighth x, eighth y)
  where
    eighth v
      | denominator v == 1 = v
      | otherwise = fromInteger (round (v * 8)) / 8

-- | The inside of closed polygons by a rule.
filled :: FillRule -> [[RPoint]] -> Shape
filled rule polygons = Filled rule snapped (boxOf (concat snapped))
  where
    snapped = [map snap p | p <- polygons, length p > 2]

-- | Rectangles together, each by the places of its corners in order.
boxes :: [[RPoint]] -> Shape
boxes = pieces

pieces :: [[RPoint]] -> Shape
pieces polygons = Pieces kept bounds bounds
  where
    bounds = case map snd kept of [] -> Nothing; b : bs -> Just (foldl' around b bs)
    kept = [(p, b) | raw <- polygons, let q = map snap raw, area q /= 0, let p = if area q < 0 then reverse q else q, Just b <- [boxOf p]]
    area p = sum [x * v - u * y | ((x, y), (u, v)) <- zip p (drop 1 p <> take 1 p)]

shapeBox :: Shape -> Maybe Box
shapeBox = \case
  Filled _ _ b -> b
  Pieces _ b _ -> b

-- | A box that holds the box of the shape, without the pieces of a stroke.
shapeReach :: Shape -> Maybe Box
shapeReach = \case
  Filled _ _ b -> b
  Pieces _ _ b -> b

-- | Whether the shape is all of its box.
isBox :: Shape -> Bool
isBox shape = case shape of
  Filled _ [p] (Just b) -> corners b p
  Pieces [(p, _)] (Just b) _ -> corners b p
  _ -> False
  where
    corners (Box x0 y0 x1 y1) p =
      let q = case p of
            first : rest | not (null rest), last rest == first -> init p
            _ -> p
       in length q == 4 && all (`elem` q) [(x0, y0), (x1, y0), (x1, y1), (x0, y1)] && and [x == u || y == v | ((x, y), (u, v)) <- zip q (drop 1 q <> take 1 q)]

-- ------------------------------------------------------------------ strokes

-- | How a line is stroked, in the units of the user space.
data Pen = Pen
  { penWidth :: !Rational,
    penCap :: !LineCap,
    penJoin :: !LineJoin,
    penMiter :: !Rational,
    penDash :: ![Rational],
    penPhase :: !Rational
  }
  deriving stock (Eq, Show)

-- | The points of a subpath and whether it is closed.
data Line = Line {lineClosed :: !Bool, linePoints :: ![RPoint]}
  deriving stock (Eq, Show)

-- | The ends of the flat pieces of a curve, its start left out.
flatCurve :: Bezier -> [RPoint]
flatCurve b = [end | (_, _, _, end) <- flatPieces b]

{- | The outline of lines stroked with a pen. The lines are in sp, already
through the matrix; the pen is in the user space, whose matrix to sp is
given. A round end is a polygon within 2 sp of the circle, its four
extremes exact.
-}
stroked :: Affine -> Pen -> [Line] -> Shape
stroked matrix pen lines' = case inverse matrix of
  Nothing -> pieces []
  Just back -> reaching (pieces (map (map (transform matrix)) (concatMap (strokeLine disc pen) [l {linePoints = map (transform back) (linePoints l)} | l <- lines'])))
    where
      -- No piece goes farther from the line than a mitre, or twice the half
      -- of the width. The hundredth and the sp are for the rounded roots and
      -- the snapping; roots are too coarse for the corner of a mitre limit
      -- above 1000, so there the pieces tell.
      reaching shape = case shape of
        Pieces ps bounds _ | penMiter pen <= 1000 -> Pieces ps bounds (widened <$> boxOf (concatMap linePoints lines'))
        _ -> shape
      widened (Box x0 y0 x1 y1) =
        let Affine a b c d _ _ = matrix
            far = penWidth pen / 2 * max 2 (penMiter pen) * 101 / 100
            across = far * (abs a + abs c) + 1
            along = far * (abs b + abs d) + 1
         in Box (x0 - across) (y0 - along) (x1 + across) (y1 + along)
      -- the circle around the origin, flattened where it is in sp
      disc =
        let r = penWidth pen / 2
            k = r * 5522847498 / 10000000000
            quarters =
              [ ((r, 0), (r, k), (k, r), (0, r)),
                ((0, r), (-k, r), (-r, k), (-r, 0)),
                ((-r, 0), (-r, -k), (-k, -r), (0, -r)),
                ((0, -r), (k, -r), (r, -k), (r, 0))
              ]
            Affine a b c d _ _ = matrix
            linear = Affine a b c d 0 0
            flat curve@(p0, p1, p2, p3)
              | chordDistance2 p0 p3 p1 <= 4 && chordDistance2 p0 p3 p2 <= 4 = [p3]
              | otherwise = let (l, r') = splitCurve curve in flat l <> flat r'
         in maybe [] (\up -> [transform up p | (p0, p1, p2, p3) <- quarters, p <- flat (transform linear p0, transform linear p1, transform linear p2, transform linear p3)]) (inverse linear)

-- | The convex pieces of one line: its segments, corners and ends; the circle of the round ones is given.
strokeLine :: [RPoint] -> Pen -> Line -> [[RPoint]]
strokeLine disc pen (Line closed raw)
  | h <= 0 = []
  | dashes = concatMap openLine (dashed (penDash pen) (penPhase pen) (if closed then raw <> take 1 raw else raw))
  | closed, points@(first : _ : _) <- distinct raw = closedLine (if last points == first then init points else points)
  | otherwise = openLine (raw, (1, 0))
  where
    h = penWidth pen / 2
    total = sum (penDash pen)
    dashes = total > 0 && all (>= 0) (penDash pen) && sum (zipWith distance raw (drop 1 raw)) < total * 100000
    distinct = \case
      p : q : rest | p == q -> distinct (p : rest)
      p : rest -> p : distinct rest
      [] -> []
    closedLine points
      | length points < 2 = openLine (points, (1, 0))
      | otherwise =
          let segments = zip points (drop 1 points <> take 1 points)
           in map segment segments <> concat (zipWith corner segments (drop 1 segments <> take 1 segments))
    openLine (points, direction) = case distinct points of
      [] -> []
      [p] -> case penCap pen of
        ButtCap -> []
        RoundCap -> [around' p]
        SquareCap -> [segment (move p direction (negate h), move p direction h)]
      ps@(p : q : _) ->
        let segments = zip ps (drop 1 ps)
            (r, s) = last segments
         in map segment segments <> concat (zipWith corner segments (drop 1 segments)) <> cap p (unit q p) <> cap s (unit r s)
    cap p out = case penCap pen of
      ButtCap -> []
      RoundCap -> [around' p]
      SquareCap -> [segment (p, move p out h)]
    around' (x, y) = [(x + u, y + v) | (u, v) <- disc]
    move (x, y) (dx, dy) l = (x + dx * l, y + dy * l)
    segment (p, q) = let (ux, uy) = unit p q; n = (negate uy, ux) in [move p n h, move q n h, move q n (negate h), move p n (negate h)]
    corner (p, q) (_, s) =
      let u@(ux, uy) = unit p q
          v@(vx, vy) = unit q s
          turn = ux * vy - uy * vx
          along = ux * vx + uy * vy
          side = if turn > 0 then -h else h
          a = move q (negate (snd u), fst u) side
          b = move q (negate (snd v), fst v) side
          tip = let (nx, ny) = (negate uy - vy, ux + vx) in move q (nx, ny) (side / (1 + along))
          mitred = 2 <= penMiter pen * penMiter pen * (1 + along)
          shape
            | turn == 0 && along > 0 = []
            -- the pieces of a curve turn too little for the corner to show
            | along > 9999 / 10000 = [[q, a, tip, b]]
            | penJoin pen == RoundJoin = [around' q]
            | penJoin pen == MiterJoin && mitred && along > -1 = [[q, a, tip, b]]
            | otherwise = [[q, a, b]]
       in shape

distance :: RPoint -> RPoint -> Rational
distance (x, y) (u, v)
  | x == u = abs (v - y)
  | y == v = abs (u - x)
  | otherwise = root ((u - x) * (u - x) + (v - y) * (v - y))

-- | The direction from a point to another, of length 1.
unit :: RPoint -> RPoint -> RPoint
unit p@(x, y) q@(u, v) = let l = distance p q in if l == 0 then (1, 0) else ((u - x) / l, (v - y) / l)

-- | A square root within a part in 2^29.
root :: Rational -> Rational
root v
  | v <= 0 = 0
  | otherwise = integerRoot scaled % up
  where
    -- whole numbers, so that no fraction is reduced on the way
    (high, up) = until ((>= 2 ^ (60 :: Int) * denominator v) . fst) (\(n, u) -> (n * 4, u * 2)) (numerator v, 1)
    scaled = high `div` denominator v

integerRoot :: Integer -> Integer
integerRoot n
  | n < 2 = n
  | otherwise = go (until (\x -> x * x >= n) (* 2) 1)
  where
    go x = let y = (x + n `div` x) `div` 2 in if y >= x then x else go y

{- | The dashes of a line and the direction each starts in, for one of no
length. The first and the last dash of a closed line stay apart.
-}
dashed :: [Rational] -> Rational -> [RPoint] -> [([RPoint], RPoint)]
dashed lengths phase = \case
  p : rest | not (null rest) -> start p rest
  _ -> []
  where
    -- an odd array runs twice, so that each length is always on or always off
    cycled = cycle (zip (cycle [True, False]) lengths')
    lengths' = if odd (length lengths) then lengths <> lengths else lengths
    total = sum lengths'
    skip left = \case
      (on, l) : pat
        | left > l || left == l && l > 0 -> skip (left - l) pat
        | otherwise -> (on, l - left) : pat
      [] -> []
    offset = phase - total * fromInteger (floor (phase / total))
    start p rest = go (skip offset cycled) p (unit p (firstOther p rest)) (Just []) rest
    firstOther p rest = case dropWhile (== p) rest of q : _ -> q; [] -> p
    -- the points of the dash so far, the last first
    go pat p dir acc rest = case (pat, rest) of
      ((on, _) : _, []) -> emit on dir (maybe [p] (p :) acc)
      ((on, left) : more, q : after)
        | l <= left -> go ((on, left - l) : more) q (if l == 0 then dir else dir') (Just (p : pts)) after
        | otherwise ->
            let r = (fst p + fst dir' * left, snd p + snd dir' * left)
             in emit on dir' (r : p : pts) <> go more r dir' (Just []) rest
        where
          l = distance p q
          dir' = if l == 0 then dir else unit p q
          pts = fromMaybe [] acc
      ([], _) -> []
    emit on dir pts = [(reverse pts, dir) | on]

-- ------------------------------------------------------------------ regions

-- | What every one of its shapes covers: a path and the clips it is painted in.
newtype Region = Region [Shape]
  deriving stock (Eq, Show)

region :: [Shape] -> Region
region = Region

-- | The box every shape reaches into; nothing when it has no area.
commonBox :: [Shape] -> Maybe Box
commonBox = meeting shapeBox

-- | The box that the boxes of the shapes have in common, when it has an area.
meeting :: (Shape -> Maybe Box) -> [Shape] -> Maybe Box
meeting boxAround shapes = do
  bs <- mapM boxAround shapes
  b <- case bs of
    [] -> Nothing
    first : rest -> Just (foldl' common first rest)
  if hasArea b then Just b else Nothing

-- | Without the rectangles that hold all of what the others cover.
essential :: [Shape] -> [Shape]
essential = go []
  where
    go kept [] = reverse kept
    go kept (s : rest)
      | isBox s, Just b <- shapeBox s, others@(_ : _) <- kept <> rest, Just o <- commonBox others, o `within` b = go kept rest
      | otherwise = go (s : kept) rest

{- | Whether two regions share a positive area. They do when a convex piece
of each does, and the pieces whose boxes are apart share none, so a stroke
is looked at one piece at a time and not as the outline of all of them.
-}
overlap :: Region -> Region -> Bool
overlap (Region a) (Region b) = case regionReach (Region shapes) >> commonBox shapes of
  Nothing -> False
  Just box -> any anywhere (pieceByPiece box shapes)
  where
    shapes = a <> b
    anywhere = covered . essential
    covered only = all isBox only || any (inSlab only) (slabs only)
    inSlab only slab@(low, high, edges) =
      let middle = (low + high) / 2
       in not (null (spans only middle (inOrder middle edges))) || any (\(l, u, es) -> not (null (spans only ((l + u) / 2) es))) (uncrossed slab)

-- | The shapes with one convex piece of each at a time, those left out whose boxes have no area in common in the box.
pieceByPiece :: Box -> [Shape] -> [[Shape]]
pieceByPiece box = \case
  [] -> [[]]
  Pieces ps _ _ : rest -> [Pieces [(p, b)] (Just b) (Just b) : others | (p, b) <- ps, let here = common b box, hasArea here, others <- pieceByPiece here rest]
  shape : rest -> (shape :) <$> pieceByPiece box rest

{- | Boxes around convex pieces that make up the region: their union
reaches as far as the region in each of the four directions, and each is
as near to a vertical or horizontal line as its piece.
-}
regionParts :: Region -> [Box]
regionParts (Region shapes) = case (commonBox shapes, essential shapes) of
  (Nothing, _) -> []
  (Just b, only) | all isBox only -> [b]
  (_, [Pieces ps _ _]) -> map snd ps
  (_, only) ->
    [ Box (min (xAt e low) (xAt e high)) low (max (xAt f low) (xAt f high)) high
    | slab <- slabs only,
      (low, high, edges) <- uncrossed slab,
      (e, f) <- spans only ((low + high) / 2) edges
    ]

{- | A box that holds the region, known without working out the outline of a
stroke; nothing only when the region has no area.
-}
regionReach :: Region -> Maybe Box
regionReach (Region shapes) = meeting shapeReach shapes

-- | An edge of the shape of a number, from its low end to its high end: 1 when the polygon goes up along it, −1 down.
data Edge = Edge !Int !Int !RPoint !RPoint

xAt :: Edge -> Rational -> Rational
xAt (Edge _ _ (x0, y0) (x1, y1)) y
  | x0 == x1 = x0
  | otherwise = x0 + (x1 - x0) * (y - y0) / (y1 - y0)

inOrder :: Rational -> [Edge] -> [Edge]
inOrder y = sortOn (`xAt` y)

{- | Between each two heights where an edge starts or ends, the edges that
cross there. An edge right of the common box covers nothing in it, one
left of it only counts.
-}
slabs :: [Shape] -> [(Rational, Rational, [Edge])]
slabs shapes = case commonBox shapes of
  Nothing -> []
  Just box@(Box x0 y0 x1 y1) -> go [] (sortOn (\(Edge _ _ low _) -> snd low) edges) heights
    where
      edges = [e | (i, shape) <- zip [0 ..] shapes, polygon <- polygonsNear box shape, (p, q) <- zip polygon (drop 1 polygon <> take 1 polygon), Just e <- [edge i p q]]
      edge i p@(px, py) q@(qx, qy)
        | py == qy || max py qy <= y0 || min py qy >= y1 || min px qx > x1 = Nothing
        | otherwise =
            let (sign, (lx, ly), (hx, hy)) = if py < qy then (1, p, q) else (-1, q, p)
             in Just (if max px qx <= x0 then Edge i sign (x0, ly) (x0, hy) else Edge i sign (lx, ly) (hx, hy))
      heights = distinct (sort (y0 : y1 : [y | Edge _ _ (_, a) (_, b) <- edges, y <- [a, b], y > y0, y < y1]))
      distinct = \case
        a : b : rest | a == b -> distinct (b : rest)
        a : rest -> a : distinct rest
        [] -> []
      go active waiting = \case
        low : rest@(high : _) ->
          let (new, later) = span (\(Edge _ _ (_, y) _) -> y <= low) waiting
              here = filter (\(Edge _ _ _ (_, y)) -> y > low) (active <> new)
           in (low, high, here) : go here later rest
        _ -> []

polygonsNear :: Box -> Shape -> [[RPoint]]
polygonsNear box = \case
  Filled _ ps _ -> ps
  Pieces ps _ _ -> [p | (p, b) <- ps, hasArea (common b box)]

-- | A slab cut at the heights where two of its edges cross, the edges of each part from the left.
uncrossed :: (Rational, Rational, [Edge]) -> [(Rational, Rational, [Edge])]
uncrossed (low, high, edges)
  | ordered low && ordered high = [(low, high, sorted)]
  | otherwise = [(a, b, inOrder ((a + b) / 2) edges) | (a, b) <- zip cuts (drop 1 cuts), a < b]
  where
    sorted = inOrder ((low + high) / 2) edges
    ordered y = let xs = map (`xAt` y) sorted in and (zipWith (<=) xs (drop 1 xs))
    -- an edge meets many others, so its ends are worked out once
    ends = [(xAt e low, xAt e high) | e <- edges]
    cuts = low : sort [crossing e f | e : rest <- tails ends, f <- rest, crossed e f] <> [high]
    crossed (a, b) (a', b') = case compare a a' of
      LT -> b > b'
      GT -> b < b'
      EQ -> False
    crossing (a, b) (a', b') = low + (high - low) * (a - a') / (a - a' - (b - b'))

-- | The edges on the left and on the right of what every shape covers at a height, from the edges in order there.
spans :: [Shape] -> Rational -> [Edge] -> [(Edge, Edge)]
spans shapes y = go (map (const 0) shapes)
  where
    go :: [Int] -> [Edge] -> [(Edge, Edge)]
    go counts = \case
      e@(Edge i sign _ _) : rest@(f : _) ->
        let counts' = [if j == i then n + sign else n | (j, n) <- zip [0 ..] counts]
         in [(e, f) | and (zipWith inside shapes counts'), xAt e y < xAt f y] <> go counts' rest
      _ -> []
    inside shape n = case shape of
      Filled EvenOdd _ _ -> odd n
      _ -> n /= 0
