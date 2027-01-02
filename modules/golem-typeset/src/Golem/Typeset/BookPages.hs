{- | The pages that a layout of the whole book gives to what is in it, and
the input that lays out one sheet with them (root ADR 0830).
-}
module Golem.Typeset.BookPages
  ( BookPages (..),
    SheetPages (..),
    noPages,
    bookPages,
    sheetInput,
    shownPages,
  )
where

import Data.List (sortOn)
import Data.List.NonEmpty (NonEmpty (..))
import Data.List.NonEmpty qualified as NonEmpty
import Data.Map.Strict (Map)
import Data.Map.Strict qualified as Map
import Data.Maybe (listToMaybe, mapMaybe)
import Data.Set (Set)
import Data.Set qualified as Set
import Data.Text (Text)
import Golem.Assemble (Book (..))
import Golem.Doc.IR
import Golem.Layout.PageLabel (PageLabel (..), plainLabel)
import Golem.Layout.Paginate (NoteId (..), PageOutAt (..), Slotted (..), labelPages, markPages)
import Golem.Syntax (FileId, SrcSpan (..))
import Golem.Typeset.Flow.Build (paraStartAndKeep)
import Golem.Typeset.Flow.Frames (placedPage)
import Golem.Typeset.Flow.Heads (bookSections, headingPages, layoutLabels, masterBlockSites, pageInBook, pagesOf)
import Golem.Typeset.Flow.Types (PdfLayout (..), PlacedFigure (..), PlacedFrame (..), Unit (..), UnitKind (..))
import Golem.Typeset.Fonts (PdfInput (..))
import Golem.Typeset.SheetScope (SheetScope (..))

-- | The pages of a layout of the whole book.
data BookPages = BookPages
  { -- | of each label
    bpLabels :: !(Map Text PageLabel),
    -- | of each mark of the index, the channels and the notes
    bpMarks :: !(Map SrcSpan PageLabel),
    -- | of each heading, by the span of its block
    bpHeadings :: !(Map SrcSpan PageLabel),
    -- | of each document with something on a page, in the order of the book
    bpSheets :: ![SheetPages]
  }
  deriving stock (Eq, Show)

-- | The pages of a document of the book.
data SheetPages = SheetPages
  { spFile :: !FileId,
    -- | the first page with something of the document
    spFirst :: !PageLabel,
    -- | whether a break puts it at the top of that page, with nothing of the documents before it
    spStartsPage :: !Bool,
    -- | from the first page to the last
    spPages :: !Int
  }
  deriving stock (Eq, Show)

-- | The pages of a book that was never laid out.
noPages :: BookPages
noPages = BookPages Map.empty Map.empty Map.empty []

bookPages :: PdfInput -> PdfLayout -> BookPages
bookPages inp layout =
  BookPages
    { bpLabels = Map.map inBook (labelPages (bookSections inp) pages),
      bpMarks = Map.map inBook (markPages (bookSections inp) pages),
      bpHeadings = Map.map (labelOf . fromInteger) (headingPages (plHeadingSpans layout) pages),
      bpSheets = mapMaybe sheet (zip [0 ..] (bookDocs (piBook inp)))
    }
  where
    pages = plPages layout
    inBook = pageInBook inp pages
    labels = layoutLabels inp layout
    labelOf n = Map.findWithDefault (plainLabel n) n labels
    contents = pageContents inp layout
    order = Map.fromListWith min (zip (map docFile (bookDocs (piBook inp))) [0 :: Int ..])
    -- the document of each page that comes first in the book
    firsts = Map.mapMaybe (listToMaybe . sortOn (`Map.lookup` order) . Set.toList) contents
    opening = openingDocuments (map snd (plUnits layout))
    sheet (i, Document fid _) = case [n | (n, files) <- Map.toAscList contents, Set.member fid files] of
      [] -> Nothing
      n : ns -> Just (SheetPages fid (labelOf n) (Map.lookup n firsts == Just fid && Set.member i opening) (NonEmpty.last (n :| ns) - n + 1))

