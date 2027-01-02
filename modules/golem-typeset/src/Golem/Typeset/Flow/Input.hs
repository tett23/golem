{- | What the units of the body are composed from (root ADR 0898). A unit is
composed from a 'UnitInput' alone: what every unit reads ('BookInput'), and
what it reads of its own ('UnitOwn'). The functions that compose do not take
the input of the book, so a result kept by the comparison of its 'UnitInput'
was made from no other value.
-}
module Golem.Typeset.Flow.Input
  ( FlowEnv (..),
    Images (..),
    noImages,
    BookInput (..),
    BookRefs (..),
    Citation (..),
    UnitInput (..),
    UnitOwn (..),
    unitInput,
    SetEnv (..),
    setEnv,
    unitSetEnv,
    forUnit,
    inputOfRound,
    noteCounts,
    bookNoteSites,
    labelPageOf,
    noteCitationEnv,
    lookEnv,
    withMath,
    unitEnv,
    withFileExceptions,
  )
where

import Data.ByteString (ByteString)
import Data.ByteString qualified as BS
import Data.Foldable (toList)
import Data.Functor (void)
import Data.IntMap.Strict (IntMap)
import Data.IntMap.Strict qualified as IntMap
import Data.List (sortOn)
import Data.Map.Strict (Map)
import Data.Map.Strict qualified as Map
import Data.Maybe (fromMaybe, isJust, maybeToList)
import Data.Set (Set)
import Data.Set qualified as Set
import Data.Text (Text)
import Data.Text.Encoding qualified as TE
import GHC.Generics (Generic)
import Golem.Assemble
import Golem.Bibliography (EntryPart)
import Golem.Doc.Citation (CitePiece (..))
import Golem.Doc.Drawing (ResolvedDrawing)
import Golem.Doc.IR
import Golem.Doc.Made (pictureKey)
import Golem.Layout.Aki (AkiPos (..), noAki, withAkiRule)
import Golem.Layout.Hyphenation.Languages (exceptionPatterns)
import Golem.Layout.Japanese
import Golem.Layout.KnuthPlass hiding (Sp)
import Golem.Layout.Look hiding (Kerning (..))
import Golem.Layout.PageLabel
import Golem.Layout.Paginate (ColumnSetAt (..))
import Golem.LayoutSpec (PageGeometry (..))
import Golem.Length (Sp (..))
import Golem.Math.Layout (bW)
import Golem.Math.Syntax (mathExprToTex)
import Golem.Numerals.Numbering (NoteNumbering (..))
import Golem.Pdf qualified as P
import Golem.Project
import Golem.Project.Style.Local (LocalStyles (..))
import Golem.Project.Style.Types (Composition (..), NotesPlacement (..), Style (..))
import Golem.Syntax
import Golem.Syntax.SameKey (SameKey)
import Golem.Tikz.IR (TikzFigure)
import Golem.Typeset.Flow.Types
import Golem.Typeset.Flow.UnitId (UnitId)
import Golem.Typeset.Fonts
import Golem.Typeset.Math (decodeMathSlot, inlineMathBoxOf, inlineMathPieces, mathBoxAltText, mathFontOf)
import Golem.Typeset.Pages (sourceAtIn)

{- | The environment in which the body is laid out in a round (docs/adr/0173):
the input, the page geometry, the fonts, the pages assumed for the marks,
the images, and what follows from them.
-}
data FlowEnv = FlowEnv
  { feInput :: PdfInput,
    feGeom :: PageGeometry,
    feFonts :: LoadedFonts,
    feAssumed :: Assumed,
    feImages :: Images,
    -- | the widths of the markers of the lists; none before the units are made
    feWidths :: Map Int Sp,
    -- | the reserve for the page number of a table of contents entry: W and two em (golem-driver ADR 0009)
    feTocReserve :: Sp,
    -- | the environment of the book, out of any unit
    feSet :: SetEnv
  }

