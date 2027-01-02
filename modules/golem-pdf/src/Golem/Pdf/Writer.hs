{- | The deterministic PDF writer (golem-pdf ADR 0001): PDF 1.6 (1.7 for
the screen, root ADR 0431), objects
numbered in a fixed order, sorted dictionary keys, a classic xref table,
numbers rounded with integer arithmetic, Flate by the bundled zlib.
-}
module Golem.Pdf.Writer
  ( Sp (..),
    GlyphId,
    FontRef (..),
    ImageRef (..),
    glyphImageRef,
    FormRef (..),
    Swatch (..),
    SpotInk (..),
    Overprint (..),
    alternateSwatch,
    cmykToRgb,
    RunStyle (..),
    Turn (..),
    turnRect,
    Mark (..),
    TextCluster (..),
    marksWithin,
    OutlineDirection (..),
    Segment (..),
    SubPath (..),
    Path (..),
    FillRule (..),
    Stroke (..),
    LineCap (..),
    LineJoin (..),
    solidStroke,
    LineStroke (..),
    Content (..),
    ArtifactKind (..),
    Move (..),
    contentMarks,
    Page (..),
    Annotation (..),
    LinkAction (..),
    Dest (..),
    OutlineItem (..),
    outlineFromLevels,
    asciiUri,
    FontProgram (..),
    Font (..),
    Document (..),
    PdfVersion (..),
    PageLabelRange (..),
    PageLabelStyle (..),
    Obj,
    ObjOf (..),
    PdfObjects (..),
    documentObjects,
    documentObjectsWith,
    exactObjects,
    fontResourceNames,
    imageResourceNames,
    writePdfWith,
    writePdfWithImageDigests,
    writePdfFileWithImageDigests,
    writePdfFileWithVersion,
    writePdfWithVersion,
    writePdfReusing,
    StreamsKept,
    DocumentLook (..),
    PageLook (..),
    parPages,
    Digits (..),
    pageStreamWithCarrier,
    markWithCarrier,
    sliceMarks,
    contentLeaves,
    orphanLeaves,
    rectObj,
    pdfTextString,
    registeredConditions,
    documentId,
    nameBasedUuid,
    instanceId,
    serializePdf,
  )
where

import Control.DeepSeq (NFData (..))
import Control.Monad (foldM)
import Data.Bits ((.&.), (.|.))
import Data.ByteString (ByteString)
import Data.ByteString qualified as BS
import Data.ByteString.Builder qualified as B
import Data.ByteString.Char8 qualified as BC
import Data.ByteString.Lazy qualified as BL
import Data.Char (isAscii)
import Data.IntMap.Strict (IntMap)
import Data.IntMap.Strict qualified as IntMap
import Data.IntSet qualified as IntSet
import Data.List (mapAccumL, nub, sortOn)
import Data.Map.Strict (Map)
import Data.Map.Strict qualified as Map
import Data.Maybe (catMaybes, fromMaybe, isJust, mapMaybe, maybeToList)
import Data.Ratio (denominator, numerator, (%))
import Data.Set qualified as Set
import Data.Text (Text)
import Data.Text qualified as T
import Data.Text.Encoding qualified as TE
import Data.Vector.Unboxed qualified as U
import GHC.Conc (par, pseq)
import GHC.Generics (Generic)
import Golem.Color qualified as Color
import Golem.Geometry (FillRule (..), LineCap (..), LineJoin (..), Path (..), Segment (..), Stroke (..), SubPath (..), forcePath, solidStroke)
import Golem.Length (Unit (Pt), fromSp)
import Golem.Pdf.Drawing
import Golem.Pdf.GlyphBuf
import Golem.Pdf.Gradient
import Golem.Pdf.Image
import Golem.Pdf.Import
import Golem.Pdf.Number
import Golem.Pdf.Object
import Golem.Pdf.PlateSpace
import Golem.Pdf.Rect (Rect (..))
import Golem.Pdf.Sha1 (sha1)
import Golem.Pdf.Sha256 (sha256)
import Golem.Pdf.Srgb (srgbProfile)
import Golem.Pdf.Structure
import Golem.Pdf.Swatch
import Golem.Pdf.TextCarrier (textCarrierProgram)
import Golem.Pdf.X4
import Golem.Syntax.Reuse (Reuse (..), stateAfter, stateBefore)
import Golem.Syntax.SameKey (SameKey (..), sameKey)
import Golem.Syntax.Text (tshow)
import System.IO (IOMode (WriteMode), hTell, withBinaryFile)
import Text.Printf (printf)

type GlyphId = Int

newtype FontRef = FontRef Int
  deriving stock (Eq, Ord, Show, Generic)
  deriving anyclass (NFData, SameKey)

{- | An image XObject of the document: a number of 'docImages', or the
image of a colour glyph (root ADR 0596, root ADR 0594), named by the
SHA-256 of its samples and carrying them, so that the glyphs drawn alike
share one image wherever they are drawn. Two glyph images are equal when
their names are.
-}
data ImageRef = ImageRef !Int | GlyphImageRef !ByteString ImageData
  deriving stock (Generic)
  deriving anyclass (NFData, SameKey)

instance Eq ImageRef where
  a == b = imageRefKey a == imageRefKey b

instance Ord ImageRef where
  compare a b = compare (imageRefKey a) (imageRefKey b)

instance Show ImageRef where
  showsPrec d = \case
    ImageRef n -> showParen (d > 10) (showString "ImageRef " . showsPrec 11 n)
    GlyphImageRef digest _ -> showParen (d > 10) (showString "GlyphImageRef " . showsPrec 11 digest)

imageRefKey :: ImageRef -> Either Int ByteString
imageRefKey = \case
  ImageRef n -> Left n
  GlyphImageRef digest _ -> Right digest

-- | The image of a colour glyph, named by its samples (root ADR 0596).
glyphImageRef :: ImageData -> ImageRef
glyphImageRef img =
  GlyphImageRef (sha256 (BS.concat (BC.pack (show (imgWidth img, imgHeight img, imgBits img, imgColor img, imgDct img, imgInvertedCmyk img, fmap alphaBits (imgAlpha img))) : concatMap part parts))) img
  where
    parts = [imgData img, fromMaybe BS.empty (imgIcc img), maybe BS.empty alphaSamples (imgAlpha img)]
    part b = [BC.pack (show (BS.length b) <> ":"), b]

-- | A Form XObject: a page of a PDF figure (ADR 0008).
newtype FormRef = FormRef Int
  deriving stock (Eq, Ord, Show, Generic)
  deriving anyclass (NFData, SameKey)

{- | A swatch on the screen (root ADR 0431): each of R, G and B from 0 to
255, using the shared approximation without a dependency on golem-html.
-}
cmykToRgb :: (Int, Int, Int, Int) -> (Int, Int, Int)
cmykToRgb = Color.cmykPercentToRgb8

{- | How a styled glyph run is drawn (golem-driver ADR 0004): horizontal
scaling in permille, turned for vertical writing, a slant (0 for none)
and the width of the outline stroke of synthetic bold (0 for none).
-}
data RunStyle = RunStyle
  { rsScale :: !Int,
    rsRotated :: !Bool,
    rsSlant :: !Rational,
    rsEmbolden :: !Sp
  }
  deriving stock (Eq, Show, Generic)
  deriving anyclass (NFData, SameKey)

{- | The line a path is stroked with (docs/adr/0271, root ADR 0437): its
width, ends and corners, its dash array (empty for a solid line) and the
phase of the dash array (root ADR 0525).
-}
data LineStroke = LineStroke {lsStroke :: !Stroke, lsDash :: ![Sp], lsPhase :: !Sp}
  deriving stock (Eq, Show, Generic)
  deriving anyclass (SameKey)

-- | A stroke of golem-geometry, which has no deepseq (root ADR 0437), is whole once it is evaluated.
instance NFData LineStroke where
  rnf (LineStroke stroke dash phase) = stroke `seq` rnf (dash, phase)

data OutlineDirection = OutlineHorizontal | OutlineVertical
  deriving stock (Eq, Show, Generic)
  deriving anyclass (NFData, SameKey)

{- | The glyphs of a cluster, in order, and its text: drawn in ActualText
when the ToUnicode entries of the fonts do not give the text back
(golem-driver ADR 0030).
-}
data TextCluster = TextCluster {tcGlyphs :: ![(FontRef, Int)], tcText :: !Text}
  deriving stock (Eq, Show, Generic)
  deriving anyclass (NFData, SameKey)

data Mark
  = -- | font, size, glyphs with their origins
    GlyphRun !FontRef !Sp ![(GlyphId, Sp, Sp)]
  | {- | the glyphs of a buffer from one to before another, each of its runs
    as a 'GlyphRun', a 'ScaledGlyphRun' or a 'RotatedGlyphRun'; the ranges
    among them drawn inside an 'ActualText' of their own, in order. The
    ranges are lazy: they read the ToUnicode entries of every page.
    -}
    GlyphSlice !GlyphBuf !Int !Int [(Int, Int, Text)]
  | -- | a glyph run drawn with horizontal scaling in permille (golem-layout ADR 0005)
    ScaledGlyphRun !FontRef !Sp !Int ![(GlyphId, Sp, Sp)]
  | {- | Latin text in vertical writing: glyphs turned 90° clockwise, each
    origin given (golem-layout ADR 0002)
    -}
    RotatedGlyphRun !FontRef !Sp ![(GlyphId, Sp, Sp)]
  | Rule !Rect
  | -- | a filled disc: the x and y of its centre and its radius (golem-driver ADR 0028)
    Disc !Sp !Sp !Sp
  | {- | a path filled by the fill rule (golem-driver ADR 0028, root ADR
    0437); a path of no subpath draws nothing
    -}
    FilledPath !FillRule !Path
  | -- | A vector shading clipped to a closed path (root ADR 0576).
    GradientPath !FillRule !Path !Gradient
  | {- | a path stroked with a line (docs/adr/0271, root ADR 0437); a path
    of no subpath draws nothing
    -}
    StrokedPath !LineStroke !Path
  | Image !ImageRef !Rect
  | SetColor !Swatch
  | DeclaredPlates ![SpotInk]
  | {- | a colour of sRGB, each of R, G and B from 0 to 255, in the
    ICCBased space of the document's sRGB profile: what 'SetColor' becomes
    in the PDF for the screen (root ADR 0431)
    -}
    SetRgbColor !Int !Int !Int
  | -- | constant alpha (ca and CA) in [0, 1]; values below 1 emit a page-local ExtGState (root ADR 0642)
    SetOpacity !Rational
  | -- | a glyph run slanted or emboldened (golem-driver ADR 0004)
    StyledGlyphRun !RunStyle !FontRef !Sp ![(GlyphId, Sp, Sp)]
  | {- | font, size, the width of the outline stroke of synthetic bold (0 for
    none), and glyphs, each with the a, b, c and d of its text matrix and
    its origin: a glyph scaled along the line (docs/adr ADR 0172)
    -}
    TransformedGlyphRun !FontRef !Sp !Sp ![((Rational, Rational, Rational, Rational), GlyphId, Sp, Sp)]
  | -- | marks drawn inside q and Q, so the graphics state is restored
    Saved ![Mark]
  | {- | marks drawn inside q and Q, clipped to a rectangle: what falls
    outside it is not painted (root ADR 0492)
    -}
    Clipped !Rect ![Mark]
  | {- | marks drawn inside q and Q, clipped to a path by the nonzero
    winding rule: what falls outside it is not painted (root ADR 0527)
    -}
    ClippedPath !Path ![Mark]
  | -- | marks drawn with the origin moved, inside q and Q (ADR 0004)
    Translated !Sp !Sp ![Mark]
  | {- | crop mark lines filled in the registration colour, the Separation
    of the colorant All, inside q and Q (ADR 0007). The only mark that
    writes a Separation; Golem.Pdf does not export it.
    -}
    RegistrationRules ![Rect]
  | {- | rectangles filled in the current colour, their edges rounded as
    those of 'RegistrationRules': the crop marks of the PDF of one plate
    (root ADR 0840)
    -}
    EdgeRules ![Rect]
  | {- | a page of a PDF figure, its crop box fitted to the rectangle
    without keeping its proportions (ADR 0008)
    -}
    Form !FormRef !Rect
  | {- | marks wrapped in a marked-content sequence with the replacement
    text, outside BT and ET; not nested (golem-driver ADR 0030)
    -}
    ActualText !Text ![Mark]
  | -- | A shaped cluster and its ink bounds, before PDF serialization.
    ConcealableGlyphs !(Maybe Rect) ![(FontRef, Int, Text)] [Mark]
  | {- | Marks drawn before the ToUnicode entries of the book are known: the
    clusters of their glyphs, in order, whose text the entries may not give
    back, and the marks of them all (root ADR 0898). Written as the marks.
    -}
    PendingText ![TextCluster] ![Mark]
  | -- | Outlined cluster, with selection bounds and logical text (root ADR 0588).
    OutlineCluster !OutlineDirection !Rect !Text ![Mark]
  | {- | Invisible extraction text outside the structure tree. Its empty
    ActualText hides it from readers that already extract visible Figure
    labels, while PDFKit reads the carrier glyph (root ADR 0828).
    -}
    PdfKitCarrier !OutlineDirection !Rect !Text
  | {- | A formula whose invisible text must restore the text rendering
    mode before its visible glyphs (root ADR 0828).
    -}
    PdfKitFormula !OutlineDirection !Rect !Text ![Mark]
  | {- | the drawing of an emoji colour glyph in its glyph box (the advance by
    the height of the virtual body) and the keys of its glyphs, before the
    PDF for print with @color-glyphs = "flatten"@ composites it onto the
    colour under the box (root ADR 0644); written as its marks
    -}
    ColourGlyphBox !Rect ![(FontRef, Int, Text)] ![Mark]
  | {- | marks drawn in a frame whose origin is its lower left corner,
    turned and placed in the rectangle, inside q and Q (golem-driver ADR
    0034); the frame is as wide as the rectangle is high
    -}
    Turned !Turn !Rect ![Mark]
  deriving stock (Eq, Show, Generic)
  deriving anyclass (SameKey)

-- | A rectangle or a fill rule of golem-geometry, which has no deepseq (root ADR 0437), is whole once it is evaluated.
instance NFData Mark where
  rnf = \case
    GlyphRun font size glyphs -> rnf (font, size, glyphs)
    GlyphSlice _ _ _ replaced -> rnf replaced
    ScaledGlyphRun font size scale glyphs -> rnf (font, size, scale, glyphs)
    RotatedGlyphRun font size glyphs -> rnf (font, size, glyphs)
    Rule rect -> rect `seq` ()
    Disc x y r -> rnf (x, y, r)
    FilledPath rule path -> rule `seq` forcePath path
    GradientPath rule path gradient -> rule `seq` forcePath path `seq` rnf gradient
    StrokedPath stroke path -> rnf stroke `seq` forcePath path
    Image ref rect -> rect `seq` rnf ref
    SetColor swatch -> rnf swatch
    DeclaredPlates inks -> rnf inks
    SetRgbColor r g b -> rnf (r, g, b)
    SetOpacity opacity -> rnf opacity
    StyledGlyphRun style font size glyphs -> rnf (style, font, size, glyphs)
    TransformedGlyphRun font size width glyphs -> rnf (font, size, width, glyphs)
    Saved marks -> rnf marks
    Clipped rect marks -> rect `seq` rnf marks
    ClippedPath path marks -> forcePath path `seq` rnf marks
    Translated x y marks -> rnf (x, y, marks)
    RegistrationRules rects -> foldr seq () rects
    EdgeRules rects -> foldr seq () rects
    Form ref rect -> rect `seq` rnf ref
    ActualText text marks -> rnf (text, marks)
    ConcealableGlyphs rect glyphs marks -> maybe () (`seq` ()) rect `seq` rnf (glyphs, marks)
    PendingText clusters marks -> rnf (clusters, marks)
    OutlineCluster direction rect text marks -> rect `seq` rnf (direction, text, marks)
    PdfKitCarrier direction rect text -> rect `seq` rnf (direction, text)
    PdfKitFormula direction rect text marks -> rect `seq` rnf (direction, text, marks)
    ColourGlyphBox rect glyphs marks -> rect `seq` rnf (glyphs, marks)
    Turned turn rect marks -> rect `seq` rnf (turn, marks)

{- | How marks are turned onto the page (golem-driver ADR 0034): to the
right (clockwise), the top of their frame at the right of the page; to
the left, at the left.
-}
data Turn = TurnedRight | TurnedLeft
  deriving stock (Eq, Show, Generic)
  deriving anyclass (NFData, SameKey)

