{- | Document assembly, S1 (golem-doc ADR 0002): values that depend on the
whole document. Page numbers (S2) remain as 'Ref' 'RefPage'.
-}
module Golem.Assemble
  ( AssembleConfig (..),
    TheoremSpec (..),
    DocValues (..),
    Book (..),
    LinePicture (..),
    linePictureSize,
    withPictureDirection,
    BibliographyHangingIndent (..),
    SeparatorAppearance (..),
    SeparatorStroke (..),
    HeadingInfo (..),
    LabelTarget (..),
    PageReference (..),
    NoteChannelKind (..),
    NoteTarget (..),
    NoteCitationContext (..),
    TocEntry (..),
    IndexGroup (..),
    IndexLocator (..),
    IndexSection (..),
    IndexTerm (..),
    ChannelEntry (..),
    ListAt,
    assemble,
    tellApart,
    htmlIdAt,
    droppedBlankLines,
    citeNumber,
    tocWithinDepth,
    bibliographyAt,
    bibliographyEntriesFor,
    bookTexts,
    withFrameMarkup,
    automaticToc,
    bibliographyLabelFor,
    citationPiecesFor,
    resolvedCitationPieces,
    citationPiecesInNoteFor,
    resolvedNoteCitationPieces,
    bookCitationItems,
    indexAt,
    channelAt,
    indexGroups,
    indexReferences,
    bookChapters,
    notesTitle,
    documentNotes,
    documentEndnotes,
    inlineSidenotes,
    endnotesTitle,
  )
where

import Control.Applicative ((<|>))
import Control.DeepSeq (NFData)
import Control.Monad (forM_, guard, unless, void, when, zipWithM)
import Control.Monad.State.Strict
import Data.ByteString (ByteString)
import Data.Function (on)
import Data.Functor.Const (Const (..))
import Data.Graph (SCC (..), stronglyConnComp)
import Data.List (groupBy, intercalate, mapAccumL, nub, sortOn)
import Data.List.NonEmpty (NonEmpty)
import Data.List.NonEmpty qualified as NE
import Data.Map.Strict (Map)
import Data.Map.Strict qualified as Map
import Data.Maybe (fromMaybe, isJust, isNothing, listToMaybe, mapMaybe)
import Data.Set (Set)
import Data.Set qualified as Set
import Data.Text (Text)
import Data.Text qualified as T
import GHC.Generics (Generic)
import Golem.Assemble.Collation
import Golem.Assemble.FrameMarkup (FrameMarkupInlines (..), MarkupInlines (..))
import Golem.Assemble.Plain (inlineText)
import Golem.Assemble.Toc (automaticTocBlocks, tocBodyErrors, tocReferences)
import Golem.Bibliography (EntryPart)
import Golem.Doc.Citation (CitePiece, citationPieces)
import Golem.Doc.Drawing (ResolvedDrawing)
import Golem.Doc.IR
import Golem.Doc.Made (Placed (..), traversePlaced, withoutPlaces)
import Golem.Doc.Paragraph (theoremGroups, withoutInnerTheorems)
import Golem.Doc.Plain (anchoredInline, drawsNothing)
import Golem.Doc.Unconverted (unconvertedAsText)
import Golem.Doc.Validate (inlineSpan)
import Golem.Numerals.Format (Unwritable (..), formatNumber, formatRefNumber, formatTagNumber, formatUsesChapter)
import Golem.Numerals.Number (renderIRNumber)
import Golem.Numerals.Numbering (NoteNumbering (..), TitlePiece)
import Golem.Syntax

data TheoremSpec = TheoremSpec
  { thsCounter :: !Text,
    thsNumbered :: !Bool,
    thsNumber :: !Text,
    thsNameStyle :: !Text,
    thsQed :: !Bool
  }
  deriving stock (Eq, Show)

data AssembleConfig = AssembleConfig
  { acHeadingFormats :: !(Map Int Text),
    acFigureFormat :: !Text,
    {- | the line of each @number by the span of the block it numbers,
    where G04007 points; a block not in it is pointed at itself
    -} acNumberSites :: !(Map SrcSpan SrcSpan),
    -- | the range over which notes are numbered (golem-driver ADR 0018)
    acNoteNumbering :: !NoteNumbering,
    {- | the chapter of the manifest (from 0) of each document, in the order
    of the documents; a document past its end is a chapter of its own
    -} acChapterOf :: ![Int],
    -- | [code] number: the format of listing numbers (golem-driver ADR 0023)
    acListingFormat :: !Text,
    -- | [tables] number: the format of table numbers (docs/adr/0262)
    acTableFormat :: !Text,
    -- | the channels the plugins declare, by name (golem-doc ADR 0007)
    acChannels :: !(Map Text ChannelDecl),
    {- | the lines of a page, @[page.grid].lines@: a run of blank lines of
    as many lines or more is dropped (docs/adr ADR 0047)
    -} acPageLines :: !Int,
    -- | the range over which endnotes are numbered, [endnotes] numbering (root ADR 0412)
    acEndnoteNumbering :: !NoteNumbering,
    -- | [theorems.<paragraph style>] (root ADR 0641)
    acTheorems :: !(Map Text TheoremSpec),
    -- | [math] number (root ADR 0641)
    acMathNumber :: !Text
  }

{- | An entry of a list of a channel of a plugin (golem-doc ADR 0007): the
key of its items, the body of the first of them, and where they are, in
document order.
-}
data ChannelEntry = ChannelEntry
  { ceKey :: !(Maybe Text),
    ceBody :: ![Inline],
    ceLocations :: ![(FileId, SrcSpan)]
  }
  deriving stock (Eq, Show, Generic)
  deriving anyclass (NFData)

-- | The values of the @doc@ namespace.
newtype DocValues = DocValues {dvChapterCount :: Integer}

data HeadingInfo = HeadingInfo
  { hiLevel :: !Int,
    hiNumbers :: !(Maybe [Integer]),
    hiNumberText :: !(Maybe Text),
    hiTitle :: ![Inline],
    hiAnchor :: !Text,
    hiFile :: !FileId
  }
  deriving stock (Eq, Show, Generic)
  deriving anyclass (NFData)

-- | A label as the references to it resolve: its target, and the texts of its number for @form=full@ and @form=bare@ (root ADR 0851).
data ReferredLabel = ReferredLabel
  { rlTarget :: !LabelTarget,
    -- | Nothing for a target whose number is not set by a format: a note, or an element without a number
    rlForms :: !(Maybe NumberForms)
  }

{- | The texts of a number set by a format (root ADR 0851): the whole of the
format, and the format without the characters before its first slot and
after its last.
-}
data NumberForms = NumberForms
  { nfFull :: !Text,
    nfBare :: !Text
  }

data LabelTarget = LabelTarget
  { ltSpan :: !SrcSpan,
    ltNumber :: !(Maybe Inline),
    ltTitle :: ![Inline],
    ltAnchor :: !Text,
    ltFile :: !FileId,
    -- | the channel and the number in the book of a note the label is on (root ADR 0422); Nothing for a block
    ltNote :: !(Maybe NoteTarget),
    -- | what [ref-page] writes for the target in an output without pages (root ADR 0858); Nothing when there is nothing to write
    ltPage :: !(Maybe PageReference)
  }
  deriving stock (Eq, Show, Generic)
  deriving anyclass (NFData)

{- | What [ref-page] writes in an output without pages (root ADR 0858): the
title of the target or of the last heading before it that has one, or the
number of the target.
-}
data PageReference = PageByTitle ![Inline] | PageByNumber !Inline
  deriving stock (Eq, Show, Generic)
  deriving anyclass (NFData)

-- | The channels of notes a label can be on (root ADR 0422).
data NoteChannelKind = FootnoteChannel | SidenoteChannel | EndnoteChannel
  deriving stock (Eq, Ord, Show, Enum, Bounded, Generic)
  deriving anyclass (NFData)

{- | A note a label is on (root ADR 0422): its channel and its number as the
assembly numbered it, which the PDF numbers again on its pages when the
notes are numbered per page.
-}
data NoteTarget = NoteTarget
  { ntChannel :: !NoteChannelKind,
    ntNumber :: !Int
  }
  deriving stock (Eq, Show, Generic)
  deriving anyclass (NFData)

-- | A citation occurrence in an already numbered S1 note (root ADR 0470).
data NoteCitationContext
  = NoteCitationContext
      { nccNoteSpan :: !SrcSpan,
        nccChannel :: !NoteChannelKind,
        nccNumber :: !Int,
        nccOccurrence :: !Int
      }
  | NoteCitationContextInDocument
      { nccNoteSpan :: !SrcSpan,
        nccChannel :: !NoteChannelKind,
        nccNumber :: !Int,
        nccOccurrence :: !Int,
        nccDocumentIndex :: !Int
      }
  deriving stock (Eq, Ord, Show, Generic)
  deriving anyclass (NFData)

data TocEntry = TocEntry
  { teLevel :: !Int,
    teNumber :: !(Maybe Text),
    teTitle :: ![Inline],
    teAnchor :: !Text,
    teFile :: !FileId,
    -- | the span of the heading block, the key of 'bookHeadings' (golem-driver ADR 0009)
    teSpan :: !SrcSpan
  }
  deriving stock (Eq, Show, Generic)
  deriving anyclass (NFData)

{- | Where an entry of the index points (docs/adr/0265): the page of a
mark, or the pages from the begin mark of a range to its end mark.
-}
data IndexLocator
  = AtMark !(FileId, SrcSpan)
  | Between !(FileId, SrcSpan) !(FileId, SrcSpan)
  deriving stock (Eq, Show, Generic)
  deriving anyclass (NFData)

{- | An entry of the index (docs/adr/0265): its terms and readings, where
it points in document order of the first mark of each, and its cross
references, each once, in the collation order of their targets.
-}
data IndexGroup = IndexGroup
  { igTerms :: ![IndexTerm],
    igReadings :: ![Text],
    igLocators :: ![IndexLocator],
    -- | the targets with the looks of their entries (root ADR 0789)
    igSee :: ![(SeeKind, [IndexTerm])]
  }
  deriving stock (Eq, Show, Generic)
  deriving anyclass (NFData)

{- | A term of the index (root ADR 0789): its characters, by which entries
are told apart, sorted and found by a reference, and the inlines it is set
as. A term without markup is one text without a place in the source.
-}
data IndexTerm = IndexTerm
  { itText :: !Text,
    itInlines :: ![Inline]
  }
  deriving stock (Eq, Show, Generic)
  deriving anyclass (NFData)

{- | The entries of the index under one heading, in collation order
(docs/adr/0265). The assembly makes the headings for every book; a book
without them leaves them out of its outputs.
-}
data IndexSection = IndexSection
  { isHeading :: !Text,
    isGroups :: ![IndexGroup]
  }
  deriving stock (Eq, Show, Generic)
  deriving anyclass (NFData)

-- | A visible separator's resolved, output-independent appearance (root ADR 0398).
data SeparatorAppearance
  = SeparatorTextAppearance !Int !Int !Text !Text !(Maybe Text)
  | SeparatorRuleAppearance !Int !Int !Text !(Maybe Integer) !Integer !(Maybe Text) !SeparatorStroke
  deriving stock (Eq, Show, Generic)
  deriving anyclass (NFData)

data SeparatorStroke
  = StrokeSolid
  | StrokeMulti ![Int]
  | StrokeDashed !Integer !Integer
  | StrokeDotted !Integer
  | StrokeJapaneseDots !Integer
  | StrokeWavy
  deriving stock (Eq, Show, Generic)
  deriving anyclass (NFData)

-- | A declared hanging indent: keep font-relative values until output.
data BibliographyHangingIndent = BibliographyIndentSp !Integer | BibliographyIndentZw !Rational
  deriving stock (Eq, Show, Generic)
  deriving anyclass (NFData)

