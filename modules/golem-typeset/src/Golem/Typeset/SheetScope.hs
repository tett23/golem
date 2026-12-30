{- | What the layout of one sheet of a book takes from the rest of the book
(root ADR 0830): the pages that the last layout of the whole book gave to
what is in the other sheets, and what the pages before the first document
laid out leave to it. A value the layout is given; nothing is kept here
between two layouts.
-}
module Golem.Typeset.SheetScope
  ( SheetScope (..),
  )
where

import Data.Map.Strict (Map)
import Data.Set (Set)
import Data.Text (Text)
import Golem.Assemble (HeadingInfo)
import Golem.Layout.PageLabel (PageLabel)
import Golem.Syntax (FileId, SrcSpan)

data SheetScope = SheetScope
  { -- | the sheet whose pages are drawn
    scSheet :: !FileId,
    -- | the places in the book of the documents laid out with it, its own among them
    scDocuments :: !(Set Int),
    -- | the label of the page that the first of those documents starts on
    scFirstPage :: !PageLabel,
    -- | the pages of the labels of the book
    scLabels :: !(Map Text PageLabel),
    -- | the pages of the marks of the index, the channels and the notes
    scMarks :: !(Map SrcSpan PageLabel),
    -- | the pages of the headings by the spans of their blocks, for the table of contents
    scHeadings :: !(Map SrcSpan PageLabel),
    -- | the headings of the documents before those laid out, in the order of the book, for the running heads
    scHeadingsBefore :: ![HeadingInfo],
    -- | the file of the page before the first one and the master page its last @master selects
    scFileBefore :: !(Maybe (FileId, Maybe Text))
  }