{- | The places in the book of the documents that a break puts at the top of
a page, not only the lines before them that fill the last one. The page
breaks are chosen together between two such breaks (root ADR 0655), so
that a document without one is laid out as in the book only with those
before and after it. A break of the column, and one in a list, is not
counted.
-}
openingDocuments :: [Unit] -> Set Int
openingDocuments = go Nothing True
  where
    -- the document of the last unit with content, and whether the page is closed since it
    go _ _ [] = Set.empty
    go before closed (u : us)
      | not (hasContent u) = go before (closed || closes u) us
      | otherwise = (if before /= Just at && (closed || closes u) then Set.insert at else id) (go (Just at) False us)
      where
        at = uDocumentIndex u
    hasContent u = case uKind u of
      UBreak _ -> False
      USection {} -> False
      UMaster _ -> False
      UGap _ -> False
      UBlank _ -> False
      UKeepNext _ -> False
      UPageControl _ -> False
      UHeldNeedLines {} -> False
      UColumns _ -> False
      USetColumns {} -> False
      _ -> True
    closes u = case uKind u of
      UBreak k -> k /= BreakColumn
      USection {} -> True
      UHeading _ _ recto -> recto
      UPara _ -> maybe False (/= BreakColumn) (fst (paraStartAndKeep u))
      _ -> False

{- | The documents with something on each page: a line, a figure, a note, a
frame or a path.
-}
pageContents :: PdfInput -> PdfLayout -> Map Int (Set FileId)
pageContents inp layout =
  Map.fromListWith Set.union $
    [(poNumber p, Set.fromList (mapMaybe slotFile (poSlots p) <> [f | (NoteId sp _, _, _) <- poFootnotes p, let f = spanFile sp])) | p <- plPages layout]
      <> [(n, Set.fromList [spanFile (pfrSpan f) | f <- frames, not (pfrMaster f)]) | (n, frames) <- Map.toList (plFrames layout)]
      <> [(n, Set.singleton fid) | Document fid blocks <- bookDocs (piBook inp), at <- pathsIn blocks, Just n <- [placedPage inp layout fid at]]
  where
    slotFile (_, slot) = case slot of
      SLine l -> lineFile l
      SHeading l _ -> lineFile l
      SCode l _ _ -> lineFile l
      SFigure i -> figureFile i
      SWrapped i -> figureFile i
      SPageFigure i -> figureFile i
    lineFile l = snd <$> Map.lookupLE l lineFiles
    -- a paragraph beside a wrapped figure may be of the document after that of the figure
    lineFiles = Map.union (plBesideFiles layout) (plLineFiles layout)
    figureFile i = Map.lookup i (plFigures layout) >>= \f -> Map.lookup (pfUnit f) unitFiles
    unitFiles = Map.fromList [(i, spanFile (uSpan u)) | (i, u) <- plUnits layout]
    pathsIn = concatMap $ \b -> case blockBody b of
      PathBlock {} -> [blockSpan b]
      BulletList items -> pathsIn (concatMap itemBlocks items)
      OrderedList items -> pathsIn (concatMap itemBlocks items)
      DefList gs -> pathsIn (concat (concatMap dgDefs gs))
      _ -> []

{- | The numbers in the layout of the pages that are drawn, in order: every
page, or for a sheet laid out alone those with something of that sheet.
-}
shownPages :: PdfInput -> PdfLayout -> [Int]
shownPages inp layout = case piScope inp of
  Nothing -> numbers
  Just scope -> [n | n <- numbers, maybe False (Set.member (scSheet scope)) (Map.lookup n contents)]
  where
    numbers = [poNumber p | p : _ <- pagesOf (plPages layout)]
    contents = pageContents inp layout

{- | The input of the PDF of one sheet: the documents laid out with it, by
their places in the book, the page the first of them starts on, and the
pages of a layout of the whole book. The other documents are left without
their blocks, so that the numbers and the titles of the book stay.
-}
sheetInput :: BookPages -> PageLabel -> FileId -> Set Int -> PdfInput -> PdfInput
sheetInput known firstPage sheet documents inp =
  inp
    { piBook = book {bookDocs = [if Set.member i documents then d else d {docBlocks = []} | (i, d) <- docs]},
      piScope =
        Just
          SheetScope
            { scSheet = sheet,
              scDocuments = documents,
              scFirstPage = firstPage,
              scLabels = bpLabels known,
              scMarks = bpMarks known,
              scHeadings = bpHeadings known,
              scHeadingsBefore = concatMap (headingsOf . docFile) before,
              scFileBefore = listToMaybe [(fid, snd <$> lastOf (Map.findWithDefault [] fid sites)) | Document fid (_ : _) <- reverse before]
            }
    }
  where
    book = piBook inp
    docs = zip [0 ..] (bookDocs book)
    before = [d | (i, d) <- docs, maybe False (i <) (Set.lookupMin documents)]
    headingsOf fid = [h | (sp, h) <- Map.toAscList (bookHeadings book), spanFile sp == fid]
    sites = masterBlockSites inp
    lastOf = fmap NonEmpty.last . NonEmpty.nonEmpty
