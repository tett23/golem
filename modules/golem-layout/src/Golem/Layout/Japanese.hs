{-# LANGUAGE MagicHash #-}

{- | Japanese composition (golem-layout ADR 0002): JLReq character classes,
line-start and line-end prohibitions, punctuation spacing, spacing
between Japanese and Latin text, ruby, kenten and tate-chu-yoko, turned
into Knuth–Plass items. Glyph advances come from a metrics function
(shaping is golem-font's job).
-}
module Golem.Layout.Japanese
  ( CharClass (..),
    charClass,
    lookClass,
    isVariationSelector,
    isExtending,
    clusters,
    unicodeFontUnits,
    rubyBaseUnits,
    ComposeEnv (..),
    SidenoteMarker (..),
    defaultComposeEnv,
    Anchor (..),
    BoxKind (..),
    unitBoxKind,
    isUnitKind,
    isUprightUnitKind,
    isSidewaysUnit,
    boxKind,
    joinedDashes,
    noteMarkSize,
    wrapMarkScale,
    wrapMarkSize,
    shapedWrapMark,
    MarkPart (..),
    markParts,
    markPartsShaped,
    markInlines,
    markPartsText,
    markReserve,
    renumberMark,
    markLabelBox,
    -- | the format of [notes] mark-format, for the users of 'ComposeEnv' (docs/adr/0177)
    MarkFormat (..),
    composeInlines,
    displayedInlines,
    composeInlinesTree,
    fitItems,
    FitEnds (..),
    fitItemsWith,
    softHyphenSites,
    SoftHyphenNote (..),
    trailingSpaces,
    inlineStructure,
    InlineNode (..),
    InlineRole (..),
    lineStartProhibited,
    lineEndProhibited,
    protrusionRatio,
    verticalSidenotes,
    punctSpace,
    takesKenten,
    narrowPunctuation,
  )
where

import Control.Applicative ((<|>))
import Control.DeepSeq (NFData)
import Data.Char (GeneralCategory (..), generalCategory, isDigit, isLetter, isSpace)
import Data.Either (lefts, rights)
import Data.IntMap.Strict qualified as IntMap
import Data.IntSet qualified as IntSet
import Data.List (groupBy, mapAccumL, sort, tails, zip4, zip5)
import Data.Map.Strict qualified as Map
import Data.Maybe (catMaybes, fromMaybe, isJust, isNothing, listToMaybe, mapMaybe)
import Data.Ratio (denominator, numerator, (%))
import Data.Text (Text)
import Data.Text qualified as T
import Data.Text.Unsafe (lengthWord8)
import Data.Vector qualified as V
import Data.Void (absurd)
import GHC.Exts (isTrue#, reallyUnsafePtrEquality#)
import GHC.Generics (Generic)
import Golem.Doc.Citation (CitePiece (..), citationCount, citationOffsets, citationPieces, citationText)
import Golem.Doc.IR
import Golem.Doc.Made (pictureKey)
import Golem.Layout.Aki (AkiPos (..), AkiSet, akiBetween, defaultAkiSet, noAki)
import Golem.Layout.Aki qualified as A
import Golem.Layout.Hyphenation
import Golem.Layout.KnuthPlass
import Golem.Layout.Look
import Golem.Layout.NestedKagi (isKagi, shortKagi)
import Golem.Layout.PageLabel (PageLabel, pageLabelInlines, plainLabel)
import Golem.Layout.Ruby
import Golem.Layout.Warichu (splitWarichu)
import Golem.Length qualified as L
import Golem.Numerals (kanji, kanjiDigits)
import Golem.Numerals.Format (MarkFormat (..), defaultMarkFormat)
import Golem.Numerals.Notation (Notation, arabic, kanjiDigitsNotation, kanjiNotation, notationNamed, ordinalEnNotation, writeNumber)
import Golem.Numerals.Number (renderIRNumber)
import Golem.Project.Position (Position (..))
import Golem.Project.Style.Types (Dim (..), KinsokuSet (..), dimToSp)
import Golem.Syntax (Diagnostic, Severity (..), SrcSpan (..), charSpans, diagnostic, mkSpan, plainSpan, spanLength)
import Golem.Syntax.Span (Segment (..), SegmentKind (..), joinOrigins, sliceOrigins, sourceCharacters, textSegments, tracedCharacters, withOrigins)
import Golem.Unicode.CharClass
import Golem.Unicode.FontMatch (isEmojiCluster)
import Golem.Unicode.Grapheme (graphemeClusters, isTieBar, joinTieBars)

{- | The class of a character in a look: of the language of its span
(docs/adr ADR 0187), 'charClass' outside one.
-}
lookClass :: Look -> Char -> CharClass
lookClass lk c = case lkQuoteClass lk of
  -- a quotation mark [q] placed (root ADR 0631)
  Just cls | not (isDualCharacter c) -> cls
  _ -> charClassIn (lkLang lk) c

-- | The class of a side of a quotation mark [q] placed (root ADR 0631).
quoteClass :: QuoteSide -> CharClass
quoteClass = \case
  QuoteOpening -> Opening
  QuoteClosing -> Closing

lineStartProhibited :: Bool -> CharClass -> Bool
lineStartProhibited strict = \case
  Closing -> True
  Hyphen -> True
  Dividing -> True
  MiddleDot -> True
  FullStop -> True
  Comma -> True
  Iteration -> True
  ProlongedSound -> strict
  SmallKana -> strict
  _ -> False

lineEndProhibited :: CharClass -> Bool
lineEndProhibited = (== Opening)

{- | How far Latin punctuation may stick out of the line, in permille of
its width (ADR 0005): (start, end).
-}
protrusionRatio :: Char -> (Integer, Integer)
protrusionRatio = \case
  '-' -> (0, 700)
  '‐' -> (0, 700)
  '–' -> (0, 500)
  '—' -> (0, 200)
  ',' -> (0, 700)
  '.' -> (0, 700)
  ';' -> (0, 500)
  ':' -> (0, 500)
  '!' -> (0, 200)
  '?' -> (0, 200)
  '“' -> (700, 0)
  '‘' -> (700, 0)
  '”' -> (0, 700)
  '’' -> (0, 700)
  '"' -> (500, 500)
  '\'' -> (500, 500)
  _ -> (0, 0)

data ComposeEnv = ComposeEnv
  { {- | the size of the paragraph: the base of the inter-character
    stretch and the quarter em between Japanese and Latin text
    -} ceFontSize :: !Sp,
    -- | advance of a character in a look, in em (1 for full-width characters)
    ceAdvance :: Look -> Char -> Rational,
    -- | full-width cell advance relative to glyph size (root ADR 0380)
    ceCellRatio :: !Rational,
    -- | advance of a Latin word in a look, in em, as shaped (kerning, ligatures)
    ceWordAdvance :: Look -> Text -> Rational,
    {- | advance of the text of a unit in a look, in em (root ADR 0602):
    shaped horizontally as one run in the role of its look, or, when the
    flag is set, upright by the rules of vertical text, Latin runs turned
    -} ceUnitAdvance :: Bool -> Look -> Text -> Rational,
    ceManualKern :: !Bool,
    -- | Whether a Unicode font rule applies to a cluster in this look (root ADR 0549).
    ceUnicodeFont :: Maybe (Look -> Text -> Bool),
    {- | advance of one character of a Latin word in the font the word is
    set in, alone (no tracking, no kerning), in em: the base of its
    protrusion (docs/adr/0222)
    -} ceWordCharAdvance :: Look -> Text -> Char -> Rational,
    -- | the pair kerning of two Japanese characters in a look, in em (docs/adr/0020)
    ceKern :: Look -> Char -> Char -> Rational,
    ceVertical :: !Bool,
    ceKinsokuStrict :: !Bool,
    -- | the named kinsoku set of the paragraph, resolved (root ADR 0675): removed from and added to the prohibitions of ceKinsokuStrict
    ceKinsokuSet :: !KinsokuSet,
    ceHanging :: !Bool,
    ceProtrusion :: !Bool,
    -- | the placement of ruby (golem-layout ADR 0009)
    ceRuby :: !RubyStyle,
    -- | the look of the reading of a ruby in a look, [composition.ruby] reading-style (docs/adr/0369)
    ceRubyReading :: Look -> Maybe Look,
    -- | how adjacent rubies are set, [composition.ruby] adjacent (root ADR 0511)
    ceRubyAdjacent :: !RubyAdjacent,
    -- | the number notation of vertical text when the source names none
    ceVerticalNumbers :: !VerticalNumbers,
    -- | the notation of a page reference in vertical text; Nothing sets the digits sideways (docs/adr/0118)
    ceRefPageNumbers :: !(Maybe VerticalNumbers),
    {- | the patterns of the Latin words of a language span, from its
    language; Nothing is outside a span (docs/adr ADR 0187)
    -} cePatterns :: Maybe Text -> Maybe Patterns,
    -- | page labels of labels decided so far (S2, docs/adr/0260); unknown labels take a one-digit stand-in
    cePageOf :: Text -> Maybe PageLabel,
    -- | the look of the paragraph (golem-driver ADR 0004)
    ceLook :: !Look,
    -- | the look inside an inline element (strong, bold, italic, style, colour)
    ceRestyle :: Look -> Inline -> Look,
    -- | how a sidenote is marked in the text (golem-driver ADR 0006)
    ceSidenoteMarker :: !SidenoteMarker,
    -- | the character style of the symbol marker ※ in the text, [sidenotes] marker-style (docs/adr/0371)
    ceSidenoteMarkStyle :: !(Maybe Text),
    -- | the number of a cited work (golem-driver ADR 0007)
    ceCiteNumber :: SrcSpan -> Text -> Maybe Int,
    ceCitePieces :: SrcSpan -> [CiteItem ()] -> Maybe [CitePiece],
    -- | Optional occurrence-local lookup for one S1 note (root ADR 0470).
    ceCitePiecesAt :: Maybe (Int -> SrcSpan -> [CiteItem ()] -> Maybe [CitePiece]),
    ceCiteOrdinal :: !Int,
    {- | the penalty of a break after a hyphen or dash in a Latin word;
    10000 or more means no such break (golem-layout ADR 0008)
    -} ceExplicitHyphenPenalty :: !Int,
    {- | the penalty of a break between an Arabic digit and the kana or
    kanji after it, 10000 none (docs/adr/0275): [composition]'s
    number-unit-penalty
    -} ceNumberUnitPenalty :: !Int,
    -- | the aki set of the paragraph (docs/adr ADR 0019)
    ceAkiSet :: !AkiSet,
    -- | [notes] mark-format: the text of a note mark, its number in a notation (golem-driver ADR 0025, docs/adr/0177)
    ceNoteMarkFormat :: !MarkFormat,
    {- | [notes] mark-shape = "flat" (docs/adr/0381): in vertical text the
    kanji of the number of a note mark are set flat, each half its advance
    along the line
    -} ceNoteMarkFlat :: !Bool,
    -- | the look of a mark in the text from the look of its place: [notes] mark-style applied (docs/adr/0177)
    ceNoteMarkLook :: Look -> Look,
    -- | the size source of a mark in the text from that of its place (golem-cli ADR 0008, docs/adr/0177)
    ceNoteMarkSource :: SizeSource -> SizeSource,
    -- | [endnotes] mark-format, mark-shape, mark-style: the marks of the endnotes in the text, as those of the notes (root ADR 0412)
    ceEndnoteMarkFormat :: !MarkFormat,
    ceEndnoteMarkFlat :: !Bool,
    ceEndnoteMarkLook :: Look -> Look,
    ceEndnoteMarkSource :: SizeSource -> SizeSource,
    -- | the definition that decided the size of 'ceLook' (golem-cli ADR 0008)
    ceSizeSource :: !SizeSource,
    -- | the size source inside an inline element, as 'ceRestyle' is the look inside it
    ceSizeSourceOf :: SizeSource -> Inline -> SizeSource,
    -- | the source of the boxes of the piece 'itemsFor' makes; set by 'composeInlines'
    ceBoxSource :: !BoxSource,
    {- | where a character of a text is in the source (docs/adr ADR 0195):
    the span and the text of a 'Text' inline and the index of a character
    in the text give a byte offset in the file of the span, or -1 when the
    source does not have the character. The text may not be the source
    as it is (newlines dropped, escapes, values); the default is the
    start of the span. Applied to a span and a text once per inline, so
    that the work can be shared.
    -} ceSourceAt :: SrcSpan -> Text -> Int -> Int,
    -- | where the character at an index of the piece 'itemsFor' makes is in the source; set by 'composeInlines'
    ceBoxAt :: Int -> Int,
    -- | the place of the composition in the structure tree of the PDF (docs/adr ADR 0183); empty for none
    ceSite :: ![Int],
    -- | the leaf of the boxes of the piece 'itemsFor' makes; set by 'composeInlines'
    ceLeaf :: !Int,
    -- | how many inlines at the start are a label, such as the mark of a note (docs/adr ADR 0183)
    ceLabelInlines :: !Int,
    {- | the link of the label: the mark of a note to its mark in the text
    (docs/adr/0267); Nothing is none
    -} ceLabelLink :: !(Maybe LinkTarget),
    {- | the link of the number of a cited work, by the span of the citation
    and the key (docs/adr/0267); Nothing is none
    -} ceCiteLink :: SrcSpan -> Text -> Maybe LinkTarget,
    {- | whether a range of superscript or subscript is set in the glyphs of
    the font (docs/adr/0269): its characters, each in its look; otherwise
    it is set by synthesis
    -} ceScriptGlyphs :: Position -> [(Look, Char)] -> Bool,
    {- | whether the nearest character before the inline set and the nearest
    after it in the run of the characters of the paragraph, characters of
    both scripts outside a span skipped, are Latin (docs/adr ADR 0283); set
    by 'composeInlines' for each inline, False at the ends of the paragraph
    -} ceTextEdges :: !(Bool, Bool),
    {- | with notes numbered per page (docs/adr/0383): how many notes and
    how many sidenotes the book has, the most a mark can take; the marks
    reserve the widest of the numbers up to it. Nothing for any other
    numbering.
    -} ceMarkReserve :: !(Maybe (Int, Int)),
    {- | with notes numbered per page (root ADR 0422): the channel and the
    number in the book of the note a label is on, when its channel is
    numbered per page; a [ref-number] to it reserves the widest number of
    the channel and the layout numbers it again. Nothing for any other label
    -} ceNoteRefOf :: Text -> Maybe (NoteChannel, Int),
    -- | The first note by source and S1 number; a plugin may share one source among notes. Only page-local targets resolve.
    ceCiteNoteRefOf :: SrcSpan -> Int -> Maybe (NoteChannel, Int),
    {- | [composition] nested-kagi = "short" (root ADR 0632): the nested
    kagi brackets of a paragraph take the request of their short glyphs
    -} ceNestedKagi :: !Bool,
    -- | Pieces of an inline math expression: (payload, width in em, (glue width, stretch, shrink), penalty) (root ADR 0640, root ADR 0761).
    ceMathPieces :: Look -> Text -> MathExpr -> [(MathBox, Rational, (Rational, Rational, Rational), Int)],
    -- | Expanded TeX alt text for Formula / ActualText (root ADR 0640, root ADR 0643).
    ceMathAlt :: Text -> MathExpr -> Text,
    -- | The width, the height and the depth of a picture of TikZ by its name, in em (root ADR 0786).
    cePictureSize :: Text -> (Rational, Rational, Rational)
  }

-- | The mark of a sidenote in the text: its number, ※ or nothing.
data SidenoteMarker = MarkerNumber | MarkerSymbol | MarkerNone
  deriving stock (Eq, Show)

defaultComposeEnv :: Sp -> ComposeEnv
defaultComposeEnv fs =
  ComposeEnv
    { ceFontSize = fs,
      ceAdvance = const defaultAdvance,
      ceCellRatio = 1,
      ceWordAdvance = const (sum . map defaultAdvance . T.unpack),
      ceUnitAdvance = \_ _ -> sum . map defaultAdvance . T.unpack,
      ceManualKern = False,
      ceUnicodeFont = Nothing,
      ceWordCharAdvance = \_ _ -> defaultAdvance,
      ceKern = \_ _ _ -> 0,
      ceVertical = False,
      ceKinsokuStrict = True,
      ceKinsokuSet = KinsokuSet [] [] [] [],
      ceHanging = False,
      ceProtrusion = False,
      ceRuby = defaultRubyStyle fs,
      ceRubyReading = const Nothing,
      ceRubyAdjacent = RubyAdjacentJukugo,
      ceVerticalNumbers = VerticalFixed StyleKanji,
      ceRefPageNumbers = Just (VerticalFixed StyleKanji),
      cePatterns = const Nothing,
      cePageOf = const Nothing,
      ceLook = plainLook "body" fs,
      ceRestyle = const,
      ceSidenoteMarker = MarkerNumber,
      ceSidenoteMarkStyle = Nothing,
      ceCiteNumber = \_ _ -> Nothing,
      ceCitePieces = \_ _ -> Nothing,
      ceCitePiecesAt = Nothing,
      ceCiteOrdinal = 0,
      ceExplicitHyphenPenalty = 50,
      ceNumberUnitPenalty = 10000,
      ceAkiSet = defaultAkiSet,
      ceNoteMarkFormat = defaultMarkFormat,
      ceNoteMarkFlat = False,
      ceScriptGlyphs = \_ _ -> False,
      ceNoteMarkLook = \lk -> lk {lkSize = noteMarkSize (Zw (1 % 2)) (lkSize lk)},
      ceNoteMarkSource = const SourceNoteMark,
      ceEndnoteMarkFormat = MarkFormat "" arabic "",
      ceEndnoteMarkFlat = False,
      ceEndnoteMarkLook = \lk -> lk {lkSize = noteMarkSize (Zw (1 % 2)) (lkSize lk)},
      ceEndnoteMarkSource = const SourceNoteMark,
      ceSizeSource = SourceGrid,
      ceSizeSourceOf = const,
      ceBoxSource = noBoxSource,
      ceSourceAt = \sp _ _ -> spanStart sp,
      ceBoxAt = const 0,
      ceSite = [],
      ceLeaf = 0,
      ceLabelInlines = 0,
      ceLabelLink = Nothing,
      ceCiteLink = \_ _ -> Nothing,
      ceTextEdges = (False, False),
      ceMarkReserve = Nothing,
      ceNoteRefOf = const Nothing,
      ceCiteNoteRefOf = \_ _ -> Nothing,
      ceNestedKagi = False,
      ceMathPieces = \_ t expr -> [(MathBoxPiece 0 expr, fromIntegral (T.length t) / 2, (0, 0, 0), 10000)],
      ceMathAlt = const,
      cePictureSize = const (0, 0, 0)
    }
  where
    defaultAdvance c
      | isLatinClass (charClass c) = if isSpace c then 1 / 4 else 1 / 2
      | otherwise = 1

{- | Variation selectors (U+FE00–U+FE0F) and ideographic variation
selectors (U+E0100–U+E01EF): they join the box of the character before
them (golem-pdf ADR 0006).
-}
isVariationSelector :: Char -> Bool
isVariationSelector c = (c >= '\xFE00' && c <= '\xFE0F') || (c >= '\xE0100' && c <= '\xE01EF')

{- | The text of a box without its trailing combining characters
(variation selectors among them), unless nothing else is left: the
character classes come from the base character (golem-pdf ADR 0006,
golem-driver ADR 0036).
-}
baseText :: Text -> Text
baseText t = case T.dropWhileEnd isExtending t of
  base | T.null base -> t
  base -> base

-- | Things the pagination must know about, at an item index.
data Anchor
  = AnchorNote !Int !Int !SrcSpan [[Inline]] -- item index, note number, span, the paragraphs of the body (docs/adr/0263)
  | AnchorSidenote !Int !Int !SrcSpan [[Inline]] -- item index, sidenote number, span, the paragraphs of the body
  | AnchorPageRef !Int !Text
  | -- | item index, the mark of the index or an item of a channel (golem-doc ADR 0007)
    AnchorIndex !Int !SrcSpan
  deriving stock (Eq, Show, Generic)
  deriving anyclass (NFData)

{- | What a box shows (kept in 'bcTag').
'KindRuby' is a mono ruby, 'KindGroupRuby' a group ruby (golem-layout ADR 0009).
'KindAki' is the empty box of an [aki] (golem-layout ADR 0012) and
'KindNoteMark' the mark of a note (golem-driver ADR 0018), 'KindDashes'
a run of full-width dashes (docs/adr ADR 0172) and 'KindFlat' a kanji of
the number of a note mark set flat, a part of the box of the mark only
(docs/adr/0381); they come last so that the values before them keep their
'fromEnum'. 'KindDistribute' is the box of a [distribute] (root ADR
0491), and 'KindDistributeStart' and 'KindDistributeEnd' the empty boxes
around the items of its phrase until they are laid in it.
-}
data BoxKind = KindText | KindRuby | KindTcy | KindRotated | KindKenten | KindPunctuation | KindGroupRuby | KindAki | KindNoteMark | KindDashes | KindFlat | KindWarichu | KindUpright | KindDistribute | KindDistributeStart | KindDistributeEnd | KindKern | KindFit | KindHide | KindUnitIdeograph | KindUnitWestern | KindUnitUprightIdeograph | KindUnitUprightWestern | KindMath
  deriving stock (Eq, Show, Enum, Bounded)

{- | The box of a unit (root ADR 0602): of its class from outside, and set
upright by the rules of vertical text, or as one horizontal run (turned
clockwise in vertical text).
-}
unitBoxKind :: UnitClass -> Bool -> BoxKind
unitBoxKind cls upright = case (cls, upright) of
  (UnitIdeograph, False) -> KindUnitIdeograph
  (UnitWestern, False) -> KindUnitWestern
  (UnitIdeograph, True) -> KindUnitUprightIdeograph
  (UnitWestern, True) -> KindUnitUprightWestern

-- | Whether a box kind is that of a unit (root ADR 0602).
isUnitKind :: BoxKind -> Bool
isUnitKind k = fromEnum k >= fromEnum KindUnitIdeograph

-- | Whether a box kind is that of a unit set upright in vertical text (root ADR 0602).
isUprightUnitKind :: BoxKind -> Bool
isUprightUnitKind k = k `elem` [KindUnitUprightIdeograph, KindUnitUprightWestern]

{- | Whether a box is a unit set as one horizontal run turned clockwise:
a unit of vertical text that is not upright (root ADR 0602).
-}
isSidewaysUnit :: Bool -> BoxContent -> Bool
isSidewaysUnit vertical c = vertical && boxKind c `elem` [KindUnitIdeograph, KindUnitWestern]

boxKind :: BoxContent -> BoxKind
boxKind = toEnum . bcTag

isKernBox :: BoxContent -> Bool
isKernBox c = boxKind c == KindKern

-- ------------------------------------------------------------------ pieces

-- One unit of composition before items are generated, with its look.
data Piece
  = PChar !Look !Char !Text -- the character and its variation selectors; kenten is in the look
  | PWord !Look !Text ![Int] !(Maybe WordShys) -- a Latin word (no spaces), where the soft hyphens taken out of it were (docs/adr ADR 0272), and what they make of it in the joined word (docs/adr ADR 0285)
  | PLocator !Look !Text !Text !Text !Bool ![(Int -> Int, Piece)] -- structured literal locator, with only its joining boundary held
  | PSpace !Look !Bool !Int -- inter-word space, whether held, and how many source spaces it represents
  | PBox !Look !Text !BoxKind !Sp -- ruby, tcy, …: an unbreakable box of a given width
  | PMathBox !Look !MathBox !Sp -- inline math piece or display row payload (root ADR 0761)
  | PWarichu !Look !Text !Text !Sp
  | PRuby !Look !RubyKind !Text ![Look] !(Maybe Text) -- ruby: the base, the look of each base character (golem-layout ADR 0011) and the reading (none for a segment without one)
  | PRubyBreak -- a break allowed between mono ruby bases
  | PForcedBreak -- a hard line break: the line ends as a paragraph does (docs/adr ADR 0016)
  | PAki !Look !AkiAmount -- [aki]: a fixed space, no break around it (docs/adr ADR 0019)
  | PKern !Look !Rational -- fixed signed adjustment at a text boundary (root ADR 0551)
  | PHide !Look !AkiAmount
  | PFill !Look -- [fill]: a space that stretches without bound, no break around it (root ADR 0491)
  | PDistributeStart !Look !AkiAmount -- the start of the phrase of a [distribute] and its width (root ADR 0491)
  | PDistributeEnd -- the end of the phrase of a [distribute]
  | PCode !Look !Text !Sp !Sp -- a run of code without spaces and tabs (golem-driver ADR 0017), the padding before and after it (golem-driver ADR 0029)
  | PDashes !Look !Text -- a run of two or more full-width dashes: one box, an em for each (docs/adr ADR 0172)
  | PMark !Look !Look ![MarkPart] !Sp !Sp !(Maybe MarkNumber) -- the mark of a note in the text: the look of its place, its own, its parts, the padding of code before and after it (docs/adr/0177) and its number when notes are numbered per page (docs/adr/0383)
  | PAnchor (Int -> Anchor)
  | {- | a soft hyphen (docs/adr ADR 0272): the look of its text, whether it
    is in the word piece before it, and why it is not a break, when it is
    not one; no items
    -}
    PShy !Look !Bool !(Maybe SoftHyphenNote)
  | -- | Breakable glue between inline math pieces: width, stretch, shrink, penalty (root ADR 0640).
    PMathGlue !Look !Sp !Sp !Sp !Int

{- | What the soft hyphens of the joined word make of a word piece (docs/adr
ADR 0285): the breaks inside it, the starts of its elements in an
element of the joined word with a soft hyphen (no hyphens of the
patterns), and whether a break of a soft hyphen is right after it, before
the next word piece of the joined word.
-}
data WordShys = WordShys
  { wsCuts :: ![Int],
    wsNoPatterns :: ![Int],
    wsBreakAfter :: !Bool
  }
  deriving stock (Eq, Show)

-- | Environments of siblings, without a mutable lookup counter.
citationEnvironments :: ComposeEnv -> [InlineF r] -> [(ComposeEnv, InlineF r)]
citationEnvironments env xs = case ceCitePiecesAt env of
  Nothing -> map (env,) xs
  Just _ -> [(env {ceCiteOrdinal = ceCiteOrdinal env + offset}, value) | (offset, value) <- citationOffsets xs]

citationLookup :: ComposeEnv -> SrcSpan -> [CiteItem ()] -> Maybe [CitePiece]
citationLookup env sp items =
  (ceCitePiecesAt env >>= (\lookupAt -> lookupAt (ceCiteOrdinal env) sp items)) <|> ceCitePieces env sp items

-- | The pieces of the mark of a citation: the prepared ones, or those of the default style.
citeMark :: ComposeEnv -> SrcSpan -> [CiteItem ()] -> [CitePiece]
citeMark env sp is = fromMaybe (citationPieces renderIRNumber [(i, ceCiteNumber env sp (citKey i)) | i <- is]) (citationLookup env sp is)

-- | Whether a piece of a mark has markup (root ADR 0790).
isCiteInlines :: CitePiece -> Bool
isCiteInlines = \case
  CiteInlines {} -> True
  _ -> False

-- | The pieces of a mark, each in the environment of its place among their texts.
citePieceEnvs :: ComposeEnv -> SrcSpan -> [CitePiece] -> [(ComposeEnv, CitePiece)]
citePieceEnvs env sp pieces = [(env {ceTextEdges = e}, piece) | (e, piece) <- zip (textEdges env [Text sp (citationText [piece]) | piece <- pieces]) pieces]

piecesAll :: ComposeEnv -> [Inline] -> [(Sourced, Piece)]
piecesAll env xs = concatMap one (rubyRuns (ceRubyAdjacent env) snd (citationEnvironments env xs))
  where
    one = \case
      Left (here, inl) -> piecesOf here inl
      -- a run of rubies set as one (root ADR 0511)
      Right run@(((here, _), _, _) : _) -> rubyRunPieces here [(sp, a) | (_, sp, a) <- run]
      Right [] -> []

-- | Display text before line breaking, including resolved numbers and only the base of ruby.
displayedInlines :: ComposeEnv -> [Inline] -> Text
displayedInlines env = foldMap (display . snd) . piecesAll env
  where
    display = \case
      PChar _ ch selectors -> T.cons ch selectors
      PWord _ text _ _ -> text
      PLocator _ label delimiter value after _ -> citationText [CiteLocatorFormatted label delimiter value after]
      PSpace {} -> " "
      PBox _ text _ _ -> text
      PMathBox {} -> mathBoxMark
      PWarichu _ a b _ -> a <> b
      PRuby _ _ base _ _ -> base
      PRubyBreak -> ""
      PForcedBreak -> "\n"
      PAki {} -> ""
      PKern {} -> ""
      PHide {} -> ""
      PFill {} -> ""
      PDistributeStart {} -> ""
      PDistributeEnd -> ""
      PCode _ text _ _ -> text
      PDashes _ text -> text
      PMark _ _ parts _ _ _ -> markPartsText parts
      PAnchor _ -> ""
      PShy {} -> ""
      PMathGlue {} -> ""

composeInlines :: ComposeEnv -> [Inline] -> ([Item], [Anchor])
composeInlines env inls = let (items, anchors, _) = composeInlinesTree env inls in (items, anchors)

{- | 'composeInlines' with the structure of the inlines (docs/adr ADR 0183):
the leaves of the boxes, numbered in the order of the inlines, inside the
elements of ruby, references, notes and code.
-}
composeInlinesTree :: ComposeEnv -> [Inline] -> ([Item], [Anchor], [InlineNode])
composeInlinesTree env inls =
  let (nodes, sourced0) = fmap (shortKagiPieces env . mergeSpaces) (structured env {ceManualKern = any hasKern inls} inls)
      sourced = [(src, p) | (_, src, p) <- sourced0]
      leaves = [l | (l, _, _) <- sourced0]
      -- padCode and scriptRanges keep one piece for each piece
      unpadded = map snd sourced
      pieces
        | trial2 = (if any (maybe False isScript . pieceLook) unpadded then scriptRanges env else id) (if any (maybe False lkCode . pieceLook) unpadded then padCode unpadded else unpadded)
        | otherwise = scriptRanges env (padCode unpadded)
      envs = if trial3 then lookEnvs env pieces else map (const env) pieces
      (revItems, _, anchors, codeSpaces, revBounds) =
        foldl' emit ([], 0, [], IntSet.empty, []) (zip5 (zip leaves envs) (map fst sourced) prevs (zip leads pieces) nexts)
      items = reverse revItems
      locatorBounds = reverse revBounds
      pushItems (!acc, !n) = foldl' (\(!a, !k) x -> (x : a, k + 1)) (acc, n)
      emit (!acc, !len, as, cs, bounds) (_, _, _, (_, PAnchor f), _) = (acc, len, (len, f) : as, cs, bounds)
      emit (!acc, !len, as, cs, bounds) ((l, envHere), (src, offs, _), pv, (lead, PLocator lk label delimiter value after inner), nx) =
        let (new, boundary) = locatorItems envHere {ceBoxSource = src, ceBoxAt = offs, ceLeaf = l} lead pv nx lk label delimiter value after inner
            (acc', len') = pushItems (acc, len) new
            bounds' = foldl' (\bs (a, b) -> (len + a, len + b) : bs) bounds boundary
         in (acc', len', as, cs, bounds')
      -- the boxes of a piece carry its source (golem-cli ADR 0008) and its leaf (docs/adr ADR 0183)
      emit (!acc, !len, as, cs, bounds) ((l, envHere), (src, offs, _), pv, (lead, p), nx) =
        let new = itemsFor envHere {ceBoxSource = src, ceBoxAt = offs, ceLeaf = l} lead pv p nx
            -- the glue of a space of inline code, by its index (golem-layout ADR 0037)
            cs' = case p of
              PSpace lk _ _ | lkCode lk -> IntSet.union cs (IntSet.fromList [len + k | (k, Glue {}) <- zip [0 ..] new])
              _ -> cs
            (acc', len') = pushItems (acc, len) new
         in (acc', len', as, cs', bounds)
      -- the neighbours of each piece, anchors and breaks between mono ruby bases skipped
      solid = \case
        PAnchor _ -> False
        PShy {} -> False
        PKern {} -> False
        PMathGlue {} -> False
        PRubyBreak -> False
        _ -> True
      prevs = scanl (\acc p -> if solid p then Just p else acc) Nothing pieces
      {- whether the words right before each piece, with no item between
      them, have a character that is not a hyphen or a dash (docs/adr ADR
      0280): Nothing after any other piece that makes items -}
      leads = map (== Just True) (scanl latinBefore Nothing pieces)
      latinBefore acc = \case
        PWord lk w _ _ | not (isScript lk) -> Just (acc == Just True || T.any (\c -> not (isExtending c) && c `notElem` ("-‐–—" :: String)) w)
        PLocator lk label delimiter value after _ -> foldl' latinBefore acc (textPieces lk (citationText [CiteLocatorFormatted label delimiter value after]))
        q | solid q -> Nothing
        _ -> acc
      nexts = drop 1 (scanr (\p acc -> if solid p then Just p else acc) Nothing pieces)
      spaced = holdLocatorGaps items locatorBounds ((if trial1 then normalize else normalizeOld) env codeSpaces (if trial2 && not (any kerned items) then items else kernPairs env items))
      kerned = \case
        Box _ c -> lkKerning (bcLook c) == KernMetrics
        _ -> False
      -- anchors index the normalized items: the spacing inserted before a box shifts it, a space taken out the items after it
      positions = alignPositions items spaced
      {- the spaces between words (golem-layout ADR 0032) and the spaces of
      inline code (golem-layout ADR 0037) before the end of the paragraph
      and before a forced break go; kernPairs keeps the items one for one -}
      dropped = (if trial2 then trailingSpaces' else trailingSpaces) (if trial2 && IntSet.null codeSpaces then IntSet.empty else IntSet.fromList [j | (i, j) <- positions, IntSet.member i codeSpaces]) spaced
      normalized
        | trial2 && IntSet.null dropped = spaced
        | otherwise = [x | (k, x) <- zip [0 ..] spaced, not (IntSet.member k dropped)]
      at0 i = let j = fromMaybe (length spaced) (lookup i positions) in j - IntSet.size (fst (IntSet.split j dropped))
      -- the ranges that do not break (docs/adr ADR 0272): a penalty goes before each space they hold
      (kept, held) = keepRanges normalized
      at1 i = let j = at0 i in j + IntSet.size (fst (IntSet.split j held))
      -- the phrase of each [distribute] laid in its box (root ADR 0491)
      (laid, at2) = layDistributes env kept
   in (finish laid, [f (at2 (at1 i)) | (i, f) <- reverse anchors], nodes)
  where
    finish its = its <> lineEnd

{- | Preserve Unicode graphemes when there is a manual boundary. Keep the
ordinary text splitter for paragraphs that have no manual kerning.
-}
hasKern :: Inline -> Bool
hasKern = \case
  Kern {} -> True
  Color _ _ xs -> any hasKern xs
  CharStyle _ _ xs -> any hasKern xs
  OpenTypeFeatures _ _ _ xs -> any hasKern xs
  FontAxes _ _ _ xs -> any hasKern xs
  FontFallback _ _ xs -> any hasKern xs
  Outlined _ xs -> any hasKern xs
  Kenten _ _ xs -> any hasKern xs
  Lang _ _ xs -> any hasKern xs
  Link _ _ xs -> any hasKern xs
  Resolved _ _ _ xs -> any hasKern xs
  Distribute _ _ xs -> any hasKern xs
  Boxed _ _ xs -> any hasKern xs
  _ -> False

{- | The phrase of each [distribute] laid in one box (root ADR 0491): the
items from the empty box of its start to that of its end become one box
of the width written, the phrase spread over it as fit-characters spreads
a paragraph ('fitItems'). A phrase wider than that stays at its natural
length, its glue at its natural width and no penalties, and the box is as
wide as it. With the item each item went to.
-}
layDistributes :: ComposeEnv -> [Item] -> ([Item], Int -> Int)
layDistributes env items
  | trial2 && not (any isStart items) = (items, id)
  | otherwise = layDistributes' env items
  where
    isStart = \case
      Box _ c -> boxKind c == KindDistributeStart
      _ -> False

{- | The environment for each piece, in which the advances of the characters
of its look come from one function: pieces of one look next to each other
share it, so that what depends on the look alone is found once.
-}
lookEnvs :: ComposeEnv -> [Piece] -> [ComposeEnv]
lookEnvs env = go Nothing
  where
    go _ [] = []
    go cur (p : rest) = case (pieceLook p, cur) of
      (Nothing, Nothing) -> env : go cur rest
      (Nothing, Just (_, e)) -> e : go cur rest
      (Just lk, Just (lk', e)) | same lk lk' -> e : go cur rest
      (Just lk, _) ->
        let adv = ceAdvance env lk
            e = env {ceAdvance = \l -> if same l lk then adv else ceAdvance env l}
         in e : go (Just (lk, e)) rest
    same :: Look -> Look -> Bool
    same a b = isTrue# (reallyUnsafePtrEquality# a b)

layDistributes' :: ComposeEnv -> [Item] -> ([Item], Int -> Int)
layDistributes' env items =
  let groups = cut items
      starts = Map.fromList (zip (scanl (+) 0 (map fst groups)) (scanl (+) 0 (map (length . snd) groups)))
   in (concatMap snd groups, \i -> maybe i snd (Map.lookupLE i starts))
  where
    -- each item alone, or the items of a phrase with its start and its end as one box
    cut = \case
      [] -> []
      Box _ c : rest
        | boxKind c == KindDistributeStart,
          Just (w, _) <- bcInner c ->
            let (inner, more, ended) = untilEnd (0 :: Int) [] rest
             in (1 + length inner + (if ended then 1 else 0), [laid c w inner]) : cut more
      x : rest -> (1, [x]) : cut rest
    -- the items up to the end of the phrase, a phrase inside it whole; whether the end is there
    untilEnd depth acc = \case
      [] -> (reverse acc, [], False)
      x@(Box _ c) : rest
        | boxKind c == KindDistributeEnd, depth == 0 -> (reverse acc, rest, True)
        | boxKind c == KindDistributeEnd -> untilEnd (depth - 1) (x : acc) rest
        | boxKind c == KindDistributeStart -> untilEnd (depth + 1) (x : acc) rest
      x : rest -> untilEnd depth (x : acc) rest
    laid c w inner =
      let phrase = fst (layDistributes env inner)
          (box, boxes) = case fitItems env w phrase of
            Just (fitted, _) | all isBox fitted -> (w, fitted)
            Just _ -> (w, [])
            Nothing -> let ns = natural phrase in (sum (map itemWidth ns), ns)
       in Box box c {bcTag = fromEnum KindDistribute, bcInner = Just (w, boxes)}
    natural = concatMap $ \case
      Box bw c -> [Box bw c {bcExpandable = False, bcProtrudeStart = 0, bcProtrudeEnd = 0, bcEdgeStart = 0, bcEdgeEnd = 0}]
      Glue {itemWidth = gw} | gw > 0 -> [Box gw (BoxContent "" False 0 0 (fromEnum KindAki) (ceLook env) 0 0 [] 0 0 (ceBoxSource env) Nothing noLeaf (-1) Nothing Nothing Nothing)]
      _ -> []
    isBox = \case
      Box {} -> True
      _ -> False

{- | The items of a paragraph of fit-characters set to the width @w@ (root
ADR 0466), with the item each item went to; Nothing when its graphemes
are wider than @w@. The graphemes are the boxes of the text, a Latin word
split into its grapheme clusters, and the spaces between words. The other
glue (the aki of punctuation, the space between Japanese and Latin text)
goes with the grapheme before it, or the first one, at its natural width;
the penalties go. What @w@ leaves goes between the graphemes as empty
boxes, evenly, the remainder of the rounding to sp 1 sp at a time from
the first space, none at the ends; one grapheme is put at the centre, the
odd sp after it. Nothing breaks the line but its end, and nothing in it
stretches, shrinks, expands or sticks out.
-}
fitItems :: ComposeEnv -> Sp -> [Item] -> Maybe ([Item], Int -> Int)
fitItems = fitItemsWith (FitEnds False False False)

{- | How 'fitItemsWith' takes the ends of the items of a set line (root ADR
0491): the penalty that ends them, with its width (a hyphen), as a
grapheme of its own, and the box that sticks out at the start or at the
end as a part of the grapheme next to it, so that the space is spread
over the other graphemes and the box keeps sticking out.
-}
data FitEnds = FitEnds
  { fitHyphen :: !Bool,
    fitHangStart :: !Bool,
    fitHangEnd :: !Bool
  }
  deriving stock (Eq, Show)

-- | 'fitItems' with the ends of a set line taken as given.
fitItemsWith :: FitEnds -> ComposeEnv -> Sp -> [Item] -> Maybe ([Item], Int -> Int)
fitItemsWith ends env w items0
  | null graphemes = Just (items0, id)
  | natural > w = Nothing
  | otherwise = Just (map snd out, at)
  where
    -- the end of the paragraph: a penalty of no break, the glue of fill and the forced break
    (body, end) = case reverse items0 of
      f@(Penalty _ q _) : g@Glue {} : p@(Penalty _ n _) : rest | n >= 10000, q <= -10000 -> (reverse rest, [p, g, f])
      _ -> (items0, [])
    tokens = concatMap token (zip [0 :: Int ..] body)
    token (i, it) = case it of
      Box bw c | isKernBox c -> [Right (Just i, Box bw (still c))]
      Box bw c -> case splitBox c of
        Just parts -> [Left [(Just i, b)] | b <- parts]
        Nothing -> [Left [(Just i, Box bw (still c))]]
      Glue {itemWidth = gw, itemKind = k}
        | gw <= 0 -> []
        | k `elem` [WordSpaceGlue, OtherGlue] || isJust (outlinedSpaceCount k) -> [Left [(Just i, spacer gw)]]
        | otherwise -> [Right (Just i, spacer gw)]
      -- the hyphen that ends a set line (root ADR 0491)
      Penalty {itemWidth = pw} | fitHyphen ends, i == length body - 1, pw > 0 -> [Left [(Just i, it)]]
      Penalty {} -> []
    -- the graphemes, each with the glue that goes with it; a box that sticks out with the one next to it
    graphemes = hangEnd (hangStart (place [] [] tokens))
    hangStart = \case
      a : b : rest | fitHangStart ends -> (a <> b) : rest
      gs -> gs
    hangEnd gs = case reverse gs of
      a : b : rest | fitHangEnd ends -> reverse ((b <> a) : rest)
      _ -> gs
    place acc revLead = \case
      Left g : rest -> place (foldl' (flip (:)) revLead g : acc) [] rest
      Right a : rest -> case acc of
        d : ds -> place ((a : d) : ds) revLead rest
        [] -> place [] (a : revLead) rest
      [] -> reverse (map reverse (if null revLead then acc else revLead : acc))
    natural = sum [itemWidth it | g <- graphemes, (_, it) <- g]
    left = w - natural
    count = length graphemes
    laid = case graphemes of
      [g] ->
        let before = Sp (unSp left `div` 2)
         in [(Nothing, spacer before) | before > 0] <> g <> [(Nothing, spacer (left - before)) | left - before > 0]
      _ ->
        let (q, r) = unSp left `divMod` fromIntegral (count - 1)
            gaps = [Sp (q + (if k < r then 1 else 0)) | k <- [0 .. fromIntegral count - 2]] <> [0]
         in concat (zipWith (\g gap -> g <> [(Nothing, spacer gap) | gap > 0]) graphemes gaps)
    out = laid <> [(Just (length body + k), it) | (k, it) <- zip [0 ..] end]
    firsts = Map.fromListWith min [(i, p) | (p, (Just i, _)) <- zip [0 :: Int ..] out]
    at i = maybe (length out) snd (Map.lookupGE i firsts)
    -- a box of text that does not stretch, expand or stick out
    still c = c {bcExpandable = False, bcProtrudeStart = 0, bcProtrudeEnd = 0, bcEdgeStart = 0, bcEdgeEnd = 0}
    spacer x = Box x (BoxContent "" False 0 0 (fromEnum KindAki) (ceLook env) 0 0 [] 0 0 (ceBoxSource env) Nothing noLeaf (-1) Nothing Nothing Nothing)
    {- a Latin word of more than one grapheme, as a box for each: its
    advance in the look of the word, and the tracking after each
    character; where each starts in the source, after the bytes of those
    before it -}
    splitBox c
      | boxKind c `elem` [KindText, KindRotated],
        null (bcBaseLooks c),
        isNothing (bcWarichu c),
        isNothing (bcMark c),
        bcPadStart c == 0,
        bcPadEnd c == 0,
        gs@(_ : _ : _) <- joinTieBars (graphemeClusters (bcText c)) =
          let lk = bcLook c
              tr = Sp (round (toInteger (lkTracking lk) * unSp (lkSize lk) % 1000))
              bytes = scanl (+) 0 (map lengthWord8 gs)
              characters = scanl (+) 0 (map T.length gs)
           in Just
                [ Box
                    (zwToSp (lkSize lk) (ceWordAdvance env lk g) + tr * fromIntegral (T.length g))
                    ( still
                        c
                          { bcText = g,
                            bcSource = sliceBoxSource (bcSource c) (bcText c) start g,
                            bcAt = if bcAt c >= 0 then bcAt c + byte else bcAt c
                          }
                    )
                | (g, start, byte) <- zip3 gs characters bytes
                ]
      | otherwise = Nothing

{- | The spaces between words on both sides of inline boundaries as one
(docs/adr ADR 0284): of two or more spaces outside code with nothing but
anchors and soft hyphens between them, the first is kept and the others
go, with their sources. A space of inline code is no such space
(golem-layout ADR 0017).
-}
mergeSpaces :: [(Int, Sourced, Piece)] -> [(Int, Sourced, Piece)]
mergeSpaces = go False
  where
    go _ [] = []
    go afterSpace (x@(_, _, p) : rest) = case p of
      PSpace lk _ _ | not (lkCode lk) -> if afterSpace then go True rest else x : go True rest
      PAnchor _ -> x : go afterSpace rest
      PShy {} -> x : go afterSpace rest
      _ -> x : go False rest

-- | The structure of the inlines of 'composeInlinesTree', without composing them.
inlineStructure :: ComposeEnv -> [Inline] -> [InlineNode]
inlineStructure env = fst . structured env

{- | The soft hyphens of inlines that are not breaks (docs/adr ADR 0272),
those in the bodies of their notes and sidenotes among them, in the order
of the inlines: the span of the text each is in, where it is in the
source ('ceSourceAt'; -1 where the source does not have it), and why.
-}
softHyphenSites :: ComposeEnv -> [Inline] -> [(SrcSpan, Int, SoftHyphenNote)]
softHyphenSites env inls =
  let (nodes, sourced) = structured env inls
      here = [(snd src, offs (at' 0), note) | (_, (src, offs, _), piece) <- sourced, (at', PShy _ _ (Just note)) <- inside piece]
      inside (PLocator _ _ _ _ _ inner) = inner
      inside piece = [(id, piece)]
   in here <> concatMap (softHyphenSites env) (concatMap bodies nodes)
  where
    bodies = \case
      -- each paragraph of the body of a note (docs/adr/0263)
      NodeNote _ _ _ b -> b
      NodeSidenote _ _ b -> b
      -- the body of an endnote is in its list, composed there (root ADR 0412)
      NodeEndnote _ _ -> []
      NodeElem _ ns -> concatMap bodies ns
      NodeLink _ _ ns -> concatMap bodies ns
      NodeLeaf _ -> []

{- | The structure of composed inlines (docs/adr ADR 0183): leaves of
content, and the elements Golem makes from the inlines.
-}
data InlineNode
  = NodeLeaf !Int
  | NodeElem !InlineRole ![InlineNode]
  | {- | the body of a note marked here: its span, its place among the notes
    of that span ('noteAnchors' of golem-driver), its number and its body
    -}
    NodeNote !SrcSpan !Int !Int [[Inline]]
  | -- | the body of a sidenote marked here: its span, its number and the paragraphs of its body
    NodeSidenote !SrcSpan !Int [[Inline]]
  | {- | an endnote marked here, whose body is in the list at the end of the
    chapter (root ADR 0412): its span and its place among the notes of that
    span
    -}
    NodeEndnote !SrcSpan !Int
  | {- | a link (docs/adr ADR 0182, docs/adr/0267): its target, the inlines
    of the text it draws and what it holds
    -}
    NodeLink !LinkTarget [Inline] [InlineNode]
  deriving stock (Eq, Show)

-- | The elements of inlines: the label of 'ceLabelInlines', ruby, its base and reading, a reference, code and a language span (docs/adr ADR 0187).
data InlineRole = RoleLabel | RoleRuby | RoleRubyBase | RoleRubyText | RoleReference | RoleCode | RoleLang !Text | RoleUnderline | RoleStrikethrough | RoleHide | RoleAlt !Text | RoleFormula !Text | RolePicture !Text
  deriving stock (Eq, Show)

-- the state of 'structured': the next leaf, the leaf of the content, the notes seen by their span
data LeafState = LeafState !Int !Int !(Map.Map SrcSpan Int)

{- | The pieces of inlines with their leaves and sources, and the structure
of the inlines. Leaf 0 is the content at the start; each element takes
new leaves, and the content after it a new one.
-}
structured :: ComposeEnv -> [Inline] -> ([InlineNode], [(Int, Sourced, Piece)])
structured env inls =
  let (labelled, rest) = splitAt (ceLabelInlines env) inls
      st0 = LeafState 1 0 Map.empty
   in if null labelled
        then let (_, ns, ps) = walkAll env st0 rest in (NodeLeaf 0 : ns, joinShys (joinOutlineWords ps))
        else
          let -- the label a link of its own, unless the text is in one (docs/adr/0267)
              link = if isJust (lkLink (ceLook env)) then Nothing else ceLabelLink env
              labelEnv = maybe env (\t -> env {ceLook = (ceLook env) {lkLink = Just t}}) link
              (st1, ns1, ps1) = walkAll labelEnv st0 labelled
              (st2, after) = freshLeaf st1
              (_, ns2, ps2) = walkAll (case ceCitePiecesAt env of Nothing -> env; Just _ -> env {ceCiteOrdinal = ceCiteOrdinal env + citationCount labelled}) st2 rest
              inner = NodeLeaf 0 : ns1
           in (NodeElem RoleLabel (maybe inner (\t -> [NodeLink t labelled inner]) link) : after : ns2, joinShys (joinOutlineWords (ps1 <> ps2)))

walkAll :: ComposeEnv -> LeafState -> [Inline] -> (LeafState, [InlineNode], [(Int, Sourced, Piece)])
walkAll env st0 xs = foldl' step (st0, [], []) (rubyRuns (ceRubyAdjacent env) (snd . fst) (zip (citationEnvironments env xs) (textEdges env xs)))
  where
    step (st, ns, ps) item =
      let (st', ns', ps') = case item of
            Left ((here, inl), e) -> walk here {ceTextEdges = e} st [] inl
            -- a run of rubies set as one (root ADR 0511), from its first
            Right run@((((here, inl), e), _, _) : _) -> walk here {ceTextEdges = e} st [(sp, a) | (_, sp, a) <- run] inl
            Right [] -> (st, [], [])
       in (st', ns <> ns', ps <> ps')

{- | The edges of each of inlines (docs/adr ADR 0283): whether the nearest
character before it and the nearest after it in the run of the characters
of the paragraph are Latin, those beyond the inlines given by the
environment. An inline that stops the search, or holds no text of the
run, has False on both sides: what it holds does not read them.
-}
textEdges :: ComposeEnv -> [Inline] -> [(Bool, Bool)]
textEdges env xs =
  let (outerBefore, outerAfter) = ceTextEdges env
      befores = case ceCitePiecesAt env of
        Nothing -> scanl (\acc x -> fromMaybe acc (edgeOf True env x)) outerBefore xs
        Just _ -> scanl (\acc (here, x) -> fromMaybe acc (edgeOf True here x)) outerBefore (citationEnvironments env xs)
      afters = case ceCitePiecesAt env of
        Nothing -> drop 1 (scanr (\x acc -> fromMaybe acc (edgeOf False env x)) outerAfter xs)
        Just _ -> drop 1 (scanr (\(here, x) acc -> fromMaybe acc (edgeOf False here x)) outerAfter (citationEnvironments env xs))
   in [if inRun x then (b, a) else (False, False) | (x, b, a) <- zip3 xs befores afters]
  where
    inRun = \case
      Text {} -> True
      Color {} -> True
      CharStyle {} -> True
      OpenTypeFeatures {} -> True
      FontAxes {} -> True
      FontFallback {} -> True
      Outlined {} -> True
      VariationGlyph {} -> True
      DirectCid {} -> True
      Link {} -> True
      Lang {} -> True
      Resolved {} -> True
      Kenten {} -> True
      _ -> False

{- | The nearest character of an inline that decides the role of a
character of both scripts outside a span next to it (docs/adr ADR 0283),
from its end or from its start: Just whether it is a Latin character,
Just False for a space and for an inline that stops the search (ruby,
tate-chu-yoko, a number, inline code, the mark of a note, a forced break,
an [aki]), Nothing where it holds none: characters of both scripts
outside a span, soft hyphens, and the inlines of no items (anchors). A
citation mark answers with the characters of its text, as a text of
them does (docs/adr ADR 0298).
-}
edgeOf :: Bool -> ComposeEnv -> Inline -> Maybe Bool
edgeOf fromEnd env inl = case inl of
  Text _ t
    | breaksAsCode lk -> if T.null t then Nothing else Just False
    | otherwise -> textEdge t
  Color _ _ xs -> inner restyled xs
  CharStyle _ _ xs -> inner restyled xs
  OpenTypeFeatures _ _ _ xs -> inner restyled xs
  FontAxes _ _ _ xs -> inner restyled xs
  FontFallback _ _ xs -> inner restyled xs
  Outlined _ xs -> inner restyled xs
  VariationGlyph _ base _ _ -> textEdge (T.singleton base)
  DirectCid _ _ _ _ t -> textEdge t
  Link _ _ xs -> inner restyled xs
  Lang _ l xs -> inner env {ceLook = lk {lkLang = Just l}} xs
  Resolved _ _ _ xs -> inner env xs
  Kenten _ sh xs -> inner env {ceLook = lk {lkKenten = Just (fromMaybe KentenSesame (sh >>= kentenShapeFromName))}} xs
  -- a citation mark: the characters of its text, read as text (docs/adr ADR 0298)
  Cite sp is -> textEdge (citationText (citeMark env sp is))
  IndexMark {} -> Nothing
  Kern {} -> Nothing
  ChannelItem {} -> Nothing
  ProofComment {} -> Nothing
  Deferred {} -> Nothing
  Sidenote {} | ceSidenoteMarker env == MarkerNone -> Nothing
  _ -> Just False
  where
    lk = ceLook env
    restyled = env {ceLook = ceRestyle env lk inl}
    ordered :: [a] -> [a]
    ordered = if fromEnd then reverse else id
    inner e ys = case ceCitePiecesAt e of
      Nothing -> listToMaybe (mapMaybe (edgeOf fromEnd e) (ordered ys))
      Just _ -> listToMaybe (mapMaybe (uncurry (edgeOf fromEnd)) (ordered (citationEnvironments e ys)))
    -- the nearest character of a text that is not of both scripts outside a span, past soft hyphens
    textEdge t =
      let bases = [T.head u | u <- clusters (T.filter (/= softHyphen) t)]
       in listToMaybe [latinWordChar lk c | c <- ordered bases, not (isNothing (lkLang lk) && isJoinerCharacter c)]

{- | Whether a character of a look is one of a Latin word, outside a span by
its own class: an IPA word is one too (root ADR 0601).
-}
latinWordChar :: Look -> Char -> Bool
latinWordChar lk c = isLatinClass (lookClass lk c) && not (isSpace c)

-- a new leaf for the content after an element
freshLeaf :: LeafState -> (LeafState, InlineNode)
freshLeaf (LeafState next _ seen) = (LeafState (next + 1) next seen, NodeLeaf next)

-- | The pieces and the structure of one inline.
walk :: ComposeEnv -> LeafState -> [(SrcSpan, RubyAnnotation)] -> Inline -> (LeafState, [InlineNode], [(Int, Sourced, Piece)])
walk env st@(LeafState next cur seen) run inl = case inl of
  Color _ _ xs -> walkAll restyledEnv st xs
  OpenTypeFeatures _ _ _ xs -> walkAll restyledEnv st xs
  FontAxes _ _ _ xs -> walkAll restyledEnv st xs
  FontFallback _ _ xs -> walkAll restyledEnv st xs
  Outlined _ xs -> walkAll restyledEnv st xs
  CharStyle _ _ xs
    -- code inside text that is not code is an element (docs/adr ADR 0183)
    | lkCode (ceLook restyledEnv) && not (lkCode lk) -> element RoleCode (\st' -> walkAll restyledEnv st' xs)
    {- a style that draws a line of its own is a Span of the line, the
    strikethrough inside the underline (docs/adr/0270) -}
    | otherwise ->
        let inner = ceLook restyledEnv
            starts f = isJust (f inner) && f inner /= f lk
            body s = walkAll restyledEnv s xs
            struck s = if starts lkStrikethrough then elementAt RoleStrikethrough s body else body s
         in if starts lkUnderline then elementAt RoleUnderline st struck else struck st
  Kenten _ sh xs -> walkAll env {ceLook = lk {lkKenten = Just (fromMaybe KentenSesame (sh >>= kentenShapeFromName))}} st xs
  -- a language span is an element of its language (docs/adr ADR 0187)
  Lang _ l xs -> element (RoleLang l) (\st' -> walkAll env {ceLook = lk {lkLang = Just l}} st' xs)
  Ruby sp _ a -> rubySegments (if null run then [(sp, a)] else run)
  Note sp num _ body ->
    let k = Map.findWithDefault 0 sp seen
        -- the mark a link to the body of its note, keyed by its place among the notes of its span (docs/adr/0267)
        link = started (keyed k (lkLink (ceLook restyledEnv)))
        (anchor, _) = splitAt 1 (piecesOf env inl)
        (_, mark) = splitAt 1 (piecesOf (withLink link env) inl)
        st1 = LeafState (next + 1) cur (Map.insert sp (k + 1) seen)
        (st2, after) = freshLeaf st1
        MarkFormat pre notation suf = ceNoteMarkFormat env
        markText = [Text sp (markPartsText (markParts (ceVertical env) pre notation (toInteger num) suf))]
     in (st2, [NodeElem RoleReference (linkedNodes link markText [NodeLeaf next]), NodeNote sp k num (noteParagraphsIn lk sp body), after], [(cur, src, p) | (src, p) <- anchor] <> [(next, src, p) | (src, p) <- mark])
  -- the mark of an endnote, a link to its body in the list at the end of the chapter (root ADR 0412)
  Endnote sp num _ _ ->
    let k = Map.findWithDefault 0 sp seen
        link = started (keyed k (lkLink (ceLook restyledEnv)))
        mark = piecesOf (withLink link env) inl
        st1 = LeafState (next + 1) cur (Map.insert sp (k + 1) seen)
        (st2, after) = freshLeaf st1
        MarkFormat pre notation suf = ceEndnoteMarkFormat env
        markText = [Text sp (markPartsText (markParts (ceVertical env) pre notation (toInteger num) suf))]
     in (st2, [NodeElem RoleReference (linkedNodes link markText [NodeLeaf next]), NodeEndnote sp k, after], [(next, src, p) | (src, p) <- mark])
  Sidenote sp n _ body ->
    let (anchor, mark) = splitAt 1 (piecesOf env inl)
        st1 = LeafState (next + 1) cur seen
        (st2, after) = freshLeaf st1
        ref = [NodeElem RoleReference [NodeLeaf next] | not (null mark)]
     in (st2, ref <> [NodeSidenote sp n (noteParagraphsIn lk sp body), after], [(cur, src, p) | (src, p) <- anchor] <> [(next, src, p) | (src, p) <- mark])
  -- a link inside a link is its text: the outer link alone is made (docs/adr/0267)
  Link _ _ xs | isJust (lkLink lk) -> walkAll restyledEnv st xs
  -- a link is an element; its look is that of the link (docs/adr ADR 0182)
  Link _ u xs ->
    let (st1, ns, ps) = walkAll restyledEnv (LeafState (next + 1) next seen) xs
        LeafState next1 _ seen1 = st1
        (st2, after) = freshLeaf (LeafState next1 cur seen1)
     in (st2, [NodeLink (LinkUri u) xs (NodeLeaf next : ns), after], ps)
  -- a reference, a link to its target when it is not in a link (docs/adr/0267)
  Ref sp kind l ->
    let link = started (lkLink (ceLook restyledEnv))
        -- the text it draws: a page as pageLabelInlines writes it
        drawn = case kind of
          RefPage -> pageLabelInlines sp (fromMaybe (plainLabel 1) (cePageOf env l))
          _ -> [Text sp l]
     in linkedElement link drawn (\st' -> (st', [], [(leafOf st', src, p) | (src, p) <- piecesOf (withLink link env) inl]))
  -- [ref-number] to a note numbered per page: a reference, the box of its number inside (root ADR 0422)
  Resolved _ RefNumber l xs
    | isJust (ceNoteRefOf env l) ->
        let link = started (lkLink (ceLook restyledEnv))
         in linkedElement link xs (\st' -> (st', [], [(leafOf st', src, p) | (src, p) <- piecesOf (withLink link env) inl]))
  -- [ref-number] and [ref-title] resolved: a reference, with what it holds inside (docs/adr/0215)
  Resolved _ kind _ xs ->
    let link = started (lkLink (ceLook restyledEnv))
     in linkedElement link xs (\st' -> walkAll (refNumberEnv kind (withLink link env)) st' xs)
  -- a citation: the number of each work a link to its entry, when it has one (docs/adr/0267)
  Cite sp is
    | pieces <- citeMark env sp is,
      isNothing (lkLink lk) && any isJust [ceCiteLink env sp (citKey i) | i <- is] || any isCiteInlines pieces ->
        let reference = \case
              _ | isJust (lkLink lk) -> Nothing
              CiteNumber key n -> Just (key, T.pack (show n))
              CiteReference key text -> Just (key, text)
              _ -> Nothing
            go s = \case
              [] -> (s, [], [])
              -- the markup of a prefix, a suffix or a field (root ADR 0790)
              (inner, CiteInlines _ xs) : rest ->
                let (s', ns, ps) = walkAll inner s xs
                    (s'', ns', ps') = go s' rest
                 in (s'', ns <> ns', ps <> ps')
              (_, piece) : rest
                | Just (key, text) <- reference piece,
                  Just t <- ceCiteLink env sp key ->
                    let LeafState m c sn = s
                        (s', after) = freshLeaf (LeafState (m + 1) c sn)
                        here = [(m, src, p) | (src, p) <- at sp (textPiecesFor env lk {lkLink = Just t} text)]
                        (s'', ns, ps) = go s' rest
                     in (s'', NodeLink t [Text sp text] [NodeLeaf m] : after : ns, here <> ps)
              (_, piece) : rest ->
                let (s', ns, ps) = go s rest
                 in (s', ns, [(leafOf s, src, p) | (src, p) <- at sp (citeTextPieces env lk [piece])] <> ps)
         in element RoleReference (`go` citePieceEnvs env sp pieces)
  Cite {} -> element RoleReference (\st' -> (st', [], [(leafOf st', src, p) | (src, p) <- piecesOf env inl]))
  HideInline {} -> element RoleHide (\s -> (s, [], [(leafOf s, src, p) | (src, p) <- piecesOf env inl]))
  -- a unit with a reading is an element of its reading (root ADR 0602)
  InlineUnit _ a _ | Just alt <- unitAlt a -> element (RoleAlt alt) (\s -> (s, [], [(leafOf s, src, p) | (src, p) <- piecesOf env inl]))
  MathInline _ src expr ->
    let alt = ceMathAlt env src expr
     in if T.null alt
          then (st, [], [(cur, s, p) | (s, p) <- piecesOf env inl])
          else element (RoleFormula alt) (\st' -> (st', [], [(leafOf st', s, p) | (s, p) <- piecesOf env inl]))
  -- a picture is a figure, even with no words for it (root ADR 0786)
  TikzInline _ alt _ _ -> element (RolePicture alt) (\st' -> (st', [], [(leafOf st', s, p) | (s, p) <- piecesOf env inl]))
  -- the phrase of a [distribute] between the pieces of its start and its end (root ADR 0491)
  Distribute sp w xs ->
    let (st1, ns, ps) = walkAll env st xs
        here = [(((ceSizeSource env, sp), const (spanStart sp), const sp), p) | p <- [PDistributeStart lk w, PDistributeEnd]]
     in (st1, ns, [(cur, src, p) | (src, p) <- take 1 here] <> ps <> [(leafOf st1, src, p) | (src, p) <- drop 1 here])
  _ -> (st, [], [(cur, src, p) | (src, p) <- piecesOf env inl])
  where
    lk = ceLook env
    restyledEnv = env {ceLook = ceRestyle env lk inl, ceSizeSource = ceSizeSourceOf env (ceSizeSource env) inl}
    leafOf (LeafState _ c _) = c
    at sp = map (((ceSizeSource env, sp), const (spanStart sp), const sp),)
    -- the link an inline starts: one the look around it does not have (docs/adr/0267)
    started t = if isJust (lkLink lk) then Nothing else t
    -- a link to the body of a note, at its place among the notes of its span
    keyed k = fmap $ \case
      LinkTo (DestNote (NoteId s _)) -> LinkTo (DestNote (NoteId s k))
      t -> t
    withLink link e = maybe e (\t -> e {ceLook = (ceLook e) {lkLink = Just t}}) link
    linkedNodes link drawn ns = maybe ns (\t -> [NodeLink t drawn ns]) link
    -- a reference whose content is a link of its own (docs/adr/0267)
    linkedElement link drawn inner = case link of
      Nothing -> element RoleReference inner
      Just _ ->
        let LeafState n c sn = st
            (st1, ns, ps) = inner (LeafState (n + 1) n sn)
            LeafState n1 _ sn1 = st1
            (st2, after) = freshLeaf (LeafState n1 c sn1)
         in (st2, [NodeElem RoleReference (linkedNodes link drawn (NodeLeaf n : ns)), after], ps)
    -- an element: its first leaf for what it holds, then a new leaf for what follows
    element role = elementAt role st
    -- an element of the content of a function at a state, and the leaf after it
    elementAt role (LeafState n c sn) inner =
      let (st1, ns, ps) = inner (LeafState (n + 1) n sn)
          LeafState n1 _ sn1 = st1
          (st2, after) = freshLeaf (LeafState n1 c sn1)
       in (st2, [NodeElem role (NodeLeaf n : ns), after], ps)
    {- each ruby of a run (root ADR 0511) is a Ruby of its base and reading,
    the reading the leaf after the base; a run set as one group ruby is one -}
    rubySegments rubies =
      let go (s, revNs, revPs) (a, segPieces) =
            let LeafState n c sn = s
                -- Keep n+1 for the reading, independently of the references in RB.
                (nextLeaf, _, baseNodes, owners) = rubyBase n (n + 2) (raBase a)
                (s', after) = freshLeaf (LeafState nextLeaf c sn)
                assign (src, PRuby look kind base looks reading) =
                  (n, src, PRuby look kind base (if null baseNodes then looks else zipWith own looks owners) reading)
                assign (src, other) = (n, src, other)
                rubyNode = NodeElem RoleRuby [NodeElem RoleRubyBase (NodeLeaf n : baseNodes), NodeElem RoleRubyText [NodeLeaf (n + 1)]]
             in (s', after : rubyNode : revNs, foldl' (\acc sp -> assign sp : acc) revPs segPieces)
          annotations = map snd rubies
       in let groups = chunks (rubyRunPieces env rubies)
              effective = case (annotations, groups) of
                (first : _ : _, [_]) -> [first {raBase = concatMap raBase annotations, raReading = T.concat (map raReading annotations)}]
                _ -> annotations
              (sFinal, revNsFinal, revPsFinal) = foldl' go (st, [], []) (zip effective groups)
           in (sFinal, reverse revNsFinal, reverse revPsFinal)
    own look (k, link) = look {lkRubyBaseLeaf = Just k, lkLink = link <|> lkLink look}
    rubyBase initial nextLeaf children =
      let (end, lastLeaf, revNodes, revOwners) = go initial nextLeaf [] [] children
       in (end, lastLeaf, reverse revNodes, reverse revOwners)
      where
        go initial' nextLeaf' rNodes rOwners = foldl' visit (nextLeaf', initial', rNodes, rOwners)
        visit (unused, current, rNodes, rOwners) child =
          let chars = baseChars env lk child
              continue = go current unused rNodes rOwners
           in case child of
                Resolved _ kind _ xs
                  | kind == RefNumber || kind == RefTitle ->
                      let link = started (lkLink (ceRestyle env lk (withRuby child)))
                          content = NodeElem RoleReference (linkedNodes link (map withRuby xs) [NodeLeaf unused])
                       in (unused + 2, unused + 1, NodeLeaf (unused + 1) : content : rNodes, foldl' (\acc _ -> (unused, link) : acc) rOwners chars)
                CharStyle _ _ xs -> continue xs
                OpenTypeFeatures _ _ _ xs -> continue xs
                FontAxes _ _ _ xs -> continue xs
                FontFallback _ _ xs -> continue xs
                Outlined _ xs -> continue xs
                Color _ _ xs -> continue xs
                Kenten _ _ xs -> continue xs
                Link _ _ xs -> continue xs
                Lang _ _ xs -> continue xs
                _ -> (unused, current, rNodes, foldl' (\acc _ -> (current, Nothing) : acc) rOwners chars)
    -- the pieces of each segment: each ends with its PRuby, the break before it included
    chunks ps = case break isRuby ps of
      (pre, r : rest) -> (pre <> [r]) : chunks rest
      ([], []) -> []
      (pre, []) -> [pre]
    isRuby (_, p) = case p of
      PRuby {} -> True
      _ -> False

{- | The composition of what a resolved reference holds: the number of a
[ref-number] marked as one (root ADR 0653), the text of any other as it is.
-}
refNumberEnv :: RefKind -> ComposeEnv -> ComposeEnv
refNumberEnv kind env = case kind of
  RefNumber -> env {ceLook = (ceLook env) {lkRefNumber = True}}
  _ -> env

-- | The end of a paragraph, and of a line broken by a hard break: the rest of the line is fill.
lineEnd :: [Item]
lineEnd = [Penalty 0 infPenalty NoHyphen, glue 0 filStretch 0, Penalty 0 (negate infPenalty) NoHyphen]

{- | The ranges of text that do not break (docs/adr ADR 0272): a break
whose nearest character before it and nearest character after it are
both of such a range is not taken. A penalty of it becomes one of 10000,
as wide as it was; a penalty of 10000 goes before a glue of it. Forced
breaks stay, and nothing else changes: the boxes, the glue, the widths,
the spacing, the prohibitions. The items, and the indices of the glue a
penalty went before.
-}
keepRanges :: [Item] -> ([Item], IntSet.IntSet)
keepRanges its
  | not (or [lkNoBreak (bcLook c) | Box _ c <- its]) = (its, IntSet.empty)
  | otherwise = (concat (zipWith3 keep afterBox its around), IntSet.fromList [k | (k, b, x, ar) <- zip4 [0 ..] afterBox its around, heldGlue b x ar])
  where
    -- whether the nearest character before (after) an item is of a range; Nothing for no character
    nearest = \case
      Box _ c | not (T.null (bcText c)) -> Just (lkNoBreak (bcLook c))
      _ -> Nothing
    befores = scanl (\acc x -> nearest x <|> acc) Nothing its
    afters = drop 1 (scanr (\x acc -> nearest x <|> acc) Nothing its)
    around = zip befores afters
    -- whether the item before is a box: a glue there is a break
    afterBox = False : map isBox its
    isBox = \case
      Box {} -> True
      _ -> False
    inside (b, a) = b == Just True && a == Just True
    heldGlue b x ar = case x of
      Glue {} -> b && inside ar
      _ -> False
    keep b x ar = case x of
      Penalty w p h | p < infPenalty && p > negate infPenalty && inside ar -> [Penalty w infPenalty h]
      Glue {} | heldGlue b x ar -> [Penalty 0 infPenalty NoHyphen, x]
      _ -> [x]

{- | The items of the spaces between words before the end of a paragraph
and before each forced break (golem-layout ADR 0032), and of the spaces of
inline code there (golem-layout ADR 0037), by their indices: where no box
comes between a space and the end, the glue of each space between words
there, the glue of each space of code, which the indices given are of, and
the penalties of 10000 kinsoku put before them (golem-layout ADR 0028).
Glue that is not of a space stays, even if it neither stretches nor
shrinks; so does all else.
-}
trailingSpaces' :: IntSet.IntSet -> [Item] -> IntSet.IntSet
trailingSpaces' codeSpaces = go 0 IntSet.empty
  where
    -- outside a run of items after a box: only a space or a kept penalty starts one
    go :: Int -> IntSet.IntSet -> [Item] -> IntSet.IntSet
    go !k !acc = \case
      [] -> acc
      Box {} : xs -> go (k + 1) acc xs
      xs -> run k [] False acc xs
    run !k revRun !hasSpace !acc = \case
      [] -> flush revRun hasSpace acc
      Box {} : xs -> go (k + 1) acc xs
      x@(Penalty _ p h) : xs
        | p <= negate infPenalty -> go (k + 1) acc xs
        | p >= infPenalty,
          h == NoHyphen ->
            run (k + 1) (k : revRun) hasSpace (if isLineEnd (x : xs) then flush revRun hasSpace acc else acc) xs
        | otherwise -> run (k + 1) revRun hasSpace acc xs
      Glue {itemStretch = y} : xs
        | (y > 0 && y < filStretch) || IntSet.member k codeSpaces -> run (k + 1) (k : revRun) True acc xs
        | otherwise -> run (k + 1) revRun hasSpace acc xs
    flush revRun hasSpace acc
      | not hasSpace = acc
      | otherwise = foldl' (flip IntSet.insert) acc revRun
    isLineEnd = \case
      Penalty {} : Glue 0 y 0 OtherGlue _ : Penalty _ q NoHyphen : _ -> y == filStretch && q <= negate infPenalty
      _ -> False

trailingSpaces :: IntSet.IntSet -> [Item] -> IntSet.IntSet
trailingSpaces codeSpaces = go 0 [] False IntSet.empty
  where
    go _ revRun hasSpace acc [] = flush revRun hasSpace acc
    go !k revRun !hasSpace !acc rest@(x : xs) =
      let acc' = if isLineEnd rest then flush revRun hasSpace acc else acc
          sp = isSpace' k x
          revRun' = if sp || isKept x then k : revRun else revRun
       in if stops x
            then go (k + 1) [] False acc' xs
            else go (k + 1) revRun' (hasSpace || sp) acc' xs
    flush revRun hasSpace acc
      | not hasSpace = acc
      | otherwise = foldl' (flip IntSet.insert) acc revRun
    isSpace' k x = isWordSpace x || (IntSet.member k codeSpaces && isGlue x)
    isGlue = \case
      Glue {} -> True
      _ -> False
    stops = \case
      Box {} -> True
      Penalty _ p _ -> p <= negate infPenalty
      _ -> False
    isKept = \case
      Penalty _ p NoHyphen -> p >= infPenalty
      _ -> False
    isLineEnd = \case
      Penalty _ p NoHyphen : Glue 0 y 0 OtherGlue _ : Penalty _ q NoHyphen : _ -> p >= infPenalty && y == filStretch && q <= negate infPenalty
      _ -> False
    isWordSpace = \case
      Glue {itemStretch = y} -> y > 0 && y < filStretch
      _ -> False

{- | Where each item ends up after 'normalize', which only inserts items
before boxes and spaces and takes out the breaks after written hyphens
that a prohibition applies across (golem-layout ADR 0028): a box is the
next box of the normalized items, a break taken out the place of the
next item, anything else is the next item.
-}
alignPositions :: [Item] -> [Item] -> [(Int, Int)]
alignPositions = go 0 0
  where
    go _ _ [] _ = []
    go i j (x : xs) ys = case x of
      Box {} -> case break isBox ys of
        (skipped, _ : rest) -> let j' = j + length skipped in (i, j') : go (i + 1) (j' + 1) xs rest
        (_, []) -> []
      Penalty _ _ ExplicitHyphen | not (isExplicit ys) -> (i, j) : go (i + 1) j xs ys
      Glue {} | Penalty _ p NoHyphen : y : rest <- ys, p >= infPenalty, y == x -> (i, j + 1) : go (i + 1) (j + 2) xs rest
      _ -> case ys of
        (_ : rest) -> (i, j) : go (i + 1) (j + 1) xs rest
        [] -> []
    isBox = \case
      Box {} -> True
      _ -> False
    isExplicit = \case
      Penalty _ _ ExplicitHyphen : _ -> True
      _ -> False

{- | The source of a piece (golem-cli ADR 0008), where each of its
characters is in the source (docs/adr ADR 0195): the start of the span
for a piece that is not of a text, and the range each of its characters
maps to by the origins of its text (root ADR 0609): the span of the
inline for a piece that is not of a text.
-}
type Sourced = (BoxSource, Int -> Int, Int -> SrcSpan)

{- | The pieces of an inline, each with its source (golem-cli ADR 0008): the
size source of the look it is set in and the span of the inline it
comes from.
-}
piecesOf :: ComposeEnv -> Inline -> [(Sourced, Piece)]
piecesOf env inl = case inl of
  Text sp t ->
    let offs = ceSourceAt env sp t
        spans = charSpans sp t
        origin i = case drop i spans of
          s : _ -> plainSpan s
          [] -> plainSpan sp
        indexed = writtenCharacters sp t
     in [(((ceSizeSource env, pieceOrigins indexed at' p (pieceSpan sp t (at' 0) p)), offs . at', origin . at'), p) | (at', p) <- textPiecesWith (Just env) (ceTextEdges env) lk t]
  Color _ _ xs -> restyled xs
  CharStyle _ _ xs -> restyled xs
  OpenTypeFeatures _ _ _ xs -> restyled xs
  FontAxes _ _ _ xs -> restyled xs
  FontFallback _ _ xs -> restyled xs
  Outlined _ xs -> restyled xs
  {- a unit (root ADR 0602): one box of its text in its own look, as wide
  as its run, no break, hyphen nor aki inside it -}
  InlineUnit sp a t ->
    let ulk = ceRestyle env lk inl
        upright = ceVertical env && unitVertical a == UnitUpright
     in at sp [PBox ulk t (unitBoxKind (unitClass a) upright) (zwToSp (lkSize ulk) (ceUnitAdvance env upright ulk t)) | not (T.null t)]
  VariationGlyph sp base selector _ -> at sp (oneGlyph lk (VariationRequest sp base selector) (T.pack [base, selector]))
  DirectCid sp cid role collection t -> at sp (oneGlyph lk (CidRequest cid role collection) t)
  -- the target of a link is a look of the characters inside (docs/adr ADR 0182)
  Link _ _ xs -> restyled xs
  -- the language likewise; the inner span wins (docs/adr ADR 0187)
  Lang _ l xs -> piecesAll env {ceLook = lk {lkLang = Just l}} xs
  -- a quotation mark [q] placed, set as a bracket of its side (root ADR 0631)
  QuoteMark sp side t -> at sp (textPiecesFor env lk {lkQuoteClass = Just (quoteClass side)} t)
  -- [ref-number] to a note numbered per page: its number alone in a box that reserves the widest (root ADR 0422)
  Resolved sp RefNumber l _
    | Just (ch, n) <- ceNoteRefOf env l ->
        let num = MarkNumber ch n False True
         in at sp [PMark lk lk (bareNumberParts env n) 0 0 (Just num)]
  -- a resolved reference is set as what it holds (docs/adr/0215)
  Resolved _ kind _ xs -> piecesAll (refNumberEnv kind env) xs
  -- the shape is a look of the characters inside; the inner kenten wins (golem-driver ADR 0019)
  Kenten _ sh xs -> piecesAll env {ceLook = lk {lkKenten = Just (fromMaybe KentenSesame (sh >>= kentenShapeFromName))}} xs
  Ruby sp _ a -> rubyRunPieces env [(sp, a)]
  Tcy sp content@(TcyLiteral t) -> literal sp t [(id, p) | p <- tcyPieces env content]
  Tcy sp content -> at sp {spanOrigins = Nothing} (tcyPieces env content)
  Upright sp t ->
    let units = graphemeClusters t
        offsets = scanl (+) 0 (map T.length units)
        w = zwToSp (lkSize lk) (ceCellRatio env)
        pieces
          | ceVertical env = [((i +), PBox lk u KindUpright w) | (i, u) <- zip offsets units]
          | otherwise = textPiecesWith (Just env) (False, False) lk t
     in literal sp t pieces
  Warichu sp t ->
    let half = lk {lkSize = zwToSp (lkSize lk) (1 % 2)}
        measure text = sum [zwToSp (lkSize half) (ceWordAdvance env half u) + tracking half | u <- graphemeClusters text]
        (a, b) = splitWarichu measure t
     in at sp [PWarichu lk a b (max (measure a) (measure b)) | not (T.null t)]
  Number sp n style -> at sp (numberPieces env n style)
  Ref sp RefPage l ->
    let label = fromMaybe (plainLabel 1) (cePageOf env l)
        -- the label as written by pageLabelInlines (docs/adr/0260): a number of no notation as any
        -- other, in the notation of [numbers] ref-page (docs/adr/0118); a label of a notation, its text
        digits = case pageLabelInlines sp label of
          [Number _ n _] -> case ceRefPageNumbers env of
            Just v | ceVertical env -> numberPieces env {ceVerticalNumbers = v} n Nothing
            _ -> textPiecesFor env lk (renderIRNumber n)
          is -> textPiecesFor env lk (T.concat [t | Text _ t <- is])
     in at sp (PAnchor (`AnchorPageRef` l) : digits)
  Ref sp _ l -> at sp (textPiecesFor env lk l)
  Deferred {} -> []
  -- a mark is set in the character style of [notes] mark-style (docs/adr/0177)
  Note sp n lbl body ->
    let MarkFormat pre notation suf = ceNoteMarkFormat env
     in [(((ceSizeSource env, sp), const (spanStart sp), const sp), PAnchor (\i -> AnchorNote i n sp (noteParagraphsIn lk sp body))), (((markSource, sp), const (spanStart sp), const sp), markPiece (numbered ChannelNote n) (markPartsShaped (ceVertical env) (ceNoteMarkFlat env) pre notation (toInteger n) suf))] <> labelled sp lbl
  -- the mark of an endnote in the character style of [endnotes] mark-style; its body is in the list (root ADR 0412)
  Endnote sp n lbl _ ->
    let MarkFormat pre notation suf = ceEndnoteMarkFormat env
     in [(((ceEndnoteMarkSource env (ceSizeSource env), sp), const (spanStart sp), const sp), PMark lk (ceEndnoteMarkLook env lk) (markPartsShaped (ceVertical env) (ceEndnoteMarkFlat env) pre notation (toInteger n) suf) 0 0 Nothing)] <> labelled sp lbl
  Sidenote sp n lbl body ->
    (((ceSizeSource env, sp), const (spanStart sp), const sp), PAnchor (\i -> AnchorSidenote i n sp (noteParagraphsIn lk sp body)))
      : labelled sp lbl <> case ceSidenoteMarker env of
        -- the number alone, neither the format nor the notation of [notes] (docs/adr/0177)
        MarkerNumber -> [(((markSource, sp), const (spanStart sp), const sp), markPiece (numbered ChannelSidenote n) (markParts (ceVertical env) "" arabic (toInteger n) ""))]
        {- ※ in the look of its place, or in that of marker-style, measured
        in it; the body of the sidenote does not take it (docs/adr/0371) -}
        MarkerSymbol -> case ceSidenoteMarkStyle env of
          Nothing -> at sp [PBox lk "※" KindText (lkSize lk)]
          Just name ->
            let styled = CharStyle sp name []
                lk' = ceRestyle env lk styled
             in [(((ceSizeSourceOf env (ceSizeSource env) styled, sp), const (spanStart sp), const sp), PBox lk' "※" KindText (lkSize lk'))]
        MarkerNone -> []
  IndexMark sp _ -> at sp [PAnchor (`AnchorIndex` sp)]
  -- nothing shows; its page is followed like that of an index mark (golem-doc ADR 0007)
  ChannelItem sp _ -> at sp [PAnchor (`AnchorIndex` sp)]
  -- the mark of the default style; a key whose number is not known as itself (docs/adr/0266)
  Cite sp is ->
    let pieces = citeMark env sp is
     in if any isCiteInlines pieces
          then concat [case piece of CiteInlines _ xs -> piecesAll inner xs; _ -> at sp (citeTextPieces env lk [piece]) | (inner, piece) <- citePieceEnvs env sp pieces]
          else at sp (citeTextPieces env lk pieces)
  ProofComment {} -> []
  -- the lines of a keep style are split before they are composed (docs/adr
  -- ADR 0005); what reaches here is a hard break (docs/adr ADR 0016)
  LineBreak sp -> at sp [PForcedBreak]
  -- the mark of a join holds nothing (root ADR 0636)
  JoinLeft _ -> []
  JoinUp _ -> []
  Aki sp a -> at sp [PAki lk a]
  Kern sp q -> at sp [PKern lk q]
  -- root ADR 0491
  Fill sp -> at sp [PFill lk]
  HideInline sp w -> at sp [PHide lk w]
  Distribute sp w xs -> at sp [PDistributeStart lk w] <> piecesAll env xs <> at sp [PDistributeEnd]
  -- the run of a box of a regex style, one box from outside (root ADR 0661)
  Boxed sp b xs -> boxedPieces env sp b xs
  -- the paragraph it is in sets its rows as lines (root ADR 0783)
  DisplayMath {} -> []
  MathInline sp src expr ->
    at sp $
      concat
        [ PMathBox lk mb (toSp w) : [PMathGlue lk (toSp g) (toSp y) (toSp z) p | g /= 0 || p < infPenalty]
        | (mb, w, (g, y, z), p) <- ceMathPieces env lk src expr
        ]
  -- one box, as a formula that does not break (root ADR 0786)
  TikzInline sp _ body opts ->
    let key = pictureKey body opts
        (w, h, d) = cePictureSize env key
     in at sp [PMathBox lk (MathBoxPicture key w h d) (toSp w)]
  where
    lk = ceLook env
    toSp = zwToSp (lkSize lk)
    at sp = map (((ceSizeSource env, sp), const (spanStart sp), const sp),)
    literal sp t ps =
      let indexed = writtenCharacters sp t
       in [(((ceSizeSource env, pieceOrigins indexed at' p sp), const (spanStart sp), const sp), p) | (at', p) <- ps]
    -- the look inside: the inner setting wins, the rest is inherited (golem-driver ADR 0004)
    restyled = piecesAll env {ceLook = ceRestyle env lk inl, ceSizeSource = ceSizeSourceOf env (ceSizeSource env) inl}
    -- the mark of a note or a numbered sidenote (golem-driver ADR 0018) in the look of mark-style (docs/adr/0177)
    markPiece num parts = PMark lk (ceNoteMarkLook env lk) parts 0 0 num
    {- a labelled note is followed like an index mark, by its span: the page
    of its mark is the page of its label (root ADR 0422) -}
    labelled sp lbl = [(((ceSizeSource env, sp), const (spanStart sp), const sp), PAnchor (`AnchorIndex` sp)) | isJust lbl]
    -- the number of a mark when notes are numbered per page (docs/adr/0383)
    numbered ch n = MarkNumber ch n True False <$ ceMarkReserve env
    markSource = ceNoteMarkSource env (ceSizeSource env)

{- | With [composition] nested-kagi = "short" (root ADR 0632): the nested
kagi brackets among the characters of the pieces of a paragraph take the
request of their short glyphs, at the span of the character: its bytes
where the source has it, else the range it maps to by the origins of its
text, which for a bracket [q] places is the opening or the closing
delimiter of the [q] (root ADR 0631). The brackets
of the paragraph are one sequence, those of [cid] and [ivs] counted, but a
character that already has an explicit glyph keeps it. Ruby, tate-chu-yoko
and the other boxes are not characters of the sequence; the body of a note
is a paragraph of its own.
-}
shortKagiPieces :: ComposeEnv -> [(a, Sourced, Piece)] -> [(a, Sourced, Piece)]
shortKagiPieces env ps
  | not (ceNestedKagi env) = ps
  | otherwise = snd (mapAccumL mark (shortKagi [c | (_, _, PChar _ c _) <- ps, isKagi c]) ps)
  where
    mark flags x@(l, src@((_, sp), offs, origin), p) = case (p, flags) of
      (PChar lk c vs, short : rest)
        | isKagi c ->
            let at = offs 0
                request = ShortKagiRequest (if at >= 0 then mkSpan (spanFile sp) at (at + lengthWord8 (T.singleton c)) else origin 0)
             in (rest, if short && isNothing (lkInlineGlyph lk) then (l, src, PChar lk {lkInlineGlyph = Just request} c vs) else x)
      _ -> (flags, x)

-- | One explicit glyph participates in spacing as the first character of its text.
oneGlyph :: Look -> InlineGlyph -> Text -> [Piece]
oneGlyph lk request t =
  [PChar lk {lkInlineGlyph = Just request} base rest | Just (base, rest) <- [T.uncons t]]

{- | The paragraphs of the body of a note, each in the language of its
block, or else of the place of the mark (docs/adr/0263, docs/adr ADR 0187).
-}
noteParagraphsIn :: Look -> SrcSpan -> [Block] -> [[Inline]]
noteParagraphsIn lk sp bs = [maybe (inLangOf lk sp is) (\l -> [Lang sp l is]) pl | Block _ _ pl (Paragraph _ is) <- bs]

inLangOf :: Look -> SrcSpan -> [Inline] -> [Inline]
inLangOf lk sp body = maybe body (\l -> [Lang sp l body]) (lkLang lk)

{- | The size of a note mark in text of a size (golem-driver ADR 0018,
0025): the mark size of style.toml, at least 1sp and at most the size of
the text.
-}
noteMarkSize :: Dim -> Sp -> Sp
noteMarkSize d s = max 1 (min s (dimToSp s d))

{- | A part of a mark (docs/adr/0177): text set as other text, a number set
tate-chu-yoko, or a number in kanji set flat (docs/adr/0381).
-}
data MarkPart = MarkText !Text | MarkTcy !Text | MarkFlat !Text
  deriving stock (Eq, Show)

{- | The parts of a mark of a number (docs/adr/0177): the text before, the
number in its notation and the text after. In vertical text an Arabic
number of up to two digits is tate-chu-yoko, as the number of a marker
of a list (golem-driver ADR 0013); longer ones are Latin text. A number
the notation cannot write (G07029, G07102) is in Arabic numerals.
-}
markParts :: Bool -> Text -> Notation -> Integer -> Text -> [MarkPart]
markParts vertical pre notation n suf =
  let written = fromMaybe (T.pack (show n)) (writeNumber notation n)
      number
        | vertical, notation == arabic, n >= 0, T.length written <= 2 = MarkTcy written
        | otherwise = MarkText written
   in case number of
        -- text around text is one text, as the format writes it
        MarkText t -> [MarkText (pre <> t <> suf)]
        _ -> [MarkText pre | not (T.null pre)] <> [number] <> [MarkText suf | not (T.null suf)]

{- | The parts of a mark in vertical text with [notes] mark-shape = "flat"
or not (docs/adr/0381): flat, a number in kanji (the notations kanji and
kanji-digits) is a part of its own, which the box of the mark sets flat;
the text before and after it is as 'markParts' sets it. Horizontal text,
Arabic numbers and the other notations are as 'markParts' sets them.
-}
markPartsShaped :: Bool -> Bool -> Text -> Notation -> Integer -> Text -> [MarkPart]
markPartsShaped vertical flat pre notation n suf
  | vertical,
    flat,
    notation `elem` [kanjiNotation, kanjiDigitsNotation],
    Just written <- writeNumber notation n =
      [MarkText pre | not (T.null pre)] <> [MarkFlat written] <> [MarkText suf | not (T.null suf)]
  | otherwise = markParts vertical pre notation n suf

{- | The parts of a mark as inlines: text, and tate-chu-yoko (docs/adr/0177).
A number set flat is text here: only the box of a mark sets it flat
(docs/adr/0381).
-}
markInlines :: SrcSpan -> [MarkPart] -> [Inline]
markInlines sp = map $ \case
  MarkText t -> Text sp t
  MarkTcy t -> Tcy sp (TcyLiteral t)
  MarkFlat t -> Text sp t

-- | The text of the parts of a mark.
markPartsText :: [MarkPart] -> Text
markPartsText = T.concat . map (\case MarkText t -> t; MarkTcy t -> t; MarkFlat t -> t)

{- | The source of a piece of a text at a character of it: the run of
dashes itself when the text is its source byte for byte (G07101, docs/adr
ADR 0172), the text otherwise.
-}
pieceSpan :: SrcSpan -> Text -> Int -> Piece -> SrcSpan
pieceSpan sp t i = \case
  PDashes _ d
    | spanLength sp == lengthWord8 t ->
        let s = spanStart sp + lengthWord8 (T.take i t)
         in mkSpan (spanFile sp) s (s + lengthWord8 d)
  _ -> sp

-- Index the original coordinates once per inline, using the same character
-- offsets as the text splitter. An absent table is the ordinary build path.
writtenCharacters :: SrcSpan -> Text -> Maybe (IntMap.IntMap SrcSpan)
writtenCharacters sp t =
  IntMap.fromDistinctAscList [(i, original) | (i, Just original) <- zip [0 ..] (sourceCharacters sp t)]
    <$ spanOrigins sp

-- Keep the diagnostic span, with a table indexed by each piece's own text.
-- Every entry maps one scalar, including one made from a whole escape token.
pieceOrigins :: Maybe (IntMap.IntMap SrcSpan) -> (Int -> Int) -> Piece -> SrcSpan -> SrcSpan
pieceOrigins Nothing _ _ sp = sp
pieceOrigins (Just indexed) at' p sp =
  withOrigins [sourceAt i | i <- [0 .. size p - 1]] sp
  where
    sourceAt i = case IntMap.lookup (at' i) indexed of
      Just original -> Segment TokenSegment 1 original
      Nothing -> Segment NodeSegment 1 sp {spanOrigins = Nothing}
    size = \case
      PChar _ _ selectors -> 1 + T.length selectors
      PWord _ t _ _ -> T.length t
      PBox _ t _ _ -> T.length t
      PMathBox {} -> T.length mathBoxMark
      PCode _ t _ _ -> T.length t
      PDashes _ t -> T.length t
      _ -> 0

-- A piece can make more than one box, and fitting can split a box again.
sliceBoxSource :: BoxSource -> Text -> Int -> Text -> BoxSource
sliceBoxSource original@(style, sp) text start part
  | isNothing (spanOrigins sp) = original
  | otherwise = (style, sliceOrigins sp text start (start + T.length part))

{- | The characters a run of which in Japanese text is one box, an em for
each, drawn as one line (docs/adr ADR 0172): the full-width dashes. The
one list of them; more characters are added here.
-}
joinedDashes :: [Char]
joinedDashes = "\x2014\x2015"

textPieces :: Look -> Text -> [Piece]
textPieces lk = map snd . textPiecesAt lk

textPiecesFor :: ComposeEnv -> Look -> Text -> [Piece]
textPiecesFor env lk = map snd . textPiecesWith (Just env) (False, False) lk

{- | The pieces of the pieces of the mark of a citation: the pieces of their
text joined, as other text, the space between the label of each locator
and its value held (docs/adr/0277): a line does not break at it.
-}
citeTextPieces :: ComposeEnv -> Look -> [CitePiece] -> [Piece]
citeTextPieces env lk pieces = case break special pieces of
  (plain, []) -> ordinary plain
  (plain, CiteLocatorFormatted label delimiter value after : rest) -> ordinary plain <> [PLocator lk label delimiter value after (locatorPieces lk label delimiter value after)] <> citeTextPieces env lk rest
  (plain, CiteNoteNumber target numberInBook notation _ : rest)
    | Just (channel, number) <- ceCiteNoteRefOf env target numberInBook ->
        let metadata = CiteNoteMarkNumber channel number False True notation
         in ordinary plain <> [PMark lk lk (citeNoteNumberParts notation number) 0 0 (Just metadata)] <> citeTextPieces env lk rest
  (plain, _) -> ordinary plain
  where
    special CiteLocatorFormatted {} = True
    special (CiteNoteNumber target numberInBook _ _) = isJust (ceCiteNoteRefOf env target numberInBook)
    special _ = False
    ordinary plain = [hold (at' 0) p | (at', p) <- textPiecesWith (Just env) (False, False) lk (citationText plain)]
      where
        held = IntSet.fromList (concat (snd (mapAccumL place 0 plain)))
        place i piece = case piece of
          CiteLocator l v -> (i + T.length l + 1 + T.length v, [i + T.length l])
          _ -> (i + T.length (citationText [piece]), [])
        hold i = \case
          PSpace l _ n | IntSet.member i held -> PSpace l True n
          p -> p

{- | Expand one locator without splitting a shaped word at a field boundary.
The interval records the last box on the left and the first on the right.
-}
locatorItems :: ComposeEnv -> Bool -> Maybe Piece -> Maybe Piece -> Look -> Text -> Text -> Text -> Bool -> [(Int -> Int, Piece)] -> ([Item], [(Int, Int)])
locatorItems env lead previous following lk label delimiter value after inner =
  (items, [(i, j) | not (T.null left || T.null right), (i, _, _) <- take 1 (reverse [b | b@(_, start, _) <- boxes, start < low]), (j, _, _) <- take 1 [b | b@(_, _, end) <- boxes, end > high], i < j])
  where
    (left, right) = if after then (value, label) else (label, value)
    low = T.length left
    high = low + T.length delimiter
    raw = [(at', relook p) | (at', p) <- inner]
    relook = \case
      PChar _ c marks -> PChar lk c marks
      PWord _ w shys joined -> PWord lk w shys joined
      PSpace _ held n -> PSpace lk held n
      PCode _ t a b -> PCode lk t a b
      PDashes _ t -> PDashes lk t
      PShy _ inWord note -> PShy lk inWord note
      p -> p
    ps = padCode (map snd raw)
    solid = \case
      PAnchor _ -> False
      PShy {} -> False
      PRubyBreak -> False
      _ -> True
    prevs = scanl (\a q -> if solid q then Just q else a) previous ps
    nexts = drop 1 (scanr (\q a -> if solid q then Just q else a) following ps)
    latinBefore a = \case
      PWord look word _ _ | not (isScript look) -> Just (a == Just True || T.any (\c -> not (isExtending c) && c `notElem` ("-‐–—" :: String)) word)
      q | solid q -> Nothing
      _ -> a
    leads = map (== Just True) (scanl latinBefore (if lead then Just True else Nothing) ps)
    (revItems, _, revBoxes) = foldl' emit ([], 0, []) (zip5 (map fst raw) prevs leads ps nexts)
    items = reverse revItems
    boxes = reverse revBoxes
    emit (acc, !len, coordinates) (at', pv, before, p, nx) =
      let new = itemsFor env {ceBoxAt = id} before pv p nx
          step (!a, !k, cs) x =
            let x' = case x of
                  Box w c -> Box w c {bcAt = ceBoxAt env (at' (bcAt c))}
                  other -> other
                cs' = case x of
                  Box _ c -> (k, at' (bcAt c), at' (bcAt c + T.length (bcText c))) : cs
                  _ -> cs
             in (x' : a, k + 1, cs')
       in foldl' step (acc, len, coordinates) new

-- | Ordinary word and soft-hyphen analysis, with the literal joining spaces retained.
locatorPieces :: Look -> Text -> Text -> Text -> Bool -> [(Int -> Int, Piece)]
locatorPieces lk label delimiter value after =
  raw
  where
    (left, right) = if after then (value, label) else (label, value)
    text = left <> delimiter <> right
    low = T.length left
    high = low + T.length delimiter
    raw = concatMap literalSpaces (textPiecesAt lk text)
    literalSpaces pair@(at', p) = case p of
      PSpace {} ->
        let start = at' 0
            end = start + T.length (T.takeWhile (== ' ') (T.drop start text))
            literal = max 0 (min end high - max start low)
            ordinary = if start < low || end > high then 1 else 0
         in replicate (if literal == 0 then 1 else literal + ordinary) pair
      _ -> [pair]

{- | Keep widths and glyphs, suppressing candidates only across the joining gap.
No Look is marked as a user-written no-break range.
-}
holdLocatorGaps :: [Item] -> [(Int, Int)] -> [Item] -> [Item]
holdLocatorGaps _ [] xs = xs
holdLocatorGaps raw bounds xs = go False 0 xs
  where
    positions = alignPositions raw xs
    held = IntSet.fromList [k | (a, b) <- bounds, Just i <- [lookup a positions], Just j <- [lookup b positions], k <- [i + 1 .. j - 1]]
    go _ _ [] = []
    go previous i (x : rest) =
      let current = case x of
            Penalty w p h | IntSet.member i held && p > negate infPenalty -> Penalty w infPenalty h
            _ -> x
          extra = [Penalty 0 infPenalty NoHyphen | IntSet.member i held, not previous, Glue {} <- [x]]
          guarded = case current of Penalty _ p _ -> p >= infPenalty; _ -> False
       in extra <> [current] <> go guarded (i + 1) rest

-- | The soft hyphen, U+00AD (docs/adr ADR 0272).
softHyphen :: Char
softHyphen = '\xAD'

{- | What a soft hyphen that is not a break is reported as (docs/adr ADR
0272): one without a letter of its element on either side (G07123), or
one in text that does not break, code, a URL, a link or a range that
does not break, or next to such text with a letter on either side
(G07124, docs/adr ADR 0297).
-}
data SoftHyphenNote = ShyNotBetweenLetters | ShyInUnbreakable
  deriving stock (Eq, Ord, Show)

{- | The pieces of a text, each with where its characters are in the
text: the index in the text of the character at an index of the piece.
The soft hyphens (U+00AD) are taken out of the text before its pieces
are made (docs/adr ADR 0272), so that the classes, the spacing and the
words are those of the text without them; a word keeps where they were,
and each soft hyphen that will not be a break leaves a piece of no items
that says why ('PShy'), at the end.
-}
textPiecesAt :: Look -> Text -> [(Int -> Int, Piece)]
textPiecesAt = textPiecesWith Nothing (False, False)

{- | 'textPiecesAt' with the edges of the text (docs/adr ADR 0283): whether
the nearest characters before it and after it in the paragraph are Latin.
-}
textPiecesWith :: Maybe ComposeEnv -> (Bool, Bool) -> Look -> Text -> [(Int -> Int, Piece)]
textPiecesWith env edges lk t
  | not (T.any (== softHyphen) t) = [((i +), p) | (i, p) <- strippedPieces env lk edges [] t]
  | otherwise = place orphans pieces
  where
    pieces = strippedPieces env lk edges shys stripped
    noteOf = IntMap.fromList notes
    -- the soft hyphens of a word: those from before its first character to after its last
    attachedTo i w = [j | (n, j) <- shys, n >= i, n <= i + T.length w]
    attached = IntSet.fromList [j | (i, PWord _ w _ _) <- pieces, j <- attachedTo i w]
    orphans = [(n, j) | (n, j) <- shys, not (IntSet.member j attached)]
    shyPiece inWord j = (const j, PShy lk inWord (IntMap.lookup j noteOf))
    {- each soft hyphen a piece (docs/adr ADR 0285): those of a word right
    after it, in order, the others where they are among the pieces -}
    place os = \case
      (i, p) : rest ->
        let (now, later) = span ((<= i) . fst) os
            own = case p of
              PWord _ w _ _ -> [shyPiece True j | j <- attachedTo i w]
              _ -> []
         in [shyPiece False j | (_, j) <- now] <> [(\k -> orig (i + k), p)] <> own <> place later rest
      [] -> [shyPiece False j | (_, j) <- os]
    stripped = T.filter (/= softHyphen) t
    indexed = zip [0 :: Int ..] (T.unpack t)
    -- the index in the text of each character left, and of the end
    origs = IntMap.fromList (zip [0 ..] [j | (j, c) <- indexed, c /= softHyphen])
    orig k = IntMap.findWithDefault (T.length t) k origs
    -- each soft hyphen: how many characters are left before it, and its index in the text
    shys = concat (snd (mapAccumL (\n (j, c) -> if c == softHyphen then (n, [(n, j)]) else (n + 1, [])) 0 indexed))
    notes = softHyphenNotes lk edges shys stripped

{- | Why each soft hyphen given (how many characters of the text without
them are before it, and its index in the text) is not a break, by its
index in the text (docs/adr ADR 0272): none for a break and for one before
the first letter of its element.
-}
softHyphenNotes :: Look -> (Bool, Bool) -> [(Int, Int)] -> Text -> [(Int, SoftHyphenNote)]
softHyphenNotes lk edges shys stripped
  | breaksAsCode lk = [(j, ShyInUnbreakable) | (_, j) <- shys]
  | otherwise =
      [ (j, note)
      | (pos, j) <- shys,
        Just note <- [maybe (Just orphan) (\(start, w) -> roleNote (shyRole lk w (pos - start))) (wordAt pos)]
      ]
  where
    words' = [(i, w) | (i, PWord _ w _ _) <- strippedPieces Nothing lk edges [] stripped]
    -- the word a soft hyphen is in, before its first character or after its last
    wordAt pos = listToMaybe [(i, w) | (i, w) <- words', pos >= i, pos <= i + T.length w]
    orphan = if unbreakable lk then ShyInUnbreakable else ShyNotBetweenLetters
    roleNote = \case
      ShyCut | unbreakable lk -> Just ShyInUnbreakable
      ShyCut -> Nothing
      ShyHead -> Nothing
      ShyStray -> Just orphan

-- | Whether a break between two characters of a look is never taken, but a forced one.
unbreakable :: Look -> Bool
unbreakable lk = breaksAsCode lk || isJust (lkLink lk) || lkNoBreak lk

{- | What a soft hyphen in a Latin word is (docs/adr ADR 0272): a break,
where a letter (general category L, its combining characters with it) of
its element is on either side of it; nothing, before the first letter of
its element; a soft hyphen that is not a break, anywhere else. A soft
hyphen right after a hyphen or dash written in the word is in the element
after it, one after the word in its last element.
-}
data ShyRole = ShyCut | ShyHead | ShyStray
  deriving stock (Eq, Show)

-- | The role of a soft hyphen in a word, by the characters of the word before it.
shyRole :: Look -> Text -> Int -> ShyRole
shyRole lk word pos
  | isJust (lkLink lk) = if head' then ShyHead else ShyStray
  | head' = ShyHead
  | letterBefore && letterAfter = ShyCut
  | otherwise = ShyStray
  where
    (start, _) = elementSpan word pos
    inElement = T.drop start (T.take pos word)
    head' = not (T.any isLetter inElement)
    -- the base of the character before it, past its combining characters
    letterBefore = maybe False isLetter (T.find (not . isExtending) (T.reverse (T.take pos word)))
    letterAfter = case T.uncons (T.drop pos word) of
      Just (c, _) -> isLetter c && not (isExtending c)
      Nothing -> False

{- | The element of a word a position is in (the start and the end of it in
the word): the elements of 'explicitParts', a position at the start of an
element in that element, the end of the word in the last.
-}
elementSpan :: Text -> Int -> (Int, Int)
elementSpan word pos =
  let ls = map T.length (if T.null word then [word] else explicitParts word)
      spans = zip (scanl (+) 0 ls) (drop 1 (scanl (+) 0 ls))
   in case [sp | sp@(a, b) <- spans, pos >= a, pos < b] of
        sp : _ -> sp
        [] -> fromMaybe (0, T.length word) (listToMaybe (reverse spans))

{- | The breaks of soft hyphens in a word (docs/adr ADR 0272): the positions
given that are breaks, each once, in order; none in unbreakable characters.
-}
softHyphenCuts :: Look -> Text -> [Int] -> [Int]
softHyphenCuts lk word shys
  | unbreakable lk = []
  | otherwise = IntSet.toAscList (IntSet.fromList [p | p <- shys, shyRole lk word p == ShyCut])

{- | The pieces of a text without soft hyphens, each with the index of its
first character in it, the soft hyphens given in the words they are in,
the edges of the text given (docs/adr ADR 0283).
-}
strippedPieces :: Maybe ComposeEnv -> Look -> (Bool, Bool) -> [(Int, Int)] -> Text -> [(Int, Piece)]
strippedPieces env lk (edgeBefore, edgeAfter) shys t
  | breaksAsCode lk = codePieces lk t
  | otherwise = joinDashes (go (zip3 offsets units latinish))
  where
    {- the units of the text: a base character and the combining characters
    after it, variation selectors among them (golem-pdf ADR 0006,
    golem-driver ADR 0036); the classes come from the base characters -}
    units
      | T.any isTieBar t = [(u, usesUnicodeFont env lk u) | u <- joinTieBars (graphemeClusters t)]
      | maybe False ceManualKern env = [(u, usesUnicodeFont env lk u) | u <- graphemeClusters t]
      | Just chosen <- env >>= ceUnicodeFont = [(u, chosen lk u) | u <- unicodeFontUnits (chosen lk) clusters t]
      | otherwise = [(u, False) | u <- clusters t]
    offsets = scanl (\n (u, _) -> n + T.length u) 0 units
    cs = map (T.head . fst) units
    -- in a language span, the characters of both scripts are of its language (docs/adr ADR 0187)
    isLatinWordChar = latinWordChar lk
    -- outside a span, quotation marks, apostrophes, hyphens and dashes join a
    -- Latin word when the nearest letter on either side is Latin (I’ll,
    -- “Mercy”—“We”, lime‐tree, 1990–2000; golem-layout ADR 0008), past the
    -- ends of the text in the run of the characters of the paragraph (docs/adr ADR 0283)
    isJoiner c = isNothing (lkLang lk) && isJoinerCharacter c
    latinish =
      [ not (selected && (isEmojiCluster u || not (T.any isTieBar u) && length (take 2 (clusters u)) > 1))
          && (isLatinWordChar c || (isJoiner c && (side edgeBefore (reverse before) || side edgeAfter after)))
      | (i, ((u, selected), c)) <- zip [0 :: Int ..] (zip units cs),
        let before = take i cs
            after = drop (i + 1) cs
      ]
    side edge rest = case dropWhile isJoiner rest of
      (c : _) -> isLatinWordChar c
      [] -> edge
    go [] = []
    go ((i, (u, selected), l) : rest)
      | selected,
        isEmojiCluster u,
        Just e <- env =
          let (kind, w)
                | ceVertical e = (KindUpright, lkSize lk)
                | otherwise = (KindText, zwToSp (lkSize lk) (ceWordAdvance e lk u))
           in (i, PBox lk u kind w) : go rest
      | c == ' ' =
          let (spaces, remaining) = span (\(_, (v, _), _) -> T.isPrefixOf " " v) rest
           in (i, PSpace lk False (1 + length spaces)) : go remaining
      | l =
          let (w, rest') = span (\(_, _, latin) -> latin) ((i, (u, selected), l) : rest)
              word = T.concat [v | (_, (v, _), _) <- w]
              -- the soft hyphens before its first character to after its last (docs/adr ADR 0272)
              inWord = [p - i | (p, _) <- shys, p >= i, p <= i + T.length word]
           in (i, PWord lk word inWord Nothing) : go rest'
      | otherwise = (i, PChar lk c (T.tail u)) : go rest
      where
        c = T.head u
    -- two or more dashes in a row, without combining characters, are one piece (docs/adr ADR 0172)
    joinDashes = \case
      (i, p) : rest
        | Just c <- dash p,
          (more@(_ : _), rest') <- span (isJust . dash . snd) rest ->
            (i, PDashes lk (T.pack (c : [d | (_, q) <- more, Just d <- [dash q]]))) : joinDashes rest'
      x : rest -> x : joinDashes rest
      [] -> []
    dash = \case
      PChar _ c marks
        | T.null marks,
          c `elem` joinedDashes,
          not (usesUnicodeFont env lk (T.singleton c)) ->
            Just c
      _ -> Nothing

{- | Keep selected clusters whole, using the legacy splitter on each
contiguous part of the text outside those clusters (root ADR 0549).
-}
unicodeFontUnits :: (Text -> Bool) -> (Text -> [Text]) -> Text -> [Text]
unicodeFontUnits chosen split = go . graphemeClusters
  where
    go [] = []
    go gs = case break chosen gs of
      (before, []) -> split (T.concat before)
      (before, g : rest) -> split (T.concat before) <> (g : go rest)

usesUnicodeFont :: Maybe ComposeEnv -> Look -> Text -> Bool
usesUnicodeFont env = fromMaybe (\_ _ -> False) (env >>= ceUnicodeFont)

fontUnits :: ComposeEnv -> Look -> (Text -> [Text]) -> Text -> [Text]
fontUnits env lk split = case ceUnicodeFont env of
  Nothing -> split
  Just chosen -> unicodeFontUnits (chosen lk) split

{- | The text of code (golem-driver ADR 0017): spaces as breaks of a fixed
width (golem-layout ADR 0017), a
tab as other text has it, and each run of the rest as one piece.
-}
codePieces :: Look -> Text -> [(Int, Piece)]
codePieces lk = go 0
  where
    -- each piece with the index of its first character in the text
    go i t = case T.uncons t of
      Nothing -> []
      Just (' ', _) -> let (sps, rest) = T.span (== ' ') t in (i, PSpace lk False (T.length sps)) : go (i + T.length sps) rest
      Just ('\t', rest) -> (i, PChar lk '\t' "") : go (i + 1) rest
      Just _ ->
        let (run, rest) = T.break (\c -> c == ' ' || c == '\t') t
         in (i, PCode lk run 0 0) : go (i + T.length run) rest

tcyText :: TcyContent -> Text
tcyText (TcyLiteral t) = t
tcyText (TcyNumber q) = renderIRNumber q

-- The same visible text and look always use the same TCY box factory.

{- | The box of a regex style (root ADR 0661): its characters as one box
in the look of the first of them, a tate-chu-yoko of one em in vertical
text or a box of its width along the line, the width in the size of the
paragraph. The look of the box carries the width and the tracking inside.
-}
boxedPieces :: ComposeEnv -> SrcSpan -> InlineBox -> [Inline] -> [(Sourced, Piece)]
boxedPieces env sp b xs =
  let inner = piecesAll env xs
      chars = displayedInlines env xs
      look = fromMaybe (ceLook env) (listToMaybe (mapMaybe (pieceLook . snd) inner))
      width = zwToSp (ceFontSize env) (ibWidth b)
      tcy = ibKind b == BoxTcy && ceVertical env
      boxed = look {lkBox = Just (width, ibInnerTracking b)}
      traced = joinOrigins [(s, t) | Text s t <- universeOf xs] sp
      indexed = writtenCharacters traced chars
   in [ (((ceSizeSource env, pieceOrigins indexed id p traced), const (spanStart sp), const sp), p)
      | not (T.null chars),
        let p = if tcy then PBox boxed chars KindTcy (lkSize look) else PBox boxed chars KindFit width
      ]
  where
    universeOf = concatMap (\case CharStyle _ _ ys -> universeOf ys; Boxed _ _ ys -> universeOf ys; y -> [y])

tcyPieces :: ComposeEnv -> TcyContent -> [Piece]
tcyPieces env content = case content of
  TcyNumber _ | not (ceVertical env) -> textPiecesFor env look value
  _ -> [PBox look value KindTcy (lkSize look)]
  where
    look = ceLook env
    value = tcyText content

numberPieces :: ComposeEnv -> Rational -> Maybe NumberStyle -> [Piece]
numberPieces env q style
  | denominator q /= 1 =
      if ceVertical env && (style == Just StyleTcy || (isNothing style && ceVerticalNumbers env == VerticalFixed StyleTcy))
        then tcyPieces env (TcyNumber q)
        else textPiecesFor env lk (renderIRNumber q)
  | not (ceVertical env) = textPiecesFor env lk (T.pack (show n))
  | otherwise = case fromMaybe (verticalStyleOf (ceVerticalNumbers env) n) style of
      StyleKanji -> textPiecesFor env lk (kanji n)
      StyleKanjiDigits -> textPiecesFor env lk (kanjiDigits n)
      StyleTcy -> tcyPieces env (TcyNumber q)
  where
    n = numerator q
    lk = ceLook env

{- | The pieces of a run of rubies set as one (root ADR 0511), at the span
of its first ruby, as one ruby of their segments was.
-}
rubyRunPieces :: ComposeEnv -> [(SrcSpan, RubyAnnotation)] -> [(Sourced, Piece)]
rubyRunPieces env run = case run of
  (sp, _) : _ ->
    let pieces = rubyPieces env (map snd run)
        bases = T.concat [base | PRuby _ _ base _ _ <- pieces]
        -- the places of the base characters when the bases are of texts alone (root ADR 0663)
        traced = case concat <$> traverse (fmap concat . traverse rubyBaseSegments . raBase . snd) run of
          Just segs | let whole = withOrigins segs sp, isJust (tracedCharacters whole bases) -> Just whole
          _ -> Nothing
        sourced from = \case
          PRuby _ _ base _ reading
            | Just whole <- traced ->
                let after = maybe 0 ((+ 1) . T.length) reading
                 in withOrigins (textSegments (sliceOrigins whole bases from (from + T.length base)) base <> [Segment NodeSegment after sp {spanOrigins = Nothing} | after > 0]) sp
          _ -> sp
        froms = scanl (+) 0 [case p of PRuby _ _ base _ _ -> T.length base; _ -> 0 | p <- pieces]
     in [(((ceSizeSource env, sourced from p), const (spanStart sp), const sp), p) | (p, from) <- zip pieces froms]
  [] -> []

{- | The table of the origins of the characters of a ruby base made of
texts alone, in the order 'baseChars' gives them (root ADR 0663); nothing
for a base with a character of another kind, or a text without a table.
-}
rubyBaseSegments :: InlineNoRuby -> Maybe [Segment]
rubyBaseSegments = \case
  Text sp t | isJust (spanOrigins sp) -> Just (textSegments sp t)
  Color _ _ xs -> inner xs
  CharStyle _ _ xs -> inner xs
  OpenTypeFeatures _ _ _ xs -> inner xs
  FontAxes _ _ _ xs -> inner xs
  Link _ _ xs -> inner xs
  Lang _ _ xs -> inner xs
  Resolved _ _ _ xs -> inner xs
  Distribute _ _ xs -> inner xs
  Boxed _ _ xs -> inner xs
  Kenten _ _ xs -> inner xs
  _ -> Nothing
  where
    inner = fmap concat . traverse rubyBaseSegments

{- | Ruby: half-size reading above the base. The rubies of a run of two or
more, or of one base character, are mono ruby; one ruby over several
characters is a group ruby (golem-layout ADR 0009, root ADR 0511). Mono
ruby may break between bases. The width is decided with the neighbours
('itemsFor').
-}
rubyPieces :: ComposeEnv -> [RubyAnnotation] -> [Piece]
rubyPieces env segs
  | length parts > 1 && any tooLong parts && totalReading > totalBase =
      let firstLook = case parts of (look, _, _, _) : _ -> look; [] -> lk
          other = T.concat [fromMaybe "" (lkRubyOtherReading look) | (look, _, _, _) <- parts]
          groupedLook = firstLook {lkRubyOtherReading = if isJust (lkRubyOtherReading firstLook) then Just other else Nothing, lkRubyOptions = (lkRubyOptions firstLook) {roReadingKenten = concat [take (maybe 0 T.length reading) (roReadingKenten (lkRubyOptions look) <> repeat Nothing) | (look, _, _, reading) <- parts], roOtherKenten = concat [take (maybe 0 T.length (lkRubyOtherReading look)) (roOtherKenten (lkRubyOptions look) <> repeat Nothing) | (look, _, _, _) <- parts]}}
       in [PRuby groupedLook GroupRuby (T.concat [base | (_, base, _, _) <- parts]) (concat [looks | (_, _, looks, _) <- parts]) (Just (T.concat [fromMaybe "" reading | (_, _, _, reading) <- parts]))]
  | otherwise = concat (zipWith piece [0 :: Int ..] parts)
  where
    lk = (ceLook env) {lkKenten = Nothing}
    parts =
      [ let opts = raOptions seg
            inheritMarks reading marks = case lkKenten (ceLook env) of
              Nothing -> marks
              Just shape -> take (maybe 0 T.length reading) (map (Just . fromMaybe (kentenShapeName shape)) (marks <> repeat Nothing))
            styled = lk {lkRubyOptions = opts {roReadingKenten = inheritMarks (Just (raReading seg)) (roReadingKenten opts), roOtherKenten = inheritMarks (raOtherReading seg) (roOtherKenten opts)}, lkRubyOtherReading = raOtherReading seg}
            chars = concatMap (baseChars env styled) (raBase seg)
         in (styled, T.concat (map fst chars), map snd chars, Just (raReading seg))
      | seg <- segs
      ]
    widths (look, base, looks, reading) =
      (sum (baseAdvances env look looks base), max (sum (readingAdvances env (withRubyReading env look) reading)) (sum (readingAdvances env (withRubyReading env look) (lkRubyOtherReading look))))
    tooLong part = let (base, reading) = widths part in reading > base
    totalBase = sum (map (fst . widths) parts)
    totalReading = max (sum [sum (readingAdvances env (withRubyReading env look) reading) | (look, _, _, reading) <- parts]) (sum [sum (readingAdvances env (withRubyReading env look) (lkRubyOtherReading look)) | (look, _, _, _) <- parts])
    piece i (look, base, looks, reading) =
      let kind = if length segs >= 2 || length looks == 1 then MonoRuby else GroupRuby
       in [PRubyBreak | i > 0] <> [PRuby look {lkRubyFollowed = i < length parts - 1} kind base looks reading]

withRubyReading :: ComposeEnv -> Look -> Look
withRubyReading env look =
  {- the tracking inside the reading is that of the reading-style, 0 without
  one: the outer tracking stays outside (root ADR 0507) -}
  let reading = fromMaybe ((readingLook look) {lkTracking = 0}) (ceRubyReading env look)
      size = case roSize (lkRubyOptions look) of
        Nothing -> lkSize reading
        Just (RubySizeAbsolute n) -> n
        Just (RubySizeRelative r) -> zwToSp (if isScript look then lkNominalSize look else lkSize look) r
   in look {lkRubyReading = Just reading {lkSize = size, lkNominalSize = size}}

{- | The characters of a ruby base, each with its look (golem-layout ADR
0011): a character style or colour inside restyles its characters as
outside a ruby; kenten, tate-chu-yoko and numbers keep the look around
them; notes, index marks and the rest give no characters.
-}
baseChars :: ComposeEnv -> Look -> InlineNoRuby -> [(Text, Look)]
baseChars env lk inl = case inl of
  Text _ t -> each t
  QuoteMark _ side t -> [(u, l {lkQuoteClass = Just (quoteClass side)}) | (u, l) <- each t]
  Color _ _ xs -> inner xs
  CharStyle _ _ xs -> inner xs
  OpenTypeFeatures _ _ _ xs -> inner xs
  FontAxes _ _ _ xs -> inner xs
  FontFallback _ _ xs -> inner xs
  Outlined _ xs -> inner xs
  VariationGlyph sp base selector _ -> explicit (VariationRequest sp base selector) (T.pack [base, selector])
  DirectCid _ cid role collection t -> explicit (CidRequest cid role collection) t
  Link _ _ xs -> inner xs
  -- a language span in a base: the look of its characters is of its language (docs/adr ADR 0187)
  Lang _ l xs -> concatMap (baseChars env lk {lkLang = Just l}) xs
  Resolved _ _ _ xs -> concatMap (baseChars env lk) xs
  -- the phrase of a [distribute] a plugin put in a base, not laid (root ADR 0491)
  Distribute _ _ xs -> concatMap (baseChars env lk) xs
  Boxed _ _ xs -> concatMap (baseChars env lk) xs
  Kenten _ _ xs -> concatMap (baseChars env lk) xs
  Tcy _ t -> each (tcyText t)
  Warichu _ t -> each t
  Upright _ t -> each t
  InlineUnit _ _ t -> each t
  Number _ n _ -> each (renderIRNumber n)
  _ -> []
  where
    -- a base character with its combining characters is one base (golem-driver ADR 0036)
    each t = [(u, positioned u) | u <- fontUnits env lk clusters t]
    positioned u = case clusters u of
      _ : _ : _ -> lk {lkRubyBaseLength = Just (T.length u)}
      _ -> lk
    inner = concatMap (baseChars env (ceRestyle env lk (withRuby inl)))
    explicit request t = [(t, (positioned t) {lkInlineGlyph = Just request, lkRubyBaseLength = Just (T.length t)})]

-- | An inline without ruby as an inline: the 'Ruby' constructor cannot occur.
withRuby :: InlineNoRuby -> Inline
withRuby = \case
  Text s t -> Text s t
  QuoteMark s q t -> QuoteMark s q t
  Kenten s sh xs -> Kenten s sh (map withRuby xs)
  Color s c xs -> Color s c (map withRuby xs)
  CharStyle s c xs -> CharStyle s c (map withRuby xs)
  OpenTypeFeatures s features fallback xs -> OpenTypeFeatures s features fallback (map withRuby xs)
  FontAxes s n axes xs -> FontAxes s n axes (map withRuby xs)
  FontFallback s roles xs -> FontFallback s roles (map withRuby xs)
  Outlined s xs -> Outlined s (map withRuby xs)
  VariationGlyph s c v fallback -> VariationGlyph s c v fallback
  DirectCid s cid role collection t -> DirectCid s cid role collection t
  Tcy s t -> Tcy s t
  Warichu s t -> Warichu s t
  Upright s t -> Upright s t
  InlineUnit s a t -> InlineUnit s a t
  Number s n st -> Number s n st
  Ref s k l -> Ref s k l
  Deferred s e -> Deferred s e
  Note s n lbl bs -> Note s n lbl bs
  Sidenote s n lbl bs -> Sidenote s n lbl bs
  Endnote s n lbl bs -> Endnote s n lbl bs
  IndexMark s e -> IndexMark s (absurd <$> e)
  Cite s is -> Cite s (map (fmap absurd) is)
  ProofComment s t -> ProofComment s t
  LineBreak s -> LineBreak s
  JoinLeft s -> JoinLeft s
  JoinUp s -> JoinUp s
  Aki s a -> Aki s a
  Kern s q -> Kern s q
  Fill s -> Fill s
  HideInline s w -> HideInline s w
  Distribute s w xs -> Distribute s w (map withRuby xs)
  Boxed s w xs -> Boxed s w (map withRuby xs)
  MathInline s src expr -> MathInline s src expr
  DisplayMath s lbl m -> DisplayMath s lbl m
  TikzInline s alt body opts -> TikzInline s alt body opts
  ChannelItem s c -> ChannelItem s c
  Link s u xs -> Link s u (map withRuby xs)
  Lang s l xs -> Lang s l (map withRuby xs)
  Resolved s k l xs -> Resolved s k l (map withRuby xs)

-- | The advance of a character in a look, in sp.
trial1, trial2, trial3, trial4 :: Bool
trial1 = irTrial 1
trial2 = irTrial 2
trial3 = irTrial 3
trial4 = irTrial 4
{-# NOINLINE trial1 #-}
{-# NOINLINE trial2 #-}
{-# NOINLINE trial3 #-}
{-# NOINLINE trial4 #-}

-- | 'L.zwToSp' without the reduction of the product: the ratio is rounded half to even from its numerator and denominator.
zwToSp :: Sp -> Rational -> Sp
zwToSp size r
  | trial4 = zwFast size r
  | otherwise = L.zwToSp size r

zwFast :: Sp -> Rational -> Sp
zwFast (Sp size) r
  | d == 1 = Sp n
  | otherwise =
      let (q, m) = n `divMod` d
       in Sp $ case compare (2 * m) d of
            LT -> q
            GT -> q + 1
            EQ -> if even q then q else q + 1
  where
    d = denominator r
    n = numerator r * size

advance :: ComposeEnv -> Look -> Char -> Sp
advance env lk c = zwToSp (lkSize lk) (ceCellRatio env * ceAdvance env lk c)

-- | The tracking of a look in sp: lkTracking thousandths of its size (docs/adr/0020).
tracking :: Look -> Sp
tracking lk = Sp (round (toInteger (lkTracking lk) * unSp (lkSize lk) % 1000))

{- | The pair kerning of Japanese characters (docs/adr/0020): two boxes of
one Japanese character each, side by side, of the same look with metrics
kerning and neither of them punctuation or an inseparable character
(golem-driver ADR 0020), whose spacing the rules of
JLReq decide. The kerning widens (narrows) the first box and is given
back at its end edge, so that it does not count at the end of a line.
-}
kernPairs :: ComposeEnv -> [Item] -> [Item]
kernPairs env = \case
  Box w p : rest@(Box _ c : _)
    | Just a <- single p,
      Just b <- single c,
      bcLook p == bcLook c,
      lkKerning (bcLook p) == KernMetrics,
      not (lkCode (bcLook p)) ->
        let k = zwToSp (lkSize (bcLook p)) (ceKern env (bcLook p) a b)
         in Box (w + k) p {bcEdgeEnd = bcEdgeEnd p - k} : kernPairs env rest
  x : rest -> x : kernPairs env rest
  [] -> []
  where
    single c = case T.unpack (baseText (bcText c)) of
      [ch]
        | boxKind c `elem` [KindText, KindKenten],
          lookClass (bcLook c) ch `notElem` [Western, Phonetic, Opening, Closing, FullStop, Comma, MiddleDot, Inseparable] ->
            Just ch
      _ -> Nothing

-- ------------------------------------------------------------------ items

{- | Space before and after a punctuation glyph, in em (JLReq: the glyph
sits in half of its full-width cell).
-}
punctSpace :: CharClass -> (Rational, Rational)
punctSpace = \case
  Opening -> (1 / 2, 0)
  Closing -> (0, 1 / 2)
  FullStop -> (0, 1 / 2)
  Comma -> (0, 1 / 2)
  MiddleDot -> (1 / 4, 1 / 4)
  _ -> (0, 0)

{- | The box of a punctuation glyph narrower than full width
(docs/adr/0302), given its class, the size and the advance of its glyph:
the width of the box and where the glyph starts in it. Nothing for a
glyph of full width or more, and for a character that is not JLReq's
punctuation.
-}
narrowPunctuation :: CharClass -> Sp -> Sp -> Maybe (Sp, Sp)
narrowPunctuation cls size a
  | (pre, post) /= (0, 0) && a < size =
      let w = max a (size - zwToSp size (pre + post))
          off = case cls of
            Opening -> w - a
            MiddleDot -> Sp ((unSp w - unSp a) `div` 2)
            _ -> 0
       in Just (w, off)
  | otherwise = Nothing
  where
    (pre, post) = punctSpace cls

{- | Whether a character takes kenten (golem-driver ADR 0019): not
punctuation (P), a separator (Z) or a control or format character (Cc,
Cf), as CSS text-emphasis has it.
-}
takesKenten :: Char -> Bool
takesKenten c = case generalCategory c of
  ConnectorPunctuation -> False
  DashPunctuation -> False
  OpenPunctuation -> False
  ClosePunctuation -> False
  InitialQuote -> False
  FinalQuote -> False
  OtherPunctuation -> False
  Space -> False
  LineSeparator -> False
  ParagraphSeparator -> False
  Control -> False
  Format -> False
  _ -> True

-- | Kana a ruby may overhang: hiragana, katakana, small kana and the long vowel mark.
isKanaClass :: CharClass -> Bool
isKanaClass cls = cls `elem` [Kana, SmallKana, ProlongedSound]

{- | The advances of the base characters of a ruby (a base character with
its combining characters, golem-driver ADR 0036), each in its own look
(golem-layout ADR 0011); characters without one take the ruby's look.
The base-tracking of [composition.ruby] goes between two of them (root
ADR 0507).
-}
baseAdvances :: ComposeEnv -> Look -> [Look] -> Text -> [Sp]
baseAdvances env lk looks base =
  let units = rubyBaseUnits lk looks base
   in trackInside (baseGaps (ceRuby env) (map (lkSize . snd) units)) [unit l u | (u, l) <- units]
  where
    -- a base character and its combining characters, shaped together (golem-driver ADR 0036)
    unit l u
      | Just CidRequest {} <- lkInlineGlyph l = zwToSp (lkSize l) (ceWordAdvance env l u)
      | ceVertical env, isEmojiCluster u, usesUnicodeFont (Just env) l u = lkSize l
      | otherwise = case T.unpack u of
          [c] -> advance env l c
          _ -> zwToSp (lkSize l) (ceWordAdvance env l u)

-- | Recover the positioned base units and the look of each one.
rubyBaseUnits :: Look -> [Look] -> Text -> [(Text, Look)]
rubyBaseUnits lk looks = go (looks <> repeat lk)
  where
    go (look : rest) t
      | Just (c, after) <- T.uncons t =
          let (unit, remaining) = case lkRubyBaseLength look of
                Just n -> T.splitAt n t
                Nothing
                  | isSpace c || isExtending c -> (T.singleton c, after)
                  | otherwise -> let (marks, more) = T.span isExtending after in (T.cons c marks, more)
           in (unit, look) : go rest remaining
    go _ _ = []

-- | Whether a look is of superscript or subscript (docs/adr/0269).
isScript :: Look -> Bool
isScript = (/= PositionNormal) . lkPosition

-- | The look of a piece; Nothing for the pieces without one.
pieceLook :: Piece -> Maybe Look
pieceLook = \case
  PChar lk _ _ -> Just lk
  PWord lk _ _ _ -> Just lk
  PLocator lk _ _ _ _ _ -> Just lk
  PSpace lk _ _ -> Just lk
  PBox lk _ _ _ -> Just lk
  PMathBox lk _ _ -> Just lk
  PWarichu lk _ _ _ -> Just lk
  PRuby lk _ _ _ _ -> Just lk
  PAki lk _ -> Just lk
  PKern lk _ -> Just lk
  PHide lk _ -> Just lk
  PFill lk -> Just lk
  PDistributeStart lk _ -> Just lk
  PCode lk _ _ _ -> Just lk
  PDashes lk _ -> Just lk
  PMark _ lk _ _ _ _ -> Just lk
  _ -> Nothing

{- | The ranges of superscript and subscript (docs/adr/0269): the longest
runs of pieces of one position other than normal, anchors and the breaks
between mono ruby bases inside them. Each range is set in the glyphs of
the font when 'ceScriptGlyphs' says so for all its characters, its looks
then shaped with sups (subs) after every feature at their size; otherwise
by synthesis, its looks at 7/12 of their nominal size s, moved by s/3 up
(right in vertical text) for superscript and down (left) for subscript,
after their baseline shift. One piece for each piece.
-}
scriptRanges :: ComposeEnv -> [Piece] -> [Piece]
scriptRanges env = go
  where
    go ps = case break (isJust . positionOf) ps of
      (normal, []) -> normal
      (normal, rest@(p : _)) ->
        let pos = fromMaybe PositionNormal (positionOf p)
            (range, after) = span (\q -> positionOf q == Just pos || transparent q) rest
            -- the pieces that carry no look at the end belong after the range
            (tailing, range') = span transparent (reverse range)
            inRange = reverse range'
            glyphs = ceScriptGlyphs env pos (concatMap charsOf inRange)
         in normal <> map (settle pos glyphs) inRange <> reverse tailing <> go after
    positionOf q = pieceLook q >>= \lk -> if isScript lk then Just (lkPosition lk) else Nothing
    transparent = \case
      PAnchor _ -> True
      PShy {} -> True
      PRubyBreak -> True
      _ -> False
    charsOf = \case
      PChar lk c _ -> [(lk, c)]
      PWord lk t _ _ -> [(lk, c) | c <- T.unpack t]
      PMark _ lk parts _ _ (Just CiteNoteMarkNumber {}) -> [(lk, c) | c <- T.unpack (markPartsText parts)]
      PLocator lk label delimiter value after _ -> [(lk, c) | c <- T.unpack (citationText [CiteLocatorFormatted label delimiter value after])]
      PSpace lk _ _ -> [(lk, ' ')]
      PBox lk t _ _ -> [(lk, c) | c <- T.unpack t]
      PMathBox lk _ _ -> [(lk, c) | c <- T.unpack mathBoxMark]
      PWarichu lk a b _ -> [(lk, c) | c <- T.unpack (a <> b)]
      PRuby lk _ base looks _ -> zip (looks <> repeat lk) (T.unpack base)
      PCode lk t _ _ -> [(lk, c) | c <- T.unpack t]
      PDashes lk t -> [(lk, c) | c <- T.unpack t]
      _ -> []
    settle pos glyphs = \case
      PChar lk c vs -> PChar (set lk) c vs
      PWord lk t shys ws -> PWord (set lk) t shys ws
      PMark place lk parts ps pe number@(Just CiteNoteMarkNumber {}) -> PMark (set place) (set lk) parts ps pe number
      PLocator lk label delimiter value after inner -> PLocator (set lk) label delimiter value after inner
      PSpace lk held n -> PSpace (set lk) held n
      PBox lk t kind w -> PBox (set lk) t kind (if w == lkSize lk then lkSize (set lk) else w)
      PMathBox lk mb@(MathBoxPicture _ w _ _) _ -> PMathBox (set lk) mb (zwToSp (lkSize (set lk)) w)
      PMathBox lk mb w -> PMathBox (set lk) mb (if w == lkSize lk then lkSize (set lk) else w)
      PRuby lk kind base looks reading -> PRuby (set lk) kind base (map set looks) reading
      PWarichu lk a b w -> PWarichu (set lk) a b (zwToSp w (toRational (unSp (lkSize (set lk))) / toRational (unSp (lkSize lk))))
      PAki lk a -> PAki (set lk) a
      PKern lk q -> PKern (set lk) q
      PCode lk t ps pe -> PCode (set lk) t ps pe
      PDashes lk t -> PDashes (set lk) t
      other -> other
      where
        set lk
          | glyphs = lk {lkScriptGlyphs = True}
          | otherwise =
              let n = unSp (lkNominalSize lk)
                  shift = Sp (n `div` 3)
               in lk
                    { lkSize = Sp ((7 * n) `div` 12),
                      lkBaselineShift = lkBaselineShift lk + (if pos == PositionSuperscript then shift else negate shift)
                    }

{- | The advances of the reading characters in the 'readingLook' of the base,
as drawn, with the tracking of that look between two of them (root ADR
0507).
-}
readingAdvances :: ComposeEnv -> Look -> Maybe Text -> [Sp]
readingAdvances env lk = maybe [] reading
  where
    r = readingLook lk
    reading t =
      let units = fontUnits env r (map T.singleton . T.unpack) t
       in trackInside (unitGaps (tracking r) t units) (map width units)
    width u
      | ceVertical env, isEmojiCluster u, usesUnicodeFont (Just env) r u = lkSize r
      | otherwise = case T.unpack u of
          [c] -> advance env r c
          _ -> zwToSp (lkSize r) (ceCellRatio env * ceWordAdvance env r u)

{- | The items of a piece between its neighbours, given whether the boxes
of a Latin word right before it have a character before a run of hyphens
and dashes at its start (docs/adr ADR 0280).
-}
itemsFor :: ComposeEnv -> Bool -> Maybe Piece -> Piece -> Maybe Piece -> [Item]
itemsFor env lead prev p next = case p of
  PLocator lk label delimiter value after inner -> fst (locatorItems env lead prev next lk label delimiter value after inner)
  PChar lk c vs ->
    let cls = lookClass lk c
        fs = lkSize lk
        (pre, post) = punctSpace cls
        -- with variation selectors: shaped together with them
        full
          | Just CidRequest {} <- lkInlineGlyph lk = zwToSp fs (ceWordAdvance env lk (T.cons c vs))
          | T.null vs = advance env lk c
          | otherwise = zwToSp fs (ceCellRatio env * ceWordAdvance env lk (T.cons c vs))
        -- a glyph narrower than full width takes a box of max a (1zw - aki) (docs/adr/0302)
        w = maybe (full - zwToSp fs (pre + post)) fst (narrowPunctuation cls fs full)
        -- tracking after the character, given back at the line end (docs/adr/0020)
        t = tracking lk
        originalFull
          | Just CidRequest {} <- lkInlineGlyph lk = full
          | T.null vs = zwToSp fs (ceAdvance env lk c)
          | otherwise = zwToSp fs (ceWordAdvance env lk (T.cons c vs))
        cellEnd = originalFull - full
        -- kenten on characters other than punctuation and separators (golem-driver ADR 0019)
        tag
          | isJust (lkKenten lk) && takesKenten c = KindKenten
          | ceVertical env && isLatinClass cls, not explicitCid = KindRotated
          | pre + post > 0 = KindPunctuation
          | otherwise = KindText
        explicitCid = case lkInlineGlyph lk of Just CidRequest {} -> True; _ -> False
        hang = if ceHanging env && cls `elem` [FullStop, Comma] then w else 0
     in [Box (w + t) (BoxContent (T.cons c vs) False 0 hang (fromEnum tag) lk 0 (cellEnd - t) [] 0 0 (ceBoxSource env) Nothing (Leaf (ceSite env) (ceLeaf env)) (ceBoxAt env 0) Nothing Nothing Nothing)]
  -- a word of superscript or subscript is not broken (docs/adr/0269)
  PWord look word shys ws
    | isScript lk -> [x | x@Box {} <- wordItems env lk False word shys Nothing]
    | otherwise -> wordItems env lk lead word shys ws
    where
      -- a word outside a span that a character of both scripts joined is set in the Latin font (root ADR 0628)
      latinWord = isNothing (lkLang look) && T.any (\c -> isJoinerCharacter c && not (latinWordChar look c)) word
      lk = if trial3 && lkLatinWord look == latinWord then look else look {lkLatinWord = latinWord}
  PSpace lk held count ->
    let sw = advance env lk ' '
        outlined = isJust (lkOutline lk)
        wordKind = if outlined then OutlinedWordSpaceGlue count else WordSpaceGlue
        otherKind = if outlined then OutlinedOtherSpaceGlue count else OtherGlue
        space
          | lkCode lk || isScript lk = Glue (sw + tracking lk) 0 0 otherKind 0 -- a space of inline code neither stretches nor shrinks (golem-layout ADR 0017)
          -- a space between words, in the size of its characters (docs/adr/0278)
          | otherwise = Glue (sw + tracking lk) (Sp (unSp sw `div` 2)) (Sp (unSp sw `div` 3)) wordKind (lkSize lk)
     in {- a space inside a range of superscript or subscript neither breaks nor
        stretches, and no line breaks before a range (docs/adr/0269); nor at a
        space held, between the label of a page and its value (docs/adr/0277) -}
        [Penalty 0 infPenalty NoHyphen | held || (not (lkCode lk) && (isScript lk || maybe False (maybe False isScript . pieceLook) next))] <> [space]
  -- a tate-chu-yoko is one box from outside: the tracking after it, given back at the line end (docs/adr/0370)
  PBox lk t kind w ->
    let extra =
          if kind `elem` [KindTcy, KindUpright, KindFit] || (kind == KindText && isEmojiCluster t && usesUnicodeFont (Just env) lk t)
            then tracking lk
            else 0
        end = if kind == KindUpright then lkSize lk - w else 0
     in [Box (w + extra) (BoxContent t False 0 0 (fromEnum kind) lk 0 (end - extra) [] 0 0 (ceBoxSource env) Nothing (Leaf (ceSite env) (ceLeaf env)) (ceBoxAt env 0) Nothing Nothing Nothing)]
  PMathBox lk mb w ->
    [Box w (BoxContent mathBoxMark False 0 0 (fromEnum KindMath) lk 0 0 [] 0 0 (ceBoxSource env) Nothing (Leaf (ceSite env) (ceLeaf env)) (ceBoxAt env 0) Nothing Nothing (Just mb))]
  PWarichu lk a b w ->
    [Box w (BoxContent (a <> b) False 0 0 (fromEnum KindWarichu) lk 0 0 [] 0 0 (ceBoxSource env) Nothing (Leaf (ceSite env) (ceLeaf env)) (ceBoxAt env 0) (Just (a, b)) Nothing Nothing)]
  PRuby lk kind base looks reading ->
    let style = rubyStyleWith (lkRubyOptions lk) (ceRuby env)
        -- the reading measured and drawn in its character style (docs/adr/0369)
        withReading = withRubyReading env
        baseWidths = baseAdvances env lk looks base
        bounds = (allowance True prev, allowance False next)
        firstWidths = readingAdvances env (withReading lk) reading
        otherWidths = readingAdvances env (withReading lk) (lkRubyOtherReading lk)
        width = max (rpWidth (placeRuby style kind baseWidths firstWidths bounds)) (rpWidth (placeRuby style kind baseWidths otherWidths bounds))
        rp = placeRubyMinimum width style kind baseWidths firstWidths bounds
        otherPlacement = placeRubyMinimum width style kind baseWidths otherWidths bounds
        startOverhang = max (rpOverhangStart rp) (rpOverhangStart otherPlacement)
        endOverhang = max (rpOverhangEnd rp) (rpOverhangEnd otherPlacement)
        -- how far the reading may overhang a neighbour: kana up to half its
        -- advance, the free space of a neighbouring reading, nothing else;
        -- a neighbouring base is measured in the looks of its characters
        allowance before = \case
          _ | let side = roOverhangSide (lkRubyOptions lk), side == RubyOverhangNone || (before && side == RubyOverhangEnd) || (not before && side == RubyOverhangStart) -> 0
          _ | not (rsOverhangOntoKana style) -> 0
          Just (PChar lk' c _)
            | isNothing (lkKenten lk') ->
                let cls = lookClass lk' c
                    (pre, post) = punctSpace cls
                    room
                      | isKanaClass cls = Sp (unSp (advance env lk' c) `div` 2)
                      | Just (punctWidth, offset) <- narrowPunctuation cls (lkSize lk') (advance env lk' c) = if before then punctWidth - offset - advance env lk' c else offset
                      | otherwise = zwToSp (lkSize lk') (if before then post else pre)
                 in min (rsOverhang style) room
          Just (PRuby lk' _ b ls Nothing) -> case (if before then reverse else id) (rubyBaseUnits lk' ls b) of
            (u, lc) : _ | Just (c, _) <- T.uncons u, isKanaClass (charClass c) -> min (rsOverhang style) (Sp (unSp (advance env lc c) `div` 2))
            _ -> 0
          Just (PRuby lk' k b ls r@(Just _)) ->
            let style' = rubyStyleWith (lkRubyOptions lk') (ceRuby env)
                baseAdv = baseAdvances env lk' ls b
                readings = [readingAdvances env (withReading lk') x | x <- r : [lkRubyOtherReading lk' | isJust (lkRubyOtherReading lk')]]
                width' = maximum (sum baseAdv : map sum readings)
                free ras =
                  let placed = placeRubyMinimum width' style' k baseAdv ras (0, 0)
                   in case (rpReading placed, reverse (zip (rpReading placed) ras)) of
                        (firstPos : _, (lastPos, lastAdv) : _) -> if before then rpWidth placed - (lastPos + lastAdv) else firstPos
                        _ -> 0
                room = minimum (map free readings)
             in min (rsOverhang style) (max 0 room)
          _ -> 0
        tag = case kind of
          MonoRuby -> KindRuby
          GroupRuby -> KindGroupRuby
        -- one box from outside: the tracking after it, nothing of it inside the base or the reading,
        -- given back at the line end (docs/adr/0370); after a segment of a mono ruby that
        -- another follows, the base-tracking too, given back as well (root ADR 0507)
        outer = tracking lk + segmentGap style (lkRubyFollowed lk) (map (lkSize . snd) (rubyBaseUnits lk looks base))
     in [Box (rpWidth rp + outer) (BoxContent (base <> maybe "" ("|" <>) reading) False 0 0 (fromEnum tag) (withReading lk) startOverhang (endOverhang - outer) looks 0 0 (ceBoxSource env) Nothing (Leaf (ceSite env) (ceLeaf env)) (ceBoxAt env 0) Nothing Nothing Nothing)]
  PRubyBreak -> [Penalty 0 0 NoHyphen]
  -- normalize sees no box next to these items: the spacing is that of the line's edge
  PForcedBreak -> lineEnd
  -- zw is the size of the type at its place; an empty box: no break between it and a neighbouring box (golem-layout ADR 0012)
  PAki lk a ->
    let w = case a of
          AkiZw r -> zwToSp (lkSize lk) r
          AkiAbs x -> x
     in [Box w (BoxContent "" False 0 0 (fromEnum KindAki) lk 0 0 [] 0 0 (ceBoxSource env) Nothing (Leaf (ceSite env) (ceLeaf env)) (ceBoxAt env 0) Nothing Nothing Nothing)]
  PKern lk q ->
    [Box (zwToSp (lkSize lk) q) (BoxContent "" False 0 0 (fromEnum KindKern) lk 0 0 [] 0 0 (ceBoxSource env) Nothing noLeaf (ceBoxAt env 0) Nothing Nothing Nothing)]
  -- root ADR 0491
  PFill _ -> [fillGlue]
  PHide lk amount ->
    let w = case amount of
          AkiZw r -> zwToSp (lkSize lk) r
          AkiAbs x -> x
     in [Box w (BoxContent "" False 0 0 (fromEnum KindHide) lk 0 0 [] 0 0 (ceBoxSource env) Nothing (Leaf (ceSite env) (ceLeaf env)) (ceBoxAt env 0) Nothing Nothing Nothing)]
  {- the start of the phrase of a [distribute], an empty box that keeps its
  width, zw the size of the type there; 'layDistributes' lays the phrase -}
  PDistributeStart lk a ->
    let w = case a of
          AkiZw r -> zwToSp (lkSize lk) r
          AkiAbs x -> x
     in [Box 0 (BoxContent "" False 0 0 (fromEnum KindDistributeStart) lk 0 0 [] 0 0 (ceBoxSource env) Nothing (Leaf (ceSite env) (ceLeaf env)) (ceBoxAt env 0) Nothing (Just (w, [])) Nothing)]
  PDistributeEnd -> [Box 0 (BoxContent "" False 0 0 (fromEnum KindDistributeEnd) (ceLook env) 0 0 [] 0 0 (ceBoxSource env) Nothing (Leaf (ceSite env) (ceLeaf env)) (ceBoxAt env 0) Nothing Nothing Nothing)]
  PCode lk run ps pe -> codeItems env lk run ps pe
  {- a run of dashes: an em for each, whatever the font's advance; inseparable
  at both ends, so the spacing and the breaks around it are those of one
  dash; the tracking once, after it (docs/adr ADR 0172) -}
  PDashes lk d ->
    let t = tracking lk
        w = lkSize lk * fromIntegral (T.length d)
     in [Box (w + t) (BoxContent d False 0 0 (fromEnum KindDashes) lk 0 (negate t) [] 0 0 (ceBoxSource env) Nothing (Leaf (ceSite env) (ceLeaf env)) (ceBoxAt env 0) Nothing Nothing Nothing)]
  PMark place lk parts ps pe num -> [markItem env place lk parts ps pe num]
  PAnchor _ -> []
  PShy {} -> []
  PMathGlue _ w y z pen -> [Penalty 0 (min infPenalty pen) NoHyphen, Glue w y z OtherGlue 0]

{- | The box of the mark of a note in the text (golem-driver ADR 0018,
docs/adr/0177): one box, nothing breaks it and no aki set spaces it. Its
characters in the look of the mark, with its kerning, tracking and
proportional metrics; the tracking after each character but the last.
Across in horizontal text, as wide as its text; along the line in
vertical text, each part in its own box: a Japanese character upright,
Latin text turned, a tate-chu-yoko number an em of the mark.
-}
markItem :: ComposeEnv -> Look -> Look -> [MarkPart] -> Sp -> Sp -> Maybe MarkNumber -> Item
markItem env place lk parts ps pe num =
  let (txt, parts', w) = markLayout env lk parts ps pe
      citation = case num of Just CiteNoteMarkNumber {} -> True; _ -> False
      -- A bibliography number is ordinary citation text outside its reserved box.
      kind
        | citation = citeNoteBoxKind env parts'
        | otherwise = KindNoteMark
      afterTracking = if citation then tracking lk else 0
      -- numbered per page, the widest number the mark can take (docs/adr/0383)
      reserved = maybe w (\mn -> max w (markReserve env lk mn ps pe)) num
   in Box (reserved + afterTracking) (BoxContent txt False 0 0 (fromEnum kind) lk 0 (negate afterTracking) [] ps pe (ceBoxSource env) (Just (MarkBox place parts' num)) (Leaf (ceSite env) (ceLeaf env)) (ceBoxAt env 0) Nothing Nothing Nothing)

-- | The ordinary orientation of a bibliography number, without note-call placement.
citeNoteBoxKind :: ComposeEnv -> [(Int, Text, Sp)] -> BoxKind
citeNoteBoxKind env parts
  | ceVertical env && all (\(kind, _, _) -> kind == fromEnum KindRotated) parts = KindRotated
  | otherwise = KindText

{- | The text of a mark, its parts, each with the kind of its box, its
text and where it starts along the line from the start of the box, and
its width (golem-driver ADR 0018, docs/adr/0177).
-}
markLayout :: ComposeEnv -> Look -> [MarkPart] -> Sp -> Sp -> (Text, [(Int, Text, Sp)], Sp)
markLayout env lk parts ps pe =
  let m = lkSize lk
      tr = tracking lk
      txt = markPartsText parts
      units
        | ceVertical env = concatMap vertical parts
        | otherwise = [(KindText, txt, zwToSp m (ceWordAdvance env lk txt), T.length txt)]
      vertical = \case
        MarkTcy t -> [(KindTcy, t, m, 1)]
        MarkText t -> concatMap units' (groupBy (\a b -> latin a == latin b) (clusters t))
        -- each kanji of a number set flat: half its advance along the line (docs/adr/0381)
        MarkFlat t -> [(KindFlat, u, Sp (unSp (advanceOf u) `div` 2), T.length u) | u <- clusters t]
      -- a run of Latin text is turned as one; each other character stands in its own box
      units' us@(u : _)
        | latin u = let run = T.concat us in [(KindRotated, run, zwToSp m (ceWordAdvance env lk run), T.length run)]
      units' us = [(KindText, u, advanceOf u, T.length u) | u <- us]
      advanceOf u = case T.unpack u of
        [c] -> advance env lk c
        _ -> zwToSp m (ceWordAdvance env lk u)
      latin u = maybe False (isLatinClass . lookClass lk . fst) (T.uncons u)
      chars = sum [k | (_, _, _, k) <- units]
      -- each unit after the one before it and the tracking of that one's characters
      starts = scanl (\o (_, _, u, k) -> o + u + tr * fromIntegral k) ps units
      parts' = [(fromEnum kind, t, o) | ((kind, t, _, _), o) <- zip units starts]
      w = sum [u | (_, _, u, _) <- units] + tr * fromIntegral (max 0 (chars - 1)) + ps + pe
   in (txt, parts', w)

{- | The parts of the mark of a number of a channel (docs/adr/0177): a note
in [notes] mark-format, a sidenote its number alone in Arabic numerals.
-}
channelMarkParts :: ComposeEnv -> NoteChannel -> Int -> [MarkPart]
channelMarkParts env ch n = case ch of
  ChannelNote -> let MarkFormat pre notation suf = ceNoteMarkFormat env in markPartsShaped (ceVertical env) (ceNoteMarkFlat env) pre notation (toInteger n) suf
  ChannelSidenote -> markParts (ceVertical env) "" arabic (toInteger n) ""
  ChannelEndnote -> let MarkFormat pre notation suf = ceEndnoteMarkFormat env in markPartsShaped (ceVertical env) (ceEndnoteMarkFlat env) pre notation (toInteger n) suf

{- | The width a mark of a channel reserves when notes are numbered per
page (docs/adr/0383): the widest of the marks of the numbers from 1 to
the number of notes of the channel in the book, measured in the look of
the mark, with its padding; 0 when the channel has none. The key of the
reserve is the look (the effective style), the direction of the text
and the text around the number, which the format of the channel gives; a
reference to a note (root ADR 0422) measures the numbers alone.
-}
markReserve :: ComposeEnv -> Look -> MarkNumber -> Sp -> Sp -> Sp
markReserve env lk mn ps pe =
  let ch = mnChannel mn
      count = case ch of
        ChannelNote -> maybe 0 fst (ceMarkReserve env)
        ChannelSidenote -> maybe 0 snd (ceMarkReserve env)
        -- the endnotes are never numbered per page (root ADR 0412)
        ChannelEndnote -> 0
   in maximum (0 : [w | k <- [1 .. count], let (_, _, w) = markLayout env lk (numberMarkParts env mn k) ps pe])

{- | The parts of the mark of a number k of a numbered mark: those of the
format of its channel, or, for a reference to a note (root ADR 0422), those
of the number alone.
-}
numberMarkParts :: ComposeEnv -> MarkNumber -> Int -> [MarkPart]
numberMarkParts _ (CiteNoteMarkNumber _ _ _ _ notation) k = citeNoteNumberParts notation k
numberMarkParts env mn k
  | mnBare mn = bareNumberParts env k
  | otherwise = channelMarkParts env (mnChannel mn) k

-- | Keep the explicit bibliography notation; absence is raw Arabic, even vertically.
citeNoteNumberParts :: Maybe Text -> Int -> [MarkPart]
citeNoteNumberParts notation number =
  [MarkText (fromMaybe (T.pack (show number)) formatted)]
  where
    formatted = do
      name <- notation
      selected <- if name == "ordinal-en" then Just ordinalEnNotation else notationNamed name
      writeNumber selected (toInteger number)

{- | The parts of a number alone, as the text sets a number of no style
('numberPieces'): in horizontal text its Arabic numerals, in vertical text
in the notation of [numbers] vertical (root ADR 0422).
-}
bareNumberParts :: ComposeEnv -> Int -> [MarkPart]
bareNumberParts env k
  | not (ceVertical env) = [MarkText (T.pack (show k))]
  | otherwise = case verticalStyleOf (ceVerticalNumbers env) (toInteger k) of
      StyleKanji -> [MarkText (kanji (toInteger k))]
      StyleKanjiDigits -> [MarkText (kanjiDigits (toInteger k))]
      StyleTcy -> [MarkTcy (T.pack (show k))]

{- | A mark numbered per page with the number its page gives it
(docs/adr/0383): its text and parts are those of the new number, its
width the one it reserved. Any other box is as it is.
-}
renumberMark :: ComposeEnv -> (NoteChannel -> Int -> Int) -> BoxContent -> BoxContent
renumberMark env numberOf c = case bcMark c of
  Just mb@(MarkBox _ _ (Just num)) ->
    let n' = numberOf (mnChannel num) (mnNumber num)
        (txt, parts', _) = markLayout env (bcLook c) (numberMarkParts env num n') (bcPadStart c) (bcPadEnd c)
        tag = case num of CiteNoteMarkNumber {} -> fromEnum (citeNoteBoxKind env parts'); _ -> bcTag c
     in c {bcText = txt, bcTag = tag, bcMark = Just mb {mbParts = parts', mbNumber = Just num {mnNumber = n'}}}
  _ -> c

{- | The mark at the start of the body of a note or a sidenote numbered per
page (docs/adr/0383), or of a note whose number in kanji is set flat
(docs/adr/0381), as one box: the boxes of the first inline of the
composed items (the mark, in the look of its character style) and what is
between them become one box in the look of the first of them, set on its
own baseline. Numbered per page, the box reserves the widest number of
its channel, and the layout numbers it again as the marks in the text.
Items without a box of the first inline are as they are.
-}
markLabelBox :: ComposeEnv -> NoteChannel -> Int -> [Item] -> [Item]
markLabelBox env ch n items = case findFirst [] items of
  Just (revBefore, c, afterLast)
    | Box w c' <- markItem env (bcLook c) (bcLook c) (channelMarkParts env ch n) 0 0 (if ch == ChannelEndnote then Nothing else MarkNumber ch n False False <$ ceMarkReserve env) ->
        foldl' (flip (:)) (Box w c' {bcSource = bcSource c, bcLeaf = bcLeaf c, bcAt = bcAt c} : afterLast) revBefore
  _ -> items
  where
    isLabel c = bcLeaf c == Leaf (ceSite env) 0
    findFirst _ [] = Nothing
    findFirst revBefore (x : xs) = case x of
      Box _ c | isLabel c -> Just (revBefore, c, findAfterLast xs xs)
      _ -> findFirst (x : revBefore) xs
    findAfterLast after [] = after
    findAfterLast after (x : xs) = case x of
      Box _ c | isLabel c -> findAfterLast xs xs
      _ -> findAfterLast after xs

{- | A run of code (golem-driver ADR 0017): a box for each part of Latin
text, cut after each slash and run of low lines, and in code after each
run of hyphen-minus signs and full stops where it may break (golem-layout
ADR 0045), and in code a box for each character of other text, a base
character with its combining characters (golem-layout ADR 0034);
'normalize' decides the breaks between the boxes. No hyphenation,
protrusion or expansion.
-}
codeItems :: ComposeEnv -> Look -> Text -> Sp -> Sp -> [Item]
codeItems env lk run padStart padEnd =
  [ Box (w + tr * fromIntegral (if emoji then 1 else trackedChars seg) + ps + pe) (BoxContent seg False 0 0 (fromEnum tag) lk 0 (negate tr) [] ps pe (sliceBoxSource (ceBoxSource env) run k seg) Nothing (Leaf (ceSite env) (ceLeaf env)) (ceBoxAt env k) Nothing Nothing Nothing)
  | let lastIx = length segs - 1,
    -- the index of the first character of each part in the run (docs/adr ADR 0195)
    (i, k, seg) <- zip3 [0 :: Int ..] (scanl (\n x -> n + T.length x) 0 segs) segs,
    let latin = maybe False (isLatinClass . lookClass lk . fst) (T.uncons seg)
        emoji = isEmojiCluster seg && usesUnicodeFont (Just env) lk seg
        (tag, w)
          | emoji && ceVertical env = (KindUpright, lkSize lk)
          | ceVertical env && latin = (KindRotated, measured)
          | otherwise = (KindText, measured)
        measured = zwToSp (lkSize lk) (ceWordAdvance env lk seg)
        ps = if i == 0 then padStart else 0
        pe = if i == lastIx then padEnd else 0
  ]
  where
    segs = case ceUnicodeFont env of
      Nothing -> legacy run
      Just chosen -> unicodeFontUnits (\g -> chosen lk g && (isEmojiCluster g || splitCluster g)) legacy run
    legacy t = [unit | part <- slashParts t, seg <- T.groupBy sameSide part, unit <- if isCodeJapanese seg then clusters seg else [seg]]
    splitCluster g = case legacy g of
      _ : _ : _ -> True
      _ -> False
    tr = tracking lk
    {- the tracking after each character: a Japanese character of code
    is one box with its combining characters, of its advance and one
    tracking (golem-layout ADR 0034, C7); the Latin parts take one for
    each character -}
    trackedChars seg = if isCodeJapanese seg then 1 else T.length seg
    sameSide a b = isExtending b || isLatinClass (lookClass lk a) == isLatinClass (lookClass lk b)
    -- a run of Japanese characters of code, not of a URL (golem-layout ADR 0034)
    isCodeJapanese seg = lkCode lk && not (lkUrl lk) && maybe False (not . isLatinClass . lookClass lk . fst) (T.uncons seg)
    slashParts = if lkUrl lk then urlParts else codeParts
    {- code breaks after each slash (golem-driver ADR 0017), after the runs
    of low lines of the run but its first and its last (golem-layout ADR
    0031), and after its runs of hyphen-minus signs and full stops between
    two Latin characters (golem-layout ADR 0045) -}
    codeParts t = concatMap slashes (splitAtCuts (sort (lowLineCuts t <> stopCuts lk t)) 0 t)
    slashes t = case T.breakOn "/" t of
      (a, rest)
        | T.null rest -> [a | not (T.null a)]
        | otherwise -> (a <> "/") : slashes (T.drop 1 rest)

{- | A URL cut after each character it may break after (golem-layout ADR
0018): the characters of url.sty's breaks, but not a slash or a colon
before a slash, so that a run of slashes and "https://" stay whole.
-}
urlParts :: Text -> [Text]
urlParts t = filter (not . T.null) (go (T.unpack t))
  where
    go s = case cut s of
      (a, []) -> [T.pack a]
      (a, rest) -> T.pack a : go rest
    cut = \case
      [] -> ([], [])
      c : rest@(d : _) | c `elem` urlBreakChars, not (d == '/' && c `elem` ("/:" :: String)) -> ([c], rest)
      c : rest -> let (a, r) = cut rest in (c : a, r)

-- | The characters a URL may break after (golem-layout ADR 0018): url.sty's \UrlBreaks and \UrlBigBreaks.
urlBreakChars :: String
urlBreakChars = "/.@!_|;>]),?&'+=#:"

{- | The penalty of a break inside a URL after the text of a box, if it
may break there (golem-layout ADR 0018): 0 after a slash, 100 after the
other characters of 'urlBreakChars'.
-}
urlBreakAfter :: Text -> Maybe Int
urlBreakAfter t = case T.unsnoc t of
  Just (_, '/') -> Just 0
  Just (_, c) | c `elem` urlBreakChars -> Just 100
  _ -> Nothing

{- | Whether text breaks as code: only at spaces and after a slash, with
no hyphenation and no aki inside (golem-driver ADR 0017, golem-doc ADR 0005).
-}
breaksAsCode :: Look -> Bool
breaksAsCode lk = lkCode lk || lkUrl lk

{- | The padding of inline code (golem-driver ADR 0029): in each run of
pieces of code with the same background and padding (spaces, tabs, note
marks and ruby included, anchors skipped), the first piece that is not a
space takes the padding before it and the last such piece the padding
after it when they are runs of code or note marks (golem-layout ADR 0048).
The spaces at the ends stay glue outside the padding.
-}
padCode :: [Piece] -> [Piece]
padCode = \case
  [] -> []
  p : rest
    | Just k <- codeKey p ->
        let (run, rest') = span (\q -> transparent q || codeKey q == Just k) rest
         in padded (p : run) <> padCode rest'
    | otherwise -> p : padCode rest
  where
    codeKey = \case
      PCode l _ _ _ -> key l
      PSpace l _ _ -> key l
      PChar l _ _ -> key l
      PMark _ l _ _ _ _ -> key l
      PRuby l _ _ _ _ -> key l
      PRubyBreak -> Nothing
      _ -> Nothing
    key l = if lkCode l then Just (lkBackground l, lkPadding l) else Nothing
    transparent = \case
      PAnchor _ -> True
      PShy {} -> True
      PRubyBreak -> True
      _ -> False
    -- the padding goes on the first and the last piece that is not a space when they are code (golem-layout ADR 0048)
    isSpace' = \case
      PSpace {} -> True
      _ -> False
    padded run = case [i | (i, q) <- zip [0 :: Int ..] run, not (transparent q), not (isSpace' q)] of
      [] -> run
      ixs@(firstIx : _) ->
        let lastIx = last ixs
            set i = \case
              PCode l t _ _ -> PCode l t (if i == firstIx then lkPadding l else 0) (if i == lastIx then lkPadding l else 0)
              PMark p l parts _ _ num -> PMark p l parts (if i == firstIx then lkPadding l else 0) (if i == lastIx then lkPadding l else 0) num
              q -> q
         in zipWith set [0 ..] run

{- | A Latin word: broken after its explicit hyphens and dashes (golem-layout
ADR 0008), and inside each element where the patterns allow (docs/adr/0179).
The patterns see the letters of each element only (docs/adr/0222): from
its first letter (a character of the general category L) to the first
character after it that is not a letter; what comes before and after
them goes back on the first and the last piece. An element with a hyphen
or dash left in it but its trailing ones, or a word kept whole by
explicit-hyphen-penalty 10000, gets no pattern hyphens. A word with a low
line is cut after its runs of low lines instead, with no hyphen, and gets
no pattern hyphens (golem-layout ADR 0031). A word of a link
is one box (docs/adr ADR 0182). A character at an end of a box protrudes
by its advance in the font of the box (docs/adr/0222). Given a character
of the Latin word before it in the boxes right before it (docs/adr ADR
0280), a run of hyphens and dashes at its start is cut after as in the
word they make; not in a word with a soft hyphen. The soft hyphens are
those of the joined word given (docs/adr ADR 0285), or else those of the
word: the breaks of soft hyphens inside it and after it, and its elements
that get no pattern hyphens.
-}
wordItems :: ComposeEnv -> Look -> Bool -> Text -> [Int] -> Maybe WordShys -> [Item]
wordItems env lk lead word shys joinedShys =
  let explicitP = ceExplicitHyphenPenalty env
      explicitPen = Penalty 0 explicitP ExplicitHyphen
      patternPen = Penalty (advance env lk '-') 50 (PatternHyphen (protAt snd '-'))
      -- a break at a soft hyphen: as one of the patterns, but the first pass takes it (docs/adr ADR 0272)
      softPen = Penalty (advance env lk '-') 50 (SoftHyphen (protAt snd '-'))
      isHyphen = isHyphenCharacter
      {- an element's pieces: the patterns' cuts of its letters, what is
      before them back on the first piece and what is after them (the
      trailing hyphens among it) on the last (docs/adr/0222) -}
      pieces el = keepTieBars el (patternPieces el)
      patternPieces el =
        let units = clusters el
            (stemUnits, _) = spanEnd (\u -> let b = T.filter (not . isExtending) u in not (T.null b) && T.all isHyphen b) units
            (preUnits, rest) = break isLetterUnit units
            (letterUnits, postUnits) = span isLetterUnit rest
            (pre, letters, post) = (T.concat preUnits, T.concat letterUnits, T.concat postUnits)
         in case cePatterns env (lkLang lk) of
              Just p | not (T.null letters), not (T.any isHyphen (T.concat stemUnits)) -> onFirst (pre <>) (onLast (<> post) (hyphenateUnits p letters))
              _ -> [el]
      -- a letter with its combining characters
      isLetterUnit u = maybe False (isLetter . fst) (T.uncons u)
      spanEnd f xs = let (b, a) = span f (reverse xs) in (reverse a, reverse b)
      onLast f xs = case reverse xs of
        x : rest -> reverse (f x : rest)
        [] -> [f ""]
      onFirst f = \case
        x : rest -> f x : rest
        [] -> [f ""]
      -- a break after a run of low lines: no hyphen (golem-layout ADR 0031)
      lowLinePen = Penalty 0 100 NoHyphen
      lowLined = T.any (== '_') word
      -- the pen inside an element without soft hyphens
      innerPen = if lowLined then lowLinePen else patternPen
      -- the parts of a word with a low line at its written hyphens, each with the index of its first character in the word
      hyphenParts = if explicitP >= infPenalty || not (T.any isHyphen word) then [word] else explicitPartsAfter lead word
      {- the soft hyphens (docs/adr ADR 0272): an element with one is cut at
      those that are breaks, and at nothing else; the elements are those of
      the written hyphens, which a word kept whole by explicit-hyphen-penalty
      10000 is not broken at -}
      cuts = filter (tieBreakAt word) (maybe (softHyphenCuts lk word shys) wsCuts joinedShys)
      shyElements = maybe (IntSet.fromList [fst (elementSpan word p) | p <- shys]) (IntSet.fromList . wsNoPatterns) joinedShys
      withShy = not (IntSet.null shyElements)
      breakAfter = [softPen | maybe False wsBreakAfter joinedShys]
      withShys o part = if IntSet.member o shyElements then (softPen, splitAtCuts cuts o part) else (innerPen, if lowLined then splitAtCuts (lowLineCuts word) o part else pieces part)
      -- an IPA word is not broken nor hyphenated (root ADR 0601)
      ipa = T.any ((== Phonetic) . lookClass lk) word
      elements
        | isJust (lkLink lk) || ipa = [(innerPen, [word])]
        | withShy && explicitP >= infPenalty = [(softPen, splitAtCuts cuts 0 word)]
        | withShy = [withShys o part | (o, part) <- wordElements word]
        | lowLined = [(lowLinePen, splitAtCuts (lowLineCuts word) o part) | (o, part) <- offsetsOf hyphenParts]
        | T.any isHyphen word = if explicitP >= infPenalty then [(innerPen, [word])] else map ((innerPen,) . pieces) (explicitPartsAfter lead word)
        | otherwise = [(innerPen, pieces word)]
      offsetsOf ps = zip (scanl (+) 0 (map T.length ps)) ps
      rotated = ceVertical env
      tag = fromEnum (if rotated then KindRotated else KindText)
      tr = tracking lk
      -- the tracking after each character, given back at the line end (docs/adr/0020)
      box (k, t) =
        let w = zwToSp (lkSize lk) (ceWordAdvance env lk t)
            ps = maybe 0 (min w . protIn t fst . fst) (T.uncons t)
            pe = maybe 0 (min w . protIn t snd . snd) (T.unsnoc t)
            end = k + T.length t
            boxLook = if trial3 && null (lkOutlineRanges lk) then lk else lk {lkOutlineRanges = [(max k lo - k, min end hi - k, sp) | (lo, hi, sp) <- lkOutlineRanges lk, lo < end, k < hi]}
         in Box (w + tr * fromIntegral (T.length t)) (BoxContent t True ps pe tag boxLook 0 (negate tr) [] 0 0 (sliceBoxSource (ceBoxSource env) word k t) Nothing (Leaf (ceSite env) (ceLeaf env)) (ceBoxAt env k) Nothing Nothing Nothing)
      -- the advance of the character at the line end, without tracking, by its ratio (golem-layout ADR 0014)
      protAt pick c = if ceProtrusion env then Sp (unSp (advance env lk c) * pick (protrusionRatio c) `div` 1000) else 0
      -- that of a character at an end of a box, in the font of the box (docs/adr/0222)
      protIn t pick c = if ceProtrusion env then Sp (unSp (zwToSp (lkSize lk) (ceWordCharAdvance env lk t c)) * pick (protrusionRatio c) `div` 1000) else 0
      withPens pen = concat . zipWith (\i x -> (if i > (0 :: Int) then pen else []) <> x) [0 ..]
      -- each box with the index of its first character in the word (docs/adr ADR 0195)
      indexed = snd (mapAccumL (\k (pen, ts) -> let (k', ixs) = mapAccumL (\k0 t -> (k0 + T.length t, (k0, t))) k ts in (k', (pen, ixs))) 0 elements)
   in withPens [explicitPen] [withPens [pen] (map (pure . box) ixs) | (pen, ixs) <- indexed] <> breakAfter

-- | The elements of a word, each with the index of its first character in it: its parts at its written hyphens and dashes.
wordElements :: Text -> [(Int, Text)]
wordElements word = zip (scanl (+) 0 (map T.length ps)) ps
  where
    ps = if T.any isHyphenCharacter word then explicitParts word else [word]

{- | The outline scope is invisible to the word shaper. Join two word
pieces split solely by this scope before finding hyphenation points.
-}
joinOutlineWords :: [(Int, Sourced, Piece)] -> [(Int, Sourced, Piece)]
joinOutlineWords ((leaf, ((a, sa), srcA, originA), PWord l x as _) : (leafB, ((b, sb), srcB, originB), PWord r y bs _) : rest)
  | leaf == leafB,
    a == b,
    spanFile sa == spanFile sb,
    l /= r,
    withoutOutline l == withoutOutline r =
      let n = T.length x
          selection offset sourceLook t =
            case lkOutline sourceLook of
              Just sp -> [(offset, offset + T.length t, sp)]
              Nothing -> [(offset + lo, offset + hi, sp) | (lo, hi, sp) <- lkOutlineRanges sourceLook]
          look = (withoutOutline l) {lkOutlineRanges = selection 0 l x <> selection n r y}
          spanBoth = mkSpan (spanFile sa) (min (spanStart sa) (spanStart sb)) (max (spanEnd sa) (spanEnd sb))
          source i
            | i < n = srcA i
            | otherwise = srcB (i - n)
          origin i
            | i < n = originA i
            | otherwise = originB (i - n)
       in joinOutlineWords ((leaf, ((a, spanBoth), source, origin), PWord look (x <> y) (as <> map (+ n) bs) Nothing) : rest)
  where
    withoutOutline look = look {lkOutline = Nothing, lkOutlineRanges = []}
joinOutlineWords (x : xs) = x : joinOutlineWords xs
joinOutlineWords [] = []

{- | The soft hyphens read in the joined word (docs/adr ADR 0285): each run
of word pieces (not of superscript or subscript) and soft hyphens, with
nothing but anchors and soft hyphens between them, is one word, the soft
hyphens between two pieces at the boundary of them. The rules of docs/adr
ADR 0272 then decide, in that word, the breaks, the elements that get no
pattern hyphens and why a soft hyphen is not a break; a soft hyphen in
unbreakable characters (code, a URL, a link, a range that does not break),
or with such a character before it or after it, is not a break, and is
G07124 (docs/adr ADR 0297).
-}
joinShys :: [(Int, Sourced, Piece)] -> [(Int, Sourced, Piece)]
joinShys source
  | any locator source = restore source (go (concatMap expand source))
  | otherwise = go source
  where
    locator (_, _, PLocator {}) = True
    locator _ = False
    expand (leaf, (src, offs, origin), PLocator _ _ _ _ _ inner) = [(leaf, (src, offs . at', origin . at'), p) | (at', p) <- inner]
    expand x = [x]
    restore [] _ = []
    restore ((leaf, src, PLocator lk label delimiter value after inner) : rest) joined =
      let (inside, remaining) = splitAt (length inner) joined
          updated = [(at', p) | ((at', _), (_, _, p)) <- zip inner inside]
       in (leaf, src, PLocator lk label delimiter value after updated) : restore rest remaining
    restore (_ : rest) (x : remaining) = x : restore rest remaining
    restore _ [] = []
    go xs = case break member xs of
      (before, []) -> before
      (before, rest) -> let (run, after) = span (\x -> member x || anchor x) rest in before <> joinRun run <> go after
    member (_, _, p) = case p of
      PWord lk _ _ _ -> not (isScript lk)
      {- a run of code or of a URL is in the joined word, so that a soft
      hyphen next to it is read there (docs/adr ADR 0297); it gets nothing
      of the soft hyphens -}
      PCode lk _ _ _ -> not (isScript lk)
      -- a soft hyphen of code is in no word (golem-driver ADR 0017)
      PShy lk _ _ -> not (breaksAsCode lk)
      _ -> False
    anchor (_, _, p) = case p of
      PAnchor _ -> True
      PKern {} -> True
      _ -> False

{- | One joined word of 'joinShys': its word pieces with where each starts,
and each soft hyphen with where it is and the look of its text.
-}
joinRun :: [(Int, Sourced, Piece)] -> [(Int, Sourced, Piece)]
joinRun run
  | null words' = run
  | otherwise = zipWith fix [0 :: Int ..] run
  where
    indexed = zip [0 :: Int ..] run
    -- the word pieces: index in the run, start in the joined word, look, word, soft hyphens
    (_, placed) = mapAccumL place (0, Nothing) indexed
    place (at, lastWord) (k, (_, _, p)) = case p of
      PWord lk w shys _ -> ((at + T.length w, Just (at, shys, 0 :: Int)), [Left (k, at, lk, w)])
      PCode lk t _ _ -> ((at + T.length t, Nothing), [Left (k, at, lk, t)])
      PShy lk True _ | Just (wAt, shys, n) <- lastWord, q : _ <- drop n shys -> ((at, Just (wAt, shys, n + 1)), [Right (k, wAt + q, lk)])
      PShy lk _ _ -> ((at, lastWord), [Right (k, at, lk)])
      _ -> ((at, lastWord), [])
    words' = lefts (concat placed)
    sites = rights (concat placed)
    joined = T.concat [w | (_, _, _, w) <- words']
    total = T.length joined
    lookAt i = listToMaybe [lk | (_, at, lk, w) <- words', i >= at, i < at + T.length w]
    -- the role of a soft hyphen at a position of the joined word, of a look: a break, and why it is not one
    roleOf pos own =
      let near = catMaybes [lookAt (pos - 1) | pos > 0] <> catMaybes [lookAt pos | pos < total]
          orphan = if unbreakable own then ShyInUnbreakable else ShyNotBetweenLetters
       in case shyRole own {lkLink = Nothing} joined pos of
            ShyHead -> (False, Nothing)
            ShyStray -> (False, Just orphan)
            {- a soft hyphen in unbreakable characters, or with one on
            either side, is never a break (docs/adr ADR 0272, ADR 0297) -}
            ShyCut
              | any unbreakable (own : near) -> (False, Just ShyInUnbreakable)
              | otherwise -> (True, Nothing)
    roles = IntMap.fromList [(k, roleOf pos own) | (k, pos, own) <- sites]
    cutsJ = IntSet.fromList [pos | (k, pos, _) <- sites, Just (True, _) <- [IntMap.lookup k roles]]
    shyStarts = IntSet.fromList [fst (elementSpan joined pos) | (_, pos, _) <- sites]
    nextWordAt = IntSet.fromList [at | (_, at, _, _) <- drop 1 words']
    wordShys = IntMap.fromList [(k, shysOf at w) | (k, at, _, w) <- words']
    shysOf at w =
      let end = at + T.length w
       in WordShys
            { wsCuts = [c - at | c <- IntSet.toAscList cutsJ, c > at, c < end],
              wsNoPatterns = [o | (o, _) <- wordElements w, IntSet.member (fst (elementSpan joined (at + o))) shyStarts],
              wsBreakAfter = IntSet.member end cutsJ && IntSet.member end nextWordAt
            }
    fix k x@(l, src, p) = case p of
      PWord lk w shys _ -> (l, src, PWord lk w shys (IntMap.lookup k wordShys))
      PShy lk inWord _ -> (l, src, PShy lk inWord (IntMap.lookup k roles >>= snd))
      _ -> x

{- | Where a word is cut after its runs of low lines (golem-layout ADR
0031): after each run that has a character before it and one after it in
the word (a_|b, a__|b; not _a, a_ or __init__), as 'explicitParts' cuts
after hyphens; a combining character after a low line stays with it.
-}
lowLineCuts :: Text -> [Int]
lowLineCuts word = [end | (i, g, end) <- zip3 [0 :: Int ..] groups ends, i > 0, i < lastIx, T.all (== '_') (T.filter (not . isExtending) g)]
  where
    groups = map T.concat (groupBy (\a b -> (T.head a == '_') == (T.head b == '_')) (clusters word))
    ends = drop 1 (scanl (+) 0 (map T.length groups))
    lastIx = length groups - 1

{- | Where a run of code between spaces is cut after its runs of
hyphen-minus signs and full stops (golem-layout ADR 0045): after each run
with a character before it and one after it in the run, both Latin, neither
a slash nor a low line, and not both digits (attest-|build-|provenance,
a--|b; not -n, foo., a/-b, a-_b nor 1.0). A combining character after a
sign stays with it.
-}
stopCuts :: Look -> Text -> [Int]
stopCuts lk word =
  [ end
  | (i, g, end) <- zip3 [0 :: Int ..] groups ends,
    i > 0,
    i < lastIx,
    all (isCodeStop . T.head) g,
    Just x <- [lastBase (groups !! (i - 1))],
    Just y <- [T.head <$> listToMaybe (groups !! (i + 1))],
    stopBreaksBetween lk x y
  ]
  where
    groups = groupBy (\a b -> isCodeStop (T.head a) == isCodeStop (T.head b)) (clusters word)
    ends = drop 1 (scanl (+) 0 (map (sum . map T.length) groups))
    lastIx = length groups - 1
    lastBase g = T.head <$> listToMaybe (reverse g)

-- | The characters of the runs code breaks after (golem-layout ADR 0045): the hyphen-minus sign and the full stop.
isCodeStop :: Char -> Bool
isCodeStop c = c == '-' || c == '.'

{- | Whether code breaks after a run of hyphen-minus signs and full stops
between the characters given, the one before the run and the one after it
(golem-layout ADR 0045): both Latin, neither a slash nor a low line, and
not both digits.
-}
stopBreaksBetween :: Look -> Char -> Char -> Bool
stopBreaksBetween lk x y =
  isLatinClass (lookClass lk x)
    && isLatinClass (lookClass lk y)
    && all (\c -> c /= '/' && c /= '_') [x, y]
    && not (isDigit x && isDigit y)
    && not (isCodeStop y)

-- | A part of a word that starts at an index of the word, cut at those of the indices given inside it.
splitAtCuts :: [Int] -> Int -> Text -> [Text]
splitAtCuts cuts o part = case [c - o | c <- cuts, c > o, c < o + T.length part] of
  [] -> [part]
  inside -> go 0 inside part
  where
    go at (c : cs) t = let (a, b) = T.splitAt (c - at) t in a : go c cs b
    go _ [] t = [t]

-- | Discard the break opportunities that land between two tied bases.
keepTieBars :: Text -> [Text] -> [Text]
keepTieBars text pieces'
  | T.any isTieBar text = splitAtCuts (filter (tieBreakAt text) (scanl (+) 0 (map T.length pieces'))) 0 text
  | otherwise = pieces'

tieBreakAt :: Text -> Int -> Bool
tieBreakAt text =
  if T.any isTieBar text
    then let edges = IntSet.fromList (scanl (+) 0 (map T.length (joinTieBars (graphemeClusters text)))) in (`IntSet.member` edges)
    else const True

{- | A word cut after each run of hyphens and dashes that has a character
before it and one after it (lime-|tree, a--|b; not -5 or pre-).
-}
explicitParts :: Text -> [Text]
explicitParts = explicitPartsAfter False

{- | 'explicitParts' of a word with a character before it or not
(docs/adr ADR 0280): with one, a run of hyphens and dashes at the start
of the word has a character before it, and the word is cut after it.
-}
explicitPartsAfter :: Bool -> Text -> [Text]
explicitPartsAfter lead word = go [] (zip [0 :: Int ..] groups)
  where
    isExplicit c = c `elem` ("-‐–—" :: String)
    -- a combining character after a hyphen stays with the hyphen (golem-driver ADR 0036)
    groups = map T.concat (groupBy (\a b -> isExplicit (T.head a) == isExplicit (T.head b)) (clusters word))
    lastIx = length groups - 1
    cutAfter i g = (i > 0 || lead) && i < lastIx && T.all isExplicit (T.filter (not . isExtending) g)
    go acc [] = [T.concat (reverse acc) | not (null acc)]
    go acc ((i, g) : rest)
      | cutAfter i g = T.concat (reverse (g : acc)) : go [] rest
      | otherwise = go (g : acc) rest

{- | A word hyphenated by the patterns (golem-driver ADR 0036): the
patterns see the word without its combining characters, and each cut
goes after as many base characters, with their combining characters, in
the word itself; no part starts with a combining character.
-}
hyphenateUnits :: Patterns -> Text -> [Text]
hyphenateUnits p word
  | T.any isExtending word = cut (map T.length (hyphenate p (T.filter (not . isExtending) word))) (clusters word)
  | otherwise = hyphenate p word
  where
    bases u = if maybe False (isExtending . fst) (T.uncons u) then 0 else 1 :: Int
    -- the last part takes the rest
    cut ns us = case ns of
      n : rest@(_ : _) -> let (a, b) = takeBases n us in T.concat a : cut rest b
      _ -> [T.concat us | not (null us)]
    takeBases n = \case
      u : us
        | n > 0 || bases u == 0 -> let (a, b) = takeBases (n - bases u) us in (u : a, b)
      us -> ([], us)

-- | What comes before an item in 'normalize'.
data Before e
  = -- | the start of the paragraph, or an item that is neither a box nor an [aki]
    AtStart
  | -- | a note mark at the start of the paragraph (golem-driver ADR 0018)
    AfterStartMark
  | -- | the box of an [aki] (docs/adr ADR 0019, golem-layout ADR 0012)
    AfterAki
  | -- | the phrase of a [distribute], whose start is the box given (root ADR 0491)
    AfterDistribute !BoxContent
  | {- | a box, whether a box comes right before it, and the characters of
    the boxes of a Latin word right before it up to it when it is one
    (docs/adr ADR 0280)
    -}
    AfterBox !e !Bool !(Maybe Text)
  | -- | The preceding text and its following manual boundary (root ADR 0551).
    AfterKern !e !(Maybe Text)

{- | (before irTrial 1) Inserts break opportunities and spacing between neighbouring boxes:
no break where a prohibition applies (golem-layout ADR 0002), and the
spacing of the aki set of the paragraph (docs/adr ADR 0019). The spaces
of the line start and the line end are the edges of the boxes. An [aki]
is an empty box between its neighbours: the set adds no space there, and
it has no edges (golem-layout ADR 0012). The indices given are those of
the glue of the spaces of inline code among the items (golem-layout ADR
0038).
-}
normalizeOld :: ComposeEnv -> IntSet.IntSet -> [Item] -> [Item]
normalizeOld env codeSpaces its0 = go (0 :: Int) AtStart True its0
  where
    set = ceAkiSet env
    go _ _ _ [] = []
    go k before first (x : rest) = case x of
      -- an [aki]: no spacing around it, no edges; the paragraph's first character is still to come
      Box _ c | boxKind c == KindAki -> x : go (k + 1) AfterAki first rest
      Box _ marker | isKernBox marker ->
        case before of
          AfterBox prev _ joined -> x : go (k + 1) (AfterKern prev joined) first rest
          -- A duplicate has already been diagnosed; only the first counts.
          _ -> Box 0 marker : go (k + 1) before first rest
      -- a [fill]: no spacing around it, as an [aki] (root ADR 0491)
      Glue {itemKind = FillGlue} -> x : go (k + 1) AfterAki first rest
      {- the phrase of a [distribute] (root ADR 0491): from outside one
      Japanese character with no spacing of the aki set before or after it,
      a break before and after it where one may be between it and an
      ideograph; the phrase spaced on its own, as no start of a paragraph -}
      Box _ c
        | boxKind c == KindDistributeStart ->
            let (inner, more) = phraseOf (0 :: Int) [] rest
                broken = case outside before of
                  Just p -> [Penalty 0 0 NoHyphen | not (prohibitedAcross False p (ideograph c) Nothing)]
                  Nothing -> []
                k' = k + 1 + length inner
             in broken <> [x] <> go (k + 1) AfterAki False inner <> case more of
                  e : after -> e : go (k' + 1) (AfterDistribute c) False after
                  [] -> []
      {- a note mark joins the box before it (golem-driver ADR 0018): no
      break and no spacing before it, and the spacing of the pair around
      it after it; it has no edges. So does each box of a range of
      superscript or subscript (docs/adr/0269): no break and no spacing
      before it and inside it, and after it those of the pair around it -}
      Box w c
        | boxKind c == KindNoteMark || isScript (bcLook c) ->
            let before' = case before of
                  AtStart -> AfterStartMark
                  -- the boxes of a Latin word are no longer next to each other
                  AfterBox p b _ -> AfterBox p b Nothing
                  other -> other
             in Penalty 0 infPenalty NoHyphen : Box w c {bcEdgeStart = 0, bcEdgeEnd = 0} : go (k + 1) before' first rest
      Box w c ->
        let spacing = case before of
              -- inside code: a break after a slash, no spacing (golem-driver ADR 0017)
              -- inside a URL: a break after the characters of url.sty's breaks (golem-layout ADR 0018)
              AfterBox p _ _ | lkUrl (bcLook p) && lkUrl (bcLook c) -> [Penalty 0 n NoHyphen | Just n <- [urlBreakAfter (bcText p)]]
              {- inside code: also a break of 100 after a run of low lines, but
              the first of the run, a box of low lines alone with no box before
              it (golem-layout ADR 0031) -}
              {- inside code, where a Japanese character is on either side: a
              break where no prohibition applies, of 100 after a low line and
              0 otherwise, the only one there (golem-layout ADR 0034) -}
              AfterBox p _ _
                | codeOnly p && codeOnly c && japaneseAt (lastClass p) (firstClass c) ->
                    [codeBreak p (if "_" `T.isSuffixOf` baseOf p then 100 else 0) | not (prohibitedAcross True p c next)]
              {- inside code: also a break of 100 after a run of hyphen-minus
              signs and full stops between two Latin characters, but where a
              slash, a low line or two digits are beside it (golem-layout ADR
              0045); 'codeItems' cuts the boxes there -}
              AfterBox p afterBox _
                | breaksAsCode (bcLook p) && breaksAsCode (bcLook c) ->
                    [codeBreak p 0 | "/" `T.isSuffixOf` bcText p]
                      <> [codeBreak p 100 | "_" `T.isSuffixOf` baseOf p, afterBox || T.any (/= '_') (baseOf p)]
                      <> [codeBreak p 100 | codeOnly p && codeOnly c, afterStops p c]
              {- two boxes of a Latin word next to each other: the break of an
              explicit hyphen where the word joined breaks there, nothing
              otherwise (docs/adr ADR 0280) -}
              AfterBox p _ (Just joined) | bcExpandable c -> joinedBreak p c next joined
              AfterBox p _ _ -> between (IntSet.member k asciiKept) p c next
              AfterKern p joined ->
                let gaps = case joined of
                      Just _ | bcExpandable c -> []
                      _ -> [g | g@Glue {} <- between False p c next]
                 in Penalty 0 infPenalty NoHyphen : gaps
              AtStart -> leading c
              -- the space of the paragraph start, after the mark: no break there
              AfterStartMark -> case leading c of
                [] -> []
                l -> Penalty 0 infPenalty NoHyphen : l
              AfterAki -> []
              AfterDistribute d -> [Penalty 0 0 NoHyphen | not (prohibitedAcross False (ideograph d) c next)]
            next = wordAfter c rest
            joined' = case before of
              AfterBox _ _ (Just j) | bcExpandable c -> Just (j <> bcText c)
              AfterKern _ (Just j) | bcExpandable c -> Just (j <> bcText c)
              _ -> if bcExpandable c then Just (bcText c) else Nothing
         in spacing <> [Box w (withEdges first c)] <> go (k + 1) (AfterBox c (isBoxBefore before) joined') False rest
      {- a space between words: no break at it where the character after it
      may not start a line or the one before it may not end one; its width
      and the spacing after it as before (golem-layout ADR 0028); a space
      of inline code likewise, which still neither stretches nor shrinks
      (golem-layout ADR 0038) -}
      Glue {}
        | wordSpace x || IntSet.member k codeSpaces,
          AfterBox p _ _ <- before,
          Just (c, more) <- nextBox rest,
          prohibitedAcross False p c (wordAfter c more) || IntSet.member k asciiSpaceKept ->
            Penalty 0 infPenalty NoHyphen : x : go (k + 1) AtStart first rest
      -- a break after a written hyphen or dash: none where a prohibition applies across it (golem-layout ADR 0028)
      Penalty _ _ ExplicitHyphen
        | AfterBox p _ _ <- before,
          Box _ c : more <- rest,
          prohibitedAcross True p c (wordAfter c more) ->
            go (k + 1) AtStart first rest
      _ -> x : go (k + 1) AtStart first rest
    isBoxBefore = \case
      AfterBox {} -> True
      AfterKern {} -> True
      _ -> False
    -- the box before, the phrase of a [distribute] one ideograph (root ADR 0491)
    outside = \case
      AfterBox p _ _ -> Just p
      AfterDistribute d -> Just (ideograph d)
      _ -> Nothing
    ideograph c = c {bcText = "\x6F22", bcTag = fromEnum KindText}
    -- the items of a phrase up to its end, a phrase inside it whole, and the end with what follows it
    phraseOf depth acc = \case
      [] -> (reverse acc, [])
      xs@(y@(Box _ d) : ys)
        | boxKind d == KindDistributeEnd, depth == 0 -> (reverse acc, xs)
        | boxKind d == KindDistributeEnd -> phraseOf (depth - 1) (y : acc) ys
        | boxKind d == KindDistributeStart -> phraseOf (depth + 1) (y : acc) ys
      y : ys -> phraseOf depth (y : acc) ys
    {- between two boxes of a Latin word next to each other, the characters
    of the word up to the first of them given (docs/adr ADR 0280): a
    break of an explicit hyphen where 'explicitParts' cuts the word they
    make, with the rules of one in a word (golem-layout ADR 0008, golem-layout
    ADR 0028); nothing elsewhere, no spacing -}
    joinedBreak p c next joined =
      let explicitP = ceExplicitHyphenPenalty env
          word = joined <> bcText c
          cuts = scanl (+) 0 (map T.length (explicitParts word))
       in [ Penalty 0 explicitP ExplicitHyphen
          | T.length joined `elem` cuts,
            explicitP < infPenalty,
            not (prohibitedAcross True p c next)
          ]
    -- a box of code, not of a URL (golem-layout ADR 0034)
    codeOnly b = lkCode (bcLook b) && not (lkUrl (bcLook b))
    -- a box of code that ends with a run of hyphen-minus signs and full stops after a character, before one code breaks after the run at (golem-layout ADR 0045)
    afterStops p c =
      let stops = T.takeWhileEnd isCodeStop (baseOf p)
          body = T.dropWhileEnd isCodeStop (baseOf p)
       in not (T.null stops) && case (T.unsnoc body, T.uncons (baseOf c)) of
            (Just (_, x), Just (y, _)) -> stopBreaksBetween (bcLook p) x y
            _ -> False
    japaneseAt a b = maybe False (not . isLatinClass) a || maybe False (not . isLatinClass) b
    {- a break inside code other than at a space: in code, as wide as the
    wrap mark of the box before it, which the line ends with when it
    breaks there (golem-layout ADR 0034) -}
    codeBreak p n
      | codeOnly p, let m = lkWrapMark (bcLook p), not (T.null m) = Penalty (wrapMarkWidth (bcLook p) m) n (WrapMark m)
      | otherwise = Penalty 0 n NoHyphen
    {- the width of the wrap mark, 3/5 of the size of the code: the square
    of the shape of the default mark, or the advance of the text of another
    at that size (golem-layout ADR 0042) -}
    wrapMarkWidth lk m
      | m == shapedWrapMark = wrapMarkSize (lkSize lk)
      | otherwise = zwToSp (wrapMarkSize (lkSize lk)) (ceWordAdvance env lk m)
    -- the glue of a space between words: it stretches, but not as the glue that fills the last line; a space of code does not
    wordSpace = \case
      Glue {itemStretch = y} -> y > 0 && y < filStretch
      _ -> False
    -- the box after the spaces, if a box of text comes next
    nextBox = \case
      g : more | wordSpace g -> nextBox more
      Box _ c : more | boxKind c `notElem` [KindAki, KindNoteMark] -> Just (c, more)
      _ -> Nothing
    {- the box of a Latin word right after a box of one, with no item
    between them: the next box of the joined word (docs/adr ADR 0280) -}
    wordAfter c = \case
      Box _ marker : rest | isKernBox marker -> wordAfter c rest
      Box _ d : _ | bcExpandable c && bcExpandable d && not (isScript (bcLook d)) -> Just d
      _ -> Nothing
    {- the prohibitions across a space or a written hyphen: the line start
    and the line end, and two inseparable characters across a written
    hyphen only; not the rule that keeps two Latin words together -}
    prohibitedAcross hyphen p c next =
      let pk = breakClass lastChar lastClass p
          ck = startClass c next
       in startProhibited c ck
            || endProhibited p pk
            || (hyphen && pk == Just Inseparable && ck == Just Inseparable)
    {- the line-start and line-end prohibitions of the classes, with the
    named kinsoku set of the paragraph (root ADR 0675): a grapheme it
    removes is allowed, one it adds is prohibited, matched in the text as
    written; a ruby and a tate-chu-yoko are matched by their classes only -}
    startProhibited c = kinsokuSetAdjusted ksStartAdd ksStartRemove (firstCluster c) . maybe False (lineStartProhibited (ceKinsokuStrict env))
    endProhibited p = kinsokuSetAdjusted ksEndAdd ksEndRemove (lastCluster p) . maybe False lineEndProhibited
    kinsokuSetAdjusted add remove cluster byClass = case cluster of
      Just g
        | g `elem` add (ceKinsokuSet env) -> True
        | g `elem` remove (ceKinsokuSet env) -> False
      _ -> byClass
    edgeText c = if boxKind c `elem` [KindTcy, KindFit] || isRuby c then [] else graphemeClusters (bcText c)
    firstCluster = listToMaybe . edgeText
    lastCluster = listToMaybe . reverse . edgeText
    sizeOf = lkSize . bcLook
    -- the glue of an aki, of its kind, in the size its amounts are of (docs/adr/0278)
    glueOf kind base (A.Aki n o m) =
      let sp = zwToSp base
       in [Glue (sp o) (sp m - sp o) (sp o - sp n) kind base]
    -- the space before the first box of a paragraph, in the box's size
    leading c = case akiFirst c of
      Just b | a <- akiBetween set AkiParagraphStart (AkiChar b), a /= noAki -> glueOf ParagraphStartGlue (sizeOf c) a
      _ -> []
    -- the line start (but not the paragraph start) and the line end are fixed, in the box's size
    withEdges first c = case (akiFirst c, akiLast c) of
      (Just f, Just l) ->
        let edge a = zwToSp (sizeOf c) (A.akiOptimum a)
         in c
              { bcEdgeStart = bcEdgeStart c + (if first then 0 else edge (akiBetween set AkiLineStart (AkiChar f))),
                bcEdgeEnd = bcEdgeEnd c + edge (akiBetween set (AkiChar l) AkiLineEnd)
              }
      _ -> c
    -- Use a non-numeric ideograph only for the outside of a tcy box
    -- (root ADR 0479). Its stored/drawn text stays intact. This keeps
    -- outer kinsoku and number-unit rules without leaking inner characters.
    -- Other edges come from base characters without combining characters.
    baseOf = baseText . bcText
    firstChar c
      | boxKind c `elem` [KindTcy, KindFit] = Just '漢'
      | Just ch <- unitClassChar c = Just ch
      | isEmojiBox c = Just '漢'
      | boxKind c == KindMath = Just 'A'
      | otherwise = case T.uncons (baseOf c) of
          Just (ch, _) | not (isRuby c) -> Just ch
          _ -> Nothing
    lastChar c
      | boxKind c `elem` [KindTcy, KindFit] = Just '漢'
      | Just ch <- unitClassChar c = Just ch
      | isEmojiBox c = Just '漢'
      | boxKind c == KindMath = Just 'A'
      | otherwise = case T.unsnoc (baseOf c) of
          Just (_, ch) | not (isRuby c) -> Just ch
          _ -> Nothing
    {- a unit is one ideograph or one Latin letter from outside (root ADR
    0602): its own characters give no class, no kinsoku and no aki -}
    unitClassChar c = case boxKind c of
      k | k `elem` [KindUnitIdeograph, KindUnitUprightIdeograph] -> Just '漢'
      k | k `elem` [KindUnitWestern, KindUnitUprightWestern] -> Just 'A'
      _ -> Nothing
    isUnit c = isJust (unitClassChar c)
    {- an emoji box, an emoji cluster that matches a rule of unicode-fonts
    (root ADR 0549), is an ideograph from outside whatever its characters
    (root ADR 0622): a keycap or ©️ takes the aki and the kinsoku of an
    ideograph at its place -}
    isEmojiBox c =
      boxKind c `elem` [KindText, KindUpright]
        && isEmojiCluster (bcText c)
        && usesUnicodeFont (Just env) (bcLook c) (bcText c)
    firstClass c = lookClass (bcLook c) <$> firstChar c
    lastClass c = lookClass (bcLook c) <$> lastChar c
    {- a character of both scripts in a Latin span (docs/adr ADR 0187): no
    aki beside it, and the line breaks beside it as beside the Japanese
    character, by the kinsoku of its Japanese class (docs/adr/0211) -}
    latinDual c = \case
      Just ch -> isDualCharacter ch && maybe False (not . spanIsJapanese) (lkLang (bcLook c))
      Nothing -> False
    breakClass edge cls c = if latinDual c (edge c) then dualJapaneseClass <$> edge c else cls c
    {- the class of the first character of a box for kinsoku: an apostrophe
    at the start of a Latin word, U+2019 with a letter or a digit after it
    in the joined word (its combining characters left out), is Latin, in
    no span and in a Latin one alike (golem-layout ADR 0030, docs/adr ADR
    0283); after a box of the apostrophe alone, the next character is the
    first of the box of the word after it given -}
    startClass c next
      | bcExpandable c,
        Just ('\x2019', more) <- T.uncons (baseOf c),
        Just (n, _) <- T.uncons more <|> (next >>= T.uncons . baseOf),
        isLetter n || generalCategory n == DecimalNumber =
          Just Western
      | otherwise = breakClass firstChar firstClass c
    isRuby c = boxKind c `elem` [KindRuby, KindGroupRuby]
    -- a Latin word is Latin text at both ends, quotation marks and dashes included
    akiFirst c = if bcExpandable c then Just Western else firstClass c
    akiLast c = if bcExpandable c then Just Western else lastClass c
    isPunct k = k `elem` [Opening, Closing, FullStop, Comma, MiddleDot]
    {- the kind of the aki between two classes (docs/adr/0278): the first of
    middle dots, brackets, commas, full stops, Japanese and Latin, and
    other Japanese characters that it is -}
    akiKind a b
      | a == MiddleDot || b == MiddleDot = MiddleDotGlue
      | a == Closing || b == Opening = BracketsGlue
      | a == Comma = CommaGlue
      | a == FullStop = FullStopGlue
      | isLatinClass a /= isLatinClass b = JapaneseWesternGlue
      | otherwise = BetweenCharactersGlue
    {- the items before which no break is, by the bracket kinsoku of an
    ASCII bracket beside Japanese text (root ADR 0650): a box right after a
    box that ends with an ASCII opening bracket whose character before it,
    in its box or at the end of the box right before it, is Japanese, and a
    box that starts with an ASCII closing bracket whose character after it
    is Japanese, right before a box. Not a bracket of code or of a URL;
    a bracket inside a Latin word has a Latin character beside it -}
    asciiKept =
      IntSet.fromList
        [ k
        | (k, before2, Just (Box _ p), Box _ c, after) <- zip5 [0 ..] (Nothing : Nothing : map Just its0) (Nothing : map Just its0) its0 (map Just (drop 1 its0) <> [Nothing]),
          asciiOpening before2 p || asciiClosing c after
        ]
    {- the glue of the spaces across which no break is, by the same
    kinsoku (root ADR 0650, golem-layout ADR 0028): a space right after a
    box that ends with such an opening bracket, and a space before such a
    closing bracket with only spaces between -}
    asciiSpaceKept =
      IntSet.fromList
        [ k
        | (k, before2, before1, Glue {}, rest) <- zip5 [0 ..] (Nothing : Nothing : map Just its0) (Nothing : map Just its0) its0 (drop 1 (tails its0)),
          maybe False (\case Box _ p -> asciiOpening before2 p; _ -> False) before1 || closingAfterSpaces rest
        ]
    closingAfterSpaces = \case
      Glue {} : more -> closingAfterSpaces more
      Box _ c : more -> asciiClosing c (listToMaybe more)
      _ -> False
    asciiOpening before2 p = case T.unsnoc (baseOf p) of
      Just (body, ch)
        | ch `elem` ("([{" :: String),
          lastChar p == Just ch,
          not (breaksAsCode (bcLook p)) ->
            japanese (classBefore before2 p body)
      _ -> False
    classBefore before2 p body = case (T.unsnoc body, before2) of
      (Just (_, b), _) -> Just (lookClass (bcLook p) b)
      (Nothing, Just (Box _ q)) -> lastClass q
      _ -> Nothing
    asciiClosing c after = case T.uncons (baseOf c) of
      Just (ch, rest)
        | ch `elem` (")]}" :: String),
          firstChar c == Just ch,
          not (breaksAsCode (bcLook c)) ->
            japanese (classAfter c rest after)
      _ -> False
    classAfter c rest after = case (T.uncons rest, after) of
      (Just (b, _), _) -> Just (lookClass (bcLook c) b)
      (Nothing, Just (Box _ d)) -> firstClass d
      _ -> Nothing
    japanese = maybe False (not . isLatinClass)
    between asciiBracket p c next =
      let pc = lastClass p
          cc = firstClass c
          pk = breakClass lastChar lastClass p
          ck = startClass c next
          inseparable = pk == Just Inseparable && ck == Just Inseparable
          noBreak =
            startProhibited c ck
              || endProhibited p pk
              || inseparable
              || asciiBracket
              || (maybe False isLatinClass pc && maybe False isLatinClass cc && bcExpandable p && bcExpandable c)
              -- a Latin unit next to Latin text is one word with it (root ADR 0602)
              || (maybe False isLatinClass pc && maybe False isLatinClass cc && (isUnit p || isUnit c))
          noAkiHere = latinDual p (lastChar p) || latinDual c (firstChar c)
          {- the pairs of JLReq 3.1.10 (golem-layout ADR 0049): two Arabic
          digits in horizontal writing, a prefixed abbreviation and a
          numeral, a numeral and a postfixed abbreviation; not between two
          boxes of code or of a URL, nor at the edge of a ruby. The break
          is taken out as an infinite penalty -}
          pairKept =
            not (breaksAsCode (bcLook p) && breaksAsCode (bcLook c)) && case (lastChar p, firstChar c) of
              (Just a, Just b) ->
                (not (ceVertical env) && isArabicDigit a && isArabicDigit b)
                  || (isPrefixedAbbreviation a && isNumeral b)
                  || (isNumeral a && isPostfixedAbbreviation b)
                  || refNumberKept
              _ -> False
          {- the number of a [ref-number] and an ideograph right before it
          (root ADR 0653): the first box of the number after a box that is
          not of it, whose last character is of the class ideograph (JLReq
          cl-19) -}
          refNumberKept = lkRefNumber (bcLook c) && not (lkRefNumber (bcLook p)) && lastClass p == Just Ideograph
          {- a number and its unit (docs/adr/0275): an Arabic digit and a
          kana or a kanji after it, not between two boxes of code or of a
          URL, nor at the edge of a ruby, in vertical writing too; a box of
          code next to one of prose is not excluded, the same boundary as
          pairKept (docs/adr/0282) -}
          numberUnit =
            not (breaksAsCode (bcLook p) && breaksAsCode (bcLook c)) && case (lastChar p, firstChar c) of
              (Just a, Just b) -> isArabicDigit a && lookClass (bcLook c) b `elem` [Kana, Ideograph]
              _ -> False
          {- the penalty of the break: none where a prohibition or a pair of
          golem-layout ADR 0049 keeps it, number-unit-penalty before a unit,
          put before the glue, which is then no break -}
          kept
            | noBreak || pairKept = Just infPenalty
            | numberUnit = Just (min infPenalty (ceNumberUnitPenalty env))
            | otherwise = Nothing
          candidate = fromMaybe 0 kept
          pen = [Penalty 0 n NoHyphen | Just n <- [kept]]
          -- a ruby is an ideograph next to punctuation, so that the punctuation keeps its space
          classes = case (akiLast p, akiFirst c) of
            (Nothing, Just b) | isPunct b -> Just (Ideograph, b)
            (Just a, Nothing) | isPunct a -> Just (a, Ideograph)
            (Just a, Just b) -> Just (a, b)
            _ -> Nothing
          -- zw: the punctuation's size, the larger of two, or the paragraph's
          base a b
            | isPunct a && isPunct b = max (sizeOf p) (sizeOf c)
            | isPunct a = sizeOf p
            | isPunct b = sizeOf c
            | otherwise = ceFontSize env
       in case classes of
            Just (a, b)
              | not noAkiHere,
                aki <- akiBetween set (AkiChar a) (AkiChar b),
                aki /= noAki ->
                  {- the adjustment of a line widens neither two
                  inseparable characters nor a pair of golem-layout ADR
                  0049, in every set (root ADR 0362): the width and the
                  shrink of the set are kept, the stretch is 0 -}
                  let adjusted
                        | inseparable || pairKept = aki {A.akiMaximum = A.akiOptimum aki}
                        | otherwise = aki
                   in pen <> glueOf (akiKind a b) (base a b) adjusted
            Just _ -> [Penalty 0 candidate NoHyphen | not noBreak]
            Nothing -> if noBreak then [] else [Penalty 0 candidate NoHyphen | not (bcExpandable p && bcExpandable c)]

{- | What a box is at its two ends for the spacing and the line breaks: the
base text, the characters, their classes and the classes the breaks take.
Taken once for a box, which is asked for them by the pair before it and
the pair after it.
-}
data Edge = Edge
  { eBox :: !BoxContent,
    eKind :: !BoxKind,
    eBase :: !Text,
    eFirst :: !(Maybe Char),
    eLast :: !(Maybe Char),
    eFirstClass :: !(Maybe CharClass),
    eLastClass :: !(Maybe CharClass),
    -- | a character of both scripts in a Latin span (docs/adr ADR 0187): no aki beside it
    eFirstDual :: !Bool,
    eLastDual :: !Bool,
    -- | the class for the line breaks: that of the Japanese character for one of both scripts in a Latin span (docs/adr/0211)
    eFirstBreak :: !(Maybe CharClass),
    eLastBreak :: !(Maybe CharClass)
  }

edgeLook :: Edge -> Look
edgeLook = bcLook . eBox

{- | The ends of a box. A tate-chu-yoko is a non-numeric ideograph from
outside (root ADR 0479), a unit one ideograph or one Latin letter (root ADR
0602), an emoji box an ideograph (root ADR 0622), a box of math a Latin
letter; a ruby has no characters there. Other ends come from the base
characters, without combining characters.
-}
boxEdge :: ComposeEnv -> BoxContent -> Edge
boxEdge env c = Edge c kind base f l fc lc fd ld (broken fd f fc) (broken ld l lc)
  where
    kind = boxKind c
    lk = bcLook c
    base = baseText (bcText c)
    (f, l) = case kind of
      KindTcy -> both '漢'
      KindFit -> both '漢'
      KindUnitIdeograph -> both '漢'
      KindUnitUprightIdeograph -> both '漢'
      KindUnitWestern -> both 'A'
      KindUnitUprightWestern -> both 'A'
      KindMath -> both 'A'
      KindRuby -> (Nothing, Nothing)
      KindGroupRuby -> (Nothing, Nothing)
      _
        | kind == KindText || kind == KindUpright, usesUnicodeFont (Just env) lk (bcText c), isEmojiCluster (bcText c) -> both '漢'
        | otherwise -> (fst <$> T.uncons base, snd <$> T.unsnoc base)
    both ch = (Just ch, Just ch)
    fc = lookClass lk <$> f
    lc = if f == l then fc else lookClass lk <$> l
    dual = \case
      Just ch -> isDualCharacter ch && maybe False (not . spanIsJapanese) (lkLang lk)
      Nothing -> False
    fd = dual f
    ld = dual l
    broken d ch cls = if d then dualJapaneseClass <$> ch else cls

{- | Inserts break opportunities and spacing between neighbouring boxes:
no break where a prohibition applies (golem-layout ADR 0002), and the
spacing of the aki set of the paragraph (docs/adr ADR 0019). The spaces
of the line start and the line end are the edges of the boxes. An [aki]
is an empty box between its neighbours: the set adds no space there, and
it has no edges (golem-layout ADR 0012). The indices given are those of
the glue of the spaces of inline code among the items (golem-layout ADR
0038).
-}
normalize :: ComposeEnv -> IntSet.IntSet -> [Item] -> [Item]
normalize env codeSpaces = go (0 :: Int) Nothing Nothing AtStart True
  where
    set = ceAkiSet env
    -- the two items before, as they were before the spacing, for the brackets of ASCII (root ADR 0650)
    go _ _ _ _ _ [] = []
    go !k p2 p1 before first (x : rest) = case x of
      -- an [aki]: no spacing around it, no edges; the paragraph's first character is still to come
      Box _ c | boxKind c == KindAki -> x : go (k + 1) p1 (Just x) AfterAki first rest
      Box _ marker | isKernBox marker ->
        case before of
          AfterBox prev _ joined -> x : go (k + 1) p1 (Just x) (AfterKern prev joined) first rest
          -- A duplicate has already been diagnosed; only the first counts.
          _ -> Box 0 marker : go (k + 1) p1 (Just x) before first rest
      -- a [fill]: no spacing around it, as an [aki] (root ADR 0491)
      Glue {itemKind = FillGlue} -> x : go (k + 1) p1 (Just x) AfterAki first rest
      {- the phrase of a [distribute] (root ADR 0491): from outside one
      Japanese character with no spacing of the aki set before or after it,
      a break before and after it where one may be between it and an
      ideograph; the phrase spaced on its own, as no start of a paragraph -}
      Box _ c
        | boxKind c == KindDistributeStart ->
            let (inner, more) = phraseOf (0 :: Int) [] rest
                broken = case outside before of
                  Just p -> [Penalty 0 0 NoHyphen | not (prohibitedAcross False p (boxEdge env (ideograph c)) Nothing)]
                  Nothing -> []
                k' = k + 1 + length inner
             in broken <> [x] <> go (k + 1) p1 (Just x) AfterAki False inner <> case more of
                  e : after -> e : go (k' + 1) (listToMaybe (reverse (x : inner))) (Just e) (AfterDistribute c) False after
                  [] -> []
      {- a note mark joins the box before it (golem-driver ADR 0018): no
      break and no spacing before it, and the spacing of the pair around
      it after it; it has no edges. So does each box of a range of
      superscript or subscript (docs/adr/0269): no break and no spacing
      before it and inside it, and after it those of the pair around it -}
      Box w c
        | boxKind c == KindNoteMark || isScript (bcLook c) ->
            let before' = case before of
                  AtStart -> AfterStartMark
                  -- the boxes of a Latin word are no longer next to each other
                  AfterBox p b _ -> AfterBox p b Nothing
                  other -> other
             in Penalty 0 infPenalty NoHyphen : Box w c {bcEdgeStart = 0, bcEdgeEnd = 0} : go (k + 1) p1 (Just x) before' first rest
      Box w c0 ->
        let c = boxEdge env c0
            spacing = case before of
              -- inside code: a break after a slash, no spacing (golem-driver ADR 0017)
              -- inside a URL: a break after the characters of url.sty's breaks (golem-layout ADR 0018)
              AfterBox p _ _ | lkUrl (edgeLook p) && lkUrl (edgeLook c) -> [Penalty 0 n NoHyphen | Just n <- [urlBreakAfter (bcText (eBox p))]]
              {- inside code: also a break of 100 after a run of low lines, but
              the first of the run, a box of low lines alone with no box before
              it (golem-layout ADR 0031) -}
              {- inside code, where a Japanese character is on either side: a
              break where no prohibition applies, of 100 after a low line and
              0 otherwise, the only one there (golem-layout ADR 0034) -}
              AfterBox p _ _
                | codeOnly (eBox p) && codeOnly (eBox c) && japaneseAt (eLastClass p) (eFirstClass c) ->
                    [codeBreak p (if "_" `T.isSuffixOf` eBase p then 100 else 0) | not (prohibitedAcross True p c next)]
              {- inside code: also a break of 100 after a run of hyphen-minus
              signs and full stops between two Latin characters, but where a
              slash, a low line or two digits are beside it (golem-layout ADR
              0045); 'codeItems' cuts the boxes there -}
              AfterBox p afterBox _
                | breaksAsCode (edgeLook p) && breaksAsCode (edgeLook c) ->
                    [codeBreak p 0 | "/" `T.isSuffixOf` bcText (eBox p)]
                      <> [codeBreak p 100 | "_" `T.isSuffixOf` eBase p, afterBox || T.any (/= '_') (eBase p)]
                      <> [codeBreak p 100 | codeOnly (eBox p) && codeOnly (eBox c), afterStops p c]
              {- two boxes of a Latin word next to each other: the break of an
              explicit hyphen where the word joined breaks there, nothing
              otherwise (docs/adr ADR 0280) -}
              AfterBox p _ (Just joined) | bcExpandable c0 -> joinedBreak p c next joined
              AfterBox p _ _ -> between asciiKept p c next
              AfterKern p joined ->
                let gaps = case joined of
                      Just _ | bcExpandable c0 -> []
                      _ -> [g | g@Glue {} <- between False p c next]
                 in Penalty 0 infPenalty NoHyphen : gaps
              AtStart -> leading c
              -- the space of the paragraph start, after the mark: no break there
              AfterStartMark -> case leading c of
                [] -> []
                l -> Penalty 0 infPenalty NoHyphen : l
              AfterAki -> []
              AfterDistribute d -> [Penalty 0 0 NoHyphen | not (prohibitedAcross False (boxEdge env (ideograph d)) c next)]
            next = wordAfter c0 rest
            joined'
              | not (bcExpandable c0) = Nothing
              | otherwise = case before of
                  AfterBox _ _ (Just j) -> Just (j <> bcText c0)
                  AfterKern _ (Just j) -> Just (j <> bcText c0)
                  _ -> Just (bcText c0)
            {- no break before this box, by the bracket kinsoku of an ASCII
            bracket beside Japanese text (root ADR 0650): a box right after a
            box that ends with an ASCII opening bracket whose character before
            it, in its box or at the end of the box right before it, is
            Japanese, and a box that starts with an ASCII closing bracket whose
            character after it is Japanese, right before a box. Not a bracket of
            code or of a URL; a bracket inside a Latin word has a Latin
            character beside it -}
            asciiKept = case p1 of
              Just (Box _ p) -> asciiOpening p2 p || asciiClosing c0 (listToMaybe rest)
              _ -> False
         in spacing <> (withEdges first w x c : go (k + 1) p1 (Just x) (AfterBox c (isBoxBefore before) joined') False rest)
      {- a space between words: no break at it where the character after it
      may not start a line or the one before it may not end one; its width
      and the spacing after it as before (golem-layout ADR 0028); a space
      of inline code likewise, which still neither stretches nor shrinks
      (golem-layout ADR 0038) -}
      Glue {}
        | wordSpace x || IntSet.member k codeSpaces,
          AfterBox p _ _ <- before,
          Just (c, more) <- nextBox rest,
          prohibitedAcross False p (boxEdge env c) (wordAfter c more) || asciiSpaceKept ->
            Penalty 0 infPenalty NoHyphen : x : go (k + 1) p1 (Just x) AtStart first rest
      -- a break after a written hyphen or dash: none where a prohibition applies across it (golem-layout ADR 0028)
      Penalty _ _ ExplicitHyphen
        | AfterBox p _ _ <- before,
          Box _ c : more <- rest,
          prohibitedAcross True p (boxEdge env c) (wordAfter c more) ->
            go (k + 1) p1 (Just x) AtStart first rest
      _ -> x : go (k + 1) p1 (Just x) AtStart first rest
      where
        {- no break at a space, by the same kinsoku (root ADR 0650,
        golem-layout ADR 0028): right after a box that ends with such an
        opening bracket, or before such a closing bracket with only spaces
        between -}
        asciiSpaceKept = (case p1 of Just (Box _ p) -> asciiOpening p2 p; _ -> False) || closingAfterSpaces rest
    isBoxBefore = \case
      AfterBox {} -> True
      AfterKern {} -> True
      _ -> False
    -- the box before, the phrase of a [distribute] one ideograph (root ADR 0491)
    outside = \case
      AfterBox p _ _ -> Just p
      AfterDistribute d -> Just (boxEdge env (ideograph d))
      _ -> Nothing
    ideograph c = c {bcText = "\x6F22", bcTag = fromEnum KindText}
    -- the items of a phrase up to its end, a phrase inside it whole, and the end with what follows it
    phraseOf depth acc = \case
      [] -> (reverse acc, [])
      xs@(y@(Box _ d) : ys)
        | boxKind d == KindDistributeEnd, depth == 0 -> (reverse acc, xs)
        | boxKind d == KindDistributeEnd -> phraseOf (depth - 1) (y : acc) ys
        | boxKind d == KindDistributeStart -> phraseOf (depth + 1) (y : acc) ys
      y : ys -> phraseOf depth (y : acc) ys
    {- between two boxes of a Latin word next to each other, the characters
    of the word up to the first of them given (docs/adr ADR 0280): a
    break of an explicit hyphen where 'explicitParts' cuts the word they
    make, with the rules of one in a word (golem-layout ADR 0008, golem-layout
    ADR 0028); nothing elsewhere, no spacing -}
    joinedBreak p c next joined =
      let explicitP = ceExplicitHyphenPenalty env
          word = joined <> bcText (eBox c)
          cuts = scanl (+) 0 (map T.length (explicitParts word))
       in [ Penalty 0 explicitP ExplicitHyphen
          | T.length joined `elem` cuts,
            explicitP < infPenalty,
            not (prohibitedAcross True p c next)
          ]
    -- a box of code, not of a URL (golem-layout ADR 0034)
    codeOnly b = lkCode (bcLook b) && not (lkUrl (bcLook b))
    -- a box of code that ends with a run of hyphen-minus signs and full stops after a character, before one code breaks after the run at (golem-layout ADR 0045)
    afterStops p c =
      let stops = T.takeWhileEnd isCodeStop (eBase p)
          body = T.dropWhileEnd isCodeStop (eBase p)
       in not (T.null stops) && case (T.unsnoc body, T.uncons (eBase c)) of
            (Just (_, x), Just (y, _)) -> stopBreaksBetween (edgeLook p) x y
            _ -> False
    japaneseAt a b = maybe False (not . isLatinClass) a || maybe False (not . isLatinClass) b
    {- a break inside code other than at a space: in code, as wide as the
    wrap mark of the box before it, which the line ends with when it
    breaks there (golem-layout ADR 0034) -}
    codeBreak p n
      | codeOnly (eBox p), let m = lkWrapMark (edgeLook p), not (T.null m) = Penalty (wrapMarkWidth (edgeLook p) m) n (WrapMark m)
      | otherwise = Penalty 0 n NoHyphen
    {- the width of the wrap mark, 3/5 of the size of the code: the square
    of the shape of the default mark, or the advance of the text of another
    at that size (golem-layout ADR 0042) -}
    wrapMarkWidth lk m
      | m == shapedWrapMark = wrapMarkSize (lkSize lk)
      | otherwise = zwToSp (wrapMarkSize (lkSize lk)) (ceWordAdvance env lk m)
    -- the glue of a space between words: it stretches, but not as the glue that fills the last line; a space of code does not
    wordSpace = \case
      Glue {itemStretch = y} -> y > 0 && y < filStretch
      _ -> False
    -- the box after the spaces, if a box of text comes next
    nextBox = \case
      g : more | wordSpace g -> nextBox more
      Box _ c : more | boxKind c `notElem` [KindAki, KindNoteMark] -> Just (c, more)
      _ -> Nothing
    {- the box of a Latin word right after a box of one, with no item
    between them: the next box of the joined word (docs/adr ADR 0280) -}
    wordAfter c = \case
      Box _ marker : rest | isKernBox marker -> wordAfter c rest
      Box _ d : _ | bcExpandable c && bcExpandable d && not (isScript (bcLook d)) -> Just d
      _ -> Nothing
    {- the prohibitions across a space or a written hyphen: the line start
    and the line end, and two inseparable characters across a written
    hyphen only; not the rule that keeps two Latin words together -}
    prohibitedAcross hyphen p c next =
      let pk = eLastBreak p
          ck = startClass c next
       in startProhibited c ck
            || endProhibited p pk
            || (hyphen && pk == Just Inseparable && ck == Just Inseparable)
    {- the line-start and line-end prohibitions of the classes, with the
    named kinsoku set of the paragraph (root ADR 0675): a grapheme it
    removes is allowed, one it adds is prohibited, matched in the text as
    written; a ruby and a tate-chu-yoko are matched by their classes only -}
    startProhibited c
      | null (ksStartAdd kinsoku), null (ksStartRemove kinsoku) = byStart
      | otherwise = kinsokuSetAdjusted ksStartAdd ksStartRemove (listToMaybe (edgeText c)) . byStart
    endProhibited p
      | null (ksEndAdd kinsoku), null (ksEndRemove kinsoku) = byEnd
      | otherwise = kinsokuSetAdjusted ksEndAdd ksEndRemove (listToMaybe (reverse (edgeText p))) . byEnd
    kinsoku = ceKinsokuSet env
    byStart = maybe False (lineStartProhibited (ceKinsokuStrict env))
    byEnd = maybe False lineEndProhibited
    kinsokuSetAdjusted add remove cluster byClass = case cluster of
      Just g
        | g `elem` add kinsoku -> True
        | g `elem` remove kinsoku -> False
      _ -> byClass
    edgeText e = if eKind e `elem` [KindTcy, KindFit] || isRuby e then [] else graphemeClusters (bcText (eBox e))
    sizeOf = lkSize . edgeLook
    -- the glue of an aki, of its kind, in the size its amounts are of (docs/adr/0278)
    glueOf kind base (A.Aki n o m) =
      let sp = zwToSp base
       in [Glue (sp o) (sp m - sp o) (sp o - sp n) kind base]
    -- the space before the first box of a paragraph, in the box's size
    leading c = case akiFirst c of
      Just b | a <- akiBetween set AkiParagraphStart (AkiChar b), a /= noAki -> glueOf ParagraphStartGlue (sizeOf c) a
      _ -> []
    -- the line start (but not the paragraph start) and the line end are fixed, in the box's size
    withEdges first w x c = case (akiFirst c, akiLast c) of
      (Just f, Just l)
        | es <- if first then 0 else startEdges `V.unsafeIndex` fromEnum f,
          ee <- endEdges `V.unsafeIndex` fromEnum l,
          es /= 0 || ee /= 0 ->
            let edge = zwToSp (sizeOf c)
                b = eBox c
             in Box w b {bcEdgeStart = bcEdgeStart b + edge es, bcEdgeEnd = bcEdgeEnd b + edge ee}
      _ -> x
    startEdges = V.fromList [A.akiOptimum (akiBetween set AkiLineStart (AkiChar f)) | f <- classesOfAki]
    endEdges = V.fromList [A.akiOptimum (akiBetween set (AkiChar l) AkiLineEnd) | l <- classesOfAki]
    {- the aki of each pair of classes and its glue in the size of the
    paragraph, made when a pair first comes up -}
    pairs = V.fromList [V.fromList [let aki = akiBetween set (AkiChar a) (AkiChar b) in (aki, glueOf (akiKind a b) (ceFontSize env) aki) | b <- classesOfAki] | a <- classesOfAki]
    classesOfAki = [minBound .. maxBound :: CharClass]
    startClass c next
      | bcExpandable (eBox c),
        Just ('\x2019', more) <- T.uncons (eBase c),
        Just (n, _) <- T.uncons more <|> (next >>= T.uncons . baseText . bcText),
        isLetter n || generalCategory n == DecimalNumber =
          Just Western
      | otherwise = eFirstBreak c
    isRuby e = eKind e `elem` [KindRuby, KindGroupRuby]
    isUnit e = eKind e `elem` [KindUnitIdeograph, KindUnitWestern, KindUnitUprightIdeograph, KindUnitUprightWestern]
    -- a Latin word is Latin text at both ends, quotation marks and dashes included
    akiFirst c = if bcExpandable (eBox c) then Just Western else eFirstClass c
    akiLast c = if bcExpandable (eBox c) then Just Western else eLastClass c
    isPunct k = k `elem` [Opening, Closing, FullStop, Comma, MiddleDot]
    {- the kind of the aki between two classes (docs/adr/0278): the first of
    middle dots, brackets, commas, full stops, Japanese and Latin, and
    other Japanese characters that it is -}
    akiKind a b
      | a == MiddleDot || b == MiddleDot = MiddleDotGlue
      | a == Closing || b == Opening = BracketsGlue
      | a == Comma = CommaGlue
      | a == FullStop = FullStopGlue
      | isLatinClass a /= isLatinClass b = JapaneseWesternGlue
      | otherwise = BetweenCharactersGlue
    closingAfterSpaces = \case
      Glue {} : more -> closingAfterSpaces more
      Box _ c : more -> asciiClosing c (listToMaybe more)
      _ -> False
    asciiOpening before2 p = case T.unsnoc (baseText (bcText p)) of
      Just (body, ch)
        | ch `elem` ("([{" :: String),
          eLast (boxEdge env p) == Just ch,
          not (breaksAsCode (bcLook p)) ->
            japanese (classBefore before2 p body)
      _ -> False
    classBefore before2 p body = case (T.unsnoc body, before2) of
      (Just (_, b), _) -> Just (lookClass (bcLook p) b)
      (Nothing, Just (Box _ q)) -> eLastClass (boxEdge env q)
      _ -> Nothing
    asciiClosing c after = case T.uncons (bcText c) of
      Just (ch, _)
        | ch `elem` (")]}" :: String),
          Just (_, rest) <- T.uncons (baseText (bcText c)),
          eFirst (boxEdge env c) == Just ch,
          not (breaksAsCode (bcLook c)) ->
            japanese (classAfter c rest after)
      _ -> False
    classAfter c rest after = case (T.uncons rest, after) of
      (Just (b, _), _) -> Just (lookClass (bcLook c) b)
      (Nothing, Just (Box _ d)) -> eFirstClass (boxEdge env d)
      _ -> Nothing
    japanese = maybe False (not . isLatinClass)
    between asciiBracket p c next =
      let pc = eLastClass p
          cc = eFirstClass c
          pk = eLastBreak p
          ck = startClass c next
          inseparable = pk == Just Inseparable && ck == Just Inseparable
          noBreak =
            startProhibited c ck
              || endProhibited p pk
              || inseparable
              || asciiBracket
              || (maybe False isLatinClass pc && maybe False isLatinClass cc && bcExpandable (eBox p) && bcExpandable (eBox c))
              -- a Latin unit next to Latin text is one word with it (root ADR 0602)
              || (maybe False isLatinClass pc && maybe False isLatinClass cc && (isUnit p || isUnit c))
          noAkiHere = eLastDual p || eFirstDual c
          {- the pairs of JLReq 3.1.10 (golem-layout ADR 0049): two Arabic
          digits in horizontal writing, a prefixed abbreviation and a
          numeral, a numeral and a postfixed abbreviation; not between two
          boxes of code or of a URL, nor at the edge of a ruby. The break
          is taken out as an infinite penalty -}
          pairKept =
            not (breaksAsCode (edgeLook p) && breaksAsCode (edgeLook c)) && case (eLast p, eFirst c) of
              (Just a, Just b) ->
                (not (ceVertical env) && isArabicDigit a && isArabicDigit b)
                  || (isPrefixedAbbreviation a && isNumeral b)
                  || (isNumeral a && isPostfixedAbbreviation b)
                  || refNumberKept
              _ -> False
          {- the number of a [ref-number] and an ideograph right before it
          (root ADR 0653): the first box of the number after a box that is
          not of it, whose last character is of the class ideograph (JLReq
          cl-19) -}
          refNumberKept = lkRefNumber (edgeLook c) && not (lkRefNumber (edgeLook p)) && eLastClass p == Just Ideograph
          {- a number and its unit (docs/adr/0275): an Arabic digit and a
          kana or a kanji after it, not between two boxes of code or of a
          URL, nor at the edge of a ruby, in vertical writing too; a box of
          code next to one of prose is not excluded, the same boundary as
          pairKept (docs/adr/0282) -}
          numberUnit =
            not (breaksAsCode (edgeLook p) && breaksAsCode (edgeLook c)) && case (eLast p, eFirst c) of
              (Just a, Just b) -> isArabicDigit a && lookClass (edgeLook c) b `elem` [Kana, Ideograph]
              _ -> False
          {- the penalty of the break: none where a prohibition or a pair of
          golem-layout ADR 0049 keeps it, number-unit-penalty before a unit,
          put before the glue, which is then no break -}
          kept
            | noBreak || pairKept = Just infPenalty
            | numberUnit = Just (min infPenalty (ceNumberUnitPenalty env))
            | otherwise = Nothing
          candidate = fromMaybe 0 kept
          pen = [Penalty 0 n NoHyphen | Just n <- [kept]]
          -- a ruby is an ideograph next to punctuation, so that the punctuation keeps its space
          classes = case (akiLast p, akiFirst c) of
            (Nothing, Just b) | isPunct b -> Just (Ideograph, b)
            (Just a, Nothing) | isPunct a -> Just (a, Ideograph)
            (Just a, Just b) -> Just (a, b)
            _ -> Nothing
          -- zw: the punctuation's size, the larger of two, or the paragraph's
          base a b
            | isPunct a && isPunct b = max (sizeOf p) (sizeOf c)
            | isPunct a = sizeOf p
            | isPunct b = sizeOf c
            | otherwise = ceFontSize env
       in case classes of
            Just (a, b)
              | not noAkiHere,
                (aki, spaced) <- (pairs `V.unsafeIndex` fromEnum a) `V.unsafeIndex` fromEnum b,
                aki /= noAki ->
                  {- the adjustment of a line widens neither two
                  inseparable characters nor a pair of golem-layout ADR
                  0049, in every set (root ADR 0362): the width and the
                  shrink of the set are kept, the stretch is 0 -}
                  let size = base a b
                      glues
                        | inseparable || pairKept = glueOf (akiKind a b) size aki {A.akiMaximum = A.akiOptimum aki}
                        | size == ceFontSize env = spaced
                        | otherwise = glueOf (akiKind a b) size aki
                   in pen <> glues
            Just _ -> [Penalty 0 candidate NoHyphen | not noBreak]
            Nothing -> if noBreak then [] else [Penalty 0 candidate NoHyphen | not (bcExpandable (eBox p) && bcExpandable (eBox c))]

-- | Sidenotes in vertical text are compile errors (ADR 0006; the message is golem-driver ADR 0016).
verticalSidenotes :: ComposeEnv -> [Inline] -> [Diagnostic]
verticalSidenotes env inls
  | not (ceVertical env) = []
  | otherwise = concatMap go inls
  where
    msg = "縦組みの版面では傍注を使えません。脚注に替えてください"
    go = \case
      Sidenote sp _ _ _ -> [diagnostic "G07032" Error sp msg]
      Kenten _ _ xs -> concatMap go xs
      Color _ _ xs -> concatMap go xs
      CharStyle _ _ xs -> concatMap go xs
      OpenTypeFeatures _ _ _ xs -> concatMap go xs
      FontAxes _ _ _ xs -> concatMap go xs
      FontFallback _ _ xs -> concatMap go xs
      Outlined _ xs -> concatMap go xs
      Lang _ _ xs -> concatMap go xs
      Resolved _ _ _ xs -> concatMap go xs
      Distribute _ _ xs -> concatMap go xs
      Boxed _ _ xs -> concatMap go xs
      Note _ _ _ bs -> concatMap go' (concat (noteParagraphs bs))
      Endnote _ _ _ bs -> concatMap go' (concat (noteParagraphs bs))
      _ -> []
    go' :: Inline -> [Diagnostic]
    go' = go

{- | The size of the wrap mark of inline code against the size of the code
(golem-layout ADR 0042): the breaking of lines and the drawing both use it.
-}
wrapMarkScale :: Rational
wrapMarkScale = 3 / 5

-- | The size of the wrap mark of code of the size given: 'wrapMarkScale' of it, rounded down (golem-layout ADR 0042).
wrapMarkSize :: Sp -> Sp
wrapMarkSize (Sp s) = Sp (floor (toRational s * wrapMarkScale))

{- | The wrap mark drawn as a shape, not as a glyph: U+23CE, the default of
the character style code. Any other text is drawn in its glyphs
(golem-layout ADR 0042).
-}
shapedWrapMark :: Text
shapedWrapMark = "\x23CE"
