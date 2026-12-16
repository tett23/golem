{- | The built-in modules of .emet (docs/adr/0160): @List@ and @String@,
used without import and always with their names (@List.map@). Their
functions are written in .emet on top of primitives ('Golem.Emet.Prim'):
a signature without equations is a primitive. The functions written in
.emet count their steps and frames as any other. Each module has a path
that no file of a project can have.

The higher-order functions take the requirements of the functions they
are given as their own (docs/adr/0161): @List.map :: (a -> e b) -> List a
-> e (List b)@. The module @File@ has @File.read@, whose type depends on
its argument, a string literal: the checker gives it the type
@<file "path"> String@, and the evaluator calls the handler of the
driver for it.

@Inline@, @Block@, @Layout@, @File@ and @Setting@ are the Golem library: a file
sees them only when it imports them (@import Golem.Inline@, root ADR
0616). The built-in sources see one another without import; the bundled
commands import what they use.
-}
module Golem.Emet.Builtins
  ( builtinSources,
    bundledHostSource,
    bundledCommandsSource,
    divInfo,
    hiddenConstructors,
  )
where

import Data.Text (Text)
import Data.Text qualified as T
import Golem.Emet.Check (FunInfo (..))
import Golem.Emet.Core (GKey, Global (..))
import Golem.Emet.Types

-- | The built-in modules in the order they are checked: their names, paths and sources.
builtinSources :: [(Text, FilePath, Text)]
builtinSources =
  [ ("List", "<builtin>/List.emet", listSource),
    ("String", "<builtin>/String.emet", stringSource),
    ("File", "<builtin>/File.emet", "pub read :: String -> String\n"),
    ("Inline", "<builtin>/Inline.emet", inlineSource),
    ("Block", "<builtin>/Block.emet", blockSource),
    ("Layout", "<builtin>/Layout.emet", layoutSource),
    ("Pdf", "<builtin>/Pdf.emet", pdfSource),
    ("Symbol", "<builtin>/Symbol.emet", "pub name :: Symbol -> String\n"),
    ("Setting", "<builtin>/Setting.emet", settingSource)
  ]

{- | The settings of the book (root ADR 0614): the writing mode and the
numbers in vertical text, each read by a primitive of no arguments whose
requirement is its setting. The evaluator gives the values of the
handler.
-}
settingSource :: Text
settingSource =
  T.unlines
    [ "pub data WritingMode = Horizontal | Vertical",
      "pub data VerticalNumbers = Kanji | KanjiDigits | Tcy | Auto | AutoDigits",
      "pub writingMode :: <setting \"writing-mode\"> WritingMode",
      "pub verticalNumbers :: <setting \"vertical-numbers\"> VerticalNumbers"
    ]

{- | The constructors of the built-in modules that no module may use: the
one of @Inline.Deferred@, whose value is the index of a deferred
expression of the IR (docs/adr/0162), and the one of @Inline.Span@, a range
of the source only @spanOf@ makes (root ADR 0609).
-}
hiddenConstructors :: [(Text, Text)]
hiddenConstructors = [("Inline", "Opaque"), ("Inline", "SpanOpaque")]

{- | Private signatures for the driver operations of root ADR 0570.
Only the bundled compiler loads this module.
-}
bundledHostSource :: Text
bundledHostSource =
  T.unlines
    [ "import Golem.Inline",
      "import Golem.Block",
      "pub data ImportSite = ImportSite",
      "pub data ImportExports = ImportExports",
      "pub data ImportLookup = Found ImportExports | Missing ImportExports | Unreadable ImportExports",
      "pub data TableSource = TableSource",
      "pub data Diagnostic = Diagnostic",
      "pub data TableMaterial = TableMaterial",
      "pub data TableRead = TableReady (List TableMaterial) (List Diagnostic) | TableNotFound (List Diagnostic) | TableRejected (List Diagnostic)",
      "pub data VariableSource = VariableSource",
      "pub data BodySource = BodySource",
      "pub data FrameSource = FrameSource",
      "pub data PrintingSource = PrintingSource",
      "pub data NoteSource = NoteSource",
      "pub declareImport :: ImportSite -> <importDeclaration> Blocks",
      "pub lookupImportExports :: ImportSite -> <importBinding> ImportLookup",
      "pub bindImport :: ImportExports -> <importBinding> Blocks",
      "pub readTable :: TableSource -> <asset> TableRead",
      "pub tableBlock :: TableMaterial -> Blocks",
      "pub reportDiagnostic :: Diagnostic -> <diagnostics> Blocks",
      "pub bindVariable :: VariableSource -> <bindings> Blocks",
      "pub evaluateBody :: BodySource -> Maybe String -> <body> Blocks",
      "pub lookupFrameValue :: FrameSource -> <bindings> Maybe (Symbol, Blocks)",
      "pub readPrintingContext :: PrintingSource -> <context> List Inlines",
      "pub lookupPrintingStyle :: PrintingSource -> <context> Maybe (List Inlines)",
      "pub registerNamedNote :: NoteSource -> <notes> Blocks",
      "pub referenceNamedNote :: NoteSource -> <notes> Inlines"
    ]

