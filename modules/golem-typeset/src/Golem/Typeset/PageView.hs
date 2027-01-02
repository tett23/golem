{- | What the drawing of a page reads (root ADR 0898): the values of the
whole book, which hold no table of its pages or lines, and those of one
page, cut from the layout. The drawing takes nothing else, so that a value
left out of a cut shows on the page.
-}
module Golem.Typeset.PageView
  ( BookView (..),
    fileStyle,
    ReadingsAs (..),
    PageView (..),
    emptyPageView,
    PageNote (..),
    PageSources (..),
    LabelledDrawing,
    pageViews,
    folioText,
  )
where

import Data.Foldable (toList)
import Data.Map.Strict (Map)
import Data.Map.Strict qualified as Map
import Data.Maybe (listToMaybe)
import Data.Set (Set)
import Data.Set qualified as Set
import Data.Text (Text)
import GHC.Generics (Generic)
import Golem.Assemble (SeparatorAppearance)
import Golem.Assemble.Plain (inlineText)
import Golem.Doc.IR
import Golem.Layout.KnuthPlass (BoxContent (..), Item (..), Line (..), MathBox (..))
import Golem.Layout.PageLabel (PageLabel)
import Golem.Layout.Paginate
import Golem.LayoutSpec (MasterGeometry (..), PageGeometry (..), Rect, Shape, spreadPartner)
import Golem.Length (Sp)
import Golem.Numerals.Format (Unwritable)
import Golem.Pdf qualified as P
import Golem.Project.Style.Local (LocalStyles)
import Golem.Project.Style.Types (GradientDef, Style)
import Golem.Syntax
import Golem.Syntax.SameKey (SameKey)
import Golem.Tikz.IR (TikzFigure)
import Golem.Typeset.Box (BoxPaint)
import Golem.Typeset.DrawingLabel (Matrix6, SetLabel)
import Golem.Typeset.Flow.Built
import Golem.Typeset.Flow.Frames (layoutPaths, masterFrameRect)
import Golem.Typeset.Flow.Heads
import Golem.Typeset.Flow.Types
import Golem.Typeset.Fonts

-- | What the drawing of every page of a document shares.
data BookView = BookView
  { bvStyle :: !Style,
    bvStyleFile :: !FileId,
    -- | the styles the files of the book define (docs/adr ADR 0014)
    bvLocalStyles :: !(Map FileId LocalStyles),
    bvGeometry :: !PageGeometry,
    bvFonts :: LoadedFonts,
    -- | the column set of the page geometry; the pages of an index may set another (docs/adr ADR 0025)
    bvColumnSet :: !(ColumnSetAt Sp),
    -- | the bleed box of a page, which the lines of text frames across the gutter are clipped to (root ADR 0492)
    bvClip :: !Rect,
    -- | whether the glyphs keep what hiding a region of a page needs
    bvConcealment :: !Bool,
    -- | whether the PDF is that for the screen: its TikZ colours are converted to RGB (root ADR 0647)
    bvScreen :: !Bool,
    -- | whether the boxes that need no more than their glyphs are drawn in arrays
    bvPlain :: !Bool,
    {- | whether the colour glyphs of emoji are flattened (color-glyphs =
    "flatten" of the PDF for print, root ADR 0644): each in its glyph box,
    and every glyph run with the box of its ink, so that the ground under
    a box is known
    -} bvFlatten :: !Bool,
    bvReadings :: !ReadingsAs
  }
  deriving stock (Generic)
  deriving anyclass (SameKey)

-- | The style of a file of the book ('docStyle').
fileStyle :: BookView -> FileId -> Style
fileStyle book = styleOfFile (bvStyle book) (bvLocalStyles book)

-- | How the glyphs of the readings of ruby are drawn (root ADR 0888).
data ReadingsAs
  = -- | as leaves of the structure tree
    ReadingsSpoken
  | -- | as artifacts, but as leaves where PDFKit drops the base (root ADR 0891)
    ReadingsSilent
  | {- | as leaves, those to keep where PDFKit drops the base under their
    'keptReading': for pages that lose some of them before the others
    become artifacts
    -}
    ReadingsTracked
  deriving stock (Generic)
  deriving anyclass (SameKey)

