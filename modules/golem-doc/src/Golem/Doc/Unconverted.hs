{- | The marks of what an import could not convert (root ADR 0834): how a
mark names its source, the diagnostic and the tag set in its place.

A tag is a character style with a name of Golem that no source can write
and no style.toml can define. What reads the text of inlines finds the
words of the tag in it, so that no output leaves a mark out; the outputs
look for the name of the style only to set the tag as one.
-}
module Golem.Doc.Unconverted
  ( unconvertedName,
    unconvertedCommands,
    commandChar,
    unconvertedMessage,
    unconvertedInline,
    unconvertedAsText,
    unconvertedStyle,
    unconvertedSourceStyle,
    unconvertedInk,
    unconvertedGround,
    unconvertedBracketed,
  )
where

import Data.Char (isAlpha, isAscii, isControl, isSpace)
import Data.List (nub)
import Data.Text (Text)
import Data.Text qualified as T
import Golem.Doc.IR (Inline, InlineF (..))
import Golem.Doc.Plain (inlineTextWith, unconvertedBracketed, unconvertedStyle)
import Golem.Syntax.Span (SrcSpan)

-- | The character style of the name and the source in a tag, which break as a URL does.
unconvertedSourceStyle :: Text
unconvertedSourceStyle = "golem:unconverted-source"

-- | The swatch of the characters of a tag: the white of the paper.
unconvertedInk :: Text
unconvertedInk = "golem:unconverted-ink"

-- | The swatch of the ground of a tag: K100.
unconvertedGround :: Text
unconvertedGround = "golem:unconverted-ground"

{- | How the source of a mark is named, in the diagnostic and in the tag:
the command or the environment it starts with, between backquotes, or else
its kind. The arguments and the rest of the source are not in it.
-}
unconvertedName :: Text -> Text
unconvertedName raw
  | isPreamble raw = "文書の前置き"
  | otherwise = case T.uncons start of
      Just ('\\', rest)
        | Just (name, _) <- beginOf start -> "`\\begin{" <> name <> "}`"
        | Just (c, _) <- T.uncons rest, c `elem` ("[(" :: String) -> "数式"
        | name <- T.takeWhile commandChar rest, not (T.null name) -> "`\\" <> name <> "`"
        | Just (c, _) <- T.uncons rest -> if isSpace c then "`\\ `" else if isControl c then unreadable else "`\\" <> T.singleton c <> "`"
      Just ('$', _) -> "数式"
      Just ('{', rest) | not (T.null rest) -> "波括弧の囲み"
      _
        | "@[" `T.isPrefixOf` start || any (`T.isPrefixOf` start) ["http://", "https://"] -> "埋め込み"
        | ":::" `T.isPrefixOf` start -> "囲みの記法"
        | T.length start <= 1 -> unreadable
        | otherwise -> "読めない記法"
  where
    start = dropComments raw
    unreadable = "読めない文字"

-- | Whether the source is what stands before the document environment: it loads a class.
isPreamble :: Text -> Bool
isPreamble raw = any (`elem` ["documentclass", "documentstyle"]) (commandNames raw)

-- | The source without the spaces and the comments of TeX before it.
dropComments :: Text -> Text
dropComments t = case T.uncons (T.stripStart t) of
  Just ('%', rest) | (_, after) <- T.break (`elem` ("\r\n" :: String)) rest, not (T.null (T.strip after)) -> dropComments after
  _ -> T.stripStart t

-- | The environment a source opens, and what follows it.
beginOf :: Text -> Maybe (Text, Text)
beginOf t = do
  inner <- T.stripPrefix "\\begin{" t
  let (name, rest) = T.span (`notElem` ("{}\\\r\n" :: String)) inner
  after <- T.stripPrefix "}" rest
  if T.null name then Nothing else Just (name, after)

{- | A character of the name of a command: a letter of ASCII, or a character
of Japanese, which pTeX, XeTeX and LuaTeX read as letters.
-}
commandChar :: Char -> Bool
commandChar c
  | isAscii c = isAlpha c
  | otherwise =
      any
        (\(from, to) -> c >= from && c <= to)
        [('\x3005', '\x3007'), ('\x3041', '\x309F'), ('\x30A1', '\x30FA'), ('\x30FC', '\x30FF'), ('\x3400', '\x4DBF'), ('\x4E00', '\x9FFF'), ('\xF900', '\xFAFF'), ('\x20000', '\x3FFFF')]

