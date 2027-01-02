{- | The boxes of paragraph styles (docs/adr/0271): which paragraphs go
into one box, the grid lines a box takes around its lines, its rectangle
in a column, its corners, and its background and border as marks.

Every length is an 'Sp'; the points of a path with round corners are
found as rationals and rounded to sp once, when they become the points
of the paths of golem-geometry (root ADR 0437).
-}
module Golem.Typeset.Box
  ( groupBoxes,
    boxLinesAround,
    boxLineRange,
    boxAreaAt,
    headingBoxAcross,
    headingBoxInArea,
    Corners (..),
    cornerRadius,
    boxCorners,
    Point,
    clothoidA,
    clothoidC,
    clothoidY,
    boxOutline,
    boxBorderRuns,
    boxBands,
    BoxPaint (..),
    boxMarks,
  )
where

import Control.DeepSeq (NFData)
import Data.Maybe (isJust)
import GHC.Generics (Generic)
import Golem.Geometry (Path (..), Segment (..), SubPath (..), segmentEnd)
import Golem.Geometry qualified as G
import Golem.LayoutSpec (Rect (..))
import Golem.Length (Sp (..))
import Golem.Pdf qualified as P
import Golem.Project.Style.Types (BoxSide (..), RuleStyle (..))
import Golem.Syntax.SameKey (SameKey)
import Golem.Typeset.RuleShape (RuleShape, ruleMarks, ruleShapes)

{- | Items into runs of boxes (docs/adr/0271, B4): an item with the key of
a box starts a box; the items between that may go into a box (spaces and
keep-with-next) and the next item of the same key join it. The items
between that no box of the same key follows stay out.
-}
groupBoxes :: (Eq k) => (a -> Maybe k) -> (a -> Bool) -> [a] -> [Either a (k, [a])]
groupBoxes keyOf passable = go
  where
    go [] = []
    go (x : xs) = case keyOf x of
      Nothing -> Left x : go xs
      Just k -> let (body, rest) = collect k [x] xs in Right (k, body) : go rest
    collect k acc xs =
      let (mid, rest) = span (\y -> passable y && null (keyOf y)) xs
       in case rest of
            y : more | keyOf y == Just k -> collect k (acc <> mid <> [y]) more
            _ -> (acc, xs)

{- | The grid lines a box takes before its first line and after its last,
for a line pitch p, a face of the grid h and a padding d (docs/adr/0271):
the fewest k of 0 or more with (p − h)/2 + k × p ≥ d, in one division.
-}
boxLinesAround :: Sp -> Sp -> Sp -> Int
boxLinesAround (Sp p) (Sp h) (Sp d) =
  let num = 2 * d - (p - h)
      den = 2 * p
   in if num <= 0 then 0 else fromInteger ((num + den - 1) `div` den)

{- | The indent and the end indent of the lines of a box of an indent and
an end indent (from the start and the end of the line of the column) and
a padding: the lines are the padding inside the box (docs/adr/0271).
-}
boxLineRange :: Sp -> Sp -> Sp -> (Sp, Sp)
boxLineRange start end d = (start + d, end + d)

-- | A box specified by physical start and extent, without grid conversion.
boxAreaAt :: Bool -> Rect -> Sp -> Sp -> Sp -> Sp -> Rect
boxAreaAt vertical ta areaTop across start end =
  let measure = if vertical then rectH ta else rectW ta
   in if vertical
        then Rect (rectX ta + rectW ta - areaTop - across) (rectY ta + rectH ta - measure + end) across (measure - start - end)
        else Rect (rectX ta + start) (rectY ta + rectH ta - areaTop - across) (measure - start - end) across

{- | The box of a heading across its lines (root ADR 0720, I2): of a
heading whose lines are m, the first at the offset o from the start of the
face of its first grid line, a pitch q apart, the last of the size h, and
of a padding d: where the box starts and how far across the lines it goes.
The face of the heading is from t = o to b = o + (m − 1) × q + h, and the
box from t − d to b + d.
-}
headingBoxAcross :: Sp -> Sp -> Int -> Sp -> Sp -> (Sp, Sp)
headingBoxAcross offset pitch m size d =
  let t = offset
      b = offset + fromIntegral (max 1 m - 1) * pitch + size
   in (t - d, b - t + 2 * d)

