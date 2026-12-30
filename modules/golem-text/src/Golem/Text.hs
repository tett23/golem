{- | Plain-text output, vertical and horizontal variants
(golem-text ADR 0001).
-}
module Golem.Text
  ( TextVariant (..),
    TextLists (..),
    renderText,
  )
where

import Data.List (mapAccumL)
import Data.List.NonEmpty (NonEmpty)
import Data.Map.Strict (Map)
import Data.Map.Strict qualified as Map
import Data.Maybe (fromMaybe, isJust)
import Data.Ratio (denominator, numerator)
import Data.Text (Text)
import Data.Text qualified as T
import Golem.Assemble
import Golem.Assemble.BibliographyNoteContext (citationCount, citationOffsets)
import Golem.Bibliography (EntryPart, entryText)
import Golem.Doc.Citation (citationText)
import Golem.Doc.IR
import Golem.Doc.Paragraph (ParagraphPart (..), paragraphParts)
import Golem.Doc.Plain (unconvertedBracketed, unconvertedStyle)
import Golem.Numerals
import Golem.Numerals.ListMarkers
import Golem.Numerals.Number (renderIRNumber)
import Golem.Numerals.Numbering (numberedTitleText)
import Golem.Syntax.Span
import System.FilePath (replaceExtension)

data TextVariant = Vertical | Horizontal
  deriving stock (Eq, Show)

{- | Number notation: kanji in vertical text (tate-chu-yoko does not exist
in plain text), arabic in horizontal text.
-}
renderNumber :: TextVariant -> Text -> Rational -> Maybe NumberStyle -> Text
renderNumber _ _ q _ | denominator q /= 1 = renderIRNumber q
renderNumber Horizontal _ n _ = renderIRNumber n
renderNumber Vertical def n st = case fromMaybe (verticalStyleOf (verticalNumbersNamed def) (numerator n)) st of
  StyleKanjiDigits -> kanjiDigits (numerator n)
  _ -> kanji (numerator n)

data Ctx = Ctx
  { cVariant :: TextVariant,
    -- | the language of the book, for the separator after a number (golem-html ADR 0002)
    cLanguage :: Text,
    cNumberDefault :: Text,
    cBook :: Book,
    cProfileDev :: Bool,
    -- | the ideographic spaces before the first line of a paragraph of a style, and after a line break (docs/adr ADR 0006, 0049)
    cFirstLine :: Maybe Text -> (Int, Int),
    -- | inside a list item, where paragraphs are not indented
    cInList :: Bool,
    -- | the markers of [lists] (golem-driver ADR 0013)
    cLists :: TextLists,
    -- | the formatted entries of the bibliography by key (golem-doc ADR 0004, 0005)
    cBibliography :: Map Text [EntryPart Inline],
    -- | the depth of the list around (0 outside lists)
    cDepth :: Int,
    -- | whether the captions of tables are after them, [tables] caption-position (docs/adr/0262)
    cTableCaptionBelow :: Bool,
    cNoteCitationContext :: !(Maybe NoteCitationContext),
    cDocumentIndex :: Int,
    -- | [composition.ruby] adjacent: how adjacent rubies are written (root ADR 0511)
    cRubyAdjacent :: RubyAdjacent
  }

{- | The markers of [lists] (golem-driver ADR 0013): the bullets and the
number formats by depth (Nothing: the numbers of a book without them),
and whether a gap is written (Nothing: by the last character).
-}
data TextLists = TextLists
  { tlBullets :: NonEmpty Text,
    tlNumbers :: Maybe (NonEmpty NumberFormat),
    tlGap :: Maybe Bool
  }

