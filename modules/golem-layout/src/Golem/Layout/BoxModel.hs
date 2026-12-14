{- | The box model of the layout (root ADR 0437): the areas text is set in
and the areas text keeps out of are boxes, each of a shape, a closed
path. A box that text is set in has, besides, its writing (horizontal or
vertical) and the edge of the bounding rectangle of its shape that its
lines start from. The type area, the columns, the areas of sidenotes and
the text frames are boxes text is set in; an exclusion of wrapping is a
box text keeps out of. The areas of today are boxes of a rectangle, and
the layout keeps them as rectangles ('Rect') where it needs speed; an
exclusion keeps its side, width and count of lines for now.

These boxes are not the boxes of paragraph styles (Golem.Typeset.Box,
docs/adr/0271) nor the line boxes of docs/adr/0397.

Text is set in a box of any closed shape line by line: the bands of the
lines, each as high as the size of the type, the first touching the edge
the lines start from and each next one a line pitch further; in each
band, the intervals of the line that are inside the shape over the whole
band ('stripInside', on the shape made a polygon); of those at least
eight times the size of the type wide, the first in the writing. A band
with no such interval is skipped. Each line is broken to the width of
its interval by the unchanged line breaking.
-}
module Golem.Layout.BoxModel
  ( LayoutBox (..),
    BoxRole (..),
    Writing (..),
    LineStart (..),
    textBox,
    LineSlot (..),
    lineSlots,
    BoxOverflow (..),
    BoxParagraph (..),
    alignedOffsets,
    flowInBox,
    flowInBoxAsFar,
  )
where

import Golem.Geometry (FillRule (..), Path (..), Rect (..))
import Golem.Geometry.Polygon (RPoint, flattenPath, stripInside)
import Golem.Layout.KnuthPlass (Breaks (..), Item, Line (..), Params, breakParagraph, flattenLine, itemsAfterBreak, lineOverfull)
import Golem.Length (Sp (..))

-- | A box: its shape, the rule of the inside of its shape, and what it does with text.
data LayoutBox = LayoutBox {boxShape :: !Path, boxFillRule :: !FillRule, boxRole :: !BoxRole}
  deriving stock (Eq, Show)

-- | A box sets text in its shape, in a writing from an edge, or keeps text out.
data BoxRole = SetsText !Writing !LineStart | KeepsTextOut
  deriving stock (Eq, Show)

-- | Horizontal writing: lines from left to right; vertical writing: lines from top to bottom.
data Writing = Horizontal | Vertical
  deriving stock (Eq, Show)

{- | The edge of the bounding rectangle the lines start from: the usual one
(the top in horizontal writing, the right in vertical writing) or the
opposite one (the bottom, the left).
-}
data LineStart = UsualStart | OppositeStart
  deriving stock (Eq, Show)

-- | A box that sets text in a shape, from the usual edge, inside by the nonzero rule.
textBox :: Writing -> Path -> LayoutBox
textBox w p = LayoutBox p NonZero (SetsText w UsualStart)

{- | Where a line of a box goes: the number of its band from 0, and the
rectangle on the page of its interval in its band, as long as the line
and as high (in vertical writing, as wide) as the size of the type.
-}
data LineSlot = LineSlot {slotBand :: !Int, slotRect :: !Rect}
  deriving stock (Eq, Show)

{- | The lines of a box, in order, for a size of type and a line pitch; none
for a box that keeps text out, or of no line pitch. The bands go from the
edge the lines start from, rounded into the shape to sp; the ends of an
interval are rounded into it to sp.
-}
lineSlots :: LayoutBox -> Sp -> Sp -> [LineSlot]
lineSlots box size pitch = case boxRole box of
  KeepsTextOut -> []
  SetsText writing start
    | pitch <= 0 || size <= 0 -> []
    | otherwise ->
        let polys = flattenPath (boxShape box)
            pts = concat polys
         in case pts of
              [] -> []
              _ ->
                let frame = frameOf writing start pts
                    canon = map (map (toFrame frame)) polys
                    extent = fExtent frame
                    bands = takeWhile (\k -> toRational (unSp (pitch * Sp (toInteger k) + size)) <= extent) [0 :: Int ..]
                 in [ LineSlot k (slotOnPage frame w0 size u0 u1)
                    | k <- bands,
                      let w0 = unSp pitch * toInteger k,
                      (u0, u1) <- take 1 (usable (stripInside (boxFillRule box) canon (toRational w0) (toRational (w0 + unSp size))))
                    ]
  where
    -- the intervals, rounded into themselves, at least eight times the size wide
    usable ivs = [(a, b) | (a', b') <- ivs, let a = ceiling a', let b = floor b', b - a >= 8 * unSp size]

