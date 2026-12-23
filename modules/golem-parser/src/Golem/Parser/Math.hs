{- | The TeX of a formula in the text, @[math: …]@ (root ADR 0784) or @$…$@
(root ADR 0785): reading it from the tokens of the tree, and its checks.
-}
module Golem.Parser.Math
  ( mathTeX,
    MathFault (..),
    mathFault,
    startsMath,
    oneLineTeX,
    blankTeX,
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
Nothing for a formula that does not close; one between two $ always does.
-}
mathTeX :: [(SyntaxKind, Text)] -> Maybe Text
mathTeX parts
  | any ((`elem` [KRBracket, KDollar]) . fst) parts = Just (T.concat (map written parts))
  | otherwise = Nothing
  where
    written = \case
      (KMathText, t) -> t
      (KNewline, _) -> "\n"
      _ -> ""

-- | Why the TeX of a formula in the text is none.
data MathFault
  = MathEmpty
  | -- | a figure of TikZ in the text
    MathTikz
  | -- | square brackets that do not pair as written
    MathBracket
  deriving stock (Eq, Show)

{- | The fault of a TeX. Its square brackets say where @[math: …]@ ends, so
they are checked there only, and not between two $ (root ADR 0785).
-}
mathFault :: Bool -> Text -> Maybe MathFault
mathFault bracketed tex
  | blankTeX tex = Just MathEmpty
  | drawsTikz = Just MathTikz
  | bracketed && (startsMath tex || not (all pairBalanced (bracketPairs (brackets tex)))) = Just MathBracket
  | otherwise = Nothing
  where
    drawsTikz =
      any (`T.isInfixOf` tex) ["\\begin{tikzpicture}", "\\begin{tikzcd}"]
        || "tikz" `elem` [name | (_, Name name) <- pieces tex]

{- | What is between two $$ on one line (root ADR 0785), from the tokens of
the formula; Nothing for one between two lines of $$.
-}
oneLineTeX :: [(SyntaxKind, Text)] -> Maybe Text
oneLineTeX parts
  | KNewline `elem` map fst inner = Nothing
  | otherwise = Just (T.concat (map snd inner))
  where
    inner = takeWhile (not . isDollar) (drop 1 (dropWhile (not . isDollar) parts))
    isDollar = (== KDollar) . fst

-- | Whether a TeX has no character but spaces.
blankTeX :: Text -> Bool
blankTeX = T.all (\c -> isSpaceTab c || c == '\n')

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