-- | The implementations of the registered bundled entry points.
bundledCommandsSource :: Text
bundledCommandsSource =
  T.unlines
    [ "import Golem.Inline",
      "import Golem.Block",
      "collectImport :: Host.ImportSite -> <importDeclaration> Blocks",
      "collectImport site = Host.declareImport site",
      "",
      "bindImport :: Host.ImportSite -> <importBinding> Blocks",
      "bindImport site = case Host.lookupImportExports site of {",
      "  Host.Found exports -> Host.bindImport exports",
      "  Host.Missing exports -> Host.bindImport exports",
      "  Host.Unreadable exports -> Host.bindImport exports",
      "}",
      "",
      "table :: Host.TableSource -> <asset, diagnostics> Blocks",
      "table source = case Host.readTable source of {",
      "  Host.TableReady tables reports -> emitReports reports ++ List.concatMap Host.tableBlock tables",
      "  Host.TableNotFound reports -> emitReports reports",
      "  Host.TableRejected reports -> emitReports reports",
      "}",
      "",
      "emitReports :: List Host.Diagnostic -> <diagnostics> Blocks",
      "emitReports reports = List.concatMap Host.reportDiagnostic reports",
      "",
      "contents :: Blocks",
      "contents = [Block.ChannelOutput (Block.TocOutput 2)]",
      "",
      "setVariable :: Host.VariableSource -> <bindings> Blocks",
      "setVariable source = Host.bindVariable source",
      "",
      "body :: Host.BodySource -> Maybe String -> <body> Blocks",
      "body source language = Host.evaluateBody source language",
      "",
      "frame :: Host.FrameSource -> <bindings> Blocks",
      "frame source = case Host.lookupFrameValue source of {",
      "  Just (name, contents) -> [Block.FrameBlock name contents]",
      "  Nothing -> []",
      "}",
      "",
      "printings :: Host.PrintingSource -> <context> Blocks",
      "printings source = case Host.lookupPrintingStyle source of {",
      "  Just rows -> List.concatMap Block.paragraph rows",
      "  Nothing -> List.concatMap Block.paragraph (Host.readPrintingContext source)",
      "}",
      "",
      "defineNote :: Host.NoteSource -> <notes> Blocks",
      "defineNote source = Host.registerNamedNote source",
      "",
      "referenceNote :: Host.NoteSource -> <notes> Inlines",
      "referenceNote source = Host.referenceNamedNote source"
    ]

