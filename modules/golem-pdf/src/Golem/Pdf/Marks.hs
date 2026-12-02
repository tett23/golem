{- | Crop marks and bleed (ADR 0004): the page boxes of a sheet, the lines
of Japanese and Western crop marks, and a page framed with them.

Everything is in integer sp. The millimetre constants are rounded once
from exact rationals, as Golem.Project.Style.parseDim does.
-}
module Golem.Pdf.Marks
  ( MarkStyle (..),
    Sheet (..),
    sheet,
    markRules,
    frameOrigin,
    framePageWith,
  )
where

import Golem.Pdf.Rect (Rect (..))
import Golem.Pdf.Writer (Annotation (..), ArtifactKind (..), Content (..), Mark (..), Move (..), Page (..), Sp (..))

data MarkStyle = Japanese | Western
  deriving stock (Eq, Show)

-- | The boxes of one page, and where the trimmed page starts in the MediaBox.
data Sheet = Sheet
  { shMedia :: !Rect,
    shTrim :: !Rect,
    shBleed :: !Rect,
    -- | the lower left corner of the trimmed page, on both axes
    shOrigin :: !Sp
  }
  deriving stock (Eq, Show)

-- | 3mm, 10mm and 13mm in sp.
mm3, mm10, mm13 :: Sp
mm3 = 557314
mm10 = 1857713
mm13 = 2415027

-- | The thickness of a line (0.25pt) and its half.
thickness, halfThickness :: Sp
thickness = 16384
halfThickness = 8192

-- | The length of a line.
lineLength :: Sp
lineLength = mm10

-- | How far from the trimmed page the marks start.
startOf :: MarkStyle -> Sp -> Sp
startOf Japanese bleed = bleed
startOf Western bleed = max bleed mm3

{- | The boxes of a page of size @(w, h)@ with the given marks and bleed.
The MediaBox starts at the origin.
-}
sheet :: Maybe MarkStyle -> Sp -> (Sp, Sp) -> Sheet
sheet marks bleed (w, h) =
  let m = maybe bleed (\st -> startOf st bleed + mm13) marks
   in Sheet
        { shMedia = Rect 0 0 (w + 2 * m) (h + 2 * m),
          shTrim = Rect m m w h,
          shBleed = Rect (m - bleed) (m - bleed) (w + 2 * bleed) (h + 2 * bleed),
          shOrigin = m
        }

{- | The lines of the crop marks as thin filled rectangles, in coordinates
whose origin is the lower left corner of the trimmed page. Corner marks
come first (lower left, lower right, upper right, upper left), then centre
marks (bottom, right, top, left).
-}
markRules :: MarkStyle -> Sp -> (Sp, Sp) -> [Rect]
markRules style bleed (w, h) = concatMap corner corners <> centres
  where
    o = startOf style bleed
    l = lineLength
    t = thickness
    half = halfThickness
    -- a horizontal line on y from x0 to x0 + len, and a vertical one
    horizontal x0 y len = Rect x0 (y - half) len t
    vertical x y0 = Rect (x - half) y0 t
    -- the lower left corner: the trim lines, then the bleed lines (Japanese only)
    lowerLeft =
      [horizontal (-(o + l)) 0 l]
        <> [horizontal (-(o + l)) (-bleed) l | style == Japanese]
        <> [vertical 0 (-(o + l)) l]
        <> [vertical (-bleed) (-(o + l)) l | style == Japanese]
    mirrorX (Rect x y rw rh) = Rect (w - x - rw) y rw rh
    mirrorY (Rect x y rw rh) = Rect x (h - y - rh) rw rh
    corners = [id, mirrorX, mirrorX . mirrorY, mirrorY]
    corner f = map f lowerLeft
    cx = Sp (unSp w `div` 2)
    cy = Sp (unSp h `div` 2)
    hl = Sp (unSp l `div` 2)
    centres =
      [ -- bottom: the line across the edge, then the one along it
        vertical cx (-(o + l)) l,
        horizontal (cx - hl) (-(o + hl)) l,
        -- right
        horizontal (w + o) cy l,
        vertical (w + o + hl) (cy - hl) l,
        -- top
        vertical cx (h + o) l,
        horizontal (cx - hl) (h + o + hl) l,
        -- left
        horizontal (-(o + l)) cy l,
        vertical (-(o + hl)) (cy - hl) l
      ]

{- | A page of size @(w, h)@ with its content and its annotations, framed
by the bleed and the marks. The content and the annotations are moved to
the trimmed page (docs/adr ADR 0182); the marks are drawn after the
content in the registration colour (ADR 0007), as a Pagination artifact
(docs/adr ADR 0183). The marks are not moved with the content: their
rectangles are in page coordinates, so that each edge is rounded once,
as the edges of the BleedBox are, and stays outside it in the PDF.
-}
framePageWith :: Maybe MarkStyle -> Sp -> (Sp, Sp) -> [Content] -> [Annotation] -> Page
framePageWith marks bleed size content annots =
  let s = sheet marks bleed size
      m = shOrigin s
      onPage (Rect x y w h) = Rect (x + m) (y + m) w h
      drawn = [Artifact Pagination [RegistrationRules (map onPage (markRules st bleed size))] | Just st <- [marks]]
      content'
        | m == 0 = content
        | otherwise = Moved (MoveBy m m) content : drawn
      moved a@LinkAnnotation {annotRect = Rect x y w h} = a {annotRect = Rect (x + m) (y + m) w h}
   in Page (shMedia s) (shTrim s) (shBleed s) content' (map moved annots)

-- | Where 'framePageWith' moves the content of a page to: the lower left corner of the trimmed page, on both axes.
frameOrigin :: Maybe MarkStyle -> Sp -> (Sp, Sp) -> Sp
frameOrigin marks bleed size = shOrigin (sheet marks bleed size)
