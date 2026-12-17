{- | The inlines of CommonMark 0.31.2 and the GFM extensions that root ADR
0607 reads: strikethrough, the extended autolinks and the footnote
references. The steps follow the appendix of the CommonMark spec: a
stack of delimiter runs and of brackets, resolved when a bracket closes
and at the end.
-}
module Golem.Markdown.Inline
  ( Src,
    Context (..),
    Destination,
    parseInlines,
    normalizeLabel,
    linkLabel,
    linkDestinationWithSpan,
    linkTitle,
    unescapeText,
    htmlTag,
    isPunctuation,
    isSpaceOrTab,
  )
where

import Data.Char (chr, isAlpha, isAlphaNum, isAscii, isAsciiLower, isAsciiUpper, isDigit, isHexDigit, toLower)
import Data.Char qualified as Char
import Data.List (dropWhileEnd, isPrefixOf)
import Data.Map.Strict (Map)
import Data.Map.Strict qualified as Map
import Data.Maybe (isJust, listToMaybe)
import Data.Sequence (Seq)
import Data.Sequence qualified as Seq
import Data.Set (Set)
import Data.Set qualified as Set
import Data.Text (Text)
import Data.Text qualified as T
import Golem.Markdown.Entities (namedEntity)
import Golem.Markdown.Tree
import Numeric (readHex)

-- | Characters with the byte offsets they came from.
type Src = [(Char, Offset)]

{- | What the inlines of a document can refer to: the link reference
definitions by their normalized labels, and the normalized labels of the
footnote definitions.
-}
type Destination = (Text, Maybe DestinationSpan)

data Context = Context
  { ctxRefs :: Map Text (Destination, Text),
    ctxNotes :: Set Text,
    ctxZennMath :: Bool
  }

data Node
  = NI Inline
  | ND Delim
  | NO Opener

data Delim = Delim
  { dChar :: Char,
    dCount :: Int,
    -- | the length of the run as written, for the rule of three
    dLength :: Int,
    dOpen :: Bool,
    dClose :: Bool,
    dOff :: Offset
  }

data Opener = Opener
  { oImage :: Bool,
    oActive :: Bool,
    oOff :: Offset,
    -- | the characters after the bracket
    oAfter :: Src
  }

-- | The inlines of the content of a paragraph, a heading or a table cell.
parseInlines :: Context -> Src -> [Inline]
parseInlines ctx src =
  emailLinks (resolve (scan ctx Nothing [] (dropWhileEnd (\(c, _) -> isSpaceOrTab c || c == '\n') src)))

str :: Text -> Node
str = NI . Str

-- | Whitespace of CommonMark: the Zs characters, tab, line feed, form feed and carriage return.
isUnicodeSpace :: Char -> Bool
isUnicodeSpace c = c `elem` ("\t\n\f\r" :: String) || Char.generalCategory c == Char.Space

-- | Punctuation of CommonMark 0.31.2: the P and S categories of Unicode.
isPunctuation :: Char -> Bool
isPunctuation c = Char.isPunctuation c || Char.isSymbol c

isSpaceOrTab :: Char -> Bool
isSpaceOrTab c = c == ' ' || c == '\t'

isAsciiPunct :: Char -> Bool
isAsciiPunct c = isAscii c && (Char.isPunctuation c || Char.isSymbol c)

