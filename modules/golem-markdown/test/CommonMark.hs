{- | A reader of the part of CommonMark 0.31.2 and GFM that the tests of
the Markdown output read back (root ADR 0606 I3, I4, I6): the kinds of the
blocks, and the characters of the text with its backslash escapes and
character references undone. Emphasis, links and inline HTML are not
parsed into elements: they are kept as their markers, so that a marker the
output did not mean to write is seen. The parser of root ADR 0607 takes
its place once it exists.
-}
module CommonMark
  ( Block (..),
    Inline (..),
    readMarkdown,
    plainText,
  )
where

import Data.Char (chr, isAlpha, isAlphaNum, isAscii, isDigit, isHexDigit, isPunctuation, isSpace, isSymbol)
import Data.List (dropWhileEnd)
import Data.Maybe (isJust, isNothing)
import Data.Text (Text)
import Data.Text qualified as T
import Numeric (readHex)

data Block
  = Para [Inline]
  | Heading Int [Inline]
  | BulletList [[Block]]
  | OrderedList Int [[Block]]
  | -- | the info string and the content, each line ended by a newline
    CodeBlock Text Text
  | ThematicBreak
  | Quote [Block]
  | HtmlBlock Text
  | -- | the cells of the header and of the rows
    Table [[Inline]] [[[Inline]]]
  | FootnoteDef Text [Block]
  deriving stock (Eq, Show)

data Inline
  = Str Text
  | Code Text
  | -- | an unescaped character that can start or end emphasis, strikethrough or an image
    Delim Char
  | HardBreak
  | SoftBreak
  | Html Text
  | LinkOpen
  | LinkClose
  | FootnoteRef Text
  | Autolink Text
  deriving stock (Eq, Show)

-- | The characters of inlines that are only text.
plainText :: [Inline] -> Maybe Text
plainText = fmap T.concat . traverse (\case Str t -> Just t; _ -> Nothing)

readMarkdown :: Text -> [Block]
readMarkdown = blocks . T.lines

indentOf :: Text -> Int
indentOf = T.length . T.takeWhile (== ' ')

isBlank :: Text -> Bool
isBlank = T.all isSpace

stripIndent :: Int -> Text -> Text
stripIndent n l = T.drop (min n (indentOf l)) l

blocks :: [Text] -> [Block]
blocks [] = []
blocks ls@(l : rest)
  | isBlank l = blocks rest
  | indentOf l >= 4 =
      let (code, after) = span (\x -> isBlank x || indentOf x >= 4) ls
          body = dropWhileEnd isBlank code
       in CodeBlock "" (T.concat [stripIndent 4 x <> "\n" | x <- body]) : blocks after
  | Just (ch, n, info) <- fenceOpen l =
      let ind = indentOf l
          (body, after) = break (fenceClose ch n) rest
       in CodeBlock info (T.concat [stripIndent ind x <> "\n" | x <- body]) : blocks (drop 1 after)
  | Just (level, content) <- atxHeading l = Heading level (inlines content) : blocks rest
  | thematicBreak l = ThematicBreak : blocks rest
  | Just (label, first) <- footnoteDef l =
      let (body, after) = indentedBody 4 rest
       in FootnoteDef label (blocks (first : body)) : blocks after
  | Just first <- quoteLine l =
      let (body, after) = quoteBody rest
       in Quote (blocks (first : body)) : blocks after
  | Just _ <- listItem l = list ls
  | htmlStart True l =
      let (body, after) = break isBlank ls
       in HtmlBlock (T.unlines body) : blocks after
  | (next : rows) <- rest,
    Just n <- delimiterRow next,
    length (cells l) == n =
      let (body, after) = break (\x -> isBlank x || interrupts x) rows
       in Table (map inlines (cells l)) [map inlines (take n (cells r <> repeat "")) | r <- body] : blocks after
  | otherwise = paragraph [l] rest

-- | A paragraph of the lines so far, ended by a blank line, a block that interrupts it, or a setext underline.
paragraph :: [Text] -> [Text] -> [Block]
paragraph acc [] = [finish acc]
paragraph acc (l : rest)
  | isBlank l = finish acc : blocks rest
  | Just level <- setext l = Heading level (inlines (joined acc)) : blocks rest
  | interrupts l = finish acc : blocks (l : rest)
  | otherwise = paragraph (l : acc) rest

finish :: [Text] -> Block
finish acc = Para (inlines (joined acc))

joined :: [Text] -> Text
joined acc = T.dropWhileEnd (`elem` [' ', '\t']) (T.intercalate "\n" (map (T.dropWhile (`elem` [' ', '\t'])) (reverse acc)))

