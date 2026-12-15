{- | What the galley draws over its pages (root ADR 0662): the number of
each line of the body in its page, and the redlines in the column at the
right of the page, each tied to the line of its first character by a
leader, with what does not fit sent on to pages of their own at the end.
It is drawn after the pages are composed and moves nothing of them. The
functions are pure: the drawing of the PDF measures and draws the texts.
-}
module Golem.Typeset.Galley
  ( GalleyOverlay (..),
    GalleyTicket (..),
    GalleyLine (..),
    GalleyMark (..),
    GalleyDrawn (..),
    galleyMarks,
  )
where

import Data.List (sortOn)
import Data.Map.Strict qualified as Map
import Data.Maybe (listToMaybe)
import Data.Text (Text)
import Data.Text qualified as T
import Golem.Length (Sp (..))
import Golem.Pdf.Rect (Rect (..))
import Golem.Syntax (FileId, SrcSpan (..))

{- | The format of what the galley draws, in sp on the page: the size of
the line numbers and the right edge they end at; the size and the pitch
of the redlines; the column of the redlines (its left edge and its
width) and the gap before it; the band between the margins (bottom and
top); the left and right edges of the text of the pages of redlines; and
the redlines to print, when they are printed.
-}
data GalleyOverlay = GalleyOverlay
  { goNumberSize :: !Sp,
    goNumberRight :: !Sp,
    goNoteSize :: !Sp,
    goNotePitch :: !Sp,
    goColumn :: !(Sp, Sp),
    goGap :: !Sp,
    goBand :: !(Sp, Sp),
    goSpread :: !(Sp, Sp),
    goTickets :: ![GalleyTicket]
  }
  deriving stock (Eq, Show)

{- | A redline to print: its ID, the manuscript and its UTF-8 byte range,
the label of its author and date (@[山田 12/11]@), and its text.
-}
data GalleyTicket = GalleyTicket
  { gtId :: !Text,
    gtFile :: !FileId,
    gtStart :: !Int,
    gtEnd :: !Int,
    gtLabel :: !Text,
    gtText :: !Text
  }
  deriving stock (Eq, Show)

{- | A line of the body drawn on a page, in the reading order of the page:
its rectangle and the places in the manuscripts of its glyphs, each with
its box, in the order drawn.
-}
data GalleyLine = GalleyLine
  { glRect :: !Rect,
    glGlyphs :: ![(SrcSpan, Rect)]
  }
  deriving stock (Eq, Show)

{- | What is drawn: a text in a size from the origin of its baseline, in
black or in red, or a red rule.
-}
data GalleyMark
  = GalleyText !Sp !(Sp, Sp) !Bool !Text
  | GalleyRule !Rect
  deriving stock (Eq, Show)

{- | The marks of each page, the pages of redlines after the last, and the
redlines that cannot be printed with why.
-}
data GalleyDrawn = GalleyDrawn
  { gdPages :: ![[GalleyMark]],
    gdMore :: ![[GalleyMark]],
    gdStops :: ![(Text, Text)]
  }
  deriving stock (Eq, Show)

-- | The share of the em box above the baseline, as the pages draw it.
ascent :: Sp -> Sp
ascent (Sp s) = Sp (s * 88 `div` 100)