data Book = Book
  { bookDocs :: ![Document],
    -- | The visible separators after style resolution, keyed also by name because Emet may assign one span to multiple results.
    bookSeparators :: !(Map (SrcSpan, Text) SeparatorAppearance),
    bookHeadings :: !(Map SrcSpan HeadingInfo),
    -- | the id in HTML of each heading, index mark and channel item (root ADR 0810)
    bookAnchors :: !(Map SrcSpan Text),
    bookFigures :: !(Map SrcSpan Text),
    -- | the listing number of each code block with a caption (golem-driver ADR 0023)
    bookListings :: !(Map SrcSpan Text),
    -- | the table number of each table with a caption (docs/adr/0262)
    bookTables :: !(Map SrcSpan Text),
    bookToc :: ![TocEntry],
    bookTocDepth :: !(Maybe Int),
    {- | each @index with the entries of its range under their headings, in
    document order (golem-doc ADR 0008, docs/adr/0265)
    -} bookIndexes :: ![(ListAt, [IndexSection])],
    {- | each @bibliography with the numbers of the citations of its range,
    in document order; without @bibliography, one list without a place over
    the whole book (golem-doc ADR 0008)
    -} bookBibliographies :: ![(Maybe ListAt, [(Text, Int)])],
    -- | Declared entry parts for each list and citation key.
    bookBibliographyEntries :: !(Map (Maybe ListAt, Text) [EntryPart Inline]),
    -- | The markup of the works cited, set in the entries and the marks and written in no document (root ADR 0790).
    bookBibliographyMarkup :: ![Document],
    -- | The markup of the frames of master pages, by the name of the frame (root ADR 0809); only the PDF sets it, so 'bookTexts' leaves it out.
    bookFrameMarkup :: !(Map Text FrameMarkupInlines),
    -- | Resolved labels, including empty labels, for declared list styles.
    bookBibliographyLabels :: !(Map (Maybe ListAt, Text) Text),
    -- | Declared hanging indent; Nothing retains legacy output.
    bookBibliographyHangingIndent :: !(Maybe BibliographyHangingIndent),
    -- | Prepared marks, retaining distinct items that share a plugin source span.
    bookCitationPieces :: !(Map SrcSpan [([CiteItem ()], [CitePiece])]),
    -- | Prepared note marks, with their full occurrence identity and source payload.
    bookNoteCitationPieces :: !(Map NoteCitationContext (SrcSpan, [CiteItem ()], [CitePiece])),
    -- | the list and the number of each citation mark, by its file and span
    bookCiteMarks :: !(Map (FileId, SrcSpan) (Maybe ListAt, Int)),
    bookLabels :: !(Map Text LabelTarget),
    bookReferenced :: !(Set Text),
    -- | the [ref-page] that write nothing in an output without pages, in the order they are resolved, with their labels (root ADR 0858)
    bookUnnamedPages :: ![(SrcSpan, Text)],
    {- | the chapter of the manifest of each document, in the order of
    'bookDocs' (golem-driver ADR 0018, 0026); a document past its end is a
    chapter of its own
    -} bookChapterOf :: ![Int],
    {- | each @channel in document order: its place, its channel and its
    entries (golem-doc ADR 0007)
    -} bookChannels :: ![(ListAt, Text, [ChannelEntry])],
    -- | the channels the plugins declare, by name
    bookChannelDecls :: !(Map Text ChannelDecl),
    -- | Per-file overrides for heading levels and captions (Golem ADR 0372).
    bookTitleSeparators :: !(Map (FileId, Maybe Int) Text),
    {- | the title formats of the numbered headings by their file and level,
    and of the numbered captions by their file (root ADR 0463), the values
    of their variables in place
    -} bookTitleFormats :: !(Map (FileId, Maybe Int) [TitlePiece]),
    -- | [theorems.<style>] name-style by paragraph style name (root ADR 0641)
    bookTheoremNameStyles :: !(Map Text Text),
    {- | the images plugins made for figures, by the source of the figure
    (docs/adr/0123); the outputs read them instead of a file of the project
    -} bookImages :: !(Map Text ByteString),
    -- | Layout drawings returned by Emet, by the source of the figure.
    bookDrawings :: !(Map Text ResolvedDrawing),
    -- | the pictures of TikZ in the lines by their names ('Golem.Doc.Made.pictureKey'), once an output has drawn them (root ADR 0786)
    bookLinePictures :: !(Map Text LinePicture)
  }
  deriving stock (Generic)
  deriving anyclass (NFData)

{- | Everything the outputs set from inlines: the documents, and the markup of
the works cited (root ADR 0790). What a font or a picture is needed for is
looked for here.
-}
bookTexts :: Book -> [Document]
bookTexts book = bookDocs book <> bookBibliographyMarkup book

{- | The book of a PDF, whose 'bookTexts' have the markup of the frames of
master pages too (root ADR 0809): its fonts are looked for as those of the
markup of the bibliography. The other outputs have no master pages.
-}
withFrameMarkup :: Book -> Book
withFrameMarkup book = book {bookBibliographyMarkup = bookBibliographyMarkup book <> [Document (spanFile sp) [Block sp Nothing Nothing (Paragraph Nothing is)] | FrameMarkupInlines o e <- Map.elems (bookFrameMarkup book), is@(i : _) <- map miInlines [o, e], let sp = inlineSpan i]}

{- | The book of an output without pages (root ADR 0850): a table of contents
set by hand is the list of a @toc without a body.
-}
automaticToc :: Book -> Book
automaticToc book = book {bookDocs = [Document fid (automaticTocBlocks bs) | Document fid bs <- bookDocs book]}

{- | A picture of TikZ in a line (root ADR 0786): its width, and its height
and depth from the baseline, in the size of the type of the body, and the
images for HTML, EPUB and Markdown.
-}
data LinePicture = LinePicture
  { lpWidth :: !Rational,
    lpHeight :: !Rational,
    lpDepth :: !Rational,
    lpImage :: !(Maybe Text),
    -- | the image turned a quarter clockwise, for the vertical pages of HTML and EPUB
    lpTurned :: !(Maybe Text)
  }
  deriving stock (Eq, Show, Generic)
  deriving anyclass (NFData)

-- | The book for an output whose lines are horizontal or vertical: its pictures have only the images that go with them.
withPictureDirection :: Bool -> Book -> Book
withPictureDirection vertical book = book {bookLinePictures = Map.map one (bookLinePictures book)}
  where
    one p = if vertical then p {lpImage = Nothing} else p {lpTurned = Nothing}

-- | The width, the height and the depth of a picture in a line, 0 before it is drawn.
linePictureSize :: Book -> Text -> (Rational, Rational, Rational)
linePictureSize book key = maybe (0, 0, 0) (\p -> (lpWidth p, lpHeight p, lpDepth p)) (Map.lookup key (bookLinePictures book))

{- | The place of a list of a channel: the file and the span of its block
(golem-doc ADR 0008).
-}
type ListAt = (FileId, SrcSpan)

{- | Citation marks in collection order, including notes inside ruby.
Raw ruby marks outside notes retain their legacy collection scope.
-}
bookCitationItems :: Book -> [(SrcSpan, [CiteItem ()])]
bookCitationItems book = concat [bodyCitationItems body | Document _ blocks <- bookDocs book, Block _ _ _ body <- allBlocks blocks]

-- | A prepared mark, or the legacy numeric representation.
citationPiecesFor :: Book -> SrcSpan -> [(CiteItem r, Maybe Int)] -> [CitePiece]
citationPiecesFor book sp items = fromMaybe (citationPieces renderIRNumber items) (resolvedCitationPieces book sp (map fst items))

-- | A span is not a unique identity for plugin-generated marks.
resolvedCitationPieces :: Book -> SrcSpan -> [CiteItem r] -> Maybe [CitePiece]
resolvedCitationPieces book sp items = Map.lookup sp (bookCitationPieces book) >>= lookup (map void items)

-- | A note-local mark when prepared, otherwise exactly the legacy lookup.
citationPiecesInNoteFor :: Book -> Maybe NoteCitationContext -> SrcSpan -> [(CiteItem r, Maybe Int)] -> [CitePiece]
citationPiecesInNoteFor book context sp items =
  fromMaybe (citationPiecesFor book sp items) (context >>= \at -> resolvedNoteCitationPieces book at sp (map fst items))

-- | A document-scoped key precedes an old key; either must match source and items.
resolvedNoteCitationPieces :: Book -> NoteCitationContext -> SrcSpan -> [CiteItem r] -> Maybe [CitePiece]
resolvedNoteCitationPieces book context sp items =
  case Map.lookup context table <|> legacy of
    Just (at, expected, pieces) | at == sp && expected == map void items -> Just pieces
    _ -> Nothing
  where
    table = bookNoteCitationPieces book
    legacy = case context of
      NoteCitationContextInDocument {} -> Map.lookup (NoteCitationContext (nccNoteSpan context) (nccChannel context) (nccNumber context) (nccOccurrence context)) table
      NoteCitationContext {} -> Nothing

-- | A label and its separating space, with the legacy number as fallback.
bibliographyLabelFor :: Book -> Maybe ListAt -> Text -> Int -> Text
bibliographyLabelFor book at key number =
  let label = Map.findWithDefault ("[" <> T.pack (show number) <> "]") (at, key) (bookBibliographyLabels book)
   in if T.null label then "" else label <> " "

-- | The entries resolved for this list, with legacy entries as fallback.
bibliographyEntriesFor :: Book -> Maybe ListAt -> Map Text [EntryPart Inline] -> Map Text [EntryPart Inline]
bibliographyEntriesFor book at = Map.union (Map.fromList [(key, parts) | ((place, key), parts) <- Map.toList (bookBibliographyEntries book), place == at])

{- | The number of a citation mark: its number in the list it belongs to
(golem-doc ADR 0008). The key decides it, so two marks a plugin puts out
at one span keep their own numbers.
-}
citeNumber :: Book -> SrcSpan -> Text -> Maybe Int
citeNumber book sp k = do
  (at, _) <- Map.lookup (spanFile sp, sp) (bookCiteMarks book)
  lookup at (bookBibliographies book) >>= lookup k

{- | The entries of the table of contents within the depth of @toc, in
order; every entry without @toc (golem-epub ADR 0002). The EPUB
navigation document and the HTML index page use it.
-}
tocWithinDepth :: Book -> [TocEntry]
tocWithinDepth book = [e | e <- bookToc book, maybe True (teLevel e <=) (bookTocDepth book)]

-- | The citations of the @bibliography at a block span.
bibliographyAt :: Book -> SrcSpan -> [(Text, Int)]
bibliographyAt book sp = fromMaybe [] (lookup (Just (spanFile sp, sp)) (bookBibliographies book))

-- | The entries of the @channel at a block span (golem-doc ADR 0007).
channelAt :: Book -> SrcSpan -> [ChannelEntry]
channelAt book sp = concat [es | (at, _, es) <- bookChannels book, at == (spanFile sp, sp)]

-- | The entries of the @index at a block span under their headings.
indexAt :: Book -> SrcSpan -> [IndexSection]
indexAt book sp = fromMaybe [] (lookup (spanFile sp, sp) (bookIndexes book))

{- | The documents of the book by chapter of the manifest, in order
(golem-driver ADR 0026).
-}
bookChapters :: Book -> [[Document]]
bookChapters book = map (map snd) (groupOn fst (zip chapterKeys (bookDocs book)))
  where
    chapterKeys = map Just (bookChapterOf book) <> map (const Nothing) [length (bookChapterOf book) ..]
    groupOn _ [] = []
    groupOn f (x : xs) = case f x of
      Nothing -> [x] : groupOn f xs
      k -> let (same, rest) = span ((== k) . f) xs in (x : same) : groupOn f rest

{- | The title of the list of notes at the end of a chapter (golem-driver
ADR 0026): 注 in a book whose primary language subtag is ja, Notes otherwise.
-}
notesTitle :: Text -> Text
notesTitle lang = if T.toLower (T.takeWhile (/= '-') lang) == "ja" then "注" else "Notes"

{- | The title of the list of endnotes at the end of a chapter (root ADR
0412): 後注 in a book whose primary language subtag is ja, Endnotes
otherwise, as 'notesTitle' tells them.
-}
endnotesTitle :: Text -> Text
endnotesTitle lang = if T.toLower (T.takeWhile (/= '-') lang) == "ja" then "後注" else "Endnotes"

{- | The inlines of a block, the notes among them, in order, through lists,
definition lists, tables and captions (golem-driver ADR 0018, 0026), each
with the language of its place: that of the innermost language span or
block around it (docs/adr ADR 0187).
-}
blockNotes :: Maybe Text -> Block -> [(Maybe Text, Inline)]
blockNotes outer (Block _ _ blang body) = case body of
  Paragraph _ is -> noteInlines l is
  Heading _ _ is -> noteInlines l is
  BulletList items -> concatMap (concatMap (blockNotes l) . itemBlocks) items
  OrderedList items -> concatMap (concatMap (blockNotes l) . itemBlocks) items
  DefList gs -> concatMap (\(DefGroup ts ds) -> concatMap (noteInlines l) ts <> concatMap (concatMap (blockNotes l)) ds) gs
  TableBlock t -> maybe [] (noteInlines l) (tableCaption t) <> concatMap (noteInlines l) (tableHeader t) <> concatMap (concatMap (noteInlines l)) (tableRows t)
  CodeBlock c -> maybe [] (noteInlines l) (codeCaption c)
  FigureBlock f -> concatMap (blockNotes l) (figCaption f)
  FrameBlock _ bs -> concatMap (blockNotes l) bs
  QuoteBlock bs -> concatMap (blockNotes l) bs
  TheoremBlock _ _ is -> noteInlines l is
  TocBlock _ bs -> concatMap (blockNotes l) bs
  _ -> []
  where
    l = blang <|> outer

