-- | The tokens that the grammars of golem-highlight give (root ADR 0856).
module Golem.Highlight.Token
  ( TokenKind (..),
    Piece (..),
    Pieces,
    piece,
    pieces,
  )
where

import Data.Text (Text)

-- | The token kinds of [code.colors], in the order of the rules of the CSS.
data TokenKind
  = Keyword
  | DataType
  | DecVal
  | BaseN
  | Float'
  | Char'
  | String'
  | Comment
  | Other
  | Alert
  | Function
  | RegionMarker
  | Error'
  | Constant
  | SpecialChar
  | VerbatimString
  | SpecialString
  | Import
  | Documentation
  | Annotation
  | CommentVar
  | Variable
  | ControlFlow
  | Operator
  | BuiltIn
  | Extension
  | Preprocessor
  | Attribute
  | Information
  | Warning
  deriving stock (Eq, Ord, Show, Enum, Bounded)

-- | Text with its kind, or the code of the language of the name in this code.
data Piece
  = Piece !(Maybe TokenKind) !Text
  | Embedded !Text !Text
  deriving stock (Eq, Show)

{- | Pieces in order. Joining takes constant time: lists would be copied at
each level of nesting, which is quadratic in the depth (root ADR 0856 I3).
-}
data Pieces = None | One !Piece | Both Pieces Pieces

instance Semigroup Pieces where
  None <> b = b
  a <> None = a
  a <> b = Both a b

instance Monoid Pieces where
  mempty = None

piece :: Piece -> Pieces
piece = One

pieces :: Pieces -> [Piece]
pieces ps = go ps []
  where
    go None = id
    go (One p) = (p :)
    go (Both a b) = go a . go b