{- | The marks of a galley: given how wide a text is in a size, whether the
pages are vertical, and the lines of the body of each page. A redline is
tied to the first line, in the reading order, with a glyph of its range;
an empty range to the glyph after it, at the end of its manuscript to the
one before it. The redlines go in the order of their first lines, their
starts and their IDs, each at the height of its line or under the one
before; the lines of a redline that do not fit go to the pages at the
end, the number of the redline in both places.
-}
galleyMarks :: (Sp -> Text -> Sp) -> Bool -> GalleyOverlay -> [[GalleyLine]] -> GalleyDrawn
galleyMarks width vertical o pages =
  GalleyDrawn
    { gdPages = zipWith pageMarks pages placed,
      gdMore = morePages,
      gdStops = [(gtId t, "本文に対応する文字がありません") | (t, Nothing) <- anchored]
    }
  where
    (colX, colW) = goColumn o
    (bandBottom, bandTop) = goBand o
    pitch = goNotePitch o
    size = goNoteSize o
    -- the glyphs of the pages in the reading order, each with its page, its line and its box
    glyphs = [(p, (i, glRect l), sp, box) | (p, ls) <- zip [0 :: Int ..] pages, (i, l) <- zip [0 :: Int ..] ls, (sp, box) <- glGlyphs l]
    anchorOf t =
      let ofFile = [g | g@(_, _, sp, _) <- glyphs, spanFile sp == gtFile t]
          meets (_, _, sp, _) = spanStart sp < gtEnd t && spanEnd sp > gtStart t
          after = sortOn (\(_, _, sp, _) -> spanStart sp) [g | g@(_, _, sp, _) <- ofFile, spanStart sp >= gtStart t]
          before = sortOn (\(_, _, sp, _) -> negate (spanEnd sp)) [g | g@(_, _, sp, _) <- ofFile, spanEnd sp <= gtStart t]
       in if gtStart t < gtEnd t
            then listToMaybe (filter meets ofFile)
            else listToMaybe (filter (\(_, _, sp, _) -> spanStart sp <= gtStart t && gtStart t < spanEnd sp) ofFile <> after <> before)
    anchored = [(t, anchorOf t) | t <- goTickets o]
    numbered = zip [1 :: Int ..] (sortOn (\(t, (p, (i, _), _, _)) -> (p, i, gtStart t, gtId t)) [(t, a) | (t, Just a) <- anchored])
    byPage = Map.fromListWith (flip (<>)) [(p, [(n, t, a)]) | (n, (t, a@(p, _, _, _))) <- numbered]
    -- the redlines of each page placed, and the lines left over of each
    placed = [placePage (Map.findWithDefault [] p byPage) | p <- [0 .. length pages - 1]]
    placePage = go bandTop
      where
        go _ [] = ([], [])
        go cursor ((n, t, (_, (_, lineRect), _, box)) : rest) =
          let anchorTop = if vertical then rectY box + rectH box else rectY lineRect + rectH lineRect
              top = min cursor anchorTop
              texts = wrap colW (T.pack (show n) <> " " <> gtLabel t <> " " <> gtText t)
              fitting = max 0 (min (length texts) (fromInteger (unSp (top - bandBottom) `div` unSp pitch)))
              (here, later) = splitAt fitting texts
              noteMarks = [GalleyText size (colX, top - fromIntegral k * pitch - ascent size) True s | (k, s) <- zip [0 :: Int ..] here]
              -- the leader: from the line, or the glyph in vertical text, to the column
              (x0, y0)
                | vertical = (rectX box + rectW box, rectY box + Sp (unSp (rectH box) `div` 2))
                | otherwise = (rectX lineRect + rectW lineRect, rectY lineRect + Sp (unSp (rectH lineRect) `div` 2))
              xm = colX - Sp (unSp (goGap o) `div` 2)
              y1 = top - Sp (unSp pitch `div` 2)
              thin = Sp 26214
              leader
                | null here = [hRule x0 xm y0, GalleyText size (xm, y0 - Sp (unSp size `div` 2)) True (T.pack (show n))]
                | otherwise = [hRule x0 xm y0, vRule xm y0 y1, hRule xm colX y1]
              hRule a b y = GalleyRule (Rect (min a b) (y - Sp (unSp thin `div` 2)) (abs (b - a)) thin)
              vRule x a b = GalleyRule (Rect (x - Sp (unSp thin `div` 2)) (min a b) thin (abs (b - a)))
              (marks, leftOver) = go (top - fromIntegral fitting * pitch) rest
              continued = case later of
                [] -> []
                l : ls -> (T.pack (show n) <> " 続き " <> l) : ls
           in (leader <> noteMarks <> marks, continued <> leftOver)
    -- the number of each line of the body of a page, from 1
    pageMarks ls (notes, _) = zipWith lineNumber [1 :: Int ..] ls <> notes
    lineNumber k l =
      let r = glRect l
          txt = T.pack (show k)
          s = goNumberSize o
          w = width s txt
       in if vertical
            then GalleyText s (rectX r + Sp (unSp (rectW r - w) `div` 2), rectY r + rectH r + s - ascent s + Sp (unSp s `div` 2)) False txt
            else GalleyText s (goNumberRight o - w, rectY r + Sp (unSp (rectH r - s) `div` 2) + (s - ascent s)) False txt
    -- the lines left over, on pages of their own across the text
    (spreadLeft, spreadRight) = goSpread o
    capacity = max 1 (fromInteger (unSp (bandTop - bandBottom) `div` unSp pitch))
    overflow = concatMap (concatMap (wrap (spreadRight - spreadLeft)) . snd) placed
    morePages = [[GalleyText size (spreadLeft, bandTop - fromIntegral k * pitch - ascent size) True s | (k, s) <- zip [0 :: Int ..] chunk] | chunk <- chunks capacity overflow]
    chunks _ [] = []
    chunks k xs = let (a, b) = splitAt k xs in a : chunks k b
    -- a text cut into lines no wider than a measure, character by character
    wrap measure txt = case T.foldl' step ([], "", 0) txt of
      (done, cur, _) -> reverse (if T.null cur then done else cur : done)
      where
        step (done, cur, w) c =
          let cw = width size (T.singleton c)
           in if w + cw > measure && not (T.null cur) then (cur : done, T.singleton c, cw) else (done, T.snoc cur c, w + cw)
