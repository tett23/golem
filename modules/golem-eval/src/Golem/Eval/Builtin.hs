{- | The built-in inline commands as a sum type (docs/adr ADR 0027), and
the built-in block commands a plugin or a name listed by @import may
override (root ADR 0453, root ADR 0471): every inline command, and every
block command but those that decide the mechanisms of Golem and @frame.
-}
module Golem.Eval.Builtin
  ( BuiltinInline (..),
    allBuiltins,
    builtinName,
    parseBuiltin,
    takesNoSlot,
    CommandSignature (..),
    InlineArgumentRule (..),
    Arguments (..),
    ProseSlots (..),
    PaginationArgument (..),
    indexRangeValues,
    TableKeywords (..),
    tableReadingKeywords,
    TableFormat (..),
    CellReading (..),
    acceptsPositionals,
    inlineSignature,
    blockSignature,
    PluginCommandName,
    pluginCommandName,
    unPluginCommandName,
    builtinBlockCommands,
    OverridableBlock (..),
    overridableBlockName,
    parseOverridableBlock,
    overridableBlockCommands,
    fixedBlockCommands,
    fixedInlineCommands,
  )
where

import Control.DeepSeq (NFData)
import Data.List (nub)
import Data.Map.Strict (Map)
import Data.Map.Strict qualified as Map
import Data.Maybe (isJust)
import Data.Text (Text)
import GHC.Generics (Generic)
import Golem.Doc.IR (BreakKind (..), IndexKind (..), NumberStyle (..), RefKind (..), locatorLabelName)
import Golem.Eval.LiteralChecks (NameRule (..))
import Golem.Parser.SourceSettings (sourceKeys)
import Golem.Project.Style.Local (charStyleKeys, gradientStyleKeys, paraStyleKeys, regexStyleKeys)
import Numeric.Natural (Natural)

{- | A built-in inline command. A plugin (overrides) or a name listed by
@import may override each of them (root ADR 0471) but those of
'fixedInlineCommands'.
-}
data BuiltinInline
  = BStrong
  | BBold
  | BItalic
  | BCode
  | BRuby
  | BKenten
  | BColor
  | BStyle
  | BWarichu
  | BUpright
  | BTcy
  | BNumberText
  | BRefNumber
  | BRefTitle
  | BRefPage
  | BNote
  | BSidenote
  | -- | an endnote, at the end of the chapter in every output (root ADR 0412)
    BEndnote
  | BIndex
  | BCite
  | BCites
  | BAki
  | BKern
  | -- | a link to an external URL (docs/adr ADR 0182)
    BLink
  | -- | a language span (docs/adr ADR 0187)
    BLang
  | -- | prose between quotation marks (root ADR 0631)
    BQuote
  | -- | a soft hyphen, U+00AD (docs/adr ADR 0272)
    BShy
  | -- | a space in the line that stretches without bound (root ADR 0491)
    BFill
  | -- | a line break at the top of a table cell (root ADR 0636)
    BBr
  | -- | a table cell joined to the cell on its left (root ADR 0636)
    BJoinLeft
  | -- | a table cell joined to the cell above it (root ADR 0636)
    BJoinUp
  | -- | a phrase spread evenly over a width (root ADR 0491)
    BDistribute
  | BIvs
  | BCid
  | BOtFeatures
  | BFontAxes
  | BFontFallback
  | BOutline
  | BHide
  | -- | a kana with a voiced sound mark (root ADR 0673)
    BDakuten
  | {- | [math] without the colon after its name; the parser reads a
    formula, [math: …] (root ADR 0784)
    -}
    BMath
  | -- | what an import could not convert, its source as a value (root ADR 0834)
    BUnconverted
  deriving stock (Eq, Ord, Show, Enum, Bounded)

-- | The built-in inline commands, in the order of builtinInlineCommands.
allBuiltins :: [BuiltinInline]
allBuiltins = [minBound .. maxBound]

