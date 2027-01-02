-- | The font roles of the PDF and their diagnostics (golem-driver ADR 0002).
module Golem.Typeset.Fonts
  ( Shaping (..),
    LoadedFonts (..),
    ColourFace (..),
    Shaped (..),
    GlyphFrame (..),
    offsetOrigin,
    FontProvider (..),
    loadPdfFonts,
    loadPdfFontsWithChecks,
    loadPdfFontsKept,
    bookFontControls,
    bookTextArts,
    runsOf,
    latinIn,
    lookWidth,
    lookWidthBy,
    uprightAdvance,
    unitRuns,
    unitAdvance,
    textArtRole,
    bookFontFallbacks,
    bookHasUnscopedFontText,
    InlineFontCheck,
    FontsKept (..),
    FontRequest (..),
    lookFeatures,
    instanceIdInputs,
    producer,
    PdfInput (..),
    bookLanguage,
    docStyle,
    styleOfFile,
    bodyRole,
    bodyFontDiagnostics,
    usedRoles,
    bookHasCode,
    bookHasMath,
    codeFontNoticeWhen,
    codeStyles,
    codeInput,
    codeFontNotice,
    mathFontDiagnostics,
    mathFontDiagnosticsWhen,
    tikzHasMath,
    kentenShaped,
    kentenRubyNotices,
    dashShaped,
    dashInk,
    blockInlineLists,
    blockInlineListsWithCodeCaptions,
    restyle,
    restyleSource,
    withBoxSource,
    noteIdSpan,
    withFeatures,
    punctuationPre,
    shapingOf,
    advancesOf,
    shapingForFonts,
    unicodeFontMatcher,
    normalTexts,
    syntheticSlant,
    syntheticStrokeJa,
    syntheticStrokeLatin,
    syntheticStroke,
    syntheticOf,
    lookTracking,
    trackingAfter,
    headingFace,
    headingLines,
    headingDefaults,
    faceFor,
    paraFace,
    pdfFileName,
    emBoxCentralOf,
  )
where

import Control.Applicative ((<|>))
import Data.ByteString (ByteString)
import Data.Char (isAlphaNum, isAscii, isSpace)
import Data.IntSet qualified as IntSet
import Data.List (find, groupBy)
import Data.Map.Strict (Map)
import Data.Map.Strict qualified as Map
import Data.Maybe (fromMaybe, isJust, listToMaybe, mapMaybe)
import Data.Ratio ((%))
import Data.Set qualified as Set
import Data.Text (Text)
import Data.Text qualified as T
import Data.Text.Encoding qualified as TE
import Data.Vector qualified as V
import GHC.Generics (Generic)
import Golem.Assemble
import Golem.Bibliography (EntryPart (..))
import Golem.Doc.Drawing (LabelPart (..), LabelStyle (lsFont), drawingLabels)
import Golem.Doc.IR
import Golem.Doc.Unconverted (unconvertedGround, unconvertedInk, unconvertedSourceStyle, unconvertedStyle)
import Golem.Font (GlyphBitmap, GlyphOutline, GlyphPaint)
import Golem.Font qualified as F
import Golem.Layout.Japanese
import Golem.Layout.KnuthPlass hiding (Sp)
import Golem.Layout.Look hiding (Kerning (..))
import Golem.Layout.Look qualified as L
import Golem.LayoutSpec (PageGeometry (..))
import Golem.Length
  ( Sp (..),
    zwToSp,
  )
import Golem.Pdf qualified as P
import Golem.Project
import Golem.Project.Feature (featureText, normalFeatureTexts, normalFeatures, parseFeature)
import Golem.Project.Files (Files)
import Golem.Project.Position (Position (..))
import Golem.Project.Style.Local (LocalStyles (..), LocalValue (..), anonymousParaDef, noLocalStyles, withLocalStyles)
import Golem.Project.Style.Resolve (charSizeSource, charStyleBackground)
import Golem.Project.Style.Types (CharStyleDef (..), DecorationSpec (..), Dim (..), FontEmbeddingSelection (..), FontRole (..), HeadingStyle (..), Kerning (..), ParaStyleDef (..), PathDef, PunctuationWidth (..), Style (..), charStyle, decorationStyle, defaultStyle, dimToSp, isCodeCharStyle, isUrlCharStyle, paraStyle)
import Golem.Syntax
import Golem.Syntax.Reuse (Reuse (..))
import Golem.Syntax.SameKey (SameKey (..))
import Golem.Typeset.SheetScope (SheetScope)
import Golem.Typeset.TextLayer (ClusterPart (..))
import Golem.Unicode.CharClass (isDualCharacter, isLatinClass, spanIsJapanese)
import Golem.Unicode.Grapheme (graphemeClusters, isTieBar, joinTieBars)

{- | How a text is shaped (docs/adr/0020): the font role (golem-driver ADR
0003; a role that is not loaded is the body role), the direction, and
the features added after the role's features (HarfBuzz lets a later
feature override an earlier one of the same tag).
-}
data Shaping
  = Shaping
      { shRole :: !Text,
        shVertical :: !Bool,
        -- | the features added after the role's features
        shExtra :: ![Text],
        -- | whether the characters of both scripts are Latin, in a Latin span: in the Latin font of the role (docs/adr ADR 0187)
        shLatinDual :: !Bool
      }
  | ScopedShaping
      { shRole :: !Text,
        shVertical :: !Bool,
        shExtra :: ![Text],
        shLatinDual :: !Bool,
        shAxes :: ![AxisSetting],
        shInlineGlyph :: !(Maybe InlineGlyph)
      }
  deriving stock (Eq, Ord, Show)

{- | Fonts ready for layout and output. Advances are in em. The first
argument of the measuring and shaping functions is how the text is
shaped (docs/adr/0020).
-}
data LoadedFonts = LoadedFonts
  { lfAdvance :: Shaping -> Char -> Rational,
    -- | a Latin word as shaped (kerning, ligatures)
    lfWordAdvance :: Shaping -> Text -> Rational,
    {- | the pair kerning of two characters: the pair shaped together less
    the two shaped apart (docs/adr/0020)
    -} lfPairKern :: Shaping -> Char -> Char -> Rational,
    -- | shaping: the glyphs of a text
    lfShape :: Shaping -> Text -> [Shaped],
    -- | Instance contours by face and glyph number.
    lfGlyphOutline :: Int -> Int -> GlyphOutline,
    -- | the colour glyphs of a face number, if it has any (root ADR 0596, root ADR 0594)
    lfColour :: Int -> Maybe ColourFace,
    {- | Whether a Unicode font rule matches a role and a whole grapheme.
    Absent when no loaded role has rules (root ADR 0549).
    -} lfUnicodeFont :: Maybe (Text -> Text -> Bool),
    -- | the character code of a glyph in the PDF (its CID in a CID-keyed font)
    lfCode :: Int -> Int -> Int,
    {- | the embedded (subset) font of a face number, for horizontal or
    vertical use, with the glyphs drawn and their text (empty for a glyph
    without a ToUnicode entry); IO, since the
    subset is made as the PDF is written (docs/adr ADR 0034); a font that
    cannot be embedded is its diagnostics (G08018, golem-pdf ADR 0011;
    G08107, Golem ADR 0357; G08108 and G08109, Golem ADR 0390; G08114 to
    G08117, root ADR 0420 and golem-pdf ADR 0020)
    -} lfEmbed :: Int -> Bool -> [(Int, Text)] -> IO (Either [Diagnostic] (P.Font, Bool)),
    {- | the height of the centre of the ideographic em box above the
    baseline of a face number, in em (golem-driver ADR 0015)
    -} lfEmBoxCentral :: Int -> Rational,
    -- | the cap height above the baseline in em (root ADR 0465)
    lfCapHeight :: Int -> Rational,
    {- | the path of the file of a face number and its form, @cff@, @cff2@ or
    @truetype@ (golem-cli ADR 0006, golem-font ADR 0003)
    -} lfFaceFile :: Int -> (FilePath, Text),
    -- | a hash of the file of a face number and of its place on the axes (root ADR 0897)
    lfFaceDigest :: Int -> ByteString,
    {- | the ink box of a glyph of a face number: xMin, yMin, xMax, yMax in
    em (golem-driver ADR 0019)
    -} lfInkBox :: Int -> Int -> Maybe (Rational, Rational, Rational, Rational),
    {- | the features of a role in the normal form (docs/adr/0268); a role that
    is not loaded is the body role
    -} lfRoleFeatures :: Text -> [Text],
    -- | whether a role lets palt and vpal on JLReq's punctuation (docs/adr ADR 0378)
    lfPunctuationProportional :: Text -> Bool,
    -- | whether the GSUB or GPOS table of a face number lists a feature tag (docs/adr/0268)
    lfHasFeature :: Int -> Text -> Bool,
    -- | the underlying font handle of a face number, if available (root ADR 0640)
    lfFontOf :: Int -> Maybe F.Font,
    -- | the number of the loading: fonts of one number were made from the same roles, axes and files (root ADR 0898)
    lfGeneration :: Int
  }

