{- | How many values of the representations of a book a stage of the build
went through, for the detailed timings of golem build (root ADR 0831). It
is here because the evaluation and the typesetting both count, and neither
knows the other's modules.
-}
module Golem.Doc.Count
  ( IrCount (..),
    documentNodeCount,
  )
where

import Control.DeepSeq (NFData (..))
import Data.Text (Text)
import Golem.Doc.IR (Document)
import Golem.Doc.Made (documentNodeSpans)

{- | The values of one kind in a stage: those in what the stage is given,
those it made in its result, and those of its result it took over from an
earlier round or a cache. They are the values in the input and the result,
not the thunks that were evaluated.
-}
data IrCount = IrCount
  { icKind :: !Text,
    icProcessed :: !Int,
    icMade :: !Int,
    icReused :: !Int
  }
  deriving stock (Eq, Show)

instance NFData IrCount where
  rnf count = count `seq` ()

-- | The blocks, the inlines and the other nodes with a place of their own in documents.
documentNodeCount :: [Document] -> Int
documentNodeCount = sum . map (length . documentNodeSpans)
