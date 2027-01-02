-- | The types of style.toml, their defaults and their decoders (golem-project ADR 0002, root ADR 0497).
module Golem.Project.Style.Types
  ( Dim (..),
    parseDim,
    parseSignedDim,
    oversizedDim,
    oversizedDimText,
    dimToSp,
    Grid (..),
    GridAlignment (..),
    ParagraphPitch (..),
    ParagraphSpacing (..),
    resolvedParagraphPitch,
    resolvedParagraphSpacing,
    GridPosition (..),
    PageLayout (..),
    pageBindingRight,
    singlePage,
    styleVertical,
    styleColumnCount,
    PageSize (..),
    Page (..),
    FoldMarks (..),
    FoldLine (..),
    FoldItem (..),
    FoldPages (..),
    Axis (..),
    foldMarksOf,
    GalleySection (..),
    FontRole (..),
    FontEmbedding (..),
    fontEmbeddingTargets,
    fontEmbeddingSides,
    fontSideInstance,
    FontEmbeddingSelection (..),
    validFontDisplayName,
    UnicodeFontRule (..),
    GenericFamily (..),
    genericFamilyValues,
    genericFamilyName,
    Kerning (..),
    PunctuationWidth (..),
    punctuationWidthValues,
    CharBox (..),
    charBoxValues,
    CharStyleDef (..),
    LineBreaks (..),
    ParaAlign (..),
    ParaStyleDef (..),
    OpeningIndent (..),
    openingIndentValues,
    BoxSide (..),
    boxSideValues,
    hasBox,
    noBoxStyles,
    borderStyleName,
    borderStyleAt,
    ParaStart (..),
    paraStartValues,
    LineAdjustment (..),
    lineAdjustmentValues,
    adjustPlaceNames,
    CodeStyle (..),
    defaultCodeStyle,
    plainLanguageNames,
    RegexStyleDef (..),
    noCharDef,
    noParaDef,
    parseAki,
    AkiRuleDef (..),
    AkiSetDef (..),
    builtinAkiSetNames,
    defaultAkiSetName,
    akiClassNames,
    builtinCharStyles,
    builtinParaStyles,
    tocStyleName,
    unindentedStyles,
    captionIndentKeys,
    captionZeroIndentKeys,
    zeroDim,
    unindented,
    captionIndentMessage,
    isCodeCharStyle,
    isUrlCharStyle,
    overChar,
    overPara,
    paraParent,
    charStyle,
    paraStyle,
    HeadingBlockAlign (..),
    headingBlockAlignValues,
    HeadingStyle (..),
    headingParaName,
    headingParaStyle,
    headingBoxDef,
    KeepParts (..),
    PageBreakingMode (..),
    Composition (..),
    KinsokuChoice (..),
    KinsokuSet (..),
    resolveKinsokuSet,
    RubyStyleDef (..),
    SidenoteStyle (..),
    IndexStyle (..),
    indexSectionHeadings,
    ColumnSetStyle (..),
    ColumnLayout (..),
    columnLayout,
    HiddenFolioPages (..),
    HiddenFolio (..),
    effectiveHiddenFolio,
    HeadForm (..),
    HeadPick (..),
    RunningRef (..),
    RunningPart (..),
    RunningContent (..),
    runningRefs,
    RunningHeadDef (..),
    MasterPlace (..),
    MasterDef (..),
    resolveMasters,
    basedOnCycles,
    FrameXFrom (..),
    FrameWrap (..),
    FrameFit (..),
    FitAnchor (..),
    fitAnchorFractions,
    frameFitNames,
    fitAnchorNames,
    FrameDef (..),
    FrameMarkup (..),
    FrameLink (..),
    FramePositionAnchor (..),
    LineStyleDef (..),
    TableRuleDef (..),
    TableStyleDef (..),
    tableRuleKeys,
    PathDef (..),
    GradientDef (..),
    gradientRef,
    gradientStops,
    gradientInkIssue,
    AnchorIssue (..),
    anchorScopes,
    anchorSteps,
    OutlineDef (..),
    outlinePath,
    outlineProblem,
    FrameShape (..),
    TheoremStyle (..),
    MathStyle (..),
    defaultMathStyle,
    frameShape,
    frameBaselineTop,
    baselineRatio,
    ListStyle (..),
    defaultListStyle,
    listBullets,
    textBullets,
    parseRunningFormat,
    parseRunningFormatLegacy,
    runningFormatSites,
    TitleFormatPart (..),
    parseTitleFormat,
    titleFormatSites,
    RuleSpec (..),
    DecorationSpec (..),
    defaultDecoration,
    decorationStyle,
    RuleStyle (..),
    ruleStyleNames,
    Swatch (..),
    PrintPlate (..),
    PrintPaint (..),
    printPlateRoles,
    swatchInput,
    Halftone (..),
    HalftonePlate (..),
    ProcessInk (..),
    processInks,
    SeparatorDef (..),
    Style (..),
    defaultStyle,
    pageSize,
    pageSizes,
    pageTrimSize,
    mmToSp,
    akiError,
    akiCauseCodes,
    featureKeys,
    masterPositions,
    NotesPlacement (..),
    Endnotes (..),
    defaultEndnotes,
    endnoteStyle,
    noteStyleFor,
    CaptionPosition (..),
    renderPrintingTemplate,
    negativeDim,
    QuantityKind (..),
    QuantityValue (..),
    kerningValues,
    hiddenFolioPagesValues,
  )
where

import Control.Applicative ((<|>))
import Control.DeepSeq (NFData (..))
import Control.Monad (join, unless, void, when, zipWithM)
import Data.Bifunctor (bimap)
import Data.Bifunctor qualified as Bifunctor
import Data.Char (isAsciiLower, isAsciiUpper, isControl, isDigit, isSpace)
import Data.Foldable (asum, toList)
import Data.List (find, nub)
import Data.List qualified as List
import Data.List.NonEmpty (NonEmpty (..))
import Data.List.NonEmpty qualified as NE
import Data.Map.Strict (Map)
import Data.Map.Strict qualified as Map
import Data.Maybe (catMaybes, fromMaybe, isJust, isNothing)
import Data.Ratio ((%))
import Data.Set qualified as Set
import Data.Text (Text)
import Data.Text qualified as T
import GHC.Generics (Generic)
import Golem.Bibliography.Style qualified as Bib
import Golem.Geometry (Point, forcePath, parsePathDataAndNodes)
import Golem.Highlight (kindName, languageOf, tokenKinds)
import Golem.Length (Sp (..))
import Golem.Length qualified as L
import Golem.Numerals.Format (Braces (..), FormatCause (..), FormatError (..), Legacy (..), MarkFormat (..), Piece (..), Slot (..), defaultMarkFormat, parseFormat, parseMarkFormat, unknownSlot)
import Golem.Numerals.ListMarkers (NumberFormat, parseNumberFormat)
import Golem.Numerals.Notation (arabic)
import Golem.Numerals.Numbering (NoteNumbering (..), TitlePiece (..))
import Golem.Project.Bibliography qualified as BibParser
import Golem.Project.Die (Corners (..), DieDef (..), DieShape (..))
import Golem.Project.Feature
import Golem.Project.Manifest (FailureCause (..), failAtCause, failAtCode, maxNaturalInt, naturalIntOf, naturalOf, positionSpan, readTomlTable, withCause, withCode)
import Golem.Project.PathData (Path (..), PathDataError (..), SubPath (..), pathUnit, readOutlinePath, readStylePath)
import Golem.Project.Paths (normalizeRelative, pathErrorMessage)
import Golem.Project.Position qualified as P
import Golem.Project.Production (trimMm)
import Golem.Project.Style.PathAnchors (AnchorIssue (..), anchorScopes, anchorSteps, applyAnchors, readAnchors)
import Golem.Project.Style.Read
import Golem.Syntax
import Golem.Syntax.LanguageTag (isLanguageTag)
import Golem.Syntax.SameKey (SameKey)
import Golem.Unicode.FontMatch (UnicodeFontMatch, parseUnicodeFontMatch)
import Golem.Unicode.Grapheme (graphemeClusters)
import Numeric (readFloat, readSigned)
import Numeric.Natural (Natural)
import Toml.Schema
import Toml.Schema.Matcher (inIndex, inKey)
import Toml.Semantics (valueAnn, valueType)
import Prelude hiding (fail)

-- | An absolute length in sp, or a length relative to the font size.
data Dim = Abs !Sp | Zw !Rational
  deriving stock (Eq, Show, Generic)
  deriving anyclass (NFData, SameKey)

{- | Parses @"13Q"@, @"20mm"@, @"10.5pt"@, @"22H"@, @"0.125in"@, @"1zw"@
(1in = 72pt, golem-project ADR 0010). Conversion uses
exact rationals and rounds once, half to even. Nothing too for a length
too large to be read ('oversizedDim').
-}
parseDim :: Text -> Maybe Dim
parseDim = join . readDim

{- | A dimension that may be negative: one leading @-@ and a dimension
(docs/adr ADR 0006), with no space between the @-@ and the number (root
ADR 0486).
-}
parseSignedDim :: Text -> Maybe Dim
parseSignedDim = join . readSignedDim

{- | Whether a text is written as a dimension, with a sign or without, but
is one of 2^40 sp or more, or of 2^23 zw or more, either way: 'parseDim'
and 'parseSignedDim' do not read it (root ADR 0869).
-}
oversizedDim :: Text -> Bool
oversizedDim t = maybe False isNothing (readSignedDim t)

-- | What a diagnostic says of a text 'oversizedDim' holds for.
oversizedDimText :: Text -> Text
oversizedDimText t = "長さが大きすぎます: " <> t <> "（2 の 40 乗 sp（約 5918m）未満、zw は 2 の 23 乗未満にします）"