-- | The images of the figures, and what they were made from.
data Images = Images
  { -- | the images by their source and page
    imContents :: Map (Text, Int) P.FigureContent,
    -- | whether for print
    imPrinted :: Bool,
    -- | the SHA-256 of the bytes of each image file
    imDigests :: Map Text ByteString,
    imTikz :: Map Text TikzFigure
  }

noImages :: Images
noImages = Images Map.empty True Map.empty Map.empty

-- | What the composition of every unit reads: another value of it composes every unit again (root ADR 0898).
data BookInput = BookInput
  { biFonts :: !LoadedFonts,
    biGeom :: !PageGeometry,
    biStyle :: !Style,
    biLocalStyles :: !(Map FileId LocalStyles),
    -- | the widths of the markers of the lists
    biWidths :: !(Map Int Sp),
    biLanguage :: !Text,
    biPrinted :: !Bool,
    biParallel :: !Bool,
    biDigests :: !(Map Text ByteString),
    biTikz :: !(Map Text TikzFigure),
    biBibliography :: !(Map Text [EntryPart Inline]),
    biTitles :: !TitleForms,
    -- | with notes numbered per page, how many notes and sidenotes the book has (docs/adr/0383)
    biMarkReserve :: !(Maybe (Int, Int)),
    -- | and the footnotes, by their spans and numbers, for the first-note targets of citations
    biNoteTargets :: !(Set (SrcSpan, Int))
  }
  deriving stock (Generic)
  deriving anyclass (SameKey)

{- | What the composition looks up by a place or a name: of the book, or cut
to what a unit names ('unitInput').
-}
data BookRefs = BookRefs
  { brCitations :: !(Map SrcSpan Citation),
    -- | whether the marks of any note are prepared for its place
    brNotesPrepared :: !Bool,
    brNotePieces :: !(Map SrcSpan (Map NoteCitationContext (SrcSpan, [CiteItem ()], [CitePiece]))),
    -- | the page of each label, and that of one without any
    brPages :: !(Map Text PageLabel),
    brUnplaced :: !PageLabel,
    -- | the notes and sidenotes numbered per page that labels are on, by their labels (root ADR 0422)
    brNoteRefs :: !(Map Text (NoteChannel, Int)),
    -- | the sizes of the pictures in lines (root ADR 0786)
    brPictures :: !(Map Text (Rational, Rational, Rational)),
    brDrawings :: !(Map Text ResolvedDrawing),
    -- | the numbers of the figures, the tables and the code blocks
    brFigures :: !(Map SrcSpan Text),
    brTables :: !(Map SrcSpan Text),
    brListings :: !(Map SrcSpan Text),
    -- | the cuts of the lines under the frames of wrap around (root ADR 0438)
    brCuts :: !(Map UnitId (Map Int (Sp, Sp))),
    -- | the text of the manuscripts, in pieces by where each starts
    brSources :: !(Map FileId (IntMap ByteString))
  }
  deriving stock (Generic)
  deriving anyclass (SameKey)

-- | A citation mark: its list, the numbers in it, and the marks prepared at its span.
data Citation = Citation
  { ciList :: !(Maybe ListAt),
    ciNumbers :: ![(Text, Int)],
    ciPieces :: ![([CiteItem ()], [CitePiece])]
  }
  deriving stock (Generic)
  deriving anyclass (SameKey)

-- | Every argument of the composition of a unit.
data UnitInput = UnitInput
  { uiBook :: !BookInput,
    uiOwn :: UnitOwn
  }
  deriving stock (Generic)
  deriving anyclass (SameKey)

-- | What the composition of one unit reads (root ADR 0898).
data UnitOwn = UnitOwn
  { uoUnit :: !Unit,
    -- | of the book, what the unit names
    uoRefs :: !BookRefs,
    -- | the image of a figure
    uoImage :: !(Maybe P.FigureContent)
  }
  deriving stock (Generic)
  deriving anyclass (SameKey)

