-- | Bracket, brace, and delimiter-aware splitting for TikZ source (root ADR 0642).
module Golem.Tikz.Text
  ( bracket,
    braced,
    coordText,
    matching,
    topSplit,
    topBreak,
  )
where

import Data.Text (Text)
import Data.Text qualified as T

-- | The text between a bracket and its match, and what follows; empty when it does not start with a bracket.
bracket :: Text -> (Text, Text)
bracket t = case T.uncons t of
  Just ('[', rest) -> matching '[' ']' rest
  _ -> ("", t)

braced :: Text -> Either Text (Text, Text)
braced t = case T.uncons t of
  Just ('{', rest) -> Right (matching '{' '}' rest)
  _ -> Left ("TikZ の { がありません: " <> T.take 20 t)

coordText :: Text -> Either Text (Text, Text)
coordText t = case T.uncons t of
  Just ('(', rest) -> Right (matching '(' ')' rest)
  _ -> Left ("TikZ の座標がありません: " <> T.take 20 t)

-- | The text up to the closing character that matches, braces inside skipped whole.
matching :: Char -> Char -> Text -> (Text, Text)
matching open close = go (0 :: Int) []
  where
    go depth acc t = case T.uncons t of
      Nothing -> (T.pack (reverse acc), "")
      Just (c, rest)
        | c == '\\', Just (d, rest') <- T.uncons rest, d `elem` ("{}[]" :: String) -> go depth (d : c : acc) rest'
        | c == close && depth == 0 -> (T.pack (reverse acc), rest)
        | c == close -> go (depth - 1) (c : acc) rest
        | c == open -> go (depth + 1) (c : acc) rest
        | c == '{' ->
            let (inside, after) = matching '{' '}' rest
             in go depth ('}' : reverse (T.unpack inside) <> ('{' : acc)) after
        | otherwise -> go depth (c : acc) rest

-- | Split at a character outside braces, brackets, parentheses, dollars and quotes.
topSplit :: Char -> Text -> [Text]
topSplit sep = go (0 :: Int) False False []
  where
    go depth inMath inQuote acc t = case T.uncons t of
      Nothing -> [T.pack (reverse acc)]
      Just (c, rest)
        | c == '\\', Just (d, rest') <- T.uncons rest -> go depth inMath inQuote (d : c : acc) rest'
        | c == '"' -> go depth inMath (not inQuote) (c : acc) rest
        | c == '$' -> go depth (not inMath) inQuote (c : acc) rest
        | c == sep && depth == 0 && not inMath && not inQuote -> T.pack (reverse acc) : go depth inMath inQuote [] rest
        | c `elem` ("{[(" :: String) -> go (depth + 1) inMath inQuote (c : acc) rest
        | c `elem` ("}])" :: String) -> go (depth - 1) inMath inQuote (c : acc) rest
        | otherwise -> go depth inMath inQuote (c : acc) rest

-- | The text before the first top-level character and after it.
topBreak :: Char -> Text -> Maybe (Text, Text)
topBreak sep t = case topSplit sep t of
  a : rest@(_ : _) -> Just (a, T.intercalate (T.singleton sep) rest)
  _ -> Nothing