builtinName :: BuiltinInline -> Text
builtinName = \case
  BStrong -> "strong"
  BBold -> "bold"
  BItalic -> "italic"
  BCode -> "code"
  BRuby -> "ruby"
  BKenten -> "kenten"
  BColor -> "color"
  BStyle -> "style"
  BWarichu -> "warichu"
  BUpright -> "upright"
  BTcy -> "tcy"
  BNumberText -> "number-text"
  BRefNumber -> "ref-number"
  BRefTitle -> "ref-title"
  BRefPage -> "ref-page"
  BNote -> "note"
  BSidenote -> "sidenote"
  BEndnote -> "endnote"
  BIndex -> "index"
  BCite -> "cite"
  BCites -> "cites"
  BAki -> "aki"
  BKern -> "kern"
  BIvs -> "ivs"
  BCid -> "cid"
  BOtFeatures -> "ot-features"
  BFontAxes -> "font-axes"
  BFontFallback -> "font-fallback"
  BOutline -> "outline"
  BDakuten -> "dakuten"
  BLink -> "link"
  BLang -> "lang"
  BQuote -> "q"
  BShy -> "shy"
  BFill -> "fill"
  BBr -> "br"
  BJoinLeft -> "join-left"
  BJoinUp -> "join-up"
  BDistribute -> "distribute"
  BHide -> "hide"
  BMath -> "math"
  BUnconverted -> "unconverted"

{- | The built-in inline commands no plugin and no listed name may override:
hide (root ADR 0589), math, whose TeX the parser reads by its name
(root ADR 0784), and unconverted, which no build in prod may lose (root ADR
0834).
-}
fixedInlineCommands :: [BuiltinInline]
fixedInlineCommands = [BHide, BMath, BUnconverted]

-- | The command of a name, the inverse of 'builtinName'.
parseBuiltin :: Text -> Maybe BuiltinInline
parseBuiltin n = Map.lookup n byName

byName :: Map Text BuiltinInline
byName = Map.fromList [(builtinName b, b) | b <- allBuiltins]

-- | Roles of the positional arguments, in their written order.
data Arguments = Arguments [Text] [Text] (Maybe Text)
  deriving stock (Eq, Show)

data ProseSlots = NoSlots | OneSlot | OptionalSlot | OneOrMoreSlots | NamedNoteSlot
  deriving stock (Eq, Show)

data InlineArgumentRule
  = FirstPositionalName !NameRule
  | KeywordName !Text !NameRule
  | PositionalUrl
  | PositionalLanguageTag
  | PositionalAkiAmount
  | PositionalDistributeWidth
  | RubySizeKeyword !Text
  | PositionalLabel
  | -- | the label of [ref-number] and the keyword of the form of its number (root ADR 0851)
    LabelAndNumberForm !Text ![(Text, RefKind)]
  | NoteLabels !Bool
  | IndexRangeKeyword ![(Text, IndexKind)]
  | CitationKeywordValues !Text
  | NumberTextStyleKeyword !Text ![(Text, NumberStyle)]
  deriving stock (Eq, Show)

indexRangeValues :: [(Text, IndexKind)]
indexRangeValues = [("begin", IndexRangeBegin), ("end", IndexRangeEnd)]

-- | The values of @form=@ of @[ref-number]@ (root ADR 0851).
refNumberForms :: [(Text, RefKind)]
refNumberForms = [("auto", RefNumber), ("full", RefNumberFull), ("bare", RefNumberBare)]

-- | The kinds of values accepted by the built-in pagination controls.
data PaginationArgument
  = PageBreakSide ![(Text, BreakKind)]
  | NoBreakLineCount
  | RequiredLineCount !Natural !Natural
  | SignedLineAdjustment !Int
  | BlankLineCount
  deriving stock (Eq, Show)

-- | File formats and modes of reading the cells of a table.
data TableFormat = TableCsv | TableTsv
  deriving stock (Eq, Show, Generic)
  deriving anyclass (NFData)

data CellReading = CellsText | CellsMarkup
  deriving stock (Eq, Show)

data TableKeywords = TableKeywords
  { tableFormatKey :: !Text,
    tableFormats :: ![(Text, TableFormat)],
    tableCellsKey :: !Text,
    tableCellReadings :: ![(Text, CellReading)]
  }
  deriving stock (Eq, Show)

-- | The lexical options of @table, shared with the evaluator.
tableReadingKeywords :: TableKeywords
tableReadingKeywords =
  TableKeywords "format" [("csv", TableCsv), ("tsv", TableTsv)] "cells" [("text", CellsText), ("markup", CellsMarkup)]