{- | One text file per source file, named after the source with a .txt
extension. @firstLine@ gives, for a file, the ideographic spaces that
start the first line of a paragraph of a style and the lines after a
line break (Nothing is body; docs/adr ADR 0006, 0014, 0049). The notes of a chapter of the manifest follow its last file,
after a title (golem-driver ADR 0026). @captionBelow@ puts the captions of
tables after them (docs/adr/0262).
-}
renderText :: Text -> Text -> Bool -> (FileId -> Maybe Text -> (Int, Int)) -> TextLists -> Bool -> Map Text [EntryPart Inline] -> RubyAdjacent -> TextVariant -> FileTable -> Book -> [(FilePath, Text)]
renderText lang numberDefault dev firstLine lists captionBelow bib adjacent variant ft book =
  [ (replaceExtension (fromMaybe "unknown" (lookupPath fid ft)) "txt", file (ctxOf docIndex fid) d (if isLast then chapter else []))
  | chapter <- indexedChapters,
    (isLast, (docIndex, d@(Document fid _))) <- zip (map (== length chapter) [1 ..]) chapter
  ]
  where
    indexedChapters = snd (mapAccumL (\k ds -> (k + length ds, zip [k ..] ds)) 0 (bookChapters book))
    ctxOf docIndex fid = Ctx variant lang numberDefault book dev (firstLine fid) False lists bib 0 captionBelow Nothing docIndex adjacent

{- | The blocks of a file, an empty line between two; blank lines add
their empty lines between two blocks, and nothing before the first
block, after a break or after the last block (docs/adr ADR 0046).
-}
topText :: Ctx -> [Block] -> Text
topText c = T.concat . go False Nothing Nothing
  where
    -- whether a block was written, explicit blank lines, and a visible separator's trailing space
    go _ _ _ [] = []
    go written _ _ (Block _ _ _ (ForcedBreak _) : rest) = go written Nothing Nothing rest
    -- a path of the manuscript writes nothing, and leaves the blank lines around it as they are (root ADR 0525)
    go written blanks after (Block _ _ _ (PathBlock _) : rest) = go written blanks after rest
    go written blanks after (Block _ _ _ (BlankLines n) : rest) = go written ((+ toInteger n) <$> blanks) after rest
    go written blanks after (b@(Block sp _ _ (Separator name)) : rest) =
      let appearance = Map.lookup (sp, name) (bookSeparators (cBook c))
          before = case appearance of
            Just (SeparatorTextAppearance n _ _ _ _) -> n
            Just (SeparatorRuleAppearance n _ _ _ _ _ _) -> n
            Nothing -> 0
          trailing = case appearance of
            Just (SeparatorTextAppearance _ n _ _ _) -> n
            Just (SeparatorRuleAppearance _ n _ _ _ _ _) -> n
            Nothing -> 0
          gap = max (toInteger before) (max (fromMaybe 0 blanks) (fromMaybe 0 after))
          sep = if written then "\n" <> T.replicate (fromInteger gap) "\n" else ""
       in sep : block c 0 b : go True (Just 0) (Just (toInteger trailing)) rest
    go written blanks after (b : rest) =
      let t = block c 0 b
          sep =
            if written
              then case after of
                Just n -> "\n" <> T.replicate (fromInteger (max n (fromMaybe 0 blanks))) "\n"
                Nothing -> "\n\n" <> T.replicate (fromInteger (fromMaybe 0 blanks)) "\n"
              else ""
       in if T.null t then go written blanks after rest else sep : t : go True (Just 0) Nothing rest

-- | A file and, after it, the notes of the documents of its chapter.
file :: Ctx -> Document -> [(Int, Document)] -> Text
file c (Document _ bs) chapter =
  let body = topText c bs
      notes = [(docIndex, sp, n, paragraphs) | (docIndex, d) <- chapter, (sp, n, paragraphs) <- documentNotes d]
      noteMark n = (if cVariant c == Vertical then "※" else "*") <> T.pack (show n)
      -- the first paragraph after the mark, each other on a line of its own (docs/adr/0263)
      listText channel title ns = T.intercalate "\n" (title : [noteMark n <> " " <> T.intercalate "\n" [inlines context xs <> sidenotes context xs | (context, xs) <- noteContexts (c {cDocumentIndex = docIndex}) channel sp n ps] | (docIndex, sp, n, ps) <- ns])
      -- the endnotes after the notes, under a title of their own (root ADR 0412)
      endnotes = [(docIndex, sp, n, paragraphs) | (docIndex, d) <- chapter, (sp, n, paragraphs) <- documentEndnotes d]
      lists = [listText FootnoteChannel (notesTitle (cLanguage c)) notes | not (null notes)] <> [listText EndnoteChannel (endnotesTitle (cLanguage c)) endnotes | not (null endnotes)]
      noteText = T.intercalate "\n\n" lists
      full
        | null lists = body
        | T.null body = noteText
        | otherwise = body <> "\n\n" <> noteText
   in if T.null full then "" else full <> "\n"