scan :: Context -> Maybe Char -> [Node] -> Src -> [Node]
scan ctx prev acc = \case
  [] -> reverse acc
  s@((c, o) : rest) -> case c of
    '\n' -> scan ctx (Just '\n') (NI SoftBreak : acc) (dropWhile (isSpaceOrTab . fst) rest)
    '\\' -> case rest of
      ('\n', _) : r -> scan ctx (Just '\n') (NI HardBreak : acc) (dropWhile (isSpaceOrTab . fst) r)
      (d, _) : r | isAsciiPunct d -> scan ctx (Just d) (str (T.singleton d) : acc) r
      _ -> scan ctx (Just '\\') (str "\\" : acc) rest
    '`' ->
      let (ticks, r) = span ((== '`') . fst) s
          n = length ticks
       in case codeSpanEnd n r of
            Just (content, r') -> scan ctx (Just '`') (NI (CodeSpan (codeText content)) : acc) r'
            Nothing -> scan ctx (Just '`') (str (T.replicate n "`") : acc) r
    '&' -> case entity (map fst s) of
      Just (t, n) -> scan ctx (Just ';') (str t : acc) (drop n s)
      Nothing -> scan ctx (Just '&') (str "&" : acc) rest
    '<' -> case autolink s of
      Just (node, r) -> scan ctx (Just '>') (NI node : acc) r
      Nothing -> case htmlTag s of
        Just (raw, r) -> scan ctx (Just '>') (NI (RawHtml o (T.pack (map fst raw))) : acc) r
        Nothing -> scan ctx (Just '<') (str "<" : acc) rest
    _ | c `elem` ("*_~" :: String) -> delimiterRun ctx prev acc s
    '[' -> scan ctx (Just '[') (NO (Opener False True o rest) : acc) rest
    '!' | ('[', _) : r <- rest -> scan ctx (Just '[') (NO (Opener True True o r) : acc) r
    ']' -> closeBracket ctx o acc rest
    '$' | ctxZennMath ctx -> case zennMathSpan rest of
      Just (math, r) -> scan ctx (Just '$') (NI (MathInline math) : acc) r
      Nothing -> scan ctx (Just '$') (str "$" : acc) rest
    '$' -> scan ctx (Just '$') (str "$" : acc) rest
    _ -> textRun ctx prev acc s

zennMathSpan :: Src -> Maybe (Text, Src)
zennMathSpan = go []
  where
    go acc = \case
      ('$', _) : r
        | not (null acc) -> Just (T.pack (reverse acc), r)
        | otherwise -> Nothing
      ('\n', _) : _ -> Nothing
      ('\\', _) : (d, _) : r -> go (d : '\\' : acc) r
      (c, _) : r -> go (c : acc) r
      [] -> Nothing

-- | The characters that end a run of text.
special :: Char -> Bool
special c = c `elem` ("\n\\`&<*_~[]!$" :: String)

textRun :: Context -> Maybe Char -> [Node] -> Src -> [Node]
textRun ctx prev0 acc = go [] prev0
  where
    inBracket = any (\case NO _ -> True; _ -> False) acc
    go buf p xs = case xs of
      (c, _) : r
        | special c, not (null buf) || c /= '!' -> finish buf p xs
        | not (null buf) && c `elem` ("wWhHfF" :: String) && not inBracket && isJust (extendedAutolink p xs) -> finish buf p xs
        | null buf && not inBracket && c `elem` ("wWhHfF" :: String), Just (node, r') <- extendedAutolink p xs -> scan ctx (lastOf xs r') (NI node : acc) r'
        | otherwise -> go (c : buf) (Just c) r
      [] -> finish buf p []
    finish buf p xs = case xs of
      ('\n', _) : r ->
        let hard = take 2 buf == "  "
            t = T.pack (reverse (dropWhile isSpaceOrTab buf))
            brk = if hard then HardBreak else SoftBreak
         in scan ctx (Just '\n') (NI brk : [str t | not (T.null t)] <> acc) (dropWhile (isSpaceOrTab . fst) r)
      _ -> scan ctx p (str (T.pack (reverse buf)) : acc) xs
    lastOf xs r' = listToMaybe (reverse (map fst (take (length xs - length r') xs)))