-- | Whether a line starts a block that interrupts a paragraph.
interrupts :: Text -> Bool
interrupts l =
  isJust (fenceOpen l)
    || isJust (atxHeading l)
    || thematicBreak l
    || isJust (quoteLine l)
    || htmlStart False l
    || case listItem l of
      Just (Bullet _, _, content) -> not (isBlank content)
      Just (Ordered 1 _, _, content) -> not (isBlank content)
      _ -> False

fenceOpen :: Text -> Maybe (Char, Int, Text)
fenceOpen l
  | indentOf l > 3 = Nothing
  | otherwise =
      let s = T.stripStart l
       in case T.uncons s of
            Just (ch, _)
              | ch `elem` ['`', '~'] ->
                  let n = T.length (T.takeWhile (== ch) s)
                      info = T.strip (T.drop n s)
                   in if n >= 3 && not (ch == '`' && T.any (== '`') info) then Just (ch, n, unescape (T.takeWhile (not . isSpace) info)) else Nothing
            _ -> Nothing

fenceClose :: Char -> Int -> Text -> Bool
fenceClose ch n l =
  indentOf l <= 3
    && let s = T.strip l
        in T.length s >= n && T.all (== ch) s

atxHeading :: Text -> Maybe (Int, Text)
atxHeading l
  | indentOf l > 3 = Nothing
  | otherwise =
      let s = T.stripStart l
          n = T.length (T.takeWhile (== '#') s)
          after = T.drop n s
       in if n >= 1 && n <= 6 && (T.null after || T.head after `elem` [' ', '\t'])
            then Just (n, closing (T.strip after))
            else Nothing
  where
    -- the optional closing sequence: #s after a space, or the whole content
    closing t =
      let body = T.dropWhileEnd (== '#') t
       in if T.null body then "" else if T.last body `elem` [' ', '\t'] && body /= t then T.stripEnd body else t

thematicBreak :: Text -> Bool
thematicBreak l =
  indentOf l <= 3
    && let s = T.filter (`notElem` [' ', '\t']) l
        in T.length s >= 3 && T.all (== T.head s) s && T.head s `elem` ['-', '*', '_']

setext :: Text -> Maybe Int
setext l
  | indentOf l > 3 = Nothing
  | otherwise =
      let s = T.strip l
       in if not (T.null s) && T.all (== '=') s then Just 1 else if not (T.null s) && T.all (== '-') s then Just 2 else Nothing

footnoteDef :: Text -> Maybe (Text, Text)
footnoteDef l
  | indentOf l > 3 = Nothing
  | otherwise = do
      r <- T.stripPrefix "[^" (T.stripStart l)
      let (label, after) = T.breakOn "]:" r
      rest <- T.stripPrefix "]:" after
      if T.null label || T.any (\c -> isSpace c || c == ']') label then Nothing else Just (label, T.stripStart rest)

-- | The lines of a container that are indented by @n@ or are lazy continuations, and the lines after it.
indentedBody :: Int -> [Text] -> ([Text], [Text])
indentedBody n = go [] True
  where
    go acc _ [] = (reverse (dropWhile isBlank acc), [])
    go acc lazy (l : rest)
      | isBlank l = case rest of
          (x : _) | indentOf x >= n -> go ("" : acc) False rest
          _ -> (reverse (dropWhile isBlank acc), l : rest)
      | indentOf l >= n = go (T.drop n l : acc) True rest
      | lazy && not (interrupts l) && isNothing (listItem l) = go (l : acc) True rest
      | otherwise = (reverse (dropWhile isBlank acc), l : rest)

