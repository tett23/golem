{- | The blocks of CommonMark 0.31.2 and of the GFM extensions that root
ADR 0607 reads (tables, task list items, footnote definitions), parsed
line by line as the spec's appendix describes: each line first continues
the open blocks it matches, then may open new ones, then is added to the
innermost block. The inlines are parsed after the last line, when every
link reference definition is known.
-}
module Golem.Markdown.Parse
  ( parseMarkdown,
    parseMarkdownLines,
    footnoteLabels,
    parseLinkDestinations,
  )
where

import Data.Bifunctor qualified as Bifunctor
import Data.Char (isAscii, isAsciiLower, isAsciiUpper, isDigit, toLower)
import Data.List (dropWhileEnd, isInfixOf, isPrefixOf)
import Data.Map.Strict (Map)
import Data.Map.Strict qualified as Map
import Data.Maybe (isJust)
import Data.Set (Set)
import Data.Set qualified as Set
import Data.Text (Text)
import Data.Text qualified as T
import Data.Text.Foreign qualified as TF
import Golem.Markdown.Inline
import Golem.Markdown.Tree

-- | The blocks of a Markdown document (CommonMark + GFM).
parseMarkdown :: Text -> [Block]
parseMarkdown = parseLines False Set.empty . inputLines

{- | The blocks of some lines of a Zenn document, each with its offset in the
document: the offsets of the blocks are those of the document. The labels
are the normalized ones of the footnotes defined in the other lines.
-}
parseMarkdownLines :: Set Text -> [(Offset, Text)] -> [Block]
parseMarkdownLines labels = parseLines True labels . concatMap line
  where
    line (o, t)
      | T.null t = [Ln 0 [] o True]
      | otherwise = [l {lnRest = map (Bifunctor.second (+ o)) (lnRest l), lnEnd = lnEnd l + o} | l <- inputLines t]

parseLines :: Bool -> Set Text -> [Ln] -> [Block]
parseLines zennMath labels input =
  let s = closeAll (foldl processLine (S [Open KDocument 0 0 [] False] Map.empty 0) input)
      raw = case sStack s of
        [root] -> [b | DBlock b <- map dNode (reverse (oKids root))]
        _ -> []
      notes = labels <> Set.fromList (concatMap footnoteLabels raw)
      ctx = Context (sRefs s) notes zennMath
   in map (fmap (parseInlines ctx)) raw

{- | The local source positions of links and images, including reference definitions
that the document actually uses. One definition is returned once.
-}
parseLinkDestinations :: Text -> [(DestinationSpan, Text)]
parseLinkDestinations input = Map.toAscList (Map.fromList (map (Bifunctor.first tableEscape) (concatMap (foldMap (concatMap visit)) (parseMarkdown input))))
  where
    -- A table cell drops the backslash of an escaped pipe before its inlines
    -- are read; that backslash is still the source of the path (root ADR 0687).
    tableEscape range@(DestinationSpan start end)
      | "\\" `T.isSuffixOf` TF.takeWord8 (fromIntegral start) input,
        "|" `T.isPrefixOf` TF.dropWord8 (fromIntegral start) input =
          DestinationSpan (start - 1) end
      | otherwise = range
    visit = \case
      LinkAt span' url _ xs -> [(range, url) | Just range <- [span']] <> concatMap visit xs
      ImageAt _ span' url _ xs -> [(range, url) | Just range <- [span']] <> concatMap visit xs
      Emph xs -> concatMap visit xs
      Strong xs -> concatMap visit xs
      Strikethrough _ xs -> concatMap visit xs
      _ -> []

footnoteLabels :: BlockOf a -> [Text]
footnoteLabels = \case
  FootnoteDef _ l bs -> normalizeLabel l : concatMap footnoteLabels bs
  BlockQuote _ bs -> concatMap footnoteLabels bs
  List _ _ _ items -> concatMap (concatMap footnoteLabels . itemBlocks) items
  _ -> []

utf8Width :: Char -> Int
utf8Width c
  | fromEnum c < 0x80 = 1
  | fromEnum c < 0x800 = 2
  | fromEnum c < 0x10000 = 3
  | otherwise = 4

-- ------------------------------------------------------------ lines

data Ln = Ln
  { lnCol :: !Int,
    lnRest :: Src,
    -- | the offset of the line ending, or of the end of the input
    lnEnd :: !Offset,
    lnEmpty :: !Bool
  }