-- | Nothing for a text that is not written as a dimension, Just Nothing for one too large.
readDim :: Text -> Maybe (Maybe Dim)
readDim t | T.strip t == "0" || T.strip t == "-0" = Just (Just (Abs 0))
readDim t =
  let (num, unit) = T.span (\c -> isDigit c || c == '.') (T.strip t)
   in do
        r <- decimal num
        case unit of
          "pt" -> Just (abs' L.Pt r)
          "in" -> Just (abs' L.In r)
          "mm" -> Just (abs' L.Mm r)
          "Q" -> Just (abs' L.Q r)
          "H" -> Just (abs' L.H r)
          "zw" -> Just (Zw <$> L.readZw r)
          _ -> Nothing
  where
    abs' u r = Abs <$> L.readSp u r
    decimal s = case T.splitOn "." s of
      [i] | not (T.null i) -> Just (fromInteger (read (T.unpack i)))
      [i, f] | not (T.null i), not (T.null f) -> Just (read (T.unpack (i <> f)) % (10 ^ T.length f))
      _ -> Nothing

readSignedDim :: Text -> Maybe (Maybe Dim)
readSignedDim t = case T.stripPrefix "-" (T.strip t) of
  Just rest
    | Just (c, _) <- T.uncons rest, c == '-' || isSpace c -> Nothing
    | otherwise -> fmap negateDim <$> readDim rest
  Nothing -> readDim t
  where
    negateDim = \case
      Abs x -> Abs (negate x)
      Zw r -> Zw (negate r)

{- | The failure of a text 'parseDim' or 'parseSignedDim' does not read: one
too large is out of the range (G03143, root ADR 0869), another is of the
message.
-}
failDim :: l -> Text -> String -> Matcher l a
failDim l t message
  | oversizedDim t = failAtCause l OutOfRange (T.unpack (oversizedDimText t))
  | otherwise = failAt l message

-- | Resolves a dimension against a font size.
dimToSp :: Sp -> Dim -> Sp
dimToSp _ (Abs s) = s
dimToSp fontSize (Zw r) = L.zwToSp fontSize r

-- | Process inks, in PDF component order (root ADR 0574).
data ProcessInk = Cyan | Magenta | Yellow | Black
  deriving stock (Eq, Ord, Show, Enum, Bounded, Generic)
  deriving anyclass (NFData, SameKey)

processInks :: [(Text, ProcessInk)]
processInks = [("c", Cyan), ("m", Magenta), ("y", Yellow), ("k", Black)]

data Halftone = Halftone
  { htDpi :: !Int,
    htPlates :: !(Map ProcessInk HalftonePlate)
  }
  deriving stock (Eq, Show, Generic)
  deriving anyclass (NFData, SameKey)

data HalftonePlate = HalftonePlate
  { hpLpi :: !Integer,
    -- | Clockwise millidegrees, in the range 0 through 89999.
    hpAngle :: !Integer,
    hpOrigin :: !(Sp, Sp)
  }
  deriving stock (Eq, Show, Generic)
  deriving anyclass (NFData, SameKey)

instance FromValue Halftone where
  fromValue = parseTableFromValue $ do
    dpi <- reqKeyOf "dpi" $ withValue $ \l n ->
      if (n :: Integer) >= 300 && n <= 2400
        then pure (fromInteger n)
        else failAtCause l OutOfRange "ハーフトーンの dpi は 300 から 2400 までの整数です"
    plates <- traverse (\(k, ink) -> fmap (ink,) <$> optKey k) processInks
    pure (Halftone dpi (Map.fromList (catMaybes plates)))

instance FromValue HalftonePlate where
  fromValue = parseTableFromValue $ do
    lpi <- reqKeyOf "lpi" $ withValue $ \l n ->
      if (n :: Integer) > 0 then pure n else failAtCause l OutOfRange "網点の lpi は正の整数です"
    angle <- reqKeyOf "angle" $ \case
      Integer' _ n -> pure ((n * 1000) `mod` 90000)
      Double' l d
        | not (isNaN d || isInfinite d),
          [(r, "")] <- readSigned readFloat (show d) ->
            pure (round ((r :: Rational) * 1000) `mod` 90000)
        | otherwise -> failAtCause l OutOfRange "網点の angle は有限の数で指定します"
      v -> failAtCause (valueAnn v) WrongType "網点の angle は数で指定します"
    origin <- optKeyOf "origin" $ withValue $ \l -> \case
      [x, y]
        | Just (Abs a) <- absolute x,
          Just (Abs b) <- absolute y ->
            pure (a, b)
      _ -> failAt l "網点の origin は符号付きの絶対長さ二つの配列です"
    pure (HalftonePlate lpi angle (fromMaybe (0, 0) origin))
    where
      absolute t = case T.strip t of
        s | Just rest <- T.stripPrefix "+" s, Just (firstChar, _) <- T.uncons rest, isDigit firstChar -> parseDim rest
        s -> parseSignedDim s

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
  deriving stock (Eq, Show, Generic)
  deriving anyclass (NFData, SameKey)

data GridAlignment = AlignGrid | AlignFree
  deriving stock (Eq, Show, Generic)
  deriving anyclass (NFData, SameKey)

data ParagraphPitch = PitchAuto | PitchDim !Dim
  deriving stock (Eq, Show, Generic)
  deriving anyclass (NFData, SameKey)

data ParagraphSpacing = SpacingLines !Int | SpacingDim !Dim
  deriving stock (Eq, Show, Generic)
  deriving anyclass (SameKey)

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
    SpacingLines n -> L.linesSp n pitch
    SpacingDim x -> dimToSp size x

-- | The physical reference edge of the type area (root ADR 0400).
data GridPosition = GutterPosition !Dim | LeftPosition !Dim | RightPosition !Dim
  deriving stock (Eq, Show, Generic)
  deriving anyclass (NFData, SameKey)

-- | Binding exists only in facing-page mode (root ADR 0400).
data PageLayout = FacingLeft | FacingRight | SinglePage
  deriving stock (Eq, Show, Generic)
  deriving anyclass (NFData, SameKey)

pageBindingRight :: Page -> Bool
pageBindingRight = (== FacingRight) . pageLayout

singlePage :: Style -> Bool
singlePage = maybe False ((== SinglePage) . pageLayout) . stPage

-- | The writing direction known before page geometry is laid out.
styleVertical :: Style -> Bool
styleVertical = maybe False pageVertical . stPage

-- | The number of columns the grid requests (root ADR 0516).
styleColumnCount :: Style -> Natural
styleColumnCount style = maybe 1 gridColumns (stPage style >>= pageGrid)

-- | [page] の size。名前は読み込みで表と照合済みである（ADR 0005）。
data PageSize
  = -- | 判型の表の名前
    NamedSize !Text
  | -- | 幅と高さ（sp）
    CustomSize !Sp !Sp
  | -- | the widths of the panels from left to right, and the height (root ADR 0797)
    PanelSize !(NonEmpty Sp) !Sp
  deriving stock (Eq, Show, Generic)
  deriving anyclass (NFData, SameKey)

data Page = Page
  { pageSizeSpec :: !PageSize,
    pageLayout :: !PageLayout,
    pageVertical :: !Bool,
    pageGrid :: !(Maybe Grid),
    -- | the bleed around the trimmed page (golem-pdf ADR 0004); 0 by default
    pageBleed :: !Sp,
    -- | fold-marks, when it is written (root ADR 0797)
    pageFoldMarks :: !(Maybe FoldMarks),
    -- | folds, when it is written; without it the edges between the panels are the folds (root ADR 0797)
    pageFolds :: !(Maybe [FoldItem])
  }
  deriving stock (Eq, Show, Generic)
  deriving anyclass (NFData, SameKey)

-- | The lines of the fold marks (root ADR 0797).
data FoldMarks = FoldMarks
  { fmLine :: !FoldLine,
    fmLength :: !Sp,
    fmWeight :: !Sp
  }
  deriving stock (Eq, Show, Generic)
  deriving anyclass (NFData, SameKey)

data FoldLine = SolidFold | DashedFold | NoFold
  deriving stock (Eq, Show, Generic)
  deriving anyclass (NFData, SameKey)

{- | An element of folds (root ADR 0797): every edge between the panels, or
a fold at a distance from the left edge ('AxisX') or from the top edge
('AxisY') of the trimmed page.
-}
data FoldItem = FromPanels | FoldAt !Axis !Sp !FoldPages
  deriving stock (Eq, Show, Generic)
  deriving anyclass (NFData, SameKey)

data Axis = AxisX | AxisY
  deriving stock (Eq, Show, Generic)
  deriving anyclass (NFData, SameKey)

data FoldPages = AllPages | OddPages | EvenPages
  deriving stock (Eq, Show, Generic)
  deriving anyclass (NFData, SameKey)

-- | The lines of the fold marks of a page: solid, 4mm and 0.25pt where it does not write them.
foldMarksOf :: Page -> FoldMarks
foldMarksOf = fromMaybe defaultFoldMarks . pageFoldMarks

defaultFoldMarks :: FoldMarks
defaultFoldMarks = FoldMarks SolidFold (L.toSp L.Mm 4) (L.toSp L.Pt (1 % 4))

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
    frLatinLicense :: !(Maybe FilePath),
    -- | Ordered PDF font overrides for Unicode characters and classes (root ADR 0549).
    frUnicodeFonts :: ![UnicodeFontRule],
    -- | The optional display name. Its default is the key in stFonts (root ADR 0550).
    frDisplayName :: !(Maybe Text),
    frJaEmbedding :: !(Maybe FontEmbedding),
    frLatinEmbedding :: !(Maybe FontEmbedding),
    -- | A target can select a different role for either side (root ADR 0587).
    frJaInstanceOverride :: !(Maybe (Maybe Text, [(Text, Double)])),
    frLatinInstanceOverride :: !(Maybe (Maybe Text, [(Text, Double)])),
    {- | ipa: the font of the IPA words, before latin and ja (root ADR 0601),
    in the instance and the axes of the role
    -} frIpa :: !(Maybe FilePath),
    -- | ipa-license: the license document of the ipa font (root ADRs 0433 and 0601)
    frIpaLicense :: !(Maybe FilePath),
    -- | Pinned SHA-256 hex digest (64 lowercase hex chars) and upstream version for ja and latin (root ADR 0718).
    frJaSha256 :: !(Maybe Text),
    frLatinSha256 :: !(Maybe Text),
    frJaVersion :: !(Maybe Text),
    frLatinVersion :: !(Maybe Text)
  }
  deriving stock (Eq, Show, Generic)
  deriving anyclass (NFData, SameKey)

-- | Per-file permission and ordered candidates for each embedding target (root ADR 0587).
data FontEmbedding = FontEmbedding
  { feAllow :: !(Set.Set Text),
    feFallback :: !(Map Text [Text]),
    feAllowSite :: !(Maybe SrcSpan),
    feFallbackSites :: !(Map Text SrcSpan)
  }
  deriving stock (Eq, Show, Generic)
  deriving anyclass (NFData, SameKey)

-- | Resolved against the project files only when building an embedded target.
data FontEmbeddingSelection = FontEmbeddingSelection
  { fesTarget :: !Text,
    -- | (normal role, scoped fallback role, Latin) to the selected role.
    fesScopeRoles :: !(Map (Text, Text, Bool) Text)
  }
  deriving stock (Eq, Show, Generic)
  deriving anyclass (NFData, SameKey)

fontEmbeddingTargets :: [Text]
fontEmbeddingTargets = ["pdf", "html", "epub"]

fontEmbeddingSides :: FontRole -> [(Text, Maybe FilePath, Maybe FontEmbedding)]
fontEmbeddingSides role =
  [("ja", frJa role, frJaEmbedding role), ("latin", frLatin role, frLatinEmbedding role)]

-- | The named instance and axes of the physical face selected for this side.
fontSideInstance :: Bool -> FontRole -> (Maybe Text, [(Text, Double)])
fontSideInstance latin role =
  fromMaybe (frInstance role, frAxes role) (if latin then frLatinInstanceOverride role else frJaInstanceOverride role)

-- | The predicates of a rule form a disjunction.
data UnicodeFontRule = UnicodeFontRule
  { ufMatches :: ![UnicodeFontMatch],
    ufFont :: !FilePath,
    ufSha256 :: !(Maybe Text),
    ufVersion :: !(Maybe Text)
  }
  deriving stock (Eq, Show, Generic)
  deriving anyclass (SameKey)

{- | Written out because golem-unicode has no 'NFData' (root ADR 0411 I5): the
fields of a 'UnicodeFontMatch' are strict texts and numbers, so that evaluated
to its constructor it is evaluated whole.
-}
instance NFData UnicodeFontRule where
  rnf (UnicodeFontRule matches font sha256 version) = foldr seq () matches `seq` rnf (font, sha256, version)

-- | The generic families a role can name (docs/adr/0423): Mincho-like, Gothic-like, and monospace.
data GenericFamily = GenericSerif | GenericSansSerif | GenericMonospace
  deriving stock (Eq, Ord, Show, Enum, Bounded, Generic)
  deriving anyclass (NFData, SameKey)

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
  deriving stock (Eq, Ord, Show, Generic)
  deriving anyclass (NFData, SameKey)

{- | The glyphs of JLReq's punctuation (docs/adr/0302): full-width, shaped
with fwid, or those of the font.
-}
data PunctuationWidth = PunctuationFullWidth | PunctuationFont
  deriving stock (Eq, Ord, Show, Generic)
  deriving anyclass (NFData, SameKey)

-- | The values of punctuation-width in style.toml.
punctuationWidthValues :: [(Text, PunctuationWidth)]
punctuationWidthValues = [("full-width", PunctuationFullWidth), ("font", PunctuationFont)]

-- | The box a regex style sets its matches in (root ADR 0661): along the line, or tate-chu-yoko.
data CharBox = CharBoxFit | CharBoxTcy
  deriving stock (Eq, Show, Generic)
  deriving anyclass (NFData, SameKey)

-- | The values of box in style.toml.
charBoxValues :: [(Text, CharBox)]
charBoxValues = [("fit", CharBoxFit), ("tcy", CharBoxTcy)]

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
    csPunctuationWidth :: !(Maybe PunctuationWidth),
    {- | the box a regex style sets its matches in, the tracking between
    the graphemes inside it in 1/1000 of the size, and its width in the
    em of the body of the paragraph (root ADR 0661)
    -} csBox :: !(Maybe CharBox),
    csInnerTracking :: !(Maybe Int),
    csBoxWidth :: !(Maybe Rational)
  }
  deriving stock (Eq, Show, Generic)
  deriving anyclass (NFData, SameKey)

-- | Whether the newlines of a paragraph break its lines.
data LineBreaks = JoinLines | KeepLines
  deriving stock (Eq, Show, Generic)
  deriving anyclass (NFData, SameKey)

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
  deriving stock (Eq, Show, Enum, Bounded, Generic)
  deriving anyclass (NFData, SameKey)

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
    psFitCharacters :: !(Maybe Int),
    -- | The named exception set for this paragraph (root ADR 0675).
    psKinsokuSet :: !KinsokuChoice
  }
  deriving stock (Eq, Show, Generic)
  deriving anyclass (NFData, SameKey)

{- | The space before the opening bracket that starts a paragraph
(docs/adr/0374, root ADR 0788): the first-line indent as it is, or less
half a character, 0 at the least, each with the space of the aki set after
it; or an indent less half a character in place of the two.
-}
data OpeningIndent = OpeningNormal | OpeningHalf | OpeningTight
  deriving stock (Eq, Show, Enum, Bounded, Generic)
  deriving anyclass (NFData, SameKey)

-- | The values of opening-indent, in the order of 'OpeningIndent' (docs/adr/0374, root ADR 0788).
openingIndentValues :: [Text]
openingIndentValues = ["normal", "half", "tight"]

{- | A side of a box (docs/adr/0271): before (the top, the right in
vertical text), after, the start of the lines and their end.
-}
data BoxSide = SideBefore | SideAfter | SideStart | SideEnd
  deriving stock (Eq, Ord, Show, Enum, Bounded, Generic)
  deriving anyclass (NFData, SameKey)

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
  deriving stock (Eq, Show, Enum, Bounded, Generic)
  deriving anyclass (NFData, SameKey)

-- | The values of page-break of a paragraph style, in the order of 'ParaStart' (docs/adr/0261).
paraStartValues :: [Text]
paraStartValues = ["any", "column", "page", "recto", "verso"]

{- | How the lines of a paragraph are adjusted (docs/adr/0274): pulling in
first, as JLReq 3.8.2 does, or a line that shrinks measured as one that
stretches.
-}
data LineAdjustment = PullInFirst | Balanced
  deriving stock (Eq, Show, Enum, Bounded, Generic)
  deriving anyclass (NFData, SameKey)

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
    cdColors :: !(Map Text Text),
    -- | plain-languages: the names that stay without colours and without a warning (root ADR 0856)
    cdPlainLanguages :: ![Text]
  }
  deriving stock (Eq, Show, Generic)
  deriving anyclass (NFData, SameKey)

defaultCodeStyle :: CodeStyle
defaultCodeStyle = CodeStyle "リスト{chapter}-{n}" False Nothing Nothing Nothing Nothing "" "" Map.empty []

-- | The token kinds of [code.colors] (golem-driver ADR 0023, root ADR 0856).
codeTokenKinds :: [Text]
codeTokenKinds = map kindName tokenKinds

-- | The names of code without colours that need no setting (root ADR 0856).
plainLanguageNames :: [Text]
plainLanguageNames = ["text", "plain"]

{- | A regex style: a pattern and the character style for its matches
(docs/adr ADR 0015), and the box and its width over those of the
character style (root ADR 0661).
-}
data RegexStyleDef = RegexStyleDef
  { rdPattern :: !Text,
    rdStyle :: !Text,
    rdBox :: !(Maybe CharBox),
    rdBoxWidth :: !(Maybe Rational)
  }
  deriving stock (Eq, Show, Generic)
  deriving anyclass (NFData, SameKey)

-- | A character style with no key written.
noCharDef :: CharStyleDef
noCharDef = CharStyleDef Nothing Nothing Nothing Nothing Nothing Nothing Nothing Nothing Nothing Nothing Nothing Nothing Nothing [] Nothing Nothing Nothing Nothing Nothing Nothing Nothing Nothing

-- | A paragraph style with no key written.
noParaDef :: ParaStyleDef
noParaDef = ParaStyleDef Nothing Nothing Nothing Nothing Nothing Nothing Nothing Nothing Nothing Nothing Nothing Nothing Nothing Nothing Nothing Nothing Nothing Nothing Nothing Nothing Nothing Nothing Nothing Nothing Nothing Nothing Nothing Nothing Nothing Nothing [] Nothing Nothing Nothing Nothing Nothing Nothing Nothing Nothing Nothing Nothing Nothing Nothing Nothing Nothing Nothing Nothing Nothing Nothing Nothing InheritKinsoku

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
      psOpeningIndent = Just OpeningTight,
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
    Just p -> decimalOf p >>= L.readZw . (/ 100)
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
  deriving stock (Eq, Show, Generic)
  deriving anyclass (NFData, SameKey)

-- | [aki-sets.<name>]: the set it is based on and the rules added after the base's.
data AkiSetDef = AkiSetDef
  { asBasedOn :: !(Maybe Text),
    asRules :: ![AkiRuleDef]
  }
  deriving stock (Eq, Show, Generic)
  deriving anyclass (NFData, SameKey)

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
      -- the head of a theorem paragraph (root ADR 0641)
      ("theorem-name", noCharDef {csBasedOn = Just "strong"}),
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
      ("code", noParaDef {psFont = Just "code", psPadding = Just (Zw (1 % 2))}),
      -- display math blocks (root ADR 0640): does not inherit body
      ("display-math", noParaDef {psSpaceBefore = Just 1, psSpaceAfter = Just 1, psSpaceBetween = Just 1, psAlign = Just ParaCenter, psSize = Just (Zw 1)})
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

-- | What a paragraph style that never indents sets, in a message (docs/adr/0262, 0367).
unindented :: Text -> Text
unindented _ = "表のセル"

-- | The message of an indent key of table (golem-driver ADR 0043, docs/adr/0367).
captionIndentMessage :: Text -> Text -> Text
captionIndentMessage n k = "段落スタイル " <> n <> " には 0 でない indent、first-line-indent、end-indent を書けません。" <> unindented n <> "は字下げをしません: " <> k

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
    (csBox u <|> csBox b)
    (csInnerTracking u <|> csInnerTracking b)
    (csBoxWidth u <|> csBoxWidth b)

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
    (case psKinsokuSet u of InheritKinsoku -> psKinsokuSet b; choice -> choice)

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

data HeadingBlockAlign = HeadingStart | HeadingCenter | HeadingEnd
  deriving stock (Eq, Show, Generic)
  deriving anyclass (NFData, SameKey)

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
    hsParagraphStyle :: !(Maybe Text),
    {- | the box of the heading, as that of a paragraph style (root ADR
    0720): Nothing is not written, Just Nothing is false
    -} hsBackground :: !(Maybe (Maybe Text)),
    hsPadding :: !(Maybe Dim),
    hsBorder :: !(Maybe (Maybe Text)),
    hsBorderWidth :: !(Maybe Dim),
    hsBorderStyle :: !(Maybe RuleStyle),
    hsBorderSides :: !(Maybe [BoxSide]),
    hsBorderRadius :: !(Maybe Dim)
  }
  deriving stock (Eq, Show, Generic)
  deriving anyclass (NFData, SameKey)

{- | The keys of the box of a heading as a paragraph style of only those
and the size (root ADR 0720), so that the box of a heading is found as
that of a paragraph ('hasBox'). The paragraph style of the heading gives
none of them.
-}
headingBoxDef :: HeadingStyle -> ParaStyleDef
headingBoxDef h =
  noParaDef
    { psSize = hsSize h,
      psBackground = hsBackground h,
      psPadding = hsPadding h,
      psBorder = hsBorder h,
      psBorderWidth = hsBorderWidth h,
      psBorderStyle = hsBorderStyle h,
      psBorderSides = hsBorderSides h,
      psBorderRadius = hsBorderRadius h
    }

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
  deriving stock (Eq, Ord, Show, Generic)
  deriving anyclass (NFData, SameKey)

-- | Select the book's set, go back to the built-in rules, or select a name.
data KinsokuChoice = InheritKinsoku | ResetKinsoku | NamedKinsoku !Text
  deriving stock (Eq, Show, Generic)
  deriving anyclass (NFData, SameKey)

-- | Additions and removals for the two sides of a line (root ADR 0675).
data KinsokuSet = KinsokuSet
  { ksStartAdd :: ![Text],
    ksStartRemove :: ![Text],
    ksEndAdd :: ![Text],
    ksEndRemove :: ![Text]
  }
  deriving stock (Eq, Show, Generic)
  deriving anyclass (NFData, SameKey)

instance FromValue KinsokuSet where
  fromValue = parseTableFromValue (KinsokuSet <$> list "start-add" <*> list "start-remove" <*> list "end-add" <*> list "end-remove")
    where
      list key = fromMaybe [] <$> optKey key

instance FromValue KinsokuChoice where
  fromValue = \case
    Text' _ "none" -> pure ResetKinsoku
    Text' _ name -> pure (NamedKinsoku name)
    v -> failAtCode (valueAnn v) "G03395" "kinsoku-set には集合名か none を文字列で書きます"

-- | Resolve a paragraph's inherited choice against the book's settings.
resolveKinsokuSet :: Style -> KinsokuChoice -> KinsokuSet
resolveKinsokuSet style choice = case selected of
  NamedKinsoku name -> Map.findWithDefault empty name (stKinsokuSets style)
  _ -> empty
  where
    selected = case choice of
      InheritKinsoku -> compKinsokuSet (stComposition style)
      explicit -> explicit
    empty = KinsokuSet [] [] [] []

-- | How pages are broken in [composition] page-breaking (root ADR 0655).
data PageBreakingMode = PageBreakOptimal | PageBreakGreedy
  deriving stock (Eq, Ord, Show, Enum, Bounded, Generic)
  deriving anyclass (NFData, SameKey)

data Composition = Composition
  { compKinsokuStrict :: !Bool,
    compKinsokuSet :: !KinsokuChoice,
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
    compKeepParts :: !KeepParts,
    {- | [composition.tate-chu-yoko] tracking: the space between two
    characters inside a tate-chu-yoko, in thousandths of its size (root ADR
    0507)
    -} compTcyTracking :: !Int,
    {- | [composition] nested-kagi = "short": the nested kagi brackets are
    set in their short glyphs in the PDF (root ADR 0632); "normal", the
    default, is False
    -} compNestedKagiShort :: !Bool,
    {- | [composition] balance-columns: balance the heights of the columns
    on a page where a multi-column flow ends (root ADR 0654); the default
    is True
    -} compBalanceColumns :: !Bool,
    {- | [composition] page-breaking: how pages are broken, "optimal" or
    "greedy" (root ADR 0655); the default is PageBreakOptimal
    -} compPageBreaking :: !PageBreakingMode,
    {- | [composition] page-shortfall: maximum lines a page may close
    earlier than full (root ADR 0655); the default is 2
    -} compPageShortfall :: !Int,
    {- | [composition] figure-distance-weight: weight of squared page
    distance of deferred figures (root ADR 0655); the default is 10
    -} compFigureDistanceWeight :: !Int,
    {- | [composition] balance-spreads: include spread mismatch and
    spread-based figure distance in page-breaking cost (root ADR 0656);
    the default is True
    -} compBalanceSpreads :: !Bool,
    {- | [composition] spread-mismatch-weight: weight of squared
    left-right line-count difference per spread (root ADR 0656);
    the default is 4
    -} compSpreadMismatchWeight :: !Int
  }
  deriving stock (Eq, Show, Generic)
  deriving anyclass (NFData, SameKey)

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
    rdReadingStyle :: !(Maybe Text),
    -- | "jukugo" | "separate": how adjacent rubies are set (root ADR 0511)
    rdAdjacent :: !Text,
    -- | the space between two base characters, in thousandths of their size (root ADR 0507)
    rdBaseTracking :: !Int
  }
  deriving stock (Eq, Show, Generic)
  deriving anyclass (NFData, SameKey)

-- | JLReq's usual setting.
defaultRubyStyleDef :: RubyStyleDef
defaultRubyStyleDef = RubyStyleDef "center" "1:2:1" "1:2:1" (Zw (1 % 2)) "kana" Nothing "jukugo" 0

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
  deriving stock (Eq, Show, Generic)
  deriving anyclass (NFData, SameKey)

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
  deriving stock (Eq, Show, Generic)
  deriving anyclass (NFData, SameKey)

-- | Whether the index of a style has its section headings, true without [index] (docs/adr/0265).
indexSectionHeadings :: Style -> Bool
indexSectionHeadings = maybe True ixSectionHeadings . stIndex

{- | A set of columns of @[column-sets.<name>]@ (root ADR 0717): the
number of its columns and the least gap between them; without
column-gap, the gap is the column-gap of [page.grid].
-}
data ColumnSetStyle = ColumnSetStyle
  { -- | 0 when it is not written, G03399
    cssColumns :: !Natural,
    cssColumnGap :: !(Maybe Dim),
    -- | where the value of columns starts in style.toml, for G07156 and G07001
    cssColumnsAt :: !Int
  }
  deriving stock (Eq, Show, Generic)
  deriving anyclass (NFData, SameKey)

{- | The columns of a set on the grid (root ADR 0717): the characters of
a column, its measure and the gap between two columns, all in sp; a set
of one column has no characters of its own.
-}
data ColumnLayout = ColumnLayout
  { clCharacters :: !(Maybe Integer),
    clMeasure :: !Sp,
    clGap :: !Sp
  }
  deriving stock (Eq, Show, Generic)
  deriving anyclass (SameKey)

{- | The columns of a set (root ADR 0717) in a type area @w@ wide, of the
size @f@ and the advance @a@ of its characters, of @n@ columns at least
@g@ apart:

> c = floor ((w − (n − 1) × g − n × f) ÷ (n × a)) + 1
> L = (c − 1) × a + f
> G = floor ((w − n × L) ÷ (n − 1))

The gap widens so that the first column starts and the last ends at the
edges of the type area; what does not divide stays after the last
column. One column is the whole width.
-}
columnLayout :: Sp -> Sp -> Sp -> Integer -> Sp -> ColumnLayout
columnLayout (Sp w) (Sp f) (Sp a) n (Sp g)
  | n <= 1 = ColumnLayout Nothing (Sp w) 0
  | otherwise =
      let c = (w - (n - 1) * g - n * f) `div` (n * max 1 a) + 1
          l = (c - 1) * a + f
       in ColumnLayout (Just c) (Sp l) (Sp ((w - n * l) `div` (n - 1)))

-- | The pages that get a hidden folio (golem-driver ADR 0021).
data HiddenFolioPages = HiddenUnnumbered | HiddenAll
  deriving stock (Eq, Show, Generic)
  deriving anyclass (NFData, SameKey)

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
  deriving stock (Eq, Show, Generic)
  deriving anyclass (NFData, SameKey)

