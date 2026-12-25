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
    trimLabel,
  )
where

import Data.Char (isAsciiLower, isAsciiUpper)
import Data.Text (Text)
import Data.Text qualified as T
import Golem.Tikz.IR (LabelPart (..))

data LabelText = LabelText
  { ltParts :: ![LabelPart],
    -- | the commands that are not read, one for each place, in order
    ltUnread :: ![Text]
  }
  deriving stock (Eq, Show)

-- | A label that is one formula, without the dollars.
formulaLabel :: Text -> LabelText
formulaLabel t = LabelText [Formula s | let { s = T.strip t }, not (T.null s)] []

readLabel :: Text -> LabelText
readLabel = go "" [] []
  where
    go acc parts unread t = case T.uncons t of
      Nothing -> LabelText (reverse (literal acc parts)) (reverse unread)
      Just ('$', rest) ->
        let (tex, after) = formula rest
         in go "" ([Formula tex | not (T.null tex)] <> literal acc parts) unread after
      Just (c, rest)
        | c == '{' || c == '}' -> go acc parts unread rest
        | c == '\\' -> case command rest of
            (name, after)
              | name `elem` escapes -> go (acc <> name) parts unread after
              | otherwise -> go acc parts (("\\" <> name) : unread) after
        | otherwise -> go (T.snoc acc c) parts unread rest
    literal acc parts = [Literal acc | not (T.null acc)] <> parts
    escapes = map T.singleton "%&#_${}"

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
          | null (ltUnread (readLabel here)) -> go names (acc <> a <> here) after
          | otherwise -> go (ltUnread (readLabel here) <> names) (acc <> a) after
          where
            (_, after) = command rest
            here = T.take (T.length b - T.length after) b

isBlankLabel :: [LabelPart] -> Bool
isBlankLabel = all $ \case
  Literal t -> T.null (T.strip t)
  Formula _ -> False

-- | The parts without the spaces at both ends, which the box of a node leaves out.
trimLabel :: [LabelPart] -> [LabelPart]
trimLabel = reverse . atHead T.stripEnd . reverse . atHead T.stripStart
  where
    atHead f = \case
      Literal t : more
        | T.null (f t) -> atHead f more
        | otherwise -> Literal (f t) : more
      parts -> parts

-- | The commands of the size of the type, and what they multiply it by.
labelSizes :: [(Text, Double)]
labelSizes = [("tiny", 0.5), ("scriptsize", 0.7), ("footnotesize", 0.8), ("small", 0.9), ("normalsize", 1), ("large", 1.2), ("Large", 1.44), ("LARGE", 1.728), ("huge", 2.074), ("Huge", 2.488)]
