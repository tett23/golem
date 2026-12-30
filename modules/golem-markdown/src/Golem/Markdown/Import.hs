{- | Markdown made into a Golem source (root ADR 0607): the tree of
"Golem.Markdown.Parse" written in the notation of Golem, with a warning
for each element that is changed or dropped.
-}
module Golem.Markdown.Import
  ( importMarkdown,
    convertMarkdown,
    convertParts,
    startEscape,
  )
where

import Data.ByteString (ByteString)
import Data.ByteString qualified as BS
import Data.Char (intToDigit, isAscii, isAsciiLower, isAsciiUpper, isDigit)
import Data.Either (rights)
import Data.List (intercalate)
import Data.Map.Strict (Map)
import Data.Map.Strict qualified as Map
import Data.Maybe (catMaybes, fromMaybe)
import Data.Set (Set)
import Data.Set qualified as Set
import Data.Text (Text)
import Data.Text qualified as T
import Data.Text.Encoding qualified as TE
import Golem.Markdown.Inline (isSpaceOrTab, normalizeLabel)
import Golem.Markdown.Math (ProsePart (..), mathCommand, proseWithMath)
import Golem.Markdown.Parse (parseMarkdown)
import Golem.Markdown.Tree
import Golem.Syntax.Diagnostic
import Golem.Syntax.Span (FileId, mkSpan)
import Golem.Unicode.CharClass (CharClass (..), charClass)

{- | The bytes of a Markdown file: the Golem source and the diagnostics.
Bytes that are not UTF-8 are G10001 at the first of them, and no source.
-}
importMarkdown :: FileId -> ByteString -> (Maybe Text, [Diagnostic])
importMarkdown fid bytes = case TE.decodeUtf8' bytes of
  Right t -> let (out, ds) = convertMarkdown fid t in (Just out, ds)
  Left _ ->
    let at = invalidUtf8 bytes
     in (Nothing, [diagnostic "G10001" Error (mkSpan fid at at) "入力を UTF-8 として読めません"])

-- | The offset of the first byte that is not part of a UTF-8 sequence.
invalidUtf8 :: ByteString -> Int
invalidUtf8 bs = go 0
  where
    n = BS.length bs
    at = BS.index bs
    cont i lo hi = i < n && at i >= lo && at i <= hi
    go i
      | i >= n = n
      | b < 0x80 = go (i + 1)
      | b >= 0xC2 && b <= 0xDF = if cont (i + 1) 0x80 0xBF then go (i + 2) else i
      | b == 0xE0 = three 0xA0 0xBF
      | b == 0xED = three 0x80 0x9F
      | b >= 0xE1 && b <= 0xEF = three 0x80 0xBF
      | b == 0xF0 = four 0x90 0xBF
      | b == 0xF4 = four 0x80 0x8F
      | b >= 0xF1 && b <= 0xF3 = four 0x80 0xBF
      | otherwise = i
      where
        b = at i
        three lo hi = if cont (i + 1) lo hi && cont (i + 2) 0x80 0xBF then go (i + 3) else i
        four lo hi = if cont (i + 1) lo hi && cont (i + 2) 0x80 0xBF && cont (i + 3) 0x80 0xBF then go (i + 4) else i

-- ------------------------------------------------------------ the conversion

data Env = Env
  { envFile :: FileId,
    -- | the normalized labels of the footnotes that are written
    envNotes :: Set Text
  }

newtype M a = M (Set Text -> [Diagnostic] -> (a, Set Text, [Diagnostic]))

instance Functor M where
  fmap f (M g) = M (\s d -> let (a, s', d') = g s d in (f a, s', d'))

instance Applicative M where
  pure a = M (\s d -> (a, s, d))
  M f <*> M g = M (\s d -> let (h, s1, d1) = f s d; (a, s2, d2) = g s1 d1 in (h a, s2, d2))

instance Monad M where
  M g >>= k = M (\s d -> let (a, s1, d1) = g s d; M h = k a in h s1 d1)

