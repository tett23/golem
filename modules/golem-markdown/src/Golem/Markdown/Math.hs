{- | The formulas of a converted manuscript as Golem writes them,
@[math: …]@ (root ADR 0784).
-}
module Golem.Markdown.Math
  ( mathCommand,
    ProsePart (..),
    proseWithMath,
  )
where

import Data.Char (isAsciiLower, isAsciiUpper, isDigit)
import Data.Text (Text)
import Data.Text qualified as T
import Golem.Markdown.Command qualified as Command
import Golem.Parser.Math (BracketPair (..), Brackets (..), brackets, startsMath)

{- | A formula in the text from its TeX: a newline is a space and a comment of
TeX is left out. The square brackets that would not read back are
@\\lbrack@ and @\\rbrack@.
-}
mathCommand :: Text -> Text
mathCommand tex = Command.inline Command.MathInText <> ": " <> T.strip (readable (oneLine tex)) <> guardSpace <> "]"
  where
    -- the space of a last \  of TeX
    guardSpace = if endsInCommandSpace tex then " " else ""
    endsInCommandSpace t = let (body, spaces) = (T.dropWhileEnd blank t, T.takeWhileEnd blank t) in not (T.null spaces) && odd (T.length (T.takeWhileEnd (== '\\') body))
    blank c = c `elem` (" \t\r\n" :: String)

-- | The TeX on one line, without its comments.
oneLine :: Text -> Text
oneLine = go . T.replace "\r" "\n" . T.replace "\r\n" "\n"
  where
    go t = case T.break (`elem` ("\\%\n" :: String)) t of
      (before, rest) -> case T.uncons rest of
        Nothing -> before
        Just ('\\', after) -> before <> "\\" <> T.map (\c -> if c == '\n' then ' ' else c) (T.take 1 after) <> go (T.drop 1 after)
        Just ('%', after) -> before <> go (T.dropWhile (/= '\n') after)
        Just (_, after) -> before <> " " <> go after

{- | The brackets that the parser would report as commands. A pair written as
commands counts as parentheses for the pair around it, so this repeats
until every bracket left pairs.
-}
readable :: Text -> Text
readable tex = case unreadable of
  [] -> tex
  _ -> readable (T.concat (zipWith written [0 ..] (T.unpack tex)))
  where
    Brackets pairs alone = brackets tex
    unreadable = alone <> concat [[pairOpen p, pairClose p] | p <- pairs, not (pairBalanced p) || startsMath (T.drop (pairOpen p) (T.take (pairOpen p + 6 + spaces p) tex))]
    -- the spaces that can be between math and its colon
    spaces p = T.length (T.takeWhile (`elem` (" \t" :: String)) (T.drop (pairOpen p + 5) tex))
    written i c
      | i `elem` unreadable = (if c == '[' then "\\lbrack" else "\\rbrack") <> (if maybe False (wordChar . fst) (T.uncons (T.drop (i + 1) tex)) then " " else "")
      | otherwise = T.singleton c
    wordChar c = isAsciiLower c || isAsciiUpper c || isDigit c

-- | Prose already escaped, or markup of Golem.
data ProsePart = Prose !Text | Markup !Text

{- | The parts of the inlines of a block. After a formula, a @]@ of the prose
that no @\\[@ of the same slot opens is escaped, or it would be an error of
the brackets of the formula. Each part was escaped by itself, so a percent
sign that one from the next part follows is escaped here.
-}
proseWithMath :: [ProsePart] -> Text
proseWithMath = T.concat . go [] (0 :: Int) False . percentsApart
  where
    -- the numbers of the slots around come first
    go outer open after = \case
      [] -> []
      Markup "]" : rest | o : os <- outer -> "]" : go os o after rest
      Markup t : rest
        | "[" `T.isPrefixOf` t, T.takeEnd 1 t /= "]" -> t : go (open : outer) 0 after rest
        | otherwise -> t : go outer open (after || (Command.inline Command.MathInText <> ":") `T.isInfixOf` t) rest
      Prose t : rest -> let (t', open') = close open after (T.unpack t) in T.pack t' : go outer open' after rest
    close open after = \case
      '\\' : c : rest -> let (r, n) = close (if c == '[' then open + 1 else open) after rest in ('\\' : c : r, n)
      ']' : rest
        | open == 0, after -> let (r, n) = close open after rest in ('\\' : ']' : r, n)
        | otherwise -> let (r, n) = close (max 0 (open - 1)) after rest in (']' : r, n)
      c : rest -> let (r, n) = close open after rest in (c : r, n)
      [] -> ([], open)

-- | The parts with no comment of Golem, two percent signs, made of the end of one and the start of the next.
percentsApart :: [ProsePart] -> [ProsePart]
percentsApart = go . filter (\case Prose t -> not (T.null t); Markup _ -> True)
  where
    go = \case
      Prose t : rest@(Prose next : _)
        | Just before <- T.stripSuffix "%" t,
          "%" `T.isPrefixOf` next,
          even (T.length (T.takeWhileEnd (== '\\') before)) ->
            Prose (before <> "\\%") : go rest
      part : rest -> part : go rest
      [] -> []