indentBy :: Int -> Text
indentBy n = T.replicate n "　"

block :: Ctx -> Int -> Block -> Text
block c ind (Block sp _ _ body) = case body of
  -- a line break is a newline and the nesting indent (docs/adr ADR 0005); the first line starts
  -- with the first indent, each line after a line break with the second (docs/adr ADR 0006, 0049)
  Paragraph st is ->
    let (first, rest) = if cInList c then (0, 0) else cFirstLine c (styleRefNameOf st)
        lead n = indentBy ind <> indentBy n
        -- the rows of a formula between the text on lines of their own, without an empty line (root ADR 0783)
        partText indent = \case
          TextPart xs -> lead indent <> T.intercalate ("\n" <> lead rest) (map (inlines c) (splitAtLineBreaks xs))
          MathPart _ _ m -> mathBlockText m
     in T.intercalate "\n" (zipWith partText (first : repeat rest) (paragraphParts is)) <> sidenotes c is
  Heading l _ is ->
    let num = Map.lookup sp (bookHeadings (cBook c)) >>= hiNumberText
     in numbered sp (Just l) (inlines c is) num <> sidenotes c is
  BulletList items -> T.intercalate "\n" [indentBy ind <> spaced (atDepth (tlBullets (cLists c)) depth) <> itemText (ind + 1) it | it <- items]
  OrderedList items ->
    T.intercalate "\n" [indentBy ind <> marker n <> itemText (ind + 1) it | (n, it) <- zip (itemNumbers items) items]
  DefList gs ->
    T.intercalate
      "\n"
      [ T.intercalate "\n" (map (\t -> indentBy ind <> inlines c t <> sidenotes c t) ts <> [T.intercalate "\n" (map (block c (ind + 1)) d) | d <- ds])
      | DefGroup ts ds <- gs
      ]
  -- the caption a line before or after the rows, as that of a code block (docs/adr/0262)
  TableBlock t ->
    let caption = [numbered sp Nothing (inlines c is) (Map.lookup sp (bookTables (cBook c))) | Just is <- [tableCaption t]]
        -- a joined cell is empty, and the lines of a cell are joined by a space (root ADR 0636)
        rows = map (T.intercalate "\t" . map (T.intercalate " " . map (inlines c) . splitAtLineBreaks)) (tableHeader t : tableRows t)
     in T.intercalate "\n" (if cTableCaptionBelow c then rows <> caption else caption <> rows) <> sidenotes c (fromMaybe [] (tableCaption t) <> concat (tableHeader t) <> concat (concat (tableRows t)))
  -- the caption, the file name, the diff marks and the callouts (golem-driver ADR 0023)
  CodeBlock code ->
    let num = Map.lookup sp (bookListings (cBook c))
        -- the separator of the language (golem-driver ADR 0042)
        caption = [numbered sp Nothing (inlines c is) num | Just is <- [codeCaption code]]
        mark l = case clDiff l of
          Just DiffAdded -> "+"
          Just DiffRemoved -> "-"
          Just DiffContext -> " "
          Nothing -> ""
        line l = mark l <> clText l <> T.concat [" " <> circled n | n <- clCallouts l]
     in T.intercalate "\n" (caption <> maybe [] pure (codeFile code) <> map line (codeLines code)) <> sidenotes c (fromMaybe [] (codeCaption code))
  FigureBlock f | Just src <- figureFileSource (figSource f), Map.member src (bookDrawings (cBook c)) -> figAlt f
  FigureBlock f ->
    let num = Map.lookup sp (bookFigures (cBook c))
        cap = T.intercalate "" [inlines c is | Block _ _ _ (Paragraph _ is) <- figCaption f]
        line = T.strip (numbered sp Nothing cap num)
     in -- no line without a number and a caption (docs/adr/0200)
        if T.null line then "" else "［" <> line <> "］" <> T.concat [sidenotes c is | Block _ _ _ (Paragraph _ is) <- figCaption f]
  ChannelOutput (TocOutput d) -> tocText d
  -- a table set by hand is for the PDF alone (root ADR 0850)
  TocBlock d _ -> tocText d
  ChannelOutput IndexOutput -> ""
  -- the body of each entry of a channel of a plugin on a line (golem-doc ADR 0007)
  ChannelOutput (CustomOutput _ _) -> T.intercalate "\n" [inlines c (ceBody e) | e <- channelAt (cBook c) sp]
  -- plain text has no pages (docs/adr ADR 0017)
  ForcedBreak _ -> ""
  PageControl _ -> ""
  -- placed by topText (docs/adr ADR 0046)
  BlankLines _ -> ""
  Separator name -> case Map.lookup (sp, name) (bookSeparators (cBook c)) of
    Just (SeparatorTextAppearance _ _ _ content _) -> content
    Just SeparatorRuleAppearance {} -> "---"
    Nothing -> ""
  -- the paragraphs of a text frame at the place of the command, an empty line between two (root ADR 0438)
  FrameBlock _ bs -> T.intercalate "\n\n" (filter (not . T.null) (map (block c ind) bs))
  QuoteBlock bs -> T.intercalate "\n\n" (filter (not . T.null) (map (block c ind) bs))
  MathBlock m -> mathBlockText m
  -- a head before a formula is a line of its own, and a paragraph that goes on with a theorem has none (root ADR 0783)
  TheoremBlock _ (TheoremHead title qed) is ->
    let headText = maybe "" (\t -> ttName t <> maybe "" (" " <>) (ttNumber t)) title
        qedText = if qed then " □" else ""
        partText = \case
          TextPart xs -> inlines c xs
          MathPart _ _ m -> mathBlockText m
        written = case paragraphParts is of
          TextPart xs : rest | isJust title -> (headText <> "\x3000" <> inlines c xs) : map partText rest
          parts -> [headText | isJust title] <> map partText parts
     in T.intercalate "\n" written <> qedText <> sidenotes c is
  -- a path of the manuscript is for the PDF only (root ADR 0525)
  PathBlock _ -> ""
  -- the master page of the pages after it is for the PDF only (root ADR 0530)
  MasterBlock _ -> ""
  HideBlock _ _ -> "[黒塗り]"
  HidePage {} -> ""
  -- a picture drawn with characters: its lines as they are (root ADR 0602)
  TextArtBlock t -> T.intercalate "\n" (taLines t)
  ChannelOutput BibliographyOutput ->
    -- the entry, or the key that has none (golem-doc ADR 0004, 0005)
    T.intercalate "\n" [bibliographyLabelFor (cBook c) (Just (spanFile sp, sp)) k n <> maybe k entryText (Map.lookup k (bibliographyEntriesFor (cBook c) (Just (spanFile sp, sp)) (cBibliography c))) | (k, n) <- bibliographyAt (cBook c) sp]
  where
    tocText d = T.intercalate "\n" [numbered (teSpan e) (Just (teLevel e)) (inlines c (teTitle e)) (teNumber e) | e <- bookToc (cBook c), teLevel e <= d]
    -- a title with its number and the separator of the language (golem-html ADR 0002), or by the format of its level (root ADR 0463)
    numbered site level title = maybe title (\n -> let key = (spanFile site, level) in numberedTitleText (cLanguage c) (Map.lookup key (bookTitleSeparators (cBook c))) (Map.lookup key (bookTitleFormats (cBook c))) n title)
    -- the markers of [lists] by depth; without numbers, those of a book without [lists] (golem-driver ADR 0013)
    depth = cDepth c + 1
    marker n = case tlNumbers (cLists c) of
      Nothing -> if cVariant c == Vertical then kanji n <> "、" else T.pack (show n) <> ". "
      Just fmts ->
        let NumberFormat pre st suf = atDepth fmts depth
            num = case st of
              NsBook -> renderNumber (cVariant c) (cNumberDefault c) (fromInteger n) Nothing
              _ -> fromMaybe (T.pack (show n)) (formatListNumber st n)
         in spaced (pre <> num <> suf)
    spaced m =
      let gap = fromMaybe (not (endsWithSpacedPunctuation m)) (tlGap (cLists c))
       in if gap then m <> (if cVariant c == Vertical then "　" else " ") else m
    inItem = c {cInList = True, cDepth = depth}
    itemText i (ListItem _ bs) = case bs of
      (Block _ _ _ (Paragraph Nothing is) : rest) | not (any isLineBreak is) -> T.intercalate "\n" ((inlines c is <> sidenotes c is) : map (block inItem i) rest)
      _ -> T.intercalate "\n" (map (block inItem i) bs)