warn :: Env -> Text -> Offset -> Text -> M ()
warn env code at msg = M (\s d -> ((), s, diagnostic code Warning (mkSpan (envFile env) at at) msg : d))

-- | Whether the footnote was referred to before, and records it.
firstReference :: Text -> M Bool
firstReference label = M (\s d -> (not (Set.member label s), Set.insert label s, d))

{- | The Golem source of a Markdown text, and the warnings of root ADR
0607, in the order of the elements.
-}
convertMarkdown :: FileId -> Text -> (Text, [Diagnostic])
convertMarkdown fid input =
  let (parts, notes, ds) = convertParts fid [Right (parseMarkdown input) :: Either () [Block]]
      ls = intercalate [""] (concat (rights parts) <> notes)
      out = if null ls then "" else T.intercalate "\n" ls <> "\n"
   in (out, ds)

{- | The source of the blocks of one document that other things stand
between: the lines of each block, the lines of each footnote of the
document, in the order of the definitions, and the warnings.
-}
convertParts :: FileId -> [Either a [Block]] -> ([Either a [[Text]]], [[Text]], [Diagnostic])
convertParts fid parts =
  let blocks = concat (rights parts)
      defs = footnoteDefs blocks
      firstDefs = Map.fromListWith (\_ old -> old) [(normalizeLabel l, (o, bs)) | (o, l, bs) <- defs]
      used = referenced firstDefs (mainRefs blocks)
      written = [(normalizeLabel l, bs) | (o, l, bs) <- defs, Set.member (normalizeLabel l) used, fmap fst (Map.lookup (normalizeLabel l) firstDefs) == Just o]
      env = Env fid (Set.fromList (map fst written))
      M run = do
        main <- mapM (either (pure . Left) (fmap (Right . map chunkLines) . convertBlocks env)) parts
        noteChunks <- mapM (noteChunk env) written
        mapM_ (\(o, l, _) -> if Set.member (normalizeLabel l) (envNotes env) && fmap fst (Map.lookup (normalizeLabel l) firstDefs) == Just o then pure () else warn env "G10009" o "どこからも参照されない脚注の定義を落としました") defs
        pure (main, map chunkLines noteChunks)
      ((converted, notes), _, ds) = run Set.empty []
   in (converted, notes, reverse ds)

-- | The footnote definitions anywhere in the document, in order.
footnoteDefs :: [Block] -> [(Offset, Text, [Block])]
footnoteDefs = concatMap $ \case
  FootnoteDef o l bs -> (o, l, bs) : footnoteDefs bs
  BlockQuote _ bs -> footnoteDefs bs
  List _ _ _ items -> concatMap (footnoteDefs . itemBlocks) items
  _ -> []

-- | The labels referred to outside the footnote definitions.
mainRefs :: [Block] -> [Text]
mainRefs = concatMap $ \case
  FootnoteDef {} -> []
  b -> blockRefs b

blockRefs :: Block -> [Text]
blockRefs = \case
  Paragraph _ is -> inlineRefs is
  Heading _ _ is -> inlineRefs is
  BlockQuote _ bs -> mainRefs bs
  List _ _ _ items -> concatMap (mainRefs . itemBlocks) items
  Table _ _ h rows -> concatMap inlineRefs (h <> concat rows)
  _ -> []

inlineRefs :: [Inline] -> [Text]
inlineRefs = concatMap $ \case
  FootnoteRef _ l -> [normalizeLabel l]
  Emph xs -> inlineRefs xs
  Strong xs -> inlineRefs xs
  Strikethrough _ xs -> inlineRefs xs
  Link _ _ xs -> inlineRefs xs
  _ -> []

-- | The labels referred to from the main text, and from the paragraphs of the notes they refer to.
referenced :: Map Text (Offset, [Block]) -> [Text] -> Set Text
referenced defs = go Set.empty
  where
    go seen = \case
      [] -> seen
      l : rest
        | Set.member l seen || not (Map.member l defs) -> go seen rest
        | otherwise ->
            let more = maybe [] (concatMap (\case Paragraph _ is -> inlineRefs is; _ -> []) . snd) (Map.lookup l defs)
             in go (Set.insert l seen) (rest <> more)

