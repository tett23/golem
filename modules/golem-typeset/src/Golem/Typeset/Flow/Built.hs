-- | The body composed, numbered and laid out (docs/adr/0173).
module Golem.Typeset.Flow.Built
  ( ComposedUnits (..),
    Built (..),
    PdfLayout (..),
  )
where

import Control.DeepSeq (NFData (..))
import Data.ByteString (ByteString)
import Data.Map.Strict (Map)
import Data.Set qualified as Set
import Data.Text (Text)
import Golem.Assemble (SeparatorAppearance)
import Golem.Layout.KnuthPlass hiding (Sp)
import Golem.Layout.Look (LinkDest)
import Golem.Layout.Paginate
import Golem.Layout.Paginate.Physical (PhysicalFailure (..))
import Golem.Layout.Table (SetTable)
import Golem.Length (Sp (..))
import Golem.Pdf qualified as P
import Golem.Syntax
import Golem.Tikz.IR (TikzFigure)
import Golem.Typeset.Box (BoxPaint (..))
import Golem.Typeset.Flow.Input
import Golem.Typeset.Flow.Types
import Golem.Typeset.Flow.UnitId (UnitId)

-- | The units composed, by their indices: what the numbering of the lines reads.
data ComposedUnits = ComposedUnits
  { cuUnits :: Map UnitId Unit,
    -- | what each was composed from, for the next round or build to reuse it (root ADR 0898)
    cuInputs :: Map UnitId UnitInput,
    -- | the paragraphs set beside a wrapped figure, with the line of the exclusion they start at
    cuBesides :: Map UnitId (Composed, Int),
    -- | the figures with their errors, notices and index marks
    cuFigures :: Map UnitId (PlacedFigure, [Diagnostic], [Diagnostic], [SrcSpan]),
    -- | the other units of text
    cuSingles :: Map UnitId Composed,
    cuTables :: Map UnitId (Either TableRefusal (SetTable, [[[([(NoteId, [Line])], [(SrcSpan, [PartLine])], [SrcSpan])]]])),
    cuCodeBlocks :: Map UnitId SetCode,
    cuBesideControls :: Set.Set UnitId
  }

-- | Without the inputs, which hold the fonts and are made of values of the book and the units.
instance NFData ComposedUnits where
  rnf (ComposedUnits units _ besides figures singles tables codes controls) = rnf (units, besides, figures, singles) `seq` rnf (tables, codes, controls)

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
    bTocLines :: Map Int (SrcSpan, Sp, UnitId),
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
    bUnits :: [(UnitId, Unit)],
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
    bUnitFirsts :: Map UnitId Int,
    bRetainedFlow :: [FlowAt Sp],
    {- | the images the frames may hold, by file and page, each with its
    size at 100% in sp (root ADR 0527); set once the pages are settled
    -} bFrameImages :: Map (Text, Int) (P.FigureContent, (Rational, Rational)),
    bFigureDigests :: Map Text ByteString,
    bTikz :: Map Text TikzFigure,
    -- | the figures that kept their colours under [figures] color of plates (G08161, root ADR 0837)
    bFigureNotices :: [Diagnostic]
  }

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
    plUnits :: ![(UnitId, Unit)],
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
    plTocNumbers :: !(Map UnitId Text),
    -- | the text frames by page number (root ADR 0438)
    plFrames :: !(Map Int [PlacedFrame]),
    plFigureDigests :: !(Map Text ByteString)
  }