-- | The other fields are functions; they follow from what the number stands for (root ADR 0898, @scripts/ci/same-key-instances.txt@).
instance SameKey LoadedFonts where
  sameValue a b = lfGeneration a == lfGeneration b
  forceKey fonts = lfGeneration fonts `seq` ()

{- | The colour glyphs of a face (root ADR 0596, root ADR 0594): its units
per em, and for a glyph number its paint, its bitmap image, and its
outline as a layer or a clip of a colour glyph, all at the coordinates
of the face.
-}
data ColourFace = ColourFace
  { cfUnitsPerEm :: !Int,
    cfPaint :: Int -> GlyphPaint,
    cfBitmap :: Int -> Maybe GlyphBitmap,
    cfLayerOutline :: Int -> GlyphOutline,
    -- | the horizontal advance of a glyph in em, from hmtx (root ADR 0644)
    cfAdvance :: Int -> Rational
  }

-- | A glyph from shaping.
data Shaped = Shaped
  { shFace :: !Int,
    shGlyph :: !Int,
    -- | the advance in em along the line
    shAdvance :: !Rational,
    -- | the text the glyph stands for
    shText :: !Text,
    -- | drawn turned 90° clockwise in vertical text (golem-driver ADR 0015)
    shTurned :: !Bool,
    -- | the index of the first character of the glyph's cluster in the shaped text (docs/adr/0020)
    shCluster :: !Int,
    {- | the GPOS offset (x, y) in em, in the coordinates of the direction the
    glyph is drawn in, y up (golem-driver ADR 0020)
    -} shOffset :: !(Rational, Rational),
    -- | which glyph of its cluster the glyph is, for ToUnicode (golem-driver ADR 0030)
    shPart :: !ClusterPart,
    {- | the scale of the glyph about its origin, 1 but for the drawn
    substitute of a voiced sound mark (root ADR 0673)
    -} shScale :: !Rational
  }
  deriving stock (Eq, Show)

-- | How a glyph is drawn, for its offset (golem-driver ADR 0020).
data GlyphFrame
  = -- | horizontal, with the horizontal scale of a scaled run (0 for none)
    FrameHorizontal !Int
  | -- | upright in vertical text
    FrameUpright
  | -- | turned 90° clockwise in vertical text
    FrameTurned
  deriving stock (Eq, Show)

-- | The origin of a glyph moved by its offset at a size (golem-driver ADR 0020).
offsetOrigin :: Sp -> GlyphFrame -> (Rational, Rational) -> (Sp, Sp) -> (Sp, Sp)
offsetOrigin size frame (dx, dy) (gx, gy) = case frame of
  FrameHorizontal scale -> (gx + sp (dx * toRational (1000 + scale) / 1000), gy + sp dy)
  FrameUpright -> (gx + sp dx, gy + sp dy)
  FrameTurned -> (gx + sp dy, gy - sp dx)
  where
    sp = zwToSp size

type InlineFontCheck = Shaping -> Text -> [Diagnostic]

-- | The fonts that a build left for the next of the same book (root ADR 0896): what they were loaded from, and they.
data FontsKept = FontsKept !FontRequest !LoadedFonts !InlineFontCheck

{- | All that fonts are loaded from: the place of their diagnostics, the role
of the body, the roles, the axes of the inline scopes, and the files read.
-}
data FontRequest = FontRequest
  { frqFile :: !FileId,
    frqBody :: !Text,
    frqRoles :: ![(Text, FontRole)],
    frqScopes :: ![[AxisSetting]],
    frqContents :: !(Map FilePath (Either Diagnostic ByteString))
  }
  deriving stock (Generic)
  deriving anyclass (SameKey)

data FontProvider
  = FontProvider
      { loadFonts :: Files -> FileId -> Style -> [LocalStyles] -> IO (Either [Diagnostic] LoadedFonts)
      }
  | BookFontProvider
      { loadFonts :: Files -> FileId -> Style -> [LocalStyles] -> IO (Either [Diagnostic] LoadedFonts),
        loadBookFonts :: Reuse FontsKept -> Files -> FileId -> Style -> [LocalStyles] -> Book -> IO (Either [Diagnostic] ((LoadedFonts, Maybe InlineFontCheck), Maybe FontsKept))
      }

loadPdfFonts :: FontProvider -> PdfInput -> IO (Either [Diagnostic] LoadedFonts)
loadPdfFonts provider = fmap (fmap fst) . loadPdfFontsWithChecks provider

loadPdfFontsWithChecks :: FontProvider -> PdfInput -> IO (Either [Diagnostic] (LoadedFonts, Maybe InlineFontCheck))
loadPdfFontsWithChecks provider = fmap (fmap fst) . loadPdfFontsKept provider FromScratch

-- | 'loadPdfFontsWithChecks' with the fonts of the build before. Those of a provider that does not say what it loads are never kept.
loadPdfFontsKept :: FontProvider -> Reuse FontsKept -> PdfInput -> IO (Either [Diagnostic] ((LoadedFonts, Maybe InlineFontCheck), Maybe FontsKept))
loadPdfFontsKept provider reuse inp =
  case provider of
    FontProvider load -> fmap (fmap ((,Nothing) . (,Nothing))) (load files fid style locals)
    BookFontProvider _ load -> load reuse files fid style locals (piBook inp)
  where
    files = piFiles inp
    fid = piStyleFile inp
    style = piStyle inp
    locals = Map.elems (piLocalStyles inp)

-- | Collect the fallback arguments independently of the target.
bookFontFallbacks :: Book -> [(Text, SrcSpan, Text)]
bookFontFallbacks book = blocks (concatMap docBlocks (bookTexts book))
  where
    blocks = concatMap (concatMap (concatMap inline) . blockFontInlineLists)
    inline :: InlineF r -> [(Text, SrcSpan, Text)]
    inline = \case
      FontFallback _ roles xs -> roles <> concatMap inline xs
      Outlined _ xs -> concatMap inline xs
      FontAxes _ _ _ xs -> concatMap inline xs
      OpenTypeFeatures _ _ _ xs -> concatMap inline xs
      Color _ _ xs -> concatMap inline xs
      CharStyle _ _ xs -> concatMap inline xs
      Lang _ _ xs -> concatMap inline xs
      Link _ _ xs -> concatMap inline xs
      Resolved _ _ _ xs -> concatMap inline xs
      Distribute _ _ xs -> concatMap inline xs
      -- the terms the index shows (root ADR 0789)
      IndexMark _ e -> concatMap (concatMap inline) (ieTerms e)
      Cite _ items -> concatMap inline (citeInlines items)
      Kenten _ _ xs -> concatMap inline xs
      Ruby _ _ ruby -> concatMap inline (raBase ruby)
      Note _ _ _ bs -> blocks bs
      Sidenote _ _ _ bs -> blocks bs
      Endnote _ _ _ bs -> blocks bs
      _ -> []

{- | A file-wide base choice is required if any written text has no scoped
candidate for this target.
-}
bookHasUnscopedFontText :: Text -> Book -> Bool
bookHasUnscopedFontText target book = blocks False (concatMap docBlocks (bookTexts book))
  where
    blocks covered = any (any (any (inline covered)) . blockFontInlineLists)
    inline :: Bool -> InlineF r -> Bool
    inline covered = \case
      FontFallback _ roles xs -> any (inline (covered || any (\(t, _, _) -> t == target) roles)) xs
      Outlined _ xs -> any (inline covered) xs
      FontAxes _ _ _ xs -> any (inline covered) xs
      OpenTypeFeatures _ _ _ xs -> any (inline covered) xs
      Color _ _ xs -> any (inline covered) xs
      CharStyle _ _ xs -> any (inline covered) xs
      Lang _ _ xs -> any (inline covered) xs
      Link _ _ xs -> any (inline covered) xs
      Resolved _ _ _ xs -> any (inline covered) xs
      Distribute _ _ xs -> any (inline covered) xs
      Kenten _ _ xs -> any (inline covered) xs
      Ruby _ _ ruby -> any (inline covered) (raBase ruby)
      Note _ _ _ bs -> blocks covered bs
      Sidenote _ _ _ bs -> blocks covered bs
      Endnote _ _ _ bs -> blocks covered bs
      Text _ t -> not covered && not (T.all isSpace t)
      QuoteMark _ _ t -> not covered && not (T.all isSpace t)
      InlineUnit _ _ t -> not covered && not (T.all isSpace t)
      VariationGlyph {} -> not covered
      DirectCid {} -> not covered
      Tcy {} -> not covered
      _ -> False

