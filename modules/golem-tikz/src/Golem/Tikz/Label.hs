{- | The type of a node read into the runs of its label (root ADR 0804):
braces only group, a command is one of the table or an error, and @$...$@
is a formula that is not read here.
-}
module Golem.Tikz.Label
  ( LabelText (..),
    readLabel,
    formulaLabel,
    labelCommands,
    labelSizes,
    isBlankLabel,
    trimLine,
  )
where

import Data.Char (isAsciiLower, isAsciiUpper, isSpace)
import Data.Map.Strict qualified as Map
import Data.Text (Text)
import Data.Text qualified as T
import Golem.Tikz.Expr (evalExpr)
import Golem.Tikz.IR (LabelPart (..), LabelRun (..))

data LabelText = LabelText
  { -- | the lines, each with the space that the break before it adds between the two
    ltLines :: ![(Double, [LabelRun])],
    -- | the commands that are not read, one for each place, in order
    ltUnread :: ![Text]
  }
  deriving stock (Eq, Show)

-- | A label that is one formula, without the dollars, in a size.
formulaLabel :: Double -> Text -> LabelText
formulaLabel size t = LabelText [(0, [LabelRun size (Formula s) | let { s = T.strip t }, not (T.null s)])] []

-- | A label in a size, which holds until a command of another one and after its group.
readLabel :: Double -> Text -> LabelText
readLabel size0 = go (Reading "" [] 0 [] size0 [] [])
  where
    go r t = case T.uncons t of
      Nothing -> LabelText (reverse (rdLines (endLine 0 r))) (reverse (rdUnread r))
      Just ('$', rest) ->
        let (tex, after) = formula rest
            r' = endLiteral r
         in go (if T.null tex then r' else r' {rdRuns = LabelRun (rdSize r) (Formula tex) : rdRuns r'}) after
      Just ('{', rest) -> go r {rdOuter = rdSize r : rdOuter r} rest
      Just ('}', rest) -> case rdOuter r of
        size : outer -> go (sized size r) {rdOuter = outer} rest
        [] -> go r rest
      Just ('\\', rest) -> case command rest of
        ("\\", after)
          | null (rdOuter r), Just (gap, more) <- lineGap after -> go (endLine gap r) more
        (name, after)
          | name `elem` map T.singleton "%&#_${}" -> go r {rdText = rdText r <> name} after
          | Just size <- lookup name labelSizes -> go (sized size r) after
          | otherwise -> go r {rdUnread = ("\\" <> name) : rdUnread r} after
      Just (c, rest)
        -- a line break of the source is a space with the spaces around it, as in TeX, and nothing beside a Japanese character
        | (spaces, after) <- T.span isSpace t,
          T.any (== '\n') spaces ->
            let beside = maybe False (isWide . snd) (T.unsnoc (rdText r)) || maybe False (isWide . fst) (T.uncons after)
             in go (if beside then r else r {rdText = T.snoc (rdText r) ' '}) after
        | otherwise -> go r {rdText = T.snoc (rdText r) c} rest
    sized size r
      | size == rdSize r = r
      | otherwise = (endLiteral r) {rdSize = size}
    endLiteral r = r {rdText = "", rdRuns = [LabelRun (rdSize r) (Literal (rdText r)) | not (T.null (rdText r))] <> rdRuns r}
    endLine gap r = let r' = endLiteral r in r' {rdRuns = [], rdLines = (rdGap r, reverse (rdRuns r')) : rdLines r, rdGap = gap}

-- | The characters of Japanese, which no space separates: kanji, kana and their punctuation, and the full-width forms.
isWide :: Char -> Bool
isWide c = any (\(from, to) -> from <= c && c <= to) [('\x2E80', '\x9FFF'), ('\xF900', '\xFAFF'), ('\xFE30', '\xFE4F'), ('\xFF00', '\xFFEF'), ('\x1B000', '\x1B16F'), ('\x20000', '\x3FFFF')]

data Reading = Reading
  { rdText :: !Text,
    -- | the runs of the line, the last first
    rdRuns :: ![LabelRun],
    rdGap :: !Double,
    rdLines :: ![(Double, [LabelRun])],
    rdSize :: !Double,
    -- | the sizes of the groups around, the inmost first
    rdOuter :: ![Double],
    rdUnread :: ![Text]
  }

-- | The space that a line break adds, @[2pt]@ after it, and what follows; 'Nothing' for one that is not a dimension.
lineGap :: Text -> Maybe (Double, Text)
lineGap t = case T.stripPrefix "[" (T.stripStart t) of
  Nothing -> Just (0, t)
  Just rest -> case evalExpr Map.empty (T.takeWhile (/= ']') rest) of
    Right (gap, True) | T.any (== ']') rest -> Just (gap, T.drop 1 (T.dropWhile (/= ']') rest))
    _ -> Nothing

-- | The name of a command after its backslash and what follows it: letters and the spaces that end them, or one character.
command :: Text -> (Text, Text)
command t = case T.span (\c -> isAsciiLower c || isAsciiUpper c) t of
  ("", _) -> T.splitAt 1 t
  (name, after) -> (name, T.stripStart after)

-- | The formula up to its closing dollar, and what follows it.
formula :: Text -> (Text, Text)
formula = go ""
  where
    go acc t = case T.break (\c -> c == '$' || c == '\\') t of
      (a, b) -> case T.uncons b of
        Just ('\\', _) -> go (acc <> a <> T.take 2 b) (T.drop 2 b)
        _ -> (acc <> a, T.drop 1 b)

{- | The commands that a text has outside its formulas and that are not read,
with the text without them.
-}
labelCommands :: Text -> ([Text], Text)
labelCommands = go [] ""
  where
    go names acc t = case T.break (\c -> c == '$' || c == '\\') t of
      (a, b) -> case T.uncons b of
        Nothing -> (reverse names, acc <> a)
        Just ('$', rest) ->
          let (_, after) = formula rest
           in go names (acc <> a <> T.take (T.length b - T.length after) b) after
        Just (_, rest)
          | null (ltUnread (readLabel 1 here)) -> go names (acc <> a <> here) after
          | otherwise -> go (ltUnread (readLabel 1 here) <> names) (acc <> a) after
          where
            (_, after) = command rest
            here = T.take (T.length b - T.length after) b

isBlankLabel :: LabelText -> Bool
isBlankLabel = all (null . trimLine . snd) . ltLines

-- | The runs of a line without the spaces at both ends, which the box of a node leaves out.
trimLine :: [LabelRun] -> [LabelRun]
trimLine = reverse . atHead T.stripEnd . reverse . atHead T.stripStart
  where
    atHead f = \case
      LabelRun size (Literal t) : more
        | T.null (f t) -> atHead f more
        | otherwise -> LabelRun size (Literal (f t)) : more
      runs -> runs

-- | The commands of the size of the type, and what they multiply it by.
labelSizes :: [(Text, Double)]
labelSizes = [("tiny", 0.5), ("scriptsize", 0.7), ("footnotesize", 0.8), ("small", 0.9), ("normalsize", 1), ("large", 1.2), ("Large", 1.44), ("LARGE", 1.728), ("huge", 2.074), ("Huge", 2.488)]