{- | The lines of the input: a line ends at LF, CR LF or CR; NUL is
U+FFFD; a byte order mark at the start is dropped.
-}
inputLines :: Text -> [Ln]
inputLines t0 =
  let (t, start) = if T.isPrefixOf "\xFEFF" t0 then (T.drop 1 t0, 3) else (t0, 0)
   in split (map (\(c, o) -> (if c == '\0' then '\xFFFD' else c, o)) (charOffsets start t))
  where
    split [] = []
    split cs =
      let (line, rest) = break ((`elem` ("\r\n" :: String)) . fst) cs
          end = case rest of
            (_, o) : _ -> o
            [] -> case reverse cs of
              (c, o) : _ -> o + utf8Width c
              [] -> 0
          next = case rest of
            ('\r', _) : ('\n', _) : r -> r
            _ : r -> r
            [] -> []
          ln = Ln 0 line end (null line)
       in if null rest then [ln] else ln : split next

charOffsets :: Int -> Text -> Src
charOffsets start t = let cs = T.unpack t in zip cs (scanl (+) start (map utf8Width cs))

-- | The columns of the spaces and tabs at the start, the rest, and whether it is blank.
firstNonspace :: Ln -> (Int, Src, Bool)
firstNonspace ln = go (lnCol ln) (lnRest ln)
  where
    go col = \case
      (' ', _) : r -> go (col + 1) r
      ('\t', _) : r -> go (col + 4 - col `mod` 4) r
      r -> (col - lnCol ln, r, null r)

-- | Advances by columns; a tab partly consumed leaves spaces for the rest of its columns.
advanceCols :: Int -> Ln -> Ln
advanceCols n ln
  | n <= 0 = ln
  | otherwise = case lnRest ln of
      ('\t', o) : r ->
        let w = 4 - lnCol ln `mod` 4
         in if w <= n
              then advanceCols (n - w) ln {lnCol = lnCol ln + w, lnRest = r}
              else ln {lnCol = lnCol ln + n, lnRest = replicate (w - n) (' ', o) <> r}
      _ : r -> advanceCols (n - 1) ln {lnCol = lnCol ln + 1, lnRest = r}
      [] -> ln

advanceChars :: Int -> Ln -> Ln
advanceChars n ln
  | n <= 0 = ln
  | otherwise = case lnRest ln of
      ('\t', _) : r -> advanceChars (n - 1) ln {lnCol = lnCol ln + 4 - lnCol ln `mod` 4, lnRest = r}
      _ : r -> advanceChars (n - 1) ln {lnCol = lnCol ln + 1, lnRest = r}
      [] -> ln

toNonspace :: Ln -> Ln
toNonspace ln = advanceChars (length (takeWhile (isSpaceOrTab . fst) (lnRest ln))) ln

lineOffset :: Ln -> Offset
lineOffset ln = case lnRest ln of
  (_, o) : _ -> o
  [] -> lnEnd ln

-- ------------------------------------------------------------ open blocks

data ListData = ListData
  { ldKind :: ListKind,
    ldMarkerOffset :: Int,
    ldPadding :: Int
  }

data Kind
  = KDocument
  | KQuote
  | KList ListData
  | -- | whether it had content that was all link reference definitions
    KItem ListData Bool
  | KFootnote Text
  | -- | the lines, last first, each ended by its newline; whether a table was tried
    KParagraph [Src] Bool
  | -- | the fence character, its length, its indentation, the info string, the lines last first
    KFenced Char Int Int Text [(Offset, Text)]
  | KIndented [(Offset, Text)]
  | KHtml Int [(Offset, Text)]
  | -- | the alignments, the header cells and the rows last first
    KTable [Alignment] [Src] [[Src]]

data Open = Open
  { oKind :: Kind,
    oOff :: Offset,
    oLine :: Int,
    -- | the closed children, last first
    oKids :: [Done],
    oBlank :: Bool
  }

data DoneNode = DBlock (BlockOf Src) | DItem (ItemOf Src)

data Done = Done
  { dNode :: DoneNode,
    -- | whether its last line was blank
    dBlank :: Bool,
    -- | whether it ends with a blank line, looking into the last child of lists and items
    dEnds :: Bool,
    -- | whether 'dEnds' comes from a child
    dDescends :: Bool,
    -- | 'dEnds' of the children of an item
    dKidEnds :: [Bool]
  }

data S = S
  { sStack :: [Open],
    sRefs :: Map Text (Destination, Text),
    sLine :: Int
  }

markBlank :: Done -> Done
markBlank d = d {dBlank = True, dEnds = dDescends d && dEnds d || not (dDescends d)}