{- | The inlines of the semantic IR (docs/adr/0162), as the ABI with the
plugins serialises them (the section シリアライズ形式 of the specification). The
spans, the numbers and the labels of the notes (root ADR 0422) and the expressions of Deferred are not
fields: a node that comes in keeps them, and a node a function makes
takes the place of its call. The functions are the short ways of making
the nodes used most.
-}
inlineSource :: Text
inlineSource =
  T.unlines
    [ "pub data Inline =",
      "  Text String",
      "  | Ruby RubyAnnotation",
      "  | Kenten (Maybe KentenShape) (List Inline)",
      "  | Color Symbol (List Inline)",
      "  | CharStyle Symbol (List Inline)",
      "  | Tcy TcyContent",
      "  | Warichu String",
      "  | Upright String",
      "  | Number Rat (Maybe NumberStyle)",
      "  | Ref RefKind String",
      "  | Deferred Deferred",
      "  | Note Blocks",
      "  | Sidenote Blocks",
      "  | Endnote Blocks",
      "  | IndexMark (List String) (List String) IndexKind",
      "  | Cite (List CiteItem)",
      "  | ProofComment String",
      "  | LineBreak",
      "  | JoinLeft",
      "  | JoinUp",
      "  | Aki AkiAmount",
      "  | Kern Rat",
      "  | VariationGlyph String String",
      "  | DirectCid Nat Symbol String String",
      "  | OpenTypeFeatures (List String) (List Inline)",
      "  | FontAxes (Maybe String) (List FontAxis) (List Inline)",
      "  | ChannelItem String (Maybe String) (Maybe String) (List Inline)",
      "  | Link String (List Inline)",
      "  | Lang String (List Inline)",
      "  | Fill",
      "  | HideInline AkiAmount",
      "  | Distribute AkiAmount (List Inline)",
      "  | FontFallback (List FontFallbackRole) (List Inline)",
      "  | Outlined (List Inline)",
      "  | Unit (Maybe Symbol) UnitClass UnitVertical (Maybe String) String",
      "  | QuoteMark QuoteSide String",
      "  | MathInline String MathExpr",
      "",
      "pub data QuoteSide = QuoteOpening | QuoteClosing",
      "pub data UnitClass = UnitIdeograph | UnitWestern",
      "",
      "pub data UnitVertical = UnitSideways | UnitUpright",
      "",
      "pub data FontFallbackRole = FontFallbackRole String Symbol",
      "",
      "pub data MathExpr = MathAtom String | MathSeq (List MathExpr) | MathOp String (List MathExpr) | MathScript MathExpr (Maybe MathExpr) (Maybe MathExpr) | MathMatrix String (List (List MathExpr))",
      "",
      "pub data RubyAnnotation = RubyAnnotation (List Inline) String (Maybe String)",
      "",
      "pub data CiteItem = CiteItem String (Maybe Locator) (List Inline) (List Inline) | CiteYearItem String (Maybe Locator) (List Inline) (List Inline)",
      "",
      "pub data Locator = Locator String LocatorValue",
      "",
      "pub data LocatorValue = LocNumber Nat | LocRange Nat Nat | LocText String",
      "",
      "pub data IndexKind = IndexPoint | IndexRangeBegin | IndexRangeEnd | IndexSee SeeKind (List String)",
      "",
      "pub data SeeKind = SeeAuto | SeeOnly | SeeAlso",
      "",
      "pub data TcyContent = TcyLiteral String | TcyNumber Rat",
      "",
      "pub data NumberStyle = Kanji | KanjiDigits | TateChuYoko",
      "",
      "pub data KentenShape = Sesame | OpenSesame | Dot | OpenDot | Circle | OpenCircle | DoubleCircle | OpenDoubleCircle | Triangle | OpenTriangle",
      "",
      "pub data RefKind = RefNumber | RefTitle | RefPage",
      "",
      "pub data AkiAmount = Zw Rat | Sp Nat",
      "",
      "pub data FontAxis = FontAxis String Rat",
      "",
      "pub data Deferred = Opaque Nat",
      "",
      "pub data Span = SpanOpaque",
      "",
      "pub spanOf :: Inline -> Nat -> Nat -> Span",
      "",
      "pub at :: Span -> Inline -> Inline",
      "",
      "pub inherit :: Inline -> Inline -> Inline",
      "",
      "pub data Arg = Word String | Keyword String String",
      "",
      "pub call :: Span -> String -> List Arg -> <command> List Inline",
      "",
      "pub text :: String -> List Inline",
      "text s = [Text s]",
      "",
      "pub ruby :: String -> List Inline -> List Inline",
      "ruby reading base = [Ruby (RubyAnnotation base reading Nothing)]",
      "",
      "pub style :: Symbol -> List Inline -> List Inline",
      "style name xs = [CharStyle name xs]",
      "",
      "pub color :: Symbol -> List Inline -> List Inline",
      "color name xs = [Color name xs]",
      "",
      "pub kenten :: List Inline -> List Inline",
      "kenten xs = [Kenten Nothing xs]",
      "",
      "pub tcy :: String -> List Inline",
      "tcy s = [Tcy (TcyLiteral s)]",
      "",
      "pub note :: List Inline -> List Inline",
      "",
      "pub unknownEmojiShortcode :: String -> List Inline",
      "",
      "pub unknownEmojiShortcodeAt :: Span -> String -> List Inline",
      "",
      "pub malformedNumberSugar :: Span -> String -> List Inline",
      "",
      "pub malformedRubySugar :: Span -> String -> List Inline",
      "",
      "pub unknownKunojiArgument :: String -> List Inline",
      "",
      "pub plain :: List Inline -> String",
      "plain xs = String.join \"\" (List.map plainOf xs)",
      "",
      "plainOf :: Inline -> String",
      "plainOf (Text s) = s",
      "plainOf (Ruby (RubyAnnotation base _ _)) = plain base",
      "plainOf (Kenten _ xs) = plain xs",
      "plainOf (Color _ xs) = plain xs",
      "plainOf (CharStyle _ xs) = plain xs",
      "plainOf (VariationGlyph b v) = String.join \"\" [b, v]",
      "plainOf (DirectCid _ _ _ fallback) = fallback",
      "plainOf (OpenTypeFeatures _ xs) = plain xs",
      "plainOf (FontAxes _ _ xs) = plain xs",
      "plainOf (FontFallback _ xs) = plain xs",
      "plainOf (Outlined xs) = plain xs",
      "plainOf (Unit _ _ _ _ s) = s",
      "plainOf (QuoteMark _ s) = s",
      "plainOf (Link _ xs) = plain xs",
      "plainOf (Lang _ xs) = plain xs",
      "plainOf (Distribute _ xs) = plain xs",
      "plainOf (Tcy (TcyLiteral s)) = s",
      "plainOf (Tcy (TcyNumber n)) = String.fromRat n",
      "plainOf (Warichu s) = s",
      "plainOf (Upright s) = s",
      "plainOf (Number n _) = String.fromRat n",
      "plainOf (MathInline src _) = src",
      "plainOf _ = \"\""
    ]

