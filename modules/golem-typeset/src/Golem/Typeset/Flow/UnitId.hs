{- | The numbers of the units of a book (root ADR 0898): the place of the
file among the files of the book, and that of the unit in its file. A change
to one file does not move the numbers of another.

A number is for order and for looking up, and says nothing of which units are
next to each other: after the last unit of a file comes the first of the next
file that has any. The unit next to another is found in the map of the units.
There is no 'Num' and no 'Enum', so that 1 cannot be added to a number.
-}
module Golem.Typeset.Flow.UnitId
  ( UnitId,
    DocumentIndex,
    unnumbered,
    numberUnits,
    unitPath,
    unitAfter,
    unitBefore,
    unitsBetween,
  )
where

import Control.DeepSeq (NFData (..))
import Data.List (mapAccumL)
import Data.Map.Strict (Map)
import Data.Map.Strict qualified as Map
import GHC.Generics (Generic)
import Golem.Syntax.SameKey (SameKey)

-- | The place of a file among the files of the book, from 0.
type DocumentIndex = Int

data UnitId = UnitId !DocumentIndex !Int
  deriving stock (Eq, Ord, Show, Generic)
  deriving anyclass (SameKey)

instance NFData UnitId where
  rnf = (`seq` ())

-- | The number of a unit made before the units of the book are in their order ('numberUnits').
unnumbered :: UnitId
unnumbered = UnitId 0 0

{- | The units of the book, in order, each with its number: from 0 in each
file, by the file it is of. A unit of a file before, as a note of it in the
list at the end of a chapter of more files, is numbered in the file it is
set in.
-}
numberUnits :: (a -> DocumentIndex) -> [a] -> [(UnitId, a)]
numberUnits documentOf = snd . mapAccumL number Nothing
  where
    number before x =
      let document = documentOf x
          i = case before of
            Just (UnitId d k) | document <= d -> UnitId d (k + 1)
            _ -> UnitId document 0
       in (Just i, (i, x))

-- | A number as the start of the places of the leaves of its unit ('Golem.Pdf.LeafId').
unitPath :: UnitId -> [Int]
unitPath (UnitId document k) = [document, k]

-- | The unit after another, of whatever file.
unitAfter :: Map UnitId a -> UnitId -> Maybe UnitId
unitAfter units i = fst <$> Map.lookupGT i units

-- | The unit before another, of whatever file.
unitBefore :: Map UnitId a -> UnitId -> Maybe UnitId
unitBefore units i = fst <$> Map.lookupLT i units

-- | The units after one and before another, in order.
unitsBetween :: Map UnitId a -> UnitId -> UnitId -> [a]
unitsBetween units from to = Map.elems (Map.takeWhileAntitone (< to) (Map.dropWhileAntitone (<= from) units))
