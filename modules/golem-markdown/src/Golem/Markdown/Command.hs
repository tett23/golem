{- | The commands that the conversion of LaTeX writes, by their names. The
writer takes the names from here, and the check of a source that a module
made takes them too, so that the two cannot differ (root ADR 0883).
-}
module Golem.Markdown.Command
  ( BlockCommand (..),
    InlineCommand (..),
    block,
    inline,
    blockNames,
    inlineNames,
  )
where

import Data.Set (Set)
import Data.Set qualified as Set
import Data.Text (Text)

-- | The commands of a line of its own.
data BlockCommand
  = Bibliography
  | Caption
  | Figure
  | Label
  | MathBlock
  | NoNumber
  | NoteBlock
  | NoToc
  | Number
  | PageBreak
  | Style
  | Toc
  | UnconvertedBlock
  deriving stock (Bounded, Enum)

-- | The commands in the text.
data InlineCommand
  = Cite
  | Code
  | Italic
  | Link
  | MathInText
  | NoteCall
  | RefNumber
  | Ruby
  | Strong
  | Unconverted
  deriving stock (Bounded, Enum)

blockName :: BlockCommand -> Text
blockName = \case
  Bibliography -> "bibliography"
  Caption -> "caption"
  Figure -> "figure"
  Label -> "label"
  MathBlock -> "math"
  NoNumber -> "nonumber"
  NoteBlock -> "note"
  NoToc -> "notoc"
  Number -> "number"
  PageBreak -> "page-break"
  Style -> "style"
  Toc -> "toc"
  UnconvertedBlock -> "unconverted"

inlineName :: InlineCommand -> Text
inlineName = \case
  Cite -> "cite"
  Code -> "code"
  Italic -> "italic"
  Link -> "link"
  MathInText -> "math"
  NoteCall -> "note"
  RefNumber -> "ref-number"
  Ruby -> "ruby"
  Strong -> "strong"
  Unconverted -> "unconverted"

-- | A command at the start of its line, without its arguments.
block :: BlockCommand -> Text
block command = "@" <> blockName command

-- | The start of a command in the text, without its arguments and its end.
inline :: InlineCommand -> Text
inline command = "[" <> inlineName command

blockNames, inlineNames :: Set Text
blockNames = Set.fromList (map blockName [minBound ..])
inlineNames = Set.fromList (map inlineName [minBound ..])