-- | Font requests that require loading a face or validating a glyph.
bookFontControls :: Book -> ([[AxisSetting]], [Text], Bool)
bookFontControls book =
  -- the roles of the pictures drawn with characters, code when none is named (root ADR 0602), and of the labels of drawings (root ADR 0808)
  append (blocks [b | Document _ bs <- bookTexts book, b <- bs]) ([], [fromMaybe "code" (taFont t) | t <- bookTextArts book] <> concatMap (mapMaybe (lsFont . fst) . drawingLabels) (bookDrawings book), False)
  where
    controls :: [AxisSetting] -> InlineF r -> ([[AxisSetting]], [Text], Bool)
    controls outer i = case i of
      FontFallback _ _ xs -> children outer xs
      -- the role of a unit (root ADR 0602)
      InlineUnit _ a _ -> ([], maybe [] pure (unitFont a), False)
      Outlined _ xs -> children outer xs
      FontAxes _ name axes xs ->
        let stack = outer <> [AxisSetting name axes]
            (nested, roles, glyphs) = children stack xs
         in (stack : nested, roles, glyphs)
      DirectCid _ _ (_, role) _ _ -> ([], [role], True)
      VariationGlyph {} -> ([], [], True)
      OpenTypeFeatures _ _ _ xs -> children outer xs
      Color _ _ xs -> children outer xs
      CharStyle _ _ xs -> children outer xs
      Lang _ _ xs -> children outer xs
      Link _ _ xs -> children outer xs
      Resolved _ _ _ xs -> children outer xs
      Distribute _ _ xs -> children outer xs
      Boxed _ _ xs -> children outer xs
      IndexMark _ e -> children [] (concat (ieTerms e))
      Cite _ items -> children outer (citeInlines items)
      Kenten _ _ xs -> children outer xs
      Ruby _ _ ruby -> children outer (raBase ruby)
      Note _ _ _ bs -> blocks bs
      Sidenote _ _ _ bs -> blocks bs
      Endnote _ _ _ bs -> blocks bs
      _ -> ([], [], False)
    children :: [AxisSetting] -> [InlineF r] -> ([[AxisSetting]], [Text], Bool)
    children outer = foldr (append . controls outer) ([], [], False)
    blocks = children [] . concat . concatMap blockFontInlineLists
    append (as, rs, gs) (as', rs', gs') = (as <> as', rs <> rs', gs || gs')

{- | What the instance ID is computed from: the bytes of every input, the
embedded font programs and, last, @golem-@ and the version of Golem
(docs/adr/0004; the version is part of the input, docs/adr/0002). The
version is given by the caller (docs/adr/0192).
-}
instanceIdInputs :: Text -> [ByteString] -> [ByteString] -> [ByteString]
instanceIdInputs version inputs programs = inputs <> programs <> [TE.encodeUtf8 ("golem-" <> version)]

{- | The Producer of the PDF: @Golem @ and the version, from VERSION only
(golem-pdf ADR 0005); the caller gives the version (docs/adr/0192).
-}
producer :: Text -> Text
producer version = "Golem " <> version

data PdfInput = PdfInput
  { -- | how the files of the project are read (docs/adr/0199)
    piFiles :: !Files,
    piProject :: !Project,
    piStyle :: !Style,
    piBook :: !Book,
    piParallel :: !Bool,
    -- | bytes of every input, for the instance ID
    piInputs :: ![ByteString],
    -- | the formatted entries of the bibliography by key (golem-driver ADR 0007)
    piBibliography :: !(Map Text [EntryPart Inline]),
    -- | the crop marks (golem-pdf ADR 0004)
    piMarks :: !(Maybe P.MarkStyle),
    -- | the styles each file defines (docs/adr ADR 0014)
    piLocalStyles :: !(Map FileId LocalStyles),
    -- | the master page of each chapter file that names one (golem-driver ADR 0014)
    piMasters :: !(Map FileId Text),
    {- | where diagnostics about style.toml point: style.toml, or the
    manifest without one (golem-driver ADR 0016)
    -} piStyleFile :: !FileId,
    {- | the variables of each chapter file that its running heads show,
    as text, by their names with the namespace (golem-driver ADR 0022)
    -} piRunningVars :: !(Map FileId (Map [Text] Text)),
    {- | the text of every value of [vars] of manifest.toml a running head
    can show, by its path (docs/adr/0185, docs/adr/0196)
    -} piProjectVars :: !(Map [Text] Text),
    -- | the text of style.toml, empty without one: where G07106 points (docs/adr/0213)
    piStyleText :: !Text,
    {- | the table of the shapes of the manuscript of each file (root ADR
    0525): the coordinates of each path block by its number, which the
    PDF adds to the layout IR it makes from style.toml
    -} piPaths :: !(Map FileId (Map Int PathDef)),
    -- | the sheet laid out alone, with the pages of the rest of the book; Nothing for the whole book (root ADR 0830)
    piScope :: !(Maybe SheetScope)
  }

-- | The language of the book, [metadata] language (golem-html ADR 0002).
bookLanguage :: PdfInput -> Text
bookLanguage = mdLanguage . manifestMetadata . projectManifest . piProject

-- | The style of a document: style.toml with the styles its file defines (docs/adr ADR 0014).
docStyle :: PdfInput -> FileId -> Style
docStyle inp = styleOfFile (piStyle inp) (piLocalStyles inp)

-- | 'docStyle' from style.toml and the styles of the files.
styleOfFile :: Style -> Map FileId LocalStyles -> FileId -> Style
styleOfFile style locals fid = maybe style (withLocalStyles style) (Map.lookup fid locals)

-- | The body font role: @body@, or the first role when there is none.
bodyRole :: Style -> Text
bodyRole style
  | Map.member "body" (stFonts style) = "body"
  | otherwise = maybe "body" fst (Map.lookupMin (stFonts style))

{- | G08007 (golem-driver ADR 0016): style.toml sets no body font, or the
body role has no file, at the top of @fid@.
-}
bodyFontDiagnostics :: FileId -> Style -> [Diagnostic]
bodyFontDiagnostics fid style
  | Map.null (stFonts style) = [err "style.toml に本文のフォントがありません。[fonts.body] を書いてください"]
  | Just (FontRole {frJa = Nothing, frLatin = Nothing}) <- Map.lookup body (stFonts style) = [err ("[fonts." <> body <> "] にフォントのファイルがありません")]
  | otherwise = []
  where
    body = bodyRole style
    err = diagnostic "G08007" Error (mkSpan fid 0 0)

{- | The font roles the PDF uses, body first, then the others by name:
headings (golem-driver ADR 0003), character styles (ADR 0004) and
paragraph styles, built-in ones included (docs/adr ADR 0005), and the styles
the files define (docs/adr ADR 0014).
-}
usedRoles :: Style -> [LocalStyles] -> [Text]
usedRoles style locals =
  let body = bodyRole style
      -- the role code of the styles code without [fonts.code] is the body role (golem-driver ADR 0017)
      fallback n f = n == "code" && f == "code" && Map.notMember "code" (stFonts style)
      named =
        [f | HeadingStyle {hsFont = Just f} <- Map.elems (stHeadings style)]
          <> [f | (n, CharStyleDef {csFont = Just f}) <- Map.toList (stCharStyles style), not (fallback n f)]
          <> [f | (n, ParaStyleDef {psFont = Just f}) <- Map.toList (stParaStyles style), not (fallback n f)]
          <> [f | ls <- locals, CharStyleDef {csFont = Just f} <- Map.elems (lsCharStyles ls)]
          <> [f | ls <- locals, ParaStyleDef {psFont = Just f} <- Map.elems (lsParaStyles ls)]
          <> ["math" | Map.member "math" (stFonts style)]
      others = Set.toAscList (Set.delete body (Set.fromList named))
   in body : others