{- | What the composition reads of a round. The four types are taken apart by
the places of their fields, so that a field added to one does not compile
until it is decided here whether the composition reads it: a field that it
does not read is in no 'BookInput' and no 'BookRefs', where the functions
that compose could not find it (root ADR 0898).
-}
inputOfRound :: FlowEnv -> (BookInput, BookRefs)
inputOfRound
  ( FlowEnv
      inp@( PdfInput
              _files -- not read by the composition: the images are in 'Images'
              project
              style
              book
              parallel
              _inputs -- not read by the composition: for the instance ID
              bibliography
              _marks -- not read by the composition: the crop marks
              localStyles
              _masters -- not read by the composition: the master pages of the files
              _styleFile -- not read by the composition: the place of diagnostics
              _runningVars -- not read by the composition: the running heads
              _projectVars -- not read by the composition: the running heads
              _styleText -- not read by the composition: the place of diagnostics
              _paths -- not read by the composition: the paths of the pages
              _scope -- not read by the composition: it is in the units and in the pages assumed
            )
      geom
      fonts
      ( Assumed
          labels
          marks
          cuts
          _masterPages -- not read by the composition: the cuts are made from them
          unplaced
        )
      (Images _contents printed digests tikz) -- the image of a figure is in its 'UnitOwn'
      widths
      _tocReserve -- not read by the composition: it is in the units
      _set -- not read by the composition: it is made from this
    ) =
    ( BookInput
        { biFonts = fonts,
          biGeom = geom,
          biStyle = style,
          biLocalStyles = localStyles,
          biWidths = widths,
          biLanguage = bookLanguage inp,
          biPrinted = printed,
          biParallel = parallel,
          biDigests = digests,
          biTikz = tikz,
          biBibliography = bibliography,
          biTitles = TitleForms titleSeparators titleFormats,
          biMarkReserve = if perPage then Just (noteCounts book) else Nothing,
          biNoteTargets = if perPage then Set.fromList [(sp, n) | (ChannelNote, n, sp) <- bookNoteSites book] else Set.empty
        },
      BookRefs
        { brCitations = Map.fromList [(sp, citation sp) | sp <- map snd (Map.keys citeMarks) <> Map.keys citationPieces],
          brNotesPrepared = not (Map.null noteCitationPieces),
          brNotePieces = Map.fromListWith Map.union [(nccNoteSpan context, Map.singleton context found) | (context, found) <- Map.toList noteCitationPieces],
          brPages = Map.union (Map.fromList [(l, Map.findWithDefault unplaced (ltSpan t) marks) | (l, t) <- Map.toList bookLabelTargets, isJust (ltNote t)]) labels,
          brUnplaced = unplaced,
          brNoteRefs = if perPage then Map.mapMaybe (\t -> ltNote t >>= pageNumbered) bookLabelTargets else Map.empty,
          brPictures = Map.map (\p -> (lpWidth p, lpHeight p, lpDepth p)) linePictures,
          brDrawings = drawings,
          brFigures = figures,
          brTables = tables,
          brListings = listings,
          brCuts = cuts,
          brSources = Map.map (IntMap.singleton 0 . TE.encodeUtf8 . sfText) (projectSources project)
        }
    )
    where
      Book
        _docs -- not read by the composition: the units are made from them
        _separators -- not read by the composition: they are in the units
        _headings -- not read by the composition: they are in the units
        _anchors -- not read by the composition: the ids of HTML
        figures
        listings
        tables
        _toc -- not read by the composition: it is in the units
        _tocDepth -- not read by the composition: it is in the units
        _indexes -- not read by the composition: they are in the units
        bibliographies
        _bibliographyEntries -- not read by the composition: they are in the units
        _bibliographyMarkup -- not read by the composition: they are in the units and in the marks prepared
        _frameMarkup -- not read by the composition: the frames of the master pages
        _bibliographyLabels -- not read by the composition: they are in the units
        _hangingIndent -- not read by the composition: it is in the units
        citationPieces
        noteCitationPieces
        citeMarks
        bookLabelTargets
        _referenced -- not read by the composition: the ids of HTML
        _unnamedPages -- not read by the composition: the outputs without pages
        _chapterOf -- not read by the composition: it is in the units
        _channels -- not read by the composition: they are in the units
        _channelDecls -- not read by the composition: they are in the units
        titleSeparators
        titleFormats
        _theoremNameStyles -- not read by the composition: they are in the units
        _images -- not read by the composition: the image of a figure is in its 'UnitOwn'
        drawings
        linePictures
        _numbering = -- not read by the composition: the sheets of a book
          book
      perPage = stNotesNumbering style == NumberPerPage
      citation sp =
        let list = Map.lookup (spanFile sp, sp) citeMarks
         in Citation (list >>= fst) (fromMaybe [] (list >>= (`lookup` bibliographies) . fst)) (Map.findWithDefault [] sp citationPieces)
      pageNumbered = \case
        NoteTarget FootnoteChannel n -> Just (ChannelNote, n)
        NoteTarget SidenoteChannel n -> Just (ChannelSidenote, n)
        _ -> Nothing

