{-# LANGUAGE DeriveFunctor #-}

{- | The semantic IR (golem-doc ADR 0001): evaluated content with no
geometry. The canonical definition is schema/golem-doc.cddl; these types
mirror it and are checked against it by round-trip tests.
-}
module Golem.Doc.IR
  ( abiVersion,
    pluginImagePrefix,
    pluginImageOutput,
    inInt64,
    Document (..),
    Block (..),
    BlockBody (..),
    MathBlockBody (..),
    MathRow (..),
    MathExpr (..),
    TheoremHead (..),
    TheoremTitle (..),
    StyleRef (..),
    StyleValue (..),
    styleNamed,
    styleRefNameOf,
    mapStyleRefs,
    keyedStyleRefs,
    PathRef (..),
    PathDecl (..),
    pathNumbers,
    BreakKind (..),
    PageControl (..),
    keepsPageBreak,
    StackRole (..),
    stackRole,
    ListItem (..),
    itemNumbers,
    DefGroup (..),
    Alignment (..),
    Table (..),
    plainTable,
    ColumnWidth (..),
    columnAbsolute,
    columnAbsoluteSp,
    HeadingAttrs (..),
    noHeadingAttrs,
    ChannelBlock (..),
    ChannelItem (..),
    ChannelOrder (..),
    ChannelDecl (..),
    Code (..),
    CodeLine (..),
    DiffMark (..),
    codeText,
    Figure (..),
    FigureSource (..),
    LocatedText (..),
    figureFileSource,
    Wrap (..),
    FigurePlacement (..),
    noPlacement,
    FigureCaptionPosition (..),
    FigureCaptionAlign (..),
    figureCaptionPositionNames,
    figureCaptionAlignNames,
    defaultFigureCaptionAlign,
    FigureExtent (..),
    figureExtentNames,
    TextArt (..),
    InlineF (..),
    UnitAttrs (..),
    UnitClass (..),
    UnitVertical (..),
    QuoteSide (..),
    splitInitialText,
    AkiAmount (..),
    pageHideCommands,
    withTocBodies,
    overTocBody,
    InlineBox (..),
    InlineBoxKind (..),
    akiAbsolute,
    akiAbsoluteSp,
    Inline,
    InlineNoRuby,
    RubyAnnotation (..),
    RubyAdjacent (..),
    rubyAdjacentNames,
    rubyRuns,
    RubyOptions (..),
    RubySide (..),
    RubyOverhangSide (..),
    RubySize (..),
    defaultRubyOptions,
    NumberStyle (..),
    TcyContent (..),
    TcyPart (..),
    plainTcy,
    VerticalNumbers (..),
    verticalStyleOf,
    verticalNumbersNamed,
    RefKind (..),
    IndexEntry (..),
    IndexKind (..),
    SeeKind (..),
    CiteItem (..),
    citationYearOnly,
    citeInlines,
    Locator (..),
    LocatorLabel (..),
    locatorLabelName,
    locatorLabelNamed,
    LocatorValue (..),
    DeferredExpr (..),
    noRuby,
    isLineBreak,
    splitAtLineBreaks,
    CellJoin (..),
    cellJoin,
    CellSpan (..),
    JoinError (..),
    joinSpans,
    tableSpans,
    withoutAnchors,
    noteParagraphs,
    noteBody,
    mapNoteBody,
  )
where

import Control.DeepSeq (NFData)
import Control.Monad (join)
import Data.ByteString qualified as BS
import Data.Int (Int64)
import Data.List.NonEmpty (NonEmpty, nonEmpty)
import Data.List.NonEmpty qualified as NE
import Data.Map.Strict (Map)
import Data.Map.Strict qualified as Map
import Data.Maybe (catMaybes, fromMaybe, isJust)
import Data.String (IsString (..))
import Data.Text (Text)
import Data.Text qualified as T
import Data.Text.Encoding qualified as TE
import Data.Void (Void)
import GHC.Generics (Generic)
import Golem.Length (Sp (..))
import Golem.Parser.AST qualified as AST
import Golem.Syntax.SameKey (SameKey)
import Golem.Syntax.Span
import Golem.Unicode.Grapheme (graphemeClusters)
import Numeric.Natural (Natural)

{- | Whether an integer is within the CDDL @int64@ (golem-doc ADR 0006):
from -2^63 to 2^63 - 1, the range of the integers of the IR, on every
target (docs/adr ADR 0247).
-}
inInt64 :: Integer -> Bool
inInt64 n = n >= toInteger (minBound :: Int64) && n <= toInteger (maxBound :: Int64)

{- | The ABI version shared with plugins. It goes up by one when the ABI
changes after the release that has it, and at most once between two
releases (docs/adr ADR 0052); scripts/ci/abi-version.sh checks it.
-}
abiVersion :: Int
abiVersion = 9

{- | The source of a figure whose image a plugin made (docs/adr/0123):
this prefix, the SHA-256 of the bytes in hexadecimal and the extension.
It has ://, so a path of the source written so is a URL (G02060), never a
file of the project.
-}
pluginImagePrefix :: Text
pluginImagePrefix = "golem-plugin-image://"

-- | Where HTML and EPUB put the image of such a figure: images/golem-plugin/<SHA-256>.<extension>.
pluginImageOutput :: Text -> Maybe Text
pluginImageOutput src = ("images/golem-plugin/" <>) <$> T.stripPrefix pluginImagePrefix src

data Document = Document
  { docFile :: !FileId,
    docBlocks :: ![Block]
  }
  deriving stock (Eq, Show, Generic)
  deriving anyclass (NFData)

data Block = Block
  { blockSpan :: !SrcSpan,
    blockLabel :: !(Maybe Text),
    -- | the language of the block, as written with @lang (docs/adr ADR 0187)
    blockLang :: !(Maybe Text),
    blockBody :: !BlockBody
  }
  deriving stock (Eq, Show, Generic)
  deriving anyclass (NFData, SameKey)

data BlockBody
  = -- | a paragraph and its paragraph style; Nothing is body (docs/adr ADR 0005)
    Paragraph !(Maybe StyleRef) [Inline]
  | Heading !Int HeadingAttrs [Inline]
  | BulletList [ListItem]
  | OrderedList [ListItem]
  | DefList [DefGroup]
  | -- | a table (docs/adr/0262)
    TableBlock !Table
  | -- | a code block (golem-driver ADR 0023)
    CodeBlock !Code
  | FigureBlock Figure
  | ChannelOutput ChannelBlock
  | -- | a forced break before what follows (docs/adr ADR 0017)
    ForcedBreak !BreakKind
  | -- | a manual control of page breaks (docs/adr ADR 0030)
    PageControl !PageControl
  | -- | blank lines before what follows (docs/adr ADR 0046)
    BlankLines !Int64
  | -- | a named project separator, resolved after all filters (root ADR 0398)
    Separator !Text
  | -- | a text frame named in style.toml, holding paragraphs; it takes no room in the flow (root ADR 0438)
    FrameBlock !Text [Block]
  | -- | a quote: its paragraphs, in the flow as paragraphs (root ADR 0696)
    QuoteBlock [Block]
  | -- | a table of contents set by hand (root ADR 0850): the depth of @toc, and the blocks the PDF sets; one without a body is a 'ChannelOutput'
    TocBlock !Int !(NonEmpty Block)
  | -- | a display math block (root ADR 0700)
    MathBlock !MathBlockBody
  | -- | a theorem paragraph with its style, head, and body (root ADR 0700)
    TheoremBlock !StyleRef !TheoremHead [Inline]
  | -- | a path of the manuscript (root ADR 0525); it takes no room in the flow
    PathBlock !PathRef
  | -- | the master page of [masters] of the pages after it in its file; it takes no room in the flow (root ADR 0530)
    MasterBlock !Text
  | -- | A black rectangle in the flow, with no retained source content.
    HideBlock !(Maybe AkiAmount) !AkiAmount
  | -- | A rectangle on a physical PDF page, from the top-left of the trim.
    HidePage !Int !Sp !Sp !Sp !Sp
  | -- | a picture drawn with characters, set as a figure of its glyphs' outlines (root ADR 0602)
    TextArtBlock !TextArt
  deriving stock (Eq, Show, Generic)
  deriving anyclass (NFData, SameKey)

{- | A picture drawn with characters (root ADR 0602): its lines, one per
line of the source; the font role of both scripts (Nothing: @code@, or the
body role without it); its reading; and the least scale it should take,
more than 0 and at most 1.
-}
data TextArt = TextArt
  { taLines :: ![Text],
    taFont :: !(Maybe Text),
    taAlt :: !(Maybe Text),
    taMinScale :: !Rational
  }
  deriving stock (Eq, Show, Generic)
  deriving anyclass (NFData, SameKey)

-- | A display math block in the semantic IR (root ADR 0700).
data MathBlockBody = MathBlockBody
  { mathBlockSource :: !Text,
    mathBlockEnvironment :: !Text,
    mathBlockRows :: ![MathRow]
  }
  deriving stock (Eq, Show, Generic)
  deriving anyclass (NFData, SameKey)

-- | A row of a display math block (root ADR 0700, root ADR 0702).
data MathRow = MathRow
  { mathRowSpan :: !SrcSpan,
    mathRowSource :: !Text,
    mathRowCells :: ![MathExpr],
    mathRowNumbered :: !Bool,
    mathRowTag :: !(Maybe Text),
    mathRowLabel :: !(Maybe Text)
  }
  deriving stock (Eq, Show, Generic)
  deriving anyclass (NFData, SameKey)

-- | A structured math expression in the semantic IR (root ADR 0700).
data MathExpr
  = MathAtom !Text
  | MathSeq ![MathExpr]
  | MathOp !Text ![MathExpr]
  | MathScript !MathExpr !(Maybe MathExpr) !(Maybe MathExpr)
  | MathMatrix !Text ![[MathExpr]]
  deriving stock (Eq, Show, Generic)
  deriving anyclass (NFData, SameKey)

-- | The head of a theorem paragraph (root ADR 0700).
data TheoremHead = TheoremHead
  { -- | the word and the number of the head; Nothing for a paragraph that goes on with a theorem, which only the assembly makes (root ADR 0783)
    thTitle :: !(Maybe TheoremTitle),
    thQed :: !Bool
  }
  deriving stock (Eq, Show, Generic)
  deriving anyclass (NFData, SameKey)

-- | The word and the number at the head of a theorem (root ADR 0783).
data TheoremTitle = TheoremTitle
  { ttName :: !Text,
    ttNumber :: !(Maybe Text)
  }
  deriving stock (Eq, Show, Generic)
  deriving anyclass (NFData, SameKey)

{- | A path of the manuscript in the semantic IR (root ADR 0525). After
the evaluation, only its number in its source file is left: the number of
a row of the table of the shapes of the manuscript, which holds its
coordinates for the layout IR. A plugin and Emet may give a path declared
by its data instead, which Golem checks as @path and puts in that table
when it takes it, leaving the number.
-}
data PathRef
  = -- | the number of the path in its source file, from 1 in the order of the evaluation
    PathNumber !Int
  | PathDeclared !PathDecl
  | PathPainted !PathDecl !Text
  deriving stock (Eq, Show, Generic)
  deriving anyclass (NFData, SameKey)

{- | A path declared by a plugin or Emet (root ADR 0525): the path data
(d), the unit of its coordinates, where its x is measured from (x-from),
and the name of its line style, if it has one, as @path and the @style
before it write them.
-}
data PathDecl = PathDecl
  { pathDeclData :: !Text,
    pathDeclUnit :: !Text,
    pathDeclXFrom :: !Text,
    pathDeclStyle :: !(Maybe Text)
  }
  deriving stock (Eq, Show, Generic)
  deriving anyclass (NFData, SameKey)

{- | The numbers of the paths of the blocks in the number form, at any
depth, in order (root ADR 0525).
-}
pathNumbers :: [Block] -> [Int]
pathNumbers = concatMap blk
  where
    blk b = case blockBody b of
      PathBlock (PathNumber n) -> [n]
      BulletList items -> concatMap (concatMap blk . itemBlocks) items
      OrderedList items -> concatMap (concatMap blk . itemBlocks) items
      DefList gs -> concatMap (concatMap (concatMap blk) . dgDefs) gs
      FigureBlock fig -> concatMap blk (figCaption fig)
      FrameBlock _ bs -> concatMap blk bs
      QuoteBlock bs -> concatMap blk bs
      TocBlock _ bs -> concatMap blk bs
      _ -> []

{- | The paragraph style of a paragraph or of the cells of a table (root
ADR 0467): the name of the style and the keys of the named arguments of
@style over it, a table of key and value. A reference with no keys is the
style itself, as before the ADR; one with keys is a style without a name
based on the named one. Two references are the same style when the names
and the tables are equal.
-}
data StyleRef = StyleRef
  { styleRefName :: !Text,
    styleRefKeys :: !(Map Text StyleValue)
  }
  deriving stock (Eq, Ord, Show, Generic)
  deriving anyclass (NFData, SameKey)

-- | A value of a key of 'StyleRef', as written: a word or a string (root ADR 0467).
data StyleValue = StyleWord !Text | StyleString !Text
  deriving stock (Eq, Ord, Show, Generic)
  deriving anyclass (NFData, SameKey)

-- | A name written as a string literal is the style without keys.
instance IsString StyleRef where
  fromString = styleNamed . T.pack

-- | The style of this name without keys.
styleNamed :: Text -> StyleRef
styleNamed n = StyleRef n Map.empty

-- | The name of the paragraph style of a reference; Nothing stays Nothing.
styleRefNameOf :: Maybe StyleRef -> Maybe Text
styleRefNameOf = fmap styleRefName

{- | Each paragraph style of the blocks, of their lists, definitions,
figure captions and frames too: those of the paragraphs and of the cells
of the tables (root ADR 0467).
-}
mapStyleRefs :: (StyleRef -> StyleRef) -> [Block] -> [Block]
mapStyleRefs f = map blk
  where
    blk b = b {blockBody = body (blockBody b)}
    body = \case
      Paragraph st is -> Paragraph (f <$> st) is
      TableBlock t -> TableBlock t {tableStyle = f <$> tableStyle t}
      BulletList items -> BulletList [i {itemBlocks = map blk (itemBlocks i)} | i <- items]
      OrderedList items -> OrderedList [i {itemBlocks = map blk (itemBlocks i)} | i <- items]
      DefList gs -> DefList [DefGroup ts (map (map blk) ds) | DefGroup ts ds <- gs]
      FigureBlock fig -> FigureBlock fig {figCaption = map blk (figCaption fig)}
      FrameBlock name bs -> FrameBlock name (map blk bs)
      QuoteBlock bs -> QuoteBlock (map blk bs)
      TocBlock depth bs -> TocBlock depth (fmap blk bs)
      TheoremBlock st hd is -> TheoremBlock (f st) hd is
      other -> other

{- | The paragraph styles with keys of the blocks, in the order of the
blocks, each once (root ADR 0467): the styles without a name, as
'mapStyleRefs' finds them.
-}
keyedStyleRefs :: [Block] -> [StyleRef]
keyedStyleRefs = foldl (\seen r -> if r `elem` seen then seen else seen <> [r]) [] . concatMap blk
  where
    blk b = case blockBody b of
      Paragraph st _ -> keyed st
      TableBlock t -> keyed (tableStyle t)
      BulletList items -> concatMap (concatMap blk . itemBlocks) items
      OrderedList items -> concatMap (concatMap blk . itemBlocks) items
      DefList gs -> concatMap (concatMap (concatMap blk) . dgDefs) gs
      FigureBlock fig -> concatMap blk (figCaption fig)
      FrameBlock _ bs -> concatMap blk bs
      QuoteBlock bs -> concatMap blk bs
      TocBlock _ bs -> concatMap blk bs
      TheoremBlock st _ _ -> keyed (Just st)
      _ -> []
    keyed = \case
      Just r | not (Map.null (styleRefKeys r)) -> [r]
      _ -> []

{- | A manual control of page breaks (docs/adr ADR 0030): no break
between the blocks around, go on in the next column unless this many
grid lines are free, or change the grid lines of the current column;
or set what follows in a set of columns of [column-sets] by its name, or
in the columns of the page without one (root ADR 0717).
-}
data PageControl = NoBreak | NoBreakLines !Natural | NeedLines !Int | AdjustLines !Int | ColumnSwitch !(Maybe Text)
  deriving stock (Eq, Show, Generic)
  deriving anyclass (NFData, SameKey)

keepsPageBreak :: PageControl -> Bool
keepsPageBreak NoBreak = True
keepsPageBreak (NoBreakLines n) = n > 0
keepsPageBreak _ = False

-- | Role of a block in a stacked boundary run (root ADR 0740).
data StackRole
  = -- | 'ForcedBreak': starts the following content at a new page or column
    RoleHardBreak
  | -- | 'PageControl': page-break constraint, line request, line adjustment, or column switch
    RoleSoftControl
  | -- | 'BlankLines': vertical gap before the following content
    RoleVerticalGap
  | -- | 'Separator' and any other content block: breaks a stacked boundary run
    RoleBarrier
  deriving stock (Eq, Show)

-- | Classify a block body into its role in a stacked boundary run (root ADR 0740).
stackRole :: BlockBody -> StackRole
stackRole = \case
  ForcedBreak _ -> RoleHardBreak
  PageControl _ -> RoleSoftControl
  BlankLines _ -> RoleVerticalGap
  _ -> RoleBarrier

-- | The kind of a forced break (docs/adr ADR 0017).
data BreakKind = BreakPage | BreakRecto | BreakVerso | BreakColumn
  deriving stock (Eq, Ord, Show, Enum, Bounded, Generic)
  deriving anyclass (NFData, SameKey)

data ListItem = ListItem
  { itemNumber :: !(Maybe Natural), -- explicit @number (docs/adr ADR 0102)
    itemBlocks :: ![Block]
  }
  deriving stock (Eq, Show, Generic)
  deriving anyclass (NFData, SameKey)

{- | The numbers of the items of a numbered list (golem-driver ADR 0013):
an item with @number N is N, and the items after it count on from N.
-}
itemNumbers :: [ListItem] -> [Integer]
itemNumbers = go 1
  where
    go _ [] = []
    go next (ListItem n _ : rest) = let k = maybe next toInteger n in k : go (k + 1) rest

data DefGroup = DefGroup
  { dgTerms :: [[Inline]],
    dgDefs :: [[Block]]
  }
  deriving stock (Eq, Show, Generic)
  deriving anyclass (NFData, SameKey)

data Alignment = AlignDefault | AlignLeft | AlignCenter | AlignRight
  deriving stock (Eq, Show, Enum, Bounded, Generic)
  deriving anyclass (NFData, SameKey)

{- | A table (docs/adr/0262): the alignments of its columns, their widths,
its caption and whether it goes without a table number, the paragraph
style of its cells, its header row and its body rows, the name of its
table style and whether it has a rule row (root ADR 0637).
-}
data Table = Table
  { tableAligns :: ![Alignment],
    -- | the width of each column; [] when no column has a width (all are auto)
    tableWidths :: ![ColumnWidth],
    -- | the caption; a table with a caption has a table number unless tableNoNumber
    tableCaption :: !(Maybe [Inline]),
    tableNoNumber :: !Bool,
    -- | the paragraph style of the cells; Nothing is the built-in table
    tableStyle :: !(Maybe StyleRef),
    tableHeader :: ![[Inline]],
    tableRows :: ![[[Inline]]],
    -- | the name of the table style of its rules (root ADR 0526); Nothing is that of [tables] table-style
    tableStyleName :: !(Maybe Text),
    {- | whether the table has a rule row (|---|) after its header row, as one
    written with | in the source has (root ADR 0637): the host's alone, not
    in the CBOR of plugins nor in the tables of Emet. The host carries it
    through Emet for a table that came in (root ADR 0695); the tables that
    plugins return and those that Emet makes have False. The numbers of the
    rows in diagnostics count it
    -} tableRuleRow :: !Bool
  }
  deriving stock (Eq, Show, Generic)
  deriving anyclass (NFData, SameKey)

-- | A table without widths, caption or paragraph style: what a table was before docs/adr/0262.
plainTable :: [Alignment] -> [[Inline]] -> [[[Inline]]] -> Table
plainTable al h rows = Table al [] Nothing False Nothing h rows Nothing False

-- | The width of a column of a table (docs/adr/0262).
data ColumnWidth
  = ColumnAuto
  | -- | in zw of the cells' paragraph style
    ColumnZw !Rational
  | ColumnAbs !Sp
  | -- | in percent of the width the columns share
    ColumnPercent !Rational
  deriving stock (Eq, Show, Generic)
  deriving anyclass (NFData, SameKey)

data HeadingAttrs = HeadingAttrs
  { haTocTitle :: !(Maybe [Inline]),
    haNumber :: !(Maybe Natural),
    haNoNumber :: !Bool,
    haNoToc :: !Bool
  }
  deriving stock (Eq, Show, Generic)
  deriving anyclass (NFData, SameKey)

noHeadingAttrs :: HeadingAttrs
noHeadingAttrs = HeadingAttrs Nothing Nothing False False

{- | The list of a channel at its place: the table of contents, the index,
the bibliography, or a channel of a plugin with the paragraph style of its
entries (golem-doc ADR 0007).
-}
data ChannelBlock = TocOutput !Int | IndexOutput | BibliographyOutput | CustomOutput !Text !(Maybe Text)
  deriving stock (Eq, Show, Generic)
  deriving anyclass (NFData, SameKey)

{- | An item a plugin sends to a channel of its own (golem-doc ADR 0007):
the channel, the key that makes items one entry, the reading of a channel
in reading order, and the body of the entry. It shows nothing where it is.
-}
data ChannelItem = ChannelItemData
  { ciChannel :: !Text,
    ciKey :: !(Maybe Text),
    ciReading :: !(Maybe Text),
    ciBody :: ![Inline]
  }
  deriving stock (Eq, Show, Generic)
  deriving anyclass (NFData, SameKey)

-- | How the entries of a channel of a plugin are ordered (golem-doc ADR 0007).
data ChannelOrder = OrderDocument | OrderReading
  deriving stock (Eq, Show, Enum, Bounded, Generic)
  deriving anyclass (NFData)

{- | A channel a plugin declares (golem-doc ADR 0007): its name, the order
of its entries, and whether an entry shows where its items are.
-}
data ChannelDecl = ChannelDecl
  { channelName :: !Text,
    channelOrder :: !ChannelOrder,
    channelLocators :: !Bool
  }
  deriving stock (Eq, Show, Generic)
  deriving anyclass (NFData)

{- | A code block (golem-driver ADR 0023): its language, whether it has
line numbers (Nothing: [code] line-numbers decides), its file name, its
caption, whether it is a diff, and its lines as the evaluation read them.
-}
data Code = Code
  { codeLang :: !(Maybe Text),
    -- | where the language is written, for the warning of root ADR 0856; Nothing when a function or a filter made the block. The IR of the plugins and of Emet does not have it.
    codeLangSpan :: !(Maybe SrcSpan),
    codeNumbers :: !(Maybe Bool),
    codeFile :: !(Maybe Text),
    codeCaption :: !(Maybe [Inline]),
    codeDiff :: !Bool,
    codeLines :: ![CodeLine],
    -- | whether a code block with a caption takes no listing number (docs/adr/0200)
    codeNoNumber :: !Bool
  }
  deriving stock (Eq, Show, Generic)
  deriving anyclass (NFData, SameKey)

-- | The mark of a line of a diff.
data DiffMark = DiffAdded | DiffRemoved | DiffContext
  deriving stock (Eq, Show, Enum, Bounded, Generic)
  deriving anyclass (NFData, SameKey)

{- | A line of code: its text without the diff mark and the callouts, its
number (Nothing for a removed line), its diff mark (Nothing when the code
is not a diff), whether it is highlighted, its callouts, and where its
text is in the source (docs/adr/0218).
-}
data CodeLine = CodeLine
  { clText :: !Text,
    clNumber :: !(Maybe Natural),
    clDiff :: !(Maybe DiffMark),
    clHighlight :: !Bool,
    clCallouts :: ![Int],
    -- | the text in the source, from after the diff mark to the end of the line before the callouts are taken off; Nothing for a line of @listing or of an Emet function (docs/adr/0218)
    clSpan :: !(Maybe SrcSpan)
  }
  deriving stock (Eq, Show, Generic)
  deriving anyclass (NFData, SameKey)

-- | The text of the lines of code, joined by newlines.
codeText :: Code -> Text
codeText = T.intercalate "\n" . map clText . codeLines

data Wrap = WrapStart | WrapEnd
  deriving stock (Eq, Show, Enum, Bounded, Generic)
  deriving anyclass (NFData, SameKey)

data LocatedText = LocatedText
  { locSpan :: !SrcSpan,
    locText :: !Text
  }
  deriving stock (Eq, Show, Generic)
  deriving anyclass (NFData, SameKey)

data FigureSource
  = FigureFile !Text
  | FigureTikz
      { ftBody :: ![LocatedText],
        ftOptions :: !(Maybe LocatedText)
      }
  deriving stock (Eq, Show, Generic)
  deriving anyclass (NFData, SameKey)

figureFileSource :: FigureSource -> Maybe Text
figureFileSource = \case
  FigureFile path -> Just path
  FigureTikz {} -> Nothing

data Figure = Figure
  { figSource :: !FigureSource,
    figWeb :: !(Maybe Text),
    figAlt :: !Text,
    figWrap :: !(Maybe Wrap),
    figWidth :: !(Maybe Text),
    figCaption :: ![Block],
    -- | the page of a PDF figure, from 1 (golem-pdf ADR 0008)
    figPage :: !(Maybe Natural),
    -- | whether the PDF turns the figure and its caption onto a page of their own (golem-driver ADR 0034)
    figRotate :: !Bool,
    -- | whether the figure takes no figure number (docs/adr/0200)
    figNoNumber :: !Bool,
    -- | the name of the outline in style.toml a wrapped figure wraps along (root ADR 0464)
    figOutline :: !(Maybe Text),
    -- | where the figure and its caption go, as written (root ADR 0509)
    figPlacement :: !FigurePlacement
  }
  deriving stock (Eq, Show, Generic)
  deriving anyclass (NFData, SameKey)

{- | The arguments of a figure that place it and its caption, as written
(root ADR 0509): Nothing for an argument not written, which [figures] of
style.toml gives.
-}
data FigurePlacement = FigurePlacement
  { fpCaptionPosition :: !(Maybe FigureCaptionPosition),
    fpCaptionAlign :: !(Maybe FigureCaptionAlign),
    -- | the gap between the image and its caption, a dimension as written
    fpCaptionGap :: !(Maybe Text),
    -- | how many equal parts the image is cut into across the lines, 2 or more
    fpSplit :: !(Maybe Natural),
    -- | whether the figure is set across the two pages of a spread
    fpSpread :: !Bool,
    -- | the page area the figure covers on a page of its own
    fpExtent :: !(Maybe FigureExtent),
    -- | The halftone preset to apply to the placed image in PDF for print.
    fpHalftone :: !(Maybe Text),
    -- | Figure alignment and spacing (root ADR 0641).
    fpAlign :: !(Maybe FigureCaptionAlign),
    fpSpaceBefore :: !(Maybe Text),
    fpSpaceAfter :: !(Maybe Text)
  }
  deriving stock (Eq, Show, Generic)
  deriving anyclass (NFData, SameKey)

-- | A figure without the arguments of root ADR 0509.
noPlacement :: FigurePlacement
noPlacement = FigurePlacement Nothing Nothing Nothing Nothing False Nothing Nothing Nothing Nothing Nothing

-- | What a figure of a page of its own covers (root ADR 0509): the trimmed page, or the page with its bleed.
data FigureExtent = ExtentTrim | ExtentBleed
  deriving stock (Eq, Show, Enum, Bounded, Generic)
  deriving anyclass (NFData, SameKey)

-- | The values of extent, by their names.
figureExtentNames :: [(Text, FigureExtent)]
figureExtentNames = [("trim", ExtentTrim), ("bleed", ExtentBleed)]

-- | Where the caption of a figure goes (root ADR 0509): before, after or beside the image.
data FigureCaptionPosition = FigCaptionAbove | FigCaptionBelow | FigCaptionSide
  deriving stock (Eq, Show, Enum, Bounded, Generic)
  deriving anyclass (NFData, SameKey)

-- | How the lines of the caption of a figure are aligned (root ADR 0509).
data FigureCaptionAlign = FigCaptionStart | FigCaptionCenter | FigCaptionEnd
  deriving stock (Eq, Show, Enum, Bounded, Generic)
  deriving anyclass (NFData, SameKey)

-- | The values of caption-position, by their names.
figureCaptionPositionNames :: [(Text, FigureCaptionPosition)]
figureCaptionPositionNames = [("above", FigCaptionAbove), ("below", FigCaptionBelow), ("side", FigCaptionSide)]

-- | The values of caption-align, by their names.
figureCaptionAlignNames :: [(Text, FigureCaptionAlign)]
figureCaptionAlignNames = [("start", FigCaptionStart), ("center", FigCaptionCenter), ("end", FigCaptionEnd)]

{- | The alignment of the caption of a figure that neither the figure nor
[figures] writes, by where the caption goes (root ADR 0645): centred
before or after the image, at the start beside it.
-}
defaultFigureCaptionAlign :: FigureCaptionPosition -> FigureCaptionAlign
defaultFigureCaptionAlign = \case
  FigCaptionSide -> FigCaptionStart
  _ -> FigCaptionCenter

{- | Inline content. With @r = ()@ every constructor is available; with
@r = Void@ the 'Ruby' constructor cannot be built, which is how ruby
inside ruby is ruled out by the type.
-}
data InlineF r
  = Text !SrcSpan Text
  | -- | a ruby: one base and one reading (root ADR 0511)
    Ruby !SrcSpan !r !RubyAnnotation
  | Kenten !SrcSpan !(Maybe Text) [InlineF r]
  | Color !SrcSpan !Text [InlineF r]
  | CharStyle !SrcSpan !Text [InlineF r]
  | Tcy !SrcSpan !TcyContent
  | Warichu !SrcSpan Text
  | Upright !SrcSpan Text
  | Number !SrcSpan !Rational !(Maybe NumberStyle)
  | Ref !SrcSpan !RefKind !Text
  | Deferred !SrcSpan DeferredExpr
  | -- | a footnote, its number in its file, its label (root ADR 0422) and its body: paragraphs without a paragraph style, whatever r is (docs/adr/0263)
    Note !SrcSpan !Int !(Maybe Text) [Block]
  | -- | a sidenote, its number, its label (root ADR 0422) and its body: one paragraph without a paragraph style (docs/adr/0263)
    Sidenote !SrcSpan !Int !(Maybe Text) [Block]
  | -- | an endnote, its number, its label (root ADR 0422) and its body: paragraphs without a paragraph style, at the end of the chapter in every output (root ADR 0412)
    Endnote !SrcSpan !Int !(Maybe Text) [Block]
  | IndexMark !SrcSpan (IndexEntry r)
  | -- | a citation: one or more items, their keys distinct (docs/adr/0266)
    Cite !SrcSpan ![CiteItem r]
  | ProofComment !SrcSpan Text
  | -- | a forced line break, only between the inlines at the top of a paragraph (docs/adr ADR 0005)
    LineBreak !SrcSpan
  | -- | a fixed space written with [aki] (docs/adr ADR 0019)
    Aki !SrcSpan !AkiAmount
  | -- | Manual pair kerning at a grapheme boundary, in zw (root ADR 0551).
    Kern !SrcSpan !Rational
  | VariationGlyph !SrcSpan !Char !Char !(Maybe Text)
  | DirectCid !SrcSpan !(SrcSpan, Int) !(SrcSpan, Text) !(SrcSpan, Text) !Text
  | OpenTypeFeatures !SrcSpan ![(SrcSpan, Text)] !(Maybe Text) [InlineF r]
  | FontAxes !SrcSpan !(Maybe (SrcSpan, Text)) ![(SrcSpan, Text, Rational)] [InlineF r]
  | FontFallback !SrcSpan ![(Text, SrcSpan, Text)] [InlineF r]
  | Outlined !SrcSpan [InlineF r]
  | -- | a string set as one unit (root ADR 0602): no break, no hyphen and no aki inside it
    InlineUnit !SrcSpan !UnitAttrs !Text
  | -- | a space in the line that stretches without bound, written with [fill] (root ADR 0491)
    Fill !SrcSpan
  | -- | a phrase spread evenly over a width, written with [distribute] (root ADR 0491): the width, in zw or sp, and the phrase
    Distribute !SrcSpan !AkiAmount [InlineF r]
  | -- | A fixed black rectangle in place of concealed source text.
    HideInline !SrcSpan !AkiAmount
  | -- | a run a regex style sets in a box of a width (root ADR 0661): the box and the run
    Boxed !SrcSpan !InlineBox [InlineF r]
  | -- | an inline math expression (root ADR 0700, root ADR 0723)
    MathInline !SrcSpan !Text !MathExpr
  | -- | a displayed formula inside a paragraph, with its label, only between the inlines at the top of a paragraph or a theorem paragraph (root ADR 0783)
    DisplayMath !SrcSpan !(Maybe Text) !MathBlockBody
  | -- | a picture of TikZ in the line: its alternate text, the lines of its body and its options (root ADR 0786)
    TikzInline !SrcSpan !Text ![LocatedText] !(Maybe LocatedText)
  | -- | an item of a channel of a plugin (golem-doc ADR 0007)
    ChannelItem !SrcSpan !ChannelItem
  | -- | a link to an external URL, as written (docs/adr ADR 0182)
    Link !SrcSpan !Text [InlineF r]
  | -- | a language span: the tag as written with [lang] (docs/adr ADR 0187)
    Lang !SrcSpan !Text [InlineF r]
  | -- | [ref-number] and [ref-title] after S1: the kind, the label and the inlines they resolve to (docs/adr/0215)
    Resolved !SrcSpan !RefKind !Text [InlineF r]
  | {- | a quotation mark [q] placed that is neither a bracket nor a
    character of both scripts (root ADR 0631): one grapheme, set as an
    opening or a closing bracket in the PDF and as its text elsewhere
    -}
    QuoteMark !SrcSpan !QuoteSide !Text
  | -- | the mark of a table cell joined to the cell on its left, the only inline of the cell (root ADR 0636)
    JoinLeft !SrcSpan
  | -- | the mark of a table cell joined to the cell above it, the only inline of the cell (root ADR 0636)
    JoinUp !SrcSpan
  deriving stock (Eq, Show, Functor, Generic)
  deriving anyclass (NFData, SameKey)

-- | The side of a quotation mark placed by [q] (root ADR 0631).
data QuoteSide = QuoteOpening | QuoteClosing
  deriving stock (Eq, Ord, Show, Enum, Bounded, Generic)
  deriving anyclass (NFData, SameKey)

{- | How a 'Unit' is set (root ADR 0602): the font role of both scripts
(Nothing: the body role), the class it has from outside, its orientation
in vertical text, and its reading.
-}
data UnitAttrs = UnitAttrs
  { unitFont :: !(Maybe Text),
    unitClass :: !UnitClass,
    unitVertical :: !UnitVertical,
    unitAlt :: !(Maybe Text)
  }
  deriving stock (Eq, Show, Generic)
  deriving anyclass (NFData, SameKey)

-- | A unit is one ideograph or one Latin word from outside (root ADR 0602).
data UnitClass = UnitIdeograph | UnitWestern
  deriving stock (Eq, Show, Enum, Bounded, Generic)
  deriving anyclass (NFData, SameKey)

{- | In vertical text a unit is set horizontally and turned clockwise, or
each character by the rules of vertical text (root ADR 0602).
-}
data UnitVertical = UnitSideways | UnitUpright
  deriving stock (Eq, Show, Enum, Bounded, Generic)
  deriving anyclass (NFData, SameKey)

{- | The box of a regex style (root ADR 0661): its kind, its width in the
em of the body of the paragraph (above 0), and the tracking between its
graphemes in 1/1000 of the size, when the style writes one.
-}
data InlineBox = InlineBox
  { ibKind :: !InlineBoxKind,
    ibWidth :: !Rational,
    ibInnerTracking :: !(Maybe Int)
  }
  deriving stock (Eq, Show, Generic)
  deriving anyclass (NFData, SameKey)

-- | Set along the line, or across it in vertical text (tate-chu-yoko).
data InlineBoxKind = BoxFit | BoxTcy
  deriving stock (Eq, Ord, Show, Enum, Bounded, Generic)
  deriving anyclass (NFData, SameKey)

-- | The amount of an [aki]: in zw (the size of the type there), or absolute in sp.
data AkiAmount = AkiZw !Rational | AkiAbs !Sp
  deriving stock (Eq, Show, Generic)
  deriving anyclass (NFData, SameKey)

-- | A width of a column in sp, for a module without golem-length (docs/adr/0262).
columnAbsolute :: Integer -> ColumnWidth
columnAbsolute = ColumnAbs . Sp

-- | The sp of a width of a column in sp.
columnAbsoluteSp :: ColumnWidth -> Maybe Integer
columnAbsoluteSp = \case
  ColumnAbs (Sp x) -> Just x
  _ -> Nothing

-- | An absolute amount of an [aki] in sp, for a module without golem-length (docs/adr/0162).
akiAbsolute :: Integer -> AkiAmount
akiAbsolute = AkiAbs . Sp

-- | The sp of an absolute amount of an [aki].
akiAbsoluteSp :: AkiAmount -> Maybe Integer
akiAbsoluteSp = \case
  AkiAbs (Sp n) -> Just n
  AkiZw _ -> Nothing

type Inline = InlineF ()

type InlineNoRuby = InlineF Void

{- | Per-ruby overrides (root ADR 0379). Nothing keeps the style's choice.
The reading on the other side is the annotation's (root ADR 0511).
-}
data RubySide = RubyBefore | RubyAfter
  deriving stock (Eq, Ord, Show, Enum, Bounded, Generic)
  deriving anyclass (NFData, SameKey)

data RubyOverhangSide = RubyOverhangNone | RubyOverhangStart | RubyOverhangEnd | RubyOverhangBoth
  deriving stock (Eq, Ord, Show, Enum, Bounded, Generic)
  deriving anyclass (NFData, SameKey)

data RubySize = RubySizeAbsolute !Sp | RubySizeRelative !Rational
  deriving stock (Eq, Ord, Show, Generic)
  deriving anyclass (NFData, SameKey)

data RubyOptions = RubyOptions
  { roSide :: !RubySide,
    roOverhangSide :: !RubyOverhangSide,
    roSize :: !(Maybe RubySize),
    roAlign :: !(Maybe Text),
    roReadingKenten :: ![Maybe Text],
    roOtherKenten :: ![Maybe Text]
  }
  deriving stock (Eq, Ord, Show, Generic)
  deriving anyclass (NFData, SameKey)

defaultRubyOptions :: RubyOptions
defaultRubyOptions = RubyOptions RubyBefore RubyOverhangBoth Nothing Nothing [] []

{- | What a ruby holds (root ADR 0511): its base, its reading, the reading
on the other side when it has one, and its overrides. The marks of kenten
on the readings are in the overrides, one for each character.
-}
data RubyAnnotation = RubyAnnotation
  { raBase :: [InlineNoRuby],
    raReading :: !Text,
    raOtherReading :: !(Maybe Text),
    raOptions :: !RubyOptions
  }
  deriving stock (Eq, Show, Generic)
  deriving anyclass (NFData, SameKey)

-- | How adjacent rubies are set, [composition.ruby] adjacent (root ADR 0511).
data RubyAdjacent = RubyAdjacentJukugo | RubyAdjacentSeparate
  deriving stock (Eq, Show, Enum, Bounded)

-- | The values of adjacent, by their names.
rubyAdjacentNames :: [(Text, RubyAdjacent)]
rubyAdjacentNames = [("jukugo", RubyAdjacentJukugo), ("separate", RubyAdjacentSeparate)]

{- | The runs of rubies of a list of inlines (root ADR 0511), each of what
the list holds projected to its inline: a ruby is in a run with the
rubies next to it in the list, nothing between them, when adjacent is
jukugo, both readings are not empty, and their overrides but the marks of
kenten, and whether they have a reading on the other side, are the same.
A run is set as one ruby of the segments of its rubies; every ruby is in
a run, of one ruby when it is alone. What is not a ruby is Left.
-}
rubyRuns :: RubyAdjacent -> (a -> InlineF r) -> [a] -> [Either a [(a, SrcSpan, RubyAnnotation)]]
rubyRuns adjacent inlineOf = go
  where
    go [] = []
    go (x : rest) = case inlineOf x of
      Ruby sp _ ann ->
        let (run, rest') = extend ann rest
         in Right ((x, sp, ann) : run) : go rest'
      _ -> Left x : go rest
    extend ann (y : rest)
      | Ruby sp _ next <- inlineOf y,
        joins ann next =
          let (run, rest') = extend next rest
           in ((y, sp, next) : run, rest')
    extend _ rest = ([], rest)
    joins a b =
      adjacent == RubyAdjacentJukugo
        && not (T.null (raReading a))
        && not (T.null (raReading b))
        && unmarked (raOptions a) == unmarked (raOptions b)
        && isJust (raOtherReading a) == isJust (raOtherReading b)
    unmarked o = o {roReadingKenten = [], roOtherKenten = []}

{- | Inlines with each literal tate-chu-yoko as a text, as horizontal text
sets it (root ADR 0859): it is one text with the literal tate-chu-yoko and
the texts right next to it, so that its boundaries do not show. With each
inline, the texts and tate-chu-yoko it is made of, none for an inline that
is as it was. Nothing without a literal tate-chu-yoko.
-}
plainTcy :: [InlineF r] -> Maybe [(InlineF r, [TcyPart])]
plainTcy xs
  | any literal xs = Just (go xs)
  | otherwise = Nothing
  where
    literal = \case
      Tcy _ (TcyLiteral _) -> True
      _ -> False
    go = \case
      Text sp t : rest@(y : _) | literal y -> joined (TcyPart False sp t) rest
      Tcy sp (TcyLiteral t) : rest -> joined (TcyPart True sp t) rest
      x : rest -> (x, []) : go rest
      [] -> []
    joined part rest =
      let (more, after) = extend part rest
       in (textOf part more, part : more) : go after
    -- a text goes on with a tate-chu-yoko only
    extend part = \case
      Tcy sp (TcyLiteral t) : rest -> next (TcyPart True sp t) rest
      Text sp t : rest | tpTcy part -> next (TcyPart False sp t) rest
      rest -> ([], rest)
    next part rest = let (more, after) = extend part rest in (part : more, after)
    textOf part more =
      let parts = part : more
          sp = foldl' around (tpSpan part) (map tpSpan more)
       in Text (joinOrigins [(tpSpan p, tpText p) | p <- parts] sp) (T.concat (map tpText parts))
    -- the range of two spans; the first when they are of two files
    around a b
      | spanFile a == spanFile b = mkSpan (spanFile a) (min (spanStart a) (spanStart b)) (max (spanEnd a) (spanEnd b))
      | otherwise = a

-- | A part of a text of 'plainTcy': a text, or a literal tate-chu-yoko.
data TcyPart = TcyPart
  { -- | whether it is a tate-chu-yoko
    tpTcy :: !Bool,
    tpSpan :: !SrcSpan,
    tpText :: !Text
  }
  deriving stock (Eq, Show)

-- | The shared tate-chu-yoko payload, retaining literal spelling or an exact value.
data TcyContent = TcyLiteral !Text | TcyNumber !Rational
  deriving stock (Eq, Show, Generic)
  deriving anyclass (NFData, SameKey)

data NumberStyle = StyleKanji | StyleKanjiDigits | StyleTcy
  deriving stock (Eq, Show, Enum, Bounded, Generic)
  deriving anyclass (NFData, SameKey)

-- | The vertical style of the numbers of a book ([numbers] vertical, golem-parser ADR 0011).
data VerticalNumbers
  = VerticalFixed !NumberStyle
  | -- | two digits or fewer in tate-chu-yoko, the others in the style
    VerticalAuto !NumberStyle
  deriving stock (Eq, Show)

-- | The style of a number in vertical text by the default of the book.
verticalStyleOf :: VerticalNumbers -> Integer -> NumberStyle
verticalStyleOf v n = case v of
  VerticalFixed s -> s
  VerticalAuto s
    | n >= 0 && n <= 99 -> StyleTcy
    | otherwise -> s

{- | The value of [numbers] vertical: kanji, kanji-digits, tcy, auto and
auto-digits; anything else is kanji (style.toml checks the value).
-}
verticalNumbersNamed :: Text -> VerticalNumbers
verticalNumbersNamed = \case
  "kanji-digits" -> VerticalFixed StyleKanjiDigits
  "tcy" -> VerticalFixed StyleTcy
  "auto" -> VerticalAuto StyleKanji
  "auto-digits" -> VerticalAuto StyleKanjiDigits
  _ -> VerticalFixed StyleKanji

-- | What a reference sets; the last two are @[ref-number]@ with @form=full@ and @form=bare@ (root ADR 0851).
data RefKind = RefNumber | RefTitle | RefPage | RefNumberFull | RefNumberBare
  deriving stock (Eq, Show, Enum, Bounded, Generic)
  deriving anyclass (NFData, SameKey)

{- | An entry of the index. A term has the inlines of the text (root ADR
0789), but no note, index mark, citation, reference, channel item or line
break at any depth ('placedInline' of "Golem.Doc.Plain").
-}
data IndexEntry r = IndexEntry
  { -- | one or two levels
    ieTerms :: ![[InlineF r]],
    ieReadings :: ![Text],
    -- | a page, an end of a range, or a reference (docs/adr/0265)
    ieKind :: !IndexKind
  }
  deriving stock (Eq, Show, Functor, Generic)
  deriving anyclass (NFData, SameKey)

{- | The kind of an index mark (docs/adr/0265): the page of the mark, the
begin or the end of a range, or a cross reference to the terms of another
entry, one level or two.
-}
data IndexKind
  = IndexPoint
  | IndexRangeBegin
  | IndexRangeEnd
  | IndexSee !SeeKind ![Text]
  deriving stock (Eq, Show, Generic)
  deriving anyclass (NFData, SameKey)

{- | The kind of a cross reference (docs/adr/0265): by whether the entry
has pages (see without pages, see also with them), see, or see also. The
notation makes 'SeeAuto' alone; plugins and Emet functions make the others.
-}
data SeeKind = SeeAuto | SeeOnly | SeeAlso
  deriving stock (Eq, Ord, Show, Enum, Bounded, Generic)
  deriving anyclass (NFData, SameKey)

{- | An item of a citation (docs/adr/0266): the key of the bibliography,
where in the work it cites, and the text before and after it. The fields
start with @cit@ not to meet 'ciKey' of a channel item.
-}
data CiteItem r
  = CiteItem
      { citKey :: !Text,
        citLocator :: !(Maybe Locator),
        citPrefix :: ![InlineF r],
        citSuffix :: ![InlineF r]
      }
  | -- | Explicit @form=year@ (root ADR 0470); the selected style decides its output.
    CiteYearItem
      { citKey :: !Text,
        citLocator :: !(Maybe Locator),
        citPrefix :: ![InlineF r],
        citSuffix :: ![InlineF r]
      }
  deriving stock (Eq, Show, Functor, Generic)
  deriving anyclass (NFData, SameKey)

-- | Whether the source explicitly requested the year-only citation form.
citationYearOnly :: CiteItem r -> Bool
citationYearOnly CiteYearItem {} = True
citationYearOnly CiteItem {} = False

-- | The prefix and the suffix of the items of a citation, in order: the inlines it holds.
citeInlines :: [CiteItem r] -> [InlineF r]
citeInlines = concatMap (\i -> citPrefix i <> citSuffix i)

-- | Where in the cited work (docs/adr/0266): the kind of the place and its value.
data Locator = Locator
  { locLabel :: !LocatorLabel,
    locValue :: !LocatorValue
  }
  deriving stock (Eq, Show, Generic)
  deriving anyclass (NFData, SameKey)

-- | The 26 locator terms of CSL 1.0.2, one constructor each (docs/adr/0266).
data LocatorLabel
  = LocatorAppendix
  | LocatorArticleLocator
  | LocatorBook
  | LocatorCanon
  | LocatorChapter
  | LocatorColumn
  | LocatorElocation
  | LocatorEquation
  | LocatorFigure
  | LocatorFolio
  | LocatorIssue
  | LocatorLine
  | LocatorNote
  | LocatorOpus
  | LocatorPage
  | LocatorParagraph
  | LocatorPart
  | LocatorRule
  | LocatorSection
  | LocatorSubVerbo
  | LocatorSupplement
  | LocatorTable
  | LocatorTimestamp
  | LocatorTitle
  | LocatorVerse
  | LocatorVolume
  deriving stock (Eq, Ord, Show, Enum, Bounded, Generic)
  deriving anyclass (NFData, SameKey)

-- | The CSL term of a kind of locator, as the CDDL writes it.
locatorLabelName :: LocatorLabel -> Text
locatorLabelName = \case
  LocatorAppendix -> "appendix"
  LocatorArticleLocator -> "article-locator"
  LocatorBook -> "book"
  LocatorCanon -> "canon"
  LocatorChapter -> "chapter"
  LocatorColumn -> "column"
  LocatorElocation -> "elocation"
  LocatorEquation -> "equation"
  LocatorFigure -> "figure"
  LocatorFolio -> "folio"
  LocatorIssue -> "issue"
  LocatorLine -> "line"
  LocatorNote -> "note"
  LocatorOpus -> "opus"
  LocatorPage -> "page"
  LocatorParagraph -> "paragraph"
  LocatorPart -> "part"
  LocatorRule -> "rule"
  LocatorSection -> "section"
  LocatorSubVerbo -> "sub-verbo"
  LocatorSupplement -> "supplement"
  LocatorTable -> "table"
  LocatorTimestamp -> "timestamp"
  LocatorTitle -> "title"
  LocatorVerse -> "verse"
  LocatorVolume -> "volume"

-- | The kind of locator of a CSL term.
locatorLabelNamed :: Text -> Maybe LocatorLabel
locatorLabelNamed t = lookup t [(locatorLabelName l, l) | l <- [minBound .. maxBound]]

{- | The value of a locator: a number, a range of numbers, or text
(docs/adr/0266). The IR checks a number is 0 or more, a range is not
reversed and text is not empty.
-}
data LocatorValue
  = LocNumber !Integer
  | LocRange !Integer !Integer
  | LocText !Text
  deriving stock (Eq, Show, Generic)
  deriving anyclass (NFData, SameKey)

{- | An expression whose only free name is @doc@, evaluated at S1. S0
values have already been substituted.
-}
newtype DeferredExpr = DeferredExpr (AST.Located AST.Expr)
  deriving stock (Eq, Show, Generic)
  deriving anyclass (NFData, SameKey)

-- | Forget that an inline may contain ruby, if it does not.
noRuby :: Inline -> Maybe InlineNoRuby
noRuby = \case
  Text s t -> Just (Text s t)
  Ruby {} -> Nothing
  Kenten s sh xs -> Kenten s sh <$> traverse noRuby xs
  Color s c xs -> Color s c <$> traverse noRuby xs
  CharStyle s c xs -> CharStyle s c <$> traverse noRuby xs
  Tcy s t -> Just (Tcy s t)
  Warichu s t -> Just (Warichu s t)
  Upright s t -> Just (Upright s t)
  Number s n st -> Just (Number s n st)
  Ref s k l -> Just (Ref s k l)
  Deferred s e -> Just (Deferred s e)
  -- the body of a note is set outside the base: no ruby inside ruby (docs/adr/0263)
  Note s n lbl bs -> Just (Note s n lbl bs)
  Sidenote s n lbl bs -> Just (Sidenote s n lbl bs)
  Endnote s n lbl bs -> Just (Endnote s n lbl bs)
  IndexMark s e -> (\ts -> IndexMark s e {ieTerms = ts}) <$> traverse (traverse noRuby) (ieTerms e)
  Cite s is -> Cite s <$> traverse itemNoRuby is
  ProofComment s t -> Just (ProofComment s t)
  LineBreak s -> Just (LineBreak s)
  Aki s a -> Just (Aki s a)
  Kern s q -> Just (Kern s q)
  VariationGlyph s b v fallback -> Just (VariationGlyph s b v fallback)
  DirectCid s n role collection fallback -> Just (DirectCid s n role collection fallback)
  OpenTypeFeatures s fs fallback xs -> OpenTypeFeatures s fs fallback <$> traverse noRuby xs
  FontAxes s name axes xs -> FontAxes s name axes <$> traverse noRuby xs
  FontFallback s roles xs -> FontFallback s roles <$> traverse noRuby xs
  Outlined s xs -> Outlined s <$> traverse noRuby xs
  InlineUnit s a t -> Just (InlineUnit s a t)
  Fill s -> Just (Fill s)
  HideInline s w -> Just (HideInline s w)
  Distribute s w xs -> Distribute s w <$> traverse noRuby xs
  Boxed s b xs -> Boxed s b <$> traverse noRuby xs
  MathInline s src expr -> Just (MathInline s src expr)
  DisplayMath s lbl m -> Just (DisplayMath s lbl m)
  TikzInline s alt body opts -> Just (TikzInline s alt body opts)
  ChannelItem s c -> Just (ChannelItem s c)
  Link s u xs -> Link s u <$> traverse noRuby xs
  Lang s l xs -> Lang s l <$> traverse noRuby xs
  Resolved s k l xs -> Resolved s k l <$> traverse noRuby xs
  QuoteMark s q t -> Just (QuoteMark s q t)
  JoinLeft s -> Just (JoinLeft s)
  JoinUp s -> Just (JoinUp s)

-- | An item of a citation whose prefix and suffix have no ruby (docs/adr/0266).
itemNoRuby :: CiteItem () -> Maybe (CiteItem Void)
itemNoRuby item = constructor (citKey item) (citLocator item) <$> traverse noRuby (citPrefix item) <*> traverse noRuby (citSuffix item)
  where
    constructor = if citationYearOnly item then CiteYearItem else CiteItem

{- | The inlines of the paragraphs of the body of a note, in order
(docs/adr/0263); the other blocks, which the evaluation and Validate do
not let in, are left out.
-}
noteParagraphs :: [Block] -> [[Inline]]
noteParagraphs bs = [is | Block _ _ _ (Paragraph _ is) <- bs]

-- | The body of a note with the inlines of its paragraphs changed (docs/adr/0263).
mapNoteBody :: ([Inline] -> [Inline]) -> [Block] -> [Block]
mapNoteBody f = map $ \b -> case blockBody b of
  Paragraph st is -> b {blockBody = Paragraph st (f is)}
  _ -> b

-- | The body of a note of one paragraph without a paragraph style, at a span (docs/adr/0263).
noteBody :: SrcSpan -> [Inline] -> [Block]
noteBody sp is = [Block sp Nothing Nothing (Paragraph Nothing is)]

{- | A title as it is copied elsewhere in the book (the table of contents,
[ref-title]): without the inlines that tell a list where the text is,
index marks and channel items, and without the notes, at any depth
(docs/adr/0145, root ADR 0857). A mark stands only where it was written,
so a list never points at a copy, and a note is written once. A link gives
its text without the link (docs/adr ADR 0182), so that a copy that becomes
a link holds no link. A language span stays, with the rule inside it
(docs/adr ADR 0187).
-}
withoutAnchors :: [InlineF r] -> [InlineF r]
withoutAnchors = concatMap $ \case
  IndexMark {} -> []
  ChannelItem {} -> []
  Note {} -> []
  Sidenote {} -> []
  Endnote {} -> []
  Ruby sp r a -> [Ruby sp r a {raBase = withoutAnchors (raBase a)}]
  Kenten sp s xs -> [Kenten sp s (withoutAnchors xs)]
  Color sp c xs -> [Color sp c (withoutAnchors xs)]
  CharStyle sp c xs -> [CharStyle sp c (withoutAnchors xs)]
  OpenTypeFeatures sp fs fallback xs -> [OpenTypeFeatures sp fs fallback (withoutAnchors xs)]
  FontAxes sp name axes xs -> [FontAxes sp name axes (withoutAnchors xs)]
  FontFallback sp roles xs -> [FontFallback sp roles (withoutAnchors xs)]
  Outlined sp xs -> [Outlined sp (withoutAnchors xs)]
  Distribute sp w xs -> [Distribute sp w (withoutAnchors xs)]
  Boxed sp b xs -> [Boxed sp b (withoutAnchors xs)]
  Link _ _ xs -> withoutAnchors xs
  Lang sp l xs -> [Lang sp l (withoutAnchors xs)]
  -- a resolved reference stays a reference, as a language span (docs/adr/0215)
  Resolved sp k l xs -> [Resolved sp k l (withoutAnchors xs)]
  x -> [x]

-- | Whether an inline is a line break.
isLineBreak :: InlineF r -> Bool
isLineBreak = \case
  LineBreak _ -> True
  _ -> False

{- | What a cell of a table is for its joins (root ADR 0636): content of
its own, or joined to the cell on its left or above it.
-}
data CellJoin = CellContent | CellJoinLeft | CellJoinUp
  deriving stock (Eq, Show, Enum, Bounded)

-- | A cell whose only inline is a mark of a join is joined; any other cell is content (root ADR 0636).
cellJoin :: [InlineF r] -> CellJoin
cellJoin = \case
  [JoinLeft _] -> CellJoinLeft
  [JoinUp _] -> CellJoinUp
  _ -> CellContent

{- | A cell of a table with its joins (root ADR 0636): the first cell of a
region (the cell at its top left), the number of its columns and of its
rows; or a cell joined to a region, which holds nothing.
-}
data CellSpan = CellOrigin !Int !Int | CellCovered
  deriving stock (Eq, Show, Generic)
  deriving anyclass (NFData)

{- | Why the joins of a table are refused (root ADR 0636): a join to the
left in the first column, a join up in the header row or the first body
row, or a region that is not a rectangle.
-}
data JoinError = JoinMisplaced | JoinNotRectangle
  deriving stock (Eq, Show, Enum, Bounded)

{- | The cells of a grid of joins with their spans (root ADR 0636): the
rows, the header row first when there is one, and whether there is. A
join to the left in the first column, or a join up in the header row or
in the first body row, is 'JoinMisplaced'; a region whose cells do not
fill the rectangle from its first cell to its last is 'JoinNotRectangle'.
A row shorter than the others has content in the cells it lacks.
-}
joinSpans :: Bool -> [[CellJoin]] -> Either JoinError [[CellSpan]]
joinSpans hasHeader grid
  | any (any ((== Nothing) . snd)) resolved = Left JoinMisplaced
  | not (all rectangle (Map.toList regions)) = Left JoinNotRectangle
  | otherwise = Right [[spanOf (r, c) o | (c, o) <- row] | (r, row) <- zip [0 ..] resolved]
  where
    firstUp = if hasHeader then 2 else 1 :: Int
    joinAt r c = case drop r grid of
      (row : _) -> case drop c row of
        (x : _) -> x
        [] -> CellContent
      [] -> CellContent
    -- the first cell of the region of each cell, row by row; the rows before are resolved
    resolved = foldl (\done (r, row) -> done <> [resolveRow done r (length row)]) [] (zip [0 ..] grid)
    resolveRow done r n = foldl (\acc c -> acc <> [(c, origin done acc r c)]) [] [0 .. n - 1]
    origin done acc r c = case joinAt r c of
      CellContent -> Just (r, c)
      CellJoinLeft
        | c == 0 -> Nothing
        | otherwise -> join (lookup (c - 1) acc)
      CellJoinUp
        | r < firstUp -> Nothing
        | otherwise -> case drop (r - 1) done of
            (above : _) -> join (lookup c above)
            [] -> Nothing
    regions = Map.fromListWith (<>) [(o, [(r, c)]) | (r, row) <- zip [0 ..] resolved, (c, Just o) <- row]
    rectangle ((r0, c0), cells) =
      let r1 = maximum (map fst cells)
          c1 = maximum (map snd cells)
       in length cells == (r1 - r0 + 1) * (c1 - c0 + 1)
    spanOf here o
      | o == Just here = case Map.lookup here regions of
          Just cells -> CellOrigin (maximum (map snd cells) - snd here + 1) (maximum (map fst cells) - fst here + 1)
          Nothing -> CellOrigin 1 1
      | otherwise = CellCovered

{- | The spans of the header cells and of the body cells of a table (root
ADR 0636); the header row takes part when it has cells.
-}
tableSpans :: [[InlineF r]] -> [[[InlineF r]]] -> Either JoinError ([CellSpan], [[CellSpan]])
tableSpans header rows =
  let hasHeader = not (null header)
      grid = [map cellJoin header | hasHeader] <> map (map cellJoin) rows
   in (\ss -> if hasHeader then (concat (take 1 ss), drop 1 ss) else ([], ss)) <$> joinSpans hasHeader grid

-- | The inlines of a paragraph split at its line breaks.
splitAtLineBreaks :: [InlineF r] -> [[InlineF r]]
splitAtLineBreaks is = case break isLineBreak is of
  (l, []) -> [l]
  (l, _ : rest) -> l : splitAtLineBreaks rest

{- | The first text grapheme and the rest of a paragraph (root ADR 0465).
Text wrappers are retained on both parts. A ruby or another non-text
inline at the start is not a drop cap. Marks that draw no text stay with
the rest, so they keep their anchors on the body line.
-}
splitInitialText :: [InlineF r] -> Maybe ([InlineF r], [InlineF r])
splitInitialText is = case graphemeClusters (T.concat (catMaybes (takeWhile isJust (concatMap segments is)))) of
  g : _ -> let (_, first, rest) = cut (T.length g) is in Just (first, rest)
  [] -> Nothing
  where
    segments = \case
      Text _ t -> [Just t]
      VariationGlyph _ base selector _ -> [Just (T.pack [base, selector])]
      DirectCid _ _ _ _ fallback -> [Just fallback]
      -- a mark [q] placed is a grapheme of the text (root ADR 0631)
      QuoteMark _ _ t -> [Just t]
      CharStyle _ _ xs -> concatMap segments xs
      OpenTypeFeatures _ _ _ xs -> concatMap segments xs
      FontAxes _ _ _ xs -> concatMap segments xs
      FontFallback _ _ xs -> concatMap segments xs
      Outlined _ xs -> concatMap segments xs
      Color _ _ xs -> concatMap segments xs
      Lang _ _ xs -> concatMap segments xs
      Link _ _ xs -> concatMap segments xs
      Kenten _ _ xs -> concatMap segments xs
      IndexMark {} -> []
      ProofComment {} -> []
      ChannelItem {} -> []
      _ -> [Nothing]
    cut n xs | n == 0 = (0, [], xs)
    cut n [] = (n, [], [])
    cut n (x : xs) = case x of
      Text sp t ->
        let (a, b) = T.splitAt n t
            used = T.length a
            after = sp {spanStart = spanStart sp + BS.length (TE.encodeUtf8 a)}
            first = [Text (sliceOrigins sp t 0 used) a | not (T.null a)]
            remaining = [Text (cutOrigins sp t used (T.length t) after) b | not (T.null b)]
         in if used < n
              then let (left, more, rest) = cut (n - used) xs in (left, first <> more, rest)
              else (0, first, remaining <> xs)
      VariationGlyph {} -> atomic x 2 n xs
      DirectCid _ _ _ _ fallback -> atomic x (T.length fallback) n xs
      QuoteMark _ _ t -> atomic x (T.length t) n xs
      CharStyle sp name ys -> wrapped (CharStyle sp name) n ys xs
      OpenTypeFeatures sp fs fallback ys -> wrapped (OpenTypeFeatures sp fs fallback) n ys xs
      FontAxes sp name axes ys -> wrapped (FontAxes sp name axes) n ys xs
      FontFallback sp roles ys -> wrapped (FontFallback sp roles) n ys xs
      Outlined sp ys -> wrapped (Outlined sp) n ys xs
      Color sp name ys -> wrapped (Color sp name) n ys xs
      Lang sp name ys -> wrapped (Lang sp name) n ys xs
      Link sp target ys -> wrapped (Link sp target) n ys xs
      Resolved sp k label ys -> wrapped (Resolved sp k label) n ys xs
      Kenten sp shape ys -> wrapped (Kenten sp shape) n ys xs
      _ -> let (left, first, rest) = cut n xs in (left, first, x : rest)
    atomic x used n xs
      | used <= n = let (left, first, rest) = cut (n - used) xs in (left, x : first, rest)
      | otherwise = (n, [], x : xs)
    wrapped wrap n ys xs =
      let (left, first, rest) = cut n ys
          (left', more, after) = cut left xs
       in (left', [wrap first | not (null first)] <> more, [wrap rest | not (null rest)] <> after)

{- | The blocks with the bodies of the tables of contents set by hand in the
place of those tables (root ADR 0850): the blocks at the top of a file, as
the PDF sets them.
-}
withTocBodies :: [Block] -> [Block]
withTocBodies = concatMap $ \b -> case blockBody b of
  TocBlock _ held -> withTocBodies (NE.toList held)
  _ -> [b]

-- | A change of a list of blocks on the body of a table of contents, which stays as it is when the change leaves nothing (root ADR 0850).
overTocBody :: ([Block] -> [Block]) -> NonEmpty Block -> NonEmpty Block
overTocBody f held = fromMaybe held (nonEmpty (f (NE.toList held)))

-- | Page-coordinate directives of a document, including directives in nested blocks.
pageHideCommands :: [Block] -> [(SrcSpan, (Int, Sp, Sp, Sp, Sp))]
pageHideCommands = concatMap gather
  where
    gather (Block sp _ _ body) = case body of
      HidePage p x y w h -> [(sp, (p, x, y, w, h))]
      BulletList items -> concatMap (pageHideCommands . itemBlocks) items
      OrderedList items -> concatMap (pageHideCommands . itemBlocks) items
      DefList groups -> concat [pageHideCommands bs | DefGroup _ parts <- groups, bs <- parts]
      FrameBlock _ bs -> pageHideCommands bs
      TocBlock _ bs -> pageHideCommands (NE.toList bs)
      FigureBlock fig -> pageHideCommands (figCaption fig)
      _ -> []
