{-# LANGUAGE ScopedTypeVariables #-}

-- | manifest.toml (golem-project ADR 0001, specifications.md).
module Golem.Project.Manifest
  ( Manifest (..),
    Metadata (..),
    Creator (..),
    Role (..),
    roleWord,
    marcRelator,
    inMetadata,
    runningMetadata,
    Printing (..),
    ChapterEntry (..),
    PageNumbering (..),
    sameNumbering,
    chapterNumberings,
    chapterBodyFrames,
    SourceEdit (..),
    Targets (..),
    WebFonts (..),
    webFontsValues,
    embedsFonts,
    PdfAPart (..),
    PdfUaPart (..),
    ColorGlyphs (..),
    RubySpeech (..),
    rubySpeechFor,
    FinishingOutput (..),
    PlateTints (..),
    PdfVersionSetting (..),
    PdfVersion (..),
    pdfVersionFor,
    PdfOutputName,
    pdfOutputName,
    pdfOutputNameText,
    PdfBase (..),
    PdfOutput (..),
    ResolvedPdfOutput (..),
    resolvePdfOutput,
    manifestForPdfId,
    manifestWithoutProduction,
    styleWithoutDie,
    TextVariant (..),
    PluginDecl (..),
    PluginSource (..),
    FilterDecl (..),
    BookFilterDecl (..),
    FilterSource (..),
    ProjectVar (..),
    parseManifest,
    manifestValueSpan,
    chapterSites,
    ValuePath (..),
    manifestPathSpan,
    manifestValueAt,
    manifestChoiceValues,
    chapterFiles,
    applyEdits,
    decodeStrict,
    decodeStrictBy,
    decodeStrictWith,
    decodeStrictTableWith,
    decodeStrictWithReasons,
    failAtCode,
    FailureCause (..),
    failAtCause,
    withCause,
    codedMessage,
    messageCode,
    schemaCauseCode,
    withCode,
    naturalOf,
    naturalIntOf,
    maxNaturalInt,
    readTomlTable,
    positionSpan,
  )
where

import Control.Applicative ((<|>))
import Control.DeepSeq (NFData)
import Control.Monad (join, unless, when, zipWithM, zipWithM_)
import Data.ByteString qualified as BS
import Data.ByteString.Char8 qualified as BC
import Data.Char (isAsciiLower, isAsciiUpper, isDigit, isSpace)
import Data.Int (Int32)
import Data.List (inits, isPrefixOf, sortOn)
import Data.List.NonEmpty qualified as NonEmpty
import Data.Map.Strict (Map)
import Data.Map.Strict qualified as Map
import Data.Maybe (catMaybes, fromMaybe, isJust, mapMaybe)
import Data.Set (Set)
import Data.Set qualified as Set
import Data.Text (Text)
import Data.Text qualified as T
import Data.Text.Encoding qualified as TE
import Data.Time.Calendar (Day)
import Data.Word (Word8)
import GHC.Generics (Generic)
import Golem.Numerals.Notation (Notation, notationName, notationNamed, notations)
import Golem.Parser.SourceSettings
import Golem.Project.Paper (Paper (..), PaperWeight (..), decimalLimits, exactDecimal)
import Golem.Project.Paths (normalizeRelative, pathErrorMessage)
import Golem.Project.Production (Edges (..), Insert (..), InsertKind (..), InsertPosition (..), Method (..), Production (..), edgeFinishWords, edgeSideWords, insertKindWords, methodWords)
import Golem.Project.TomlMessage (pathText, schemaMessage, semanticMessage, syntaxMessage)
import Golem.Project.TomlSchema (Node, unknownKeys)
import Golem.Syntax
import Golem.Syntax.LanguageTag (isLanguageTag)
import Golem.Syntax.SameKey (SameKey)
import Numeric.Natural (Natural)
import Toml qualified
import Toml.Schema
import Toml.Schema.FromValue (typeError)
import Toml.Schema.Matcher (inIndex, inKey)
import Toml.Semantics
  ( SemanticError (..),
    semantics,
    valueAnn,
  )
import Toml.Syntax (Located (..), Position (..), parseRawToml)
import Toml.Syntax qualified as Raw
import Toml.Syntax.Lexer qualified as Lexer
import Toml.Syntax.Position (startPos)
import Prelude hiding (fail)

data Manifest = Manifest
  { manifestMetadata :: !Metadata,
    manifestChapters :: ![ChapterEntry],
    manifestTargets :: !Targets,
    -- | Whether standalone builds check their output fonts with ktav (root ADR 0592).
    manifestCheckFontLicenses :: !Bool,
    manifestPdfOutputs :: !(Map PdfOutputName PdfOutput),
    -- | [production]: how the book is bound (root ADR 0842)
    manifestProduction :: !(Maybe Production),
    manifestPlugins :: !(Map Text PluginDecl),
    manifestFilters :: ![FilterDecl],
    -- | the book filters of [[book-filters]], in order (root ADR 0610)
    manifestBookFilters :: ![BookFilterDecl],
    manifestBibliography :: ![FilePath],
    -- | the [source] table (docs/adr ADR 0013)
    manifestSource :: !SourceSettings,
    -- | whether [source] writes paragraph-separator; without it G03120 (docs/adr/0193)
    manifestParagraphSeparatorWritten :: !Bool,
    -- | [diagnostics] silence-notices: codes of notices not shown (golem-syntax ADR 0002)
    manifestSilencedNotices :: !(Set DiagnosticCode),
    -- | [diagnostics] silence-info: codes of infos not shown, even with --verbose (docs/adr 0104)
    manifestSilencedInfo :: !(Set DiagnosticCode),
    {- | [functions.requires] file: the files the functions may read, as
    written, relative to the root; Nothing without the key (docs/adr/0161)
    -} manifestRequiredFiles :: !(Maybe [FilePath]),
    -- | [vars]: the variables of the whole project, read through the namespace vars (docs/adr/0185)
    manifestVars :: !(Map Text ProjectVar)
  }
  deriving stock (Eq, Show, Generic)
  deriving anyclass (NFData)

data Metadata = Metadata
  { mdId :: !Text,
    mdTitle :: !Text,
    mdTitleReading :: !(Maybe Text),
    mdLanguage :: !Text,
    mdDate :: !Day,
    mdEdition :: !(Maybe Text),
    mdPublisher :: !(Maybe Text),
    mdCreators :: ![Creator],
    -- | the publisher person of the colophon, not in the metadata of the outputs (docs/adr ADR 0033)
    mdPublisherPerson :: !(Maybe Text),
    -- | the secondary contributors (docs/adr ADR 0033)
    mdContributors :: ![Creator],
    -- | the history of editions and printings, the last the current one (docs/adr ADR 0033)
    mdPrintings :: ![Printing]
  }
  deriving stock (Eq, Show, Generic)
  deriving anyclass (NFData)

{- | The text of the keys of [metadata] a running head can show
(golem-driver ADR 0022): the keys of @meta@ but creators, an array.
-}
runningMetadata :: Metadata -> Map Text Text
runningMetadata md =
  Map.fromList $
    [ ("id", mdId md),
      ("title", mdTitle md),
      ("language", mdLanguage md),
      ("date", T.pack (show (mdDate md)))
    ]
      <> [("title_reading", r) | Just r <- [mdTitleReading md]]
      <> [("edition", e) | Just e <- [mdEdition md]]
      <> [("publisher", p) | Just p <- [mdPublisher md]]

-- | A creator or a contributor (docs/adr ADR 0033).
data Creator = Creator
  { crName :: !Text,
    crReading :: !(Maybe Text),
    crRole :: !Role
  }
  deriving stock (Eq, Show, Generic)
  deriving anyclass (NFData)

-- | The roles of creators and contributors, a closed vocabulary (docs/adr ADR 0033).
data Role
  = Author
  | Translator
  | Editor
  | Illustrator
  | BookDesigner
  | CoverDesigner
  | Typesetter
  | Printer
  | Binder
  deriving stock (Eq, Ord, Show, Enum, Bounded, Generic)
  deriving anyclass (NFData)

-- | The word of a role that manifest.toml takes.
roleWord :: Role -> Text
roleWord = \case
  Author -> "author"
  Translator -> "translator"
  Editor -> "editor"
  Illustrator -> "illustrator"
  BookDesigner -> "book-designer"
  CoverDesigner -> "cover-designer"
  Typesetter -> "typesetter"
  Printer -> "printer"
  Binder -> "binder"

-- | The MARC relator code of a role, for the outputs that need it.
marcRelator :: Role -> Text
marcRelator = \case
  Author -> "aut"
  Translator -> "trl"
  Editor -> "edt"
  Illustrator -> "ill"
  BookDesigner -> "bkd"
  CoverDesigner -> "cov"
  Typesetter -> "cmt"
  Printer -> "prt"
  Binder -> "bnd"

-- | Whether a role is written in the metadata of EPUB and XMP: not the printer and the binder.
inMetadata :: Role -> Bool
inMetadata = \case
  Printer -> False
  Binder -> False
  _ -> True

-- | One edition and printing and its date (docs/adr ADR 0033).
data Printing = Printing
  { prEdition :: !Natural,
    prNumber :: !Natural,
    prDate :: !Day
  }
  deriving stock (Eq, Show, Generic)
  deriving anyclass (NFData)

{- | path, master page, the [source] keys of the entry in order, the
section it starts (docs/adr/0260), and the frame its pages take the body
in (root ADR 0530)
-}
data ChapterEntry
  = ChapterFile !FilePath !(Maybe Text) ![SourceEdit] !(Maybe PageNumbering) !(Maybe Text)
  | ChapterGroup ![ChapterEntry]
  deriving stock (Eq, Show, Generic)
  deriving anyclass (NFData)

{- | The page-numbering of a chapter entry (docs/adr/0260): the section
the file starts. Its notation is Nothing without a style and for arabic,
a number of no notation; its start is Nothing to count on from the page
before. The spans are of the value of page-numbering and of its style
(that of page-numbering without one), where G07109 and G07110 point.
-}
data PageNumbering = PageNumbering
  { pnNotation :: !(Maybe Notation),
    pnStart :: !(Maybe Integer),
    pnSpan :: !SrcSpan,
    pnStyleSpan :: !SrcSpan
  }
  deriving stock (Eq, Show, Generic)
  deriving anyclass (NFData)

-- | Whether two page-numbering are the same, wherever they are written (G03123).
sameNumbering :: Maybe PageNumbering -> Maybe PageNumbering -> Bool
sameNumbering a b = fmap key a == fmap key b
  where
    key n = (fmap notationName (pnNotation n), pnStart n)

-- | The page-numbering of the chapter files, in the order of 'chapterFiles' (docs/adr/0260).
chapterNumberings :: [ChapterEntry] -> [Maybe PageNumbering]
chapterNumberings = concatMap go
  where
    go (ChapterFile _ _ _ n _) = [n]
    go (ChapterGroup es) = concatMap go es

-- | The body-frame of the chapter files, in the order of 'chapterFiles' (root ADR 0530).
chapterBodyFrames :: [ChapterEntry] -> [Maybe Text]
chapterBodyFrames = concatMap go
  where
    go (ChapterFile _ _ _ _ f) = [f]
    go (ChapterGroup es) = concatMap go es

{- | A [source] key written in a chapter entry (docs/adr ADR 0013): the
key and the value as written, and how it changes the settings.
-}
data SourceEdit = SourceEdit
  { seKey :: !Text,
    seValue :: !Text,
    seApply :: SourceSettings -> SourceSettings
  }
  deriving stock (Generic)
  -- 'seApply' is evaluated no further than to a function: what it makes is in the settings of each file (root ADR 0801)
  deriving anyclass (NFData)

instance Eq SourceEdit where
  a == b = (seKey a, seValue a) == (seKey b, seValue b)

instance Show SourceEdit where
  show e = "SourceEdit " <> show (seKey e) <> " " <> show (seValue e)

data TextVariant = TextVertical | TextHorizontal
  deriving stock (Eq, Ord, Show, Generic)
  deriving anyclass (NFData)

data Targets = Targets
  { tgPdf :: !(Maybe (Maybe Text)), -- enabled, ISBN
    tgEpub :: !(Maybe (Maybe Text)),
    tgHtml :: !Bool,
    tgText :: ![TextVariant],
    -- | [targets.markdown]: the Markdown target is declared (root ADR 0606)
    tgMarkdown :: !Bool,
    -- | [targets.pdf] pdfa: the PDF/A the PDF declares (docs/adr ADR 0183)
    tgPdfA :: !(Maybe PdfAPart),
    -- | [targets.pdf] pdfua: the PDF/UA the PDF declares (docs/adr ADR 0183)
    tgPdfUa :: !(Maybe PdfUaPart),
    -- | [targets.pdf] color-glyphs: how the PDF for print draws the colour glyphs of emoji (root ADR 0644)
    tgPdfColorGlyphs :: !ColorGlyphs,
    -- | [targets.pdf] finishing-plates and finishing-plate-tints: where the PDF for print has its plates of finishing (root ADR 0840)
    tgPdfFinishing :: !FinishingOutput,
    -- | [targets.pdf] ruby-speech as written: what of ruby the PDF gives to readers aloud (root ADR 0888)
    tgPdfRubySpeech :: !(Maybe RubySpeech),
    {- | [targets.pdf-screen]: the PDF for the screen is configured, with the
    PDF/UA it declares (root ADR 0431); it is built only when chosen
    -} tgPdfScreen :: !(Maybe (Maybe PdfUaPart)),
    -- | [targets.pdf-screen] ruby-speech as written (root ADR 0888)
    tgPdfScreenRubySpeech :: !(Maybe RubySpeech),
    tgPdfVersion :: !PdfVersionSetting,
    tgPdfScreenVersion :: !PdfVersionSetting,
    tgEpubPageMap :: !(Maybe FilePath),
    -- | [targets.html] fonts: whether HTML embeds the fonts or names generic families (docs/adr/0423)
    tgHtmlFonts :: !WebFonts,
    -- | [targets.epub] fonts (docs/adr/0423)
    tgEpubFonts :: !WebFonts
  }
  deriving stock (Eq, Show, Generic)
  deriving anyclass (NFData)

{- | How the PDF for print draws the colour glyphs of emoji (root ADR 0644):
in their sRGB colours and soft masks (the default), or flattened into
process colour without transparency.
-}
data ColorGlyphs = ColorGlyphsKeep | ColorGlyphsFlatten
  deriving stock (Eq, Show, Generic)
  deriving anyclass (NFData)

-- | The values of color-glyphs in [targets.pdf] (root ADR 0644).
colorGlyphsValues :: [(Text, ColorGlyphs)]
colorGlyphsValues = [("keep", ColorGlyphsKeep), ("flatten", ColorGlyphsFlatten)]

-- | What of ruby a PDF gives to software that reads it aloud: the base alone, or the base and the reading (root ADR 0888).
data RubySpeech = SpeakRubyBase | SpeakRubyBoth
  deriving stock (Eq, Show, Generic)
  deriving anyclass (NFData)

-- | The values of ruby-speech in the tables of the PDFs (root ADR 0888).
rubySpeechValues :: [(Text, RubySpeech)]
rubySpeechValues = [("base", SpeakRubyBase), ("both", SpeakRubyBoth)]

-- | The ruby-speech of the print or screen output, with screen true (root ADR 0888).
rubySpeechFor :: Targets -> Bool -> RubySpeech
rubySpeechFor targets screen
  | screen = fromMaybe (declaredSpeech Nothing (join (tgPdfScreen targets))) (tgPdfScreenRubySpeech targets)
  | otherwise = fromMaybe (declaredSpeech (tgPdfA targets) (tgPdfUa targets)) (tgPdfRubySpeech targets)

-- | The value of an omitted ruby-speech: a PDF that declares PDF/A or PDF/UA keeps the readings in its text.
declaredSpeech :: Maybe PdfAPart -> Maybe PdfUaPart -> RubySpeech
declaredSpeech partA partUa
  | isJust partA || isJust partUa = SpeakRubyBoth
  | otherwise = SpeakRubyBase

-- | The plates of finishing in the PDF for print, or each in a PDF of its own (root ADR 0840).
data FinishingOutput = FinishingInPdf | FinishingSeparate !PlateTints
  deriving stock (Eq, Show, Generic)
  deriving anyclass (NFData)

-- | The tints a plate of finishing with a PDF of its own may have: none and all of it, or any.
data PlateTints = TintsSolid | TintsAny
  deriving stock (Eq, Show, Generic)
  deriving anyclass (NFData)

-- | The values of finishing-plates in [targets.pdf], the default first (root ADR 0840).
finishingPlatesValues :: [(Text, PlateTints -> FinishingOutput)]
finishingPlatesValues = [("in-pdf", const FinishingInPdf), ("separate", FinishingSeparate)]

-- | The values of finishing-plate-tints in [targets.pdf], the default first (root ADR 0840).
plateTintsValues :: [(Text, PlateTints)]
plateTintsValues = [("solid", TintsSolid), ("any", TintsAny)]

{- | How HTML and EPUB give the fonts of the roles (docs/adr/0423): only
the generic family of each place, without the font files (the default),
or the font files embedded with @font-face.
-}
data WebFonts = WebFontsGeneric | WebFontsEmbed
  deriving stock (Eq, Show, Generic)
  deriving anyclass (NFData)

-- | The values of fonts in [targets.html] and [targets.epub] (docs/adr/0423).
webFontsValues :: [(Text, WebFonts)]
webFontsValues = [("generic", WebFontsGeneric), ("embed", WebFontsEmbed)]

{- | Whether the targets built embed the fonts (root ADR 0448): HTML,
when it is built and its fonts are embed, or EPUB, when it is built and
its fonts are embed. The second argument is whether HTML is built, the
third whether EPUB is.
-}
embedsFonts :: Targets -> Bool -> Bool -> Bool
embedsFonts t html epub = (html && tgHtmlFonts t == WebFontsEmbed) || (epub && tgEpubFonts t == WebFontsEmbed)

-- | The parts and levels of PDF/A a book can declare: pdfa = "2a" (docs/adr ADR 0183).
data PdfAPart = PdfA2a
  deriving stock (Eq, Show, Generic)
  deriving anyclass (NFData)

-- | The parts of PDF/UA a book can declare: pdfua = "1" (docs/adr ADR 0183).
data PdfUaPart = PdfUa1
  deriving stock (Eq, Show, Generic)
  deriving anyclass (NFData)

-- | The version choice written in a PDF target (root ADR 0686).
data PdfVersionSetting = Default | SelectPdf20
  deriving stock (Eq, Show, Generic)
  deriving anyclass (NFData)

-- | The version resolved for a selected output target (root ADR 0686).
data PdfVersion = Pdf16 | Pdf17 | Pdf20
  deriving stock (Eq, Show)

-- | Resolve the version of the print or screen output, with screen true.
pdfVersionFor :: Targets -> Bool -> PdfVersion
pdfVersionFor targets screen = case (screen, tgPdfVersion targets, tgPdfScreenVersion targets) of
  (False, Default, _) -> Pdf16
  (True, _, Default) -> Pdf17
  _ -> Pdf20

-- | A directory component shared by the manifest and the target selector.
newtype PdfOutputName = PdfOutputName {pdfOutputNameText :: Text}
  deriving stock (Eq, Ord, Show, Generic)
  deriving anyclass (NFData, SameKey)

pdfOutputName :: Text -> Maybe PdfOutputName
pdfOutputName name = case T.uncons name of
  Just (first, rest)
    | isAsciiLower first,
      T.all (\c -> isAsciiLower c || isDigit c || c == '-') rest,
      name `notElem` reserved ->
        Just (PdfOutputName name)
  _ -> Nothing
  where
    reserved = ["con", "prn", "aux", "nul"] <> [prefix <> T.singleton n | prefix <- ["com", "lpt"], n <- ['1' .. '9']]

data PdfBase = PdfBasePrint | PdfBaseScreen
  deriving stock (Eq, Ord, Show, Generic)
  deriving anyclass (NFData)

-- | Omitted overrides inherit. An explicit @none@ is represented by @Just Nothing@.
data PdfOutput = PdfOutput
  { pdfOutputBase :: !PdfBase,
    pdfOutputVersion :: !(Maybe PdfVersionSetting),
    pdfOutputA :: !(Maybe (Maybe PdfAPart)),
    pdfOutputUa :: !(Maybe (Maybe PdfUaPart)),
    pdfOutputRemoveIntent :: !Bool,
    pdfOutputRubySpeech :: !(Maybe RubySpeech)
  }
  deriving stock (Eq, Show, Generic)
  deriving anyclass (NFData)

data ResolvedPdfOutput = ResolvedPdfOutput
  { resolvedPdfBase :: !PdfBase,
    resolvedPdfVersion :: !PdfVersion,
    resolvedPdfA :: !(Maybe PdfAPart),
    resolvedPdfUa :: !(Maybe PdfUaPart),
    resolvedPdfIntent :: !(Maybe FilePath),
    resolvedPdfRubySpeech :: !RubySpeech
  }
  deriving stock (Eq, Show)

-- | Resolve a named PDF independently of any other selected output.
resolvePdfOutput :: Targets -> Maybe FilePath -> PdfOutput -> Either Text ResolvedPdfOutput
resolvePdfOutput targets intent output
  | version == Pdf20 && (isJust partA || isJust partUa || isJust outputIntent) =
      Left "PDF 2.0 では PDF/A、PDF/UA、PDF/X-4 の適合宣言を選べません"
  | otherwise = Right (ResolvedPdfOutput base version partA partUa outputIntent speech)
  where
    base = pdfOutputBase output
    screen = base == PdfBaseScreen
    version = case pdfOutputVersion output of
      Nothing -> pdfVersionFor targets screen
      Just Default -> if screen then Pdf17 else Pdf16
      Just SelectPdf20 -> Pdf20
    partA = fromMaybe (if screen then Nothing else tgPdfA targets) (pdfOutputA output)
    partUa = fromMaybe (if screen then join (tgPdfScreen targets) else tgPdfUa targets) (pdfOutputUa output)
    outputIntent = if screen || pdfOutputRemoveIntent output then Nothing else intent
    -- its own value, that of its target, or the value of its declarations as resolved (root ADR 0888)
    speech = fromMaybe (declaredSpeech partA partUa) (pdfOutputRubySpeech output <|> (if screen then tgPdfScreenRubySpeech targets else tgPdfRubySpeech targets))

instance FromValue PdfOutput where
  fromValue = parseTableFromValue $ do
    base <- reqKeyOf "from" (pdfOutputChoice "from" [("pdf", PdfBasePrint), ("pdf-screen", PdfBaseScreen)])
    version <- optKeyOf "pdf-version" (pdfOutputChoice "pdf-version" [("default", Default), ("2.0", SelectPdf20)])
    partA <- optKeyOf "pdfa" (pdfOutputChoice "pdfa" (("none", Nothing) : [("2a", Just PdfA2a) | base == PdfBasePrint]))
    partUa <- optKeyOf "pdfua" (pdfOutputChoice "pdfua" [("none", Nothing), ("1", Just PdfUa1)])
    intent <- optKeyOf "intent" (pdfOutputChoice "intent" [("none", ()) | base == PdfBasePrint])
    PdfOutput base version partA partUa (isJust intent) <$> optKeyOf "ruby-speech" rubySpeechValue

pdfOutputChoice :: Text -> [(Text, a)] -> Value' l -> Matcher l a
pdfOutputChoice key choices = \case
  Text' loc text -> case lookup text choices of
    Just value -> pure value
    Nothing
      | null choices -> failAt loc (T.unpack ("pdf-screen から作る出力には " <> key <> " を書けません"))
      | otherwise -> failAt loc (T.unpack (key <> " には " <> T.intercalate "、" (map fst choices) <> " のいずれかを書きます"))
  value -> typeError "string" value

pdfOutputTable :: Value' l -> Matcher l (Map PdfOutputName PdfOutput)
pdfOutputTable = \case
  Table' _ (MkTable entries) -> Map.fromList <$> traverse readEntry (Map.toList entries)
    where
      readEntry (key, (loc, value)) = inKey key $ case pdfOutputName key of
        Just name -> (name,) <$> fromValue value
        Nothing -> failAt loc "出力名には小文字の英字で始まる英小文字、数字、ハイフンを使えます。予約されたパス名は使えません"
  value -> typeError "table" value

{- | The manifest bytes shared by the legacy and named PDF ID inputs.
Named declarations and blank lines between them are skipped using the TOML
expressions and their source offsets. Standalone comments and the bytes
outside those ranges are preserved.
-}
manifestForPdfId :: Text -> Text
manifestForPdfId = withoutTables ["pdf-outputs"] (BS.all blankByte) (const id)

{- | The manifest without [production], of which the PDF has nothing: its
instance ID is the same with the table and without it (root ADR 0842).
The blank lines before the table and the comments between its keys go
with it.
-}
manifestWithoutProduction :: Text -> Text
manifestWithoutProduction = withoutUnprinted ["production"]

{- | The source of style.toml without [page.die], of which the PDF of a book
has nothing unless its lines are on a plate (root ADR 0843). A die inside an
inline table of the page is left as it is.
-}
styleWithoutDie :: Text -> Text
styleWithoutDie = withoutUnprinted ["page", "die"]

-- | The source without a table, the blank lines before it and the comments between its keys.
withoutUnprinted :: [Text] -> Text -> Text
withoutUnprinted path = withoutTables path (all blankOrComment . BC.lines) absorb
  where
    blankOrComment line = "#" `BS.isPrefixOf` BC.dropWhile isSpace line || BS.all blankByte line
    absorb bytes (start, end)
      | kept == 0 = (0, end + BS.length (BS.takeWhile blankByte (BS.drop end bytes)))
      | otherwise = (kept, end)
      where
        before = BS.dropWhileEnd blankByte (BS.take start bytes)
        -- the end of the last line that is not blank
        kept = if BS.null before then 0 else min start (BS.length before + maybe 0 (+ 1) (BC.elemIndex '\n' (BS.drop (BS.length before) bytes)))

blankByte :: Word8 -> Bool
blankByte byte = byte `elem` [9, 10, 13, 32]

{- | The source without the tables of a key, given by its path from the
root, found by the TOML expressions and their offsets: two of them with a gap that may go between
them are one range, which may then grow.
-}
withoutTables :: [Text] -> (BS.ByteString -> Bool) -> (BS.ByteString -> (Int, Int) -> (Int, Int)) -> Text -> Text
withoutTables path gap grown source = case parseRawToml source of
  Left _ -> source
  Right exprs -> case foldr joinNamed [] (ranges [] exprs) of
    [] -> source
    excluded -> TE.decodeUtf8 (BS.concat (copyKept 0 (map (grown bytes) excluded)))
  where
    bytes = TE.encodeUtf8 source
    index = mkLineIndex source
    bytesBetween start end = BS.take (end - start) (BS.drop start bytes)
    copyKept offset [] = [BS.drop offset bytes]
    copyKept offset ((start, end) : rest) = bytesBetween offset start : copyKept end rest
    joinNamed (start, end) ((next, lastEnd) : rest)
      | gap (bytesBetween end next) = (start, lastEnd) : rest
    joinNamed range rest = range : rest
    ranges _ [] = []
    ranges section (expr : rest) = case expr of
      Raw.TableExpr key -> tableRange key rest
      Raw.ArrayTableExpr key -> tableRange key rest
      Raw.KeyValExpr key value ->
        let pos = fst (NonEmpty.head key)
            named = path `isPrefixOf` (section <> map snd (NonEmpty.toList key))
            end = spanEnd (pdfVersionValueSpan (FileId 0) source (Just (valueStart value)))
            LineCol lastLine _ = offsetToLineCol index end
         in [lineRange pos lastLine | named] <> ranges section rest
    tableRange key rest =
      let pos@(Position _ line _) = fst (NonEmpty.head key)
          names = map snd (NonEmpty.toList key)
       in [lineRange pos (line - 1) | path `isPrefixOf` names] <> ranges names rest
    lineRange (Position _ firstLine _) lastLine =
      (lineStart (firstLine - 1), lineStart (lastLine + 1))
    lineStart line = fromMaybe (BS.length bytes) (lineColToOffset index (LineCol line 0))
    valueStart = \case
      Raw.ValInteger pos _ -> pos
      Raw.ValFloat pos _ -> pos
      Raw.ValArray pos _ -> pos
      Raw.ValTable pos _ -> pos
      Raw.ValBool pos _ -> pos
      Raw.ValString pos _ -> pos
      Raw.ValTimeOfDay pos _ -> pos
      Raw.ValZonedTime pos _ -> pos
      Raw.ValLocalTime pos _ -> pos
      Raw.ValDay pos _ -> pos

data PluginDecl = PluginDecl
  { pdSource :: !PluginSource,
    pdOverrides :: ![Text],
    -- | the built-in block commands the plugin overrides (root ADR 0453)
    pdBlockOverrides :: ![Text],
    -- | the data the project passes to the plugin: names and project-relative paths (docs/adr/0105)
    pdData :: !(Map Text FilePath)
  }
  deriving stock (Eq, Show, Generic)
  deriving anyclass (NFData)

{- | Where a plugin comes from: an artifact fetched from its URL and fixed
in plugins.lock (golem-plugin ADR 0002), or a .wasm of the project, fixed
by the repository like the manuscripts (docs/adr/0109).
-}
data PluginSource
  = PluginUrl !Text
  | -- | relative to the root of the project
    PluginPath !FilePath
  deriving stock (Eq, Show, Generic)
  deriving anyclass (NFData)

{- | A filter of [[filters]]: of a plugin, or a function of a .emet
(docs/adr/0162), its name, and the files it applies to. The filters apply
in the order of the manifest, of plugins and of .emet alike.
-}
data FilterDecl = FilterDecl
  { fdSource :: !FilterSource,
    fdFilter :: !Text,
    fdFiles :: ![FilePath],
    fdPluginSpan :: !(Maybe SrcSpan),
    fdFilterSpan :: !(Maybe SrcSpan),
    -- | where the value function of the item starts (root ADR 0609)
    fdFunctionSpan :: !(Maybe SrcSpan)
  }
  deriving stock (Eq, Show, Generic)
  deriving anyclass (NFData)

{- | A book filter of [[book-filters]] (root ADR 0610): the .emet, the name
of its pub book, and where the values function and filter start. The book
filters apply in the order of the manifest, after S0 and before S1.
-}
data BookFilterDecl = BookFilterDecl
  { bfFunction :: !FilePath,
    bfFilter :: !Text,
    bfFunctionSpan :: !(Maybe SrcSpan),
    bfFilterSpan :: !(Maybe SrcSpan)
  }
  deriving stock (Eq, Show, Generic)
  deriving anyclass (NFData)

{- | A value of [vars] (docs/adr/0185): the TOML values a variable of the
project takes. A float, a time and a date-time are G03109; a key that is
not an identifier of expressions is G03110.
-}
data ProjectVar
  = VarString !Text
  | VarInteger !Integer
  | VarBool !Bool
  | -- | a local date, which the expressions read as a string, as meta.date
    VarDate !Day
  | VarArray ![ProjectVar]
  | VarTable !(Map Text ProjectVar)
  deriving stock (Eq, Show, Generic)
  deriving anyclass (NFData)

-- | Where a filter is: a plugin by its name, or a .emet by its path from the root.
data FilterSource = FilterPlugin !Text | FilterFunction !FilePath
  deriving stock (Eq, Show, Generic)
  deriving anyclass (NFData)

{- | Chapter files in manifest order, flattened, with their master pages
and the [source] keys of their entries.
-}
chapterFiles :: [ChapterEntry] -> [(FilePath, Maybe Text, [SourceEdit])]
chapterFiles = concatMap go
  where
    go (ChapterFile p m es _ _) = [(p, m, es)]
    go (ChapterGroup es) = concatMap go es

instance FromValue Manifest where
  fromValue = parseTableFromValue $ do
    md <- reqKey "metadata"
    chs <- reqKey "chapters"
    tg <- optKey "targets"
    fontLicenses <- optKeyOf "font-licenses" fontLicenseTable
    pdfOutputs <- optKeyOf "pdf-outputs" pdfOutputTable
    production <- optKeyOf "production" productionTable
    pl <- optKey "plugins"
    fl <- optKey "filters"
    bfl <- optKey "book-filters"
    bib <- optKey "bibliography"
    src <- optKey "source"
    dg <- optKey "diagnostics"
    fns <- optKey "functions"
    vs <- optKeyOf "vars" varsTable
    pure
      Manifest
        { manifestMetadata = md,
          manifestChapters = chs,
          manifestTargets = fromMaybe defaultTargets tg,
          manifestCheckFontLicenses = fromMaybe False fontLicenses,
          manifestPdfOutputs = fromMaybe Map.empty pdfOutputs,
          manifestProduction = production,
          manifestPlugins = fromMaybe Map.empty pl,
          manifestFilters = fromMaybe [] fl,
          manifestBookFilters = fromMaybe [] bfl,
          manifestBibliography = maybe [] (map T.unpack) bib,
          manifestSource = applyEdits (maybe [] sourceTableEdits src) defaultSourceSettings,
          manifestParagraphSeparatorWritten = any ((== "paragraph-separator") . seKey) (maybe [] sourceTableEdits src),
          manifestSilencedNotices = maybe Set.empty silenced dg,
          manifestSilencedInfo = maybe Set.empty silencedInfo dg,
          manifestRequiredFiles = fns >>= \(FunctionsTable fs) -> fs,
          manifestVars = fromMaybe Map.empty vs
        }

-- | [production] (root ADR 0842). The decimals are read again as they are written by 'exactProduction'.
productionTable :: Value' l -> Matcher l Production
productionTable = parseTableFromValue (Production <$> optKeyOf "method" method <*> optKeyOf "body-paper" (paper "body-paper") <*> (fromMaybe [] <$> optKeyOf "inserts" inserts) <*> optKeyOf "edges" edges)
  where
    method = \case
      Text' _ v | Just m <- lookup v methodWords -> pure m
      Text' l v -> failAtCode l "G03137" (T.unpack ("method に書けるのは " <> T.intercalate "、" ["\"" <> w <> "\"" | (w, _) <- methodWords] <> " のどれかです: " <> v))
      v -> typeError "string" v
    -- a sheet of [[production.inserts]] (root ADR 0847); its place is checked by 'insertDiagnostics'
    inserts = \case
      List' _ xs -> zipWithM (\i x -> inIndex i (insert x)) [0 ..] xs
      v -> typeError "array" v
    insert = parseTableFromValue $ do
      kind <- reqKeyOf "kind" $ \case
        Text' _ v | Just k <- lookup v insertKindWords -> pure k
        Text' l v -> failAtCode l "G03137" (T.unpack ("kind に書けるのは " <> T.intercalate "、" ["\"" <> w <> "\"" | (w, _) <- insertKindWords] <> " のどれかです: " <> v))
        v -> typeError "string" v
      position <- reqKeyOf "position" $ \case
        Text' _ "front" -> pure AtFront
        Text' _ "back" -> pure AtBack
        Text' l v -> failAtCode l "G03137" (T.unpack ("position に書けるのは \"front\"、\"back\"、{ after-page = ページ番号 } のどれかです: " <> v))
        v@Table' {}
          | kind == Endpaper -> failAtCode (valueAnn v) "G03346" "見返し（endpaper）の position に書けるのは \"front\" か \"back\" だけです"
          | otherwise -> parseTableFromValue (AfterPage <$> reqKey "after-page") v
        v -> typeError "string or table" v
      leaves <- optKeyOf "leaves" $ \case
        Integer' _ n | n >= 1, n <= toInteger (maxBound :: Int) -> pure (fromInteger n)
        Integer' l _ -> failAtCode l "G03346" "leaves には、別紙の枚数を 1 以上の整数で書きます"
        v -> typeError "integer" v
      stock <- reqKeyOf "paper" (paper "paper")
      color <- optKeyOf "color" $ \case
        Text' l v | T.null (T.strip v) -> failAtCode l "G03346" "color には紙の色を書きます。伝える色が無ければ、color を消します"
        v -> fromValue v
      artwork <- optKeyOf "artwork" $ \case
        Text' l v
          | T.null (T.strip v) -> failAtCode l "G03346" "artwork には、別紙に刷る PDF のパスを書きます"
          | Left e <- normalizeRelative (T.unpack v) -> failAtCode l "G03346" ("artwork のパスが使えません（" <> pathErrorMessage e <> "）: " <> T.unpack v)
        v -> T.unpack <$> fromValue v
      pure (Insert kind position (fromMaybe 1 leaves) stock color artwork)
    -- the cut edges that are finished (root ADR 0845)
    edges = parseTableFromValue $ do
      finish <- reqKeyOf "finish" $ \case
        Text' _ v | Just f <- lookup v edgeFinishWords -> pure f
        Text' l v -> failAtCode l "G03137" (T.unpack ("finish に書けるのは " <> T.intercalate "、" ["\"" <> w <> "\"" | (w, _) <- edgeFinishWords] <> " のどれかです: " <> v))
        v -> typeError "string" v
      sides <- reqKeyOf "sides" $ \case
        List' l xs -> do
          written <- zipWithM (\i x -> inIndex i (edgeSide x)) [0 ..] xs
          case [valueAnn x | (x, side, before) <- zip3 xs written (inits written), side `elem` before] of
            again : _ -> failAtCode again "G03351" "sides には、同じ辺を一度だけ書きます"
            [] -> pure ()
          maybe (failAtCode l "G03351" "sides には、加工する辺を一つ以上書きます。小口を加工しなければ、[production.edges] を消します") pure (NonEmpty.nonEmpty written)
        v -> typeError "array" v
      color <- reqKeyOf "color" $ \case
        Text' l v | T.null (T.strip v) -> failAtCode l "G03351" "color には、印刷所の色の名前か番号を書きます"
        v -> fromValue v
      pure (Edges (finish color) sides)
    edgeSide = \case
      Text' _ v | Just s <- lookup v edgeSideWords -> pure s
      Text' l v -> failAtCode l "G03137" (T.unpack ("sides に書けるのは " <> T.intercalate "、" ["\"" <> w <> "\"" | (w, _) <- edgeSideWords] <> " だけです: " <> v))
      v -> typeError "string" v
    paper label v = flip parseTableFromValue v $ do
      name <- reqKeyOf "name" $ \case
        Text' l n | T.null (T.strip n) -> failAtCode l "G03345" (label <> " の name には用紙の名前を書きます")
        n -> fromValue n
      grammage <- optKeyOf "grammage-gsm" measure
      ream <- optKeyOf "ream" reamTable
      thickness <- optKeyOf "thickness-mm" measure
      weight <- case (grammage, ream) of
        (Just gsm, Nothing) -> pure (GrammageGsm gsm)
        (Nothing, Just sheets) -> pure sheets
        _ -> liftMatcher (failAtCode (valueAnn v) "G03345" (label <> " の重さは、grammage-gsm か ream のどちらか一方で書きます"))
      pure (Paper name weight thickness)
    reamTable = parseTableFromValue $ do
      kg <- reqKeyOf "kg" measure
      width <- reqKeyOf "width-mm" measure
      height <- reqKeyOf "height-mm" measure
      Ream kg width height <$> reqKeyOf "sheets" count
    measure = \case
      Integer' _ n -> pure (fromInteger n)
      Double' l n
        | isNaN n || isInfinite n -> failAtCode l "G03345" "用紙の数には有限の数を書きます"
        | otherwise -> pure (toRational n)
      v -> typeError "number" v
    count = \case
      Integer' _ n -> pure n
      Double' l _ -> failAtCode l "G03345" "ream の sheets には 1 以上の整数を書きます"
      v -> typeError "integer" v

{- | [production] with the numbers of its papers as they are written, which
the floating-point numbers of the reader of TOML are only near to, or
G03345 at the first that a paper cannot have (root ADR 0842).
-}
exactProduction :: FileId -> Text -> Production -> Either [Diagnostic] Production
exactProduction fid src production = do
  body <- traverse (exactPaper [ValueKey "body-paper"]) (prodBodyPaper production)
  inserts <- zipWithM (\n insert -> (\paper -> insert {insPaper = paper}) <$> exactPaper [ValueKey "inserts", ValueIndex n, ValueKey "paper"] (insPaper insert)) [0 ..] (prodInserts production)
  pure production {prodBodyPaper = body, prodInserts = inserts}
  where
    exactPaper at (Paper name weight thickness) =
      Paper name
        <$> ( case weight of
                GrammageGsm gsm -> GrammageGsm <$> exact at ["grammage-gsm"] gsm
                Ream kg width height sheets ->
                  Ream
                    <$> exact at ["ream", "kg"] kg
                    <*> exact at ["ream", "width-mm"] width
                    <*> exact at ["ream", "height-mm"] height
                    <*> (sheets <$ exact at ["ream", "sheets"] (fromInteger sheets))
            )
        <*> traverse (exact at ["thickness-mm"]) thickness
    exact at keys near =
      let site = fromMaybe (mkSpan fid 0 0) (manifestPathSpan fid src (ValueKey "production" : at <> map ValueKey keys))
          written = T.filter (/= '_') (T.takeWhile (\c -> isDigit c || c `elem` ("+-._eE" :: String)) (textFrom (spanStart site)))
          -- an integer is exact already, and may be hexadecimal
          number
            | T.any (`elem` (".eE" :: String)) written, [(n, "")] <- reads (T.unpack (T.dropWhile (== '+') written)) = exactDecimal n
            | otherwise = exactDecimal (fromRational near)
       in case number of
            Just n | n > 0 -> Right n
            _ -> Left [diagnostic "G03345" Error site ("用紙の " <> T.intercalate "." keys <> " には、正の数で、" <> decimalLimits <> "を書きます")]
    textFrom offset = TE.decodeUtf8 (BS.drop offset (TE.encodeUtf8 src))

{- | The inserts that have no place in the book, whatever its pages are
(root ADR 0847): the place after the last page is checked when they are
counted. A book bound through the fold has no place inside, and a sheet
at its front is one with a sheet at its back.
-}
insertDiagnostics :: FileId -> Text -> Production -> [Diagnostic]
insertDiagnostics fid src production = mapMaybe misplaced placed <> unpaired
  where
    saddle = prodMethod production == Just Saddle
    placed = zip [0 ..] (prodInserts production)
    misplaced (index, insert) = case insPosition insert of
      AfterPage n
        | saddle -> at "G03349" "中綴じ（saddle）の本では、ページの間に別紙を挟めません。position は \"front\" と \"back\" の組にします"
        | n < 2 -> at "G03348" ("after-page = " <> T.show n <> " の位置には別紙を挟めません。本文の前に入れるなら position = \"front\" と書きます")
        | odd n -> at "G03347" ("after-page = " <> T.show n <> " は、一枚の紙の表と裏の間です。偶数のページを書きます")
      _ -> Nothing
      where
        at code message = Just (diagnostic code Error (site index ["position", "after-page"]) message)
    site index keys = manifestValueAt fid src ([ValueKey "production", ValueKey "inserts", ValueIndex index] <> map ValueKey keys)
    leaf insert = (insKind insert, insLeaves insert, insPaper insert, insColor insert)
    of' place = [(index, leaf insert) | (index, insert) <- placed, insPosition insert == place]
    (front, back) = (of' AtFront, of' AtBack)
    unpaired =
      [ diagnostic "G03350" Error (site index ["position"]) "中綴じ（saddle）の本では、前と後ろの別紙が一枚の紙でつながります。後ろの別紙は、前の別紙を逆の順に並べたものと、kind、leaves、paper、color を同じにします"
      | saddle,
        map snd (reverse front) /= map snd back,
        (index, _) <- take 1 (back <> front)
      ]

fontLicenseTable :: Value' l -> Matcher l Bool
fontLicenseTable = parseTableFromValue (reqKeyOf "check" check)
  where
    check = \case
      Text' _ "ktav" -> pure True
      Text' l _ -> failAt l "font-licenses.check には \"ktav\" を指定します"
      v -> typeError "string" v

{- | [vars] (docs/adr/0185): a table of the values of 'ProjectVar'. The
values and keys it does not take are reported before the schema
('varsDiagnostics'); here they are left out.
-}
varsTable :: Value' l -> Matcher l (Map Text ProjectVar)
varsTable = \case
  Table' _ t -> pure (tableVars t)
  v -> typeError "table" v
  where
    tableVars (MkTable kvs) = Map.fromList [(k, x) | (k, (_, v)) <- Map.toList kvs, Just x <- [varOf v]]
    varOf = \case
      Text' _ t -> Just (VarString t)
      Integer' _ i -> Just (VarInteger i)
      Bool' _ b -> Just (VarBool b)
      Day' _ d -> Just (VarDate d)
      List' _ xs -> VarArray <$> traverse varOf xs
      Table' _ t -> Just (VarTable (tableVars t))
      _ -> Nothing

{- | G03110 at each key of [vars] and of its tables that is not an
identifier of expressions, and G03109 at each value that is a float, a
time or a date-time, in arrays and tables too (docs/adr/0185); in the
order of the file.
-}
varsDiagnostics :: FileId -> Text -> Table' Position -> [Diagnostic]
varsDiagnostics fid src (MkTable top) = case Map.lookup "vars" top of
  Just (_, Table' _ t) -> map snd (sortOn fst (inTable ["vars"] t))
  _ -> []
  where
    at pos = positionSpan fid src (Just pos)
    one code pos msg = let sp = at pos in [(spanStart sp, diagnostic code Error sp msg)]
    inTable path (MkTable kvs) =
      concat
        [ [ d
          | not (isIdentifier k),
            d <- one "G03110" kpos (T.intercalate "." path <> " のキー " <> k <> " は式の名前の形（英字か _ で始まり、英数字と _ が続く）で書きます")
          ]
            <> value (path <> [k]) v
        | (k, (kpos, v)) <- Map.toList kvs
        ]
    value path = \case
      Double' pos _ -> unsupported path pos "浮動小数点数"
      TimeOfDay' pos _ -> unsupported path pos "時刻"
      LocalTime' pos _ -> unsupported path pos "日時"
      ZonedTime' pos _ -> unsupported path pos "日時"
      List' _ xs -> concatMap (value path) xs
      Table' _ t -> inTable path t
      _ -> []
    unsupported path pos what =
      one "G03109" pos (T.intercalate "." path <> " に" <> what <> "は書けません。[vars] の値は文字列、整数、真偽値、日付、配列、表のどれかです")
    isIdentifier k = case T.uncons k of
      Just (c, r) -> (isAsciiAlpha c || c == '_') && T.all (\x -> isAsciiAlpha x || isDigit x || x == '_') r
      Nothing -> False
    isAsciiAlpha c = isAsciiLower c || isAsciiUpper c

{- | G03001 at each key of @[plugins]@ that collides case-insensitively with
the reserved name @emet@ (root ADR 0752 I5).
-}
pluginNameDiagnostics :: FileId -> Text -> Table' Position -> [Diagnostic]
pluginNameDiagnostics fid src (MkTable top) = case Map.lookup "plugins" top of
  Just (_, Table' _ (MkTable kvs)) ->
    map snd . sortOn fst $
      [ (spanStart sp, diagnostic "G03001" Error sp ("プラグイン名 " <> k <> " は予約されているため使えません（emet は組み込みの Emet に予約されています）"))
      | (k, (kpos, _)) <- Map.toList kvs,
        T.toLower k == "emet",
        let sp = positionSpan fid src (Just kpos)
      ]
  _ -> []

{- | Where the page-numbering of each chapter file is written
(docs/adr/0260), in the order of 'chapterFiles': for an entry with one,
the span of its value, and its style and its start as written with their
spans.
-}
data NumberingSite = NumberingSite
  { nsSpan :: !SrcSpan,
    nsStyle :: !(Maybe (SrcSpan, Value' Position)),
    nsStart :: !(Maybe (SrcSpan, Value' Position))
  }

numberingSites :: FileId -> Text -> Table' Position -> [Maybe NumberingSite]
numberingSites fid src (MkTable top) = case Map.lookup "chapters" top of
  Just (_, List' _ xs) -> concatMap entry xs
  _ -> []
  where
    at = positionSpan fid src . Just
    entry = \case
      Text' {} -> [Nothing]
      List' _ xs -> concatMap entry xs
      Table' _ (MkTable kvs) -> [site <$> lookupValue "page-numbering" kvs]
      _ -> []
    lookupValue k kvs = snd <$> Map.lookup k kvs
    site v = case v of
      Table' _ (MkTable kvs) -> NumberingSite (at (valueAnn v)) (valued <$> lookupValue "style" kvs) (valued <$> lookupValue "start" kvs)
      _ -> NumberingSite (at (valueAnn v)) Nothing Nothing
    valued x = (at (valueAnn x), x)

{- | Where the path of each chapter file is written (root ADR 0609), in
the order of 'chapterFiles': the start of the string of an entry, or of
the value file of an entry of a table; the top of manifest.toml when the
TOML does not read.
-}
chapterSites :: FileId -> Text -> [SrcSpan]
chapterSites fid src = case parseToml src of
  Right (MkTable top) | Just (_, List' _ xs) <- Map.lookup "chapters" top -> concatMap entry xs
  _ -> []
  where
    at = positionSpan fid src . Just . valueAnn
    entry = \case
      v@Text' {} -> [at v]
      List' _ xs -> concatMap entry xs
      v@(Table' _ (MkTable kvs)) -> [maybe (at v) (at . snd) (Map.lookup "file" kvs)]
      _ -> []

{- | G03121 at a style of page-numbering that is no name of a notation, and
G03122 at a start of 0 (docs/adr/0260), in the order of the chapters.
-}
numberingDiagnostics :: [Maybe NumberingSite] -> [Diagnostic]
numberingDiagnostics sites =
  concat
    [ [ diagnostic "G03121" Error sp ("page-numbering の style " <> name <> " は数の表記の名前ではありません（書ける名前: " <> T.intercalate "、" (map notationName notations) <> "）")
      | Just (sp, Text' _ name) <- [nsStyle s],
        Nothing <- [notationNamed name]
      ]
        <> [diagnostic "G03122" Error sp "page-numbering の start には 1 以上の整数を書きます" | Just (sp, Integer' _ 0) <- [nsStart s]]
    | Just s <- sites
    ]

-- | The chapters with the spans of their page-numbering and its style (docs/adr/0260).
withNumberingSpans :: [Maybe NumberingSite] -> [ChapterEntry] -> [ChapterEntry]
withNumberingSpans sites0 = snd . go sites0
  where
    go sites = \case
      [] -> (sites, [])
      e : es ->
        let (sites', e') = one sites e
            (sites'', es') = go sites' es
         in (sites'', e' : es')
    one sites = \case
      ChapterFile p m ed n f -> case sites of
        s : rest -> (rest, ChapterFile p m ed (fill s <$> n) f)
        [] -> ([], ChapterFile p m ed n f)
      ChapterGroup es -> ChapterGroup <$> go sites es
    fill s n = case s of
      Just site -> n {pnSpan = nsSpan site, pnStyleSpan = maybe (nsSpan site) fst (nsStyle site)}
      Nothing -> n

{- | The table [functions] (docs/adr/0161): [functions.requires], whose keys
are the kinds of requirements and whose values are the requirements of
each kind. v1 has the kind file, the paths of the files. Every other key
of [functions.requires] is G03101 at the key ('manifestCode').
-}
newtype FunctionsTable = FunctionsTable (Maybe [FilePath])

instance FromValue FunctionsTable where
  fromValue = parseTableFromValue (FunctionsTable . (>>= id) <$> optKeyOf "requires" requires)
    where
      requires = \case
        Table' _ (MkTable kvs) -> do
          mapM_ (\(k, (pos, _)) -> inKey k (warnAt pos ("[functions.requires] に知らない要求の種類があります: " <> T.unpack k <> "（使える種類: file）"))) [kv | kv@(k, _) <- Map.toList kvs, k /= "file"]
          case Map.lookup "file" kvs of
            Nothing -> pure Nothing
            Just (_, v) -> Just . map T.unpack <$> inKey "file" (fromValue v)
        v -> typeError "table" v

-- | The [diagnostics] table (golem-syntax ADR 0002, docs/adr 0104).
data DiagnosticsTable = DiagnosticsTable {silenced :: Set DiagnosticCode, silencedInfo :: Set DiagnosticCode}

instance FromValue DiagnosticsTable where
  fromValue = parseTableFromValue (DiagnosticsTable <$> codes "silence-notices" noticeSilence <*> codes "silence-info" infoSilence)
    where
      codes key sl = fromMaybe Set.empty <$> optKeyOf key (silenceList sl)

{- | A list of silenced codes: the codes it accepts, the message of a code
it does not, and the codes of the other list with the hint that names it
(docs/adr 0104).
-}
data SilenceList = SilenceList
  { slAccepts :: [DiagnosticCode],
    slRefusal :: String,
    slOther :: [DiagnosticCode],
    slOtherHint :: String
  }

noticeSilence :: SilenceList
noticeSilence = SilenceList noticeCodes "抑制できるのはお知らせのコードだけです: " infoCodes "（情報のコードは silence-info に書きます）"

infoSilence :: SilenceList
infoSilence = SilenceList infoCodes "silence-info に書けるのは情報のコードだけです: " noticeCodes "（お知らせのコードは silence-notices に書きます）"

{- | The codes of silence-notices or silence-info. An element that is not a
code the list accepts is reported at the element; the scope of the element
makes it G03024 ('manifestCode'). Every such element is reported, not only
the first.
-}
silenceList :: SilenceList -> Value' l -> Matcher l (Set DiagnosticCode)
silenceList sl = \case
  List' _ xs -> Set.fromList . catMaybes <$> traverse (\(i, x) -> inIndex i (element x)) (zip [0 ..] xs)
  v -> typeError "array" v
  where
    element = \case
      Text' l t
        | not (isCodeShape t) -> warnAtCode l "G03158" ("診断のコードは大文字の " <> T.unpack codeShapeWording <> "を続けて書きます: " <> T.unpack t) >> pure Nothing
        | DiagnosticCode t `elem` slOther sl -> warnAtCode l "G03159" (slRefusal sl <> T.unpack t <> slOtherHint sl) >> pure Nothing
        | DiagnosticCode t `notElem` slAccepts sl -> warnAt l (slRefusal sl <> T.unpack t) >> pure Nothing
        | otherwise -> pure (Just (DiagnosticCode t))
      v -> warnAtCode (Toml.valueAnn v) "G03158" "診断のコードは文字列で書きます" >> pure Nothing

{- | The code of a schema message of the manifest: G03024 for an element of
silence-notices or silence-info (G03158 and G03159 are chosen by the
reader, root ADR 0547), G03101 for an unknown kind of
[functions.requires] (docs/adr/0161), G03001 otherwise.
-}
manifestCode :: [Scope] -> Text
manifestCode = \case
  [ScopeKey "functions", ScopeKey "requires", ScopeKey k] | k /= "file" -> "G03101"
  [ScopeKey "diagnostics", ScopeKey "silence-notices", ScopeIndex _] -> "G03024"
  [ScopeKey "diagnostics", ScopeKey "silence-info", ScopeIndex _] -> "G03024"
  -- a value of fonts that is neither generic nor embed is G03280 (docs/adr/0423)
  [ScopeKey "targets", ScopeKey t, ScopeKey "fonts"] | t `elem` ["html", "epub"] -> "G03280"
  _ -> "G03001"

defaultTargets :: Targets
defaultTargets = Targets Nothing Nothing True [] False Nothing Nothing ColorGlyphsKeep FinishingInPdf Nothing Nothing Nothing Default Default Nothing WebFontsGeneric WebFontsGeneric

instance FromValue Metadata where
  fromValue = parseTableFromValue $ do
    i <- reqKey "id"
    t <- reqKey "title"
    tr <- optKey "title-reading"
    l <- reqKey "language"
    d <- reqKey "date"
    e <- optKey "edition"
    p <- optKey "publisher"
    cs <- optKey "creators"
    pp <- optKeyOf "publisher-person" publisherPerson
    co <- optKey "contributors"
    ps <- optKeyOf "printings" printings
    pure (Metadata i t tr l d e p (fromMaybe [] cs) pp (fromMaybe [] co) (fromMaybe [] ps))
    where
      publisherPerson = \case
        Text' l v
          | T.null v -> failAt l "publisher-person に空の文字列は書けません"
          | T.any (`elem` ("\n\r" :: String)) v -> failAt l "publisher-person に改行は書けません"
          | otherwise -> pure v
        v -> typeError "string" v

instance FromValue Creator where
  fromValue = parseTableFromValue (Creator <$> reqKeyOf "name" name <*> optKey "reading" <*> reqKeyOf "role" role)
    where
      name = \case
        Text' l v | T.null v -> failAt l "name に空の文字列は書けません"
        v -> fromValue v
      role = \case
        Text' l v
          | Just r <- lookup v [(roleWord r, r) | r <- [minBound .. maxBound]] -> pure r
          | Just r <- lookup v [(marcRelator r, r) | r <- [minBound .. maxBound]] ->
              failAtCode l "G03137" (T.unpack ("役割は語で書きます。\"" <> v <> "\" は \"" <> roleWord r <> "\" です"))
          | v == "publisher" -> failAtCode l "G03137" "発行所は [metadata] の publisher に、発行人は publisher-person に書きます"
          | otherwise -> failAtCode l "G03137" (T.unpack ("役割は " <> T.intercalate "、" (map roleWord [minBound .. maxBound]) <> " のどれかです: " <> v))
        v -> typeError "string" v

{- | The printings: editions and printings from 1, increasing strictly in
(edition, printing), dates not going back (docs/adr ADR 0033).
-}
printings :: Value' l -> Matcher l [Printing]
printings = \case
  List' _ xs -> do
    ps <- traverse (\(i, x) -> inIndex i ((valueAnn x,) <$> fromValue x)) (zip [0 ..] xs)
    zipWithM_ ordered ps (drop 1 ps)
    pure (map snd ps)
  v -> typeError "array" v
  where
    ordered (_, a) (l, b)
      | (prEdition b, prNumber b) <= (prEdition a, prNumber a) = failAtCode l "G03140" "printings は版と刷の順に、同じ版と刷を二度書かずに並べます"
      | prDate b < prDate a = failAtCode l "G03140" "printings の date が前の項目の date より前です"
      | otherwise = pure ()

instance FromValue Printing where
  fromValue = parseTableFromValue (Printing <$> reqKeyOf "edition" atLeastOne <*> reqKeyOf "printing" atLeastOne <*> reqKey "date")
    where
      atLeastOne v =
        naturalIntOf v >>= \n ->
          if n < 1 then failAt (valueAnn v) "版と刷の番号は 1 以上の整数です" else pure n

instance FromValue ChapterEntry where
  fromValue = \case
    Text' _ t -> pure (ChapterFile (T.unpack t) Nothing [] Nothing Nothing)
    List' _ xs -> ChapterGroup <$> traverse fromValue xs
    v@Table' {} -> parseTableFromValue (ChapterFile . T.unpack <$> reqKey "file" <*> optKey "master" <*> sourceEdits <*> optKeyOf "page-numbering" pageNumbering <*> optKey "body-frame") v
    v -> failAt (valueAnn v) "章は、ファイルのパス、表、配列のどれかで書きます"

{- | The value of page-numbering (docs/adr/0260): a table of style and
start. A style that is no notation and a start of 0 are reported before
the schema (G03121, G03122, 'numberingDiagnostics'); here they are taken
as no notation and as written. A negative start is G02103, a start that is
no integer and an unknown key G03001. The spans are filled in by
'parseManifest'.
-}
pageNumbering :: Value' l -> Matcher l PageNumbering
pageNumbering = parseTableFromValue $ do
  st <- optKey "style"
  start <- optKeyOf "start" naturalOf
  pure (PageNumbering (st >>= notationNamed >>= \n -> if notationName n == "arabic" then Nothing else Just n) (toInteger <$> start) noSpan noSpan)
  where
    noSpan = mkSpan (FileId 0) 0 0

-- | The [source] table: its keys as edits of the settings (docs/adr ADR 0013).
newtype SourceTable = SourceTable {sourceTableEdits :: [SourceEdit]}

instance FromValue SourceTable where
  fromValue = parseTableFromValue (SourceTable <$> sourceEdits)

{- | The keys of 'sourceKeys' in a table. An invalid value fails; keys left
over are unknown keys and are reported as such.
-}
sourceEdits :: ParseTable l [SourceEdit]
sourceEdits = catMaybes <$> traverse one sourceKeys
  where
    -- an invalid value is at the value (golem-project ADR 0008)
    one (k, f) =
      optKeyOf k $ \val ->
        fromValue val >>= \v -> either (failAt (valueAnn val) . T.unpack) (pure . SourceEdit k v) (f v)

-- | The edits applied in order.
applyEdits :: [SourceEdit] -> SourceSettings -> SourceSettings
applyEdits es s = foldl (flip seApply) s es

instance FromValue Targets where
  fromValue = parseTableFromValue $ do
    pdf <- optKey "pdf"
    screen <- optKey "pdf-screen"
    epub <- optKey "epub"
    html <- optKey "html"
    txt <- optKey "text"
    markdown <- optKey "markdown"
    pure
      Targets
        { tgPdf = fmap ptIsbn pdf,
          tgEpub = fmap isbnOf epub,
          tgHtml = isJust (html :: Maybe WebTable),
          tgText = maybe [] textVariants txt,
          tgMarkdown = isJust (markdown :: Maybe MarkdownTable),
          tgPdfA = pdf >>= ptPdfA,
          tgPdfUa = pdf >>= ptPdfUa,
          tgPdfColorGlyphs = maybe ColorGlyphsKeep ptColorGlyphs pdf,
          tgPdfFinishing = maybe FinishingInPdf ptFinishing pdf,
          tgPdfRubySpeech = pdf >>= ptRubySpeech,
          tgPdfScreen = fmap screenPdfUa screen,
          tgPdfScreenRubySpeech = screen >>= screenRubySpeech,
          tgPdfVersion = maybe Default ptVersion pdf,
          tgPdfScreenVersion = maybe Default screenVersion screen,
          tgEpubPageMap = T.unpack <$> (epub >>= epubPageMap),
          tgHtmlFonts = maybe WebFontsGeneric webTableFonts html,
          tgEpubFonts = maybe WebFontsGeneric epubFonts epub
        }

{- | [targets.pdf]: the ISBN, the PDF/A and PDF/UA it declares (docs/adr ADR
0183), how it draws the colour glyphs of emoji (root ADR 0644), where its
plates of finishing are (root ADR 0840), and what of ruby it gives to
readers aloud (root ADR 0888).
-}
data PdfTable = PdfTable
  { ptIsbn :: Maybe Text,
    ptPdfA :: Maybe PdfAPart,
    ptPdfUa :: Maybe PdfUaPart,
    ptColorGlyphs :: ColorGlyphs,
    ptFinishing :: FinishingOutput,
    ptVersion :: PdfVersionSetting,
    ptRubySpeech :: Maybe RubySpeech
  }

{- | pdfa takes "2a" alone and pdfua "1" alone; any other value, and a
value that is not a string, is G03001 at the value (docs/adr ADR 0183).
The values are strings so that parts and levels can be added later.
-}
pdfAValues :: [(Text, PdfAPart)]
pdfAValues = [("2a", PdfA2a)]

pdfUaValues :: [(Text, PdfUaPart)]
pdfUaValues = [("1", PdfUa1)]

pdfVersionValues :: [(Text, PdfVersionSetting)]
pdfVersionValues = [("2.0", SelectPdf20)]

-- | String spellings known to the manifest reader at a value position.
manifestChoiceValues :: [Text] -> Bool -> [Text]
manifestChoiceValues path arrayElement = case (path, arrayElement) of
  (["source", "paragraph-separator"], False) -> separators
  (["chapters", "paragraph-separator"], False) -> separators
  (["chapters", "page-numbering", "style"], False) -> map notationName notations
  (["metadata", group, "role"], False) | group `elem` ["creators", "contributors"] -> map roleWord [minBound .. maxBound]
  (["targets", "pdf", "pdfa"], False) -> map fst pdfAValues
  (["targets", "pdf", "pdfua"], False) -> map fst pdfUaValues
  (["targets", "pdf", "color-glyphs"], False) -> map fst colorGlyphsValues
  (["targets", "pdf", "finishing-plates"], False) -> map fst finishingPlatesValues
  (["targets", "pdf", "finishing-plate-tints"], False) -> map fst plateTintsValues
  (["targets", "pdf-screen", "pdfua"], False) -> map fst pdfUaValues
  (["targets", target, "ruby-speech"], False) | target `elem` ["pdf", "pdf-screen"] -> map fst rubySpeechValues
  (pathKeys, False) | pdfVersionKey pathKeys -> map fst pdfVersionValues
  (["targets", target, "fonts"], False) | target `elem` ["html", "epub"] -> map fst webFontsValues
  (["targets", "text", "variants"], True) -> map fst textVariantNames
  (["font-licenses", "check"], False) -> ["ktav"]
  (["production", "method"], False) -> map fst methodWords
  (["production", "edges", "finish"], False) -> map fst edgeFinishWords
  (["production", "edges", "sides"], True) -> map fst edgeSideWords
  (["production", "inserts", "kind"], False) -> map fst insertKindWords
  (["pdf-outputs", _, "from"], False) -> ["pdf", "pdf-screen"]
  (["pdf-outputs", _, "pdf-version"], False) -> ["default", "2.0"]
  (["pdf-outputs", _, "pdfa"], False) -> ["none", "2a"]
  (["pdf-outputs", _, "pdfua"], False) -> ["none", "1"]
  (["pdf-outputs", _, "intent"], False) -> ["none"]
  (["pdf-outputs", _, "ruby-speech"], False) -> map fst rubySpeechValues
  (["diagnostics", "silence-notices"], True) -> [n | DiagnosticCode n <- noticeCodes]
  (["diagnostics", "silence-info"], True) -> [n | DiagnosticCode n <- infoCodes]
  _ -> []
  where
    separators = map fst paragraphSeparators

instance FromValue PdfTable where
  fromValue = parseTableFromValue (PdfTable <$> optKey "isbn" <*> optKeyOf "pdfa" pdfa <*> optKeyOf "pdfua" pdfUaValue <*> (fromMaybe ColorGlyphsKeep <$> optKeyOf "color-glyphs" colorGlyphs) <*> finishing <*> pdfVersionSetting <*> optKeyOf "ruby-speech" rubySpeechValue)
    where
      pdfa = \case
        Text' _ v | Just part <- lookup v pdfAValues -> pure part
        Text' l v -> failAtCode l "G03137" (T.unpack ("pdfa に書けるのは \"2a\" だけです: " <> v))
        v -> typeError "string" v
      -- "keep" or "flatten"; any other string is G03137 at the value (root ADR 0644)
      colorGlyphs = \case
        Text' _ v | Just c <- lookup v colorGlyphsValues -> pure c
        Text' l v -> failAtCode l "G03137" (T.unpack ("color-glyphs に書けるのは \"keep\" か \"flatten\" です: " <> v))
        v -> typeError "string" v
      -- the tints are of the plates written apart: with the plates in the PDF they are G03344 (root ADR 0840)
      finishing = do
        output <- fromMaybe (const FinishingInPdf) <$> optKeyOf "finishing-plates" (choice "finishing-plates" "\"in-pdf\" か \"separate\"" finishingPlatesValues)
        tints <- optKeyOf "finishing-plate-tints" $ \v -> do
          tints <- choice "finishing-plate-tints" "\"solid\" か \"any\"" plateTintsValues v
          when (output tints == FinishingInPdf) (failAtCode (valueAnn v) "G03344" "finishing-plate-tints は、finishing-plates が \"separate\" のときだけ書けます")
          pure tints
        pure (output (fromMaybe TintsSolid tints))
      choice key known values = \case
        Text' _ v | Just c <- lookup v values -> pure c
        Text' l v -> failAtCode l "G03137" (T.unpack (key <> " に書けるのは " <> known <> " です: " <> v))
        v -> typeError "string" v

{- | [targets.pdf-screen] has its own PDF/UA, version and ruby-speech (root
ADRs 0431, 0686, 0888); any other key, pdfa among them, is unknown (G03136, root ADR 0547).
-}
data ScreenTable = ScreenTable
  { screenPdfUa :: Maybe PdfUaPart,
    screenVersion :: PdfVersionSetting,
    screenRubySpeech :: Maybe RubySpeech
  }

instance FromValue ScreenTable where
  fromValue = parseTableFromValue (ScreenTable <$> optKeyOf "pdfua" pdfUaValue <*> pdfVersionSetting <*> optKeyOf "ruby-speech" rubySpeechValue)

-- | A value of ruby-speech: "base" or "both"; any other string is G03137 at the value (root ADR 0888).
rubySpeechValue :: Value' l -> Matcher l RubySpeech
rubySpeechValue = \case
  Text' _ v | Just speech <- lookup v rubySpeechValues -> pure speech
  Text' l v -> failAtCode l "G03137" (T.unpack ("ruby-speech に書けるのは \"base\" か \"both\" です: " <> v))
  v -> typeError "string" v

pdfVersionSetting :: ParseTable l PdfVersionSetting
pdfVersionSetting = fmap (fromMaybe Default) (optKeyOf "pdf-version" value)
  where
    value = \case
      Text' _ v | Just selected <- lookup v pdfVersionValues -> pure selected
      Text' l v -> failAt l (T.unpack ("pdf-version に書けるのは \"2.0\" だけです: " <> v))
      v -> typeError "string" v

pdfVersionKey :: [Text] -> Bool
pdfVersionKey ["targets", target, "pdf-version"] = target `elem` ["pdf", "pdf-screen"]
pdfVersionKey _ = False

pdfVersionValueKey :: [Text] -> Bool
pdfVersionValueKey ["pdf-outputs", _, "pdf-version"] = True
pdfVersionValueKey keys = pdfVersionKey keys

-- | A value of pdfua: "1" alone; any other value, and a value that is not a string, is G03001 at the value (docs/adr ADR 0183).
pdfUaValue :: Value' l -> Matcher l PdfUaPart
pdfUaValue = \case
  Text' _ v | Just part <- lookup v pdfUaValues -> pure part
  Text' l v -> failAt l (T.unpack ("pdfua に書けるのは \"1\" だけです: " <> v))
  v -> typeError "string" v

data IsbnTable = IsbnTable (Maybe Text) (Maybe Text) WebFonts

isbnOf :: IsbnTable -> Maybe Text
isbnOf (IsbnTable i _ _) = i

epubPageMap :: IsbnTable -> Maybe Text
epubPageMap (IsbnTable _ path _) = path

epubFonts :: IsbnTable -> WebFonts
epubFonts (IsbnTable _ _ f) = f

instance FromValue IsbnTable where
  fromValue = parseTableFromValue (IsbnTable <$> optKey "isbn" <*> optKey "page-map" <*> webFontsKey)

-- | [targets.markdown]: a table without keys (root ADR 0606).
data MarkdownTable = MarkdownTable

instance FromValue MarkdownTable where
  fromValue = parseTableFromValue (pure MarkdownTable)

-- | [targets.html]: fonts alone (docs/adr/0423).
newtype WebTable = WebTable {webTableFonts :: WebFonts}

instance FromValue WebTable where
  fromValue = parseTableFromValue (WebTable <$> webFontsKey)

{- | fonts of [targets.html] and [targets.epub] (docs/adr/0423): "generic"
when it is not written; any other value, and a value that is not a
string, is G03280 at the value ('manifestCode').
-}
webFontsKey :: ParseTable l WebFonts
webFontsKey =
  fmap (fromMaybe WebFontsGeneric) . optKeyOf "fonts" $ \case
    Text' _ v | Just f <- lookup v webFontsValues -> pure f
    Text' l v -> failAt l (T.unpack ("fonts に書けるのは \"generic\" か \"embed\" です: " <> v))
    v -> typeError "string" v

newtype TextTable = TextTable [Text]

textVariantNames :: [(Text, TextVariant)]
textVariantNames = [("vertical", TextVertical), ("horizontal", TextHorizontal)]

textVariants :: TextTable -> [TextVariant]
textVariants (TextTable vs) =
  [v | (k, v) <- textVariantNames, k `elem` vs]

instance FromValue TextTable where
  fromValue = parseTableFromValue $ do
    vs <- optKey "variants"
    pure (TextTable (fromMaybe ["vertical", "horizontal"] vs))

-- | url or path, exactly one of them (docs/adr/0109).
instance FromValue PluginDecl where
  fromValue v = do
    (u, p, o, bo, d) <- parseTableFromValue ((,,,,) <$> optKey "url" <*> optKey "path" <*> optKey "overrides" <*> optKey "block-overrides" <*> optKey "data") v
    src <- case (u, p) of
      (Just x, Nothing) -> pure (PluginUrl x)
      (Nothing, Just x) -> pure (PluginPath (T.unpack x))
      (Just _, Just _) -> failAt (valueAnn v) "プラグインには url と path のどちらか一方だけを書きます"
      (Nothing, Nothing) -> failAt (valueAnn v) "プラグインには url か path のどちらかを書きます"
    pure (PluginDecl src (fromMaybe [] o) (fromMaybe [] bo) (maybe Map.empty (Map.map T.unpack) d))

instance FromValue BookFilterDecl where
  fromValue = parseTableFromValue $ do
    fn <- reqKey "function"
    f <- reqKey "filter"
    pure (BookFilterDecl (T.unpack fn) f Nothing Nothing)

instance FromValue FilterDecl where
  fromValue v = do
    (p, fn, f, fs) <- parseTableFromValue ((,,,) <$> optKey "plugin" <*> optKey "function" <*> reqKey "filter" <*> reqKey "files") v
    -- plugin or function, one of them (docs/adr/0162)
    src <- case (p, fn) of
      (Just x, Nothing) -> pure (FilterPlugin x)
      (Nothing, Just x) -> pure (FilterFunction (T.unpack x))
      (Just _, Just _) -> failAt (valueAnn v) "フィルタには plugin と function のどちらか一方だけを書きます"
      (Nothing, Nothing) -> failAt (valueAnn v) "フィルタには plugin か function のどちらかを書きます"
    pure (FilterDecl src f (map T.unpack fs) Nothing Nothing Nothing)

{- | Parses TOML and matches it against a schema. Unknown keys (warnings
in toml-parser) are errors: a misspelt key must not be silently ignored.
-}
decodeStrict :: (FromValue a) => Text -> FileId -> Text -> Either [Diagnostic] a
decodeStrict code = decodeStrictBy code (const code)

{- | 'decodeStrict' whose schema messages take their code from the path of
the value; TOML syntax errors take the first code.
-}
decodeStrictBy :: (FromValue a) => Text -> ([Scope] -> Text) -> FileId -> Text -> Either [Diagnostic] a
decodeStrictBy code codeAt fid src = case parseToml src of
  Left (ErrSyntax (Located pos msg)) -> Left [diagnostic code Error (positionSpan fid src (Just pos)) ("TOML の誤りです: " <> syntaxMessage msg)]
  Left (ErrSemantics (SemanticError pos key kind)) -> Left [diagnostic code Error (positionSpan fid src (Just pos)) ("TOML の誤りです: " <> semanticMessage kind key)]
  Right tab -> case runMatcher (fromValue (Table' (Position 0 1 1) tab)) of
    Failure es -> Left (tomlDiagnosticsBy codeAt fid src es)
    Success [] a -> Right a
    Success ws _ -> Left (tomlDiagnosticsBy codeAt fid src ws)

{- | 'decodeStrictBy' whose unknown keys are those the schema does not
know (docs/adr ADR 0169): the warnings of toml-parser for the keys left in
a table are dropped, and the keys the schema does not know are added to
the errors of the values, or to the other warnings. So an error of a value
does not hide an unknown key. The messages are in the order of their
positions in the file.
-}
decodeStrictWith :: (FromValue a) => Node -> Text -> ([Scope] -> Text) -> FileId -> Text -> Either [Diagnostic] a
decodeStrictWith schema code codeAt fid src = case parseToml src of
  Left (ErrSyntax (Located pos msg)) -> Left [diagnostic code Error (positionSpan fid src (Just pos)) ("TOML の誤りです: " <> syntaxMessage msg)]
  Left (ErrSemantics (SemanticError pos key kind)) -> Left [diagnostic code Error (positionSpan fid src (Just pos)) ("TOML の誤りです: " <> semanticMessage kind key)]
  Right tab -> decodeStrictTableWith schema codeAt fid src tab

{- | Decode an already parsed table after a caller has resolved its values.
The annotations retain the original source positions (ADR 0346).
-}
decodeStrictTableWith :: (FromValue a) => Node -> ([Scope] -> Text) -> FileId -> Text -> Table' Position -> Either [Diagnostic] a
decodeStrictTableWith schema codeAt fid src tab =
  let unknown = unknownKeys schema tab
      report = Left . tomlDiagnosticsBy codeAt fid src . sortOn (fmap (\(Position _ l c) -> (l, c)) . matchAnn)
   in case runMatcher (fromValue (Table' (Position 0 1 1) tab)) of
        Failure es -> report (es <> unknown)
        Success ws a -> case filter (not . isPrefixOf "unexpected key: " . matchMessage) ws <> unknown of
          [] -> Right a
          ms -> report ms

{- | Decode preflight rules with separate codes for syntax, conflicting
definitions, unknown keys and invalid known values (docs/adr/0321).
-}
decodeStrictWithReasons :: forall a. (FromValue a) => Node -> FileId -> Text -> Either [Diagnostic] a
decodeStrictWithReasons schema fid src =
  case parseToml src of
    Left (ErrSyntax _) ->
      let (masked, syntaxErrors) = recoverRulesSyntax fid src
          combined = case decode masked of
            Left ds -> syntaxErrors <> ds
            Right _ -> syntaxErrors
          detected = length combined
          withCount d
            | "未検査範囲" `T.isInfixOf` diagMessage d =
                d {diagMessage = diagMessage d <> "（検出済み " <> T.pack (show detected) <> " 件）"}
            | otherwise = d
       in Left (map withCount (sortOn (spanStart . diagSpan) combined))
    _ -> decode src
  where
    decode :: Text -> Either [Diagnostic] a
    decode candidate = case parseToml candidate of
      Left (ErrSyntax (Located pos msg)) -> Left [diagnostic "G09001" Error (positionSpan fid src (Just pos)) ("TOML の誤りです: " <> syntaxMessage msg)]
      Left (ErrSemantics (SemanticError pos key kind)) -> Left [diagnostic "G09104" Error (positionSpan fid src (Just pos)) ("TOML の定義が衝突しています: " <> semanticMessage kind key)]
      Right tab ->
        let unknown = unknownKeys schema tab
            report = Left . map one . sortOn (fmap (\(Position _ l c) -> (l, c)) . matchAnn)
            -- a failure that carries its code keeps it (G09105 and G09106, root ADR 0547)
            one (MatchMessage loc path coded) =
              let msg = snd (codedMessage coded)
                  (code, _) = messageCode (if msg == naturalOutOfRange then "G02103" else if "unexpected key: " `isPrefixOf` msg then "G09103" else "G09102") coded
               in diagnostic
                    code
                    Error
                    (positionSpan fid src loc)
                    (schemaMessage path msg)
         in case runMatcher (fromValue (Table' (Position 0 1 1) tab)) of
              Failure es -> report (es <> unknown)
              Success ws a -> case filter (not . isPrefixOf "unexpected key: " . matchMessage) ws <> unknown of
                [] -> Right a
                ms -> report ms

{- | Check each complete TOML item once. A multiline item is a single token
range; without its closing delimiter, no later text is treated as a key.
Replacing a rejected range with spaces preserves every later line and
column for the normal TOML parser and schema matcher.
-}
recoverRulesSyntax :: FileId -> Text -> (Text, [Diagnostic])
recoverRulesSyntax fid src =
  let (parts, errors) = go 1 (T.splitOn "\n" src)
   in (T.intercalate "\n" parts, errors)
  where
    go _ [] = ([], [])
    go first remaining =
      let (item, rest, unclosed) = takeItem remaining
          chunk = T.intercalate "\n" item
          count = length item
          (following, more) = if unclosed then (map blank rest, []) else go (first + count) rest
       in case parseRawToml chunk of
            Right _ -> (item <> following, more)
            Left (Located (Position _ line column) msg) ->
              let pos = Position 0 (first + line - 1) column
                  suffix = if unclosed then "（未検査範囲: " <> T.pack (show first) <> " 行目からファイルの終わりまで）" else ""
                  err = diagnostic "G09001" Error (positionSpan fid src (Just pos)) ("TOML の誤りです: " <> syntaxMessage msg <> suffix)
               in (map blank item <> following, err : more)
    blank = T.map (const ' ')
    takeItem [] = ([], [], False)
    takeItem (line : rest) =
      collect [line] rest (scanRuleLine emptyRuleTokenState line)
    collect acc rest state
      | not (ruleTriple state) && ruleSquare state <= 0 && ruleCurly state <= 0 = (reverse acc, rest, False)
      | otherwise = case rest of
          [] -> (reverse acc, [], True)
          line : more ->
            collect
              (line : acc)
              more
              (scanRuleLine state line)

data RuleTokenState = RuleTokenState
  { ruleQuote :: !(Maybe Char),
    ruleTriple :: !Bool,
    ruleEscaped :: !Bool,
    ruleSquare :: !Int,
    ruleCurly :: !Int
  }

emptyRuleTokenState :: RuleTokenState
emptyRuleTokenState = RuleTokenState Nothing False False 0 0

-- | Track only delimiters outside strings and comments, once per character.
scanRuleLine :: RuleTokenState -> Text -> RuleTokenState
scanRuleLine initial input =
  let end = go initial input
   in if ruleTriple end then end else end {ruleQuote = Nothing, ruleEscaped = False}
  where
    go state remaining = case T.uncons remaining of
      Nothing -> state
      Just (c, rest)
        | ruleEscaped state -> go (state {ruleEscaped = False}) rest
        | Just q <- ruleQuote state,
          ruleTriple state,
          T.isPrefixOf (T.replicate 3 (T.singleton q)) remaining ->
            go (state {ruleQuote = Nothing, ruleTriple = False}) (T.drop 3 remaining)
        | Just q <- ruleQuote state,
          not (ruleTriple state),
          c == q ->
            go (state {ruleQuote = Nothing}) rest
        | Just '"' <- ruleQuote state,
          c == '\\' ->
            go (state {ruleEscaped = True}) rest
        | Just _ <- ruleQuote state -> go state rest
        | c == '#' -> state
        | T.isPrefixOf "\"\"\"" remaining -> go (state {ruleQuote = Just '"', ruleTriple = True}) (T.drop 3 remaining)
        | T.isPrefixOf "'''" remaining -> go (state {ruleQuote = Just '\'', ruleTriple = True}) (T.drop 3 remaining)
        | c == '"' || c == '\'' -> go (state {ruleQuote = Just c}) rest
        | c == '[' -> go (state {ruleSquare = ruleSquare state + 1}) rest
        | c == ']' -> go (state {ruleSquare = ruleSquare state - 1}) rest
        | c == '{' -> go (state {ruleCurly = ruleCurly state + 1}) rest
        | c == '}' -> go (state {ruleCurly = ruleCurly state - 1}) rest
        | otherwise -> go state rest

-- | The errors of reading TOML before the schema (Toml.parse' of toml-parser, which the package does not export).
data TomlError
  = ErrSyntax (Located String)
  | ErrSemantics (SemanticError Position)

{- | 'Toml.parse' without folding the error into a string: the syntax
errors keep their position (golem-project ADR 0007).
-}
parseToml :: Text -> Either TomlError (Table' Position)
parseToml src = do
  exprs <- either (Left . ErrSyntax) Right (parseRawToml src)
  either (Left . ErrSemantics) Right (semantics exprs)

-- | The tables of a TOML text before any schema; Nothing for an error of TOML.
readTomlTable :: Text -> Maybe (Table' Position)
readTomlTable = either (const Nothing) Just . parseToml

-- | The span of a position of toml-parser; the start of the file without one.
positionSpan :: FileId -> Text -> Maybe Position -> SrcSpan
positionSpan fid src = \case
  Just (Position _ l c)
    | Just off <- lineColToOffset (mkLineIndex src) (LineCol (l - 1) (c - 1)) -> mkSpan fid off off
  _ -> mkSpan fid 0 0

{- | Reads manifest.toml. A string with a character that cannot be written
to the output is G03028 before the schema (docs/adr ADR 0042).
-}
parseManifest :: FileId -> Text -> Either [Diagnostic] Manifest
parseManifest fid src = do
  case either (const []) (unwritableStrings fid src) (parseToml src) of
    [] -> Right ()
    ds -> Left ds
  -- G03109 and G03110 of [vars], G03121 and G03122 of page-numbering, with the errors of the schema (docs/adr/0185, docs/adr/0260)
  let raw = either (const Nothing) Just (parseToml src)
      sites = maybe [] (numberingSites fid src) raw
      varsDiags = maybe [] (varsDiagnostics fid src) raw <> maybe [] (pluginNameDiagnostics fid src) raw <> numberingDiagnostics sites
  m0 <- case decodeStrictBy "G03001" manifestCode fid src of
    Left ds -> Left (varsDiags <> ds)
    Right _ | not (null varsDiags) -> Left varsDiags
    Right m -> Right m
  let filterSites = maybe [] (filterValueSpans fid src) raw
      filters = zipWith (\f (pluginSpan, filterSpan, functionSpan) -> f {fdPluginSpan = pluginSpan, fdFilterSpan = filterSpan, fdFunctionSpan = functionSpan}) (manifestFilters m0) (filterSites <> repeat (Nothing, Nothing, Nothing))
      bookFilters = zipWith (\b (functionSpan, filterSpan) -> b {bfFunctionSpan = functionSpan, bfFilterSpan = filterSpan}) (manifestBookFilters m0) (maybe [] (bookFilterValueSpans fid src) raw <> repeat (Nothing, Nothing))
      m = m0 {manifestChapters = withNumberingSpans sites (manifestChapters m0), manifestFilters = filters, manifestBookFilters = bookFilters}
      t = manifestTargets m
      tag = mdLanguage (manifestMetadata m)
      loc = fromMaybe (mkSpan fid 0 0) (manifestValueSpan fid src ["metadata", "language"])
  production <- traverse (exactProduction fid src) (manifestProduction m)
  case maybe [] (insertDiagnostics fid src) production of
    [] -> Right ()
    ds -> Left ds
  unless (isLanguageTag tag) $
    Left [diagnostic "G03119" Error loc ("language を言語のタグの形で書きます: " <> tag)]
  if tgHtml t || not (null (tgText t)) || tgMarkdown t || isJust (tgPdf t) || isJust (tgPdfScreen t) || isJust (tgEpub t)
    then Right m {manifestProduction = production}
    else Left [diagnostic "G03138" Error (mkSpan fid 0 0) "出力ターゲットが一つもありません"]

-- | Where the values function and filter of each item of [[book-filters]] start (root ADR 0610).
bookFilterValueSpans :: FileId -> Text -> Table' Position -> [(Maybe SrcSpan, Maybe SrcSpan)]
bookFilterValueSpans fid src (MkTable top) = case Map.lookup "book-filters" top of
  Just (_, List' _ values) -> map spans values
  _ -> []
  where
    spans (Table' _ (MkTable fields)) = (value "function" fields, value "filter" fields)
    spans _ = (Nothing, Nothing)
    value key fields = positionSpan fid src . Just . valueAnn . snd <$> Map.lookup key fields

filterValueSpans :: FileId -> Text -> Table' Position -> [(Maybe SrcSpan, Maybe SrcSpan, Maybe SrcSpan)]
filterValueSpans fid src (MkTable top) = case Map.lookup "filters" top of
  Just (_, List' _ values) -> map spans values
  _ -> []
  where
    spans (Table' _ (MkTable fields)) = (value "plugin" fields, value "filter" fields, value "function" fields)
    spans _ = (Nothing, Nothing, Nothing)
    value key fields = positionSpan fid src . Just . valueAnn . snd <$> Map.lookup key fields

{- | The span of a value of manifest.toml by the keys of its tables and its
key, such as @["targets", "pdf", "pdfa"]@. The PDF version uses the
whole value (root ADR 0686); other keys use its start (docs/adr ADR 0183).
Nothing when the key is not there or the TOML does not read.
-}
manifestValueSpan :: FileId -> Text -> [Text] -> Maybe SrcSpan
manifestValueSpan fid src = manifestPathSpan fid src . map ValueKey

-- | A step of the way to a value of manifest.toml: a key of a table, or an element of an array from 0 (root ADR 0609).
data ValuePath = ValueKey !Text | ValueIndex !Int
  deriving stock (Eq, Show)

{- | 'manifestValueSpan' by keys and elements of arrays, such as
@[ValueKey "chapters", ValueIndex 1]@ (root ADR 0609).
-}
manifestPathSpan :: FileId -> Text -> [ValuePath] -> Maybe SrcSpan
manifestPathSpan fid src keys = case parseToml src of
  Left _ -> Nothing
  Right (MkTable top) -> case keys of
    ValueKey k : rest -> spanOf . Just . valueAnn <$> (Map.lookup k top >>= (`go` rest) . snd)
    _ -> Nothing
  where
    spanOf = case traverse (\case ValueKey k -> Just k; ValueIndex _ -> Nothing) keys of
      Just names | pdfVersionValueKey names -> pdfVersionValueSpan fid src
      _ -> positionSpan fid src
    go v = \case
      [] -> Just v
      ValueKey k : rest | Table' _ (MkTable kvs) <- v -> Map.lookup k kvs >>= (`go` rest) . snd
      ValueIndex i : rest | List' _ xs <- v, i >= 0, x : _ <- drop i xs -> go x rest
      _ -> Nothing

{- | 'manifestPathSpan', or the top of manifest.toml for a value that is
not there (root ADR 0609).
-}
manifestValueAt :: FileId -> Text -> [ValuePath] -> SrcSpan
manifestValueAt fid src = fromMaybe (mkSpan fid 0 0) . manifestPathSpan fid src

-- The TOML value annotation gives its start. The lexer also handles
-- multiline strings, escapes and the nested values of arrays and tables.
pdfVersionValueSpan :: FileId -> Text -> Maybe Position -> SrcSpan
pdfVersionValueSpan fid src position =
  let point = positionSpan fid src position
      start = spanStart point
      afterStart = TE.decodeUtf8 (BS.drop start (TE.encodeUtf8 src))
      end = (+ start) . BS.length . TE.encodeUtf8 . flip T.take afterStart
   in maybe point (mkSpan fid start . end) (extent afterStart)
  where
    extent t = do
      (Located _ tok, rest) <- next (Located startPos t)
      finish (change tok) rest
    finish 0 (Located (Position index _ _) _) = Just index
    finish depth rest = do
      (Located _ tok, remaining) <- next rest
      case tok of
        Lexer.TokEOF -> Nothing
        _ -> finish (depth + change tok) remaining
    next input = case Lexer.scanToken Lexer.ValueContext input of
      Right result -> Just result
      Left _ -> either (const Nothing) Just (Lexer.scanToken Lexer.TableContext input)
    change Lexer.TokSquareO = 1 :: Int
    change Lexer.TokCurlyO = 1
    change Lexer.TokSquareC = -1
    change Lexer.TokCurlyC = -1
    change _ = 0

{- | G03028 at each string of a TOML table with a character that cannot be
written to the output (docs/adr ADR 0042), in the order of the file: one
for each string, naming its first such character.
-}
unwritableStrings :: FileId -> Text -> Table' Position -> [Diagnostic]
unwritableStrings fid src = map snd . Map.toAscList . Map.fromList . inTable []
  where
    inTable path (MkTable kvs) = concat [value (path <> [ScopeKey k]) v | (k, (_, v)) <- Map.toList kvs]
    value path = \case
      Text' pos t
        | Just c <- firstUnwritable t ->
            let sp = positionSpan fid src (Just pos)
             in [(spanStart sp, diagnostic "G03028" Error sp (pathText path <> " に出力に書けない文字（" <> codePointText c <> "）があります"))]
      List' _ vs -> concat (zipWith (\i v -> value (path <> [ScopeIndex i]) v) [0 ..] vs)
      Table' _ t -> inTable path t
      _ -> []

{- | Converts toml-parser messages to diagnostics at their line, with the
code taken from the path of each message.
-}
tomlDiagnosticsBy :: ([Scope] -> Text) -> FileId -> Text -> [MatchMessage Position] -> [Diagnostic]
tomlDiagnosticsBy codeAt fid src = map one
  where
    one (MatchMessage loc path coded) =
      let (code, msg) = messageCode (codeAt path) coded
          site = case path of
            [ScopeKey a, ScopeKey b, ScopeKey c] | pdfVersionValueKey [a, b, c] -> pdfVersionValueSpan fid src loc
            _ -> positionSpan fid src loc
       in diagnostic (if msg == naturalOutOfRange then "G02103" else code) Error site (schemaMessage path msg)

{- | The code of a message of toml-parser by its cause (root ADR 0547): an
unknown key of manifest.toml and style.toml is G03136 (the codes of its
path G03001, G03006, G03017, G03020 and G03022 before), a missing key of
manifest.toml G03135 and of style.toml G03166, and a value of the wrong type G03137 in
manifest.toml and G03142 in style.toml. The other messages, and those of
the other paths, keep the code of their path.
-}
schemaCauseCode :: Text -> String -> Text
schemaCauseCode code msg
  | "unexpected key: " `isPrefixOf` msg, code `elem` ["G03001", "G03006", "G03017", "G03020", "G03022"] = "G03136"
  | "missing key: " `isPrefixOf` msg, code == "G03001" = "G03135"
  | "missing key: " `isPrefixOf` msg, code == "G03006" = "G03166"
  | wrongType = causeCode WrongType code
  | otherwise = code
  where
    wrongType = "expected " `isPrefixOf` msg && " but got " `T.isInfixOf` T.pack msg

{- | The causes that a reader of Golem knows when it rejects a value, but
whose code the path of the value decides (root ADR 0547): a value of a
wrong type and a value out of its range. Where the path is G03006 of
style.toml they are G03142 and G03143, as the same causes found by
toml-parser and by the checks after reading; a wrong type at G03001 of
manifest.toml is G03137; the other paths keep their code.
-}
data FailureCause = WrongType | OutOfRange
  deriving stock (Eq, Show)

-- | The code of a cause at the code of its path.
causeCode :: FailureCause -> Text -> Text
causeCode cause code = case (cause, code) of
  (WrongType, "G03001") -> "G03137"
  (WrongType, "G03006") -> "G03142"
  (OutOfRange, "G03006") -> "G03143"
  _ -> code

-- | The text a cause rides in, in place of a code ('withCode'); no code has it.
causeText :: FailureCause -> Text
causeText = \case
  WrongType -> "type"
  OutOfRange -> "range"

-- | A failure of a value of a known cause, as 'failAtCode'; its code is 'causeCode'.
failAtCause :: l -> FailureCause -> String -> Matcher l a
failAtCause l cause = failAt l . withCause cause

-- | A message that carries its cause, for 'failAtCause' and the failures of a table.
withCause :: FailureCause -> String -> String
withCause = withCode . causeText

{- | The code and the text of a message of toml-parser at a path of the
given code: the code a reader chose ('failAtCode'), the code of the cause a
reader knew ('failAtCause'), or else the code of the cause of a message of
toml-parser ('schemaCauseCode').
-}
messageCode :: Text -> String -> (Text, String)
messageCode code coded = case codedMessage coded of
  (Just own, msg) -> (maybe own (`causeCode` code) (lookup own [(causeText c, c) | c <- [WrongType, OutOfRange]]), msg)
  (Nothing, msg) -> (schemaCauseCode code msg, msg)

{- | A failure of a value that carries its code (root ADR 0413): the
reader that knows the cause chooses the code, where the path of the value
cannot tell the causes of one key apart. The code rides in the message of
toml-parser, between two unit separators, and 'codedMessage' takes it
out; a failure without a code takes the code of its path.
-}
failAtCode :: l -> Text -> String -> Matcher l a
failAtCode l code = failAt l . withCode code

-- | A warning of a value that carries its code, as 'failAtCode'.
warnAtCode :: l -> Text -> String -> Matcher l ()
warnAtCode l code = warnAt l . withCode code

-- | A message that carries its code, for 'failAtCode' and the failures of a table.
withCode :: Text -> String -> String
withCode code msg = codeMark : T.unpack code <> (codeMark : msg)

-- | The code of a message of 'failAtCode', and the message without it.
codedMessage :: String -> (Maybe Text, String)
codedMessage = \case
  c : rest | c == codeMark, (code, _ : msg) <- break (== codeMark) rest -> (Just (T.pack code), msg)
  msg -> (Nothing, msg)

-- | The unit separator, which no message of Golem or toml-parser contains.
codeMark :: Char
codeMark = '\US'

{- | The message of toml-parser for a negative number read as a natural
number. It is G02103 in every file of settings, the code of a negative
number at a place that takes a natural number (docs/adr ADR 0102).
-}
naturalOutOfRange :: String
naturalOutOfRange = "integer out of range for Natural"

-- | A key that takes a natural number, read as toml-parser reads a 'Natural' (docs/adr ADR 0102).
naturalOf :: Value' l -> Matcher l Natural
naturalOf = fromValue

{- | A natural number that the layout uses as an 'Int' (docs/adr ADR
0102): the field is a 'Natural', and the upper bound is checked here, where
the value has its position; one past the range of 'Int' is the message of
toml-parser for it. The bound is 2^31 - 1, the 'Int' of wasm32, on every
target, so that the native builds and golem.wasm take the same values
(docs/adr ADR 0247).
-}
naturalIntOf :: Value' l -> Matcher l Natural
naturalIntOf v =
  naturalOf v >>= \n ->
    if n > maxNaturalInt then failAtCause (valueAnn v) OutOfRange "integer out of range for Int" else pure n

-- | The largest natural number used as an 'Int': 2^31 - 1 on every target (docs/adr ADR 0247).
maxNaturalInt :: Natural
maxNaturalInt = fromIntegral (maxBound :: Int32)