{- | How many notes and how many sidenotes the book has (docs/adr/0383):
numbered per page, the book numbers them in its order before the pages
are known, so the largest number of each is how many there are.
-}
noteCounts :: Book -> (Int, Int)
noteCounts book =
  let found = bookNoteSites book
   in (maximum (0 : [n | (ChannelNote, n, _) <- found]), maximum (0 : [n | (ChannelSidenote, n, _) <- found]))

-- | The input of the composition of a unit of a round.
unitInput :: FlowEnv -> Unit -> UnitInput
unitInput fe u =
  UnitInput (seBook (feSet fe)) $
    UnitOwn u (cutTo u (seRefs (feSet fe))) $ case uKind u of
      UFigure fig -> Map.lookup (figureKey fig) (imContents (feImages fe))
      _ -> Nothing

-- | What the inlines of a unit name in the book.
data Names = Names
  { naSpans :: [SrcSpan],
    naPages :: [Text],
    naNoteLabels :: [Text],
    naCites :: [(SrcSpan, [CiteItem ()])],
    naNotes :: [SrcSpan],
    naPictures :: [Text]
  }

{- | The references of the book cut to what a unit names: a name left out is
not found by the composition, of the first build as of any other.
-}
cutTo :: Unit -> BookRefs -> BookRefs
cutTo u refs =
  BookRefs
    { brCitations = citations,
      brNotesPrepared = brNotesPrepared refs,
      brNotePieces = if brNotesPrepared refs then Map.restrictKeys (brNotePieces refs) (Set.fromList (maybe id ((:) . nccNoteSpan) (uNoteCitationContext u) (naNotes names))) else Map.empty,
      brPages = Map.fromList [(l, Map.findWithDefault (brUnplaced refs) l (brPages refs)) | l <- naPages names],
      brUnplaced = plainLabel 1,
      brNoteRefs = Map.restrictKeys (brNoteRefs refs) (Set.fromList (naNoteLabels names)),
      brPictures = Map.restrictKeys (brPictures refs) (Set.fromList (naPictures names)),
      brDrawings = case uKind u of
        UFigure fig | Just source <- figureFileSource (figSource fig) -> Map.restrictKeys (brDrawings refs) (Set.singleton source)
        _ -> Map.empty,
      brFigures = case uKind u of UFigure _ -> here (brFigures refs); _ -> Map.empty,
      brTables = case uKind u of UTable _ -> here (brTables refs); _ -> Map.empty,
      brListings = case uKind u of UCode {} -> here (brListings refs); _ -> Map.empty,
      brCuts = Map.restrictKeys (brCuts refs) (Set.singleton (uIndex u)),
      brSources = cutSources (uSpan u) (naSpans names) (brSources refs)
    }
  where
    here = (`Map.restrictKeys` Set.singleton (uSpan u))
    own = unitNames u
    citations = Map.fromListWith (\a b -> a {ciNumbers = ciNumbers a <> [n | n <- ciNumbers b, n `notElem` ciNumbers a]}) [(sp, citing items c) | (sp, items) <- naCites own, Just c <- [Map.lookup sp (brCitations refs)]]
    citing items c =
      let pieces = ciPieces c
          keys = map citKey items <> [k | (_, ps) <- pieces, p <- ps, k <- pieceKey p]
       in c {ciNumbers = [n | n@(k, _) <- ciNumbers c, k `elem` keys]}
    pieceKey = \case
      CiteNumber k _ -> [k]
      CiteReference k _ -> [k]
      _ -> []
    -- the marks prepared have inlines of their own, from the bibliography
    names
      | Map.null citations && not (brNotesPrepared refs) = own
      | otherwise = inlineNames own [i | ps <- map snd (concatMap ciPieces (toList citations)) <> [ps | sp <- naNotes own <> map nccNoteSpan (maybeToList (uNoteCitationContext u)), (_, _, ps) <- maybe [] toList (Map.lookup sp (brNotePieces refs))], CiteInlines _ is <- ps, i <- is]