{- | The blocks of the semantic IR (docs/adr/0162), as the ABI serialises
them. The spans and the labels are not fields, as for 'inlineSource'.
-}
blockSource :: Text
blockSource =
  T.unlines
    [ "pub data Block =",
      "  Paragraph (Maybe Symbol) Inlines",
      "  | KeyedParagraph Symbol (List StyleKey) Inlines",
      "  | Heading Nat HeadingAttrs Inlines",
      "  | BulletList (List ListItem)",
      "  | OrderedList (List ListItem)",
      "  | DefList (List DefGroup)",
      "  | TableBlock Table",
      "  | KeyedTableBlock Table (List StyleKey)",
      "  | CodeBlock Code",
      "  | FigureBlock Figure",
      "  | ChannelOutput Channel",
      "  | ForcedBreak BreakKind",
      "  | PageControl PageControl",
      "  | BlankLines Nat",
      "  | Separator Symbol",
      "  | FrameBlock Symbol (List Block)",
      "  | QuoteBlock (List Block)",
      "  | MathBlock String String (List MathRow)",
      "  | TheoremBlock String TheoremHead Inlines",
      "  | KeyedTheoremBlock String (List StyleKey) TheoremHead Inlines",
      "  | PathBlock PathRef",
      "  | MasterBlock Symbol",
      "  | HideBlock (Maybe Inline.AkiAmount) Inline.AkiAmount",
      "  | HidePage Nat Inline.AkiAmount Inline.AkiAmount Inline.AkiAmount Inline.AkiAmount",
      "  | TextArtBlock (List String) (Maybe Symbol) (Maybe String) Rat",
      "",
      "pub data PathRef = PathNumber Nat | PathDeclared String String String (Maybe Symbol) | PathPainted String String String (Maybe Symbol) PathFill",
      "pub data PathFill = GradientFill Symbol",
      "",
      "pub data StyleKey = StyleKey String StyleValue",
      "",
      "pub data StyleValue = StyleWord String | StyleString String",
      "",
      "pub data MathRow = MathRow { source :: String, cells :: List Inline.MathExpr, numbered :: Bool, tag :: Maybe String, label :: Maybe String }",
      "",
      "pub data TheoremHead = TheoremHead { name :: String, number :: Maybe String, qed :: Bool }",
      "",
      "pub data HeadingAttrs = HeadingAttrs { tocTitle :: Maybe Inlines, number :: Maybe Nat, nonumber :: Bool, notoc :: Bool }",
      "",
      "pub data ListItem = ListItem (Maybe Nat) (List Block)",
      "",
      "pub data DefGroup = DefGroup (List Inlines) (List (List Block))",
      "",
      "pub data Alignment = AlignDefault | AlignLeft | AlignCenter | AlignRight",
      "",
      "pub data Table = Table { aligns :: List Alignment, widths :: List ColumnWidth, caption :: Maybe Inlines, nonumber :: Bool, style :: Maybe Symbol, header :: List Inlines, rows :: List (List Inlines) }",
      "",
      "pub data ColumnWidth = ColumnAuto | ColumnZw Rat | ColumnAbs Nat | ColumnPercent Rat",
      "",
      "pub data Code = Code { lang :: Maybe String, numbers :: Maybe Bool, file :: Maybe String, caption :: Maybe Inlines, diff :: Bool, lines :: List CodeLine, nonumber :: Bool }",
      "",
      "pub data CodeLine = CodeLine { text :: String, number :: Maybe Nat, mark :: Maybe DiffMark, highlight :: Bool, callouts :: List Nat }",
      "",
      "pub data DiffMark = Added | Removed | Unchanged",
      "",
      "pub data Span = Span { file :: Nat, start :: Nat, end :: Nat }",
      "",
      "pub data LocatedText = LocatedText { span :: Span, text :: String }",
      "",
      "pub data FigureSource = FigureFile String | FigureTikz (List LocatedText) (Maybe LocatedText)",
      "",
      "pub data Figure = Figure { source :: FigureSource, web :: Maybe String, alt :: String, wrap :: Maybe Wrap, width :: Maybe String, caption :: List Block, page :: Maybe Nat, rotate :: Bool, nonumber :: Bool }",
      "",
      "pub data Wrap = WrapStart | WrapEnd",
      "",
      "pub data Channel = TocOutput Nat | IndexOutput | BibliographyOutput | CustomOutput String (Maybe String)",
      "",
      "pub data BreakKind = BreakPage | BreakRecto | BreakVerso | BreakColumn",
      "",
      "pub data PageControl = NoBreak | NoBreakLines Nat | NeedLines Nat | AdjustLines Int | ColumnSwitch (Maybe String)",
      "",
      "pub spanOf :: Block -> Inline.Span",
      "",
      "pub at :: Inline.Span -> Block -> Block",
      "",
      "pub inherit :: Block -> Block -> Block",
      "",
      "pub paragraph :: Inlines -> Blocks",
      "paragraph xs = [Paragraph Nothing xs]",
      "",
      "pub styled :: Symbol -> Inlines -> Blocks",
      "styled name xs = [Paragraph (Just name) xs]",
      "",
      "pub separator :: Symbol -> Blocks",
      "separator name = [Separator name]",
      "",
      "pub bullets :: List Blocks -> Blocks",
      "bullets items = [BulletList (List.map item items)]",
      "",
      "pub numbered :: List Blocks -> Blocks",
      "numbered items = [OrderedList (List.map item items)]",
      "",
      "item :: Blocks -> ListItem",
      "item bs = ListItem Nothing bs",
      "",
      "pub table :: List Inlines -> List (List Inlines) -> Blocks",
      "table header rows = [TableBlock (Table (List.map align header) [] Nothing False Nothing header rows)]",
      "  where {",
      "    align _ = AlignDefault",
      "  }",
      "",
      "pub definitions :: List (Inlines, Blocks) -> Blocks",
      "definitions pairs = [DefList (List.map group pairs)]",
      "",
      "group :: (Inlines, Blocks) -> DefGroup",
      "group (term, body) = DefGroup [term] [body]"
    ]