{- | Where a rectangle of the frame of 'Turned' lands on the page, when the
frame is turned into the rectangle @r@ (golem-driver ADR 0034).
-}
turnRect :: Turn -> Rect -> Rect -> Rect
turnRect t (Rect x y w h) (Rect u v a b) = case t of
  TurnedRight -> Rect (x + v) (y + h - u - a) b a
  TurnedLeft -> Rect (x + w - v - b) (y + u) b a

-- | What a page shows: each piece is real content of a structure element or an artifact (docs/adr ADR 0183).
data Content
  = -- | /<type> << /MCID n >> BDC ... EMC: the type is that of the element of the leaf
    Tagged !LeafId ![Mark]
  | -- | /Artifact << /Type /... >> BDC ... EMC
    Artifact !ArtifactKind ![Mark]
  | -- | q cm ... Q around content: a translation or a turn (golem-driver ADR 0034)
    Moved !Move ![Content]
  deriving stock (Eq, Show, Generic)
  deriving anyclass (NFData, SameKey)

-- | The kind of an artifact: Pagination (running heads, folios, crop marks) or Layout (rules, backgrounds).
data ArtifactKind = Pagination | Layout
  deriving stock (Eq, Show, Generic)
  deriving anyclass (NFData, SameKey)

-- | How 'Moved' moves its content: by x and y, or turned into a rectangle as 'Turned'.
data Move = MoveBy !Sp !Sp | MoveTurn !Turn !Rect
  deriving stock (Eq, Show, Generic)
  deriving anyclass (SameKey)

instance NFData Move where
  rnf = \case
    MoveBy x y -> rnf (x, y)
    MoveTurn turn rect -> rect `seq` rnf turn

-- | The marks a 'GlyphSlice' stands for.
sliceMarks :: GlyphBuf -> Int -> Int -> [(Int, Int, Text)] -> [Mark]
sliceMarks buf from to = \case
  (a, b, t) : rest -> map run (runsIn buf from a) <> (ActualText t (map run (runsIn buf a b)) : sliceMarks buf b to rest)
  [] -> map run (runsIn buf from to)
  where
    run (r, first, next) =
      let font = FontRef (fromIntegral (gbRunFont buf U.! r))
          size = spOf (gbRunSize buf U.! r)
          scale = gbRunScale buf U.! r
          glyphs = [(fromIntegral (gbCode buf U.! i), spOf (gbX buf U.! i), spOf (gbY buf U.! i)) | i <- [first .. next - 1]]
       in if scale == turnedRun
            then RotatedGlyphRun font size glyphs
            else if scale == 1000 then GlyphRun font size glyphs else ScaledGlyphRun font size (fromIntegral scale) glyphs
    spOf = Sp . toInteger

{- | The marks in a mark that holds others, and the mark that holds the
marks given in their place; none for a mark that holds no others.
-}
marksWithin :: Mark -> ([Mark], [Mark] -> Mark)
marksWithin = \case
  Saved ms -> (ms, Saved)
  Clipped rect ms -> (ms, Clipped rect)
  ClippedPath path ms -> (ms, ClippedPath path)
  Translated x y ms -> (ms, Translated x y)
  ActualText t ms -> (ms, ActualText t)
  ConcealableGlyphs rect uses ms -> (ms, ConcealableGlyphs rect uses)
  PendingText clusters ms -> (ms, PendingText clusters)
  OutlineCluster direction rect t ms -> (ms, OutlineCluster direction rect t)
  PdfKitFormula direction rect t ms -> (ms, PdfKitFormula direction rect t)
  ColourGlyphBox rect uses ms -> (ms, ColourGlyphBox rect uses)
  Turned turn rect ms -> (ms, Turned turn rect)
  mark -> ([], const mark)

-- | The marks of content, in order.
contentMarks :: Content -> [Mark]
contentMarks = \case
  Tagged _ ms -> ms
  Artifact _ ms -> ms
  Moved _ cs -> concatMap contentMarks cs

data Page = Page
  { pageMediaBox :: !Rect,
    pageTrimBox :: !Rect,
    pageBleedBox :: !Rect,
    -- | tagged content and artifacts only: no content is outside both (docs/adr ADR 0183)
    pageContent :: ![Content],
    -- | the annotations of the page, in the order drawn (docs/adr ADR 0182)
    pageAnnots :: ![Annotation]
  }
  deriving stock (Eq, Show)

{- | An annotation of a page (docs/adr ADR 0182): a link over a rectangle
of the page, without a border or an appearance.
-}
data Annotation = LinkAnnotation
  { annotRect :: !Rect,
    annotAction :: !LinkAction,
    -- | the link of the structure tree the annotation belongs to (docs/adr ADR 0183)
    annotLink :: !(Maybe AnnotId),
    -- | the text of the link, as plain text writes it (docs/adr ADR 0183)
    annotContents :: !(Maybe Text)
  }
  deriving stock (Eq, Show)

{- | What a link does: open an external URL, as written (docs/adr ADR
0182), or go to a place of the document (docs/adr/0267).
-}
data LinkAction = UriAction Text | GoTo Dest
  deriving stock (Eq, Show)

{- | A destination (docs/adr/0267): the page by its index from 0 and the
top of the window, written as an explicit /XYZ destination that keeps the
left and the zoom of the viewer.
-}
data Dest = DestXyz !Int !Sp
  deriving stock (Eq, Show)

{- | An item of the document outline (docs/adr/0267): its title, its
destination and its children, in order.
-}
data OutlineItem = OutlineItem
  { oiTitle :: !Text,
    oiDest :: !Dest,
    oiKids :: ![OutlineItem]
  }
  deriving stock (Eq, Show)

{- | A URL in 7-bit ASCII (docs/adr ADR 0182): each character outside
ASCII as the %XX of its UTF-8 bytes; the rest, a %XX written among it,
as it is.
-}
asciiUri :: Text -> Text
asciiUri = T.concatMap $ \c ->
  if isAscii c
    then T.singleton c
    else T.concat [T.pack (printf "%%%02X" b) | b <- BS.unpack (TE.encodeUtf8 (T.singleton c))]

{- | The embedded font program: a TrueType font goes into FontFile2, the
bare CFF table of a font with CFF outlines into FontFile3 with the subtype
CIDFontType0C (golem-pdf ADR 0011).
-}
data FontProgram = TrueTypeProgram !ByteString | CffProgram !ByteString
  deriving stock (Eq, Show)

{- | An embedded CID-keyed font, prepared by golem-font. Metrics are in
1/1000 of the em. The widths and the vertical metrics are exact
(golem-pdf ADR 0019): a value that is a terminating decimal is written in
full, any other rounded to six decimals.
-}
data Font = Font
  { fontName :: !Text,
    fontProgram :: !FontProgram,
    fontVertical :: !Bool,
    fontWidths :: ![(GlyphId, Rational)],
    {- | W2 of a vertical font: the vertical displacement w1y and the
    position vector vx, vy of each glyph, as written (golem-pdf ADR 0019).
    The positions of the glyphs of a vertical font in the marks are those
    of the nominal position vector (500, 880): the writer moves each glyph
    by the difference to its own, so that it is drawn where the marks put
    it.
    -} fontVerticalMetrics :: ![(GlyphId, (Rational, Rational, Rational))],
    -- | DW2 of a vertical font: the y of the position vector and w1y
    fontDefaultVertical :: !(Rational, Rational),
    fontAscent :: !Int,
    fontDescent :: !Int,
    fontCapHeight :: !Int,
    fontStemV :: !Int,
    fontBBox :: !(Int, Int, Int, Int),
    fontItalicAngle :: !Int,
    fontToUnicode :: ![(GlyphId, Text)],
    -- | Registry, Ordering and Supplement of the CIDFont (ADR 0006)
    fontCidSystemInfo :: !(Text, Text, Int)
  }
  deriving stock (Eq, Show)

data Document = Document
  { docPages :: ![Page],
    docFonts :: !(Map FontRef Font),
    docImages :: !(Map ImageRef ImageData),
    -- | the pages of PDF figures and the drawings of SVG figures (ADR 0008, 0009)
    docForms :: !(Map FormRef FormContent),
    docTitle :: !Text,
    -- | year, month, day of metadata.date
    docDate :: !(Integer, Int, Int),
    docId :: !ByteString,
    docInstanceId :: !ByteString,
    -- | the Producer, such as @Golem 0.1.0@ (ADR 0005); written as given
    docProducer :: !Text,
    -- | PDF/X-4 (golem-pdf ADR 0002), and PDF/A on top of it (docs/adr ADR 0183)
    docPdfX :: !(Maybe PdfX),
    -- | the language of the book, the catalog's Lang (docs/adr ADR 0183)
    docLang :: !Text,
    -- | PDF/UA (docs/adr ADR 0183)
    docPdfUa :: !(Maybe PdfUaPart),
    -- | the structure tree: its root, a Document element (docs/adr ADR 0183)
    docStructure :: !StructElem,
    {- | the ranges of the page labels (docs/adr/0260), in the order of
    their first pages; none writes no /PageLabels
    -} docPageLabels :: ![PageLabelRange],
    -- | the top items of the outline (docs/adr/0267); none writes no /Outlines
    docOutline :: ![OutlineItem],
    {- | the PDF for the screen (root ADR 0431): version 1.7, no TrimBox
    nor BleedBox, and each swatch in sRGB; the caller gives no PDF/X, marks
    nor bleed
    -} docScreen :: !Bool
  }

{- | A range of page labels (ISO 32000-1, 12.4.2; docs/adr/0260): the
place of its first page from 0, its style (none for the prefix alone),
its prefix, and the number of its first page.
-}
data PageLabelRange = PageLabelRange
  { plrFirstPage :: !Int,
    plrStyle :: !(Maybe PageLabelStyle),
    plrPrefix :: !Text,
    plrStart :: !Integer
  }
  deriving stock (Eq, Show)

-- | The styles of page labels Golem writes: /D, /R and /r (docs/adr/0260).
data PageLabelStyle = LabelDecimal | LabelUpperRoman | LabelLowerRoman
  deriving stock (Eq, Show)

{- | The /PageLabels number tree of the ranges (docs/adr/0260): one /Nums
of the first page of each range and its label dictionary; the /St of a
style that starts at 1 and the /P of an empty prefix are left out.
-}
pageLabelsTree :: [PageLabelRange] -> Obj
pageLabelsTree rs = ODict [("Nums", OArr (concat [[OInt (fromIntegral (plrFirstPage r)), ODict (labelDict r)] | r <- rs]))]
  where
    labelDict r =
      [("S", OName (styleName st)) | Just st <- [plrStyle r]]
        <> [("P", pdfTextString (plrPrefix r)) | not (T.null (plrPrefix r))]
        <> [("St", OInt (plrStart r)) | plrStart r /= 1, Just _ <- [plrStyle r]]
    styleName = \case
      LabelDecimal -> "D"
      LabelUpperRoman -> "R"
      LabelLowerRoman -> "r"

-- ------------------------------------------------------------------ identifiers

{- | The document ID: a name-based UUID (v5) of the book's identifier in
the URL namespace, the 16 bytes that uuid's
Data.UUID.V5.generateNamed namespaceURL gave (docs/adr ADR 0202).
-}
documentId :: Text -> ByteString
documentId = nameBasedUuid urlNamespace . TE.encodeUtf8

-- | The URL namespace of RFC 9562 (section 6.6): 6ba7b811-9dad-11d1-80b4-00c04fd430c8.
urlNamespace :: ByteString
urlNamespace = BS.pack [0x6b, 0xa7, 0xb8, 0x11, 0x9d, 0xad, 0x11, 0xd1, 0x80, 0xb4, 0x00, 0xc0, 0x4f, 0xd4, 0x30, 0xc8]

{- | A UUID version 5 (RFC 9562 section 5.5) of a name in a namespace, both
as bytes: the first 16 bytes of the SHA-1 of the namespace and the name,
with the version 5 in the high four bits of byte 6 and the variant 10 in
the high two bits of byte 8.
-}
nameBasedUuid :: ByteString -> ByteString -> ByteString
nameBasedUuid namespace name =
  let h = BS.take 16 (sha1 (namespace <> name))
   in BS.concat [BS.take 6 h, BS.singleton ((BS.index h 6 .&. 0x0f) .|. 0x50), BS.take 1 (BS.drop 7 h), BS.singleton ((BS.index h 8 .&. 0x3f) .|. 0x80), BS.drop 9 h]

{- | The instance ID: the first 16 bytes of the SHA-256 of all inputs, each
prefixed by its length.
-}
instanceId :: [ByteString] -> ByteString
instanceId parts = BS.take 16 (sha256 (BS.concat [BL.toStrict (B.toLazyByteString (B.word64BE (fromIntegral (BS.length p)))) <> p | p <- parts]))

pdfDate :: (Integer, Int, Int) -> ByteString
pdfDate (y, m, d) = BC.pack (printf "D:%04d%02d%02d000000Z" y m d)

-- ------------------------------------------------------------------ content

{- | The digits of the lengths and the matrices of a page: the four decimals
of the PDF written, or enough for each sp to be itself, to measure what the
page paints (root ADR 0838). 1/65536 has 16 decimals.
-}
data Digits = Written | Exact
  deriving stock (Eq, Generic)
  deriving anyclass (SameKey)

lengthIn :: Digits -> Sp -> B.Builder
lengthIn = \case
  Written -> spToPtBuilder
  Exact -> exactly . fromSp Pt

ratioIn :: Digits -> Rational -> B.Builder
ratioIn = \case
  Written -> showRational4Builder
  Exact -> exactly

exactly :: Rational -> B.Builder
exactly = B.byteString . TE.encodeUtf8 . showRationalDigits 16

{- | A rectangle filled by its edges each rounded to pt as 'lengthIn' rounds
them, the width and height the differences of the rounded edges: the
edges written are those of 'lengthIn', so a rule that only touches a box
whose edges are written by it does not enter it (ADR 0007).
-}
edgeRule :: Rect -> B.Builder
edgeRule (Rect x y w h) =
  let x0 = rounded x
      y0 = rounded y
      text = showRational4Builder
   in text x0 <> " " <> text y0 <> " " <> text (rounded (x + w) - x0) <> " " <> text (rounded (y + h) - y0) <> " re f\n"
  where
    -- sp as pt at four decimals, half to even, as 'spToPt' writes it
    rounded (Sp v) =
      let scaled = (v * 10000) % 65536
          (q, r) = numerator scaled `divMod` denominator scaled
          n = case compare (2 * r) (denominator scaled) of
            LT -> q
            GT -> q + 1
            EQ -> if even q then q else q + 1
       in n % 10000