{- | The text of the manuscripts at spans: of the block of a unit, and of the
spans outside it, those that touch each other in one piece.
-}
cutSources :: SrcSpan -> [SrcSpan] -> Map FileId (IntMap ByteString) -> Map FileId (IntMap ByteString)
cutSources block spans sources = Map.mapMaybeWithKey pieces (Map.fromListWith (flip (<>)) [(f, [(from, to)]) | (f, from, to) <- merged])
  where
    merged = (spanFile block, spanStart block, spanEnd block) : [(spanFile sp, spanStart sp, spanEnd sp) | sp <- spans, not (inBlock sp)]
    inBlock sp = spanFile sp == spanFile block && spanStart sp >= spanStart block && spanEnd sp <= spanEnd block
    pieces f ranges = do
      whole <- Map.lookup f sources
      pure (IntMap.fromList [(from, BS.take (to - from) (BS.drop from bytes)) | (from, to) <- joined (sortOn fst ranges), bytes <- take 1 (toList whole)])
    joined ((a, b) : (c, d) : rest) | c <= b = joined ((a, max b d) : rest)
    joined (r : rest) = r : joined rest
    joined [] = []

-- | The source of a span in the pieces.
sourceIn :: Map FileId (IntMap ByteString) -> SrcSpan -> Maybe ByteString
sourceIn sources sp = do
  (from, bytes) <- IntMap.lookupLE (spanStart sp) =<< Map.lookup (spanFile sp) sources
  pure (BS.take (spanEnd sp - spanStart sp) (BS.drop (spanStart sp - from) bytes))

unitNames :: Unit -> Names
unitNames u = foldl' inlineNames (Names [] [] [] [] [] []) lists
  where
    lists =
      uInlines u
        : maybeToList (uMarker u) <> case uKind u of
          UTable t -> maybeToList (tableCaption t) <> tableHeader t <> concat (tableRows t)
          UFigure fig -> concatMap blockNoteInlineLists (figCaption fig)
          UCode _ code -> maybeToList (codeCaption code) <> [[Text sp (clText l)] | l <- codeLines code, Just sp <- [clSpan l]]
          _ -> []

