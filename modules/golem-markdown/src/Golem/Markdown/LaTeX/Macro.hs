{- | The definitions and the calls of the macros of LaTeX that only insert
their arguments (root ADR 0835): how the text of TeX is read piece by piece,
which definitions are read, and what a call becomes. Nothing here runs TeX.
-}
module Golem.Markdown.LaTeX.Macro
  ( -- * Pieces of the text
    Lexeme (..),
    nextLexeme,
    readGroup,
    readOptional,
    skipArgumentSpace,
    readVerb,
    readEnvironmentName,
    textUpTo,
    endsInCommand,
    startsWithLetter,

    -- * Definitions and calls
    Definition (..),
    readDefinition,
    storesArguments,
    Call (..),
    readCall,
    argumentNumbers,

    -- * The commands of the range
    mappedCommands,
    mappedEnvironments,
    opensCondition,
  )
where

import Control.Applicative ((<|>))
import Control.Monad (guard)
import Data.Char (digitToInt, isDigit, isSpace)
import Data.List (sort)
import Data.Maybe (fromMaybe, isJust, isNothing, listToMaybe, mapMaybe)
import Data.Set (Set)
import Data.Set qualified as Set
import Data.Text (Text)
import Data.Text qualified as T
import Data.Text.Foreign (lengthWord8, takeWord8)
import Golem.Doc.Unconverted (commandChar)
import Golem.Syntax.Text (tshow)

-- | A piece of the text: a comment with its newline, a command by its name, a command of one character, a brace, or a run of others.
data Lexeme = Comment | Command !Text | Symbol | OpenBrace | CloseBrace | Plain
  deriving stock (Eq, Show)

-- | The first piece, its text, and what follows. An at sign is a letter where the first argument says so.
nextLexeme :: Bool -> Text -> Maybe (Lexeme, Text, Text)
nextLexeme at t = do
  (c, rest) <- T.uncons t
  pure $ case c of
    '%' -> let after = afterLine rest in (Comment, textUpTo t after, after)
    '\\'
      | T.null name -> let after = T.drop 1 rest in (Symbol, textUpTo t after, after)
      | otherwise -> let after = T.drop (T.length name) rest in (Command name, textUpTo t after, after)
      where
        name = T.takeWhile (\n -> commandChar n || (at && n == '@')) rest
    '{' -> (OpenBrace, "{", rest)
    '}' -> (CloseBrace, "}", rest)
    _ -> let (plain, after) = T.break (`elem` ("%\\{}" :: String)) t in (Plain, plain, after)

-- | What follows the end of the line.
afterLine :: Text -> Text
afterLine t = maybe rest snd (newline rest)
  where
    rest = T.dropWhile (`notElem` ("\r\n" :: String)) t

-- | A newline at the start, and what follows it.
newline :: Text -> Maybe (Text, Text)
newline t = listToMaybe (mapMaybe (\n -> (n,) <$> T.stripPrefix n t) ["\r\n", "\n", "\r"])

-- | The text before a rest of it.
textUpTo :: Text -> Text -> Text
textUpTo whole rest = takeWord8 (fromIntegral (lengthWord8 whole - lengthWord8 rest)) whole

-- | The text of a group in braces, and what follows it.
readGroup :: Text -> Maybe (Text, Text)
readGroup t = do
  inner <- T.stripPrefix "{" t
  close <- closing (0 :: Int) inner
  pure (textUpTo inner close, T.drop 1 close)
  where
    closing depth s =
      let rest = T.dropWhile (`notElem` ("\\%{}" :: String)) s
       in case T.uncons rest of
            Nothing -> Nothing
            Just ('\\', after) -> closing depth (T.drop 1 after)
            Just ('%', after) -> closing depth (afterLine after)
            Just ('{', after) -> closing (depth + 1) after
            Just (_, after)
              | depth == 0 -> Just rest
              | otherwise -> closing (depth - 1) after

-- | The text of an argument in brackets, and what follows it.
readOptional :: Text -> Maybe (Text, Text)
readOptional t = do
  inner <- T.stripPrefix "[" t
  close <- closing inner
  pure (textUpTo inner close, T.drop 1 close)
  where
    closing s =
      let rest = T.dropWhile (`notElem` ("\\%{}[]" :: String)) s
       in case T.uncons rest of
            Just ('\\', after) -> closing (T.drop 1 after)
            Just ('%', after) -> closing (afterLine after)
            Just ('{', _) -> closing . snd =<< readGroup rest
            Just (']', _) -> Just rest
            _ -> Nothing

