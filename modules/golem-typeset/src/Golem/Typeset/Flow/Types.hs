-- | The types of the flow of the PDF and of its composition environment, and the environment shared by the parts of the flow (golem-driver ADR 0002, root ADR 0497).
module Golem.Typeset.Flow.Types
  ( SetLine (..),
    CodeInfo (..),
    CodeCaption (..),
    captionFootnotes,
    captionSidenotes,
    PartLine (..),
    partRows,
    partLines,
    PlacedSidenote (..),
    PlacedFrame (..),
    FrameImage (..),
    PlacedFigure (..),
    FigurePart (..),
    PageFigure (..),
    TableGeometry (..),
    PdfLayout (..),
    DestAnchor (..),
    Built (..),
    TocPage (..),
    blockNoteInlineLists,
    Assumed (..),
    emptyAssumed,
    scriptExtraFeatures,
    composeEnv,
    akiSetOf,
    kinsokuSetOf,
    noteAnchors,
    withNoteMark,
    noteMarkBoxed,
    noteMarkCount,
    rubyStyleOf,
    adjustedParams,
    kpParams,
    Unit (..),
    ParagraphPlace (..),
    forUnit,
    UnitBox (..),
    BoxInfo (..),
    Frame (..),
    frame,
    FrameKind (..),
    unitSite,
    markerSite,
    cellSite,
    captionSite,
    codeRowSite,
    codeFileSite,
    figureSite,
    noteSite,
    noteParagraphSite,
    sidenoteSite,
    inFrame,
    headingName,
    Indent (..),
    UnitKind (..),
    paraLook,
    paragraphSpace,
    figureSpace,
    openingIndent,
    codeLook,
    codePadding,
    bodyLook,
    styleLook,
    listMarker,
    Composed (..),
    FlowEnv (..),
    noteCitationEnv,
    labelPageOf,
    lookEnv,
    withMath,
    bookNoteSites,
    withDocStyle,
    unitEnv,
    withFileExceptions,
    madeByGolem,
    TableRefusal (..),
    ComposedUnits (..),
    Numbered (..),
    RuledInfo (..),
    SetCode (..),
    Unplaced (..),
  )
where

import Control.Applicative ((<|>))
import Control.DeepSeq (NFData (..))
import Data.ByteString (ByteString)
import Data.Int (Int64)
import Data.IntMap.Strict (IntMap)
import Data.IntMap.Strict qualified as IntMap
import Data.List (mapAccumL)
import Data.Map.Strict (Map)
import Data.Map.Strict qualified as Map
import Data.Maybe (fromMaybe, isJust, listToMaybe, mapMaybe)
import Data.Ratio ((%))
import Data.Set qualified as Set
import Data.Text (Text)
import Data.Text qualified as T
import GHC.Generics (Generic)
import Golem.Assemble
import Golem.Doc.IR
import Golem.Geometry (Path, forcePath)
import Golem.Layout.Aki (Aki (akiOptimum), AkiPos (..), AkiSet, akiBetween, noAki, resolveAkiSet, withAkiRule)
import Golem.Layout.Code
import Golem.Layout.Hyphenation.Languages (exceptionPatterns)
import Golem.Layout.Japanese
import Golem.Layout.KnuthPlass hiding (Sp)
import Golem.Layout.Look hiding (Kerning (..))
import Golem.Layout.Look qualified as L
import Golem.Layout.PageLabel
import Golem.Layout.Paginate
import Golem.Layout.Paginate.Physical (PhysicalFailure (..))
import Golem.Layout.Ruby (RubyStyle (..))
import Golem.Layout.Ruby qualified as R
import Golem.Layout.Table (SetTable (..), TableError (..))
import Golem.Layout.Wrap (Exclusion (..))
import Golem.LayoutSpec (PageGeometry (..), Rect (..))
import Golem.Length (Sp (..))
import Golem.Math.Layout (bW)
import Golem.Math.Syntax (mathExprToTex)
import Golem.Numerals.ListMarkers
import Golem.Numerals.Numbering (NoteNumbering (..))
import Golem.Pdf qualified as P
import Golem.Project.Position (Position (..))
import Golem.Project.Style.Local (LocalStyles (..))
import Golem.Project.Style.Resolve (TableRules)
import Golem.Project.Style.Types (BoxSide (..), CharStyleDef (..), Composition (..), Dim (..), Grid (..), KinsokuChoice (..), KinsokuSet, LineAdjustment (..), LineBreaks (..), ListStyle (..), OpeningIndent (..), Page (..), ParaAlign (..), ParaStyleDef (..), ParagraphSpacing (..), RubyStyleDef (..), RuleSpec (..), RuleStyle (..), SidenoteStyle (..), Style (..), charStyle, defaultAkiSetName, dimToSp, endnoteStyle, listBullets, noParaDef, paraStyle, parseDim, resolveKinsokuSet, resolvedParagraphSpacing)
import Golem.Svg qualified as S
import Golem.Syntax
import Golem.Tikz.IR (TikzFigure)
import Golem.Typeset.Box (BoxPaint (..))
import Golem.Typeset.Fonts
import Golem.Typeset.Math (decodeMathSlot, inlineMathBoxOf, inlineMathPieces, mathBoxAltText, mathFontOf)

-- | One line of the flow, with what is needed to draw it.
data SetLine = SetLine
  { slLine :: !Line,
    slSize :: !Sp,
    -- | how far the line starts from the line start of the column (golem-driver ADR 0005)
    slIndent :: !Sp,
    -- | the footnotes marked in the line, by their keys (golem-driver ADR 0018)
    slNotes :: ![(NoteId, [Line])],
    -- | the sidenotes marked in the line, in order (golem-driver ADR 0006)
    slSidenotes :: ![(SrcSpan, [PartLine])],
    {- | a line aligned towards the spine (True) or away from it (False),
    shifted when its page is known (docs/adr/0189)
    -} slSpine :: !(Maybe Bool),
    {- | how far the baseline goes across the lines from that of its grid
    line, for a row of a display formula over several lines (root ADR 0640)
    -} slAcross :: !Sp
  }
  deriving stock (Show, Generic)
  deriving anyclass (NFData)

{- | What a code block needs to be drawn (golem-driver ADR 0017): its
geometry, where its background starts from the line start of the column,
and the colour of its background. Its first row and the number of its
rows, its caption, the text of a part that continues, the bands of its
rows and its border (golem-driver ADR 0023).
-}
data CodeInfo = CodeInfo
  { ciGeometry :: !CodeGeometry,
    ciStart :: !Sp,
    ciBackground :: !(Maybe P.Swatch),
    -- | the id of the first row
    ciFirst :: !Int,
    ciRows :: !Int,
    -- | the lines of the caption, their size and pitch, and the grid lines they take
    ciCaption :: ![PartLine],
    ciCaptionSize :: !Sp,
    ciCaptionPitch :: !Sp,
    ciCaptionSpan :: !Int,
    ciCaptionSidenotes :: ![(Int, SrcSpan, [PartLine])],
    -- | the row at the end of a part before the last, with [code] continued
    ciContinued :: !(Maybe Line),
    -- | the bands: the first row from the first row of the block, how many rows and the colour
    ciBands :: ![(Int, Int, P.Swatch)],
    -- | the colour and the width of the border
    ciBorder :: !(Maybe (P.Swatch, Sp)),
    -- | the line style, the sides and the radius of the corners of the border (docs/adr/0271)
    ciBorderStyle :: !RuleStyle,
    ciBorderSides :: ![BoxSide],
    ciRadius :: !Sp,
    -- | where the rows start from the line start of the column, and the size of the code
    ciIndent :: !Sp,
    ciSize :: !Sp
  }
  deriving stock (Show, Generic)
  deriving anyclass (NFData)

-- | The caption of a code block as set (golem-driver ADR 0023): its lines, size, pitch, grid lines and index marks.
data CodeCaption
  = CodeCaption
      { ccLines :: [PartLine],
        ccSize :: Sp,
        ccPitch :: Sp,
        ccSpan :: Int,
        ccMarks :: [SrcSpan]
      }
  | CodeCaptionNotes
      { ccLines :: [PartLine],
        ccSize :: Sp,
        ccPitch :: Sp,
        ccSpan :: Int,
        ccMarks :: [SrcSpan],
        ccFootnotes :: [(NoteId, [Line])]
      }
  | CodeCaptionSidenotes
      { ccLines :: [PartLine],
        ccSize :: Sp,
        ccPitch :: Sp,
        ccSpan :: Int,
        ccMarks :: [SrcSpan],
        ccFootnotes :: [(NoteId, [Line])],
        ccSidenotes :: [(Int, SrcSpan, [PartLine])]
      }
  deriving stock (Generic)
  deriving anyclass (NFData)

captionFootnotes :: CodeCaption -> [(NoteId, [Line])]
captionFootnotes CodeCaption {} = []
captionFootnotes CodeCaptionNotes {ccFootnotes = notes} = notes
captionFootnotes CodeCaptionSidenotes {ccFootnotes = notes} = notes

captionSidenotes :: CodeCaption -> [(Int, SrcSpan, [PartLine])]
captionSidenotes CodeCaptionSidenotes {ccSidenotes = notes} = notes
captionSidenotes _ = []