{- | The names in inlines, at any depth, with those found before. Every
constructor is here, so that one added says what it names.
-}
inlineNames :: Names -> [InlineF r] -> Names
inlineNames = foldl' $ \names -> \case
  Text sp _ -> at sp names
  Ruby sp _ a -> inlineNames (at sp names) (raBase a)
  Kenten sp _ is -> inlineNames (at sp names) is
  Color sp _ is -> inlineNames (at sp names) is
  CharStyle sp _ is -> inlineNames (at sp names) is
  Tcy sp _ -> at sp names
  Warichu sp _ -> at sp names
  Upright sp _ -> at sp names
  Number sp _ _ -> at sp names
  Ref sp kind l ->
    let names' = (at sp names) {naNoteLabels = l : naNoteLabels names}
     in if kind == RefPage then names' {naPages = l : naPages names'} else names'
  Deferred sp _ -> at sp names
  Note sp _ _ body -> note sp body names
  Sidenote sp _ _ body -> note sp body names
  Endnote sp _ _ body -> note sp body names
  IndexMark sp _ -> at sp names
  Cite sp items -> inlineNames ((at sp names) {naCites = (sp, map void items) : naCites names}) (citeInlines items)
  ProofComment sp _ -> at sp names
  LineBreak sp -> at sp names
  Aki sp _ -> at sp names
  Kern sp _ -> at sp names
  VariationGlyph sp _ _ _ -> at sp names
  DirectCid sp _ _ _ _ -> at sp names
  OpenTypeFeatures sp _ _ is -> inlineNames (at sp names) is
  FontAxes sp _ _ is -> inlineNames (at sp names) is
  FontFallback sp _ is -> inlineNames (at sp names) is
  Outlined sp is -> inlineNames (at sp names) is
  InlineUnit sp _ _ -> at sp names
  Fill sp -> at sp names
  Distribute sp _ is -> inlineNames (at sp names) is
  HideInline sp _ -> at sp names
  Boxed sp _ is -> inlineNames (at sp names) is
  MathInline sp _ _ -> at sp names
  DisplayMath sp _ _ -> at sp names
  TikzInline sp _ body opts -> (at sp names) {naPictures = pictureKey body opts : naPictures names}
  ChannelItem sp item -> inlineNames (at sp names) (ciBody item)
  Link sp _ is -> inlineNames (at sp names) is
  Lang sp _ is -> inlineNames (at sp names) is
  Resolved sp _ l is -> inlineNames ((at sp names) {naNoteLabels = l : naNoteLabels names}) is
  QuoteMark sp _ _ -> at sp names
  JoinLeft sp -> at sp names
  JoinUp sp -> at sp names
  where
    at sp names = names {naSpans = sp : naSpans names}
    note sp body names = foldl' inlineNames ((at sp names) {naNotes = sp : naNotes names}) (noteParagraphs body)

{- | The environment a unit is composed in, which follows from its input; or
that of the book out of any unit, for what is not of one.
-}
data SetEnv = SetEnv
  { seBook :: BookInput,
    seRefs :: BookRefs,
    seParams :: Params,
    -- | the measure of a column
    seMeasure :: Sp,
    -- | notes at the end of the chapter, not at the foot of the page (golem-driver ADR 0026)
    seNotesAtEnd :: Bool,
    -- | the composition of the body size of style.toml
    seBodyEnv :: ComposeEnv,
    -- | where the characters of a text are in the sources (docs/adr ADR 0195)
    seSourceAt :: SrcSpan -> Text -> Int -> Int,
    seDocumentIndex :: Int
  }

setEnv :: BookInput -> BookRefs -> SetEnv
setEnv book refs = se
  where
    style = biStyle book
    geom = biGeom book
    se =
      SetEnv
        { seBook = book,
          seRefs = refs,
          seParams = kpParams style geom,
          seMeasure = columnMeasure geom,
          seNotesAtEnd = stNotesPlacement style == PlaceChapterEnd,
          seBodyEnv = lookEnv se (bodyLook style (pgFontSize geom)),
          seSourceAt = sourceAtIn (sourceIn (brSources refs)),
          seDocumentIndex = 0
        }

-- | The environment of a unit from its input.
unitSetEnv :: UnitInput -> SetEnv
unitSetEnv (UnitInput book own) = forUnit (setEnv book (uoRefs own)) (uoUnit own)

{- | The environment of a unit: the measure of a column of its set of columns
(root ADR 0717), and its document.
-}
forUnit :: SetEnv -> Unit -> SetEnv
forUnit se u = (maybe se (\set -> se {seMeasure = csMeasure set}) (uColumnSet u)) {seDocumentIndex = uDocumentIndex u}

