{- | Proof of concept (branch poc/resident-incremental): what the layout of a
build takes from the build before it, in one resident process.
-}
module Golem.Typeset.Kept
  ( LayoutKept (..),
    layoutMemory,
    carriesOver,
    assumedNow,
    sameUnit,
    sparseIndices,
    documentStride,
  )
where

import Data.ByteString (ByteString)
import Data.ByteString qualified as BS
import Data.ByteString.Unsafe qualified as BU
import Data.Functor.Const (Const (..))
import Data.IORef (IORef)
import Data.List (mapAccumL)
import Data.Map.Strict (Map)
import Data.Map.Strict qualified as Map
import Data.Maybe (fromMaybe, isJust, isNothing)
import Data.Text (Text)
import Data.Text.Encoding qualified as TE
import Golem.Assemble (Book (..))
import Golem.Doc.Citation (citationCount)
import Golem.Doc.IR
import Golem.Doc.Made (traverseSpans)
import Golem.Layout.Paginate (GridRoundCache)
import Golem.LayoutSpec (PageGeometry)
import Golem.Project
import Golem.Resident qualified as R
import Golem.Syntax
import Golem.Tikz.IR (TikzFigure)
import Golem.Typeset.Flow.Types
import Golem.Typeset.Fonts

-- | The last round of a build, with all its input.
data LayoutKept = LayoutKept
  { lkInput :: PdfInput,
    lkGeom :: PageGeometry,
    lkFonts :: LoadedFonts,
    lkDigests :: Map Text ByteString,
    lkTikz :: Map Text TikzFigure,
    lkPrinted :: Bool,
    lkBuilt :: Built,
    -- | the pages that the last round gave, which the next build assumes
    lkAssumed :: Assumed,
    lkGrid :: Maybe GridRoundCache
  }

