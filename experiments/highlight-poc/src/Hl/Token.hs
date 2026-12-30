-- | The tokens that the prototype grammars give.
module Hl.Token (Kind (..), Token (..)) where

import Data.Text (Text)

-- | The names of [code.colors] that the prototype gives.
data Kind
  = Plain | Keyword | ControlFlow | DataType | DecVal | BaseN | Float | Char'
  | String' | VerbatimString | SpecialChar | Comment | Documentation | Function
  | Variable | Operator | Attribute | Preprocessor | Constant | BuiltIn | Import
  | Annotation | Other
  deriving (Eq, Ord, Show, Enum, Bounded)

-- | Text of one kind, or the code of another language inside this one.
data Token = Token !Kind !Text | Embed !Text !Text
  deriving (Eq, Show)