{- | Whether a book has code (golem-driver ADR 0017): a code block, or a
character of a character style that is code or based on it, in the style
of its document.
-}
bookHasCode :: (FileId -> Style) -> Book -> Bool
bookHasCode styleOf book = or [any (blockHas (styleOf fid)) bs | Document fid bs <- bookTexts book]
  where
    blockHas :: Style -> Block -> Bool
    blockHas st (Block _ _ _ body) = case body of
      CodeBlock {} -> True
      Paragraph _ is -> any (inlineHas st) is
      Heading _ a is -> any (inlineHas st) (fromMaybe [] (haTocTitle a) <> is)
      BulletList items -> any (any (blockHas st) . itemBlocks) items
      OrderedList items -> any (any (blockHas st) . itemBlocks) items
      DefList gs -> or [any (any (inlineHas st)) (dgTerms g) || any (any (blockHas st)) (dgDefs g) | g <- gs]
      TableBlock t -> any (any (inlineHas st)) (fromMaybe [] (tableCaption t) : tableHeader t <> concat (tableRows t))
      FigureBlock fig -> any (blockHas st) (figCaption fig)
      FrameBlock _ held -> any (blockHas st) held
      QuoteBlock held -> any (blockHas st) held
      TocBlock _ held -> any (blockHas st) held
      _ -> False
    inlineHas :: Style -> InlineF r -> Bool
    inlineHas st = \case
      CharStyle _ n xs -> isCodeCharStyle st n || any (inlineHas st) xs
      OpenTypeFeatures _ _ _ xs -> any (inlineHas st) xs
      FontAxes _ _ _ xs -> any (inlineHas st) xs
      FontFallback _ _ xs -> any (inlineHas st) xs
      Outlined _ xs -> any (inlineHas st) xs
      Color _ _ xs -> any (inlineHas st) xs
      Kenten _ _ xs -> any (inlineHas st) xs
      Note _ _ _ nb -> any (any (inlineHas st)) (noteParagraphs nb)
      Sidenote _ _ _ nb -> any (any (inlineHas st)) (noteParagraphs nb)
      Endnote _ _ _ nb -> any (any (inlineHas st)) (noteParagraphs nb)
      -- the title a [ref-title] copies may hold code (docs/adr/0215)
      Resolved _ _ _ xs -> any (inlineHas st) xs
      Distribute _ _ xs -> any (inlineHas st) xs
      Boxed _ _ xs -> any (inlineHas st) xs
      IndexMark _ e -> any (any (inlineHas st)) (ieTerms e)
      Cite _ items -> any (inlineHas st) (citeInlines items)
      Ruby _ _ a -> any (inlineHas st) (raBase a)
      _ -> False

{- the runs of a text in a look: its role and whether it is a Latin
run; split into Latin and other runs where the two sides differ in
role or in synthetic bold and slant (golem-driver ADR 0004, docs/adr ADR 0005);
a combining character stays with the character before it, variation
selectors among them (golem-pdf ADR 0006, golem-driver ADR 0036) -}
runsOf :: LoadedFonts -> Look -> Text -> [(Text, Text, Bool)]
runsOf fonts look txt
  | lkFace look == lkLatinFace look && lkSynthetic look == lkLatinSynthetic look && not (synBold (lkSynthetic look) || synBold (lkLatinSynthetic look)) = [(lkFace look, txt, False)]
  | otherwise = map side parts
  where
    graphemes = graphemeClusters txt
    grouped = map T.concat . groupBy (\a b -> latinIn look (T.head a) == latinIn look (T.head b))
    parts
      | T.any isTieBar txt = grouped (joinTieBars graphemes)
      | Just matches <- unicodeFontMatcher fonts,
        any (matches look) graphemes =
          grouped graphemes
      | otherwise = filter (not . T.null) (T.groupBy (\a b -> isExtending b || latinIn look a == latinIn look b) txt)
    side r = let latin = latinIn look (T.head r) in (if latin then lkLatinFace look else lkFace look, r, latin)

{- | The width of a horizontal text in a look, unjustified, as
'Golem.Typeset.Draw' draws it: each run in the role of its side
('runsOf'), shaped with the features of the look, and the tracking of
the look after each character (docs/adr/0020, docs/adr/0364).
-}
lookWidth :: LoadedFonts -> Look -> Text -> Sp
lookWidth fonts = lookWidthBy fonts shAdvance

{- | 'lookWidth' with the advance of each glyph taken by a function: a
horizontal run upright in vertical text takes 'uprightAdvance'.
-}
lookWidthBy :: LoadedFonts -> (Shaped -> Rational) -> Look -> Text -> Sp
lookWidthBy fonts advanceOf look txt =
  sum [zwToSp size (advanceOf g) | (role, r, _) <- runsOf fonts look txt, c <- take 1 (T.unpack r), g <- lfShape fonts ((shaping c) {shRole = role, shVertical = False}) r]
    + Sp (round (fromIntegral (T.length txt) * unSp tr % 1000))
  where
    size = lkSize look
    tr = fromIntegral (lkTracking look) * size
    shaping
      | Just matches <- unicodeFontMatcher fonts, any (matches look) (graphemeClusters txt) = shapingForFonts fonts False look
      | otherwise = shapingOf (lfRoleFeatures fonts) False look

{- | The advance of a glyph of horizontal shaping drawn upright in vertical
text: a colour glyph whose advance shaping capped at one em takes its own
advance again, since root ADR 0644 fits colour glyphs only in horizontal
text, and the upright drawing keeps its size and place (root ADR 0629).
-}
uprightAdvance :: LoadedFonts -> Shaped -> Rational
uprightAdvance fonts sh = case lfColour fonts (shFace sh) of
  Just face | shAdvance sh == 1, cfAdvance face (shGlyph sh) > 1 -> cfAdvance face (shGlyph sh)
  _ -> shAdvance sh

{- | Whether a character is set in the Latin font of a look: Latin by its
class in the look, or a character of both scripts in a Latin word outside
a span (root ADR 0628).
-}
latinIn :: Look -> Char -> Bool
latinIn look c = isLatinClass (lookClass look c) || (lkLatinWord look && isDualCharacter c)

{- | The runs of the text of a unit as it is drawn (root ADR 0602), each
with whether it is set horizontally: the whole text horizontally, or,
upright in vertical text, each run of Latin characters turned and the
other characters upright, by the rules of vertical text.
-}
unitRuns :: Bool -> Look -> Text -> [(Bool, Text)]
unitRuns upright lk t
  | not upright = [(True, t)]
  | otherwise = [(latin u, T.concat us) | us@(u : _) <- groupBy (\a b -> latin a == latin b) (graphemeClusters t)]
  where
    latin u = maybe False (latinIn lk . fst) (T.uncons u)

{- | The advance of the text of a unit in em (root ADR 0602): the sum of
its runs ('unitRuns'), a horizontal one as 'lookWidth' measures it, an
upright one by its vertical advances.
-}
unitAdvance :: LoadedFonts -> Bool -> Look -> Text -> Rational
unitAdvance fonts upright lk t = sum (map run (unitRuns upright lk t))
  where
    size = lkSize lk
    run (horizontal, r)
      | horizontal = if size == 0 then 0 else toRational (unSp (lookWidth fonts lk r)) / toRational (unSp size)
      | otherwise = sum [shAdvance g | c <- take 1 (T.unpack r), g <- lfShape fonts ((shapingForFonts fonts True lk c) {shRole = lkFace lk, shVertical = True}) r]

{- | The pictures drawn with characters of a book (root ADR 0602), in
order, also inside lists, definitions and frames.
-}
bookTextArts :: Book -> [TextArt]
bookTextArts book = concatMap go [b | Document _ bs <- bookDocs book, b <- bs]
  where
    go (Block _ _ _ body) = case body of
      TextArtBlock t -> [t]
      BulletList items -> concatMap (concatMap go . itemBlocks) items
      OrderedList items -> concatMap (concatMap go . itemBlocks) items
      DefList gs -> concat [concatMap (concatMap go) (dgDefs g) | g <- gs]
      FrameBlock _ held -> concatMap go held
      TocBlock _ held -> concatMap go held
      _ -> []

{- | The role of a picture drawn with characters (root ADR 0602): its own,
or code, or the body role without [fonts.code].
-}
textArtRole :: Style -> TextArt -> Text
textArtRole style t = fromMaybe (if Map.member "code" (stFonts style) then "code" else bodyRole style) (taFont t)

-- | Whether a book contains inline or display math (root ADR 0640), or a formula in a label of a drawing (root ADR 0808).
bookHasMath :: Book -> Bool
bookHasMath book = or [any blockHas bs | Document _ bs <- bookTexts book] || any (any (any isFormula . snd) . drawingLabels) (bookDrawings book)
  where
    isFormula = \case
      LabelMath {} -> True
      LabelText _ -> False
    blockHas (Block _ _ _ body) = case body of
      MathBlock {} -> True
      Paragraph _ is -> any inlineHas is
      Heading _ a is -> any inlineHas (fromMaybe [] (haTocTitle a) <> is)
      BulletList items -> any (any blockHas . itemBlocks) items
      OrderedList items -> any (any blockHas . itemBlocks) items
      DefList gs -> or [any (any inlineHas) (dgTerms g) || any (any blockHas) (dgDefs g) | g <- gs]
      TableBlock t -> any (any inlineHas) (fromMaybe [] (tableCaption t) : tableHeader t <> concat (tableRows t))
      FigureBlock fig -> any blockHas (figCaption fig) || figureTikzHasMath (figSource fig)
      FrameBlock _ held -> any blockHas held
      QuoteBlock held -> any blockHas held
      TocBlock _ held -> any blockHas held
      TheoremBlock _ _ is -> any inlineHas is
      _ -> False
    inlineHas :: InlineF r -> Bool
    inlineHas = \case
      MathInline {} -> True
      DisplayMath {} -> True
      TikzInline _ _ body _ -> tikzHasMath (map locText body)
      CharStyle _ _ xs -> any inlineHas xs
      OpenTypeFeatures _ _ _ xs -> any inlineHas xs
      FontAxes _ _ _ xs -> any inlineHas xs
      Color _ _ xs -> any inlineHas xs
      Kenten _ _ xs -> any inlineHas xs
      Note _ _ _ nb -> any (any inlineHas) (noteParagraphs nb)
      Sidenote _ _ _ nb -> any (any inlineHas) (noteParagraphs nb)
      Endnote _ _ _ nb -> any (any inlineHas) (noteParagraphs nb)
      Resolved _ _ _ xs -> any inlineHas xs
      Distribute _ _ xs -> any inlineHas xs
      Boxed _ _ xs -> any inlineHas xs
      IndexMark _ e -> any (any inlineHas) (ieTerms e)
      Cite _ items -> any inlineHas (citeInlines items)
      Ruby _ _ a -> any inlineHas (raBase a)
      _ -> False