{- | A line of a caption or of a sidenote (docs/adr/0367): its row from
the first line of the part, the rows of space-between included; how far
it starts from the line start of the part, by the indents of its
paragraph style; and the line.
-}
data PartLine = PartLine
  { ptRow :: !Int,
    ptIndent :: !Sp,
    ptLine :: !Line
  }
  deriving stock (Eq, Show, Generic)
  deriving anyclass (NFData)

-- | The rows the lines of a part take: one after the row of its last line, none without a line.
partRows :: [PartLine] -> Int
partRows ls = case reverse ls of
  l : _ -> ptRow l + 1
  [] -> 0

{- | The lines of the paragraphs of a caption or a sidenote in the
paragraph style of the name, over the inner width of the part, set as the
paragraphs of the body are (docs/adr/0367): every line less the end
indent, the first line of a paragraph less the indent and the first-line
indent, the others less the indent. A style that keeps its lines sets
each line between line breaks as a paragraph of its own, with no
space-between inside; otherwise a line break is a forced break. The
paragraphs are space-between rows apart; an empty one has no line. The
breaking takes the index of the part, the width of each of its lines and
its inlines.
-}
partLines :: Style -> PageGeometry -> Text -> Sp -> (Int -> (Int -> Sp) -> [Inline] -> [Line]) -> [[Inline]] -> [PartLine]
partLines st geom name inner breakPart paras =
  let (_, Indent {inStart = s, inFirst = f, inEnd = e}) = paraLook st geom (Just name)
      d = paraStyle st (Just name)
      keeps = (d >>= psLineBreaks) == Just KeepLines
      between = maybe 0 (max 0) (d >>= psSpaceBetween)
      startOf k = if k == (0 :: Int) then s + f else s
      parts = [if keeps then splitAtLineBreaks p else [p] | p <- paras, not (null p)]
      numbered = snd (mapAccumL (\j ps -> (j + length ps, zip [j ..] ps)) 0 parts)
      linesOf (j, part) = zipWith (\k l -> (startOf k, l)) [0 ..] (breakPart j (\k -> inner - startOf k - e) part)
      place _ [] = []
      place row (ls : rest) = zipWith (\r (i, l) -> PartLine r i l) [row ..] ls <> place (row + length ls + between) rest
   in place 0 (map (concatMap linesOf) numbered)

-- | A sidenote placed in the sidenote column (golem-driver ADR 0006).
data PlacedSidenote = PlacedSidenote
  { psSpan :: !SrcSpan,
    -- | from the top of the column
    psTop :: !Sp,
    psLines :: ![PartLine]
  }
  deriving stock (Show)

{- | A text frame as placed on a page (root ADR 0438): its name, where it
was asked for (the @frame, or the frame of style.toml a master page puts),
whether its lines are vertical, whether a master page puts it, and the
rectangle on the page of each of its lines with the line set there.
-}
data PlacedFrame = PlacedFrame
  { pfrName :: !Text,
    pfrSpan :: !SrcSpan,
    pfrVertical :: !Bool,
    pfrMaster :: !Bool,
    pfrLines :: ![(Rect, SetLine)],
    -- | the image of a frame that holds one instead of text (root ADR 0527)
    pfrImage :: !(Maybe FrameImage)
  }
  deriving stock (Show)

-- | A rectangle of golem-geometry, which has no deepseq (root ADR 0437), is whole once it is evaluated.
instance NFData PlacedFrame where
  rnf (PlacedFrame name at vertical master ls image) = rnf (name, at, vertical, master, image) `seq` foldr (\(rect, line) rest -> rect `seq` rnf line `seq` rest) () ls

{- | The image of a frame as placed on a page (root ADR 0527): its file and
page, what it draws, the rectangle it is drawn in, fitted to the bounds
of the frame, and the outline of the frame on the page, which clips it.
-}
data FrameImage = FrameImage
  { fiKey :: !(Text, Int),
    fiContent :: !P.FigureContent,
    fiRect :: !Rect,
    fiClip :: !Path
  }
  deriving stock (Show)

instance NFData FrameImage where
  rnf (FrameImage key content rect clip) = rect `seq` rnf (key, content) `seq` forcePath clip

-- | A figure as placed: the image, its size and its caption lines (golem-driver ADR 0005).
data PlacedFigure = PlacedFigure
  { -- | the image, or the page of a PDF figure (golem-pdf ADR 0008)
    pfContent :: !P.FigureContent,
    -- | along the lines
    pfAlong :: !Sp,
    -- | across the lines
    pfAcross :: !Sp,
    pfWrap :: !(Maybe Wrap),
    -- | the grid lines the image takes (m)
    pfImageLines :: !Int,
    pfCaption :: ![PartLine],
    -- | the size of the caption (cs; golem-driver ADR 0010)
    pfCaptionSize :: !Sp,
    -- | the line pitch of the caption (cp)
    pfCaptionPitch :: !Sp,
    -- | the grid lines the caption takes (N)
    pfCaptionSpan :: !Int,
    -- | the exclusion area of a wrapped figure
    pfExclusion :: !(Maybe Exclusion),
    pfExclusionLength :: !Sp,
    -- | the path of the image and the @figure block (golem-cli ADR 0006)
    pfSource :: !Text,
    -- | the page of a PDF figure, from 1 (golem-pdf ADR 0008)
    pfPage :: !Int,
    pfSpan :: !SrcSpan,
    -- | the measure the figure is set against: of the column, or of the frame (golem-driver ADR 0034, docs/adr/0190)
    pfFullAlong :: !Sp,
    -- | how a figure turned onto a page of its own is turned
    pfTurn :: !(Maybe P.Turn),
    -- | the unit of the figure: the place of its image and caption in the structure tree (docs/adr ADR 0183)
    pfUnit :: !Int,
    -- | where its caption is, after a side that does not fit went below (root ADR 0509)
    pfCaptionAt :: !FigureCaptionPosition,
    -- | from the first grid line of the figure across the lines to its image and to its caption (root ADR 0509)
    pfImageOffset :: !Sp,
    pfCaptionOffset :: !Sp,
    -- | from the start of the lines to the start of the lines of the caption: past the image and the gap beside it (root ADR 0509)
    pfCaptionStart :: !Sp,
    -- | the grid lines the figure and its caption take (root ADR 0509)
    pfLines :: !Int,
    -- | the gap between the image and its caption (root ADR 0509)
    pfCaptionGap :: !Sp,
    -- | how many parts the image is cut into (1 for a figure not split), and the part this is (root ADR 0509)
    pfSplit :: !Int,
    pfPart :: !(Maybe FigurePart),
    -- | a figure on a page of its own that covers it, or a half of one across a spread (root ADR 0509)
    pfPageFigure :: !(Maybe PageFigure),
    -- | figure alignment along the lines (root ADR 0641)
    pfImageAlign :: !(Maybe FigureCaptionAlign)
  }
  deriving stock (Generic)
  deriving anyclass (NFData)

{- | A figure on a page of its own (root ADR 0509): what it covers, whether
it is across a spread, and which half this is (0 on the even page).
-}
data PageFigure = PageFigure
  { pgfExtent :: !FigureExtent,
    pgfSpread :: !Bool,
    pgfHalf :: !Int
  }
  deriving stock (Eq, Show, Generic)
  deriving anyclass (NFData)

{- | A part of a figure cut into equal parts across the lines (root ADR
0509): its index from 0, how many there are, where it starts across the
lines of the image and how long the image is, and the figure of the first
part, which holds the image.
-}
data FigurePart = FigurePart
  { fprIndex :: !Int,
    fprCount :: !Int,
    fprStart :: !Sp,
    fprFull :: !Sp,
    fprBase :: !Int
  }
  deriving stock (Eq, Show, Generic)
  deriving anyclass (NFData)

{- | A table by its first line (golem-driver ADR 0031): its width, the
height a of its ink above the baseline and the depth d below it, and the
grid lines of its rows. The writer fills a and d from the glyphs it
draws in the cells; the layout leaves them 0. The rules of its table
style, the start and the width of each column from the start of the
line, the gap between the columns, and the last grid line of each body
row from its first line (root ADR 0526); the rules left out inside the
regions of joined cells (root ADR 0636).
-}
data TableGeometry = TableGeometry
  { tgWidth :: !Sp,
    tgAscent :: !Sp,
    tgDescent :: !Sp,
    tgLines :: !Int,
    tgRules :: !TableRules,
    tgColumns :: ![(Sp, Sp)],
    tgColumnGap :: !Sp,
    tgRowEnds :: ![Int],
    -- | for each grid line from the first line of the table, the rules between the columns it leaves out, the rule after column k as k (root ADR 0636)
    tgHiddenDowns :: ![[Int]],
    -- | for each body row, the first and the last column of each region the rule after the row leaves out (root ADR 0636)
    tgHiddenAcross :: ![[(Int, Int)]]
  }
  deriving stock (Eq, Show, Generic)
  deriving anyclass (NFData)

