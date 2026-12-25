{- | The migration rule for @.emet@ files: from the notation of the old
Emet of Golem to one that the bundled @tett23/emet@ reads (root ADR 0731,
root ADR 0802).
-}
module Golem.Cli.Migrate.Emet
  ( migrateEmet,
    emetRuleName,
    emetRuleSummary,
    emetRuleAdr,
    EmetRefusal (..),
    emetRefusals,
    LegacySort (..),
    LegacyName (..),
    legacyNames,
  )
where

import Data.ByteString qualified as BS
import Data.Char (isAscii, isAsciiLower, isAsciiUpper, isDigit, isSpace)
import Data.List (intercalate)
import Data.Map.Strict qualified as Map
import Data.Maybe (catMaybes, isNothing)
import Data.Text (Text)
import Data.Text qualified as T
import Data.Text.Encoding qualified as TE
import Golem.Syntax (Diagnostic, FileId (..), Severity (..), diagnostic, mkSpan)

emetRuleName :: Text
emetRuleName = "emet-tett23-0731"

emetRuleSummary :: Text
emetRuleSummary = ".emet の公開注釈・既定値・import・ライブラリの名前を tett23/emet 互換へ書き換える"

emetRuleAdr :: Text
emetRuleAdr = "root ADR 0731、root ADR 0802"

{- | A construct that the rule does not rewrite: its name, how to correct
it, and a corrected file, which the bundled Emet reads. The messages, the
text of G03403 and the tests use the same value (root ADR 0802).
-}
data EmetRefusal = EmetRefusal
  { erConstruct :: Text,
    erAdvice :: Text,
    erFixed :: Text
  }

emetRefusals :: [EmetRefusal]
emetRefusals = [varargs, pubFn, pubBook, unknownName, declaredName, preludeImport, otherImport]

varargs :: EmetRefusal
varargs =
  EmetRefusal
    { erConstruct = "Varargs",
      erAdvice = "List にし、.gm の呼ぶ側を [f.tags [= [\"a\", \"b\"]]] の形にしてください",
      erFixed =
        T.unlines
          [ "@inline",
            "pub tags :: List String -> Inlines",
            "tags names = inline::text (String.join \"、\" names)"
          ]
    }

pubFn :: EmetRefusal
pubFn =
  EmetRefusal
    { erConstruct = "pub fn",
      erAdvice = "fn を取り、既定値を @defaults(…) に移してください。Inlines や Blocks を返す関数はコマンドになり、式から呼べません",
      erFixed =
        T.unlines
          [ "@defaults(rate = 10)",
            "pub tax :: Int -> Int -> Int",
            "tax price rate = div (price * rate) 100"
          ]
    }

pubBook :: EmetRefusal
pubBook =
  EmetRefusal
    { erConstruct = "pub book",
      erAdvice = "@book(\"名前\") の行と pub の行に分けてください",
      erFixed =
        T.unlines
          [ "@book(\"reverse-chapters\")",
            "pub reverseChapters :: List Blocks -> List Blocks",
            "reverseChapters chapters = List.reverse chapters"
          ]
    }

unknownName :: EmetRefusal
unknownName =
  EmetRefusal
    { erConstruct = "対応表に無い修飾名",
      erAdvice = "旧ライブラリの公開の型か構築子の名前か確かめて直してください",
      erFixed =
        T.unlines
          [ "import golem_host",
            "",
            "pub plain :: String -> Inlines",
            "plain s = [Text s]"
          ]
    }

declaredName :: EmetRefusal
declaredName =
  EmetRefusal
    { erConstruct = "宣言と重なる名前",
      erAdvice = "このファイルの宣言の名前を変えてください",
      erFixed =
        T.unlines
          [ "import golem_host",
            "",
            "data Pen = Pen Rat",
            "",
            "line :: Pen -> Stroke",
            "line (Pen width) = Stroke :black width"
          ]
    }

