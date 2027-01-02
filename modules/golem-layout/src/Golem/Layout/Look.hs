{- | The look of the characters of a paragraph (golem-driver ADR 0004):
font roles, size, synthetic bold and slant, and colour. golem-layout
does not interpret the role and swatch names; it hands them to the
measuring functions and keeps them on the boxes for later stages.
-}
module Golem.Layout.Look
  ( Look (..),
    InlineGlyph (..),
    AxisSetting (..),
    Decoration (..),
    LinkTarget (..),
    LinkDest (..),
    NoteId (..),
    Kerning (..),
    Synthetic (..),
    plainLook,
    readingLook,
    KentenShape (..),
    kentenChar,
    kentenShapeName,
    kentenShapeFromName,
    SizeSource (..),
    BoxSource,
    noBoxSource,
  )
where

import Control.DeepSeq (NFData (..))
import Data.Map.Strict qualified as Map
import Data.Text (Text)
import GHC.Generics (Generic)
import Golem.Doc.IR (RubyOptions, defaultRubyOptions)
import Golem.Length (Sp (..))
import Golem.Project.Position (Position (..))
import Golem.Project.Style.Resolve (SizeSource (..))
import Golem.Project.Style.Types (RuleStyle)
import Golem.Syntax (FileId (..), SrcSpan, mkSpan)
import Golem.Syntax.SameKey (SameKey)
import Golem.Unicode.CharClass (CharClass)

{- | Where the size of a box comes from and where its characters are in the
source (golem-cli ADR 0008), for golem preflight. Kept beside the look,
not in it: two boxes of one look may come from different definitions,
and nothing that sets or draws the text reads it.
-}
type BoxSource = (SizeSource, SrcSpan)

-- | The source of a box nothing names: the grid, at the start of file 0.
noBoxSource :: BoxSource
noBoxSource = (SourceGrid, mkSpan (FileId 0) 0 0)

{- | The look of the reading of a ruby whose base is set in a look: the
font and the colour of the base, half its size, its baseline shift. In a
range of superscript or subscript it takes no position (docs/adr/0269):
half the size outside the range, the nominal size, not of the shrunk
base, and no glyphs of sups or subs. Outside a range it is half 'lkSize'.
A ruby box whose reading has a character style carries its look in
'lkRubyReading' (docs/adr/0369).
-}
readingLook :: Look -> Look
readingLook lk | Just reading <- lkRubyReading lk = reading {lkOutline = lkOutline lk}
readingLook lk =
  lk
    { lkSize = half,
      lkNominalSize = half,
      lkPosition = PositionNormal,
      lkScriptGlyphs = False
    }
  where
    outer = if lkPosition lk == PositionNormal then lkSize lk else lkNominalSize lk
    half = Sp (unSp outer `div` 2)

-- | Synthetic bold and slant of one side, Japanese or Latin (docs/adr ADR 0005).
data Synthetic = Synthetic {synBold :: !Bool, synSlant :: !Bool}
  deriving stock (Eq, Ord, Show, Generic)
  deriving anyclass (NFData, SameKey)

noSynthetic :: Synthetic
noSynthetic = Synthetic False False

{- | The kerning method (docs/adr/0020): metrics kerns pairs of Latin and of
Japanese characters, japanese-equal-width only Latin ones (Japanese stays
full-width), none nothing. Optical kerning is rejected before layout.
-}
data Kerning = KernMetrics | KernJapaneseEqualWidth | KernNone
  deriving stock (Eq, Ord, Show, Generic)
  deriving anyclass (NFData, SameKey)

{- | The shape of kenten (golem-driver ADR 0019): the ten of CSS
text-emphasis-style, filled and open.
-}
data KentenShape
  = KentenSesame
  | KentenOpenSesame
  | KentenDot
  | KentenOpenDot
  | KentenCircle
  | KentenOpenCircle
  | KentenDoubleCircle
  | KentenOpenDoubleCircle
  | KentenTriangle
  | KentenOpenTriangle
  deriving stock (Eq, Ord, Show, Enum, Bounded, Generic)
  deriving anyclass (NFData, SameKey)

