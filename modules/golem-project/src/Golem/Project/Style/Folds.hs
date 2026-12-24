-- | The folds of the pages of a style (root ADR 0797).
module Golem.Project.Style.Folds
  ( FoldSite (..),
    foldSites,
    foldsOf,
    hasPanels,
    panelEdges,
    writesFolds,
    FoldValue (..),
    foldValueSpan,
  )
where

import Data.List.NonEmpty qualified as NE
import Data.Maybe (isJust)
import Data.Set qualified as Set
import Data.Text (Text)
import Golem.Geometry.Folds (Folds (..))
import Golem.Length (Sp)
import Golem.Project.Style.Checks (styleSpanAt)
import Golem.Project.Style.Types (Axis (..), FoldItem (..), FoldPages (..), Page (..), PageSize (..), pageTrimSize)
import Golem.Syntax (FileId, SrcSpan)
import Toml.Schema (Scope (..))

-- | A fold as style.toml gives it.
data FoldSite = FoldSite
  { -- | the element of folds it is of, from 0; none when folds is not written
    siteItem :: !(Maybe Int),
    siteAxis :: !Axis,
    -- | from the left edge of the trimmed page, or from its top edge
    siteAt :: !Sp
  }
  deriving stock (Eq, Show)

-- | The edges between the panels, from the left edge of the trimmed page.
panelEdges :: Page -> [Sp]
panelEdges page = case pageSizeSpec page of
  PanelSize ws _ -> NE.init (NE.scanl1 (+) ws)
  _ -> []

-- | The folds of the n-th page of the PDF (from 1), as they are written: neither in order nor each once.
foldSites :: Page -> Int -> [FoldSite]
foldSites page n = case pageFolds page of
  Nothing -> edges Nothing
  Just items -> concat (zipWith site [0 ..] items)
  where
    edges i = [FoldSite i AxisX x | x <- panelEdges page]
    site i = \case
      FromPanels -> edges (Just i)
      FoldAt axis at pages -> [FoldSite (Just i) axis at | onPage pages]
    onPage = \case
      AllPages -> True
      OddPages -> odd n
      EvenPages -> even n

-- | The folds of the n-th page of the PDF (from 1), ascending and each once.
foldsOf :: Page -> Int -> Folds
foldsOf page n = Folds (ascending [siteAt s | s <- sites, siteAxis s == AxisX]) (ascending [height - siteAt s | s <- sites, siteAxis s == AxisY])
  where
    sites = foldSites page n
    (_, height) = pageTrimSize page
    ascending = Set.toAscList . Set.fromList

-- | Whether the size is written by panels.
hasPanels :: Page -> Bool
hasPanels page = case pageSizeSpec page of
  PanelSize _ _ -> True
  _ -> False

-- | Whether the style writes panels or folds, which puts the folds in layout-map.json.
writesFolds :: Page -> Bool
writesFolds page = isJust (pageFolds page) || hasPanels page

-- | A value of [page] that decides the folds or their marks.
data FoldValue = PanelsValue | FoldsValue | FoldItemValue !Int | FoldMarksValue
  deriving stock (Eq, Show)

-- | The place of a value in the text of style.toml.
foldValueSpan :: FileId -> Text -> FoldValue -> SrcSpan
foldValueSpan fid src value =
  styleSpanAt fid src $
    ScopeKey "page" : case value of
      PanelsValue -> [ScopeKey "size", ScopeKey "panels"]
      FoldsValue -> [ScopeKey "folds"]
      FoldItemValue i -> [ScopeKey "folds", ScopeIndex i]
      FoldMarksValue -> [ScopeKey "fold-marks"]
