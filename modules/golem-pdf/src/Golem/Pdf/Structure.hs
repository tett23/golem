{- | The structure tree of a tagged PDF (docs/adr ADR 0183): structure
elements of the standard types of ISO 32000-1 only, so that no RoleMap is
written, whose leaves are the marked content the pages draw.
-}
module Golem.Pdf.Structure
  ( LeafId (..),
    AnnotId (..),
    StructType (..),
    structTypeName,
    Attribute (..),
    StructElem (..),
    StructKid (..),
    structElem,
  )
where

import Control.DeepSeq (NFData)
import Data.Text (Text)
import GHC.Generics (Generic)
import Golem.Pdf.Object (Obj)
import Golem.Syntax.SameKey (SameKey)

{- | A leaf of the structure tree: the content of one element that the
pages draw as marked content. The caller names leaves; only their equality
and order matter.
-}
newtype LeafId = LeafId [Int]
  deriving stock (Eq, Ord, Show, Generic)
  deriving anyclass (NFData, SameKey)

{- | The link annotations of a link (docs/adr ADR 0182): those of the
pages that name it, one for each line of the link. The caller names
links; only their equality and order matter.
-}
newtype AnnotId = AnnotId [Int]
  deriving stock (Eq, Ord, Show)

-- | The standard structure types of ISO 32000-1 14.8.4 that Golem writes.
data StructType
  = SDocument
  | SDiv
  | SP
  | SH1
  | SH2
  | SH3
  | SH4
  | SH5
  | SH6
  | SL
  | SLI
  | SLbl
  | SLBody
  | STable
  | STR
  | STH
  | STD
  | SCaption
  | SFigure
  | STOC
  | STOCI
  | SIndex
  | SBibEntry
  | SNote
  | SReference
  | SCode
  | SLink
  | SSpan
  | SRuby
  | SRB
  | SRT
  | -- | a quote (root ADR 0696)
    SBlockQuote
  | -- | a formula (root ADR 0640, root ADR 0643)
    SFormula
  deriving stock (Eq, Ord, Show, Enum, Bounded)

-- | The name of a structure type, as written after /S.
structTypeName :: StructType -> Text
structTypeName = \case
  SDocument -> "Document"
  SDiv -> "Div"
  SP -> "P"
  SH1 -> "H1"
  SH2 -> "H2"
  SH3 -> "H3"
  SH4 -> "H4"
  SH5 -> "H5"
  SH6 -> "H6"
  SL -> "L"
  SLI -> "LI"
  SLbl -> "Lbl"
  SLBody -> "LBody"
  STable -> "Table"
  STR -> "TR"
  STH -> "TH"
  STD -> "TD"
  SCaption -> "Caption"
  SFigure -> "Figure"
  STOC -> "TOC"
  STOCI -> "TOCI"
  SIndex -> "Index"
  SBibEntry -> "BibEntry"
  SNote -> "Note"
  SReference -> "Reference"
  SCode -> "Code"
  SLink -> "Link"
  SSpan -> "Span"
  SRuby -> "Ruby"
  SRB -> "RB"
  SRT -> "RT"
  SBlockQuote -> "BlockQuote"
  SFormula -> "Formula"

-- | An attribute object: its owner (Layout, List, Table) and its entries.
data Attribute = Attribute
  { atOwner :: !Text,
    atEntries :: ![(Text, Obj)]
  }
  deriving stock (Eq, Show)

data StructElem = StructElem
  { -- | the standard types of ISO 32000-1 14.8.4 only
    seType :: !StructType,
    seLang :: !(Maybe Text),
    seAlt :: !(Maybe Text),
    seActualText :: !(Maybe Text),
    seId :: !(Maybe Text),
    seAttrs :: ![Attribute],
    seKids :: ![StructKid]
  }
  deriving stock (Eq, Show)

data StructKid = KidElem !StructElem | KidLeaf !LeafId | KidAnnot !AnnotId
  deriving stock (Eq, Show)

-- | An element of a type with its kids, and nothing else.
structElem :: StructType -> [StructKid] -> StructElem
structElem t = StructElem t Nothing Nothing Nothing Nothing []