-- | The character drawn for a shape.
kentenChar :: KentenShape -> Char
kentenChar = \case
  KentenSesame -> '\xFE45'
  KentenOpenSesame -> '\xFE46'
  KentenDot -> '\x2022'
  KentenOpenDot -> '\x25E6'
  KentenCircle -> '\x25CF'
  KentenOpenCircle -> '\x25CB'
  KentenDoubleCircle -> '\x25C9'
  KentenOpenDoubleCircle -> '\x25CE'
  KentenTriangle -> '\x25B2'
  KentenOpenTriangle -> '\x25B3'

-- | The name of a shape in the source and in style.toml.
kentenShapeName :: KentenShape -> Text
kentenShapeName = \case
  KentenSesame -> "sesame"
  KentenOpenSesame -> "open-sesame"
  KentenDot -> "dot"
  KentenOpenDot -> "open-dot"
  KentenCircle -> "circle"
  KentenOpenCircle -> "open-circle"
  KentenDoubleCircle -> "double-circle"
  KentenOpenDoubleCircle -> "open-double-circle"
  KentenTriangle -> "triangle"
  KentenOpenTriangle -> "open-triangle"

-- | The shape of a name; Nothing for a name not in the list.
kentenShapeFromName :: Text -> Maybe KentenShape
kentenShapeFromName n = lookup n [(kentenShapeName s, s) | s <- [minBound .. maxBound]]