-- | The size of a drawing with labels and its parts: what is between the labels as forms, and the labels (root ADR 0808).
type LabelledDrawing = ((Rational, Rational), [Either P.FormRef (Matrix6, SetLabel)])

{- | What one page draws. The tables of the layout hold only the keys of the
page: the lines of its slots, its tables, boxes, rules and figures.
-}
data PageView = PageView
  { -- | the columns of the page
    pvColumns :: [PageOutAt Sp],
    -- | the master page (golem-driver ADR 0014)
    pvMaster :: Maybe (Text, MasterGeometry),
    -- | the master frame the body is in (root ADR 0530)
    pvBodyArea :: Maybe Rect,
    -- | the lines of the running head, set (golem-driver ADR 0014)
    pvHeads :: [(MasterLine, Sp)],
    -- | the folio beside the type area, set
    pvFolio :: Maybe (MasterLine, Sp),
    -- | each digit of the hidden folio and its point (golem-driver ADR 0021)
    pvHiddenFolio :: [(Char, (Sp, Sp))],
    -- | the paths @path puts on the page, in the order of the book (root ADR 0525)
    pvPaths :: [(Shape, Maybe GradientDef)],
    pvFrames :: [PlacedFrame],
    -- | the other page of the spread and its frames (root ADR 0492)
    pvPartner :: Maybe (Int, [PlacedFrame]),
    pvSidenotes :: [PlacedSidenote],
    pvNotes :: Map NoteId PageNote,
    pvLines :: Map Int SetLine,
    -- | the block of each line that starts something on the page
    pvLineSpans :: Map Int SrcSpan,
    pvLinePitches :: Map Int Sp,
    -- | the page and column where each line is first drawn (docs/adr ADR 0183)
    pvFirstPlaces :: Map Int (Int, Int),
    pvTocPages :: Map Int TocPage,
    pvTableLines :: Map Int [(Sp, SetLine)],
    pvTableCaptions :: Map Int CodeCaption,
    {- | a and d of each table (golem-driver ADR 0031): the ink of the glyphs
    drawn in its cells, or the em box when none has ink
    -} pvTables :: Map Int TableGeometry,
    pvHeadings :: Map Int HeadingBlock,
    pvHeadingBoxes :: Map Int (BoxPaint, Sp),
    pvCodes :: Map Int CodeInfo,
    pvSeparatorRules :: Map Int SeparatorAppearance,
    pvRules :: Map Int RuledInfo,
    pvBoxes :: Map Int BoxInfo,
    pvFigures :: Map Int PlacedFigure,
    -- | the Form XObject of each file and page of the PDF figures (golem-pdf ADR 0008)
    pvFormRefs :: Map (Text, Int) P.FormRef,
    -- | the image of each file and page of the images of the frames (root ADR 0527)
    pvFrameImageRefs :: Map (Text, Int) P.ImageRef,
    -- | the compiled TikZ figures (root ADR 0642)
    pvTikz :: Map Text TikzFigure,
    pvDrawings :: Map Text LabelledDrawing
  }
  deriving stock (Generic)
  deriving anyclass (SameKey)

-- | The lines of a footnote (golem-driver ADR 0018), and the block its mark is in.
data PageNote = PageNote {ntLines :: [Line], ntSpan :: Maybe SrcSpan}
  deriving stock (Generic)
  deriving anyclass (SameKey)