-- | The text without the spaces, the comments and the one newline that TeX passes over before an argument.
skipArgumentSpace :: Text -> Text
skipArgumentSpace = go False
  where
    go passed t
      | Just after <- T.stripPrefix "%" rest = go passed (afterLine after)
      | not passed, Just (_, after) <- newline rest = go True after
      | otherwise = rest
      where
        rest = T.dropWhile (`elem` (" \t" :: String)) t

-- | What follows a @\\verb@ whose name was read, when it ends on its line.
readVerb :: Text -> Maybe Text
readVerb t = do
  (delimiter, rest) <- T.uncons (fromMaybe t (T.stripPrefix "*" t))
  guard (not (isSpace delimiter))
  let after = T.dropWhile (\c -> c /= delimiter && c `notElem` ("\r\n" :: String)) rest
  (c, end) <- T.uncons after
  guard (c == delimiter)
  pure end

-- | The name after @\\begin@ or @\\end@, and what follows it, as the grammar reads it.
readEnvironmentName :: Text -> Maybe (Text, Text)
readEnvironmentName t = do
  (name, rest) <- T.span (`notElem` ("{}\\\r\n" :: String)) <$> T.stripPrefix "{" t
  after <- T.stripPrefix "}" rest
  guard (not (T.null name))
  pure (name, after)

-- | Whether the text ends in the name of a command, which a letter after it would change.
endsInCommand :: Text -> Bool
endsInCommand t = not (T.null name) && odd (T.length (T.takeWhileEnd (== '\\') (T.dropEnd (T.length name) t)))
  where
    name = T.takeWhileEnd commandChar t

startsWithLetter :: Text -> Bool
startsWithLetter = maybe False (commandChar . fst) . T.uncons

-- ------------------------------------------------------------ definitions

{- | A definition of a command or an environment: its arguments, the default of
the first when it can be left out, its text, the text of the end of an
environment, and why it does more than insert its arguments.
-}
data Definition = Definition
  { defName :: !Text,
    defEnvironment :: !Bool,
    defArguments :: !Int,
    defDefault :: !(Maybe Text),
    defBody :: !Text,
    defEnding :: !Text,
    defProblem :: !(Maybe Text)
  }
  deriving stock (Eq, Show)

{- | The definition that a command starts, its name read already, and what
follows it. The commands that define in another way than the ADR names are
read too, with their problem: a call says why it is not expanded.
-}
readDefinition :: Bool -> Text -> Text -> Maybe (Definition, Text)
readDefinition at word after = case word of
  "newcommand" -> command Nothing
  "renewcommand" -> command Nothing
  "providecommand" -> command Nothing
  "DeclareRobustCommand" -> command other
  "newenvironment" -> environment Nothing
  "renewenvironment" -> environment other
  "def" -> primitive Nothing after
  "gdef" -> primitive other after
  "edef" -> primitive other after
  "xdef" -> primitive other after
  "long" -> do
    (Command "def", _, rest) <- nextLexeme at (skipArgumentSpace after)
    primitive Nothing rest
  "let" -> do
    (name, rest) <- bareName at (skipArgumentSpace after)
    let value = skipArgumentSpace rest
    (_, _, end) <- nextLexeme at (skipArgumentSpace (fromMaybe value (T.stripPrefix "=" value)))
    pure (Definition name False 0 Nothing "" "" other, end)
  _ -> Nothing
  where
    other = Just ("`\\" <> word <> "` で定義されています")
    starless = skipArgumentSpace (fromMaybe after (T.stripPrefix "*" (skipArgumentSpace after)))

    command problem = do
      (name, rest) <- (bracedName =<< readGroup starless) <|> bareName at starless
      (count, dflt, start) <- signature rest
      (body, end) <- readGroup start
      pure (checked (Definition name False count dflt (withoutComments body) "" problem), end)

    environment problem = do
      (name, rest) <- readGroup starless
      guard (not (T.null (T.strip name)))
      (count, dflt, start) <- signature rest
      (body, afterBody) <- readGroup start
      (ending, end) <- readGroup (skipArgumentSpace afterBody)
      pure (checked (Definition (T.strip name) True count dflt (withoutComments body) (withoutComments ending) problem), end)

    primitive problem t = do
      (name, rest) <- bareName at (skipArgumentSpace t)
      let (parameters, start) = parameterText rest
          count = T.length (T.filter (== '#') parameters)
          numbered = T.concat ["#" <> tshow k | k <- [1 .. count]]
          delimited = if T.strip parameters == numbered then Nothing else Just "区切りつきの引数を取ります"
      (body, end) <- readGroup start
      pure (checked (Definition name False count Nothing (withoutComments body) "" (problem <|> delimited)), end)

    bracedName (inner, rest) = do
      (name, end) <- bareName at (T.strip inner)
      guard (T.null end)
      pure (name, rest)

    -- the number of the arguments, the default of the first, and where the text starts
    signature t = case readOptional (skipArgumentSpace t) of
      Nothing -> pure (0, Nothing, skipArgumentSpace t)
      Just (count, rest) -> do
        [digit] <- pure (T.unpack (T.strip count))
        guard (isDigit digit)
        let start = skipArgumentSpace rest
        case readOptional start of
          Just (dflt, end) | digit /= '0' -> pure (digitToInt digit, Just dflt, skipArgumentSpace end)
          _ -> pure (digitToInt digit, Nothing, start)

    checked d = d {defProblem = defProblem d <|> badNumbers d <|> beyondInsertion (defBody d <> defEnding d)}
    badNumbers d
      | all (\k -> k >= 1 && k <= defArguments d) (argumentNumbers (defBody d)), null (argumentNumbers (defEnding d)) = Nothing
      | otherwise = Just "中身の引数の番号が、引数の数と合いません"