data CommandSignature = CommandSignature
  { signaturePositionals :: !Arguments,
    signatureKeywords :: ![Text],
    signatureSlots :: !ProseSlots,
    signatureBody :: !Bool,
    signatureInlineArgument :: !(Maybe InlineArgumentRule),
    signatureNaturalKeyword :: !(Maybe (Text, Natural, Natural)),
    signaturePaginationArgument :: !(Maybe PaginationArgument),
    signatureTableKeywords :: !(Maybe TableKeywords)
  }
  deriving stock (Eq, Show)

acceptsPositionals :: Arguments -> Int -> Bool
acceptsPositionals (Arguments required optional rest) count =
  count >= length required && (count <= length required + length optional || isJust rest)

-- | Commands with a G02038 for a supplied slot before inspecting arguments.
takesNoSlot :: BuiltinInline -> Bool
takesNoSlot command = command `notElem` [BAki, BKern] && signatureSlots (inlineSignature command) == NoSlots

-- | The signature of each built-in inline command (root ADR 0515).
inlineSignature :: BuiltinInline -> CommandSignature
inlineSignature = \case
  BStrong -> plain
  BBold -> plain
  BItalic -> plain
  BCode -> plain
  BRuby -> (signature (one "reading") ["side", "other", "overhang-side", "size", "align"] OneSlot) {signatureInlineArgument = Just (RubySizeKeyword "size")}
  BKenten -> (signature none ["shape"] OneSlot) {signatureInlineArgument = Just (KeywordName "shape" KentenShapeName)}
  BColor -> (signature (one "swatch") [] OneSlot) {signatureInlineArgument = Just (FirstPositionalName SwatchName)}
  BStyle -> (signature (one "style") [] OneSlot) {signatureInlineArgument = Just (FirstPositionalName CharacterStyleName)}
  BWarichu -> plain
  BUpright -> plain
  BTcy -> plain
  BNumberText ->
    (signature (one "number") ["style"] NoSlots)
      { signatureInlineArgument =
          Just (NumberTextStyleKeyword "style" [("kanji", StyleKanji), ("kanji-digits", StyleKanjiDigits), ("tcy", StyleTcy)])
      }
  BRefNumber -> (signature (one "label") ["form"] NoSlots) {signatureInlineArgument = Just (LabelAndNumberForm "form" refNumberForms)}
  BRefTitle -> reference
  BRefPage -> reference
  BNote -> note
  BSidenote -> (signature none ["label"] OneSlot) {signatureInlineArgument = Just (NoteLabels False)}
  BEndnote -> note
  BIndex ->
    (signature none ["reading", "sub", "sub-reading", "range", "see", "see-sub"] OneSlot)
      { signatureInlineArgument = Just (IndexRangeKeyword indexRangeValues)
      }
  BCite -> (signature (Arguments ["key"] [] (Just "key")) citationKeywords NoSlots) {signatureInlineArgument = Just (CitationKeywordValues "year")}
  BCites -> signature none [] OneOrMoreSlots
  BAki -> (signature (one "amount") [] NoSlots) {signatureInlineArgument = Just PositionalAkiAmount}
  BKern -> signature (one "amount") [] NoSlots
  BIvs -> signature (one "selector") ["fallback"] OneSlot
  BCid -> signature (one "cid") ["font", "collection"] OneSlot
  BOtFeatures -> signature (one "features") ["fallback"] OneSlot
  BFontAxes -> signature none ["instance", "axes"] OneSlot
  BFontFallback -> signature none ["pdf", "html", "epub"] OneSlot
  BOutline -> signature none [] OneSlot
  BDakuten -> plain
  BLink -> (signature (one "url") [] OptionalSlot) {signatureInlineArgument = Just PositionalUrl}
  BLang -> (signature (one "tag") [] OneSlot) {signatureInlineArgument = Just PositionalLanguageTag}
  BQuote -> signature (Arguments [] ["marks"] Nothing) [] OneSlot
  BShy -> signature none [] NoSlots
  BFill -> signature none [] NoSlots
  BBr -> signature none [] NoSlots
  BJoinLeft -> signature none [] NoSlots
  BJoinUp -> signature none [] NoSlots
  BHide -> signature none ["width"] OneSlot
  BMath -> plain
  BUnconverted -> signature (one "text") ["source"] NoSlots
  BDistribute -> (signature (one "width") [] OneSlot) {signatureInlineArgument = Just PositionalDistributeWidth}
  where
    signature positionals keywords slots = CommandSignature positionals keywords slots False Nothing Nothing Nothing Nothing
    none = Arguments [] [] Nothing
    one role = Arguments [role] [] Nothing
    plain = signature none [] OneSlot
    reference = (signature (one "label") [] NoSlots) {signatureInlineArgument = Just PositionalLabel}
    note = (signature (Arguments [] ["name"] Nothing) ["label"] NamedNoteSlot) {signatureInlineArgument = Just (NoteLabels True)}
    citationKeywords = map locatorLabelName [minBound .. maxBound] <> ["prefix", "suffix", "form"]

