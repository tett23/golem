-- | Raw syntax nodes produced by the peg-hs generated LaTeX parser.
module Golem.Markdown.LaTeX.Syntax
  ( TexDocument (..),
    TexNode (..),
    TexItem (..),
    TexDescItem (..),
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
  = TexSection !Span !Int ![TexNode]
  | TexParagraphBreak !Span
  | TexText !Span !Text
  | TexEmph !Span ![TexNode]
  | TexStrong !Span ![TexNode]
  | TexFootnote !Span ![TexNode]
  | TexLabel !Span !Text
  | TexRef !Span !Text
  | TexIncludeGraphics !Span !Text
  | TexHref !Span !Text ![TexNode]
  | TexUrl !Span !Text
  | TexInlineMath !Span !Text
  | TexDisplayMath !Span !Text !Text
  | TexItemize !Span ![TexItem]
  | TexEnumerate !Span ![TexItem]
  | TexDescription !Span ![TexDescItem]
  | TexVerbatim !Span !Text
  | TexTabular !Span !Text !Text
  | TexTikz !Span !TikzItem
  | TexRaw !Span !Text
  | TexComment !Span
  deriving stock (Eq, Show)

-- | An item inside @itemize@ or @enumerate@.
newtype TexItem = TexItem [TexNode]
  deriving stock (Eq, Show)

-- | An item inside @description@.
data TexDescItem = TexDescItem !(Maybe [TexNode]) ![TexNode]
  deriving stock (Eq, Show)