-- | Without [hidden-folio]: enabled, on the pages without a folio, 6pt, 1.5mm.
defaultHiddenFolio :: HiddenFolio
defaultHiddenFolio = HiddenFolio True HiddenUnnumbered (Abs (L.toSp L.Pt 6)) (Abs (mmToSp (3 % 2))) False Nothing False

{- | The errors of reading [hidden-folio] (golem-driver ADR 0021): a
dimension in zw or unreadable and a value of pages outside the table are
G03006, a dimension of 0 or less G03143, a value that is not a string
G03142 and an unknown key G03136 (root ADR 0547). A gutter less than half
the size is G03029, a check after reading ('hiddenFolioChecks',
golem-driver ADR 0041).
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
              Just (Abs _) -> failAtCause l OutOfRange ("[hidden-folio] の " <> T.unpack k <> " は 0 より大きい寸法です: " <> T.unpack t)
              -- not relative to the size of the type, as the page size (golem-driver ADR 0021)
              Just (Zw _) -> failAt l ("[hidden-folio] の " <> T.unpack k <> " には zw を使えません")
              Nothing
                | isJust (parseSignedDim t) -> failAtCause l OutOfRange ("[hidden-folio] の " <> T.unpack k <> " は 0 より大きい寸法です: " <> T.unpack t)
                | otherwise -> failDim l t ("[hidden-folio] の " <> T.unpack k <> " の長さの書き方が不正です: " <> T.unpack t)
          _ -> failAtCause (valueAnn v) WrongType ("[hidden-folio] の " <> T.unpack k <> " は文字列で書きます")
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

-- | How a heading is shown in a running head (golem-driver ADR 0014, 0022).
data HeadForm = HeadShort | HeadNumbered | HeadNumber
  deriving stock (Eq, Show, Generic)
  deriving anyclass (NFData, SameKey)

-- | Which heading of a page a running head takes: the first or the last.
data HeadPick = PickFirst | PickLast
  deriving stock (Eq, Show, Generic)
  deriving anyclass (NFData, SameKey)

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
  deriving stock (Eq, Show, Generic)
  deriving anyclass (NFData, SameKey)

-- | A piece of a line of a running head: text, or a slot (True with @?@).
data RunningPart
  = PartText !Text
  | PartRef !RunningRef !Bool
  deriving stock (Eq, Show, Generic)
  deriving anyclass (NFData, SameKey)

{- | What a running head shows: lines, from the head to the foot of the
page, or nothing. The vocabulary of golem-driver ADR 0014 is read into
lines (golem-driver ADR 0022).
-}
data RunningContent
  = RunningLines !(NonEmpty [RunningPart])
  | RunningNone
  deriving stock (Eq, Show, Generic)
  deriving anyclass (NFData, SameKey)

-- | The slots of a running head, with whether each has @?@.
runningRefs :: RunningContent -> [(RunningRef, Bool)]
runningRefs = \case
  RunningLines ls -> [(r, q) | l <- toList ls, PartRef r q <- l]
  RunningNone -> []

{- | Where a master page has its running head or its folio (root ADR 0809):
at a position such as @top-outside@, or where the markup of one of its
frames has the command.
-}
data MasterPlace
  = PlaceAt !Text
  | PlaceInFrame
  deriving stock (Eq, Show, Generic)
  deriving anyclass (NFData, SameKey)

-- | The running head of a master page: its position and the contents of odd and even pages.
data RunningHeadDef = RunningHeadDef
  { rhPosition :: !MasterPlace,
    rhOdd :: !RunningContent,
    rhEven :: !RunningContent,
    rhCharacterStyle :: !(Maybe Text)
  }
  deriving stock (Eq, Show, Generic)
  deriving anyclass (NFData, SameKey)

data MasterDef = MasterDef
  { mdRunningHead :: !(Maybe RunningHeadDef),
    mdFolio :: !(Maybe (MasterPlace, Text)), -- position, format
    mdFolioCharacterStyle :: !(Maybe Text),
    -- | the text frames the master page puts on its pages, in the order written (root ADR 0438)
    mdFrames :: ![Text],
    -- | the paths of [paths] the master page puts on its pages, in the order written (root ADR 0525)
    mdPaths :: ![Text],
    -- | the master page whose items it takes over, as written (root ADR 0530)
    mdBasedOn :: !(Maybe Text),
    -- | the frame of its frames the body of its pages goes into, the master frame (root ADR 0530)
    mdBodyFrame :: !(Maybe Text)
  }
  deriving stock (Eq, Show, Generic)
  deriving anyclass (NFData, SameKey)

{- | The master pages with what they take over from their parents (root
ADR 0530): a master page has the running head, the folio and the body
frame of its parent that it does not write itself, and the frames and
the paths of its parent, then those of its own the parent does not have.
A parent may have a parent. A based-on that names no master page, or one
of a cycle of based-on ('basedOnCycles'), is taken as not written.
-}
resolveMasters :: Map Text MasterDef -> Map Text MasterDef
resolveMasters defs = Map.mapWithKey (\name _ -> resolve name) defs
  where
    cycled = Set.fromList (basedOnCycles defs)
    -- a chain outside the cycles ends, so the recursion does
    resolve name = case Map.lookup name defs of
      Nothing -> MasterDef Nothing Nothing Nothing [] [] Nothing Nothing
      Just md
        | Set.member name cycled -> md
        | Just p <- mdBasedOn md, Map.member p defs -> inherit md (resolve p)
        | otherwise -> md
    inherit own parent =
      own
        { mdRunningHead = mdRunningHead own <|> mdRunningHead parent,
          mdFolio = if isJust (mdFolio own) then mdFolio own else mdFolio parent,
          mdFolioCharacterStyle = if isJust (mdFolio own) then mdFolioCharacterStyle own else mdFolioCharacterStyle parent,
          mdFrames = after (mdFrames parent) (mdFrames own),
          mdPaths = after (mdPaths parent) (mdPaths own),
          mdBodyFrame = mdBodyFrame own <|> mdBodyFrame parent
        }
    after first more = first <> [n | n <- nub more, n `notElem` first]

{- | The master pages whose based-on leads back to themselves (root ADR
0530), by name in order: each of a cycle of based-on.
-}
basedOnCycles :: Map Text MasterDef -> [Text]
basedOnCycles defs = [name | name <- Map.keys defs, returns name]
  where
    returns name = go [] (next name)
      where
        go seen = \case
          Nothing -> False
          Just n
            | n == name -> True
            | n `elem` seen -> False
            | otherwise -> go (n : seen) (next n)
    next n = Map.lookup n defs >>= mdBasedOn >>= \p -> if Map.member p defs then Just p else Nothing

{- | Where the x of a text frame is measured from (root ADR 0438): the left
edge of the trimmed page, the edge at the spine (towards the fore-edge)
or the fore-edge (towards the spine). The last two mirror the frame on
the left and right pages.
-}
data FrameXFrom = FromLeft | FromInside | FromOutside
  deriving stock (Eq, Show, Generic)
  deriving anyclass (NFData, SameKey)

-- | How the body goes with a text frame (root ADR 0438): over it, or shortened around its bounding rectangle.
data FrameWrap = FrameWrapNone | FrameWrapAround
  deriving stock (Eq, Show, Generic)
  deriving anyclass (NFData, SameKey)

{- | How the image of a frame is fitted to it (root ADR 0527), as the
fitting of InDesign: not at all (none, 100%), filling it proportionally,
fitting it proportionally, fitting the content to it, and centring it
(100%).
-}
data FrameFit = FitNone | FitFillProportionally | FitProportionally | FitContent | FitCenter
  deriving stock (Eq, Show, Generic)
  deriving anyclass (NFData, SameKey)

-- | The reference point of the fitting of a frame (root ADR 0527).
data FitAnchor
  = AnchorTopLeft
  | AnchorTop
  | AnchorTopRight
  | AnchorLeft
  | AnchorCenter
  | AnchorRight
  | AnchorBottomLeft
  | AnchorBottom
  | AnchorBottomRight
  deriving stock (Eq, Show, Generic)
  deriving anyclass (NFData, SameKey)

-- | The values of fit (root ADR 0527).
frameFitNames :: [(Text, FrameFit)]
frameFitNames = [("none", FitNone), ("fill-proportionally", FitFillProportionally), ("fit-proportionally", FitProportionally), ("fit-content", FitContent), ("center", FitCenter)]

-- | The values of fit-anchor (root ADR 0527).
fitAnchorNames :: [(Text, FitAnchor)]
fitAnchorNames =
  [ ("top-left", AnchorTopLeft),
    ("top", AnchorTop),
    ("top-right", AnchorTopRight),
    ("left", AnchorLeft),
    ("center", AnchorCenter),
    ("right", AnchorRight),
    ("bottom-left", AnchorBottomLeft),
    ("bottom", AnchorBottom),
    ("bottom-right", AnchorBottomRight)
  ]

{- | Where a reference point is in a rectangle (root ADR 0527): the part
of its width from its left, and of its height from its top.
-}
fitAnchorFractions :: FitAnchor -> (Rational, Rational)
fitAnchorFractions = \case
  AnchorTopLeft -> (0, 0)
  AnchorTop -> (1 / 2, 0)
  AnchorTopRight -> (1, 0)
  AnchorLeft -> (0, 1 / 2)
  AnchorCenter -> (1 / 2, 1 / 2)
  AnchorRight -> (1, 1 / 2)
  AnchorBottomLeft -> (0, 1)
  AnchorBottom -> (1 / 2, 1)
  AnchorBottomRight -> (1, 1)

{- | A text frame of @[frames.<name>]@ (root ADR 0438): its rectangle (x, y or y-baseline,
width and height) or its path, as written; the origin is the top of the
trimmed page, y going down. The checks of the style make sure a frame
has exactly one of the two ('frameShape').
-}
data FrameDef = FrameDef
  { frX :: !(Maybe Dim),
    frY :: !(Maybe Dim),
    frYBaseline :: !(Maybe Dim),
    frWidth :: !(Maybe Dim),
    frHeight :: !(Maybe Dim),
    -- | the path in sp, its y going down from the top of the trimmed page
    frPath :: !(Maybe Path),
    frXFrom :: !FrameXFrom,
    frPositionAnchor :: !(Maybe FramePositionAnchor),
    frParagraphStyle :: !(Maybe Text),
    -- | horizontal or vertical; Nothing is that of [page]
    frWritingMode :: !(Maybe Text),
    frWrap :: !FrameWrap,
    -- | the text of a frame a master page puts (no expression)
    frText :: !(Maybe Text),
    -- | the markup of a frame a master page puts (root ADR 0809)
    frMarkup :: !(Maybe FrameMarkup),
    -- | the line style of [line-styles] of its border (root ADR 0525)
    frLineStyle :: !(Maybe Text),
    -- | the image file of a frame a master page puts, and its alternative text (root ADR 0527)
    frImage :: !(Maybe Text),
    frAlt :: !(Maybe Text),
    -- | how its image is fitted to it, and the reference point (root ADR 0527)
    frFit :: !FrameFit,
    frFitAnchor :: !FitAnchor,
    -- | the gap between a frame of wrap around and the body, 1zw by default (root ADR 0625)
    frWrapGap :: !Dim
  }
  deriving stock (Eq, Show, Generic)
  deriving anyclass (SameKey)

-- | The path is of golem-geometry, which has no deepseq (root ADR 0437).
instance NFData FrameDef where
  rnf (FrameDef x y yBaseline width height path xFrom positionAnchor paragraph writingMode wrap text markup line image alt fit fitAnchor wrapGap) =
    maybe () forcePath path
      `seq` rnf (x, y, yBaseline, width, height)
      `seq` rnf (xFrom, positionAnchor, paragraph, writingMode, wrap, text)
      `seq` rnf (markup, line, image, alt, fit, fitAnchor, wrapGap)

-- | The markup of a frame on odd and on even pages, as written (root ADR 0809).
data FrameMarkup = FrameMarkup {fmOdd :: !Text, fmEven :: !Text}
  deriving stock (Eq, Show, Generic)
  deriving anyclass (NFData, SameKey)

-- | One string for both pages, or a table of even and odd.
instance FromValue FrameMarkup where
  fromValue v = case v of
    Text' _ t -> pure (FrameMarkup t t)
    Table' _ _ -> parseTableFromValue (flip FrameMarkup <$> reqKey "even" <*> reqKey "odd") v
    _ -> failAtCause (valueAnn v) WrongType "markup には文字列か、even と odd の両方を持つ表を書きます"

{- | Where the text of a frame goes on (root ADR 0674): the frame of
@[frame-links.<name>]@ goes on in the frame @next@, on the same page
(page-offset 0) or on the next (1). The checks of the style make sure that
next names a frame (G03390) and keep the page offset to those two (G03394).
-}
data FrameLink = FrameLink
  { flNext :: !Text,
    flPageOffset :: !Integer
  }
  deriving stock (Eq, Show, Generic)
  deriving anyclass (NFData, SameKey)

instance FromValue FrameLink where
  -- next not written is empty, which the checks of the style report (G03390)
  fromValue = parseTableFromValue (FrameLink . fromMaybe "" <$> optKey "next" <*> (fromMaybe 0 <$> optKey "page-offset"))

-- | The named path and the named node a rectangular frame starts from (root ADR 0571).
data FramePositionAnchor = FramePositionAnchor
  { fpaPath :: !Text,
    fpaPoint :: !Text
  }
  deriving stock (Eq, Show, Generic)
  deriving anyclass (NFData, SameKey)

{- | A line style of @[line-styles.<name>]@ (root ADR 0525): the keys of a
rule spec that draw the line, its weight in sp (0.3pt by default), its
swatch, and its style with the lengths resolved from the weight.
-}
data LineStyleDef = LineStyleDef {lsdWeight :: !Sp, lsdColor :: !(Maybe Text), lsdStyle :: !RuleStyle}
  deriving stock (Eq, Show, Generic)
  deriving anyclass (NFData, SameKey)

{- | A rule of a table style as written (root ADR 0526): none (@false@),
the name of a line style of @[line-styles]@, or a line style written as
a table.
-}
data TableRuleDef = TableRuleOff | TableRuleNamed !Text | TableRuleLine !LineStyleDef
  deriving stock (Eq, Show, Generic)
  deriving anyclass (NFData, SameKey)

-- | A table style of @[table-styles.<name>]@ (root ADR 0526): the rules it writes, by their keys.
newtype TableStyleDef = TableStyleDef (Map Text TableRuleDef)
  deriving stock (Eq, Show, Generic)
  deriving anyclass (NFData, SameKey)

-- | The keys of the rules of a table style (root ADR 0526), in the order of the ADR.
tableRuleKeys :: [Text]
tableRuleKeys = ["frame-before", "frame-after", "frame-start", "frame-end", "header", "rows", "columns"]

{- | A path of @[paths.<name>]@ (root ADR 0525): its path in sp, y going
down from the top of the trimmed page (none when the key path is not
written, G03309), where its x is measured from, and the name of its line
style.
-}
data PathDef = PathDef
  { pdPath :: !(Maybe Path),
    pdXFrom :: !FrameXFrom,
    pdLineStyle :: !(Maybe Text),
    pdFillName :: !(Maybe Text),
    pdGradient :: !(Maybe GradientDef),
    pdAnchors :: !(Map Text Point),
    pdAnchorIssues :: ![AnchorIssue]
  }
  deriving stock (Eq, Show, Generic)
  deriving anyclass (SameKey)

instance NFData PathDef where
  rnf (PathDef path xFrom line fill gradient anchors issues) = maybe () forcePath path `seq` rnf (xFrom, line, fill, gradient, anchors, issues)

-- | Named fill geometry and ordered stops, whose colours name swatches (root ADR 0576).
data GradientDef
  = LinearGradient !(Point, Point) !(NonEmpty (Rational, Text))
  | RadialGradient !Point !Sp !(NonEmpty (Rational, Text))
  deriving stock (Eq, Show, Generic)
  deriving anyclass (NFData, SameKey)

gradientStops :: GradientDef -> NonEmpty (Rational, Text)
gradientStops = \case
  LinearGradient _ stops -> stops
  RadialGradient _ _ stops -> stops

gradientRef :: Text -> Maybe Text
gradientRef text = do
  name <- T.stripPrefix "gradient:" text
  if validStyleName name then Just name else Nothing

{- | An outline of @[outlines.<name>]@ (root ADR 0464): its path in the
coordinates of the image of a figure, of no unit, or why it cannot be
read. The checks of the style put out G03300 for one that cannot be read
or is not closed ('outlineChecks').
-}
newtype OutlineDef = OutlineDef {olPath :: Either Text Path}
  deriving stock (Eq, Show, Generic)
  deriving anyclass (SameKey)

instance NFData OutlineDef where
  rnf (OutlineDef path) = either rnf forcePath path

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

-- | A text frame rectangle (x, y or y-baseline, width, height) or a path.
data FrameShape = FrameRect !Dim !Dim !Dim !Dim | FramePath !Path
  deriving stock (Eq, Show, Generic)
  deriving anyclass (SameKey)

-- | The shape of a frame that has exactly one: all four keys of the rectangle, or a path.
frameShape :: FrameDef -> Maybe FrameShape
frameShape f = case (frX f, frY f <|> frYBaseline f, frWidth f, frHeight f, frPath f) of
  (Just x, Just y, Just w, Just h, Nothing) | isNothing (frY f) || isNothing (frYBaseline f) -> Just (FrameRect x y w h)
  (Nothing, Nothing, Nothing, Nothing, Just p) -> Just (FramePath p)
  _ -> Nothing

{- | The baseline of horizontal text sits this far down the em box (the
ideographic em box of common Japanese fonts: ascent 880, descent 120).
-}
baselineRatio :: Rational
baselineRatio = 88 / 100

-- | Resolve a horizontal frame's top edge from its first baseline (root ADR 0562).
frameBaselineTop :: Sp -> Dim -> Sp
frameBaselineTop size position = dimToSp size position - L.zwToSp size baselineRatio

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
  deriving stock (Eq, Show, Generic)
  deriving anyclass (NFData, SameKey)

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
  deriving stock (Eq, Show, Generic)
  deriving anyclass (NFData, SameKey)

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
  deriving stock (Eq, Show, Generic)
  deriving anyclass (NFData, SameKey)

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
  deriving stock (Eq, Show, Generic)
  deriving anyclass (NFData, SameKey)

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
  deriving stock (Eq, Ord, Show, Generic)
  deriving anyclass (NFData, SameKey)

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
for an unknown key, at the table (G03136, root ADR 0547). A dimension out
of its range is G03143, a value that is not a string G03142 (root ADR
0547). The swatch of color is checked by the user of the style (G03013).
-}
instance FromValue RuleSpec where
  fromValue = parseTableFromValue $ do
    len <- optKeyOf "length" $ ruleDim "length" $ \l d ->
      if positiveDim d then pure d else failAtCause l OutOfRange "罫線の length は 0 より大きい寸法です"
    LineKeys weight' color styleOf dashOf gapOf <- lineKeys False
    let weight = (\case Abs x -> x; Zw _ -> 0) <$> weight'
        space key = optKeyOf key $ ruleDim key $ \l d ->
          if negativeDim d then failAtCause l OutOfRange (T.unpack ("罫線の " <> key <> " は 0 以上の寸法です")) else pure d
    before <- space "space-before"
    after <- space "space-after"
    -- the place of a paragraph or heading rule (golem-driver ADR 0027); negative is out of the column
    let indent key = optKeyOf key $ ruleDim key (curry pure)
    startIndent <- fmap snd <$> indent "start-indent"
    endIndentAt <- indent "end-indent"
    let endIndent = snd <$> endIndentAt
    keepIn <- optKey "keep-in-column"
    case (len, endIndentAt) of
      -- two keys that cannot go together (G03144, root ADR 0547)
      (Just _, Just (l, _)) -> failTableAt l (withCode "G03144" "罫線の length と end-indent は一緒に書けません")
      _ -> pure ()
    let w = fromMaybe defaultRuleWeight weight
        abs' = fmap (\case Abs x -> x; Zw _ -> 0)
        style = lineStyle w styleOf (abs' dashOf) (abs' gapOf)
    pure (RuleSpec len w before after color style (fromMaybe (Zw 0) startIndent) endIndent (fromMaybe True keepIn))
    where
      ruleDim key check v = case v of
        Integer' l 0 -> check l (Abs 0)
        Text' l t -> maybe (failDim l t (T.unpack ("罫線の " <> key <> " を寸法として読めません: " <> t))) (check l) (parseSignedDim t)
        _ -> failAtCause (valueAnn v) WrongType (T.unpack ("罫線の " <> key <> " は \"0.3pt\" のように文字列で書きます"))
      positiveDim = \case
        Abs x -> x > 0
        Zw r -> r > 0