-- | The names of the commands outside comments, in order, a character command left out.
commandNames :: Text -> [Text]
commandNames t = case T.break (`elem` ("\\%" :: String)) t of
  (_, rest) -> case T.uncons rest of
    Just ('%', after) -> commandNames (T.dropWhile (`notElem` ("\r\n" :: String)) after)
    Just (_, after)
      | (name, more) <- T.span commandChar after, not (T.null name) -> name : commandNames more
      | otherwise -> commandNames (T.drop 1 after)
    Nothing -> []

{- | The commands and the environments in a source, each once, in the order
of the first of each: for the warning of a rest that no grammar reads.
-}
unconvertedCommands :: Text -> [Text]
unconvertedCommands = nub . go
  where
    go t = case T.break (`elem` ("\\%" :: String)) t of
      (_, rest) -> case T.uncons rest of
        Just ('%', after) -> go (T.dropWhile (`notElem` ("\r\n" :: String)) after)
        Just (_, after)
          | Just (name, more) <- beginOf rest -> ("\\begin{" <> name <> "}") : go more
          | (name, more) <- T.span commandChar after,
            not (T.null name) ->
              if name == "end" then go more else ("\\" <> name) : go more
          | otherwise -> go (T.drop 1 after)
        Nothing -> []

-- | The diagnostic of a mark: its name, its source and, of a preamble, the classes and the packages it loads.
unconvertedMessage :: Text -> Maybe Text -> Text
unconvertedMessage raw source =
  "変換できなかった" <> spaced (unconvertedName raw) <> "が残っています" <> sourceText source <> loaded
  where
    spaced n = if "`" `T.isPrefixOf` n then " " <> n <> " " else n
    loaded
      | isPreamble raw,
        parts@(_ : _) <-
          [ label <> T.intercalate "、" names
          | (label, commands) <- [("クラス: ", ["documentclass", "documentstyle", "LoadClass"]), ("パッケージ: ", ["usepackage", "RequirePackage"])],
            names@(_ : _) <- [nub (concatMap (`argumentsOf` raw) commands)]
          ] =
          "。読まなかった" <> T.intercalate "、読まなかった" parts
      | otherwise = ""

-- | The names between the braces of each call of a command outside comments, split at the commas.
argumentsOf :: Text -> Text -> [Text]
argumentsOf command = concatMap call . drop 1 . T.splitOn ("\\" <> command) . T.unlines . map uncommented . T.lines
  where
    call t =
      let after = T.stripStart t
          braces = case T.stripPrefix "[" after of
            Just options -> T.stripStart (T.drop 1 (T.dropWhile (/= ']') options))
            Nothing -> after
       in maybe [] (filter (not . T.null) . map T.strip . T.splitOn "," . T.takeWhile (/= '}')) (T.stripPrefix "{" braces)
    uncommented l = case T.breakOn "%" l of
      (before, rest)
        | T.null rest -> l
        | "\\" `T.isSuffixOf` before -> before <> "%" <> uncommented (T.drop 1 rest)
        | otherwise -> before

sourceText :: Maybe Text -> Text
sourceText = maybe "" (\s -> "（" <> s <> "）")

-- | The tag of a mark, from its source and where it was.
unconvertedInline :: SrcSpan -> Text -> Maybe Text -> Inline
unconvertedInline sp raw source =
  CharStyle sp unconvertedStyle $
    Text sp "未変換："
      : (if "`" `T.isPrefixOf` name then unbroken name else Text sp name)
      : maybe [] (\s -> [Text sp "（", unbroken s, Text sp "）"]) source
  where
    name = unconvertedName raw
    unbroken t = CharStyle sp unconvertedSourceStyle [Text sp t]

{- | Inlines with each tag at any depth as plain text between brackets: for
a heading in the table of contents, the running heads and the bookmarks.
-}
unconvertedAsText :: [InlineF r] -> [InlineF r]
unconvertedAsText = map one
  where
    one :: InlineF r -> InlineF r
    one i = case i of
      CharStyle sp name xs
        | name == unconvertedStyle -> Text sp (inlineTextWith (const "") i)
        | otherwise -> CharStyle sp name (map one xs)
      Color sp name xs -> Color sp name (map one xs)
      Kenten sp shape xs -> Kenten sp shape (map one xs)
      OpenTypeFeatures sp fs fallback xs -> OpenTypeFeatures sp fs fallback (map one xs)
      FontAxes sp name axes xs -> FontAxes sp name axes (map one xs)
      FontFallback sp roles xs -> FontFallback sp roles (map one xs)
      Outlined sp xs -> Outlined sp (map one xs)
      Distribute sp w xs -> Distribute sp w (map one xs)
      Boxed sp b xs -> Boxed sp b (map one xs)
      Link sp u xs -> Link sp u (map one xs)
      Lang sp l xs -> Lang sp l (map one xs)
      Resolved sp k l xs -> Resolved sp k l (map one xs)
      _ -> i