{- | Whether the box of a heading is in the area of the grid lines the
heading takes, its ends on those of the area included (root ADR 0720, I5):
each as where it starts across the lines and how far it goes.
-}
headingBoxInArea :: (Sp, Sp) -> (Sp, Sp) -> Bool
headingBoxInArea (areaStart, areaAcross) (boxStart, boxAcross) =
  boxStart >= areaStart && boxStart + boxAcross <= areaStart + areaAcross

-- | The radius of each corner of a part of a box, by the sides that meet there (docs/adr/0271).
data Corners = Corners
  { beforeStart :: !Rational,
    beforeEnd :: !Rational,
    afterStart :: !Rational,
    afterEnd :: !Rational
  }
  deriving stock (Eq, Show)

-- | min(r, w/2, h/2) of a radius r and a rectangle (docs/adr/0271).
cornerRadius :: Sp -> Rect -> Rational
cornerRadius r rect = minimum [toRational (unSp r), toRational (unSp (rectW rect)) / 2, toRational (unSp (rectH rect)) / 2]

{- | The corners of a part of a box (docs/adr/0271, B8): a corner is round,
of the radius given, unless a side at it is where the box is broken (the
before side of a part after the first, the after side of a part before
the last), or the box has a border and a side at it is not drawn.
-}
boxCorners :: Bool -> [BoxSide] -> Bool -> Bool -> Rational -> Corners
boxCorners border sides isFirst isLast r =
  let at bs se =
        let open = if bs == SideBefore then isFirst else isLast
            drawn = not border || (bs `elem` sides && se `elem` sides)
         in if open && drawn then r else 0
   in Corners (at SideBefore SideStart) (at SideBefore SideEnd) (at SideAfter SideStart) (at SideAfter SideEnd)

-- | A point of a path, in rationals, before it is rounded to sp.
type Point = (Rational, Rational)

{- | Constants for a symmetric pair of clothoid curves approximating a 90-degree
rounded corner (root ADR 0724): a half-corner from 0 to 45 degrees has
endpoint (1 - clothoidY, clothoidY) and control points at clothoidA and
clothoidC along the incoming tangent, keeping curvature 0 at the line
and matching maximum curvature at the midpoint.
-}
clothoidA, clothoidC, clothoidY :: Rational
clothoidA = 2279759409 / 10000000000
clothoidC = 5792022212 / 10000000000
clothoidY = 2103988894 / 10000000000

-- | The radius of the lower left, the lower right, the upper right and the upper left corner of a rectangle.
data Physical = Physical !Rational !Rational !Rational !Rational

{- | The corners of a part on the page: in horizontal text before is the
top and start the left; in vertical text before is the right and start
the top.
-}
physical :: Bool -> Corners -> Physical
physical vertical (Corners bs be as ae)
  | vertical = Physical ae be bs as
  | otherwise = Physical as ae be bs

