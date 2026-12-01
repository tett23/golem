{- | The declaration with every key omitted, a test fixture (root ADR 0495:
the library has no use for it).
-}
module BibliographyStyleFixture (emptyBibliographyStyle) where

import Data.Map.Strict qualified as Map
import Golem.Assemble.BibliographyStyle (BibliographyStyle (..))

emptyBibliographyStyle :: BibliographyStyle d
emptyBibliographyStyle = BibliographyStyle Nothing Nothing Nothing Nothing Nothing Nothing Nothing Nothing Nothing Nothing Nothing Nothing Nothing Nothing Nothing Nothing Nothing Map.empty Map.empty Map.empty Map.empty Map.empty Map.empty Map.empty