-- | @div@: the floor division of integers, as in the expression context.
divInfo :: (FunInfo, (GKey, Global))
divInfo =
  let key = ("<builtin>", "div")
   in (FunInfo key (Scheme [] pureRow (TF tInt pureRow (TF tInt pureRow tInt))) True, (key, GPrim "div" 2))

listSource :: Text
listSource =
  T.unlines
    [ "pub length :: List a -> Nat",
      "pub reverse :: List a -> List a",
      "pub take :: Nat -> List a -> List a",
      "pub drop :: Nat -> List a -> List a",
      "pub range :: Int -> Int -> List Int",
      "pub concat :: List (List a) -> List a",
      "pub at :: Nat -> List a -> Maybe a",
      "",
      "pub isEmpty :: List a -> Bool",
      "isEmpty [] = True",
      "isEmpty _ = False",
      "",
      "pub map :: (a -> e b) -> List a -> e (List b)",
      "map f xs = mapGo f xs []",
      "",
      "mapGo :: (a -> e b) -> List a -> List b -> e (List b)",
      "mapGo _ [] acc = reverse acc",
      "mapGo f (y : ys) acc = mapGo f ys (f y : acc)",
      "",
      "pub select :: (a -> e Bool) -> List a -> e (List a)",
      "select p xs = selectGo p xs []",
      "",
      "selectGo :: (a -> e Bool) -> List a -> List a -> e (List a)",
      "selectGo _ [] acc = reverse acc",
      "selectGo p (y : ys) acc = selectGo p ys (p y ? (y : acc) : acc)",
      "",
      "pub foldl :: (b -> a -> e b) -> b -> List a -> e b",
      "foldl _ z [] = z",
      "foldl f z (y : ys) = foldl f (f z y) ys",
      "",
      "pub foldr :: (a -> b -> e b) -> b -> List a -> e b",
      "foldr f z xs = foldrGo f z (reverse xs)",
      "",
      "foldrGo :: (a -> b -> e b) -> b -> List a -> e b",
      "foldrGo _ z [] = z",
      "foldrGo f z (y : ys) = foldrGo f (f y z) ys",
      "",
      "pub any :: (a -> e Bool) -> List a -> e Bool",
      "any _ [] = False",
      "any p (y : ys) = p y || any p ys",
      "",
      "pub all :: (a -> e Bool) -> List a -> e Bool",
      "all _ [] = True",
      "all p (y : ys) = p y && all p ys",
      "",
      "pub concatMap :: (a -> e (List b)) -> List a -> e (List b)",
      "concatMap f xs = concat (map f xs)",
      "",
      "pub zip :: List a -> List b -> List (a, b)",
      "zip xs ys = zipGo xs ys []",
      "",
      "zipGo :: List a -> List b -> List (a, b) -> List (a, b)",
      "zipGo (x : xs) (y : ys) acc = zipGo xs ys ((x, y) : acc)",
      "zipGo _ _ acc = reverse acc"
    ]