{- | The styles code of a style as the PDF uses them (golem-driver ADR
0017): without code in the book they name no role, so that the role code
is not loaded; without [fonts.code], the role code they name by default is
left out, and code is set in the body role (or the role around it).
-}
codeStyles :: Bool -> Map Text FontRole -> Style -> Style
codeStyles hasCode fonts st =
  st
    { stParaStyles = Map.adjust (\d -> d {psFont = keep (psFont d)}) "code" (stParaStyles st),
      stCharStyles = Map.adjust (\d -> d {csFont = keep (csFont d)}) "code" (stCharStyles st)
    }
  where
    keep f
      | not hasCode = Nothing
      | f == Just "code" && Map.notMember "code" fonts = Nothing
      | otherwise = f

-- | 'codeStyles' on the styles a file defines.
codeLocalStyles :: Bool -> Map Text FontRole -> LocalStyles -> LocalStyles
codeLocalStyles hasCode fonts ls =
  let st = codeStyles hasCode fonts defaultStyle {stParaStyles = lsParaStyles ls, stCharStyles = lsCharStyles ls}
   in ls {lsParaStyles = stParaStyles st, lsCharStyles = stCharStyles st}

{- | The input of the PDF with the styles code as the PDF uses them
(golem-driver ADR 0017), and the paragraph styles without a name as styles
of their files ('anonymousInput', root ADR 0467).
-}
codeInput :: PdfInput -> PdfInput
codeInput inp0 =
  let inp = anonymousInput inp0
      fonts = stFonts (piStyle inp)
      hasCode = bookHasCode (docStyle inp) (piBook inp)
   in inp
        { piStyle = codeStyles hasCode fonts (piStyle inp),
          piLocalStyles = Map.map (codeLocalStyles hasCode fonts) (piLocalStyles inp)
        }

{- | The paragraph styles without a name (root ADR 0467) as styles that
their files define: the N-th of the book, in the order the paragraphs and
the cells of the tables first take it, is NAME+N, based on NAME with the
keys of @style, as @style-def paragraph NAME+N based-on=NAME with the keys
would define it. No name of a style has +, so NAME+N names no other
style. The paragraphs and the tables then name NAME+N, so that the PDF
sets them in it and two of them are in the same style when their names
and keys are equal.
-}
anonymousInput :: PdfInput -> PdfInput
anonymousInput inp = case keyedStyleRefs (concatMap docBlocks (bookDocs book)) of
  [] -> inp
  refs ->
    let names = Map.fromList [(r, styleRefName r <> "+" <> T.pack (show n)) | (r, n) <- zip refs [1 :: Int ..]]
        rename r = maybe r styleNamed (Map.lookup r names)
        defsOf fid =
          Map.fromList
            [ (name, anonymousParaDef (docStyle inp fid) (styleRefName r) (refValues r))
            | r <- keyedStyleRefs (concatMap docBlocks [d | d@(Document f _) <- bookDocs book, f == fid]),
              Just name <- [Map.lookup r names]
            ]
        fids = [fid | Document fid _ <- bookDocs book]
        locals =
          Map.unionWith
            (\new old -> old {lsParaStyles = Map.union (lsParaStyles new) (lsParaStyles old)})
            (Map.fromList [(fid, noLocalStyles {lsParaStyles = defs}) | fid <- fids, let defs = defsOf fid, not (Map.null defs)])
            (piLocalStyles inp)
     in inp
          { piBook = book {bookDocs = [Document fid (mapStyleRefs rename bs) | Document fid bs <- bookDocs book]},
            piLocalStyles = locals
          }
  where
    book = piBook inp
    refValues r = [(k, case v of StyleWord w -> LocalWord w; StyleString t -> LocalString t) | (k, v) <- Map.toAscList (styleRefKeys r)]

{- | G08008 (golem-driver ADR 0017): the book has code, [fonts.code] is
missing and a style code names the role code; at the top of @fid@.
-}
codeFontNotice :: FileId -> Style -> Book -> [Diagnostic]
codeFontNotice fid style book = codeFontNoticeWhen fid style (bookHasCode (const style) book)

-- | Whether confirmed code needs the missing role.
codeFontNoticeWhen :: FileId -> Style -> Bool -> [Diagnostic]
codeFontNoticeWhen fid style hasCode =
  [ notice "G08008" (mkSpan fid 0 0) "コードの書体の役割 code がないので、本文の書体で組みます"
  | hasCode,
    Map.notMember "code" (stFonts style),
    (paraStyle style (Just "code") >>= psFont) == Just "code" || (charStyle style "code" >>= csFont) == Just "code"
  ]

-- | G08800 (root ADR 0640): PDF has math, but @[fonts.math]@ is missing or has no @latin@ face.
mathFontDiagnostics :: FileId -> Style -> Book -> [Diagnostic]
mathFontDiagnostics fid style book = mathFontDiagnosticsWhen fid style (bookHasMath book)

-- | G08800 (root ADR 0640) when @hasMath@ is already known.
mathFontDiagnosticsWhen :: FileId -> Style -> Bool -> [Diagnostic]
mathFontDiagnosticsWhen fid style hasMath =
  [ diagnostic "G08800" Error (mkSpan fid 0 0) "PDF に数式がありますが、[fonts.math] が設定されていません"
  | hasMath,
    case Map.lookup "math" (stFonts style) of
      Just FontRole {frLatin = Just _} -> False
      _ -> True
  ]

{- | The glyphs of a kenten mark (golem-driver ADR 0019): the character of
the shape in the Japanese face of a role, in the direction of the text.
-}
kentenShaped :: LoadedFonts -> Bool -> Text -> KentenShape -> [Shaped]
kentenShaped fonts vertical role shape = lfShape fonts (Shaping role vertical [] False) (T.singleton (kentenChar shape))

{- | The glyphs of a dash of a run of dashes (docs/adr ADR 0172), shaped
alone in the look of the run: a ligature of the font for two dashes is
never used.
-}
dashShaped :: LoadedFonts -> Bool -> Look -> Char -> [Shaped]
dashShaped fonts vertical look c = lfShape fonts (shapingForFonts fonts vertical look c) (T.singleton c)

{- | The ink of a glyph of a dash along the line, in em of the glyph
(docs/adr ADR 0172): x of a horizontal glyph, and of a glyph turned in
vertical text; y of an upright glyph in vertical text. Nothing for a
glyph without ink.
-}
dashInk :: LoadedFonts -> Bool -> Shaped -> Maybe (Rational, Rational)
dashInk fonts vertical g = do
  (x0, y0, x1, y1) <- lfInkBox fonts (shFace g) (shGlyph g)
  let (a, b) = if vertical && not (shTurned g) then (y0, y1) else (x0, x1)
  if b > a then Just (a, b) else Nothing

