{- | The fold marks of a page as golem-pdf draws them, and what a printer may
misread in them (root ADR 0797).
-}
module Golem.Typeset.FoldMarks
  ( foldShape,
    foldMarkDiagnostics,
  )
where

import Data.List (nub, sortOn)
import Data.Maybe (isJust, listToMaybe)
import Data.Text (Text)
import Golem.Length (Sp, mmText)
import Golem.Length qualified as L
import Golem.Pdf qualified as P
import Golem.Project.Style.Folds (FoldSite (..), FoldValue (..), foldSites, foldValueSpan, hasPanels, panelEdges, writesFolds)
import Golem.Project.Style.Types (Axis (..), FoldItem (..), FoldLine (..), FoldMarks (..), Page (..), foldMarksOf, pageTrimSize)
import Golem.Syntax

-- | The form of the lines of the fold marks of a page; Nothing where they are not drawn.
foldShape :: FoldMarks -> Maybe P.FoldShape
foldShape marks = case fmLine marks of
  SolidFold -> Just (shape False)
  DashedFold -> Just (shape True)
  NoFold -> Nothing
  where
    shape dashed = P.FoldShape dashed (fmLength marks) (fmWeight marks)

{- | G07173 of a PDF with crop marks and a number of pages: the folds that
are drawn as written but may spoil the print, and those that cannot be
drawn, each once, at the element of folds or at the value of fold-marks in
the text of style.toml.
-}
foldMarkDiagnostics :: FileId -> Text -> P.MarkStyle -> Page -> Int -> [Diagnostic]
foldMarkDiagnostics fid src style page count = case foldShape (foldMarksOf page) of
  Nothing -> []
  Just shape -> [diagnostic "G07173" Warning place message | (place, message) <- nub (unused <> concatMap (onPage shape) pages <> missing)]
  where
    -- the folds of a page depend on whether its number is odd alone
    pages = [n | n <- [1, 2], n <= count]
    size@(width, height) = pageTrimSize page
    edges = panelEdges page
    items = zip [0 ..] (concat (pageFolds page))
    at = foldValueSpan fid src
    atItem = at . maybe PanelsValue FoldItemValue
    atMarks = at FoldMarksValue
    unused =
      [(atMarks, "fold-marks がありますが、[page] に panels も folds も無いので、折りトンボは出ません") | isJust (pageFoldMarks page), not (writesFolds page)]
        <> [(atItem (Just i), "folds の \"panels\" がありますが、判型に panels が無いので、\"panels\" からは折りが出ません") | not (hasPanels page), (i, FromPanels) <- items]
    onPage shape n =
      let sites = foldSites page n
       in concatMap (one shape) sites <> [close a b | axis <- [AxisX, AxisY], (a, b) <- pairs (sortOn siteAt [s | s <- sites, siteAxis s == axis]), siteAt b - siteAt a < L.toSp L.Mm 1]
    one shape s
      | null (P.foldRules style shape (pageBleed page) size folds) = [(atItem (siteItem s), foldText s <> "のトンボは、線が MediaBox に収まらないので描きません")]
      | otherwise =
          [(atItem (siteItem s), foldText s <> "が、仕上がりの端か、その外にあります。折りは仕上がりの内側に置きます") | siteAt s <= 0 || siteAt s >= extent]
            <> [(sharedAt, foldText s <> "のトンボの線が、ほかのトンボの線と重なります。位置か、fold-marks の length と weight を変えます") | collides shape]
      where
        (folds, extent) = case siteAxis s of
          AxisX -> (P.Folds [siteAt s] [], width)
          AxisY -> (P.Folds [] [height - siteAt s], height)
        collides sh = P.foldCollides style sh (pageBleed page) size folds
        -- the lines as they are without fold-marks tell which of the two brings the lines together
        usual = foldShape (foldMarksOf page {pageFoldMarks = Nothing})
        sharedAt
          | isJust (pageFoldMarks page), not (any collides usual) = atMarks
          | otherwise = atItem (siteItem s)
    close a b = (atItem (max (siteItem a) (siteItem b)), "二つの折りが 1mm より近くにあります: " <> foldText a <> "と" <> foldText b)
    pairs xs = zip xs (drop 1 xs)
    missing = concat [take 1 [m | n <- pages, m <- withoutFold edge n] | not (all null (pageFolds page)), edge <- edges]
    withoutFold edge n = case listToMaybe (sortOn (distance edge) [s | s <- foldSites page n, siteAxis s == AxisX]) of
      Nothing -> [(at FoldsValue, edgeText edge <> "に折りがありません（" <> (if odd n then "奇数" else "偶数") <> "ページには縦の折りがありません）")]
      Just s
        | distance edge s <= L.toSp L.Pt (1 / 4) -> []
        | otherwise -> [(atItem (siteItem s), edgeText edge <> "に折りがありません。一番近い" <> foldText s <> "と " <> mmText (distance edge s) <> " ずれています")]
    distance edge s = abs (siteAt s - edge)

edgeText :: Sp -> Text
edgeText edge = "パネルの境（左端から " <> mmText edge <> "）"

foldText :: FoldSite -> Text
foldText s = case siteAxis s of
  AxisX -> "左端から " <> mmText (siteAt s) <> " の折り"
  AxisY -> "上端から " <> mmText (siteAt s) <> " の折り"