-- | Attach one prepared S1 note's immutable structural occurrence lookup.
noteCitationEnv :: SetEnv -> NoteCitationContext -> ComposeEnv -> ComposeEnv
noteCitationEnv se context env
  | not (brNotesPrepared (seRefs se)) = env
  | otherwise = env {ceCiteOrdinal = nccOccurrence context, ceCitePiecesAt = Just (\ordinal -> notePieces (seRefs se) scoped {nccOccurrence = ordinal})}
  where
    scoped = case context of
      NoteCitationContext sp channel number occurrence -> NoteCitationContextInDocument sp channel number occurrence (seDocumentIndex se)
      NoteCitationContextInDocument {} -> context

-- | The marks prepared for an occurrence in a note ('resolvedNoteCitationPiecesIn').
notePieces :: BookRefs -> NoteCitationContext -> SrcSpan -> [CiteItem ()] -> Maybe [CitePiece]
notePieces refs context = resolvedNoteCitationPiecesIn (Map.findWithDefault Map.empty (nccNoteSpan context) (brNotePieces refs)) context

-- | The composition of a look; citations show their numbers (golem-driver ADR 0007).
lookEnv :: SetEnv -> Look -> ComposeEnv
lookEnv se lk =
  withUnitMathBoxes
    se
    IntMap.empty
    (composeEnv (biLanguage book) (biStyle book) (biGeom book) (biFonts book) emptyAssumed lk)
      { ceCiteNumber = citeNumberAt,
        ceCitePieces = \sp items -> Map.lookup sp (brCitations refs) >>= lookup items . ciPieces,
        ceCiteLink = \sp k -> case Map.lookup sp (brCitations refs) >>= ciList of
          Just (_, at) | isJust (citeNumberAt sp k) -> Just (LinkTo (DestBibEntry at k))
          _ -> Nothing,
        ceSourceAt = seSourceAt se,
        ceMarkReserve = biMarkReserve book,
        cePageOf = \l -> Just (Map.findWithDefault (brUnplaced refs) l (brPages refs)),
        ceNoteRefOf = \l -> Map.lookup l (brNoteRefs refs),
        ceCiteNoteRefOf = \sp n -> if Set.member (sp, n) (biNoteTargets book) then Just (ChannelNote, n) else Nothing
      }
  where
    book = seBook se
    refs = seRefs se
    citeNumberAt sp k = Map.lookup sp (brCitations refs) >>= lookup k . ciNumbers

-- | 'withMath' in the book and the fonts of the flow.
withUnitMathBoxes :: SetEnv -> IntMap MathBox -> ComposeEnv -> ComposeEnv
withUnitMathBoxes se = withMath (\key -> Map.findWithDefault (0, 0, 0) key (brPictures (seRefs se))) (biFonts (seBook se))

{- | The math of a composition: a display slot key of 'uInlines' resolved
in the math boxes of its unit, any other key laid as inline math (root
ADR 0761).
-}
withMath :: (Text -> (Rational, Rational, Rational)) -> LoadedFonts -> IntMap MathBox -> ComposeEnv -> ComposeEnv
withMath pictureSize fonts boxes env =
  let lookupBox src = decodeMathSlot src >>= (`IntMap.lookup` boxes)
   in env
        { ceMathPieces = \lk' src expr -> case mathFontOf fonts (lkFace lk') of
            Nothing -> []
            Just mf -> case lookupBox src of
              Just mb -> [(mb, bW (inlineMathBoxOf mf mb), (0, 0, 0), 10000)]
              Nothing -> inlineMathPieces mf expr,
          ceMathAlt = \src expr -> case lookupBox src of
            Just mb -> mathBoxAltText mb
            Nothing -> mathExprToTex expr,
          cePictureSize = pictureSize
        }

{- | The page of a label (docs/adr/0260): of the block it is on, or of the
mark of the note it is on, followed as an index mark by its span (root
ADR 0422).
-}
labelPageOf :: Book -> Assumed -> Text -> PageLabel
labelPageOf book assumed l = case Map.lookup l (bookLabels book) of
  Just LabelTarget {ltNote = Just _, ltSpan = sp} -> Map.findWithDefault (asUnplaced assumed) sp (asMarks assumed)
  _ -> Map.findWithDefault (asUnplaced assumed) l (asLabels assumed)