-- The note body has ordinary inlines even when the call is in a ruby base.
-- Reconstruct only note nodes; do not widen or alter the public inline IR.
noteInlines :: Maybe Text -> [InlineF r] -> [(Maybe Text, Inline)]
noteInlines outer = concatMap $ \case
  Note sp n label body -> [(outer, Note sp n label body)]
  Sidenote sp n label body -> [(outer, Sidenote sp n label body)]
  Endnote sp n label body -> [(outer, Endnote sp n label body)]
  Ruby _ _ a -> noteInlines outer (raBase a)
  Kenten _ _ xs -> noteInlines outer xs
  Color _ _ xs -> noteInlines outer xs
  CharStyle _ _ xs -> noteInlines outer xs
  OpenTypeFeatures _ _ _ xs -> noteInlines outer xs
  FontAxes _ _ _ xs -> noteInlines outer xs
  FontFallback _ _ xs -> noteInlines outer xs
  Outlined _ xs -> noteInlines outer xs
  Lang _ language xs -> noteInlines (Just language) xs
  Resolved _ _ _ xs -> noteInlines outer xs
  Distribute _ _ xs -> noteInlines outer xs
  Boxed _ _ xs -> noteInlines outer xs
  _ -> []

-- | The notes of 'blockNotes' or 'noteInlines', each with those in its body after it, as the numbers count them.
withInnerNotes :: [(Maybe Text, Inline)] -> [(Maybe Text, Inline)]
withInnerNotes = concatMap $ \(l, note) -> (l, note) : withInnerNotes (concatMap (blockNotes l) (bodyOf note))
  where
    bodyOf = \case
      Note _ _ _ body -> body
      Sidenote _ _ _ body -> body
      Endnote _ _ _ body -> body
      _ -> []

-- | Sidenotes under inline wrappers, without crossing a note body or a link.
inlineSidenotes :: [Inline] -> [(Maybe Text, SrcSpan, Int, [Block])]
inlineSidenotes is = [(language, sp, n, body) | (language, Sidenote sp n _ body) <- noteInlines Nothing is]

{- | The notes of a document in order: their spans, numbers and bodies
(golem-driver ADR 0026). A body is in a language span of the language of
the place of its mark, if that has one (docs/adr ADR 0187).
-}
documentNotes :: Document -> [(SrcSpan, Int, [[Inline]])]
documentNotes (Document _ bs) = [(sp, n, [inLang sp (pl <|> l) is | Block _ _ pl (Paragraph _ is) <- body]) | (l, Note sp n _ body) <- withInnerNotes (concatMap (blockNotes Nothing) bs)]

-- | The endnotes of a document in order, as 'documentNotes' gives the notes (root ADR 0412).
documentEndnotes :: Document -> [(SrcSpan, Int, [[Inline]])]
documentEndnotes (Document _ bs) = [(sp, n, [inLang sp (pl <|> l) is | Block _ _ pl (Paragraph _ is) <- body]) | (l, Endnote sp n _ body) <- withInnerNotes (concatMap (blockNotes Nothing) bs)]

{- | The paragraphs of the body of a note with their inlines changed in
an applicative (docs/adr/0263); the other blocks as they are.
-}
traverseNoteBody :: (Applicative f) => ([Inline] -> f [Inline]) -> [Block] -> f [Block]
traverseNoteBody f = traverse $ \case
  b@(Block _ _ _ (Paragraph st is)) -> (\is' -> b {blockBody = Paragraph st is'}) <$> f is
  b -> pure b

{- | The nodes the book finds by their places, told apart (root ADR 0810): each
of those at one range has its order there, from 0, through every document and
whatever its kind, as the PDF finds nodes of several kinds in one table.
-}
tellApart :: [Document] -> [Document]
tellApart docs = evalState (traverse (traversePlaced (const place)) docs) Map.empty
  where
    place sp = state $ \seen ->
      let n = Map.findWithDefault 0 sp seen
       in (sp {spanNth = n}, Map.insert sp (n + 1) seen)

{- | The ids of the headings, the index marks and the channel items (root ADR
0810): the label of a heading, or the kind, the file and the start of the
range, followed in one document by -2, -3, ... from the second of one name.
-}
anchorsOf :: [Document] -> Map SrcSpan Text
anchorsOf = Map.fromList . concatMap (concat . snd . mapAccumL named Map.empty . getConst . traversePlaced (\p sp -> Const [(p, sp)]))
  where
    named seen (p, sp) = case p of
      PlacedHeading (Just l) -> (seen, [(sp, l)])
      PlacedHeading Nothing -> auto "h"
      PlacedIndexMark -> auto "i"
      PlacedItem channel -> auto ("c-" <> channel)
      PlacedOther -> (seen, [])
      where
        auto kind =
          let FileId f = spanFile sp
              name = kind <> "-" <> T.pack (show f) <> "-" <> T.pack (show (spanStart sp))
              n = Map.findWithDefault (1 :: Int) name seen
           in (Map.insert name (n + 1) seen, [(sp, if n == 1 then name else name <> "-" <> T.pack (show n))])

-- | The id of a heading, an index mark or a channel item (root ADR 0810).
htmlIdAt :: Book -> SrcSpan -> Text
htmlIdAt book sp = Map.findWithDefault "" sp (bookAnchors book)

-- | The number format of the headings of a level.
headingFormat :: AssembleConfig -> Int -> Text
headingFormat cfg l = fromMaybe (defaultHeadingFormat l) (Map.lookup l (acHeadingFormats cfg))

-- | @{n}@, @{1}.{n}@, ... @{1}.{2}.{3}.{4}.{5}.{n}@ by the level (docs/adr/0188).
defaultHeadingFormat :: Int -> Text
defaultHeadingFormat l = T.intercalate "." ([T.pack ("{" <> show k <> "}") | k <- [1 .. min 5 (l - 1)]] <> ["{n}"])

-- | The levels of headings (docs/adr/0188).
headingLevels :: Int
headingLevels = 6

-- ------------------------------------------------------------------ numbering

data NumSt = NumSt
  { nsCounters :: ![Integer], -- current numbers by level (1-based index)

    -- | active @nonumber heading level; deeper headings stay unnumbered until a heading of this level or shallower (root ADR 0648)
    nsUnnumberedScope :: !(Maybe Int),
    nsChapter :: !(Maybe Integer),
    nsFigure :: !Integer,
    nsHeadings :: !(Map SrcSpan HeadingInfo),
    nsFigures :: !(Map SrcSpan (Maybe Integer, Integer)),
    -- | the counter of code blocks with a caption, apart from figures (golem-driver ADR 0023)
    nsListing :: !Integer,
    nsListings :: !(Map SrcSpan (Maybe Integer, Integer)),
    -- | the counter of tables with a caption, apart from figures and code blocks (docs/adr/0262)
    nsTable :: !Integer,
    nsTables :: !(Map SrcSpan (Maybe Integer, Integer)),
    -- | theorem-like paragraph counters and assigned numbers (root ADR 0641)
    nsTheoremCounts :: !(Map Text Integer),
    nsTheorems :: !(Map SrcSpan (Maybe (Maybe Integer, Integer), TheoremSpec)),
    -- | display math equation counter and assigned row numbers (root ADR 0641)
    nsMathCount :: !Integer,
    nsMathRows :: !(Map SrcSpan (Maybe Integer, Integer)),
    nsDiags :: ![Diagnostic]
  }

