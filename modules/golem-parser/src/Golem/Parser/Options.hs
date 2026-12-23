-- | What the project decides of the syntax (root ADR 0785).
module Golem.Parser.Options
  ( ParserOptions (..),
    MathDelimiter (..),
    noDelimiters,
    mathDelimiterText,
  )
where

import Data.Set (Set)
import Data.Set qualified as Set
import Data.Text (Text)

{- | A delimiter of formulas that a plugin of the project may declare: @$@
around one in the text, @$$@ around one of its own lines.
-}
data MathDelimiter = DollarInline | DollarDisplay
  deriving stock (Eq, Ord, Show, Enum, Bounded)

-- | The delimiter as it is written, in a source and in the description of a plugin.
mathDelimiterText :: MathDelimiter -> Text
mathDelimiterText = \case
  DollarInline -> "$"
  DollarDisplay -> "$$"

newtype ParserOptions = ParserOptions
  { poMathDelimiters :: Set MathDelimiter
  }
  deriving stock (Eq, Show)

-- | Without a delimiter @$@ is a character, as in a source of no project.
noDelimiters :: ParserOptions
noDelimiters = ParserOptions Set.empty
