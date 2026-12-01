-- | style.toml (golem-project ADR 0002).
module Golem.Project.Style
  ( Style (..),
    SeparatorDef (..),
    renderPrintingTemplate,
    Dim (..),
    Sp (..),
    parseDim,
    parseSignedDim,
    dimToSp,
    parseAki,
    AkiRuleDef (..),
    AkiSetDef (..),
    defaultAkiSetName,
    akiClassNames,
    Page (..),
    PageLayout (..),
    pageBindingRight,
    singlePage,
    PageSize (..),
    pageTrimSize,
    Grid (..),
    GridAlignment (..),
    ParagraphPitch (..),
    ParagraphSpacing (..),
    resolvedParagraphPitch,
    resolvedParagraphSpacing,
    GridPosition (..),
    FontRole (..),
    GenericFamily (..),
    genericFamilyValues,
    genericFamilyName,
    Feature (..),
    FeatureSite (..),
    charFeatures,
    paraFeatures,
    CharStyleDef (..),
    PunctuationWidth (..),
    punctuationWidthValues,
    Kerning (..),
    LineBreaks (..),
    ParaAlign (..),
    alignValues,
    ParaStyleDef (..),
    BoxSide (..),
    boxSideValues,
    hasBox,
    boxStyles,
    borderStyleName,
    borderStyleAt,
    ParaStart (..),
    paraStartValues,
    LineAdjustment (..),
    OpeningIndent (..),
    openingIndentValues,
    lineAdjustmentValues,
    adjustPlaceNames,
    CodeStyle (..),
    CaptionPosition (..),
    defaultCodeStyle,
    RegexStyleDef (..),
    regexStyleKeys,
    localRegexStyleDef,
    checkLocalRegexStyles,
    noCharDef,
    noParaDef,
    charStyle,
    paraStyle,
    SizeSource (..),
    paraSizeSource,
    charSizeSource,
    sizeSourcePath,
    sizeSourceText,
    isCodeCharStyle,
    charStyleBackground,
    isUrlCharStyle,
    paraLineBreaks,
    LocalStyles (..),
    exceptionTagErrors,
    exceptionWordErrors,
    noLocalStyles,
    StyleKind (..),
    LocalValue (..),
    localStyleDef,
    localStyleDefWithValues,
    anonymousParaDef,
    paraStyleWith,
    layoutValueNames,
    layoutValueSites,
    withLocalStyles,
    checkLocalStyles,
    charStyleKeys,
    paraStyleKeys,
    fitCharacters,
    styleSchema,
    builtinCharStyles,
    builtinParaStyles,
    tocStyleName,
    builtinAkiSetNames,
    lineBreaksValues,
    HeadingStyle (..),
    headingParaName,
    headingParaStyle,
    HeadingBlockAlign (..),
    NotesPlacement (..),
    noteStyleFor,
    Endnotes (..),
    defaultEndnotes,
    endnoteStyle,
    Composition (..),
    KeepParts (..),
    RubyStyleDef (..),
    kentenShapeNames,
    SidenoteStyle (..),
    IndexStyle (..),
    indexSectionHeadings,
    HiddenFolio (..),
    effectiveHiddenFolio,
    HiddenFolioPages (..),
    MasterDef (..),
    FrameDef (..),
    OutlineDef (..),
    outlinePath,
    FrameXFrom (..),
    FrameWrap (..),
    FrameShape (..),
    frameShape,
    RunningHeadDef (..),
    RunningContent (..),
    RunningRef (..),
    RunningPart (..),
    HeadForm (..),
    HeadPick (..),
    parseRunningFormat,
    parseRunningFormatLegacy,
    TitleFormatPart (..),
    parseTitleFormat,
    titleFormatSites,
    runningFormatSites,
    runningRefs,
    Swatch (..),
    ListStyle (..),
    defaultListStyle,
    listBullets,
    textBullets,
    RuleSpec (..),
    RuleStyle (..),
    DecorationSpec (..),
    defaultDecoration,
    decorationStyle,
    paraRules,
    parseRuleSpec,
    defaultStyle,
    parseStyle,
    styleNotices,
    captionZeroIndentKeys,
    captionZeroIndentMessage,
    checkPosition,
    loadStyle,
    fontFiles,
    FontFile (..),
    fontFilesWithLicenses,
    fontLicenseKeyDiagnostics,
    linePitchDiagnostics,
    pageSize,
  )
where

import Control.Applicative ((<|>))
import Control.Monad (foldM, join, unless, when)
import Data.Bifunctor (bimap)
import Data.Bifunctor qualified as Bifunctor
import Data.ByteString qualified as BS
import Data.Char (isAsciiLower, isAsciiUpper, isDigit, isLetter, isSpace)
import Data.Either (isRight)
import Data.Foldable (asum, toList)
import Data.List (find, nub, nubBy, sortOn)
import Data.List.NonEmpty (NonEmpty (..))
import Data.Map.Strict (Map)
import Data.Map.Strict qualified as Map
import Data.Maybe (catMaybes, fromMaybe, isJust, isNothing)
import Data.Ratio ((%))
import Data.Text (Text)
import Data.Text qualified as T
import Data.Text.Encoding qualified as TE
import Golem.Assemble (NoteNumbering (..))
import Golem.Assemble.BibliographyStyle qualified as Bib
import Golem.Assemble.Formats (Braces (..), FormatCause (..), FormatError (..), Legacy (..), MarkFormat (..), NumberSlotName (..), Piece (..), Slot (..), arabic, defaultMarkFormat, notationName, parseFormat, parseHeadingNumberFormatText, parseMarkFormat, parseNumberFormatText, unknownSlot)
import Golem.Assemble.ListMarkers (NumberFormat, parseNumberFormat, parseNumberFormatLegacy)
import Golem.Assemble.Numbering (TitlePiece (..))
import Golem.Length (Sp (..))
import Golem.Length qualified as L
import Golem.Project.Bibliography qualified as BibParser
import Golem.Project.Feature
import Golem.Project.Manifest (codedMessage, decodeStrictBy, decodeStrictTableWith, decodeStrictWith, failAtCode, maxNaturalInt, naturalIntOf, naturalOf, positionSpan, readTomlTable)
import Golem.Project.PathData (Path (..), PathDataError (..), SubPath (..), pathUnit, readOutlinePath, readStylePath)
import Golem.Project.Paths (normalizeRelative)
import Golem.Project.Position qualified as P
import Golem.Project.TomlMessage (schemaMessage)
import Golem.Project.TomlSchema
import Golem.Regex (RegexError (..), compile)
import Golem.Syntax
import Golem.Syntax.LanguageTag (isLanguageTag)
import Numeric.Natural (Natural)
import Toml qualified
import Toml.Schema
import Toml.Schema.Matcher (inIndex, inKey)
import Toml.Semantics (valueAnn, valueType)
import Toml.Syntax (Position (..))
import Prelude hiding (fail)

-- | An absolute length in sp, or a length relative to the font size.
data Dim = Abs !Sp | Zw !Rational
  deriving stock (Eq, Show)