{- | G07045 (golem-driver ADR 0019): kenten in the base of a ruby, at
that kenten. The PDF draws no kenten on the base; outside kenten instead
marks each reading (root ADR 0379).
-}
kentenRubyNotices :: Book -> [Diagnostic]
kentenRubyNotices book =
  [ notice "G07045" sp "ルビの親文字の圏点は PDF では描きません"
  | Document _ bs <- bookTexts book,
    is <- concatMap blockInlineLists bs,
    sp <- concatMap (sites False) is
  ]
  where
    -- ruby inside kenten, and kenten in the bases of a ruby
    sites :: Bool -> Inline -> [SrcSpan]
    sites inKenten = \case
      Kenten _ _ xs -> concatMap (sites True) xs
      Ruby _ _ a -> concatMap kentenIn (raBase a)
      Color _ _ xs -> concatMap (sites inKenten) xs
      CharStyle _ _ xs -> concatMap (sites inKenten) xs
      OpenTypeFeatures _ _ _ xs -> concatMap (sites inKenten) xs
      FontAxes _ _ _ xs -> concatMap (sites inKenten) xs
      FontFallback _ _ xs -> concatMap (sites inKenten) xs
      Outlined _ xs -> concatMap (sites inKenten) xs
      Link _ _ xs -> concatMap (sites inKenten) xs
      Resolved _ _ _ xs -> concatMap (sites inKenten) xs
      Distribute _ _ xs -> concatMap (sites inKenten) xs
      Boxed _ _ xs -> concatMap (sites inKenten) xs
      IndexMark _ e -> concatMap (sites False) (concat (ieTerms e))
      Cite _ items -> concatMap (sites inKenten) (citeInlines items)
      Note _ _ _ nb -> concatMap (sites False) (concat (noteParagraphs nb))
      Sidenote _ _ _ nb -> concatMap (sites False) (concat (noteParagraphs nb))
      Endnote _ _ _ nb -> concatMap (sites False) (concat (noteParagraphs nb))
      _ -> []
    -- the outermost kenten in a base
    kentenIn :: InlineF r -> [SrcSpan]
    kentenIn = \case
      Kenten sp _ _ -> [sp]
      Color _ _ xs -> concatMap kentenIn xs
      CharStyle _ _ xs -> concatMap kentenIn xs
      OpenTypeFeatures _ _ _ xs -> concatMap kentenIn xs
      FontAxes _ _ _ xs -> concatMap kentenIn xs
      FontFallback _ _ xs -> concatMap kentenIn xs
      Outlined _ xs -> concatMap kentenIn xs
      Link _ _ xs -> concatMap kentenIn xs
      Resolved _ _ _ xs -> concatMap kentenIn xs
      Distribute _ _ xs -> concatMap kentenIn xs
      Boxed _ _ xs -> concatMap kentenIn xs
      _ -> []

-- | Inline lists used by ordinary layout checks, including figure and table captions.
blockInlineLists :: Block -> [[Inline]]
blockInlineLists = blockInlineListsWith (const []) (const [])

-- | Include code captions when collecting note sites.
blockInlineListsWithCodeCaptions :: Block -> [[Inline]]
blockInlineListsWithCodeCaptions = blockInlineListsWith (const []) (maybe [] pure . codeCaption)

{- | Include code captions, and the short titles that are in the table of
contents and the running heads alone (root ADR 0791), when collecting font
requests.
-}
blockFontInlineLists :: Block -> [[Inline]]
blockFontInlineLists = blockInlineListsWith (maybe [] pure . haTocTitle) (maybe [] pure . codeCaption)

blockInlineListsWith :: (HeadingAttrs -> [[Inline]]) -> (Code -> [[Inline]]) -> Block -> [[Inline]]
blockInlineListsWith titleInlines codeInlines = go
  where
    go (Block _ _ _ body) = case body of
      Paragraph _ is -> [is]
      Heading _ a is -> titleInlines a <> [is]
      BulletList items -> concatMap (concatMap go . itemBlocks) items
      OrderedList items -> concatMap (concatMap go . itemBlocks) items
      DefList gs -> concat [dgTerms g <> concatMap (concatMap go) (dgDefs g) | g <- gs]
      TableBlock t -> maybe [] pure (tableCaption t) <> tableHeader t <> concat (tableRows t)
      FigureBlock fig -> concatMap go (figCaption fig)
      CodeBlock code -> codeInlines code
      FrameBlock _ held -> concatMap go held
      QuoteBlock held -> concatMap go held
      TocBlock _ held -> concatMap go held
      _ -> []

{- | The look inside an inline element (golem-driver ADR 0004, docs/adr ADR
0005): a character style's role on the sides the role has, synthetic bold
and slant on the sides it does not have (on both without a role), its
size and colour; and colour. The inner setting wins; the rest is
inherited.
-}
restyle :: Style -> Look -> Inline -> Look
restyle style lk = \case
  OpenTypeFeatures _ features _ _ -> lk {lkInlineFeatures = lkInlineFeatures lk <> features}
  FontAxes _ name axes _ -> lk {lkAxisSettings = lkAxisSettings lk <> [AxisSetting name axes]}
  Outlined at _ -> lk {lkOutline = lkOutline lk <|> Just at}
  {- a unit (root ADR 0602): its role, or the body role, for both scripts,
  each side falling back to the other; advances and kerning only -}
  InlineUnit _ a _ ->
    let role = fromMaybe (bodyRole style) (unitFont a)
     in lk {lkFace = role, lkLatinFace = role, lkLatinSynthetic = lkSynthetic lk, lkTracking = 0}
  FontFallback _ roles _ ->
    fromMaybe lk $ do
      embedding <- stFontEmbeddingSelection style
      (_, _, candidate) <- find (\(target, _, _) -> target == fesTarget embedding) roles
      pure
        lk
          { lkEmbeddingScope = Just (Map.fromList [((role, side), selected) | ((role, name, side), selected) <- Map.toAscList (fesScopeRoles embedding), name == candidate])
          }
  {- the tag of what an import could not convert (root ADR 0834): the
  characters around it in white on black, its command and its source
  broken as a URL -}
  CharStyle _ name _
    | name == unconvertedStyle -> lk {lkColor = Just unconvertedInk, lkBackground = Just unconvertedGround}
    | name == unconvertedSourceStyle -> lk {lkUrl = True}
  CharStyle _ name _ -> case charStyle style name of
    Just cs ->
      let fr = csFont cs >>= (`Map.lookup` stFonts style)
          -- the sides the role sets; without a role (or one not loaded), neither
          (hasJa, hasLatin) = case (csFont cs, fr) of
            (Just _, Just r) -> (isJust (frJa r), isJust (frLatin r))
            (Just _, Nothing) -> (True, True)
            (Nothing, _) -> (False, False)
          role = fromMaybe (lkFace lk) (csFont cs)
          size = maybe (lkSize lk) (dimToSp (lkSize lk)) (csSize cs)
          side covered setting old = case setting of
            Just True -> not covered
            Just False -> False
            Nothing -> old
          synth covered s =
            Synthetic
              { synBold = side covered (csSyntheticBold cs) (synBold s),
                synSlant = side covered (csSyntheticItalic cs) (synSlant s)
              }
       in lk
            { lkFace = if hasJa then role else lkFace lk,
              lkLatinFace = if hasLatin then role else lkLatinFace lk,
              lkSize = size,
              lkSynthetic = synth hasJa (lkSynthetic lk),
              lkLatinSynthetic = synth hasLatin (lkLatinSynthetic lk),
              lkColor = csColor cs <|> lkColor lk,
              -- kerning, tracking, proportional metrics and baseline shift (docs/adr/0020)
              -- code: no kerning (golem-driver ADR 0017)
              lkKerning = if code then L.KernNone else maybe (lkKerning lk) lookKerning (csKerning cs),
              lkTracking = fromMaybe (lkTracking lk) (csTracking cs),
              lkProportional = fromMaybe (lkProportional lk) (csProportional cs),
              lkBaselineShift = maybe (lkBaselineShift lk) (dimToSp size) (csBaselineShift cs),
              -- code breaks at spaces and after a slash (golem-driver ADR 0017)
              lkCode = lkCode lk || code,
              -- the background and the padding of inline code; zw is the size of the style (golem-driver ADR 0029)
              lkBackground = if code then charStyleBackground style name else lkBackground lk,
              lkPadding = if code then maybe 0 (max 0 . dimToSp size) (csPadding cs) else lkPadding lk,
              -- the wrap mark of inline code (golem-layout ADR 0034)
              lkWrapMark = if code then fromMaybe "" (csWrapMark cs) else lkWrapMark lk,
              -- a URL breaks as code, after the last slash of a run (golem-doc ADR 0005)
              lkUrl = lkUrl lk || isUrlCharStyle style name,
              -- the features of the style after those of the look around it (docs/adr/0268)
              lkFeatures = normalTexts (lkFeatures lk <> normalFeatureTexts (csFeatures cs)),
              {- the position, an attribute; the size of the style is the nominal
              one, position aside (docs/adr/0269) -}
              lkPosition = fromMaybe (lkPosition lk) (csPosition cs),
              lkNominalSize = size,
              -- the lines the style writes have it as their basis (docs/adr/0270)
              lkUnderline = decoration (csUnderline cs) (lkUnderline lk),
              lkStrikethrough = decoration (csStrikethrough cs) (lkStrikethrough lk),
              -- a range that does not break: true in one of the styles around is true (docs/adr ADR 0272)
              lkNoBreak = lkNoBreak lk || csNoBreak cs == Just True,
              -- the glyphs of JLReq's punctuation, an attribute (docs/adr/0302)
              lkFullWidthPunctuation = maybe (lkFullWidthPunctuation lk) (== PunctuationFullWidth) (csPunctuationWidth cs)
            }
      where
        code = isCodeCharStyle style name
        {- an underline or a strikethrough written: its weight, offset and
        lengths at the size of the style, its colour or that of the
        characters, and the baseline shift of the style; false is none;
        not written, that of the look around -}
        decoration written outer = case written of
          Nothing -> outer
          Just Nothing -> Nothing
          Just (Just d) ->
            let size = maybe (lkSize lk) (dimToSp (lkSize lk)) (csSize cs)
                (w, st) = decorationStyle size d
             in Just
                  L.Decoration
                    { L.decWeight = w,
                      L.decOffset = dimToSp size (dsOffset d),
                      L.decStyle = st,
                      L.decColor = dsColor d <|> csColor cs <|> lkColor lk,
                      L.decSize = size,
                      L.decShift = maybe (lkBaselineShift lk) (dimToSp size) (csBaselineShift cs),
                      L.decSideLeft = dsSide d == "left"
                    }
    Nothing -> lk
  Color _ sw _ -> lk {lkColor = Just sw}
  -- a link inside a link: the outer link alone (docs/adr/0267)
  _ | isJust (lkLink lk) -> lk
  -- the boxes of a link know its target, which the line breaking does not read (docs/adr ADR 0182)
  Link _ u _ -> lk {lkLink = Just (L.LinkUri u)}
  {- a reference is a link to its target (docs/adr/0267): [ref-number] and
  [ref-title] resolved and [ref-page] to the block of the label, the page
  number of the index (a resolved page reference to the place of a mark) to
  the line of the mark, the mark of a note to its body, by the span of the
  note; its place among the notes of its span is given by the composition -}
  Resolved sp RefPage _ _ -> lk {lkLink = Just (L.LinkTo (L.DestIndexMark sp))}
  Resolved _ _ l _ -> lk {lkLink = Just (L.LinkTo (L.DestLabel l))}
  Ref _ RefPage l -> lk {lkLink = Just (L.LinkTo (L.DestLabel l))}
  Note sp _ _ _ -> lk {lkLink = Just (L.LinkTo (L.DestNote (L.NoteId sp 0)))}
  -- the mark of an endnote to its body in the list (root ADR 0412)
  Endnote sp _ _ _ -> lk {lkLink = Just (L.LinkTo (L.DestNote (L.NoteId sp 0)))}
  _ -> lk

