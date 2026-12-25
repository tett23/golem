-- | The markup of the frames of master pages once evaluated (root ADR 0809): what the evaluation gives and the PDF sets.
module Golem.Assemble.FrameMarkup
  ( FrameSlot (..),
    MarkupInlines (..),
    FrameMarkupInlines (..),
    markupOn,
    hasSlot,
  )
where

import Control.DeepSeq (NFData)
import Data.Map.Strict (Map)
import GHC.Generics (Generic)
import Golem.Doc.IR (Inline)
import Golem.Syntax (SrcSpan)

-- | A command of the markup that each page has its own value of.
data FrameSlot
  = -- | @[folio]@
    SlotFolio
  | -- | @[running-head]@
    SlotRunningHead
  deriving stock (Eq, Ord, Show, Enum, Bounded, Generic)
  deriving anyclass (NFData)

{- | The inlines of a markup, one paragraph or none. A slot is a 'LineBreak',
which a markup holds nowhere else, whose span names the slot in the map: an
empty 'Text' would become one with the texts beside it.
-}
data MarkupInlines = MarkupInlines
  { miInlines :: ![Inline],
    miSlots :: !(Map SrcSpan FrameSlot)
  }
  deriving stock (Eq, Show, Generic)
  deriving anyclass (NFData)

-- | The markup of a frame on odd and on even pages.
data FrameMarkupInlines = FrameMarkupInlines
  { fmiOdd :: !MarkupInlines,
    fmiEven :: !MarkupInlines
  }
  deriving stock (Eq, Show, Generic)
  deriving anyclass (NFData)

-- | The markup of a frame on a page, by the number of the page in the book.
markupOn :: Int -> FrameMarkupInlines -> MarkupInlines
markupOn n = if odd n then fmiOdd else fmiEven

-- | Whether a markup has a slot.
hasSlot :: FrameSlot -> MarkupInlines -> Bool
hasSlot slot = elem slot . miSlots
