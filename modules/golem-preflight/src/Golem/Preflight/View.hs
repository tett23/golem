{- | What the checks of golem preflight read (golem-cli ADR 0006): the PDF
as laid out, page by page, made by golem-driver while it writes the PDF.
Lengths are in sp, in the coordinates of the trimmed page (the origin at
its lower left), so crop marks are not in a view.
-}
module Golem.Preflight.View
  ( Cmyk,
    View (..),
    FontView (..),
    PageView (..),
    PageFrame (..),
    SourceRun (..),
    RunRole (..),
    ImageView (..),
    LineView (..),
    GlyphView (..),
    GlyphPart (..),
    -- where the size of a glyph was decided, re-exported for the tests
    -- and the callers of this module (golem-cli ADR 0008)
    SizeSource (..),
    RuleView (..),
    RuleGutter (..),
    FontExpectation (..),
    ExpectedGlyph (..),
    frameLineKind,
    unpaintedPlates,
  )
where

import Control.DeepSeq (NFData)
import Data.ByteString (ByteString)
import Data.Map.Strict (Map)
import Data.Map.Strict qualified as Map
import Data.Set (Set)
import Data.Set qualified as Set
import Data.Text (Text)
import GHC.Generics (Generic)
import Golem.Length (Sp)
import Golem.Pdf (FigureContent, Folds, PageImage, Paint, PaintArea, Swatch, Transparency, X4Problem)
import Golem.Pdf.Rect (Rect (..))
import Golem.Preflight.PageRuns (PageRuns, RunRole (..), SourceRun (..))
import Golem.Project.Die (Die)
import Golem.Project.Style.Resolve (SizeSource (..))
import Golem.Syntax (SrcSpan)
import Golem.Syntax.SameKey (SameKey)

-- | Process colour in percent.
type Cmyk = (Int, Int, Int, Int)

data View = View
  { vwPages :: ![PageView],
    -- | the embedded fonts: path and form
    vwFonts :: ![FontView],
    -- | the swatches used on the pages (text, rules, backgrounds)
    vwSwatchesUsed :: !(Map Text Cmyk),
    {- | the swatches used in the drawings of Emet alone, each by the first
    name of its colour (root ADR 0794); lazy, as golem build does not read it
    -} vwFigureSwatches :: Map Text Cmyk,
    -- | [page] bleed of style.toml
    vwBleed :: !Sp,
    -- | the ICC profile of [color] intent, when there is one
    vwIntentProfile :: !(Maybe ByteString),
    {- | the PDF/X-4 requirements the PDF does not meet (Golem.Pdf.X4.verify),
    computed only if preflight needs them
    -} vwX4 :: [X4Problem],
    -- | the PDF bytes, kept lazy so glyph checks do not serialize the PDF
    vwPdf :: ByteString,
    -- | where diagnostics about style.toml point: its top, or the manifest's
    vwStyleSpan :: !SrcSpan,
    -- | the top of manifest.toml
    vwManifestSpan :: !SrcSpan,
    {- | the fills and strokes of the pages (Golem.Pdf.paintsOf, docs/adr
    ADR 0232); lazy, as are the two below, so that golem build, which reads
    only the glyphs of a view, does not read the content streams
    -} vwPaints :: [Paint],
    -- | the FontName of the fonts not embedded (Golem.Pdf.unembeddedFonts)
    vwUnembeddedFonts :: [Text],
    -- | the spot colorants of the colour spaces (Golem.Pdf.spotColorants)
    vwSpotColorants :: [Text],
    {- | the images the content streams of the pages paint themselves, not
    the images of the figures (Golem.Pdf.pageImagesOf, root ADR 0644); lazy
    -} vwPageImages :: [PageImage],
    -- | what is transparent in the pages and their figures (Golem.Pdf.transparenciesOf, root ADR 0644); lazy
    vwTransparencies :: [Transparency],
    -- | The roles declared for the print plate colorants.
    vwSpotRoles :: Map Text Text,
    -- | the plates the pages paint with an amount that is not 0 (Golem.Pdf.paintedPlates, root ADR 0837)
    vwPaintedPlates :: Set Text,
    -- | the plates of each swatch written with @plates@ and their amounts (root ADR 0838)
    vwSwatchPlates :: Map Text (Map Text Int),
    {- | every paint of the pages and the figures with where it is, in the
    order painted (Golem.Pdf.paintAreas, root ADR 0838); lazy, read only
    when a plate of finishing is painted
    -} vwPaintAreas :: [PaintArea],
    {- | the boxes, the writing mode and the column rectangles of each page,
    in the order of the pages (root ADR 0663); lazy, read only for the
    source map
    -} vwFrames :: [PageFrame],
    -- | pre-subset font expectations for G09113 and G09114 (root ADR 0676); lazy
    vwFontExpectations :: [FontExpectation],
    -- | the PDF of the lines of the die, when they are not on a plate (root ADR 0843); lazy
    vwDiePdf :: Maybe ByteString
  }
  deriving stock (Eq, Show)