-- | A block of the source: its lines, and whether it is a paragraph that can follow a list marker.
data Chunk = Chunk Bool [Text]

chunkLines :: Chunk -> [Text]
chunkLines (Chunk _ ls) = ls

convertBlocks :: Env -> [Block] -> M [Chunk]
convertBlocks env bs = concat <$> mapM (convertBlock env) bs

convertBlock :: Env -> Block -> M [Chunk]
convertBlock env = \case
  Paragraph _ is -> pure <$> paragraphChunk env True is
  Heading _ n is -> do
    ps <- renderInlines env Body (hardAsSoft is)
    pure [Chunk False [T.replicate n "#" <> " " <> lineText (guardLine False ps)]]
  ThematicBreak _ -> pure [Chunk False ["---"]]
  CodeBlock _ info ls -> pure <$> codeChunk env info ls
  HtmlBlock o ls -> do
    warn env "G10004" o "HTML を、文字のまま置きました"
    pure (htmlChunks ls)
  BlockQuote _ bs -> quoteChunks env bs
  List _ kind _ items -> pure <$> listChunk env kind items
  Table _ aligns header rows -> do
    h <- mapM (cell env) header
    rs <- mapM (mapM (cell env)) rows
    let row cs = "|" <> T.concat [" " <> c <> " |" | c <- cs]
        delimiter = "|" <> T.concat [alignText a <> "|" | a <- aligns]
    pure [Chunk False (row h : delimiter : map row rs)]
  FootnoteDef {} -> pure []

alignText :: Alignment -> Text
alignText = \case
  AlignNone -> "---"
  AlignLeft -> ":---"
  AlignCenter -> ":---:"
  AlignRight -> "---:"

cell :: Env -> [Inline] -> M Text
cell env is = do
  ps <- renderInlines env Cell (hardAsSoft is)
  pure (lineText (guardEnds ps))

hardAsSoft :: [Inline] -> [Inline]
hardAsSoft = map (\case HardBreak -> SoftBreak; x -> x)

{- | A paragraph; an image alone in it is a figure where a figure can be
(with @figures@), and its alternative text in a quote and a note.
-}
paragraphChunk :: Env -> Bool -> [Inline] -> M Chunk
paragraphChunk env figures = \case
  [Image _ dest _ desc] | figures -> pure (Chunk False ["@figure " <> argument dest <> " alt=" <> quoted (altText desc)])
  is -> do
    ps <- renderInlines env Body is
    let ls = map (lineText . guardLine True) (splitLines ps)
    pure (Chunk True (zipWith (\k l -> if k < length ls then l <> "\\" else l) [1 :: Int ..] ls))

quoteChunks :: Env -> [Block] -> M [Chunk]
quoteChunks env bs = concat <$> mapM one bs
  where
    one = \case
      Paragraph _ is -> do
        Chunk _ ls <- paragraphChunk env False is
        pure [Chunk False ("@style quote" : ls)]
      BlockQuote o inner -> do
        warn env "G10006" o "入れ子の引用を、一段の引用にしました"
        quoteChunks env inner
      FootnoteDef {} -> pure []
      b -> do
        warn env "G10005" (blockOffset b) "引用の中の段落でないブロックを、引用でないブロックにしました"
        convertBlock env b

listChunk :: Env -> ListKind -> [Item] -> M Chunk
listChunk env kind items = do
  rendered <- mapM item items
  let start = case kind of
        Ordered n _ | n /= 1 -> ["@number " <> T.pack (show n)]
        _ -> []
  pure (Chunk False (start <> concat rendered))
  where
    marker = case kind of
      Bullet _ -> "- "
      Ordered _ _ -> "+ "
    item (Item _ task bs) = do
      chunks <- convertBlocks env bs
      let box = case task of
            Just True -> "☑ "
            Just False -> "☐ "
            Nothing -> ""
          (firstLines, rest) = case chunks of
            Chunk True (l : ls) : more -> (marker <> box <> l : map indent ls, more)
            _ -> ([marker <> box <> "\\ "], chunks)
      pure (firstLines <> concatMap (\c -> "" : map indent (chunkLines c)) rest)
    indent l = if T.null l then l else "  " <> l

