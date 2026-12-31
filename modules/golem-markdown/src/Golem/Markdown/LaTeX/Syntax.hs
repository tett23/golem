-- | Raw syntax nodes produced by the peg-hs generated LaTeX parser.
module Golem.Markdown.LaTeX.Syntax
  ( TexDocument (..),
    TexNode (..),
    TexItem (..),
    TexDescItem (..),
    TexCellPart (..),
    TexFloat (..),
    TexMathLabels (..),
    unarranged,
    beforeItems,
  )
where

import Data.Text (Text)
import Golem.Markdown.TikZ.Syntax (TikzItem)
import Peg.Runtime (Span)

-- | A parsed LaTeX document: its document environment and what follows it, or its body only.
data TexDocument
  = TexWithDocument ![TexNode] !(Maybe Span)
  | TexBodyOnly ![TexNode]
  deriving stock (Eq, Show)

-- | A node in the body of a LaTeX document.
data TexNode
  = -- | its level (0 for a chapter), whether it has a star, and its label
    TexSection !Span !Int !Bool !(Maybe Text) ![TexNode]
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
  | -- | its environment, its labels, and its formula
    TexDisplayMath !Span !Text !TexMathLabels !Text
  | -- | the commands before the first item, and the items
    TexItemize !Span ![TexNode] ![TexItem]
  | TexEnumerate !Span ![TexNode] ![TexItem]
  | TexDescription !Span ![TexDescItem]
  | TexVerbatim !Span !Text
  | -- | its position, its columns, and its cells
    TexTabular !Span !(Maybe Text) !Text ![TexCellPart]
  | TexTikz !Span !TikzItem
  | TexCaption !Span ![TexNode]
  | -- | its keys, as written
    TexCite !Span !Text
  | -- | its base, and its reading
    TexRuby !Span ![TexNode] !Text
  | TexVerb !Span !Text
  | TexLineBreak !Span
  | TexPageBreak !Span
  | -- | the table of contents
    TexContents !Span
  | -- | its files, as written
    TexBibliography !Span !Text
  | -- | a command that is left out with a warning (root ADR 0835)
    TexDropped !Span !Text
  | -- | an environment of another name, its option, and what is in it
    TexEnvironment !Span !Text !(Maybe Text) ![TexNode]
  | TexFigure !Span !TexFloat
  | TexTable !Span !TexFloat
  | -- | an environment that newtheorem declares, and its label
    TexTheorem !Span !Text !(Maybe Text) ![TexNode]
  | -- | center or flushright
    TexAligned !Span !Text ![TexNode]
  | -- | what is not converted, and why (root ADR 0834)
    TexRaw !Span !Text
  | TexComment !Span
  deriving stock (Eq, Show)

{- | Whether a node that starts with a backslash can stand before the first item
of a list: a command that is a mark or that is left out.
-}
beforeItems :: TexNode -> Bool
beforeItems = \case
  TexRaw _ _ -> True
  TexDropped _ _ -> True
  _ -> False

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
  | -- | a rule across the table, by its command
    TexRowRule !Text
  deriving stock (Eq, Show)

-- | The labels of a formula: the one before it, those in its rows, and those that it cannot have.
data TexMathLabels = TexMathLabels
  { mathLabel :: !(Maybe Text),
    mathRowLabels :: ![Text],
    mathLostLabels :: ![Text]
  }
  deriving stock (Eq, Show)

-- | A formula as the grammar reads it, its labels in its text.
unarranged :: TexMathLabels
unarranged = TexMathLabels Nothing [] []

-- | A figure or a table: one image or one tabular, and what goes with it.
data TexFloat = TexFloat
  { floatPlacement :: !(Maybe Text),
    -- | the commands in it that are left out
    floatDropped :: ![TexNode],
    floatContent :: !TexNode,
    floatCaption :: !(Maybe [TexNode]),
    floatLabel :: !(Maybe Text)
  }
  deriving stock (Eq, Show)