-- | A page with nothing on it.
emptyPageView :: PageView
emptyPageView =
  PageView
    { pvColumns = [],
      pvMaster = Nothing,
      pvBodyArea = Nothing,
      pvHeads = [],
      pvFolio = Nothing,
      pvHiddenFolio = [],
      pvPaths = [],
      pvFrames = [],
      pvPartner = Nothing,
      pvSidenotes = [],
      pvNotes = Map.empty,
      pvLines = Map.empty,
      pvLineSpans = Map.empty,
      pvLinePitches = Map.empty,
      pvFirstPlaces = Map.empty,
      pvTocPages = Map.empty,
      pvTableLines = Map.empty,
      pvTableCaptions = Map.empty,
      pvTables = Map.empty,
      pvHeadings = Map.empty,
      pvHeadingBoxes = Map.empty,
      pvCodes = Map.empty,
      pvSeparatorRules = Map.empty,
      pvRules = Map.empty,
      pvBoxes = Map.empty,
      pvFigures = Map.empty,
      pvFormRefs = Map.empty,
      pvFrameImageRefs = Map.empty,
      pvTikz = Map.empty,
      pvDrawings = Map.empty
    }

-- | The values the writer makes of the whole layout, which each page takes its own of.
data PageSources = PageSources
  { soHeads :: Map Int [[Inline]],
    soFormRefs :: Map (Text, Int) P.FormRef,
    soFrameImageRefs :: Map (Text, Int) P.ImageRef,
    soDrawings :: Map Text LabelledDrawing,
    -- | the tables with their ink ('pvTables')
    soTables :: Map Int TableGeometry
  }

-- | The pages of a layout, each with what it draws.
pageViews :: PdfInput -> PageGeometry -> LoadedFonts -> PdfLayout -> PageSources -> [PageView]
pageViews inp geom fonts layout sources = zipWith3 view pages (pageMasterNames inp geom layout) (pageBodyFrames inp layout)
  where
    pages = pagesOf (plPages layout)
    labels = layoutLabels inp layout
    hidden = hiddenFolios inp geom layout
    paths = layoutPaths inp layout
    firstPlaces = Map.fromListWith (\_ old -> old) [(lid, (poNumber p, poColumn p)) | p <- plPages layout, (_, SLine lid) <- poSlots p]
    noteBodies = Map.fromList [note | sl <- Map.elems (plLines layout), note <- slNotes sl]
    -- the first line with the mark of each footnote
    noteLines = Map.fromListWith (\_ old -> old) [(nid, lid) | (lid, sl) <- Map.toAscList (plLines layout), (nid, _) <- slNotes sl]
    spanOf lid = snd <$> Map.lookupLE lid (plLineSpans layout)
    look = masterLook (piStyle inp) (pgFontSize geom)
    setLine name = masterLine inp geom fonts (look name)
    view ps named bodyFrame = case ps of
      [] -> emptyPageView
      p : _ -> page
        where
          n = poNumber p
          slots = [s | column <- ps, (_, s) <- poSlots column]
          -- the lines that start something, and every line
          starts = Set.fromList (concat [case s of SLine lid -> [lid]; SHeading lid _ -> [lid]; SCode lid _ _ -> [lid]; _ -> [] | s <- slots])
          lids = Set.union starts (Set.fromList (concat [case s of SHeading lid m -> [lid .. lid + m - 1]; SCode lid k _ -> [lid .. lid + k - 1]; _ -> [] | s <- slots]))
          ofLines :: Map Int a -> Map Int a
          ofLines = (`Map.restrictKeys` lids)
          master = snd <$> named
          frames = Map.findWithDefault [] n (plFrames layout)
          page =
            PageView
              { pvColumns = ps,
                pvMaster = named,
                pvBodyArea = bodyFrame >>= masterFrameRect inp geom n,
                pvHeads = [setLine (master >>= mgHeadStyle) line | line <- Map.findWithDefault [] n (soHeads sources)],
                pvFolio =
                  listToMaybe
                    [ setLine (mgFolioStyle m) [Text (mkSpan (FileId 0) 0 0) text]
                    | drawsFolio (poBlank p) master,
                      m <- toList master,
                      Right text <- [folioText labels m n]
                    ],
                pvHiddenFolio = Map.findWithDefault [] n hidden,
                pvPaths = Map.findWithDefault [] n paths,
                pvFrames = frames,
                pvPartner = (\m -> (m, Map.findWithDefault [] m (plFrames layout))) <$> spreadPartner (pgLayout geom) (length pages) n,
                pvSidenotes = Map.findWithDefault [] n (plSidenotes layout),
                pvNotes = Map.fromList [(nid, PageNote (Map.findWithDefault [] nid noteBodies) (Map.lookup nid noteLines >>= spanOf)) | column <- ps, (nid, _, _) <- poFootnotes column],
                pvLines = ofLines (plLines layout),
                pvLineSpans = Map.fromDistinctAscList [(lid, at) | lid <- Set.toAscList starts, Just at <- [spanOf lid]],
                pvLinePitches = ofLines (plLinePitches layout),
                pvFirstPlaces = ofLines firstPlaces,
                pvTocPages = ofLines (plTocPages layout),
                pvTableLines = ofLines (plTableLines layout),
                pvTableCaptions = ofLines (plTableCaptions layout),
                pvTables = Map.restrictKeys (soTables sources) (Set.fromList [tsTable part | column <- ps, part <- poTables column]),
                pvHeadings = ofLines (plHeadings layout),
                pvHeadingBoxes = ofLines (plHeadingBoxes layout),
                pvCodes = ofLines (plCodes layout),
                pvSeparatorRules = ofLines (plSeparatorRules layout),
                pvRules = Map.restrictKeys (plRules layout) (Set.fromList [prId rule | column <- ps, rule <- poRules column]),
                pvBoxes = Map.restrictKeys (plBoxes layout) (Set.fromList [bsBox part | column <- ps, part <- poBoxes column]),
                pvFigures = Map.restrictKeys (plFigures layout) (Set.fromList (concat [case s of SFigure fid -> [fid]; SWrapped fid -> [fid]; SPageFigure fid -> [fid]; _ -> [] | s <- slots])),
                pvFormRefs = Map.restrictKeys (soFormRefs sources) imageKeys,
                pvFrameImageRefs = Map.restrictKeys (soFrameImageRefs sources) imageKeys,
                pvTikz = Map.restrictKeys (plTikz layout) pictureKeys,
                pvDrawings = Map.restrictKeys (soDrawings sources) pictureKeys
              }
          imageKeys = Set.fromList ([(pfSource pf, pfPage pf) | pf <- Map.elems (pvFigures page)] <> [fiKey image | f <- frames, image <- toList (pfrImage f)])
          pictureKeys = Set.union (Set.map fst imageKeys) (picturesInLines page)