{- | The frame of the lines of a box: u along the lines, w across them from
the edge they start from, and where on the page that edge and u = 0 are.
-}
data Frame = Frame
  { fWriting :: !Writing,
    fStart :: !LineStart,
    -- | the edge the lines start from, rounded into the shape
    fEdge :: !Integer,
    -- | the distance across the lines from that edge to the opposite one
    fExtent :: !Rational
  }

frameOf :: Writing -> LineStart -> [RPoint] -> Frame
frameOf writing start pts =
  let xs = map fst pts
      ys = map snd pts
      (lo, hi) = case writing of
        Horizontal -> (minimum ys, maximum ys)
        Vertical -> (minimum xs, maximum xs)
      edge = case start of
        UsualStart -> floor hi
        OppositeStart -> ceiling lo
      extent = case start of
        UsualStart -> toRational edge - lo
        OppositeStart -> hi - toRational edge
   in Frame writing start edge extent

-- | A point of the page in the frame: u along the lines, w across them from the edge.
toFrame :: Frame -> RPoint -> RPoint
toFrame f (x, y) =
  let e = toRational (fEdge f)
      w = case (fWriting f, fStart f) of
        (Horizontal, UsualStart) -> e - y
        (Horizontal, OppositeStart) -> y - e
        (Vertical, UsualStart) -> e - x
        (Vertical, OppositeStart) -> x - e
      u = case fWriting f of
        Horizontal -> x
        Vertical -> negate y
   in (u, w)

-- | The rectangle on the page of an interval of u in the band from w0 as wide as the size.
slotOnPage :: Frame -> Integer -> Sp -> Integer -> Integer -> Rect
slotOnPage f w0 (Sp size) u0 u1 =
  let e = fEdge f
      len = Sp (u1 - u0)
      across = case fStart f of
        UsualStart -> e - w0 - size
        OppositeStart -> e + w0
   in case fWriting f of
        Horizontal -> Rect (Sp u0) (Sp across) len (Sp size)
        Vertical -> Rect (Sp across) (Sp (negate u1)) (Sp size) len

{- | The content does not fit in the box: more lines than the box has, a
line longer than its interval, or content in a box of no line
('BoxOverflow'); or the inset of a paragraph leaves one of its least
lines, on a line of the box, no longer than 0 ('BoxNoRoom', root ADR
0510).
-}
data BoxOverflow = BoxOverflow | BoxNoRoom
  deriving stock (Eq, Show)

{- | A paragraph to set in a box: its items, how much each of its lines is
shortened at its start, from 0, how many lines it takes at least, the
lines it lacks empty, and how many of its first lines start at the
innermost start of theirs ('alignedOffsets') before that inset (root
ADR 0510, root ADR 0512: those beside a drop cap).
-}
data BoxParagraph = BoxParagraph
  { bpItems :: ![Item],
    bpInset :: Int -> Sp,
    bpLeast :: !Int,
    bpAligned :: !Int
  }

{- | How much each of the first n of the lines on slots starts after the
start of its slot to start where the innermost of them starts (the last
in the writing); 0 for the lines after them (root ADR 0512).
-}
alignedOffsets :: LayoutBox -> Int -> [LineSlot] -> [Sp]
alignedOffsets box n slots =
  case map (startOf . slotRect) (take n slots) of
    [] -> repeat 0
    starts@(s : rest) -> map (foldr max s rest -) starts <> repeat 0
  where
    startOf r = case boxRole box of
      SetsText Vertical _ -> negate (rectY r + rectH r)
      _ -> rectX r

