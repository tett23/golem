{-# LANGUAGE PatternSynonyms #-}

{- | The tree of a Markdown document as CommonMark 0.31.2 and the GFM
extensions read it (root ADR 0607): the blocks, their inlines, and the
byte offsets in the input of the elements a diagnostic points at.
-}
module Golem.Markdown.Tree
  ( Offset,
    blockOffset,
    BlockOf (..),
    ItemOf (..),
    Block,
    Item,
    ListKind (..),
    Alignment (..),
    Inline (.., Link, Image),
    DestinationSpan (..),
  )
where

import Data.Text (Text)

-- | A byte offset in the UTF-8 input.
type Offset = Int

{- | A block whose inline content is of type @a@: the raw characters while
the blocks are read, the inlines when they are done.
-}
data BlockOf a
  = Paragraph Offset a
  | -- | the level, 1 to 6
    Heading Offset Int a
  | ThematicBreak Offset
  | {- | the info string of a fenced block, none for an indented one, and
    the lines with their offsets
    -}
    CodeBlock Offset (Maybe Text) [(Offset, Text)]
  | -- | the lines with their offsets
    HtmlBlock Offset [(Offset, Text)]
  | BlockQuote Offset [BlockOf a]
  | -- | whether the list is tight
    List Offset ListKind Bool [ItemOf a]
  | -- | the alignments, the cells of the header and of the rows
    Table Offset [Alignment] [a] [[a]]
  | -- | the label as written
    FootnoteDef Offset Text [BlockOf a]
  deriving stock (Eq, Show, Functor, Foldable, Traversable)

-- | A list item; the task marker of GFM, checked or not.
data ItemOf a = Item
  { itemOffset :: Offset,
    itemTask :: Maybe Bool,
    itemBlocks :: [BlockOf a]
  }
  deriving stock (Eq, Show, Functor, Foldable, Traversable)

type Block = BlockOf [Inline]

type Item = ItemOf [Inline]

-- | The bullet character, or the start number and the delimiter.
data ListKind = Bullet Char | Ordered Int Char
  deriving stock (Eq, Show)

data Alignment = AlignNone | AlignLeft | AlignCenter | AlignRight
  deriving stock (Eq, Show)

-- | The UTF-8 byte range of a destination's path, excluding the query and fragment.
data DestinationSpan = DestinationSpan !Offset !Offset
  deriving stock (Eq, Ord, Show)

data Inline
  = Str Text
  | SoftBreak
  | HardBreak
  | CodeSpan Text
  | Emph [Inline]
  | Strong [Inline]
  | Strikethrough Offset [Inline]
  | -- | the destination, the title and the text
    LinkAt (Maybe DestinationSpan) Text Text [Inline]
  | -- | the destination and the text of an autolink
    Autolink Text Text
  | -- | the destination, the title and the description
    ImageAt Offset (Maybe DestinationSpan) Text Text [Inline]
  | RawHtml Offset Text
  | -- | the label as written
    FootnoteRef Offset Text
  | -- | Zenn or LaTeX inline math
    MathInline Text
  deriving stock (Eq, Show)

pattern Link :: Text -> Text -> [Inline] -> Inline
pattern Link url title children <- LinkAt _ url title children
  where
    Link url title children = LinkAt Nothing url title children

pattern Image :: Offset -> Text -> Text -> [Inline] -> Inline
pattern Image offset url title children <- ImageAt offset _ url title children
  where
    Image offset url title children = ImageAt offset Nothing url title children

{-# COMPLETE Str, SoftBreak, HardBreak, CodeSpan, Emph, Strong, Strikethrough, Link, Autolink, Image, RawHtml, FootnoteRef, MathInline #-}

blockOffset :: BlockOf a -> Offset
blockOffset = \case
  Paragraph o _ -> o
  Heading o _ _ -> o
  ThematicBreak o -> o
  CodeBlock o _ _ -> o
  HtmlBlock o _ -> o
  BlockQuote o _ -> o
  List o _ _ _ -> o
  Table o _ _ _ -> o
  FootnoteDef o _ _ -> o