{- | The content stream of a page of tagged content and artifacts (docs/adr
ADR 0183), and the leaf of each MCID: the MCIDs are numbered from 0 in the
order of the stream, each tagged piece with marks one. A piece without
marks writes nothing. The tag of each leaf is the type of its element. The
carrier gives the text of each outlined cluster its carrier font and code;
a cluster it lacks is drawn without a text layer.
-}
pageStreamWithCarrier :: Digits -> Map FontRef Int -> Map ImageRef Int -> Map FormRef (Int, (Rational, Rational)) -> (LeafId -> Text) -> Map Gradient Int -> Map Text (Int, Int) -> [Content] -> (ByteString, [LeafId])
pageStreamWithCarrier digits fontNames imageNames forms tagOf shadingNames carrier contents =
  let (_, leaves, b) = go 0 [] contents
   in (BL.toStrict (B.toLazyByteString b), reverse leaves)
  where
    num = lengthIn digits
    marks = mconcat . map (markWithCarrier digits fontNames imageNames forms shadingNames carrier) . outlineSpans
    nl = B.char7 '\n'
    go !mcid acc = foldl' (\(n, ls, b) c -> let (n', ls', b') = one n ls c in (n', ls', b <> b')) (mcid, acc, mempty)
    one !n ls = \case
      Tagged _ [] -> (n, ls, mempty)
      Artifact _ [] -> (n, ls, mempty)
      Tagged l ms -> (n + 1, l : ls, "/" <> B.byteString (TE.encodeUtf8 (tagOf l)) <> " << /MCID " <> B.intDec n <> " >> BDC" <> nl <> marks ms <> "EMC" <> nl)
      Artifact k ms -> (n, ls, "/Artifact << /Type /" <> (case k of Pagination -> "Pagination"; Layout -> "Layout") <> " >> BDC" <> nl <> marks ms <> "EMC" <> nl)
      Moved m cs ->
        let (n', ls', inner) = go n ls cs
            open = case m of
              MoveBy x y -> "q 1 0 0 1 " <> num x <> " " <> num y <> " cm" <> nl
              -- as 'Turned'
              MoveTurn TurnedRight (Rect x y _ h) -> "q 0 -1 1 0 " <> num x <> " " <> num (y + h) <> " cm" <> nl
              MoveTurn TurnedLeft (Rect x y w _) -> "q 0 1 -1 0 " <> num (x + w) <> " " <> num y <> " cm" <> nl
         in (n', ls', open <> inner <> "Q" <> nl)

{- | Part of an outlined line, kept together for the PDF text layer so
a typesetter's gap cannot be inferred as a space between its clusters.
The original cluster marks remain separate before serialization.
-}
outlineSpans :: [Mark] -> [Mark]
outlineSpans = go
  where
    go [] = []
    go (OutlineCluster dir r t ms : rest) = collect dir r t [ms] rest
    go (m : rest) = m : go rest
    collect dir rect txt paths (OutlineCluster d r t ms : rest)
      | dir == d,
        T.length txt + T.length t <= 120 =
          collect dir (cover rect r) (txt <> t) (ms : paths) rest
    collect dir rect txt paths rest = OutlineCluster dir rect txt (concat (reverse paths)) : go rest
    cover (Rect x y w h) (Rect x' y' w' h') =
      let l = min x x'
          b = min y y'
       in Rect l b (max (x + w) (x' + w') - l) (max (y + h) (y' + h') - b)

{- | Keep each ToUnicode bfchar destination below Poppler's 128-byte limit.
Count UTF-16 code units so that a supplementary character stays whole.
-}
carrierChunks :: Text -> [Text]
carrierChunks = go 0 [] [] . T.unpack
  where
    go :: Int -> [Char] -> [Text] -> [Char] -> [Text]
    go _ [] chunks [] = reverse chunks
    go _ current chunks [] = reverse (T.pack (reverse current) : chunks)
    go units current chunks chars@(c : rest)
      | units + charUnits c > 60 = go 0 [] (T.pack (reverse current) : chunks) chars
      | otherwise = go (units + charUnits c) (c : current) chunks rest
    charUnits :: Char -> Int
    charUnits c = if fromEnum c > 0xffff then 2 else 1

-- | The operators of a mark, with the carrier of 'pageStreamWithCarrier'.
markWithCarrier :: Digits -> Map FontRef Int -> Map ImageRef Int -> Map FormRef (Int, (Rational, Rational)) -> Map Gradient Int -> Map Text (Int, Int) -> Mark -> B.Builder
markWithCarrier digits fontNames imageNames forms shadingNames carrier = mark
  where
    num = lengthIn digits
    ratio = ratioIn digits
    sp = B.char7 ' '
    nl = B.char7 '\n'
    fontName' f = "/F" <> B.intDec (Map.findWithDefault 0 f fontNames)
    -- glyph codes are CIDs, at most 0xFFFF (docs/adr ADR 0254)
    glyphs gs = mconcat ["1 0 0 1 " <> num x <> sp <> num y <> " Tm <" <> hex4 (fromIntegral g) <> "> Tj" <> nl | (g, x, y) <- gs]
    slice buf from to = \case
      (a, b, t) : rest ->
        foldMap (bufRun buf) (runsIn buf from a)
          <> "/Span << /ActualText "
          <> serialize (pdfTextString t)
          <> " >> BDC"
          <> nl
          <> foldMap (bufRun buf) (runsIn buf a b)
          <> "EMC"
          <> nl
          <> slice buf b to rest
      [] -> foldMap (bufRun buf) (runsIn buf from to)
    bufRun buf (r, from, to) =
      let scale = gbRunScale buf U.! r
          start = "BT " <> fontName' (FontRef (fromIntegral (gbRunFont buf U.! r))) <> sp <> bufNum (gbRunSize buf U.! r) <> " Tf"
          each matrix = foldMap (\i -> matrix <> bufNum (gbX buf U.! i) <> sp <> bufNum (gbY buf U.! i) <> " Tm <" <> hex4 (gbCode buf U.! i) <> "> Tj" <> nl) [from .. to - 1]
       in if scale == turnedRun
            then start <> nl <> each "0 -1 1 0 " <> "ET" <> nl
            else
              if scale == 1000
                then start <> nl <> each "1 0 0 1 " <> "ET" <> nl
                else "q " <> start <> sp <> ratio (toInteger scale % 10) <> " Tz" <> nl <> each "1 0 0 1 " <> "ET Q" <> nl
    bufNum = num . Sp . toInteger
    mark = \case
      GlyphRun f size gs -> "BT " <> fontName' f <> sp <> num size <> " Tf" <> nl <> glyphs gs <> "ET" <> nl
      GlyphSlice buf from to replaced -> slice buf from to replaced
      -- inside q and Q, so that the scaling does not outlive the run (golem-pdf ADR 0015)
      ScaledGlyphRun f size scale gs ->
        "q BT " <> fontName' f <> sp <> num size <> " Tf " <> ratio (toInteger scale % 10) <> " Tz" <> nl <> glyphs gs <> "ET Q" <> nl
      RotatedGlyphRun f size gs ->
        "BT " <> fontName' f <> sp <> num size <> " Tf" <> nl <> mconcat ["0 -1 1 0 " <> num x <> sp <> num y <> " Tm <" <> hex4 (fromIntegral g) <> "> Tj" <> nl | (g, x, y) <- gs] <> "ET" <> nl
      Rule (Rect x y w h) -> num x <> sp <> num y <> sp <> num w <> sp <> num h <> " re f" <> nl
      Disc x y r ->
        -- four quarters counterclockwise from the right; the control points 0.5523 of the radius away
        let k = Sp (round (toRational (unSp r) * 5523 / 10000))
         in point (x + r, y)
              <> " m"
              <> nl
              <> curve ((x + r, y + k), (x + k, y + r), (x, y + r))
              <> curve ((x - k, y + r), (x - r, y + k), (x - r, y))
              <> curve ((x - r, y - k), (x - k, y - r), (x, y - r))
              <> curve ((x + k, y - r), (x + r, y - k), (x + r, y))
              <> "f"
              <> nl
      FilledPath _ (Path []) -> mempty
      FilledPath rule p -> path p (case rule of NonZero -> "f"; EvenOdd -> "f*")
      GradientPath _ (Path []) _ -> mempty
      GradientPath rule p gradient -> shadeClipped rule (path p) gradient (shadingNames Map.! gradient)
      StrokedPath _ (Path []) -> mempty
      StrokedPath (LineStroke (Stroke w cap corner) dash phase) p ->
        num w
          <> " w"
          <> (case cap of ButtCap -> ""; RoundCap -> " 1 J"; SquareCap -> " 2 J")
          <> (case corner of MiterJoin -> ""; RoundJoin -> " 1 j"; BevelJoin -> " 2 j")
          <> (if null dash then "" else " [" <> mconcat (zipWith (\i d -> (if i == (0 :: Int) then "" else sp) <> num d) [0 ..] dash) <> "] " <> num phase <> " d")
          <> nl
          <> path p "S"
      Image i (Rect x y w h) ->
        "q " <> num w <> " 0 0 " <> num h <> sp <> num x <> sp <> num y <> " cm /Im" <> B.intDec (Map.findWithDefault 0 i imageNames) <> " Do Q" <> nl
      SetColor (Swatch c m y k) ->
        let vs = mconcat [ratio (Color.percentRatio v) <> sp | v <- [c, m, y, k]]
         in vs <> "k " <> vs <> "K" <> nl
      SetColor (BlackTint t) ->
        let vs = "0 0 0 " <> B.byteString (TE.encodeUtf8 (componentRatio t)) <> sp
         in vs <> "k " <> vs <> "K" <> nl
      SetColor (PrintSwatch (c, m, y, k) inks overprint) ->
        let graphics = "/" <> B.byteString (TE.encodeUtf8 (overprintName overprint)) <> " gs" <> nl
            cs = "/" <> B.byteString (TE.encodeUtf8 (spotSpaceName (map fst inks)))
            values = mconcat [B.byteString (TE.encodeUtf8 (componentRatio t)) <> sp | (_, t) <- inks]
            components = cs <> " cs " <> values <> "scn" <> nl <> cs <> " CS " <> values <> "SCN" <> nl
         in graphics <> if null inks then mark (SetColor (Swatch c m y k)) else components
      DeclaredPlates _ -> mempty
      -- the components in the digits of the other numbers of the content (root ADR 0431)
      SetRgbColor r g b ->
        let vs = mconcat [ratio (Color.sampleRatio v 255) <> sp | v <- [r, g, b]]
         in "/GolemSRGB cs " <> vs <> "sc /GolemSRGB CS " <> vs <> "SC" <> nl
      SetOpacity a
        | a < 1 -> "/" <> B.byteString (TE.encodeUtf8 (opacityName a)) <> " gs" <> nl
        | otherwise -> mempty
      StyledGlyphRun (RunStyle scale rotated slant stroke) f size gs ->
        let matrix
              | rotated = "0 -1 1 " <> ratio (negate slant) <> sp
              | otherwise = "1 0 " <> ratio slant <> " 1 "
         in "q BT "
              <> fontName' f
              <> sp
              <> num size
              <> " Tf"
              <> (if scale /= 1000 then sp <> ratio (toInteger scale % 10) <> " Tz" else "")
              <> (if stroke > 0 then " 2 Tr " <> num stroke <> " w" else "")
              <> nl
              <> mconcat [matrix <> num x <> sp <> num y <> " Tm <" <> hex4 (fromIntegral g) <> "> Tj" <> nl | (g, x, y) <- gs]
              <> "ET Q"
              <> nl
      TransformedGlyphRun f size stroke gs ->
        let (open, close) = if stroke > 0 then ("q BT ", "ET Q") else ("BT ", "ET")
         in open
              <> fontName' f
              <> sp
              <> num size
              <> " Tf"
              <> (if stroke > 0 then " 2 Tr " <> num stroke <> " w" else "")
              <> nl
              <> mconcat [mconcat [ratio v <> sp | v <- [a, b, c, d]] <> num x <> sp <> num y <> " Tm <" <> hex4 (fromIntegral g) <> "> Tj" <> nl | ((a, b, c, d), g, x, y) <- gs]
              <> close
              <> nl
      Saved ms -> "q" <> nl <> mconcat (map mark (outlineSpans ms)) <> "Q" <> nl
      Clipped (Rect x y w h) ms -> "q " <> num x <> sp <> num y <> sp <> num w <> sp <> num h <> " re W n" <> nl <> mconcat (map mark (outlineSpans ms)) <> "Q" <> nl
      ClippedPath p ms -> "q" <> nl <> path p "W n" <> mconcat (map mark (outlineSpans ms)) <> "Q" <> nl
      -- a /Span with the replacement text written in the stream, no tag structure (golem-driver ADR 0030)
      ConcealableGlyphs _ _ ms -> mconcat (map mark ms)
      PendingText _ ms -> mconcat (map mark ms)
      ColourGlyphBox _ _ ms -> mconcat (map mark ms)
      OutlineCluster dir rect t ms -> outlineCarrier False t dir rect t ms
      PdfKitCarrier dir rect t -> outlineCarrier True "" dir rect t []
      PdfKitFormula dir rect t ms -> outlineCarrier True t dir rect t ms
      ActualText t ms -> "/Span << /ActualText " <> serialize (pdfTextString t) <> " >> BDC" <> nl <> mconcat (map mark (outlineSpans ms)) <> "EMC" <> nl
      Translated x y ms -> "q 1 0 0 1 " <> num x <> sp <> num y <> " cm" <> nl <> mconcat (map mark (outlineSpans ms)) <> "Q" <> nl
      -- the frame's (u, v) goes to (x + v, y + h - u), or to (x + w - v, y + u)
      Turned TurnedRight (Rect x y _ h) ms -> "q 0 -1 1 0 " <> num x <> sp <> num (y + h) <> " cm" <> nl <> mconcat (map mark (outlineSpans ms)) <> "Q" <> nl
      Turned TurnedLeft (Rect x y w _) ms -> "q 0 1 -1 0 " <> num (x + w) <> sp <> num y <> " cm" <> nl <> mconcat (map mark (outlineSpans ms)) <> "Q" <> nl
      -- each edge rounded once, its width the difference of the rounded edges (ADR 0007)
      RegistrationRules rs -> "q" <> nl <> "/Reg cs 1 scn" <> nl <> mconcat (map edgeRule rs) <> "Q" <> nl
      EdgeRules rs -> mconcat (map edgeRule rs)
      Form f (Rect x y w h) ->
        let (n, sx, sy, tx, ty) = case Map.lookup f forms of
              Just (n', (fw, fh)) -> (n', factor fw w, factor fh h, exactPosition x, exactPosition y)
              Nothing -> (0, num w, num h, num x, num y)
         in "q " <> sx <> " 0 0 " <> sy <> sp <> tx <> sp <> ty <> " cm /Fm" <> B.intDec n <> " Do Q" <> nl
    outlineCarrier isolate replacement dir (Rect x y w h) t ms =
      case traverse (`Map.lookup` carrier) (carrierChunks t) of
        Nothing -> noCarrier
        Just [] -> mconcat (map mark (outlineSpans ms))
        Just codes ->
          -- Readers use the active text state at EMC to locate ActualText.
          let (matrix, originY, along, across) = case dir of
                OutlineHorizontal -> ("1 0 0 1 ", y, w, h)
                OutlineVertical -> ("0 -1 1 0 ", y + h, h, w)
              size = max 1 across
              count = length codes
              drawRun f carrierGlyphs px py spanAlong =
                "BT /Outline"
                  <> B.intDec f
                  <> sp
                  <> num size
                  <> " Tf "
                  <> ratio (200 * unSp spanAlong % (unSp size * fromIntegral (length carrierGlyphs)))
                  <> " Tz 3 Tr"
                  <> nl
                  <> matrix
                  <> num px
                  <> sp
                  <> num py
                  <> " Tm <"
                  <> mconcat [hex4 (fromIntegral code) | (_, code) <- carrierGlyphs]
                  <> "> Tj"
                  <> nl
                  <> "ET"
                  <> nl
              drawText = case codes of
                (f, _) : _
                  | all ((== f) . fst) codes -> drawRun f codes x originY along
                _ ->
                  let chunkAdvance = Sp (unSp along `div` fromIntegral count)
                      at :: Int -> Sp
                      at i = Sp (unSp along * fromIntegral i `div` fromIntegral count)
                      drawOne :: Int -> (Int, Int) -> B.Builder
                      drawOne i (f, code) = case dir of
                        OutlineHorizontal -> drawRun f [(f, code)] (x + at i) originY chunkAdvance
                        OutlineVertical -> drawRun f [(f, code)] x (originY - at i) chunkAdvance
                   in mconcat (zipWith drawOne [0 ..] codes)
           in "q"
                <> nl
                <> "/Span << /ActualText "
                <> serialize (pdfTextString replacement)
                <> " >> BDC"
                <> nl
                <> (if isolate then "q" <> nl else mempty)
                <> drawText
                <> (if isolate then "Q" <> nl else mempty)
                <> mconcat (map mark (outlineSpans ms))
                <> "EMC"
                <> nl
                <> "Q"
                <> nl
      where
        noCarrier
          | isolate && not (T.null replacement) = mark (ActualText replacement ms)
          | otherwise = mconcat (map mark (outlineSpans ms))
    factor size = B.byteString . TE.encodeUtf8 . placementFactor size . fromSp Pt
    exactPosition = lengthIn Exact
    point (x, y) = num x <> sp <> num y
    curve (a, b, c) = point a <> sp <> point b <> sp <> point c <> " c" <> nl
    segment = \case
      LineTo p -> point p <> " l" <> nl
      CurveTo a b c -> curve (a, b, c)
    {- the subpaths, each closed by h, and the operator that paints them:
    the h of the last subpath shares the line of the operator -}
    path (Path subs) op =
      let n = length subs
          sub i (SubPath start segs closed) =
            point start
              <> " m"
              <> nl
              <> mconcat (map segment segs)
              <> (if closed then "h" <> (if i == n then sp else nl) else "")
       in mconcat (zipWith sub [1 ..] subs) <> op <> nl

-- ------------------------------------------------------------------ serialization

serialize :: Obj -> B.Builder
serialize = \case
  ODict kvs -> "<<" <> mconcat [" /" <> B.byteString (TE.encodeUtf8 k) <> " " <> serialize v | (k, v) <- sortOn fst kvs] <> " >>"
  OArr xs -> "[" <> mconcat (zipWith (\i x -> (if i == (0 :: Int) then "" else " ") <> serialize x) [0 ..] xs) <> "]"
  OName n -> "/" <> B.byteString (TE.encodeUtf8 n)
  OInt i -> B.integerDec i
  OReal t -> B.byteString (TE.encodeUtf8 t)
  OStr s -> "(" <> B.byteString (escape s) <> ")"
  OHex s -> "<" <> mconcat [B.word8HexFixed w | w <- BS.unpack s] <> ">"
  ORef n -> B.intDec n <> " 0 R"
  OBool b -> if b then "true" else "false"
  ONull -> "null"
  OStream d body -> serialize (ODict (("Length", OInt (fromIntegral (BS.length body))) : d)) <> "\nstream\n" <> B.byteString body <> "\nendstream"
  where
    escape = BS.concatMap (\w -> if w `elem` [40, 41, 92] then BS.pack [92, w] else BS.singleton w)

rectObj :: Rect -> Obj
rectObj (Rect x y w h) = OArr (map (OReal . spToPt) [x, y, x + w, y + h])

utf16Hex :: Text -> Obj
utf16Hex t = OHex (BS.pack [0xFE, 0xFF] <> TE.encodeUtf16BE t)

{- | A text string: printable ASCII as a literal string, otherwise UTF-16BE
with the byte order mark, as the Title (ADR 0005).
-}
pdfTextString :: Text -> Obj
pdfTextString t
  | T.all (\c -> c >= ' ' && c <= '~') t = OStr (TE.encodeUtf8 t)
  | otherwise = utf16Hex t

{- | The entries of an output intent that name its printing condition
(golem-pdf ADR 0018, ISO 15930-7:2010 6.4.2.1): a condition of the ICC
registry has its RegistryName and the name of the condition; any other
has its identifier as OutputCondition and Info. The conditions taken as
registered are 'registeredConditions'.
-}
outputConditionEntries :: Text -> [(Text, Obj)]
outputConditionEntries condition = case lookup condition registeredConditions of
  Just name -> [("RegistryName", pdfTextString "http://www.color.org"), ("OutputCondition", pdfTextString name)]
  Nothing -> [("OutputCondition", pdfTextString condition), ("Info", pdfTextString condition)]

{- | The printing conditions the writer takes as in the ICC registry, by
reference name, with their names (golem-pdf ADR 0018): only Japan Color
2001 Coated. Each is in the list of the checker (golem-pdf ADR 0021 I4).
-}
registeredConditions :: [(Text, Text)]
registeredConditions = [("JC200103", "Japan Color 2001 Coated")]

-- | The version selected for a PDF target (root ADR 0686).
data PdfVersion = Pdf16 | Pdf17 | Pdf20
  deriving stock (Eq, Show)

{- | Writes the document: 'documentObjects', serialized, with the
compressed content streams of the pages, in their order, passed through a
function: 'parPages' computes them in parallel, 'id' in order (the tests of
docs/adr ADR 0252).
-}
writePdfWith :: ([ByteString] -> [ByteString]) -> Document -> ByteString
writePdfWith strategy = serializePdf . documentObjectsWith strategy

-- | References with the same source SHA-256 use the first referenced image.
writePdfWithImageDigests :: Map ImageRef ByteString -> Document -> ByteString
writePdfWithImageDigests digests = serializePdf . documentObjectsWithImages parPages digests

-- | Write each object directly to disk and use its file position in the cross-reference table.
writePdfFileWithImageDigests :: Map ImageRef ByteString -> Document -> FilePath -> IO ()
writePdfFileWithImageDigests digests doc = writePdfObjectsFile (documentObjectsWithImages parPages digests doc)

-- | 'writePdfWithVersion', written directly to disk as 'writePdfFileWithImageDigests'.
writePdfFileWithVersion :: PdfVersion -> ([Text], [Text]) -> Map ImageRef ByteString -> Document -> FilePath -> IO ()
writePdfFileWithVersion version people digests doc = writePdfObjectsFile (documentObjectsForVersion version people parPages digests doc)

-- | Write the objects to disk one by one, with their file positions in the cross-reference table.
writePdfObjectsFile :: PdfObjects -> FilePath -> IO ()
writePdfObjectsFile (PdfObjects version objects trailerDict) path =
  withBinaryFile path WriteMode $ \handle -> do
    B.hPutBuilder handle (pdfHeader (TE.encodeUtf8 version))
    reversedOffsets <-
      foldM
        ( \offsets (n, obj) -> do
            offset <- fromIntegral <$> hTell handle
            B.hPutBuilder handle (pdfObject n obj)
            pure (offset : offsets)
        )
        []
        (zip [1 ..] objects)
    xrefAt <- fromIntegral <$> hTell handle
    B.hPutBuilder handle (pdfEnd (reverse reversedOffsets) xrefAt trailerDict)

{- | Writes the selected PDF version. The ordered creators and contributors
supply the metadata for PDF 2.0. Colours and page boxes follow the target.
-}
writePdfWithVersion :: PdfVersion -> ([Text], [Text]) -> Map ImageRef ByteString -> Document -> ByteString
writePdfWithVersion version people digests = serializePdf . documentObjectsForVersion version people parPages digests

{- | Every element of a list sparked to weak head normal form, then each
waited for in order, and the list itself (parList rseq of the parallel
package, docs/adr ADR 0252). The value is the list: a spark only computes
it on another capability, and on a runtime without threads (golem.wasm)
'par' does nothing.
-}
parPages :: [a] -> [a]
parPages xs = foldr par () xs `pseq` foldr pseq () xs `pseq` xs

-- | The header, the objects, a classic xref table and the trailer.
serializePdf :: PdfObjects -> ByteString
serializePdf (PdfObjects version objects trailerDict) =
  let versionBytes = TE.encodeUtf8 version
      headerLen = 12 + BS.length versionBytes
      bodies = [BL.toStrict (B.toLazyByteString (pdfObject n obj)) | (n, obj) <- zip [1 ..] objects]
      offsets = scanl (+) headerLen (map BS.length bodies)
   in BL.toStrict (B.toLazyByteString (pdfHeader versionBytes <> mconcat (map B.byteString bodies) <> pdfEnd (init offsets) (last offsets) trailerDict))

pdfHeader :: ByteString -> B.Builder
pdfHeader version =
  "%PDF-" <> B.byteString version <> "\n%" <> B.word8 0xE2 <> B.word8 0xE3 <> B.word8 0xCF <> B.word8 0xD3 <> "\n"

pdfObject :: Int -> Obj -> B.Builder
pdfObject n obj = B.intDec n <> " 0 obj\n" <> serialize obj <> "\nendobj\n"

pdfEnd :: [Int] -> Int -> Obj -> B.Builder
pdfEnd offsets xrefAt trailerDict =
  "xref\n0 "
    <> B.intDec (length offsets + 1)
    <> "\n0000000000 65535 f \n"
    <> mconcat [decimal10 offset <> " 00000 n \n" | offset <- offsets]
    <> "trailer\n"
    <> serialize trailerDict
    <> "\nstartxref\n"
    <> B.intDec xrefAt
    <> "\n%%EOF\n"

{- | The objects of the document. Objects are numbered: catalog, page tree,
each page (with its content), fonts and images in order of first
reference, the annotations of the pages in order (docs/adr ADR 0182),
then the document information.
-}
documentObjects :: Document -> PdfObjects
documentObjects = documentObjectsWith parPages

{- | Print the text of a link without creating a clickable area inside the
trim box. Apply this before allocating annotation and structure objects.
-}
printLinksAsText :: Document -> Document
printLinksAsText doc
  | isJust (docPdfX doc) =
      doc
        { docPages = [p {pageAnnots = []} | p <- docPages doc],
          docStructure = asText (docStructure doc)
        }
  | otherwise = doc
  where
    asText e =
      let children = concatMap stripAnnotation (seKids e)
       in if seType e == SLink
            then e {seType = SSpan, seAttrs = filter ((/= "Golem") . atOwner) (seAttrs e), seKids = children}
            else e {seKids = children}
    stripAnnotation (KidAnnot _) = []
    stripAnnotation (KidElem e) = [KidElem (asText e)]
    stripAnnotation k = [k]

-- | 'documentObjects' with the compressed content streams of the pages passed through a function (see 'writePdfWith').
documentObjectsWith :: ([ByteString] -> [ByteString]) -> Document -> PdfObjects
documentObjectsWith strategy = documentObjectsWithImages strategy Map.empty

{- | The document whose pages are written, and those pages: the links of a
PDF/X printed as text, the swatches of the PDF for the screen in sRGB (root
ADR 0431), the glyphs of the vertical fonts at their own position vectors
(golem-pdf ADR 0019).
-}
writtenPages :: Document -> (Document, [Page])
writtenPages = writtenPagesFor True

{- | 'writtenPages', printing the links as text only when asked: PDF 2.0
keeps its links (root ADR 0686).
-}
writtenPagesFor :: Bool -> Document -> (Document, [Page])
writtenPagesFor printLinks input =
  let doc = (if printLinks then printLinksAsText else id) input
      aligned = map (alignVerticalGlyphs (verticalShifts (docFonts doc)))
   in (doc, [p {pageContent = (if docScreen doc then map screenContent else id) (aligned (pageContent p))} | p <- docPages doc])

{- | The images of written pages in the order of their XObjects, and the
number of the XObject of each image and of each image drawn: an image whose
digest is that of an earlier one is drawn with the XObject of the earlier.
-}
imageNumbering :: Map ImageRef ByteString -> [Page] -> ([ImageRef], Map ImageRef Int, Map ImageRef Int)
imageNumbering imageDigests pages = imageNumberingOf imageDigests [i | p <- pages, m <- concatMap contentMarks (pageContent p), i <- markImages m]

-- | 'imageNumbering' of the images drawn, in order.
imageNumberingOf :: Map ImageRef ByteString -> [ImageRef] -> ([ImageRef], Map ImageRef Int, Map ImageRef Int)
imageNumberingOf imageDigests drawnImages =
  let imageRefs = nub drawnImages
      canonical seen i = case Map.lookup i imageDigests of
        Nothing -> (seen, i)
        Just digest
          | Just first <- Map.lookup digest seen -> (seen, first)
          | otherwise -> (Map.insert digest i seen, i)
      imageAliases = snd (mapAccumL canonical Map.empty imageRefs)
      imageOrder = nub imageAliases
      imageNames = Map.fromList (zip imageOrder [1 ..])
   in (imageOrder, imageNames, Map.fromList (zip imageRefs (map (imageNames Map.!) imageAliases)))

{- | The name of the XObject resource each image of a document is drawn with,
as 'documentObjectsWithImages' writes it with the same digests: @Im@ and a
number (root ADR 0644).
-}
imageResourceNames :: Map ImageRef ByteString -> Document -> Map ImageRef Text
imageResourceNames imageDigests input =
  let (_, _, byRef) = imageNumbering imageDigests (snd (writtenPages input))
   in Map.map (\n -> "Im" <> T.pack (show n)) byRef

-- | The images a mark draws, in order.
markImages :: Mark -> [ImageRef]
markImages = \case
  Image i _ -> [i]
  Saved ms -> concatMap markImages ms
  Clipped _ ms -> concatMap markImages ms
  ClippedPath _ ms -> concatMap markImages ms
  ConcealableGlyphs _ _ ms -> concatMap markImages ms
  PendingText _ ms -> concatMap markImages ms
  ColourGlyphBox _ _ ms -> concatMap markImages ms
  ActualText _ ms -> concatMap markImages ms
  OutlineCluster _ _ _ ms -> concatMap markImages ms
  PdfKitFormula _ _ _ ms -> concatMap markImages ms
  Translated _ _ ms -> concatMap markImages ms
  Turned _ _ ms -> concatMap markImages ms
  _ -> []

documentObjectsWithImages :: ([ByteString] -> [ByteString]) -> Map ImageRef ByteString -> Document -> PdfObjects
documentObjectsWithImages strategy imageDigests doc =
  documentObjectsForVersion (if docScreen doc then Pdf17 else Pdf16) ([], []) strategy imageDigests doc

documentObjectsForVersion :: PdfVersion -> ([Text], [Text]) -> ([ByteString] -> [ByteString]) -> Map ImageRef ByteString -> Document -> PdfObjects
documentObjectsForVersion = documentObjectsIn Written

{- | The objects of a document with every length of its pages exact, not
rounded to the four decimals of the PDF written: for measuring what the
pages paint in sp (root ADR 0838), never written.
-}
exactObjects :: Document -> PdfObjects
exactObjects doc = documentObjectsIn Exact (if docScreen doc then Pdf17 else Pdf16) ([], []) parPages Map.empty doc

{- | The font behind each name of the font resources of the pages, as
'documentObjects' and 'exactObjects' write them.
-}
fontResourceNames :: Document -> Map Text FontRef
fontResourceNames input = Map.fromList [("F" <> tshow n, f) | (n, f) <- zip [1 :: Int ..] (fontsInOrder (snd (writtenPages input)))]

fontsInOrder :: [Page] -> [FontRef]
fontsInOrder pages = nub [f | p <- pages, m <- concatMap contentMarks (pageContent p), f <- fontsOf m]

-- | The fonts a mark draws with, in order.
fontsOf :: Mark -> [FontRef]
fontsOf = \case
  GlyphSlice buf from to _ -> [FontRef (fromIntegral (gbRunFont buf U.! r)) | (r, _, _) <- runsIn buf from to]
  GlyphRun f _ _ -> [f]
  ScaledGlyphRun f _ _ _ -> [f]
  RotatedGlyphRun f _ _ -> [f]
  StyledGlyphRun _ f _ _ -> [f]
  TransformedGlyphRun f _ _ _ -> [f]
  Saved ms -> concatMap fontsOf ms
  Clipped _ ms -> concatMap fontsOf ms
  ClippedPath _ ms -> concatMap fontsOf ms
  ConcealableGlyphs _ _ ms -> concatMap fontsOf ms
  PendingText _ ms -> concatMap fontsOf ms
  ColourGlyphBox _ _ ms -> concatMap fontsOf ms
  ActualText _ ms -> concatMap fontsOf ms
  OutlineCluster _ _ _ ms -> concatMap fontsOf ms
  PdfKitFormula _ _ _ ms -> concatMap fontsOf ms
  Translated _ _ ms -> concatMap fontsOf ms
  Turned _ _ ms -> concatMap fontsOf ms
  _ -> []

-- | The texts of the carrier fonts that content draws, in order.
contentOutlineTexts :: Content -> [Text]
contentOutlineTexts = \case
  Tagged _ ms -> markOutlineTexts ms
  Artifact _ ms -> markOutlineTexts ms
  Moved _ cs -> concatMap contentOutlineTexts cs

markOutlineTexts :: [Mark] -> [Text]
markOutlineTexts = concatMap outlineTexts . outlineSpans

outlineTexts :: Mark -> [Text]
outlineTexts = \case
  OutlineCluster _ _ t _ -> carrierChunks t
  PdfKitCarrier _ _ t -> carrierChunks t
  PdfKitFormula _ _ t ms -> carrierChunks t <> markOutlineTexts ms
  Saved ms -> markOutlineTexts ms
  Clipped _ ms -> markOutlineTexts ms
  ClippedPath _ ms -> markOutlineTexts ms
  ActualText _ ms -> markOutlineTexts ms
  ColourGlyphBox _ _ ms -> markOutlineTexts ms
  Translated _ _ ms -> markOutlineTexts ms
  Turned _ _ ms -> markOutlineTexts ms
  _ -> []

-- | The Form XObjects a mark draws and where, in order.
formsOf :: Mark -> [(FormRef, Rect)]
formsOf = \case
  Form f r -> [(f, r)]
  Saved ms -> concatMap formsOf ms
  Clipped _ ms -> concatMap formsOf ms
  ClippedPath _ ms -> concatMap formsOf ms
  ConcealableGlyphs _ _ ms -> concatMap formsOf ms
  PendingText _ ms -> concatMap formsOf ms
  ColourGlyphBox _ _ ms -> concatMap formsOf ms
  ActualText _ ms -> concatMap formsOf ms
  OutlineCluster _ _ _ ms -> concatMap formsOf ms
  PdfKitFormula _ _ _ ms -> concatMap formsOf ms
  Translated _ _ ms -> concatMap formsOf ms
  Turned _ _ ms -> concatMap formsOf ms
  _ -> []

{- | The state that a PDF leaves, evaluated, so that it holds neither the
document nor the state before it.
-}
streamsState :: [PageWritten] -> Map (Int, ByteString) ByteString -> Map (Int, ByteString) ByteString -> StreamsKept
streamsState written flates digests = foldr (seq . whole) () written `seq` StreamsKept (Map.fromList (zip [0 ..] written)) flates digests
  where
    whole page = forceKey (pwSource page) `seq` forceScan (pwScan page) `seq` rnf (pwLeaves page) `seq` rnf (pwLook page)

-- | An object and all it refers to, each once, with references by their places among them.
reachable :: IntMap Obj -> Int -> [Obj]
reachable objects start = map (renumber (`IntMap.lookup` places)) found
  where
    places = IntMap.fromList (zip order [1 ..])
    found = mapMaybe (`IntMap.lookup` objects) order
    order = go IntSet.empty [start]
    go seen = \case
      [] -> []
      n : rest
        | IntSet.member n seen -> go seen rest
        | otherwise -> n : go (IntSet.insert n seen) (foldMap objectRefs (IntMap.lookup n objects) <> rest)

objectRefs :: Obj -> [Int]
objectRefs = \case
  ORef n -> [n]
  ODict kvs -> concatMap (objectRefs . snd) kvs
  OStream kvs _ -> concatMap (objectRefs . snd) kvs
  OArr xs -> concatMap objectRefs xs
  _ -> []

-- | The hash of objects with their streams by the function.
hashObjects :: (ByteString -> ByteString) -> [Obj] -> ByteString
hashObjects streamHash objects = sha256 (BL.toStrict (B.toLazyByteString (mconcat (zipWith one [1 ..] objects))))
  where
    one n =
      pdfObject n . \case
        OStream kvs raw -> OStream kvs (streamHash raw)
        obj -> obj

-- | What is compressed of a font, of an image and of a Form XObject.
fontStreams :: Font -> [ByteString]
fontStreams f = [case fontProgram f of CffProgram b -> b; TrueTypeProgram b -> b, toUnicodeCMap (fontToUnicode f)]

imageStreams :: ImageData -> [ByteString]
imageStreams img = maybeToList (imgIcc img) <> [imgData img | not (imgDct img)] <> [alphaSamples a | Just a <- [imgAlpha img]]

formStream :: FormContent -> ByteString
formStream = \case
  DrawnForm d -> drawingContent d
  ImportedForm ip -> ipContent ip

-- | A page's content as the objects are numbered from it: the PDF for the screen has the swatches of its own.
data PageSource = PageSource {srcScreen :: !Bool, srcContent :: ![Content]}
  deriving stock (Generic)
  deriving anyclass (SameKey)

-- | What the objects of a document are numbered from, of one page: each in the order of the page.
data PageScan = PageScan
  { scFonts :: [FontRef],
    scImages :: [ImageRef],
    scForms :: [(FormRef, Rect)],
    scOutlineTexts :: [Text],
    scPlates :: PlateUses,
    scLeaves :: [LeafId],
    scShades :: Map Gradient Int,
    scOpacities :: [(Text, Obj)],
    scRegistration :: Bool,
    scRgb :: Bool
  }

scanPage :: PageSource -> PageScan
scanPage (PageSource screen content) =
  let written = if screen then map screenContent content else content
      marks = concatMap contentMarks written
   in PageScan
        { scFonts = nub (concatMap fontsOf marks),
          scImages = nub (concatMap markImages marks),
          scForms = concatMap formsOf marks,
          scOutlineTexts = concatMap contentOutlineTexts written,
          scPlates = foldMap plateUses marks,
          scLeaves = contentLeaves written,
          scShades = gradientNames (concatMap markGradients marks),
          scOpacities = opacityStates (concatMap markOpacities marks),
          scRegistration = any usesRegistration marks,
          scRgb = any usesRgb marks
        }

-- | Evaluates a scan, so that it does not hold the page.
forceScan :: PageScan -> ()
forceScan (PageScan fonts images forms texts plates leaves shades opacities registration rgb) =
  rnf (fonts, images, map fst forms)
    `seq` foldr (seq . snd) () forms
    `seq` rnf (texts, leaves)
    `seq` forceKey plates
    `seq` forceKey shades
    `seq` forceKey opacities
    `seq` rnf (registration, rgb)

{- | All that the content stream of a page is written from: the page, and of
the document the numbers of what the page draws, the text of its carrier
fonts, the tags of its leaves and the glyphs to move of its vertical fonts.
-}
data StreamSource = StreamSource
  { ssDigits :: !Digits,
    ssPage :: !PageSource,
    ssFonts :: ![(FontRef, Int)],
    ssImages :: ![(ImageRef, Int)],
    ssForms :: ![(FormRef, (Int, (Rational, Rational)))],
    ssCarrier :: ![(Text, (Int, Int))],
    ssShades :: !(Map Gradient Int),
    ssTags :: ![(LeafId, Text)],
    ssShifts :: ![(FontRef, Map GlyphId (Rational, Rational))]
  }
  deriving stock (Generic)
  deriving anyclass (SameKey)

-- | The content stream of a page, not compressed, and its leaves by their numbers in it.
streamOf :: StreamSource -> (ByteString, [LeafId])
streamOf (StreamSource digits (PageSource screen content) fonts images forms carrier shades tags shifts) =
  pageStreamWithCarrier digits (Map.fromList fonts) (Map.fromList images) (Map.fromList forms) (\leaf -> Map.findWithDefault "" leaf tagOf) shades (Map.fromList carrier) written
  where
    tagOf = Map.fromList tags
    written = map ((if screen then screenContent else id) . alignVerticalGlyphs (Map.fromList shifts)) content

-- | A page as it was written: what it was written from, its scan, and its stream, compressed.
data PageWritten = PageWritten
  { pwSource :: !StreamSource,
    pwScan :: !PageScan,
    pwStream :: !ByteString,
    pwLeaves :: ![LeafId],
    -- | 'lookOf' of it
    pwLook :: ByteString
  }

{- | What writing a PDF leaves for the next PDF of the same book (root ADR
0896): the pages by their places, what else was compressed by its bytes
before, and the hashes of the streams of the images and the forms by the
streams. Bytes are told apart first by how many they are.
-}
data StreamsKept = StreamsKept !(Map Int PageWritten) !(Map (Int, ByteString) ByteString) !(Map (Int, ByteString) ByteString)

{- | What the pages of a PDF look like, in hashes to compare with those of
another PDF of the same book (root ADR 0897): one of what all pages are
drawn with, the version, the output intent and the plates, and the pages.
-}
data DocumentLook = DocumentLook {dlWhole :: !ByteString, dlPages :: ![PageLook]}

{- | A page: the hash of its boxes and of what it draws, in which the fonts
and the images have numbers of the page alone; the fonts by these numbers;
and for each image and form, the hash of its object and of all it refers to.
-}
data PageLook = PageLook {plDrawn :: !ByteString, plFonts :: ![FontRef], plObjects :: ![ByteString]}

{- | The hash of what a page draws. What changes no pixel is not in it: the
text of glyphs, the structure tree, and the numbers of the document.
-}
lookOf :: StreamSource -> PageScan -> ByteString
lookOf source scan = sha256 (TE.encodeUtf8 (tshow (Map.toAscList (ssShades source))) <> fst (streamOf bare))
  where
    bare =
      source
        { ssPage = (ssPage source) {srcContent = map inked (srcContent (ssPage source))},
          ssFonts = zip (scFonts scan) [1 ..],
          ssImages = [(i, place n imagesHere) | (i, n) <- ssImages source],
          ssForms = [(f, (place n formsHere, size)) | (f, (n, size)) <- ssForms source],
          ssCarrier = [],
          ssTags = []
        }
    imagesHere = nub (map snd (ssImages source))
    formsHere = map (fst . snd) (ssForms source)
    place n here = length (takeWhile (/= n) here) + 1

-- | Content without the text that is not drawn and the leaves of the structure tree.
inked :: Content -> Content
inked = \case
  Tagged _ ms -> Artifact Layout (concatMap inkedMark ms)
  Artifact _ ms -> Artifact Layout (concatMap inkedMark ms)
  Moved m cs -> Moved m (map inked cs)

inkedMark :: Mark -> [Mark]
inkedMark = \case
  GlyphSlice buf from to _ -> [GlyphSlice buf from to []]
  ActualText _ ms -> concatMap inkedMark ms
  PendingText _ ms -> concatMap inkedMark ms
  OutlineCluster _ _ _ ms -> concatMap inkedMark ms
  PdfKitCarrier {} -> []
  PdfKitFormula _ _ _ ms -> concatMap inkedMark ms
  m -> let (ms, whole) = marksWithin m in if null ms then [m] else [whole (concatMap inkedMark ms)]

{- | 'writePdfWithVersion' of a process that may stay: the pages that are
written the same as in the state, and the streams of the same bytes, are
taken from it.
-}
writePdfReusing :: Reuse StreamsKept -> PdfVersion -> ([Text], [Text]) -> Map ImageRef ByteString -> Document -> (ByteString, DocumentLook, Maybe StreamsKept)
writePdfReusing reuse version people digests doc = (serializePdf objects, look, after)
  where
    (objects, look, after) = objectsReusing reuse Written version people parPages digests doc

documentObjectsIn :: Digits -> PdfVersion -> ([Text], [Text]) -> ([ByteString] -> [ByteString]) -> Map ImageRef ByteString -> Document -> PdfObjects
documentObjectsIn digits version people strategy imageDigests doc = objects
  where
    (objects, _, _) = objectsReusing FromScratch digits version people strategy imageDigests doc

objectsReusing :: Reuse StreamsKept -> Digits -> PdfVersion -> ([Text], [Text]) -> ([ByteString] -> [ByteString]) -> Map ImageRef ByteString -> Document -> (PdfObjects, DocumentLook, Maybe StreamsKept)
objectsReusing reuse digits version people strategy imageDigests input =
  let isPdf20 = version == Pdf20
      doc = (if isPdf20 then id else printLinksAsText) input
      pages = docPages doc
      (pagesBefore, flatesBefore, digestsBefore) = case stateBefore reuse of
        Just (StreamsKept writtenBefore flated digested) -> (writtenBefore, flated, digested)
        Nothing -> (Map.empty, Map.empty, Map.empty)
      -- what each page has, read once, and not again of a page that is the same
      (sources, scans) =
        unzip
          [ case Map.lookup i pagesBefore of
              Just old | sameKey (ssPage (pwSource old)) source -> (ssPage (pwSource old), pwScan old)
              _ -> (source, scanPage source)
          | (i, p) <- zip [0 :: Int ..] pages,
            let source = PageSource (docScreen doc) (pageContent p)
          ]
      fontOrder = nub (concatMap scFonts scans)
      (imageOrder, imageNames, imageNamesByRef) = imageNumberingOf imageDigests (concatMap scImages scans)
      fontNames = Map.fromList (zip fontOrder [1 ..])
      formPlacements = concatMap scForms scans
      formOrder = filter (`Map.member` docForms doc) (nub (map fst formPlacements))
      formExtents = Map.fromListWith (\(a, b) (c, d) -> (max a c, max b d)) [(f, (abs (fromSp Pt w), abs (fromSp Pt h))) | (f, Rect _ _ w h) <- formPlacements]
      formNames = Map.fromList [(f, (n, formSize rotation box)) | ((f, _, rotation, box), n) <- zip forms [1 ..]]
      nPages = length pages
      pageObj i = 3 + 2 * i
      afterPages = 3 + 2 * nPages
      fontObjs = 5 -- Type0, CIDFont, descriptor, program, ToUnicode
      fontBase = Map.fromList (zip fontOrder [afterPages, afterPages + fontObjs ..])
      carrierStart = afterPages + fontObjs * length fontOrder
      outlineGroups = chunksOf 65535 (Map.keys (Map.fromList [(t, ()) | scan <- scans, t <- scOutlineTexts scan]))
      carrierGroups = [(n, zip [1 ..] ts) | (n, ts) <- zip [1 ..] outlineGroups]
      carrier = Map.fromList [(t, (n, c)) | (n, entries) <- carrierGroups, (c, t) <- entries]
      carrierBase n = carrierStart + (fontObjs + 1) * (n - 1)
      afterFonts = carrierStart + (fontObjs + 1) * length carrierGroups
      imageSizes = [(i, imageObjCount i) | i <- imageOrder]
      imageBase = Map.fromList (zip imageOrder (scanl (+) afterFonts (map snd imageSizes)))
      afterImages0 = afterFonts + sum (map snd imageSizes)
      forms =
        [ (f, fc, rotation, renderBox rotation (formExtents Map.! f) box)
        | f <- formOrder,
          Just fc <- [Map.lookup f (docForms doc)],
          let (rotation, box) = case fc of
                DrawnForm d -> let (w, h) = drSize d in (0, (0, 0, w, h))
                ImportedForm ip -> (ipRotate ip, ipBox ip)
        ]
      -- one sRGB profile for images without a profile, PDF figures and drawings (ADR 0009)
      needSrgb =
        any defaultSrgb [img | i <- imageOrder, Just img <- [imageOf i]]
          || any (\case (_, DrawnForm _, _, _) -> True; (_, ImportedForm ip, _, _) -> any ((== 0) . fst) (ipObjects ip)) forms
          || screenRgb
      srgbRef = afterImages0
      srgbObjs = [OStream [("N", OInt 3), ("Filter", OName "FlateDecode")] (flateKept srgbProfile) | needSrgb]
      -- the Form XObjects of PDF figures and drawings, each followed by the objects it brings that are not yet written (ADR 0008)
      (formBase, formObjsAll, afterImages) = formObjects flateKept srgbRef plateSpaces (afterImages0 + length srgbObjs) forms
      {- PDF/X-4: the output profile and the XMP metadata come last before
      the information dictionary; PDF/A adds its output intent on the same
      profile, and PDF/UA alone writes XMP too (docs/adr ADR 0183) -}
      packet = if isPdf20 then xmpPacket20 people else xmpPacket (docPdfX doc) (docPdfUa doc)
      xmp = OStream [("Type", OName "Metadata"), ("Subtype", OName "XML")] (packet (docTitle doc) (docProducer doc) (docDate doc) (docId doc) (docInstanceId doc))
      metadataOnly = ([xmp], [("Metadata", ORef afterImages)])
      (xObjs, xCatalog)
        | isPdf20 = metadataOnly
        | otherwise = case (docPdfX doc, docPdfUa doc) of
            (Nothing, Nothing) -> ([], [])
            (Nothing, Just _) -> metadataOnly
            (Just px, _) ->
              let intent s' =
                    ODict
                      ( [ ("Type", OName "OutputIntent"),
                          ("S", OName s'),
                          ("OutputConditionIdentifier", pdfTextString (pxCondition px))
                        ]
                          <> outputConditionEntries (pxCondition px)
                          <> [("DestOutputProfile", ORef afterImages)]
                      )
               in ( [OStream [("N", OInt 4), ("Filter", OName "FlateDecode")] (flateKept (pxProfile px)), xmp],
                    [ ("OutputIntents", OArr (intent "GTS_PDFX" : [intent "GTS_PDFA1" | Just _ <- [pxPdfA px]])),
                      ("Metadata", ORef (afterImages + 1))
                    ]
                  )
      -- the annotations of each page, the pages in order (docs/adr ADR 0182)
      plateBase = afterImages + length xObjs
      (plateSpaces, plateObjects, overprintStates) = plateResources plateBase (foldMap scPlates scans <> PlateUses [] [inks | i <- imageOrder, Just ImageData {imgColor = CsInks inks _} <- [imageOf i]] [] [] <> mconcat [drawingPlates d | (_, DrawnForm d, _, _) <- forms])
      annotBase = plateBase + length plateObjects
      annotNums = drop 1 (scanl (+) annotBase (map (length . pageAnnots) pages))
      annotRefs = [[ORef n | n <- take (length (pageAnnots p)) [from ..]] | (p, from) <- zip pages (annotBase : annotNums)]
      -- each annotation with its object, its page and its key in the ParentTree after the pages (docs/adr ADR 0183)
      annotPlaces = [(n, pg, nPages + k, a) | (k, (n, (pg, a))) <- zip [0 ..] (zip [annotBase ..] [(pg, a) | (pg, p) <- zip [0 ..] pages, a <- pageAnnots p])]
      annotObjs = [annotationObject pageObj (if isJust (annotLink a) then Just key else Nothing) a | (_, _, key, a) <- annotPlaces]
      -- the outline after the annotations, before the structure tree (docs/adr/0267)
      outlineBase = annotBase + length annotObjs
      outlineObjs = outlineObjects pageObj outlineBase (docOutline doc)
      -- the structure tree after the objects of the pages, before the information dictionary (docs/adr ADR 0183)
      structBase = outlineBase + length outlineObjs
      (tree, tagOf) = withOrphans (docStructure doc) (concatMap scLeaves scans)
      pagesWithShadings = [(p, scShades scan, scOpacities scan) | (p, scan) <- zip pages scans]
      shifts = verticalShifts (docFonts doc)
      -- each page drawn, written and compressed on its own, in parallel by 'parPages' (docs/adr ADR 0252)
      written = zipWith3 writePage [0 :: Int ..] sources scans
      writePage i source scan =
        let now =
              StreamSource
                { ssDigits = digits,
                  ssPage = source,
                  ssFonts = named fontNames (scFonts scan),
                  ssImages = named imageNamesByRef (scImages scan),
                  ssForms = named formNames (nub (map fst (scForms scan))),
                  ssCarrier = named carrier (scOutlineTexts scan),
                  ssShades = scShades scan,
                  ssTags = [(leaf, tagOf leaf) | leaf <- scLeaves scan],
                  ssShifts = named shifts (scFonts scan)
                }
            (stream, leaves) = streamOf now
         in case Map.lookup i pagesBefore of
              Just old | sameKey (pwSource old) now -> old
              _ -> PageWritten now scan (flate stream) leaves (lookOf now scan)
      named :: (Ord k) => Map k a -> [k] -> [(k, a)]
      named names ks = [(k, a) | k <- ks, Just a <- [Map.lookup k names]]
      compressed = strategy (map pwStream written)
      structObjs = structureObjects structBase pageObj tree (map pwLeaves written) [(n, pg, key, aid) | (n, pg, key, a) <- annotPlaces, Just aid <- [annotLink a]]
      infoObj = structBase + length structObjs
      imageObjCount i = case imageOf i of
        Just img -> 1 + maybe 0 (const 1) (imgIcc img) + maybe 0 (const 1) (imgAlpha img)
        Nothing -> 1
      commonResources =
        [ ("Font", ODict ([("F" <> tshow n, ORef (fontBase Map.! f)) | (f, n) <- Map.toList fontNames] <> [("Outline" <> tshow n, ORef (carrierBase n)) | (n, _) <- carrierGroups]))
        | not (null fontOrder && null carrierGroups)
        ]
          <> [ ( "XObject",
                 ODict
                   ( [("Im" <> tshow n, ORef (imageBase Map.! i)) | (i, n) <- Map.toList imageNames]
                       <> [("Fm" <> tshow n, ORef (formBase Map.! f)) | (f, (n, _)) <- Map.toList formNames]
                   )
               )
             | not (null imageOrder && null formOrder)
             ]
          <> [("ColorSpace", ODict spaces) | not (null spaces)]
      spaces =
        [("Reg", registrationColorSpace) | any scRegistration scans]
          <> [("GolemSRGB", OArr [OName "ICCBased", ORef srgbRef]) | screenRgb]
          <> [(spotSpaceName inks, space) | (inks, space) <- plateSpaces]
      resources shades opStates =
        let extStates = overprintStates <> opStates
         in ODict (commonResources <> [("ExtGState", ODict extStates) | not (null extStates)] <> gradientResources (OArr [OName "ICCBased", ORef srgbRef]) plateSpaces shades)
      -- the language of the book and its title shown by viewers, in every PDF (docs/adr ADR 0183)
      catalog =
        ODict
          ( [ ("Type", OName "Catalog"),
              ("Pages", ORef 2),
              ("Lang", pdfTextString (docLang doc)),
              ("ViewerPreferences", ODict [("DisplayDocTitle", OBool True)]),
              ("MarkInfo", ODict [("Marked", OBool True)]),
              ("StructTreeRoot", ORef structBase)
            ]
              -- the page labels of a book whose labels are not its places (docs/adr/0260)
              <> [("PageLabels", pageLabelsTree (docPageLabels doc)) | not (null (docPageLabels doc))]
              -- the outline, and the panel of it open, when the book has one (docs/adr/0267)
              <> concat [[("Outlines", ORef outlineBase), ("PageMode", OName "UseOutlines")] | not (null (docOutline doc))]
              <> xCatalog
          )
      pageTree = ODict [("Type", OName "Pages"), ("Kids", OArr [ORef (pageObj i) | i <- [0 .. nPages - 1]]), ("Count", OInt (fromIntegral nPages))]
      pageObjs =
        concat
          [ [ ODict
                ( [ ("Type", OName "Page"),
                    ("Parent", ORef 2),
                    ("MediaBox", rectObj (pageMediaBox p)),
                    ("Resources", resources shades opStates),
                    ("Contents", ORef (pageObj i + 1)),
                    ("StructParents", OInt (fromIntegral i))
                  ]
                    -- the PDF for the screen has the trimmed page alone (root ADR 0431)
                    <> concat [[("TrimBox", rectObj (pageTrimBox p)), ("BleedBox", rectObj (pageBleedBox p))] | not (docScreen doc)]
                )
                `withAnnots` refs,
              OStream [("Filter", OName "FlateDecode")] stream
            ]
          | (i, (p, shades, opStates), (refs, stream)) <- zip3 [0 ..] pagesWithShadings (zip annotRefs compressed)
          ]
      -- the annotations of a page, in the order of the structure tree (/Tabs /S, docs/adr ADR 0183)
      withAnnots (ODict kvs) refs = ODict (kvs <> [("Annots", OArr refs) | not (null refs)] <> [("Tabs", OName "S") | not (null refs)])
      withAnnots o _ = o
      fontObjsAll = concat [fontObjects flateKept (fontBase Map.! f) (docFonts doc Map.! f) | f <- fontOrder, Map.member f (docFonts doc)]
      carrierObjsAll = concat [carrierFontObjects (carrierBase n) entries | (n, entries) <- carrierGroups]
      imageObjsAll = concat [imageObjects flateKept srgbRef (`lookup` plateSpaces) (imageBase Map.! i) img | i <- imageOrder, Just img <- [imageOf i]]
      imageOf = \case
        GlyphImageRef _ img -> Just img
        i -> Map.lookup i (docImages doc)
      info =
        ODict
          [ ("Title", utf16Hex (docTitle doc)),
            ("CreationDate", OStr (pdfDate (docDate doc))),
            ("ModDate", OStr (pdfDate (docDate doc))),
            ("Producer", pdfTextString (docProducer doc))
          ]
          `addInfo` [("Trapped", OName "False"), ("GTS_PDFXVersion", OStr "PDF/X-4")]
      addInfo (ODict kvs) extra = ODict (kvs <> (if isJust (docPdfX doc) then extra else []))
      addInfo o _ = o
      objects = [catalog, pageTree] <> pageObjs <> fontObjsAll <> carrierObjsAll <> imageObjsAll <> srgbObjs <> formObjsAll <> xObjs <> plateObjects <> annotObjs <> outlineObjs <> structObjs <> [info | not isPdf20]
      size = length objects + 1
      screenRgb = any scRgb scans
      -- what is compressed beside the pages, by its bytes before; made only for a process that stays
      flates = case reuse of
        FromScratch -> Map.empty
        Resident _ ->
          Map.fromList
            [ (key, fromMaybe (flate raw) (Map.lookup key flatesBefore))
            | raw <- [srgbProfile | needSrgb] <> [pxProfile px | Just px <- [docPdfX doc]] <> concat [fontStreams f | r <- fontOrder, Just f <- [Map.lookup r (docFonts doc)]] <> concat [imageStreams img | i <- imageOrder, Just img <- [imageOf i]] <> [formStream fc | (_, fc, _, _) <- forms],
              let key = (BS.length raw, raw)
            ]
      -- the objects of each image and form, with all they refer to, and the hashes of their streams
      numbered = IntMap.fromDistinctAscList (zip [1 ..] objects)
      drawnObjects = Map.fromList [(n, reachable numbered n) | n <- Map.elems imageBase <> Map.elems formBase]
      streamHashes = Map.fromList [(key, fromMaybe (sha256 raw) (Map.lookup key digestsBefore)) | os <- Map.elems drawnObjects, OStream _ raw <- os, let key = (BS.length raw, raw)]
      objectHashes = Map.map (hashObjects (\raw -> fromMaybe (sha256 raw) (Map.lookup (BS.length raw, raw) streamHashes))) drawnObjects
      imageObject = Map.fromList [(n, imageBase Map.! i) | (i, n) <- Map.toList imageNames]
      look =
        DocumentLook
          { dlWhole = sha256 (TE.encodeUtf8 (tshow (version, (\px -> (pxProfile px, pxCondition px, pxPdfA px)) <$> docPdfX doc, docScreen doc)) <> hashObjects id (concatMap (reachable numbered) [plateBase .. plateBase + length plateObjects - 1])),
            dlPages =
              [ PageLook
                  (sha256 (TE.encodeUtf8 (tshow (pageMediaBox p, pageTrimBox p, pageBleedBox p)) <> pwLook page))
                  (scFonts (pwScan page))
                  (map (objectHashes Map.!) ([imageObject Map.! n | n <- nub (map snd (ssImages (pwSource page)))] <> [formBase Map.! f | (f, _) <- ssForms (pwSource page)]))
              | (p, page) <- zip pages written
              ]
          }
      flateKept raw = fromMaybe (flate raw) (Map.lookup (BS.length raw, raw) flates)
   in ( PdfObjects
          (case version of Pdf16 -> "1.6"; Pdf17 -> "1.7"; Pdf20 -> "2.0")
          objects
          ( ODict
              ( [("Size", OInt (fromIntegral size)), ("Root", ORef 1)]
                  <> [("Info", ORef infoObj) | not isPdf20]
                  <> [("ID", OArr [OHex (if isPdf20 then docInstanceId doc else docId doc), OHex (docInstanceId doc)])]
              )
          ),
        look,
        streamsState written flates streamHashes <$ stateAfter reuse ()
      )
  where
    chunksOf _ [] = []
    chunksOf n xs = take n xs : chunksOf n (drop n xs)

-- | The leaves of tagged content, in order.
contentLeaves :: [Content] -> [LeafId]
contentLeaves = concatMap $ \case
  Tagged l (_ : _) -> [l]
  Tagged _ [] -> []
  Artifact _ _ -> []
  Moved _ cs -> contentLeaves cs

{- | The leaves drawn that the structure tree does not have (orphans), in
the order first drawn, each once (docs/adr ADR 0216). golem reports any
as G07107 and writes no PDF, unless --force-print G07107 passes it (root ADR 0798).
-}
orphanLeaves :: StructElem -> [LeafId] -> [LeafId]
orphanLeaves root drawn =
  let known = Map.fromList (leafParents root)
   in nub [l | l <- drawn, Map.notMember l known]

{- | The structure tree with the leaves the pages draw but the tree does
not have, each a P at the end of the root in the order first drawn, and
the type of the element of each leaf: the tag of its marked content
(docs/adr ADR 0183). golem writes a PDF with orphans only when
--force-print G07107 passes them (docs/adr ADR 0216, root ADR 0798).
-}
withOrphans :: StructElem -> [LeafId] -> (StructElem, LeafId -> Text)
withOrphans root drawn =
  let tree = root {seKids = seKids root <> [KidElem (structElem SP [KidLeaf l]) | l <- orphanLeaves root drawn]}
      types = Map.fromList (leafParents tree)
   in (tree, \l -> structTypeName (Map.findWithDefault SP l types))

-- | Each leaf of a tree with the type of its element.
leafParents :: StructElem -> [(LeafId, StructType)]
leafParents e = [(l, seType e) | KidLeaf l <- seKids e] <> concat [leafParents c | KidElem c <- seKids e]

{- | The objects of the structure tree from object @base@ (docs/adr ADR
0183): the StructTreeRoot, then each element in preorder. The leaves of
each page by MCID give the ParentTree, keyed by the page's StructParents
(its index); a leaf on several pages, or on another page than its
element's Pg, is an MCR. The IDs of the elements are in the IDTree.
-}
structureObjects :: Int -> (Int -> Int) -> StructElem -> [[LeafId]] -> [(Int, Int, Int, AnnotId)] -> [Obj]
structureObjects base pageObj root pageLeaves annots =
  let numbered = preorder root
      -- the object of each element, in preorder after the root
      objOf = zip [base + 1 ..] numbered
      places = Map.fromListWith (flip (<>)) [(l, [(pg, mcid)]) | (pg, ls) <- zip [0 :: Int ..] pageLeaves, (mcid, l) <- zip [0 :: Int ..] ls]
      elemOfLeaf = Map.fromList [(l, n) | (n, (e, _)) <- objOf, KidLeaf l <- seKids e]
      childNumbers = Map.fromList [(path, n) | (n, (_, path)) <- objOf]
      parentOf path = case path of
        [] -> base
        _ -> Map.findWithDefault base (init path) childNumbers
      element (n, (e, path)) =
        let direct = concat [Map.findWithDefault [] l places | KidLeaf l <- seKids e]
            pg =
              fst <$> case direct of
                x : _ -> Just x
                [] -> Nothing
            kid i = \case
              KidElem _ -> [ORef (Map.findWithDefault base (path <> [i]) childNumbers)]
              KidLeaf l ->
                [ if Just p == pg then OInt (fromIntegral mcid) else ODict [("Type", OName "MCR"), ("Pg", ORef (pageObj p)), ("MCID", OInt (fromIntegral mcid))]
                | (p, mcid) <- Map.findWithDefault [] l places
                ]
              -- the link annotations of the link, in the order drawn (docs/adr ADR 0183)
              KidAnnot aid -> [ODict [("Type", OName "OBJR"), ("Obj", ORef o), ("Pg", ORef (pageObj p))] | (o, p, _, aid') <- annots, aid' == aid]
            attrs = [ODict (("O", OName (atOwner a)) : atEntries a) | a <- seAttrs e]
         in ( n,
              ODict
                ( [ ("Type", OName "StructElem"),
                    ("S", OName (structTypeName (seType e))),
                    ("P", ORef (if null path then base else parentOf path)),
                    ("K", OArr (concat (zipWith kid [0 ..] (seKids e))))
                  ]
                    <> [("Pg", ORef (pageObj p)) | Just p <- [pg]]
                    <> [("Lang", pdfTextString t) | Just t <- [seLang e]]
                    <> [("Alt", pdfTextString t) | Just t <- [seAlt e]]
                    <> [("ActualText", pdfTextString t) | Just t <- [seActualText e]]
                    <> [("ID", OStr (TE.encodeUtf8 t)) | Just t <- [seId e]]
                    <> [("A", a) | [a] <- [attrs]]
                    <> [("A", OArr attrs) | length attrs > 1]
                )
            )
      elemOfAnnot = Map.fromList [(aid, n) | (n, (e, _)) <- objOf, KidAnnot aid <- seKids e]
      ids = sortOn fst [(TE.encodeUtf8 t, n) | (n, (e, _)) <- objOf, Just t <- [seId e]]
      rootObj =
        ODict
          ( [ ("Type", OName "StructTreeRoot"),
              ("K", OArr [ORef (base + 1)]),
              ( "ParentTree",
                ODict
                  [ ( "Nums",
                      OArr
                        ( concat [[OInt (fromIntegral pg), OArr [ORef (Map.findWithDefault (base + 1) l elemOfLeaf) | l <- ls]] | (pg, ls) <- zip [0 :: Int ..] pageLeaves]
                            <> concat [[OInt (fromIntegral key), ORef (Map.findWithDefault (base + 1) aid elemOfAnnot)] | (_, _, key, aid) <- annots]
                        )
                    )
                  ]
              ),
              ("ParentTreeNextKey", OInt (fromIntegral (length pageLeaves + length annots)))
            ]
              <> [("IDTree", ODict [("Names", OArr (concat [[OStr k, ORef n] | (k, n) <- ids]))]) | not (null ids)]
          )
   in rootObj : map (snd . element) objOf
  where
    -- each element with the path of kid indices from the root
    preorder = go []
      where
        go path x = (x, path) : concat [go (path <> [i]) c | (i, KidElem c) <- zip [0 :: Integer ..] (seKids x)]

{- | A link annotation (docs/adr ADR 0182): no border, no appearance, the
print flag (PDF/A-2 asks for it; with no appearance nothing is printed),
and the action that opens the URL in ASCII; its text in Contents and,
when it is in the structure tree, its key of the ParentTree (docs/adr
ADR 0183).
-}
annotationObject :: (Int -> Int) -> Maybe Int -> Annotation -> Obj
annotationObject pageObj key (LinkAnnotation r action _ contents) =
  ODict
    ( [ case action of
          UriAction u -> ("A", ODict [("S", OName "URI"), ("URI", OStr (TE.encodeUtf8 (asciiUri u)))])
          -- a place of the document: an explicit destination, no action (docs/adr/0267)
          GoTo d -> ("Dest", destObject pageObj d),
        ("Border", OArr [OInt 0, OInt 0, OInt 0]),
        ("F", OInt 4),
        ("Rect", rectObj r),
        ("Subtype", OName "Link"),
        ("Type", OName "Annot")
      ]
        <> [("Contents", pdfTextString t) | Just t <- [contents]]
        <> [("StructParent", OInt (fromIntegral k)) | Just k <- [key]]
    )

{- | An explicit destination (docs/adr/0267): [p 0 R /XYZ null t null], the
page by its object and the top of the window in the space of the page,
written as the numbers of /Rect.
-}
destObject :: (Int -> Int) -> Dest -> Obj
destObject pageObj (DestXyz p t) = OArr [ORef (pageObj p), OName "XYZ", ONull, OReal (spToPt t), ONull]

{- | The objects of the outline from object @base@ (docs/adr/0267): the
/Outlines dictionary, then each item in preorder, the order of the
document. Every item with children is closed: its /Count is the number of
its children made negative, and the root's the number of the top items;
an item without children has no /Count. None for no item.
-}
outlineObjects :: (Int -> Int) -> Int -> [OutlineItem] -> [Obj]
outlineObjects pageObj base tops
  | null tops = []
  | otherwise = root : map snd (sortOn fst (siblings base numbered))
  where
    numbered = snd (number (base + 1) tops)
    number n = \case
      [] -> (n, [])
      x : rest ->
        let (n1, kids) = number (n + 1) (oiKids x)
            (n2, others) = number n1 rest
         in (n2, NumberedItem n x kids : others)
    numberOf (NumberedItem n _ _) = n
    firstLast ks = case (ks, reverse ks) of
      (f : _, l : _) -> [("First", ORef (numberOf f)), ("Last", ORef (numberOf l))]
      _ -> []
    root = ODict ([("Type", OName "Outlines")] <> firstLast numbered <> [("Count", OInt (fromIntegral (length numbered)))])
    siblings parent ks =
      concat
        [ (n, item parent prev next x kids) : siblings n kids
        | (prev, NumberedItem n x kids, next) <- zip3 (Nothing : map Just ks) ks (map Just (drop 1 ks) <> [Nothing])
        ]
    item parent prev next x kids =
      ODict
        ( [("Title", pdfTextString (oiTitle x)), ("Parent", ORef parent)]
            <> [("Prev", ORef (numberOf m)) | Just m <- [prev]]
            <> [("Next", ORef (numberOf m)) | Just m <- [next]]
            <> firstLast kids
            <> [("Count", OInt (negate (fromIntegral (length kids)))) | not (null kids)]
            <> [("Dest", destObject pageObj (oiDest x))]
        )

{- | The outline of entries in the order of the document, each with its
level (docs/adr/0267): the parent of an entry is the nearest entry before
it of a smaller level, and the root when there is none.
-}
outlineFromLevels :: [(Int, Text, Dest)] -> [OutlineItem]
outlineFromLevels = \case
  [] -> []
  (l, t, d) : rest ->
    let (inside, after) = span (\(l', _, _) -> l' > l) rest
     in OutlineItem t d (outlineFromLevels inside) : outlineFromLevels after

-- | An item of the outline with its object number and its children (docs/adr/0267).
data NumberedItem = NumberedItem !Int !OutlineItem ![NumberedItem]

{- | The Form XObjects of PDF figures from object @base@ (ADR 0008): each
form, then the objects of its page not yet written, in the order of the
page. Pages of one file share their objects (by the key of each object in
the file, an 'ObjNum', which is numbered again as an 'Int' of the PDF
written; docs/adr ADR 0247). Returns the number of each form, the objects
and the next number.
-}
formObjects :: (ByteString -> ByteString) -> Int -> [([SpotInk], Obj)] -> Int -> [(FormRef, FormContent, Int, FormBox)] -> (Map FormRef Int, [Obj], Int)
formObjects compress srgbRef plateSpaces base forms =
  let step (fm, nums, acc, next) (f, DrawnForm d, _, box) = (Map.insert f next fm, nums, acc <> [[drawnObject compress srgbRef plateSpaces box d]], next + 1)
      step (fm, nums, acc, next) (f, ImportedForm ip, rotation, box) =
        -- key 0 is the sRGB profile, written once for the whole document
        let new = nub [k | (k, _) <- ipObjects ip, k /= 0, Map.notMember (ipFile ip, k) nums]
            nums' = Map.union nums (Map.fromList [((ipFile ip, k), i) | (k, i) <- zip new [next + 1 ..]])
            remap = renumber (\k -> if k == 0 then Just srgbRef else Map.lookup (ipFile ip, k) nums')
            objs = formObject compress remap rotation box ip : [remap o | k <- new, Just o <- [lookup k (ipObjects ip)]]
         in (Map.insert f next fm, nums', acc <> [objs], next + 1 + length new)
      (formNums, _, objss, after) = foldl step (Map.empty, Map.empty :: Map (ByteString, ObjNum) Int, [], base) forms
   in (formNums, concat objss, after)

-- | The references of an object renumbered; one with no number becomes null.
renumber :: (a -> Maybe Int) -> ObjOf a -> Obj
renumber f = \case
  ORef k -> maybe ONull ORef (f k)
  ODict kvs -> ODict [(k, renumber f v) | (k, v) <- kvs]
  OArr xs -> OArr (map (renumber f) xs)
  OStream kvs b -> OStream [(k, renumber f v) | (k, v) <- kvs] b
  OName n -> OName n
  OInt i -> OInt i
  OReal r -> OReal r
  OStr b -> OStr b
  OHex b -> OHex b
  OBool b -> OBool b
  ONull -> ONull

-- | A finite decimal endpoint with its exact value and decimal precision.
data FormEdge = FormEdge !Rational !Int

type FormBox = (FormEdge, FormEdge, FormEdge, FormEdge)

halfSp :: Rational
halfSp = 1 / 131072

{- | For a shared Form, use the largest placement along each source axis
to limit the error from rounding its edges to half a sp.
-}
renderBox :: Int -> (Rational, Rational) -> (Rational, Rational, Rational, Rational) -> FormBox
renderBox rotation (w, h) (x0, y0, x1, y1) =
  let (px, py) = rotatedSize rotation (w, h)
      (l, r) = roundedAxis px x0 x1
      (b, t) = roundedAxis py y0 y1
   in (l, b, r, t)
  where
    roundedAxis extent lo hi = choose 6 1000000
      where
        lower = terminatingDigits lo
        upper = terminatingDigits hi
        choose digits scale =
          let l = maybe (fromInteger (floor (lo * scale)) / scale) (const lo) lower
              u = maybe (fromInteger (ceiling (hi * scale)) / scale) (const hi) upper
           in if extent * max (lo - l) (u - hi) <= halfSp * (u - l)
                then (FormEdge l (fromMaybe digits lower), FormEdge u (fromMaybe digits upper))
                else choose (digits + 1) (10 * scale)

rotatedSize :: Int -> (a, a) -> (a, a)
rotatedSize rotation (w, h)
  | rotation == 90 || rotation == 270 = (h, w)
  | otherwise = (w, h)

formSize :: Int -> FormBox -> (Rational, Rational)
formSize rotation (FormEdge l _, FormEdge b _, FormEdge r _, FormEdge t _) = rotatedSize rotation (r - l, t - b)

placementFactor :: Rational -> Rational -> Text
placementFactor size width = case terminatingDigits ratioValue of
  Just digits -> showRationalDigits digits ratioValue
  Nothing -> choose 10 (10 ^ (10 :: Int))
  where
    ratioValue = width / size
    choose digits scale =
      let q = fromInteger (round (ratioValue * scale)) / scale
       in if abs (q * size - width) <= halfSp && signum q == signum width
            then showRationalDigits digits q
            else choose (digits + 1) (10 * scale)

formEdge :: FormEdge -> Obj
formEdge (FormEdge value digits) = OReal (showRationalDigits digits value)

negateEdge :: FormEdge -> FormEdge
negateEdge (FormEdge value digits) = FormEdge (negate value) digits

boxObj :: FormBox -> Obj
boxObj (x0, y0, x1, y1) = OArr (map formEdge [x0, y0, x1, y1])

{- | The Form XObject of a drawing keeps its own size and identity Matrix.
Its resources name the colour spaces of plates and the graphics states it
uses itself, as those of the pages do (root ADR 0792).
-}
drawnObject :: (ByteString -> ByteString) -> Int -> [([SpotInk], Obj)] -> FormBox -> Drawing -> Obj
drawnObject compress srgbRef plateSpaces box d =
  OStream
    [ ("Type", OName "XObject"),
      ("Subtype", OName "Form"),
      ("BBox", boxObj box),
      ("Matrix", OArr (map OInt [1, 0, 0, 1, 0, 0])),
      ( "Resources",
        ODict
          ( ("ColorSpace", ODict (("GolemSRGB", srgb) : [(spotSpaceName inks, space) | (inks, space) <- plateSpaces, inks `elem` puSpaces used]))
              : [("ExtGState", ODict states) | not (null states)]
                <> gradientResources srgb plateSpaces (drawingGradients d)
          )
      ),
      ("Filter", OName "FlateDecode")
    ]
    (compress (drawingContent d))
  where
    srgb = OArr [OName "ICCBased", ORef srgbRef]
    used = drawingPlates d
    states = plateStates (puStates used)

{- | The Form XObject of a PDF figure turns its emitted box by Rotate and
moves it exactly to the origin, without scaling it.
-}
formObject :: (ByteString -> ByteString) -> (ObjOf ObjNum -> Obj) -> Int -> FormBox -> ImportedPage -> Obj
formObject compress remap rotation box@(x0, y0, x1, y1) ip =
  let matrix = case rotation of
        90 -> ([0, -1, 1, 0], negateEdge y0, x1)
        180 -> ([-1, 0, 0, -1], x1, y1)
        270 -> ([0, 1, -1, 0], y1, negateEdge x0)
        _ -> ([1, 0, 0, 1], negateEdge x0, negateEdge y0)
      (linear, tx, ty) = matrix
   in OStream
        ( [ ("Type", OName "XObject"),
            ("Subtype", OName "Form"),
            ("BBox", boxObj box),
            ("Matrix", OArr (map OInt linear <> map formEdge [tx, ty])),
            ("Resources", remap (ipResources ip)),
            ("Filter", OName "FlateDecode")
          ]
            <> [("Group", remap g) | Just g <- [ipGroup ip]]
        )
        (compress (ipContent ip))

{- | Whether a mark is or contains 'RegistrationRules', which needs the
@/Reg@ colour space resource (ADR 0007).
-}

-- | Whether a mark paints in sRGB, 'SetRgbColor' (root ADR 0431).
usesRgb :: Mark -> Bool
usesRgb = \case
  SetRgbColor {} -> True
  GradientPath _ _ (Gradient _ RgbGradient {}) -> True
  Saved ms -> any usesRgb ms
  Clipped _ ms -> any usesRgb ms
  ClippedPath _ ms -> any usesRgb ms
  ConcealableGlyphs _ _ ms -> any usesRgb ms
  PendingText _ ms -> any usesRgb ms
  ColourGlyphBox _ _ ms -> any usesRgb ms
  ActualText _ ms -> any usesRgb ms
  OutlineCluster _ _ _ ms -> any usesRgb ms
  PdfKitFormula _ _ _ ms -> any usesRgb ms
  Translated _ _ ms -> any usesRgb ms
  Turned _ _ ms -> any usesRgb ms
  _ -> False

markGradients :: Mark -> [Gradient]
markGradients = \case
  GradientPath _ (Path (_ : _)) g -> [g]
  Saved ms -> concatMap markGradients ms
  Clipped _ ms -> concatMap markGradients ms
  ClippedPath _ ms -> concatMap markGradients ms
  ConcealableGlyphs _ _ ms -> concatMap markGradients ms
  PendingText _ ms -> concatMap markGradients ms
  ColourGlyphBox _ _ ms -> concatMap markGradients ms
  ActualText _ ms -> concatMap markGradients ms
  OutlineCluster _ _ _ ms -> concatMap markGradients ms
  PdfKitFormula _ _ _ ms -> concatMap markGradients ms
  Translated _ _ ms -> concatMap markGradients ms
  Turned _ _ ms -> concatMap markGradients ms
  _ -> []

{- | Content with each 'SetColor' as the 'SetRgbColor' of 'cmykToRgb' (root
ADR 0431).
-}

-- | The glyphs of the vertical fonts that are moved by their own position vectors (golem-pdf ADR 0019), by font.
verticalShifts :: Map FontRef Font -> Map FontRef (Map GlyphId (Rational, Rational))
verticalShifts = Map.mapMaybe shiftsOf
  where
    shiftsOf f
      | fontVertical f,
        moved@(_ : _) <- [(g, (vx - 500, vy - 880)) | (g, (_, vx, vy)) <- fontVerticalMetrics f, (vx, vy) /= (500, 880)] =
          Just (Map.fromList moved)
      | otherwise = Nothing

{- | The glyphs of the vertical fonts moved from the nominal position vector
(500, 880) of the marks to the position vector of each in W2 (golem-pdf
ADR 0019), so that they are drawn where the marks put them: the
difference, at the size of the run, scaled horizontally by the horizontal
scaling and turned by the text matrix, is added to the origin of each
glyph, rounded to the nearest sp.
-}
alignVerticalGlyphs :: Map FontRef (Map GlyphId (Rational, Rational)) -> Content -> Content
alignVerticalGlyphs shifts = content
  where
    content = \case
      Tagged l ms -> Tagged l (concatMap marks ms)
      Artifact k ms -> Artifact k (concatMap marks ms)
      Moved m cs -> Moved m (map content cs)
    moveBy f size th (a, b, c, d) (g, x, y) = case Map.lookup f shifts >>= Map.lookup g of
      Nothing -> (g, x, y)
      Just (dvx, dvy) ->
        let s = toRational (unSp size) / 1000
            dx = dvx * s * th
            dy = dvy * s
         in (g, x + Sp (round (a * dx + c * dy)), y + Sp (round (b * dx + d * dy)))
    upright = (1, 0, 0, 1)
    -- a slice with a glyph to move becomes the marks of its runs
    moves buf (r, from, to) = case Map.lookup (FontRef (fromIntegral (gbRunFont buf U.! r))) shifts of
      Just moved -> any (\i -> Map.member (fromIntegral (gbCode buf U.! i)) moved) [from .. to - 1]
      Nothing -> False
    marks = \case
      GlyphSlice buf from to replaced
        | not (Map.null shifts), any (moves buf) (runsIn buf from to) -> map mark (sliceMarks buf from to replaced)
      m -> [mark m]
    mark = \case
      GlyphRun f size gs -> GlyphRun f size (map (moveBy f size 1 upright) gs)
      ScaledGlyphRun f size scale gs -> ScaledGlyphRun f size scale (map (moveBy f size (toInteger scale % 1000) upright) gs)
      RotatedGlyphRun f size gs -> RotatedGlyphRun f size (map (moveBy f size 1 (0, -1, 1, 0)) gs)
      StyledGlyphRun style f size gs ->
        let matrix = if rsRotated style then (0, -1, 1, negate (rsSlant style)) else (1, 0, rsSlant style, 1)
         in StyledGlyphRun style f size (map (moveBy f size (toInteger (rsScale style) % 1000) matrix) gs)
      TransformedGlyphRun f size stroke gs ->
        TransformedGlyphRun f size stroke [let (g', x', y') = moveBy f size 1 m (g, x, y) in (m, g', x', y') | (m, g, x, y) <- gs]
      Saved ms -> Saved (concatMap marks ms)
      Clipped r ms -> Clipped r (concatMap marks ms)
      ClippedPath p ms -> ClippedPath p (concatMap marks ms)
      ConcealableGlyphs r uses ms -> ConcealableGlyphs r uses (concatMap marks ms)
      PendingText clusters ms -> PendingText clusters (concatMap marks ms)
      ColourGlyphBox r uses ms -> ColourGlyphBox r uses (concatMap marks ms)
      ActualText t ms -> ActualText t (concatMap marks ms)
      OutlineCluster d r t ms -> OutlineCluster d r t (concatMap marks ms)
      PdfKitFormula d r t ms -> PdfKitFormula d r t (concatMap marks ms)
      Translated x y ms -> Translated x y (concatMap marks ms)
      Turned t r ms -> Turned t r (concatMap marks ms)
      other -> other

screenContent :: Content -> Content
screenContent = \case
  Tagged l ms -> Tagged l (map screenMark ms)
  Artifact k ms -> Artifact k (map screenMark ms)
  Moved m cs -> Moved m (map screenContent cs)
  where
    screenMark = \case
      SetColor swatch -> let (r, g, b) = cmykToRgb (alternateSwatch swatch) in SetRgbColor r g b
      DeclaredPlates _ -> Saved []
      GradientPath rule path gradient -> GradientPath rule path (screenGradient gradient)
      Saved ms -> Saved (map screenMark ms)
      Clipped r ms -> Clipped r (map screenMark ms)
      ClippedPath p ms -> ClippedPath p (map screenMark ms)
      ConcealableGlyphs r uses ms -> ConcealableGlyphs r uses (map screenMark ms)
      PendingText clusters ms -> PendingText clusters (map screenMark ms)
      ColourGlyphBox r uses ms -> ColourGlyphBox r uses (map screenMark ms)
      ActualText t ms -> ActualText t (map screenMark ms)
      OutlineCluster d r t ms -> OutlineCluster d r t (map screenMark ms)
      PdfKitFormula d r t ms -> PdfKitFormula d r t (map screenMark ms)
      Translated x y ms -> Translated x y (map screenMark ms)
      Turned t r ms -> Turned t r (map screenMark ms)
      other -> other

opacityName :: Rational -> Text
opacityName a = "GsAlpha" <> tshow (round (a * 10000) :: Int)

opacityStates :: [Rational] -> [(Text, Obj)]
opacityStates alphas =
  [ (opacityName a, ODict [("Type", OName "ExtGState"), ("ca", OReal (showRationalDigits 4 a)), ("CA", OReal (showRationalDigits 4 a))])
  | a <- Set.toAscList (Set.fromList alphas)
  ]

markOpacities :: Mark -> [Rational]
markOpacities = \case
  SetOpacity a | a < 1 -> [a]
  Saved ms -> concatMap markOpacities ms
  Clipped _ ms -> concatMap markOpacities ms
  ClippedPath _ ms -> concatMap markOpacities ms
  ConcealableGlyphs _ _ ms -> concatMap markOpacities ms
  PendingText _ ms -> concatMap markOpacities ms
  ColourGlyphBox _ _ ms -> concatMap markOpacities ms
  ActualText _ ms -> concatMap markOpacities ms
  OutlineCluster _ _ _ ms -> concatMap markOpacities ms
  PdfKitFormula _ _ _ ms -> concatMap markOpacities ms
  Translated _ _ ms -> concatMap markOpacities ms
  Turned _ _ ms -> concatMap markOpacities ms
  _ -> []

{- | The colour space of each set of plates with its plates, in the order of
the resources, the objects they need from object @base@, and the graphics
states.
-}
plateResources :: Int -> PlateUses -> ([([SpotInk], Obj)], [Obj], [(Text, Obj)])
plateResources base (PlateUses declared named overprints shaded) = (singleSpaces <> multiSpaces, map separationSpace separations <> map tintCalculator combinations, plateStates overprints)
  where
    spaces = named <> shaded
    separations = filter (not . isProcessInk) (Set.toAscList (Set.fromList (declared <> concat spaces)))
    combinations = Set.toAscList (Set.fromList [inks | inks@(_ : _ : _) <- spaces])
    references = Map.fromList (zip separations [base ..])
    -- a process colorant left alone of a DeviceN whose plates are written apart is a Separation (root ADR 0840)
    singleSpaces = [([ink], ORef ref) | (ink, ref) <- Map.toAscList references] <> [([ink], separationSpace ink) | [ink] <- Set.toAscList (Set.fromList spaces), isProcessInk ink]
    multiSpaces = [(inks, deviceN inks ref) | (inks, ref) <- zip combinations [base + length separations ..]]
    deviceN inks ref = deviceNSpace (ORef . (references Map.!)) (ORef ref) inks

-- | The graphics states of overprint, each once, by their names.
plateStates :: [Overprint] -> [(Text, Obj)]
plateStates overprints = [(overprintName o, overprintState o) | o <- Set.toAscList (Set.fromList overprints)]

plateUses :: Mark -> PlateUses
plateUses = \case
  DeclaredPlates inks -> PlateUses inks [] [] []
  GradientPath _ (Path (_ : _)) gradient -> gradientPlates gradient
  SetColor swatch@PrintSwatch {} -> PlateUses [] [map fst (swatchInks swatch)] [swatchOverprint swatch] []
  Saved ms -> children ms
  Clipped _ ms -> children ms
  ClippedPath _ ms -> children ms
  ActualText _ ms -> children ms
  PdfKitFormula _ _ _ ms -> children ms
  Translated _ _ ms -> children ms
  Turned _ _ ms -> children ms
  _ -> mempty
  where
    children = foldMap plateUses

usesRegistration :: Mark -> Bool
usesRegistration = \case
  RegistrationRules _ -> True
  Saved ms -> any usesRegistration ms
  Clipped _ ms -> any usesRegistration ms
  ClippedPath _ ms -> any usesRegistration ms
  ConcealableGlyphs _ _ ms -> any usesRegistration ms
  PendingText _ ms -> any usesRegistration ms
  ColourGlyphBox _ _ ms -> any usesRegistration ms
  ActualText _ ms -> any usesRegistration ms
  OutlineCluster _ _ _ ms -> any usesRegistration ms
  PdfKitFormula _ _ _ ms -> any usesRegistration ms
  Translated _ _ ms -> any usesRegistration ms
  Turned _ _ ms -> any usesRegistration ms
  _ -> False

{- | The registration colour (ADR 0007): the Separation of the colorant
All, with DeviceCMYK as the alternate space and a tint transform from 0%
to 100% of each process colour. Written as a direct value, so that the
object numbers do not change.
-}
registrationColorSpace :: Obj
registrationColorSpace =
  OArr
    [ OName "Separation",
      OName "All",
      OName "DeviceCMYK",
      ODict
        [ ("FunctionType", OInt 2),
          ("Domain", OArr [OInt 0, OInt 1]),
          ("C0", OArr (replicate 4 (OInt 0))),
          ("C1", OArr (replicate 4 (OInt 1))),
          ("N", OInt 1)
        ]
    ]

-- | One embedded neutral glyph, aliased from each CID of the text layer.
carrierFontObjects :: Int -> [(GlyphId, Text)] -> [Obj]
carrierFontObjects base entries =
  let font =
        Font
          "GolemTextCarrier"
          (TrueTypeProgram textCarrierProgram)
          False
          [(c, 500) | (c, _) <- entries]
          []
          (880, -1000)
          800
          (-200)
          700
          50
          (0, 0, 400, 700)
          0
          entries
          ("Adobe", "Identity", 0)
      aliases = BS.pack (0 : 0 : concatMap (const [0, 1]) entries)
      gidMap = OStream [("Filter", OName "FlateDecode")] (flate aliases)
   in fontObjectsWithGidMap flate (ORef (base + 5)) base font <> [gidMap]

fontObjects :: (ByteString -> ByteString) -> Int -> Font -> [Obj]
fontObjects compress = fontObjectsWithGidMap compress (OName "Identity")

-- | The objects of a font, its streams compressed by the function.
fontObjectsWithGidMap :: (ByteString -> ByteString) -> Obj -> Int -> Font -> [Obj]
fontObjectsWithGidMap compress gidMap base f =
  let (bx0, by0, bx1, by1) = fontBBox f
      isCff = case fontProgram f of TrueTypeProgram _ -> False; CffProgram _ -> True
      programBytes = case fontProgram f of CffProgram b -> b; TrueTypeProgram b -> b
      {- the subtype of a bare CFF table; the length of a TrueType program
      before compression, which PDF Reference 1.6 table 5.24 requires
      (golem-pdf ADR 0018) -}
      programEntries = case fontProgram f of
        CffProgram _ -> [("Subtype", OName "CIDFontType0C")]
        TrueTypeProgram b -> [("Length1", OInt (fromIntegral (BS.length b)))]
      type0 =
        ODict
          [ ("Type", OName "Font"),
            ("Subtype", OName "Type0"),
            ("BaseFont", OName (fontName f)),
            ("Encoding", OName (if fontVertical f then "Identity-V" else "Identity-H")),
            ("DescendantFonts", OArr [ORef (base + 1)]),
            ("ToUnicode", ORef (base + 4))
          ]
      cid =
        ODict
          ( [ ("Type", OName "Font"),
              ("Subtype", OName (if isCff then "CIDFontType0" else "CIDFontType2")),
              ("BaseFont", OName (fontName f)),
              ("CIDSystemInfo", let (r, o, s) = fontCidSystemInfo f in ODict [("Registry", OStr (TE.encodeUtf8 r)), ("Ordering", OStr (TE.encodeUtf8 o)), ("Supplement", OInt (fromIntegral s))]),
              ("FontDescriptor", ORef (base + 2)),
              ("W", OArr (concat [[OInt (fromIntegral g), OArr [metricObj w]] | (g, w) <- sortOn fst (fontWidths f)]))
            ]
              <> [("CIDToGIDMap", gidMap) | not isCff]
              <> [("DW2", let (vy, w1) = fontDefaultVertical f in OArr [metricObj vy, metricObj w1]) | fontVertical f]
              <> [ ("W2", OArr (concat [[OInt (fromIntegral g), OInt (fromIntegral g), metricObj w1, metricObj vx, metricObj vy] | (g, (w1, vx, vy)) <- sortOn fst (fontVerticalMetrics f)]))
                 | fontVertical f,
                   not (null (fontVerticalMetrics f))
                 ]
          )
      descriptor =
        ODict
          [ ("Type", OName "FontDescriptor"),
            ("FontName", OName (fontName f)),
            ("Flags", OInt 4),
            ("FontBBox", OArr (map (OInt . fromIntegral) [bx0, by0, bx1, by1])),
            ("ItalicAngle", OInt (fromIntegral (fontItalicAngle f))),
            ("Ascent", OInt (fromIntegral (fontAscent f))),
            ("Descent", OInt (fromIntegral (fontDescent f))),
            ("CapHeight", OInt (fromIntegral (fontCapHeight f))),
            ("StemV", OInt (fromIntegral (fontStemV f))),
            (if isCff then "FontFile3" else "FontFile2", ORef (base + 3))
          ]
      program = OStream (("Filter", OName "FlateDecode") : programEntries) (compress programBytes)
      toUnicode = OStream [("Filter", OName "FlateDecode")] (compress (toUnicodeCMap (fontToUnicode f)))
   in [type0, cid, descriptor, program, toUnicode]

{- | A width or a vertical metric of a font in 1/1000 of the em (golem-pdf
ADR 0019): an integer as an integer, a terminating decimal to its last
digit, any other rational rounded to six decimals, half to even, without
trailing zeros.
-}
metricObj :: Rational -> Obj
metricObj v
  | denominator v == 1 = OInt (numerator v)
  | otherwise = OReal (showRationalDigits (fromMaybe 6 (terminatingDigits v)) v)

{- | The number of decimals of a rational that is a terminating decimal,
the exponent of 2 or 5 in its denominator, whichever is larger; Nothing
when the denominator has another prime factor.
-}
terminatingDigits :: Rational -> Maybe Int
terminatingDigits v = go (denominator v) 0 0
  where
    go d twos fives
      | even d = go (d `div` 2) (twos + 1) fives
      | d `mod` 5 == 0 = go (d `div` 5) twos (fives + 1)
      | d == 1 = Just (max twos fives)
      | otherwise = Nothing

toUnicodeCMap :: [(GlyphId, Text)] -> ByteString
toUnicodeCMap entries =
  let chunk xs = if null xs then [] else take 100 xs : chunk (drop 100 xs)
      hexText t = mconcat [B.word8HexFixed w | w <- BS.unpack (TE.encodeUtf16BE t)]
      body =
        mconcat
          [ B.intDec (length c) <> " beginbfchar\n" <> mconcat ["<" <> hex4 (fromIntegral g) <> "> <" <> hexText t <> ">\n" | (g, t) <- c] <> "endbfchar\n"
          | c <- chunk (sortOn fst entries)
          ]
   in BL.toStrict . B.toLazyByteString $
        "/CIDInit /ProcSet findresource begin\n12 dict begin\nbegincmap\n/CIDSystemInfo << /Registry (Adobe) /Ordering (UCS) /Supplement 0 >> def\n/CMapName /Adobe-Identity-UCS def\n/CMapType 2 def\n1 begincodespacerange\n<0000> <FFFF>\nendcodespacerange\n"
          <> body
          <> "endcmap\nCMapName currentdict /CMap defineresource pop\nend\nend\n"

{- | RGB without a profile gets sRGB (ADR 0001); colours are never
converted. The profile is the document's one sRGB profile (ADR 0009).
-}
defaultSrgb :: ImageData -> Bool
defaultSrgb img = case (imgIcc img, imgColor img) of
  (Nothing, CsRgb) -> True
  (Nothing, CsIndexed _) -> True
  _ -> False

imageObjects :: (ByteString -> ByteString) -> Int -> ([SpotInk] -> Maybe Obj) -> Int -> ImageData -> [Obj]
imageObjects compress srgbRef inkSpace base img =
  let iccObj = OStream [("N", OInt (toInteger (components img))), ("Filter", OName "FlateDecode")] . compress <$> imgIcc img
      iccRef = base + 1
      smaskRef = base + 1 + maybe 0 (const 1) (imgIcc img)
      colorSpace = case (imgIcc img, imgColor img) of
        (Just _, CsIndexed p) -> OArr [OName "Indexed", OArr [OName "ICCBased", ORef iccRef], OInt (fromIntegral (BS.length p `div` 3 - 1)), OHex p]
        (Just _, _) -> OArr [OName "ICCBased", ORef iccRef]
        (Nothing, CsGray) -> OName "DeviceGray"
        (Nothing, CsRgb) -> OArr [OName "ICCBased", ORef srgbRef]
        (Nothing, CsCmyk) -> OName "DeviceCMYK"
        -- 'plateResources' has the space of the plates of every image
        (Nothing, CsInks inks _) -> fromMaybe (OName "DeviceCMYK") (inkSpace inks)
        (Nothing, CsIndexed p) -> OArr [OName "Indexed", OArr [OName "ICCBased", ORef srgbRef], OInt (fromIntegral (BS.length p `div` 3 - 1)), OHex p]
      common =
        [ ("Type", OName "XObject"),
          ("Subtype", OName "Image"),
          ("Width", OInt (fromIntegral (imgWidth img))),
          ("Height", OInt (fromIntegral (imgHeight img))),
          ("BitsPerComponent", OInt (fromIntegral (imgBits img))),
          ("ColorSpace", colorSpace)
        ]
          <> [("Decode", OArr (concat (replicate 4 [OInt 1, OInt 0]))) | imgInvertedCmyk img]
          <> [("SMask", ORef smaskRef) | Just _ <- [imgAlpha img]]
      main' =
        if imgDct img
          then OStream (("Filter", OName "DCTDecode") : common) (imgData img)
          else OStream (("Filter", OName "FlateDecode") : common) (compress (imgData img))
      smask =
        ( \a ->
            OStream
              [ ("Type", OName "XObject"),
                ("Subtype", OName "Image"),
                ("Width", OInt (fromIntegral (imgWidth img))),
                ("Height", OInt (fromIntegral (imgHeight img))),
                ("BitsPerComponent", OInt (fromIntegral (alphaBits a))),
                ("ColorSpace", OName "DeviceGray"),
                ("Filter", OName "FlateDecode")
              ]
              (compress (alphaSamples a))
        )
          <$> imgAlpha img
   in main' : catMaybes [iccObj, smask]
  where
    components i = case imgColor i of
      CsGray -> 1
      CsRgb -> 3
      CsCmyk -> 4
      CsIndexed _ -> 3
      CsInks inks _ -> length inks