-- | The notes and the sidenotes of the book in its order: the channel, the number and the span of each (docs/adr/0383).
bookNoteSites :: Book -> [(NoteChannel, Int, SrcSpan)]
bookNoteSites book = concatMap (concatMap inlineNotes) (concatMap blockNoteInlineLists (concat [bs | Document _ bs <- bookDocs book]))
  where
    inlineNotes :: InlineF r -> [(NoteChannel, Int, SrcSpan)]
    inlineNotes = \case
      Ruby _ _ a -> concatMap inlineNotes (raBase a)
      Note sp n _ nb -> (ChannelNote, n, sp) : concatMap inlineNotes (concat (noteParagraphs nb))
      Sidenote sp n _ nb -> (ChannelSidenote, n, sp) : concatMap inlineNotes (concat (noteParagraphs nb))
      -- the endnotes are not numbered per page: their bodies alone (root ADR 0412)
      Endnote _ _ _ nb -> concatMap inlineNotes (concat (noteParagraphs nb))
      Kenten _ _ xs -> concatMap inlineNotes xs
      Color _ _ xs -> concatMap inlineNotes xs
      CharStyle _ _ xs -> concatMap inlineNotes xs
      OpenTypeFeatures _ _ _ xs -> concatMap inlineNotes xs
      FontAxes _ _ _ xs -> concatMap inlineNotes xs
      FontFallback _ _ xs -> concatMap inlineNotes xs
      Outlined _ xs -> concatMap inlineNotes xs
      Lang _ _ xs -> concatMap inlineNotes xs
      Link _ _ xs -> concatMap inlineNotes xs
      Resolved _ _ _ xs -> concatMap inlineNotes xs
      Distribute _ _ xs -> concatMap inlineNotes xs
      Boxed _ _ xs -> concatMap inlineNotes xs
      _ -> []

-- | The composition of the text of a unit: its look, its document's style and the aki set of its paragraph style.
unitEnv :: SetEnv -> Unit -> ComposeEnv
unitEnv se u =
  let base = (maybe id (noteCitationEnv se {seDocumentIndex = uDocumentIndex u}) (uNoteCitationContext u) (exceptionsOf (withDocStyle (uStyle u) (lookEnv se (uLook u))))) {ceAkiSet = akiSet, ceKinsokuSet = kinsokuSetOf (uStyle u) (unitParaStyle u), ceLabelInlines = unitLabelInlines u, ceLabelLink = unitLabelLink u}
   in if IntMap.null (uMathBoxes u) then base else withUnitMathBoxes se (uMathBoxes u) base
  where
    exceptionsOf = if madeByGolem u then id else withFileExceptions se (spanFile (uSpan u))
    -- without the space before the bracket that starts a tight paragraph, which is in its indent (root ADR 0788)
    akiSet
      | UPara Indent {inHoldsOpening = True} <- uKind u = withAkiRule [AkiParagraphStart] [AkiChar Opening] noAki paraAkiSet
      | otherwise = paraAkiSet
    paraAkiSet = akiSetOf (uStyle u) (unitParaStyle u)
    -- the paragraph style of the sets: body for a heading
    unitParaStyle = case uKind u of UHeading {} -> const Nothing; _ -> uParaStyle

{- | The hyphenation exceptions of a file, of its @hyphenation-exceptions
lines, over those of the book (docs/adr ADR 0272): the text of a block
takes those of the file it is written in, an imported block those of the
imported file, the body of a note and a caption those of the file of the
note and the figure.
-}
withFileExceptions :: SetEnv -> FileId -> ComposeEnv -> ComposeEnv
withFileExceptions se fid e =
  let book = seBook se
      file = maybe Map.empty lsHyphenationExceptions (Map.lookup fid (biLocalStyles book))
   in e {cePatterns = exceptionPatterns (biLanguage book) file (compHyphenationExceptions (stComposition (biStyle book)))}