data Look = Look
  { -- | the font role of Japanese characters
    lkFace :: !Text,
    -- | the font role of Latin characters
    lkLatinFace :: !Text,
    -- | the size in sp
    lkSize :: !Sp,
    -- | synthetic bold and slant of the Japanese side
    lkSynthetic :: !Synthetic,
    -- | synthetic bold and slant of the Latin side
    lkLatinSynthetic :: !Synthetic,
    -- | the swatch; Nothing is the default colour
    lkColor :: !(Maybe Text),
    -- | the kerning method (docs/adr/0020)
    lkKerning :: !Kerning,
    -- | the space after each character in 1/1000 of the size
    lkTracking :: !Int,
    -- | palt (vpal in vertical text) on Japanese characters
    lkProportional :: !Bool,
    -- | in sp: up in horizontal text, right in vertical text
    lkBaselineShift :: !Sp,
    {- | the text is code (golem-driver ADR 0017): breaks only at spaces and
    after a slash, no hyphenation and no aki between its characters
    -} lkCode :: !Bool,
    {- | the text is a URL (golem-doc ADR 0005): broken as code, but only
    after the last slash of a run of slashes, and kerned
    -} lkUrl :: !Bool,
    -- | the shape of kenten (golem-driver ADR 0019); Nothing is no kenten
    lkKenten :: !(Maybe KentenShape),
    {- | the swatch of the background of inline code (golem-driver ADR
    0029); Nothing is no background
    -} lkBackground :: !(Maybe Text),
    -- | the padding before and after a run of code along the line, in sp (golem-driver ADR 0029)
    lkPadding :: !Sp,
    {- | the target of the link the text is in (docs/adr ADR 0182); Nothing
    is no link. The line breaking does not read it
    -} lkLink :: !(Maybe LinkTarget),
    {- | the language of the span or the block the text is in, as written
    (docs/adr ADR 0187); Nothing is outside a span
    -} lkLang :: !(Maybe Text),
    {- | the mark at the end of a line that breaks inside inline code at a
    break other than a space (golem-layout ADR 0034); empty is none
    -} lkWrapMark :: !Text,
    {- | the OpenType features of the paragraph style and the character
    styles, in the normal form, the last value of each tag (docs/adr/0268);
    the role's are not here
    -} lkFeatures :: ![Text],
    -- | Inline OpenType overrides, in application order, with their source positions.
    lkInlineFeatures :: ![(SrcSpan, Text)],
    -- | Outer to inner variable-font coordinates (root ADR 0582).
    lkAxisSettings :: ![AxisSetting],
    -- | Scoped embedding fallback and the chosen Japanese and Latin roles.
    lkEmbeddingScope :: !(Maybe (Map.Map (Text, Bool) Text)),
    -- | An explicit glyph request applies to just one grapheme (root ADR 0582).
    lkInlineGlyph :: !(Maybe InlineGlyph),
    -- | Source of the PDF outline scope (root ADR 0588).
    lkOutline :: !(Maybe SrcSpan),
    -- | Partial outline ranges of a box, in character offsets.
    lkOutlineRanges :: ![(Int, Int, SrcSpan)],
    -- | normal, superscript or subscript (docs/adr/0269)
    lkPosition :: !Position,
    {- | the size the character styles give, position aside (docs/adr/0269):
    'lkSize' is 7/12 of it in a range of superscript or subscript set by
    synthesis
    -} lkNominalSize :: !Sp,
    {- | a range of superscript or subscript set in the glyphs of the font:
    sups or subs after every feature (docs/adr/0269)
    -} lkScriptGlyphs :: !Bool,
    -- | the underline of the characters (docs/adr/0270); Nothing is none
    lkUnderline :: !(Maybe Decoration),
    -- | the strikethrough of the characters (docs/adr/0270); Nothing is none
    lkStrikethrough :: !(Maybe Decoration),
    {- | the text is in a range that does not break (docs/adr ADR 0272):
    no break between two of its characters but a forced one
    -} lkNoBreak :: !Bool,
    {- | JLReq's punctuation is shaped with fwid unless a width feature is
    written (docs/adr/0302): punctuation-width = "full-width"
    -} lkFullWidthPunctuation :: !Bool,
    -- | The structure leaf of a reference or surrounding text inside a ruby base.
    lkRubyBaseLeaf :: !(Maybe Int),
    -- | The length of a selected ruby base unit that spans legacy character boundaries.
    lkRubyBaseLength :: !(Maybe Int),
    {- | the look of the reading in the character style of [composition.ruby]
    reading-style, set on the look of a composed ruby box alone; Nothing
    is 'readingLook' of the look (docs/adr/0369)
    -} lkRubyReading :: !(Maybe Look),
    lkRubyOptions :: !RubyOptions,
    lkRubyOtherReading :: !(Maybe Text),
    {- | another segment of the same mono ruby follows the base of this
    one: the base-tracking goes after its last base character (root ADR
    0507); set on the look of a composed ruby box alone
    -} lkRubyFollowed :: !Bool,
    {- | the text is a Latin word outside a language span that a quotation
    mark, an apostrophe, a hyphen or a dash joined (root ADR 0628): its
    characters of both scripts are set in the Latin font, as in a Latin
    span. Only the choice of the font reads it, not the classes of the
    line breaking
    -} lkLatinWord :: !Bool,
    {- | the class of a quotation mark [q] placed that is no bracket
    (root ADR 0631): an opening or a closing bracket for the aki and the
    line breaking, whatever the character; Nothing for any other text.
    A character of both scripts keeps its own class
    -} lkQuoteClass :: !(Maybe CharClass),
    {- | the text is the number a [ref-number] sets (root ADR 0653): the
    line does not break between its first character and an ideograph
    right before it. Only the line breaking reads it
    -} lkRefNumber :: !Bool,
    {- | of the box of a regex style (root ADR 0661): its width along the
    line, or across it for a tate-chu-yoko, in sp, and the tracking
    between its graphemes in 1/1000 of the size when its style writes
    one; set on the look of the box alone
    -} lkBox :: !(Maybe (Sp, Maybe Int))
  }
  deriving stock (Eq, Ord, Show, Generic)
  deriving anyclass (SameKey)

{- | Written out because golem-unicode has no 'NFData' (root ADR 0411 I5): a
'CharClass' has no fields, so that evaluated to its constructor it is
evaluated whole. The pattern names every field: a new one does not compile
until it is added here.
-}
instance NFData Look where
  rnf (Look face latinFace size synthetic latinSynthetic color kerning tracking proportional baselineShift code url kenten background padding link lang wrapMark features inlineFeatures axisSettings embeddingScope inlineGlyph outline outlineRanges position nominalSize scriptGlyphs underline strikethrough noBreak fullWidthPunctuation rubyBaseLeaf rubyBaseLength rubyReading rubyOptions rubyOtherReading rubyFollowed latinWord quote refNumber box) =
    maybe () (`seq` ()) quote
      `seq` rnf (face, latinFace, size, synthetic, latinSynthetic, color, kerning)
      `seq` rnf (tracking, proportional, baselineShift, code, url, kenten, background)
      `seq` rnf (padding, link, lang, wrapMark, features, inlineFeatures, axisSettings)
      `seq` rnf (embeddingScope, inlineGlyph, outline, outlineRanges, position, nominalSize, scriptGlyphs)
      `seq` rnf (underline, strikethrough, noBreak, fullWidthPunctuation, rubyBaseLeaf, rubyBaseLength, rubyReading)
      `seq` rnf (rubyOptions, rubyOtherReading, rubyFollowed, latinWord, refNumber, box)

