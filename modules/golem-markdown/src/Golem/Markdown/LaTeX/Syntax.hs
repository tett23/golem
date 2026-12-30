-- | Raw syntax nodes produced by the peg-hs generated LaTeX parser.
module Golem.Markdown.LaTeX.Syntax
  ( TexDocument (..),
    TexNode (..),
    TexItem (..),
    TexDescItem (..),
    TexCellPart (..),
  )
where

import Data.Text (Text)
import Golem.Markdown.TikZ.Syntax (TikzItem)
import Peg.Runtime (Span)

-- | A parsed LaTeX document, either with @document@ environment or body-only.
data TexDocument
  = TexWithDocument !(Maybe Span) ![TexNode] !(Maybe Span)
  | TexBodyOnly ![TexNode]
  deriving stock (Eq, Show)

-- | A node in the body of a LaTeX document.
data TexNode
  = -- | its level, and whether it has a star
    TexSection !Span !Int !Bool ![TexNode]
  | TexParagraphBreak !Span
  | TexText !Span !Text
  | TexEmph !Span ![TexNode]
  | TexStrong !Span ![TexNode]
  | TexFootnote !Span ![TexNode]
  | TexLabel !Span !Text
  | TexRef !Span !Text
  | -- | its options, and its path
    TexIncludeGraphics !Span !(Maybe Text) !Text
  | TexHref !Span !Text ![TexNode]
  | TexUrl !Span !Text
  | TexInlineMath !Span !Text
  | TexDisplayMath !Span !Text !Text
  | TexItemize !Span ![TexItem]
  | TexEnumerate !Span ![TexItem]
  | TexDescription !Span ![TexDescItem]
  | TexVerbatim !Span !Text
  | -- | its position, its columns, and its cells
    TexTabular !Span !(Maybe Text) !Text ![TexCellPart]
  | TexTikz !Span !TikzItem
  | -- | what is not converted, and why (root ADR 0834)
    TexRaw !Span !Text
  | TexComment !Span
  deriving stock (Eq, Show)

-- | An item inside @itemize@ or @enumerate@.
newtype TexItem = TexItem [TexNode]
  deriving stock (Eq, Show)

-- | An item inside @description@.
data TexDescItem = TexDescItem !(Maybe [TexNode]) ![TexNode]
  deriving stock (Eq, Show)

-- | A part of the body of @tabular@.
data TexCellPart
  = TexCellNode !TexNode
  | TexCellEnd
  | -- | the end of a row, with the space written after it
    TexRowEnd !Text
  | TexRowRule
  deriving stock (Eq, Show)