-- | The result of the layout, read by the writer and the tests.
data PdfLayout = PdfLayout
  { plPages :: ![PageOutAt Sp],
    plLinePitches :: !(Map Int Sp),
    plLines :: !(Map Int SetLine),
    plFigures :: !(Map Int PlacedFigure),
    -- | heading blocks by their first line (golem-driver ADR 0003)
    plHeadings :: !(Map Int HeadingBlock),
    -- | sidenotes by page number (golem-driver ADR 0006)
    plSidenotes :: !(Map Int [PlacedSidenote]),
    {- | the cell lines on each grid line of a table, shifted to their
    columns (golem-driver ADR 0008), each with how far from the top of its
    grid line it starts: 0 for a cell at the size of the grid, whose lines
    are on grid lines of their own; the lines of cells of another size are a
    pitch of their size apart from the top of their row (docs/adr/0262)
    -} plTableLines :: !(Map Int [(Sp, SetLine)]),
    -- | the width of each table and its grid lines (golem-driver ADR 0031)
    plTables :: !(Map Int TableGeometry),
    -- | the leader and page number of each table of contents entry, by its last line (golem-driver ADR 0009)
    plTocPages :: !(Map Int TocPage),
    -- | the file of the unit of each first line (golem-driver ADR 0014)
    plLineFiles :: !(Map Int FileId),
    -- | the span of each heading block by its first line
    plHeadingSpans :: !(Map Int SrcSpan),
    -- | the code block of each row of code (golem-driver ADR 0017)
    plCodes :: !(Map Int CodeInfo),
    -- | compiled TikZ figures by their synthetic source key (root ADR 0642)
    plTikz :: !(Map Text TikzFigure),
    -- | the notices of the layout (G07030)
    plNotices :: ![Diagnostic],
    -- | the block of the unit of each first line (golem-cli ADR 0006)
    plLineSpans :: !(Map Int SrcSpan),
    -- | the rules of each ruled block by its first line (golem-driver ADR 0027)
    plRules :: !(Map Int RuledInfo),
    -- | visible rule separators by the id of their occupied line (root ADR 0398)
    plSeparatorRules :: !(Map Int SeparatorAppearance),
    -- | the units of the book by their indices, and the composition: what the structure tree is made of (docs/adr ADR 0183)
    plUnits :: ![(Int, Unit)],
    plFlowEnv :: FlowEnv,
    -- | the caption of each table by its first grid line (docs/adr/0262)
    plTableCaptions :: !(Map Int CodeCaption),
    -- | the boxes of paragraphs by their ids (docs/adr/0271)
    plBoxes :: !(Map Int BoxInfo),
    -- | what the box of each heading paints and its padding, by its first line (root ADR 0720)
    plHeadingBoxes :: !(Map Int (BoxPaint, Sp)),
    {- | where each destination of a link inside the document is drawn
    (docs/adr/0267): the destinations of labels, headings, index marks and
    entries of the bibliography; those of notes are found from their marks
    -} plDestAnchors :: !(Map LinkDest DestAnchor),
    -- | the page number of each entry of the table of contents as set, by its unit (docs/adr/0267)
    plTocNumbers :: !(Map Int Text),
    -- | the text frames by page number (root ADR 0438)
    plFrames :: !(Map Int [PlacedFrame]),
    plFigureDigests :: !(Map Text ByteString)
  }

{- | What a destination of a link inside the document is drawn as first
(docs/adr/0267): a line by its id (with what is drawn for it: the cells
of a row, the caption of a table or a code block above it), or the image
of a figure by its unit.
-}
data DestAnchor = AnchorLine !Int | AnchorFigure !Int
  deriving stock (Eq, Show, Generic)
  deriving anyclass (NFData)

data Built = Built
  { bFlow :: [FlowAt Sp],
    bLines :: Map Int SetLine,
    bFigures :: Map Int PlacedFigure,
    -- | heading blocks by their first line
    bHeadings :: Map Int HeadingBlock,
    -- | errors found while building (G07022, G07023, G07024, G07041, G07042)
    bErrors :: [Diagnostic],
    bTableLines :: Map Int [(Sp, SetLine)],
    bTables :: Map Int TableGeometry,
    -- | the span of each heading block by its first line (golem-driver ADR 0009)
    bHeadingSpans :: Map Int SrcSpan,
    -- | the heading and the end of the title of each table of contents entry, by its last line
    bTocLines :: Map Int (SrcSpan, Sp, Int),
    -- | the file of each unit by the id of its first line (golem-driver ADR 0014)
    bLineFiles :: Map Int FileId,
    -- | the code block of each row of code (golem-driver ADR 0017)
    bCodes :: Map Int CodeInfo,
    -- | notices (G07030)
    bNotices :: [Diagnostic],
    -- | the block of each unit by the id of its first line (golem-cli ADR 0006)
    bLineSpans :: Map Int SrcSpan,
    -- | the rules of each ruled block by its first line (golem-driver ADR 0027)
    bRules :: Map Int RuledInfo,
    bSeparatorLines :: Map Int SeparatorAppearance,
    -- | the span and the name in messages of each heading by its first line (golem-layout ADR 0020)
    bHeadingNames :: Map Int (SrcSpan, Text),
    -- | the units by their indices, and the composition (docs/adr ADR 0183)
    bUnits :: [(Int, Unit)],
    bFlowEnv :: FlowEnv,
    -- | the units composed and the marker widths of the lists, for the next round of S2 to reuse (docs/adr ADR 0251)
    bComposed :: ComposedUnits,
    bWidths :: Map Int Sp,
    bTableCaptions :: Map Int CodeCaption,
    -- | the boxes by their ids (docs/adr/0271)
    bBoxes :: Map Int BoxInfo,
    -- | what the box of each heading paints and its padding, by its first line (root ADR 0720)
    bHeadingBoxes :: Map Int (BoxPaint, Sp),
    -- | where the destinations of links are drawn (docs/adr/0267)
    bDestAnchors :: Map LinkDest DestAnchor,
    {- | G07127: the captions whose indents leave no character, and G07144:
    the paragraphs of fit-characters not fitted (root ADR 0466), also when
    the layout stops (docs/adr/0389)
    -} bCaptionWarnings :: [Diagnostic],
    bLinePitches :: Map Int Sp,
    bBoxPadding :: Map Int Sp,
    bWrappedBefore :: Map Int Sp,
    bFreePages :: Maybe (Either PhysicalFailure [PageOutAt Sp]),
    bUnitFirsts :: Map Int Int,
    bRetainedFlow :: [FlowAt Sp],
    {- | the images the frames may hold, by file and page, each with its
    size at 100% in sp (root ADR 0527); set once the pages are settled
    -} bFrameImages :: Map (Text, Int) (P.FigureContent, (Rational, Rational)),
    bFigureDigests :: Map Text ByteString,
    bTikz :: Map Text TikzFigure,
    -- | the figures that kept their colours under [figures] color of plates (G08161, root ADR 0837)
    bFigureNotices :: [Diagnostic]
  }

-- | The leader and the page number of the last line of an entry.
data TocPage = TocPage
  { -- | from the line start to the start of the leader
    tpLeaderStart :: !Sp,
    -- | the leader characters (possibly none)
    tpLeader :: !Line,
    -- | from the line start to the start of the page number
    tpNumberStart :: !Sp,
    -- | the page number as set
    tpNumber :: !Line
  }
  deriving stock (Show)

-- | Inline lists for collecting note sites, including code captions.
blockNoteInlineLists :: Block -> [[Inline]]
blockNoteInlineLists = blockInlineListsWithCodeCaptions

-- | The page labels assumed in a round of S2: of labels and of index marks (golem-driver ADR 0007, docs/adr/0260).
data Assumed = Assumed
  { asLabels :: !(Map Text PageLabel),
    asMarks :: !(Map SrcSpan PageLabel),
    -- | the cuts of the lines under the frames of wrap around, by unit and line (root ADR 0438)
    asCuts :: !(Map Int (Map Int (Sp, Sp))),
    -- | the master page of each page, when a master page has frames of wrap around (root ADR 0456)
    asMasters :: !(Map Int (Maybe Text)),
    -- | the page of a label or a mark that has none yet: 1, or not known for a sheet laid out alone (root ADR 0830)
    asUnplaced :: !PageLabel
  }
  deriving stock (Eq, Show)

-- | No assumed page numbers: the first round of the page references, and a text without them.
emptyAssumed :: Assumed
emptyAssumed = Assumed Map.empty Map.empty Map.empty Map.empty (plainLabel 1)