numberDocs :: AssembleConfig -> Map SrcSpan Text -> [Document] -> NumSt
numberDocs cfg anchors docs = execState (mapM_ doc docs) (NumSt (replicate headingLevels 0) Nothing Nothing 0 Map.empty Map.empty 0 Map.empty 0 Map.empty Map.empty Map.empty 0 Map.empty [])
  where
    doc (Document fid bs) = mapM_ (blk fid) bs
    blk fid whole@(Block sp _ lang b) = case b of
      Heading l a is -> do
        st <- get
        let cs = nsCounters st
            scope = case nsUnnumberedScope st of
              Just lu | l > lu -> Just lu
              _ -> Nothing
            unnumbered = haNoNumber a || (isJust scope && isNothing (haNumber a))
            scope'
              | haNoNumber a = Just (fromMaybe l scope)
              | otherwise = scope
            (cs', nums)
              -- it takes no number at its level, and still resets the deeper levels (the specification of the headings)
              | unnumbered = (take l cs <> replicate (headingLevels - l) 0, Nothing)
              | otherwise =
                  let cur = cs !! (l - 1)
                      n = maybe (cur + 1) toInteger (haNumber a)
                      upd = take (l - 1) cs <> [n] <> replicate (headingLevels - l) 0
                   in (upd, Just (take l upd))
            fmt = headingFormat cfg l
            numWritten = (\ns -> formatNumber fmt ns (Just (head' ns))) <$> nums
            -- G04012: a number the format cannot write leaves the heading without its number text (docs/adr/0213)
            numText = numWritten >>= either (const Nothing) Just
            unwritable = [unwritableNumber "G04012" ("[headings." <> T.pack (show l) <> "]") fmt sp u | Just (Left u) <- [numWritten]]
            chapter = if l == 1 then head' <$> nums else nsChapter st
            figureReset = if l == 1 then 0 else nsFigure st
            -- the title of the copies, without the anchors of lists and the notes (docs/adr/0145, root ADR 0857)
            -- the language of the heading wraps the whole title of the copies (docs/adr ADR 0187)
            written = fromMaybe is (haTocTitle a)
            title = case titleCopy written of
              [] | not (null written) -> []
              -- a tag of what an import could not convert is its words in the copies (root ADR 0834)
              copy -> inLang sp lang (unconvertedAsText copy)
            info = HeadingInfo l nums numText title (Map.findWithDefault "" sp anchors) fid
            -- G04007: @number equal to the number it would get without it (golem-syntax ADR 0002)
            -- inside a @nonumber scope, a heading without @number gets no number, so @number is not redundant (root ADR 0648)
            redundant = [redundantNumber cfg sp n | not (haNoNumber a), isNothing scope, Just n <- [toInteger <$> haNumber a], n == cs !! (l - 1) + 1]
        put
          st
            { nsDiags = nsDiags st <> redundant <> unwritable,
              nsCounters = cs',
              nsUnnumberedScope = scope',
              nsChapter = if l == 1 then chapter else nsChapter st,
              nsFigure = figureReset,
              nsListing = if l == 1 then 0 else nsListing st,
              nsTable = if l == 1 then 0 else nsTable st,
              nsTheoremCounts = if l == 1 then Map.empty else nsTheoremCounts st,
              nsMathCount = if l == 1 then 0 else nsMathCount st,
              nsHeadings = Map.insert sp info (nsHeadings st)
            }
      -- a figure with @nonumber takes no number and uses none up (docs/adr/0200)
      FigureBlock f -> do
        unless (figNoNumber f) $ do
          st <- get
          let n = nsFigure st + 1
          put st {nsFigure = n, nsFigures = Map.insert sp (nsChapter st, n) (nsFigures st)}
        mapM_ (blk fid) (figCaption f)
      -- a code block with a caption has a listing number (golem-driver ADR 0023), unless it has @nonumber (docs/adr/0200)
      CodeBlock Code {codeCaption = Just _, codeNoNumber = False} -> do
        st <- get
        let n = nsListing st + 1
        put st {nsListing = n, nsListings = Map.insert sp (nsChapter st, n) (nsListings st)}
      -- a table with a caption has a table number, unless it has @nonumber (docs/adr/0262)
      TableBlock Table {tableCaption = Just _, tableNoNumber = False} -> do
        st <- get
        let n = nsTable st + 1
        put st {nsTable = n, nsTables = Map.insert sp (nsChapter st, n) (nsTables st)}
      -- the formulas of a paragraph take their numbers in the order of the document, as those of their own do (root ADR 0783)
      TheoremBlock stRef hd _ -> do
        forM_ (guard (isJust (thTitle hd)) *> Map.lookup (styleRefName stRef) (acTheorems cfg)) $ \ts -> do
          st <- get
          if thsNumbered ts
            then do
              let counter = thsCounter ts
                  n = Map.findWithDefault 0 counter (nsTheoremCounts st) + 1
              put
                st
                  { nsTheoremCounts = Map.insert counter n (nsTheoremCounts st),
                    nsTheorems = Map.insert sp (Just (nsChapter st, n), ts) (nsTheorems st)
                  }
            else put st {nsTheorems = Map.insert sp (Nothing, ts) (nsTheorems st)}
        formulas whole
      Paragraph _ _ -> formulas whole
      MathBlock _ -> formulas whole
      QuoteBlock bs -> mapM_ (blk fid) bs
      BulletList items -> mapM_ (mapM_ (blk fid) . itemBlocks) items
      OrderedList items -> mapM_ (mapM_ (blk fid) . itemBlocks) items
      DefList gs -> mapM_ (mapM_ (mapM_ (blk fid)) . dgDefs) gs
      -- nothing in the body of @toc takes a number: G04017 (root ADR 0850)
      _ -> pure ()
    formulas b = mapM_ numberMathRow [r | (_, _, m) <- displayedFormulas b, r <- mathBlockRows m]
    numberMathRow r
      | mathRowNumbered r && isNothing (mathRowTag r) = do
          st <- get
          let n = nsMathCount st + 1
          put st {nsMathCount = n, nsMathRows = Map.insert (mathRowSpan r) (nsChapter st, n) (nsMathRows st)}
      | otherwise = pure ()
    head' = \case
      (x : _) -> x
      [] -> 0

-- ------------------------------------------------------------------ assembly

assemble ::
  AssembleConfig ->
  -- | evaluates a deferred expression of the inline at the span
  (DocValues -> SrcSpan -> DeferredExpr -> Either Diagnostic Text) ->
  [Document] ->
  (Book, [Diagnostic])
assemble cfg evalDeferred docs0 =
  let (docs1, blankDiags) = droppedBlankLines (acPageLines cfg) docs0
      docs = map withTheoremGroups docs1
      anchors = anchorsOf docs
      ns = numberDocs cfg anchors docs
      figureWritten = Map.map (\(ch, n) -> formatNumber (acFigureFormat cfg) [n] ch) (nsFigures ns)
      listingWritten = Map.map (\(ch, n) -> formatNumber (acListingFormat cfg) [n] ch) (nsListings ns)
      tableWritten = Map.map (\(ch, n) -> formatNumber (acTableFormat cfg) [n] ch) (nsTables ns)
      theoremWritten = Map.mapMaybe (\(mnum, ts) -> (\(ch, n) -> formatNumber (thsNumber ts) [n] ch) <$> mnum) (nsTheorems ns)
      mathWritten = Map.map (\(ch, n) -> formatNumber (acMathNumber cfg) [n] ch) (nsMathRows ns)
      -- G04013, G04014 and G04100: a number the format cannot write leaves the block without its number text (docs/adr/0213, docs/adr/0262)
      unwritableErrors =
        [unwritableNumber "G04013" "[figures]" (acFigureFormat cfg) sp u | (sp, Left u) <- Map.toList figureWritten]
          <> [unwritableNumber "G04014" "[code]" (acListingFormat cfg) sp u | (sp, Left u) <- Map.toList listingWritten]
          <> [unwritableNumber "G04100" "[tables]" (acTableFormat cfg) sp u | (sp, Left u) <- Map.toList tableWritten]
          <> [ unwritableNumber "G04100" "[theorems]" (thsNumber ts) sp u
             | (sp, Left u) <- Map.toList theoremWritten,
               Just (_, ts) <- [Map.lookup sp (nsTheorems ns)]
             ]
          <> [unwritableNumber "G04100" "[math]" (acMathNumber cfg) sp u | (sp, Left u) <- Map.toList mathWritten]
      -- G04004 for figures, tables and code blocks (golem-driver ADR 0023, docs/adr/0262)
      outside fmt numbered =
        [ diagnostic "G04004" Error sp "章の外にある図版、表、コードには、章番号を使う番号を振れません。章は番号を持つ階層 1 の見出しから始まります。番号を振らないなら @nonumber を付けます"
        | formatUsesChapter fmt,
          (sp, (Nothing, _)) <- Map.toList numbered
        ]
      theoremOutside =
        [ diagnostic "G04004" Error sp "章の外にある定理には、章番号を使う番号を振れません。章は番号を持つ階層 1 の見出しから始まります。"
        | (sp, (Just (Nothing, _), ts)) <- Map.toList (nsTheorems ns),
          formatUsesChapter (thsNumber ts)
        ]
      figureErrors =
        outside (acFigureFormat cfg) (nsFigures ns)
          <> outside (acListingFormat cfg) (nsListings ns)
          <> outside (acTableFormat cfg) (nsTables ns)
          <> outside (acMathNumber cfg) (nsMathRows ns)
          <> theoremOutside
      -- the labels of notes take the numbers the notes take in the book (root ADR 0422)
      (labels, labelDiags) = collectLabels cfg ns (renumberNotes cfg docs)
      chapterCount = toInteger (length [() | HeadingInfo {hiLevel = 1, hiNumbers = Just _} <- Map.elems (nsHeadings ns)])
      dv = DocValues chapterCount
      (docs', (refd, unnamed, resolveDiags)) = runState (mapM (resolveDoc labels dv evalDeferred) docs) (Set.empty, [], [])
      docsFinal = applyTheoremsAndMath cfg theoremWritten mathWritten (renumberNotes cfg docs')
      tocs = [(d, sp, held) | Document _ bs <- docs, Block sp _ _ body <- outsideTocBodies bs, Just (d, held) <- [tocOf body]]
      tocDiags = case tocs of
        ((_, firstToc, _) : rest) ->
          [ (diagnostic "G04002" Error sp "@toc は文書に一つだけ置けます") {diagRelated = [(firstToc, "最初の @toc")]}
          | (_, sp, _) <- rest
          ]
        [] -> []
      toc =
        [ TocEntry (hiLevel h) (hiNumberText h) (hiTitle h) (hiAnchor h) (hiFile h) sp
        | (sp, _, h) <- listedHeadings
        ]
      listedHeadings =
        [ (sp, label, h)
        | Document _ bs <- docs,
          Block sp label _ (Heading _ a _) <- outsideTocBodies bs,
          not (haNoToc a),
          Just h <- [Map.lookup sp (nsHeadings ns)]
        ]
      -- what a body of @toc cannot hold, and the headings the first one leaves out (root ADR 0850)
      tocBodyDiags =
        concat [tocBodyErrors (\name -> maybe False thsNumbered (Map.lookup name (acTheorems cfg))) held | (_, _, Just held) <- tocs]
          <> [ missingFromToc tocSpan sp label
             | (d, tocSpan, Just held) <- take 1 tocs,
               let shown = tocReferences (NE.toList held),
               (sp, label, h) <- listedHeadings,
               hiLevel h <= d,
               maybe True (`Set.notMember` shown) label
             ]
      (bibliographies, citeMarks) = numberCitations docs
      -- with the values of the terms, which the marks of the output have too (root ADR 0789)
      (indexes, indexDiags) = indexLists docs'
   in ( Book
          { bookDocs = docsFinal,
            bookSeparators = Map.empty,
            bookHeadings = nsHeadings ns,
            bookAnchors = anchors,
            bookFigures = Map.mapMaybe (either (const Nothing) Just) figureWritten,
            bookListings = Map.mapMaybe (either (const Nothing) Just) listingWritten,
            bookTables = Map.mapMaybe (either (const Nothing) Just) tableWritten,
            bookToc = toc,
            bookTocDepth = case tocs of
              ((d, _, _) : _) -> Just d
              [] -> Nothing,
            bookIndexes = indexes,
            bookBibliographies = bibliographies,
            bookBibliographyEntries = Map.empty,
            bookBibliographyMarkup = [],
            bookFrameMarkup = Map.empty,
            bookBibliographyLabels = Map.empty,
            bookBibliographyHangingIndent = Nothing,
            bookCitationPieces = Map.empty,
            bookNoteCitationPieces = Map.empty,
            bookCiteMarks = citeMarks,
            bookLabels = rlTarget <$> labels,
            bookReferenced = refd,
            bookUnnamedPages = unnamed,
            bookChapterOf = acChapterOf cfg,
            bookChannels = channelLists (acChannels cfg) docs',
            bookChannelDecls = acChannels cfg,
            bookTitleSeparators = Map.empty,
            bookTitleFormats = Map.empty,
            bookTheoremNameStyles = Map.map thsNameStyle (acTheorems cfg),
            bookImages = Map.empty,
            bookDrawings = Map.empty,
            bookLinePictures = Map.empty
          },
        sortDiagnostics (nsDiags ns <> figureErrors <> unwritableErrors <> labelDiags <> resolveDiags <> tocDiags <> tocBodyDiags <> listNumberNotices cfg docs <> trailingBreaks docs <> blankDiags <> indexDiags <> shortTitleNotes docs)
      )

{- | G04107 (root ADR 0857): each note of a short title (@toc-title), at the
note, those in the body of a note too. No output has them, for the copies
of the title drop the notes.
-}
shortTitleNotes :: [Document] -> [Diagnostic]
shortTitleNotes docs =
  [ diagnostic "G04107" Warning sp "短い題（@toc-title）に書いた注は、どの出力にも出ません"
  | Document _ bs <- docs,
    Block _ _ _ (Heading _ attrs _) <- allBlocks bs,
    Just title <- [haTocTitle attrs],
    sp <- noteSpans title
  ]
  where
    noteSpans is =
      concat
        [ case note of
            Note sp _ _ body -> sp : inBody body
            Sidenote sp _ _ body -> sp : inBody body
            Endnote sp _ _ body -> sp : inBody body
            _ -> []
        | (_, note) <- noteInlines Nothing is
        ]
    inBody = concatMap noteSpans . noteParagraphs

{- | A title as the table of contents and the references copy it (root ADR
0857): without the notes and the anchors of lists ('withoutAnchors'), and
no title when nothing but spaces is left of one that had any.
-}
titleCopy :: [Inline] -> [Inline]
titleCopy is
  | any anchoredInline is && drawsNothing copy = []
  | otherwise = copy
  where
    copy = withoutAnchors is

-- | The depth of a table of contents, and its body when it is set by hand (root ADR 0850).
tocOf :: BlockBody -> Maybe (Int, Maybe (NonEmpty Block))
tocOf = \case
  ChannelOutput (TocOutput d) -> Just (d, Nothing)
  TocBlock d held -> Just (d, Just held)
  _ -> Nothing

-- | G04018 (root ADR 0850): a heading that a @toc without a body would list and the body does not refer to.
missingFromToc :: SrcSpan -> SrcSpan -> Maybe Text -> Diagnostic
missingFromToc tocSpan sp label = (diagnostic "G04018" Warning sp message) {diagRelated = [(tocSpan, "本体のある @toc")]}
  where
    message = case label of
      Just l -> "この見出しへの参照が @toc の本体にありません。本体に [ref-title " <> l <> "] か [ref-page " <> l <> "] を書きます"
      Nothing -> "この見出しにラベルがないので、@toc の本体から参照できません。見出しに @label を付け、本体に [ref-title] か [ref-page] を書きます"

{- | G04012, G04013 and G04014 (docs/adr/0213): the first slot of the
number format of a block, from the left, whose notation cannot write its
number, at the block, whatever the target.
-}
unwritableNumber :: Text -> Text -> Text -> SrcSpan -> Unwritable -> Diagnostic
unwritableNumber code key fmt sp u =
  diagnostic code Error sp (key <> " の number " <> fmt <> " の {" <> uwSlot u <> "} では、" <> T.pack (show (uwNumber u)) <> " を表せません")

-- | G04007 at the @number line of the block (golem-syntax ADR 0002).
redundantNumber :: AssembleConfig -> SrcSpan -> Integer -> Diagnostic
redundantNumber cfg sp n =
  -- the evaluation, which wrote the table, gives no order (root ADR 0810)
  notice "G04007" (Map.findWithDefault sp sp {spanNth = 0} (acNumberSites cfg)) ("@number " <> T.pack (show n) <> " は自動で振られる番号と同じです")

{- | G04007 for the items of numbered lists. An attribute before an item
makes a list of its own, which without the attribute would continue the
list right before it; so a list right after a numbered list counts on from
the last number of that list.
-}
listNumberNotices :: AssembleConfig -> [Document] -> [Diagnostic]
listNumberNotices cfg = concatMap (blocks . docBlocks)
  where
    blocks = snd . foldl step (Nothing, [])
    step (prev, acc) (Block sp _ _ body) = case body of
      OrderedList items ->
        let start = maybe 1 (+ 1) prev
            nums = numbersFrom start items
            autos = start : map (+ 1) nums
            found =
              [ redundantNumber cfg (if i == 0 then sp else itemSpan sp it) n
              | (i, it, auto) <- zip3 [0 :: Int ..] items autos,
                Just n <- [toInteger <$> itemNumber it],
                n == auto
              ]
         in (lastMaybe nums, acc <> found <> concatMap (blocks . itemBlocks) items)
      _ -> (Nothing, acc <> concatMap blocks (inner body))
    inner = \case
      BulletList items -> map itemBlocks items
      DefList gs -> concatMap dgDefs gs
      FigureBlock f -> [figCaption f]
      FrameBlock _ bs -> [bs]
      QuoteBlock bs -> [bs]
      TocBlock _ bs -> [NE.toList bs]
      _ -> []
    numbersFrom _ [] = []
    numbersFrom next (ListItem n _ : rest) = let k = maybe next toInteger n in k : numbersFrom (k + 1) rest
    itemSpan sp it = case itemBlocks it of
      (Block bsp _ _ _ : _) -> bsp
      [] -> sp
    lastMaybe = \case
      [] -> Nothing
      xs -> Just (last xs)

{- | G04008 for the page and column breaks at the end of the last file: the
book drops them (golem-syntax ADR 0002). The breaks at the end of another
file act on the next file.
-}
trailingBreaks :: [Document] -> [Diagnostic]
trailingBreaks docs = case reverse docs of
  (Document _ bs : _) ->
    [ notice "G04008" sp "本の最後の改ページは効果がありません"
    | Block sp _ _ _ <- reverse (takeWhile isBreak (reverse bs))
    ]
  [] -> []
  where
    isBreak b = case blockBody b of
      ForcedBreak _ -> True
      _ -> False

{- | The blank lines that have no effect (docs/adr ADR 0046, root ADR 0740),
dropped from every output: G04009 for those at the end of the book, with
only breaks, controls of page breaks and other blank lines after them;
G04010 for those right before a page or column break, past the controls and
other blank lines, across the files too. Both G04009 and G04010 are emitted
when a blank line is at the end of the book and before a forced break. The
blocks stay in their files. Then G04011 for the runs of the blank lines
that remain, with only controls of page breaks between them, whose sum is
the lines of a page or more (docs/adr ADR 0047). Shares 'stackRole' with
"Golem.Eval.File.Block" (G02072, G02094).
-}
droppedBlankLines :: Int -> [Document] -> ([Document], [Diagnostic])
droppedBlankLines pageLines docs0 =
  let (docs, ineffective) = ineffectiveBlankLines docs0
      (docs', tooLong) = blankLinesOverPage pageLines docs
   in (docs', ineffective <> tooLong)

{- | G04011 for each blank line of a run, with only controls of page breaks
between them and across the files, whose lines add up to the lines of a
page or more (docs/adr ADR 0047). The PDF drops such a run at the top of
a column, so every output drops it.
-}
blankLinesOverPage :: Int -> [Document] -> ([Document], [Diagnostic])
blankLinesOverPage pageLines docs =
  let flat = [(i, b) | (i, Document _ bs) <- zip [0 :: Int ..] docs, b <- bs]
      runs = concatMap blankRuns (flat : tocBodiesOf flat)
      verdicts =
        [ ((i, sp), notice "G04011" sp ("@blank-line の行数 " <> T.pack (show total) <> " がページの行数 " <> T.pack (show pageLines) <> " 以上なので捨てます"))
        | run <- runs,
          let total = sum [toInteger n | (_, _, n) <- run],
          total >= toInteger pageLines,
          (i, sp, _) <- run
        ]
      dropped = Set.fromList (map fst verdicts)
      keep i b = case b of
        Block sp _ _ (BlankLines _) -> Set.notMember (i, sp) dropped
        _ -> True
   in ( [Document f (filterTop (keep i) bs) | (i, Document f bs) <- zip [0 ..] docs],
        map snd verdicts
      )
  where
    -- the blank lines of each run, in order: RoleSoftControl joins, RoleHardBreak and RoleBarrier part (root ADR 0740)
    blankRuns = filter (not . null) . go []
      where
        go acc [] = [reverse acc]
        go acc ((i, b) : rest) = case stackRole (blockBody b) of
          RoleVerticalGap | BlankLines n <- blockBody b -> go ((i, blockSpan b, n) : acc) rest
          RoleSoftControl -> go acc rest
          _ -> reverse acc : go [] rest

{- | The body of each table of contents set by hand among the blocks at the
top (root ADR 0850). It is looked at alone, so that it changes nothing
outside it: the outputs without pages do not set it.
-}
tocBodiesOf :: [(i, Block)] -> [[(i, Block)]]
tocBodiesOf flat = [map (i,) (NE.toList held) | (i, Block _ _ _ (TocBlock _ held)) <- flat]

{- | The blocks at the top to keep, in the bodies of the tables of contents set
by hand too (root ADR 0850). A body with nothing left is a blank of no line:
the table stays, since the outputs without pages put out its list.
-}
filterTop :: (Block -> Bool) -> [Block] -> [Block]
filterTop keep bs =
  [ case blockBody b of
      TocBlock depth held -> b {blockBody = TocBlock depth (fromMaybe (noLine (NE.head held)) (NE.nonEmpty (NE.filter keep held)))}
      _ -> b
  | b <- bs,
    keep b
  ]
  where
    noLine b = NE.singleton b {blockBody = BlankLines 0}

ineffectiveBlankLines :: [Document] -> ([Document], [Diagnostic])
ineffectiveBlankLines docs =
  let flat = [(i, b) | (i, Document _ bs) <- zip [0 :: Int ..] docs, b <- bs]
      verdicts =
        [ (key, diags)
        | (isBook, blocks) <- (True, flat) : map (False,) (tocBodiesOf flat),
          ((i, Block sp _ _ (BlankLines _)), after) <- zip blocks (drop 1 (scanr (:) [] (map snd blocks))),
          let key = (i, sp)
              rest = dropWhile soft after
              atEnd = isBook && all quiet after
              end = [notice "G04009" sp "本の最後の @blank-line は効果がありません" | atEnd]
              brk = case rest of
                Block _ _ _ (ForcedBreak k) : _ -> [diagnostic "G04010" Warning sp ("@blank-line の直後に " <> breakName k <> " があります")]
                _ -> []
              diags = end <> brk,
          not (null diags)
        ]
      dropped = Set.fromList (map fst verdicts)
      keep i b = case b of
        Block sp _ _ (BlankLines _) -> Set.notMember (i, sp) dropped
        _ -> True
   in ( [Document f (filterTop (keep i) bs) | (i, Document f bs) <- zip [0 ..] docs],
        concatMap snd verdicts
      )
  where
    soft b = case stackRole (blockBody b) of
      RoleSoftControl -> True
      RoleVerticalGap -> True
      RoleHardBreak -> False
      RoleBarrier -> False
    quiet b = case stackRole (blockBody b) of
      RoleHardBreak -> True
      _ -> soft b
    breakName = \case
      BreakColumn -> "@column-break"
      _ -> "@page-break"

-- | Every block in document order, descending into containers.
allBlocks :: [Block] -> [Block]
allBlocks = blocksWithin (const True)

-- | Every block that is not in the body of a table of contents set by hand, in document order (root ADR 0850).
outsideTocBodies :: [Block] -> [Block]
outsideTocBodies = blocksWithin $ \case
  TocBlock _ _ -> False
  _ -> True

-- | The blocks in document order, descending into the containers asked for.
blocksWithin :: (BlockBody -> Bool) -> [Block] -> [Block]
blocksWithin enters = concatMap go
  where
    within = blocksWithin enters
    go b@(Block _ _ _ body) =
      b : case body of
        _ | not (enters body) -> []
        BulletList items -> within (concatMap itemBlocks items)
        OrderedList items -> within (concatMap itemBlocks items)
        DefList gs -> within (concat (concatMap dgDefs gs))
        FigureBlock f -> within (figCaption f)
        FrameBlock _ bs -> within bs
        QuoteBlock bs -> within bs
        TocBlock _ bs -> within (NE.toList bs)
        _ -> []

collectLabels :: AssembleConfig -> NumSt -> [Document] -> (Map Text ReferredLabel, [Diagnostic])
collectLabels cfg ns docs = foldl add (Map.empty, []) targets
  where
    -- the label of each block, then those of the notes in it, in the order of the book (root ADR 0422)
    targets =
      [ t
      | (fid, whole@(Block sp l _ body), before) <- placed,
        let target = labelTarget before,
        t <-
          [(name, ReferredLabel (target sp num title name fid Nothing) forms) | let (num, forms, title) = describe sp body, Just name <- [l]]
            <> concat
              [ -- the label of a formula in a paragraph is as that of a formula of its own (root ADR 0783)
              [(name, ReferredLabel (target dsp num [] name fid Nothing) forms) | let (num, forms) = onlyNumber m, Just name <- [lbl]]
                <> [(name, ReferredLabel (target (mathRowSpan r) num [] name fid Nothing) forms) | r <- mathBlockRows m, let (num, forms) = mathRowRef r, Just name <- [mathRowLabel r]]
              | (dsp, lbl, m) <- displayedFormulas whole
              ]
            <> [(name, ReferredLabel (target nsp (Just (Number nsp (fromIntegral n) Nothing)) [] name fid (Just (NoteTarget ch n))) Nothing) | (nsp, ch, n, name) <- mapMaybe noteLabel [note | (_, note) <- withInnerNotes (noteInlines Nothing (bodyInlineRoots body))]]
      ]
    -- each block with the title of the last heading before it that has one, in the order of the book (root ADR 0858)
    placed = snd (mapAccumL place [] [(fid, b) | Document fid bs <- docs, b <- allBlocks bs])
    place before (fid, b) = (if isHeading b && not (drawsNothing title) then title else before, (fid, b, before))
      where
        (_, _, title) = describe (blockSpan b) (blockBody b)
    isHeading b = case blockBody b of
      Heading {} -> True
      _ -> False
    -- the number of a formula is that of its one row with a number (root ADR 0641); of two rows none is that of the whole
    onlyNumber m = case [ref | ref@(Just _, _) <- map mathRowRef (mathBlockRows m)] of
      [ref] -> ref
      _ -> (Nothing, Nothing)
    mathRowRef r = case mathRowTag r of
      Just t | not ("\x1d" `T.isPrefixOf` t) -> bareByDefault (mathRowSpan r) (Just (NumberForms (formatTagNumber (acMathNumber cfg) t) t))
      _
        | mathRowNumbered r, Just chn <- Map.lookup (mathRowSpan r) (nsMathRows ns) -> formatted (mathRowSpan r) (acMathNumber cfg) chn
        | otherwise -> (Nothing, Nothing)
    -- a note has a number and no title (root ADR 0422)
    noteLabel = \case
      Note nsp n (Just name) _ -> Just (nsp, FootnoteChannel, n, name)
      Sidenote nsp n (Just name) _ -> Just (nsp, SidenoteChannel, n, name)
      Endnote nsp n (Just name) _ -> Just (nsp, EndnoteChannel, n, name)
      _ -> Nothing
    -- the number of a reference without form=, form=bare for all but the headings (root ADR 0641), and its forms
    bareByDefault sp forms = (Text sp . nfBare <$> forms, forms)
    formatted sp fmt (ch, n) = bareByDefault sp (numberForms fmt [n] ch)
    titled (num, forms) title = (num, forms, title)
    untitled = titled (Nothing, Nothing)
    describe sp = \case
      Heading _ _ is -> case Map.lookup sp (nsHeadings ns) of
        Just HeadingInfo {hiLevel = l, hiNumbers = Just nums, hiTitle = t} ->
          let num = case nums of
                [n] -> Number sp (fromInteger n) Nothing
                _ -> Text sp (T.intercalate "." (map (T.pack . show) nums))
           in (Just num, numberForms (headingFormat cfg l) nums (listToMaybe nums), t)
        Just h -> untitled (hiTitle h)
        Nothing -> untitled (titleCopy is)
      FigureBlock f -> case Map.lookup sp (nsFigures ns) of
        Just chn -> titled (formatted sp (acFigureFormat cfg) chn) [Text sp (figAlt f)]
        Nothing -> untitled [Text sp (figAlt f)]
      -- the number and the caption of a code block (golem-driver ADR 0023)
      CodeBlock c -> case Map.lookup sp (nsListings ns) of
        Just chn -> titled (formatted sp (acListingFormat cfg) chn) (titleCopy (fromMaybe [] (codeCaption c)))
        Nothing -> untitled (titleCopy (fromMaybe [] (codeCaption c)))
      -- the number and the caption of a table (docs/adr/0262)
      TableBlock t -> case Map.lookup sp (nsTables ns) of
        Just chn -> titled (formatted sp (acTableFormat cfg) chn) (titleCopy (fromMaybe [] (tableCaption t)))
        Nothing -> untitled (titleCopy (fromMaybe [] (tableCaption t)))
      -- a formula has no title
      MathBlock m -> titled (onlyNumber m) []
      -- a paragraph that goes on with a theorem has neither (root ADR 0783)
      TheoremBlock _ hd _
        | Just title <- thTitle hd ->
            let num = case Map.lookup sp (nsTheorems ns) of
                  Just (Just chn, ts) -> formatted sp (thsNumber ts) chn
                  _ -> (Nothing, Nothing)
             in titled num [Text sp (ttName title)]
      _ -> untitled []
    add (m, ds) (l, t) = case Map.lookup l m of
      Just prev ->
        ( m,
          ds
            <> [ (diagnostic "G04001" Error (ltSpan (rlTarget t)) ("ラベルが重複しています: " <> l))
                   { diagRelated = [(ltSpan (rlTarget prev), "最初の定義")]
                   }
               ]
        )
      Nothing -> (Map.insert l t m, ds)

-- | Both forms of a number set by a format; Nothing when a notation of it cannot write the number (G04012, G04013).
numberForms :: Text -> [Integer] -> Maybe Integer -> Maybe NumberForms
numberForms fmt levels chapter = either (const Nothing) Just (NumberForms <$> formatNumber fmt levels chapter <*> formatRefNumber fmt levels chapter)

{- | The target of a label, with what [ref-page] writes for it in an output
without pages (root ADR 0858): its title, its number, or the title given
of the last heading before it.
-}
labelTarget :: [Inline] -> SrcSpan -> Maybe Inline -> [Inline] -> Text -> FileId -> Maybe NoteTarget -> LabelTarget
labelTarget before sp num title anchor fid note = LabelTarget sp num title anchor fid note page
  where
    page
      | not (drawsNothing title) = Just (PageByTitle title)
      | Just n <- num = Just (PageByNumber n)
      | not (drawsNothing before) = Just (PageByTitle before)
      | otherwise = Nothing

-- | The labels referred to, the [ref-page] that write nothing without pages, and the diagnostics.
type R = State (Set Text, [(SrcSpan, Text)], [Diagnostic])

-- | A diagnostic of the resolution, after those before it.
complain :: Diagnostic -> R ()
complain d = modify' (\(refd, unnamed, ds) -> (refd, unnamed, ds <> [d]))

resolveDoc :: Map Text ReferredLabel -> DocValues -> (DocValues -> SrcSpan -> DeferredExpr -> Either Diagnostic Text) -> Document -> R Document
resolveDoc labels dv evalDeferred (Document fid bs) = Document fid <$> mapM blk bs
  where
    blk (Block sp l lang body) =
      Block sp l lang <$> case body of
        Paragraph st is -> Paragraph st <$> inls is
        Heading lv a is -> pure (Heading lv a is)
        BulletList items -> BulletList <$> mapM item items
        OrderedList items -> OrderedList <$> mapM item items
        DefList gs -> DefList <$> mapM (\(DefGroup ts ds) -> DefGroup <$> mapM inls ts <*> mapM (mapM blk) ds) gs
        TableBlock t -> (\cap h rows -> TableBlock t {tableCaption = cap, tableHeader = h, tableRows = rows}) <$> traverse inls (tableCaption t) <*> mapM inls (tableHeader t) <*> mapM (mapM inls) (tableRows t)
        FigureBlock f -> (\c -> FigureBlock f {figCaption = c}) <$> mapM blk (figCaption f)
        FrameBlock name bs' -> FrameBlock name <$> mapM blk bs'
        QuoteBlock bs' -> QuoteBlock <$> mapM blk bs'
        TocBlock depth bs' -> TocBlock depth <$> traverse blk bs'
        TheoremBlock st hd is -> TheoremBlock st hd <$> inls is
        CodeBlock c -> (\cap -> CodeBlock c {codeCaption = cap}) <$> traverse inls (codeCaption c)
        other -> pure other
    item (ListItem n bs') = ListItem n <$> mapM blk bs'
    inls is = concat <$> mapM inl is
    baseRefs :: InlineNoRuby -> R [InlineNoRuby]
    baseRefs = \case
      Ref sp kind target | kind /= RefPage -> do
        refs <- inl (Ref sp kind target)
        pure [Resolved pos k name (concatMap baseOnly xs) | Resolved pos k name xs <- refs]
      Ref sp RefPage target -> [Ref sp RefPage target] <$ forM_ (Map.lookup target labels) (pageNamed sp target . rlTarget)
      Kenten sp style xs -> pure . Kenten sp style <$> baseList xs
      Color sp color xs -> pure . Color sp color <$> baseList xs
      CharStyle sp style xs -> pure . CharStyle sp style <$> baseList xs
      OpenTypeFeatures sp features fallback xs -> pure . OpenTypeFeatures sp features fallback <$> baseList xs
      FontAxes sp instanceName axes xs -> pure . FontAxes sp instanceName axes <$> baseList xs
      FontFallback sp roles xs -> pure . FontFallback sp roles <$> baseList xs
      Outlined sp xs -> pure . Outlined sp <$> baseList xs
      Lang sp lang xs -> pure . Lang sp lang <$> baseList xs
      Link sp target xs -> pure . Link sp target <$> baseList xs
      other -> pure [other]
    baseList xs = concat <$> mapM baseRefs xs
    -- A title can contain ruby itself. Only its base fits inside another ruby.
    baseOnly = \case
      Ruby _ _ a -> raBase a
      Kenten sp style xs -> [Kenten sp style (concatMap baseOnly xs)]
      Color sp color xs -> [Color sp color (concatMap baseOnly xs)]
      CharStyle sp style xs -> [CharStyle sp style (concatMap baseOnly xs)]
      OpenTypeFeatures sp features fallback xs -> [OpenTypeFeatures sp features fallback (concatMap baseOnly xs)]
      FontAxes sp instanceName axes xs -> [FontAxes sp instanceName axes (concatMap baseOnly xs)]
      FontFallback sp roles xs -> [FontFallback sp roles (concatMap baseOnly xs)]
      Outlined sp xs -> [Outlined sp (concatMap baseOnly xs)]
      Lang sp lang xs -> [Lang sp lang (concatMap baseOnly xs)]
      Link sp target xs -> [Link sp target (concatMap baseOnly xs)]
      Resolved sp kind target xs -> [Resolved sp kind target (concatMap baseOnly xs)]
      Distribute sp w xs -> [Distribute sp w (concatMap baseOnly xs)]
      Boxed sp w xs -> [Boxed sp w (concatMap baseOnly xs)]
      other -> maybe [] pure (noRuby other)
    -- a [ref-page] whose target has nothing to write without pages (root ADR 0858)
    pageNamed :: SrcSpan -> Text -> LabelTarget -> R ()
    pageNamed sp l t = when (isNothing (ltPage t)) (modify' (\(refd, unnamed, ds) -> (refd, unnamed <> [(sp, l)], ds)))
    inl :: Inline -> R [Inline]
    inl = \case
      Ref sp k l -> do
        modify' (\(refd, unnamed, ds) -> (Set.insert l refd, unnamed, ds))
        case (Map.lookup l labels, k) of
          (Nothing, _) -> [] <$ complain (diagnostic "G04003" Error sp ("存在しないラベルへの参照です: " <> l))
          -- the text of the number or the title, in the reference it resolves (docs/adr/0215)
          (Just t, RefNumber) -> numbered sp k l (relocate sp <$> ltNumber (rlTarget t))
          (Just t, RefNumberFull) -> formOf sp k l nfFull t
          (Just t, RefNumberBare) -> formOf sp k l nfBare t
          (Just t, RefTitle) -> case ltTitle (rlTarget t) of
            [] -> [] <$ complain (diagnostic "G04006" Error sp ("題を持たない要素への参照です: " <> l))
            title -> pure [Resolved sp RefTitle l (map (relocate sp) title)]
          (Just t, RefPage) -> [Ref sp k l] <$ pageNamed sp l (rlTarget t)
      Ruby sp unit a -> do
        resolved <- baseList (raBase a)
        pure [Ruby sp unit a {raBase = resolved}]
      Deferred sp e -> case evalDeferred dv sp e of
        Left d -> [] <$ complain d
        Right t -> pure [Text sp t]
      Kenten sp s xs -> pure . Kenten sp s <$> inls xs
      Color sp c xs -> pure . Color sp c <$> inls xs
      CharStyle sp c xs -> pure . CharStyle sp c <$> inls xs
      OpenTypeFeatures sp features fallback xs -> pure . OpenTypeFeatures sp features fallback <$> inls xs
      FontAxes sp instanceName axes xs -> pure . FontAxes sp instanceName axes <$> inls xs
      FontFallback sp roles xs -> pure . FontFallback sp roles <$> inls xs
      Outlined sp xs -> pure . Outlined sp <$> inls xs
      Lang sp t xs -> pure . Lang sp t <$> inls xs
      Resolved sp k l xs -> pure . Resolved sp k l <$> inls xs
      Distribute sp w xs -> pure . Distribute sp w <$> inls xs
      Boxed sp w xs -> pure . Boxed sp w <$> inls xs
      Note sp n lbl body -> pure . Note sp n lbl <$> traverseNoteBody inls body
      -- the body of an item resolves like the text around it (golem-doc ADR 0007)
      ChannelItem sp c -> (\b -> [ChannelItem sp c {ciBody = b}]) <$> inls (ciBody c)
      IndexMark sp e -> (\ts -> [IndexMark sp e {ieTerms = ts}]) <$> traverse inls (ieTerms e)
      -- the markup of a prefix or a suffix (root ADR 0790)
      Cite sp items -> (\is -> [Cite sp is]) <$> traverse (\i -> (\p s -> i {citPrefix = p, citSuffix = s}) <$> inls (citPrefix i) <*> inls (citSuffix i)) items
      Sidenote sp n lbl body -> pure . Sidenote sp n lbl <$> traverseNoteBody inls body
      Endnote sp n lbl body -> pure . Endnote sp n lbl <$> traverseNoteBody inls body
      other -> pure [other]
    -- the characters of the format, which [numbers] vertical does not rewrite; a note has no form (root ADR 0851)
    formOf sp k l form t
      | isJust (ltNote (rlTarget t)) = [] <$ complain (diagnostic "G04019" Error sp ("注への参照に form=full と form=bare は使えません: " <> l))
      | otherwise = numbered sp k l (Text sp . form <$> rlForms t)
    numbered sp k l = \case
      Just n -> pure [Resolved sp k l [n]]
      Nothing -> [] <$ complain (diagnostic "G04005" Error sp ("番号を持たない要素への参照です: " <> l))

{- | The notes and the sidenotes numbered again over the range of
'acNoteNumbering', in the order of the documents and of the notes in them
(golem-driver ADR 0018). Footnotes and sidenotes count apart. S0 numbered
both per file. The endnotes count apart too, over the range of
'acEndnoteNumbering' (root ADR 0412).
-}
renumberNotes :: AssembleConfig -> [Document] -> [Document]
renumberNotes cfg docs = evalState (zipWithM doc (zip (restarts (acNoteNumbering cfg)) (restarts (acEndnoteNumbering cfg))) docs) (0, 0, 0)
  where
    chapters = map Just (acChapterOf cfg) <> repeat Nothing
    restarts numbering = zipWith3 (restart numbering) [0 :: Int ..] chapters (Nothing : chapters)
    restart numbering i ch prev = case numbering of
      NumberPerFile -> True
      NumberPerBook -> i == 0
      -- in the order of the book until the pages are known (docs/adr/0383)
      NumberPerPage -> i == 0
      NumberPerChapter -> i == 0 || isNothing ch || ch /= prev
    doc (fresh, freshEnd) (Document fid bs) = do
      when fresh (modify' (\(_, _, e) -> (0, 0, e)))
      when freshEnd (modify' (\(n, m, _) -> (n, m, 0)))
      Document fid <$> mapM blk bs
    blk (Block sp l lang body) =
      Block sp l lang <$> case body of
        Paragraph st is -> Paragraph st <$> inls is
        Heading lv a is -> Heading lv a <$> inls is
        BulletList items -> BulletList <$> mapM item items
        OrderedList items -> OrderedList <$> mapM item items
        DefList gs -> DefList <$> mapM (\(DefGroup ts ds) -> DefGroup <$> mapM inls ts <*> mapM (mapM blk) ds) gs
        TableBlock t -> (\caption h rows -> TableBlock t {tableCaption = caption, tableHeader = h, tableRows = rows}) <$> traverse inls (tableCaption t) <*> mapM inls (tableHeader t) <*> mapM (mapM inls) (tableRows t)
        CodeBlock c -> (\caption -> CodeBlock c {codeCaption = caption}) <$> traverse inls (codeCaption c)
        FigureBlock f -> (\c -> FigureBlock f {figCaption = c}) <$> mapM blk (figCaption f)
        FrameBlock name bs' -> FrameBlock name <$> mapM blk bs'
        QuoteBlock bs' -> QuoteBlock <$> mapM blk bs'
        TheoremBlock st h is -> TheoremBlock st h <$> inls is
        TocBlock depth bs' -> TocBlock depth <$> traverse blk bs'
        other -> pure other
    item (ListItem n bs) = ListItem n <$> mapM blk bs
    inls :: [InlineF r] -> State (Int, Int, Int) [InlineF r]
    inls = mapM inl
    inl :: InlineF r -> State (Int, Int, Int) (InlineF r)
    inl = \case
      Ruby sp unit a -> (\xs -> Ruby sp unit a {raBase = xs}) <$> inls (raBase a)
      Note sp _ lbl xs -> do
        (n, m, e) <- get
        put (n + 1, m, e)
        Note sp (n + 1) lbl <$> traverseNoteBody inls xs
      Sidenote sp _ lbl xs -> do
        (n, m, e) <- get
        put (n, m + 1, e)
        Sidenote sp (m + 1) lbl <$> traverseNoteBody inls xs
      Endnote sp _ lbl xs -> do
        (n, m, e) <- get
        put (n, m, e + 1)
        Endnote sp (e + 1) lbl <$> traverseNoteBody inls xs
      Kenten sp s xs -> Kenten sp s <$> inls xs
      Color sp c xs -> Color sp c <$> inls xs
      CharStyle sp c xs -> CharStyle sp c <$> inls xs
      OpenTypeFeatures sp features fallback xs -> OpenTypeFeatures sp features fallback <$> inls xs
      FontAxes sp instanceName axes xs -> FontAxes sp instanceName axes <$> inls xs
      FontFallback sp roles xs -> FontFallback sp roles <$> inls xs
      Outlined sp xs -> Outlined sp <$> inls xs
      Lang sp t xs -> Lang sp t <$> inls xs
      Resolved sp k l xs -> Resolved sp k l <$> inls xs
      Distribute sp w xs -> Distribute sp w <$> inls xs
      Boxed sp w xs -> Boxed sp w <$> inls xs
      other -> pure other

-- | Give copied inlines the span of the reference that produced them.
relocate :: SrcSpan -> Inline -> Inline
relocate sp = \case
  Text _ t -> Text sp t
  QuoteMark _ q t -> QuoteMark sp q t
  Number _ n s -> Number sp n s
  other -> other

{- | The items of a channel split among its lists (golem-doc ADR 0008): an
item goes to the first list after it, and the items after the last list
to the last list. The blocks are in document order; an item is at the
block that holds it. Without a list, one range without a place.
-}
scopes :: (BlockBody -> Bool) -> (FileId -> Inline -> [a]) -> [Document] -> [(Maybe ListAt, [a])]
scopes isList itemOf = scopesWith isList (\fid -> concatMap (itemOf fid) . bodyInlines)

scopesWith :: (BlockBody -> Bool) -> (FileId -> BlockBody -> [a]) -> [Document] -> [(Maybe ListAt, [a])]
scopesWith isList itemsOf docs = close (foldl step ([], []) events)
  where
    events =
      [ ev
      | Document fid bs <- docs,
        Block sp _ _ body <- allBlocks bs,
        ev <- if isList body then [Left (fid, sp)] else map Right (itemsOf fid body)
      ]
    -- the lists so far (reversed) and the items waiting for a list (reversed)
    step (done, pending) = \case
      Left at -> ((Just at, reverse pending) : done, [])
      Right x -> (done, x : pending)
    close (done, pending) = case done of
      [] -> [(Nothing, reverse pending)]
      ((at, xs) : rest) -> reverse ((at, xs <> reverse pending) : rest)

{- | The citations numbered from 1 in each @bibliography, in the order of
first citation in its range, and the list and number of each mark
(golem-doc ADR 0008).
-}
numberCitations :: [Document] -> ([(Maybe ListAt, [(Text, Int)])], Map (FileId, SrcSpan) (Maybe ListAt, Int))
numberCitations docs =
  -- the keys of a mark in the order written (docs/adr/0266)
  let lists = scopesWith isBibliography (\fid body -> [((fid, sp), key) | (sp, key) <- bodyCitationMarks body]) docs
      numbered = [(at, zip (dedupe (map snd marks)) [1 ..]) | (at, marks) <- lists]
      -- a mark of several keys: the number of its first key
      marksOf = Map.fromListWith (\_ earlier -> earlier) [(m, (at, n)) | ((at, marks), (_, nums)) <- zip lists numbered, (m, k) <- marks, Just n <- [lookup k nums]]
   in (numbered, marksOf)
  where
    isBibliography = \case
      ChannelOutput BibliographyOutput -> True
      _ -> False
    dedupe = go Set.empty
    go _ [] = []
    go seen (x : xs)
      | x `Set.member` seen = go seen xs
      | otherwise = x : go (Set.insert x seen) xs

{- | Each @channel with the entries of its range (golem-doc ADR 0007): the
items of one channel split among its lists as the items of @index
(golem-doc ADR 0008), made one entry per key, and ordered by the order
the channel declares.
-}
channelLists :: Map Text ChannelDecl -> [Document] -> [(ListAt, Text, [ChannelEntry])]
channelLists decls docs =
  [ (at, name, maybe [] (entriesOf name) (lookup (Just at) (scoped name)))
  | (at, name) <- lists
  ]
  where
    lists = [((fid, sp), n) | Document fid bs <- docs, Block sp _ _ (ChannelOutput (CustomOutput n _)) <- allBlocks bs]
    scoped name =
      scopes
        (\case ChannelOutput (CustomOutput n _) -> n == name; _ -> False)
        (\fid -> \case ChannelItem sp c | ciChannel c == name -> [((fid, sp), c)]; _ -> [])
        docs
    entriesOf name items =
      let order = maybe OrderDocument channelOrder (Map.lookup name decls)
          grouped = groupItems (zip [0 :: Int ..] items)
       in map snd $ case order of
            OrderDocument -> grouped
            OrderReading -> sortOn (\((i, c), _) -> (fmap collationKey (ciReading c), fmap T.unpack (ciKey c), i)) grouped
    -- one entry per key, at its first item; an item without a key is an entry of its own
    groupItems = foldl collect []
    collect acc (i, (loc, c)) = case ciKey c of
      Just k | any (\((_, c0), _) -> ciKey c0 == Just k) acc -> [if ciKey c0 == Just k then (f, e {ceLocations = ceLocations e <> [loc]}) else (f, e) | (f@(_, c0), e) <- acc]
      _ -> acc <> [((i, c), ChannelEntry (ciKey c) (ciBody c) [loc])]

{- | Each @index with the entries of the marks of its range under their
headings (golem-doc ADR 0008, docs/adr/0265), and G04101 to G04104 of the
marks of every range, those of a book without @index included.
-}
indexLists :: [Document] -> ([(ListAt, [IndexSection])], [Diagnostic])
indexLists docs =
  let built = [(at, groupMarks marks) | (at, marks) <- scopes isIndex (\fid -> \case IndexMark sp e -> [((fid, sp), e)]; _ -> []) docs]
   in ([(at, indexSections gs) | (Just at, (gs, _)) <- built], concat [ds | (_, (_, ds)) <- built])
  where
    isIndex = \case
      ChannelOutput IndexOutput -> True
      _ -> False

{- | The entries of every index mark of the documents, whatever list they
belong to: the marks of the pages of G07021 (docs/adr/0265).
-}
indexGroups :: [Document] -> [IndexGroup]
indexGroups docs = fst (groupMarks [((fid, sp), e) | Document fid bs <- docs, Block _ _ _ body <- allBlocks bs, IndexMark sp e <- bodyInlines body])

-- | The entries in order under their headings, a heading for each run of entries of one (docs/adr/0265).
indexSections :: [IndexGroup] -> [IndexSection]
indexSections gs =
  [ IndexSection h (map snd run)
  | run@((h, _) : _) <- groupBy ((==) `on` fst) [(indexHeading (fromMaybe "" (listToMaybe (igReadings g))), g) | g <- gs]
  ]

-- | What the marks of one entry make (docs/adr/0265), before they are put in order.
data Collected = Collected
  { -- | the locators by the place of their first mark
    coLocators :: ![(Int, IndexLocator)],
    -- | the begins not closed yet, the last first
    coOpen :: ![(Int, (FileId, SrcSpan))],
    coUnpairedEnds :: ![(FileId, SrcSpan)],
    -- | each reference with the place of its mark
    coSee :: ![(Int, (FileId, SrcSpan), (SeeKind, [Text]))]
  }

{- | Index marks grouped by their terms and readings, in collation order
(docs/adr/0265): the ends of ranges paired as brackets in document order;
an entry of no locator and no reference (of unpaired ends alone) is left
out. G04101 to G04104 of the marks.
-}
groupMarks :: [((FileId, SrcSpan), IndexEntry ())] -> ([IndexGroup], [Diagnostic])
groupMarks marks =
  let collected = Map.toList (foldl collect Map.empty (zip [0 :: Int ..] marks))
      looks = termLooks marks
      lookOf (ts, rs) = zipWith IndexTerm ts (Map.findWithDefault (map plainTerm ts) (ts, rs) looks)
      {- the terms a reference shows: those of its entry, or of the main
      entry its sub-entries show; of one that is not there, as written -}
      targetLook t =
        fromMaybe
          (map (\x -> IndexTerm x (plainTerm x)) t)
          (listToMaybe ([lookOf k | (k@(ts, _), _) <- kept, ts == t] <> [take 1 (lookOf k) | length t == 1, (k@(ts, _), _) <- kept, take 1 ts == t]))
      sorted = sortOn (\((ts, rs), _) -> (map collationKey rs, map T.unpack ts)) collected
      kept = [(k, c) | (k, c) <- sorted, not (null (coLocators c)) || not (null (coSee c))]
      terms = [ts | ((ts, _), _) <- kept]
      -- an entry, or a main entry its sub-entries show
      items = Set.fromList (terms <> [[t] | t : _ : _ <- terms])
      rank target = fromMaybe maxBound (listToMaybe [i | (i, ts) <- zip [0 :: Int ..] terms, ts == target || [take 1 ts] == [target] && length target == 1])
      groups =
        [ IndexGroup (lookOf key) rs (map snd (sortOn fst (coLocators c))) (map (fmap targetLook) (sortOn (\(k, t) -> (rank t, map T.unpack t, k)) (nub [r | (_, _, r) <- coSee c])))
        | (key@(_, rs), c) <- kept
        ]
      unpaired =
        [diagnostic "G04103" Error sp ("索引の範囲の始めに、対になる終わりがありません: " <> T.intercalate "/" ts) | ((ts, _), c) <- sorted, (_, (_, sp)) <- coOpen c]
          <> [diagnostic "G04104" Error sp ("索引の範囲の終わりに、対になる始めがありません: " <> T.intercalate "/" ts) | ((ts, _), c) <- sorted, (_, sp) <- coUnpairedEnds c]
      missing =
        [ diagnostic "G04101" Error sp ("索引の参照先の項目がありません: " <> T.intercalate "/" t)
        | (_, c) <- kept,
          (_, (_, sp), (_, t)) <- coSee c,
          not (Set.member t items)
        ]
   in (groups, unpaired <> missing <> seeCycles kept <> differentLooks marks)
  where
    collect acc (i, (loc, entry@(IndexEntry _ rs k))) =
      let ts = termTexts entry
          c0 = Map.findWithDefault (Collected [] [] [] []) (ts, rs) acc
          c = case k of
            IndexPoint -> c0 {coLocators = coLocators c0 <> [(i, AtMark loc)]}
            IndexRangeBegin -> c0 {coOpen = (i, loc) : coOpen c0}
            IndexRangeEnd -> case coOpen c0 of
              (b, bl) : open -> c0 {coLocators = coLocators c0 <> [(b, Between bl loc)], coOpen = open}
              [] -> c0 {coUnpairedEnds = coUnpairedEnds c0 <> [loc]}
            IndexSee sk target -> c0 {coSee = coSee c0 <> [(i, loc, (sk, target))]}
       in Map.insert (ts, rs) c acc

-- | The characters of the terms of an entry (root ADR 0789).
termTexts :: IndexEntry r -> [Text]
termTexts = map (foldMap inlineText) . ieTerms

-- | A term without markup.
plainTerm :: Text -> [Inline]
plainTerm t = [Text (mkSpan (FileId 0) 0 0) t]

-- | The terms of the marks that have markup, by their entries, in document order.
markedUp :: [((FileId, SrcSpan), IndexEntry ())] -> Map ([Text], [Text]) [(SrcSpan, [[Inline]])]
markedUp marks =
  Map.fromListWith
    (flip (<>))
    [ ((termTexts e, ieReadings e), [(sp, terms)])
    | ((_, sp), e) <- marks,
      let terms = map (filter (not . isComment)) (ieTerms e),
      any (any (\case Text {} -> False; _ -> True)) terms
    ]
  where
    -- a comment of the proof is none of the look
    isComment = \case
      ProofComment {} -> True
      _ -> False

{- | The terms an entry is set as (root ADR 0789): those of its first mark
that has markup.
-}
termLooks :: [((FileId, SrcSpan), IndexEntry ())] -> Map ([Text], [Text]) [[Inline]]
termLooks = Map.mapMaybe (fmap snd . listToMaybe) . markedUp

{- | G04106 (root ADR 0789): the entries whose marks have different markup,
one for each, at the first mark that differs from the one the entry is set
as.
-}
differentLooks :: [((FileId, SrcSpan), IndexEntry ())] -> [Diagnostic]
differentLooks marks =
  [ (diagnostic "G04106" Warning sp ("索引の同じ項目に、異なる式の語があります。最初の式で組みます: " <> T.intercalate "/" ts)) {diagRelated = [(first', "項目の見た目になる印")]}
  | ((ts, _), (first', look) : rest) <- Map.toList (markedUp marks),
    (sp, _) : _ <- [[m | m@(_, other) <- rest, shape other /= shape look]]
  ]
  where
    shape = map (unplacedRuns . withoutPlaces)

{- | G04102 (docs/adr/0265): the cycles of the references that read
を見よ between entries without pages, a main entry of sub-entries not
counted; one for each cycle, at the first of its marks in document order.
-}
seeCycles :: [(([Text], [Text]), Collected)] -> [Diagnostic]
seeCycles kept =
  [ diagnostic "G04102" Error sp ("索引の「を見よ」の参照が輪になります: " <> T.intercalate ", " [T.intercalate "/" ts | ((ts, _), _) <- members])
  | CyclicSCC vs <- stronglyConnComp [(v, fst v, [fst w | (_, _, w) <- edgesOf v]) | v <- vertices],
    let members = sortOn (\(k, _) -> position k) vs
        inside = Set.fromList (map fst vs),
    (_, sp) : _ <- [map snd (sortOn fst [(i, loc) | v <- vs, (i, loc, w) <- edgesOf v, Set.member (fst w) inside])]
  ]
  where
    indexed = zip [0 :: Int ..] kept
    position k = fromMaybe maxBound (lookup k [(k', i) | (i, (k', _)) <- indexed])
    mains = Set.fromList [t | ((t : _ : _, _), _) <- kept]
    vertices = [(k, c) | (k@(ts, _), c) <- kept, null (coLocators c), not (isMain ts)]
    isMain = \case
      [t] -> Set.member t mains
      _ -> False
    edgesOf (_, c) =
      [ (i, loc, w)
      | (i, loc, (sk, target)) <- coSee c,
        sk == SeeOnly || sk == SeeAuto,
        w@((ts, _), _) <- vertices,
        ts == target
      ]

{- | The cross references of an entry as written after its pages
(docs/adr/0265): the targets of see in one pair of brackets before those of
see also in another, each once, the levels joined by ：. An automatic
reference is see when the entry has no pages and see also when it has.
-}
indexReferences :: Bool -> [(SeeKind, [IndexTerm])] -> [Inline]
indexReferences hasPages sees =
  let only = nub [t | (k, t) <- sees, k == SeeOnly || (k == SeeAuto && not hasPages)]
      also = nub [t | (k, t) <- sees, k == SeeAlso || (k == SeeAuto && hasPages)]
      paren word ts = if null ts then [] else plainTerm "（" <> intercalate (plainTerm "、") (map (intercalate (plainTerm "：") . map itInlines) ts) <> plainTerm (word <> "）")
   in unplacedRuns (paren "を見よ" only <> paren "をも見よ" also)

-- | The neighbouring texts without a place as one, as the outputs set a text.
unplacedRuns :: [Inline] -> [Inline]
unplacedRuns = \case
  Text a x : Text b y : rest | a == b, [Text a x] == plainTerm x -> unplacedRuns (Text a (x <> y) : rest)
  i : rest -> i : unplacedRuns rest
  [] -> []

-- | Inlines of a block body, descending into inline containers.
bodyInlines :: BlockBody -> [Inline]
bodyInlines body = concatMap flatten (bodyInlineRoots body)
  where
    flatten i =
      i : case i of
        Kenten _ _ xs -> concatMap flatten xs
        Color _ _ xs -> concatMap flatten xs
        CharStyle _ _ xs -> concatMap flatten xs
        OpenTypeFeatures _ _ _ xs -> concatMap flatten xs
        FontAxes _ _ _ xs -> concatMap flatten xs
        FontFallback _ _ xs -> concatMap flatten xs
        Outlined _ xs -> concatMap flatten xs
        Link _ _ xs -> concatMap flatten xs
        Lang _ _ xs -> concatMap flatten xs
        Resolved _ _ _ xs -> concatMap flatten xs
        Distribute _ _ xs -> concatMap flatten xs
        Boxed _ _ xs -> concatMap flatten xs
        Note _ _ _ bs -> concatMap flatten (concat (noteParagraphs bs))
        Sidenote _ _ _ bs -> concatMap flatten (concat (noteParagraphs bs))
        Endnote _ _ _ bs -> concatMap flatten (concat (noteParagraphs bs))
        _ -> []

-- The general collector retains its original non-ruby scope. Only the
-- bibliography collector descends into ruby when it is inside a note body.
bodyInlineRoots :: BlockBody -> [Inline]
bodyInlineRoots body = case body of
  Paragraph _ is -> is
  TheoremBlock _ _ is -> is
  Heading _ _ is -> is
  DefList gs -> concat (concatMap dgTerms gs)
  TableBlock t -> fromMaybe [] (tableCaption t) <> concat (tableHeader t) <> concat (concat (tableRows t))
  CodeBlock c -> fromMaybe [] (codeCaption c)
  _ -> []

bodyCitationMarks :: BlockBody -> [(SrcSpan, Text)]
bodyCitationMarks body = [(sp, citKey item) | (sp, items) <- bodyCitationItems body, item <- items]

-- Share the accepted note-only ruby scope with the declaration payload inventory.
bodyCitationItems :: BlockBody -> [(SrcSpan, [CiteItem ()])]
bodyCitationItems body =
  let flat = bodyInlines body
   in if any isRuby flat then concatMap (collect False False) (bodyInlineRoots body) else [(sp, items) | Cite sp items <- flat]
  where
    isRuby = \case Ruby {} -> True; _ -> False
    collect :: Bool -> Bool -> InlineF r -> [(SrcSpan, [CiteItem ()])]
    collect inRuby inNote = \case
      Cite sp items | not inRuby || inNote -> [(sp, map void items)]
      Ruby _ _ a -> concatMap (collect True inNote) (raBase a)
      Note _ _ _ blocks -> concatMap (concatMap (collect inRuby True)) (noteParagraphs blocks)
      Sidenote _ _ _ blocks -> concatMap (concatMap (collect inRuby True)) (noteParagraphs blocks)
      Endnote _ _ _ blocks -> concatMap (concatMap (collect inRuby True)) (noteParagraphs blocks)
      Kenten _ _ xs -> concatMap (collect inRuby inNote) xs
      Color _ _ xs -> concatMap (collect inRuby inNote) xs
      CharStyle _ _ xs -> concatMap (collect inRuby inNote) xs
      OpenTypeFeatures _ _ _ xs -> concatMap (collect inRuby inNote) xs
      FontAxes _ _ _ xs -> concatMap (collect inRuby inNote) xs
      FontFallback _ _ xs -> concatMap (collect inRuby inNote) xs
      Outlined _ xs -> concatMap (collect inRuby inNote) xs
      Link _ _ xs -> concatMap (collect inRuby inNote) xs
      Lang _ _ xs -> concatMap (collect inRuby inNote) xs
      Resolved _ _ _ xs -> concatMap (collect inRuby inNote) xs
      Distribute _ _ xs -> concatMap (collect inRuby inNote) xs
      Boxed _ _ xs -> concatMap (collect inRuby inNote) xs
      _ -> []

{- | Inlines in a language span of the language of their block, if it has
one (docs/adr ADR 0187): the title of a heading as it is copied.
-}
inLang :: SrcSpan -> Maybe Text -> [Inline] -> [Inline]
inLang sp = \case
  Just t -> \is -> [Lang sp t is]
  Nothing -> id

{- | The document with only the theorems at its top, the paragraphs that go
on with one without the word and the number of its head (root ADR 0783). The
functions of Emet, the plugins and the filters of the book put out the
theorems as the evaluation does, so it is told here, for all of them.
-}
withTheoremGroups :: Document -> Document
withTheoremGroups (Document fid bs) = Document fid (grouped (withoutInnerTheorems bs))
  where
    grouped = map tocBody . concatMap group . theoremGroups
    -- the body of @toc is set at the top (root ADR 0850)
    tocBody b = case blockBody b of
      TocBlock depth held -> b {blockBody = TocBlock depth (overTocBody grouped held)}
      _ -> b
    group = \case
      b : rest -> b : map goesOn rest
      [] -> []
    goesOn b = case blockBody b of
      TheoremBlock st hd is -> b {blockBody = TheoremBlock st hd {thTitle = Nothing} is}
      _ -> b

{- | The displayed formulas of a block, itself or in its paragraph, with
where they are (root ADR 0783). The label of one that is a block is that of
the block, and is not here.
-}
displayedFormulas :: Block -> [(SrcSpan, Maybe Text, MathBlockBody)]
displayedFormulas (Block sp _ _ body) = case body of
  MathBlock m -> [(sp, Nothing, m)]
  Paragraph _ is -> inline is
  TheoremBlock _ _ is -> inline is
  _ -> []
  where
    inline is = [(dsp, lbl, m) | DisplayMath dsp lbl m <- is]

{- | The numbers of the theorems and the formulas in their places, and the
mark of the end of each theorem of a style with qed, once at the end of its
last line or of the last row of its last formula.
-}
applyTheoremsAndMath ::
  AssembleConfig ->
  Map SrcSpan (Either Unwritable Text) ->
  Map SrcSpan (Either Unwritable Text) ->
  [Document] ->
  [Document]
applyTheoremsAndMath cfg theoremWritten mathWritten = map (\(Document fid bs) -> Document fid (settled bs))
  where
    settled = concatMap placed . theoremGroups . map fillBlock
    fillBlock b@(Block sp _ _ body) = case body of
      TheoremBlock st hd is ->
        let num = case Map.lookup sp theoremWritten of
              Just (Right t) -> Just t
              _ -> Nothing
         in b {blockBody = TheoremBlock st hd {thTitle = (\title -> title {ttNumber = num}) <$> thTitle hd} (map fillInline is)}
      Paragraph st is -> b {blockBody = Paragraph st (map fillInline is)}
      MathBlock mb -> b {blockBody = MathBlock (fillRows mb)}
      QuoteBlock bs -> b {blockBody = QuoteBlock (map fillBlock bs)}
      TocBlock depth bs -> b {blockBody = TocBlock depth (overTocBody settled bs)}
      BulletList items -> b {blockBody = BulletList [i {itemBlocks = map fillBlock (itemBlocks i)} | i <- items]}
      OrderedList items -> b {blockBody = OrderedList [i {itemBlocks = map fillBlock (itemBlocks i)} | i <- items]}
      DefList gs -> b {blockBody = DefList [g {dgDefs = map (map fillBlock) (dgDefs g)} | g <- gs]}
      _ -> b
    fillRows mb = mb {mathBlockRows = map fillRow (mathBlockRows mb)}
    fillInline = \case
      DisplayMath dsp lbl m -> DisplayMath dsp lbl (fillRows m)
      i -> i
    fillRow r =
      let tag' = case mathRowTag r of
            Just t
              | "\x1d" `T.isPrefixOf` t -> Just t
              | otherwise -> Just ("\x1d" <> formatTagNumber (acMathNumber cfg) t)
            Nothing
              | mathRowNumbered r,
                Just (Right numTxt) <- Map.lookup (mathRowSpan r) mathWritten ->
                  Just ("\x1d" <> numTxt)
              | otherwise -> Nothing
       in r {mathRowTag = tag'}
    placed group = case (group, reverse group) of
      (b : _, lastB : before) | Just hd <- headOf b, thQed hd -> map clearQed (reverse before) <> [endQed lastB]
      _ -> group
    headOf b = case blockBody b of
      TheoremBlock _ hd _ -> Just hd
      _ -> Nothing
    clearQed b = case blockBody b of
      TheoremBlock st hd is -> b {blockBody = TheoremBlock st hd {thQed = False} is}
      _ -> b
    -- the mark at the end of the last line, or of the last row of a formula
    endQed b = case blockBody b of
      TheoremBlock st hd is
        | DisplayMath dsp lbl m : before <- reverse is ->
            b {blockBody = TheoremBlock st hd {thQed = False} (reverse (DisplayMath dsp lbl (qedRows m) : before))}
        | otherwise -> b {blockBody = TheoremBlock st hd {thQed = True} is}
      MathBlock m -> b {blockBody = MathBlock (qedRows m)}
      _ -> b
    qedRows m = m {mathBlockRows = appendQedToLastRow (mathBlockRows m)}
    appendQedToLastRow rs = case reverse rs of
      [] -> []
      lastR : initRev ->
        let qedTag = case mathRowTag lastR of
              Nothing -> Just "\x1d\x25A1"
              Just t ->
                let txt = fromMaybe t (T.stripPrefix "\x1d" t)
                 in if "\x25A1" `T.isPrefixOf` txt then Just t else Just ("\x1d\x25A1\x3000" <> txt)
         in reverse initRev <> [lastR {mathRowTag = qedTag}]
