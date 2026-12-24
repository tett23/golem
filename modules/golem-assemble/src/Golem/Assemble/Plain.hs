-- | The plain text of inlines, with the numbers in the digits of prose (root ADR 0789).
module Golem.Assemble.Plain
  ( inlineText,
  )
where

import Data.Text (Text)
import Golem.Doc.IR (InlineF)
import Golem.Doc.Plain (inlineTextWith)
import Golem.Numerals.Number (renderIRNumber)

-- | The plain text of an inline (used for titles in plain contexts).
inlineText :: InlineF r -> Text
inlineText = inlineTextWith renderIRNumber