-- | The name of a plugin command that is not a built-in one.
newtype PluginCommandName = PluginCommandName Text
  deriving stock (Eq, Ord, Show)

-- | Nothing for the name of a built-in command.
pluginCommandName :: Text -> Maybe PluginCommandName
pluginCommandName n
  | Map.member n byName = Nothing
  | otherwise = Just (PluginCommandName n)

unPluginCommandName :: PluginCommandName -> Text
unPluginCommandName (PluginCommandName n) = n

{- | The built-in block commands a plugin (block-overrides) or a name
listed by @import may override (root ADR 0471): all but those of
'fixedBlockCommands'.
-}
data OverridableBlock
  = BlockToc
  | BlockIndex
  | BlockBibliography
  | BlockPrintings
  | BlockSeparator
  | BlockPageBreak
  | BlockColumnBreak
  | BlockNoPageBreak
  | BlockNeedLines
  | BlockPageLines
  | BlockBlankLine
  | BlockFigure
  | BlockTable
  | BlockListing
  | BlockStyle
  | -- | docs/adr ADR 0187
    BlockLang
  | -- | docs/adr/0263
    BlockNote
  | -- | root ADR 0412
    BlockEndnote
  | -- | root ADR 0525
    BlockPath
  | -- | root ADR 0530
    BlockMaster
  | -- | root ADR 0717
    BlockColumns
  deriving stock (Eq, Ord, Show, Enum, Bounded)

overridableBlockName :: OverridableBlock -> Text
overridableBlockName = \case
  BlockToc -> "toc"
  BlockIndex -> "index"
  BlockBibliography -> "bibliography"
  BlockPrintings -> "printings"
  BlockSeparator -> "separator"
  BlockPageBreak -> "page-break"
  BlockColumnBreak -> "column-break"
  BlockNoPageBreak -> "no-page-break"
  BlockNeedLines -> "need-lines"
  BlockPageLines -> "page-lines"
  BlockBlankLine -> "blank-line"
  BlockFigure -> "figure"
  BlockTable -> "table"
  BlockListing -> "listing"
  BlockStyle -> "style"
  BlockLang -> "lang"
  BlockNote -> "note"
  BlockEndnote -> "endnote"
  BlockPath -> "path"
  BlockMaster -> "master"
  BlockColumns -> "columns"

-- | The overridable block command of a name, the inverse of 'overridableBlockName'.
parseOverridableBlock :: Text -> Maybe OverridableBlock
parseOverridableBlock n = lookup n [(overridableBlockName b, b) | b <- [minBound .. maxBound]]

-- | The names of the overridable block commands (root ADR 0471).
overridableBlockCommands :: [Text]
overridableBlockCommands = map overridableBlockName [minBound .. maxBound]

{- | The names of the built-in block commands, the file settings and the
attributes among them (docs/adr/0122): the overridable ones, then the
fixed ones (root ADR 0471). A plugin provides a block command of one of
these names only to override an overridable one by block-overrides.
-}
builtinBlockCommands :: [Text]
builtinBlockCommands = overridableBlockCommands <> fixedBlockCommands

