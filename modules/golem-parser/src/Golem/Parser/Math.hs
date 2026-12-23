{- | The TeX of a formula in the text, @[math: …]@ (root ADR 0784): reading
it from the tokens of the tree, and the checks of its square brackets.
-}
module Golem.Parser.Math
  ( mathTeX,
    MathFault (..),
    mathFault,
    startsMath,
    Brackets (..),
    BracketPair (..),
    brackets,
  )
where

import Data.Char (isAsciiLower, isAsciiUpper)
import Data.Text (Text)
import Data.Text qualified as T
import Golem.Parser.CST (SyntaxKind (..))
import Golem.Syntax.Text (isSpaceTab)

{- | The TeX of the parts of a formula in their order: the characters with
LF for each newline, without the indentation and the marks of a quote.
Nothing for a formula that does not close.
-}
mathTeX :: [(SyntaxKind, Text)] -> Maybe Text
mathTeX parts
  | KRBracket `elem` map fst parts = Just (T.concat (map written parts))
  | otherwise = Nothing
  where
    written = \case
      (KMathText, t) -> t
      (KNewline, _) -> "\n"
      _ -> ""

-- | Why the TeX between the colon and the closing bracket is no formula.
data MathFault
  = MathEmpty
  | -- | a figure of TikZ in the text
    MathTikz
  | -- | square brackets that do not pair as written
    MathBracket
  deriving stock (Eq, Show)

mathFault :: Text -> Maybe MathFault
mathFault tex
  | T.all (\c -> isSpaceTab c || c == '\n') tex = Just MathEmpty
  | drawsTikz = Just MathTikz
  | startsMath tex || not (all pairBalanced (bracketPairs (brackets tex))) = Just MathBracket
  | otherwise = Nothing
  where
    drawsTikz =
      any (`T.isInfixOf` tex) ["\\begin{tikzpicture}", "\\begin{tikzcd}"]
        || "tikz" `elem` [name | (_, Name name) <- pieces tex]

-- | Whether @[math:@ is in the TeX: a formula before it did not close.
startsMath :: Text -> Bool
startsMath tex = or [":" `T.isPrefixOf` T.dropWhile isSpaceTab (T.drop 5 rest) | (_, rest) <- T.breakOnAll "[math" tex]

-- | Two square brackets that pair, by the offsets of their characters.
data BracketPair = BracketPair
  { pairOpen :: !Int,
    pairClose :: !Int,
    -- | as many @(@ and @\\lbrack@ as @)@ and @\\rbrack@ directly between them
    pairBalanced :: !Bool
  }
  deriving stock (Eq, Show)

data Brackets = Brackets
  { bracketPairs :: ![BracketPair],
    -- | the offsets of the brackets without the other of the pair
    bracketsAlone :: ![Int]
  }
  deriving stock (Eq, Show)

brackets :: Text -> Brackets
brackets = finish . foldl' step ([], Brackets [] []) . pieces
  where
    finish (open, bs) = bs {bracketsAlone = map fst open <> bracketsAlone bs}
    step (open, bs) (at, piece) = case (piece, open) of
      (Mark '[', _) -> ((at, 0) : open, bs)
      (Mark ']', (from, depth) : rest) -> (rest, bs {bracketPairs = BracketPair from at (depth == 0) : bracketPairs bs})
      (Mark ']', []) -> ([], bs {bracketsAlone = at : bracketsAlone bs})
      _ -> (nest (parenthesis piece) open, bs)
    nest n = \case
      (from, depth) : rest -> (from, depth + n) : rest
      [] -> []
    parenthesis = \case
      Mark '(' -> 1 :: Int
      Name "lbrack" -> 1
      Mark ')' -> -1
      Name "rbrack" -> -1
      _ -> 0

-- | A character, or the name of a command of letters.
data Piece = Mark !Char | Name !Text

{- | The brackets, the parentheses and the names of the commands with their
offsets. A backslash takes the letters or the backslash after it; before
another character it is alone, so @\\[@ has a bracket.
-}
pieces :: Text -> [(Int, Piece)]
pieces = go 0
  where
    go at t = case T.uncons t of
      Nothing -> []
      Just ('\\', rest)
        | "\\" `T.isPrefixOf` rest -> go (at + 2) (T.drop 1 rest)
        | (name, after) <- T.span (\c -> isAsciiLower c || isAsciiUpper c) rest,
          not (T.null name) ->
            (at, Name name) : go (at + 1 + T.length name) after
        | otherwise -> go (at + 1) rest
      Just (c, rest)
        | c `elem` ("[]()" :: String) -> (at, Mark c) : go (at + 1) rest
        | otherwise -> let n = T.length (T.takeWhile (`notElem` ("\\[]()" :: String)) t) in go (at + n) (T.drop n t)