{- | The four sides of a rectangle on the page from the lower left corner
counterclockwise, each from where it starts to where it ends, with the
clothoid corner at its end (two cubic curves); the corner of a radius 0
is none. Each point is rounded to sp once.
-}
sidesAround :: Rect -> Physical -> [(G.Point, G.Point, [Segment])]
sidesAround (Rect x0 y0 w0 h0) (Physical bl br tr tl) =
  let x = toRational (unSp x0)
      y = toRational (unSp y0)
      w = toRational (unSp w0)
      h = toRational (unSp h0)
      corner r (cx, cy) (ux, uy) (vx, vy)
        | r <= 0 = []
        | otherwise =
            let sx = cx - r * ux
                sy = cy - r * uy
                ex = cx + r * vx
                ey = cy + r * vy
                p1 = (sx + clothoidA * r * ux, sy + clothoidA * r * uy)
                p2 = (sx + clothoidC * r * ux, sy + clothoidC * r * uy)
                mid = (cx - clothoidY * r * ux + clothoidY * r * vx, cy - clothoidY * r * uy + clothoidY * r * vy)
                q1 = (ex - clothoidC * r * vx, ey - clothoidC * r * vy)
                q2 = (ex - clothoidA * r * vx, ey - clothoidA * r * vy)
             in [CurveTo (spPoint p1) (spPoint p2) (spPoint mid), CurveTo (spPoint q1) (spPoint q2) (spPoint (ex, ey))]
      side (a, b, q) = (spPoint a, spPoint b, q)
   in map
        side
        [ ((x + bl, y), (x + w - br, y), corner br (x + w, y) (1, 0) (0, 1)),
          ((x + w, y + br), (x + w, y + h - tr), corner tr (x + w, y + h) (0, 1) (-1, 0)),
          ((x + w - tr, y + h), (x + tl, y + h), corner tl (x, y + h) (-1, 0) (0, -1)),
          ((x, y + h - tl), (x, y + bl), corner bl (x, y) (0, -1) (1, 0))
        ]

{- | The closed path of the background of a part (docs/adr/0271, B9): the
sides of the rectangle in lines, the round corners in quarters, from the
lower left corner counterclockwise; its last line goes back to its start.
-}
boxOutline :: Bool -> Rect -> Corners -> SubPath
boxOutline vertical rect cs = case sidesAround rect (physical vertical cs) of
  sides@((start, _, _) : _) -> SubPath start (concat [LineTo end : quarter | (_, end, quarter) <- sides]) True
  [] -> SubPath (0, 0) [] True

-- | The sides of the page of the logical sides, in the order of 'sidesAround': bottom, right, top, left.
pageSides :: Bool -> [BoxSide]
pageSides vertical
  | vertical = [SideEnd, SideBefore, SideStart, SideAfter]
  | otherwise = [SideAfter, SideEnd, SideBefore, SideStart]

{- | The paths of the border of a part with round corners (docs/adr/0271):
the sides drawn joined by their quarters, one path for each run of sides
that follow one another; one closed path when all four are drawn.
-}
boxBorderRuns :: Bool -> Rect -> Corners -> [BoxSide] -> [SubPath]
boxBorderRuns vertical rect cs sides =
  let around = zip (map (`elem` sides) (pageSides vertical)) (sidesAround rect (physical vertical cs))
   in if all fst around
        then [SubPath start (concat [LineTo end : quarter | (_, (_, end, quarter)) <- around]) True | (_, (start, _, _)) : _ <- [around]]
        else
          let -- from the side after one not drawn, so that no run goes round the end of the list
              k = length (takeWhile fst around) + 1
              turned = drop k around <> take k around
              runs [] = []
              runs xs = let (run, rest) = span fst (dropWhile (not . fst) xs) in [map snd run | not (null run)] <> runs rest
              path run =
                let (start, _, _) = head' run
                    segs = concat [LineTo end : (if i < length run then quarter else []) | (i, (_, end, quarter)) <- zip [1 :: Int ..] run]
                 in SubPath start segs False
           in map path (runs turned)
  where
    head' = \case
      x : _ -> x
      [] -> ((0, 0), (0, 0), [])

{- | The bands of a border of a weight on the sides drawn of a part
without round corners (docs/adr/0271): each centred on its side, as long
as the side and the weight; drawn in the line style by 'ruleShapes'. On
the page: the top, the bottom, the left and the right, the order of the
border of code blocks (golem-driver ADR 0023).
-}
boxBands :: Bool -> Rect -> Sp -> RuleStyle -> [BoxSide] -> [RuleShape]
boxBands vertical (Rect x y w h) t style sides =
  let half = Sp (unSp t `div` 2)
      top = (False, Rect (x - half) (y + h - half) (w + t) t)
      bottom = (False, Rect (x - half) (y - half) (w + t) t)
      left = (True, Rect (x - half) (y - half) t (h + t))
      right = (True, Rect (x + w - half) (y - half) t (h + t))
      bands
        | vertical = [(SideStart, top), (SideEnd, bottom), (SideAfter, left), (SideBefore, right)]
        | otherwise = [(SideBefore, top), (SideAfter, bottom), (SideStart, left), (SideEnd, right)]
   in concat [ruleShapes along band style | (side, (along, band)) <- bands, side `elem` sides]