-- | The name of a command written as itself, and what follows it.
bareName :: Bool -> Text -> Maybe (Text, Text)
bareName at t = do
  (Command name, _, rest) <- nextLexeme at t
  pure (name, rest)

-- | The numbers after the number signs of a text of a definition; 0 for what is no argument.
argumentNumbers :: Text -> [Int]
argumentNumbers t = case T.uncons (T.dropWhile (`notElem` ("\\#" :: String)) t) of
  Nothing -> []
  Just ('\\', rest) -> argumentNumbers (T.drop 1 rest)
  Just (_, rest) -> case T.uncons rest of
    Just (d, after) | isDigit d -> digitToInt d : argumentNumbers after
    _ -> 0 : argumentNumbers (T.drop 1 rest)

{- | The text of a definition without its comments. TeX reads neither the end
of the line of a comment nor the spaces that start the next.
-}
withoutComments :: Text -> Text
withoutComments = T.concat . go
  where
    go t = case T.break (`elem` ("\\%" :: String)) t of
      (before, rest) -> case T.uncons rest of
        Nothing -> [before]
        Just ('\\', _) -> before : T.take 2 rest : go (T.drop 2 rest)
        Just (_, after) -> before : go (T.dropWhile (`elem` (" \t" :: String)) (afterLine after))

