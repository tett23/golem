module Golem.Emet.Embed.Prelude
  ( golemPreludeFiles,
    golemAllowedEffects,
    golemHostModuleName,
    preludeImportLines,
  )
where

import Data.Map.Strict (Map)
import Data.Map.Strict qualified as Map
import Data.Text (Text)
import Data.Text qualified as T

golemHostModuleName :: Text
golemHostModuleName = "golem_host"

golemAllowedEffects :: [Text]
golemAllowedEffects =
  [ "GolemSetting",
    "GolemCommand",
    "GolemFile",
    "GolemNote",
    "GolemInline",
    "GolemBlock"
  ]

preludeImportLines :: [Text]
preludeImportLines =
  [ "import golem::types::*",
    "import golem::inline",
    "import golem::block",
    "import golem::layout",
    "import golem::pdf",
    "import golem::file",
    "import golem::setting"
  ]

golemPreludeFiles :: Map Text Text
golemPreludeFiles =
  Map.fromList
    [ ("deps/golem/emet.toml", golemToml),
      ("deps/golem/src/main.emet", ""),
      ("deps/golem/src/types.emet", typesSource),
      ("deps/golem/src/inline.emet", inlineSource),
      ("deps/golem/src/block.emet", blockSource),
      ("deps/golem/src/layout.emet", layoutSource),
      ("deps/golem/src/pdf.emet", pdfSource),
      ("deps/golem/src/file.emet", fileSource),
      ("deps/golem/src/setting.emet", settingSource),
      ("deps/golem/src/prelude.emet", "")
    ]

golemToml :: Text
golemToml =
  T.unlines
    [ "[package]",
      "name = \"golem\"",
      "version = \"0.1.0\""
    ]

typesSource :: Text
typesSource =
  T.unlines
    [ "pub type Inlines = List Inline",
      "pub type Blocks = List Block",
      "",
      "pub data Inline =",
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
      "pub data UnitVertical = UnitSideways | UnitUpright",
      "pub data FontFallbackRole = FontFallbackRole String Symbol",
      "pub data MathExpr = MathAtom String | MathSeq (List MathExpr) | MathOp String (List MathExpr) | MathScript MathExpr (Maybe MathExpr) (Maybe MathExpr) | MathMatrix String (List (List MathExpr))",
      "pub data RubyAnnotation = RubyAnnotation (List Inline) String (Maybe String)",
      "pub data CiteItem = CiteItem String (Maybe Locator) (List Inline) (List Inline) | CiteYearItem String (Maybe Locator) (List Inline) (List Inline)",
      "pub data Locator = Locator String LocatorValue",
      "pub data LocatorValue = LocNumber Nat | LocRange Nat Nat | LocText String",
      "pub data IndexKind = IndexPoint | IndexRangeBegin | IndexRangeEnd | IndexSee SeeKind (List String)",
      "pub data SeeKind = SeeAuto | SeeOnly | SeeAlso",
      "pub data TcyContent = TcyLiteral String | TcyNumber Rat",
      "pub data NumberStyle = Kanji | KanjiDigits | TateChuYoko",
      "pub data KentenShape = Sesame | OpenSesame | Dot | OpenDot | Circle | OpenCircle | DoubleCircle | OpenDoubleCircle | Triangle | OpenTriangle",
      "pub data RefKind = RefNumber | RefTitle | RefPage",
      "pub data AkiAmount = Zw Rat | Sp Nat",
      "pub data FontAxis = FontAxis String Rat",
      "pub data Deferred = Opaque Nat",
      "pub data InlineSpan = SpanOpaque",
      "pub data Arg = Word String | Keyword String String",
      "",
      "pub data Block =",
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
      "  | HideBlock (Maybe AkiAmount) AkiAmount",
      "  | HidePage Nat AkiAmount AkiAmount AkiAmount AkiAmount",
      "  | TextArtBlock (List String) (Maybe Symbol) (Maybe String) Rat",
      "",
      "pub data PathRef = PathNumber Nat | PathDeclared String String String (Maybe Symbol) | PathPainted String String String (Maybe Symbol) PathFill",
      "pub data PathFill = GradientFill Symbol",
      "pub data StyleKey = StyleKey String StyleValue",
      "pub data StyleValue = StyleWord String | StyleString String",
      "pub data MathRow = MathRow { source :: String, cells :: List MathExpr, numbered :: Bool, tag :: Maybe String, label :: Maybe String }",
      "pub data TheoremHead = TheoremHead { name :: String, number :: Maybe String, qed :: Bool }",
      "pub data HeadingAttrs = HeadingAttrs { tocTitle :: Maybe Inlines, number :: Maybe Nat, nonumber :: Bool, notoc :: Bool }",
      "pub data ListItem = ListItem (Maybe Nat) (List Block)",
      "pub data DefGroup = DefGroup (List Inlines) (List (List Block))",
      "pub data Alignment = AlignDefault | AlignLeft | AlignCenter | AlignRight",
      "pub data Table = Table { aligns :: List Alignment, widths :: List ColumnWidth, caption :: Maybe Inlines, nonumber :: Bool, style :: Maybe Symbol, header :: List Inlines, rows :: List (List Inlines) }",
      "pub data ColumnWidth = ColumnAuto | ColumnZw Rat | ColumnAbs Nat | ColumnPercent Rat",
      "pub data Code = Code { lang :: Maybe String, numbers :: Maybe Bool, file :: Maybe String, caption :: Maybe Inlines, diff :: Bool, lines :: List CodeLine, nonumber :: Bool }",
      "pub data CodeLine = CodeLine { text :: String, number :: Maybe Nat, mark :: Maybe DiffMark, highlight :: Bool, callouts :: List Nat }",
      "pub data DiffMark = Added | Removed | Unchanged",
      "pub data Span = Span { file :: Nat, start :: Nat, end :: Nat }",
      "pub data LocatedText = LocatedText { span :: Span, text :: String }",
      "pub data FigureSource = FigureFile String | FigureTikz (List LocatedText) (Maybe LocatedText)",
      "pub data Figure = Figure { source :: FigureSource, web :: Maybe String, alt :: String, wrap :: Maybe Wrap, width :: Maybe String, caption :: List Block, page :: Maybe Nat, rotate :: Bool, nonumber :: Bool }",
      "pub data Wrap = WrapStart | WrapEnd",
      "pub data Channel = TocOutput Nat | IndexOutput | BibliographyOutput | CustomOutput String (Maybe String)",
      "pub data BreakKind = BreakPage | BreakRecto | BreakVerso | BreakColumn",
      "pub data PageControl = NoBreak | NoBreakLines Nat | NeedLines Nat | AdjustLines Int | ColumnSwitch (Maybe String)"
    ]