{- | The size source inside an inline element (golem-cli ADR 0008), as
'restyle' is the look inside it: a character style that writes a size
(itself or through based-on) decides the size of its characters.
-}
restyleSource :: Style -> SizeSource -> Inline -> SizeSource
restyleSource style src = \case
  CharStyle _ name _ | Just n <- charSizeSource style name -> SourceCharacterStyle n
  _ -> src

-- | The boxes of a line with a source (golem-cli ADR 0008).
withBoxSource :: BoxSource -> Line -> Line
withBoxSource src l = l {lineItems = map one (lineItems l)}
  where
    one = \case
      Box w c -> Box w c {bcSource = src}
      x -> x

-- | The span of the marker of a note.
noteIdSpan :: NoteId -> SrcSpan
noteIdSpan (NoteId sp _) = sp

-- | The kerning method of style.toml in a look; optical is rejected before layout (docs/adr/0020).
lookKerning :: Kerning -> L.Kerning
lookKerning = \case
  KernJapaneseEqualWidth -> L.KernJapaneseEqualWidth
  KernNone -> L.KernNone
  _ -> L.KernMetrics

{- | A look with the kerning, tracking, proportional metrics and baseline
shift of a resolved paragraph style (docs/adr/0020); zw is the size of the look.
-}
withFeatures :: Maybe ParaStyleDef -> Look -> Look
withFeatures d lk =
  lk
    { lkKerning = maybe (lkKerning lk) lookKerning (d >>= psKerning),
      lkTracking = fromMaybe (lkTracking lk) (d >>= psTracking),
      lkProportional = fromMaybe (lkProportional lk) (d >>= psProportional),
      lkBaselineShift = maybe (lkBaselineShift lk) (dimToSp (lkSize lk)) (d >>= psBaselineShift),
      -- the features of the paragraph style through based-on (docs/adr/0268)
      lkFeatures = normalTexts (lkFeatures lk <> maybe [] (normalFeatureTexts . psFeatures) d),
      -- the glyphs of JLReq's punctuation (docs/adr/0302)
      lkFullWidthPunctuation = maybe (lkFullWidthPunctuation lk) (== PunctuationFullWidth) (d >>= psPunctuationWidth)
    }

{- | A list of features in the normal form with the last value of each tag
kept (docs/adr/0268); a text not of the four forms is left out.
-}
normalTexts :: [Text] -> [Text]
normalTexts = map featureText . normalFeatures . mapMaybe parseFeature

{- | How a character of a look is shaped (docs/adr/0020): in its role, in
vertical text when it is Japanese in a vertical paragraph (Latin is turned
and shaped horizontally), with the features of the look (the paragraph
style's and the character styles', docs/adr/0268) and then those of the
kerning method and the proportional metrics after the role's. Japanese
punctuation that JLReq spaces keeps its full width (docs/adr ADR 0053):
palt and vpal are not added to it, and -palt and -vpal after the role's
features turn off a palt or vpal of the role; halt, vhal, chws and vchw
that the role or the look turns on are turned off for it (docs/adr/0268);
fwid is added to it unless punctuation-width is font or the role or the
look writes a width feature (docs/adr/0302).
The first argument gives the features of a role.
-}
shapingOf :: (Text -> [Text]) -> Bool -> Look -> Char -> Shaping
shapingOf = shapingWith (const False)

{- | How a character of a look is shaped with the loaded fonts: as
'shapingOf' with the features of the roles, except that in a role whose
punctuation-proportional is true palt and vpal stay on JLReq's punctuation,
and fwid is not added to it when the palt (horizontal) or vpal (vertical)
of its direction is on, unless its kerning is japanese-equal-width
(docs/adr ADR 0378). Measuring and drawing both shape with it.
-}
shapingForFonts :: LoadedFonts -> Bool -> Look -> Char -> Shaping
shapingForFonts fonts = shapingWith (lfPunctuationProportional fonts) (lfRoleFeatures fonts)

-- | Match Unicode font rules in the same role that will shape the cluster.
unicodeFontMatcher :: LoadedFonts -> Maybe (Look -> Text -> Bool)
unicodeFontMatcher fonts =
  (\matches look t -> maybe False (\(c, _) -> matches (shRole (shapingForFonts fonts False look c)) t) (T.uncons t))
    <$> lfUnicodeFont fonts

-- | Features of the styles followed by the outer-to-inner inline overrides.
lookFeatures :: Look -> [Text]
lookFeatures lk = normalTexts (lkFeatures lk <> map snd (lkInlineFeatures lk))

-- | 'shapingOf' with whether a role lets palt and vpal on JLReq's punctuation (docs/adr ADR 0378).
shapingWith :: (Text -> Bool) -> (Text -> [Text]) -> Bool -> Look -> Char -> Shaping
shapingWith allowed roleFeatures vertical lk c =
  let cls = lookClass lk c
   in shapingBy allowed roleFeatures vertical lk (latinIn lk c) (isLatinClass cls || (inLatinSpan lk && isDualCharacter c)) (punctSpace cls /= (0, 0))

-- | Whether the characters of both scripts are Latin in a look: in a Latin span (docs/adr ADR 0187), and in a Latin word outside a span (root ADR 0628).
inLatinSpan :: Look -> Bool
inLatinSpan lk = maybe False (not . spanIsJapanese) (lkLang lk) || lkLatinWord lk

{- | The advances of the characters of a look. What the shaping takes from a
character is three answers (whether it is set in the Latin face, whether it
is a Latin character, whether it is spaced punctuation), so a look has at
most eight shapings, each made when it first comes up.
-}
advancesOf :: LoadedFonts -> Bool -> Look -> Char -> Rational
advancesOf fonts vertical lk =
  let bit b n = if b then n else 0 :: Int
      byAnswers = V.fromList [lfAdvance fonts (shapingBy (lfPunctuationProportional fonts) (lfRoleFeatures fonts) vertical lk latin latinCharacter spaced) | latin <- [False, True], latinCharacter <- [False, True], spaced <- [False, True]]
      latinSpan = inLatinSpan lk
   in \c ->
        let cls = lookClass lk c
            west = isLatinClass cls
            dual = (latinSpan || lkLatinWord lk) && isDualCharacter c
            i = bit (west || (lkLatinWord lk && dual)) 4 + bit (west || (latinSpan && dual)) 2 + bit (punctSpace cls /= (0, 0)) 1
         in (byAnswers `V.unsafeIndex` i) c