delimiterRun :: Context -> Maybe Char -> [Node] -> Src -> [Node]
delimiterRun ctx prev acc s = case s of
  [] -> reverse acc
  (c, o) : _ ->
    let (run, r) = span ((== c) . fst) s
        n = length run
        next = fst <$> listToMaybe r
        ws = maybe True isUnicodeSpace
        punct = maybe False isPunctuation
        left = not (ws next) && (not (punct next) || ws prev || punct prev)
        right = not (ws prev) && (not (punct prev) || ws next || punct next)
        (canOpen, canClose) = case c of
          '_' -> (left && (not right || punct prev), right && (not left || punct next))
          _ -> (left, right)
        isDelim = case c of
          '~' -> (left || right) && n <= 2
          _ -> canOpen || canClose
        node
          | isDelim = ND (Delim c n n canOpen canClose o)
          | otherwise = str (T.replicate n (T.singleton c))
     in scan ctx (Just c) (node : acc) r

-- | The content of a code span of @n@ backticks and the rest after it.
codeSpanEnd :: Int -> Src -> Maybe (Src, Src)
codeSpanEnd n = go []
  where
    go before xs = case xs of
      [] -> Nothing
      ('`', _) : _ ->
        let (ticks, r) = span ((== '`') . fst) xs
         in if length ticks == n then Just (reverse before, r) else go (reverse ticks <> before) r
      x : r -> go (x : before) r

codeText :: Src -> Text
codeText src =
  let t = T.pack (map ((\c -> if c == '\n' then ' ' else c) . fst) src)
   in if T.length t >= 2 && T.head t == ' ' && T.last t == ' ' && not (T.all (== ' ') t)
        then T.init (T.tail t)
        else t

-- ------------------------------------------------------------ brackets

