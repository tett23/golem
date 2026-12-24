{- | The TeX of a formula in the text, @[math: …]@ (root ADR 0784) or @$…$@
(root ADR 0785), and the picture of TikZ in its place (root ADR 0786):
reading them from the tokens of the tree, and their checks.
-}
module Golem.Parser.Math
  ( mathTeX,
    MathFault (..),
    MathContent (..),
    Picture (..),
    mathContent,
    startsMath,
    oneLineTeX,
    blankTeX,
    Brackets (..),
    BracketPair (..),
    brackets,
  )
where

import Data.Char (isAsciiLower, isAsciiUpper)
import Data.Maybe (fromMaybe)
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
  | -- | a picture of TikZ beside a formula or another picture, or between two $
    MathMixed
  | -- | a picture of TikZ without its end
    MathOpenPicture
  | -- | square brackets that do not pair as written
    MathBracket
  deriving stock (Eq, Show)

-- | What the TeX is: a formula, or one picture of TikZ.
data MathContent = MathFormula | MathPicture !Picture
  deriving stock (Eq, Show)

-- | A picture by the offsets of its characters in the TeX, each range without its end.
data Picture = Picture
  { -- | what is drawn: without @\\tikz@ and its braces, or the lines of tikzpicture; the whole of tikzcd
    picBody :: !(Int, Int),
    -- | what is between the square brackets of the options, when they are written
    picOptions :: !(Maybe (Int, Int))
  }
  deriving stock (Eq, Show)

{- | What a TeX is, or its fault. Its square brackets say where @[math: …]@
ends, so they are checked there only, and not between two $, where no
picture is read either (root ADR 0785, root ADR 0786).
-}
mathContent :: Bool -> Text -> Either MathFault MathContent
mathContent bracketed tex
  | bracketed && (startsMath tex || not (all pairBalanced (bracketPairs (brackets tex)))) = Left MathBracket
  | blankTeX tex = Left MathEmpty
  | null starts = Right MathFormula
  | not bracketed || take 1 starts /= [lead] = Left MathMixed
  | otherwise = case readPicture lead (T.drop lead tex) of
      Nothing -> Left MathOpenPicture
      Just (picture, end)
        | blankTeX (T.drop end tex) -> Right (MathPicture picture)
        | otherwise -> Left MathMixed
  where
    lead = T.length (T.takeWhile isBlank tex)
    -- where pictures start
    starts =
      [ at
      | (at, Name name) <- pieces tex,
        name == "tikz" || (name == "begin" && any (`T.isPrefixOf` T.drop (at + 6) tex) ["{tikzpicture}", "{tikzcd}"])
      ]

{- | The picture that starts a text at an offset, and the offset of its end:
@\\tikz@ with its braces or one statement, tikzpicture, or tikzcd. Nothing
when its end is not there.
-}
readPicture :: Int -> Text -> Maybe (Picture, Int)
readPicture at t
  | Just rest <- T.stripPrefix "\\begin{tikzcd}" t = do
      (_, end) <- environmentEnd "tikzcd" (at + 14) rest
      Just (Picture (at, end) Nothing, end)
  | Just rest <- T.stripPrefix "\\begin{tikzpicture}" t = do
      (options, from, body) <- withOptions (at + 19) rest
      (to, end) <- environmentEnd "tikzpicture" from body
      Just (Picture (from, to) options, end)
  | otherwise = do
      (options, from0, rest0) <- withOptions (at + 5) (T.drop 5 t)
      let (from, rest) = skipBlank from0 rest0
      case T.uncons rest of
        Just ('{', body) -> do
          to <- closing '}' [('{', '}')] (from + 1) body
          Just (Picture (from + 1, to) options, to + 1)
        _ -> do
          to <- closing ';' [('(', ')'), ('[', ']'), ('{', '}')] from rest
          Just (Picture (from, to + 1) options, to + 1)
  where
    -- the options after an offset, if any, and what follows them
    withOptions from t0 = case skipBlank from t0 of
      (open, rest)
        | Just ('[', inside) <- T.uncons rest -> do
            to <- closing ']' [('[', ']'), ('{', '}')] (open + 1) inside
            Just (Just (open + 1, to), to + 1, T.drop (to - open) inside)
      _ -> Just (Nothing, from, t0)
    skipBlank from t0 = let (blank, rest) = T.span isBlank t0 in (from + T.length blank, rest)

{- | The offset of the first of a character outside the brackets given, each
with its close, and outside the comments, which end with their lines.
-}
closing :: Char -> [(Char, Char)] -> Int -> Text -> Maybe Int
closing end pairs = go (0 :: Int)
  where
    go depth at t = case T.uncons t of
      Nothing -> Nothing
      Just (c, rest)
        | Just n <- passedOver t -> go depth (at + n) (T.drop n t)
        | depth == 0, c == end -> Just at
        | c `elem` map fst pairs -> go (depth + 1) (at + 1) rest
        | c `elem` map snd pairs -> go (max 0 (depth - 1)) (at + 1) rest
        | otherwise -> go depth (at + 1) rest

-- | The number of characters of an escape or a comment at the start of a text.
passedOver :: Text -> Maybe Int
passedOver t = case T.uncons t of
  Just ('\\', _) -> Just (min 2 (T.length t))
  Just ('%', _) -> Just (T.length (T.takeWhile (/= '\n') t))
  _ -> Nothing

-- | Where the end of an environment starts and ends, its own environments of the same name passed over.
environmentEnd :: Text -> Int -> Text -> Maybe (Int, Int)
environmentEnd name = go (0 :: Int)
  where
    go depth at t
      | T.null t = Nothing
      | Just after <- T.stripPrefix (mark "end") t =
          let end = at + T.length (mark "end")
           in if depth == 0 then Just (at, end) else go (depth - 1) end after
      | Just after <- T.stripPrefix (mark "begin") t = go (depth + 1) (at + T.length (mark "begin")) after
      | n <- fromMaybe 1 (passedOver t) = go depth (at + n) (T.drop n t)
    mark word = "\\" <> word <> "{" <> name <> "}"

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
blankTeX = T.all isBlank

isBlank :: Char -> Bool
isBlank c = isSpaceTab c || c == '\n'

-- | Whether @[math:@ or @[math alt="…":@ is in the TeX: a formula before it did not close.
startsMath :: Text -> Bool
startsMath tex = or [colon (T.drop 5 rest) || maybe False colon (afterAlt (T.drop 5 rest)) | (_, rest) <- T.breakOnAll "[math" tex]
  where
    colon = T.isPrefixOf ":" . T.dropWhile isSpaceTab
    afterAlt t
      | (blank, rest) <- T.span isSpaceTab t,
        not (T.null blank) =
          T.stripPrefix "alt=\"" rest >>= literalEnd
      | otherwise = Nothing
    -- what follows the string literal whose opening quotation mark is before the text
    literalEnd t = do
      (c, rest) <- T.uncons t
      case c of
        '"' -> Just rest
        '\\' -> literalEnd (T.drop 1 rest)
        '\n' -> Nothing
        _ -> literalEnd rest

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