{- | What a box paints (docs/adr/0271): its background, its border (the
swatch, the width and the line style, its lengths found) and the sides
of the border, and the radius of its corners.
-}
data BoxPaint = BoxPaint
  { bpBackground :: !(Maybe P.Swatch),
    bpBorder :: !(Maybe (P.Swatch, Sp, RuleStyle)),
    bpSides :: ![BoxSide],
    bpRadius :: !Sp
  }
  deriving stock (Eq, Show, Generic)
  deriving anyclass (NFData, SameKey)

{- | The marks of a part of a box in its rectangle, with their swatches:
those of the background and those of the border (docs/adr/0271). A part with no round
corner fills the rectangle and draws the bands; one with a round corner
fills its outline, its lines as curves, and strokes the paths of its border, the dashes and
the dots by a dash array of the lengths of the line style, the dots of
round ends.
-}
boxMarks :: Bool -> Rect -> BoxPaint -> Bool -> Bool -> ([(P.Swatch, P.Mark)], [(P.Swatch, P.Mark)])
boxMarks vertical rect bp isFirst isLast =
  let cs = boxCorners (isJustBorder bp) (bpSides bp) isFirst isLast (cornerRadius (bpRadius bp) rect)
      square = all (== 0) [beforeStart cs, beforeEnd cs, afterStart cs, afterEnd cs]
      background = case bpBackground bp of
        Just sw
          | square -> [(sw, P.Saved [P.SetColor sw, P.Rule rect])]
          | otherwise -> let SubPath start segs _ = boxOutline vertical rect cs in [(sw, P.Saved [P.SetColor sw, P.FilledPath P.NonZero (Path [SubPath start (asCurves start (dropClosing start segs)) True])])]
        Nothing -> []
      border = case bpBorder bp of
        Just (sw, t, style)
          | square -> [(sw, m) | m <- ruleMarks (Just sw) (boxBands vertical rect t style (bpSides bp))]
          | otherwise ->
              let stroke = case style of
                    RuleDashed d g -> P.LineStroke (G.solidStroke t) [d, g] 0
                    RuleDotted g -> P.LineStroke (G.Stroke t G.RoundCap G.MiterJoin) [0, t + g] 0
                    _ -> P.LineStroke (G.solidStroke t) [] 0
               in [(sw, P.Saved (P.SetColor sw : [P.StrokedPath stroke (Path [SubPath start (if closed then dropClosing start segs else segs) closed]) | SubPath start segs closed <- boxBorderRuns vertical rect cs (bpSides bp)]))]
        Nothing -> []
   in (background, border)
  where
    isJustBorder = isJust . bpBorder
    -- the last line back to the start of a closed path is the h that closes it
    dropClosing start segs = case reverse segs of
      LineTo end : rest | end == start -> reverse rest
      _ -> segs

{- | The segments of a filled path as cubic curves, a line as one whose
control points are its ends (as the wrap mark draws its edges,
golem-layout ADR 0042): the operators the rasterizer of the visual
regression test reads (docs/adr/0093).
-}
asCurves :: G.Point -> [Segment] -> [Segment]
asCurves = go
  where
    go _ [] = []
    go q (seg : rest) = case seg of
      LineTo e -> CurveTo q e e : go e rest
      c -> c : go (segmentEnd c) rest

-- | A point rounded to sp.
spPoint :: Point -> G.Point
spPoint (x, y) = (Sp (round x), Sp (round y))