{- | Parses @"13Q"@, @"20mm"@, @"10.5pt"@, @"22H"@, @"0.125in"@, @"1zw"@
(1in = 72pt, golem-project ADR 0010). Conversion uses
exact rationals and rounds once, half to even.
-}
parseDim :: Text -> Maybe Dim
parseDim t | T.strip t == "0" || T.strip t == "-0" = Just (Abs 0)
parseDim t =
  let (num, unit) = T.span (\c -> isDigit c || c == '.') (T.strip t)
   in do
        r <- decimal num
        case unit of
          "pt" -> Just (abs' L.Pt r)
          "in" -> Just (abs' L.In r)
          "mm" -> Just (abs' L.Mm r)
          "Q" -> Just (abs' L.Q r)
          "H" -> Just (abs' L.H r)
          "zw" -> Just (Zw r)
          _ -> Nothing
  where
    abs' u r = Abs (L.toSp u r)
    decimal s = case T.splitOn "." s of
      [i] | not (T.null i) -> Just (fromInteger (read (T.unpack i)))
      [i, f] | not (T.null i), not (T.null f) -> Just (read (T.unpack (i <> f)) % (10 ^ T.length f))
      _ -> Nothing

{- | A dimension that may be negative: one leading @-@ and a dimension
(docs/adr ADR 0006), with no space between the @-@ and the number (root
ADR 0486).
-}
parseSignedDim :: Text -> Maybe Dim
parseSignedDim t = case T.stripPrefix "-" (T.strip t) of
  Just rest
    | Just (c, _) <- T.uncons rest, c == '-' || isSpace c -> Nothing
    | otherwise -> negateDim <$> parseDim rest
  Nothing -> parseDim t
  where
    negateDim = \case
      Abs x -> Abs (negate x)
      Zw r -> Zw (negate r)

-- | Resolves a dimension against a font size.
dimToSp :: Sp -> Dim -> Sp
dimToSp _ (Abs s) = s
dimToSp fontSize (Zw r) = L.zwToSp fontSize r

data Grid = Grid
  { gridFontSize :: !Dim,
    gridCharacters :: !Natural,
    gridLines :: !Natural,
    gridLinePitch :: !Dim,
    gridAlignment :: !GridAlignment,
    gridColumns :: !Natural,
    gridColumnGap :: !(Maybe Dim),
    gridTop :: !Dim,
    gridPosition :: !GridPosition,
    -- | the cell advance without resizing its glyph (root ADR 0380)
    gridCharacterAdvance :: !(Maybe Dim)
  }
  deriving stock (Eq, Show)

data GridAlignment = AlignGrid | AlignFree
  deriving stock (Eq, Show)

data ParagraphPitch = PitchAuto | PitchDim !Dim
  deriving stock (Eq, Show)

data ParagraphSpacing = SpacingLines !Int | SpacingDim !Dim
  deriving stock (Eq, Show)

spacingLines :: ParagraphSpacing -> Maybe Int
spacingLines (SpacingLines n) = Just n
spacingLines _ = Nothing

spacingDim :: ParagraphSpacing -> Maybe Dim
spacingDim (SpacingDim d) = Just d
spacingDim _ = Nothing

resolvedParagraphPitch :: Style -> ParaStyleDef -> Maybe Sp
resolvedParagraphPitch s d = do
  g <- stPage s >>= pageGrid
  let fs = dimToSp 0 (gridFontSize g)
      size = maybe fs (dimToSp fs) (psSize d)
  pure $ case fromMaybe PitchAuto (psLinePitch d) of
    PitchAuto -> dimToSp fs (gridLinePitch g)
    PitchDim x -> dimToSp size x

resolvedParagraphSpacing :: Style -> ParaStyleDef -> ParagraphSpacing -> Maybe Sp
resolvedParagraphSpacing s d spacing = do
  g <- stPage s >>= pageGrid
  let fs = dimToSp 0 (gridFontSize g)
      size = maybe fs (dimToSp fs) (psSize d)
      pitch = dimToSp fs (gridLinePitch g)
  pure $ case spacing of
    SpacingLines n -> fromIntegral n * pitch
    SpacingDim x -> dimToSp size x

-- | The physical reference edge of the type area (root ADR 0400).
data GridPosition = GutterPosition !Dim | LeftPosition !Dim | RightPosition !Dim
  deriving stock (Eq, Show)

-- | Binding exists only in facing-page mode (root ADR 0400).
data PageLayout = FacingLeft | FacingRight | SinglePage
  deriving stock (Eq, Show)

pageBindingRight :: Page -> Bool
pageBindingRight = (== FacingRight) . pageLayout

singlePage :: Style -> Bool
singlePage = maybe False ((== SinglePage) . pageLayout) . stPage

-- | [page] の size。名前は読み込みで表と照合済みである（ADR 0005）。
data PageSize
  = -- | 判型の表の名前
    NamedSize !Text
  | -- | 幅と高さ（sp）
    CustomSize !Sp !Sp
  deriving stock (Eq, Show)

data Page = Page
  { pageSizeSpec :: !PageSize,
    pageLayout :: !PageLayout,
    pageVertical :: !Bool,
    pageGrid :: !(Maybe Grid),
    -- | the bleed around the trimmed page (golem-pdf ADR 0004); 0 by default
    pageBleed :: !Sp
  }
  deriving stock (Eq, Show)

data FontRole = FontRole
  { frJa :: !(Maybe FilePath),
    frLatin :: !(Maybe FilePath),
    -- | the OpenType features of the role, checked (docs/adr/0268)
    frFeatures :: ![Feature],
    frPunctuationProportional :: !Bool,
    -- | the named instance of a variable font that the role is set in (Golem ADR 0358)
    frInstance :: !(Maybe Text),
    {- | the coordinates of axes by their tags, over those of the instance,
    in the order of the tags (Golem ADR 0358); finite numbers, checked
    against the font when it is loaded
    -} frAxes :: ![(Text, Double)],
    -- | the generic family HTML and EPUB end the role's font-family with (docs/adr/0423); unused by the PDF
    frGenericFamily :: !(Maybe GenericFamily),
    -- | ja-license: the license document HTML and EPUB copy with the ja font they embed (root ADR 0433)
    frJaLicense :: !(Maybe FilePath),
    -- | latin-license: the license document of the latin font (root ADR 0433)
    frLatinLicense :: !(Maybe FilePath)
  }
  deriving stock (Eq, Show)

-- | The generic families a role can name (docs/adr/0423): Mincho-like, Gothic-like, and monospace.
data GenericFamily = GenericSerif | GenericSansSerif | GenericMonospace
  deriving stock (Eq, Ord, Show, Enum, Bounded)

-- | The values of generic-family, as CSS writes them (docs/adr/0423).
genericFamilyValues :: [(Text, GenericFamily)]
genericFamilyValues = [(genericFamilyName g, g) | g <- [minBound .. maxBound]]

-- | The CSS name of a generic family.
genericFamilyName :: GenericFamily -> Text
genericFamilyName = \case
  GenericSerif -> "serif"
  GenericSansSerif -> "sans-serif"
  GenericMonospace -> "monospace"

{- | The kerning method of a style (docs/adr/0020). 'KernOptical' is read
and then rejected by the checks of style.toml (G03021): it is a v2 item.
-}
data Kerning = KernMetrics | KernJapaneseEqualWidth | KernNone | KernOptical
  deriving stock (Eq, Ord, Show)

{- | The glyphs of JLReq's punctuation (docs/adr/0302): full-width, shaped
with fwid, or those of the font.
-}
data PunctuationWidth = PunctuationFullWidth | PunctuationFont
  deriving stock (Eq, Ord, Show)

-- | The values of punctuation-width in style.toml.
punctuationWidthValues :: [(Text, PunctuationWidth)]
punctuationWidthValues = [("full-width", PunctuationFullWidth), ("font", PunctuationFont)]

-- | [character-styles.<name>] (docs/adr ADR 0005).
data CharStyleDef = CharStyleDef
  { csBasedOn :: !(Maybe Text),
    csFont :: !(Maybe Text),
    csSize :: !(Maybe Dim),
    csColor :: !(Maybe Text),
    csSyntheticBold :: !(Maybe Bool),
    csSyntheticItalic :: !(Maybe Bool),
    -- | the kerning method (docs/adr/0020)
    csKerning :: !(Maybe Kerning),
    -- | the space added after each character, in 1/1000 of the size
    csTracking :: !(Maybe Int),
    -- | palt (vpal in vertical text) on Japanese characters
    csProportional :: !(Maybe Bool),
    -- | up in horizontal text, right in vertical text
    csBaselineShift :: !(Maybe Dim),
    {- | the swatch of the background of inline code (golem-driver ADR
    0029): Nothing is not written (the background of the paragraph style
    code), Just Nothing is false; for code styles only
    -} csBackground :: !(Maybe (Maybe Text)),
    -- | the padding before and after inline code along the line (golem-driver ADR 0029)
    csPadding :: !(Maybe Dim),
    {- | the mark at the end of a line that breaks inside inline code other
    than at a space (golem-layout ADR 0034); for code styles only, the
    empty text draws none
    -} csWrapMark :: !(Maybe Text),
    {- | the OpenType features (docs/adr/0268): through based-on and over a
    definition of the same name they are added after the parent's
    -} csFeatures :: ![Feature],
    -- | normal, superscript or subscript (docs/adr/0269); Nothing is the outer one
    csPosition :: !(Maybe P.Position),
    {- | the underline and the strikethrough (docs/adr/0270): Nothing is not
    written, Just Nothing is false
    -} csUnderline :: !(Maybe (Maybe DecorationSpec)),
    csStrikethrough :: !(Maybe (Maybe DecorationSpec)),
    {- | the characters do not break between them (docs/adr ADR 0272), as
    InDesign's No Break; true in one of the styles around a character is
    true for it
    -} csNoBreak :: !(Maybe Bool),
    -- | whether Golem shapes JLReq's punctuation with fwid (docs/adr/0302)
    csPunctuationWidth :: !(Maybe PunctuationWidth)
  }
  deriving stock (Eq, Show)

-- | Whether the newlines of a paragraph break its lines.
data LineBreaks = JoinLines | KeepLines
  deriving stock (Eq, Show)

{- | How the lines of a paragraph are aligned (docs/adr/0189): the
alignments of InDesign. In vertical writing left is the top and right the
bottom of the line.
-}
data ParaAlign
  = ParaLeft
  | ParaCenter
  | ParaRight
  | ParaLeftJustified
  | ParaCenterJustified
  | ParaRightJustified
  | ParaFullyJustified
  | ParaTowardsSpine
  | ParaAwayFromSpine
  | -- | every line, the last among them, spread over the line between its graphemes (root ADR 0491); not a name of InDesign
    ParaDistributed
  deriving stock (Eq, Show, Enum, Bounded)

-- | [paragraph-styles.<name>] (docs/adr ADR 0005).
data ParaStyleDef = ParaStyleDef
  { psBasedOn :: !(Maybe Text),
    psFont :: !(Maybe Text),
    psSize :: !(Maybe Dim),
    psLineBreaks :: !(Maybe LineBreaks),
    psLinePitch :: !(Maybe ParagraphPitch),
    psSpaceBetween :: !(Maybe Int),
    psSpaceBetweenDim :: !(Maybe Dim),
    -- | the start of every line (docs/adr ADR 0006)
    psIndent :: !(Maybe Dim),
    -- | added to the indent on the first line; negative hangs
    psFirstLineIndent :: !(Maybe Dim),
    -- | the regex styles, in order (docs/adr ADR 0015); replaced as a whole through based-on
    psRegexStyles :: !(Maybe [RegexStyleDef]),
    -- | the aki set the paragraph is set with (docs/adr ADR 0019)
    psAkiSet :: !(Maybe Text),
    -- | the kerning method, tracking, proportional metrics and baseline shift (docs/adr/0020)
    psKerning :: !(Maybe Kerning),
    psTracking :: !(Maybe Int),
    psProportional :: !(Maybe Bool),
    psBaselineShift :: !(Maybe Dim),
    {- | the swatch of the background and the padding inside it (golem-driver
    ADR 0017, docs/adr/0271): Nothing is not written, Just Nothing is false
    -} psBackground :: !(Maybe (Maybe Text)),
    psPadding :: !(Maybe Dim),
    -- | the swatch and the width of the border (golem-driver ADR 0023, docs/adr/0271); Just Nothing is false
    psBorder :: !(Maybe (Maybe Text)),
    psBorderWidth :: !(Maybe Dim),
    -- | the line style of the border: solid, dashed or dotted, its lengths found from the width when drawn (docs/adr/0271)
    psBorderStyle :: !(Maybe RuleStyle),
    -- | the sides of the border drawn (docs/adr/0271)
    psBorderSides :: !(Maybe [BoxSide]),
    -- | the radius of the corners of the box (docs/adr/0271)
    psBorderRadius :: !(Maybe Dim),
    {- | the rules before and after the paragraph (golem-driver ADR 0027):
    Nothing inherits, Just Nothing is false
    -} psRuleBefore :: !(Maybe (Maybe RuleSpec)),
    psRuleAfter :: !(Maybe (Maybe RuleSpec)),
    -- | the alignment of the lines (docs/adr/0189)
    psAlign :: !(Maybe ParaAlign),
    -- | the grid lines before and after the paragraph (docs/adr/0189)
    psSpaceBefore :: !(Maybe Int),
    psSpaceBeforeDim :: !(Maybe Dim),
    psSpaceAfter :: !(Maybe Int),
    psSpaceAfterDim :: !(Maybe Dim),
    -- | the end of every line (docs/adr/0189)
    psEndIndent :: !(Maybe Dim),
    -- | the OpenType features, added after the parent's (docs/adr/0268)
    psFeatures :: ![Feature],
    -- | keep with the first part of what follows, of so many lines; 0 not (docs/adr/0261)
    psKeepWithNext :: !(Maybe Int),
    -- | not broken between columns (docs/adr/0261)
    psKeepAllLines :: !(Maybe Bool),
    -- | the fewest lines of the first and the last part when broken (docs/adr/0261)
    psKeepFirstLines :: !(Maybe Int),
    psKeepLastLines :: !(Maybe Int),
    -- | where the paragraph starts (docs/adr/0261)
    psPageBreak :: !(Maybe ParaStart),
    -- | how its lines are adjusted (docs/adr/0274)
    psLineAdjustment :: !(Maybe LineAdjustment),
    -- | the most the glue of a line stretches, as a ratio in permille; no limit when not written (docs/adr/0274)
    psStretchLimit :: !(Maybe Int),
    {- | the stages the glue of a line shrinks and stretches in, each the
    names of kinds of 'adjustPlaceNames' (docs/adr/0278)
    -} psShrinkOrder :: !(Maybe [[Text]]),
    psStretchOrder :: !(Maybe [[Text]]),
    -- | whether Golem shapes JLReq's punctuation with fwid (docs/adr/0302)
    psPunctuationWidth :: !(Maybe PunctuationWidth),
    -- | the paragraph style of the paragraph right after one of this style, unless it has one written (docs/adr/0374)
    psNextStyle :: !(Maybe Text),
    -- | the character style of the first character of a paragraph (docs/adr/0374)
    psInitialStyle :: !(Maybe Text),
    -- | the indent of a paragraph that starts with an opening bracket (docs/adr/0374)
    psOpeningIndent :: !(Maybe OpeningIndent),
    -- | the string between a number and its title (Golem ADR 0372)
    psNumberTitleSeparator :: !(Maybe Text),
    -- | number every nth nonempty source line of a paragraph that keeps lines (root ADR 0384)
    psLineNumberInterval :: !(Maybe Int),
    -- | the format of a numbered caption (root ADR 0463)
    psTitleFormat :: !(Maybe [TitleFormatPart]),
    -- | the lines occupied by a drop cap (root ADR 0465)
    psDropLines :: !(Maybe Int),
    -- | the gap between a drop cap and the text (root ADR 0465), zero when absent
    psDropGap :: !(Maybe Dim),
    -- | the characters of the width a one-line paragraph is set to (root ADR 0466)
    psFitCharacters :: !(Maybe Int)
  }
  deriving stock (Eq, Show)

{- | The first-line indent of a paragraph that starts with an opening
bracket (docs/adr/0374): the indent as it is, or less half a character,
0 at the least.
-}
data OpeningIndent = OpeningNormal | OpeningHalf
  deriving stock (Eq, Show, Enum, Bounded)

-- | The values of opening-indent, in the order of 'OpeningIndent' (docs/adr/0374).
openingIndentValues :: [Text]
openingIndentValues = ["normal", "half"]

{- | A side of a box (docs/adr/0271): before (the top, the right in
vertical text), after, the start of the lines and their end.
-}
data BoxSide = SideBefore | SideAfter | SideStart | SideEnd
  deriving stock (Eq, Ord, Show, Enum, Bounded)

-- | The values of border-sides, in the order of 'BoxSide' (docs/adr/0271).
boxSideValues :: [Text]
boxSideValues = ["before", "after", "start", "end"]

{- | Whether a paragraph style, resolved, has a box (docs/adr/0271): a
background or a border.
-}
hasBox :: ParaStyleDef -> Bool
hasBox d = isJust (join (psBackground d)) || isJust (join (psBorder d))

-- | The paragraph styles that take none of the keys of a box (docs/adr/0271).
noBoxStyles :: [Text]
noBoxStyles = ["caption", "sidenote", "table"] <> map tocStyleName [1 .. 6]

-- | The paragraph styles of a style that have a box, resolved; code is not one (docs/adr/0271).
boxStyles :: Style -> [Text]
boxStyles s = [n | n <- Map.keys (stParaStyles s), n /= "code", n `notElem` noBoxStyles, Just d <- [paraStyle s (Just n)], hasBox d]

-- | The name of a line style of a border (docs/adr/0271).
borderStyleName :: RuleStyle -> Text
borderStyleName = \case
  RuleDashed {} -> "dashed"
  RuleDotted {} -> "dotted"
  _ -> "solid"

{- | The line style of a border of a width: the lengths of the dash, the
gap and the dots found from the width, as a rule's are without dash and
gap (docs/adr/0271, golem-driver ADR 0028).
-}
borderStyleAt :: Sp -> RuleStyle -> RuleStyle
borderStyleAt w st = lineStyle w (borderStyleName st, Nothing) Nothing Nothing

{- | Where a paragraph of a style starts (docs/adr/0261): anywhere, the
next column, the next page, the next odd page, the next even page.
golem-typeset maps it to the starts of the layout.
-}
data ParaStart = StartAnywhere | StartColumn | StartPage | StartRecto | StartVerso
  deriving stock (Eq, Show, Enum, Bounded)

-- | The values of page-break of a paragraph style, in the order of 'ParaStart' (docs/adr/0261).
paraStartValues :: [Text]
paraStartValues = ["any", "column", "page", "recto", "verso"]

{- | How the lines of a paragraph are adjusted (docs/adr/0274): pulling in
first, as JLReq 3.8.2 does, or a line that shrinks measured as one that
stretches.
-}
data LineAdjustment = PullInFirst | Balanced
  deriving stock (Eq, Show, Enum, Bounded)

-- | The values of line-adjustment of a paragraph style, in the order of 'LineAdjustment' (docs/adr/0274).
lineAdjustmentValues :: [Text]
lineAdjustmentValues = ["pull-in-first", "balanced"]

{- | The names of the places of line adjustment, the kinds of glue, that
shrink-order and stretch-order are written in (docs/adr/0278).
-}
adjustPlaceNames :: [Text]
adjustPlaceNames = ["word-space", "middle-dot", "brackets", "comma", "full-stop", "paragraph-start", "japanese-western", "between-characters"]

{- | [code] and [code.colors] (golem-driver ADR 0023): the format of the
listing numbers, whether code blocks have line numbers, the swatches of
the line numbers, the highlight and the diff, the wrap mark, the text of
a block continued on the next page, and the swatch of each token kind.
-}
data CodeStyle = CodeStyle
  { cdNumber :: !Text,
    cdLineNumbers :: !Bool,
    cdLineNumberColor :: !(Maybe Text),
    cdHighlight :: !(Maybe Text),
    cdAdded :: !(Maybe Text),
    cdRemoved :: !(Maybe Text),
    cdWrapMark :: !Text,
    cdContinued :: !Text,
    cdColors :: !(Map Text Text)
  }
  deriving stock (Eq, Show)

defaultCodeStyle :: CodeStyle
defaultCodeStyle = CodeStyle "リスト{chapter}-{n}" False Nothing Nothing Nothing Nothing "" "" Map.empty

-- | The token kinds of [code.colors]: skylighting's TokenType in kebab-case.
codeTokenKinds :: [Text]
codeTokenKinds =
  [ "keyword",
    "data-type",
    "dec-val",
    "base-n",
    "float",
    "char",
    "string",
    "comment",
    "other",
    "alert",
    "function",
    "region-marker",
    "error",
    "constant",
    "special-char",
    "verbatim-string",
    "special-string",
    "import",
    "documentation",
    "annotation",
    "comment-var",
    "variable",
    "control-flow",
    "operator",
    "built-in",
    "extension",
    "preprocessor",
    "attribute",
    "information",
    "warning"
  ]

-- | A regex style: a pattern and the character style for its matches (docs/adr ADR 0015).
data RegexStyleDef = RegexStyleDef
  { rdPattern :: !Text,
    rdStyle :: !Text
  }
  deriving stock (Eq, Show)

-- | A character style with no key written.
noCharDef :: CharStyleDef
noCharDef = CharStyleDef Nothing Nothing Nothing Nothing Nothing Nothing Nothing Nothing Nothing Nothing Nothing Nothing Nothing [] Nothing Nothing Nothing Nothing Nothing

-- | A paragraph style with no key written.
noParaDef :: ParaStyleDef
noParaDef = ParaStyleDef Nothing Nothing Nothing Nothing Nothing Nothing Nothing Nothing Nothing Nothing Nothing Nothing Nothing Nothing Nothing Nothing Nothing Nothing Nothing Nothing Nothing Nothing Nothing Nothing Nothing Nothing Nothing Nothing Nothing Nothing [] Nothing Nothing Nothing Nothing Nothing Nothing Nothing Nothing Nothing Nothing Nothing Nothing Nothing Nothing Nothing Nothing Nothing Nothing Nothing

-- | The keys body has without a definition (docs/adr ADR 0005, 0006, 0019; docs/adr/0020, 0189).
bodyDefaults :: ParaStyleDef
bodyDefaults =
  noParaDef
    { psLineBreaks = Just JoinLines,
      psLinePitch = Just PitchAuto,
      psSpaceBetween = Just 0,
      psIndent = Just (Zw 0),
      psFirstLineIndent = Just (Zw 0),
      psAkiSet = Just defaultAkiSetName,
      psKerning = Just KernMetrics,
      psTracking = Just 0,
      psProportional = Just False,
      psBaselineShift = Just (Abs 0),
      psPunctuationWidth = Just PunctuationFullWidth,
      psOpeningIndent = Just OpeningNormal,
      psAlign = Just ParaLeftJustified,
      psSpaceBefore = Just 0,
      psSpaceAfter = Just 0,
      psEndIndent = Just (Zw 0),
      -- the rule before docs/adr/0261: no first or last line alone, anywhere
      psKeepWithNext = Just 0,
      psKeepAllLines = Just False,
      psKeepFirstLines = Just 2,
      psKeepLastLines = Just 2,
      psPageBreak = Just StartAnywhere,
      -- pulling in first, and no limit of the stretch (docs/adr/0274)
      psLineAdjustment = Just PullInFirst,
      {- the order of JIS X 4051 of JLReq 3.8.3 (a, d, e, f) and 3.8.4 (a
      to c); the kinds not written come last (docs/adr/0278) -}
      psShrinkOrder = Just [["word-space"], ["middle-dot"], ["brackets", "comma"], ["japanese-western"]],
      psStretchOrder = Just [["word-space"], ["japanese-western"], ["between-characters"]]
    }

{- | An aki amount (docs/adr ADR 0019): a name (ベタ, 全角, 二分, 三分, 四分,
五分, 六分, 八分, 二分四分), a decimal in zw, or a percentage of zw. The
value is in zw; negative amounts are not written.
-}
parseAki :: Text -> Maybe Rational
parseAki t = case T.strip t of
  "0" -> Just 0
  "-0" -> Just 0
  "ベタ" -> Just 0
  "全角" -> Just 1
  "二分" -> Just (1 % 2)
  "三分" -> Just (1 % 3)
  "四分" -> Just (1 % 4)
  "五分" -> Just (1 % 5)
  "六分" -> Just (1 % 6)
  "八分" -> Just (1 % 8)
  "二分四分" -> Just (3 % 4)
  s -> case T.stripSuffix "%" s of
    Just p -> (/ 100) <$> decimalOf p
    Nothing -> case parseDim s of
      Just (Zw r) | T.isSuffixOf "zw" s -> Just r
      _ -> Nothing

-- | A rule of an aki set: the classes before and after, and (minimum, optimum, maximum) in zw.
data AkiRuleDef = AkiRuleDef
  { arBefore :: ![Text],
    arAfter :: ![Text],
    arMinimum :: !Rational,
    arOptimum :: !Rational,
    arMaximum :: !Rational
  }
  deriving stock (Eq, Show)

-- | [aki-sets.<name>]: the set it is based on and the rules added after the base's.
data AkiSetDef = AkiSetDef
  { asBasedOn :: !(Maybe Text),
    asRules :: ![AkiRuleDef]
  }
  deriving stock (Eq, Show)

-- | The built-in aki sets, which a user cannot define again.
builtinAkiSetNames :: [Text]
builtinAkiSetNames = ["gyomatsu-yakumono-hankaku", "gyomatsu-yakumono-zenkaku"]

-- | The aki set of body, and the base of a set without based-on.
defaultAkiSetName :: Text
defaultAkiSetName = "gyomatsu-yakumono-hankaku"

-- | The names of the character classes of the rules (JLReq; docs/adr ADR 0019).
akiClassNames :: [Text]
akiClassNames =
  [ "opening",
    "closing",
    "hyphen",
    "dividing",
    "middle-dot",
    "full-stop",
    "comma",
    "inseparable",
    "iteration",
    "prolonged-sound",
    "small-kana",
    "ideographic-space",
    "kana",
    "ideograph",
    "western",
    "japanese"
  ]

-- | A non-negative decimal: digits with an optional fraction.
decimalOf :: Text -> Maybe Rational
decimalOf s = case T.splitOn "." s of
  [i] | not (T.null i), T.all isDigit i -> Just (fromInteger (read (T.unpack i)))
  [i, f] | not (T.null i), not (T.null f), T.all isDigit (i <> f) -> Just (read (T.unpack (i <> f)) % (10 ^ T.length f))
  _ -> Nothing

-- | The built-in character styles: bold, italic, strong, code (golem-driver ADR 0017), url (golem-doc ADR 0005), note-mark (docs/adr/0177), superscript and subscript (docs/adr/0269) and no-break (docs/adr ADR 0272).
builtinCharStyles :: Map Text CharStyleDef
builtinCharStyles =
  Map.fromList
    [ ("bold", noCharDef {csSyntheticBold = Just True}),
      -- the padding of inline code (golem-driver ADR 0029)
      -- the wrap mark of inline code (golem-layout ADR 0034): U+23CE, which the code fonts of the manuals have, not U+21A9
      ("code", noCharDef {csFont = Just "code", csPadding = Just (Zw (1 % 4)), csWrapMark = Just "\x23CE"}),
      ("italic", noCharDef {csSyntheticItalic = Just True}),
      -- a range that does not break (docs/adr ADR 0272)
      ("no-break", noCharDef {csNoBreak = Just True}),
      -- the marks of notes in the text (docs/adr/0177): the size of the retired [notes] mark-size
      ("note-mark", noCharDef {csSize = Just (Zw (1 % 2))}),
      ("strong", noCharDef {csBasedOn = Just "bold"}),
      -- superscript and subscript (docs/adr/0269)
      ("subscript", noCharDef {csPosition = Just P.PositionSubscript}),
      ("superscript", noCharDef {csPosition = Just P.PositionSuperscript}),
      ("url", noCharDef),
      -- the page numbers of the table of contents (docs/adr/0264)
      ("toc-page-number", noCharDef)
    ]

{- | The first definition that writes a size on the based-on chain of the
character style of the marks of notes in the text, which [notes]
mark-size cannot be written with (docs/adr/0177, docs/adr/0214): the
chain starts at the style of mark-style, or else at note-mark. The size of
the built-in note-mark does not count; mark-size stands for it.
-}
markSizeConflict :: Map Text CharStyleDef -> Maybe Text -> Maybe Text
markSizeConflict user markStyle =
  let builtins = Map.adjust (\c -> c {csSize = Nothing}) "note-mark" builtinCharStyles
      styles = Map.unionWith overChar user builtins
      chain = chainOf (const (csBasedOn . snd)) (Map.mapWithKey (,) styles) (fromMaybe "note-mark" markStyle)
   in fst <$> find (isJust . csSize . snd) chain

-- | The message of 'markSizeConflict' for the style that writes the size (docs/adr/0214).
markSizeConflictMessage :: Maybe Text -> Text -> Text
markSizeConflictMessage markStyle definer =
  "[notes] の mark-size と、"
    <> maybe "注の印の文字スタイル note-mark" ("mark-style " <>) markStyle
    <> " の size（[character-styles."
    <> definer
    <> "] に書いたもの）は一緒に書けません。mark-size を消します"

{- | The built-in note-mark at the size of [notes] mark-size, when
mark-size is written and mark-style is not (docs/adr/0177): mark-size is
short for the size of the character style of the marks.
-}
markSizeOver :: Maybe Dim -> Maybe Text -> Map Text CharStyleDef -> Map Text CharStyleDef
markSizeOver (Just d) Nothing = Map.adjust (\c -> c {csSize = Just d}) "note-mark"
markSizeOver _ _ = id

-- | The built-in paragraph styles: body, verse (a line before and after it, docs/adr/0180), caption, sidenote, table (docs/adr/0262), code (golem-driver ADR 0017) and toc-1 to toc-6 (docs/adr/0264).
builtinParaStyles :: Map Text ParaStyleDef
builtinParaStyles =
  Map.fromList $
    [ ("body", bodyDefaults),
      ("verse", noParaDef {psBasedOn = Just "body", psLineBreaks = Just KeepLines, psSpaceBetween = Just 1, psSpaceBefore = Just 1, psSpaceAfter = Just 1, psIndent = Just (Zw 2), psFirstLineIndent = Just (Zw (-2))}),
      -- caption and sidenote do not take the indents of body (golem-driver ADR 0043)
      ("caption", noIndents {psBasedOn = Just "body"}),
      ("sidenote", noIndents {psBasedOn = Just "body"}),
      -- the cells of tables, as caption (docs/adr/0262)
      ("table", noIndents {psBasedOn = Just "body"}),
      ("code", noParaDef {psFont = Just "code", psPadding = Just (Zw (1 % 2))})
    ]
      -- the entries of the table of contents by level (docs/adr/0264)
      <> [(tocStyleName l, tocStyleDefault l) | l <- [1 .. 6]]
  where
    noIndents = noParaDef {psIndent = Just (Zw 0), psFirstLineIndent = Just (Zw 0), psEndIndent = Just (Zw 0)}

-- | The paragraph style of the entries of the table of contents of a level (docs/adr/0264).
tocStyleName :: Int -> Text
tocStyleName l = "toc-" <> T.pack (show l)

{- | The built-in definition of toc-<l> (docs/adr/0264): based on body, of
the size of the grid, all its lines indented by l - 1 characters, no
first-line indent and no end indent.
-}
tocStyleDefault :: Int -> ParaStyleDef
tocStyleDefault l = noParaDef {psBasedOn = Just "body", psSize = Just (Zw 1), psIndent = Just (Zw (fromIntegral (l - 1))), psFirstLineIndent = Just (Zw 0), psEndIndent = Just (Zw 0)}

{- | The paragraph styles that never indent: table (docs/adr/0262).
caption and sidenote indent their parts (docs/adr/0367).
-}
unindentedStyles :: [Text]
unindentedStyles = ["table"]

{- | The non-zero indent keys written for table, which does not indent
(docs/adr/0262): (the name of the style, the key). A zero one is the
notice G03100.
-}
captionIndentKeys :: Map Text ParaStyleDef -> [(Text, Text)]
captionIndentKeys styles =
  [ (n, k)
  | n <- unindentedStyles,
    Just d <- [Map.lookup n styles],
    (k, Just v) <- indentKeysOf d,
    not (zeroDim v)
  ]

-- | The indent keys of a definition of table whose value is zero (G03100, golem-driver ADR 0043, docs/adr/0367).
captionZeroIndentKeys :: Text -> ParaStyleDef -> [Text]
captionZeroIndentKeys n d = [k | n `elem` unindentedStyles, (k, Just v) <- indentKeysOf d, zeroDim v]

indentKeysOf :: ParaStyleDef -> [(Text, Maybe Dim)]
indentKeysOf d = [("indent", psIndent d), ("first-line-indent", psFirstLineIndent d), ("end-indent", psEndIndent d)]

zeroDim :: Dim -> Bool
zeroDim = \case
  Abs x -> x == 0
  Zw r -> r == 0

{- | The notices of style.toml: G03100 for a zero indent,
first-line-indent or end-indent of table, at the value, with the value as
written (golem-driver ADR 0043). A style.toml that does not parse has none.
-}
styleNotices :: FileId -> Text -> [Diagnostic]
styleNotices fid src = filter ((== Notice) . diagSeverity) (styleSyntaxDiagnostics fid src)

-- | The retired forms of style.toml fail before the style is decoded (ADR 0344).
styleLegacyErrors :: FileId -> Text -> [Diagnostic]
styleLegacyErrors fid src = filter ((== Error) . diagSeverity) (styleSyntaxDiagnostics fid src)

styleSyntaxDiagnostics :: FileId -> Text -> [Diagnostic]
styleSyntaxDiagnostics fid src = case Toml.parse src of
  Left _ -> []
  Right top ->
    let root = Table' (Position 0 1 1) top
     in [ notice "G03100" (spanAt pos) (captionZeroIndentMessage n k written)
        | n <- unindentedStyles,
          k <- ["indent", "first-line-indent", "end-indent"],
          Just value <- [lookupValue root ["paragraph-styles", n, k]],
          Just (pos, written) <- [zeroWritten value]
        ]
          <> concat
            [ [diagnostic "G03250" Error (spanAt pos) ("[lists] の numbers の {{ と }} は使えません。\\{ と \\} と書きます: " <> t) | LegacyBraces `elem` legacy]
                <> [diagnostic "G03251" Error (spanAt pos) ("[lists] の numbers の {" <> w <> "} は使えません。{n:" <> notationName n <> "} と書きます: " <> t) | LegacySample w n <- take 1 [l | l@LegacySample {} <- legacy]]
            | Just (List' _ xs) <- [lookupValue root ["lists", "numbers"]],
              Text' pos t <- xs,
              Right (_, legacy) <- [parseNumberFormatLegacy t]
            ]
          <> [ diagnostic "G03252" Error (spanAt pos) ("柱の書式の {{ と }} は使えません。\\{ と \\} と書きます: " <> t)
             | Just (Table' _ (MkTable masters)) <- [lookupValue root ["masters"]],
               (_, master) <- Map.elems masters,
               k <- ["content", "even", "odd"],
               Just (List' _ xs) <- [lookupValue master ["running-head", k]],
               Text' pos t <- xs,
               Right (_, legacy) <- [parseRunningFormatLegacy t],
               LegacyBraces `elem` legacy
             ]
          <> [ diagnostic "G03253" Error (spanAt pos) ("[notes] の mark-size は使えません。[character-styles." <> markStyle <> "] の size に移します")
             | Just v <- [lookupValue root ["notes", "mark-size"]],
               let pos = valueAnn v,
               let markStyle = case lookupValue root ["notes", "mark-style"] of
                     Just (Text' _ name) -> name
                     _ -> "note-mark"
             ]
  where
    zeroWritten = \case
      Text' pos t | maybe False zeroDim (parseSignedDim t) -> Just (pos, "\"" <> t <> "\"")
      Integer' pos 0 -> Just (pos, "0")
      _ -> Nothing
    lookupValue v = \case
      [] -> Just v
      k : rest | Table' _ (MkTable t) <- v -> Map.lookup k t >>= \(_, x) -> lookupValue x rest
      _ -> Nothing
    spanAt (Position _ l c) = case lineColToOffset (mkLineIndex src) (LineCol (l - 1) (c - 1)) of
      Just off -> mkSpan fid off off
      Nothing -> mkSpan fid 0 0

-- | The message of G03100: a zero indent of table, with the value as written (golem-driver ADR 0043, docs/adr/0367).
captionZeroIndentMessage :: Text -> Text -> Text -> Text
captionZeroIndentMessage n k v = unindented n <> "は字下げを掛けないので、" <> n <> "." <> k <> " = " <> v <> " は効果がありません"

-- | What a paragraph style that never indents sets, in a message (docs/adr/0262, 0367).
unindented :: Text -> Text
unindented _ = "表のセル"

-- | The message of an indent key of table (golem-driver ADR 0043, docs/adr/0367).
captionIndentMessage :: Text -> Text -> Text
captionIndentMessage n k = "段落スタイル " <> n <> " には 0 でない indent、first-line-indent、end-indent を書けません。" <> unindented n <> "は字下げをしません: " <> k

-- | The keys the paragraph style code takes (golem-driver ADR 0017).
codeParaKeys :: [Text]
codeParaKeys = ["font", "size", "background", "padding", "border", "border-width", "border-style", "border-sides", "border-radius", "punctuation-width"]

{- | Whether a character style is code or reaches code through based-on
(golem-driver ADR 0017).
-}
isCodeCharStyle :: Style -> Text -> Bool
isCodeCharStyle = reachesCharStyle "code"

{- | Whether a character style is url or reaches url through based-on
(golem-doc ADR 0005): the PDF breaks it as code, but it loads no font.
-}
isUrlCharStyle :: Style -> Text -> Bool
isUrlCharStyle = reachesCharStyle "url"

-- | Whether a character style is a built-in one or reaches it through based-on.
reachesCharStyle :: Text -> Style -> Text -> Bool
reachesCharStyle builtin style = go []
  where
    go seen name
      | name == builtin = Map.member builtin (stCharStyles style)
      | name `elem` seen = False
      | otherwise = maybe False (go (name : seen)) (Map.lookup name (stCharStyles style) >>= csBasedOn)

{- | The background of a character style, resolved (golem-driver ADR
0029): its background through based-on, or else the background of the
paragraph style code; false is none.
-}
charStyleBackground :: Style -> Text -> Maybe Text
charStyleBackground style name = case charStyle style name >>= csBackground of
  Just b -> b
  Nothing -> join (paraStyle style (Just "code") >>= psBackground)

{- | A user definition over a built-in one: the keys written win, but the
features are added after those of the definition below (docs/adr/0268).
-}
overChar :: CharStyleDef -> CharStyleDef -> CharStyleDef
overChar u b =
  CharStyleDef
    (csBasedOn u <|> csBasedOn b)
    (csFont u <|> csFont b)
    (csSize u <|> csSize b)
    (csColor u <|> csColor b)
    (csSyntheticBold u <|> csSyntheticBold b)
    (csSyntheticItalic u <|> csSyntheticItalic b)
    (csKerning u <|> csKerning b)
    (csTracking u <|> csTracking b)
    (csProportional u <|> csProportional b)
    (csBaselineShift u <|> csBaselineShift b)
    (csBackground u <|> csBackground b)
    (csPadding u <|> csPadding b)
    (csWrapMark u <|> csWrapMark b)
    (csFeatures b <> csFeatures u)
    (csPosition u <|> csPosition b)
    (csUnderline u <|> csUnderline b)
    (csStrikethrough u <|> csStrikethrough b)
    (csNoBreak u <|> csNoBreak b)
    (csPunctuationWidth u <|> csPunctuationWidth b)

overPara :: ParaStyleDef -> ParaStyleDef -> ParaStyleDef
overPara u b =
  ParaStyleDef
    (psBasedOn u <|> psBasedOn b)
    (psFont u <|> psFont b)
    (psSize u <|> psSize b)
    (psLineBreaks u <|> psLineBreaks b)
    (psLinePitch u <|> psLinePitch b)
    (if isJust (psSpaceBetweenDim u) then Nothing else psSpaceBetween u <|> psSpaceBetween b)
    (if isJust (psSpaceBetween u) then Nothing else psSpaceBetweenDim u <|> psSpaceBetweenDim b)
    (psIndent u <|> psIndent b)
    (psFirstLineIndent u <|> psFirstLineIndent b)
    (psRegexStyles u <|> psRegexStyles b)
    (psAkiSet u <|> psAkiSet b)
    (psKerning u <|> psKerning b)
    (psTracking u <|> psTracking b)
    (psProportional u <|> psProportional b)
    (psBaselineShift u <|> psBaselineShift b)
    (psBackground u <|> psBackground b)
    (psPadding u <|> psPadding b)
    (psBorder u <|> psBorder b)
    (psBorderWidth u <|> psBorderWidth b)
    (psBorderStyle u <|> psBorderStyle b)
    (psBorderSides u <|> psBorderSides b)
    (psBorderRadius u <|> psBorderRadius b)
    (psRuleBefore u <|> psRuleBefore b)
    (psRuleAfter u <|> psRuleAfter b)
    (psAlign u <|> psAlign b)
    (if isJust (psSpaceBeforeDim u) then Nothing else psSpaceBefore u <|> psSpaceBefore b)
    (if isJust (psSpaceBefore u) then Nothing else psSpaceBeforeDim u <|> psSpaceBeforeDim b)
    (if isJust (psSpaceAfterDim u) then Nothing else psSpaceAfter u <|> psSpaceAfter b)
    (if isJust (psSpaceAfter u) then Nothing else psSpaceAfterDim u <|> psSpaceAfterDim b)
    (psEndIndent u <|> psEndIndent b)
    (psFeatures b <> psFeatures u)
    (psKeepWithNext u <|> psKeepWithNext b)
    (psKeepAllLines u <|> psKeepAllLines b)
    (psKeepFirstLines u <|> psKeepFirstLines b)
    (psKeepLastLines u <|> psKeepLastLines b)
    (psPageBreak u <|> psPageBreak b)
    (psLineAdjustment u <|> psLineAdjustment b)
    (psStretchLimit u <|> psStretchLimit b)
    (psShrinkOrder u <|> psShrinkOrder b)
    (psStretchOrder u <|> psStretchOrder b)
    (psPunctuationWidth u <|> psPunctuationWidth b)
    (psNextStyle u <|> psNextStyle b)
    (psInitialStyle u <|> psInitialStyle b)
    (psOpeningIndent u <|> psOpeningIndent b)
    (psNumberTitleSeparator u <|> psNumberTitleSeparator b)
    (psLineNumberInterval u <|> psLineNumberInterval b)
    (psTitleFormat u <|> psTitleFormat b)
    (psDropLines u <|> psDropLines b)
    (psDropGap u <|> psDropGap b)
    (psFitCharacters u <|> psFitCharacters b)

{- | The parent of a paragraph style: body and code have none (golem-driver
ADR 0017), the others are based on body by default.
-}
paraParent :: Text -> ParaStyleDef -> Maybe Text
paraParent n d = if n `elem` ["body", "code"] then Nothing else Just (fromMaybe "body" (psBasedOn d))

-- | A chain of definitions from a name to its root; stops at a missing name or a cycle.
chainOf :: (Text -> a -> Maybe Text) -> Map Text a -> Text -> [a]
chainOf parent styles = go []
  where
    go seen name
      | name `elem` seen = []
      | otherwise = case Map.lookup name styles of
          Nothing -> []
          Just d -> d : maybe [] (go (name : seen)) (parent name d)

{- | A character style with its based-on chain resolved; an unknown name is
'Nothing'. Keys no style of the chain sets stay 'Nothing' (the outer look).
-}
charStyle :: Style -> Text -> Maybe CharStyleDef
charStyle style name = case chainOf (const csBasedOn) (stCharStyles style) name of
  [] -> Nothing
  chain@(d : _) -> Just (foldr1 overChar chain) {csBasedOn = csBasedOn d}

{- | The features of a character style through its based-on chain, root
first (docs/adr/0268); none for an unknown name.
-}
charFeatures :: Style -> Text -> [Feature]
charFeatures style = maybe [] csFeatures . charStyle style

-- | The features of a paragraph style through its based-on chain, root first (docs/adr/0268).
paraFeatures :: Style -> Maybe Text -> [Feature]
paraFeatures style = maybe [] psFeatures . paraStyle style

{- | The definition of style.toml that decided the size of a character
(golem-cli ADR 0008): the definition that writes @size@ (or @mark-size@,
@font-size@), not the one applied, so that one fix fixes every character
of the group.
-}
data SizeSource
  = -- | @[paragraph-styles.<name>]@ @size@, built-in styles included
    SourceParagraphStyle !Text
  | -- | @[character-styles.<name>]@ @size@, regex styles included
    SourceCharacterStyle !Text
  | -- | @[headings.<level>]@ @size@
    SourceHeading !Int
  | -- | @[notes]@ @mark-size@
    SourceNoteMark
  | -- | @[page.grid]@ @font-size@: no definition writes a size
    SourceGrid
  | -- | @[hidden-folio]@ @size@
    SourceHiddenFolio
  deriving stock (Eq, Ord, Show)

{- | The paragraph style of a based-on chain that writes @size@ (Nothing is
body); the grid when none of the chain does.
-}
paraSizeSource :: Style -> Maybe Text -> SizeSource
paraSizeSource style mname =
  maybe SourceGrid SourceParagraphStyle (firstWriting (namedChainOf paraParent (stParaStyles style) (fromMaybe "body" mname)))
  where
    firstWriting chain = case [n | (n, d) <- chain, isJust (psSize d)] of
      (n : _) -> Just n
      [] -> Nothing

-- | The character style of a based-on chain that writes @size@, if any.
charSizeSource :: Style -> Text -> Maybe Text
charSizeSource style name = case [n | (n, d) <- namedChainOf (const csBasedOn) (stCharStyles style) name, isJust (csSize d)] of
  (n : _) -> Just n
  [] -> Nothing

-- | 'chainOf' with the name of each definition.
namedChainOf :: (Text -> a -> Maybe Text) -> Map Text a -> Text -> [(Text, a)]
namedChainOf parent styles = go []
  where
    go seen name
      | name `elem` seen = []
      | otherwise = case Map.lookup name styles of
          Nothing -> []
          Just d -> (name, d) : maybe [] (go (name : seen)) (parent name d)

-- | The key of style.toml of a size source, as a path: @paragraph-styles.a.size@.
sizeSourcePath :: SizeSource -> Text
sizeSourcePath = \case
  SourceParagraphStyle n -> "paragraph-styles." <> n <> ".size"
  SourceCharacterStyle n -> "character-styles." <> n <> ".size"
  SourceHeading l -> "headings." <> T.pack (show l) <> ".size"
  SourceNoteMark -> "notes.mark-size"
  SourceGrid -> "page.grid.font-size"
  SourceHiddenFolio -> "hidden-folio.size"

-- | A size source as messages name it: @段落スタイル a の size@.
sizeSourceText :: SizeSource -> Text
sizeSourceText = \case
  SourceParagraphStyle n -> "段落スタイル " <> n <> " の size"
  SourceCharacterStyle n -> "文字スタイル " <> n <> " の size"
  SourceHeading l -> "[headings." <> T.pack (show l) <> "] の size"
  SourceNoteMark -> "[notes] の mark-size"
  SourceGrid -> "[page.grid] の font-size"
  SourceHiddenFolio -> "[hidden-folio] の size"

{- | A paragraph style with its based-on chain resolved (Nothing is body);
an unknown name is 'Nothing'. Every key but the font and the size has a
value; based-on is the style's parent.
-}
paraStyle :: Style -> Maybe Text -> Maybe ParaStyleDef
paraStyle style mname =
  let name = fromMaybe "body" mname
   in case chainOf paraParent (stParaStyles style) name of
        [] -> Nothing
        chain@(d : _) -> Just (foldr overPara bodyDefaults chain) {psBasedOn = paraParent name d}

{- | The rules before and after the paragraphs of a style, resolved
through based-on (golem-driver ADR 0027).
-}
paraRules :: Style -> Maybe Text -> (Maybe RuleSpec, Maybe RuleSpec)
paraRules style name = case paraStyle style name of
  Just d -> (join (psRuleBefore d), join (psRuleAfter d))
  Nothing -> (Nothing, Nothing)

-- | Whether each paragraph style keeps its lines, resolved (docs/adr ADR 0005).
paraLineBreaks :: Style -> Map Text LineBreaks
paraLineBreaks style =
  Map.fromList [(n, fromMaybe JoinLines (psLineBreaks d)) | n <- Map.keys (stParaStyles style), Just d <- [paraStyle style (Just n)]]

-- | Style names are used as HTML classes: [a-z][a-z0-9-]*.
validStyleName :: Text -> Bool
validStyleName n = case T.uncons n of
  Just (c, rest) -> isAsciiLower c && T.all (\x -> isAsciiLower x || isDigit x || x == '-') rest
  Nothing -> False

data HeadingBlockAlign = HeadingStart | HeadingCenter | HeadingEnd
  deriving stock (Eq, Show)

headingBlockAlignValues :: [(Text, HeadingBlockAlign)]
headingBlockAlignValues = [("start", HeadingStart), ("center", HeadingCenter), ("end", HeadingEnd)]

data HeadingStyle = HeadingStyle
  { hsFont :: !(Maybe Text),
    hsSize :: !(Maybe Dim),
    hsNumber :: !(Maybe Text),
    hsRectoBreak :: !Bool,
    -- | the least grid lines the heading takes (golem-driver ADR 0032)
    hsLines :: !(Maybe Natural),
    -- | the rules before and after the heading (golem-driver ADR 0027)
    hsRuleBefore :: !(Maybe RuleSpec),
    hsRuleAfter :: !(Maybe RuleSpec),
    hsBlockAlign :: !HeadingBlockAlign,
    -- | the string between the number and the title of a heading (Golem ADR 0372)
    hsNumberTitleSeparator :: !(Maybe Text),
    -- | the format of a numbered heading (root ADR 0463)
    hsTitleFormat :: !(Maybe [TitleFormatPart]),
    -- | The paragraph style supplying the allowed heading keys (root ADR 0468).
    hsParagraphStyle :: !(Maybe Text)
  }
  deriving stock (Eq, Show)

-- | A heading's valid paragraph style; a missing reference falls back (root ADR 0468).
headingParaName :: Style -> Int -> Maybe Text
headingParaName style level = do
  h <- Map.lookup level (stHeadings style)
  name <- hsParagraphStyle h
  if Map.member name (stParaStyles style) then Just name else Nothing

-- | Only the paragraph keys a heading may use (root ADR 0468).
headingParaStyle :: Style -> Int -> Maybe ParaStyleDef
headingParaStyle style level = do
  name <- headingParaName style level
  d <- paraStyle style (Just name)
  pure
    noParaDef
      { psLinePitch = psLinePitch d,
        psNextStyle = psNextStyle d,
        psInitialStyle = psInitialStyle d,
        psAlign = psAlign d,
        psFeatures = psFeatures d,
        psFitCharacters = psFitCharacters d
      }

-- | The physical unit that retains book parts (root ADR 0377 and 0401).
data KeepParts = KeepColumn | KeepPage | KeepSpread
  deriving stock (Eq, Ord, Show)

data Composition = Composition
  { compKinsokuStrict :: !Bool,
    compHanging :: !Bool,
    -- | [composition.ruby] (golem-layout ADR 0009)
    compRuby :: !RubyStyleDef,
    compKenten :: !Text,
    compPretolerance :: !Int,
    compTolerance :: !Int,
    compEmergencyStretch :: !Dim,
    compProtrusion :: !Bool,
    compExpansion :: !(Maybe (Int, Int)),
    -- | the penalty of a break after an explicit hyphen (golem-layout ADR 0008)
    compExplicitHyphenPenalty :: !Int,
    -- | the penalty of a break between an Arabic digit and the kana or kanji after it; 10000 none (docs/adr/0275)
    compNumberUnitPenalty :: !Int,
    {- | [composition.hyphenation-exceptions] (docs/adr ADR 0272): the words
    of each language tag as written, hyphens where they may break
    -} compHyphenationExceptions :: !(Map Text [Text]),
    compKeepParts :: !KeepParts
  }
  deriving stock (Eq, Show)

-- | The placement of ruby (golem-layout ADR 0009).
data RubyStyleDef = RubyStyleDef
  { -- | "center" | "start"
    rdMonoAlign :: !Text,
    -- | "1:2:1" | "0:1:0" | "center" | "start"
    rdGroupAlign :: !Text,
    -- | "1:2:1" | "0:1:0" | "center"
    rdBaseSpacing :: !Text,
    rdOverhang :: !Dim,
    -- | "kana" | "none"
    rdOverhangOnto :: !Text,
    rdReadingStyle :: !(Maybe Text)
  }
  deriving stock (Eq, Show)

-- | JLReq's usual setting.
defaultRubyStyleDef :: RubyStyleDef
defaultRubyStyleDef = RubyStyleDef "center" "1:2:1" "1:2:1" (Zw (1 % 2)) "kana" Nothing

{- | [sidenotes]: the sidenote column and the marker. The font and the size
are the paragraph style sidenote's (golem-driver ADR 0011).
-}
data SidenoteStyle = SidenoteStyle
  { snWidth :: !Dim,
    snGap :: !Dim,
    snMarker :: !Text,
    -- | the character style of the symbol marker ※ in the text (docs/adr/0371)
    snMarkerStyle :: !(Maybe Text),
    snSide :: !Text
  }
  deriving stock (Eq, Show)

{- | [index] (docs/adr ADR 0025): the columns of the index and their gap.
Without columns, the index is set in the columns of the page; without
column-gap, the gap is the column-gap of [page.grid].
-}
data IndexStyle = IndexStyle
  { ixColumns :: !(Maybe Natural),
    ixColumnGap :: !(Maybe Dim),
    -- | where the value of columns starts in style.toml, for G07044
    ixColumnsAt :: !Int,
    -- | section-headings: whether the index has its headings (docs/adr/0265)
    ixSectionHeadings :: !Bool
  }
  deriving stock (Eq, Show)

-- | Whether the index of a style has its section headings, true without [index] (docs/adr/0265).
indexSectionHeadings :: Style -> Bool
indexSectionHeadings = maybe True ixSectionHeadings . stIndex

-- | The pages that get a hidden folio (golem-driver ADR 0021).
data HiddenFolioPages = HiddenUnnumbered | HiddenAll
  deriving stock (Eq, Show)

{- | [hidden-folio] (golem-driver ADR 0021): the page number in the gutter
of a PDF with crop marks.
-}
data HiddenFolio = HiddenFolio
  { hfEnabled :: !Bool,
    hfPages :: !HiddenFolioPages,
    -- | the size of the digits, absolute
    hfSize :: !Dim,
    -- | from the trim line of the gutter to the centre line of the column, absolute
    hfGutter :: !Dim,
    -- | whether gutter was written: G03029 is at gutter, or at size without it (golem-driver ADR 0041)
    hfGutterWritten :: !Bool,
    hfCharacterStyle :: !(Maybe Text),
    hfSizeWritten :: !Bool
  }
  deriving stock (Eq, Show)

-- | Without [hidden-folio]: enabled, on the pages without a folio, 6pt, 1.5mm.
defaultHiddenFolio :: HiddenFolio
defaultHiddenFolio = HiddenFolio True HiddenUnnumbered (Abs (L.toSp L.Pt 6)) (Abs (mmToSp (3 % 2))) False Nothing False

{- | Every error of reading [hidden-folio] is G03006: a dimension in zw, of
0 or less or unreadable, a value of pages outside the table and an
unknown key (golem-driver ADR 0021). A gutter less than half the size is
G03029, a check after reading ('hiddenFolioChecks', golem-driver ADR 0041).
-}
instance FromValue HiddenFolio where
  fromValue = parseTableFromValue $ do
    let d = defaultHiddenFolio
    enabled <- fromMaybe (hfEnabled d) <$> optKey "enabled"
    pages <-
      optKeyOf
        "pages"
        ( withValue $ \l v ->
            maybe
              (failAt l ("[hidden-folio] の pages に使えない値です: " <> T.unpack v <> "（" <> T.unpack (T.intercalate ", " (map fst hiddenFolioPagesValues)) <> " のどれか）"))
              pure
              (lookup v hiddenFolioPagesValues)
        )
    let len k = optKeyOf k $ \v -> case v of
          Text' l t ->
            (l,) <$> case parseDim t of
              Just (Abs x) | x > 0 -> pure (Abs x)
              Just (Abs _) -> failAt l ("[hidden-folio] の " <> T.unpack k <> " は 0 より大きい寸法です: " <> T.unpack t)
              -- not relative to the size of the type, as the page size (golem-driver ADR 0021)
              Just (Zw _) -> failAt l ("[hidden-folio] の " <> T.unpack k <> " には zw を使えません")
              Nothing -> failAt l ("[hidden-folio] の " <> T.unpack k <> " の長さの書き方が不正です: " <> T.unpack t)
          _ -> failAt (valueAnn v) ("[hidden-folio] の " <> T.unpack k <> " は文字列で書きます")
    character <- optKey "character-style"
    sizeAt <- len "size"
    gutterAt <- len "gutter"
    let size = maybe (hfSize d) snd sizeAt
        gutter = maybe (hfGutter d) snd gutterAt
    pure (HiddenFolio enabled (fromMaybe (hfPages d) pages) size gutter (isJust gutterAt) character (isJust sizeAt))

{- | G03029 (golem-driver ADR 0041): the column of digits, half the size on
each side of its centre line, crosses the trim line of the gutter when
the gutter is less than half the size. Half the size stands for half the
advance of a digit, which the font decides and style.toml does not know.
The path of the value to fix (gutter, or size when gutter is not
written), the message with the values in mm, and the facts in sp.
-}
effectiveHiddenFolio :: Style -> HiddenFolio
effectiveHiddenFolio style
  | hfSizeWritten hf = hf
  | otherwise = hf {hfSize = maybe (hfSize hf) (Abs . dimToSp base) styledSize}
  where
    hf = stHiddenFolio style
    base = dimToSp (L.toSp L.Pt 10) (hfSize defaultHiddenFolio)
    styledSize = hfCharacterStyle hf >>= charStyle style >>= csSize

hiddenFolioChecks :: HiddenFolio -> [([Scope], Text, [(Text, Fact)])]
hiddenFolioChecks hf = case (hfSize hf, hfGutter hf) of
  (Abs size, Abs gutter)
    | 2 * gutter < size ->
        let -- the fewest hundredths of a mm whose sp, doubled, reach the size
            minGutter = until (\k -> 2 * mmToSp (k % 100) >= size) (+ 1) (max 0 (floor (spToMm size * 50) - 1))
            -- the most hundredths of a mm whose sp is within twice the gutter
            maxSize = until (\k -> k <= 0 || mmToSp (k % 100) <= 2 * gutter) (subtract 1) (ceiling (spToMm (2 * gutter) * 100) + 1)
            path = map ScopeKey ["hidden-folio", if hfGutterWritten hf then "gutter" else "size"]
            message =
              "[hidden-folio] の gutter（"
                <> mmText gutter
                <> "）が size（"
                <> mmText size
                <> "）の半分（"
                <> L.mmRationalText (spToMm size / 2)
                <> "）より小さいため、隠しノンブルの数字が仕上がりの線を越えます（gutter を "
                <> hundredthsText minGutter
                <> " 以上にするか、size を "
                <> hundredthsText maxSize
                <> " 以下にします）"
         in [(path, message, [("gutter", FactInt (unSp gutter)), ("size", FactInt (unSp size)), ("min-gutter", FactInt (unSp (mmToSp (minGutter % 100)))), ("max-size", FactInt (unSp (mmToSp (maxSize % 100))))])]
  _ -> []
  where
    spToMm = L.fromSp L.Mm
    -- mm to two decimals, half to even (docs/adr ADR 0103)
    mmText = L.mmText
    -- hundredths of a mm, which come back from sp unrounded
    hundredthsText k = L.mmText (L.toSp L.Mm (k % 100))

-- | How a heading is shown in a running head (golem-driver ADR 0014, 0022).
data HeadForm = HeadShort | HeadNumbered | HeadNumber
  deriving stock (Eq, Show)

-- | Which heading of a page a running head takes: the first or the last.
data HeadPick = PickFirst | PickLast
  deriving stock (Eq, Show)

-- | What a slot of a running head format refers to (golem-driver ADR 0022).
data RunningRef
  = -- | a heading of a level
    RefHeading !Int !HeadForm !HeadPick
  | -- | a key of [metadata]: title, title_reading and so on
    RefMeta !Text
  | -- | a variable of the page's file, with its namespace when imported
    RefVar ![Text]
  | -- | a variable of [vars] of manifest.toml, by its path in the tables (docs/adr/0185)
    RefProjectVar ![Text]
  deriving stock (Eq, Show)

-- | A piece of a line of a running head: text, or a slot (True with @?@).
data RunningPart
  = PartText !Text
  | PartRef !RunningRef !Bool
  deriving stock (Eq, Show)

{- | What a running head shows: lines, from the head to the foot of the
page, or nothing. The vocabulary of golem-driver ADR 0014 is read into
lines (golem-driver ADR 0022).
-}
data RunningContent
  = RunningLines !(NonEmpty [RunningPart])
  | RunningNone
  deriving stock (Eq, Show)

-- | The slots of a running head, with whether each has @?@.
runningRefs :: RunningContent -> [(RunningRef, Bool)]
runningRefs = \case
  RunningLines ls -> [(r, q) | l <- toList ls, PartRef r q <- l]
  RunningNone -> []

-- | The running head of a master page: its position and the contents of odd and even pages.
data RunningHeadDef = RunningHeadDef
  { rhPosition :: !Text,
    rhOdd :: !RunningContent,
    rhEven :: !RunningContent,
    rhCharacterStyle :: !(Maybe Text)
  }
  deriving stock (Eq, Show)

data MasterDef = MasterDef
  { mdRunningHead :: !(Maybe RunningHeadDef),
    mdFolio :: !(Maybe (Text, Text)), -- position, format
    mdFolioCharacterStyle :: !(Maybe Text),
    -- | the text frames the master page puts on its pages, in the order written (root ADR 0438)
    mdFrames :: ![Text]
  }
  deriving stock (Eq, Show)

{- | Where the x of a text frame is measured from (root ADR 0438): the left
edge of the trimmed page, the edge at the spine (towards the fore-edge)
or the fore-edge (towards the spine). The last two mirror the frame on
the left and right pages.
-}
data FrameXFrom = FromLeft | FromInside | FromOutside
  deriving stock (Eq, Show)

-- | How the body goes with a text frame (root ADR 0438): over it, or shortened around its bounding rectangle.
data FrameWrap = FrameWrapNone | FrameWrapAround
  deriving stock (Eq, Show)

{- | A text frame of @[frames.<name>]@ (root ADR 0438): its rectangle (x, y,
width and height) or its path, as written; the origin is the top of the
trimmed page, y going down. The checks of the style make sure a frame
has exactly one of the two ('frameShape').
-}
data FrameDef = FrameDef
  { frX :: !(Maybe Dim),
    frY :: !(Maybe Dim),
    frWidth :: !(Maybe Dim),
    frHeight :: !(Maybe Dim),
    -- | the path in sp, its y going down from the top of the trimmed page
    frPath :: !(Maybe Path),
    frXFrom :: !FrameXFrom,
    frParagraphStyle :: !(Maybe Text),
    -- | horizontal or vertical; Nothing is that of [page]
    frWritingMode :: !(Maybe Text),
    frWrap :: !FrameWrap,
    -- | the text of a frame a master page puts (no expression)
    frText :: !(Maybe Text)
  }
  deriving stock (Eq, Show)

{- | An outline of @[outlines.<name>]@ (root ADR 0464): its path in the
coordinates of the image of a figure, of no unit, or why it cannot be
read. The checks of the style put out G03300 for one that cannot be read
or is not closed ('outlineChecks').
-}
newtype OutlineDef = OutlineDef {olPath :: Either Text Path}
  deriving stock (Eq, Show)

-- | The path of an outline that can be read and is closed, the only kind a figure wraps along.
outlinePath :: OutlineDef -> Maybe Path
outlinePath o = case olPath o of
  Right p | Nothing <- outlineProblem p -> Just p
  _ -> Nothing

-- | Why a path read is no outline: it has no subpath, or a subpath of it is not closed.
outlineProblem :: Path -> Maybe Text
outlineProblem p
  | null (pathSubPaths p) = Just "パスが空です"
  | not (all subClosed (pathSubPaths p)) = Just "閉じていない部分パスがあります。部分パスを Z で閉じます"
  | otherwise = Nothing

instance FromValue OutlineDef where
  fromValue = parseTableFromValue $ do
    path <- optKeyOf "path" $ \case
      Text' _ t -> pure (either (Left . pdeReason) Right (readOutlinePath t))
      _ -> pure (Left "パスは文字列で書きます")
    pure (OutlineDef (fromMaybe (Left "path がありません") path))

-- | The shape of a text frame: its rectangle (x, y, width, height) or its path.
data FrameShape = FrameRect !Dim !Dim !Dim !Dim | FramePath !Path
  deriving stock (Eq, Show)

-- | The shape of a frame that has exactly one: all four keys of the rectangle, or a path.
frameShape :: FrameDef -> Maybe FrameShape
frameShape f = case (frX f, frY f, frWidth f, frHeight f, frPath f) of
  (Just x, Just y, Just w, Just h, Nothing) -> Just (FrameRect x y w h)
  (Nothing, Nothing, Nothing, Nothing, Just p) -> Just (FramePath p)
  _ -> Nothing

{- | [lists] (golem-driver ADR 0013): the bullet and the number format of
each depth, and the gap between a marker and the text. Without bullets,
the default of the output is used (golem-driver ADR 0044); without
numbers, the default of the writing mode.
-}
data ListStyle = ListStyle
  { lsBullets :: !(Maybe (NonEmpty Text)),
    lsNumbers :: !(Maybe (NonEmpty NumberFormat)),
    lsGap :: !(Maybe Dim),
    lsMarkerStyle :: !(Maybe Text)
  }
  deriving stock (Eq, Show)

-- | No [lists]: the bullet of the output, the numbers and the gap of the writing mode.
defaultListStyle :: ListStyle
defaultListStyle = ListStyle Nothing Nothing Nothing Nothing

{- | The bullets of [lists] by depth in PDF, HTML and EPUB: those written,
or • without bullets (golem-driver ADR 0044).
-}
listBullets :: ListStyle -> NonEmpty Text
listBullets = bulletsOr "•"

-- | The bullets of [lists] by depth in plain text: those written, or ・ without bullets (golem-driver ADR 0044).
textBullets :: ListStyle -> NonEmpty Text
textBullets = bulletsOr "・"

bulletsOr :: Text -> ListStyle -> NonEmpty Text
bulletsOr def = fromMaybe (pure def) . lsBullets

{- | A content value of a running head: @heading.<l>.short@,
@heading.<l>.numbered@ (either with @.last@), @title@ or @none@
(golem-driver ADR 0014), as a format of one line (golem-driver ADR 0022).
-}
parseRunningContent :: Text -> Maybe RunningContent
parseRunningContent = \case
  "title" -> Just (oneRef (RefMeta "title"))
  "none" -> Just RunningNone
  t -> case T.splitOn "." t of
    ["heading", l, f] | f /= "number" -> oneRef <$> headingRef l f PickFirst
    ["heading", l, f, "last"] | f /= "number" -> oneRef <$> headingRef l f PickLast
    _ -> Nothing
  where
    oneRef r = RunningLines ([PartRef r False] :| [])

-- | @heading.<l>.<form>@ of a level of 1 to 6 (docs/adr/0188).
headingRef :: Text -> Text -> HeadPick -> Maybe RunningRef
headingRef l f pick = do
  level <- if not (T.null l) && T.all isDigit l then Just (read (T.unpack l)) else Nothing
  form <- case f of
    "short" -> Just HeadShort
    "numbered" -> Just HeadNumbered
    "number" -> Just HeadNumber
    _ -> Nothing
  if level >= 1 && level <= 6 then Just (RefHeading level form pick) else Nothing

-- | The keys of [metadata] a running head can show (golem-driver ADR 0022).
runningMetaKeys :: [Text]
runningMetaKeys = ["title", "title_reading", "edition", "publisher", "date", "language", "id"]

{- | One line of a running head format (golem-driver ADR 0022): text and
slots in braces, escapes for braces (docs/adr/0177); @{{@ and @}}@ are
read as braces, and style.toml reports them as G03252 (ADR 0344). 'Left' is the reason of
G03014.
-}
parseRunningFormat :: Text -> Either Text [RunningPart]
parseRunningFormat = fmap fst . parseRunningFormatLegacy

-- | 'parseRunningFormat' with the retired forms the line uses (G03252, ADR 0344).
parseRunningFormatLegacy :: Text -> Either Text ([RunningPart], [Legacy])
parseRunningFormatLegacy t0
  | T.null t0 = Left "空の行があります"
  | T.any (== '\n') t0 = Left "行の中に改行があります。行は配列の要素で分けてください"
  | otherwise = do
      (ps, legacy) <- Bifunctor.first formatReason (parseFormat DoubledToo (bimap unknownSlot TextSlot . slot) t0)
      pure (merge [part p | p <- ps], legacy)
  where
    part = \case
      PLit t -> PartText t
      PText r -> r
      PNumber r _ -> r
    slot name0 =
      let (name, optional) = maybe (name0, False) (,True) (T.stripSuffix "?" name0)
          unknown = Left ("未知の差し込みです: {" <> name0 <> "}")
          slotRef r = Right (PartRef r optional)
       in case T.splitOn "." name of
            ["heading", l, f] -> maybe unknown slotRef (headingRef l f PickFirst)
            ["heading", l, f, "last"] -> maybe unknown slotRef (headingRef l f PickLast)
            ["meta", "creators"] -> Left "meta.creators は配列なので、柱に書けません。@set で文字列の変数を作ってください"
            ["meta", k] | k `elem` runningMetaKeys -> slotRef (RefMeta k)
            ("set" : ns@(_ : _)) | length ns <= 2 && all varName ns -> slotRef (RefVar ns)
            -- a variable of [vars], in its tables too (docs/adr/0185)
            ("vars" : ns@(_ : _)) | all varName ns -> slotRef (RefProjectVar ns)
            _ -> unknown
    varName n = case T.uncons n of
      Just (c, r) -> (isAsciiLetter c || c == '_') && T.all (\x -> isAsciiLetter x || isDigit x || x == '_') r
      Nothing -> False
    isAsciiLetter c = isAsciiLower c || isAsciiUpper c
    merge = \case
      PartText a : PartText b : r -> merge (PartText (a <> b) : r)
      x : r -> x : merge r
      [] -> []

{- | The lines of the running head formats of style.toml, where they are
written (docs/adr/0185): the master page, the span of the string and the
slots of the line. Style keeps no positions; this reads the text again.
A line that is not a format is left out: G03014 reports it.
-}
runningFormatSites :: FileId -> Text -> [(Text, SrcSpan, [(RunningRef, Bool)])]
runningFormatSites fid src = case readTomlTable src of
  Nothing -> []
  Just (MkTable top) ->
    [ (name, positionSpan fid src (Just pos), [(r, q) | PartRef r q <- parts])
    | Just (_, Table' _ (MkTable masters)) <- [Map.lookup "masters" top],
      (name, (_, Table' _ (MkTable master))) <- Map.toList masters,
      Just (_, Table' _ (MkTable rh)) <- [Map.lookup "running-head" master],
      key <- ["content", "even", "odd"],
      Just (_, List' _ xs) <- [Map.lookup key rh],
      Text' pos t <- xs,
      Right parts <- [parseRunningFormat t]
    ]

{- | A piece of a title format (root ADR 0463) as written: a piece the
outputs set, or a slot of [metadata], [vars] or a variable of the file of
the heading or the caption (True with @?@), which the evaluation replaces
by its text.
-}
data TitleFormatPart
  = FormatPiece !TitlePiece
  | FormatRef !RunningRef !Bool
  deriving stock (Eq, Show)

{- | A title format (root ADR 0463): text, the escapes and the slots
@{number}@, @{title}@, @{separator}@, @{meta.<key>}@, @{set.<name>}@,
@{set.<namespace>.<name>}@ and @{vars.<name>}@, each with @?@ at the end
of its name or not. @{{@ and @}}@ are no braces. 'Left' is the reason of
G03296: the first error read from the front.
-}
parseTitleFormat :: Text -> Either Text [TitleFormatPart]
parseTitleFormat t
  | T.any (== '\n') t = Left "改行があります"
  | otherwise = Bifunctor.bimap formatReason (merge . map part . fst) (parseFormat EscapesOnly (bimap unknownSlot TextSlot . slot) t)
  where
    part = \case
      PLit x -> FormatPiece (TitleText x)
      PText p -> p
      PNumber p _ -> p
    slot name0 =
      let (name, optional) = maybe (name0, False) (,True) (T.stripSuffix "?" name0)
          unknown = Left ("未知の差し込みです: {" <> name0 <> "}")
          slotRef r = Right (FormatRef r optional)
       in case T.splitOn "." name of
            ["number"] -> Right (FormatPiece TitleNumber)
            ["title"] -> Right (FormatPiece TitleTitle)
            ["separator"] -> Right (FormatPiece TitleSeparator)
            ["meta", "creators"] -> Left "meta.creators は配列なので、題の書式に書けません。@set で文字列の変数を作ってください"
            ["meta", k] | k `elem` runningMetaKeys -> slotRef (RefMeta k)
            ("set" : ns@(_ : _)) | length ns <= 2 && all varName ns -> slotRef (RefVar ns)
            ("vars" : ns@(_ : _)) | all varName ns -> slotRef (RefProjectVar ns)
            _ -> unknown
    varName n = case T.uncons n of
      Just (c, r) -> (isAsciiLetter c || c == '_') && T.all (\x -> isAsciiLetter x || isDigit x || x == '_') r
      Nothing -> False
    isAsciiLetter c = isAsciiLower c || isAsciiUpper c
    merge = \case
      FormatPiece (TitleText a) : FormatPiece (TitleText b) : r -> merge (FormatPiece (TitleText (a <> b)) : r)
      x : r -> x : merge r
      [] -> []

-- | The value of title-format (root ADR 0463): a format, or G03296 at the value; not a string is G03006.
titleFormatOf :: Value' l -> Matcher l [TitleFormatPart]
titleFormatOf v = fromValue v >>= \t -> either (\reason -> failAtCode (valueAnn v) "G03296" (T.unpack ("title-format を書式として読めません: " <> reason))) pure (parseTitleFormat t)

{- | The title formats of style.toml, where they are written (root ADR
0463): the span of each string of title-format in [headings.<l>] and in
the paragraph styles, and its slots of [metadata], [vars] and variables, in
order, with whether each has @?@. A value that is no format is left out:
G03296 reports it.
-}
titleFormatSites :: FileId -> Text -> [(SrcSpan, [(RunningRef, Bool)])]
titleFormatSites fid src = case readTomlTable src of
  Nothing -> []
  Just (MkTable top) ->
    [ (positionSpan fid src (Just pos), [(r, q) | FormatRef r q <- parts])
    | kind <- ["headings", "paragraph-styles"],
      Just (_, Table' _ (MkTable styles)) <- [Map.lookup kind top],
      (_, (_, Table' _ (MkTable st))) <- Map.toList styles,
      Just (_, Text' pos t) <- [Map.lookup "title-format" st],
      Right parts <- [parseTitleFormat t]
    ]

{- | A rule of style.toml (golem-driver ADR 0024): the same keys and
checks wherever a rule is written; the user decides whether the length
is required, how the spaces are measured and the size zw is resolved by.
The colour and the line style are the same for every user (golem-driver
ADR 0028).
-}
data RuleSpec = RuleSpec
  { -- | length, greater than 0
    rsLength :: !(Maybe Dim),
    -- | weight in sp, greater than 0; 0.3pt by default
    rsWeight :: !Sp,
    -- | the space before the rule (above it, right of it in vertical text), not negative
    rsSpaceBefore :: !(Maybe Dim),
    -- | the space after the rule (below it, left of it in vertical text), not negative
    rsSpaceAfter :: !(Maybe Dim),
    -- | the swatch of the rule; none draws it without setting a colour
    rsColor :: !(Maybe Text),
    -- | the line style, its lengths resolved from the weight
    rsStyle :: !RuleStyle,
    {- | from the start of the line of the column to the start of the rule;
    negative out of the column (golem-driver ADR 0027), paragraph and
    heading rules only
    -} rsStartIndent :: !Dim,
    -- | from the end of the rule to the end of the line of the column
    rsEndIndent :: !(Maybe Dim),
    -- | whether a rule at the edge of a column stays in it
    rsKeepInColumn :: !Bool
  }
  deriving stock (Eq, Show)

{- | An underline or a strikethrough of a character style (docs/adr/0270):
the keys of a rule spec that draw the line, with zw (the size of the
character the line belongs to) in the weight, the dash and the gap, and
the offset from the face of the characters.
-}
data DecorationSpec = DecorationSpec
  { -- | greater than 0; 0.05zw by default
    dsWeight :: !Dim,
    -- | from the face; 0 by default
    dsOffset :: !Dim,
    -- | the name of the line style and the proportions of the styles of several lines
    dsStyle :: !(Text, Maybe [Int]),
    dsDash :: !(Maybe Dim),
    dsGap :: !(Maybe Dim),
    -- | the swatch; none is the colour of the characters
    dsColor :: !(Maybe Text),
    -- | the side of a vertical underline (root ADR 0380)
    dsSide :: !Text
  }
  deriving stock (Eq, Show)

-- | The line of true and of an empty table: 0.05zw, at the face, solid, the colour of the characters.
defaultDecoration :: DecorationSpec
defaultDecoration = DecorationSpec (Zw (1 % 20)) (Abs 0) ("solid", Nothing) Nothing Nothing Nothing "right"

{- | The weight and the line style of a decoration at a size, its lengths
in sp: the defaults of the dash and the gap are those of a rule of the
weight (golem-driver ADR 0028).
-}
decorationStyle :: Sp -> DecorationSpec -> (Sp, RuleStyle)
decorationStyle size d =
  let w = dimToSp size (dsWeight d)
      len = fmap (dimToSp size)
   in (w, lineStyle w (dsStyle d) (len (dsDash d)) (len (dsGap d)))

-- | The line style of a name with its dash and gap, the defaults from the weight (golem-driver ADR 0028).
lineStyle :: Sp -> (Text, Maybe [Int]) -> Maybe Sp -> Maybe Sp -> RuleStyle
lineStyle w (name, multi) dash gap = case multi of
  Just ratios -> RuleMulti ratios
  Nothing -> case name of
    "dashed" -> RuleDashed (fromMaybe (3 * w) dash) (fromMaybe (2 * w) gap)
    "dotted" -> RuleDotted (fromMaybe (2 * w) gap)
    "japanese-dots" -> RuleJapaneseDots (fromMaybe w gap)
    "wavy" -> RuleWavy
    _ -> RuleSolid

-- | The line style of a rule (golem-driver ADR 0028); lengths in sp.
data RuleStyle
  = RuleSolid
  | -- | the proportions, line, gap, line, ... from the before side
    RuleMulti ![Int]
  | -- | dash, gap
    RuleDashed !Sp !Sp
  | -- | gap
    RuleDotted !Sp
  | -- | gap
    RuleJapaneseDots !Sp
  | RuleWavy
  deriving stock (Eq, Ord, Show)

{- | The values of the key style and the proportions of the styles of
several lines (golem-driver ADR 0028), in the order of the table of the ADR.
-}
ruleStyleNames :: [(Text, Maybe [Int])]
ruleStyleNames =
  [ ("solid", Nothing),
    ("thin-thin", Just [1, 1, 1]),
    ("thick-thick", Just [2, 1, 2]),
    ("thick-thin", Just [2, 1, 1]),
    ("thin-thick", Just [1, 1, 2]),
    ("thick-thin-thick", Just [2, 1, 1, 1, 2]),
    ("thin-thick-thin", Just [1, 1, 2, 1, 1]),
    ("triple", Just [1, 1, 1, 1, 1]),
    ("dashed", Nothing),
    ("dotted", Nothing),
    ("japanese-dots", Nothing),
    ("wavy", Nothing)
  ]

{- | Reads a rule spec from its table; every error is at the value or,
for an unknown key, at the table (G03006 by the path of its user). The
swatch of color is checked by the user of the style (G03013).
-}
instance FromValue RuleSpec where
  fromValue = parseTableFromValue $ do
    len <- optKeyOf "length" $ ruleDim "length" $ \l d ->
      if positiveDim d then pure d else failAt l "罫線の length は 0 より大きい寸法です"
    LineKeys weight' color styleOf dashOf gapOf <- lineKeys False
    let weight = (\case Abs x -> x; Zw _ -> 0) <$> weight'
        space key = optKeyOf key $ ruleDim key $ \l d ->
          if negativeDim d then failAt l (T.unpack ("罫線の " <> key <> " は 0 以上の寸法です")) else pure d
    before <- space "space-before"
    after <- space "space-after"
    -- the place of a paragraph or heading rule (golem-driver ADR 0027); negative is out of the column
    let indent key = optKeyOf key $ ruleDim key (curry pure)
    startIndent <- fmap snd <$> indent "start-indent"
    endIndentAt <- indent "end-indent"
    let endIndent = snd <$> endIndentAt
    keepIn <- optKey "keep-in-column"
    case (len, endIndentAt) of
      (Just _, Just (l, _)) -> failTableAt l "罫線の length と end-indent は一緒に書けません"
      _ -> pure ()
    let w = fromMaybe defaultRuleWeight weight
        abs' = fmap (\case Abs x -> x; Zw _ -> 0)
        style = lineStyle w styleOf (abs' dashOf) (abs' gapOf)
    pure (RuleSpec len w before after color style (fromMaybe (Zw 0) startIndent) endIndent (fromMaybe True keepIn))
    where
      ruleDim key check v = case v of
        Integer' l 0 -> check l (Abs 0)
        Text' l t -> maybe (failAt l (T.unpack ("罫線の " <> key <> " を寸法として読めません: " <> t))) (check l) (parseSignedDim t)
        _ -> failAt (valueAnn v) (T.unpack ("罫線の " <> key <> " は \"0.3pt\" のように文字列で書きます"))
      positiveDim = \case
        Abs x -> x > 0
        Zw r -> r > 0

-- | The keys of a rule spec and of a decoration that draw the line (golem-driver ADR 0028, docs/adr/0270).
data LineKeys = LineKeys !(Maybe Dim) !(Maybe Text) !(Text, Maybe [Int]) !(Maybe Dim) !(Maybe Dim)

{- | Reads weight, color, style, dash and gap of a rule spec, or of a
decoration when zw is allowed (docs/adr/0270): the weight, the dash and
the gap greater than 0, a dash or a gap only for the styles that use it
(golem-driver ADR 0028). One reading for both, with the same messages.
-}
lineKeys :: Bool -> ParseTable l LineKeys
lineKeys zwAllowed = do
  let positive key = optKeyOf key $ ruleDim key $ \l -> \case
        Zw r
          | not zwAllowed -> failAt l (T.unpack ("罫線の " <> key <> " には zw を使えません"))
          | r > 0 -> pure (l, Zw r)
          | otherwise -> failAt l (T.unpack ("罫線の " <> key <> " は 0 より大きい寸法です"))
        Abs x
          | x > 0 -> pure (l, Abs x)
          | otherwise -> failAt l (T.unpack ("罫線の " <> key <> " は 0 より大きい寸法です"))
  weight <- positive "weight"
  color <- optKeyOf "color" $ \case
    Text' _ t -> pure t
    v -> failAt (valueAnn v) "罫線の color はスウォッチの名前を文字列で書きます"
  styleName <- optKeyOf "style" $ \case
    Text' l t
      | Just multi <- lookup t ruleStyleNames -> pure (l, t, multi)
      | otherwise -> failAt l (T.unpack ("罫線の style に使えない値です: " <> t <> "（" <> T.intercalate ", " (map fst ruleStyleNames) <> " のどれか）"))
    v -> failAt (valueAnn v) "罫線の style は \"solid\" のように文字列で書きます"
  dash <- positive "dash"
  gap <- positive "gap"
  let name = maybe "solid" (\(_, t, _) -> t) styleName
      multi = styleName >>= \(_, _, m) -> m
      -- a key without effect on the style is an error (golem-driver ADR 0028)
      refuse key = \case
        Just (l, _) -> liftMatcher (failAt l (T.unpack ("罫線の " <> key <> " は style が " <> name <> " のときには書けません")))
        Nothing -> pure ()
  case (multi, name) of
    (Just _, _) -> refuse "dash" dash >> refuse "gap" gap
    (_, "dashed") -> pure ()
    (_, n) | n `elem` ["dotted", "japanese-dots"] -> refuse "dash" dash
    _ -> refuse "dash" dash >> refuse "gap" gap
  pure (LineKeys (snd <$> weight) color (name, multi) (snd <$> dash) (snd <$> gap))
  where
    ruleDim key check v = case v of
      Integer' l 0 -> check l (Abs 0)
      Text' l t -> maybe (failAt l (T.unpack ("罫線の " <> key <> " を寸法として読めません: " <> t))) (check l) (parseSignedDim t)
      _ -> failAt (valueAnn v) (T.unpack ("罫線の " <> key <> " は \"0.3pt\" のように文字列で書きます"))

{- | The table of an underline or a strikethrough (docs/adr/0270): the keys
of a rule spec that draw the line, zw allowed, and offset; the keys of
the length and the place of a rule are unknown keys (G03006).
-}
instance FromValue DecorationSpec where
  fromValue = parseTableFromValue $ do
    LineKeys weight color style dash gap <- lineKeys True
    offset <- optKeyOf "offset" $ \case
      Integer' _ 0 -> pure (Abs 0)
      Text' l t -> maybe (failAt l (T.unpack ("offset の長さの書き方が不正です: " <> t <> "（0.05zw や -1pt のように書きます）"))) pure (parseSignedDim t)
      v -> failAt (valueAnn v) "offset は \"0.05zw\" のように文字列で書きます"
    side <- enumKey "side" ["left", "right"]
    let d = defaultDecoration
    pure (DecorationSpec (fromMaybe (dsWeight d) weight) (fromMaybe (dsOffset d) offset) style dash gap color (fromMaybe "right" side))

-- | 0.3pt.
defaultRuleWeight :: Sp
defaultRuleWeight = L.toSp L.Pt (3 % 10)

-- | A TOML document that is one rule spec, read by its 'FromValue'; errors are G03006.
parseRuleSpec :: FileId -> Text -> Either [Diagnostic] RuleSpec
parseRuleSpec = decodeStrictBy "G03006" (const "G03006")

newtype Swatch = Swatch (Int, Int, Int, Int)
  deriving stock (Eq, Show)

-- | A project separator before layout (root ADR 0398).
data SeparatorDef
  = SeparatorBlank !Int
  | SeparatorRule !Int !Int !Text !RuleSpec
  | SeparatorText !Int !Int !Text !Text !(Maybe Text)
  | SeparatorFunction !FilePath !Text
  deriving stock (Eq, Show)

instance FromValue SeparatorDef where
  fromValue v =
    parseTableFromValue
      ( do
          kind <- optKey "kind"
          lines' <- optKey "lines"
          before <- optKey "space-before"
          after <- optKey "space-after"
          content <- optKey "text"
          characterStyleName <- optKey "character-style"
          align <- optKey "align"
          rule <- optKey "rule"
          function <- optKey "function"
          command <- optKey "command"
          let b = fromMaybe 0 before
              a = fromMaybe 0 after
              centered = fromMaybe "center" align
              noVisual = isNothing before && isNothing after && isNothing content && isNothing characterStyleName && isNothing align && isNothing rule
              noLines = isNothing lines'
              bad = failTableAt (valueAnn v) "区切りの種類に合わないキーがあります"
          case (kind :: Maybe Text, function :: Maybe Text, command :: Maybe Text) of
            (Nothing, Just path, Just cmd)
              | noLines && noVisual && not (T.null path) && ".emet" `T.isSuffixOf` path && not (T.null cmd) && either (const False) (not . null) (normalizeRelative (T.unpack path)) -> pure (SeparatorFunction (T.unpack path) cmd)
            (Just "blank", Nothing, Nothing)
              | Just n <- lines', n > 0, noVisual -> pure (SeparatorBlank n)
            (Just "rule", Nothing, Nothing)
              | noLines && isNothing content && isNothing characterStyleName && b >= 0 && a >= 0 && centered `elem` ["start", "center", "end"] ->
                  pure (SeparatorRule b a centered (fromMaybe (RuleSpec Nothing defaultRuleWeight Nothing Nothing Nothing RuleSolid (Zw 0) Nothing True) rule))
            (Just "text", Nothing, Nothing)
              | Just txt <- content,
                not (T.null txt),
                not (T.any (`elem` ['\n', '\r']) txt),
                noLines && isNothing rule && b >= 0 && a >= 0 && centered `elem` ["start", "center", "end"] ->
                  pure (SeparatorText b a centered txt characterStyleName)
            _ -> bad
      )
      v

data Style = Style
  { stPage :: !(Maybe Page),
    stLayoutValues :: !(Map Text (QuantityKind, QuantityValue)),
    stFonts :: !(Map Text FontRole),
    -- | the built-in character styles with the user's definitions over them
    stCharStyles :: !(Map Text CharStyleDef),
    -- | the built-in paragraph styles with the user's definitions over them
    stParaStyles :: !(Map Text ParaStyleDef),
    stSeparators :: !(Map Text SeparatorDef),
    stHeadings :: !(Map Int HeadingStyle),
    stComposition :: !Composition,
    stNumbersVertical :: !Text,
    -- | [numbers] ref-page: the numerals of [ref-page] in vertical text; Nothing follows vertical (docs/adr/0118)
    stNumbersRefPage :: !(Maybe Text),
    -- | [notes] placement: the foot of the page or the end of the chapter, in the PDF (golem-driver ADR 0026)
    stNotesPlacement :: !NotesPlacement,
    -- | [notes] numbering: the range over which notes are numbered (golem-driver ADR 0018)
    stNotesNumbering :: !NoteNumbering,
    -- | [notes.rule]: the rule before footnotes in the PDF, its length always there (golem-driver ADR 0024)
    stNotesRule :: !(Maybe RuleSpec),
    {- | [notes] mark-size, to be retired (docs/adr/0177): the size of the
    marks in the text in the PDF (golem-driver ADR 0025), over that of
    their character style; Nothing when it is not written
    -} stNotesMarkSize :: !(Maybe Dim),
    -- | [notes] mark-format: the text of note marks in the PDF, the number in a notation (golem-driver ADR 0025, docs/adr/0177)
    stNotesMarkFormat :: !MarkFormat,
    {- | [notes] mark-shape = "flat": in vertical text the kanji of the
    numbers of the marks in the PDF are set flat (docs/adr/0381); False
    when it is not written
    -} stNotesMarkFlat :: !Bool,
    -- | [notes] mark-style: the character style of the marks in the text in the PDF (docs/adr/0177)
    stNotesMarkStyle :: !Text,
    -- | [notes] body-mark-style: the character style of the marks at the start of note bodies in the PDF; Nothing is none (docs/adr/0177)
    stNotesBodyMarkStyle :: !(Maybe Text),
    -- | [notes] body-style: the paragraph style of the bodies of footnotes and notes at the end of a chapter in the PDF; Nothing is the body (docs/adr/0366)
    stNotesBodyStyle :: !(Maybe Text),
    -- | [notes] heading-style: the paragraph style of the title of the list of notes at the end of a chapter in the PDF; Nothing is the heading of level 2 (docs/adr/0366)
    stNotesHeadingStyle :: !(Maybe Text),
    stFootnoteBodyStyle :: !(Maybe Text),
    stChapterEndBodyStyle :: !(Maybe Text),
    stChapterEndHeadingStyle :: !(Maybe Text),
    -- | [endnotes]: the endnotes, a channel apart from the notes (root ADR 0412)
    stEndnotes :: !Endnotes,
    stSidenotes :: !(Maybe SidenoteStyle),
    stFigureNumber :: !Text,
    -- | [figures] color: the swatch of single-colour SVG figures (root ADR 0386).
    stFigureColor :: !(Maybe Text),
    -- | [tables] number: the format of table numbers (docs/adr/0262)
    stTableNumber :: !Text,
    -- | [tables] caption-position: the side of the captions of tables (docs/adr/0262)
    stTableCaption :: !CaptionPosition,
    stWrapGap :: !Dim,
    stIntent :: !(Maybe FilePath),
    stSwatches :: !(Map Text Swatch),
    stMasters :: !(Map Text MasterDef),
    -- | the text frames by their names (root ADR 0438)
    stFrames :: !(Map Text FrameDef),
    -- | the outlines of figures by their names (root ADR 0464)
    stOutlines :: !(Map Text OutlineDef),
    -- | [toc] leader: "dots" or "none" (golem-driver ADR 0009)
    stTocLeader :: !Text,
    -- | [printings] format: the format of a line of @printings, Nothing for the default (docs/adr ADR 0375)
    stPrintingsFormat :: !(Maybe [Piece Text]),
    -- | [lists]: the markers of lists, for the whole book (golem-driver ADR 0013)
    stLists :: !ListStyle,
    -- | [aki-sets.<name>]: the user's aki sets, not the built-in ones (docs/adr ADR 0019)
    stAkiSets :: !(Map Text AkiSetDef),
    -- | [index]: the columns of the index (docs/adr ADR 0025)
    stIndex :: !(Maybe IndexStyle),
    stBibliography :: !(Bib.Bibliography Dim),
    -- | [code] and [code.colors] (golem-driver ADR 0023)
    stCode :: !CodeStyle,
    -- | [hidden-folio] (golem-driver ADR 0021)
    stHiddenFolio :: !HiddenFolio
  }
  deriving stock (Eq, Show)

defaultComposition :: Composition
defaultComposition = Composition True False defaultRubyStyleDef "sesame" 100 200 (Abs 0) False Nothing 50 10000 Map.empty KeepColumn

defaultStyle :: Style
defaultStyle =
  Style
    { stPage = Nothing,
      stLayoutValues = Map.empty,
      stFonts = Map.empty,
      stCharStyles = builtinCharStyles,
      stParaStyles = builtinParaStyles,
      stSeparators = Map.empty,
      stHeadings = Map.empty,
      stComposition = defaultComposition,
      stNumbersVertical = "kanji",
      stNumbersRefPage = Nothing,
      stNotesPlacement = PlaceFoot,
      stNotesNumbering = NumberPerChapter,
      stNotesRule = Nothing,
      stNotesMarkSize = Nothing,
      stNotesMarkFormat = defaultMarkFormat,
      stNotesMarkFlat = False,
      stNotesMarkStyle = "note-mark",
      stNotesBodyMarkStyle = Nothing,
      stNotesBodyStyle = Nothing,
      stNotesHeadingStyle = Nothing,
      stFootnoteBodyStyle = Nothing,
      stChapterEndBodyStyle = Nothing,
      stChapterEndHeadingStyle = Nothing,
      stEndnotes = defaultEndnotes,
      stSidenotes = Nothing,
      stFigureNumber = "図{chapter}-{n}",
      stFigureColor = Nothing,
      stTableNumber = "表{chapter}-{n}",
      stTableCaption = CaptionAbove,
      stWrapGap = Zw 1,
      stIntent = Nothing,
      stSwatches = Map.empty,
      stMasters = Map.empty,
      stFrames = Map.empty,
      stOutlines = Map.empty,
      stTocLeader = "dots",
      stPrintingsFormat = Nothing,
      stLists = defaultListStyle,
      stAkiSets = Map.empty,
      stIndex = Nothing,
      stBibliography = Bib.defaultBibliography,
      stCode = defaultCodeStyle,
      stHiddenFolio = defaultHiddenFolio
    }

-- | JIS B series, A series, 四六判, 菊判, 新書判 and mass-market, in millimetres.
pageSize :: Text -> Maybe (Rational, Rational)
pageSize n = lookup n pageSizes

-- | The named page sizes, in millimetres (the values of size, docs/adr ADR 0169).
pageSizes :: [(Text, (Rational, Rational))]
pageSizes =
  [ ("A4", (210, 297)),
    ("A5", (148, 210)),
    ("A6", (105, 148)),
    ("B5", (182, 257)),
    ("B6", (128, 182)),
    ("四六判", (127, 188)),
    -- ADR 0005
    ("菊判", (150, 220)),
    ("新書判", (103, 182)),
    -- 4.25in x 6.875in (ADR 0003): exactly 107.95mm x 174.625mm, so that
    -- the size is rounded to sp once, in pageTrimSize
    ("mass-market", (10795 % 100, 174625 % 1000))
  ]

-- | 仕上がりの幅と高さ（sp）。
pageTrimSize :: Page -> (Sp, Sp)
pageTrimSize p = case pageSizeSpec p of
  -- the name was checked against the table when style.toml was read
  NamedSize n -> maybe (0, 0) (bimap mmToSp mmToSp) (pageSize n)
  CustomSize w h -> (w, h)

-- | Millimetres to sp, rounded once, half to even.
mmToSp :: Rational -> Sp
mmToSp = L.toSp L.Mm

{- | A name of the table, or @{ width, height }@ in absolute dimensions
greater than 0 (ADR 0005). Errors are at the value of size.
-}
instance FromValue PageSize where
  fromValue v = case v of
    Text' l n
      | isJust (pageSize n) -> pure (NamedSize n)
      | otherwise -> failAt l ("未知の判型です: " <> T.unpack n <> "。表にない判型は size = { width = \"…\", height = \"…\" } で書きます")
    Table' l _ -> do
      (w, h) <- parseTableFromValue ((,) <$> dimKey "width" <*> dimKey "height") v
      case (w, h) of
        (Just w', Just h') -> CustomSize <$> side l w' <*> side l h'
        _ -> failAt l "判型の width と height はどちらも必須です"
    _ -> failAt (valueAnn v) "判型の名前か { width = ..., height = ... } を書きます"
    where
      side l = \case
        Abs x
          | x > 0 -> pure x
          | otherwise -> failAt l "判型の幅と高さは 0 より大きい寸法です"
        -- the page size does not depend on the size of the type, as the bleed
        Zw _ -> failAt l "判型には zw を使えません"

newtype DimV = DimV Dim

instance FromValue DimV where
  fromValue (Integer' _ 0) = pure (DimV (Abs 0))
  fromValue (Text' l t) = case parseDim t of
    Just d -> pure (DimV d)
    Nothing
      -- the names of aki amounts and percentages are only for aki (docs/adr ADR 0019): G03020
      | Just _ <- parseAki t -> failAt l (T.unpack (akiError ("アキの量の名前と百分率は、アキの量を書く欄でだけ使えます。寸法は 0.5zw や 2mm のように書きます: " <> t)))
      | otherwise -> failAt l ("長さの書き方が不正です: " <> T.unpack t <> "（13Q や 20mm のように書きます）")
  fromValue v = failAt (valueAnn v) "長さは文字列で書きます"

{- | 'fromValue' and then a check of what it read, which fails at the
value (golem-project ADR 0008).
-}
withValue :: (FromValue a) => (l -> a -> Matcher l b) -> Value' l -> Matcher l b
withValue k v = fromValue v >>= k (valueAnn v)

-- | An optional key with the position of its value.
optKeyAt :: (FromValue a) => Text -> ParseTable l (Maybe (l, a))
optKeyAt k = optKeyOf k (\v -> (valueAnn v,) <$> fromValue v)

-- | A required key with the position of its value.
reqKeyAt :: (FromValue a) => Text -> ParseTable l (l, a)
reqKeyAt k = reqKeyOf k (\v -> (valueAnn v,) <$> fromValue v)

-- | 'optKeyAt' of a string.
textAt :: Text -> ParseTable l (Maybe (l, Text))
textAt = optKeyAt

-- | The position of the value of a key of a table; the table's own without it.
keyPosition :: Value' l -> Text -> l
keyPosition v k = case v of
  Table' l (MkTable t) -> maybe l (valueAnn . snd) (Map.lookup k t)
  _ -> valueAnn v

-- | The message of G03020 (docs/adr ADR 0019).
akiError :: Text -> Text
akiError why = "アキの量の指定が正しくありません: " <> why

-- | An aki amount of a rule.
newtype AkiV = AkiV Rational

instance FromValue AkiV where
  fromValue (Integer' _ 0) = pure (AkiV 0)
  fromValue (Text' l t) = maybe (failAt l (T.unpack (akiError ("アキの量として読めません: " <> t)))) (pure . AkiV) (parseAki t)
  fromValue v = failAt (valueAnn v) (T.unpack (akiError "アキの量は \"四分\" や \"25%\" のように文字列で書きます"))

-- | The classes of one side of a rule: a name or an array of names.
newtype ClassesV = ClassesV [Text]

instance FromValue ClassesV where
  fromValue (Text' _ t) = pure (ClassesV [t])
  fromValue v@(List' _ _) = ClassesV <$> fromValue v
  fromValue v = failAt (valueAnn v) (T.unpack (akiError "クラスは名前の文字列か、その配列で書きます"))

instance FromValue AkiRuleDef where
  fromValue = parseTableFromValue $ do
    (lb, ClassesV before) <- reqKeyAt "before"
    (la, ClassesV after) <- reqKeyAt "after"
    (lo, AkiV o) <- reqKeyAt "optimum"
    mn <- optKeyAt "minimum"
    mx <- optKeyAt "maximum"
    let n = maybe o (\(_, AkiV x) -> x) mn
        m = maybe o (\(_, AkiV x) -> x) mx
        -- each error is at the value it asks to fix (golem-project ADR 0008)
        bad l why = failTableAt l (T.unpack (akiError why))
        known = (`elem` akiClassNames)
    case [c | c <- before, not (known c || c `elem` ["line-start", "paragraph-start"])] of
      (c : _)
        | c == "line-end" -> bad lb "line-end は after にだけ書けます"
        | otherwise -> bad lb ("未知のクラスの名前です: " <> c)
      [] -> pure ()
    case [c | c <- after, not (known c || c == "line-end")] of
      (c : _)
        | c `elem` ["line-start", "paragraph-start"] -> bad la (c <> " は before にだけ書けます")
        | otherwise -> bad la ("未知のクラスの名前です: " <> c)
      [] -> pure ()
    when (null before || null after) $ bad (if null before then lb else la) "before と after には一つ以上のクラスを書きます"
    unless (n <= o && o <= m) $
      bad (if n > o then maybe lo fst mn else maybe lo fst mx) "minimum、optimum、maximum の順に小さくない値を書きます"
    pure (AkiRuleDef before after n o m)

instance FromValue AkiSetDef where
  fromValue = parseTableFromValue (AkiSetDef <$> optKey "based-on" <*> (fromMaybe [] <$> optKey "rules"))

unDim :: Maybe DimV -> Maybe Dim
unDim = fmap (\(DimV d) -> d)

dimKey :: Text -> ParseTable l (Maybe Dim)
dimKey k = unDim <$> optKey k

reqDim :: Text -> ParseTable l Dim
reqDim k = (\(DimV d) -> d) <$> reqKey k

{- | The names of the shapes of kenten, in [kenten shape=...] and in
[composition] kenten (golem-driver ADR 0019): those of CSS
text-emphasis-style.
-}
kentenShapeNames :: [Text]
kentenShapeNames = ["sesame", "open-sesame", "dot", "open-dot", "circle", "open-circle", "double-circle", "open-double-circle", "triangle", "open-triangle"]

enumKey :: Text -> [Text] -> ParseTable l (Maybe Text)
enumKey k allowed =
  optKeyOf k $ withValue $ \l x ->
    if x `notElem` allowed
      then failAt l (T.unpack (k <> " に使えない値です: " <> x <> "（" <> T.intercalate ", " allowed <> " のどれか）"))
      else pure x

instance FromValue Grid where
  fromValue = gridOf FacingLeft

gridOf :: PageLayout -> Value' l -> Matcher l Grid
gridOf layout = parseTableFromValue $ do
  fs <- reqDim "font-size"
  ch <- reqKeyOf "characters" naturalIntOf
  ls <- reqKeyOf "lines" naturalIntOf
  lp <- reqDim "line-pitch"
  alignment <- enumKey "alignment" ["grid", "free"]
  colsAt <- optKeyOf "columns" (\v -> (valueAnn v,) <$> naturalIntOf v)
  let cols = maybe 1 snd colsAt
  gap <- dimKey "column-gap"
  (top, pos) <- reqKeyOf "position" (positionOf layout)
  case colsAt of
    Just (l, c) | c > 1 && isNothing gap -> failTableAt l "columns が 2 以上のときは column-gap が要ります"
    _ -> pure ()
  advance <- optKeyOf "character-advance" $ \v -> do
    d <- case v of
      Text' l text -> maybe (failAt l "character-advance は寸法で書きます") pure (parseDim text)
      _ -> failAt (valueAnn v) "character-advance は寸法で書きます"
    case d of
      Abs x | x > 0 -> pure d
      Zw x | x > 0 -> pure d
      _ -> failAt (valueAnn v) "character-advance は 0 より大きい寸法です"
  pure (Grid fs ch ls lp (if alignment == Just "free" then AlignFree else AlignGrid) cols gap top pos advance)

-- | Validate the mode before constructing an unambiguous physical position.
positionOf :: PageLayout -> Value' l -> Matcher l (Dim, GridPosition)
positionOf layout v = flip parseTableFromValue v $ do
  DimV top <- reqKeyOf "top" (positionDim layout)
  gutter <- optKeyOf "gutter" (\x -> (valueAnn x,) <$> positionDim layout x)
  left <- optKeyOf "left" (\x -> (valueAnn x,) <$> positionDim layout x)
  right <- optKeyOf "right" (\x -> (valueAnn x,) <$> positionDim layout x)
  pos <- case layout of
    SinglePage -> case gutter of
      Just (l, DimV _) -> failTableAt l "左右固定モードでは gutter を書けません。left または right を使います"
      Nothing -> case (left, right) of
        (Just (_, DimV d), Nothing) -> pure (LeftPosition d)
        (Nothing, Just (_, DimV d)) -> pure (RightPosition d)
        _ -> failTableAt (valueAnn v) "左右固定モードの position には left または right のちょうど一方を書きます"
    _ -> case left <|> right of
      Just (l, DimV _) -> failTableAt l "見開きモードでは left と right を書けません。gutter を使います"
      Nothing -> case gutter of
        Just (_, DimV d) -> pure (GutterPosition d)
        Nothing -> failTableAt (valueAnn v) "必須のキーがありません: page.grid.position.gutter"
  pure (top, pos)

-- | Negative physical margins reach the geometric G07001 check.
positionDim :: PageLayout -> Value' l -> Matcher l DimV
positionDim SinglePage v@(Text' _ text) = maybe (fromValue v) (pure . DimV) (parseSignedDim text)
positionDim _ v = fromValue v

instance FromValue Page where
  fromValue v = flip parseTableFromValue v $ do
    size <- reqKey "size"
    layout <- enumKey "layout" ["single", "facing"]
    binding <- enumKey "binding" bindingValues
    let mode
          | layout == Just "single" = SinglePage
          | binding == Just "right" = FacingRight
          | otherwise = FacingLeft
    when (mode == SinglePage && isJust binding) $
      failTableAt (keyPosition v "binding") "左右固定モードでは binding を書けません"
    wm <- enumKey "writing-mode" writingModeValues
    grid <- optKeyOf "grid" (gridOf mode)
    bleed <-
      fmap (fromMaybe 0) . optKeyOf "bleed" . withValue $ \l -> \case
        DimV (Abs s) -> pure s
        -- the bleed does not depend on the size of the type (golem-pdf ADR 0004)
        DimV (Zw _) -> failAt l "塗り足しには zw を使えません"
    pure (Page size mode (wm == Just "vertical") grid bleed)

instance FromValue FontRole where
  fromValue =
    parseTableFromValue $
      (FontRole . fmap T.unpack <$> optKey "ja") <*> (fmap T.unpack <$> optKey "latin") <*> featuresKey <*> (fromMaybe False <$> optKey "punctuation-proportional") <*> instanceKey <*> axesKey <*> genericFamilyKey <*> (fmap T.unpack <$> optKey "ja-license") <*> (fmap T.unpack <$> optKey "latin-license")

-- | The named instance of a role (Golem ADR 0358): a string; anything else is G03260 (root ADR 0413).
instanceKey :: ParseTable l (Maybe Text)
instanceKey =
  optKeyOf "instance" $ \case
    Text' _ t -> pure t
    v -> failAtCode (valueAnn v) "G03260" ("expected string but got " <> valueType v)

-- | generic-family (docs/adr/0423): a wrong value is G03281 (codeAt in parseStyle).
genericFamilyKey :: ParseTable l (Maybe GenericFamily)
genericFamilyKey = fmap (>>= (`lookup` genericFamilyValues)) (enumKey "generic-family" (map fst genericFamilyValues))

{- | The axes of a role (Golem ADR 0358): a table of axis tags and finite
numbers, in the order of the tags. Whether the font has the axes and the
values lie in them is checked when the font is loaded (G08111, G08112).
Each error has its code (root ADR 0413): axes that are not a table
G03261, a value that is not a number G03262, one that is not finite
G03263.
-}
axesKey :: ParseTable l [(Text, Double)]
axesKey =
  fmap (fromMaybe []) . optKeyOf "axes" $ \case
    Table' _ (MkTable t) -> sequence [(k,) <$> inKey k (number v) | (k, (_, v)) <- Map.toAscList t]
    v -> failAtCode (valueAnn v) "G03261" "axes には軸のタグと数の表を書きます（{ wght = 650 } のように書きます）"
  where
    number = \case
      Integer' _ n -> pure (fromInteger n)
      Double' l d
        | isNaN d || isInfinite d -> failAtCode l "G03263" "軸の値には有限の数を書きます"
        | otherwise -> pure d
      v -> failAtCode (valueAnn v) "G03262" "軸の値には数を書きます"

instance FromValue CharStyleDef where
  fromValue = parseTableFromValue $ do
    b <- optKey "based-on"
    f <- optKey "font"
    s <- dimKey "size"
    c <- optKey "color"
    sb <- optKey "synthetic-bold"
    si <- optKey "synthetic-italic"
    (k, t, p, bs, pw) <- featureKeysOf
    -- a swatch or false (golem-driver ADR 0029)
    bg <-
      optKeyOf "background" $ \v -> case v of
        Bool' _ False -> pure Nothing
        Bool' _ True -> failAt (valueAnn v) "background にはスウォッチの名前か false を書きます"
        _ -> Just <$> fromValue v
    -- a negative padding is read and reported by the checks (golem-driver ADR 0029)
    pad' <- signedDimKey "padding" "（0.25zw や 1mm のように書きます）"
    wm <- optKey "wrap-mark"
    fs <- featuresKey
    -- normal, superscript or subscript (docs/adr/0269)
    pos <- enumKey "position" (map fst P.positionValues)
    -- the underline and the strikethrough: true, a table or false (docs/adr/0270)
    ul <- optKeyOf "underline" decorationOrFalse
    st <- optKeyOf "strikethrough" decorationOrFalse
    nb <- optKey "no-break"
    pure (CharStyleDef b f s c sb si k t p bs bg pad' wm fs (pos >>= (`lookup` P.positionValues)) ul st nb pw)

{- | An underline or a strikethrough (docs/adr/0270): true is the default
line, a table the keys written, false none.
-}
decorationOrFalse :: Value' l -> Matcher l (Maybe DecorationSpec)
decorationOrFalse = \case
  Bool' _ False -> pure Nothing
  Bool' _ True -> pure (Just defaultDecoration)
  v@Table' {} -> Just <$> fromValue v
  v -> failAt (valueAnn v) "下線と打ち消し線には true、false か表を書きます"

{- | The key features (docs/adr/0268): an array of the four forms of
'parseFeature'. Each element that is not one fails at itself, all of them
at once, in their order (G03124 by the path of the element).
-}
featuresKey :: ParseTable l [Feature]
featuresKey =
  fmap (fromMaybe []) . optKeyOf "features" $ \case
    List' _ xs -> do
      read' <- sequence [inIndex i ((valueAnn x,) <$> fromValue x) | (i, x) <- zip [0 ..] xs]
      case [inIndex i (failAt l (T.unpack (featureMessage t))) | (i, (l, t)) <- zip [0 ..] read', Nothing <- [parseFeature t]] of
        [] -> pure [Feature tag v SiteNone | (_, t) <- read', Just (tag, v) <- [parseFeature t]]
        bad -> asum bad
    v -> failAt (valueAnn v) "features には配列を書きます（[\"smcp\", \"-liga\"] のように書きます）"

{- | kerning, tracking, proportional-metrics and baseline-shift
(docs/adr/0020), and punctuation-width (docs/adr/0302). Every error is
under its key, which makes it G03021.
-}
featureKeysOf :: ParseTable l (Maybe Kerning, Maybe Int, Maybe Bool, Maybe Dim, Maybe PunctuationWidth)
featureKeysOf = do
  let wrong l key v = failAt l (T.unpack (key <> " の値が正しくありません: " <> v))
  k <-
    optKeyOf "kerning" $
      withValue $
        \l v -> maybe (wrong l "kerning" v) pure (lookup v kerningValues)
  t <-
    optKeyOf "tracking" $
      withValue $ \l n ->
        if n < -1000 || n > 10000 then wrong l "tracking" (T.pack (show n) <> "（-1000 から 10000 までです）") else pure n
  p <- optKey "proportional-metrics"
  bs <- optKeyOf "baseline-shift" $ \case
    Integer' _ 0 -> pure (Abs 0)
    v -> withValue (\l raw -> maybe (wrong l "baseline-shift" raw) pure (parseSignedDim raw)) v
  pw <- optKeyOf "punctuation-width" (withValue (\l v -> maybe (wrong l "punctuation-width" v) pure (lookup v punctuationWidthValues)))
  pure (k, t, p, bs, pw)

-- | The keys of 'featureKeysOf': their errors are G03021 (docs/adr/0020).
featureKeys :: [Text]
featureKeys = ["kerning", "tracking", "proportional-metrics", "baseline-shift", "punctuation-width"]

paragraphPitchOf :: Value' l -> Matcher l ParagraphPitch
paragraphPitchOf v = case v of
  Text' _ "auto" -> pure PitchAuto
  Text' l raw -> case parseDim raw of
    Just d | positivePitchDim d -> pure (PitchDim d)
    _ -> failAt l ("line-pitch は正の寸法か auto です: " <> T.unpack raw)
  _ -> failAt (valueAnn v) "line-pitch は正の寸法か auto です"

paragraphSpacingOf :: Text -> Value' l -> Matcher l ParagraphSpacing
paragraphSpacingOf key v = case v of
  Integer' l n
    | n >= 0 && n <= toInteger (maxBound :: Int) -> pure (SpacingLines (fromInteger n))
    | otherwise -> failAt l (T.unpack key <> " は 0 以上です（整数行か寸法）")
  Text' l raw -> case parseSignedDim raw of
    Just d | not (negativeDim d) -> pure (SpacingDim d)
    _ -> failAt l (T.unpack key <> " は 0 以上の整数か寸法です: " <> T.unpack raw)
  _ -> failAt (valueAnn v) (T.unpack key <> " は 0 以上の整数か寸法です")

positivePitchDim :: Dim -> Bool
positivePitchDim = \case
  Abs n -> n > 0
  Zw r -> r > 0

instance FromValue ParaStyleDef where
  fromValue = parseTableFromValue $ do
    b <- optKey "based-on"
    f <- optKey "font"
    s <- dimKey "size"
    lb <- enumKey "line-breaks" lineBreaksValues
    pitch <- optKeyOf "line-pitch" paragraphPitchOf
    sb' <- optKeyOf "space-between" (paragraphSpacingOf "space-between")
    let sb = spacingLines =<< sb'
        sbDim = spacingDim =<< sb'
    ind <- dimKey "indent"
    fli' <- signedDimKey "first-line-indent" "（1zw や -1zw のように書きます）"
    rs <- optKey "regex-styles"
    aki <- optKey "aki-set"
    (k, t, p, bs, pw) <- featureKeysOf
    -- a swatch or false (docs/adr/0271)
    bg <- optKeyOf "background" (swatchOrFalse "background")
    -- a negative padding is read and reported by the checks (golem-driver ADR 0017)
    pad' <- signedDimKey "padding" "（0.5zw や 1mm のように書きます）"
    -- the border; zw is reported by the checks (golem-driver ADR 0023)
    border <- optKeyOf "border" (swatchOrFalse "border")
    bw <- dimKey "border-width"
    -- the line style, the sides and the radius of the corners of the border (docs/adr/0271)
    bst <-
      optKeyOf "border-style" $
        withValue $ \l v ->
          maybe (failAt l (T.unpack ("border-style には solid、dashed、dotted のどれかを書きます: " <> v))) pure (lookup v [("solid", RuleSolid), ("dashed", RuleDashed 0 0), ("dotted", RuleDotted 0)])
    bsides <- optKeyOf "border-sides" boxSidesOf
    -- a negative radius is read and reported by the checks
    brad <- signedDimKey "border-radius" "（2mm や 0.5zw のように書きます）"
    rb <- optKeyOf "rule-before" ruleOrFalse
    ra <- optKeyOf "rule-after" ruleOrFalse
    -- the alignment, the spaces before and after and the end indent (docs/adr/0189)
    al <- enumKey "align" alignValues
    sbefore' <- optKeyOf "space-before" (paragraphSpacingOf "space-before")
    safter' <- optKeyOf "space-after" (paragraphSpacingOf "space-after")
    let sbefore = spacingLines =<< sbefore'
        sbeforeDim = spacingDim =<< sbefore'
        safter = spacingLines =<< safter'
        safterDim = spacingDim =<< safter'
    endInd <- dimKey "end-indent"
    fs <- featuresKey
    -- the keep options (docs/adr/0261): a negative number is G02103, as of any natural number
    kwn <- optKeyOf "keep-with-next" (keepCount 0 (Just 5))
    kal <- optKey "keep-all-lines"
    kfl <- optKeyOf "keep-first-lines" (keepCount 1 Nothing)
    kll <- optKeyOf "keep-last-lines" (keepCount 1 Nothing)
    pbk <- enumKey "page-break" paraStartValues
    -- the line adjustment and the limit of the stretch (docs/adr/0274): a negative limit is G03006, not G02103
    ladj <- enumKey "line-adjustment" lineAdjustmentValues
    slim <- optKeyOf "stretch-limit" (withValue (\l x -> if x < 0 then failAt l ("stretch-limit は 0 以上の整数です（千分率）: " <> show x) else pure x))
    -- the order of the places of line adjustment (docs/adr/0278)
    sord <- optKeyOf "shrink-order" (adjustOrderOf "shrink-order")
    tord <- optKeyOf "stretch-order" (adjustOrderOf "stretch-order")
    -- the paragraph style of the next paragraph, the character style of the first character and the indent of an opening bracket (docs/adr/0374)
    nxt <- optKey "next-style"
    ini <- optKey "initial-style"
    oind <- enumKey "opening-indent" openingIndentValues
    let align = al >>= \v -> lookup v (zip alignValues [minBound .. maxBound])
        start = pbk >>= \v -> lookup v (zip paraStartValues [minBound .. maxBound])
        adjustment = ladj >>= \v -> lookup v (zip lineAdjustmentValues [minBound .. maxBound])
    separator <- optKey "number-title-separator"
    interval <- optKeyOf "line-number-interval" (keepCount 1 Nothing)
    format <- optKeyOf "title-format" titleFormatOf
    -- a natural number greater than 0; any other value is G03006, a negative one too (root ADR 0465, 0466)
    drop' <- optKeyOf "drop-lines" (positiveCount "drop-lines")
    gap <- dimKey "drop-gap"
    fit <- optKeyOf "fit-characters" (positiveCount "fit-characters")
    pure (ParaStyleDef b f s ((\x -> if x == "keep" then KeepLines else JoinLines) <$> lb) pitch sb sbDim ind fli' rs aki k t p bs bg pad' border bw bst bsides brad rb ra align sbefore sbeforeDim safter safterDim endInd fs kwn kal kfl kll start adjustment slim sord tord pw nxt ini (oind >>= \v -> lookup v (zip openingIndentValues [minBound .. maxBound])) separator interval format drop' gap fit)
    where
      positiveCount :: Text -> Value' l -> Matcher l Int
      positiveCount key = withValue $ \l x -> if x < 1 then failAt l (T.unpack key <> " は 0 より大きい整数です: " <> show x) else pure x
      keepCount :: Natural -> Maybe Natural -> Value' l -> Matcher l Int
      keepCount lo hi v =
        naturalIntOf v >>= \n ->
          if n < lo || maybe False (n >) hi
            then failAt (valueAnn v) (maybe (show lo <> " 以上の整数を書きます: " <> show n) (\h -> show lo <> " から " <> show h <> " までの整数を書きます: " <> show n) hi)
            else pure (fromIntegral n)

-- | A swatch or false (golem-driver ADR 0029, docs/adr/0271); true is an error.
swatchOrFalse :: Text -> Value' l -> Matcher l (Maybe Text)
swatchOrFalse key = \case
  Bool' _ False -> pure Nothing
  v@(Bool' _ True) -> failAt (valueAnn v) (T.unpack (key <> " にはスウォッチの名前か false を書きます"))
  v -> Just <$> fromValue v

{- | shrink-order or stretch-order (docs/adr/0278): an array of stages,
each a name of 'adjustPlaceNames' or a non-empty array of them. A value
that is not an array, an element that is neither a string nor an array of
strings, an empty array of a stage, a name not of the list, and a name
written before in the key fail at themselves.
-}
adjustOrderOf :: Text -> Value' l -> Matcher l [[Text]]
adjustOrderOf key = \case
  List' _ xs -> do
    stages <- sequence [inIndex i (stageOf x) | (i, x) <- zip [0 ..] xs]
    let named = [(i, j, nested, l, t) | (i, stage) <- zip [0 ..] stages, (j, (nested, (l, t))) <- zip [0 :: Int ..] stage]
        before (i, j, _, _, _) = [t | (i', j', _, _, t) <- named, (i', j') < (i, j)]
        bad =
          [ inIndex i ((if nested then inIndex j else id) (failAt l (T.unpack msg)))
          | n@(i, j, nested, l, t) <- named,
            Just msg <-
              [ if t `notElem` adjustPlaceNames
                  then Just (key <> " に使えない名前です: " <> t <> "（" <> T.intercalate "、" adjustPlaceNames <> " のどれか）")
                  else if t `elem` before n then Just (key <> " に同じ名前を二度書いています: " <> t) else Nothing
              ]
          ]
    case bad of
      [] -> pure (map (map (snd . snd)) stages)
      _ -> asum bad
  v -> failAt (valueAnn v) (T.unpack (key <> " には配列を書きます（[\"word-space\", [\"brackets\", \"comma\"]] のように書きます）"))
  where
    -- a stage: its names with their places, each marked whether it is in an array of its own
    stageOf = \case
      Text' l t -> pure [(False, (l, t))]
      List' l [] -> failAt l (T.unpack (key <> " の段に空の配列は書けません"))
      List' _ ys -> sequence [inIndex j (nameOf y) | (j, y) <- zip [0 ..] ys]
      v -> failAt (valueAnn v) (T.unpack (key <> " の要素には名前か名前の配列を書きます"))
    nameOf = \case
      Text' l t -> pure (True, (l, t))
      v -> failAt (valueAnn v) (T.unpack (key <> " の段の配列には名前だけを書きます"))

{- | The sides of border-sides (docs/adr/0271): an array of one to four
of before, after, start and end, each once. An element that is not one,
or one written before, fails at itself.
-}
boxSidesOf :: Value' l -> Matcher l [BoxSide]
boxSidesOf = \case
  List' l [] -> failAt l "border-sides には before、after、start、end から一つ以上を書きます"
  List' _ xs -> do
    read' <- sequence [inIndex i ((valueAnn x,) <$> fromValue x) | (i, x) <- zip [0 ..] xs]
    let sideOf t = lookup t (zip boxSideValues [minBound .. maxBound :: BoxSide])
        bad =
          [ inIndex i (failAt l (T.unpack msg))
          | (i, (l, t)) <- zip [0 :: Int ..] read',
            Just msg <- [if isNothing (sideOf t) then Just ("border-sides に使えない値です: " <> t <> "（before、after、start、end のどれか）") else if t `elem` map snd (take i read') then Just ("border-sides に同じ辺を二度書いています: " <> t) else Nothing]
          ]
    case bad of
      [] -> pure [side | (_, t) <- read', Just side <- [sideOf t]]
      _ -> asum bad
  v -> failAt (valueAnn v) "border-sides には配列を書きます（[\"start\"] のように書きます）"

{- | A dimension that may be negative, read in its key so that an error is
at the value and names the key (golem-project ADR 0008).
-}
signedDimKey :: Text -> String -> ParseTable l (Maybe Dim)
signedDimKey k example = optKeyOf k $ \case
  Integer' _ 0 -> pure (Abs 0)
  v -> withValue (\l t -> maybe (failAt l ("長さの書き方が不正です: " <> T.unpack t <> example)) pure (parseSignedDim t)) v

{- | A paragraph or heading rule (golem-driver ADR 0027): a rule spec, or
false for none; true is an error.
-}
ruleOrFalse :: Value' l -> Matcher l (Maybe RuleSpec)
ruleOrFalse = \case
  Bool' _ False -> pure Nothing
  Bool' l True -> failAt l "罫線には表か false を書きます。true は書けません"
  v -> Just <$> fromValue v

instance FromValue RegexStyleDef where
  fromValue = parseTableFromValue (RegexStyleDef <$> reqKey "pattern" <*> reqKey "style")

instance FromValue HeadingStyle where
  fromValue = parseTableFromValue $ do
    f <- optKey "font"
    s <- dimKey "size"
    n <- optKey "number"
    pb <- enumKey "page-break" pageBreakValues
    ls <- optKeyOf "lines" $ \v -> naturalIntOf v >>= \l -> if l < 1 then failAt (valueAnn v) ("lines は 1 以上の整数です: " <> show l) else pure l
    -- retired (golem-driver ADR 0014): G03019
    pickKey
      [ Key "running-head" (\v -> failAt (valueAnn v) "[headings.<l>] の running-head は廃止しました。柱に使う見出しは [masters.<名前>] の running-head の content で指定してください"),
        Else (pure ())
      ]
    rb <- optKeyOf "rule-before" ruleOrFalse
    ra <- optKeyOf "rule-after" ruleOrFalse
    separator <- optKey "number-title-separator"
    format <- optKeyOf "title-format" titleFormatOf
    align <- enumKey "block-align" (map fst headingBlockAlignValues)
    paragraph <- optKey "paragraph-style"
    pure (HeadingStyle f s n (pb == Just "recto") ls (join rb) (join ra) (fromMaybe HeadingCenter (align >>= flip lookup headingBlockAlignValues)) separator format paragraph)

instance FromValue RubyStyleDef where
  fromValue = parseTableFromValue $ do
    m <- enumKey "mono-align" monoAlignValues
    g <- enumKey "group-align" groupAlignValues
    b <- enumKey "base-spacing" baseSpacingValues
    o <- dimKey "overhang"
    onto <- enumKey "overhang-onto" overhangOntoValues
    reading <- optKey "reading-style"
    let d = defaultRubyStyleDef
    pure
      RubyStyleDef
        { rdMonoAlign = fromMaybe (rdMonoAlign d) m,
          rdGroupAlign = fromMaybe (rdGroupAlign d) g,
          rdBaseSpacing = fromMaybe (rdBaseSpacing d) b,
          rdOverhang = fromMaybe (rdOverhang d) o,
          rdOverhangOnto = fromMaybe (rdOverhangOnto d) onto,
          rdReadingStyle = reading
        }

data Expansion = Expansion Int Int

instance FromValue Expansion where
  fromValue = parseTableFromValue (Expansion <$> reqKey "limit" <*> reqKey "step")

instance FromValue Composition where
  fromValue = parseTableFromValue $ do
    k <- enumKey "kinsoku" kinsokuValues
    h <- optKey "hanging-punctuation"
    r <- optKey "ruby"
    kt <- enumKey "kenten" kentenShapeNames
    pre <- optKey "pretolerance"
    tol <- optKey "tolerance"
    es <- dimKey "emergency-stretch"
    pr <- optKey "protrusion"
    ex <- optKey "expansion"
    eh <- optKey "explicit-hyphen-penalty"
    nu <- optKey "number-unit-penalty"
    hx <- optKey "hyphenation-exceptions"
    parts <- enumKey "keep-parts" keepPartsValues
    let d = defaultComposition
    pure
      Composition
        { compKinsokuStrict = maybe (compKinsokuStrict d) (== "strict") k,
          compHanging = fromMaybe (compHanging d) h,
          compRuby = fromMaybe (compRuby d) r,
          compKenten = fromMaybe (compKenten d) kt,
          compPretolerance = fromMaybe (compPretolerance d) pre,
          compTolerance = fromMaybe (compTolerance d) tol,
          compEmergencyStretch = fromMaybe (compEmergencyStretch d) es,
          compProtrusion = fromMaybe False pr,
          compExpansion = (\(Expansion l s) -> (l, s)) <$> ex,
          compExplicitHyphenPenalty = fromMaybe (compExplicitHyphenPenalty d) eh,
          compNumberUnitPenalty = fromMaybe (compNumberUnitPenalty d) nu,
          compHyphenationExceptions = fromMaybe Map.empty hx,
          compKeepParts = case parts of Just "page" -> KeepPage; Just "spread" -> KeepSpread; _ -> KeepColumn
        }

instance FromValue SidenoteStyle where
  fromValue = parseTableFromValue $ do
    side <- enumKey "side" sideValues
    w <- reqDim "width"
    g <- reqDim "gap"
    f <- textAt "font"
    s <- textAt "size"
    case fmap fst f <|> fmap fst s of
      Just l -> failTableAt l "[sidenotes] の font と size は廃止しました。[paragraph-styles.sidenote] の font と size に書き換えます"
      Nothing -> pure ()
    m <- enumKey "marker" markerValues
    markerStyle <- optKey "marker-style"
    pure (SidenoteStyle w g (fromMaybe "number" m) markerStyle (fromMaybe "outside" side))

-- | The positions of a running head and a folio (golem-driver ADR 0014).
masterPositions :: [Text]
masterPositions = [v <> "-" <> h | v <- ["top", "bottom"], h <- ["outside", "inside", "center", "left", "right"]]

{- | A position of a master page; an unknown one is an error at its value,
which makes it G03018 (golem-driver ADR 0016).
-}
newtype MasterPosition = MasterPosition Text

instance FromValue MasterPosition where
  fromValue v = case v of
    Text' l p
      | p `elem` masterPositions -> pure (MasterPosition p)
      | otherwise -> failAt l ("未知の位置です: " <> T.unpack p)
    _ -> failAt (valueAnn v) "top-outside のような位置を書きます"

reqPosition :: ParseTable l Text
reqPosition = (\(MasterPosition p) -> p) <$> reqKey "position"

data PosContent = PosContent Text Text (Maybe Text)

instance FromValue PosContent where
  fromValue = parseTableFromValue $ do
    p <- reqPosition
    c <- optKey "content"
    f <- optKey "format"
    PosContent p (fromMaybe "" (c <> f)) <$> optKey "character-style"

-- | The message of G03014 (golem-driver ADR 0014).
runningContentMessage :: Text -> String
runningContentMessage v =
  T.unpack ("柱の内容が正しくありません: " <> v <> "。heading.<階層>.short か heading.<階層>.numbered（末尾に .last を付けられます）、title、none のどれかを、content に一つ、または even と odd の両方に書いてください")

-- | The message of G03014 for a format (golem-driver ADR 0022).
runningFormatMessage :: Text -> String
runningFormatMessage why = T.unpack ("柱の書式が正しくありません: " <> why)

{- | A content of a running head: a word of the vocabulary as a string
(golem-driver ADR 0014), or a format as an array of lines (golem-driver
ADR 0022); with what was written, for the message of a wrong combination.
A string with @{@ is a format written as a string: G03014 that points to
arrays, so that a misspelt word never shows as fixed text.
-}
runningContentOf :: Value' l -> Matcher l (Text, RunningContent)
runningContentOf v = case v of
  Text' l t
    | T.any (== '{') t -> failAt l (runningFormatMessage ("書式は文字列の配列で書いてください（[\"" <> t <> "\"]）"))
    | otherwise -> maybe (failAt l (runningContentMessage t)) (pure . ("\"" <> t <> "\"",)) (parseRunningContent t)
  List' l xs -> do
    ls <- traverse (line l) xs
    case ls of
      [] -> failAt l (runningFormatMessage "空の配列です。行を一つ以上書いてください")
      (x : rest) -> pure ("[…]", RunningLines (x :| rest))
  _ -> failAt (valueAnn v) (runningContentMessage "（文字列でも配列でもない値）")
  where
    line l = \case
      Text' _ t -> either (failAt l . runningFormatMessage) pure (parseRunningFormat t)
      _ -> failAt l (runningFormatMessage "配列の要素は文字列です")

{- | A running head: @position@, and @content@ or both @even@ and @odd@.
Errors of the contents are reported under their key, which makes them
G03014.
-}
instance FromValue RunningHeadDef where
  fromValue v = flip parseTableFromValue v $ do
    p <- reqPosition
    char <- optKey "character-style"
    c <- optKeyOf "content" runningContentOf
    e <- optKeyOf "even" runningContentOf
    o <- optKeyOf "odd" runningContentOf
    let written = T.intercalate ", " [k <> " = " <> t | (k, Just (t, _)) <- [("content", c), ("even", e), ("odd", o)]]
        -- at the value of the key, or at the running head when the key is not written (golem-project ADR 0008)
        wrong k = liftMatcher (inKey k (failAt (keyPosition v k) (runningContentMessage (if T.null written then "（なし）" else written))))
    case (c, e, o) of
      (Just (_, x), Nothing, Nothing) -> pure (RunningHeadDef p x x char)
      (Nothing, Just (_, x), Just (_, y)) -> pure (RunningHeadDef p y x char)
      (Just _, _, _) -> wrong "content"
      (Nothing, Just _, Nothing) -> wrong "odd"
      (Nothing, Nothing, Just _) -> wrong "even"
      (Nothing, Nothing, Nothing) -> wrong "content"

instance FromValue MasterDef where
  fromValue = parseTableFromValue $ do
    rh <- optKey "running-head"
    fo <- optKey "folio"
    frames <- fromMaybe [] <$> optKey "frames"
    let pc (PosContent a b _) = (a, b)
        cs (PosContent _ _ n) = n
    pure (MasterDef rh (pc <$> fo) (fo >>= cs) frames)

{- | A text frame (root ADR 0438). A width or a height of 0 is wrong at its
value; the path is read in its unit. Which keys of the shape are written
is checked with the style ('frameShapeChecks').
-}
instance FromValue FrameDef where
  fromValue = parseTableFromValue $ do
    x <- fmap (\(DimV d) -> d) <$> optKey "x"
    y <- fmap (\(DimV d) -> d) <$> optKey "y"
    w <- optKeyOf "width" positive
    h <- optKeyOf "height" positive
    unitText <- optKeyOf "unit" $ \case
      Text' l t -> either (\_ -> failAt l ("パスの unit は mm、pt、Q のどれかです: " <> T.unpack t)) pure (pathUnit (Just t))
      v -> failAt (valueAnn v) "パスの unit は文字列で書きます"
    let unit = fromMaybe L.Mm unitText
    path <- optKeyOf "path" $ \case
      Text' l t -> either (\e -> failAt l ("パスのデータが読めません: " <> show e)) pure (readStylePath unit t)
      v -> failAt (valueAnn v) "パスは文字列で書きます"
    xFrom <- optKeyOf "x-from" $ \case
      Text' _ "left" -> pure FromLeft
      Text' _ "inside" -> pure FromInside
      Text' _ "outside" -> pure FromOutside
      v -> failAt (valueAnn v) "x-from は left、inside、outside のどれかです"
    para <- optKey "paragraph-style"
    wm <- optKeyOf "writing-mode" $ \case
      Text' _ t | t `elem` ["horizontal", "vertical"] -> pure t
      v -> failAt (valueAnn v) "writing-mode は horizontal か vertical です"
    wrap <- optKeyOf "wrap" $ \case
      Text' _ "none" -> pure FrameWrapNone
      Text' _ "around" -> pure FrameWrapAround
      v -> failAt (valueAnn v) "wrap は none か around です"
    text <- optKey "text"
    pure (FrameDef x y w h path (fromMaybe FromLeft xFrom) para wm (fromMaybe FrameWrapNone wrap) text)
    where
      positive v = do
        DimV d <- fromValue v
        case d of
          Abs n | n <= 0 -> failAt (valueAnn v) "フレームの幅と高さは 0 より大きい長さです"
          Zw r | r <= 0 -> failAt (valueAnn v) "フレームの幅と高さは 0 より大きい長さです"
          _ -> pure d

instance FromValue Swatch where
  fromValue = parseTableFromValue $ do
    reqKeyOf "cmyk" $ withValue $ \l cs -> case cs of
      [c, m, y, k] | all (\x -> x >= 0 && x <= 100) cs -> pure (Swatch (c, m, y, k))
      _ -> failAt l "cmyk は 0 から 100 までの整数四つです"

-- | [numbers]: vertical and ref-page (golem-parser ADR 0011, docs/adr/0118).
data Numbers = Numbers (Maybe Text) (Maybe Text)

instance FromValue Numbers where
  fromValue = parseTableFromValue (Numbers <$> enumKey "vertical" verticalValues <*> enumKey "ref-page" refPageValues)

-- | The retired [emphasis] (docs/adr ADR 0005): an error that names its replacement.
data EmphasisV

instance FromValue EmphasisV where
  fromValue v =
    failAt
      (valueAnn v)
      "[emphasis] は廃止しました。strong = \"italic\" は [character-styles.strong] の based-on = \"italic\" に、bold-font は [character-styles.bold] の font に、italic-font は [character-styles.italic] の font に書き換えます"

-- | Where the notes of the PDF are set (golem-driver ADR 0026).
data NotesPlacement = PlaceFoot | PlaceChapterEnd
  deriving stock (Eq, Show)

data Notes = Notes (Maybe Text) (Maybe NoteNumbering) (Maybe RuleSpec) (Maybe Dim) (Maybe MarkFormat) (Maybe Text) (Maybe Text) (Maybe Text) (Maybe Text) (Maybe Text) NoteStyle NoteStyle

data NoteStyle = NoteStyle (Maybe Text) (Maybe Text)

instance FromValue NoteStyle where
  fromValue = parseTableFromValue (NoteStyle <$> optKey "body-style" <*> optKey "heading-style")

{- | [endnotes] (root ADR 0412): the keys of [notes] of the same names
but placement, rule and the tables of placement. A key not written takes
the default of the endnotes, never the value of [notes]. numbering =
"page" is read, and is G03278 ('endnoteChecks').
-}
data Endnotes = Endnotes
  { enNumbering :: !NoteNumbering,
    enMarkFormat :: !MarkFormat,
    enMarkStyle :: !Text,
    enBodyMarkStyle :: !(Maybe Text),
    enMarkFlat :: !Bool,
    enBodyStyle :: !(Maybe Text),
    enHeadingStyle :: !(Maybe Text)
  }
  deriving stock (Eq, Show)

-- | The endnotes of a book without [endnotes]: per chapter, marked {n} in note-mark (root ADR 0412).
defaultEndnotes :: Endnotes
defaultEndnotes = Endnotes NumberPerChapter (MarkFormat "" arabic "") "note-mark" Nothing False Nothing Nothing

instance FromValue Endnotes where
  fromValue =
    parseTableFromValue $ do
      let d = defaultEndnotes
      numbering <- enumKey "numbering" numberingValues
      format <- optKeyOf "mark-format" (withValue (\l f -> either (\why -> failAt l (T.unpack ("[endnotes] の mark-format が正しくありません（" <> why <> "）: " <> f))) pure (parseMarkFormat f)))
      markStyle <- optKey "mark-style"
      bodyMarkStyle <- optKey "body-mark-style"
      bodyStyle <- optKey "body-style"
      headingStyle <- optKey "heading-style"
      shape <- enumKey "mark-shape" markShapeValues
      pure
        Endnotes
          { enNumbering = maybe (enNumbering d) numberingOf numbering,
            enMarkFormat = fromMaybe (enMarkFormat d) format,
            enMarkStyle = fromMaybe (enMarkStyle d) markStyle,
            enBodyMarkStyle = bodyMarkStyle,
            enMarkFlat = shape == Just "flat",
            enBodyStyle = bodyStyle,
            enHeadingStyle = headingStyle
          }

-- | A value of numbering, of [notes] and of [endnotes] (golem-driver ADR 0018, docs/adr/0383).
numberingOf :: Text -> NoteNumbering
numberingOf = \case
  "file" -> NumberPerFile
  "book" -> NumberPerBook
  "page" -> NumberPerPage
  _ -> NumberPerChapter

{- | The style with the values of [endnotes] in place of those of [notes]
(root ADR 0412): the endnotes are set with what sets the notes at the end
of a chapter, from their own keys alone.
-}
endnoteStyle :: Style -> Style
endnoteStyle st =
  let e = stEndnotes st
   in st
        { stNotesPlacement = PlaceChapterEnd,
          stNotesNumbering = enNumbering e,
          stNotesRule = Nothing,
          stNotesMarkSize = Nothing,
          stNotesMarkFormat = enMarkFormat e,
          stNotesMarkFlat = enMarkFlat e,
          stNotesMarkStyle = enMarkStyle e,
          stNotesBodyMarkStyle = enBodyMarkStyle e,
          stNotesBodyStyle = enBodyStyle e,
          stNotesHeadingStyle = enHeadingStyle e,
          stFootnoteBodyStyle = Nothing,
          stChapterEndBodyStyle = Nothing,
          stChapterEndHeadingStyle = Nothing
        }

-- | Resolve placement overrides while preserving common defaults (root ADR 0404).
noteStyleFor :: NotesPlacement -> Style -> Style
noteStyleFor placement st =
  st
    { stNotesBodyStyle = (case placement of PlaceFoot -> stFootnoteBodyStyle st; PlaceChapterEnd -> stChapterEndBodyStyle st) <|> stNotesBodyStyle st,
      stNotesHeadingStyle = (case placement of PlaceFoot -> Nothing; PlaceChapterEnd -> stChapterEndHeadingStyle st) <|> stNotesHeadingStyle st
    }

instance FromValue Notes where
  fromValue =
    parseTableFromValue
      ( Notes
          <$> enumKey "placement" placementValues
          <*> (fmap numbering <$> enumKey "numbering" numberingValues)
          <*> optKeyOf "rule" noteRule
          <*> optKeyOf "mark-size" (withValue (\l (DimV d) -> markSize l d))
          <*> optKeyOf "mark-format" (withValue markFormat)
          <*> optKey "mark-style"
          <*> optKey "body-mark-style"
          -- the paragraph styles of the bodies of notes and of the title of their list (docs/adr/0366)
          <*> optKey "body-style"
          <*> optKey "heading-style"
          -- the kanji of the numbers of the marks set flat in vertical text (docs/adr/0381)
          <*> enumKey "mark-shape" markShapeValues
          <*> (fromMaybe (NoteStyle Nothing Nothing) <$> optKey "footnote")
          <*> (fromMaybe (NoteStyle Nothing Nothing) <$> optKey "chapter-end")
      )
    where
      {- the size of note marks (golem-driver ADR 0025): above 0, and at
      most the size of the text in zw -}
      markSize l d = case d of
        Abs n | n > 0 -> pure d
        Zw r | r > 0 && r <= 1 -> pure d
        _ -> failAt l "[notes] の mark-size は 0 より大きい寸法で、zw では 1 以下です"
      -- the format of note marks: one number, {n} or {n:<notation>} (golem-driver ADR 0025, docs/adr/0177)
      markFormat l f = either (\why -> failAt l (T.unpack ("[notes] の mark-format が正しくありません（" <> why <> "）: " <> f))) pure (parseMarkFormat f)
      {- the rule before footnotes (golem-driver ADR 0024): length is
      required; a space not written is 0 when the other is written -}
      noteRule v = do
        -- the place of a rule in its column is for paragraphs and headings (golem-driver ADR 0027)
        case v of
          Table' l (MkTable m)
            | (k : _) <- filter (`Map.member` m) ["start-indent", "end-indent", "keep-in-column"] ->
                failAt l (T.unpack ("[notes.rule] には " <> k <> " を書けません。段落スタイルと見出しの罫線だけのキーです"))
          _ -> pure ()
        r <- fromValue v
        when (isNothing (rsLength r)) $ failAt (valueAnn v) "[notes.rule] には length が要ります"
        pure $ case (rsSpaceBefore r, rsSpaceAfter r) of
          (Nothing, Nothing) -> r
          (b, a) -> r {rsSpaceBefore = Just (fromMaybe (Abs 0) b), rsSpaceAfter = Just (fromMaybe (Abs 0) a)}
      -- the range over which notes are numbered (golem-driver ADR 0018)
      numbering = \case
        "file" -> NumberPerFile
        "book" -> NumberPerBook
        -- per page of the PDF (docs/adr/0383)
        "page" -> NumberPerPage
        _ -> NumberPerChapter

-- | [code] (golem-driver ADR 0023): an unknown key or kind is G03006.
newtype CodeSec = CodeSec CodeStyle

instance FromValue CodeSec where
  fromValue = parseTableFromValue $ do
    let d = defaultCodeStyle
    number <- optKey "number"
    ln <- optKey "line-numbers"
    lnc <- optKey "line-number-color"
    hl <- optKey "highlight"
    added <- optKey "added"
    removed <- optKey "removed"
    wm <- optKey "wrap-mark"
    cont <- optKey "continued"
    colors <-
      fmap (fromMaybe Map.empty) . optKeyOf "colors" $ \v -> do
        cs <- fromValue v
        case filter (`notElem` codeTokenKinds) (Map.keys cs) of
          (k : _) -> inKey k (failAt (keyPosition v k) (T.unpack ("[code.colors] に書けない字句の種類です: " <> k <> "。" <> T.intercalate "、" codeTokenKinds <> " を書けます")))
          [] -> pure cs
    pure (CodeSec (CodeStyle (fromMaybe (cdNumber d) number) (fromMaybe False ln) lnc hl added removed (fromMaybe "" wm) (fromMaybe "" cont) colors))

data Figures = Figures (Maybe Text) (Maybe Dim) (Maybe Text)

{- | The side of the captions of tables (docs/adr/0262): above is before
the table (on its right in vertical text), below after it (on its left).
-}
data CaptionPosition = CaptionAbove | CaptionBelow
  deriving stock (Eq, Show)

-- | [tables] (docs/adr/0262): the number format and the side of the captions.
data TablesSec = TablesSec (Maybe Text) (Maybe Text)

instance FromValue TablesSec where
  fromValue = parseTableFromValue (TablesSec <$> optKey "number" <*> enumKey "caption-position" captionPositionValues)

instance FromValue Figures where
  fromValue = parseTableFromValue (Figures <$> optKey "number" <*> dimKey "wrap-gap" <*> optKey "color")

-- | The retired [verse] (docs/adr ADR 0005, 0006): an error that names its replacement.
data VerseV

instance FromValue VerseV where
  fromValue v =
    failAt
      (valueAnn v)
      "[verse] は廃止しました。indent = I と hang = H は [paragraph-styles.verse] の indent = I + H と first-line-indent = -H に、stanza-gap は [paragraph-styles.verse] の space-between に書き換えます"

{- | [lists] (golem-driver ADR 0013): every error names its key; they are
G03022 by their path.
-}
newtype ListsSec = ListsSec ListStyle

instance FromValue ListsSec where
  fromValue = parseTableFromValue $ do
    bullets <- optKeyAt "bullets"
    numbers <- optKeyAt "numbers"
    gap <- optKeyOf "gap" $ \v -> case v of
      Integer' l 0 -> pure (l, "0")
      _ -> (valueAnn v,) <$> fromValue v
    -- each error is at the value of its key (golem-project ADR 0008)
    let bad l key why = failTableAt l (T.unpack ("[lists] の " <> key <> " が正しくありません: " <> why))
        nonEmpty key = \case
          Nothing -> pure Nothing
          Just (l, []) -> bad l key "空の配列です"
          Just (l, x : rest)
            | any T.null (x : rest) -> bad l key "空の文字列があります"
            | otherwise -> pure (Just (l, x :| rest))
    bs <- fmap snd <$> nonEmpty "bullets" bullets
    ns <- nonEmpty "numbers" numbers
    fmts <- traverse (\(l, fs) -> traverse (\f -> either (\why -> bad l "numbers" (why <> ": " <> f)) pure (parseNumberFormat f)) fs) ns
    g <- case gap of
      Nothing -> pure Nothing
      Just (l, t) -> case parseSignedDim t of
        Nothing -> bad l "gap" ("寸法として読めません: " <> t)
        Just d
          | negativeDim d -> bad l "gap" ("負の寸法です: " <> t)
          | otherwise -> pure (Just d)
    markerStyle <- optKey "marker-style"
    pure (ListsSec (ListStyle bs fmts g markerStyle))

{- | [index] (docs/adr ADR 0025): every error is at its value, G03025 by
its path. The position of columns is filled in by 'parseStyle'.
-}
newtype IndexSec = IndexSec IndexStyle

instance FromValue IndexSec where
  fromValue = parseTableFromValue $ do
    cs <- optKeyOf "columns" $ \v -> case v of
      -- a natural number: a negative one is G02103 (docs/adr ADR 0102)
      Integer' {} ->
        naturalOf v >>= \n ->
          -- up to 2^31 - 1 on every target (docs/adr ADR 0247)
          if n >= 1 && n <= maxNaturalInt then pure n else failAt (valueAnn v) "[index] の columns は 1 以上の整数です"
      _ -> failAt (valueAnn v) "[index] の columns は 1 以上の整数です"
    gap <- optKeyOf "column-gap" $ \v -> case v of
      Integer' _ 0 -> pure (Abs 0)
      Text' _ t | Just d <- parseSignedDim t, not (negativeDim d) -> pure d
      _ -> failAt (valueAnn v) "[index] の column-gap が正しくありません"
    headings <- optKeyOf "section-headings" $ \case
      Bool' _ b -> pure b
      v -> failAt (valueAnn v) "[index] の section-headings は真偽値です"
    pure (IndexSec (IndexStyle cs gap 0 (fromMaybe True headings)))

{- | The format of [printings] (docs/adr ADR 0375), read as the other
formats of style.toml are (docs/adr ADR 0177), with @{{@ and @}}@ as the
current way of writing a brace: no notice. Every field is a text slot, so
an explicit format writes decimal digits whatever the writing mode. A
newline is an error: one printing is one line. Each cause has its code
(root ADR 0413): a newline first, then the first cause read from the
front.
-}
printingTemplate :: l -> Text -> Matcher l [Piece Text]
printingTemplate loc format
  -- the format is not repeated in the message: it would break the line
  | T.any (`elem` ("\r\n" :: String)) format = failAtCode loc "G03264" "[printings] の format が正しくありません（改行は書けません）"
  | otherwise = either wrong (pure . fst) (parseFormat DoubledToo slot format)
  where
    wrong (FormatError cause why) = failAtCode loc (printingFormatCode cause) (T.unpack ("[printings] の format が正しくありません（" <> printingFormatReason cause why <> "）: " <> format))
    slot name
      | name == "printing" = Right (TextSlot "number")
      | name `elem` ["year", "month", "day", "date", "edition"] = Right (TextSlot name)
      | otherwise = Left (unknownSlot ("表にない欄です: {" <> name <> "}"))

{- | The code of a cause of an error of the format of [printings] (root
ADR 0413). Every field is a text slot, so a notation on one is
'NotationOnText'; the causes of number slots and samples cannot come from
this table, and take the code of a notation written on a field.
-}
printingFormatCode :: FormatCause -> Text
printingFormatCode = \case
  UnknownSlot -> "G03265"
  NotationOnText -> "G03266"
  UnknownNotation -> "G03266"
  NotationOnSample -> "G03266"
  UnclosedBrace -> "G03267"
  UnopenedBrace -> "G03268"
  EmptySlot -> "G03269"
  BadEscape -> "G03270"
  TrailingBackslash -> "G03271"

{- | The reason of an error of the format of [printings] (root ADR 0424):
[printings] writes a brace as @{{@ and @}}@ (ADR 0375), so the reasons
of a @{@ not closed and a @}@ without its @{@ recommend them in place of
the @\\{@ and @\\}@ of 'parseFormat', which the other formats keep.
-}
printingFormatReason :: FormatCause -> Text -> Text
printingFormatReason = \case
  UnclosedBrace -> const "閉じていない { があります。文字の { は {{ と書きます"
  UnopenedBrace -> const "対応する { のない } があります。文字の } は }} と書きます"
  _ -> id

-- | Substitute the fields of one printing, leaving literal text intact.
renderPrintingTemplate :: (Text -> Text) -> [Piece Text] -> Text
renderPrintingTemplate field = foldMap $ \case
  PLit literal -> literal
  PText name -> field name
  PNumber name _ -> field name

newtype TocSec = TocSec (Maybe Text)

instance FromValue TocSec where
  fromValue = parseTableFromValue (TocSec <$> enumKey "leader" leaderValues)

data ColorSec = ColorSec (Maybe Text) (Map Text Swatch)

instance FromValue ColorSec where
  fromValue = parseTableFromValue (ColorSec <$> optKey "intent" <*> (fromMaybe Map.empty <$> optKey "swatches"))

instance FromValue Style where
  fromValue = parseTableFromValue $ do
    page <- optKey "page"
    fonts <- fromMaybe Map.empty <$> optKey "fonts"
    cstyles <- fromMaybe Map.empty <$> optKey "character-styles"
    separators <- fromMaybe Map.empty <$> optKey "separators"
    -- the indents of table, as written (golem-driver ADR 0043, docs/adr/0367)
    pstyles <-
      fmap (fromMaybe Map.empty) . optKeyOf "paragraph-styles" $ \v -> do
        (styles :: Map Text ParaStyleDef) <- fromValue v
        case captionIndentKeys styles of
          (n, k) : _ ->
            let style = case v of
                  Table' _ (MkTable t) -> maybe v snd (Map.lookup n t)
                  _ -> v
             in inKey n (inKey k (failAt (keyPosition style k) (T.unpack (captionIndentMessage n k))))
          [] -> pure styles
    hs <-
      fmap (fromMaybe []) . optKeyOf "headings" $ \v -> do
        (headings :: Map Text HeadingStyle) <- fromValue v
        traverse (headingLevel v) (Map.toList headings)
    comp <- fromMaybe defaultComposition <$> optKey "composition"
    Numbers nv nrp <- fromMaybe (Numbers Nothing Nothing) <$> optKey "numbers"
    -- the value of a retired table fails with how to rewrite it
    (_ :: Maybe EmphasisV) <- optKey "emphasis"
    Notes np nn nr nms nmf nmst nbst nbody nhead nshape (NoteStyle fbody _) (NoteStyle ebody ehead) <-
      fmap (fromMaybe (Notes Nothing Nothing Nothing Nothing Nothing Nothing Nothing Nothing Nothing Nothing (NoteStyle Nothing Nothing) (NoteStyle Nothing Nothing))) . optKeyOf "notes" $ \v -> do
        notes@(Notes _ _ _ size _ markStyle _ _ _ _ _ _) <- fromValue v
        -- two values that decide the size of the marks: neither wins (docs/adr/0177)
        case (size, markSizeConflict cstyles markStyle) of
          (Just _, Just d) -> inKey "mark-size" (failAt (keyPosition v "mark-size") (T.unpack (markSizeConflictMessage markStyle d)))
          _ -> pure notes
    -- the endnotes (root ADR 0412)
    endnotes <- fromMaybe defaultEndnotes <$> optKey "endnotes"
    side <- optKey "sidenotes"
    Figures fnum fgap fcolor <- fromMaybe (Figures Nothing Nothing Nothing) <$> optKey "figures"
    TablesSec tnum tcap <- fromMaybe (TablesSec Nothing Nothing) <$> optKey "tables"
    ColorSec intent swatches <- fromMaybe (ColorSec Nothing Map.empty) <$> optKey "color"
    masters <- fromMaybe Map.empty <$> optKey "masters"
    -- the text frames (root ADR 0438)
    frames <- fromMaybe Map.empty <$> optKey "frames"
    -- the outlines of figures (root ADR 0464)
    outlines <- fromMaybe Map.empty <$> optKey "outlines"
    (_ :: Maybe VerseV) <- optKey "verse"
    TocSec leader <- fromMaybe (TocSec Nothing) <$> optKey "toc"
    printingFormat <- optKeyOf "printings" (parseTableFromValue (optKeyOf "format" (withValue printingTemplate)))
    ListsSec lists <- fromMaybe (ListsSec defaultListStyle) <$> optKey "lists"
    -- the built-in sets cannot be defined again (docs/adr ADR 0019); the error is at the set
    akiSets <-
      fmap (fromMaybe Map.empty) . optKeyOf "aki-sets" $ \v -> do
        sets <- fromValue v
        case filter (`elem` builtinAkiSetNames) (Map.keys sets) of
          (n : _) -> inKey n (failAt (keyPosition v n) (T.unpack (akiError ("組み込みのアキ量のセットと同じ名前です。based-on で引き継いだ別の名前のセットを作ります: " <> n))))
          [] -> pure sets
    index <- fmap (\(IndexSec ix) -> ix) <$> optKey "index"
    bibliography <- fromMaybe Bib.defaultBibliography <$> optKeyOf "bibliography" (BibParser.bibliographyOf (fmap (\(DimV dimension) -> dimension) . fromValue))
    CodeSec code <- fromMaybe (CodeSec defaultCodeStyle) <$> optKey "code"
    let hiddenDefault = defaultHiddenFolio {hfEnabled = maybe True ((/= SinglePage) . pageLayout) page}
    hidden <- fmap (fromMaybe hiddenDefault) . optKeyOf "hidden-folio" $ \v -> do
      h <- fromValue v
      let enabledWritten = case v of
            Table' _ (MkTable t) -> Map.member "enabled" t
            _ -> False
      pure (if not enabledWritten then h {hfEnabled = hfEnabled hiddenDefault} else h)
    let d = defaultStyle
    pure
      Style
        { stPage = page,
          stLayoutValues = Map.empty,
          stFonts = fonts,
          stCharStyles = markSizeOver nms nmst (Map.unionWith overChar cstyles builtinCharStyles),
          stParaStyles = Map.unionWith overPara pstyles builtinParaStyles,
          stSeparators = separators,
          stHeadings = Map.fromList hs,
          stComposition = comp,
          stNumbersVertical = fromMaybe (stNumbersVertical d) nv,
          stNumbersRefPage = nrp,
          stNotesPlacement = maybe (stNotesPlacement d) (\p -> if p == "chapter-end" then PlaceChapterEnd else PlaceFoot) np,
          stNotesNumbering = fromMaybe (stNotesNumbering d) nn,
          stNotesRule = nr,
          stNotesMarkSize = nms,
          stNotesMarkFormat = fromMaybe (stNotesMarkFormat d) nmf,
          stNotesMarkFlat = nshape == Just "flat",
          stNotesMarkStyle = fromMaybe (stNotesMarkStyle d) nmst,
          stNotesBodyMarkStyle = nbst,
          stNotesBodyStyle = nbody,
          stNotesHeadingStyle = nhead,
          stFootnoteBodyStyle = fbody,
          stChapterEndBodyStyle = ebody,
          stChapterEndHeadingStyle = ehead,
          stEndnotes = endnotes,
          stSidenotes = side,
          stFigureNumber = fromMaybe (stFigureNumber d) fnum,
          stFigureColor = fcolor,
          stTableNumber = fromMaybe (stTableNumber d) tnum,
          stTableCaption = if tcap == Just "below" then CaptionBelow else CaptionAbove,
          stWrapGap = fromMaybe (stWrapGap d) fgap,
          stIntent = T.unpack <$> intent,
          stSwatches = swatches,
          stMasters = masters,
          stFrames = frames,
          stOutlines = outlines,
          stTocLeader = fromMaybe (stTocLeader d) leader,
          stPrintingsFormat = fromMaybe Nothing printingFormat,
          stLists = lists,
          stAkiSets = akiSets,
          stIndex = index,
          stBibliography = bibliography,
          stCode = code,
          stHiddenFolio = hidden
        }
    where
      -- the levels 1 to 6 (docs/adr/0188)
      headingLevel v (k, h) = case T.unpack k of
        [c] | c >= '1', c <= '6' -> pure (fromEnum c - fromEnum '0', h)
        _ -> inKey k (failAt (keyPosition v k) ("見出しの段は 1 から 6 のどれかです: " <> T.unpack k))

negativeDim :: Dim -> Bool
negativeDim = \case
  Abs x -> x < 0
  Zw r -> r < 0

{- | Whether a number format reads (docs/adr/0177): the slots @{n}@,
@{1}@, @{2}@ and @{chapter}@, each with a notation of the table after a
colon or none, and the escapes.
-}
validNumberFormat :: Text -> Bool
validNumberFormat = either (const False) (const True) . parseNumberFormatText

{- | What is wrong with the number format of a heading of a level
(docs/adr/0188): one that does not read, or a slot @{k}@ of a level k not
above the heading's, whose value would always be empty.
-}
headingFormatError :: Int -> Text -> Maybe Text
headingFormatError l f = case parseHeadingNumberFormatText f of
  Left _ -> Just ("番号の書式が不正です: " <> f)
  Right ps -> case [k + 1 | PNumber (SlotLevel k) _ <- ps, k + 1 >= l] of
    k : _ -> Just ("見出しの番号の書式の {" <> T.pack (show k) <> "} は上の階層の番号です。階層 " <> T.pack (show l) <> " の見出しには書けません: " <> f)
    [] -> Nothing

{- | The position of the value at a path of a TOML table; without one,
that of the table the path ends in (golem-project ADR 0008).
-}
checkPosition :: Table' Position -> [Scope] -> Maybe Position
checkPosition top path = valueAt path <|> (case reverse path of _ : parent@(_ : _) -> valueAt (reverse parent); _ -> Nothing)
  where
    valueAt = fmap valueAnn . go (Table' (Position 0 1 1) top)
    go v = \case
      [] -> Just v
      ScopeKey k : rest | Table' _ (MkTable t) <- v -> Map.lookup k t >>= \(_, x) -> go x rest
      ScopeIndex i : rest | List' _ xs <- v, i >= 0, (x : _) <- drop i xs -> go x rest
      _ -> Nothing

{- | Parses style.toml and checks what can be checked without the
filesystem.
-}

{- | Resolve typed layout values in the TOML tree while retaining each use's
original position (ADR 0346). The declaration table is removed only after
its names and values have been checked.
-}
data QuantityKind = LengthKind | AkiKind | CountKind deriving stock (Eq, Show)

data QuantityValue = QuantityText Text | QuantityCount Integer deriving stock (Eq, Show)

resolveStyleValues :: FileId -> Text -> Table' Position -> Either Diagnostic (Table' Position, Map Text (QuantityKind, QuantityValue))
resolveStyleValues fid src (MkTable root) = do
  definitions <- case Map.lookup "values" root of
    Nothing -> Right Map.empty
    Just (_, Table' _ (MkTable kinds)) -> do
      entries <- fmap concat . traverse typeEntries $ Map.toList kinds
      foldM insert Map.empty (sortOn (place . third) entries)
    Just (_, v) -> Left (bad "G03256" (valueAnn v) "values には length、aki、count の表を書きます")
  resolved <- foldM (\cache name -> snd <$> resolveName definitions cache [] name) Map.empty (Map.keys definitions)
  MkTable changed <- rewrite definitions [] resolved (MkTable (Map.delete "values" root))
  pure (MkTable changed, resolved)
  where
    typeEntries (kindName, (_, v)) = case (kindName, v) of
      ("length", Table' _ (MkTable entries)) -> Right [(name, LengthKind, pos, value) | (name, (pos, value)) <- Map.toList entries]
      ("aki", Table' _ (MkTable entries)) -> Right [(name, AkiKind, pos, value) | (name, (pos, value)) <- Map.toList entries]
      ("count", Table' _ (MkTable entries)) -> Right [(name, CountKind, pos, value) | (name, (pos, value)) <- Map.toList entries]
      _ -> Left (bad "G03256" (valueAnn v) ("values." <> kindName <> " は length、aki、count の表にします"))
    third (_, _, x, _) = x
    place (Position _ line column) = (line, column)
    insert defs (name, kind, pos, value)
      | not (validName name) || reservedName name = Left (bad "G03255" pos ("値の名前が正しくありません: " <> name))
      | Map.member name defs = Left (bad "G03254" pos ("値の名前を重複して登録しています: " <> name))
      | otherwise = Right (Map.insert name (kind, value) defs)
    validName name = case T.uncons name of
      Just (first, rest) -> isAsciiLower first && T.all (\c -> isAsciiLower c || isDigit c || c == '-') rest
      Nothing -> False
    reservedName name = name `elem` ["pt", "in", "mm", "Q", "H", "zw", "ベタ", "全角", "二分", "三分", "四分", "五分", "六分", "八分", "二分四分"]
    bad code pos = diagnostic code Error (positionSpan fid src (Just pos))
    resolveName defs cache stack name = case Map.lookup name cache of
      Just result -> Right (result, cache)
      Nothing -> case Map.lookup name defs of
        Nothing -> Left (bad "G03257" (Position 0 1 1) ("値の名前がありません: " <> name))
        Just (kind, value)
          | name `elem` stack -> Left (bad "G03256" (valueAnn value) ("値の宣言が循環しています: " <> T.intercalate " → " (reverse (name : stack))))
          | otherwise -> do
              (resolved, cache') <- resolveValue defs cache (name : stack) kind value
              let result = (kind, resolved)
              Right (result, Map.insert name result cache')
    resolveValue defs cache stack kind value = case value of
      Integer' pos n
        | kind == CountKind, n >= 0, n <= toInteger maxNaturalInt -> Right (QuantityCount n, cache)
        | kind /= CountKind, n == 0 -> Right (QuantityText "0", cache)
        | otherwise -> Left (bad "G03256" pos "宣言の値が種類に合いません")
      Text' pos raw -> term defs cache stack kind pos (T.strip raw)
      _ -> Left (bad "G03256" (valueAnn value) "宣言の値が種類に合いません")
    term defs cache stack kind pos raw = case kind of
      LengthKind
        | Just _ <- parseSignedDim raw -> Right (QuantityText raw, cache)
        | validName raw -> reference defs cache stack kind pos raw
        | otherwise -> Left (bad "G03256" pos ("長さの宣言値が正しくありません: " <> raw))
      AkiKind
        | Just _ <- parseAki raw -> Right (QuantityText raw, cache)
        | validName raw -> reference defs cache stack kind pos raw
        | otherwise -> Left (bad "G03256" pos ("アキ量の宣言値が正しくありません: " <> raw))
      CountKind -> do
        (values, cache') <-
          foldM
            ( \(values, current) atom -> do
                (n, next) <- countAtom current atom
                Right (n : values, next)
            )
            ([], cache)
            (T.splitOn "+" raw)
        let total = sum values
        if total <= toInteger maxNaturalInt then Right (QuantityCount total, cache') else Left (bad "G03256" pos "行数が上限を超えています")
        where
          countAtom current atom
            | let t = T.strip atom, not (T.null t), T.all isDigit t = Right (read (T.unpack (T.strip atom)), current)
            | validName (T.strip atom) = do
                (v, next) <- reference defs current stack CountKind pos (T.strip atom)
                case v of
                  QuantityCount n -> Right (n, next)
                  _ -> Left (bad "G03256" pos "行数の宣言値が正しくありません")
            | otherwise = Left (bad "G03256" pos ("行数の宣言値が正しくありません: " <> raw))
    reference defs cache stack wanted pos name = do
      case Map.lookup name defs of
        Nothing -> Left (bad "G03257" pos ("値の名前がありません: " <> name))
        Just _ -> do
          ((actual, resolved), next) <- resolveName defs cache stack name
          if actual == wanted then Right (resolved, next) else Left (bad "G03258" pos ("値 " <> name <> " の種類が違います: 要求 " <> kindText wanted <> "、実際 " <> kindText actual))
    kindText = \case
      LengthKind -> "length"
      AkiKind -> "aki"
      CountKind -> "count"
    expected = quantityKindAt
    rewrite defs path names (MkTable entries) = MkTable <$> Map.traverseWithKey (\key (pos, value) -> (pos,) <$> rewriteValue defs (path <> [key]) names value) entries
    rewriteValue defs path names = \case
      Table' pos entries -> Table' pos <$> rewrite defs path names entries
      List' pos xs -> List' pos <$> traverse (rewriteValue defs path names) xs
      Text' pos raw
        | isParagraphSpacingPath path,
          isJust (parseSignedDim raw) ->
            Right (Text' pos raw)
      Text' pos "auto"
        | lastMayText path == Just "line-pitch",
          "paragraph-styles" `elem` path ->
            Right (Text' pos "auto")
      Text' pos raw
        | isParagraphSpacingPath path,
          Just (LengthKind, QuantityText value) <- Map.lookup raw names ->
            Right (Text' pos value)
      Text' pos raw
        | isParagraphSpacingPath path || isParagraphPitchPath path,
          validName raw,
          Map.notMember raw names ->
            Right (Text' pos raw)
      Text' pos raw
        | Just CountKind <- expected path,
          T.all (\c -> isDigit c || c == '+' || c == ' ' || c == '-' || isAsciiLower c) raw,
          not (T.null raw) -> do
            result <- fst <$> term defs names [] CountKind pos (T.strip raw)
            case result of
              QuantityCount n -> Right (Integer' pos n)
              _ -> Right (Text' pos raw)
      Text' pos raw
        | Just kind <- expected path,
          validName raw -> case Map.lookup raw names of
            Nothing -> Left (bad "G03257" pos ("値の名前がありません: " <> raw))
            Just (actual, item)
              | actual /= kind -> Left (bad "G03258" pos ("値 " <> raw <> " の種類が違います: 要求 " <> kindText kind <> "、実際 " <> kindText actual))
              | otherwise -> Right (case item of QuantityText t -> Text' pos t; QuantityCount n -> Integer' pos n)
      value -> Right value

quantityKindAt :: [Text] -> Maybe QuantityKind
quantityKindAt path = case nodeAt styleSchema path of
  Just (NValue LDimension) -> Just LengthKind
  Just (NEither [NValue (LEnum ["auto"]), NValue LDimension]) -> Just LengthKind
  Just (NEither [NValue LInteger, NValue LDimension]) -> Just CountKind
  Just (NValue LInteger) | lastMay path `elem` map Just ["lines", "keep-first-lines", "keep-last-lines", "keep-with-next", "space-before", "space-after", "space-between"] -> Just CountKind
  _ | lastMay path `elem` map Just ["optimum", "minimum", "maximum"], "aki-sets" `elem` path -> Just AkiKind
  _ -> Nothing
  where
    lastMay [] = Nothing
    lastMay xs = Just (last xs)

isParagraphSpacingPath :: [Text] -> Bool
isParagraphSpacingPath path = "paragraph-styles" `elem` path && lastMayText path `elem` map Just ["space-before", "space-after", "space-between"]

isParagraphPitchPath :: [Text] -> Bool
isParagraphPitchPath path = "paragraph-styles" `elem` path && lastMayText path == Just "line-pitch"

lastMayText :: [a] -> Maybe a
lastMayText [] = Nothing
lastMayText xs = Just (last xs)

{- | Typed declaration and reference spans in style.toml, as UTF-8 byte
offsets. The last flag marks a declaration (ADR 0346).
-}
layoutValueSites :: Text -> [(Text, Text, Int, Int, Bool)]
layoutValueSites src = case Toml.parse src of
  Left _ -> []
  Right root -> declarations root <> uses [] root
  where
    declarations (MkTable root) = case Map.lookup "values" root of
      Just (_, Table' _ (MkTable kinds)) ->
        [ (kind, name, start, start + BS.length (TE.encodeUtf8 name), True)
        | (kind, (_, Table' _ (MkTable entries))) <- Map.toList kinds,
          kind `elem` ["length", "aki", "count"],
          (name, (pos, _)) <- Map.toList entries,
          Just start <- [findName pos (T.length name + 2) name]
        ]
      _ -> []
    known = [(kind, name) | (kind, name, _, _, True) <- case Toml.parse src of Right root -> declarations root; Left _ -> []]
    uses path (MkTable entries) =
      concat
        [ walk (path <> [key]) value
        | (key, (_, value)) <- Map.toList entries
        ]
    walk path = \case
      Table' _ tab -> uses path tab
      List' _ xs -> concatMap (walk path) xs
      Text' pos raw ->
        [ (kind, name, start, start + BS.length (TE.encodeUtf8 name), False)
        | kind <- if isParagraphSpacingPath path then ["length", "count"] else catMaybes [kindAt path],
          (kind', name) <- known,
          kind' == kind,
          start <- findNames pos (T.length raw + 2) name
        ]
      _ -> []
    kindAt path = case path of
      ["values", "length", _] -> Just "length"
      ["values", "aki", _] -> Just "aki"
      ["values", "count", _] -> Just "count"
      _ -> fmap kindText (quantityKindAt path)
    kindText = \case
      LengthKind -> "length"
      AkiKind -> "aki"
      CountKind -> "count"
    findName pos width name = case findNames pos width name of
      x : _ -> Just x
      [] -> Nothing
    findNames pos width name = case positionSpan (FileId 0) src (Just pos) of
      sp -> scan (spanStart sp) (T.take width (TE.decodeUtf8Lenient (BS.drop (spanStart sp) (TE.encodeUtf8 src))))
      where
        scan off text = case T.breakOn name text of
          (_, rest) | T.null rest -> []
          (before, rest) ->
            let start = off + BS.length (TE.encodeUtf8 before)
                after = T.drop (T.length name) rest
                boundary c = isAsciiLower c || isDigit c || c == '-'
                leftOk = T.null before || not (boundary (T.last before))
                rightOk = T.null after || not (boundary (T.head after))
             in [start | leftOk && rightOk] <> scan (start + BS.length (TE.encodeUtf8 name)) after

parseStyle :: FileId -> Text -> Either [Diagnostic] Style
parseStyle fid src = do
  case styleLegacyErrors fid src of
    [] -> pure ()
    ds -> Left ds
  (s0, names) <- case Toml.parse src of
    Left _ -> (,Map.empty) <$> either (Left . map akiCode) Right (decodeStrictWith styleSchema "G03006" codeAt fid src)
    Right tab -> do
      (resolved, values) <- either (Left . pure) Right (resolveStyleValues fid src tab)
      (,values) <$> either (Left . map akiCode) Right (decodeStrictTableWith styleSchema codeAt fid src resolved)
  let s = sited s0 {stIndex = (\ix -> ix {ixColumnsAt = columnsAt}) <$> stIndex s0, stLayoutValues = names}
  -- the same code and message once, at the path that comes first (golem-project ADR 0008);
  -- missing heading references are per value instead (root ADR 0468 I5)
  case nubBy (\(c, path, m) (c', path', m') -> (c, m) == (c', m') && (c /= "G03302" || path == path')) [(code, path, m) | (code, _, path, m) <- styleChecks "style.toml の" s] of
    [] -> Right s
    ds -> Left [(diagnostic code Error (at path) m) {diagFacts = factsOf s code} | (code, path, m) <- ds]
  where
    -- the facts of G03029 (golem-driver ADR 0041); the other checks have none
    factsOf st = \case
      "G03029" -> concat [fs | (_, _, fs) <- hiddenFolioChecks (effectiveHiddenFolio st)]
      _ -> []
    tree = either (const Nothing) Just (Toml.parse src)
    -- the span of the value to fix, of its table, or the start of the file
    at = styleSpanAt fid src
    {- each feature with where it is written, for G08103 (docs/adr/0268):
    the built-in styles have none, so the features of a style are those of
    its table, in order -}
    sited st =
      st
        { stFonts = Map.mapWithKey (\r fr -> fr {frFeatures = siteAll ["fonts", r] (frFeatures fr)}) (stFonts st),
          stCharStyles = Map.mapWithKey (\n d -> d {csFeatures = siteAll ["character-styles", n] (csFeatures d)}) (stCharStyles st),
          stParaStyles = Map.mapWithKey (\n d -> d {psFeatures = siteAll ["paragraph-styles", n] (psFeatures d)}) (stParaStyles st)
        }
    siteAll prefix fs =
      [ f {ftSite = maybe SiteNone (\(Position _ l c) -> SiteToml l c) (tree >>= \t -> checkPosition t (map ScopeKey (prefix <> ["features"]) <> [ScopeIndex i]))}
      | (i, f) <- zip [0 ..] fs
      ]
    -- where the value of [index] columns starts, for G07044 (docs/adr ADR 0025)
    columnsAt = spanStart (at [ScopeKey "index", ScopeKey "columns"])
    -- an aki amount wrong in any key is G03020 (docs/adr ADR 0019)
    akiCode d
      | akiError "" `T.isPrefixOf` diagMessage d = d {diagCode = DiagnosticCode "G03020"}
      | otherwise = d
    -- errors of the page size are G03017 (ADR 0005)
    codeAt = \case
      ScopeKey "page" : ScopeKey "size" : _ -> "G03017"
      -- errors of [lists] are G03022 (golem-driver ADR 0013)
      ScopeKey "lists" : _ -> "G03022"
      -- errors of [aki-sets] are G03020 (docs/adr ADR 0019)
      ScopeKey "aki-sets" : _ -> "G03020"
      -- the values of [index] are G03025, an unknown key G03006 (docs/adr ADR 0025)
      ScopeKey "index" : ScopeKey k : _ | k `elem` ["columns", "column-gap", "section-headings"] -> "G03025"
      -- the contents of a running head are G03014, the retired running-head of a heading G03019 (golem-driver ADR 0014)
      ScopeKey "masters" : _ : ScopeKey "running-head" : ScopeKey k : _ | k `elem` ["content", "even", "odd"] -> "G03014"
      -- an unknown position of a running head or a folio is G03018 (golem-driver ADR 0016)
      ScopeKey "masters" : _ : ScopeKey k : ScopeKey "position" : _ | k `elem` ["running-head", "folio"] -> "G03018"
      ScopeKey "headings" : _ : ScopeKey "running-head" : _ -> "G03019"
      -- the keys of kerning, tracking and baseline shift are G03021 (docs/adr/0020)
      ScopeKey t : _ : ScopeKey k : _ | t `elem` ["character-styles", "paragraph-styles"], k `elem` featureKeys -> "G03021"
      -- an element of features that does not read is G03124 (docs/adr/0268)
      [ScopeKey t, _, ScopeKey "features", ScopeIndex _] | t `elem` ["fonts", "character-styles", "paragraph-styles"] -> "G03124"
      -- a generic-family that is no generic family is G03281 (docs/adr/0423)
      [ScopeKey "fonts", _, ScopeKey "generic-family"] -> "G03281"
      _ -> "G03006"

{- | The checks of the styles of a 'Style' (docs/adr ADR 0005, 0006, 0014):
the code, the name of the style it is about (empty when it is about no
style), the path of the value to fix in style.toml (golem-project ADR
0008) and the message. @owner@ starts the message of G03013: where the
definitions were written. Each rule is a function of its own; the order
of the diagnostics is that of the rules here (docs/adr/0173).
-}
styleChecks :: Text -> Style -> [(Text, Text, [Scope], Text)]
styleChecks owner s =
  numberFormatChecks s
    <> styleNameChecks s
    <> separatorChecks s
    <> compositionChecks s
    <> hyphenationExceptionChecks s
    <> codeStyleChecks s
    <> paragraphDimensionChecks s
    <> ruleStyleChecks s
    <> singlePageChecks s
    <> frameChecks s
    <> outlineChecks s
    <> [("G03029", "", path, m) | (path, m, _) <- hiddenFolioChecks (effectiveHiddenFolio s)]
    <> fontRoleChecks s
    <> styleReferenceChecks owner s
    <> regexStyleChecks owner s
    <> paraSizeChecks s
    <> firstLineIndentChecks s
    <> opticalKerningChecks s
    <> spineAlignChecks s
    <> markPositionChecks s
    <> endnoteChecks s
    <> dropFitChecks s
    <> BibParser.bibliographyChecks (stBibliography s)
    <> [("G03302", "", styleKeys ["headings", T.pack (show level), "paragraph-style"], "見出しの paragraph-style が指す段落スタイル " <> name <> " がありません") | (level, h) <- Map.toAscList (stHeadings s), Just name <- [hsParagraphStyle h], Map.notMember name (stParaStyles s)]

{- | G03301 (root ADR 0466): a paragraph style that has drop-lines and
fit-characters, through based-on, once for each such style, at its
definition; its paragraphs are set as without the two ('fitCharacters').
-}
dropFitChecks :: Style -> [(Text, Text, [Scope], Text)]
dropFitChecks s =
  [ ("G03301", n, [ScopeKey "paragraph-styles", ScopeKey n], "段落スタイル " <> n <> " は drop-lines と fit-characters の両方を持っています。どちらか一方を書きます")
  | n <- Map.keys (stParaStyles s),
    Just d <- [paraStyle s (Just n)],
    isJust (psDropLines d),
    isJust (psFitCharacters d)
  ]

{- | The fit-characters of a resolved paragraph style (root ADR 0466):
none when the style has drop-lines too, which is G03301 and sets the
paragraphs as without either.
-}
fitCharacters :: ParaStyleDef -> Maybe Int
fitCharacters d = if isJust (psDropLines d) then Nothing else psFitCharacters d

{- | G03278 (root ADR 0412): [endnotes] numbering = "page"; a list at the
end of a chapter has no page to number its endnotes by.
-}
endnoteChecks :: Style -> [(Text, Text, [Scope], Text)]
endnoteChecks s =
  [ ("G03278", "", styleKeys ["endnotes", "numbering"], "章末の注にはページごとの番号を使えません。[endnotes] の numbering には \"chapter\"、\"file\"、\"book\" のどれかを書きます")
  | enNumbering (stEndnotes s) == NumberPerPage
  ]

paragraphDimensionChecks :: Style -> [(Text, Text, [Scope], Text)]
paragraphDimensionChecks s =
  [ ("G03006", "code", paraKey "code" "line-pitch", "code に line-pitch は指定できません")
  | Just d <- [Map.lookup "code" (stParaStyles s)],
    isJust (psLinePitch d)
  ]
    <> [ ("G03006", n, paraKey (writtenBy n key) key, "格子モードでは " <> key <> " に寸法を指定できません。page.grid.alignment = \"free\" を選んでください")
       | maybe True ((== AlignGrid) . gridAlignment) (stPage s >>= pageGrid),
         n <- Map.keys (stParaStyles s),
         n /= "code",
         Just d <- [paraStyle s (Just n)],
         (key, present) <- [("line-pitch", isPitchDim (psLinePitch d)), ("space-between", isJust (psSpaceBetweenDim d)), ("space-before", isJust (psSpaceBeforeDim d)), ("space-after", isJust (psSpaceAfterDim d))],
         present
       ]
    <> [ ("G03006", n, paraKey n "line-pitch", "line-pitch は sp に変換した後も正の値が必要です")
       | n <- Map.keys (stParaStyles s),
         Just d <- [paraStyle s (Just n)],
         isPitchDim (psLinePitch d),
         maybe False (<= 0) (resolvedParagraphPitch s d)
       ]
  where
    isPitchDim (Just (PitchDim _)) = True
    isPitchDim _ = False
    writtenBy n key = case [name | (name, d) <- namedChainOf paraParent (stParaStyles s) n, hasKey key d] of
      name : _ -> name
      [] -> n
    hasKey "line-pitch" = isJust . psLinePitch
    hasKey "space-between" = isJust . psSpaceBetweenDim
    hasKey "space-before" = isJust . psSpaceBeforeDim
    hasKey "space-after" = isJust . psSpaceAfterDim
    hasKey _ = const False

{- | G03125 (docs/adr/0269): the character style of the marks of notes in
the text (mark-style, or else note-mark) whose based-on chain resolves
position to other than normal, at the position of the definition that
writes it. [notes] places the marks.
-}
markPositionChecks :: Style -> [(Text, Text, [Scope], Text)]
markPositionChecks s =
  [ ("G03125", name, charKey definer "position", "注の印の文字スタイル " <> name <> " の position は \"normal\" だけを書けます（印の位置は [notes] で決まります）")
  | name <- nub [stNotesMarkStyle s, enMarkStyle (stEndnotes s)],
    (definer, d) <- take 1 [nd | nd@(_, d') <- namedChainOf (const csBasedOn) (stCharStyles s) name, isJust (csPosition d')],
    csPosition d /= Just P.PositionNormal
  ]

-- | The path of a key of style.toml.
styleKeys :: [Text] -> [Scope]
styleKeys = map ScopeKey

-- | The path of a key of a paragraph style.
paraKey :: Text -> Text -> [Scope]
paraKey n k = styleKeys ["paragraph-styles", n, k]

-- | The path of a key of a character style.
charKey :: Text -> Text -> [Scope]
charKey n k = styleKeys ["character-styles", n, k]

-- | The first key of two that is written, the second when neither is.
firstWritten :: (Text -> [Scope]) -> Bool -> Text -> Text -> [Scope]
firstWritten at written a b = if written then at a else at b

-- | G03006: the number formats of figures, listings, headings and folios (docs/adr/0177).
numberFormatChecks :: Style -> [(Text, Text, [Scope], Text)]
numberFormatChecks s =
  [ ("G03006", "", path, m)
  | (path, m) <-
      [ (path, "番号の書式が不正です: " <> f)
      | (path, f) <-
          (styleKeys ["figures", "number"], stFigureNumber s)
            : (styleKeys ["code", "number"], cdNumber (stCode s))
            : (styleKeys ["tables", "number"], stTableNumber s)
            -- the format of a folio reads as the other number formats (docs/adr/0177)
            : [(styleKeys ["masters", m, "folio", "format"], f) | (m, MasterDef {mdFolio = Just (_, f)}) <- Map.toList (stMasters s)],
        not (validNumberFormat f)
      ]
        <> [ (styleKeys ["headings", T.pack (show l), "number"], m)
           | (l, HeadingStyle {hsNumber = Just n}) <- Map.toList (stHeadings s),
             Just m <- [headingFormatError l n]
           ]
        -- a listing number has a placeholder (golem-driver ADR 0023)
        <> [(styleKeys ["code", "number"], "[code] の number には {n} などの差し込みを書きます: " <> cdNumber (stCode s)) | not ("{" `T.isInfixOf` cdNumber (stCode s))]
        -- likewise a table number (docs/adr/0262)
        <> [(styleKeys ["tables", "number"], "[tables] の number には {n} などの差し込みを書きます: " <> stTableNumber s) | not ("{" `T.isInfixOf` stTableNumber s)]
  ]

-- | G03006: the names of the character and paragraph styles.
styleNameChecks :: Style -> [(Text, Text, [Scope], Text)]
styleNameChecks s =
  [("G03006", n, styleKeys [kind, n], "スタイルの名前は英小文字で始まり、英小文字、数字、- だけからなります: " <> n) | (kind, n) <- map ("character-styles",) (Map.keys (stCharStyles s)) <> map ("paragraph-styles",) (Map.keys (stParaStyles s)) <> map ("separators",) (Map.keys (stSeparators s)) <> map ("frames",) (Map.keys (stFrames s)), not (validStyleName n)]

separatorChecks :: Style -> [(Text, Text, [Scope], Text)]
separatorChecks s =
  [ ("G03006", n, styleKeys ["separators", n, "character-style"], "区切りの文字スタイルがありません: " <> name)
  | (n, SeparatorText _ _ _ _ (Just name)) <- Map.toList (stSeparators s),
    Map.notMember name (stCharStyles s)
  ]
    <> [ ("G03006", n, styleKeys ["separators", n, "rule", "color"], "区切りの罫線のスウォッチがありません: " <> color)
       | (n, SeparatorRule _ _ _ RuleSpec {rsColor = Just color}) <- Map.toList (stSeparators s),
         Map.notMember color (stSwatches s)
       ]
    <> [ ("G03006", n, styleKeys ["separators", n, "rule", "length"], "区切りの罫線の長さが版面の行長を超えます")
       | Just Grid {gridFontSize = Abs fs, gridCharacters = chars} <- [stPage s >>= pageGrid],
         (n, SeparatorRule _ _ _ RuleSpec {rsLength = Just len}) <- Map.toList (stSeparators s),
         dimToSp fs len > fromIntegral chars * fs
       ]

{- | G03126 to G03130 (docs/adr ADR 0272): the tags and the words of
[composition.hyphenation-exceptions], each at its value.
-}
hyphenationExceptionChecks :: Style -> [(Text, Text, [Scope], Text)]
hyphenationExceptionChecks s =
  let lists = compHyphenationExceptions (stComposition s)
      keys = Map.keys lists
      at k = styleKeys ["composition", "hyphenation-exceptions", k]
      wrongKeys = exceptionTagErrors keys
   in [(code, "", at (keys !! i), m) | (i, code, m) <- wrongKeys]
        <> [ (code, "", at k <> [ScopeIndex i], m)
           | (j, (k, ws)) <- zip [0 ..] (Map.toList lists),
             j `notElem` [i | (i, _, _) <- wrongKeys],
             (i, code, m) <- exceptionWordErrors ws
           ]

{- | The tags of lists of hyphenation exceptions that are wrong (docs/adr
ADR 0272), by their index: G03126 for a tag not of the form of a language
tag, G03130 for a tag that differs from one before it only in case.
-}
exceptionTagErrors :: [Text] -> [(Int, Text, Text)]
exceptionTagErrors tags =
  [ e
  | (i, t) <- zip [0 ..] tags,
    e <-
      take 1 $
        [(i, "G03126", "分綴の例外の一覧のキーが言語のタグの形ではありません: " <> t) | not (isLanguageTag t)]
          <> [(i, "G03130", "大文字と小文字だけが違う言語のタグの一覧が二つあります: " <> t) | T.toLower t `elem` map T.toLower (take i tags)]
  ]

{- | The words of a list of hyphenation exceptions that are wrong (docs/adr
ADR 0272), by their index, the first error of each only: G03127 for a
character that is neither a letter nor a hyphen (an empty word among
them), G03128 for a hyphen at an end or two in a row, G03129 for a word
the list has before it (in lower case, without its hyphens).
-}
exceptionWordErrors :: [Text] -> [(Int, Text, Text)]
exceptionWordErrors ws =
  [ e
  | (i, w) <- zip [0 ..] ws,
    e <-
      take 1 $
        [(i, "G03127", "分綴の例外の語には字と - だけを書きます: " <> w) | T.null w || T.any (\c -> c /= '-' && not (isLetter c)) w]
          <> [(i, "G03128", "分綴の例外の語の - が端にあるか、二つ続いています: " <> w) | "-" `T.isPrefixOf` w || "-" `T.isSuffixOf` w || "--" `T.isInfixOf` w]
          <> [(i, "G03129", "同じ語を二度書いています: " <> w) | key w `elem` map key (take i ws)]
  ]
  where
    key = T.toLower . T.filter (/= '-')

-- | G03006: the ranges of the values of [composition].
compositionChecks :: Style -> [(Text, Text, [Scope], Text)]
compositionChecks s =
  [ ("G03006", "", path, m)
  | (path, m) <-
      [ (styleKeys ["composition", "explicit-hyphen-penalty"], "explicit-hyphen-penalty は -9999 から 10000 までです: " <> T.pack (show p))
      | let p = compExplicitHyphenPenalty (stComposition s),
        p < -9999 || p > 10000
      ]
        <> [ (styleKeys ["composition", "number-unit-penalty"], "number-unit-penalty は -9999 から 10000 までです: " <> T.pack (show p))
           | let p = compNumberUnitPenalty (stComposition s),
             p < -9999 || p > 10000
           ]
        <> [ (styleKeys ["composition", "ruby", "overhang"], "ルビのかけの量は 0 以上です（[composition.ruby] の overhang）")
           | negativeDim (rdOverhang (compRuby (stComposition s)))
           ]
  ]

{- | G03006: the paragraph style code takes four keys; background and
padding are for code only; a padding is not negative (golem-driver ADR
0017).
-}
codeStyleChecks :: Style -> [(Text, Text, [Scope], Text)]
codeStyleChecks s =
  [ ("G03006", n, path, m)
  | (n, path, m) <-
      [ ("code", paraKey "code" k, "段落スタイル code に書けるキーは " <> T.intercalate "、" codeParaKeys <> " だけです: " <> T.intercalate ", " ks)
      | Just d <- [Map.lookup "code" (stParaStyles s)],
        ks@(k : _) <- [writtenOtherKeys d]
      ]
        -- the keys of a box are not for caption, sidenote, table and the entries of the table of contents (docs/adr/0271)
        <> [ (n, paraKey n k, "段落スタイル " <> n <> " には " <> T.intercalate "、" (map fst (boxKeysOf noParaDef)) <> " を書けません: " <> k)
           | (n, d) <- Map.toList (stParaStyles s),
             n `elem` noBoxStyles,
             k : _ <- [[k | (k, True) <- boxKeysOf d]]
           ]
        <> [(n, paraKey n "padding", "padding は 0 以上の寸法です") | (n, ParaStyleDef {psPadding = Just p}) <- Map.toList (stParaStyles s), negativeDim p]
        <> [(n, paraKey n "border-radius", "border-radius は 0 以上の寸法です") | (n, ParaStyleDef {psBorderRadius = Just r}) <- Map.toList (stParaStyles s), negativeDim r]
        -- a box and a rule are not written together, through based-on too (docs/adr/0271)
        <> [ (n, maybe (paraKey n "background") (boxRulePath n) (Map.lookup n (stParaStyles s)), "段落スタイル " <> n <> " には囲みと罫線を一緒に書けません")
           | n <- Map.keys (stParaStyles s),
             n `notElem` ("code" : noBoxStyles),
             Just d <- [paraStyle s (Just n)],
             hasBox d,
             isJust (join (psRuleBefore d)) || isJust (join (psRuleAfter d))
           ]
        -- the background and the padding of inline code are for code styles only (golem-driver ADR 0029)
        <> [ (n, firstWritten (charKey n) (isJust (csBackground d)) "background" "padding", "文字スタイルの background と padding は code と based-on で code に行き着く文字スタイルにだけ書けます: " <> n)
           | (n, d) <- Map.toList (stCharStyles s),
             not (isCodeCharStyle s n),
             isJust (csBackground d) || isJust (csPadding d)
           ]
        <> [(n, charKey n "padding", "文字スタイル " <> n <> " の padding は 0 以上の寸法です") | (n, CharStyleDef {csPadding = Just p}) <- Map.toList (stCharStyles s), negativeDim p]
        -- the wrap mark of inline code is for code styles only (golem-layout ADR 0034)
        <> [ (n, charKey n "wrap-mark", "文字スタイルの wrap-mark は code と based-on で code に行き着く文字スタイルにだけ書けます: " <> n)
           | (n, CharStyleDef {csWrapMark = Just _}) <- Map.toList (stCharStyles s),
             not (isCodeCharStyle s n)
           ]
        -- the width of a border is an absolute dimension (golem-driver ADR 0023, docs/adr/0271)
        <> [ (n, paraKey n "border-width", "border-width は mm、pt、Q、H、in の寸法で書きます")
           | (n, ParaStyleDef {psBorderWidth = Just w}) <- Map.toList (stParaStyles s),
             n `notElem` noBoxStyles,
             case w of
               Zw _ -> True
               Abs x -> x < 0
           ]
  ]
  where
    -- the rule the style writes, or else the key of the box it writes
    boxRulePath n d
      | isJust (psRuleBefore d) || isJust (psRuleAfter d) = firstWritten (paraKey n) (isJust (psRuleBefore d)) "rule-before" "rule-after"
      | otherwise = firstWritten (paraKey n) (isJust (psBackground d)) "background" "border"
    boxKeysOf d =
      [ ("background", isJust (psBackground d)),
        ("padding", isJust (psPadding d)),
        ("border", isJust (psBorder d)),
        ("border-width", isJust (psBorderWidth d)),
        ("border-style", isJust (psBorderStyle d)),
        ("border-sides", isJust (psBorderSides d)),
        ("border-radius", isJust (psBorderRadius d))
      ]
    writtenOtherKeys d =
      [ k
      | (k, written) <-
          [ ("based-on", isJust (psBasedOn d)),
            ("line-breaks", isJust (psLineBreaks d)),
            ("space-between", isJust (psSpaceBetween d) || isJust (psSpaceBetweenDim d)),
            ("number-title-separator", isJust (psNumberTitleSeparator d)),
            ("title-format", isJust (psTitleFormat d)),
            ("line-number-interval", isJust (psLineNumberInterval d)),
            ("indent", isJust (psIndent d)),
            ("first-line-indent", isJust (psFirstLineIndent d)),
            ("regex-styles", isJust (psRegexStyles d)),
            ("aki-set", isJust (psAkiSet d)),
            ("kerning", isJust (psKerning d)),
            ("tracking", isJust (psTracking d)),
            ("proportional-metrics", isJust (psProportional d)),
            ("baseline-shift", isJust (psBaselineShift d)),
            ("align", isJust (psAlign d)),
            ("space-before", isJust (psSpaceBefore d) || isJust (psSpaceBeforeDim d)),
            ("space-after", isJust (psSpaceAfter d) || isJust (psSpaceAfterDim d)),
            ("end-indent", isJust (psEndIndent d)),
            ("keep-with-next", isJust (psKeepWithNext d)),
            ("keep-all-lines", isJust (psKeepAllLines d)),
            ("keep-first-lines", isJust (psKeepFirstLines d)),
            ("keep-last-lines", isJust (psKeepLastLines d)),
            ("page-break", isJust (psPageBreak d)),
            ("line-adjustment", isJust (psLineAdjustment d)),
            ("stretch-limit", isJust (psStretchLimit d)),
            ("shrink-order", isJust (psShrinkOrder d)),
            ("stretch-order", isJust (psStretchOrder d)),
            ("next-style", isJust (psNextStyle d)),
            ("initial-style", isJust (psInitialStyle d)),
            ("opening-indent", isJust (psOpeningIndent d)),
            ("drop-lines", isJust (psDropLines d)),
            ("drop-gap", isJust (psDropGap d)),
            ("fit-characters", isJust (psFitCharacters d))
          ],
        written
      ]

{- | G03006: paragraph rules (golem-driver ADR 0027): not on caption,
sidenote and code; with a grid, a length left by the indents greater than
0.
-}
ruleStyleChecks :: Style -> [(Text, Text, [Scope], Text)]
ruleStyleChecks s =
  [ ("G03006", n, path, m)
  | (n, path, m) <-
      [ (n, rulePath n d, "段落スタイル " <> n <> " には rule-before と rule-after を書けません")
      | (n, d) <- Map.toList (stParaStyles s),
        n `elem` ["caption", "sidenote", "table", "code"],
        isJust (psRuleBefore d) || isJust (psRuleAfter d)
      ]
        <> case stPage s >>= pageGrid of
          Just Grid {gridFontSize = Abs fs, gridCharacters = chars} ->
            [ (n, maybe (paraKey n "rule-before") (rulePath n) (Map.lookup n (stParaStyles s)), "段落スタイル " <> n <> " の罫線の長さが 0 以下です。start-indent と end-indent を狭めてください")
            | n <- Map.keys (stParaStyles s),
              Just d <- [paraStyle s (Just n)],
              let size = maybe fs (dimToSp fs) (psSize d),
              Just r <- [join (psRuleBefore d), join (psRuleAfter d)],
              isNothing (rsLength r),
              fromIntegral chars * fs - dimToSp size (rsStartIndent r) - maybe 0 (dimToSp size) (rsEndIndent r) <= 0
            ]
          _ -> []
  ]
  where
    -- the rule written first of rule-before and rule-after
    rulePath n d = firstWritten (paraKey n) (isJust (psRuleBefore d)) "rule-before" "rule-after"

{- | G03008: font roles named outside [fonts] must exist (golem-driver ADR
0003, 0004; docs/adr ADR 0005); the role code of the styles code may be
missing: the body role sets code (golem-driver ADR 0017).
-}
fontRoleChecks :: Style -> [(Text, Text, [Scope], Text)]
fontRoleChecks s =
  [("G03008", n, path, "style.toml にないフォントの役割です: " <> r) | (n, path, r) <- roles, Map.notMember r (stFonts s)]
  where
    roles =
      [("", styleKeys ["headings", T.pack (show l), "font"], f) | (l, HeadingStyle {hsFont = Just f}) <- Map.toList (stHeadings s)]
        <> [(n, charKey n "font", f) | (n, CharStyleDef {csFont = Just f}) <- Map.toList (stCharStyles s), (n, f) /= ("code", "code")]
        <> [(n, paraKey n "font", f) | (n, ParaStyleDef {psFont = Just f}) <- Map.toList (stParaStyles s), (n, f) /= ("code", "code")]

{- | G03013: based-on names an existing style without a cycle; body has
none; colours exist (docs/adr ADR 0005). @owner@ starts the message.
-}
styleReferenceChecks :: Text -> Style -> [(Text, Text, [Scope], Text)]
styleReferenceChecks owner s =
  [("G03013", n, path, owner <> "スタイルの参照が不正です: " <> m) | (n, path, m) <- referenceChecks]
  where
    referenceChecks =
      let cs = stCharStyles s
          ps = stParaStyles s
          cyclic parent styles n = go [n] (Map.lookup n styles >>= parent n)
            where
              go seen = \case
                Nothing -> False
                Just m
                  | m `elem` seen -> True
                  | otherwise -> go (m : seen) (Map.lookup m styles >>= parent m)
          charCycle = [n | n <- Map.keys cs, cyclic (const csBasedOn) cs n]
          paraCycle = [n | n <- Map.keys ps, n /= "body", cyclic paraParent ps n]
          akiKnown n = n `elem` builtinAkiSetNames || Map.member n (stAkiSets s)
          akiCycle = [n | n <- Map.keys (stAkiSets s), cyclic (const asBasedOn) (stAkiSets s) n]
       in [ ("", styleKeys ["notes", k], "[notes] の " <> k <> " の文字スタイルがありません: " <> n)
          | -- the character styles of the marks of notes (docs/adr/0177)
            (k, Just n) <- [("mark-style", Just (stNotesMarkStyle s)), ("body-mark-style", stNotesBodyMarkStyle s)],
            Map.notMember n cs
          ]
            -- the paragraph styles of the bodies of notes and of the title of their list (docs/adr/0366)
            <> [ ("", styleKeys ["notes", k], "[notes] の " <> k <> " の段落スタイルがありません: " <> n)
               | (k, Just n) <- [("body-style", stNotesBodyStyle s), ("heading-style", stNotesHeadingStyle s)],
                 Map.notMember n ps
               ]
            <> [ ("", styleKeys ["notes", placement, key], "[notes." <> placement <> "] の " <> key <> " の段落スタイルがありません: " <> n)
               | (placement, key, Just n) <- [("footnote", "body-style", stFootnoteBodyStyle s), ("chapter-end", "body-style", stChapterEndBodyStyle s), ("chapter-end", "heading-style", stChapterEndHeadingStyle s)],
                 Map.notMember n ps
               ]
            -- the styles of [endnotes] (root ADR 0412)
            <> [ ("", styleKeys ["endnotes", k], "[endnotes] の " <> k <> " の文字スタイルがありません: " <> n)
               | (k, Just n) <- [("mark-style", Just (enMarkStyle (stEndnotes s))), ("body-mark-style", enBodyMarkStyle (stEndnotes s))],
                 Map.notMember n cs
               ]
            <> [ ("", styleKeys ["endnotes", k], "[endnotes] の " <> k <> " の段落スタイルがありません: " <> n)
               | (k, Just n) <- [("body-style", enBodyStyle (stEndnotes s)), ("heading-style", enHeadingStyle (stEndnotes s))],
                 Map.notMember n ps
               ]
            <> [("", styleKeys ["lists", "marker-style"], "[lists] の marker-style の文字スタイルがありません: " <> n) | Just n <- [lsMarkerStyle (stLists s)], Map.notMember n cs]
            <> [("", styleKeys ["sidenotes", "marker-style"], "[sidenotes] の marker-style の文字スタイルがありません: " <> n) | Just n <- [stSidenotes s >>= snMarkerStyle], Map.notMember n cs]
            <> [("", styleKeys ["composition", "ruby", "reading-style"], "[composition.ruby] の reading-style の文字スタイルがありません: " <> n) | Just n <- [rdReadingStyle (compRuby (stComposition s))], Map.notMember n cs]
            -- the paragraph style of a text frame (root ADR 0438)
            <> [("", styleKeys ["frames", n, "paragraph-style"], "フレーム " <> n <> " の段落スタイルがありません: " <> p) | (n, FrameDef {frParagraphStyle = Just p}) <- Map.toList (stFrames s), Map.notMember p ps]
            <> [("", styleKeys ["masters", master, part, "character-style"], "マスター " <> master <> " の " <> part <> " の文字スタイルがありません: " <> name) | (master, def) <- Map.toList (stMasters s), (part, Just name) <- [("running-head", mdRunningHead def >>= rhCharacterStyle), ("folio", mdFolioCharacterStyle def)], Map.notMember name cs]
            <> [ (n, charKey n "based-on", "文字スタイル " <> n <> " の based-on がありません: " <> b)
               | (n, CharStyleDef {csBasedOn = Just b}) <- Map.toList cs,
                 Map.notMember b cs
               ]
            <> [ ("", styleKeys ["hidden-folio", "character-style"], "[hidden-folio] の文字スタイルがありません: " <> n)
               | Just n <- [hfCharacterStyle (stHiddenFolio s)],
                 Map.notMember n cs
               ]
            <> [(n, charKey n "based-on", "文字スタイルの based-on が循環しています: " <> T.intercalate ", " charCycle) | n <- charCycle]
            <> [(n, charKey n "color", "文字スタイル " <> n <> " の color のスウォッチがありません: " <> c) | (n, CharStyleDef {csColor = Just c}) <- Map.toList cs, Map.notMember c (stSwatches s)]
            <> [(n, charKey n "background", "文字スタイル " <> n <> " の background のスウォッチがありません: " <> c) | (n, CharStyleDef {csBackground = Just (Just c)}) <- Map.toList cs, Map.notMember c (stSwatches s)]
            -- the swatches of the underline and the strikethrough (docs/adr/0270)
            <> [ (n, styleKeys ["character-styles", n, k, "color"], "文字スタイル " <> n <> " の " <> k <> " の color のスウォッチがありません: " <> c)
               | (n, d) <- Map.toList cs,
                 (k, Just (Just DecorationSpec {dsColor = Just c})) <- [("underline", csUnderline d), ("strikethrough", csStrikethrough d)],
                 Map.notMember c (stSwatches s)
               ]
            <> [("body", paraKey "body" "based-on", "段落スタイル body には based-on を書けません") | Just ParaStyleDef {psBasedOn = Just _} <- [Map.lookup "body" ps]]
            <> [ (n, paraKey n "based-on", "段落スタイル " <> n <> " の based-on がありません: " <> b)
               | (n, ParaStyleDef {psBasedOn = Just b}) <- Map.toList ps,
                 n `notElem` ["body", "code"],
                 Map.notMember b ps
               ]
            -- the styles next-style and initial-style name (docs/adr/0374)
            <> [ (n, paraKey n "next-style", "段落スタイル " <> n <> " の next-style の段落スタイルがありません: " <> x)
               | (n, ParaStyleDef {psNextStyle = Just x}) <- Map.toList ps,
                 Map.notMember x ps
               ]
            <> [ (n, paraKey n "initial-style", "段落スタイル " <> n <> " の initial-style の文字スタイルがありません: " <> x)
               | (n, ParaStyleDef {psInitialStyle = Just x}) <- Map.toList ps,
                 Map.notMember x cs
               ]
            -- code is not a base of other styles (golem-driver ADR 0017)
            <> [ (n, paraKey n "based-on", "段落スタイル code は based-on に書けません。コードブロックの段落スタイルです: " <> n)
               | (n, ParaStyleDef {psBasedOn = Just "code"}) <- Map.toList ps,
                 n /= "code"
               ]
            -- the swatch of a background (golem-driver ADR 0017)
            <> [(n, paraKey n "background", "段落スタイル " <> n <> " の background のスウォッチがありません: " <> c) | (n, ParaStyleDef {psBackground = Just (Just c)}) <- Map.toList ps, Map.notMember c (stSwatches s)]
            <> [(n, paraKey n "border", "段落スタイル " <> n <> " の border のスウォッチがありません: " <> c) | (n, ParaStyleDef {psBorder = Just (Just c)}) <- Map.toList ps, Map.notMember c (stSwatches s)]
            <> [("", styleKeys ["figures", "color"], "[figures] の color のスウォッチがありません: " <> c) | Just c <- [stFigureColor s], Map.notMember c (stSwatches s)]
            -- the swatch of a rule (golem-driver ADR 0028)
            <> [("", styleKeys ["notes", "rule", "color"], "[notes.rule] の color のスウォッチがありません: " <> c) | Just RuleSpec {rsColor = Just c} <- [stNotesRule s], Map.notMember c (stSwatches s)]
            <> [ (n, styleKeys ["paragraph-styles", n, k, "color"], "段落スタイル " <> n <> " の罫線の color のスウォッチがありません: " <> c)
               | (n, d) <- Map.toList ps,
                 (k, Just (Just RuleSpec {rsColor = Just c})) <- [("rule-before", psRuleBefore d), ("rule-after", psRuleAfter d)],
                 Map.notMember c (stSwatches s)
               ]
            <> [ ("", styleKeys ["headings", T.pack (show l), k, "color"], "見出し " <> T.pack (show l) <> " の罫線の color のスウォッチがありません: " <> c)
               | (l, h) <- Map.toList (stHeadings s),
                 (k, Just RuleSpec {rsColor = Just c}) <- [("rule-before", hsRuleBefore h), ("rule-after", hsRuleAfter h)],
                 Map.notMember c (stSwatches s)
               ]
            -- the swatches of [code] and [code.colors] (golem-driver ADR 0023)
            <> [("", ScopeKey "code" : path, "[code] の " <> k <> " のスウォッチがありません: " <> c) | (k, path, c) <- codeSwatches, Map.notMember c (stSwatches s)]
            <> [(n, paraKey n "based-on", "段落スタイルの based-on が循環しています: " <> T.intercalate ", " paraCycle) | n <- paraCycle]
            -- aki sets: aki-set and based-on name a set, without a cycle (docs/adr ADR 0019)
            <> [ (n, paraKey n "aki-set", "段落スタイル " <> n <> " の aki-set のアキ量のセットがありません: " <> a)
               | (n, ParaStyleDef {psAkiSet = Just a}) <- Map.toList ps,
                 not (akiKnown a)
               ]
            <> [ ("", styleKeys ["aki-sets", n, "based-on"], "アキ量のセット " <> n <> " の based-on がありません: " <> b)
               | (n, AkiSetDef {asBasedOn = Just b}) <- Map.toList (stAkiSets s),
                 not (akiKnown b)
               ]
            <> [("", styleKeys ["aki-sets", n, "based-on"], "アキ量のセットの based-on が循環しています: " <> T.intercalate ", " akiCycle) | n <- take 1 akiCycle]
    codeSwatches =
      let c = stCode s
       in [(k, [ScopeKey k], v) | (k, Just v) <- [("line-number-color", cdLineNumberColor c), ("highlight", cdHighlight c), ("added", cdAdded c), ("removed", cdRemoved c)]]
            <> [("colors." <> k, styleKeys ["colors", k], v) | (k, v) <- Map.toList (cdColors c)]

-- | The checks of the regex styles of the paragraph styles (docs/adr ADR 0014).
regexStyleChecks :: Text -> Style -> [(Text, Text, [Scope], Text)]
regexStyleChecks owner s =
  [(code, n, path, m) | (n, ParaStyleDef {psRegexStyles = Just rs}) <- Map.toList (stParaStyles s), (i, r) <- zip [0 ..] rs, (code, path, m) <- regexStyleErrors owner s n i r]

-- | G03011: a paragraph style no larger than the grid (docs/adr ADR 0005).
paraSizeChecks :: Style -> [(Text, Text, [Scope], Text)]
paraSizeChecks s =
  [("G03011", n, paraKey n "size", "段落スタイルの文字の大きさが版面の文字の大きさを超えます: " <> n) | n <- sizeChecks]
  where
    sizeChecks = case stPage s >>= pageGrid of
      Just Grid {gridFontSize = Abs fs} ->
        [ n
        | n <- Map.keys (stParaStyles s),
          Just ParaStyleDef {psSize = Just d} <- [paraStyle s (Just n)],
          dimToSp fs d > fs
        ]
      _ -> []

{- | G03012: the first line inside the type area: indent +
first-line-indent >= 0 (docs/adr ADR 0006); zw and absolute lengths
together only with a grid.
-}
firstLineIndentChecks :: Style -> [(Text, Text, [Scope], Text)]
firstLineIndentChecks s =
  [("G03012", n, path, "段落の最初の行が版面の外に出ます。indent と first-line-indent の和を 0 以上にしてください: " <> n) | (n, path) <- indentChecks]
  where
    indentChecks =
      let gridSize = case stPage s >>= pageGrid of
            Just Grid {gridFontSize = Abs fs} -> Just fs
            _ -> Nothing
          negative d = case (psIndent d, psFirstLineIndent d) of
            (Just (Zw a), Just (Zw b)) -> a + b < 0
            (Just (Abs a), Just (Abs b)) -> a + b < 0
            (Just a, Just b) | Just fs <- gridSize -> let size = maybe fs (dimToSp fs) (psSize d) in dimToSp size a + dimToSp size b < 0
            _ -> False
          written n = maybe False (isJust . psFirstLineIndent) (Map.lookup n (stParaStyles s))
       in [(n, firstWritten (paraKey n) (written n) "first-line-indent" "indent") | n <- Map.keys (stParaStyles s), Just d <- [paraStyle s (Just n)], negative d]

-- | G03021: optical kerning is a v2 item (docs/adr/0020).
opticalKerningChecks :: Style -> [(Text, Text, [Scope], Text)]
opticalKerningChecks s =
  [("G03021", n, styleKeys [kind, n, "kerning"], "v1 ではオプティカルカーニングを使えません（" <> word <> " " <> n <> " の kerning）") | (kind, word, n) <- opticals]
  where
    opticals =
      [("character-styles", "文字スタイル", n) | (n, CharStyleDef {csKerning = Just KernOptical}) <- Map.toList (stCharStyles s)]
        <> [("paragraph-styles", "段落スタイル", n) | (n, ParaStyleDef {psKerning = Just KernOptical}) <- Map.toList (stParaStyles s)]

-- | G03118: the spine is beside the lines only in horizontal writing (docs/adr/0189).
spineAlignChecks :: Style -> [(Text, Text, [Scope], Text)]
spineAlignChecks s =
  [ (if singlePage s then "G03006" else "G03118", n, paraKey n "align", if singlePage s then "左右固定モードでは、段落スタイル " <> n <> " の align に " <> v <> " を書けません。left、right、center などを使います" else "縦組みの本では、段落スタイル " <> n <> " の align に " <> v <> " を書けません。ノドと小口は横組みの本でだけ使えます")
  | singlePage s || maybe False pageVertical (stPage s),
    (n, ParaStyleDef {psAlign = Just a}) <- Map.toList (stParaStyles s),
    (v, a') <- [("towards-spine", ParaTowardsSpine), ("away-from-spine", ParaAwayFromSpine)],
    a == a'
  ]

-- | Constraints independent of the body or whether a master is used.

{- | The checks of the text frames (root ADR 0438), each cause its own
code: both or neither of the rectangle and the path (G03285), only some
of the keys of the rectangle (G03286), a path with a subpath that is not
closed (G03287), and a name in the frames of a master page that
[frames] does not have (G03289). x-from inside and outside of the
single-page mode (G03288) is in 'singlePageChecks'.
-}
frameChecks :: Style -> [(Text, Text, [Scope], Text)]
frameChecks s =
  concat
    [ let rect = [k | (k, Just _) <- [("x", frX f), ("y", frY f), ("width", frWidth f), ("height", frHeight f)]]
       in case (frPath f, rect) of
            (Just _, _ : _) -> [("G03285", "", styleKeys ["frames", n, "path"], "フレーム " <> n <> " は矩形のキー（x、y、width、height）と path の両方を持っています。どちらか一方を書きます")]
            (Nothing, []) -> [("G03285", "", styleKeys ["frames", n], "フレーム " <> n <> " は矩形のキー（x、y、width、height）も path も持っていません。どちらか一方を書きます")]
            (Nothing, ks)
              | length ks < 4 -> [("G03286", "", styleKeys ["frames", n], "フレーム " <> n <> " の矩形のキーが足りません: " <> T.intercalate "、" [k | k <- ["x", "y", "width", "height"], k `notElem` ks])]
            (Just p, [])
              | not (all subClosed (pathSubPaths p)) -> [("G03287", "", styleKeys ["frames", n, "path"], "フレーム " <> n <> " の path に閉じていない部分パスがあります。部分パスを Z で閉じます")]
            _ -> []
    | (n, f) <- Map.toList (stFrames s)
    ]
    <> [ ("G03289", "", styleKeys ["masters", m, "frames"], "マスター " <> m <> " の frames に、[frames] にないフレームの名前があります: " <> n)
       | (m, md) <- Map.toList (stMasters s),
         n <- mdFrames md,
         Map.notMember n (stFrames s)
       ]

{- | The outlines of figures that cannot be read or are not closed
(root ADR 0464): G03300 at the path of each.
-}
outlineChecks :: Style -> [(Text, Text, [Scope], Text)]
outlineChecks s =
  [ ("G03300", "", styleKeys ["outlines", n, "path"], "輪郭 " <> n <> " のパスを読めません: " <> reason)
  | (n, o) <- Map.toList (stOutlines s),
    Just reason <- [either Just outlineProblem (olPath o)]
  ]

singlePageChecks :: Style -> [(Text, Text, [Scope], Text)]
singlePageChecks s
  | not (singlePage s) = []
  | otherwise =
      [("G03006", "", styleKeys ["sidenotes", "side"], "左右固定モードの傍注には side = \"left\" または \"right\" を明記します") | Just sn <- [stSidenotes s], snSide sn == "outside"]
        <> [("G03006", "", styleKeys ["hidden-folio", "enabled"], "左右固定モードでは隠しノンブルを有効にできません") | hfEnabled (stHiddenFolio s)]
        <> [ ("G03018", "", styleKeys ["masters", name, kind, "position"], "左右固定モードでは柱とノンブルの inside と outside を使えません。left、right、center を使います（masters." <> name <> "." <> kind <> ".position）")
           | (name, md) <- Map.toList (stMasters s),
             (kind, Just pos) <- [("running-head", rhPosition <$> mdRunningHead md), ("folio", fst <$> mdFolio md)],
             any (`T.isSuffixOf` pos) ["-inside", "-outside"]
           ]
        -- the x of a text frame from the spine or the fore-edge (root ADR 0438)
        <> [ ("G03288", "", styleKeys ["frames", n, "x-from"], "左右固定モードではフレームの x-from に inside と outside を使えません。left を使います（frames." <> n <> ".x-from）")
           | (n, f) <- Map.toList (stFrames s),
             frXFrom f `elem` [FromInside, FromOutside]
           ]

-- ------------------------------------------------------------------ styles in a file

{- | Styles defined in a file (docs/adr ADR 0014). A name of style.toml or
a built-in style has only the keys written, laid over the definition of
the same name by 'withLocalStyles'.
-}
data LocalStyles = LocalStyles
  { lsCharStyles :: !(Map Text CharStyleDef),
    lsParaStyles :: !(Map Text ParaStyleDef),
    -- | the regex styles of @style-def regex by paragraph style, in the order written (docs/adr ADR 0015)
    lsRegexStyles :: !(Map Text [RegexStyleDef]),
    -- | the hyphenation exceptions of @hyphenation-exceptions by language tag (docs/adr ADR 0272)
    lsHyphenationExceptions :: !(Map Text [Text])
  }
  deriving stock (Eq, Show)

noLocalStyles :: LocalStyles
noLocalStyles = LocalStyles Map.empty Map.empty Map.empty Map.empty

-- | The kind of a style @style-def defines.
data StyleKind = CharacterKind | ParagraphKind
  deriving stock (Eq, Show)

-- | A value in the source: a word or a string.
data LocalValue = LocalWord Text | LocalString Text
  deriving stock (Eq, Show)

-- | The keys @style-def takes, as style.toml's (for completion).
charStyleKeys, paraStyleKeys, regexStyleKeys :: [Text]
-- features, an array in style.toml, is one string of elements separated by commas in @style-def (docs/adr/0268)
charStyleKeys = scalarKeys charStyleNode <> ["features", "underline", "strikethrough"]
-- border-sides, an array too, is one string of sides separated by commas (docs/adr/0271), and so are shrink-order and stretch-order, a stage of a name each (docs/adr/0278)
paraStyleKeys = scalarKeys paraStyleNode <> ["features", "border-sides", "shrink-order", "stretch-order"]
regexStyleKeys = scalarKeys regexStyleNode

{- | The keys of one @style-def as a TOML table, read with the 'FromValue'
of style.toml: a string is a string, the words true and false are
booleans, a word of digits (with a leading -) is an integer, any other
word is a string. Errors are (code, message): G03021 for the keys of
kerning, tracking and baseline shift (docs/adr/0020), G03006 for the others.
-}
localStyleDef :: StyleKind -> [(Text, LocalValue)] -> Either [(Text, Text)] (Either CharStyleDef ParaStyleDef)
localStyleDef kind kvs = case kind of
  CharacterKind -> Left <$> readLocal kvs
  ParagraphKind -> Right <$> readLocal kvs

-- | Read @style-def with the declarations loaded from style.toml (ADR 0346).
localStyleDefWithValues :: Style -> StyleKind -> [(Text, LocalValue)] -> Either [(Text, Text)] (Either CharStyleDef ParaStyleDef)
localStyleDefWithValues style kind kvs = do
  values <- traverse replace kvs
  localStyleDef kind values
  where
    prefix = case kind of CharacterKind -> "character-styles"; ParagraphKind -> "paragraph-styles"
    replace (key, value) = case (quantityKindAt [prefix, "local", key], value) of
      (_, LocalWord "auto") | kind == ParagraphKind && key == "line-pitch" -> Right (key, value)
      (_, LocalString "auto") | kind == ParagraphKind && key == "line-pitch" -> Right (key, value)
      (_, LocalWord name) | kind == ParagraphKind && key `elem` ["space-between", "space-before", "space-after"], Just (LengthKind, QuantityText lengthText) <- Map.lookup name (stLayoutValues style) -> Right (key, LocalString lengthText)
      (_, LocalString name) | kind == ParagraphKind && key `elem` ["space-between", "space-before", "space-after"], Just (LengthKind, QuantityText lengthText) <- Map.lookup name (stLayoutValues style) -> Right (key, LocalString lengthText)
      (Just wanted, LocalWord name) -> named key wanted name value
      (Just wanted, LocalString name) -> named key wanted name value
      _ -> Right (key, value)
    named key CountKind expression _ | "+" `T.isInfixOf` expression = do
      parts <- traverse countPart (T.splitOn "+" expression)
      let total = sum parts
      if total > toInteger maxNaturalInt
        then Left [("G03256", "行数が上限を超えています")]
        else Right (key, LocalWord (T.pack (show total)))
    named key wanted name original = case Map.lookup name (stLayoutValues style) of
      Nothing
        | validName name -> Left [("G03257", "値の名前がありません: " <> name)]
        | otherwise -> Right (key, original)
      Just (actual, item)
        | wanted /= actual -> Left [("G03258", "値 " <> name <> " の種類が違います: 要求 " <> kindText wanted <> "、実際 " <> kindText actual)]
        | otherwise -> Right (key, case item of QuantityText t -> LocalString t; QuantityCount n -> LocalWord (T.pack (show n)))
    kindText LengthKind = "length"
    kindText AkiKind = "aki"
    kindText CountKind = "count"
    validName name = case T.uncons name of
      Just (first, rest) -> isAsciiLower first && T.all (\c -> isAsciiLower c || isDigit c || c == '-') rest
      Nothing -> False
    countPart part
      | let digits = T.strip part, not (T.null digits), T.all isDigit digits = Right (read (T.unpack (T.strip part)))
      | otherwise = case Map.lookup (T.strip part) (stLayoutValues style) of
          Just (CountKind, QuantityCount n) -> Right n
          Just (actual, _) -> Left [("G03258", "値 " <> T.strip part <> " の種類が違います: 要求 count、実際 " <> kindText actual)]
          Nothing -> Left [("G03257", "値の名前がありません: " <> T.strip part)]

{- | The definition of a paragraph style without a name (root ADR 0467):
the keys of the named arguments of @style, based on the named style, as
@style-def paragraph t based-on=name with the keys would define t. A key
that cannot be read is left out, as the evaluation has reported it.
-}
anonymousParaDef :: Style -> Text -> [(Text, LocalValue)] -> ParaStyleDef
anonymousParaDef style name kvs =
  let readable = [kv | kv <- kvs, isRight (localStyleDefWithValues style ParagraphKind [kv])]
      defOf xs = case localStyleDefWithValues style ParagraphKind xs of
        Right (Right d) -> Just d
        _ -> Nothing
   in case defOf readable <|> defOf [] of
        Just d -> d {psBasedOn = Just name}
        -- no keys are always read
        Nothing -> error "anonymousParaDef: no keys"

{- | A paragraph style resolved through based-on, as 'paraStyle', with the
keys of @style over it (root ADR 0467); without keys it is 'paraStyle'.
-}
paraStyleWith :: Style -> Maybe Text -> [(Text, LocalValue)] -> Maybe ParaStyleDef
paraStyleWith style name [] = paraStyle style name
paraStyleWith style name kvs =
  let n = fromMaybe "body" name
      -- no style name has +, so the key names no style of the book
      key = n <> "+"
   in paraStyle style {stParaStyles = Map.insert key (anonymousParaDef style n kvs) (stParaStyles style)} (Just key)

-- | Names of declarations that a style key can accept (ADR 0346).
layoutValueNames :: Style -> StyleKind -> Text -> [Text]
layoutValueNames style kind key =
  [ name
  | (name, (actual, _)) <- Map.toList (stLayoutValues style),
    actual `elem` (if isParagraphSpacingPath [prefix, "local", key] then [LengthKind, CountKind] else catMaybes [quantityKindAt [prefix, "local", key]])
  ]
  where
    prefix = case kind of CharacterKind -> "character-styles"; ParagraphKind -> "paragraph-styles"

-- | The keys of one @style-def regex (docs/adr ADR 0015), read as a regex style of style.toml.
localRegexStyleDef :: [(Text, LocalValue)] -> Either [Text] RegexStyleDef
localRegexStyleDef = either (Left . map snd) Right . readLocal

readLocal :: (FromValue a) => [(Text, LocalValue)] -> Either [(Text, Text)] a
readLocal kvs = run (Table (table [(k, value k v) | (k, v) <- kvs]))
  where
    run :: (FromValue a) => Value -> Either [(Text, Text)] a
    run v = case runMatcher (fromValue v) of
      Failure es -> Left (map message es)
      Success [] a -> Right a
      Success ws _ -> Left (map message ws)
    -- a negative number at a natural key is G02103 (docs/adr ADR 0102, docs/adr/0261)
    message (MatchMessage _ path coded) =
      let (own, msg) = codedMessage coded
       in (fromMaybe (if msg == "integer out of range for Natural" then "G02103" else codeOf path) own, schemaMessage path msg)
    codeOf = \case
      ScopeKey k : _ | k `elem` featureKeys -> "G03021"
      -- an element of features that does not read (docs/adr/0268)
      ScopeKey "features" : ScopeIndex _ : _ -> "G03124"
      _ -> "G03006"
    -- features is one string of elements separated by commas (docs/adr/0268)
    value k v
      | k `elem` ["features", "border-sides", "shrink-order", "stretch-order"] = case v of
          LocalString t -> List (map Text (T.splitOn "," t))
          LocalWord t -> List (map Text (T.splitOn "," t))
      | otherwise = tomlValue v
    tomlValue = \case
      LocalString t -> Text t
      LocalWord "true" -> Bool True
      LocalWord "false" -> Bool False
      LocalWord w
        | isInteger w -> Integer (read (T.unpack w))
        | otherwise -> Text w
    isInteger w =
      let digits = fromMaybe w (T.stripPrefix "-" w)
       in not (T.null digits) && T.all isDigit digits

{- | The styles of style.toml with the definitions of a file over them:
the same name by 'overChar' and 'overPara' (the keys written win), a new
name added.
-}
withLocalStyles :: Style -> LocalStyles -> Style
withLocalStyles s ls =
  let laid =
        s
          { stCharStyles = Map.unionWith overChar (lsCharStyles ls) (stCharStyles s),
            stParaStyles = Map.unionWith overPara (lsParaStyles ls) (stParaStyles s)
          }
      -- the regex styles of the file after those the style resolves to (docs/adr ADR 0015)
      added p rs d = d {psRegexStyles = Just (fromMaybe [] (paraStyle laid (Just p) >>= psRegexStyles) <> rs)}
   in laid {stParaStyles = Map.foldrWithKey (\p rs -> Map.adjust (added p rs) p) (stParaStyles laid) (lsRegexStyles ls)}

{- | The checks of style.toml on the styles of a file laid over it, less
those style.toml has by itself: (code, the name of the style, message).
-}
checkLocalStyles :: Style -> LocalStyles -> [(Text, Text, Text)]
checkLocalStyles s ls =
  let base = checksOf s
      -- the indents of table, as written (golem-driver ADR 0043, docs/adr/0367)
      indents = [("G03006", n, captionIndentMessage n k) | (n, k) <- captionIndentKeys (lsParaStyles ls)]
   in nub (indents <> [c | c <- checksOf (withLocalStyles s ls {lsRegexStyles = Map.empty}), c `notElem` base])
  where
    -- the paths are of style.toml; the errors of a file are at its @style-def
    checksOf st = [(code, n, m) | (code, n, _, m) <- styleChecks "@style-def の" st]

{- | The errors of the i-th (from 0) regex style of a paragraph style
(docs/adr ADR 0015): a pattern outside the dialect is G03015, a character
style that does not exist G03013.
-}
regexStyleErrors :: Text -> Style -> Text -> Int -> RegexStyleDef -> [(Text, [Scope], Text)]
regexStyleErrors owner s para i (RegexStyleDef p st) =
  [ ( "G03015",
      at "pattern",
      "正規表現を解釈できません: "
        <> reMessage e
        <> "（"
        <> para
        <> " の "
        <> T.pack (show (i + 1))
        <> " 番目の正規表現の "
        <> T.pack (show (reOffset e + 1))
        <> " 字目）"
    )
  | Left e <- [compile p]
  ]
    <> [("G03013", at "style", owner <> "スタイルの参照が不正です: 正規表現スタイルの文字スタイルがありません: " <> st) | Map.notMember st (stCharStyles s)]
  where
    -- the key of the i-th regex style of the paragraph style (golem-project ADR 0008)
    at k = [ScopeKey "paragraph-styles", ScopeKey para, ScopeKey "regex-styles", ScopeIndex i, ScopeKey k]

{- | The errors of the regex styles of a file (docs/adr ADR 0015): the
paragraph style, the place of the regex style among those the file adds
to it (from 0), the code and the message. The paragraph style must exist
(G03013); the character styles of the file count.
-}
checkLocalRegexStyles :: Style -> LocalStyles -> [(Text, Int, Text, Text)]
checkLocalRegexStyles s ls =
  let combined = withLocalStyles s ls {lsRegexStyles = Map.empty}
   in concat
        [ if Map.member p (stParaStyles combined)
            then [(p, i, code, m) | (code, _, m) <- regexStyleErrors owner combined p i r]
            else [(p, i, "G03013", owner <> "スタイルの参照が不正です: 正規表現スタイルの段落スタイルがありません: " <> p)]
        | (p, rs) <- Map.toList (lsRegexStyles ls),
          (i, r) <- zip [0 ..] rs
        ]
  where
    owner = "@style-def の"

{- | Reads style.toml from the project root; a missing file means the
defaults. The files it names are not looked for here: each target checks
the files it uses (golem-project ADR 0004).
-}
loadStyle :: FileId -> Maybe Text -> Either [Diagnostic] Style
loadStyle fid = maybe (Right defaultStyle) (parseStyle fid)

-- | Font files named by [fonts]: role, then Japanese before Latin, roles in name order.
fontFiles :: Style -> [(Text, FilePath)]
fontFiles s = [(r, p) | (r, FontRole {frJa = ja, frLatin = la}) <- Map.toAscList (stFonts s), Just p <- [ja, la]]

-- | A font file of a role with the key it is written in and its license document (root ADR 0433).
data FontFile = FontFile
  { ffRole :: !Text,
    -- | ja or latin
    ffKey :: !Text,
    ffPath :: !FilePath,
    -- | the value of ja-license or latin-license
    ffLicense :: !(Maybe FilePath)
  }
  deriving stock (Eq, Show)

-- | The font files of 'fontFiles', in its order, with their license documents (root ADR 0433).
fontFilesWithLicenses :: Style -> [FontFile]
fontFilesWithLicenses s =
  [ FontFile r k p l
  | (r, fr) <- Map.toAscList (stFonts s),
    (k, Just p, l) <- [("ja", frJa fr, frJaLicense fr), ("latin", frLatin fr, frLatinLicense fr)]
  ]

{- | G03282 (root ADRs 0433 and 0448): one for each @present@ font file
whose role has no license document for its key, whether or not the
outputs embed the fonts; the callers ask that. At the top of style.toml, a
warning that the profile prod makes an error. The language server, which
looks at no file, takes every font as present.
-}
fontLicenseKeyDiagnostics :: FileId -> Style -> (FilePath -> Bool) -> [Diagnostic]
fontLicenseKeyDiagnostics fid style present =
  [ diagnostic "G03282" Warning (mkSpan fid 0 0) ("フォントのライセンスの文書を指定していません: [fonts." <> ffRole f <> "] の " <> ffKey f <> "-license（" <> T.pack (ffPath f) <> "）")
  | f <- fontFilesWithLicenses style,
    present (ffPath f),
    isNothing (ffLicense f)
  ]

{- | G03308 (root ADR 0489): a warning for each paragraph style, and for
each heading level, of free placement whose line pitch is smaller than
the size it sets, as resolved for the typesetting.
-}
linePitchDiagnostics :: FileId -> Text -> Style -> [Diagnostic]
linePitchDiagnostics fid src s = case stPage s >>= pageGrid of
  Just g
    | gridAlignment g == AlignFree ->
        let fs = dimToSp 0 (gridFontSize g)
            -- the styles whose line pitch is already G03006 (paragraphDimensionChecks)
            invalid = [n | (_, n, _, _) <- paragraphDimensionChecks s]
            -- the nearest style of the chain that writes line-pitch in style.toml, the resolved style;
            -- the auto of the built-in body is written by none
            pitched n = [(w, d) | n `notElem` invalid, w <- take 1 [x | (x, _) <- namedChainOf paraParent (stParaStyles s) n, writesPitch x], Just d <- [paraStyle s (Just n)]]
            g03308 w = diagnostic "G03308" Warning (at (paraKey w "line-pitch"))
         in [ g03308 w ("段落スタイル " <> n <> " の行送り（line-pitch）が文字の大きさ（size）より小さいので、この段落スタイルの段落は行の字面が重なります")
            | n <- Map.keys (stParaStyles s),
              (w, d) <- pitched n,
              Just p <- [resolvedParagraphPitch s d],
              p < maybe fs (dimToSp fs) (psSize d)
            ]
              <> [ g03308 w ("見出し " <> T.pack (show level) <> " の行送り（段落スタイル " <> n <> " の line-pitch）が文字の大きさ（size）より小さいので、二行以上の見出しは行の字面が重なります")
                 | (level, h) <- Map.toAscList (stHeadings s),
                   Just n <- [hsParagraphStyle h],
                   Map.member n (stParaStyles s),
                   let size = dimToSp fs (fromMaybe (headingDefaultSize level) (hsSize h)),
                   (w, d) <- pitched n,
                   -- zw of the pitch is the size of the heading, as the typesetting sets it
                   Just p <- [resolvedParagraphPitch s d {psSize = Just (Abs size)}],
                   p < size
                 ]
  _ -> []
  where
    at = styleSpanAt fid src
    tree = either (const Nothing) Just (Toml.parse src)
    writesPitch n = case tree >>= Map.lookup "paragraph-styles" . unTable of
      Just (_, Table' _ styles) | Just (_, Table' _ d) <- Map.lookup n (unTable styles) -> Map.member "line-pitch" (unTable d)
      _ -> False
    unTable (MkTable t) = t

{- | The default size of the headings of a level, as golem-typeset's
headingDefaults sets it (golem-driver ADR 0032), copied to compare it with
the line pitch (root ADR 0489).
-}
headingDefaultSize :: Int -> Dim
headingDefaultSize = \case
  1 -> Zw (3 % 2)
  2 -> Zw (5 % 4)
  _ -> Zw 1

-- | The span of the value at a path of style.toml, of its table, or the start of the file.
styleSpanAt :: FileId -> Text -> [Scope] -> SrcSpan
styleSpanAt fid src path = case tree >>= (`checkPosition` path) of
  Just (Position _ l c) | Just off <- lineColToOffset index (LineCol (l - 1) (c - 1)) -> mkSpan fid off off
  _ -> mkSpan fid 0 0
  where
    tree = either (const Nothing) Just (Toml.parse src)
    index = mkLineIndex src

-- ------------------------------------------------------------------ the schema

{- | The values of the enumerations of style.toml, written once for the
decoder and the schema (docs/adr ADR 0169).
-}
bindingValues, writingModeValues, lineBreaksValues, pageBreakValues, monoAlignValues, groupAlignValues, baseSpacingValues, overhangOntoValues, kinsokuValues, keepPartsValues, sideValues, markerValues, verticalValues, refPageValues, placementValues, numberingValues, markShapeValues, leaderValues :: [Text]
bindingValues = ["right", "left"]
writingModeValues = ["vertical", "horizontal"]
lineBreaksValues = ["join", "keep"]
pageBreakValues = ["recto", "any"]
monoAlignValues = ["center", "start"]
groupAlignValues = ["1:2:1", "0:1:0", "center", "start"]
baseSpacingValues = ["1:2:1", "0:1:0", "center"]
overhangOntoValues = ["kana", "none"]
kinsokuValues = ["strict", "loose"]
keepPartsValues = ["column", "page", "spread"]
sideValues = ["outside", "left", "right"]
markerValues = ["number", "symbol", "none"]
verticalValues = ["kanji", "kanji-digits", "tcy", "auto", "auto-digits"]
refPageValues = verticalValues <> ["sideways"]
placementValues = ["page-foot", "chapter-end"]
numberingValues = ["chapter", "file", "book", "page"]
-- [notes] mark-shape (docs/adr/0381): "flat" alone; the usual marks are set without the key
markShapeValues = ["flat"]
leaderValues = ["dots", "none"]

-- | [tables] caption-position (docs/adr/0262).
captionPositionValues :: [Text]
captionPositionValues = ["above", "below"]

-- | The values of align, in the order of 'ParaAlign' (docs/adr/0189).
alignValues :: [Text]
alignValues = ["left", "center", "right", "left-justified", "center-justified", "right-justified", "fully-justified", "towards-spine", "away-from-spine", "distributed"]

-- | The values of kerning (docs/adr/0020).
kerningValues :: [(Text, Kerning)]
kerningValues = [("metrics", KernMetrics), ("japanese-equal-width", KernJapaneseEqualWidth), ("none", KernNone), ("optical", KernOptical)]

-- | The values of pages of [hidden-folio] (golem-driver ADR 0021).
hiddenFolioPagesValues :: [(Text, HiddenFolioPages)]
hiddenFolioPagesValues = [("unnumbered", HiddenUnnumbered), ("all", HiddenAll)]

{- | The keys of style.toml and their values (docs/adr ADR 0169), in the
order the decoder reads them. A key the decoder reads and the schema does
not have is unknown to 'parseStyle'; a key the schema has and the decoder
does not read is caught by the test of the schema.
-}
styleSchema :: Node
styleSchema =
  NTable
    [ ("values", NTable [("length", NNamed Nothing dim), ("aki", NNamed Nothing str), ("count", NNamed Nothing int)]),
      ("page", pageNode),
      ("fonts", NNamed (Just FontRoles) (NTable [("ja", str), ("latin", str), ("features", features), ("punctuation-proportional", bool), ("instance", str), ("axes", NNamed Nothing numberNode), ("generic-family", enum (map fst genericFamilyValues)), ("ja-license", str), ("latin-license", str)])),
      ("character-styles", NNamed (Just CharStyles) charStyleNode),
      ("paragraph-styles", NNamed (Just ParaStyles) paraStyleNode),
      ("bibliography", BibParser.bibliographySchema),
      ("separators", NNamed Nothing separatorNode),
      ("headings", NNamed Nothing headingNode),
      ("composition", compositionNode),
      ("numbers", NTable [("vertical", enum verticalValues), ("ref-page", enum refPageValues)]),
      ("emphasis", NRejected),
      ("notes", notesNode),
      -- the keys of [notes] for the endnotes; numbering = "page" is G03278, which completion leaves out (root ADR 0412)
      ( "endnotes",
        NTable
          [ ("numbering", enum (filter (/= "page") numberingValues)),
            ("mark-format", str),
            ("mark-style", ref CharStyles),
            ("body-mark-style", ref CharStyles),
            ("body-style", ref ParaStyles),
            ("heading-style", ref ParaStyles),
            ("mark-shape", enum markShapeValues)
          ]
      ),
      ("sidenotes", NTable [("side", enum sideValues), ("width", dim), ("gap", dim), ("font", NRejected), ("size", NRejected), ("marker", enum markerValues), ("marker-style", ref CharStyles)]),
      ("figures", NTable [("number", str), ("wrap-gap", dim), ("color", str)]),
      ("tables", NTable [("number", str), ("caption-position", enum captionPositionValues)]),
      ("color", NTable [("intent", str), ("swatches", NNamed (Just Swatches) (NTable [("cmyk", NArray int)]))]),
      ("masters", NNamed (Just Masters) masterNode),
      -- the text frames (root ADR 0438)
      ("frames", NNamed (Just Frames) frameNode),
      -- the outlines of figures (root ADR 0464)
      ("outlines", NNamed Nothing (NTable [("path", str)])),
      ("verse", NRejected),
      ("printings", NTable [("format", str)]),
      ("toc", NTable [("leader", enum leaderValues)]),
      ("lists", NTable [("bullets", NArray str), ("numbers", NArray str), ("gap", dim), ("marker-style", ref CharStyles)]),
      ("aki-sets", NNamed (Just AkiSets) akiSetNode),
      ("index", NTable [("columns", int), ("column-gap", dim), ("section-headings", bool)]),
      ("code", codeNode),
      ("hidden-folio", NTable [("enabled", bool), ("pages", enum (map fst hiddenFolioPagesValues)), ("size", dim), ("gutter", dim), ("character-style", str)])
    ]
  where
    pageNode =
      NTable
        [ ("size", NEither [enum (map fst pageSizes), NTable [("width", dim), ("height", dim)]]),
          ("binding", enum bindingValues),
          ("layout", enum ["single", "facing"]),
          ("writing-mode", enum writingModeValues),
          ("grid", gridNode),
          ("bleed", dim)
        ]
    gridNode =
      NTable
        [ ("font-size", dim),
          ("character-advance", dim),
          ("characters", int),
          ("lines", int),
          ("line-pitch", dim),
          ("alignment", enum ["grid", "free"]),
          ("columns", int),
          ("column-gap", dim),
          ("position", NTable [("top", dim), ("gutter", dim), ("left", dim), ("right", dim)])
        ]
    headingNode =
      NTable
        [ ("paragraph-style", ref ParaStyles),
          ("font", ref FontRoles),
          ("size", dim),
          ("number", str),
          ("number-title-separator", str),
          ("title-format", str),
          ("page-break", enum pageBreakValues),
          ("block-align", enum (map fst headingBlockAlignValues)),
          ("lines", int),
          -- retired (golem-driver ADR 0014): G03019
          ("running-head", NRejected),
          ("rule-before", ruleOrFalseNode),
          ("rule-after", ruleOrFalseNode)
        ]
    compositionNode =
      NTable
        [ ("keep-parts", enum keepPartsValues),
          ("kinsoku", enum kinsokuValues),
          ("hanging-punctuation", bool),
          ( "ruby",
            NTable
              [ ("mono-align", enum monoAlignValues),
                ("group-align", enum groupAlignValues),
                ("base-spacing", enum baseSpacingValues),
                ("overhang", dim),
                ("overhang-onto", enum overhangOntoValues),
                ("reading-style", ref CharStyles)
              ]
          ),
          ("kenten", enum kentenShapeNames),
          ("pretolerance", int),
          ("tolerance", int),
          ("emergency-stretch", dim),
          ("protrusion", bool),
          ("expansion", NTable [("limit", int), ("step", int)]),
          ("explicit-hyphen-penalty", int),
          ("number-unit-penalty", int),
          -- the tags and the words are checked by hyphenationExceptionChecks (docs/adr ADR 0272)
          ("hyphenation-exceptions", NNamed Nothing (NArray str))
        ]
    notesNode =
      NTable
        [ ("placement", enum placementValues),
          ("numbering", enum numberingValues),
          -- the place of a rule in its column is for paragraphs and headings (golem-driver ADR 0027)
          ("rule", NTable ([kv | kv@(k, _) <- ruleKeys, k `notElem` columnKeys] <> [(k, NRejected) | k <- columnKeys])),
          ("mark-size", dim),
          ("mark-format", str),
          ("mark-style", ref CharStyles),
          ("body-mark-style", ref CharStyles),
          ("body-style", ref ParaStyles),
          ("heading-style", ref ParaStyles),
          ("footnote", NTable [("body-style", ref ParaStyles)]),
          ("chapter-end", NTable [("body-style", ref ParaStyles), ("heading-style", ref ParaStyles)]),
          ("mark-shape", enum markShapeValues)
        ]
    columnKeys = ["start-indent", "end-indent", "keep-in-column"]
    masterNode =
      NTable
        [ ( "running-head",
            NTable [("position", enum masterPositions), ("content", runningContent), ("even", runningContent), ("odd", runningContent), ("character-style", ref CharStyles)]
          ),
          ("folio", NTable [("position", enum masterPositions), ("content", str), ("format", str), ("character-style", ref CharStyles)]),
          ("frames", NArray (ref Frames))
        ]
    -- a text frame (root ADR 0438)
    frameNode =
      NTable
        [ ("x", dim),
          ("y", dim),
          ("width", dim),
          ("height", dim),
          ("unit", enum ["mm", "pt", "Q"]),
          ("path", str),
          ("x-from", enum ["left", "inside", "outside"]),
          ("paragraph-style", ref ParaStyles),
          ("writing-mode", enum writingModeValues),
          ("wrap", enum ["none", "around"]),
          ("text", str)
        ]
    runningContent = NEither [str, NArray str]
    akiSetNode =
      NTable
        [ ("based-on", ref AkiSets),
          ( "rules",
            NArray
              ( NTable
                  [ ("before", classes (akiClassNames <> ["line-start", "paragraph-start"])),
                    ("after", classes (akiClassNames <> ["line-end"])),
                    ("optimum", str),
                    ("minimum", str),
                    ("maximum", str)
                  ]
              )
          )
        ]
    classes cs = NEither [enum cs, NArray (enum cs)]
    codeNode =
      NTable
        [ ("number", str),
          ("line-numbers", bool),
          ("line-number-color", ref Swatches),
          ("highlight", ref Swatches),
          ("added", ref Swatches),
          ("removed", ref Swatches),
          ("wrap-mark", str),
          ("continued", str),
          -- the kinds are checked by the decoder, with its own message (golem-driver ADR 0023)
          ("colors", NNamed Nothing (ref Swatches))
        ]

-- | [character-styles.<name>].
charStyleNode :: Node
charStyleNode =
  NTable
    ( [ ("based-on", ref CharStyles),
        ("font", ref FontRoles),
        ("size", dim),
        ("color", ref Swatches),
        ("synthetic-bold", bool),
        ("synthetic-italic", bool)
      ]
        <> featureNodes
        <> [ ("background", NEither [ref Swatches, NValue LFalse]),
             ("padding", dim),
             ("wrap-mark", str),
             ("no-break", bool),
             ("features", features),
             ("position", enum (map fst P.positionValues)),
             ("underline", decorationNode),
             ("strikethrough", decorationNode)
           ]
    )

-- | An underline or a strikethrough: true, false or a table (docs/adr/0270).
decorationNode :: Node
decorationNode =
  NEither
    [ bool,
      NTable
        [ ("weight", dim),
          ("offset", dim),
          ("side", enum ["left", "right"]),
          ("style", enum (map fst ruleStyleNames)),
          ("dash", dim),
          ("gap", dim),
          ("color", ref Swatches)
        ]
    ]

-- | [paragraph-styles.<name>].
paraStyleNode :: Node
paraStyleNode =
  NTable
    ( [ ("based-on", ref ParaStyles),
        ("font", ref FontRoles),
        ("size", dim),
        ("line-breaks", enum lineBreaksValues),
        ("line-number-interval", int),
        ("line-pitch", NEither [enum ["auto"], dim]),
        ("space-between", NEither [int, dim]),
        ("number-title-separator", str),
        ("title-format", str),
        ("space-before", NEither [int, dim]),
        ("space-after", NEither [int, dim]),
        ("align", enum alignValues),
        ("indent", dim),
        ("first-line-indent", dim),
        ("end-indent", dim),
        ("regex-styles", NArray regexStyleNode),
        ("aki-set", ref AkiSets),
        ("keep-with-next", int),
        ("keep-all-lines", bool),
        ("keep-first-lines", int),
        ("keep-last-lines", int),
        ("page-break", enum paraStartValues),
        ("line-adjustment", enum lineAdjustmentValues),
        ("stretch-limit", int),
        ("shrink-order", adjustOrderNode),
        ("stretch-order", adjustOrderNode),
        ("next-style", ref ParaStyles),
        ("initial-style", ref CharStyles),
        ("opening-indent", enum openingIndentValues),
        ("drop-lines", int),
        ("drop-gap", dim),
        ("fit-characters", int)
      ]
        <> featureNodes
        <> [ ("background", NEither [ref Swatches, NValue LFalse]),
             ("padding", dim),
             ("border", NEither [ref Swatches, NValue LFalse]),
             ("border-width", dim),
             -- the box (docs/adr/0271)
             ("border-style", enum ["solid", "dashed", "dotted"]),
             ("border-radius", dim),
             ("border-sides", NArray (enum boxSideValues)),
             ("rule-before", ruleOrFalseNode),
             ("rule-after", ruleOrFalseNode),
             ("features", features)
           ]
    )

-- | shrink-order and stretch-order (docs/adr/0278): an array of names and arrays of names.
adjustOrderNode :: Node
adjustOrderNode = NArray (NEither [enum adjustPlaceNames, NArray (enum adjustPlaceNames)])

-- | One regex style of a paragraph style (docs/adr ADR 0015).
regexStyleNode :: Node
regexStyleNode = NTable [("pattern", str), ("style", ref CharStyles)]

-- | The keys of one named separator (root ADR 0398).
separatorNode :: Node
separatorNode =
  NTable
    [ ("kind", enum ["blank", "rule", "text"]),
      ("lines", int),
      ("space-before", int),
      ("space-after", int),
      ("text", str),
      ("character-style", ref CharStyles),
      ("align", enum ["start", "center", "end"]),
      ("rule", NTable [kv | kv@(k, _) <- ruleKeys, k `elem` ["length", "weight", "color", "style", "dash", "gap"]]),
      ("function", str),
      ("command", str)
    ]

-- | The keys of 'featureKeysOf'.
featureNodes :: [(Text, Node)]
featureNodes = zip featureKeys [enum (map fst kerningValues), int, bool, dim, enum (map fst punctuationWidthValues)]

-- | A rule spec, or false (golem-driver ADR 0027).
ruleOrFalseNode :: Node
ruleOrFalseNode = NEither [NValue LFalse, NTable ruleKeys]

-- | The keys of a rule spec (golem-driver ADR 0024, 0027, 0028).
ruleKeys :: [(Text, Node)]
ruleKeys =
  [ ("length", dim),
    ("weight", dim),
    ("space-before", dim),
    ("space-after", dim),
    ("color", ref Swatches),
    ("style", enum (map fst ruleStyleNames)),
    ("dash", dim),
    ("gap", dim),
    ("start-indent", dim),
    ("end-indent", dim),
    ("keep-in-column", bool)
  ]

-- | The OpenType features of a role or a style (docs/adr/0268).
features :: Node
features = NArray str

str, dim, int, bool :: Node
str = NValue LString
dim = NValue LDimension
int = NValue LInteger
bool = NValue LBoolean

-- | a finite number, integer or not (the coordinates of axes, Golem ADR 0358)
numberNode :: Node
numberNode = NValue LNumber

enum :: [Text] -> Node
enum = NValue . LEnum

ref :: Namespace -> Node
ref = NValue . LRef