quoteLine :: Text -> Maybe Text
quoteLine l
  | indentOf l > 3 = Nothing
  | otherwise = do
      r <- T.stripPrefix ">" (T.stripStart l)
      pure (fromMaybe' r (T.stripPrefix " " r))
  where
    fromMaybe' d = maybe d id

quoteBody :: [Text] -> ([Text], [Text])
quoteBody = go []
  where
    go acc [] = (reverse acc, [])
    go acc (l : rest)
      | Just x <- quoteLine l = go (x : acc) rest
      | not (isBlank l) && not (interrupts l) = go (l : acc) rest
      | otherwise = (reverse acc, l : rest)

data Marker = Bullet Char | Ordered Int Char
  deriving stock (Eq, Show)

-- | A list item's marker, the column of its content and its first line.
listItem :: Text -> Maybe (Marker, Int, Text)
listItem l
  | indentOf l > 3 = Nothing
  | otherwise =
      let ind = indentOf l
          s = T.drop ind l
       in case T.uncons s of
            Just (c, r) | c `elem` ['-', '+', '*'] -> item ind (Bullet c) 1 r
            _ ->
              let digits = T.takeWhile isDigit s
                  r = T.drop (T.length digits) s
               in case T.uncons r of
                    Just (d, r') | not (T.null digits), T.length digits <= 9, d `elem` ['.', ')'] -> item ind (Ordered (read (T.unpack digits)) d) (T.length digits + 1) r'
                    _ -> Nothing
  where
    item ind marker width r
      | T.null r = Just (marker, ind + width + 1, "")
      | T.head r /= ' ' = Nothing
      | otherwise =
          let spaces = T.length (T.takeWhile (== ' ') r)
              content = T.drop spaces r
           in if isBlank content
                then Just (marker, ind + width + 1, "")
                else
                  if spaces > 4
                    then Just (marker, ind + width + 1, T.drop 1 r)
                    else Just (marker, ind + width + spaces, content)

sameList :: Marker -> Marker -> Bool
sameList (Bullet a) (Bullet b) = a == b
sameList (Ordered _ a) (Ordered _ b) = a == b
sameList _ _ = False

list :: [Text] -> [Block]
list ls = case go Nothing [] ls of
  (Just (Bullet _), items, after) -> BulletList (reverse items) : blocks after
  (Just (Ordered n _), items, after) -> OrderedList n (reverse items) : blocks after
  (Nothing, _, after) -> blocks after
  where
    go first acc [] = (first, acc, [])
    go first acc input@(l : rest) = case listItem l of
      Just (marker, column, content)
        | maybe True (`sameList` marker) first ->
            let (body, after) = indentedBody column rest
                firstMarker = maybe (Just marker) Just first
                after' = dropWhile isBlank after
             in case after' of
                  (x : _) | Just (m, _, _) <- listItem x, maybe True (`sameList` m) firstMarker -> go firstMarker (blocks (content : body) : acc) after'
                  _ -> (firstMarker, blocks (content : body) : acc, after)
      _ -> (first, acc, input)

htmlStart :: Bool -> Text -> Bool
htmlStart canSeven l
  | indentOf l > 3 = False
  | otherwise =
      let s = T.stripStart l
          lower = T.toLower s
       in any (`T.isPrefixOf` lower) ["<script", "<pre", "<style", "<textarea", "<!--", "<?", "<![cdata["]
            || (T.isPrefixOf "<!" s && maybe False (isAlpha . fst) (T.uncons (T.drop 2 s)))
            || blockTag lower
            || (canSeven && completeTagAlone s)
  where
    blockTag lower =
      let name = T.takeWhile isAlphaNum (T.dropWhile (== '/') (T.drop 1 lower))
          after = T.drop (T.length name) (T.dropWhile (== '/') (T.drop 1 lower))
       in T.isPrefixOf "<" lower
            && name `elem` htmlBlockNames
            && (T.null after || T.head after `elem` [' ', '>', '\t'] || T.isPrefixOf "/>" after)
    completeTagAlone s = case tagAt s of
      Just n -> isBlank (T.drop n s)
      Nothing -> False

htmlBlockNames :: [Text]
htmlBlockNames =
  T.words
    "address article aside base basefont blockquote body caption center col colgroup dd details dialog dir div dl dt fieldset figcaption figure footer form frame frameset h1 h2 h3 h4 h5 h6 head header hr html iframe legend li link main menu menuitem nav noframes ol optgroup option p param search section summary table tbody td tfoot th thead title tr track ul"

-- | The length of an open or a closing tag at the start of the text.
tagAt :: Text -> Maybe Int
tagAt s = do
  r <- T.stripPrefix "<" s
  let closing = T.isPrefixOf "/" r
      r' = if closing then T.drop 1 r else r
  (c, _) <- T.uncons r'
  if not (isAlpha c && isAscii c)
    then Nothing
    else
      let body = T.takeWhile (/= '>') r'
       in if T.length body == T.length r' || T.any (== '<') body || T.any (== '\n') body
            then Nothing
            else Just (1 + (if closing then 1 else 0) + T.length body + 1)

delimiterRow :: Text -> Maybe Int
delimiterRow l =
  let cs = cells l
   in if not (null cs) && all delimiterCell cs && T.any (== '-') l then Just (length cs) else Nothing
  where
    delimiterCell c =
      let t = T.strip c
          core = T.dropWhileEnd (== ':') (T.dropWhile (== ':') t)
       in not (T.null core) && T.all (== '-') core && T.length t - T.length core <= 2

-- | The cells of a row of a table, split at the pipes that are not escaped, with an escaped pipe made a pipe.
cells :: Text -> [Text]
cells l =
  let t = T.strip l
      t' = maybe t id (T.stripPrefix "|" t)
      parts = split [] "" (T.unpack t')
      parts' = if not (null parts) && T.null (T.strip (last parts)) && endsWithPipe t' then init parts else parts
   in [T.replace "\\|" "|" (T.strip p) | p <- parts']
  where
    endsWithPipe x = T.isSuffixOf "|" x && not (T.isSuffixOf "\\|" x)
    split acc cur = \case
      [] -> reverse (T.pack (reverse cur) : acc)
      '\\' : c : rest -> split acc (c : '\\' : cur) rest
      '|' : rest -> split (T.pack (reverse cur) : acc) "" rest
      c : rest -> split acc (c : cur) rest

isAsciiPunctuation :: Char -> Bool
isAsciiPunctuation c = isAscii c && (isPunctuation c || isSymbol c)

-- | The text with its backslash escapes and character references undone.
unescape :: Text -> Text
unescape t = maybe t id (plainText (inlines t))

inlines :: Text -> [Inline]
inlines = merge . go . T.unpack
  where
    go = \case
      [] -> []
      '\\' : '\n' : rest -> HardBreak : go (dropWhile (== ' ') rest)
      '\\' : c : rest | isAsciiPunctuation c -> Str (T.singleton c) : go rest
      '`' : rest ->
        let n = 1 + length (takeWhile (== '`') rest)
            after = drop (n - 1) rest
         in case closeCode n after of
              Just (content, rest') -> Code (codeContent (T.pack content)) : go rest'
              Nothing -> Str (T.replicate n "`") : go after
      '&' : rest | Just (c, rest') <- entity rest -> Str (T.singleton c) : go rest'
      '<' : rest
        | Just n <- autolink rest -> Autolink (T.pack (take n rest)) : go (drop (n + 1) rest)
        | Just n <- tagAt (T.pack ('<' : rest)) -> Html (T.pack ('<' : take (n - 1) rest)) : go (drop (n - 1) rest)
      '[' : '^' : rest
        | (label, ']' : rest') <- break (== ']') rest,
          not (null label),
          not (any isSpace label) ->
            FootnoteRef (T.pack label) : go rest'
      '[' : rest -> LinkOpen : go rest
      ']' : rest -> LinkClose : go rest
      c : rest | c `elem` ['*', '_', '~', '!'] -> Delim c : go rest
      ' ' : ' ' : rest | (spaces, '\n' : rest') <- span (== ' ') rest, all (== ' ') spaces -> HardBreak : go (dropWhile (== ' ') rest')
      ' ' : '\n' : rest -> SoftBreak : go (dropWhile (== ' ') rest)
      '\n' : rest -> SoftBreak : go (dropWhile (== ' ') rest)
      c : rest -> Str (T.singleton c) : go rest
    closeCode n s = search "" s
      where
        search _ [] = Nothing
        search acc ('`' : rest) =
          let k = 1 + length (takeWhile (== '`') rest)
           in if k == n then Just (reverse acc, drop (k - 1) rest) else search (replicate k '`' <> acc) (drop (k - 1) rest)
        search acc (c : rest) = search (c : acc) rest
    codeContent t =
      let s = T.replace "\n" " " t
       in if T.length s >= 2 && T.head s == ' ' && T.last s == ' ' && not (T.all (== ' ') s) then T.init (T.tail s) else s
    merge = \case
      Str a : Str b : rest -> merge (Str (a <> b) : rest)
      x : rest -> x : merge rest
      [] -> []

entity :: String -> Maybe (Char, String)
entity s = case break (== ';') s of
  (name, ';' : rest)
    | '#' : x : hex <- name, x `elem` ['x', 'X'], not (null hex), length hex <= 6, all isHexDigit hex, [(v, "")] <- readHex hex -> Just (codePoint v, rest)
    | '#' : dec <- name, not (null dec), length dec <= 7, all isDigit dec -> Just (codePoint (read dec), rest)
    | Just c <- lookup name named -> Just (c, rest)
  _ -> Nothing
  where
    codePoint v = if v == 0 || v > 0x10FFFF then '\xFFFD' else chr v
    named = [("amp", '&'), ("lt", '<'), ("gt", '>'), ("quot", '"'), ("nbsp", '\xA0'), ("apos", '\'')]

-- | The length of the URI of an autolink after its <, up to its >.
autolink :: String -> Maybe Int
autolink s =
  let (scheme, rest) = span (\c -> isAscii c && (isAlphaNum c || c `elem` ['+', '.', '-'])) s
   in case rest of
        ':' : body
          | length scheme >= 2,
            length scheme <= 32,
            maybe False isAlpha (safeHead scheme),
            (uri, '>' : _) <- break (\c -> c == '>' || c == '<' || isSpace c) body ->
              Just (length scheme + 1 + length uri)
        _ -> Nothing
  where
    safeHead = \case
      [] -> Nothing
      c : _ -> Just c