data InlineGlyph
  = VariationRequest !SrcSpan !Char !Char
  | CidRequest !(SrcSpan, Int) !(SrcSpan, Text) !(SrcSpan, Text)
  | {- | a nested kagi bracket set in its short glyph, at the span of the
    character (root ADR 0632): the face of the look draws the CID of the
    direction, or else the bracket as it is, with G08138
    -}
    ShortKagiRequest !SrcSpan
  deriving stock (Eq, Ord, Show, Generic)
  deriving anyclass (NFData, SameKey)

data AxisSetting = AxisSetting !(Maybe (SrcSpan, Text)) ![(SrcSpan, Text, Rational)]
  deriving stock (Eq, Ord, Show, Generic)
  deriving anyclass (NFData, SameKey)

{- | An underline or a strikethrough resolved at the character style that
writes it, the basis of the line (docs/adr/0270): what the styles inside
it change does not move it. Two boxes of equal decorations are one run.
-}
data Decoration = Decoration
  { decWeight :: !Sp,
    -- | from the face of the basis: away from the characters for an underline, up (right) for a strikethrough
    decOffset :: !Sp,
    decStyle :: !RuleStyle,
    -- | the swatch: of the line, or else of the characters of the basis; Nothing sets no colour
    decColor :: !(Maybe Text),
    -- | the size of the basis
    decSize :: !Sp,
    -- | the baseline shift of the basis
    decShift :: !Sp,
    -- | left instead of right in vertical text (root ADR 0380)
    decSideLeft :: !Bool
  }
  deriving stock (Eq, Ord, Show, Generic)
  deriving anyclass (NFData, SameKey)

{- | Where a link goes: an external URL as written (docs/adr ADR 0182), or
a place inside the document (docs/adr/0267).
-}
data LinkTarget = LinkUri Text | LinkTo LinkDest
  deriving stock (Eq, Ord, Show, Generic)
  deriving anyclass (NFData, SameKey)

-- | Where a link inside the document goes (docs/adr/0267).
data LinkDest
  = -- | the block of a label
    DestLabel Text
  | -- | a heading, by the span of its block
    DestHeading SrcSpan
  | -- | the first line of the body of a note
    DestNote NoteId
  | -- | the line of the mark of a note in the text
    DestNoteMark NoteId
  | -- | the line of an index mark
    DestIndexMark SrcSpan
  | -- | an entry of the @bibliography at a span, by its key
    DestBibEntry SrcSpan Text
  deriving stock (Eq, Ord, Show, Generic)
  deriving anyclass (NFData, SameKey)

{- | A footnote in the book (golem-driver ADR 0018): the span of the note,
and its place among the notes of the same span in one paragraph (from
0). Notes numbered in different files never share a key.
-}
data NoteId = NoteId !SrcSpan !Int
  deriving stock (Eq, Ord, Show, Generic)
  deriving anyclass (NFData, SameKey)

{- | One role for both scripts at a size, upright, regular, default colour,
metrics kerning, no tracking, no proportional metrics, no baseline shift,
not code, not a URL, no kenten, no background, no padding, no link,
outside a language span, no wrap mark, no features, the normal position and
breaking.
-}
plainLook :: Text -> Sp -> Look
plainLook role size = Look role role size noSynthetic noSynthetic Nothing KernMetrics 0 False 0 False False Nothing Nothing 0 Nothing Nothing "" [] [] [] Nothing Nothing Nothing [] PositionNormal size False Nothing Nothing False True Nothing Nothing Nothing defaultRubyOptions Nothing False False Nothing False Nothing
