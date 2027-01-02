{- | The numbers of a whole book that one of its sheets needs (root ADR
0872): what S1 decides for the sheets around it, as values without the
manuscript. A sheet set before the whole book is evaluated takes them from
the last time the whole book was, and @golem build@ writes them to
page-values.json. A sheet is named by its file, or by its path when the
record leaves the project it was made of.
-}
module Golem.Assemble.Numbering
  ( Numbering (..),
    LabelNumber (..),
    NumberWritten (..),
    NoteChannelKind (..),
    SheetNumbering (..),
    HeadingNumber (..),
    Counters (..),
    headingLevels,
    startOfBook,
    notKnown,
    onSheets,
  )
where

import Control.DeepSeq (NFData)
import Data.Map.Strict (Map)
import Data.Map.Strict qualified as Map
import Data.Maybe (mapMaybe)
import Data.Text (Text)
import GHC.Generics (Generic)
import Golem.Numerals.Format (Count)
import Golem.Syntax.SameKey (SameKey)

data Numbering sheet = Numbering
  { -- | the numbered headings of level 1 in the book
    nmChapters :: !Integer,
    nmLabels :: !(Map Text (LabelNumber sheet)),
    -- | the keys of each list of cited works, in the order of their numbers from 1
    nmBibliographies :: ![[Text]],
    -- | whether the book prints lists of them, which the citations link to
    nmListed :: !Bool,
    -- | in the order of the book
    nmSheets :: ![SheetNumbering sheet]
  }
  deriving stock (Eq, Show, Generic)
  deriving anyclass (NFData)

data LabelNumber sheet = LabelNumber
  { lnSheet :: !sheet,
    lnNumber :: !(Maybe NumberWritten),
    -- | the number as the whole of its format and as its slots alone, for @form=full@ and @form=bare@ (root ADR 0851)
    lnForms :: !(Maybe (Text, Text)),
    -- | the characters of its title
    lnTitle :: !Text,
    lnNote :: !(Maybe NoteChannelKind),
    -- | where the mark of a note is in its sheet, by which its page is found: the range and the order among those of it
    lnMark :: !(Maybe (Int, Int, Int))
  }
  deriving stock (Eq, Show, Generic)
  deriving anyclass (NFData)

-- | The number of a label: a number that the output writes, or the text of a format.
data NumberWritten = NumberValue !Integer | NumberText !Text
  deriving stock (Eq, Show, Generic)
  deriving anyclass (NFData)

-- | The channels of notes a label can be on (root ADR 0422).
data NoteChannelKind = FootnoteChannel | SidenoteChannel | EndnoteChannel
  deriving stock (Eq, Ord, Show, Enum, Bounded, Generic)
  deriving anyclass (NFData, SameKey)

data SheetNumbering sheet = SheetNumbering
  { snSheet :: !sheet,
    -- | the counts right before the sheet
    snBefore :: !Counters,
    -- | the place in 'nmBibliographies' of the list its citations belong to
    snBibliography :: !Int,
    snHeadings :: ![HeadingNumber],
    -- | the master page its last @master selects
    snMaster :: !(Maybe Text)
  }
  deriving stock (Eq, Show, Generic)
  deriving anyclass (NFData)

data HeadingNumber = HeadingNumber
  { hnLevel :: !Int,
    hnNumbers :: !(Maybe [Integer]),
    hnNumber :: !(Maybe Text),
    hnTitle :: !Text
  }
  deriving stock (Eq, Show, Generic)
  deriving anyclass (NFData)

-- | The counts at a place of the book. One that only the sheets before decide may not be known.
data Counters = Counters
  { -- | the current number of each level of headings
    coHeadings :: ![Count],
    -- | the level of the @nonumber heading that the place is under (root ADR 0648)
    coUnnumbered :: !(Maybe Int),
    -- | the number of the chapter, Nothing outside every one
    coChapter :: !(Maybe Count),
    coFigure :: !Count,
    coListing :: !Count,
    coTable :: !Count,
    -- | each counter of theorems that has counted (root ADR 0641)
    coTheorems :: !(Map Text Count),
    -- | that of a counter not among them
    coOtherTheorems :: !Count,
    coMath :: !Count,
    coFootnote :: !Count,
    coSidenote :: !Count,
    coEndnote :: !Count
  }
  deriving stock (Eq, Show, Generic)
  deriving anyclass (NFData)

-- | The levels of headings (docs/adr/0188).
headingLevels :: Int
headingLevels = 6

-- | The counts at the start of a book.
startOfBook :: Counters
startOfBook = allCounts (Just 0) Nothing

-- | The counts at the start of a sheet when nothing says what comes before it.
notKnown :: Counters
notKnown = allCounts Nothing (Just Nothing)

allCounts :: Count -> Maybe Count -> Counters
allCounts n chapter = Counters (replicate headingLevels n) Nothing chapter n n n Map.empty n n n n n

-- | The record with its sheets named another way; what is of a sheet without a name there is left out.
onSheets :: (a -> Maybe b) -> Numbering a -> Numbering b
onSheets named n =
  n
    { nmLabels = Map.mapMaybe (\l -> (\s -> l {lnSheet = s}) <$> named (lnSheet l)) (nmLabels n),
      nmSheets = mapMaybe (\s -> (\f -> s {snSheet = f}) <$> named (snSheet s)) (nmSheets n)
    }