codeChunk :: Env -> Maybe Text -> [(Offset, Text)] -> M Chunk
codeChunk env info ls = do
  body <- mapM line ls
  pure (Chunk False (("```" <> lang) : body <> ["```"]))
  where
    lang = case T.words (fromMaybe "" info) of
      w : _ | T.all (\c -> isAscii c && (isAsciiLower c || isAsciiUpper c || isDigit c || c `elem` ("_+-" :: String))) w -> w
      _ -> ""
    line (o, t)
      | "```" `T.isPrefixOf` t = do
          warn env "G10007" o "コードブロックの中の ``` で始まる行の前に、空白を足しました"
          pure (" " <> t)
      | otherwise = pure t

-- | The lines of an HTML block as text: paragraphs split at blank lines, their lines kept by hard breaks.
htmlChunks :: [(Offset, Text)] -> [Chunk]
htmlChunks ls = [Chunk True (paragraph g) | g <- groups (map snd ls), not (null g)]
  where
    groups xs = case break (T.all isSpaceOrTab) xs of
      (g, []) -> [g]
      (g, _ : r) -> g : groups r
    paragraph g =
      let lines' = map (\l -> lineText (guardLine True [PText (escape Body l)])) g
       in zipWith (\k l -> if k < length lines' then l <> "\\" else l) [1 :: Int ..] lines'

{- | The name of a footnote, made of its normalized label alone (root ADR
0854): the label where @\@note@ can have its characters, and the bytes of
its UTF-8 in hexadecimal elsewhere. The two prefixes keep them apart.
-}
noteName :: Text -> Text
noteName label
  | T.all nameChar label = "fn-" <> label
  | otherwise = "fnx-" <> T.pack (concatMap hex (BS.unpack (TE.encodeUtf8 label)))
  where
    nameChar c = isAsciiLower c || isDigit c || c == '-' || c == '_'
    hex byte = let (high, low) = fromIntegral byte `divMod` 16 in [intToDigit high, intToDigit low]

-- | A footnote, by its normalized label.
noteChunk :: Env -> (Text, [Block]) -> M Chunk
noteChunk env (label, bs) = do
  paragraphs <- mapMaybeM body bs
  pure (Chunk False (("@note " <> noteName label) : intercalate [""] (map (map indent . chunkLines) paragraphs)))
  where
    body = \case
      Paragraph _ is -> Just <$> paragraphChunk env False is
      b -> do
        warn env "G10008" (blockOffset b) "脚注の定義の中の段落でないブロックを落としました"
        pure Nothing
    indent l = if T.null l then l else "  " <> l

mapMaybeM :: (a -> M (Maybe b)) -> [a] -> M [b]
mapMaybeM f xs = catMaybes <$> mapM f xs

-- ------------------------------------------------------------ inlines

-- | Where text is written: the body, a prose slot, or a table cell.
data Place = Body | Slot | Cell
  deriving stock (Eq)

-- | Text already escaped, markup of Golem, or a hard break.
data Piece = PText Text | PMark Text | PBreak

renderInlines :: Env -> Place -> [Inline] -> M [Piece]
renderInlines env place is = concat <$> mapM one (rubies (softBreaks (if place == Body then is else hardAsSoft is)))
  where
    one = \case
      RRuby reading base -> slot ("[ruby " <> argument reading <> ": ") <$> renderInlines env Slot base
      RPlain i -> case i of
        Str t -> pure [PText (escape place t)]
        SoftBreak -> pure []
        HardBreak -> pure [PBreak]
        CodeSpan t -> pure (slot "[code: " [PText (escape Slot t)])
        Emph xs -> slot "[italic: " <$> renderInlines env Slot xs
        Strong xs -> slot "[strong: " <$> renderInlines env Slot xs
        Strikethrough o xs -> do
          warn env "G10002" o "取り消し線を、中身の文字だけにしました"
          renderInlines env place xs
        Link dest _ xs -> slot ("[link " <> quoted dest <> ": ") <$> renderInlines env Slot xs
        Autolink dest _ -> pure [PMark ("[link " <> quoted dest <> "]")]
        Image o _ _ desc -> do
          warn env "G10003" o "段落の中の画像を、代替テキストにしました"
          pure [PText (escape place (altText desc))]
        RawHtml o raw -> do
          warn env "G10004" o "HTML を、文字のまま置きました"
          pure [PText (escape place (htmlText raw))]
        FootnoteRef o label
          | Set.member (normalizeLabel label) (envNotes env) -> do
              isFirst <- firstReference (normalizeLabel label)
              if isFirst
                then pure [PMark ("[note " <> noteName (normalizeLabel label) <> "]")]
                else do
                  warn env "G10010" o "同じ脚注の二つめ以降の参照を落としました"
                  pure []
          | otherwise -> pure [PText (escape place ("[^" <> label <> "]"))]
        MathInline t -> pure [PMark (mathCommand t)]
    slot open inner = [PMark open] <> guardEnds inner <> [PMark "]"]

-- | The characters of raw HTML, its line endings as spaces.
htmlText :: Text -> Text
htmlText = T.map (\c -> if c == '\n' then ' ' else c)

-- | An inline, or ruby written in HTML.
data RInline = RPlain Inline | RRuby Text [Inline]

{- | @<ruby>base<rt>reading</rt></ruby>@, with @<rp>@ before and after
@<rt>@ allowed, as ruby; other HTML stays as it is.
-}
rubies :: [Inline] -> [RInline]
rubies = \case
  RawHtml _ open : rest
    | tag open == "<ruby>",
      Just (reading, base, rest') <- ruby rest ->
        RRuby reading base : rubies rest'
  i : rest -> RPlain i : rubies rest
  [] -> []
  where
    tag = T.toLower
    isHtml = \case RawHtml {} -> True; _ -> False
    ruby xs = do
      let (base, r1) = break isHtml xs
      r2 <- parens r1
      r3 <- case r2 of
        RawHtml _ t : r | tag t == "<rt>" -> Just r
        _ -> Nothing
      let (reading, r4) = break isHtml r3
      r5 <- case r4 of
        RawHtml _ t : r | tag t == "</rt>" -> Just r
        _ -> Nothing
      r6 <- parens r5
      case r6 of
        RawHtml _ t : r | tag t == "</ruby>" && not (null base) -> Just (plainText reading, base, r)
        _ -> Nothing
    parens = \case
      RawHtml _ t : r | tag t == "<rp>" ->
        case break isHtml r of
          (_, RawHtml _ t' : r') | tag t' == "</rp>" -> Just r'
          _ -> Nothing
      r -> Just r

{- | A soft break between two characters of Western or Phonetic class is a
space; any other soft break joins the characters around it.
-}
softBreaks :: [Inline] -> [Inline]
softBreaks is = zipWith3 one (Nothing : map lastChar is) is (drop 1 (map firstChar is) <> [Nothing])
  where
    one before i after = case i of
      SoftBreak
        | Just a <- before,
          Just b <- after,
          western a && western b ->
            Str " "
        | otherwise -> Str ""
      _ -> i
    western c = charClass c `elem` [Western, Phonetic]
    lastChar i = let t = plainText [i] in if T.null t then Nothing else Just (T.last t)
    firstChar i = let t = plainText [i] in if T.null t then Nothing else Just (T.head t)

-- | The characters of inlines, without their markup.
plainText :: [Inline] -> Text
plainText = T.concat . map one
  where
    one = \case
      Str t -> t
      SoftBreak -> " "
      HardBreak -> " "
      CodeSpan t -> t
      Emph xs -> plainText xs
      Strong xs -> plainText xs
      Strikethrough _ xs -> plainText xs
      Link _ _ xs -> plainText xs
      Autolink _ t -> t
      Image _ _ _ xs -> plainText xs
      RawHtml _ t -> htmlText t
      FootnoteRef _ _ -> ""
      MathInline t -> "$" <> t <> "$"

-- | The alternative text of an image: its characters, soft breaks resolved.
altText :: [Inline] -> Text
altText = plainText . softBreaks

{- | Escapes the characters that Golem reads as notation in the place:
the backslash, the bracket and the percent sign that a percent sign
follows everywhere; the closing bracket and the bar in a prose slot; the
bar in a cell.
-}
escape :: Place -> Text -> Text
escape place = T.pack . go . T.unpack
  where
    go = \case
      '%' : r@('%' : _) -> '\\' : '%' : go r
      c : r
        | c `elem` ("\\[" :: String) -> '\\' : c : go r
        | place == Slot && c `elem` ("]|" :: String) -> '\\' : c : go r
        | place == Cell && c == '|' -> '\\' : c : go r
        | otherwise -> c : go r
      [] -> []

-- | The lines of the pieces, split at the hard breaks.
splitLines :: [Piece] -> [[Piece]]
splitLines ps = case break (\case PBreak -> True; _ -> False) ps of
  (l, _ : r) -> l : splitLines r
  (l, []) -> [l]

lineText :: [Piece] -> Text
lineText = proseWithMath . map (\case PText t -> Prose t; PMark t -> Markup t; PBreak -> Markup "")

{- | A line of a paragraph: escaped at its start when it would start a
block (with @start@), and at its ends when Golem would drop its spaces.
Every line but the last ends with the backslash of a hard break, which
'paragraphChunk' adds.
-}
guardLine :: Bool -> [Piece] -> [Piece]
guardLine start ps = guardEnds (if start then lineStart (filter nonEmpty ps) else ps)
  where
    nonEmpty = \case PText t -> not (T.null t); _ -> True
    lineStart = \case
      PText t : r -> PText (startEscape t) : r
      r -> r

-- | The start of a line of text, escaped when it would start a block.
startEscape :: Text -> Text
startEscape t
  | t == ":::" = "\\:::"
  | Just (c, _) <- T.uncons t, c `elem` ("#-+=@|>" :: String) = "\\" <> t
  | "```" `T.isPrefixOf` t = "\\" <> t
  | otherwise = t

-- | Escapes a space or tab at the start and at the end, which Golem would drop.
guardEnds :: [Piece] -> [Piece]
guardEnds ps0 = atEnd (atStart (filter nonEmpty ps0))
  where
    nonEmpty = \case PText t -> not (T.null t); _ -> True
    atStart = \case
      PText t : r | Just (c, _) <- T.uncons t, isSpaceOrTab c -> PText ("\\" <> t) : r
      r -> r
    atEnd ps = case reverse ps of
      PText t : r | endsWithSpace t -> reverse (PText (T.init t <> "\\" <> T.takeEnd 1 t) : r)
      _ -> ps
    endsWithSpace t =
      not (T.null t)
        && isSpaceOrTab (T.last t)
        && even (T.length (T.takeWhileEnd (== '\\') (T.init t)))

-- | A string literal of Golem; the closing bracket and the bar escaped too, as in a prose slot.
quoted :: Text -> Text
quoted t = "\"" <> T.concatMap esc (htmlText t) <> "\""
  where
    esc c
      | c `elem` ("\\\"]|" :: String) = T.pack ['\\', c]
      | otherwise = T.singleton c

-- | An argument: a word when it can be one, a string literal otherwise.
argument :: Text -> Text
argument t
  | not (T.null t) && T.all wordChar t = t
  | otherwise = quoted t
  where
    wordChar c = c `notElem` (" \t\n]:|=[\"\\%" :: String)