-- | Closes the innermost open block into its parent.
closeTip :: S -> S
closeTip s = case sStack s of
  o : p : rest ->
    let (done, refs) = close (sRefs s) o
        p' = case done of
          Just d -> p {oKids = d : oKids p}
          Nothing -> case oKind p of
            KItem ld _ | isParagraph o -> p {oKind = KItem ld True}
            _ -> p
     in s {sStack = p' : rest, sRefs = refs}
  _ -> s

closeAll :: S -> S
closeAll s = if length (sStack s) > 1 then closeAll (closeTip s) else s

isParagraph :: Open -> Bool
isParagraph o = case oKind o of KParagraph _ _ -> True; _ -> False

leaf :: BlockOf Src -> Bool -> Done
leaf b blank = Done (DBlock b) blank blank False []

close :: Map Text (Destination, Text) -> Open -> (Maybe Done, Map Text (Destination, Text))
close refs o = case oKind o of
  KDocument -> (Nothing, refs)
  KQuote -> (Just (leaf (BlockQuote (oOff o) (kidBlocks o)) (oBlank o)), refs)
  KFootnote label -> (Just (leaf (FootnoteDef (oOff o) label (kidBlocks o)) (oBlank o)), refs)
  KParagraph ls _ ->
    let (refs', content) = resolveRefs refs (concat (reverse ls))
     in if all (asciiSpace . fst) content
          then (Nothing, refs')
          else (Just (leaf (Paragraph (startOf content) content) (oBlank o)), refs')
  KFenced _ _ _ info ls -> (Just (leaf (CodeBlock (oOff o) (Just info) (reverse ls)) (oBlank o)), refs)
  KIndented ls ->
    let kept = reverse (dropWhile (T.all isSpaceOrTab . snd) ls)
     in (Just (leaf (CodeBlock (oOff o) Nothing kept) (oBlank o)), refs)
  KHtml _ ls -> (Just (leaf (HtmlBlock (oOff o) (reverse ls)) (oBlank o)), refs)
  KTable aligns header rows -> (Just (leaf (Table (oOff o) aligns header (reverse rows)) (oBlank o)), refs)
  KItem _ _ ->
    let kids = reverse (oKids o)
        (task, blocks) = taskOf [b | DBlock b <- map dNode kids]
        ends = case kids of
          [] -> oBlank o
          _ -> dEnds (last kids)
     in (Just (Done (DItem (Item (oOff o) task blocks)) (oBlank o) ends (not (null kids)) (map dEnds kids)), refs)
  KList ld ->
    let items = reverse (oKids o)
        n = length items
        loose =
          or
            [ (dBlank item && k < n)
                || or [(k < n || j < length (dKidEnds item)) && e | (j, e) <- zip [1 :: Int ..] (dKidEnds item)]
            | (k, item) <- zip [1 ..] items
            ]
        ends = case items of
          [] -> oBlank o
          _ -> dEnds (last items)
     in (Just (Done (DBlock (List (oOff o) (ldKind ld) (not loose) [i | DItem i <- map dNode items])) (oBlank o) ends (not (null items)) []), refs)
  where
    kidBlocks p = [b | DBlock b <- map dNode (reverse (oKids p))]
    startOf = \case
      (_, off) : _ -> off
      [] -> oOff o

-- | The task list marker of GFM at the start of the first paragraph of an item.
taskOf :: [BlockOf Src] -> (Maybe Bool, [BlockOf Src])
taskOf = \case
  Paragraph o (('[', _) : (m, _) : (']', _) : (c, _) : rest) : more
    | m `elem` (" xX" :: String),
      isSpaceOrTab c ->
        let content = dropWhile (isSpaceOrTab . fst) rest
         in (Just (m /= ' '), Paragraph (maybe o snd (safeHead content)) content : more)
  bs -> (Nothing, bs)
  where
    safeHead = \case x : _ -> Just x; [] -> Nothing

-- | Link reference definitions at the start of the content of a paragraph.
resolveRefs :: Map Text (Destination, Text) -> Src -> (Map Text (Destination, Text), Src)
resolveRefs refs content = case refDef content of
  Just ((label, dest, title), rest) ->
    resolveRefs (Map.insertWith (\_ old -> old) (normalizeLabel label) (dest, title) refs) rest
  Nothing -> (refs, content)

refDef :: Src -> Maybe ((Text, Destination, Text), Src)
refDef s = do
  (lab, r1) <- linkLabel s
  r2 <- case r1 of
    (':', _) : r -> Just r
    _ -> Nothing
  let r3 = skipWs r2
  (dest, r4) <- case r3 of
    ('<', _) : _ -> linkDestinationWithSpan r3
    _ -> linkDestinationWithSpan r3
  let label = T.pack (map fst lab)
      r5 = skipWs r4
      titled
        | length r5 < length r4 = do
            (t, r6) <- linkTitle r5
            r7 <- lineEnd r6
            Just (t, r7)
        | otherwise = Nothing
  case titled of
    Just (t, r) -> Just ((label, dest, t), r)
    Nothing -> do
      r <- lineEnd r4
      Just ((label, dest, ""), r)
  where
    skipWs x = case dropWhile (isSpaceOrTab . fst) x of
      ('\n', _) : r -> dropWhile (isSpaceOrTab . fst) r
      r -> r
    lineEnd x = case dropWhile (isSpaceOrTab . fst) x of
      [] -> Just []
      ('\n', _) : r -> Just r
      _ -> Nothing

-- ------------------------------------------------------------ one line

data Match = Matched Int Bool Ln | FenceClosed

processLine :: S -> Ln -> S
processLine s0 ln0 =
  let s = s0 {sLine = sLine s0 + 1}
      path = reverse (sStack s)
   in case matchOpen path ln0 of
        FenceClosed -> closeTip s
        Matched k allMatched ln1 -> openNew s (length path - k) allMatched ln1

matchOpen :: [Open] -> Ln -> Match
matchOpen path = go 1 (drop 1 path)
  where
    go k [] l = Matched k True l
    go k (o : more) l = case continues o (not (null more)) l of
      Fail -> Matched k False l
      Ok l' -> go (k + 1) more l'
      Closes -> FenceClosed

data Cont = Ok Ln | Fail | Closes

continues :: Open -> Bool -> Ln -> Cont
continues o openChild ln =
  let (ind, rest, blank) = firstNonspace ln
   in case oKind o of
        KDocument -> Ok ln
        KQuote -> case rest of
          ('>', _) : _ | ind <= 3 -> Ok (optionalSpace (advanceCols (ind + 1) ln))
          _ -> Fail
        KList _ -> Ok ln
        KItem ld hadContent
          | ind >= ldMarkerOffset ld + ldPadding ld -> Ok (advanceCols (ldMarkerOffset ld + ldPadding ld) ln)
          | blank && (not (null (oKids o)) || openChild || hadContent) -> Ok (toNonspace ln)
          | otherwise -> Fail
        KFootnote _
          | ind >= 4 -> Ok (advanceCols 4 ln)
          | lnEmpty ln -> Ok ln
          | otherwise -> Fail
        KFenced c n foff _ _
          | ind <= 3, closingFence c n (map fst rest) -> Closes
          | otherwise -> Ok (skipFenceIndent foff ln)
        KIndented _
          | ind >= 4 -> Ok (advanceCols 4 ln)
          | blank -> Ok (toNonspace ln)
          | otherwise -> Fail
        KHtml t _
          | t <= 5 -> Ok ln
          | blank -> Fail
          | otherwise -> Ok ln
        KParagraph _ _ -> if blank then Fail else Ok ln
        KTable {} -> if isJust (rowCells rest) && not blank then Ok ln else Fail
  where
    skipFenceIndent i l
      | i > 0, (c, _) : _ <- lnRest l, isSpaceOrTab c = skipFenceIndent (i - 1) (advanceCols 1 l)
      | otherwise = l

optionalSpace :: Ln -> Ln
optionalSpace l = case lnRest l of
  (c, _) : _ | isSpaceOrTab c -> advanceCols 1 l
  _ -> l

closingFence :: Char -> Int -> String -> Bool
closingFence c n s =
  let (run, r) = span (== c) s
   in length run >= n && all isSpaceOrTab r

{- | Opens the blocks that start on the line, then adds what remains of it.
@unmatched@ is how many open blocks, from the innermost, the line did not
continue.
-}
openNew :: S -> Int -> Bool -> Ln -> S
openNew s unmatched allMatched ln0 =
  let maybeLazy = case sStack s of
        o : _ -> isParagraph o
        [] -> False
   in loop s unmatched ln0 maybeLazy False
  where
    container st u = sStack st !! u
    loop st u ln lazyFirst opened =
      let c = container st u
          (ind, rest, _) = firstNonspace ln
          indented = ind >= 4
          contKind = oKind c
          first = map fst rest
          start = case rest of
            (_, o) : _ -> o
            [] -> lnEnd ln
          stopsHere = case contKind of
            KFenced {} -> True
            KIndented _ -> True
            KHtml _ _ -> True
            _ -> False
          push kind st' = closeUnmatched st' u `addChild` Open kind start (sLine st) [] False
       in if stopsHere
            then addText st u ln opened
            else case () of
              _
                | not indented,
                  ('>', _) : _ <- rest ->
                    let ln' = optionalSpace (advanceChars (length (takeWhile (isSpaceOrTab . fst) (lnRest ln)) + 1) ln)
                     in loop (push KQuote st) 0 ln' False True
                | not indented,
                  Just (level, content) <- atxHeading rest ->
                    leafDone (addLeaf (closeUnmatched st u) (Heading start level content))
                | not indented,
                  Just (fc, n, info) <- openingFence first ->
                    let st' = push (KFenced fc n (length (takeWhile (isSpaceOrTab . fst) (lnRest ln))) info []) st
                     in leafDone st'
                | not indented,
                  Just t <- htmlStart first (not (isParagraphKind contKind) && not lazyFirst) ->
                    addText (push (KHtml t []) st) 0 ln True
                | not indented,
                  KParagraph ls _ <- contKind,
                  Just level <- setextLine first,
                  (refs', content) <- resolveRefs (sRefs st) (concat (reverse ls)),
                  not (all (asciiSpace . fst) content) ->
                    let st' = st {sRefs = refs', sStack = drop 1 (sStack st)}
                        heading = Heading (oOff c) level (dropWhileEnd (asciiSpace . fst) content)
                     in leafDone (addLeaf st' heading)
                | not indented,
                  KParagraph ls v <- contKind,
                  Just _ <- setextLine first,
                  (refs', content) <- resolveRefs (sRefs st) (concat (reverse ls)) ->
                    -- the paragraph was only definitions: the line is read again
                    let st' = replaceAt u c {oKind = KParagraph [content | not (null content)] v} st {sRefs = refs'}
                     in afterSetext st' u ln rest first lazyFirst opened
                | otherwise -> afterSetext st u ln rest first lazyFirst opened
      where
        _ = allMatched
    afterSetext st u ln rest first lazyFirst opened =
      let c = container st u
          (ind, _, blank) = firstNonspace ln
          indented = ind >= 4
          contKind = oKind c
          start = case rest of
            (_, o) : _ -> o
            [] -> lnEnd ln
          push kind st' = closeUnmatched st' u `addChild` Open kind start (sLine st) [] False
       in case () of
            _
              | not indented,
                not (isParagraphKind contKind && not allMatched),
                thematicBreak first ->
                  leafDone (addLeaf (closeUnmatched st u) (ThematicBreak start))
              | not indented,
                Just (label, n) <- footnoteStart first ->
                  let ln' = advanceChars (length (takeWhile (isSpaceOrTab . fst) (lnRest ln)) + n) ln
                   in loop (push (KFootnote label) st) 0 ln' False True
              | ind < 4,
                Just (ld, ln') <- listItem (isParagraphKind contKind) ind ln ->
                  let st1 = closeUnmatched st u
                      c1 = container st1 0
                      st2 = case oKind c1 of
                        KList ld0 | sameList (ldKind ld0) (ldKind ld) -> st1
                        _ -> st1 `addChild` Open (KList ld) start (sLine st) [] False
                   in loop (st2 `addChild` Open (KItem ld False) start (sLine st) [] False) 0 ln' False True
              | indented && not lazyFirst && not blank ->
                  addText (push (KIndented []) st) 0 (advanceCols 4 ln) True
              | not indented,
                KParagraph ls visited <- contKind,
                not visited ->
                  case tableHeader ls rest of
                    Right (aligns, header, before) ->
                      let st1 = st {sStack = drop 1 (sStack st)}
                          st2 = if null before then st1 else closeTip (st1 `addChild` Open (KParagraph [before] False) (oOff c) (oLine c) [] False)
                          headerStart = case concat (take 1 ls) of
                            (_, o) : _ -> o
                            [] -> oOff c
                       in leafDone (st2 `addChild` Open (KTable aligns header []) headerStart (oLine c) [] False)
                    Left visited' -> addText (replaceAt u c {oKind = KParagraph ls visited'} st) u ln opened
              | not indented,
                KTable aligns header rows <- contKind,
                not blank,
                Just cells <- rowCells rest ->
                  let row = take (length aligns) (cells <> repeat [])
                   in leafDone (replaceAt 0 c {oKind = KTable aligns header (row : rows)} (closeUnmatched st u))
              | otherwise -> addText st u ln opened
    leafDone st = st {sStack = map (\o -> o {oBlank = False}) (sStack st)}

isParagraphKind :: Kind -> Bool
isParagraphKind = \case KParagraph _ _ -> True; _ -> False

sameList :: ListKind -> ListKind -> Bool
sameList (Bullet a) (Bullet b) = a == b
sameList (Ordered _ a) (Ordered _ b) = a == b
sameList _ _ = False

replaceAt :: Int -> Open -> S -> S
replaceAt u o st = st {sStack = take u (sStack st) <> [o] <> drop (u + 1) (sStack st)}

-- | Closes the @u@ innermost open blocks.
closeUnmatched :: S -> Int -> S
closeUnmatched st u = if u > 0 then closeUnmatched (closeTip st) (u - 1) else st

-- | Adds an open block, closing the innermost blocks that cannot hold it.
addChild :: S -> Open -> S
addChild st o = case sStack st of
  p : _
    | canContain (oKind p) (oKind o) -> st {sStack = o : sStack st}
    | otherwise -> addChild (closeTip st) o
  [] -> st

canContain :: Kind -> Kind -> Bool
canContain parent child = case parent of
  KDocument -> notItem
  KQuote -> notItem
  KItem _ _ -> notItem
  KFootnote _ -> notItem
  KList _ -> case child of KItem _ _ -> True; _ -> False
  _ -> False
  where
    notItem = case child of KItem _ _ -> False; _ -> True

-- | Adds a closed leaf block.
addLeaf :: S -> BlockOf Src -> S
addLeaf st b = case sStack st of
  p : rest
    | canContain (oKind p) KDocument -> st {sStack = p {oKids = leaf b False : oKids p} : rest}
    | otherwise -> addLeaf (closeTip st) b
  [] -> st

{- | Adds what remains of the line to the container @u@ blocks from the
innermost: the blank flags, a lazy continuation line, or text.
-}
addText :: S -> Int -> Ln -> Bool -> S
addText st u ln opened =
  let c = sStack st !! u
      (_, _, blank) = firstNonspace ln
      hasOpenChild = u > 0
      st1 =
        if blank
          then
            if hasOpenChild
              then replaceAt (u - 1) ((sStack st !! (u - 1)) {oBlank = True}) st
              else case oKids c of
                d : ds -> replaceAt u c {oKids = markBlank d : ds} st
                [] -> st
          else st
      c1 = sStack st1 !! u
      containerBlank =
        blank && case oKind c1 of
          KQuote -> False
          KFenced {} -> False
          KItem _ _ -> not (null (oKids c1) && not hasOpenChild && oLine c1 == sLine st1)
          _ -> True
      stack1 = sStack st1
      st2 = st1 {sStack = take u stack1 <> [c1 {oBlank = containerBlank}] <> map (\o -> o {oBlank = False}) (drop (u + 1) stack1)}
      tipIsParagraph = case sStack st2 of
        o : _ -> isParagraph o
        [] -> False
   in if hasOpenChild && not opened && not blank && tipIsParagraph
        then appendParagraph st2 (toNonspace ln)
        else
          let st3 = closeUnmatched st2 u
           in case sStack st3 of
                cur : more -> case oKind cur of
                  KFenced fc n i info ls
                    | opened -> st3
                    | otherwise -> st3 {sStack = cur {oKind = KFenced fc n i info (codeLine ln : ls)} : more}
                  KIndented ls -> st3 {sStack = cur {oKind = KIndented (codeLine ln : ls)} : more}
                  KHtml t ls ->
                    let st4 = st3 {sStack = cur {oKind = KHtml t (codeLine ln : ls)} : more}
                        (_, r, _) = firstNonspace ln
                     in if htmlEnds t (map fst r) then closeTip st4 else st4
                  _
                    | blank -> st3
                    | isParagraph cur -> appendParagraph st3 (toNonspace ln)
                    | otherwise -> st3 `addChild` Open (KParagraph [paragraphLine (toNonspace ln)] False) (lineOffset (toNonspace ln)) (sLine st3) [] False
                [] -> st3

appendParagraph :: S -> Ln -> S
appendParagraph st ln = case sStack st of
  o@Open {oKind = KParagraph ls v} : more -> st {sStack = o {oKind = KParagraph (paragraphLine ln : ls) v} : more}
  _ -> st

paragraphLine :: Ln -> Src
paragraphLine ln = lnRest ln <> [('\n', lnEnd ln)]

codeLine :: Ln -> (Offset, Text)
codeLine ln = (lineOffset ln, T.pack (map fst (lnRest ln)))

-- ------------------------------------------------------------ block starts

-- | The level and the content of an ATX heading.
atxHeading :: Src -> Maybe (Int, Src)
atxHeading s =
  let (hashes, r) = span ((== '#') . fst) s
      n = length hashes
   in case r of
        _ | n < 1 || n > 6 -> Nothing
        [] -> Just (n, [])
        (c, _) : _
          | isSpaceOrTab c ->
              let content = dropWhileEnd (isSpaceOrTab . fst) (dropWhile (isSpaceOrTab . fst) r)
                  trailing = reverse (takeWhile ((== '#') . fst) (reverse content))
                  before = take (length content - length trailing) content
                  chopped
                    | null trailing = content
                    | null before = []
                    | isSpaceOrTab (fst (last before)) = dropWhileEnd (isSpaceOrTab . fst) before
                    | otherwise = content
               in Just (n, chopped)
          | otherwise -> Nothing

-- | The character, the length and the info string of an opening fence.
openingFence :: String -> Maybe (Char, Int, Text)
openingFence s = case s of
  c : _
    | c == '`' || c == '~' ->
        let (run, r) = span (== c) s
         in if length run >= 3 && not (c == '`' && '`' `elem` r)
              then Just (c, length run, T.strip (unescapeText (T.pack r)))
              else Nothing
  _ -> Nothing

setextLine :: String -> Maybe Int
setextLine s = case s of
  c : _
    | c == '=' || c == '-' ->
        let (run, r) = span (== c) s
         in if not (null run) && all isSpaceOrTab r then Just (if c == '=' then 1 else 2) else Nothing
  _ -> Nothing

thematicBreak :: String -> Bool
thematicBreak s = case s of
  c : _ | c `elem` ("*-_" :: String) -> all (\x -> x == c || isSpaceOrTab x) s && length (filter (== c) s) >= 3
  _ -> False

-- | The label of a footnote definition and the length of its start.
footnoteStart :: String -> Maybe (Text, Int)
footnoteStart = \case
  '[' : '^' : r ->
    let (label, r') = span (\c -> c `notElem` ("] \t\r\n\0" :: String)) r
     in case r' of
          ']' : ':' : r'' | not (null label) -> Just (T.pack label, 4 + length label + length (takeWhile isSpaceOrTab r''))
          _ -> Nothing
  _ -> Nothing

-- | A list marker at the first nonspace character: its data and the line after the marker and padding.
listItem :: Bool -> Int -> Ln -> Maybe (ListData, Ln)
listItem interrupts ind ln = do
  let lead = length (takeWhile (isSpaceOrTab . fst) (lnRest ln))
      s = map fst (drop lead (lnRest ln))
  (kind, n) <- marker s
  let after = drop n s
      blankAfter = all isSpaceOrTab after
  _ <- case after of
    [] -> Just ()
    c : _ | isSpaceOrTab c -> Just ()
    _ -> Nothing
  if interrupts && (blankAfter || case kind of Ordered k _ -> k /= 1; _ -> False)
    then Nothing
    else do
      let ln1 = advanceChars (lead + n) ln
          spaces l = case lnRest l of
            (c, _) : _ | isSpaceOrTab c, lnCol l - lnCol ln1 <= 5 -> spaces (advanceCols 1 l)
            _ -> l
          ln2 = spaces ln1
          i = lnCol ln2 - lnCol ln1
          (padding, ln3)
            | i >= 5 || i < 1 || null (lnRest ln2) = (n + 1, if i > 0 then advanceCols 1 ln1 else ln1)
            | otherwise = (n + i, ln2)
      Just (ListData kind ind padding, ln3)
  where
    marker = \case
      c : _ | c `elem` ("*-+" :: String) -> Just (Bullet c, 1)
      s ->
        let ds = takeWhile isDigit s
         in case drop (length ds) s of
              d : _ | not (null ds) && length ds <= 9 && (d == '.' || d == ')') -> Just (Ordered (read ds) d, length ds + 1)
              _ -> Nothing

-- ------------------------------------------------------------ HTML blocks

htmlStart :: String -> Bool -> Maybe Int
htmlStart s seven
  | any (\t -> lower (take (length t) s) == t && endsTag (drop (length t) s)) ["<pre", "<script", "<style", "<textarea"] = Just 1
  | "<!--" `isPrefixOf` s = Just 2
  | "<?" `isPrefixOf` s = Just 3
  | '<' : '!' : c : _ <- s, isAsciiUpper c || isAsciiLower c = Just 4
  | "<![CDATA[" `isPrefixOf` s = Just 5
  | Just name <- blockName = if lower name `elem` blockTags then Just 6 else seventh
  | otherwise = seventh
  where
    endsTag = \case
      [] -> True
      c : _ -> isSpaceOrTab c || c == '>'
    blockName =
      let r = case s of
            '<' : '/' : x -> x
            '<' : x -> x
            _ -> []
          name = takeWhile (\c -> isAscii c && (isAsciiUpper c || isAsciiLower c || isDigit c)) r
          after = drop (length name) r
       in if not (null name) && (null after || isSpaceOrTab (head' after) || ">" `isPrefixOf` after || "/>" `isPrefixOf` after)
            then Just name
            else Nothing
    head' = \case c : _ -> c; [] -> ' '
    seventh
      | not seven = Nothing
      | otherwise = case s of
          '<' : r
            | Just (raw, rest) <- htmlTag (zip s [0 ..]),
              all (isSpaceOrTab . fst) rest,
              not (null raw) ->
                let name = lower (takeWhile (\c -> isAscii c && (isAsciiUpper c || isAsciiLower c || isDigit c || c == '-')) (dropWhile (== '/') r))
                    isTag = case r of
                      '/' : c : _ -> isAsciiUpper c || isAsciiLower c
                      c : _ -> isAsciiUpper c || isAsciiLower c
                      [] -> False
                 in if isTag && name `notElem` ["pre", "script", "style", "textarea"] || (isTag && take 1 r == "/") then Just 7 else Nothing
          _ -> Nothing

htmlEnds :: Int -> String -> Bool
htmlEnds t s = case t of
  1 -> any (`isInfixOf` lower s) ["</pre>", "</script>", "</style>", "</textarea>"]
  2 -> "-->" `isInfixOf` s
  3 -> "?>" `isInfixOf` s
  4 -> ">" `isInfixOf` s
  5 -> "]]>" `isInfixOf` s
  _ -> False

lower :: String -> String
lower = map toLower

blockTags :: [String]
blockTags =
  [ "address",
    "article",
    "aside",
    "base",
    "basefont",
    "blockquote",
    "body",
    "caption",
    "center",
    "col",
    "colgroup",
    "dd",
    "details",
    "dialog",
    "dir",
    "div",
    "dl",
    "dt",
    "fieldset",
    "figcaption",
    "figure",
    "footer",
    "form",
    "frame",
    "frameset",
    "h1",
    "h2",
    "h3",
    "h4",
    "h5",
    "h6",
    "head",
    "header",
    "hr",
    "html",
    "iframe",
    "legend",
    "li",
    "link",
    "main",
    "menu",
    "menuitem",
    "nav",
    "noframes",
    "ol",
    "optgroup",
    "option",
    "p",
    "param",
    "search",
    "section",
    "summary",
    "table",
    "tbody",
    "td",
    "tfoot",
    "th",
    "thead",
    "title",
    "tr",
    "track",
    "ul"
  ]

-- ------------------------------------------------------------ tables

{- | The cells of a row of a GFM table: an optional leading pipe, cells
split by unescaped pipes, an optional trailing pipe. The cells are trimmed
and their escaped pipes undone.
-}
rowCells :: Src -> Maybe [Src]
rowCells s0 = case go (cellEnd s0) [] of
  Just [] -> Nothing
  r -> r
  where
    cellEnd = \case
      ('|', _) : r -> Just (dropWhile (isTableSpace . fst) r)
      _ -> Nothing
    go Nothing [] = go (Just s0) []
    go Nothing _ = Nothing
    go (Just s) acc
      | null s = Just (reverse acc)
      | otherwise =
          let (cell, r) = scanCell s
           in case cellEnd r of
                Just r' -> go' r' (trimCell cell : acc)
                Nothing
                  | null cell -> Nothing
                  | all (isTableSpace . fst) r -> Just (reverse (trimCell cell : acc))
                  | otherwise -> Nothing
    go' s acc = if null s then Just (reverse acc) else go (Just s) acc
    scanCell = \case
      x@('\\', _) : y@(c, _) : r | c == '|' -> let (more, r') = scanCell r in (x : y : more, r')
      x@(c, _) : r | c /= '|' -> let (more, r') = scanCell r in (x : more, r')
      r -> ([], r)
    trimCell = dropWhileEnd (asciiSpace . fst) . dropWhile (asciiSpace . fst) . unescapePipes
    unescapePipes = \case
      ('\\', _) : y@('|', _) : r -> y : unescapePipes r
      x : r -> x : unescapePipes r
      [] -> []
    isTableSpace c = c `elem` (" \t\v\f" :: String)

{- | A delimiter row after a paragraph whose last line has as many cells:
the alignments, the header cells and the lines of the paragraph before.
Left True for a delimiter row with another number of cells: the paragraph
is not tried again, as in cmark-gfm.
-}
tableHeader :: [Src] -> Src -> Either Bool ([Alignment], [Src], Src)
tableHeader ls rest = case rowCells rest of
  Just delimiters
    | all isDelimiter delimiters && delimiterRow (map fst rest) ->
        case (ls, ls) of
          (l : _, _)
            | Just header <- rowCells (filter ((/= '\n') . fst) l),
              length header == length delimiters ->
                Right (map align delimiters, header, concat (reverse (drop 1 ls)))
          _ -> Left True
  _ -> Left False
  where
    isDelimiter cell =
      let t = map fst cell
          core = dropWhile (== ':') (reverse (dropWhile (== ':') (reverse t)))
       in not (null core) && all (== '-') core && length (filter (== ':') t) <= 2
    delimiterRow = all (`elem` ("|:- \t\v\f" :: String))
    align cell =
      let t = map fst cell
       in case (take 1 t == ":", take 1 (reverse t) == ":") of
            (True, True) -> AlignCenter
            (True, False) -> AlignLeft
            (False, True) -> AlignRight
            _ -> AlignNone

-- | White space as cmark reads it: ASCII only, not U+3000 and the other spaces of Unicode.
asciiSpace :: Char -> Bool
asciiSpace c = c `elem` (" \t\n\r\v\f" :: String)