closeBracket :: Context -> Offset -> [Node] -> Src -> [Node]
closeBracket ctx o acc rest = case break isOpener acc of
  (_, []) -> scan ctx (Just ']') (str "]" : acc) rest
  (inner, NO op : older)
    | not (oActive op) -> scan ctx (Just ']') (str "]" : inner <> (str (bracketText op) : older)) rest
    | otherwise ->
        let raw = takeWhile ((< o) . snd) (oAfter op)
            content = resolve (reverse inner)
            made (dest, destinationSpan) title r =
              let node = if oImage op then ImageAt (oOff op) destinationSpan dest title content else LinkAt destinationSpan dest title content
                  older' = if oImage op then older else map deactivate older
               in scan ctx (Just ']') (NI node : older') r
         in case inlineLink rest >>= \(d, t, r) -> Just (made d t r) of
              Just done -> done
              Nothing -> case referenceLink raw rest of
                Just (d, t, r) -> made d t r
                Nothing
                  | Just ('^', label) <- uncons' (map fst raw),
                    not (null label),
                    Set.member (normalizeLabel (T.pack label)) (ctxNotes ctx) ->
                      scan ctx (Just ']') (NI (FootnoteRef (oOff op) (T.pack label)) : older) rest
                  | otherwise -> scan ctx (Just ']') (str "]" : inner <> (str (bracketText op) : older)) rest
  (_, _) -> scan ctx (Just ']') (str "]" : acc) rest
  where
    isOpener = \case NO _ -> True; _ -> False
    deactivate = \case NO p | not (oImage p) -> NO p {oActive = False}; n -> n
    uncons' = \case (x : xs) -> Just (x, xs); [] -> Nothing
    referenceLink raw r =
      let (label, r') = case r of
            ('[', _) : (']', _) : r2 -> (Just raw, r2)
            ('[', _) : _ | Just (lab, r2) <- linkLabel r -> (Just lab, r2)
            _ -> (Just raw, r)
       in do
            lab <- label
            (d, t) <- Map.lookup (normalizeLabel (T.pack (map fst lab))) (ctxRefs ctx)
            Just (d, t, r')

bracketText :: Opener -> Text
bracketText op = if oImage op then "![" else "["

-- | The destination, the title and the rest after @(dest "title")@.
inlineLink :: Src -> Maybe (Destination, Text, Src)
inlineLink = \case
  ('(', _) : r0 -> do
    let r1 = skipWhitespace r0
    (dest, r2) <- case r1 of
      (')', _) : _ -> Just (("", Nothing), r1)
      _ -> linkDestinationWithSpan r1
    let r3 = skipWhitespace r2
    (title, r4) <-
      if length r3 < length r2
        then case linkTitle r3 of
          Just (t, r) -> Just (t, skipWhitespace r)
          Nothing -> Just ("", r3)
        else Just ("", r3)
    case r4 of
      (')', _) : r5 -> Just (dest, title, r5)
      _ -> Nothing
  _ -> Nothing

-- | Spaces and tabs, at most one line ending, and spaces and tabs.
skipWhitespace :: Src -> Src
skipWhitespace s = case dropWhile (isSpaceOrTab . fst) s of
  ('\n', _) : r -> dropWhile (isSpaceOrTab . fst) r
  r -> r

{- | A link label: its characters between the brackets, at most 999, with
no unescaped bracket, and not only whitespace.
-}
linkLabel :: Src -> Maybe (Src, Src)
linkLabel = \case
  ('[', _) : r -> go (0 :: Int) [] r
  _ -> Nothing
  where
    go n before xs
      | n > 999 = Nothing
      | otherwise = case xs of
          ('\\', a) : (c, b) : r | c `elem` ("[]\\" :: String) -> go (n + 2) ((c, b) : ('\\', a) : before) r
          (']', _) : r
            | all ((`elem` (" \t\n\r" :: String)) . fst) before -> Nothing
            | otherwise -> Just (reverse before, r)
          ('[', _) : _ -> Nothing
          x : r -> go (n + 1) (x : before) r
          [] -> Nothing

-- | Labels match after Unicode case folding and the collapse of whitespace.
normalizeLabel :: Text -> Text
normalizeLabel = T.unwords . T.words . T.toCaseFold

-- | Capture the path before unescaping the destination.
linkDestinationWithSpan :: Src -> Maybe (Destination, Src)
linkDestinationWithSpan = \case
  ('<', _) : r -> pointy [] r
  s -> plain (0 :: Int) [] s
  where
    pointy before = \case
      ('\\', escape) : (c, o) : r | isAsciiPunct c -> pointy ((c, o) : ('\\', escape) : before) r
      ('>', _) : r -> Just (destination (reverse before), r)
      (c, _) : _ | c == '\n' || c == '<' -> Nothing
      x : r -> pointy (x : before) r
      [] -> Nothing
    plain depth before xs = case xs of
      ('\\', o) : (c, o') : r | isAsciiPunct c -> plain depth ((c, o') : ('\\', o) : before) r
      x@('(', _) : r -> plain (depth + 1) (x : before) r
      x@(')', _) : r | depth > 0 -> plain (depth - 1) (x : before) r
      x@(c, _) : r | not (c <= ' ' || c == '\DEL' || c == ')') -> plain depth (x : before) r
      _
        | depth /= 0 || null before -> Nothing
        | otherwise -> Just (destination (reverse before), xs)

-- | The decoded URL and the original range of its path.
destination :: Src -> Destination
destination source = (unescapeText (T.pack (map fst source)), spanOf source)
  where
    spanOf [] = Nothing
    spanOf chars@((_, start) : _) =
      let end = pathEnd start chars
       in if end == start then Nothing else Just (DestinationSpan start end)
    pathEnd end [] = end
    pathEnd _ (('\\', o) : (c, next) : rest)
      | isAsciiPunct c = if delimiter c then o else pathEnd (next + 1) rest
    pathEnd _ chars@(('&', o) : rest)
      | Just (decoded, _) <- entity (map fst chars),
        Just (c, _) <- T.uncons decoded,
        delimiter c =
          o
      | Just (_, n) <- entity (map fst chars),
        Just (_, lastOffset) <- listToMaybe (drop (n - 1) chars) =
          pathEnd (lastOffset + 1) (drop (n - 1) rest)
    pathEnd _ ((c, o) : rest)
      | delimiter c = o
      | otherwise = pathEnd (o + width c) rest
    delimiter c = c == '?' || c == '#'
    width c
      | c < '\x80' = 1
      | c < '\x800' = 2
      | c < '\x10000' = 3
      | otherwise = 4

-- | A link title in double quotes, single quotes or parentheses.
linkTitle :: Src -> Maybe (Text, Src)
linkTitle = \case
  ('"', _) : r -> go '"' [] r
  ('\'', _) : r -> go '\'' [] r
  ('(', _) : r -> go ')' [] r
  _ -> Nothing
  where
    go close before = \case
      ('\\', o) : (c, o') : r | isAsciiPunct c -> go close ((c, o') : ('\\', o) : before) r
      (c, _) : r | c == close -> Just (unescapeText (T.pack (map fst (reverse before))), r)
      ('(', _) : _ | close == ')' -> Nothing
      x : r -> go close (x : before) r
      [] -> Nothing

-- | Backslash escapes and character references undone.
unescapeText :: Text -> Text
unescapeText = T.pack . go . T.unpack
  where
    go = \case
      '\\' : c : r | isAsciiPunct c -> c : go r
      s@('&' : _) | Just (t, n) <- entity s -> T.unpack t <> go (drop n s)
      c : r -> c : go r
      [] -> []

-- | A character reference at the start, its characters and its length.
entity :: String -> Maybe (Text, Int)
entity = \case
  '&' : '#' : x : r
    | x == 'x' || x == 'X' ->
        let ds = takeWhile isHexDigit r
         in if not (null ds) && length ds <= 6 && take 1 (drop (length ds) r) == ";"
              then (\n -> (codePoint n, length ds + 4)) . fst <$> listToMaybe (readHex ds)
              else Nothing
  '&' : '#' : r ->
    let ds = takeWhile isDigit r
     in if not (null ds) && length ds <= 7 && take 1 (drop (length ds) r) == ";"
          then Just (codePoint (read ds), length ds + 3)
          else Nothing
  '&' : r ->
    let name = takeWhile (\c -> isAscii c && isAlphaNum c) r
     in if not (null name) && length name <= 32 && take 1 (drop (length name) r) == ";"
          then (,length name + 2) <$> namedEntity (T.pack name)
          else Nothing
  _ -> Nothing
  where
    codePoint :: Int -> Text
    codePoint n
      | n == 0 || n > 0x10FFFF || (n >= 0xD800 && n <= 0xDFFF) = "\xFFFD"
      | otherwise = T.singleton (chr n)

-- ------------------------------------------------------------ autolinks and HTML

autolink :: Src -> Maybe (Inline, Src)
autolink = \case
  ('<', _) : r ->
    let (body, r') = break ((== '>') . fst) r
        t = map fst body
     in case r' of
          ('>', _) : r''
            | isUri t -> Just (Autolink (T.pack t) (T.pack t), r'')
            | isEmail t -> Just (Autolink ("mailto:" <> T.pack t) (T.pack t), r'')
          _ -> Nothing
  _ -> Nothing
  where
    isUri t =
      let (scheme, r) = break (== ':') t
       in case scheme of
            c : cs ->
              (isAsciiUpper c || isAsciiLower c)
                && length scheme >= 2
                && length scheme <= 32
                && all (\x -> isAscii x && (isAlphaNum x || x `elem` ("+.-" :: String))) cs
                && take 1 r == ":"
                && all (\x -> not (x <= ' ' || x == '<' || x == '>' || x == '\DEL')) (drop 1 r)
            [] -> False
    isEmail t =
      let (local, r) = break (== '@') t
       in not (null local)
            && all (\x -> isAscii x && (isAlphaNum x || x `elem` (".!#$%&'*+/=?^_`{|}~-" :: String))) local
            && case r of
              '@' : domain -> all validLabel (splitOn '.' domain)
              _ -> False
    validLabel [] = False
    validLabel l@(first : _) =
      length l <= 63
        && all (\x -> isAscii x && (isAlphaNum x || x == '-')) l
        && isAlphaNum first
        && isAlphaNum (l !! (length l - 1))

splitOn :: Char -> String -> [String]
splitOn d s = case break (== d) s of
  (a, _ : r) -> a : splitOn d r
  (a, []) -> [a]

{- | An HTML tag of CommonMark at the start: an open tag, a closing tag, a
comment, a processing instruction, a declaration or a CDATA section.
-}
htmlTag :: Src -> Maybe (Src, Src)
htmlTag s = do
  n <- tagLength (map fst s)
  Just (splitAt n s)

tagLength :: String -> Maybe Int
tagLength s = case s of
  '<' : '!' : '-' : '-' : r -> comment r
  '<' : '?' : r -> (+ 2) <$> upTo "?>" r
  '<' : '!' : '[' : 'C' : 'D' : 'A' : 'T' : 'A' : '[' : r -> (+ 9) <$> upTo "]]>" r
  '<' : '!' : c : r | isAsciiUpper c || isAsciiLower c -> (+ 3) <$> upTo ">" r
  '<' : '/' : r -> do
    (name, r1) <- tagName r
    let (sp, r2) = whitespace r1
    case r2 of
      '>' : _ -> Just (2 + length name + sp + 1)
      _ -> Nothing
  '<' : r -> do
    (name, r1) <- tagName r
    n <- attributes r1
    Just (1 + length name + n)
  _ -> Nothing
  where
    comment r
      | ">" `isPrefixOf` r = Just 5
      | "->" `isPrefixOf` r = Just 6
      | otherwise = (+ 4) <$> upTo "-->" r
    upTo end = go 0
      where
        go n xs
          | end `isPrefixOf` xs = Just (n + length end)
          | otherwise = case xs of
              _ : rest -> go (n + 1) rest
              [] -> Nothing

-- | A tag name and the rest.
tagName :: String -> Maybe (String, String)
tagName = \case
  c : r
    | isAsciiUpper c || isAsciiLower c ->
        let (more, r') = span (\x -> isAscii x && (isAlphaNum x || x == '-')) r
         in Just (c : more, r')
  _ -> Nothing

-- | Spaces, tabs and at most one line ending: their length and the rest.
whitespace :: String -> (Int, String)
whitespace s =
  let (a, r) = span isSpaceOrTab s
   in case r of
        '\n' : r' -> let (b, r'') = span isSpaceOrTab r' in (length a + 1 + length b, r'')
        _ -> (length a, r)

-- | The length of the attributes and the end of an open tag.
attributes :: String -> Maybe Int
attributes s =
  let (sp, r) = whitespace s
   in case r of
        '/' : '>' : _ -> Just (sp + 2)
        '>' : _ -> Just (sp + 1)
        c : _ | sp > 0 && (isAsciiUpper c || isAsciiLower c || c == '_' || c == ':') -> do
          let (name, r1) = span (\x -> isAscii x && (isAlphaNum x || x `elem` ("_.:-" :: String))) r
          (vn, r2) <- valueSpec r1
          (\n -> sp + length name + vn + n) <$> attributes r2
        _ -> Nothing
  where
    valueSpec r =
      let (sp1, r1) = whitespace r
       in case r1 of
            '=' : r2 ->
              let (sp2, r3) = whitespace r2
               in case r3 of
                    '"' : r4 -> let (v, r5) = break (== '"') r4 in if null r5 then Nothing else Just (sp1 + 1 + sp2 + length v + 2, drop 1 r5)
                    '\'' : r4 -> let (v, r5) = break (== '\'') r4 in if null r5 then Nothing else Just (sp1 + 1 + sp2 + length v + 2, drop 1 r5)
                    _ ->
                      let v = takeWhile (\x -> x `notElem` (" \t\n\"'=<>`" :: String)) r3
                       in if null v then Nothing else Just (sp1 + 1 + sp2 + length v, drop (length v) r3)
            _ -> Just (0, r)

{- | An extended autolink of GFM at the start: @www.@, @http://@, @https://@
and @ftp://@, after which the previous character allows it.
-}
extendedAutolink :: Maybe Char -> Src -> Maybe (Inline, Src)
extendedAutolink prev s
  | "www." `isPrefixOf` cs && maybe True (\p -> isUnicodeSpace p || p `elem` ("*_~(" :: String)) prev = do
      n <- domainLength cs False
      linkOf "http://" (afterDomain n)
  | Just scheme <- schemeOf,
    maybe True (not . isAlpha) prev = do
      let rest = drop (length scheme) cs
      _ <- case rest of
        c : _ | not (isUnicodeSpace c) && not (isPunctuation c) -> Just ()
        _ -> Nothing
      n <- domainLength rest True
      linkOf "" (afterDomain (length scheme + n))
  | otherwise = Nothing
  where
    cs = map fst s
    schemeOf = listToMaybe [p | p <- ["http://", "https://", "ftp://"], map toLower (take (length p) cs) == p]
    afterDomain n = n + length (takeWhile (\c -> not (isUnicodeSpace c) && c /= '<') (drop n cs))
    linkOf prefix end = do
      let n = trimEnd (take end cs)
      if n == 0
        then Nothing
        else
          let t = T.pack (take n cs)
           in Just (Autolink (prefix <> t) t, drop n s)

{- | The length of a valid domain at the start: segments of characters
that are neither whitespace nor punctuation, hyphens and underscores,
split by periods; no underscore in the last two segments. A short domain
has no period.
-}
domainLength :: String -> Bool -> Maybe Int
domainLength cs short =
  let part = takeWhile (\c -> c == '.' || c == '-' || c == '_' || not (isUnicodeSpace c || isPunctuation c)) cs
      segments = splitOn '.' part
      lastTwo = drop (length segments - 2) segments
      periods = length segments - 1
   in if any (elem '_') lastTwo && periods <= 10
        then Nothing
        else
          if (short || periods > 0) && not (null part)
            then Just (length part)
            else Nothing

-- | The length of an extended autolink without its trailing punctuation (GFM).
trimEnd :: String -> Int
trimEnd cs0 =
  let cs = takeWhile (/= '<') cs0
      opening = length (filter (== '(') cs)
      closing = length (filter (== ')') cs)
   in go (length cs) closing opening cs
  where
    go 0 _ _ _ = 0
    go n closing opening cs = case cs !! (n - 1) of
      ')'
        | closing <= opening -> n
        | otherwise -> go (n - 1) (closing - 1) opening cs
      c | c `elem` ("?!.,:*_~'\"" :: String) -> go (n - 1) closing opening cs
      ';' ->
        let before = reverse (take (n - 1) cs)
            letters = takeWhile (\c -> isAscii c && isAlpha c) before
         in case drop (length letters) before of
              '&' : _ | not (null letters) -> go (n - 2 - length letters) closing opening cs
              _ -> go (n - 1) closing opening cs
      _ -> n

-- | The extended email autolinks of GFM in the text outside links.
emailLinks :: [Inline] -> [Inline]
emailLinks = concatMap $ \case
  Str t -> splitEmails t
  Emph xs -> [Emph (emailLinks xs)]
  Strong xs -> [Strong (emailLinks xs)]
  Strikethrough o xs -> [Strikethrough o (emailLinks xs)]
  other -> [other]

splitEmails :: Text -> [Inline]
splitEmails t = case T.breakOn "@" t of
  (_, rest) | T.null rest -> [Str t]
  (before, rest) ->
    let local = T.takeWhileEnd localChar before
        domainPart = T.takeWhile domainChar (T.drop 1 rest)
        domain = T.dropWhileEnd (== '.') domainPart
        valid =
          not (T.null local)
            && T.isInfixOf "." domain
            && not (T.null (T.takeWhileEnd (/= '.') domain))
            && T.last domain `notElem` ("-_" :: String)
            && not (T.isPrefixOf "." domain)
     in if valid
          then
            let address = local <> "@" <> domain
                pre = T.dropEnd (T.length local) before
                post = T.drop (1 + T.length domain) rest
             in [Str pre | not (T.null pre)] <> [Autolink ("mailto:" <> address) address] <> splitEmails post
          else case splitEmails (T.drop 1 rest) of
            Str r : more -> Str (before <> "@" <> r) : more
            more -> Str (before <> "@") : more
  where
    localChar c = isAscii c && (isAlphaNum c || c `elem` (".-_+" :: String))
    domainChar c = isAscii c && (isAlphaNum c || c `elem` (".-_" :: String))

-- ------------------------------------------------------------ emphasis

-- | Emphasis, strong emphasis and strikethrough resolved; brackets and delimiters left are text.
resolve :: [Node] -> [Inline]
resolve nodes = mergeText (map toInline (foldr (:) [] (emphasis 0 (Seq.fromList nodes))))
  where
    toInline = \case
      NI i -> i
      ND d -> Str (T.replicate (dCount d) (T.singleton (dChar d)))
      NO op -> Str (bracketText op)

emphasis :: Int -> Seq Node -> Seq Node
emphasis i s
  | i >= Seq.length s = s
  | ND c <- Seq.index s i,
    dClose c = case findOpener c (i - 1) of
      Nothing
        | dOpen c -> emphasis (i + 1) s
        | otherwise -> emphasis (i + 1) (Seq.update i (str (T.replicate (dCount c) (T.singleton (dChar c)))) s)
      Just (j, o)
        | dChar c == '~' && dCount o /= dCount c ->
            emphasis (i + 1) (Seq.mapWithIndex (\k n -> if k >= j && k <= i then plain n else n) s)
        | otherwise ->
            let use
                  | dChar c == '~' = dCount c
                  | dCount o >= 2 && dCount c >= 2 = 2
                  | otherwise = 1
                inner = resolveInner (Seq.take (i - j - 1) (Seq.drop (j + 1) s))
                made = case (dChar c, use) of
                  ('~', _) -> Strikethrough (dOff o) inner
                  (_, 2) -> Strong inner
                  _ -> Emph inner
                o' = o {dCount = dCount o - use}
                c' = c {dCount = dCount c - use, dOff = dOff c + use}
                before = Seq.take j s
                after = Seq.drop (i + 1) s
                left = if dCount o' > 0 then Seq.singleton (ND o') else Seq.empty
                right = if dCount c' > 0 then Seq.singleton (ND c') else Seq.empty
                s' = before <> left <> Seq.singleton (NI made) <> right <> after
                next = Seq.length before + Seq.length left + 1
             in emphasis next s'
  | otherwise = emphasis (i + 1) s
  where
    findOpener c k
      | k < 0 = Nothing
      | ND o <- Seq.index s k,
        dChar o == dChar c,
        dOpen o,
        not ((dClose o || dOpen c) && (dLength o + dLength c) `mod` 3 == 0 && not (dLength o `mod` 3 == 0 && dLength c `mod` 3 == 0)) =
          Just (k, o)
      | otherwise = findOpener c (k - 1)
    plain = \case
      ND d -> str (T.replicate (dCount d) (T.singleton (dChar d)))
      n -> n
    resolveInner = mergeText . map (\case NI x -> x; ND d -> Str (T.replicate (dCount d) (T.singleton (dChar d))); NO op -> Str (bracketText op)) . foldr (:) []

mergeText :: [Inline] -> [Inline]
mergeText = \case
  Str a : Str b : r -> mergeText (Str (a <> b) : r)
  Str a : r | T.null a -> mergeText r
  x : r -> x : mergeText r
  [] -> []