{- | The names of the built-in block commands that neither a plugin nor a
listed name may override (root ADR 0471), the names G02270 counts: those
that decide the mechanisms of Golem, which the evaluation reads before
every other command (the imports, the variables, the channels, the file
settings, the definitions of styles and the attributes of a group), and
@frame, without which nothing is set.
-}
fixedBlockCommands :: [Text]
fixedBlockCommands =
  [ "import",
    "set",
    "channel",
    "manifest",
    "style-def",
    -- docs/adr ADR 0272
    "hyphenation-exceptions",
    "label",
    "toc-title",
    "number",
    "nonumber",
    "notoc",
    "caption",
    -- docs/adr/0262
    "column-widths",
    -- root ADR 0526
    -- root ADR 0438
    "frame",
    "hide",
    -- the parser reads the caption of a tikz fence by its name (root ADR 0784)
    "math",
    -- root ADR 0834
    "unconverted"
  ]

-- | The source-level signatures of block commands (root ADR 0515).
blockSignature :: Text -> Maybe CommandSignature
blockSignature name = Map.lookup name blockSignatures

blockSignatures :: Map Text CommandSignature
blockSignatures =
  Map.fromList
    [ ("toc", (body noArguments ["depth"]) {signatureNaturalKeyword = Just ("depth", 1, 6)}),
      ("index", noArguments),
      ("bibliography", noArguments),
      ("printings", noArguments),
      ("separator", required "name"),
      ("page-break", pagination (optional "side") (PageBreakSide [("recto", BreakRecto), ("verso", BreakVerso)])),
      ("column-break", noArguments),
      ("no-page-break", pagination (optional "lines") NoBreakLineCount),
      ("need-lines", pagination (required "lines") (RequiredLineCount 1 999999999)),
      ("page-lines", pagination (required "adjustment") (SignedLineAdjustment 9)),
      ("blank-line", pagination (optional "lines") BlankLineCount),
      ("figure", body (optional "path") ["alt", "web", "page", "width", "wrap", "rotate", "outline", "split", "spread", "extent", "caption-position", "caption-align", "caption-gap", "halftone", "align", "space-before", "space-after"]),
      ( "table",
        (withKeywords (required "path") [tableFormatKey tableReadingKeywords, "align", tableCellsKey tableReadingKeywords])
          { signatureTableKeywords = Just tableReadingKeywords
          }
      ),
      ("listing", withKeywords (required "path") ["lang", "lines", "numbers", "file", "highlight", "diff", "callouts", "conflict-example"]),
      ("style", body (required "name") (filter (/= "based-on") paraStyleKeys)),
      ("lang", body (required "tag") []),
      ("note", body (required "name") []),
      ("endnote", body (required "name") []),
      ("path", keywords ["d", "unit", "x-from", "fill"]),
      ("master", required "name"),
      ("columns", optional "name"),
      ("import", signature (Arguments ["path", "import"] [] (Just "import"))),
      ("set", signature (Arguments ["name", "value"] [] Nothing)),
      ("channel", withKeywords (required "name") ["style"]),
      ("manifest", keywords (map fst sourceKeys)),
      ("style-def", withKeywords (signature (Arguments ["kind", "name"] [] Nothing)) (nub (charStyleKeys <> paraStyleKeys <> regexStyleKeys <> gradientStyleKeys))),
      ("hyphenation-exceptions", signature (Arguments ["language", "word"] [] (Just "word"))),
      ("label", required "name"),
      ("toc-title", required "title"),
      ("number", required "number"),
      ("nonumber", noArguments),
      ("notoc", noArguments),
      ("math", noArguments),
      ("unconverted", keywords ["source"]),
      ("caption", required "caption"),
      ("column-widths", signature (Arguments ["width"] [] (Just "width"))),
      ("table-style", required "name"),
      ("hide", body noArguments ["page", "x", "y", "width", "height"]),
      ("frame", body (signature (Arguments ["name"] ["content"] Nothing)) [])
    ]
  where
    signature positionals = CommandSignature positionals [] NoSlots False Nothing Nothing Nothing Nothing
    pagination sig rule = sig {signaturePaginationArgument = Just rule}
    noArguments = signature (Arguments [] [] Nothing)
    required role = signature (Arguments [role] [] Nothing)
    optional role = signature (Arguments [] [role] Nothing)
    withKeywords sig keys = sig {signatureKeywords = keys}
    keywords = withKeywords noArguments
    body sig keys = sig {signatureBody = True, signatureKeywords = keys}