-- | The sidenotes of a paragraph, a line for each after it, followed by those in its own body.
sidenotes :: Ctx -> [Inline] -> Text
sidenotes c is =
  T.concat
    [ "\n※" <> T.pack (show n) <> " " <> T.intercalate "\n" [inlines context xs | (context, xs) <- bodies] <> T.concat [sidenotes context xs | (context, xs) <- bodies]
    | (_, noteSpan, n, nb) <- inlineSidenotes is,
      let bodies = noteContexts c SidenoteChannel noteSpan n (noteParagraphs nb)
    ]

inlines :: Ctx -> [InlineF r] -> Text
inlines c = T.concat . map one . rubyRuns (cRubyAdjacent c) snd . inlineContexts c
  where
    -- a run of adjacent rubies is written as one ruby of its segments (root ADR 0511)
    one = \case
      Left (context, x) -> inline context x
      Right run -> ruby [(context, a) | ((context, _), _, a) <- run]

inline :: Ctx -> InlineF r -> Text
inline c = \case
  Text _ t -> t
  -- a quotation mark [q] placed, as its text (root ADR 0631)
  QuoteMark _ _ t -> t
  Ruby _ _ a -> ruby [(c, a)]
  Kenten _ _ xs -> inlines c xs
  Color _ _ xs -> inlines c xs
  -- the tag of what an import could not convert (root ADR 0834)
  CharStyle _ s xs | s == unconvertedStyle -> unconvertedBracketed (inlines c xs)
  CharStyle _ _ xs -> inlines c xs
  VariationGlyph _ base selector _ -> T.pack [base, selector]
  DirectCid _ _ _ _ text -> text
  OpenTypeFeatures _ _ _ xs -> inlines c xs
  FontAxes _ _ _ xs -> inlines c xs
  FontFallback _ _ xs -> inlines c xs
  Outlined _ xs -> inlines c xs
  Tcy _ (TcyLiteral t) -> t
  Tcy _ (TcyNumber q) -> renderNumber (cVariant c) (cNumberDefault c) q (Just StyleTcy)
  Warichu _ t -> t
  Upright _ t -> t
  InlineUnit _ _ t -> t
  Number _ n st -> renderNumber (cVariant c) (cNumberDefault c) n st
  Ref _ RefPage l -> case Map.lookup l (bookLabels (cBook c)) of
    -- a title or a number, as the assembly tells it; nothing for a block with neither and no heading before it (root ADR 0858)
    Just LabelTarget {ltPage = Just (PageByTitle title)} -> "「" <> inlines c title <> "」"
    Just LabelTarget {ltPage = Just (PageByNumber n)} -> inlines c [n]
    _ -> ""
  Ref {} -> ""
  Deferred {} -> ""
  Note _ n _ _ -> (if cVariant c == Vertical then "※" else "*") <> T.pack (show n)
  Sidenote _ n _ _ -> "※" <> T.pack (show n)
  -- the mark of an endnote is that of a note (root ADR 0412)
  Endnote _ n _ _ -> (if cVariant c == Vertical then "※" else "*") <> T.pack (show n)
  IndexMark {} -> ""
  ChannelItem {} -> ""
  -- the mark of the default style; nothing when a number is not known (docs/adr/0266)
  Cite sp is -> case traverse (\i -> (,) i . Just <$> citeNumber (cBook c) sp (citKey i)) is of
    Just ns -> citationText (citationPiecesInNoteFor (cBook c) (cNoteCitationContext c) sp ns)
    Nothing -> ""
  ProofComment _ t -> if cProfileDev c then "【校正：" <> t <> "】" else ""
  LineBreak _ -> "\n"
  JoinLeft _ -> ""
  JoinUp _ -> ""
  -- the whole part of an amount in zw as ideographic spaces; less than one, and absolute amounts, are nothing (docs/adr ADR 0019)
  Kern {} -> ""
  Aki _ (AkiZw r) -> T.replicate (fromInteger (max 0 (floor r))) "\x3000"
  Aki _ (AkiAbs _) -> ""
  -- one space (root ADR 0491)
  Fill _ -> " "
  HideInline _ _ -> "[黒塗り]"
  -- the text and the URL in full-width parentheses, as ruby; the URL alone when it is the text (docs/adr ADR 0182)
  Link _ u xs ->
    let t = inlines c xs
     in if t == u then u else t <> "（" <> u <> "）"
  -- the characters of a language span as they are (docs/adr ADR 0187)
  Lang _ _ xs -> inlines c xs
  -- the text the reference resolved to (docs/adr/0215)
  Resolved _ _ _ xs -> inlines c xs
  -- the phrase alone (root ADR 0491)
  Distribute _ _ xs -> inlines c xs
  Boxed _ _ xs -> inlines c xs
  MathInline _ src _ -> "$" <> src <> "$"
  -- written by the block it is in (root ADR 0783)
  DisplayMath _ _ m -> mathBlockText m
  -- the words of a picture (root ADR 0786)
  TikzInline _ alt _ _ -> alt

