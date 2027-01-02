{- | The folds of a printed sheet (root ADR 0797). golem-project reads them
from style.toml and golem-pdf draws their marks, so the type is below both.
-}
module Golem.Geometry.Folds
  ( Folds (..),
  )
where

import GHC.Generics (Generic)
import Golem.Length (Sp)

{- | The folds of one page, as distances from the lower left corner of the
trimmed page: the vertical folds by their x, the horizontal ones by their y.
-}
data Folds = Folds
  { foldX :: ![Sp],
    foldY :: ![Sp]
  }
  deriving stock (Eq, Show, Generic)