layoutMemory :: IORef (Maybe LayoutKept)
layoutMemory = R.newMemory Nothing
{-# NOINLINE layoutMemory #-}

-- | How far apart the numbers of the units and of the lines of two documents start.
documentStride :: Int
documentStride = 1048576

{- | The units numbered from a multiple of 'documentStride' in each document,
so that an edit of one document moves no number of another.
-}
sparseIndices :: [Unit] -> [Int]
sparseIndices = snd . mapAccumL step (0, 0)
  where
    step (top, next) u
      | uDocumentIndex u > top = let i = uDocumentIndex u * documentStride in ((uDocumentIndex u, i + 1), i)
      | otherwise = ((top, next + 1), next)

{- | Whether a unit that is equal in two builds is composed the same in both:
Nothing when what every composition reads differs. What a unit reads beside
itself: the style, the measures, the fonts, the figures; the texts of the
sources at its spans; the tables of citations of the book, when it cites.
-}
carriesOver :: LayoutKept -> PdfInput -> PageGeometry -> LoadedFonts -> Map Text ByteString -> Map Text TikzFigure -> Bool -> Maybe (Unit -> Bool)
carriesOver old inp geom fonts digests tikz printed
  | R.samePointer (lkFonts old) fonts,
    lkPrinted old == printed,
    lkGeom old == geom,
    R.same (piStyle before) (piStyle inp),
    piLocalStyles before == piLocalStyles inp,
    piBibliography before == piBibliography inp,
    piParallel before == piParallel inp,
    bookLanguage before == bookLanguage inp,
    lkDigests old == digests,
    lkTikz old == tikz,
    bookTitleSeparators oldBook == bookTitleSeparators book,
    bookTitleFormats oldBook == bookTitleFormats book,
    notesAsBefore =
      Just (\u -> all textSame (unitSpans u) && (citesAsBefore || not (cites u)) && numberedAsBefore u)
  | otherwise = Nothing
  where
    before = lkInput old
    oldBook = piBook before
    book = piBook inp
    -- with the notes numbered per page the marks reserve room by the numbers of the book
    notesAsBefore = bookNoteSites oldBook == bookNoteSites book || isNothing (feMarkReserve (bFlowEnv (lkBuilt old)))
    citesAsBefore = bookCiteMarks oldBook == bookCiteMarks book && bookNoteCitationPieces oldBook == bookNoteCitationPieces book && bookCitationPieces oldBook == bookCitationPieces book
    -- the number of a caption and the drawing of a figure are in the book, not in the unit
    numberedAsBefore u = case uKind u of
      UTable _ -> alike bookTables
      UFigure fig -> alike bookFigures && drawing oldBook fig == drawing book fig
      UCode _ _ -> alike bookListings
      _ -> True
      where
        alike field = Map.lookup (uSpan u) (field oldBook) == Map.lookup (uSpan u) (field book)
    drawing b fig = figureFileSource (figSource fig) >>= (`Map.lookup` bookDrawings b)
    textSame sp = case Map.lookup (spanFile sp) parts of
      Nothing -> False
      Just Whole -> True
      Just (Around p s) -> spanEnd sp <= p || spanStart sp >= s
    parts = Map.intersectionWith common (projectSources (piProject before)) (projectSources (piProject inp))

{- | The pages the build before ended with, their marks at the places of the
sources now: after an edit, those after it have moved by what it added. It
is what the first round assumes, and no more: a wrong one costs a round.
-}
assumedNow :: LayoutKept -> PdfInput -> Assumed
assumedNow old inp = (lkAssumed old) {asMarks = Map.fromList [(moved sp, label) | (sp, label) <- Map.toList (asMarks (lkAssumed old))]}
  where
    moves = Map.intersectionWith move (projectSources (piProject (lkInput old))) (projectSources (piProject inp))
    moved sp = fromMaybe id (Map.lookup (spanFile sp) moves) sp
    move a b
      | sfText a == sfText b = id
      | otherwise =
          let x = TE.encodeUtf8 (sfText a)
              y = TE.encodeUtf8 (sfText b)
              delta = BS.length y - BS.length x
              back i
                | i > max 0 (negate delta) && BU.unsafeIndex x (i - 1) == BU.unsafeIndex y (i + delta - 1) = back (i - 1)
                | otherwise = i
              after = back (BS.length x)
           in \sp -> if spanStart sp >= after then mkSpan (spanFile sp) (spanStart sp + delta) (spanEnd sp + delta) else sp

data Common
  = Whole
  | -- | the same up to the first place, and, of two texts of one length, from the second
    Around !Int !Int

common :: SourceFile -> SourceFile -> Common
common a b
  | sfText a == sfText b = Whole
  | otherwise = Around prefix suffix
  where
    x = TE.encodeUtf8 (sfText a)
    y = TE.encodeUtf8 (sfText b)
    prefix = agree 0
    agree i
      | i < BS.length x && i < BS.length y && BU.unsafeIndex x i == BU.unsafeIndex y i = agree (i + 1)
      | otherwise = i
    suffix
      | BS.length x == BS.length y = back (BS.length x)
      | otherwise = maxBound
    back i
      | i > 0 && BU.unsafeIndex x (i - 1) == BU.unsafeIndex y (i - 1) = back (i - 1)
      | otherwise = i

-- | The spans of the block of a unit, of its inlines and of its marker.
unitSpans :: Unit -> [SrcSpan]
unitSpans u = uSpan u : getConst (traverseSpans (\s -> Const [s]) (Document (spanFile (uSpan u)) (map (Block (uSpan u) Nothing Nothing) bodies)))
  where
    bodies =
      [Paragraph Nothing is | is <- uInlines u : maybe [] pure (uMarker u)]
        <> case uKind u of
          UTable t -> [TableBlock t]
          UFigure fig -> [FigureBlock fig]
          UCode _ code -> [CodeBlock code]
          _ -> []

-- | Whether a unit cites a work anywhere, in a table, a caption or a note too.
cites :: Unit -> Bool
cites u = isJust (uNoteCitationContext u) || any ((> 0) . citationCount) inlines || any noted (unitInlineLists u)
  where
    inlines = unitInlineLists u
    noted = any (\case Note {} -> True; Sidenote {} -> True; Endnote {} -> True; _ -> False)

-- | The inlines of a unit: its text, its marker, and those of its table or its caption.
unitInlineLists :: Unit -> [[Inline]]
unitInlineLists u =
  uInlines u : maybe [] pure (uMarker u) <> case uKind u of
    UTable t -> maybe [] pure (tableCaption t) <> tableHeader t <> concat (tableRows t)
    UFigure fig -> concatMap blockNoteInlineLists (figCaption fig)
    UCode _ code -> maybe [] pure (codeCaption code)
    _ -> []

-- | Equality of units whose documents are known to have equal styles or not.
sameUnit :: (Int -> Bool) -> Unit -> Unit -> Bool
sameUnit stylesSame a b = uIndex a == uIndex b && uDocumentIndex a == uDocumentIndex b && stylesSame (uDocumentIndex a) && a {uStyle = uStyle b} `sameBut` b
  where
    sameBut (Unit a1 a2 a3 a4 a5 _ a7 a8 a9 a10 a11 a12 a13 _ a15 a16 a17 _ a19 a20 a21) (Unit b1 b2 b3 b4 b5 _ b7 b8 b9 b10 b11 b12 b13 _ b15 b16 b17 _ b19 b20 b21) =
      a4 == b4 && a1 == b1 && a2 == b2 && a3 == b3 && a5 == b5 && (a7, a8, a9, a10, a11, a12) == (b7, b8, b9, b10, b11, b12) && (a13, a15, a16, a17) == (b13, b15, b16, b17) && a19 == b19 && a20 == b20 && a21 == b21
