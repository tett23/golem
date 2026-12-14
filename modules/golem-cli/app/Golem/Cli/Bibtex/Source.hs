-- | Parsed BibTeX entries retain their original UTF-8 byte ranges.
module Golem.Cli.Bibtex.Source (Item (..), Field (..), asciiLower) where

import Data.Char (isAsciiUpper, toLower)
import Data.Text (Text)
import Data.Text qualified as T
import Peg.Runtime (Span)

data Item
  = Entry !Span !Text !Text ![Field]
  | Unsupported !Span !Text

data Field = Field !Span !Text !Text

asciiLower :: Text -> Text
asciiLower = T.map (\c -> if isAsciiUpper c then toLower c else c)