-- | The parameters of a @\\def@ without the comments in them, and what follows them, the group of its text.
parameterText :: Text -> (Text, Text)
parameterText = go []
  where
    go read' t = case T.break (`elem` ("\\%{}" :: String)) t of
      (before, rest) -> case T.uncons rest of
        Just ('\\', _) -> go (T.take 2 rest : before : read') (T.drop 2 rest)
        Just ('%', after) -> go (before : read') (T.dropWhile (`elem` (" \t" :: String)) (afterLine after))
        _ -> (T.concat (reverse (before : read')), rest)

-- | Why a text of a definition does more than insert its arguments.
beyondInsertion :: Text -> Maybe Text
beyondInsertion = listToMaybe . mapMaybe problem . commandsOf
  where
    problem name
      | T.any (== '@') name = Just ("内部の命令 " <> shown <> " を使います")
      | opensCondition name || name `elem` ["else", "fi", "or", "unless", "ifthenelse", "loop", "repeat"] = Just ("条件分岐か繰り返しの " <> shown <> " を使います")
      | name `elem` ["csname", "endcsname", "expandafter", "noexpand", "string", "catcode", "advance", "multiply", "divide", "ExplSyntaxOn", "directlua"] = Just (shown <> " を使います")
      | name `elem` ["hbox", "vbox", "vtop", "vcenter", "setbox", "box", "copy", "unhbox", "unvbox", "halign", "valign"] = Just ("箱の命令 " <> shown <> " を使います")
      | name `elem` definers = Just ("中身に別の定義 " <> shown <> " があります")
      | otherwise = Nothing
      where
        shown = "`\\" <> name <> "`"
    definers = ["newcommand", "renewcommand", "providecommand", "DeclareRobustCommand", "newenvironment", "renewenvironment", "def", "gdef", "edef", "xdef", "let", "futurelet", "global", "long", "newif"]

-- | The names of the commands in a text, an at sign being a letter.
commandsOf :: Text -> [Text]
commandsOf t = case nextLexeme True t of
  Nothing -> []
  Just (Command name, _, rest) -> name : commandsOf rest
  Just (_, _, rest) -> commandsOf rest

-- | Whether a command starts a condition that @\\fi@ ends.
opensCondition :: Text -> Bool
opensCondition name = "if" `T.isPrefixOf` name && name `notElem` ["iff", "ifthenelse"]

{- | Whether a definition only stores each of its arguments under a name, as
@\\def\\supervisor#1{\\gdef\\\@supervisor{#1}}@ does.
-}
storesArguments :: Definition -> Bool
storesArguments d = not (defEnvironment d) && isNothing (defDefault d) && defArguments d > 0 && maybe False ((== [1 .. defArguments d]) . sort) (stored (defBody d))
  where
    stored t
      | T.null start = Just []
      | otherwise = do
          (Command word, _, rest) <- nextLexeme True start
          if word `elem` ["long", "global"]
            then stored rest
            else do
              (inner, end) <- readDefinition True (if word == "gdef" then "def" else word) rest
              guard (word `elem` ["def", "gdef", "newcommand", "renewcommand"] && defArguments inner == 0)
              [k] <- pure (argumentNumbers (defBody inner))
              guard (T.strip (defBody inner) == "#" <> tshow k)
              (k :) <$> stored end
      where
        start = T.dropWhile isSpace t

-- ------------------------------------------------------------ calls

-- | A call read to its end: the arguments, whether the default was taken, the text it becomes, and what follows it.
data Call = Call
  { callArguments :: ![Text],
    callTookDefault :: !Bool,
    callText :: !Text,
    callRest :: !Text
  }

{- | The call of a definition, its name read already. An argument without
braces is not read: such a call stays as it is.
-}
readCall :: Definition -> Text -> Maybe Call
readCall d after = do
  (firsts, rest) <- pure $ case defDefault d of
    Nothing -> ([], after)
    Just dflt -> case readOptional (skipArgumentSpace after) of
      Just (value, end) -> ([value], end)
      Nothing -> ([dflt], after)
  (others, end) <- groups (defArguments d - length firsts) rest
  let arguments = firsts <> others
  pure (Call arguments (isJust (defDefault d) && lengthWord8 rest == lengthWord8 after) (substitute arguments (defBody d)) end)
  where
    groups :: Int -> Text -> Maybe ([Text], Text)
    groups n t
      | n <= 0 = Just ([], t)
      | otherwise = do
          (value, rest) <- readGroup (skipArgumentSpace t)
          (more, end) <- groups (n - 1) rest
          pure (value : more, end)

{- | The text of a definition with its arguments in place, a space put where a
letter would lengthen the name of a command before it.
-}
substitute :: [Text] -> Text -> Text
substitute arguments = T.concat . glued "" . go
  where
    go t = case T.break (`elem` ("\\#" :: String)) t of
      (before, rest) -> case T.uncons rest of
        Nothing -> [before]
        Just ('\\', after)
          | T.null name -> before : T.take 2 rest : go (T.drop 2 rest)
          | otherwise -> before : ("\\" <> name) : go (T.drop (T.length name) after)
          where
            name = T.takeWhile commandChar after
        Just (_, after) -> case T.uncons after of
          Just (d, end) | isDigit d, value : _ <- drop (digitToInt d - 1) arguments -> before : value : go end
          _ -> before : "#" : go after
    glued before = \case
      [] -> []
      t : rest
        | T.null t -> glued before rest
        | endsInCommand before && startsWithLetter t -> " " : t : glued t rest
        | otherwise -> t : glued t rest

-- ------------------------------------------------------------ the range

{- | The commands that the table of the range decides (root ADR 0835): they are
written as the table says though a file defines them again.
-}
mappedCommands :: Set Text
mappedCommands =
  Set.fromList $
    -- written in the notation of Golem
    ["chapter", "section", "subsection", "subsubsection", "label", "ref", "cite", "bibliography", "includegraphics", "caption", "item", "footnote", "emph", "textit", "textbf", "verb", "url", "href", "LaTeX", "ruby", "input", "include", "tableofcontents", "newpage", "clearpage", "begin", "end"]
      -- left out with a warning
      <> ["centering", "hline", "toprule", "midrule", "bottomrule", "linewidth", "noindent", "bibliographystyle", "pagestyle", "thispagestyle", "pagenumbering"]
      -- values and definitions
      <> ["title", "author", "date", "newcommand", "renewcommand", "providecommand", "newenvironment", "def", "newtheorem"]
      -- marks
      <> ["maketitle", "listoffigures", "listoftables", "setcounter", "vspace", "addcontentsline", "appendix", "frontmatter", "mainmatter"]

mappedEnvironments :: Set Text
mappedEnvironments = Set.fromList ["document", "figure", "table", "tabular", "itemize", "enumerate", "description", "verbatim", "center", "flushright", "equation", "equation*", "align", "align*", "gather", "gather*", "multline", "multline*", "tikzpicture", "tikzcd", "axis"]