preludeImport :: EmetRefusal
preludeImport =
  EmetRefusal
    { erConstruct = "import golem::…",
      erAdvice = "import Golem.… と両方あるときは移行できないので、この行を消してください",
      erFixed =
        T.unlines
          [ "import golem_host",
            "",
            "pub note :: String -> Blocks",
            "note s = Block.paragraph (Inline.text s)"
          ]
    }

otherImport :: EmetRefusal
otherImport =
  EmetRefusal
    { erConstruct = "import Golem.…",
      erAdvice = "import golem_host にしてください",
      erFixed =
        T.unlines
          [ "import golem_host",
            "",
            "pub greet :: String -> Inlines",
            "greet name = Inline.text name"
          ]
    }

-- | Whether a name of the old library is of a type or of a constructor.
data LegacySort = LegacyType | LegacyConstructor
  deriving stock (Eq, Ord, Show)

{- | A public type or constructor of the old library, as @Layout.Item@: its
name now, and the module and the type of the prelude that declare it.
-}
data LegacyName = LegacyName
  { lnSort :: LegacySort,
    lnOld :: Text,
    lnNew :: Text,
    lnModule :: Text,
    lnType :: Text
  }
  deriving stock (Eq, Show)

{- | Every public type and constructor of the six modules of the old library
(@Golem.File@ has none). Two constructors that its compiler let no file
use, @Inline.Opaque@ and @Inline.SpanOpaque@, are not here.
-}
legacyNames :: [LegacyName]
legacyNames =
  concat
    [ from
        "Inline"
        "types"
        [ same "Inline" "Text Ruby Kenten Color CharStyle Tcy Warichu Upright Number Ref Deferred Note Sidenote Endnote IndexMark Cite ProofComment LineBreak JoinLeft JoinUp Aki Kern VariationGlyph DirectCid OpenTypeFeatures FontAxes ChannelItem Link Lang Fill HideInline Distribute FontFallback Outlined Unit QuoteMark MathInline",
          same "QuoteSide" "QuoteOpening QuoteClosing",
          same "UnitClass" "UnitIdeograph UnitWestern",
          same "UnitVertical" "UnitSideways UnitUpright",
          same "FontFallbackRole" "FontFallbackRole",
          same "MathExpr" "MathAtom MathSeq MathOp MathScript MathMatrix",
          same "RubyAnnotation" "RubyAnnotation",
          same "CiteItem" "CiteItem CiteYearItem",
          same "Locator" "Locator",
          same "LocatorValue" "LocNumber LocRange LocText",
          same "IndexKind" "IndexPoint IndexRangeBegin IndexRangeEnd IndexSee",
          same "SeeKind" "SeeAuto SeeOnly SeeAlso",
          same "TcyContent" "TcyLiteral TcyNumber",
          same "NumberStyle" "Kanji KanjiDigits TateChuYoko",
          same "KentenShape" "Sesame OpenSesame Dot OpenDot Circle OpenCircle DoubleCircle OpenDoubleCircle Triangle OpenTriangle",
          same "RefKind" "RefNumber RefTitle RefPage",
          same "AkiAmount" "Zw Sp",
          same "FontAxis" "FontAxis",
          same "Deferred" "",
          ("Span", "InlineSpan", []),
          same "Arg" "Word Keyword"
        ],
      from
        "Block"
        "types"
        [ same "Block" "Paragraph KeyedParagraph Heading BulletList OrderedList DefList TableBlock KeyedTableBlock CodeBlock FigureBlock ChannelOutput ForcedBreak PageControl BlankLines Separator FrameBlock QuoteBlock MathBlock TheoremBlock KeyedTheoremBlock PathBlock MasterBlock HideBlock HidePage TextArtBlock",
          same "PathRef" "PathNumber PathDeclared PathPainted",
          ("PathFill", "Fill", unchanged "GradientFill"),
          same "StyleKey" "StyleKey",
          same "StyleValue" "StyleWord StyleString",
          same "MathRow" "MathRow",
          same "TheoremHead" "TheoremHead",
          same "HeadingAttrs" "HeadingAttrs",
          same "ListItem" "ListItem",
          same "DefGroup" "DefGroup",
          same "Alignment" "AlignDefault AlignLeft AlignCenter AlignRight",
          same "Table" "Table",
          same "ColumnWidth" "ColumnAuto ColumnZw ColumnAbs ColumnPercent",
          same "Code" "Code",
          same "CodeLine" "CodeLine",
          same "DiffMark" "Added Removed Unchanged",
          same "Span" "Span",
          same "LocatedText" "LocatedText",
          same "FigureSource" "FigureFile FigureTikz",
          same "Figure" "Figure",
          same "Wrap" "WrapStart WrapEnd",
          same "Channel" "TocOutput IndexOutput BibliographyOutput CustomOutput",
          same "BreakKind" "BreakPage BreakRecto BreakVerso BreakColumn",
          same "PageControl" "NoBreak NoBreakLines NeedLines AdjustLines ColumnSwitch"
        ],
      from "Layout" "types" [same "Fill" "SolidFill GradientFill"],
      from
        "Layout"
        "layout"
        [ same "Drawing" "Drawing",
          ("Item", "DrawingItem", unchanged "Path Group"),
          same "Stroke" "Stroke",
          same "Segment" "MoveTo LineTo CurveTo ClosePath",
          same "Transform" "Matrix Rotate Translate"
        ],
      from
        "Pdf"
        "pdf"
        [ same "Program" "Program",
          ( "Operator",
            "Operator",
            prefixed "Pdf" "MoveTo LineTo CurveTo ClosePath Stroke Fill"
              <> unchanged "Rect FillEvenOdd FillStroke FillStrokeEvenOdd EndPath Clip ClipEvenOdd SaveState RestoreState ConcatMatrix LineWidth LineCap LineJoin MiterLimit Dash FillColorSpace FillColor StrokeColorSpace StrokeColor Shading"
          )
        ],
      from
        "Setting"
        "setting"
        [ same "WritingMode" "Horizontal Vertical",
          ("VerticalNumbers", "VerticalNumbers", prefixed "Setting" "Kanji KanjiDigits Tcy Auto AutoDigits")
        ]
    ]
  where
    from old new types =
      [ LegacyName sort (old <> "." <> name) name' ("golem::" <> new) typ'
      | (typ, typ', constructors) <- types,
        (sort, name, name') <- (LegacyType, typ, typ') : [(LegacyConstructor, c, c') | (c, c') <- constructors]
      ]
    same typ constructors = (typ, typ, unchanged constructors)
    unchanged names = [(c, c) | c <- T.words names]
    prefixed p names = [(c, p <> c) | c <- T.words names]

{- | What each qualified name of the old library becomes: the types, the
constructors, and the two values that are functions now.
-}
renames :: Map.Map Text Text
renames =
  Map.fromList $
    [("Setting.writingMode", "(setting::writingMode ())"), ("Setting.verticalNumbers", "(setting::verticalNumbers ())")]
      <> [(lnOld n, lnNew n) | n <- legacyNames]

{- | A file of the old notation in the one of @tett23/emet@. 'Left', with a
G03403 at each place, when it has a construct of 'emetRefusals'; a file
without the old notation is as it was.
-}
migrateEmet :: Text -> Either [Diagnostic] Text
migrateEmet src = case refusals ls of
  [] -> Right (T.intercalate "\n" (map lineText (rewriteHeaders (rewriteLibrary ls))))
  found -> Left (map refuse found)
  where
    ls = map lexLine (T.splitOn "\n" src)
    starts = scanl (\at l -> at + byteLength (lineText l) + 1) 0 ls
    refuse (Refused r (line, first, count) detail) =
      let tokens = ls !! line
          start = starts !! line + byteLength (lineText (take first tokens))
          end = start + byteLength (lineText (take count (drop first tokens)))
          shown = if T.null detail then "" else "（" <> detail <> "）"
       in diagnostic "G03403" Error (mkSpan (FileId 0) start end) (erConstruct r <> shown <> " は自動移行できません。" <> erAdvice r)
    byteLength = BS.length . TE.encodeUtf8

-- | A piece of a line. Its text is kept, so that the texts of the tokens make the line.
data Token = Token {tkKind :: TokenKind, tkText :: Text}
  deriving stock (Eq)

{- | A name is an identifier, with the names before it when they begin with
a capital: @Inline.text@ is one name. A string and a character are
literals.
-}
data TokenKind = Name | Literal | Comment | Space | Symbol
  deriving stock (Eq)

type Line = [Token]

lineText :: Line -> Text
lineText = T.concat . map tkText

-- | The tokens of a line. No token of either Emet goes over the end of a line.
lexLine :: Text -> Line
lexLine t = case T.uncons t of
  Nothing -> []
  Just (c, rest)
    | isSpace c -> token Space (T.length (T.takeWhile isSpace t))
    | "--" `T.isPrefixOf` t -> token Comment (T.length t)
    | c == '"' -> token Literal (1 + closed '"' rest)
    | c == '\'', isCharacter rest -> token Literal (1 + closed '\'' rest)
    | isNameChar c -> token Name (nameLength t)
    | "::" `T.isPrefixOf` t -> token Symbol 2
    | otherwise -> token Symbol 1
  where
    token kind n = Token kind (T.take n t) : lexLine (T.drop n t)
    isCharacter r = case T.unpack (T.take 2 r) of
      '\\' : _ -> True
      [_, '\''] -> True
      _ -> False
    -- the length to the closing quote and with it, or to the end of the line
    closed quote r = case T.uncons r of
      Nothing -> 0 :: Int
      Just ('\\', more) -> 1 + min 1 (T.length more) + closed quote (T.drop 1 more)
      Just (c, more)
        | c == quote -> 1
        | otherwise -> 1 + closed quote more
    nameLength r =
      let word = T.takeWhile isNameChar r
          n = T.length word
       in case T.unpack (T.take 2 (T.drop n r)) of
            ['.', next] | startsUpper word, isNameChar next -> n + 1 + nameLength (T.drop (n + 1) r)
            _ -> n
    isNameChar c = isAscii c && (isAsciiLower c || isAsciiUpper c || isDigit c || c == '_')

startsUpper :: Text -> Bool
startsUpper = maybe False (isAsciiUpper . fst) . T.uncons

isCode :: Token -> Bool
isCode t = tkKind t `notElem` [Space, Comment]

{- | The import that a line is: of a module of the old library, of another
@Golem.X@ or in another form, of golem_host, or of a module of the prelude.
-}
data Import = OldImport | OtherImport | HostImport | PreludeImport
  deriving stock (Eq)

importOf :: Line -> Maybe Import
importOf line = case map tkText (filter isCode line) of
  ["import", "golem_host"] -> Just HostImport
  "import" : "golem" : "::" : _ -> Just PreludeImport
  ["import", m] | m `elem` libraryModules -> Just OldImport
  "import" : m : _ | "Golem." `T.isPrefixOf` m -> Just OtherImport
  _ -> Nothing
  where
    libraryModules = map ("Golem." <>) ["Inline", "Block", "Layout", "Pdf", "File", "Setting"]

-- | A refused construct, its line and its first token and number of tokens there, and what the message adds.
data Refused = Refused EmetRefusal (Int, Int, Int) Text

{- | The refused constructs in the order of the file. Names are looked at
only when the file imports the old library, for only then they are
rewritten.
-}
refusals :: [Line] -> [Refused]
refusals ls = concat (zipWith3 inLine [0 ..] ls (declaredTokens ls))
  where
    old = any ((== Just OldImport) . importOf) ls
    -- the names now of the old names that the file uses, and where they are declared
    used = Map.fromList [(lnNew n, lnModule n) | n <- legacyNames, lnOld n `elem` names]
    names = [tkText t | l <- ls, isNothing (importOf l), t <- l, tkKind t == Name]
    inLine i line declared = case importOf line of
      Just OtherImport -> [whole otherImport]
      Just PreludeImport | old -> [whole preludeImport]
      Just _ -> []
      Nothing ->
        [Refused r (i, first, count) "" | Just (r, first, count) <- [header]]
          <> catMaybes (zipWith3 inToken [0 ..] line (map (`elem` declared) [0 ..]))
      where
        code = [k | (k, t) <- zip [0 ..] line, isCode t]
        whole r = Refused r (i, minimum code, maximum code - minimum code + 1) ""
        header = case [(k, line !! k) | k <- take 3 code] of
          [(k, Token Name "pub"), (k', Token Name kind), (_, next)]
            | tkText next /= "::", Just r <- lookup kind [("fn", pubFn), ("book", pubBook)] -> Just (r, k, k' - k + 1)
          _ -> Nothing
        inToken k (Token Name name) isDeclared
          | name == "Varargs" = Just (Refused varargs (i, k, 1) "")
          | not old = Nothing
          | isDeclared, Just m <- Map.lookup name used = Just (Refused declaredName (i, k, 1) (name <> " は " <> m <> " にもある"))
          | _ : second : _ <- T.splitOn "." name, startsUpper second, Map.notMember name renames = Just (Refused unknownName (i, k, 1) name)
        inToken _ _ _ = Nothing

{- | In each line, the tokens that are the name of a type or of a
constructor that the file declares. A declaration goes on over the lines
that begin with @|@ or follow a line that ends with @=@ or @|@, as in the
grammar of the old Emet.
-}
declaredTokens :: [Line] -> [[Int]]
declaredTokens = go Nothing
  where
    go _ [] = []
    go open (line : ls) =
      let code = [(k, t) | (k, t) <- zip [0 ..] line, isCode t]
          (at, rest) = case (open, code) of
            (_, []) -> (open, [])
            (Just state, (_, t) : _) | tkText t == "|" || continues state -> (open, code)
            _ -> startOf code
          (found, open') = maybe ([], at) (\state -> Just <$> scan state rest) at
       in found : go open' ls
    startOf code = case map (tkText . snd) code of
      "pub" : _ -> declaration (drop 1 code)
      _ -> declaration code
    declaration code = case code of
      (_, Token Name "data") : rest -> (Just (Declaration 0 True True), rest)
      (_, Token Name "type") : rest -> (Just (Declaration 0 True False), rest)
      _ -> (Nothing, [])
    continues state = dcDepth state > 0 || dcExpects state
    scan state [] = ([], state)
    scan state ((k, t) : rest) =
      let (found, next) = scan (step state (tkText t)) rest
       in ([k | dcExpects state, tkKind t == Name] <> found, next)
    step state t
      | t `elem` ["(", "[", "{"] = state {dcDepth = dcDepth state + 1, dcExpects = False}
      | t `elem` [")", "]", "}"] = state {dcDepth = dcDepth state - 1, dcExpects = False}
      | otherwise = state {dcExpects = dcData state && dcDepth state == 0 && t `elem` ["=", "|"]}

-- | Where a scan is in a declaration: the open brackets, whether a declared name comes next, and whether it is @data@.
data Declaration = Declaration {dcDepth :: Int, dcExpects :: Bool, dcData :: Bool}

{- | The imports of the old library as one of golem_host, and its names as
those of the prelude. The comments of the imports stay in their places.
-}
rewriteLibrary :: [Line] -> [Line]
rewriteLibrary ls
  | Just OldImport `elem` imports = go (Just HostImport `elem` imports) ls
  | otherwise = ls
  where
    imports = map importOf ls
    go _ [] = []
    go hosted (line : rest) = case importOf line of
      Just OldImport
        | not hosted -> map host line : go True rest
        | otherwise -> [comment | let { comment = filter ((== Comment) . tkKind) line }, not (null comment)] <> go True rest
      Just _ -> line : go hosted rest
      Nothing -> map rename line : go hosted rest
    host t
      | "Golem." `T.isPrefixOf` tkText t = Token Name "golem_host"
      | otherwise = t
    rename t
      | tkKind t == Name = Token Name (Map.findWithDefault (tkText t) (tkText t) renames)
      | otherwise = t

{- | @pub inline@, @pub block@ and @pub filter@ as annotations, and the
default values of their arguments as @\@defaults@. The declaration goes on
over the lines that begin with a space.
-}
rewriteHeaders :: [Line] -> [Line]
rewriteHeaders [] = []
rewriteHeaders (line : ls)
  | (indent, Token Name "pub" : afterPub) <- span isSpaceToken line,
    Token Name kind : afterKind <- dropSpace afterPub,
    kind `elem` ["inline", "block", "filter"],
    (alias, name@(Token Name _ : _)) <- aliasOf (dropSpace afterKind),
    Token Symbol "::" : _ <- dropSpace (drop 1 name) =
      let (more, rest) = span goesOn ls
          (declaration, defaults) = withoutNames (intercalate [newline] ((indent <> [Token Name "pub", Token Space " "] <> name) : more))
          annotation t = indent <> [Token Symbol t]
       in [annotation ("@defaults(" <> T.intercalate ", " [n <> " = " <> v | (n, v) <- defaults] <> ")") | not (null defaults)]
            <> [annotation ("@" <> kind <> maybe "" (\a -> "(" <> a <> ")") alias)]
            <> splitLines declaration
            <> rewriteHeaders rest
  | otherwise = line : rewriteHeaders ls
  where
    aliasOf (Token Literal a : rest) | "\"" `T.isPrefixOf` a = (Just a, dropSpace rest)
    aliasOf ts = (Nothing, ts)
    goesOn l = " " `T.isPrefixOf` lineText l && take 1 (map tkText (dropSpace l)) /= ["@"]
    splitLines ts = case break (== newline) ts of
      (l, _ : rest) -> l : splitLines rest
      (l, []) -> [l]
    newline = Token Space "\n"

isSpaceToken :: Token -> Bool
isSpaceToken = (== Space) . tkKind

dropSpace :: [Token] -> [Token]
dropSpace = dropWhile isSpaceToken

{- | The type of a signature without the names of its arguments, and the
names with a default value: @(tax :: Bool = True)@ is @Bool@ and the
default @True@ of @tax@.
-}
withoutNames :: [Token] -> ([Token], [(Text, Text)])
withoutNames ts = case break (== Token Symbol "(") ts of
  (before, open : rest)
    | Just (inner, after) <- closing 1 rest ->
        let (after', defaults) = withoutNames after
            (group, found) = case dropSpace inner of
              Token Name n : more
                | Token Symbol "::" : typed <- dropSpace more ->
                    let (typ, value) = break (== Token Symbol "=") typed
                     in ([Token Name (T.strip (lineText typ))], [(n, T.strip (lineText (drop 1 value))) | not (null value)])
              _ -> (open : inner <> [Token Symbol ")"], [])
         in (before <> group <> after', found <> defaults)
  _ -> (ts, [])
  where
    -- the tokens to the bracket that closes, and those after it
    closing :: Int -> [Token] -> Maybe ([Token], [Token])
    closing _ [] = Nothing
    closing depth (t : rest)
      | t == Token Symbol ")", depth == 1 = Just ([], rest)
      | otherwise = do
          (inner, after) <- closing (depth + nesting t) rest
          pure (t : inner, after)
    nesting t
      | t == Token Symbol "(" = 1
      | t == Token Symbol ")" = -1
      | otherwise = 0