{- | Sets paragraphs in a box: each paragraph broken by the line breaking
to the widths of the lines of the box left, line by line, each width
less the offset of its aligned lines ('alignedOffsets') and the inset of
its line, and padded with empty lines up to its least number. No
paragraph, or only empty ones, fit in any box.
-}
flowInBox :: Params -> LayoutBox -> Sp -> Sp -> [BoxParagraph] -> Either BoxOverflow [[(LineSlot, Line)]]
flowInBox params box size pitch = go (lineSlots box size pitch)
  where
    go _ [] = Right []
    go slots (BoxParagraph [] _ _ _ : rest) = ([] :) <$> go slots rest
    go slots (BoxParagraph items inset least aligned : rest) = case slots of
      [] -> Left BoxOverflow
      lastSlot : _ ->
        let widths = map (rectLength . slotRect) slots
            slotWidth i = case drop i widths of
              w : _ -> w
              [] -> rectLength (slotRect (last' lastSlot slots))
            offsets = alignedOffsets box aligned slots
            width i = slotWidth i - (offsets !! i) - inset i
            broken = map flattenLine (brLines (breakParagraph params width items))
            padding = case broken of
              template : _ -> [template {lineItems = [], lineRatio = 0, lineTarget = width k, lineExpansion = 0, lineProtrusion = (0, 0), lineOverflow = 0, lineEdge = (0, 0)} | k <- [length broken .. least - 1]]
              [] -> []
            ls = broken <> padding
            n = length ls
         in if any (\i -> width i <= 0) [0 .. min least (length slots) - 1]
              then Left BoxNoRoom
              else
                if n > length slots || any lineOverfull ls
                  then Left BoxOverflow
                  else (zip slots ls :) <$> go (drop n slots) rest
    rectLength r = case boxRole box of
      SetsText Vertical _ -> rectH r
      _ -> rectW r
    last' d = \case
      [] -> d
      xs -> last xs

{- | Sets paragraphs in a box as far as they go (root ADR 0674): the
lines of each paragraph that fit, in order, and what is left for the next
box. A paragraph is broken as 'flowInBox' breaks it; its lines go in up to
the last slot or the first line longer than its interval. When only some
of its lines go in, the rest is the items after the break of the last one
('itemsAfterBreak'), a paragraph without an inset, a least number of lines
or aligned lines (its indent and drop cap are not taken again). A
paragraph none of whose lines go in, or fewer than its least number of
lines (a drop cap is not split), is left whole. 'BoxNoRoom' is as in
'flowInBox'.
-}
flowInBoxAsFar :: Params -> LayoutBox -> Sp -> Sp -> [BoxParagraph] -> Either BoxOverflow ([(BoxParagraph, [(LineSlot, Line)])], [BoxParagraph])
flowInBoxAsFar params box size pitch = go (lineSlots box size pitch)
  where
    go _ [] = Right ([], [])
    go slots (p@(BoxParagraph [] _ _ _) : rest) = first' ((p, []) :) <$> go slots rest
    go [] ps = Right ([], ps)
    go slots@(lastSlot : _) (p@(BoxParagraph items inset least aligned) : rest) =
      let widths = map (rectLength . slotRect) slots
          slotWidth i = case drop i widths of
            w : _ -> w
            [] -> rectLength (slotRect (last' lastSlot slots))
          offsets = alignedOffsets box aligned slots
          width i = slotWidth i - (offsets !! i) - inset i
          breaks = breakParagraph params width items
          broken = map flattenLine (brLines breaks)
          padding = case broken of
            template : _ -> [template {lineItems = [], lineRatio = 0, lineTarget = width k, lineExpansion = 0, lineProtrusion = (0, 0), lineOverflow = 0, lineEdge = (0, 0)} | k <- [length broken .. least - 1]]
            [] -> []
          ls = broken <> padding
          fits = length (takeWhile (not . lineOverfull) (take (length slots) ls))
          placed = (p, zip slots (take fits ls))
          continuation k = BoxParagraph (itemsAfterBreak items (brPositions breaks !! (k - 1))) (const 0) 0 0
       in if any (\i -> width i <= 0) [0 .. min least (length slots) - 1]
            then Left BoxNoRoom
            else
              if fits == length ls
                then first' (placed :) <$> go (drop fits slots) rest
                else
                  if fits == 0 || fits < least
                    then Right ([], p : rest)
                    else Right ([placed], continuation fits : rest)
    first' f (a, b) = (f a, b)
    rectLength r = case boxRole box of
      SetsText Vertical _ -> rectH r
      _ -> rectW r
    last' d = \case
      [] -> d
      xs -> last xs