inlineSource :: Text
inlineSource =
  T.unlines
    [ "import \"./types.emet\"",
      "import golem_host",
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
      "note xs = [Note [Paragraph Nothing xs]]",
      "",
      "pub spanOf :: Inline -> Nat -> Nat -> InlineSpan",
      "spanOf _ _ _ = SpanOpaque",
      "",
      "pub at :: InlineSpan -> Inline -> Inline",
      "at _ x = x",
      "",
      "pub inherit :: Inline -> Inline -> Inline",
      "inherit _ x = x",
      "",
      "pub call :: InlineSpan -> String -> List Arg -> <GolemCommand> List Inline",
      "call _ name _ = [Text (perform GolemCommand.call name)]",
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

blockSource :: Text
blockSource =
  T.unlines
    [ "import \"./types.emet\"",
      "",
      "pub spanOf :: Block -> InlineSpan",
      "spanOf _ = SpanOpaque",
      "",
      "pub at :: InlineSpan -> Block -> Block",
      "at _ x = x",
      "",
      "pub inherit :: Block -> Block -> Block",
      "inherit _ x = x",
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

layoutSource :: Text
layoutSource =
  T.unlines
    [ "pub data Drawing = Drawing Rat Rat String (List DrawingItem)",
      "pub data DrawingItem = Path (Maybe Fill) (Maybe Stroke) (List Segment) | Group Transform (List DrawingItem)",
      "pub data Fill = SolidFill Symbol | GradientFill Symbol",
      "pub data Stroke = Stroke Symbol Rat",
      "pub data Segment = MoveTo Rat Rat | LineTo Rat Rat | CurveTo Rat Rat Rat Rat Rat Rat | ClosePath",
      "pub data Transform = Matrix Rat Rat Rat Rat Rat Rat | Rotate Rat Rat Rat | Translate Rat Rat",
      "",
      "pub drawing :: Rat -> Rat -> String -> List DrawingItem -> Drawing",
      "drawing w h bg items = Drawing w h bg items"
    ]

pdfSource :: Text
pdfSource =
  T.unlines
    [ "pub data Program = Program Rat Rat String (List Operator)",
      "pub data Operator = MoveTo Rat Rat | LineTo Rat Rat | CurveTo Rat Rat Rat Rat Rat Rat | ClosePath | Rect Rat Rat Rat Rat | Stroke | Fill | FillEvenOdd | FillStroke | FillStrokeEvenOdd | EndPath | Clip | ClipEvenOdd | SaveState | RestoreState | ConcatMatrix Rat Rat Rat Rat Rat Rat | LineWidth Rat | LineCap Int | LineJoin Int | MiterLimit Rat | Dash (List Rat) Rat | FillColorSpace String | FillColor String | StrokeColorSpace String | StrokeColor String | Shading String",
      "",
      "pub program :: Rat -> Rat -> String -> List Operator -> Program",
      "program w h bg ops = Program w h bg ops"
    ]

fileSource :: Text
fileSource =
  T.unlines
    [ "import golem_host",
      "",
      "pub read :: String -> <GolemFile> String",
      "read path = perform GolemFile.read path"
    ]

settingSource :: Text
settingSource =
  T.unlines
    [ "import golem_host",
      "",
      "pub data WritingMode = Horizontal | Vertical",
      "pub data VerticalNumbers = Kanji | KanjiDigits | Tcy | Auto | AutoDigits",
      "",
      "pub writingMode :: Unit -> <GolemSetting> WritingMode",
      "writingMode _ = case perform GolemSetting.writingMode () of {",
      "  \"Vertical\" -> Vertical",
      "  _ -> Horizontal",
      "}",
      "",
      "pub verticalNumbers :: Unit -> <GolemSetting> VerticalNumbers",
      "verticalNumbers _ = case perform GolemSetting.verticalNumbers () of {",
      "  \"Kanji\" -> Kanji",
      "  \"KanjiDigits\" -> KanjiDigits",
      "  \"Tcy\" -> Tcy",
      "  \"Auto\" -> Auto",
      "  \"AutoDigits\" -> AutoDigits",
      "  _ -> Auto",
      "}"
    ]
