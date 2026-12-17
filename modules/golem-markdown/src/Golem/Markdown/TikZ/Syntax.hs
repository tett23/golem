-- | Raw syntax nodes produced by the peg-hs generated TikZ parser.
module Golem.Markdown.TikZ.Syntax
  ( TikzItem (..),
  )
where

import Data.Text (Text)
import Peg.Runtime (Span)

-- | Top-level items recognized by @TikZ.hpeg@.
data TikzItem
  = TikzPicture !Span !(Maybe Text) !Text
  | TikzCd !Span !Text
  | TikzAxis !Span !Text
  | TikzRaw !Span !Text
  | TikzSpace !Span
  deriving stock (Eq, Show)