shapingBy :: (Text -> Bool) -> (Text -> [Text]) -> Bool -> Look -> Bool -> Bool -> Bool -> Shaping
shapingBy allowed roleFeatures vertical lk latinHere latinCharacter spaced
  | Just (CidRequest _ (_, role) _) <- lkInlineGlyph lk = scoped (effectiveRole role latinCharacter) vertical [] latinSpan
  | latinHere = scoped latinFace False (normalTexts (lookFeatures lk <> script <> ["-kern" | lkKerning lk == L.KernNone])) latinSpan
  | otherwise = scoped jaFace vertical (normalTexts (lookFeatures lk <> script <> extra <> narrowed <> widened)) latinSpan
  where
    effectiveRole role side = fromMaybe role (lkEmbeddingScope lk >>= Map.lookup (role, side))
    jaFace = effectiveRole (lkFace lk) latinCharacter
    latinFace = effectiveRole (lkLatinFace lk) True
    scoped role dir features dual
      | null (lkAxisSettings lk), Nothing <- lkInlineGlyph lk = Shaping role dir features dual
      | otherwise = ScopedShaping role dir features dual (lkAxisSettings lk) (lkInlineGlyph lk)
    -- a range of superscript or subscript in the glyphs of the font (docs/adr/0269)
    script
      | lkScriptGlyphs lk = case lkPosition lk of
          PositionSuperscript -> ["sups"]
          PositionSubscript -> ["subs"]
          PositionNormal -> []
      | otherwise = []
    -- the features that narrow punctuation, turned off where they are on (docs/adr/0268)
    narrowed
      | spaced = ["-" <> t | t <- ["halt", "vhal", "chws", "vchw"], on t]
      | otherwise = []
    written = mapMaybe parseFeature (roleFeatures jaFace <> lookFeatures lk)
    on t = maybe False (/= 0) (lookup t (reverse written))
    -- the full-width glyph, unless a width feature is written (docs/adr/0302)
    widened
      | spaced && lkFullWidthPunctuation lk && not (permitted && (on directionTag || lkProportional lk)) && not (any ((`elem` ["fwid", "hwid", "pwid", "twid", "qwid"]) . fst) written) = ["fwid"]
      | otherwise = []
    -- the characters of both scripts in a Latin span are Latin (docs/adr ADR 0187), and in a Latin word outside a span (root ADR 0628)
    latinSpan = inLatinSpan lk
    directionTag = if vertical then "vpal" else "palt"
    permitted = allowed jaFace && lkKerning lk /= L.KernJapaneseEqualWidth
    proportional
      | spaced && not permitted = ["-palt", "-vpal"]
      | otherwise = [if vertical then "vpal" else "palt" | lkProportional lk]
    extra = case lkKerning lk of
      L.KernJapaneseEqualWidth -> ["-kern", "-vkrn", "-palt", "-vpal"]
      L.KernNone -> ["-kern", "-vkrn"] <> proportional
      L.KernMetrics -> proportional

{- | How far before the start of its box the glyph of JLReq's punctuation
is drawn: the space before it, or for a glyph narrower than full width,
less where it starts inside its box (docs/adr/0302).
-}
punctuationPre :: LoadedFonts -> Bool -> Look -> Char -> Sp
punctuationPre fonts vertical look ch =
  let size = lkSize look
      cls = lookClass look ch
      a = zwToSp size (lfAdvance fonts (shapingForFonts fonts vertical look ch) ch)
   in maybe (zwToSp size (fst (punctSpace cls))) (negate . snd) (narrowPunctuation cls size a)

-- | The slant of synthetic italic: 1/5, about 11.3 degrees (golem-driver ADR 0004).
syntheticSlant :: Rational
syntheticSlant = 1 / 5

-- | The outline stroke of synthetic bold for Japanese: 1/80 of the size (golem-driver ADR 0012).
syntheticStrokeJa :: Rational
syntheticStrokeJa = 1 / 80

-- | The outline stroke of synthetic bold for Latin: 1/60 of the size.
syntheticStrokeLatin :: Rational
syntheticStrokeLatin = 1 / 60

-- | The stroke of a size, rounded down to whole sp.
syntheticStroke :: Rational -> Sp -> Sp
syntheticStroke r size = Sp (floor (toRational (unSp size) * r))

-- | The synthetic bold and slant of a side of a look, Latin or Japanese.
syntheticOf :: Look -> Bool -> Synthetic
syntheticOf look latin = if latin then lkLatinSynthetic look else lkSynthetic look

{- | The tracking of a look after a cluster of @ characters, for each of
its characters, as the boxes count it (docs/adr/0020).
-}
lookTracking :: Look -> Int -> Sp
lookTracking look n = Sp (round (fromIntegral n * unSp (fromIntegral (lkTracking look) * lkSize look) % 1000))

{- | The gap after each glyph of a shaped run and its cluster's end index,
sharing a single 'IntSet' of cluster starts (docs/adr/0020, root ADR 0762).
-}
trackingAfter :: (Int -> Sp) -> Int -> [Shaped] -> [(Sp, Int)]
trackingAfter gapOf len shaped =
  let starts = map shCluster shaped
      clusterStarts = IntSet.fromList starts
      nextCluster c = fromMaybe len (IntSet.lookupGT c clusterStarts)
      nexts = drop 1 starts <> [len]
   in zipWith (\c next -> let n = nextCluster c in (if c /= next then gapOf (n - c) else 0, n)) starts nexts

{- | The role and size of the headings of a level (golem-driver ADR 0003):
the size of the book's language by default (golem-driver ADR 0032).
-}
headingFace :: Text -> Style -> PageGeometry -> Int -> (Text, Sp)
headingFace lang style geom level =
  let hs = Map.lookup level (stHeadings style)
   in faceFor style geom (hs >>= hsFont) (Just (fromMaybe (fst (headingDefaults lang level)) (hs >>= hsSize)))

{- | The least grid lines the headings of a level take: @lines@ of
style.toml, or the default of the book's language cut to the grid lines
of a page (golem-driver ADR 0032).
-}
headingLines :: Text -> Style -> Int -> Int -> Int
headingLines lang style capacity level =
  maybe (min capacity (snd (headingDefaults lang level))) fromIntegral (Map.lookup level (stHeadings style) >>= hsLines)

{- | The default size and least grid lines of a heading by the book's
language and the level (golem-driver ADR 0032): a book whose language
has primary language subtag ja takes fewer lines, its pitch being farther from its size.
-}
headingDefaults :: Text -> Int -> (Dim, Int)
headingDefaults lang level = case level of
  1 -> (Zw (3 % 2), if ja then 5 else 6)
  2 -> (Zw (5 % 4), if ja then 3 else 4)
  3 -> (Zw 1, 2)
  _ -> (Zw 1, 1)
  where
    ja = spanIsJapanese lang

{- | The role and size of a font role and a size of style.toml: the body
role and the size of the grid when they are not given (golem-driver ADR
0010).
-}
faceFor :: Style -> PageGeometry -> Maybe Text -> Maybe Dim -> (Text, Sp)
faceFor style geom font size =
  (fromMaybe (bodyRole style) font, maybe (pgFontSize geom) (dimToSp (pgFontSize geom)) size)

-- | The role and size of a paragraph style (golem-driver ADR 0010): of captions, sidenotes and paragraphs.
paraFace :: Style -> PageGeometry -> Text -> (Text, Sp)
paraFace style geom name =
  let d = paraStyle style (Just name)
   in faceFor style geom (d >>= psFont) (d >>= psSize)

-- | The file name of the PDF, from the book's identifier.
pdfFileName :: Text -> FilePath
pdfFileName bookId =
  let clean = T.map (\c -> if isAscii c && isAlphaNum c then c else '-') bookId
   in T.unpack (T.dropAround (== '-') clean) <> ".pdf"

-- | The centre of the em box of the Japanese characters of a look above the baseline, in em (golem-driver ADR 0033).
emBoxCentralOf :: LoadedFonts -> Look -> Rational
emBoxCentralOf fonts look = lfEmBoxCentral fonts (maybe 0 shFace (listToMaybe (lfShape fonts (Shaping (lkFace look) False [] False) "漢")))

figureTikzHasMath :: FigureSource -> Bool
figureTikzHasMath = \case
  FigureFile _ -> False
  FigureTikz body _ -> tikzHasMath (map locText body)

-- | Whether the lines of a picture of TikZ have math in a node or a label, which needs @[fonts.math]@ (root ADR 0692).
tikzHasMath :: [Text] -> Bool
tikzHasMath body =
  let src = T.intercalate "\n" body
   in T.isInfixOf "\\begin{tikzcd}" src || hasInlineDollar src
  where
    hasInlineDollar t = case T.breakOn "$" t of
      (before, rest)
        | T.null rest -> False
        | T.isSuffixOf "(" (T.dropWhileEnd (== ' ') before) -> hasInlineDollar (T.drop 1 rest)
        | otherwise ->
            let after = T.drop 1 rest
             in case T.breakOn "$" after of
                  (_, r2) -> not (T.null r2)