-- | The keys of a rule spec and of a decoration that draw the line (golem-driver ADR 0028, docs/adr/0270).
data LineKeys = LineKeys !(Maybe Dim) !(Maybe Text) !(Text, Maybe [Int]) !(Maybe Dim) !(Maybe Dim)
  deriving stock (Generic)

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
          | otherwise -> failAtCause l OutOfRange (T.unpack ("罫線の " <> key <> " は 0 より大きい寸法です"))
        Abs x
          | x > 0 -> pure (l, Abs x)
          | otherwise -> failAtCause l OutOfRange (T.unpack ("罫線の " <> key <> " は 0 より大きい寸法です"))
  weight <- positive "weight"
  color <- optKeyOf "color" $ \case
    Text' _ t -> pure t
    v -> failAtCause (valueAnn v) WrongType "罫線の color はスウォッチの名前を文字列で書きます"
  styleName <- optKeyOf "style" $ \case
    Text' l t
      | Just multi <- lookup t ruleStyleNames -> pure (l, t, multi)
      | otherwise -> failAt l (T.unpack ("罫線の style に使えない値です: " <> t <> "（" <> T.intercalate ", " (map fst ruleStyleNames) <> " のどれか）"))
    v -> failAtCause (valueAnn v) WrongType "罫線の style は \"solid\" のように文字列で書きます"
  dash <- positive "dash"
  gap <- positive "gap"
  let name = maybe "solid" (\(_, t, _) -> t) styleName
      multi = styleName >>= \(_, _, m) -> m
      -- a key without effect on the style is an error (golem-driver ADR 0028)
      refuse key = \case
        Just (l, _) -> liftMatcher (failAtCode l "G03144" (T.unpack ("罫線の " <> key <> " は style が " <> name <> " のときには書けません")))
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
      Text' l t -> maybe (failDim l t (T.unpack ("罫線の " <> key <> " を寸法として読めません: " <> t))) (check l) (parseSignedDim t)
      _ -> failAtCause (valueAnn v) WrongType (T.unpack ("罫線の " <> key <> " は \"0.3pt\" のように文字列で書きます"))

{- | The table of an underline or a strikethrough (docs/adr/0270): the keys
of a rule spec that draw the line, zw allowed, and offset; the keys of
the length and the place of a rule are unknown keys (G03136, root ADR 0547).
-}
instance FromValue DecorationSpec where
  fromValue = parseTableFromValue $ do
    LineKeys weight color style dash gap <- lineKeys True
    offset <- optKeyOf "offset" $ \case
      Integer' _ 0 -> pure (Abs 0)
      Text' l t -> maybe (failDim l t (T.unpack ("offset の長さの書き方が不正です: " <> t <> "（0.05zw や -1pt のように書きます）"))) pure (parseSignedDim t)
      v -> failAtCause (valueAnn v) WrongType "offset は \"0.05zw\" のように文字列で書きます"
    side <- enumKey "side" ["left", "right"]
    let d = defaultDecoration
    pure (DecorationSpec (fromMaybe (dsWeight d) weight) (fromMaybe (dsOffset d) offset) style dash gap color (fromMaybe "right" side))

-- | 0.3pt.
defaultRuleWeight :: Sp
defaultRuleWeight = L.toSp L.Pt (3 % 10)

newtype Swatch = Swatch (Int, Int, Int, Int)
  deriving stock (Eq, Show, Generic)
  deriving anyclass (NFData, SameKey)

-- | A named colorant and its production role (root ADR 0660).
data PrintPlate = PrintPlate
  { plateName :: !Text,
    plateRole :: !Text,
    plateCmyk :: !(Int, Int, Int, Int),
    plateMaxUm :: !(Maybe Integer),
    -- | What the printer is told of the foil or the ink, as written; Golem does not read it (root ADR 0839).
    plateMaterial :: !(Maybe Text)
  }
  deriving stock (Eq, Show, Generic)
  deriving anyclass (NFData, SameKey)

data PrintPaint = PrintPaint
  { paintTints :: !(Map Text Int),
    paintStroke :: !Bool,
    paintFill :: !Bool,
    paintMode :: !Int
  }
  deriving stock (Eq, Show, Generic)
  deriving anyclass (NFData, SameKey)

printPlateRoles :: [Text]
printPlateRoles = ["spot", "white", "varnish", "op-varnish", "high-uv", "emboss", "deboss", "pseudo-emboss", "foil", "height", "cut", "crease", "perforate"]

-- | The alternate process color and graphics state for one swatch.
data SwatchInput = SwatchInput !(Maybe Swatch) !(Maybe (Map Text Int)) !(Maybe Bool) !(Maybe Bool) !Int
  deriving stock (Eq, Show, Generic)

swatchInput :: Style -> Text -> Maybe (Swatch, Maybe PrintPaint)
swatchInput style name = (,Map.lookup name (stPrintPaints style)) <$> Map.lookup name (stSwatches style)

