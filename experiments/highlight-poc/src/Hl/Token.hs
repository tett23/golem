-- | The tokens that the prototype grammars give.
module Hl.Token (Kind (..), Token (..), Tokens, one, toTokens, textOf) where

import Data.Text (Text)
import qualified Data.Text as T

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

-- | Tokens in order. Joining is constant time: lists would be copied at each
-- level of nesting, which is quadratic in the depth.
data Tokens = None | One !Token | Both Tokens Tokens

instance Semigroup Tokens where
  None <> b = b
  a <> None = a
  a <> b = Both a b

instance Monoid Tokens where
  mempty = None

one :: Token -> Tokens
one = One

toTokens :: Tokens -> [Token]
toTokens ts = go ts []
  where
    go None = id
    go (One t) = (t :)
    go (Both a b) = go a . go b

textOf :: Tokens -> Text
textOf ts = T.concat [t | Token _ t <- toTokens ts]