-- | Expected pre-subset glyph mapping and metrics for one embedded PDF font (root ADR 0676).
data FontExpectation = FontExpectation
  { feFontName :: !Text,
    fePath :: !Text,
    feSourceSha256 :: !Text,
    feFaceIndex :: !Int,
    feAxes :: ![(Text, Rational)],
    feVertical :: !Bool,
    feIsComposite :: !Bool,
    feHasEvidence :: !Bool,
    feDefaultVertical :: !(Rational, Rational),
    feGlyphs :: ![ExpectedGlyph]
  }
  deriving stock (Eq, Show)

-- | Expected pre-subset mapping and metrics for a single glyph/CID (root ADR 0676).
data ExpectedGlyph = ExpectedGlyph
  { egOriginalGid :: !Int,
    egSubsetGid :: !Int,
    egText :: !Text,
    egAdvance :: !Rational,
    egVerticalAdvance :: !Rational,
    egOrigin :: !(Rational, Rational),
    egBaseline :: !Rational,
    egSpan :: !SrcSpan
  }
  deriving stock (Eq, Show)

{- | A page as the source map gives it (root ADR 0663): its MediaBox and
TrimBox, whether its body is set vertically, and the rectangles of the
columns of its body in their reading order. Unlike the rest of a view,
these are in the default user space of the PDF, crop marks and bleed
included.
-}
data PageFrame = PageFrame
  { pfMediaBox :: !Rect,
    pfTrimBox :: !Rect,
    pfVertical :: !Bool,
    pfColumns :: ![Rect],
    -- | the clusters drawn on the page, in reading order; packed only when the source map reads them
    pfRuns :: PageRuns,
    -- | the folds of the page, when style.toml writes panels or folds (root ADR 0797)
    pfFolds :: !(Maybe Folds)
  }
  deriving stock (Eq, Show, Generic)
  deriving anyclass (SameKey)

-- | An embedded font: its path in style.toml and its form (@cff@, @cff2@ or @truetype@).
data FontView = FontView
  { fvPath :: !Text,
    fvFormat :: !Text
  }
  deriving stock (Eq, Show)

data PageView = PageView
  { -- | the page of the PDF, from 1
    pvIndex :: !Int,
    -- | the trimmed page
    pvTrim :: !Rect,
    pvImages :: ![ImageView],
    pvLines :: ![LineView],
    pvGlyphs :: ![GlyphView],
    pvRules :: ![RuleView],
    -- | nothing but the master page (running head, folio)
    pvBlank :: !Bool,
    -- | The gutter is on the left, or absent on a single page (root ADR 0400).
    pvGutterLeft :: !(Maybe Bool),
    -- | The page has the other page of its spread (root ADR 0492).
    pvSpreadPartner :: !Bool,
    {- | the rectangle round each fill of the page: the backgrounds of boxes, of
    code and of headings, and the shapes with a fill, as far as they are
    drawn, into the bleed too (root ADR 0845); lazy, read only by the
    checks of the edges of the page and of the die
    -} pvFills :: [Rect],
    -- | what the page is cut to, as it is on this page (root ADR 0843); lazy, read only by the checks of the die
    pvDie :: Maybe Die
  }
  deriving stock (Eq, Show)