{- | Why the stops of a gradient cannot be painted by one shading on their
plates (root ADR 0793): it has one overprint for fills, and a DeviceN has
32 colorants at the most, the four of the process colours among them when a
stop is in a process colour.
-}
gradientInkIssue :: Style -> GradientDef -> Maybe Text
gradientInkIssue style gradient
  | any ((/= overprint first') . overprint) rest = Just "停止点のスウォッチの overprint-fill と overprint-mode をそろえます"
  | colorants > 32 = Just ("停止点の版は 32 までです（" <> T.pack (show colorants) <> "）")
  | otherwise = Nothing
  where
    first' :| rest = snd <$> gradientStops gradient
    paint name = Map.lookup name (stPrintPaints style)
    -- the mode matters only with overprint
    overprint name = case paint name of
      Just p | paintFill p -> Just (paintMode p)
      _ -> Nothing
    plates name = maybe Map.empty paintTints (paint name)
    names = first' : rest
    used = Map.unions (map plates names)
    colorants = if Map.null used then 4 else Map.size used + (if any (Map.null . plates) names then 4 else 0)

-- | A project separator before layout (root ADR 0398).
data SeparatorDef
  = SeparatorBlank !Int
  | SeparatorRule !Int !Int !Text !RuleSpec
  | SeparatorText !Int !Int !Text !Text !(Maybe Text)
  | SeparatorFunction !FilePath !Text
  deriving stock (Eq, Show, Generic)
  deriving anyclass (NFData, SameKey)

{- | A separator of style.toml (root ADR 0398). Each cause has the code of
the same cause elsewhere (root ADR 0547): a key the kind cannot take, or
kind with function, G03144; no kind nor function, or a key the kind
needs, G03166; a negative space or no line G03143; a function outside the
root G03003, as when the build finds it; a kind not of the three, an
align not of the three, a text empty or of more than one line and a
function that is no .emet G03006.
-}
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
              written =
                [ ("lines", isJust (lines' :: Maybe Int)),
                  ("space-before", isJust before),
                  ("space-after", isJust after),
                  ("text", isJust content),
                  ("character-style", isJust (characterStyleName :: Maybe Text)),
                  ("align", isJust align),
                  ("rule", isJust rule),
                  ("function", isJust function),
                  ("command", isJust command)
                ]
              -- the keys written that the kind does not take
              others allowed = [key | (key, True) <- written, key `notElem` allowed]
              at = valueAnn v
              cannotTake name keys = failTableAt at (withCode "G03144" (T.unpack ("区切りの " <> name <> " には " <> T.intercalate "、" keys <> " を書けません")))
              needs key = failTableAt at (withCode "G03166" (T.unpack ("区切りには " <> key <> " が要ります")))
              negativeSpace = failTableAt at (withCause OutOfRange "区切りの space-before と space-after は 0 以上の整数です")
              wrongAlign = failTableAt at "区切りの align は start、center、end のどれかです"
              spaced = b >= 0 && a >= 0
              aligned = centered `elem` ["start", "center", "end"]
          case (kind :: Maybe Text, function :: Maybe Text, command :: Maybe Text) of
            (Nothing, Nothing, _) -> needs "kind か function"
            (Just _, Just _, _) -> failTableAt at (withCode "G03144" "区切りには kind と function を一緒に書けません")
            (Nothing, Just path, cmd)
              | keys@(_ : _) <- others ["function", "command"] -> cannotTake "function" keys
              | otherwise -> case cmd of
                  Nothing -> needs "command"
                  Just c
                    | not (".emet" `T.isSuffixOf` path) -> failTableAt (keyPosition v "function") (T.unpack ("区切りの function には .emet のパスを書きます: " <> path))
                    | Left e <- normalizeRelative (T.unpack path) -> failTableAt (keyPosition v "function") (withCode "G03003" (pathErrorMessage e <> ": " <> T.unpack path))
                    | T.null c -> failTableAt (keyPosition v "command") "区切りの command には関数の名前を書きます"
                    | otherwise -> pure (SeparatorFunction (T.unpack path) c)
            (Just name, Nothing, _)
              | name `notElem` ["blank", "rule", "text"] -> failTableAt (keyPosition v "kind") (T.unpack ("区切りの kind は blank、rule、text のどれかです: " <> name))
            (Just "blank", Nothing, _)
              | keys@(_ : _) <- others ["lines"] -> cannotTake "blank" keys
              | otherwise -> case lines' of
                  Nothing -> needs "lines"
                  Just n
                    | n > 0 -> pure (SeparatorBlank n)
                    | otherwise -> failTableAt (keyPosition v "lines") (withCause OutOfRange "区切りの lines は 1 以上の整数です")
            (Just "rule", Nothing, _)
              | keys@(_ : _) <- others ["space-before", "space-after", "align", "rule"] -> cannotTake "rule" keys
              | not spaced -> negativeSpace
              | not aligned -> wrongAlign
              | otherwise -> pure (SeparatorRule b a centered (fromMaybe (RuleSpec Nothing defaultRuleWeight Nothing Nothing Nothing RuleSolid (Zw 0) Nothing True) rule))
            (Just _, Nothing, _)
              | keys@(_ : _) <- others ["space-before", "space-after", "align", "text", "character-style"] -> cannotTake "text" keys
              | not spaced -> negativeSpace
              | not aligned -> wrongAlign
              | otherwise -> case content of
                  Nothing -> needs "text"
                  Just txt
                    | T.null txt || T.any (`elem` ['\n', '\r']) txt -> failTableAt (keyPosition v "text") "区切りの text には空でない一行の文字列を書きます"
                    | otherwise -> pure (SeparatorText b a centered txt characterStyleName)
      )
      v

data Style = Style
  { stPage :: !(Maybe Page),
    -- | [page.die]: what the page is cut to (root ADR 0843)
    stPageDie :: !(Maybe DieDef),
    stLayoutValues :: !(Map Text (QuantityKind, QuantityValue)),
    stFonts :: !(Map Text FontRole),
    stFontEmbeddingSelection :: !(Maybe FontEmbeddingSelection),
    -- | the built-in character styles with the user's definitions over them
    stCharStyles :: !(Map Text CharStyleDef),
    -- | the built-in paragraph styles with the user's definitions over them
    stParaStyles :: !(Map Text ParaStyleDef),
    stSeparators :: !(Map Text SeparatorDef),
    stHeadings :: !(Map Int HeadingStyle),
    stComposition :: !Composition,
    stKinsokuSets :: !(Map Text KinsokuSet),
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
    stHalftones :: !(Map Text Halftone),
    -- | [tables] number: the format of table numbers (docs/adr/0262)
    stTableNumber :: !Text,
    -- | [tables] caption-position: the side of the captions of tables (docs/adr/0262)
    stTableCaption :: !CaptionPosition,
    stWrapGap :: !Dim,
    -- | [figures] caption-position, caption-align and caption-gap: those of a figure that does not write them, by their names (root ADR 0509)
    stFigureCaptionPosition :: !Text,
    -- | Nothing when [figures] does not write it: the default goes by the place of the caption (root ADR 0645)
    stFigureCaptionAlign :: !(Maybe Text),
    stFigureCaptionGap :: !Dim,
    -- | [figures] number-style and title-style: the character styles of the number and of the title of a caption (root ADR 0509)
    stFigureNumberStyle :: !(Maybe Text),
    stFigureTitleStyle :: !(Maybe Text),
    -- | [figures] align, space-before and space-after (root ADR 0641)
    stFigureAlign :: !Text,
    stFigureSpaceBefore :: !(Maybe Int),
    stFigureSpaceBeforeDim :: !(Maybe Dim),
    stFigureSpaceAfter :: !(Maybe Int),
    stFigureSpaceAfterDim :: !(Maybe Dim),
    -- | [theorems.<paragraph style>] (root ADR 0641)
    stTheorems :: !(Map Text TheoremStyle),
    -- | [math] (root ADR 0641)
    stMath :: !MathStyle,
    stIntent :: !(Maybe FilePath),
    stSwatches :: !(Map Text Swatch),
    stPlates :: !(Map Text PrintPlate),
    -- | the names of the plates as style.toml declares them, which number the PDFs of the plates of finishing (root ADR 0840)
    stPlateOrder :: ![Text],
    stPrintPaints :: !(Map Text PrintPaint),
    -- | the master pages with what they take over from their parents (root ADR 0530, 'resolveMasters')
    stMasters :: !(Map Text MasterDef),
    -- | the master pages as written, which the checks of the style read (root ADR 0530)
    stMasterDefs :: !(Map Text MasterDef),
    -- | the text frames by their names (root ADR 0438)
    stFrames :: !(Map Text FrameDef),
    -- | the frames the text of a frame goes on in, by the name of the frame (root ADR 0674)
    stFrameLinks :: !(Map Text FrameLink),
    -- | the line styles and the paths by their names (root ADR 0525)
    stLineStyles :: !(Map Text LineStyleDef),
    stPaths :: !(Map Text PathDef),
    stGradients :: !(Map Text GradientDef),
    -- | the table styles by their names, default when it is written, and [tables] table-style as written (root ADR 0526)
    stTableStyles :: !(Map Text TableStyleDef),
    stTableStyle :: !(Maybe Text),
    -- | [tables] keep-first-rows and keep-last-rows: the body rows kept on each side of a break of a table (root ADR 0646)
    stTableKeepFirstRows :: !Int,
    stTableKeepLastRows :: !Int,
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
    -- | [column-sets.<name>]: the named sets of columns (root ADR 0717)
    stColumnSets :: !(Map Text ColumnSetStyle),
    stBibliography :: !(Bib.Bibliography Dim),
    -- | [code] and [code.colors] (golem-driver ADR 0023)
    stCode :: !CodeStyle,
    -- | [hidden-folio] (golem-driver ADR 0021)
    stHiddenFolio :: !HiddenFolio,
    -- | [quotes]: the quotation marks of [q] by primary language, in lower case, outermost first (root ADR 0631)
    stQuotes :: !(Map Text [Text]),
    -- | [math.macros]: project-wide TeX math macros (root ADR 0639)
    stMathMacros :: !(Map Text Text),
    -- | [tikz.styles]: project-wide TikZ styles (root ADR 0642)
    stTikzStyles :: !(Map Text Text)
  }
  deriving stock (Eq, Show, Generic)
  deriving anyclass (NFData, SameKey)

defaultComposition :: Composition
defaultComposition = Composition True InheritKinsoku False defaultRubyStyleDef "sesame" 100 200 (Abs 0) False Nothing 50 10000 Map.empty KeepColumn 0 False True PageBreakOptimal 2 10 True 4

defaultStyle :: Style
defaultStyle =
  Style
    { stPage = Nothing,
      stPageDie = Nothing,
      stLayoutValues = Map.empty,
      stFonts = Map.empty,
      stFontEmbeddingSelection = Nothing,
      stCharStyles = builtinCharStyles,
      stParaStyles = builtinParaStyles,
      stSeparators = Map.empty,
      stHeadings = Map.empty,
      stComposition = defaultComposition,
      stKinsokuSets = Map.empty,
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
      stHalftones = Map.empty,
      stTableNumber = "表{chapter}-{n}",
      stTableCaption = CaptionAbove,
      stWrapGap = Zw 1,
      stFigureCaptionPosition = "below",
      stFigureCaptionAlign = Nothing,
      stFigureCaptionGap = Abs 0,
      stFigureNumberStyle = Nothing,
      stFigureTitleStyle = Nothing,
      stFigureAlign = "start",
      stFigureSpaceBefore = Just 0,
      stFigureSpaceBeforeDim = Nothing,
      stFigureSpaceAfter = Just 0,
      stFigureSpaceAfterDim = Nothing,
      stTheorems = Map.empty,
      stMath = defaultMathStyle,
      stIntent = Nothing,
      stSwatches = Map.empty,
      stPlates = Map.empty,
      stPlateOrder = [],
      stPrintPaints = Map.empty,
      stMasters = Map.empty,
      stMasterDefs = Map.empty,
      stFrames = Map.empty,
      stFrameLinks = Map.empty,
      stLineStyles = Map.empty,
      stPaths = Map.empty,
      stGradients = Map.empty,
      stTableStyles = Map.empty,
      stTableStyle = Nothing,
      stTableKeepFirstRows = 2,
      stTableKeepLastRows = 2,
      stOutlines = Map.empty,
      stTocLeader = "dots",
      stPrintingsFormat = Nothing,
      stLists = defaultListStyle,
      stAkiSets = Map.empty,
      stIndex = Nothing,
      stColumnSets = Map.empty,
      stBibliography = Bib.defaultBibliography,
      stCode = defaultCodeStyle,
      stHiddenFolio = defaultHiddenFolio,
      stQuotes = Map.empty,
      stMathMacros = Map.empty,
      stTikzStyles = Map.empty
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
  PanelSize ws h -> (sum ws, h)

-- | Millimetres to sp, rounded once, half to even.
mmToSp :: Rational -> Sp
mmToSp = L.toSp L.Mm

{- | A name of the table, or @{ width, height }@ or @{ panels, height }@ in
absolute dimensions greater than 0 (ADR 0005, root ADR 0797). Errors are at
the value of size.
-}
instance FromValue PageSize where
  fromValue v = case v of
    Text' l n
      | isJust (pageSize n) -> pure (NamedSize n)
      | otherwise -> failAt l ("未知の判型です: " <> T.unpack n <> "。表にない判型は size = { width = \"…\", height = \"…\" } で書きます")
    Table' l (MkTable t)
      | Map.member "panels" t, Map.member "width" t -> failAtCode l "G03144" "判型の width と panels は一緒に書けません。どちらか一方を書きます"
      | Map.member "panels" t -> do
          (ps, h) <- parseTableFromValue ((,) <$> reqKeyOf "panels" (panelsAt l) <*> optKeyOf "height" (panelSide l "panels を書いた判型の高さ")) v
          maybe (missing l) (pure . PanelSize ps) h
    Table' l _ -> do
      (w, h) <- parseTableFromValue ((,) <$> dimKey "width" <*> dimKey "height") v
      case (w, h) of
        (Just w', Just h') -> CustomSize <$> side l w' <*> side l h'
        _ -> missing l
    _ -> failAtCause (valueAnn v) WrongType "判型の名前か、{ width = ..., height = ... } か、{ panels = [...], height = ... } を書きます"
    where
      missing l = failAtCode l "G03152" "判型には height と、width か panels のどちらか一方を書きます。panels は左から右へのパネルの幅の配列です（panels = [\"80mm\", \"127mm\"] のように書きます）"
      panelsAt l = \case
        List' _ (x : xs) -> traverse (\(i, p) -> panelSide l ("panels の左から " <> show i <> " 番目のパネルの幅") p) (NE.zip (1 :| [2 :: Int ..]) (x :| xs))
        List' _ [] -> failAtCode l "G03152" "panels には、左から右へのパネルの幅を一つ以上書きます（panels = [\"80mm\", \"127mm\"] のように書きます）"
        _ -> failAt l "panels は、左から右へのパネルの幅の配列です（panels = [\"80mm\", \"127mm\"] のように書きます）"
      panelSide l what x = case signedDimOf x of
        Just (Abs s)
          | s > 0 -> pure s
          | otherwise -> failAtCode l "G03153" (what <> "は 0 より大きい寸法です")
        Just (Zw _) -> failAtCode l "G03153" (what <> "には zw を使えません")
        Nothing -> failAt l (what <> "を寸法として読めません（80mm のように書きます）")
      side l = \case
        Abs x
          | x > 0 -> pure x
          | otherwise -> failAtCode l "G03153" "判型の幅と高さは 0 より大きい寸法です"
        -- the page size does not depend on the size of the type, as the bleed
        Zw _ -> failAtCode l "G03153" "判型には zw を使えません"

-- | A dimension with a sign, or the number 0; Nothing for a value that is none.
signedDimOf :: Value' l -> Maybe Dim
signedDimOf = \case
  Integer' _ 0 -> Just (Abs 0)
  Text' _ t -> parseSignedDim t
  _ -> Nothing

newtype DimV = DimV Dim
  deriving stock (Generic)

instance FromValue DimV where
  fromValue (Integer' _ 0) = pure (DimV (Abs 0))
  fromValue (Text' l t) = case parseDim t of
    Just d -> pure (DimV d)
    Nothing
      -- the names of aki amounts and percentages are only for aki (docs/adr ADR 0019): G03157 (root ADR 0547)
      | Just _ <- parseAki t -> failAtCode l "G03157" (T.unpack (akiError ("アキの量の名前と百分率は、アキの量を書く欄でだけ使えます。寸法は 0.5zw や 2mm のように書きます: " <> t)))
      -- a negative dimension where it cannot be negative is out of the range (G03143, root ADR 0547)
      | isJust (parseSignedDim t) -> failAtCause l OutOfRange ("長さには 0 以上の寸法を書きます: " <> T.unpack t)
      | otherwise -> failDim l t ("長さの書き方が不正です: " <> T.unpack t <> "（13Q や 20mm のように書きます）")
  fromValue v = failAtCause (valueAnn v) WrongType "長さは文字列で書きます"

-- | The message of G03020 (docs/adr ADR 0019).
akiError :: Text -> Text
akiError why = "アキの量の指定が正しくありません: " <> why

{- | The codes of the causes of aki that have the message of 'akiError' and
keep their code where an error of aki is otherwise G03020 (root ADR 0547):
the order of the amounts, the classes, a set of the name of a built-in set
and an aki name in a dimension.
-}
akiCauseCodes :: [Text]
akiCauseCodes = ["G03154", "G03155", "G03156", "G03157"]

-- | An aki amount of a rule.
newtype AkiV = AkiV Rational
  deriving stock (Generic)

instance FromValue AkiV where
  fromValue (Integer' _ 0) = pure (AkiV 0)
  fromValue (Text' l t) = maybe (failAt l (T.unpack (akiError ("アキの量として読めません: " <> t)))) (pure . AkiV) (parseAki t)
  fromValue v = failAt (valueAnn v) (T.unpack (akiError "アキの量は \"四分\" や \"25%\" のように文字列で書きます"))

-- | The classes of one side of a rule: a name or an array of names.
newtype ClassesV = ClassesV [Text]
  deriving stock (Generic)

instance FromValue ClassesV where
  fromValue (Text' _ t) = pure (ClassesV [t])
  fromValue v@(List' _ _) = ClassesV <$> fromValue v
  fromValue v = failAtCode (valueAnn v) "G03155" (T.unpack (akiError "クラスは名前の文字列か、その配列で書きます"))

instance FromValue AkiRuleDef where
  fromValue = parseTableFromValue $ do
    (lb, ClassesV before) <- reqKeyAt "before"
    (la, ClassesV after) <- reqKeyAt "after"
    (lo, AkiV o) <- reqKeyAt "optimum"
    mn <- optKeyAt "minimum"
    mx <- optKeyAt "maximum"
    let n = maybe o (\(_, AkiV x) -> x) mn
        m = maybe o (\(_, AkiV x) -> x) mx
        -- each error is at the value it asks to fix (golem-project ADR 0008); a class is G03155, the order G03154 (root ADR 0547)
        bad l why = failTableAt l (withCode "G03155" (T.unpack (akiError why)))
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
      failTableAt (if n > o then maybe lo fst mn else maybe lo fst mx) (withCode "G03154" (T.unpack (akiError "minimum、optimum、maximum の順に小さくない値を書きます")))
    pure (AkiRuleDef before after n o m)

instance FromValue AkiSetDef where
  fromValue = parseTableFromValue (AkiSetDef <$> optKey "based-on" <*> (fromMaybe [] <$> optKey "rules"))

unDim :: Maybe DimV -> Maybe Dim
unDim = fmap (\(DimV d) -> d)

dimKey :: Text -> ParseTable l (Maybe Dim)
dimKey k = unDim <$> optKey k

reqDim :: Text -> ParseTable l Dim
reqDim k = (\(DimV d) -> d) <$> reqKey k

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
    Just (l, c) | c > 1 && isNothing gap -> failTableAt l (withCode "G03144" "columns が 2 以上のときは column-gap が要ります")
    _ -> pure ()
  advance <- optKeyOf "character-advance" $ \v -> do
    d <- case v of
      Text' l text
        | Just d <- parseDim text -> pure d
        | isJust (parseSignedDim text) -> failAtCause l OutOfRange "character-advance は 0 より大きい寸法です"
        | otherwise -> failDim l text "character-advance は寸法で書きます"
      _ -> failAtCause (valueAnn v) WrongType "character-advance は寸法で書きます"
    case d of
      Abs x | x > 0 -> pure d
      Zw x | x > 0 -> pure d
      _ -> failAtCause (valueAnn v) OutOfRange "character-advance は 0 より大きい寸法です"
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
      Just (l, DimV _) -> failTableAt l (withCode "G03144" "左右固定モードでは gutter を書けません。left または right を使います")
      Nothing -> case (left, right) of
        (Just (_, DimV d), Nothing) -> pure (LeftPosition d)
        (Nothing, Just (_, DimV d)) -> pure (RightPosition d)
        _ -> failTableAt (valueAnn v) (withCode "G03144" "左右固定モードの position には left または right のちょうど一方を書きます")
    _ -> case left <|> right of
      Just (l, DimV _) -> failTableAt l (withCode "G03144" "見開きモードでは left と right を書けません。gutter を使います")
      Nothing -> case gutter of
        Just (_, DimV d) -> pure (GutterPosition d)
        Nothing -> failTableAt (valueAnn v) (withCode "G03166" "必須のキーがありません: page.grid.position.gutter")
  pure (top, pos)

-- | Negative physical margins reach the geometric G07156 check (root ADR 0547).
positionDim :: PageLayout -> Value' l -> Matcher l DimV
positionDim SinglePage v@(Text' _ text) = maybe (fromValue v) (pure . DimV) (parseSignedDim text)
positionDim _ v = fromValue v

instance FromValue Page where
  fromValue = fmap fst . pageAndDie

-- | [page] and its [page.die].
pageAndDie :: Value' l -> Matcher l (Page, Maybe DieDef)
pageAndDie v = flip parseTableFromValue v $ do
  (sizeAt, size) <- reqKeyAt "size"
  layout <- enumKey "layout" ["single", "facing"]
  binding <- enumKey "binding" bindingValues
  let mode
        | layout == Just "single" = SinglePage
        | binding == Just "right" = FacingRight
        | otherwise = FacingLeft
  when (mode == SinglePage && isJust binding) $
    failTableAt (keyPosition v "binding") (withCode "G03144" "左右固定モードでは binding を書けません")
  case size of
    -- the pages of a spread are mirrored, so that a panel has no one place from the left (root ADR 0797)
    PanelSize _ _ | mode /= SinglePage -> failTableAt sizeAt (withCode "G03144" "判型の panels は左右固定モードでだけ使えます。[page] に layout = \"single\" を書きます")
    _ -> pure ()
  wm <- enumKey "writing-mode" writingModeValues
  grid <- optKeyOf "grid" (gridOf mode)
  bleed <-
    fmap (fromMaybe 0) . optKeyOf "bleed" . withValue $ \l -> \case
      DimV (Abs s) -> pure s
      -- the bleed does not depend on the size of the type (golem-pdf ADR 0004)
      DimV (Zw _) -> failAt l "塗り足しには zw を使えません"
  marks <- optKeyOf "fold-marks" fromValue
  folds <- optKeyOf "folds" $ \case
    List' _ xs -> zipWithM (\i x -> inIndex i (foldItemOf x)) [0 ..] xs
    x -> failAtCause (valueAnn x) WrongType "folds は折りの配列です（folds = [\"panels\", \"40mm\"] のように書きます）"
  die <- optKeyOf "die" (dieOf mode)
  pure (Page size mode (wm == Just "vertical") grid bleed marks folds, die)

{- | [page.die] of a page of a layout (root ADR 0843). A radius and an
outline are two shapes of one page, and a book of single pages has no fore
edge to round.
-}
dieOf :: PageLayout -> Value' l -> Matcher l DieDef
dieOf mode v = flip parseTableFromValue v $ do
  radius <- optKeyOf "corner-radius" $ \x -> case signedDimOf x of
    Just (Abs s)
      | trimMm s > 0 -> pure (trimMm s)
      | otherwise -> failAtCause (valueAnn x) OutOfRange "corner-radius は 0 より大きい寸法です"
    Just (Zw _) -> failAt (valueAnn x) "corner-radius には zw を使えません"
    Nothing -> failAt (valueAnn x) "corner-radius を寸法として読めません（5mm のように書きます）"
  corners <- enumKey "corners" ["fore-edge", "all"]
  outline <- optKey "outline"
  windows <- fromMaybe [] <$> optKey "windows"
  shape <- case (radius, outline) of
    (Just _, Just _) -> failTableAt (keyPosition v "outline") (withCode "G03144" "corner-radius と outline は一緒に書けません")
    (Nothing, _) | isJust corners -> failTableAt (keyPosition v "corners") (withCode "G03166" "corners には corner-radius が要ります")
    (Just r, Nothing) -> case corners of
      Just "all" -> pure (Rounded r AllCorners)
      _ | mode == SinglePage -> failTableAt (keyPosition v (if isJust corners then "corners" else "corner-radius")) (withCode "G03166" "左右固定モードには小口が無いので、corners = \"all\" が要ります")
      _ -> pure (Rounded r ForeEdge)
    (Nothing, Just name) -> pure (Outline name)
    (Nothing, Nothing)
      | null windows -> failTableAt (valueAnn v) (withCode "G03166" "[page.die] に型がありません。corner-radius、outline、windows のどれかを書きます")
      | otherwise -> pure PlainRect
  pure (DieDef shape windows)

-- | An element of folds (root ADR 0797). Errors are at the element.
foldItemOf :: Value' l -> Matcher l FoldItem
foldItemOf v = case v of
  Text' _ "panels" -> pure FromPanels
  Text' _ _ -> (\x -> FoldAt AxisX x AllPages) <$> place (valueAnn v) v
  Table' l _ -> flip parseTableFromValue v $ do
    x <- optKeyOf "x" (place l)
    y <- optKeyOf "y" (place l)
    pages <- optKeyOf "pages" $ \case
      Text' _ "all" -> pure AllPages
      Text' _ "odd" -> pure OddPages
      Text' _ "even" -> pure EvenPages
      _ -> failAt l (T.unpack ("折りの pages は " <> T.intercalate "、" foldPagesValues <> " のどれかです"))
    case (x, y) of
      (Just a, Nothing) -> pure (FoldAt AxisX a (fromMaybe AllPages pages))
      (Nothing, Just a) -> pure (FoldAt AxisY a (fromMaybe AllPages pages))
      (Just _, Just _) -> failTableAt l (withCode "G03144" "一つの折りに x と y は一緒に書けません。縦の折りは x、横の折りは y だけを書きます")
      (Nothing, Nothing) -> failTableAt l (withCode "G03166" "折りの位置がありません。縦の折りは x、横の折りは y を書きます")
  _ -> failAtCause (valueAnn v) WrongType "折りは、\"panels\" か、左端からの寸法か、{ x = ... } か { y = ... } の表で書きます"
  where
    place l p = case signedDimOf p of
      Just (Abs s) -> pure s
      Just (Zw _) -> failAt l "折りの位置には zw を使えません"
      Nothing -> failAt l "折りの位置を寸法として読めません（40mm のように書きます）"

-- | The line of the fold marks alone, or a table with their length and weight (root ADR 0797).
instance FromValue FoldMarks where
  fromValue v = case v of
    Text' l t -> maybe (failAt l (T.unpack ("fold-marks に使えない値です: " <> t <> "（" <> T.intercalate ", " foldLineValues <> " のどれか）"))) (\line -> pure defaultFoldMarks {fmLine = line}) (foldLine t)
    Table' _ _ -> flip parseTableFromValue v $ do
      line <- enumKey "line" foldLineValues
      len <- optKeyOf "length" (upTo "length" 13)
      weight <- optKeyOf "weight" (upTo "weight" 2)
      pure (FoldMarks (fromMaybe SolidFold (line >>= foldLine)) (fromMaybe (fmLength defaultFoldMarks) len) (fromMaybe (fmWeight defaultFoldMarks) weight))
    _ -> failAtCause (valueAnn v) WrongType "fold-marks は、線種の文字列か、{ line = ..., length = ..., weight = ... } の表で書きます"
    where
      foldLine t = lookup t (zip foldLineValues [SolidFold, DashedFold, NoFold])
      upTo :: String -> Integer -> Value' l -> Matcher l Sp
      upTo k limit x = case signedDimOf x of
        Just (Abs s)
          | s > 0 && s <= mmToSp (fromInteger limit) -> pure s
          | otherwise -> failAtCause (valueAnn x) OutOfRange ("fold-marks の " <> k <> " は 0 より大きく " <> show limit <> "mm 以下の寸法です")
        Just (Zw _) -> failAt (valueAnn x) ("fold-marks の " <> k <> " には zw を使えません")
        Nothing -> failAt (valueAnn x) ("fold-marks の " <> k <> " を寸法として読めません（4mm のように書きます）")

instance FromValue FontRole where
  fromValue =
    parseTableFromValue $
      (FontRole . fmap T.unpack <$> optKey "ja")
        <*> (fmap T.unpack <$> optKey "latin")
        <*> featuresKey
        <*> (fromMaybe False <$> optKey "punctuation-proportional")
        <*> instanceKey
        <*> axesKey
        <*> genericFamilyKey
        <*> (fmap T.unpack <$> optKey "ja-license")
        <*> (fmap T.unpack <$> optKey "latin-license")
        <*> (fromMaybe [] <$> optKey "unicode-fonts")
        <*> optKeyOf "display-name" displayName
        <*> optKey "ja-embedding"
        <*> optKey "latin-embedding"
        <*> pure Nothing
        <*> pure Nothing
        <*> (fmap T.unpack <$> optKey "ipa")
        <*> (fmap T.unpack <$> optKey "ipa-license")
        <*> sha256Key "ja-sha256"
        <*> sha256Key "latin-sha256"
        <*> optKey "ja-version"
        <*> optKey "latin-version"
    where
      displayName = \case
        Text' _ name | validFontDisplayName name -> pure name
        v@Text' {} -> failAt (valueAnn v) displayNameMessage
        v -> failAtCause (valueAnn v) WrongType displayNameMessage
      displayNameMessage = "display-name には空白以外の文字を含む一行の文字列を書きます。制御文字は使えません"

instance FromValue FontEmbedding where
  fromValue = parseTableFromValue $ do
    allow <- reqKeyOf "allow" $ withValue $ \site targets ->
      if all (`elem` fontEmbeddingTargets) targets
        then pure (Set.fromList targets)
        else failAt site "allow には pdf、html、epub を指定できます"
    fallback <- fromMaybe Map.empty <$> optKey "fallback"
    pure (FontEmbedding allow fallback Nothing Map.empty)

-- | Parse a pinned SHA-256 key (64 lowercase hex digits; root ADR 0718).
sha256Key :: Text -> ParseTable l (Maybe Text)
sha256Key key =
  optKeyOf key $ \case
    Text' _ t | isLowerSha256 t -> pure t
    v -> failAt (valueAnn v) (T.unpack key <> " には 64 桁の小文字の 16 進数で SHA-256 を書きます")
  where
    isLowerSha256 t = T.length t == 64 && T.all isLowerHex t
    isLowerHex c = isDigit c || (c >= 'a' && c <= 'f')

-- | The same rule is used by the parser and by completion while editing (root ADR 0550).
validFontDisplayName :: Text -> Bool
validFontDisplayName name = not (T.all isSpace name) && not (T.any lineBreakOrControl name)
  where
    lineBreakOrControl c = isControl c || c == '\x2028' || c == '\x2029'

instance FromValue UnicodeFontRule where
  fromValue = parseTableFromValue $ do
    predicates <- reqKeyOf "match" $ withValue $ \location conditions -> case conditions of
      [] -> failAt location "unicode-fonts の match には一つ以上の条件を書きます"
      _ -> traverse (predicateAt location) conditions
    path <- T.unpack <$> reqKey "font"
    sha <- sha256Key "sha256"
    ver <- optKey "version"
    pure (UnicodeFontRule predicates path sha ver)
    where
      predicateAt location condition =
        maybe (failAt location ("unicode-fonts の match の条件が正しくありません: " <> T.unpack condition)) pure (parseUnicodeFontMatch condition)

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
    -- the box of a regex style (root ADR 0661)
    box <- boxKey
    inner <-
      optKeyOf "inner-tracking" $
        withValue $ \l n ->
          if n < -1000 || n > 10000 then failAt l (T.unpack ("inner-tracking の値が正しくありません: " <> T.pack (show n) <> "（-1000 から 10000 までです）")) else pure n
    CharStyleDef b f s c sb si k t p bs bg pad' wm fs (pos >>= (`lookup` P.positionValues)) ul st nb pw box inner <$> boxWidthKey

-- | The key box (root ADR 0661): fit or tcy.
boxKey :: ParseTable l (Maybe CharBox)
boxKey = optKeyOf "box" (withValue (\l v -> maybe (failAt l (T.unpack ("box の値が正しくありません: " <> v <> "（fit か tcy です）"))) pure (lookup v charBoxValues)))

{- | The key box-width (root ADR 0661): a decimal in em, an integer, a
float or the text of a decimal (as @style-def writes a word). One of 0
or less is read; the checks report it (G03338).
-}
boxWidthKey :: ParseTable l (Maybe Rational)
boxWidthKey = optKeyOf "box-width" $ \case
  Integer' _ n -> pure (fromInteger n)
  Double' l d
    | not (isNaN d || isInfinite d),
      [(r, "")] <- readSigned readFloat (show d) ->
        pure r
    | otherwise -> failAt l "box-width は有限の数です"
  Text' l raw
    | Just r <- signedDecimal raw -> pure r
    | otherwise -> failAt l ("box-width は数です: " <> T.unpack raw)
  v -> failAt (valueAnn v) "box-width は数です"
  where
    signedDecimal raw = case T.stripPrefix "-" raw of
      Just rest -> negate <$> decimalOf rest
      Nothing -> decimalOf raw

{- | An underline or a strikethrough (docs/adr/0270): true is the default
line, a table the keys written, false none.
-}
decorationOrFalse :: Value' l -> Matcher l (Maybe DecorationSpec)
decorationOrFalse = \case
  Bool' _ False -> pure Nothing
  Bool' _ True -> pure (Just defaultDecoration)
  v@Table' {} -> Just <$> fromValue v
  v -> failAtCause (valueAnn v) WrongType "下線と打ち消し線には true、false か表を書きます"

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
    v -> failAtCause (valueAnn v) WrongType "features には配列を書きます（[\"smcp\", \"-liga\"] のように書きます）"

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
    v -> withValue (\l raw -> maybe (if oversizedDim raw then failDim l raw "" else wrong l "baseline-shift" raw) pure (parseSignedDim raw)) v
  pw <- optKeyOf "punctuation-width" (withValue (\l v -> maybe (wrong l "punctuation-width" v) pure (lookup v punctuationWidthValues)))
  pure (k, t, p, bs, pw)

-- | The keys of 'featureKeysOf': their errors are G03021 (docs/adr/0020).
featureKeys :: [Text]
featureKeys = ["kerning", "tracking", "proportional-metrics", "baseline-shift", "punctuation-width"]

paragraphPitchOf :: Value' l -> Matcher l ParagraphPitch
paragraphPitchOf v = case v of
  Text' _ "auto" -> pure PitchAuto
  Text' l raw -> case parseDim raw of
    Just d
      | positivePitchDim d -> pure (PitchDim d)
      -- a dimension that is not positive is out of the range (G03143, root ADR 0547)
      | otherwise -> failAtCode l "G03143" (T.unpack ("line-pitch は正の寸法か auto です: " <> raw))
    Nothing
      | isJust (parseSignedDim raw) -> failAtCode l "G03143" (T.unpack ("line-pitch は正の寸法か auto です: " <> raw))
      | otherwise -> failDim l raw ("line-pitch は正の寸法か auto です: " <> T.unpack raw)
  _ -> failAtCause (valueAnn v) WrongType "line-pitch は正の寸法か auto です"

paragraphSpacingOf :: Text -> Value' l -> Matcher l ParagraphSpacing
paragraphSpacingOf key v = case v of
  Integer' l n
    | n >= 0 && n <= toInteger (maxBound :: Int) -> pure (SpacingLines (fromInteger n))
    | otherwise -> failAtCause l OutOfRange (T.unpack key <> " は 0 以上です（整数行か寸法）")
  Text' l raw -> case parseSignedDim raw of
    Just d
      | not (negativeDim d) -> pure (SpacingDim d)
      -- a negative space is out of the range (G03143, root ADR 0547)
      | otherwise -> failAtCause l OutOfRange (T.unpack key <> " は 0 以上の整数か寸法です: " <> T.unpack raw)
    Nothing -> failDim l raw (T.unpack key <> " は 0 以上の整数か寸法です: " <> T.unpack raw)
  _ -> failAtCause (valueAnn v) WrongType (T.unpack key <> " は 0 以上の整数か寸法です")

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
    kinsoku <- fromMaybe InheritKinsoku <$> optKey "kinsoku-set"
    (k, t, p, bs, pw) <- featureKeysOf
    -- the box (docs/adr/0271)
    (bg, pad', border, bw, bst, bsides, brad) <- boxKeysOf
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
    -- the line adjustment and the limit of the stretch (docs/adr/0274): a negative limit is G03143 (root ADR 0547), not G02103
    ladj <- enumKey "line-adjustment" lineAdjustmentValues
    slim <- optKeyOf "stretch-limit" (withValue (\l x -> if x < 0 then failAtCause l OutOfRange ("stretch-limit は 0 以上の整数です（千分率）: " <> show x) else pure x))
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
    -- a natural number greater than 0; 0 and a negative one are G03143 (root ADR 0465, 0466, 0547)
    drop' <- optKeyOf "drop-lines" (positiveCount "drop-lines")
    gap <- dimKey "drop-gap"
    fit <- optKeyOf "fit-characters" (positiveCount "fit-characters")
    pure (ParaStyleDef b f s ((\x -> if x == "keep" then KeepLines else JoinLines) <$> lb) pitch sb sbDim ind fli' rs aki k t p bs bg pad' border bw bst bsides brad rb ra align sbefore sbeforeDim safter safterDim endInd fs kwn kal kfl kll start adjustment slim sord tord pw nxt ini (oind >>= \v -> lookup v (zip openingIndentValues [minBound .. maxBound])) separator interval format drop' gap fit kinsoku)
    where
      positiveCount :: Text -> Value' l -> Matcher l Int
      positiveCount key = withValue $ \l x -> if x < 1 then failAtCause l OutOfRange (T.unpack key <> " は 0 より大きい整数です: " <> show x) else pure x

-- | A natural count within optional bounds (docs/adr/0261).
keepCount :: Natural -> Maybe Natural -> Value' l -> Matcher l Int
keepCount lo hi v =
  naturalIntOf v >>= \n ->
    if n < lo || maybe False (n >) hi
      then failAtCause (valueAnn v) OutOfRange (maybe (show lo <> " 以上の整数を書きます: " <> show n) (\h -> show lo <> " から " <> show h <> " までの整数を書きます: " <> show n) hi)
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
  v -> failAtCause (valueAnn v) WrongType (T.unpack (key <> " には配列を書きます（[\"word-space\", [\"brackets\", \"comma\"]] のように書きます）"))
  where
    -- a stage: its names with their places, each marked whether it is in an array of its own
    stageOf = \case
      Text' l t -> pure [(False, (l, t))]
      List' l [] -> failAt l (T.unpack (key <> " の段に空の配列は書けません"))
      List' _ ys -> sequence [inIndex j (nameOf y) | (j, y) <- zip [0 ..] ys]
      v -> failAtCause (valueAnn v) WrongType (T.unpack (key <> " の要素には名前か名前の配列を書きます"))
    nameOf = \case
      Text' l t -> pure (True, (l, t))
      v -> failAtCause (valueAnn v) WrongType (T.unpack (key <> " の段の配列には名前だけを書きます"))

{- | The seven keys of a box (docs/adr/0271), of a paragraph style or a
heading (root ADR 0720): the background (a swatch or false), the padding,
the border (a swatch or false), its width, its line style, its sides and
the radius of the corners. A negative padding or radius and a width in zw
are read and reported by the checks (golem-driver ADR 0017, 0023).
-}
boxKeysOf :: ParseTable l (Maybe (Maybe Text), Maybe Dim, Maybe (Maybe Text), Maybe Dim, Maybe RuleStyle, Maybe [BoxSide], Maybe Dim)
boxKeysOf = do
  bg <- optKeyOf "background" (swatchOrFalse "background")
  pad' <- signedDimKey "padding" "（0.5zw や 1mm のように書きます）"
  border <- optKeyOf "border" (swatchOrFalse "border")
  bw <- dimKey "border-width"
  bst <-
    optKeyOf "border-style" $
      withValue $ \l v ->
        maybe (failAt l (T.unpack ("border-style には solid、dashed、dotted のどれかを書きます: " <> v))) pure (lookup v [("solid", RuleSolid), ("dashed", RuleDashed 0 0), ("dotted", RuleDotted 0)])
  bsides <- optKeyOf "border-sides" boxSidesOf
  brad <- signedDimKey "border-radius" "（2mm や 0.5zw のように書きます）"
  pure (bg, pad', border, bw, bst, bsides, brad)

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
  v -> failAtCause (valueAnn v) WrongType "border-sides には配列を書きます（[\"start\"] のように書きます）"

{- | A dimension that may be negative, read in its key so that an error is
at the value and names the key (golem-project ADR 0008).
-}
signedDimKey :: Text -> String -> ParseTable l (Maybe Dim)
signedDimKey k example = optKeyOf k $ \case
  Integer' _ 0 -> pure (Abs 0)
  v -> withValue (\l t -> maybe (failDim l t ("長さの書き方が不正です: " <> T.unpack t <> example)) pure (parseSignedDim t)) v

{- | A paragraph or heading rule (golem-driver ADR 0027): a rule spec, or
false for none; true is an error. One space written alone stands for both
(root ADR 0649).
-}
ruleOrFalse :: Value' l -> Matcher l (Maybe RuleSpec)
ruleOrFalse = \case
  Bool' _ False -> pure Nothing
  Bool' l True -> failAt l "罫線には表か false を書きます。true は書けません"
  v -> Just . mirrorRuleSpace <$> fromValue v

-- | The space not written takes the written one (root ADR 0649).
mirrorRuleSpace :: RuleSpec -> RuleSpec
mirrorRuleSpace r = case (rsSpaceBefore r, rsSpaceAfter r) of
  (Just b, Nothing) -> r {rsSpaceAfter = Just b}
  (Nothing, Just a) -> r {rsSpaceBefore = Just a}
  _ -> r

instance FromValue RegexStyleDef where
  fromValue = parseTableFromValue (RegexStyleDef <$> reqKey "pattern" <*> reqKey "style" <*> boxKey <*> boxWidthKey)

instance FromValue HeadingStyle where
  fromValue = parseTableFromValue $ do
    f <- optKey "font"
    s <- dimKey "size"
    n <- optKey "number"
    pb <- enumKey "page-break" pageBreakValues
    ls <- optKeyOf "lines" $ \v -> naturalIntOf v >>= \l -> if l < 1 then failAtCause (valueAnn v) OutOfRange ("lines は 1 以上の整数です: " <> show l) else pure l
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
    -- the box, read as that of a paragraph style (root ADR 0720)
    (bg, pad', border, bw, bst, bsides, brad) <- boxKeysOf
    pure (HeadingStyle f s n (pb == Just "recto") ls (join rb) (join ra) (fromMaybe HeadingCenter (align >>= flip lookup headingBlockAlignValues)) separator format paragraph bg pad' border bw bst bsides brad)

instance FromValue RubyStyleDef where
  fromValue = parseTableFromValue $ do
    m <- enumKey "mono-align" monoAlignValues
    g <- enumKey "group-align" groupAlignValues
    b <- enumKey "base-spacing" baseSpacingValues
    o <- dimKey "overhang"
    onto <- enumKey "overhang-onto" overhangOntoValues
    reading <- optKey "reading-style"
    adjacent <- enumKey "adjacent" rubyAdjacentValues
    baseTracking <- optKeyOf "base-tracking" (insideTracking "base-tracking")
    let d = defaultRubyStyleDef
    pure
      RubyStyleDef
        { rdMonoAlign = fromMaybe (rdMonoAlign d) m,
          rdGroupAlign = fromMaybe (rdGroupAlign d) g,
          rdBaseSpacing = fromMaybe (rdBaseSpacing d) b,
          rdOverhang = fromMaybe (rdOverhang d) o,
          rdOverhangOnto = fromMaybe (rdOverhangOnto d) onto,
          rdReadingStyle = reading,
          rdAdjacent = fromMaybe (rdAdjacent d) adjacent,
          rdBaseTracking = fromMaybe 0 baseTracking
        }

{- | The space between two characters inside a ruby base or a
tate-chu-yoko (root ADR 0507): an integer in thousandths of the size of
the characters from -1000 to 10000, as tracking; its errors are G03021.
-}
insideTracking :: Text -> Value' l -> Matcher l Int
insideTracking key =
  withValue $ \l n ->
    if n < -1000 || n > 10000 then failAt l (T.unpack (key <> " の値が正しくありません: " <> T.pack (show n) <> "（-1000 から 10000 までです）")) else pure n

-- | [composition.tate-chu-yoko] (root ADR 0507).
newtype TcyDef = TcyDef Int
  deriving stock (Generic)
  deriving anyclass (SameKey)

instance FromValue TcyDef where
  fromValue = parseTableFromValue (TcyDef . fromMaybe 0 <$> optKeyOf "tracking" (insideTracking "tracking"))

data Expansion = Expansion Int Int
  deriving stock (Generic)

instance FromValue Expansion where
  fromValue = parseTableFromValue (Expansion <$> reqKey "limit" <*> reqKey "step")

instance FromValue Composition where
  fromValue = parseTableFromValue $ do
    k <- enumKey "kinsoku" kinsokuValues
    choice <- fromMaybe InheritKinsoku <$> optKey "kinsoku-set"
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
    tcy <- optKey "tate-chu-yoko"
    nk <- enumKey "nested-kagi" nestedKagiValues
    bc <- optKey "balance-columns"
    pb <- enumKey "page-breaking" pageBreakingValues
    ps <- optKeyOf "page-shortfall" naturalIntOf
    fdw <- optKeyOf "figure-distance-weight" naturalIntOf
    bs <- optKey "balance-spreads"
    smw <- optKeyOf "spread-mismatch-weight" naturalIntOf
    let d = defaultComposition
    pure
      Composition
        { compKinsokuStrict = maybe (compKinsokuStrict d) (== "strict") k,
          compKinsokuSet = choice,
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
          compKeepParts = case parts of Just "page" -> KeepPage; Just "spread" -> KeepSpread; _ -> KeepColumn,
          compTcyTracking = maybe (compTcyTracking d) (\(TcyDef t) -> t) tcy,
          compNestedKagiShort = maybe (compNestedKagiShort d) (== "short") nk,
          compBalanceColumns = fromMaybe (compBalanceColumns d) bc,
          compPageBreaking = case pb of Just "greedy" -> PageBreakGreedy; _ -> compPageBreaking d,
          compPageShortfall = maybe (compPageShortfall d) fromIntegral ps,
          compFigureDistanceWeight = maybe (compFigureDistanceWeight d) fromIntegral fdw,
          compBalanceSpreads = fromMaybe (compBalanceSpreads d) bs,
          compSpreadMismatchWeight = maybe (compSpreadMismatchWeight d) fromIntegral smw
        }

instance FromValue SidenoteStyle where
  fromValue = parseTableFromValue $ do
    side <- enumKey "side" sideValues
    w <- reqDim "width"
    g <- reqDim "gap"
    f <- textAt "font"
    s <- textAt "size"
    case fmap fst f <|> fmap fst s of
      Just l -> failTableAt l (withCode "G03145" "[sidenotes] の font と size は廃止しました。[paragraph-styles.sidenote] の font と size に書き換えます")
      Nothing -> pure ()
    m <- enumKey "marker" markerValues
    markerStyle <- optKey "marker-style"
    pure (SidenoteStyle w g (fromMaybe "number" m) markerStyle (fromMaybe "outside" side))

-- | The positions of a running head and a folio (golem-driver ADR 0014), and @frame@ (root ADR 0809).
masterPositions :: [Text]
masterPositions = [v <> "-" <> h | v <- ["top", "bottom"], h <- ["outside", "inside", "center", "left", "right"]] <> ["frame"]

{- | A position of a master page; an unknown one is an error at its value,
which makes it G03018 (golem-driver ADR 0016).
-}
newtype MasterPosition = MasterPosition MasterPlace
  deriving stock (Generic)

instance FromValue MasterPosition where
  fromValue v = case v of
    Text' l p
      | p == "frame" -> pure (MasterPosition PlaceInFrame)
      | p `elem` masterPositions -> pure (MasterPosition (PlaceAt p))
      | otherwise -> failAt l ("未知の位置です: " <> T.unpack p)
    _ -> failAt (valueAnn v) "top-outside のような位置を書きます"

reqPosition :: ParseTable l MasterPlace
reqPosition = (\(MasterPosition p) -> p) <$> reqKey "position"

data PosContent = PosContent MasterPlace Text (Maybe Text)
  deriving stock (Generic)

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
        wrong k = liftMatcher (inKey k (failAtCode (keyPosition v k) "G03149" (runningContentMessage (if T.null written then "（なし）" else written))))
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
    paths <- fromMaybe [] <$> optKey "paths"
    -- the parent and the master frame (root ADR 0530)
    basedOn <- optKey "based-on"
    bodyFrame <- optKey "body-frame"
    let pc (PosContent a b _) = (a, b)
        cs (PosContent _ _ n) = n
    pure (MasterDef rh (pc <$> fo) (fo >>= cs) frames paths basedOn bodyFrame)

{- | A text frame (root ADR 0438). A width or a height of 0 is wrong at its
value; the path is read in its unit. Which keys of the shape are written
is checked with the style ('frameShapeChecks').
-}
instance FromValue FrameDef where
  fromValue tableValue = flip parseTableFromValue tableValue $ do
    position <- optKeyOf "position-anchor" (parseTableFromValue (FramePositionAnchor <$> reqKey "path" <*> reqKey "point"))
    let dimension key = case position of
          Nothing -> dimKey key
          Just _ -> signedDimKey key "（2mm や -1zw のように書きます）"
    when (isJust position && written "path") $
      liftMatcher (inKey "position-anchor" (failAtCode (keyPosition tableValue "position-anchor") "G03144" "position-anchor は矩形のフレームにだけ指定します"))
    when (isJust position && written "x-from") $
      liftMatcher (inKey "x-from" (failAtCode (keyPosition tableValue "x-from") "G03144" "position-anchor を指定したフレームには x-from を書けません"))
    x <- dimension "x"
    y <- dimension "y"
    baseline <- dimKey "y-baseline"
    w <- optKeyOf "width" positive
    h <- optKeyOf "height" positive
    unitText <- optKeyOf "unit" $ \case
      Text' l t -> either (\_ -> failAt l ("パスの unit は mm、pt、Q のどれかです: " <> T.unpack t)) pure (pathUnit (Just t))
      v -> failAtCause (valueAnn v) WrongType "パスの unit は文字列で書きます"
    let unit = fromMaybe L.Mm unitText
    path <- optKeyOf "path" $ \case
      Text' l t -> either (\e -> failAt l ("パスのデータが読めません: " <> show e)) pure (readStylePath unit t)
      v -> failAtCause (valueAnn v) WrongType "パスは文字列で書きます"
    xFrom <- optKeyOf "x-from" $ \case
      Text' _ "left" -> pure FromLeft
      Text' _ "inside" -> pure FromInside
      Text' _ "outside" -> pure FromOutside
      v -> failWord v "x-from は left、inside、outside のどれかです"
    para <- optKey "paragraph-style"
    wm <- optKeyOf "writing-mode" $ \case
      Text' _ t | t `elem` ["horizontal", "vertical"] -> pure t
      v -> failWord v "writing-mode は horizontal か vertical です"
    wrap <- optKeyOf "wrap" $ \case
      Text' _ "none" -> pure FrameWrapNone
      Text' _ "around" -> pure FrameWrapAround
      v -> failWord v "wrap は none か around です"
    text <- optKey "text"
    markup <- optKey "markup"
    lineStyle' <- optKey "line-style"
    image <- optKey "image"
    alt <- optKey "alt"
    fit <- optKeyOf "fit" $ \case
      Text' _ t | Just v <- lookup t frameFitNames -> pure v
      v -> failWord v "fit は none、fill-proportionally、fit-proportionally、fit-content、center のどれかです"
    anchor <- optKeyOf "fit-anchor" $ \case
      Text' _ t | Just v <- lookup t fitAnchorNames -> pure v
      v -> failWord v "fit-anchor は top-left、top、top-right、left、center、right、bottom-left、bottom、bottom-right のどれかです"
    gap <- dimKey "wrap-gap"
    pure (FrameDef x y baseline w h path (fromMaybe FromLeft xFrom) position para wm (fromMaybe FrameWrapNone wrap) text markup lineStyle' image alt (fromMaybe FitNone fit) (fromMaybe AnchorCenter anchor) (fromMaybe (Zw 1) gap))
    where
      written k = case tableValue of
        Table' _ (MkTable entries) -> Map.member k entries
        _ -> False
      positive v = do
        DimV d <- fromValue v
        case d of
          Abs n | n <= 0 -> failAtCause (valueAnn v) OutOfRange "フレームの幅と高さは 0 より大きい長さです"
          Zw r | r <= 0 -> failAtCause (valueAnn v) OutOfRange "フレームの幅と高さは 0 より大きい長さです"
          _ -> pure d

{- | A value of a key that takes one word of a list: a string not of the
list is written in a wrong form (G03006), any other value is of a wrong
type (G03142, root ADR 0547).
-}
failWord :: Value' l -> String -> Matcher l a
failWord v message = case v of
  Text' l _ -> failAt l message
  _ -> failAtCause (valueAnn v) WrongType message

{- | A line style (root ADR 0525): weight, color, style, dash and gap as
in a rule spec, read by 'lineKeys'; any other key is unknown (G03136, root ADR 0547).
-}
instance FromValue LineStyleDef where
  fromValue = parseTableFromValue $ do
    LineKeys weight' color styleOf dashOf gapOf <- lineKeys False
    let abs' = fmap (\case Abs x -> x; Zw _ -> 0)
        w = fromMaybe defaultRuleWeight (abs' weight')
    pure (LineStyleDef w color (lineStyle w styleOf (abs' dashOf) (abs' gapOf)))

{- | A path of [paths] (root ADR 0525): path read in its unit (G03006 when
it cannot be read, G03142 when it is not a string), x-from and
line-style; a missing path is G03309 in the checks of the style.
-}
instance FromValue PathDef where
  fromValue = parseTableFromValue $ do
    unitText <- optKeyOf "unit" $ \case
      Text' l t -> either (\_ -> failAt l ("パスの unit は mm、pt、Q のどれかです: " <> T.unpack t)) pure (pathUnit (Just t))
      v -> failAtCause (valueAnn v) WrongType "パスの unit は文字列で書きます"
    specs <- fromMaybe Map.empty <$> optKeyOf "anchors" readAnchors
    let unit = fromMaybe L.Mm unitText
        readPath t
          | Map.null specs = (,Map.empty,[]) <$> readStylePath unit t
          | otherwise = (\(p, nodes) -> applyAnchors unit p nodes specs) <$> parsePathDataAndNodes (L.readSp unit) t
    parsed <- optKeyOf "path" $ \case
      Text' l t -> either (\e -> failAt l ("パスのデータが読めません: " <> show e)) pure (readPath t)
      v -> failAtCause (valueAnn v) WrongType "パスは文字列で書きます"
    xFrom <- optKeyOf "x-from" $ \case
      Text' _ "left" -> pure FromLeft
      Text' _ "inside" -> pure FromInside
      Text' _ "outside" -> pure FromOutside
      v -> failWord v "x-from は left、inside、outside のどれかです"
    lineStyle' <- optKey "line-style"
    fill <- optKeyOf "fill" $ withValue $ \l t ->
      maybe (failAt l "パスの fill は gradient:<名前> と書きます") pure (gradientRef t)
    let (path, anchors, issues) = maybe (Nothing, Map.empty, []) (\(p, a, i) -> (Just p, a, i)) parsed
    pure (PathDef path (fromMaybe FromLeft xFrom) lineStyle' fill Nothing anchors issues)

newtype GradientStop = GradientStop (Rational, Text)
  deriving stock (Generic)

instance FromValue GradientStop where
  fromValue = parseTableFromValue $ do
    at <- reqKeyOf "at" $ \v -> case v of
      Integer' _ i | i == 0 || i == 1 -> pure (fromInteger i)
      Double' _ d | d >= 0 && d <= 1, [(r, "")] <- readSigned readFloat (show d) -> pure r
      -- a number outside 0 to 1 is out of the range, anything else of a wrong type (root ADR 0547)
      Integer' {} -> failAtCause (valueAnn v) OutOfRange stopMessage
      Double' {} -> failAtCause (valueAnn v) OutOfRange stopMessage
      _ -> failAtCause (valueAnn v) WrongType stopMessage
    GradientStop . (at,) <$> reqKey "color"
    where
      stopMessage = "グラデーションの停止点の位置は 0 から 1 までの数で書きます"

instance FromValue GradientDef where
  fromValue = parseTableFromValue $ do
    kind <- reqKeyOf "kind" $ withValue $ \l t ->
      if t == "linear" || t == "radial"
        then pure t
        else failAt l "グラデーションの kind は linear または radial です"
    stops <- reqKeyOf "stops" $ withValue $ \l raw ->
      case [stop | GradientStop stop <- raw] of
        a : rest@(_ : _)
          | let offsets = map fst (a : rest),
            fst a == 0 && last offsets == 1 && and (zipWith (<) offsets (drop 1 offsets)) ->
              pure (a :| rest)
        _ -> failAt l "グラデーションの停止点は 0 から 1 まで昇順に二つ以上書きます"
    if (kind :: Text) == "linear"
      then do
        from <- reqKeyOf "from" point
        to <- reqKeyOf "to" $ \v -> do
          target <- point v
          -- from and to at one point do not go together (G03144, root ADR 0547)
          if from == target
            then failAtCode (valueAnn v) "G03144" "グラデーションの from と to は異なる点を指定します"
            else pure target
        pure (LinearGradient (from, to) stops)
      else do
        center <- reqKeyOf "center" point
        radius <- reqKeyOf "radius" $ withValue $ \l t -> case absolute t of
          Just r | r > 0 -> pure r
          -- a radius of 0 or less is out of the range (G03143, root ADR 0547)
          Just _ -> failAtCause l OutOfRange "放射状のグラデーションの radius は正の絶対長さで書きます"
          Nothing -> failAt l "放射状のグラデーションの radius は正の絶対長さで書きます"
        pure (RadialGradient center radius stops)
    where
      point = withValue $ \l -> \case
        [x, y] | Just a <- absolute x, Just b <- absolute y -> pure (a, b)
        _ -> failAt l "グラデーションの点には絶対長さを二つ書きます"
      absolute t = case parseSignedDim (T.strip t) of
        Just (Abs sp) -> Just sp
        _ -> Nothing

instance FromValue Swatch where
  fromValue = parseTableFromValue $ do
    reqKeyOf "cmyk" $ withValue $ \l cs -> case cs of
      [c, m, y, k] | all (\x -> x >= 0 && x <= 100) cs -> pure (Swatch (c, m, y, k))
      _ -> failAtCode l "G03143" "cmyk は 0 から 100 までの整数四つです"

-- | [numbers]: vertical and ref-page (golem-parser ADR 0011, docs/adr/0118).
data Numbers = Numbers (Maybe Text) (Maybe Text)
  deriving stock (Generic)

instance FromValue Numbers where
  fromValue = parseTableFromValue (Numbers <$> enumKey "vertical" verticalValues <*> enumKey "ref-page" refPageValues)

-- | The retired [emphasis] (docs/adr ADR 0005): an error that names its replacement.
data EmphasisV
  deriving stock (Generic)

instance FromValue EmphasisV where
  fromValue v =
    failAt
      (valueAnn v)
      $ withCode "G03145" "[emphasis] は廃止しました。strong = \"italic\" は [character-styles.strong] の based-on = \"italic\" に、bold-font は [character-styles.bold] の font に、italic-font は [character-styles.italic] の font に書き換えます"

-- | Where the notes of the PDF are set (golem-driver ADR 0026).
data NotesPlacement = PlaceFoot | PlaceChapterEnd
  deriving stock (Eq, Show, Generic)
  deriving anyclass (NFData, SameKey)

data Notes = Notes (Maybe Text) (Maybe NoteNumbering) (Maybe RuleSpec) (Maybe Dim) (Maybe MarkFormat) (Maybe Text) (Maybe Text) (Maybe Text) (Maybe Text) (Maybe Text) NoteStyle NoteStyle
  deriving stock (Generic)

data NoteStyle = NoteStyle (Maybe Text) (Maybe Text)
  deriving stock (Generic)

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
  deriving stock (Eq, Show, Generic)
  deriving anyclass (NFData, SameKey)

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
        _ -> failAtCause l OutOfRange "[notes] の mark-size は 0 より大きい寸法で、zw では 1 以下です"
      -- the format of note marks: one number, {n} or {n:<notation>} (golem-driver ADR 0025, docs/adr/0177)
      markFormat l f = either (\why -> failAt l (T.unpack ("[notes] の mark-format が正しくありません（" <> why <> "）: " <> f))) pure (parseMarkFormat f)
      {- the rule before footnotes (golem-driver ADR 0024): length is
      required; a space not written is 0 when the other is written -}
      noteRule v = do
        -- the place of a rule in its column is for paragraphs and headings (golem-driver ADR 0027)
        case v of
          Table' l (MkTable m)
            | (k : _) <- filter (`Map.member` m) ["start-indent", "end-indent", "keep-in-column"] ->
                failAtCode l "G03144" (T.unpack ("[notes.rule] には " <> k <> " を書けません。段落スタイルと見出しの罫線だけのキーです"))
          _ -> pure ()
        r <- fromValue v
        -- a missing item is G03166, a key the rule cannot take G03144 (root ADR 0547)
        when (isNothing (rsLength r)) $ failAtCode (valueAnn v) "G03166" "[notes.rule] には length が要ります"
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

-- | [code] (golem-driver ADR 0023): an unknown key and an unknown kind of [code.colors] are G03136 (root ADR 0547).
newtype CodeSec = CodeSec CodeStyle
  deriving stock (Generic)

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
          (k : _) -> inKey k (failAtCode (keyPosition v k) "G03136" (T.unpack ("[code.colors] に書けない字句の種類です: " <> k <> "。" <> T.intercalate "、" codeTokenKinds <> " を書けます")))
          [] -> pure cs
    -- G03439: a name golem has colours for would lose them without a word (root ADR 0856 I9)
    plain <-
      fmap (fromMaybe []) . optKeyOf "plain-languages" $ \v -> do
        names <- fromValue v
        case filter (isJust . languageOf) names of
          (n : _) -> failAtCode (valueAnn v) "G03439" (T.unpack ("[code] の plain-languages に、色分けのある言語は書けません: " <> n))
          [] -> pure names
    pure (CodeSec (CodeStyle (fromMaybe (cdNumber d) number) (fromMaybe False ln) lnc hl added removed (fromMaybe "" wm) (fromMaybe "" cont) colors plain))

-- | [figures]: number, wrap-gap, color, caption-position, caption-align, caption-gap, number-style, title-style, align, space-before and space-after (root ADR 0509, root ADR 0641).
data Figures = Figures (Maybe Text) (Maybe Dim) (Maybe Text) (Maybe Text) (Maybe Text) (Maybe Dim) (Maybe Text) (Maybe Text) (Maybe Text) (Maybe ParagraphSpacing) (Maybe ParagraphSpacing)
  deriving stock (Generic)

-- | [theorems.<paragraph style>] (root ADR 0641).
data TheoremStyle = TheoremStyle
  { tsName :: !Text,
    tsCounter :: !Text,
    tsNumbered :: !Bool,
    tsNumber :: !Text,
    tsNameStyle :: !Text,
    tsQed :: !Bool
  }
  deriving stock (Eq, Show, Generic)
  deriving anyclass (NFData, SameKey)

instance FromValue TheoremStyle where
  fromValue =
    parseTableFromValue
      ( TheoremStyle . fromMaybe ""
          <$> optKey "name"
          <*> (fromMaybe "theorem" <$> optKey "counter")
          <*> (fromMaybe True <$> optKey "numbered")
          <*> (fromMaybe "{chapter}.{n}" <$> optKey "number")
          <*> (fromMaybe "theorem-name" <$> optKey "name-style")
          <*> (fromMaybe False <$> optKey "qed")
      )

-- | [math] (root ADR 0641).
newtype MathStyle = MathStyle
  { msNumber :: Text
  }
  deriving stock (Eq, Show, Generic)
  deriving anyclass (NFData, SameKey)

defaultMathStyle :: MathStyle
defaultMathStyle = MathStyle "({chapter}.{n})"

instance FromValue MathStyle where
  fromValue =
    parseTableFromValue $ do
      num <- fromMaybe (msNumber defaultMathStyle) <$> optKey "number"
      (_ :: Maybe Value) <- optKey "macros"
      pure (MathStyle num)

{- | The side of the captions of tables (docs/adr/0262): above is before
the table (on its right in vertical text), below after it (on its left).
-}
data CaptionPosition = CaptionAbove | CaptionBelow
  deriving stock (Eq, Show, Generic)
  deriving anyclass (NFData, SameKey)

{- | [tables] (docs/adr/0262): the number format, the side of the captions
and the table style of the tables (root ADR 0526), and the body rows kept
on each side of a break (root ADR 0646).
-}
data TablesSec = TablesSec (Maybe Text) (Maybe Text) (Maybe Text) (Maybe Int) (Maybe Int)
  deriving stock (Generic)

instance FromValue TablesSec where
  fromValue = parseTableFromValue (TablesSec <$> optKey "number" <*> enumKey "caption-position" captionPositionValues <*> optKey "table-style" <*> optKeyOf "keep-first-rows" (keepCount 1 Nothing) <*> optKeyOf "keep-last-rows" (keepCount 1 Nothing))

{- | A rule of a table style (root ADR 0526): false, the name of a line
style, or the keys of a line style ('LineStyleDef'); true is G03006, any
other value G03142 (root ADR 0547).
-}
instance FromValue TableRuleDef where
  fromValue = \case
    Bool' _ False -> pure TableRuleOff
    Text' _ t -> pure (TableRuleNamed t)
    v@Table' {} -> TableRuleLine <$> fromValue v
    v@Bool' {} -> failAt (valueAnn v) tableRuleMessage
    v -> failAtCause (valueAnn v) WrongType tableRuleMessage
    where
      tableRuleMessage = "表の罫には、線のスタイルの名前か、線のスタイルの表か、false を書きます"

-- | A table style (root ADR 0526): its rules by their keys; any other key is unknown (G03136, root ADR 0547).
instance FromValue TableStyleDef where
  fromValue = parseTableFromValue (TableStyleDef . Map.fromList . catMaybes <$> traverse (\k -> fmap (k,) <$> optKey k) tableRuleKeys)

instance FromValue Figures where
  fromValue =
    parseTableFromValue
      ( Figures
          <$> optKey "number"
          <*> dimKey "wrap-gap"
          <*> optKey "color"
          <*> enumKey "caption-position" figureCaptionPositionValues
          <*> enumKey "caption-align" figureCaptionAlignValues
          <*> dimKey "caption-gap"
          <*> optKey "number-style"
          <*> optKey "title-style"
          <*> enumKey "align" figureCaptionAlignValues
          <*> optKeyOf "space-before" (paragraphSpacingOf "space-before")
          <*> optKeyOf "space-after" (paragraphSpacingOf "space-after")
      )

-- | The retired [verse] (docs/adr ADR 0005, 0006): an error that names its replacement.
data VerseV
  deriving stock (Generic)

instance FromValue VerseV where
  fromValue v =
    failAt
      (valueAnn v)
      $ withCode "G03145" "[verse] は廃止しました。indent = I と hang = H は [paragraph-styles.verse] の indent = I + H と first-line-indent = -H に、stanza-gap は [paragraph-styles.verse] の space-between に書き換えます"

{- | [lists] (golem-driver ADR 0013): every error names its key; they are
G03022 by their path.
-}
newtype ListsSec = ListsSec ListStyle
  deriving stock (Generic)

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
  deriving stock (Generic)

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

{- | A table of [column-sets] (root ADR 0717): every error of its values is
G03399, at the value; columns missing is 0, which the checks report as
G03399 at the table. The position of columns is filled in by 'parseStyle'.
-}
newtype ColumnSetSec = ColumnSetSec ColumnSetStyle
  deriving stock (Generic)

instance FromValue ColumnSetSec where
  fromValue t = do
    (cs, gap) <- flip parseTableFromValue t $ do
      cs <- optKeyOf "columns" $ \v -> case v of
        -- up to 2^31 - 1 on every target (docs/adr ADR 0247)
        Integer' _ n | n >= 1 && n <= toInteger maxNaturalInt -> pure (fromInteger n)
        _ -> failAtCode (valueAnn v) "G03399" "[column-sets] の columns は 1 以上 2147483647 以下の整数です"
      gap <- optKeyOf "column-gap" $ \v -> case v of
        Integer' _ 0 -> pure (Abs 0)
        Text' _ x | Just d <- parseSignedDim x, not (negativeDim d) -> pure d
        _ -> failAtCode (valueAnn v) "G03399" "[column-sets] の column-gap は 0 以上の寸法です"
      pure (cs, gap)
    -- without columns, 0: G03399 of 'Golem.Project.Style.Checks'
    pure (ColumnSetSec (ColumnSetStyle (fromMaybe 0 cs) gap 0))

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

{- | [galley] of style.toml (root ADR 0662): the format of the galley only,
each key as written and Nothing for a key not written. A number is in
points or millimetres as its key says; the decoder rejects a column count
that is not a positive integer and a size that is not a positive number
(G03424), and the final layout never reads it.
-}
data GalleySection = GalleySection
  { gsPaper :: !(Maybe Text),
    gsVertical :: !(Maybe Bool),
    gsColumns :: !(Maybe Natural),
    gsFontSizePt :: !(Maybe Rational),
    gsLineHeightPt :: !(Maybe Rational),
    -- | top, right, bottom and left
    gsMarginMm :: !(Maybe (Rational, Rational, Rational, Rational)),
    gsRedlineWidthMm :: !(Maybe Rational),
    gsRedlineGapMm :: !(Maybe Rational)
  }
  deriving stock (Eq, Show, Generic)

instance FromValue GalleySection where
  fromValue = parseTableFromValue $ do
    paper <- optKeyOf "paper" $ \case
      Text' l t
        | t `elem` map fst pageSizes -> pure t
        | otherwise -> failAtCode l "G03424" (T.unpack ("[galley] の paper は判型の名前です: " <> T.intercalate "、" (map fst pageSizes)))
      v -> failAtCode (valueAnn v) "G03424" "[galley] の paper は判型の名前です"
    mode <- optKeyOf "writing-mode" $ \case
      Text' _ "horizontal" -> pure False
      Text' _ "vertical" -> pure True
      v -> failAtCode (valueAnn v) "G03424" "[galley] の writing-mode は horizontal か vertical です"
    columns <- optKeyOf "columns" $ \v -> case v of
      Integer' _ n | n >= 1 && n <= toInteger maxNaturalInt -> pure (fromInteger n)
      _ -> failAtCode (valueAnn v) "G03424" "[galley] の columns は 1 以上の整数です"
    fontSize <- optKeyOf "font-size-pt" (positive "font-size-pt")
    lineHeight <- optKeyOf "line-height-pt" (positive "line-height-pt")
    margin <- optKeyOf "margin-mm" $ \v -> case v of
      List' _ [a, b, c, d] -> (,,,) <$> positive "margin-mm" a <*> positive "margin-mm" b <*> positive "margin-mm" c <*> positive "margin-mm" d
      _ -> failAtCode (valueAnn v) "G03424" "[galley] の margin-mm は上、右、下、左の四つの正の数です"
    width <- optKeyOf "redline-width-mm" (positive "redline-width-mm")
    gap <- optKeyOf "redline-gap-mm" (positive "redline-gap-mm")
    pure (GalleySection paper mode columns fontSize lineHeight margin width gap)
    where
      positive key = \case
        Integer' l n | n > 0 -> readable l (fromInteger n)
        Double' l d | d > 0, not (isInfinite d), [(r, "")] <- readSigned readFloat (show d) -> readable l r
        v -> failAtCode (valueAnn v) "G03424" (T.unpack ("[galley] の " <> key <> " は正の数です"))
        where
          -- as mm, the larger of the two units of the keys (root ADR 0869)
          readable l r
            | isJust (L.readSp L.Mm r) = pure r
            | otherwise = failAtCode l "G03424" (T.unpack ("[galley] の " <> key <> " が大きすぎます"))

newtype TocSec = TocSec (Maybe Text)
  deriving stock (Generic)

instance FromValue TocSec where
  fromValue = parseTableFromValue (TocSec <$> enumKey "leader" leaderValues)

data ColorSec = ColorSec (Maybe Text) (Map Text SwatchInput)
  deriving stock (Generic)

instance FromValue ColorSec where
  fromValue = parseTableFromValue (ColorSec <$> optKey "intent" <*> (fromMaybe Map.empty <$> optKey "swatches"))

instance FromValue PrintPlate where
  fromValue v = do
    plate@(PrintPlate name role _ height material) <-
      parseTableFromValue
        (PrintPlate <$> reqKey "name" <*> reqKey "role" <*> reqKeyOf "cmyk" (cmykOf 65535) <*> optKey "maxUm" <*> optKey "material")
        v
    let invalidName = T.null name || T.any (== '\0') name || name `elem` ["C", "M", "Y", "K", "Cyan", "Magenta", "Yellow", "Black", "All", "None"]
    when invalidName (inKey "name" (failAt (keyPosition v "name") "版名が空か、予約された色材名です"))
    unless (role `elem` printPlateRoles) (inKey "role" (failAt (keyPosition v "role") "版の role が不正です"))
    case (role == "height", height) of
      (True, Just h) | h > 0 -> pure ()
      (False, Nothing) -> pure ()
      _ -> inKey "maxUm" (failAt (keyPosition v "maxUm") "maxUm は高さ版だけに正の整数で指定します")
    when (any (\m -> T.null m || T.any isControl m) material) (inKey "material" (failAt (keyPosition v "material") "material が空か、改行などの制御文字を含みます"))
    pure plate

instance FromValue SwatchInput where
  fromValue v = do
    sw@(SwatchInput process tints _ _ mode) <-
      parseTableFromValue
        ( SwatchInput
            <$> optKeyOf "cmyk" (fmap Swatch . cmykOf 100)
            <*> optKey "plates"
            <*> optKey "overprint-stroke"
            <*> optKey "overprint-fill"
            <*> (fromMaybe 0 <$> optKey "overprint-mode")
        )
        v
    case (process, tints) of
      (Just _, Nothing) -> pure ()
      (Nothing, Just ts) | not (Map.null ts) && all (\i -> i >= 0 && i <= 65535) ts -> pure ()
      (Nothing, Nothing) -> void (parseTableFromValue (reqKeyOf "cmyk" (cmykOf 100)) v)
      _ -> inKey "plates" (failAt (keyPosition v "plates") "plates に版名と 0 から 65535 までの濃度を書きます。cmyk と併用できません")
    unless (mode == 0 || mode == 1) (inKey "overprint-mode" (failAt (keyPosition v "overprint-mode") "overprint-mode は 0 または 1 です"))
    pure sw

cmykOf :: Int -> Value' l -> Matcher l (Int, Int, Int, Int)
cmykOf limit = withValue $ \l cs -> case cs of
  [c, m, y, k] | all (\x -> x >= 0 && x <= limit) cs -> pure (c, m, y, k)
  _ -> failAtCause l OutOfRange ("cmyk は 0 から " <> show limit <> " までの整数四つです")

resolvePaint :: Map Text PrintPlate -> SwatchInput -> Either String (Swatch, Maybe PrintPaint)
resolvePaint plates (SwatchInput process tints stroke fill mode) = do
  resolved <- Map.traverseWithKey (\name tint -> maybe (Left ("宣言されていない版です: " <> T.unpack name)) (Right . (tint,)) (Map.lookup name plates)) density
  when
    (any ((/= "spot") . plateRole . snd) resolved && (isNothing stroke || isNothing fill))
    (Left "加工版のスウォッチには overprint-stroke と overprint-fill を両方書きます")
  let processColor = fromMaybe (Swatch (component (\(c, _, _, _) -> c), component (\(_, m, _, _) -> m), component (\(_, _, y, _) -> y), component (\(_, _, _, k) -> k))) process
      component f = min 100 (round (sum [toInteger tint * toInteger (f (plateCmyk plate)) * 100 | (tint, plate) <- Map.elems resolved] % (65535 * 65535)))
      graphics = if isJust tints || isJust stroke || isJust fill || mode /= 0 then Just (PrintPaint density (fromMaybe False stroke) (fromMaybe False fill) mode) else Nothing
  pure (processColor, graphics)
  where
    density = fromMaybe Map.empty tints

instance FromValue Style where
  fromValue = parseTableFromValue $ do
    paged <- optKeyOf "page" pageAndDie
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
             in inKey n (inKey k (failAt (keyPosition style k) (withCode "G03144" (T.unpack (captionIndentMessage n k)))))
          [] -> pure styles
    hs <-
      fmap (fromMaybe []) . optKeyOf "headings" $ \v -> do
        (headings :: Map Text HeadingStyle) <- fromValue v
        traverse (headingLevel v) (Map.toList headings)
    comp <- fromMaybe defaultComposition <$> optKey "composition"
    kinsokuSets <- fromMaybe Map.empty <$> optKey "kinsoku-sets"
    Numbers nv nrp <- fromMaybe (Numbers Nothing Nothing) <$> optKey "numbers"
    -- the value of a retired table fails with how to rewrite it
    (_ :: Maybe EmphasisV) <- optKey "emphasis"
    Notes np nn nr nms nmf nmst nbst nbody nhead nshape (NoteStyle fbody _) (NoteStyle ebody ehead) <-
      fmap (fromMaybe (Notes Nothing Nothing Nothing Nothing Nothing Nothing Nothing Nothing Nothing Nothing (NoteStyle Nothing Nothing) (NoteStyle Nothing Nothing))) . optKeyOf "notes" $ \v -> do
        notes@(Notes _ _ _ size _ markStyle _ _ _ _ _ _) <- fromValue v
        -- two values that decide the size of the marks: neither wins (docs/adr/0177)
        case (size, markSizeConflict cstyles markStyle) of
          (Just _, Just d) -> inKey "mark-size" (failAtCode (keyPosition v "mark-size") "G03144" (T.unpack (markSizeConflictMessage markStyle d)))
          _ -> pure notes
    -- the endnotes (root ADR 0412)
    endnotes <- fromMaybe defaultEndnotes <$> optKey "endnotes"
    side <- optKey "sidenotes"
    Figures fnum fgap fcolor fcpos fcalign fcgap fnstyle ftstyle falign fsb fsa <- fromMaybe (Figures Nothing Nothing Nothing Nothing Nothing Nothing Nothing Nothing Nothing Nothing Nothing) <$> optKey "figures"
    theorems <- fromMaybe Map.empty <$> optKey "theorems"
    (mathStyle, mathMacros) <-
      fromMaybe (defaultMathStyle, Map.empty)
        <$> optKeyOf
          "math"
          ( parseTableFromValue $ do
              num <- fromMaybe (msNumber defaultMathStyle) <$> optKey "number"
              macros <- fromMaybe Map.empty <$> optKey "macros"
              pure (MathStyle num, macros)
          )
    tikzStyles <-
      fromMaybe Map.empty
        <$> optKeyOf
          "tikz"
          ( parseTableFromValue $
              fromMaybe Map.empty <$> optKey "styles"
          )
    halftones <- fromMaybe Map.empty <$> optKey "halftones"
    TablesSec tnum tcap tstyle tkf tkl <- fromMaybe (TablesSec Nothing Nothing Nothing Nothing Nothing) <$> optKey "tables"
    plateDeclarations <- fmap (fromMaybe []) . optKeyOf "plate" $ \v -> do
      declarations <- fromValue v
      let names = map plateName declarations
      case names List.\\ List.nub names of
        [] -> pure declarations
        name : _ -> failAt (valueAnn v) ("版名が重複しています: " <> T.unpack name)
    let plates = Map.fromList [(plateName p, p) | p <- plateDeclarations]
    (intent, swatches) <- fmap (fromMaybe (Nothing, Map.empty)) . optKeyOf "color" $ \v -> do
      ColorSec intent source <- fromValue v
      resolved <- Map.traverseWithKey (\name input -> either (inKey "swatches" . inKey name . failAt (valueAnn v)) pure (resolvePaint plates input)) source
      pure (intent, resolved)
    masters <- fromMaybe Map.empty <$> optKey "masters"
    -- the text frames (root ADR 0438)
    frames <- fromMaybe Map.empty <$> optKey "frames"
    -- where the text of a frame goes on (root ADR 0674)
    frameLinks <- fromMaybe Map.empty <$> optKey "frame-links"
    -- the line styles and the paths (root ADR 0525)
    lineStyles <- fromMaybe Map.empty <$> optKey "line-styles"
    paths <- fromMaybe Map.empty <$> optKey "paths"
    gradients <- fromMaybe Map.empty <$> optKey "gradients"
    -- the table styles (root ADR 0526)
    tableStyles <- fromMaybe Map.empty <$> optKey "table-styles"
    -- the outlines of figures (root ADR 0464)
    outlines <- fromMaybe Map.empty <$> optKey "outlines"
    (_ :: Maybe VerseV) <- optKey "verse"
    TocSec leader <- fromMaybe (TocSec Nothing) <$> optKey "toc"
    -- [galley] is the galley's alone; the final layout does not read it (root ADR 0662)
    (_ :: Maybe GalleySection) <- optKey "galley"
    printingFormat <- optKeyOf "printings" (parseTableFromValue (optKeyOf "format" (withValue printingTemplate)))
    ListsSec lists <- fromMaybe (ListsSec defaultListStyle) <$> optKey "lists"
    -- the built-in sets cannot be defined again (docs/adr ADR 0019); the error is at the set
    akiSets <-
      fmap (fromMaybe Map.empty) . optKeyOf "aki-sets" $ \v -> do
        sets <- fromValue v
        case filter (`elem` builtinAkiSetNames) (Map.keys sets) of
          (n : _) -> inKey n (failAtCode (keyPosition v n) "G03156" (T.unpack (akiError ("組み込みのアキ量のセットと同じ名前です。based-on で引き継いだ別の名前のセットを作ります: " <> n))))
          [] -> pure sets
    index <- fmap (\(IndexSec ix) -> ix) <$> optKey "index"
    -- the named sets of columns (root ADR 0717)
    columnSets <- fromMaybe Map.empty <$> optKey "column-sets"
    bibliography <- fromMaybe Bib.defaultBibliography <$> optKeyOf "bibliography" (BibParser.bibliographyOf (fmap (\(DimV dimension) -> dimension) . fromValue))
    CodeSec code <- fromMaybe (CodeSec defaultCodeStyle) <$> optKey "code"
    let hiddenDefault = defaultHiddenFolio {hfEnabled = maybe True ((/= SinglePage) . pageLayout . fst) paged}
    hidden <- fmap (fromMaybe hiddenDefault) . optKeyOf "hidden-folio" $ \v -> do
      h <- fromValue v
      let enabledWritten = case v of
            Table' _ (MkTable t) -> Map.member "enabled" t
            _ -> False
      pure (if not enabledWritten then h {hfEnabled = hfEnabled hiddenDefault} else h)
    -- the quotation marks of [q] by language (root ADR 0631)
    quotes <- fromMaybe Map.empty <$> optKeyOf "quotes" quotesTable
    let d = defaultStyle
    pure
      Style
        { stPage = fst <$> paged,
          stPageDie = snd =<< paged,
          stLayoutValues = Map.empty,
          stFonts = fonts,
          stFontEmbeddingSelection = Nothing,
          stCharStyles = markSizeOver nms nmst (Map.unionWith overChar cstyles builtinCharStyles),
          stParaStyles = Map.unionWith overPara pstyles builtinParaStyles,
          stSeparators = separators,
          stHeadings = Map.fromList hs,
          stComposition = comp,
          stKinsokuSets = kinsokuSets,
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
          stHalftones = halftones,
          stTableNumber = fromMaybe (stTableNumber d) tnum,
          stTableCaption = if tcap == Just "below" then CaptionBelow else CaptionAbove,
          stWrapGap = fromMaybe (stWrapGap d) fgap,
          stFigureCaptionPosition = fromMaybe (stFigureCaptionPosition d) fcpos,
          stFigureCaptionAlign = fcalign <|> stFigureCaptionAlign d,
          stFigureCaptionGap = fromMaybe (stFigureCaptionGap d) fcgap,
          stFigureNumberStyle = fnstyle,
          stFigureTitleStyle = ftstyle,
          stFigureAlign = fromMaybe (stFigureAlign d) falign,
          stFigureSpaceBefore = maybe (stFigureSpaceBefore d) spacingLines fsb,
          stFigureSpaceBeforeDim = spacingDim =<< fsb,
          stFigureSpaceAfter = maybe (stFigureSpaceAfter d) spacingLines fsa,
          stFigureSpaceAfterDim = spacingDim =<< fsa,
          stTheorems = theorems,
          stMath = mathStyle,
          stIntent = T.unpack <$> intent,
          stSwatches = Map.map fst swatches,
          stPlates = plates,
          stPlateOrder = map plateName plateDeclarations,
          stPrintPaints = Map.mapMaybe snd swatches,
          stMasters = resolveMasters masters,
          stMasterDefs = masters,
          stFrames = frames,
          stFrameLinks = frameLinks,
          stLineStyles = lineStyles,
          stPaths = Map.map (\p -> p {pdGradient = pdFillName p >>= (`Map.lookup` gradients)}) paths,
          stGradients = gradients,
          stTableStyles = tableStyles,
          stTableStyle = tstyle,
          stTableKeepFirstRows = fromMaybe (stTableKeepFirstRows d) tkf,
          stTableKeepLastRows = fromMaybe (stTableKeepLastRows d) tkl,
          stOutlines = outlines,
          stTocLeader = fromMaybe (stTocLeader d) leader,
          stPrintingsFormat = fromMaybe Nothing printingFormat,
          stLists = lists,
          stAkiSets = akiSets,
          stIndex = index,
          stColumnSets = Map.map (\(ColumnSetSec cs) -> cs) columnSets,
          stBibliography = bibliography,
          stCode = code,
          stHiddenFolio = hidden,
          stQuotes = quotes,
          stMathMacros = mathMacros,
          stTikzStyles = tikzStyles
        }
    where
      -- the levels 1 to 6 (docs/adr/0188)
      headingLevel v (k, h) = case T.unpack k of
        [c] | c >= '1', c <= '6' -> pure (fromEnum c - fromEnum '0', h)
        -- a level out of 1 to 6 is out of the range (G03143, root ADR 0547)
        _ -> inKey k (failAtCause (keyPosition v k) OutOfRange ("見出しの段は 1 から 6 のどれかです: " <> T.unpack k))

{- | [quotes] (root ADR 0631): a table whose keys are primary language
tags and whose values are non-empty arrays of strings of two graphemes,
the opening and the closing mark; anything else is G03164 at the value.
The keys are kept in lower case; keys that differ only in case are G03165
(root ADR 0634, quotesCaseClashes of "Golem.Project.Style.Checks").
-}
quotesTable :: Value' l -> Matcher l (Map Text [Text])
quotesTable v = case v of
  Table' _ (MkTable t) -> Map.fromList <$> traverse entry (Map.toList t)
  _ -> bad (valueAnn v) "[quotes] は言語のタグをキーにした表で書きます"
  where
    bad l why = failAtCode l "G03164" (T.unpack why)
    entry (k, (kl, x)) = inKey k $ do
      unless (isLanguageTag k && not (T.any (== '-') k)) $
        bad kl ("[quotes] のキーは ja や fr のような主言語のタグで書きます: " <> k)
      marks <- case x of
        List' l [] -> bad l ("[quotes] の " <> k <> " に空の配列は書けません")
        List' _ ys -> traverse (mark k) ys
        _ -> bad (valueAnn x) ("[quotes] の " <> k <> " は引用符の文字列の配列で書きます")
      pure (T.toLower k, marks)
    mark k = \case
      Text' l s
        | length (graphemeClusters s) == 2 -> pure s
        | otherwise -> bad l ("[quotes] の " <> k <> " の引用符は開きと閉じの二つの字で書きます: " <> s)
      y -> bad (valueAnn y) ("[quotes] の " <> k <> " は引用符の文字列の配列で書きます")

negativeDim :: Dim -> Bool
negativeDim = \case
  Abs x -> x < 0
  Zw r -> r < 0

data QuantityKind = LengthKind | AkiKind | CountKind
  deriving stock (Eq, Show, Generic)
  deriving anyclass (NFData, SameKey)

data QuantityValue = QuantityText Text | QuantityCount Integer
  deriving stock (Eq, Show, Generic)
  deriving anyclass (NFData, SameKey)

-- | The values of kerning (docs/adr/0020).
kerningValues :: [(Text, Kerning)]
kerningValues = [("metrics", KernMetrics), ("japanese-equal-width", KernJapaneseEqualWidth), ("none", KernNone), ("optical", KernOptical)]

-- | The values of pages of [hidden-folio] (golem-driver ADR 0021).
hiddenFolioPagesValues :: [(Text, HiddenFolioPages)]
hiddenFolioPagesValues = [("unnumbered", HiddenUnnumbered), ("all", HiddenAll)]
