-- | The tokens of a formula, and where each came from (root ADR 0703, root ADR 0806).
module Golem.Math.Token
  ( Tok (..),
    Placed (..),
    Place (..),
  )
where

import Data.Text (Text)

data Tok
  = TCs !Text
  | TChar !Char
  | TBegin
  | TEnd
  | TSup
  | TSub
  | TAmp
  | TParam !Int
  | TSpace
  | -- | @\\ce{…}@: the place of the whole, and its contents with their places (root ADR 0806)
    TFormula !Place [Placed]
  deriving stock (Eq, Show)

{- | Where a token was written: its UTF-8 byte span in the formula. A token that
a macro made has the span of the call, and that of the definition of the macro
when the formula has it.
-}
data Place = Place
  { placeSpan :: !(Int, Int),
    placeDef :: !(Maybe (Int, Int))
  }
  deriving stock (Eq, Ord, Show)

data Placed = Placed {plTok :: !Tok, plPlace :: !Place}
  deriving stock (Eq, Show)