{- | The composition environment of a unit set in a font role at a size
(golem-driver ADR 0003), in a book of a language (the language of its
manifest, docs/adr ADR 0276).
-}
composeEnv :: Text -> Style -> PageGeometry -> LoadedFonts -> Assumed -> Look -> ComposeEnv
composeEnv bookLang style geom fonts assumed look =
  let comp = stComposition style
      shaping = shapingForFonts fonts (pgVertical geom)
   in (defaultComposeEnv (lkSize look))
        { ceAdvance = advancesOf fonts (pgVertical geom),
          ceCellRatio = maybe 1 (\d -> toRational (unSp (dimToSp (pgFontSize geom) d)) / toRational (unSp (pgFontSize geom))) (stPage style >>= pageGrid >>= gridCharacterAdvance),
          ceWordAdvance = \lk t -> lfWordAdvance fonts (maybe (Shaping (lkLatinFace lk) False [] False) (shaping lk . fst) (T.uncons t)) t,
          -- a unit as it is drawn (root ADR 0602)
          ceUnitAdvance = unitAdvance fonts,
          ceUnicodeFont = unicodeFontMatcher fonts,
          -- a character of a word alone, in the shaping of the word (docs/adr/0222)
          ceWordCharAdvance = \lk t c -> lfAdvance fonts (maybe (Shaping (lkLatinFace lk) False [] False) (shaping lk . fst) (T.uncons t)) c,
          ceKern = \lk a b -> lfPairKern fonts (shaping lk a) a b,
          ceLook = look,
          ceRestyle = restyle style,
          ceSizeSourceOf = restyleSource style,
          ceVertical = pgVertical geom,
          ceKinsokuStrict = compKinsokuStrict comp,
          -- [composition] nested-kagi (root ADR 0632)
          ceNestedKagi = compNestedKagiShort comp,
          ceHanging = compHanging comp,
          ceProtrusion = compProtrusion comp,
          ceExplicitHyphenPenalty = compExplicitHyphenPenalty comp,
          ceNumberUnitPenalty = compNumberUnitPenalty comp,
          ceRuby = rubyStyleOf style (lkSize look),
          ceRubyAdjacent = fromMaybe RubyAdjacentJukugo (lookup (rdAdjacent (compRuby (stComposition style))) rubyAdjacentNames),
          ceRubyReading = styledReading style,
          ceVerticalNumbers = verticalNumbersNamed (stNumbersVertical style),
          ceRefPageNumbers = case fromMaybe (stNumbersVertical style) (stNumbersRefPage style) of
            "sideways" -> Nothing
            v -> Just (verticalNumbersNamed v),
          cePageOf = \l -> Just (Map.findWithDefault (asUnplaced assumed) l (asLabels assumed)),
          ceSidenoteMarker = case snMarker <$> stSidenotes style of
            Just "symbol" -> MarkerSymbol
            Just "none" -> MarkerNone
            _ -> MarkerNumber,
          ceSidenoteMarkStyle = stSidenotes style >>= snMarkerStyle,
          {- Latin words: the patterns of the language of their span, and
          outside one those of the language of the book, or US English when
          none is bundled for it (golem-layout ADR 0001, docs/adr ADR 0187,
          docs/adr ADR 0276), with the exceptions of the book over the
          bundled ones (docs/adr ADR 0272); the text of a file takes those
          of the file too ('withFileExceptions') -}
          cePatterns = exceptionPatterns bookLang Map.empty (compHyphenationExceptions comp),
          -- the set of body; a paragraph, a caption and a sidenote take their style's (docs/adr ADR 0019)
          ceAkiSet = akiSetOf style Nothing,
          ceKinsokuSet = kinsokuSetOf style Nothing,
          -- the text of note marks (golem-driver ADR 0025) and their character style (docs/adr/0177)
          ceNoteMarkFormat = stNotesMarkFormat style,
          -- the kanji of the numbers set flat in vertical text (docs/adr/0381)
          ceNoteMarkFlat = stNotesMarkFlat style,
          {- a range of superscript or subscript is in the glyphs of the font when
          sups (subs) changes the glyph of every character of it (docs/adr/0269) -}
          ceScriptGlyphs = \pos cs ->
            let feature = if pos == PositionSubscript then "subs" else "sups"
                glyphs s c = map shGlyph (lfShape fonts s (T.singleton c))
                go cache = \case
                  [] -> True
                  (lk, c) : rest ->
                    let s = shaping lk c
                        base = shExtra s
                        (extra, cache') = case Map.lookup base cache of
                          Just cached -> (cached, cache)
                          Nothing ->
                            let computed = scriptExtraFeatures feature base
                             in (computed, Map.insert base computed cache)
                     in glyphs s c /= glyphs s {shExtra = extra} c && go cache' rest
             in go Map.empty cs,
          ceNoteMarkLook = noteMarkLook style,
          ceNoteMarkSource = noteMarkSource style,
          -- the marks of the endnotes, of [endnotes] (root ADR 0412)
          ceEndnoteMarkFormat = stNotesMarkFormat (endnoteStyle style),
          ceEndnoteMarkFlat = stNotesMarkFlat (endnoteStyle style),
          ceEndnoteMarkLook = noteMarkLook (endnoteStyle style),
          ceEndnoteMarkSource = noteMarkSource (endnoteStyle style)
        }

{- | Append a script feature (@subs@ or @sups@) preserving 'normalTexts'
last-feature-wins semantics (root ADR 0759 I7).
-}
scriptExtraFeatures :: Text -> [Text] -> [Text]
scriptExtraFeatures feature extra = normalTexts (extra <> [feature])

{- | The look of the mark of a note in the text from the look of its place
(docs/adr/0177): [notes] mark-style applied as any character style; the
retired mark-size, when written, is its size, at most that of the place
(golem-driver ADR 0025). Measuring and drawing the mark both take it.
-}
noteMarkLook :: Style -> Look -> Look
noteMarkLook style lk =
  let styled = restyle style lk (CharStyle noSpan (stNotesMarkStyle style) [])
   in maybe styled (\d -> styled {lkSize = noteMarkSize d (lkSize lk)}) (stNotesMarkSize style)
  where
    noSpan = mkSpan (FileId 0) 0 0

-- | The size source of the mark of a note in the text (golem-cli ADR 0008): mark-size, or what decides the size of mark-style (docs/adr/0177).
noteMarkSource :: Style -> SizeSource -> SizeSource
noteMarkSource style src = case stNotesMarkSize style of
  Just _ -> SourceNoteMark
  Nothing -> restyleSource style src (CharStyle (mkSpan (FileId 0) 0 0) (stNotesMarkStyle style) [])

{- | The aki set of a paragraph style (docs/adr ADR 0019): its aki-set,
inherited through based-on; Nothing is body.
-}
akiSetOf :: Style -> Maybe Text -> AkiSet
akiSetOf style st = resolveAkiSet (stAkiSets style) (fromMaybe defaultAkiSetName (paraStyle style st >>= psAkiSet))

{- | The named kinsoku set of a paragraph style (root ADR 0675): its
kinsoku-set, inherited through based-on, or else the book's; Nothing is
body.
-}
kinsokuSetOf :: Style -> Maybe Text -> KinsokuSet
kinsokuSetOf style st = resolveKinsokuSet style (maybe InheritKinsoku psKinsokuSet (paraStyle style st))

{- | The notes among the anchors of composed inlines (golem-driver ADR
0018): the item index of the mark, the key, the number and the body. The
key is the span of the note and its place among the notes of that span.
-}
noteAnchors :: [Golem.Layout.Japanese.Anchor] -> [(Int, NoteId, Int, [[Inline]])]
noteAnchors anchors = snd (mapAccumL key Map.empty [(i, n, sp, b) | AnchorNote i n sp b <- anchors])
  where
    key seen (i, n, sp, b) =
      let k = Map.findWithDefault 0 sp seen
       in (Map.insert sp (k + 1) seen, (i, NoteId sp k, n, b))

{- | The body of a footnote after the mark of its number (golem-driver ADR
0018), as a sidenote has its mark (ADR 0006); the mark in the format of
[notes] mark-format (golem-driver ADR 0025). A quarter em [aki] keeps the
body apart from the mark: it neither stretches nor breaks (golem-layout
ADR 0018).
-}
withNoteMark :: Style -> Bool -> SrcSpan -> Int -> [Inline] -> [Inline]
withNoteMark style vertical sp n body = styled mark <> (Aki sp (AkiZw (1 / 4)) : body)
  where
    parts = markPartsShaped vertical (stNotesMarkFlat style) pre notation (toInteger n) suf
    {- numbered per page, the mark is one text, which 'markLabelBox' makes one
    box of the reserved width (docs/adr/0383); a mark whose number is set
    flat too, which the box sets flat (docs/adr/0381) -}
    mark
      | noteMarkBoxed style vertical n = [Text sp (markPartsText parts)]
      | otherwise = markInlines sp parts
    MarkFormat pre notation suf = stNotesMarkFormat style
    -- in the character style of [notes] body-mark-style (docs/adr/0177)
    styled xs = maybe xs (\name -> [CharStyle sp name xs]) (stNotesBodyMarkStyle style)

{- | Whether the mark at the start of the body of a note n is one box that
'markLabelBox' makes: numbered per page (docs/adr/0383), or with its
number in kanji set flat in vertical text (docs/adr/0381).
-}
noteMarkBoxed :: Style -> Bool -> Int -> Bool
noteMarkBoxed style vertical n =
  stNotesNumbering style == NumberPerPage
    || any (\case MarkFlat _ -> True; _ -> False) (markPartsShaped vertical (stNotesMarkFlat style) pre notation (toInteger n) suf)
  where
    MarkFormat pre notation suf = stNotesMarkFormat style

-- | How many inlines the mark of a note is in 'withNoteMark': the label of the Note (docs/adr ADR 0183).
noteMarkCount :: Style -> Bool -> SrcSpan -> Int -> Int
noteMarkCount style vertical sp n = length (withNoteMark style vertical sp n []) - 1

{- | The look of the reading of a ruby set in a look, in the character style
of [composition.ruby] reading-style (docs/adr/0369); Nothing without one,
for 'readingLook'. The style is applied over the look of the reading: the
font and the colour the style does not write are those around, and the
size it does not write is half the base. A size it writes, in zw too, is
measured against the base (its nominal size in a range of superscript or
subscript), not against the half.
-}
styledReading :: Style -> Look -> Maybe Look
styledReading style outer = do
  name <- rdReadingStyle (compRuby (stComposition style))
  def <- charStyle style name
  let reading = readingLook outer {lkRubyReading = Nothing}
      full = if lkPosition outer == PositionNormal then lkSize outer else lkNominalSize outer
      under = if isJust (csSize def) then reading {lkSize = full, lkNominalSize = full} else reading
  -- the tracking inside the reading is that the style writes, 0 when it writes none (root ADR 0507)
  pure (restyle style under (CharStyle (mkSpan (FileId 0) 0 0) name [])) {lkRubyReading = Nothing, lkTracking = fromMaybe 0 (csTracking def)}

{- | The placement of ruby from [composition.ruby] (golem-layout ADR
0009); @zw@ is the size of the paragraph.
-}
rubyStyleOf :: Style -> Sp -> RubyStyle
rubyStyleOf style fs =
  let rd = compRuby (stComposition style)
      align = \case
        "1:2:1" -> R.Align121
        "0:1:0" -> R.Align010
        "start" -> R.AlignStart
        _ -> R.AlignCenter
   in RubyStyle (align (rdMonoAlign rd)) (align (rdGroupAlign rd)) (align (rdBaseSpacing rd)) (dimToSp fs (rdOverhang rd)) (rdOverhangOnto rd == "kana") (rdBaseTracking rd)

{- | The parameters of the breaking of a paragraph of a paragraph style
(docs/adr/0274): its line-adjustment, pulling in first unless it is
balanced, and its stretch-limit in permille, from the same paragraph style
as the aki set ('akiSetOf'); and the order its lines shrink and stretch
in, its shrink-order and stretch-order, those of body for a style there
is not (docs/adr/0278).
-}
adjustedParams :: Style -> Maybe Text -> Params -> Params
adjustedParams style st ps =
  let d = paraStyle style st
      orderOf key = maybe [] (map (mapMaybe kindNamed)) ((d <|> paraStyle style Nothing) >>= key)
   in ps
        { pPullInFirst = (d >>= psLineAdjustment) /= Just Balanced,
          pStretchLimit = (\m -> toInteger m % 1000) <$> (d >>= psStretchLimit),
          pAdjustOrder = AdjustStaged (orderOf psShrinkOrder) (orderOf psStretchOrder)
        }

-- | The kind of glue of a name of shrink-order and stretch-order (docs/adr/0278).
kindNamed :: Text -> Maybe GlueKind
kindNamed n = lookup n [(name, k) | k <- adjustableGlueKinds, Just name <- [glueKindName k]]

kpParams :: Style -> PageGeometry -> Params
kpParams style geom =
  let comp = stComposition style
   in defaultParams
        { pPretolerance = compPretolerance comp,
          pTolerance = compTolerance comp,
          pEmergencyStretch = dimToSp (pgFontSize geom) (compEmergencyStretch comp),
          pExpansion = compExpansion comp,
          pProtrusion = compProtrusion comp || compHanging comp
        }

-- | A paragraph unit to break: the inlines, and the lists around it.
data Unit = Unit
  { uKind :: UnitKind,
    uLabel :: Maybe Text,
    uInlines :: [Inline],
    -- | the block the unit comes from, for diagnostics
    uSpan :: SrcSpan,
    -- | the role and the size the unit is set in (docs/adr ADR 0005)
    uLook :: Look,
    -- | the style of its document (docs/adr ADR 0014)
    uStyle :: Style,
    -- | the numbers of the lists around the unit, outermost first; lists are numbered from 0 in document order (golem-driver ADR 0013)
    uLists :: [Int],
    -- | the marker of the first paragraph of a list item
    uMarker :: Maybe [Inline],
    -- | the paragraph style of a paragraph, whose aki set it is set with; Nothing is body (docs/adr ADR 0019)
    uParaStyle :: Maybe Text,
    -- | the rules before and after a paragraph or a heading (golem-driver ADR 0027)
    uRules :: (Maybe RuleSpec, Maybe RuleSpec),
    -- | the place of a verse line in its stanza, a paragraph of line-breaks = "keep" without rules (docs/adr/0180)
    uStanza :: Maybe Int,
    -- | the definition that decided the size of 'uLook' (golem-cli ADR 0008)
    uSource :: SizeSource,
    -- | the frames of the structure tree around the unit, outermost first (docs/adr ADR 0183)
    uFrames :: [Frame],
    -- | the place of the unit among the units of the book, from 0 (docs/adr ADR 0183)
    uIndex :: Int,
    -- | the /Lang of the element of the unit, of a block with a language (docs/adr ADR 0187)
    uLang :: Maybe Text,
    -- | the box of a paragraph at the top of the document of a style with one (docs/adr/0271)
    uBox :: Maybe UnitBox,
    -- | Explicit S1 note context of a chapter-note paragraph, when prepared.
    uNoteCitationContext :: Maybe NoteCitationContext,
    -- | The immutable occurrence of the source document in the book.
    uDocumentIndex :: Int,
    -- | the set of columns the unit is set in, Nothing for that of the page (root ADR 0717)
    uColumnSet :: Maybe ColumnSet,
    -- | Typed display math box payloads referenced by slot keys in 'uInlines' (root ADR 0761).
    uMathBoxes :: !(IntMap MathBox),
    -- | the paragraph with displayed formulas the unit is a part of (root ADR 0783)
    uPart :: !(Maybe ParagraphPlace)
  }
  -- the units of two rounds of S2 are compared (docs/adr ADR 0251)
  deriving stock (Eq)

{- | Without 'uStyle', which is evaluated no further than to a style: it is
the style of the document, the same value in every unit, and to walk it
again for each unit would take longer than the rest of the unit. The
composition evaluates it once for each document ('Golem.Typeset.Flow.Build',
root ADR 0801).
-}
instance NFData Unit where
  rnf (Unit kind label inlines sp look style lists marker paraStyleName rules stanza source frames index lang box context document columns boxes part) =
    style `seq` rnf (kind, label, inlines, sp, look) `seq` rnf (lists, marker, paraStyleName, rules, stanza) `seq` rnf (source, frames, index, lang, box) `seq` rnf (context, document, columns, boxes, part)

{- | The place of a unit in a paragraph with displayed formulas (root ADR
0783): the paragraph style of the paragraph, which for a formula is not that
of the unit, and whether the unit is the first and the last of it.
-}
data ParagraphPlace = ParagraphPlace
  { ppStyle :: !(Maybe Text),
    ppFirst :: !Bool,
    ppLast :: !Bool
  }
  deriving stock (Eq, Show, Generic)
  deriving anyclass (NFData)

{- | The box of a paragraph (docs/adr/0271), resolved in sp: two
paragraphs one after the other go into one box when theirs are equal.
-}
data UnitBox = UnitBox
  { ubBackground :: !(Maybe Text),
    ubPadding :: !Sp,
    ubBorder :: !(Maybe Text),
    ubBorderWidth :: !Sp,
    -- | its lengths found from the width
    ubBorderStyle :: !RuleStyle,
    -- | in the order of 'BoxSide'
    ubSides :: ![BoxSide],
    ubRadius :: !Sp,
    -- | the indent and the end indent of the paragraph: from where to where along the line the box is
    ubStart :: !Sp,
    ubEnd :: !Sp
  }
  deriving stock (Eq, Show, Generic)
  deriving anyclass (NFData)

{- | A box of the flow by its id (docs/adr/0271): what it paints, from
where to where along the line of the column it is, the ids of its first
and its last line, and the paragraph style of its first paragraph.
-}
data BoxInfo = BoxInfo
  { bxPaint :: !BoxPaint,
    bxStart :: !Sp,
    bxEnd :: !Sp,
    bxFirst :: !Int,
    bxLast :: !Int,
    bxStyle :: !Text
  }
  deriving stock (Eq, Show, Generic)
  deriving anyclass (NFData)

{- | A frame of the structure tree of the PDF around units (docs/adr ADR
0183): a list, an item, the table of contents and so on. Its number tells
it from the frames of the same kind next to it, and its language the
/Lang of its element, of a block with a language (docs/adr ADR 0187).
-}
data Frame = Frame !Int !FrameKind !(Maybe Text)
  deriving stock (Eq, Show, Generic)
  deriving anyclass (NFData)

-- | A frame of no language of its own: its element takes that of the element around it (docs/adr ADR 0187).
frame :: Int -> FrameKind -> Frame
frame n k = Frame n k Nothing

data FrameKind
  = -- | a list, numbered or not
    FList !Bool
  | FItem
  | FDefList
  | -- | a group of a definition list: its terms and its definitions
    FDefItem
  | FDefBody
  | FToc
  | -- | entries of a table of contents set by hand, next to each other (root ADR 0850): blocks of the source, so not 'FToc'
    FTocByHand
  | -- | one of them
    FTocItem
  | FIndex
  | FBibliography
  | FChannel
  | -- | the lines of a paragraph of a style that keeps its lines
    FPara
  | -- | the paragraphs of a quote (root ADR 0696)
    FQuote
  | {- | a note at the end of a chapter, by its channel (a note or an
    endnote, root ADR 0412), its span, how many inlines its mark is and its
    number: in the tree after its mark
    -}
    FEndNote !NoteChannel !SrcSpan !Int !Int
  | {- | a paragraph after the first of a note at the end of a chapter, by
    the span of the note (docs/adr/0263): in the tree after the first
    -}
    FEndNoteMore !SrcSpan
  deriving stock (Eq, Show, Generic)
  deriving anyclass (NFData)

-- | The place of the text of a unit (docs/adr ADR 0183).
unitSite :: Int -> [Int]
unitSite i = [i, 0]

-- | The place of the marker of the first paragraph of a list item.
markerSite :: Int -> [Int]
markerSite i = [i, 1]

-- | The place of a cell of a table: its row (the header row is 0) and its column.
cellSite :: Int -> Int -> Int -> [Int]
cellSite i r c = [i, 2, r, c]

-- | The place of the caption of a figure or a code block.
captionSite :: Int -> [Int]
captionSite i = [i, 3]

-- | The place of a line of code, its rows when it wraps.
codeRowSite :: Int -> Int -> [Int]
codeRowSite i j = [i, 4, j]

-- | The place of the file name of a code block.
codeFileSite :: Int -> [Int]
codeFileSite i = [i, 6]

-- | The place of the image of a figure.
figureSite :: Int -> [Int]
figureSite i = [i, 7]

-- | The place of the body of a footnote, by its key: the same wherever its mark is.
noteSite :: NoteId -> [Int]
noteSite (NoteId sp k) = [-8, fileNumber (spanFile sp), spanStart sp, spanEnd sp, spanNth sp, k]

-- | The place of a paragraph after the first of the body of a footnote (docs/adr/0263).
noteParagraphSite :: NoteId -> Int -> [Int]
noteParagraphSite k j = noteSite k <> [-1, j]

-- | The place of the body of a sidenote, by its span and its number.
sidenoteSite :: SrcSpan -> Int -> [Int]
sidenoteSite sp n = [-9, fileNumber (spanFile sp), spanStart sp, spanEnd sp, spanNth sp, n]

fileNumber :: FileId -> Int
fileNumber (FileId f) = f

-- | The units in a frame: the frame outside the frames they have.
inFrame :: Frame -> [Unit] -> [Unit]
inFrame f = map (\u -> u {uFrames = f : uFrames u})

{- | How the messages of G07024 and G07100 name a heading, or the title of
the notes (golem-driver ADR 0003, 0026; golem-layout ADR 0020).
-}
headingName :: UnitKind -> Maybe Text
headingName = \case
  UHeading l short _ -> Just (T.pack (show l) <> " の見出し: " <> short)
  UNotesTitle title -> Just ("注の一覧の見出し: " <> title)
  _ -> Nothing

{- | The indent of the lines of a paragraph in sp (docs/adr ADR 0006). inFirst may be negative; inStart + inFirst >= 0.
The end indent and the alignment of the lines (docs/adr/0189). Whether
inFirst holds the space before the opening bracket that starts the
paragraph, in place of that of the aki set (root ADR 0788).
-}
data Indent = Indent {inStart :: !Sp, inFirst :: !Sp, inEnd :: !Sp, inAlign :: !ParaAlign, inHoldsOpening :: !Bool}
  deriving stock (Eq, Show, Generic)
  deriving anyclass (NFData)

data UnitKind
  = UPara !Indent
  | USeparator !SeparatorAppearance
  | UHeading Int Text Bool
  | -- | the title of the notes at the end of a chapter, set as a heading of level 2 (golem-driver ADR 0026)
    UNotesTitle Text
  | -- | a term of a definition list; indented in a list item (golem-driver ADR 0013)
    UTerm !Indent
  | UFigure Figure
  | UHide !(Maybe AkiAmount) !AkiAmount
  | UTable Table
  | -- | grid lines between paragraphs of a style (docs/adr ADR 0005)
    UGap Sp
  | -- | an entry of the table of contents: its level and its heading (golem-driver ADR 0009)
    UTocEntry Int SrcSpan Indent Sp
  | -- | a forced break (docs/adr ADR 0017)
    UBreak !BreakKind
  | -- | the start of a section: the place of its file among the chapter files, and its start (docs/adr/0260)
    USection !Int !(Maybe Integer)
  | -- | a code block: how far it starts from the line start (in a list) and its code (golem-driver ADR 0017, 0023)
    UCode !Sp Code
  | -- | an entry of the index in its own columns, of their measure (docs/adr ADR 0025)
    UIndexEntry !Sp
  | -- | the start (with the set) and the end of the columns of the index
    UColumns !(Maybe ColumnSet)
  | {- | what follows in another set of columns (root ADR 0717): whether it
    goes on in the page of a set of one column, and the set
    -}
    USetColumns !Bool !ColumnSet
  | -- | a manual control of page breaks (docs/adr ADR 0030)
    UPageControl !PageControl
  | -- | blank lines before what follows (docs/adr ADR 0046)
    UBlank !Int64
  | -- | the paragraph before kept with so many lines of what follows: a heading of the index (docs/adr/0265)
    UKeepNext !Int
  | {- | a need-lines in a separator hold that no column fits with the lines
    of the hold before it, in a column of so many lines: it places
    nothing and is reported, G07160 (root ADR 0398 I7, root ADR 0547)
    -}
    UHeldNeedLines !Int !Int !Int
  | -- | the grid lines of each column of the master frame of the pages after it (root ADR 0530)
    UMaster !Int
  deriving stock (Eq, Generic)
  deriving anyclass (NFData)

{- | The look and the indent of a paragraph style (docs/adr ADR 0005, 0006):
its role, its size, and its kerning, tracking, proportional metrics and
baseline shift (docs/adr/0020).
-}
paraLook :: Style -> PageGeometry -> Maybe Text -> (Look, Indent)
paraLook style geom st =
  let d = paraStyle style st
      (role, size) = faceFor style geom (d >>= psFont) (d >>= psSize)
      sp' f = dimToSp size (fromMaybe (Zw 0) (d >>= f))
   in (withFeatures d (plainLook role size), Indent (sp' psIndent) (sp' psFirstLineIndent) (sp' psEndIndent) (fromMaybe ParaLeftJustified (d >>= psAlign)) False)

paragraphSpace :: Style -> Maybe Text -> (ParaStyleDef -> Maybe Int) -> (ParaStyleDef -> Maybe Dim) -> Sp
paragraphSpace style name countOf dimOf = fromMaybe 0 $ do
  d <- paraStyle style name
  amount <- (SpacingDim <$> dimOf d) <|> (SpacingLines <$> countOf d)
  resolvedParagraphSpacing style d amount

figureSpace :: Style -> Maybe Text -> (Style -> Maybe Int) -> (Style -> Maybe Dim) -> Sp
figureSpace style written countOf dimOf = fromMaybe 0 $ do
  let parsed = written >>= parseSpacingText
      amount = parsed <|> (SpacingDim <$> dimOf style) <|> (SpacingLines <$> countOf style)
  amt <- amount
  resolvedParagraphSpacing style (fromMaybe noParaDef (paraStyle style (Just "body"))) amt
  where
    parseSpacingText t = case reads (T.unpack t) :: [(Int, String)] of
      [(k, "")] | k >= 0 -> Just (SpacingLines k)
      _ -> SpacingDim <$> parseDim t

{- | The indent of a paragraph that starts with an opening bracket
(docs/adr/0374, root ADR 0788). With f the first-line indent, h half the
size of the paragraph and a the optimum of the space of its aki set between
the start of the paragraph and the bracket: "half" is max (min f 0) (f - h),
f itself when f is already negative (a hanging indent), and "tight" with f
over 0 is max a (f - h) in place of that space, which would shrink with the
line; otherwise the indent is as it is. The bracket is
the first character of the inlines, inside styles, links, language spans
and the bases of ruby, past the elements without a character; its class
is found in the language of the paragraph.
-}
openingIndent :: Maybe OpeningIndent -> AkiSet -> Look -> Maybe Text -> Indent -> [Inline] -> Indent
openingIndent oi set face blang ind is = case oi of
  Just OpeningHalf | opens -> ind {inFirst = max (min f 0) (f - h)}
  Just OpeningTight | opens, f > 0 -> ind {inFirst = max a (f - h), inHoldsOpening = True}
  _ -> ind
  where
    f = inFirst ind
    size = lkSize face
    h = Sp (unSp size `div` 2)
    a = dimToSp size (Zw (akiOptimum (akiBetween set AkiParagraphStart (AkiChar Opening))))
    opens = case firstCharOf Nothing is of
      Just (spanLang, c) -> lookClass face {lkLang = spanLang <|> lkLang face <|> blang} c == Opening
      Nothing -> False

-- | The first character of inlines, with the language of the span it is in.
firstCharOf :: Maybe Text -> [InlineF r] -> Maybe (Maybe Text, Char)
firstCharOf lang = \case
  [] -> Nothing
  x : xs ->
    let inner l ys = firstCharOf l ys <|> firstCharOf lang xs
     in case x of
          Text _ t -> maybe (firstCharOf lang xs) (\(c, _) -> Just (lang, c)) (T.uncons t)
          -- a quotation mark [q] placed is a bracket of its side, whatever its character (root ADR 0631)
          QuoteMark _ side _ -> Just (lang, if side == QuoteOpening then '「' else '」')
          Kenten _ _ ys -> inner lang ys
          Color _ _ ys -> inner lang ys
          CharStyle _ _ ys -> inner lang ys
          OpenTypeFeatures _ _ _ ys -> inner lang ys
          FontAxes _ _ _ ys -> inner lang ys
          FontFallback _ _ ys -> inner lang ys
          Outlined _ ys -> inner lang ys
          VariationGlyph _ c _ _ -> Just (lang, c)
          DirectCid _ _ _ _ t -> maybe (firstCharOf lang xs) (\(c, _) -> Just (lang, c)) (T.uncons t)
          Link _ _ ys -> inner lang ys
          Lang _ l ys -> inner (Just l) ys
          Resolved _ _ _ ys -> inner lang ys
          Distribute _ _ ys -> inner lang ys
          Boxed _ _ ys -> inner lang ys
          Ruby _ _ a -> firstCharOf lang (raBase a) <|> firstCharOf lang xs
          IndexMark {} -> firstCharOf lang xs
          ProofComment {} -> firstCharOf lang xs
          ChannelItem {} -> firstCharOf lang xs
          _ -> Nothing

{- | The look of code blocks (golem-driver ADR 0017): the role and size of
the paragraph style code, no kerning.
-}
codeLook :: Style -> PageGeometry -> Look
codeLook style geom =
  let d = paraStyle style (Just "code")
      (role, size) = faceFor style geom (d >>= psFont) (d >>= psSize)
   in (plainLook role size) {lkKerning = L.KernNone}

-- | The padding of code blocks; zw is the size of the code (golem-driver ADR 0017).
codePadding :: Style -> Sp -> Sp
codePadding style size = dimToSp size (fromMaybe (Zw (1 % 2)) (paraStyle style (Just "code") >>= psPadding))

-- | The look of the body role at a size, with the keys of the paragraph style body (docs/adr/0020).
bodyLook :: Style -> Sp -> Look
bodyLook style = styleLook style Nothing (bodyRole style)

-- | A role at a size with the keys of a paragraph style (docs/adr/0020).
styleLook :: Style -> Maybe Text -> Text -> Sp -> Look
styleLook style st role size = withFeatures (paraStyle style st) (plainLook role size)

{- | The marker of an item of a list at a depth (golem-driver ADR 0013): the
bullet of the depth, or the number in the format of the depth. @{n}@ is a
'Number'; in vertical writing an Arabic number of up to two digits is
tate-chu-yoko and other Latin is rotated as Latin text is.
-}
listMarker :: Style -> Bool -> Int -> Maybe Integer -> [Inline]
listMarker style vertical depth = \case
  Nothing -> [Text sp0 (atDepth (listBullets (stLists style)) depth)]
  Just n ->
    let NumberFormat pre st suf = atDepth (fromMaybe (pure (defaultNumberFormat vertical)) (lsNumbers (stLists style))) depth
     in case st of
          NsBook -> [Text sp0 pre | not (T.null pre)] <> [Number sp0 (fromInteger n) Nothing] <> [Text sp0 suf | not (T.null suf)]
          -- set as the marks of notes are (docs/adr/0177)
          NsNotation notation -> markInlines sp0 (markParts vertical pre notation n suf)
  where
    sp0 = mkSpan (FileId 0) 0 0

-- | A unit composed and broken into lines.
data Composed = Composed
  { cLines :: [Line],
    cNotes :: [(NoteId, [Line])],
    -- | sidenote bodies: the item index of the marker, the span and the lines
    cSidenotes :: [(Int, SrcSpan, [PartLine])],
    -- | index marks: the item index they belong to (a note's marks go with the note) and the mark
    cMarks :: [(Int, SrcSpan)],
    cAnchors :: [Golem.Layout.Japanese.Anchor],
    cItems :: [Item],
    -- | the items of a list marker before the text: the item indices of the anchors are shifted by it (golem-driver ADR 0013)
    cShift :: Int,
    -- | Original shaped-item break positions, including discarded glue and penalties.
    cBreakPositions :: [Int],
    -- | The source prefix already committed by causal free wrapping.
    cItemStart :: Int,
    cReflowed :: Bool,
    cActualIndents :: Maybe [Sp],
    -- | the lines occupied by a drop cap and their extra inset (root ADR 0465)
    cDropInset :: Maybe (Int, Sp),
    cDropPrefix :: Int,
    -- | extra start inset retaining the initial beside a varying exclusion
    cDropCorrections :: [Sp]
  }
  deriving stock (Generic)
  deriving anyclass (NFData)

{- | The environment in which the units of the body are set (docs/adr/0173):
the input, the page geometry, the fonts, the pages assumed for the marks,
and what follows from them for every unit.
-}
data FlowEnv = FlowEnv
  { feInput :: PdfInput,
    feGeom :: PageGeometry,
    feFonts :: LoadedFonts,
    feAssumed :: Assumed,
    feParams :: Params,
    -- | the measure of a column
    feMeasure :: Sp,
    -- | notes at the end of the chapter, not at the foot of the page (golem-driver ADR 0026)
    feNotesAtEnd :: Bool,
    -- | the composition of the body size of style.toml
    feBodyEnv :: ComposeEnv,
    -- | the reserve for the page number of a table of contents entry: W and two em (golem-driver ADR 0009)
    feTocReserve :: Sp,
    -- | where the characters of a text are in the sources (docs/adr ADR 0195)
    feSourceAt :: SrcSpan -> Text -> Int -> Int,
    -- | with notes numbered per page, how many notes and sidenotes the book has (docs/adr/0383)
    feMarkReserve :: Maybe (Int, Int),
    feDocumentIndex :: Int
  }

-- | Attach one prepared S1 note's immutable structural occurrence lookup.
noteCitationEnv :: FlowEnv -> NoteCitationContext -> ComposeEnv -> ComposeEnv
noteCitationEnv fe context env
  | Map.null (bookNoteCitationPieces book) = env
  | otherwise = env {ceCiteOrdinal = nccOccurrence context, ceCitePiecesAt = Just (\ordinal -> resolvedNoteCitationPieces book scoped {nccOccurrence = ordinal})}
  where
    book = piBook (feInput fe)
    scoped = case context of
      NoteCitationContext sp channel number occurrence -> NoteCitationContextInDocument sp channel number occurrence (feDocumentIndex fe)
      NoteCitationContextInDocument {} -> context

-- | The composition of a look; citations show their numbers (golem-driver ADR 0007).
lookEnv :: FlowEnv -> Look -> ComposeEnv
lookEnv fe lk =
  let base = (composeEnv (bookLanguage (feInput fe)) (piStyle (feInput fe)) (feGeom fe) (feFonts fe) (feAssumed fe) lk) {ceCiteNumber = citeNumber (piBook (feInput fe)), ceCitePieces = resolvedCitationPieces (piBook (feInput fe)), ceCiteLink = citeLink (piBook (feInput fe)), ceSourceAt = feSourceAt fe, ceMarkReserve = feMarkReserve fe, cePageOf = Just . labelPageOf (piBook (feInput fe)) (feAssumed fe), ceNoteRefOf = \l -> feMarkReserve fe >> pageNumberedNote (piBook (feInput fe)) l, ceCiteNoteRefOf = case feMarkReserve fe of Nothing -> \_ _ -> Nothing; Just _ -> pageNumberedCiteNote (piBook (feInput fe))}
   in withUnitMathBoxes fe IntMap.empty base

-- | 'withMath' in the book and the fonts of the flow.
withUnitMathBoxes :: FlowEnv -> IntMap MathBox -> ComposeEnv -> ComposeEnv
withUnitMathBoxes fe = withMath (piBook (feInput fe)) (feFonts fe)

{- | The math of a composition: a display slot key of 'uInlines' resolved
in the math boxes of its unit, any other key laid as inline math (root
ADR 0761).
-}
withMath :: Book -> LoadedFonts -> IntMap MathBox -> ComposeEnv -> ComposeEnv
withMath book fonts boxes env =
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
          cePictureSize = linePictureSize book
        }

{- | The page of a label (docs/adr/0260): of the block it is on, or of the
mark of the note it is on, followed as an index mark by its span (root
ADR 0422).
-}
labelPageOf :: Book -> Assumed -> Text -> PageLabel
labelPageOf book assumed l = case Map.lookup l (bookLabels book) of
  Just LabelTarget {ltNote = Just _, ltSpan = sp} -> Map.findWithDefault (asUnplaced assumed) sp (asMarks assumed)
  _ -> Map.findWithDefault (asUnplaced assumed) l (asLabels assumed)

{- | The channel and the number in the book of the note a label is on, when
the channel is numbered per page (root ADR 0422): a note or a sidenote;
the endnotes never are.
-}
pageNumberedNote :: Book -> Text -> Maybe (NoteChannel, Int)
pageNumberedNote book l = case Map.lookup l (bookLabels book) >>= ltNote of
  Just (NoteTarget FootnoteChannel n) -> Just (ChannelNote, n)
  Just (NoteTarget SidenoteChannel n) -> Just (ChannelSidenote, n)
  _ -> Nothing

{- | A bibliography first-note target by its source and S1 number (root
ADR 0470). Page-local footnotes have unique book numbers (root ADR 0383),
including when a plugin emits several at one source. Endnotes are not
numbered per page and must not use this reservation.
-}
pageNumberedCiteNote :: Book -> SrcSpan -> Int -> Maybe (NoteChannel, Int)
pageNumberedCiteNote book =
  let targets = Map.fromList [((sp, n), (ChannelNote, n)) | (ChannelNote, n, sp) <- bookNoteSites book]
   in \sp n -> Map.lookup (sp, n) targets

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

{- | The link of the number of a cited work (docs/adr/0267): to its entry
in the @bibliography its mark belongs to; none without @bibliography.
-}
citeLink :: Book -> SrcSpan -> Text -> Maybe LinkTarget
citeLink book sp k = case Map.lookup (spanFile sp, sp) (bookCiteMarks book) of
  Just (Just (_, at), _) | isJust (citeNumber book sp k) -> Just (LinkTo (DestBibEntry at k))
  _ -> Nothing

-- | A composition with the character styles of the style of a document (docs/adr ADR 0014).
withDocStyle :: Style -> ComposeEnv -> ComposeEnv
withDocStyle st e = e {ceRestyle = restyle st, ceRubyReading = styledReading st, ceSizeSourceOf = restyleSource st}

-- | The composition of the text of a unit: its look, its document's style and the aki set of its paragraph style.

{- | The flow environment of a unit: the measure of a column of its set of
columns (root ADR 0717).
-}
forUnit :: FlowEnv -> Unit -> FlowEnv
forUnit fe u = maybe fe (\set -> fe {feMeasure = csMeasure set}) (uColumnSet u)

unitEnv :: FlowEnv -> Unit -> ComposeEnv
unitEnv fe u =
  let base = (maybe id (noteCitationEnv fe {feDocumentIndex = uDocumentIndex u}) (uNoteCitationContext u) (exceptionsOf (withDocStyle (uStyle u) (lookEnv fe (uLook u))))) {ceAkiSet = akiSet, ceKinsokuSet = kinsokuSetOf (uStyle u) (unitParaStyle u), ceLabelInlines = unitLabelInlines u, ceLabelLink = unitLabelLink u}
   in if IntMap.null (uMathBoxes u) then base else withUnitMathBoxes fe (uMathBoxes u) base
  where
    exceptionsOf = if madeByGolem u then id else withFileExceptions fe (spanFile (uSpan u))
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
withFileExceptions :: FlowEnv -> FileId -> ComposeEnv -> ComposeEnv
withFileExceptions fe fid e =
  let inp = feInput fe
      file = maybe Map.empty lsHyphenationExceptions (Map.lookup fid (piLocalStyles inp))
   in e {cePatterns = exceptionPatterns (bookLanguage inp) file (compHyphenationExceptions (stComposition (piStyle inp)))}

{- | Whether Golem makes the lines of a unit (docs/adr ADR 0272): the table
of contents, the index, the bibliography, the list of a channel and the
title of the notes at the end of a chapter, which take the exceptions of
the book alone.
-}
madeByGolem :: Unit -> Bool
madeByGolem u = case uKind u of
  UNotesTitle {} -> True
  UTocEntry {} -> True
  UIndexEntry {} -> True
  _ -> any made (uFrames u)
  where
    made (Frame _ k _) = case k of
      FToc -> True
      FIndex -> True
      FBibliography -> True
      FChannel -> True
      _ -> False

{- | How many inlines at the start of a unit are its label (docs/adr ADR
0183): the mark and its space of a note at the end of a chapter, the
number of an entry of the bibliography.
-}
unitLabelInlines :: Unit -> Int
unitLabelInlines u = case [k | Frame _ k _ <- uFrames u] of
  ks
    | (k : _) <- [k | FEndNote _ _ k _ <- ks] -> k
    | FBibliography `elem` ks -> 1
    | otherwise -> 0

{- | The link of the label of a unit (docs/adr/0267): the mark of a note at
the end of a chapter goes back to its mark in the text.
-}
unitLabelLink :: Unit -> Maybe LinkTarget
unitLabelLink u = listToMaybe [LinkTo (DestNoteMark (NoteId sp 0)) | Frame _ (FEndNote _ sp _ _) _ <- uFrames u]

-- | Why a table is not set: too many cells (G07108), or its layout (G07041, G07114, G07115, G07163).
data TableRefusal
  = TooManyCells !Int
  | LayoutRefused ![TableError]
  deriving stock (Eq, Show, Generic)
  deriving anyclass (NFData)

-- | The units composed, by their indices: what the numbering of the lines reads.
data ComposedUnits = ComposedUnits
  { cuUnits :: Map Int Unit,
    -- | the paragraphs set beside a wrapped figure, with the line of the exclusion they start at
    cuBesides :: Map Int (Composed, Int),
    -- | the figures with their errors, notices and index marks
    cuFigures :: Map Int (PlacedFigure, [Diagnostic], [Diagnostic], [SrcSpan]),
    -- | the other units of text
    cuSingles :: Map Int Composed,
    cuTables :: Map Int (Either TableRefusal (SetTable, [[[([(NoteId, [Line])], [(SrcSpan, [PartLine])], [SrcSpan])]]])),
    cuCodeBlocks :: Map Int SetCode,
    cuBesideControls :: Set.Set Int
  }
  deriving stock (Generic)
  deriving anyclass (NFData)

{- | The flow numbered so far, in document order (golem-driver ADR 0009):
the next line id, the flow, the set lines, the figures and the heading
blocks by their first lines, the errors, the lines and the geometry of
tables, and the headings and the table of contents entries by their lines.
-}
data Numbered = Numbered
  { nuNext :: Int,
    nuFlow :: [FlowAt Sp],
    nuLines :: Map Int SetLine,
    nuFigures :: Map Int PlacedFigure,
    nuHeadings :: Map Int HeadingBlock,
    nuErrors :: [Diagnostic],
    nuTableLines :: Map Int [(Sp, SetLine)],
    nuTables :: Map Int TableGeometry,
    nuHeadingSpans :: Map Int SrcSpan,
    -- | the heading, the end of the title and the unit of each table of contents entry, by its last line
    nuTocLines :: Map Int (SrcSpan, Sp, Int),
    -- | the caption of each table by its first grid line (docs/adr/0262)
    nuTableCaptions :: Map Int CodeCaption,
    -- | each box by its id, and its settings (docs/adr/0271)
    nuBoxes :: Map Int (BoxInfo, UnitBox),
    nuWrappedBefore :: Map Int Sp
  }

{- | The rules of a ruled block (golem-driver ADR 0027): the kind for golem
preflight, whose rules they are for G07046, whether it is a heading, the
size zw is resolved by, the rules and the block.
-}
data RuledInfo = RuledInfo
  { riKind :: !Text,
    riOwner :: !Text,
    riHeading :: !Bool,
    riSize :: !Sp,
    riBefore :: !(Maybe RuleSpec),
    riAfter :: !(Maybe RuleSpec),
    riSpan :: !SrcSpan
  }
  deriving stock (Eq, Show, Generic)
  deriving anyclass (NFData)

-- | A code block set (golem-driver ADR 0017).
data SetCode = SetCode
  { cbRows :: [Line],
    cbSize :: Sp,
    -- | where the rows start from the line start of the column: the list and the padding
    cbIndent :: Sp,
    cbInfo :: CodeInfo,
    -- | the rows the first part takes at least: the file name with the first line of code (golem-driver ADR 0023)
    cbFirstRows :: Int,
    -- | the index marks of the caption
    cbMarks :: [SrcSpan],
    cbNotes :: [(NoteId, [Line])],
    -- | G07043 and G07162
    cbErrors :: [Diagnostic],
    -- | G07030
    cbNotices :: [Diagnostic]
  }
  deriving stock (Generic)
  deriving anyclass (NFData)

{- | Why a figure cannot be placed: G08010 with the reason, G08123 a PDF
with a feature Golem does not import and G08137 an SVG without a size or
with a number of its size out of range, both with the reason (root ADR
0547), what an SVG
figure cannot be drawn for, G08011, G08016, G08017 and G08101 (golem-pdf ADR
0008, 0009, docs/adr ADR 0054, 0084), or G08015, the joined content of a PDF page over
256 MiB (docs/adr ADR 0051). Unplated is a figure in one colour that the plates
it names cannot have, and why (root ADR 0837).
-}
data Unplaced = Unplaced !Text | UnsupportedPdf !Text | UnsizedSvg !Text | ColorConversion !Text | Unplated ![Text] !Text | EncryptedPdf | MissingPdfPage !Int !Int | UnsupportedSvg !S.SvgProblems | ContentTooLarge | StreamNumberTooLarge !Int64