-- | The sources of the pictures drawn in the lines of a page (root ADR 0642).
picturesInLines :: PageView -> Set Text
picturesInLines page = Set.fromList [key | items <- lineLists, Box _ c <- items, Just (MathBoxPicture key _ _ _) <- [bcMath c]]
  where
    lineLists = map (lineItems . slLine) setLines <> map lineItems plainLines <> [items | (MasterItems items _, _) <- pvHeads page]
    setLines =
      Map.elems (pvLines page)
        <> [cell | cells <- Map.elems (pvTableLines page), (_, cell) <- cells]
        <> [line | f <- pvFrames page <> maybe [] snd (pvPartner page), (_, line) <- pfrLines f]
    plainLines =
      concatMap ntLines (Map.elems (pvNotes page))
        <> [line | toc <- Map.elems (pvTocPages page), line <- [tpLeader toc, tpNumber toc]]
        <> map ptLine (concatMap psLines (pvSidenotes page) <> concatMap ccLines (Map.elems (pvTableCaptions page)) <> concatMap ciCaption (Map.elems (pvCodes page)) <> concatMap pfCaption (Map.elems (pvFigures page)))
        <> concatMap (toList . ciContinued) (Map.elems (pvCodes page))

-- | The text of the folio of a page ('folioInlines').
folioText :: Map Int PageLabel -> MasterGeometry -> Int -> Either Unwritable Text
folioText labels m n = foldMap inlineText <$> folioInlines False (mkSpan (FileId 0) 0 0) labels m n