stringSource :: Text
stringSource =
  T.unlines
    [ "pub length :: String -> Nat",
      "pub chars :: String -> List Char",
      "pub fromChars :: List Char -> String",
      "pub fromChar :: Char -> String",
      "pub join :: String -> List String -> String",
      "pub split :: String -> String -> List String",
      "pub lines :: String -> List String",
      "pub trim :: String -> String",
      "pub startsWith :: String -> String -> Bool",
      "pub endsWith :: String -> String -> Bool",
      "pub contains :: String -> String -> Bool",
      "pub replace :: String -> String -> String -> String",
      "pub take :: Nat -> String -> String",
      "pub drop :: Nat -> String -> String",
      "pub fromNat :: Nat -> String",
      "pub fromInt :: Int -> String",
      "pub fromRat :: Rat -> String",
      "pub toNat :: String -> Maybe Nat",
      "pub toInt :: String -> Maybe Int",
      "",
      "pub all :: (Char -> e Bool) -> String -> e Bool",
      "all p s = List.all p (chars s)",
      "",
      "pub any :: (Char -> e Bool) -> String -> e Bool",
      "any p s = List.any p (chars s)",
      "",
      "pub map :: (Char -> e Char) -> String -> e String",
      "map f s = fromChars (List.map f (chars s))"
    ]

{- | The typed PDF drawing operators (root ADR 0580): a program has its
width, height, alt text and operators; colours and shadings name the
swatches and gradients visible at the call.
-}
pdfSource :: Text
pdfSource =
  T.unlines
    [ "pub data Program = Program Rat Rat String (List Operator)",
      "pub data Point = Point Rat Rat",
      "pub data Operator = MoveTo Point | LineTo Point | CurveTo Point Point Point | ClosePath | Rectangle Point Rat Rat",
      "  | StrokePath | FillPath Fill | FillStrokePath Fill | EndPath | ClipPath Fill",
      "  | Group (Maybe Transform) (List Operator)",
      "  | LineWidth Rat | LineCap Cap | LineJoin Join | MiterLimit Rat | Dash (List Rat) Rat",
      "  | FillColor Symbol | StrokeColor Symbol | Shade Shading",
      "pub data Fill = NonZero | EvenOdd",
      "pub data Cap = ButtCap | RoundCap | SquareCap",
      "pub data Join = MiterJoin | RoundJoin | BevelJoin",
      "pub data Transform = Matrix Rat Rat Rat Rat Rat Rat",
      "pub data Shading = Gradient Symbol"
    ]

layoutSource :: Text
layoutSource =
  T.unlines
    [ "pub data Drawing = Drawing Rat Rat String (List Item)",
      "pub data Item = Path (Maybe Fill) (Maybe Stroke) (List Segment) | Group Transform (List Item)",
      "pub data Fill = SolidFill Symbol | GradientFill Symbol",
      "pub data Stroke = Stroke Symbol Rat",
      "pub data Segment = MoveTo Rat Rat | LineTo Rat Rat | CurveTo Rat Rat Rat Rat Rat Rat | ClosePath",
      "pub data Transform = Matrix Rat Rat Rat Rat Rat Rat | Rotate Rat Rat Rat | Translate Rat Rat"
    ]