{- | A run of rubies (root ADR 0511) as 「対象（読み）」: the bases joined, then
the readings joined. A run with a reading on the other side writes each
ruby with its readings.
-}
ruby :: [(Ctx, RubyAnnotation)] -> Text
ruby run
  | any (isJust . raOtherReading . snd) run =
      T.concat [inlines context (raBase a) <> "（" <> raReading a <> "）" <> maybe "" (\t -> "（" <> t <> "）") (raOtherReading a) | (context, a) <- run]
  | otherwise = T.concat [inlines context (raBase a) | (context, a) <- run] <> "（" <> T.concat (map (raReading . snd) run) <> "）"

-- These offsets are structural and pure: retries never consume a counter.
inlineContexts :: Ctx -> [InlineF r] -> [(Ctx, InlineF r)]
inlineContexts c xs = case cNoteCitationContext c of
  Nothing -> map (c,) xs
  Just context -> [(c {cNoteCitationContext = Just context {nccOccurrence = nccOccurrence context + offset}}, value) | (offset, value) <- citationOffsets xs]

arrayContexts :: Ctx -> [[InlineF r]] -> [(Ctx, [InlineF r])]
arrayContexts c arrays = case cNoteCitationContext c of
  Nothing -> map (c,) arrays
  Just context -> [(c {cNoteCitationContext = Just context {nccOccurrence = nccOccurrence context + offset}}, xs) | (offset, xs) <- zip (scanl (\n xs -> n + citationCount xs) 0 arrays) arrays]

noteContexts :: Ctx -> NoteChannelKind -> SrcSpan -> Int -> [[Inline]] -> [(Ctx, [Inline])]
noteContexts c channel sp n = arrayContexts context
  where
    context = c {cNoteCitationContext = if Map.null (bookNoteCitationPieces (cBook c)) then Nothing else Just (NoteCitationContextInDocument sp channel n 0 (cDocumentIndex c))}

mathBlockText :: MathBlockBody -> Text
mathBlockText m = case mathBlockRows m of
  [] -> mathBlockSource m
  rows -> T.intercalate "\n" (map renderRow rows)
  where
    renderRow r =
      let body = T.intercalate " " (filter (not . T.null) (map T.strip (T.lines (mathRowSource r))))
       in case mathRowTag r of
            Nothing -> body
            Just t ->
              let tagTxt = if "\x1d" `T.isPrefixOf` t then T.drop 1 t else "(" <> t <> ")"
               in if T.null body then tagTxt else body <> " " <> tagTxt