data ImageView = ImageView
  { ivRect :: !Rect,
    -- | the image, or the page of a PDF figure (golem-pdf ADR 0008)
    ivContent :: !FigureContent,
    -- | the @figure block
    ivSpan :: !SrcSpan,
    ivPath :: !Text,
    -- | whether the figure is turned onto its page (golem-driver ADR 0034): its pixel width lies along the height of the rectangle
    ivTurned :: !Bool,
    -- | the rectangle of the whole figure, not cut by its page or its column (root ADR 0794); lazy
    ivPlaced :: Rect,
    -- | the swatches of the labels of a drawing of Emet, which the page draws (root ADR 0808); lazy
    ivLabelPaints :: [Swatch],
    {- | the rectangle of the part drawn: 'ivRect' cut by the outline of its
    frame (root ADR 0845); lazy
    -} ivDrawn :: Rect
  }
  deriving stock (Eq, Show)

-- | A line of text: its face (from the line start to the line end, the height of the size).
data LineView = LineView
  { lvRect :: !Rect,
    -- | what the line is, as messages name it: 本文の行, 柱, ノンブル…
    lvKind :: !Text,
    lvSpan :: !SrcSpan,
    {- | how far an overfull line sticks out ('lineOverflow' of golem-layout)
    and where: the first character of its first box that crosses the
    measure, or the block of the line (docs/adr ADR 0210)
    -} lvOverfull :: !(Maybe (Sp, SrcSpan))
  }
  deriving stock (Eq, Show)

data GlyphView = GlyphView
  { -- | the characters the glyph stands for
    gvText :: !Text,
    -- | the path of the font
    gvFont :: !Text,
    gvGlyph :: !Int,
    gvSize :: !Sp,
    -- | the swatch of the text, when it has one
    gvColor :: !(Maybe (Text, Cmyk)),
    -- | the definition of style.toml that decided the size (golem-cli ADR 0008)
    gvSizeSource :: !SizeSource,
    -- | a character of the text, of a ruby or a kenten mark
    gvPart :: !GlyphPart,
    -- | where the character is in the source: the inline text, or the element that made it
    gvSpan :: !SrcSpan,
    -- | the block of the line the glyph is on, where G09002 reports it
    gvLineSpan :: !SrcSpan
  }
  deriving stock (Eq, Show)

{- | What a glyph is (golem-cli ADR 0008): a ruby and a kenten mark take a
size from the character they are on, so small ones are a cause of their own.
-}
data GlyphPart = PartBase | PartRuby | PartKenten | PartWarichu
  deriving stock (Eq, Ord, Show, Generic)
  deriving anyclass (NFData)

-- | A rule Golem draws (table rules); crop marks are not in a view.
data RuleView = RuleView
  { rvKind :: !Text,
    rvWeight :: !Sp,
    rvRect :: !Rect,
    -- | whether the rule decorates a line of a text frame that crosses the gutter (root ADR 0492)
    rvGutter :: !RuleGutter,
    -- | the plates of its swatch with an amount that is not 0 (root ADR 0838)
    rvPlates :: ![Text]
  }
  deriving stock (Eq, Show)

{- | What a rule is to the gutter (root ADR 0492): not a decoration of a
line of a text frame that crosses the gutter; such a decoration on the
page of its frame; or one drawn again on the other page of the spread,
which G09012 alone measures.
-}
data RuleGutter = RuleInPage | RuleAcrossGutter | RuleAcrossFromPartner
  deriving stock (Eq, Show, Generic)
  deriving anyclass (NFData)

-- | The kind of a line of a text frame (root ADR 0438), as messages name it.
frameLineKind :: Text
frameLineKind = "フレームの行"

-- | The plates of style.toml that no page paints with an amount that is not 0, in the order of their names (root ADR 0837).
unpaintedPlates :: View -> [Text]
unpaintedPlates view = [name | name <- Map.keys (vwSpotRoles view), name `Set.notMember` vwPaintedPlates view]
