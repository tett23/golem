{- | The features of the language server as pure functions over the
workspace, in UTF-8 byte offsets (golem-lsp ADR 0001).
A requested column past the end of its line clamps to the line end, while a
line past the document or a column inside a character has no offset
(golem-lsp ADR 0003).
-}
module Golem.Lsp.Features
  ( Location (..),
    definition,
    definitionIO,
    typeDefinition,
    typeDefinitionIO,
    references,
    referencesIO,
    RenameError (..),
    EmetRenameError (..),
    renameMessage,
    RenameTarget (..),
    RenameTargetIO (..),
    toRenameTargetIO,
    resolveRename,
    resolveRenameIO,
    resolveProjectTarget,
    emetTextOf,
    emetProjectFiles,
    Completion (..),
    cmpLabel,
    cmpKind,
    cmpDocumentation,
    cmpDetail,
    cmpSnippet,
    rubyEdit,
    emetUnusedPatternEditsIO,
    CompletionKind (..),
    completions,
    completionsIO,
    FontMetadata (..),
    FontMetadataReader,
    fontMetadataCompletions,
    tomlFileCompletions,
    isSettingsFile,
    hover,
    hoverIO,
    formatting,
    formattingIO,
    Outline (..),
    outline,
    foldingRanges,
    Encoding (..),
    toLineCol,
    fromLineCol,
    chooseEncoding,
    encodingKind,
    semanticTokens,
    semanticTokensOf,
    emetSemanticTokens,
    writtenIn,
    nameTypeVariables,
  )
where

import Control.Applicative ((<|>))
import Control.Exception (IOException, try)
import Control.Monad (forM, forM_, guard, unless, when)
import Data.ByteString qualified as BS
import Data.Char (isAsciiLower, isAsciiUpper, isControl, isDigit)
import Data.Either (fromRight, rights)
import Data.Foldable (asum)
import Data.List (isPrefixOf, nub, sortOn)
import Data.Map.Strict qualified as Map
import Data.Maybe (catMaybes, fromMaybe, isJust, isNothing, listToMaybe, mapMaybe)
import Data.Ord (Down (..))
import Data.Set qualified as Set
import Data.Text (Text)
import Data.Text qualified as T
import Data.Text.Encoding qualified as TE
import Golem.Emet.Embed
  ( EmbedDiagnostic (..),
    EmbedError (..),
    EmbedExportKind (..),
    EmbedIdeCompletion (..),
    EmbedIdeDocSymbol (..),
    EmbedIdeHover (..),
    EmbedIdeLocation (..),
    EmbedIdePosition (..),
    EmbedIdeRange (..),
    EmbedIdeTextEdit (..),
    EmbedTypeStruct (..),
    ResolvedExport (..),
    formatEmbedSource,
    ideCompletions,
    ideDefinition,
    ideHover,
    ideLint,
    ideReferences,
    ideRename,
    ideSemanticTokens,
    ideTypeDefinition,
  )
import Golem.Emet.Embed qualified as Embed
import Golem.Emet.Embed.Prelude (golemAllowedEffects)
import Golem.Emet.Gm (EmbedProgram (..), embedFunctionNamespaces)
import Golem.Emet.Host (noHandlers)
import Golem.Eval.Builtin (builtinBlockCommands, parseBuiltin)
import Golem.Eval.Expr (builtinExpressionNames, embedValue, evalExpr, plainEnv)
import Golem.Eval.File.Block (fileOverrides)
import Golem.Eval.File.Context (EvalResult (..), Overrides, Space (..), Usage (..), attributeCommands, builtinInlineCommands, callsBuiltin, noOverrides, noPlugins)
import Golem.Eval.Functions (BlockFunction (bfParams), ExprFunction (ExprConstructor, efParams, efResult), FunctionNamespace (fnBlock, fnExpr, fnInline), FunctionTable (..), InlineFunction (ifParams), KeywordParam (..), Params (..))
import Golem.Eval.Value (ArgType (..), Value (..), nullaryChoiceNames, projectVarValues, typeName)
import Golem.Evaluate (Evaluated (..), metadataValues)
import Golem.Evaluate.TitleFormats (styleDefTitleFormats)
import Golem.Fmt (FormatResult (..), format)
import Golem.Lsp.Toml (Context (..), NameSite (..), Quote (..), contextAt, definedPaths, definedStrings, nameSites)
import Golem.Lsp.Workspace
import Golem.Parser (MathDelimiter (..), ParserOptions (..), parseAst, parseAstWith, parseWith)
import Golem.Parser.AST
import Golem.Parser.CST qualified as C
import Golem.Parser.SourceSettings (paragraphSeparators, sourceKeys)
import Golem.Preflight.Rules (rulesSchema)
import Golem.Project
import Golem.Project.Paths (normalizeRelative, resolveInRoot)
import Golem.Project.Style.Checks (parseStyle)
import Golem.Project.Style.Local (LocalStyles (..), StyleKind (..), charStyleKeys, layoutValueNames, noLocalStyles, paraStyleKeys, regexStyleKeys, withLocalStyles)
import Golem.Project.Style.Read (alignValues, lineBreaksValues)
import Golem.Project.Style.Resolve
  ( layoutValueSites,
    validStyleName,
  )
import Golem.Project.Style.Schema (styleSchema)
import Golem.Project.Style.Types (CharStyleDef (..), FontRole (..), RunningRef (..), Style (..), TitleFormatPart (..), builtinAkiSetNames, builtinCharStyles, builtinParaStyles, charStyle, defaultStyle, parseTitleFormat, runningFormatSites, titleFormatSites, validFontDisplayName)
import Golem.Project.TomlSchema (Leaf (..), Namespace (..), Node (..), nodeAt)
import Golem.Syntax
import Language.LSP.Protocol.Types (PositionEncodingKind (..), SemanticTokenAbsolute (..), SemanticTokenModifiers (..), SemanticTokenTypes (..))
import Numeric (showFFloat)
import System.FilePath (takeDirectory, (</>))
import Toml qualified
import Toml.Syntax.Lexer qualified as TL
import Toml.Syntax.Position qualified as TP

-- ------------------------------------------------------------------ positions

data Encoding = Utf8 | Utf16
  deriving stock (Eq, Show)

toLineCol :: Encoding -> LineIndex -> Int -> LineCol
toLineCol Utf8 = offsetToUtf8LineCol
toLineCol Utf16 = offsetToUtf16LineCol

{- | The offset of a requested position. A column longer than the line,
counted in the negotiated unit without the newline, is the line end (LSP
3.17 Position; ADR 0003); otherwise the conversion is exact.
-}
fromLineCol :: Encoding -> LineIndex -> LineCol -> Maybe Int
fromLineCol enc li lc@(LineCol l c) = do
  end <- lineEndOffset li l
  let width = lcColumn (toLineCol enc li end)
  if c > width then Just end else exact enc li lc
  where
    exact Utf8 = utf8LineColToOffset
    exact Utf16 = utf16LineColToOffset

{- | The position encoding from the client's offer (ADR 0002): UTF-8 when
offered, in whatever order; otherwise UTF-16, which every client supports.
UTF-32 is never chosen.
-}
chooseEncoding :: Maybe [PositionEncodingKind] -> Encoding
chooseEncoding offered
  | PositionEncodingKind_UTF8 `elem` fromMaybe [] offered = Utf8
  | otherwise = Utf16

encodingKind :: Encoding -> PositionEncodingKind
encodingKind Utf8 = PositionEncodingKind_UTF8
encodingKind Utf16 = PositionEncodingKind_UTF16

data Location = Location {locPath :: !FilePath, locStart :: !Int, locEnd :: !Int}
  deriving stock (Eq, Ord, Show)

-- ------------------------------------------------------------------ occurrences

-- | Something a position can stand on.
data Occurrence
  = OccImport Text -- the path of @import
  | OccVar (Maybe Text) Text -- namespace, variable
  | OccSettingRef Namespace Text
  | OccSymbolRef Namespace Text
  | OccGradientDef Text
  | OccFontRole Text Bool
  | OccFontControl Text (Maybe Text)
  | OccLabelDef Text
  | OccLabelRef Text
  | OccExpr (Located Expr)
  | OccPageRef Text
  | -- | the name of @style-def (docs/adr ADR 0014)
    OccStyleDef StyleKind Text
  | -- | a style named by @style, [style ...] or based-on of @style-def
    OccStyleRef StyleKind Text
  | -- | the name of a command of a .emet, ns.name: inline (True) or block (docs/adr/0162)
    OccCommand Bool Text
  | -- | a call of a pub fn of a .emet in an expression, ns.f(...)
    OccFunction Text
  | -- | a name in the list of an @import, with the path (root ADR 0451): the original name of an item
    OccListed Text Text
  | -- | the alias of an item of a list that differs from its original name, with the path and the original name (root ADR 0458)
    OccAlias Text Text Text
  deriving stock (Show)

labelCommands :: [Text]
labelCommands = ["ref-number", "ref-title", "ref-page"]

-- | The commands of notes, which take a label with label= (root ADR 0422).
noteCommands :: [Text]
noteCommands = ["note", "sidenote", "endnote"]

-- | Every occurrence in a source, told by where it overrides the built-in commands (root ADR 0471).
occurrencesOf :: Source -> [(SrcSpan, Occurrence)]
occurrencesOf s = occurrencesWith (sourceOverrides s) (TE.encodeUtf8 (srcText s)) (srcAst s)

{- | Where a source overrides the built-in commands, by its evaluation
(root ADR 0471). A source not evaluated (one being typed with a syntax
error) is told by its @import lines alone, each name listed from a .emet
over the built-in commands of every space of use, as one that could not
be loaded.
-}
sourceOverrides :: Source -> Overrides
sourceOverrides s = maybe (fileOverrides (FunctionTable Map.empty True Set.empty) noPlugins (srcAst s)) (usageOverrides . erUsage) (srcResult s)

{- | Every occurrence in a file with its span. The labels and the styles
the built-in commands name are occurrences only where the command calls
the built-in one (root ADR 0471); a call of an overridden name is the
function listed.
-}
occurrencesWith :: Overrides -> BS.ByteString -> File -> [(SrcSpan, Occurrence)]
occurrencesWith overrides sourceBytes file@(File _ bs) = concatMap block bs
  where
    -- the names the @import lines of the file list, which .gm calls without a namespace: the aliases (root ADR 0451, root ADR 0458)
    listed = [a | Right site <- importsOf file, a <- map lnAlias (importNames site)]
    -- a built-in name is the function listed where the file overrides it (root ADR 0471)
    called space name sp = T.isInfixOf "." name || (name `elem` listed && not (builtinName space name && builtinAt space name sp))
    builtinName space name = case space of
      InlineSpace -> isJust (parseBuiltin name)
      BlockSpace -> name `elem` builtinBlockCommands
      ExprSpace -> False
    builtinAt space name sp = callsBuiltin overrides space name (spanStart sp)
    -- the original name of each item, and its alias when it is written apart; an alias written as the original name is the original name
    listedIn bsp p args =
      concat
        [ (nsp, OccListed p n) : [(asp, if a == n then OccListed p n else OccAlias p n a) | asp /= nsp]
        | Right site <- [importSite bsp args],
          ListedName n nsp a asp <- importNames site
        ]
    block = blockWithStyle Nothing
    blockWithStyle attachedStyle (Located sp b) = case b of
      Paragraph is -> concatMap inline is
      Heading _ is -> concatMap inline is
      BulletList items -> concatMap (concatMap block) items
      OrderedList items -> concatMap (concatMap block) items
      DefList gs -> concatMap (\g -> concatMap (concatMap inline) (dgTerms g) <> concatMap (concatMap block) (dgDefs g)) gs
      Table _ h rows -> concatMap (concatMap inline) h <> concatMap (concatMap (concatMap inline)) rows
      SetVar (Located vsp v) e -> (vsp, OccVar Nothing v) : expr e
      BlockCommand (Located nsp name) args prose body -> [(nsp, OccCommand False name) | called BlockSpace name nsp] <> blockCommand (attachedStyle <|> styleTarget body) sp name args <> maybe [] (concatMap inline . locValue) prose <> concatMap block body
      Attributed cs t -> concatMap (uncurry blockWithStyle) (zip (map styleFor (tailsAfter cs t)) cs) <> maybe [] block t
      Fenced _ fbs -> concatMap block fbs
      Quoted fbs -> concatMap block fbs
      ProseFence fbs -> concatMap block fbs
      -- the commands in the caption= of a tikz fence (root ADR 0787)
      CodeBlock _ args _ -> concat [concatMap inline is | Located _ (Keyword _ (CaptionArg is)) <- args]
      _ -> []
    tailsAfter [] _ = []
    tailsAfter (_ : rest) target = (rest, target) : tailsAfter rest target
    styleFor (rest, target) = styleTarget (rest <> maybe [] pure target)
    styleTarget blocks = case dropWhile isAttribute blocks of
      [Located _ Table {}] -> Just TableStyles
      [Located _ (BlockCommand (Located nsp "table") _ _ _)] | builtinAt BlockSpace "table" nsp -> Just TableStyles
      [Located _ (BlockCommand (Located nsp "path") _ _ _)] | builtinAt BlockSpace "path" nsp -> Just LineStyles
      [Located _ (Attributed attrs target)] -> styleFor (attrs, target)
      _ -> Nothing
    isAttribute (Located _ (BlockCommand (Located nsp name) _ _ _)) = name `elem` attributeCommands && builtinAt BlockSpace name nsp
    isAttribute _ = False
    blockCommand targetStyle importSp name args = case (name, args) of
      ("import", Located asp (Positional (Word p)) : _) -> (asp, OccImport p) : listedIn importSp p args
      ("import", Located asp (Positional (StringLit p)) : _) -> (asp, OccImport p) : listedIn importSp p args
      ("set", _) | Just (Located asp n) <- contentVariableName args -> [(asp, OccVar Nothing n)]
      ("label", Located asp (Positional (Word l)) : _) -> [(asp, OccLabelDef l)]
      ("style", Located _ (Positional (ExprArg e)) : _)
        | builtinAt BlockSpace "style" importSp ->
            symbolReference (fromMaybe ParaStyles targetStyle) e
      ("style", [Located asp (Positional (Word n))])
        | builtinAt BlockSpace "style" importSp ->
            [(asp, maybe (OccStyleRef ParagraphKind n) (`OccSettingRef` n) targetStyle)]
      ("frame", Located asp (Positional nameValue') : rest)
        | builtinAt BlockSpace "frame" importSp ->
            nameReference Frames asp nameValue' <> concat [expr reference | arg <- rest, Just reference <- [variableReference arg]]
      ("master", [Located asp (Positional value')]) | builtinAt BlockSpace "master" importSp -> nameReference Masters asp value'
      ("separator", [Located asp (Positional value')]) | builtinAt BlockSpace "separator" importSp -> nameReference Separators asp value'
      ("path", _)
        | builtinAt BlockSpace "path" importSp ->
            concat [gradientArgument arg | arg <- args] <> concatMap argument args
      ("table-style", [Located asp (Positional (Word n))]) | builtinAt BlockSpace "table-style" importSp -> [(asp, OccSettingRef TableStyles n)]
      -- a regex style names a paragraph style and a character style (docs/adr ADR 0015)
      ("style-def", Located _ (Positional (Word "regex")) : Located nsp (Positional spec) : rest) ->
        nameReference ParaStyles nsp spec <> styleDefRefs CharStyles rest
      ("style-def", Located _ (Positional (Word "gradient")) : Located nsp (Positional spec) : _)
        | Just (site, n) <- nameSite nsp spec -> [(site, OccGradientDef n)]
      ("style-def", Located _ (Positional (Word k)) : Located nsp (Positional spec) : rest)
        | Just kind <- styleKindOf k,
          Just (site, n) <- nameSite nsp spec ->
            (site, OccStyleDef kind n) : styleDefRefs (styleNamespace kind) rest
      _ -> concatMap argument args
    inline (Located sp i) = case i of
      Expr e -> (sp, OccExpr e) : expr e
      Command (Located nsp name) args slots ->
        [(nsp, OccCommand True name) | called InlineSpace name nsp]
          <> ( case (name, args) of
                 _ | not (builtinAt InlineSpace name sp) -> concatMap argument args
                 (n, Located asp (Positional (Word l)) : _)
                   | n `elem` labelCommands -> [(asp, OccLabelRef l)] <> [(sp, OccPageRef l) | n == "ref-page"]
                 ("style", [Located _ (Positional (ExprArg e))]) -> symbolReference CharStyles e <> expr e
                 ("color", [Located _ (Positional (ExprArg e))]) -> symbolReference Swatches e <> expr e
                 ("style", [Located asp (Positional (Word n))]) -> [(asp, OccStyleRef CharacterKind n)]
                 ("color", [Located asp (Positional (Word n))]) -> [(asp, OccSettingRef Swatches n)]
                 (n, _)
                   | Just _ <- fontCommandDetail n ->
                       (nsp, OccFontControl n Nothing)
                         : [(argSpan, OccFontControl n key) | Located argSpan arg <- args, key <- fontArgumentKey arg]
                           <> [(argSpan, OccFontRole role quoted) | n == "cid", Located argSpan (Keyword (Located _ "font") v) <- args, (role, quoted) <- roleNames v]
                           <> concat [symbolReference FontRoles e | n == "cid", Located _ (Keyword (Located _ "font") (ExprArg e)) <- args]
                           <> concatMap argument args
                 -- the label of a note, its value at the end of the argument (root ADR 0422)
                 (n, _)
                   | n `elem` noteCommands ->
                       [(SrcSpan f (e - BS.length (TE.encodeUtf8 l)) e, OccLabelDef l) | Located (SrcSpan f _ e) (Keyword (Located _ "label") (Word l)) <- args]
                         <> concatMap argument [a | a@(Located _ (Positional _)) <- args]
                 _ -> concatMap argument args
             )
          <> concatMap (concatMap inline) slots
      SoftBreak -> []
      -- an escaped character refers to nothing (golem-parser ADR 0010)
      Escaped _ -> []
      _ -> []
    argument (Located _ a) = case a of
      Positional v -> value v
      Keyword _ v -> value v
      SplatPositional e -> expr e
      SplatKeyword e -> expr e
    value = \case
      ExprArg e -> expr e
      CommandArg i -> inline i
      CaptionArg is -> concatMap inline is
      ProseArg _ is _ -> concatMap inline is
      _ -> []
    symbolReference ns (Located sp (ESymbol name))
      | BS.take 1 (BS.drop (spanStart sp) sourceBytes) == ":" =
          [(sp, OccSymbolRef ns name)]
    symbolReference _ _ = []
    nameSite asp = \case
      Word n -> Just (asp, n)
      StringLit n -> Just (asp, n)
      ExprArg (Located at (ESymbol n)) -> Just (at, n)
      _ -> Nothing
    nameReference ns asp = \case
      ExprArg e -> symbolReference ns e <> expr e
      Word name -> [(asp, plainReference ns name)]
      StringLit name -> [(asp {spanEnd = spanEnd asp - 1}, plainReference ns name)]
      _ -> []
    plainReference ns n = maybe (OccSettingRef ns n) (`OccStyleRef` n) (symbolStyleKind ns)
    styleDefRefs ns args =
      concat
        [ nameReference namespace at v
        | Located at (Keyword (Located _ key) v) <- args,
          Just namespace <- [lookup key [("based-on", ns), ("style", CharStyles), ("font", FontRoles), ("color", Swatches)]]
        ]
    gradientArgument (Located asp (Keyword (Located _ "fill") arg)) = case arg of
      Word written -> gradientToken asp written
      StringLit written -> gradientToken (asp {spanEnd = spanEnd asp - 1}) written
      _ -> []
    gradientArgument _ = []
    gradientToken asp written =
      [(asp, OccSettingRef Gradients name) | Just name <- [T.stripPrefix "gradient:" written], validStyleName name]
    expr (Located sp e) = case e of
      EVar [v] -> [(sp, OccVar Nothing v)]
      EVar ("vars" : _ : _) -> []
      EVar (ns : v : _) -> [(sp, OccVar (Just ns) v)]
      EArray es -> concatMap expr es
      EHash kvs -> concatMap (expr . snd) kvs
      ECall "PathFill.Gradient" [name] [] -> symbolReference Gradients name <> expr name
      ECall f es kws -> [(callNameSpan sourceBytes sp f, OccFunction f) | called ExprSpace f sp] <> concatMap expr (es <> map (snd . locValue) kws)
      EUnary _ a -> expr a
      EBinary _ a b -> expr a <> expr b
      ERange a b -> expr a <> expr b
      _ -> []

-- | Top-level argument expressions may start at the opening @[=@.
callNameSpan :: BS.ByteString -> SrcSpan -> Text -> SrcSpan
callNameSpan bytes sp name =
  let needle = TE.encodeUtf8 name
      written = BS.take (spanLength sp) (BS.drop (spanStart sp) bytes)
      (prefix, rest) = BS.breakSubstring needle written
      start = spanStart sp + BS.length prefix
   in if BS.null rest then sp else sp {spanStart = start, spanEnd = start + BS.length needle}

-- ------------------------------------------------------------------ functions of .emet

data Kind = KindInline | KindBlock | KindFn | KindFilter | KindBook
  deriving stock (Eq, Ord, Show)

data Export = Export
  { exPath :: !FilePath,
    exKind :: !Kind,
    exName :: !Text,
    exFunction :: !Text,
    exSignature :: !Text,
    exLocation :: !Location,
    exReturnType :: !EmbedTypeStruct
  }
  deriving stock (Eq, Show)

programExports :: EmbedProgram -> Map.Map FilePath [Export]
programExports prog =
  Map.unionWith (<>) cmdExports exprExports
  where
    cmdExports =
      Map.mapWithKey
        ( \path res ->
            [ Export
                { exPath = path,
                  exKind = case reKind r of
                    ExportInline -> KindInline
                    ExportBlock -> KindBlock
                    ExportFilter -> KindFilter
                    ExportBook -> KindBook,
                  exName = rePublicName r,
                  exFunction = reSourceName r,
                  exSignature = Embed.exSignature (reExport r),
                  exLocation = exportSpanIn prog path (reSourceName r) (Embed.exDeclarationLine (reExport r)),
                  exReturnType = Embed.exReturnType (reExport r)
                }
            | r <- res
            ]
        )
        (epExports prog)
    exprExports =
      Map.mapWithKey
        ( \path exs ->
            [ Export
                { exPath = path,
                  exKind = KindFn,
                  exName = Embed.exName ex,
                  exFunction = Embed.exName ex,
                  exSignature = Embed.exSignature ex,
                  exLocation = exportSpanIn prog path (Embed.exName ex) (Embed.exDeclarationLine ex),
                  exReturnType = Embed.exReturnType ex
                }
            | ex <- exs
            ]
        )
        (epExprExports prog)

exportSpanIn :: EmbedProgram -> FilePath -> Text -> Int -> Location
exportSpanIn prog path name declLine = case Map.lookup path (epSources prog) of
  Nothing -> Location path 0 0
  Just text ->
    let li = mkLineIndex text
        allLines = T.lines text
        lineIdx = max 0 (declLine - 1)
        findOn idx = do
          rowText <- listToMaybe (drop idx allLines)
          let (pre, rest) = T.breakOn name rowText
          if T.null rest
            then Nothing
            else do
              lineStart <- fromLineCol Utf8 li (LineCol idx 0)
              let start = lineStart + BS.length (TE.encodeUtf8 pre)
              pure (Location path start (start + BS.length (TE.encodeUtf8 name)))
        fallbackStart = fromMaybe 0 (fromLineCol Utf8 li (LineCol lineIdx 0))
     in fromMaybe (Location path fallbackStart (fallbackStart + BS.length (TE.encodeUtf8 name))) (findOn lineIdx <|> findOn (lineIdx + 1))

emetProjectFiles :: Workspace -> Map.Map FilePath Text
emetProjectFiles ws =
  let base = maybe Map.empty epSources (lastProgramOf ws)
      overlay = Map.filterWithKey (\k _ -> isEmet k) (wsOverlay ws)
   in Map.union overlay base

emetByteToPos :: Text -> Int -> Maybe (Int, Int)
emetByteToPos text off =
  let LineCol l c = toLineCol Utf16 (mkLineIndex text) off
   in Just (l, c)

emetRangeToLocation :: Map.Map FilePath Text -> FilePath -> EmbedIdeRange -> Maybe Location
emetRangeToLocation files path (EmbedIdeRange (EmbedIdePosition sl sc) (EmbedIdePosition el ec)) = do
  text <- Map.lookup path files
  let li = mkLineIndex text
  s <- fromLineCol Utf16 li (LineCol sl sc)
  e <- fromLineCol Utf16 li (LineCol el ec)
  pure (Location path s e)

emetPosToLocation :: Map.Map FilePath Text -> FilePath -> Int -> Int -> Maybe Location
emetPosToLocation files path line1 col1 = do
  text <- Map.lookup path files
  let li = mkLineIndex text
  s <- fromLineCol Utf16 li (LineCol (max 0 (line1 - 1)) (max 0 (col1 - 1)))
  let bytesAfter = BS.takeWhile (\b -> b == 95 || b == 45 || (b >= 48 && b <= 57) || (b >= 65 && b <= 90) || (b >= 97 && b <= 122)) (BS.drop s (TE.encodeUtf8 text))
  pure (Location path s (s + BS.length bytesAfter))

-- | The functions of the .emet of the project (docs/adr/0162), when they loaded.
programOf :: Workspace -> Maybe EmbedProgram
programOf ws = wsEvaluated ws >>= evFunctions

{- | The namespaces of the .emet a source imports, with their paths: from
its syntax, so that a file being typed with an error keeps them.
-}
emetImports :: Source -> Map.Map Text FilePath
emetImports src =
  Map.fromList
    [ (ns, p)
    | Right site <- importsOf (srcAst src),
      Just ns <- [importNamespace site],
      Right p <- [emetPath (isPath site)]
    ]

{- | The names a source lists by @import of a .emet (root ADR 0451), by
their aliases (root ADR 0458), with the path of the .emet and the original
name: the first @import that lists a name.
-}
emetListed :: Source -> Map.Map Text (FilePath, Text)
emetListed src =
  Map.fromListWith
    (\_ first -> first)
    [ (lnAlias l, (p, lnName l))
    | Right site <- importsOf (srcAst src),
      l <- importNames site,
      Right p <- [emetPath (isPath site)]
    ]

-- | The path of a .emet an @import names, from the root.
emetPath :: Text -> Either () FilePath
emetPath path
  | ".emet" `T.isSuffixOf` path = either (const (Left ())) Right (normalizeRelative (T.unpack path))
  | otherwise = Left ()

-- | The function of a .emet a name of a source calls: ns.name of a kind, or a name listed by @import.
exportOf :: Workspace -> Source -> Kind -> Text -> Maybe Export
exportOf ws src kind q = programOf ws >>= \p -> exportIn p src kind q

-- | The same, in a program.
exportIn :: EmbedProgram -> Source -> Kind -> Text -> Maybe Export
exportIn p src kind q = do
  (path, n) <- emetTarget src q
  listToMaybe [e | e <- Map.findWithDefault [] path (programExports p), exKind e == kind, exName e == n]

-- | The path and original name of an explicit Emet import reference.
emetTarget :: Source -> Text -> Maybe (FilePath, Text)
emetTarget src q =
  let (ns, rest) = T.breakOn "." q
   in case T.stripPrefix "." rest of
        Just n -> (,n) <$> Map.lookup ns (emetImports src)
        Nothing -> Map.lookup q (emetListed src)

{- | The constructor name ranges of the public types callable
from .gm. The expression namespace supplies the same eligibility checks
as evaluation, including ADTs with fields that cannot cross the boundary.
-}
constructorSites :: EmbedProgram -> FilePath -> [(Text, Location)]
constructorSites prog path = [(name, site) | (name, site, _) <- constructorsOf prog path]

constructorsOf :: EmbedProgram -> FilePath -> [(Text, Location, ArgType)]
constructorsOf prog path =
  [ (name, constructorLocation prog path name, result)
  | Just namespace <- [Map.lookup path (embedFunctionNamespaces noHandlers prog)],
    (name, ExprConstructor {efResult = result}) <- Map.toList (fnExpr namespace)
  ]

constructorLocation :: EmbedProgram -> FilePath -> Text -> Location
constructorLocation prog path name = case Map.lookup path (epSources prog) of
  Nothing -> Location path 0 0
  Just text ->
    let (pre, rest) = T.breakOn name text
     in if T.null rest
          then Location path 0 0
          else
            let start = BS.length (TE.encodeUtf8 pre)
             in Location path start (start + BS.length (TE.encodeUtf8 name))

-- | Resolve a constructor call or the constructor named in an import list.
constructorDefinition :: Workspace -> Source -> Int -> Maybe Location
constructorDefinition ws src off = do
  prog <- programOf ws
  (sp, occ) <- occurrenceAt src off
  (path, name) <- case occ of
    OccFunction q | off < spanStart sp + BS.length (TE.encodeUtf8 q) -> emetTarget src q
    OccListed path n -> (,n) <$> either (const Nothing) Just (emetPath path)
    OccAlias path n _ -> (,n) <$> either (const Nothing) Just (emetPath path)
    _ -> Nothing
  lookup name (constructorSites prog path)

-- | The function a name in the list of an @import names (root ADR 0451): the first kind the .emet gives it.
listedExport :: EmbedProgram -> Text -> Text -> Maybe Export
listedExport p path n = do
  file <- either (const Nothing) Just (emetPath path)
  listToMaybe [e | e <- Map.findWithDefault [] file (programExports p), exName e == n, exKind e `elem` [KindInline, KindBlock, KindFn]]

-- | The declaration of a function of a .emet.
exportLocation :: Export -> Location
exportLocation = exLocation

-- | The calls of a function of a .emet in the sources of the project.
callsOf :: Workspace -> Export -> [Location]
callsOf ws e = maybe [] (\p -> callsIn p ws e) (programOf ws)

-- | The same, as a program has the functions.
callsIn :: EmbedProgram -> Workspace -> Export -> [Location]
callsIn p ws e =
  [ loc s sp
  | s <- allSources ws,
    (sp, occ) <- occurrencesOf s,
    case occ of
      -- the name in the list of an @import (root ADR 0451), and the alias of the item (root ADR 0458)
      OccListed path n -> n == exName e && emetPath path == Right (exPath e)
      OccAlias path n _ -> n == exName e && emetPath path == Right (exPath e)
      _ -> or [exPath e' == exPath e && exKind e' == exKind e && exName e' == exName e | Just (kind, q) <- [called occ], Just e' <- [exportIn p s kind q]]
  ]
  where
    called = \case
      OccCommand True q -> Just (KindInline, q)
      OccCommand False q -> Just (KindBlock, q)
      OccFunction q -> Just (KindFn, q)
      _ -> Nothing

-- | The function of a .emet an occurrence calls.
occurrenceExport :: Workspace -> Source -> Occurrence -> Maybe Export
occurrenceExport ws src = \case
  OccCommand inline q -> exportOf ws src (if inline then KindInline else KindBlock) q
  OccFunction q -> exportOf ws src KindFn q
  OccListed path n -> programOf ws >>= \p -> listedExport p path n
  OccAlias path n _ -> programOf ws >>= \p -> listedExport p path n
  _ -> Nothing

-- | The innermost occurrence at an offset.
occurrenceAt :: Source -> Int -> Maybe (SrcSpan, Occurrence)
occurrenceAt src off =
  listToMaybe (sortOn (spanLength . fst) [o | o@(sp, _) <- occurrencesOf src, spanStart sp <= off, off <= spanEnd sp])

allSources :: Workspace -> [Source]
allSources ws =
  mapMaybe (sourceOf ws) (maybe [] (map sfPath . Map.elems . projectSources . evProject) (wsEvaluated ws))
    <> Map.elems (wsLoose ws)

loc :: Source -> SrcSpan -> Location
loc s sp = Location (srcPath s) (spanStart sp) (spanEnd sp)

-- ------------------------------------------------------------------ project names

data ProjectName
  = StyleName !Namespace !Text
  | LocalStyleName !FilePath !Namespace !Text
  | ManifestName ![Text]
  | LayoutName !Text !Text
  deriving stock (Eq, Show)

data ProjectSite = ProjectSite
  { psKey :: !ProjectName,
    psLocation :: !Location,
    psDeclaration :: !Bool,
    psQuote :: !(Maybe Quote),
    psSymbol :: !Bool,
    -- | in the string literal of a caption=, where a quote is written \" (root ADR 0787)
    psInCaption :: !Bool
  }
  deriving stock (Eq, Show)

projectSettingSites :: Workspace -> [ProjectSite]
projectSettingSites ws = styleNames <> manifestNames <> layoutNames <> concatMap (fst . projectFormatSites "style.toml") (settingsFormats styleText)
  where
    styleText = fromMaybe "" (settingsText ws "style.toml")
    styleNames = concatMap styleSite (nameSites styleText)
    styleSite site = case (reverse ps, nameValue site) of
      (n : parents, Nothing)
        | Just (NNamed (Just ns) _) <- nodeAt styleSchema (reverse parents) >>= tableOf ->
            [atName "style.toml" site (StyleName ns n) True]
      (_, Just n)
        | Just ns <- nodeAt styleSchema ps >>= referenceKind ->
            [atName "style.toml" site (StyleName ns n) False]
      (["fill", _, "paths"], Just written)
        | Just name <- T.stripPrefix "gradient:" written,
          validStyleName name ->
            let end = nameEnd site
             in [ProjectSite (StyleName Gradients name) (Location "style.toml" (end - BS.length (TE.encodeUtf8 name)) end) False (Just (nameQuote site)) False False]
      _ -> []
      where
        ps = namePath site
    referenceKind (NValue (LRef ns)) = Just ns
    referenceKind (NArray node) = referenceKind node
    referenceKind (NEither nodes) = listToMaybe (mapMaybe referenceKind nodes)
    referenceKind _ = Nothing
    manifestNames =
      [ atName "manifest.toml" site (ManifestName (n : rest)) True
      | site <- maybe [] nameSites (settingsText ws "manifest.toml"),
        isNothing (nameValue site),
        "vars" : n : rest <- [namePath site]
      ]
    layoutNames =
      [ ProjectSite (LayoutName k n) (Location "style.toml" start end) def Nothing False False
      | (k, n, start, end, def) <- layoutValueSites styleText
      ]
    atName f site key def = ProjectSite key (Location f (nameStart site) (nameEnd site)) def (Just (nameQuote site)) False False

{- | The string literals that are text of the source: caption= of the tikz
fences after @math, and the values of the index marks (root ADR 0789).
-}
captionValues :: File -> [SrcSpan]
captionValues (File _ blocks) = concatMap block blocks
  where
    block (Located _ b) = case b of
      Paragraph is -> inlines is
      Heading _ is -> inlines is
      Table _ headers rows -> concatMap inlines (headers <> concat rows)
      BulletList items -> concatMap (concatMap block) items
      OrderedList items -> concatMap (concatMap block) items
      DefList groups -> concat [concatMap inlines terms <> concatMap (concatMap block) defs | DefGroup terms defs <- groups]
      BlockCommand _ args prose body -> concatMap argument args <> maybe [] (inlines . locValue) prose <> concatMap block body
      Attributed _ (Just (Located _ (CodeBlock _ args _))) -> [sp | Located sp (Keyword _ (CaptionArg _)) <- args]
      Attributed attrs body -> concatMap block (attrs <> maybe [] pure body)
      Fenced _ body -> concatMap block body
      Quoted body -> concatMap block body
      ProseFence body -> concatMap block body
      _ -> []
    inlines = concatMap $ \(Located _ i) -> case i of
      Command _ args slots -> concatMap argument args <> concatMap inlines slots
      _ -> []
    argument (Located sp a) = case a of
      Positional (CommandArg i) -> inlines [i]
      Keyword _ (CommandArg i) -> inlines [i]
      Keyword _ (ProseArg (StringLit _) _ _) -> [sp]
      _ -> []

projectSourceSites :: Source -> [ProjectSite]
projectSourceSites src
  | not (srcInProject src) = []
  | otherwise = concatMap fromOccurrence (occurrencesOf src) <> manifestRefs <> concatMap (fst . projectFormatSites (srcPath src)) (sourceFormats src)
  where
    localNames = Set.fromList (mapMaybe (localDeclaration . snd) (occurrencesOf src))
    fromOccurrence (sp, occ) = case occ of
      OccFontRole role quoted -> [fontRoleSite sp role quoted]
      OccStyleDef kind n -> [localSite sp (styleNamespace kind) n]
      OccGradientDef n -> [localSite sp Gradients n]
      OccStyleRef kind n -> [withScope (styleNamespace kind) n (styleRef sp (styleNamespace kind) n)]
      OccSettingRef ns n -> [withScope ns n (styleRef sp ns n)]
      OccSymbolRef ns n -> [withScope ns n (symbolSite sp ns n)]
      _ -> []
    withScope ns n site
      | Set.member (ns, n) localNames = site {psKey = LocalStyleName (srcPath src) ns n}
      | otherwise = site
    localSite sp ns n =
      let initial = BS.take 1 (BS.drop (spanStart sp) symbolBytes)
          site
            | initial == ":" = symbolSite sp ns n
            | initial == "\"" = styleRef (sp {spanEnd = spanEnd sp - 1}) ns n
            | otherwise = styleRef sp ns n
       in site {psDeclaration = True, psKey = LocalStyleName (srcPath src) ns n}
    fontRoleSite sp role False = (styleRef sp FontRoles role) {psQuote = Just Bare}
    fontRoleSite sp role True = ProjectSite (StyleName FontRoles role) location False (Just Basic) False (atCaption sp)
      where
        encoded = TE.encodeUtf8 (srcText src)
        start = spanStart sp
        value = BS.take (spanLength sp) (BS.drop start encoded)
        content = maybe start (start + 1 +) (BS.elemIndex 34 value)
        location = Location (srcPath src) content (spanEnd sp - closing sp)
    symbolBytes = TE.encodeUtf8 (srcText src)
    symbolSite sp ns n =
      let start = spanStart sp + 1
          quoted = BS.take 1 (BS.drop start symbolBytes) `elem` ["\"", "\\"]
          mark = if quoted then closing sp else 0
          location = Location (srcPath src) (start + mark) (spanEnd sp - mark)
       in ProjectSite (StyleName ns n) location False (Just (if quoted then Basic else Bare)) True (atCaption sp)
    -- the bytes of a quote of a string literal
    closing sp = if atCaption sp then 2 else 1
    atCaption sp = any (\c -> spanStart c <= spanStart sp && spanEnd sp <= spanEnd c) captions
    captions = captionValues (srcAst src)
    styleRef sp ns n = ProjectSite (StyleName ns n) nameLocation False Nothing False (atCaption sp)
      where
        end = spanEnd sp
        nameLocation = Location (srcPath src) (end - BS.length (TE.encodeUtf8 n)) end
    manifestRefs
      | "vars" `T.isInfixOf` srcText src = varRefs (C.withPositions (srcFile src) (srcCst src))
      | otherwise = []
    varRefs [] = []
    varRefs (C.Positioned _ C.NVarExpr depth _ : rest) =
      let (children, remaining) = span ((> depth) . C.posDepth) rest
          identifiers = [(sp, n) | C.Positioned sp C.KIdent depth' (Just n) <- children, depth' == depth + 1]
       in case identifiers of
            (_, "vars") : names -> varParts [] names <> varRefs remaining
            _ -> varRefs remaining
    varRefs (_ : rest) = varRefs rest
    varParts path parts = projectPathSites (srcPath src) path [(spanStart sp, n) | (sp, n) <- parts]

symbolStyleKind :: Namespace -> Maybe StyleKind
symbolStyleKind CharStyles = Just CharacterKind
symbolStyleKind ParaStyles = Just ParagraphKind
symbolStyleKind _ = Nothing

styleNamespace :: StyleKind -> Namespace
styleNamespace CharacterKind = CharStyles
styleNamespace ParagraphKind = ParaStyles

locallyDefined :: Source -> Namespace -> Text -> Bool
locallyDefined src ns name = any ((== Just (ns, name)) . localDeclaration . snd) (occurrencesOf src)

localDeclaration :: Occurrence -> Maybe (Namespace, Text)
localDeclaration (OccGradientDef name) = Just (Gradients, name)
localDeclaration (OccStyleDef kind name) = Just (styleNamespace kind, name)
localDeclaration _ = Nothing

projectPathSites :: FilePath -> [Text] -> [(Int, Text)] -> [ProjectSite]
projectPathSites _ _ [] = []
projectPathSites file path ((start, name) : rest) =
  let key = path <> [name]
      end = start + BS.length (TE.encodeUtf8 name)
   in ProjectSite (ManifestName key) (Location file start end) False Nothing False False : projectPathSites file key rest

type FormatSource = (Int, Text, [(RunningRef, Bool)])

settingsFormats :: Text -> [FormatSource]
settingsFormats text =
  [ (start, raw, refs)
  | (sp, refs) <- [(extent, rs) | (_, extent, rs) <- runningFormatSites (FileId 0) text] <> titleFormatSites (FileId 0) text,
    let start = spanStart sp
        tailText = TE.decodeUtf8Lenient (BS.drop start (TE.encodeUtf8 text))
        raw = case TL.scanToken TL.ValueContext (TP.Located TP.startPos tailText) of
          Right (_, TP.Located _ rest) -> T.take (T.length tailText - T.length rest) tailText
          Left _ -> ""
  ]

sourceFormats :: Source -> [FormatSource]
sourceFormats src =
  [ (start, raw, [(r, q) | FormatRef r q <- parts])
  | (sp, _, value) <- styleDefTitleFormats (srcAst src),
    let start = spanStart sp
        raw = TE.decodeUtf8Lenient (BS.take (spanLength sp) (BS.drop start (TE.encodeUtf8 (srcText src)))),
    Right parts <- [parseTitleFormat value]
  ]

{- | Use the parsed slots to restrict edits to actual references. If an
escape hides a spelling, block renames of every segment of that slot.
-}
projectFormatSites :: FilePath -> FormatSource -> ([ProjectSite], [[Text]])
projectFormatSites file (start, raw, refs) = foldMap sitesFor (nub projectRefs)
  where
    projectRefs = [(names, optional) | (RefProjectVar names, optional) <- refs]
    sitesFor ref@(names, optional)
      | length positions == length (filter (== ref) projectRefs) =
          (concatMap (projectPathSites file [] . segments names . (start +)) positions, [])
      | otherwise = ([], [names])
      where
        token = "vars." <> T.intercalate "." names <> if optional then "?" else ""
        positions = map (+ 5) (formatSlotOffsets token raw)
    segments [] _ = []
    segments (n : ns) at' = (at', n) : segments ns (at' + BS.length (TE.encodeUtf8 n) + 1)

projectSites :: Workspace -> [ProjectSite]
projectSites ws = projectSettingSites ws <> concatMap projectSourceSites (allSources ws) <> layoutSourceSites ws

layoutSourceSites :: Workspace -> [ProjectSite]
layoutSourceSites ws =
  [ ProjectSite (LayoutName k n) at' def Nothing False False
  | text <- maybe [] pure (settingsText ws "style.toml"),
    not (null (layoutValueSites text)),
    (k, n, at', def) <- layoutSites ws text,
    locPath at' /= "style.toml"
  ]

projectSiteAt :: Workspace -> FilePath -> Int -> Maybe ProjectSite
projectSiteAt ws path off =
  listToMaybe [s | s <- relevant, let l = psLocation s, locPath l == path, locStart l <= off, off < locEnd l]
  where
    relevant
      | path == "manifest.toml" || path == "style.toml" = projectSettingSites ws
      | otherwise = maybe [] projectSourceSites (sourceOf ws path) <> layoutSourceSites ws

projectDefinitions :: Workspace -> ProjectName -> [Location]
projectDefinitions ws key =
  take 1 [psLocation s | s <- declarations key, psDeclaration s, psKey s == key]
  where
    declarations (LocalStyleName file _ _) = maybe [] projectSourceSites (sourceOf ws file)
    declarations _ = projectSettingSites ws

projectNameHover :: Workspace -> ProjectName -> Maybe Text
projectNameHover ws key = do
  guard (not (null (projectDefinitions ws key)))
  case key of
    StyleName ns n -> Just (n <> " :: " <> namespaceType ns <> display ns n)
    LocalStyleName _ ns n -> Just (n <> " :: " <> namespaceType ns)
    ManifestName path -> do
      value <- valueAt path (projectVarsOf ws)
      Just (T.intercalate "." path <> " :: " <> typeName value)
    LayoutName kind n -> Just (n <> " :: " <> case kind of "length" -> "長さ"; "aki" -> "アキ量"; _ -> "個数")
  where
    display FontRoles n = maybe "" (\v -> "（" <> v <> "）") $ do
      text <- settingsText ws "style.toml"
      listToMaybe [v | site <- nameSites text, namePath site == ["fonts", n, "display-name"], Just v <- [nameValue site], validFontDisplayName v]
    display _ _ = ""
    namespaceType = \case
      FontRoles -> "フォント役割"
      Swatches -> "色見本"
      CharStyles -> "文字スタイル"
      ParaStyles -> "段落スタイル"
      AkiSets -> "アキ量のセット"
      Masters -> "マスター"
      Frames -> "フレーム"
      LineStyles -> "線のスタイル"
      Paths -> "パス"
      TableStyles -> "表のスタイル"
      Gradients -> "グラデーション"
      Separators -> "区切りスタイル"
      KinsokuSets -> "禁則の集合"
    valueAt [n] table = Map.lookup n table
    valueAt (n : rest) table = case Map.lookup n table of
      Just (VHash nested) -> valueAt rest nested
      _ -> Nothing
    valueAt [] _ = Nothing

-- | Rename only sites bound to the selected declaration, preserving their spelling form.
resolveProjectTarget :: Workspace -> FilePath -> Int -> Either RenameError RenameTarget
resolveProjectTarget ws path off = do
  site <- maybe (Left NotAProjectName) Right (projectSiteAt ws path off)
  case psKey site of
    LayoutName {} -> maybe (Left NotAProjectName) (\t -> resolveLayoutTarget ws t path off) (settingsText ws "style.toml")
    key -> do
      when (null (projectDefinitions ws key)) (Left NotAProjectName)
      pure (RenameTarget (psLocation site) (nameOf key) (rename key))
  where
    nameOf (StyleName _ n) = n
    nameOf (LocalStyleName _ _ n) = n
    nameOf (ManifestName keys) = last keys
    nameOf (LayoutName _ n) = n
    rename key new = do
      let sites = projectSites ws
          target = filter ((== key) . psKey) sites
      validateSource key
      newKey <- renamed new key
      forM_ [key, newKey] $ \case
        ManifestName names -> forM_ uncertainFormats $ \(file, refs) ->
          when (any (isPrefixOf names) refs) (Left (ProjectNameUnclear file))
        _ -> pure ()
      if key == newKey
        then Right []
        else do
          when (any ((== newKey) . psKey) sites || shadowed target newKey) (Left (ProjectNameTaken new))
          nub <$> mapM (edit new) target
    uncertainFormats =
      ("style.toml", concatMap (snd . projectFormatSites "style.toml") (maybe [] settingsFormats (settingsText ws "style.toml")))
        : [(srcPath src, concatMap (snd . projectFormatSites (srcPath src)) (sourceFormats src)) | src <- allSources ws, srcInProject src]
    renamed new (StyleName ns n)
      | elem n (reserved ns) || elem new (reserved ns) = Left (ProjectNameTaken new)
      | ns `elem` [CharStyles, ParaStyles, Frames, LineStyles, Paths, TableStyles, Gradients, Separators, KinsokuSets] && not (validStyleName new) = Left (InvalidProjectName new)
      | otherwise = Right (StyleName ns new)
    renamed new (LocalStyleName file ns n)
      | not (validStyleName new) = Left (InvalidProjectName new)
      | new /= n, not (null (projectDefinitions ws (StyleName ns new))) = Left (ProjectNameTaken new)
      | otherwise = Right (LocalStyleName file ns new)
    renamed new key@(ManifestName ks)
      | validSource new key = Right (ManifestName (init ks <> [new]))
      | otherwise = Left (InvalidProjectName new)
    renamed _ LayoutName {} = Left NotAProjectName
    reserved FontRoles = ["body"]
    reserved KinsokuSets = ["none"]
    reserved ns = builtinNames ns
    validateSource key = do
      let settings = case key of ManifestName {} -> "manifest.toml"; _ -> "style.toml"
      case settingsText ws settings >>= either (const Nothing) Just . Toml.parse of
        Nothing -> Left (ProjectNameUnclear settings)
        Just _ -> pure ()
      forM_ [s | s <- allSources ws, srcInProject s] $ \s -> do
        let (_, _, ds) = parseAstWith (sourceSyntax ws) (srcFile s) (srcText s)
        when (hasErrors ds) (Left (ProjectNameUnclear (srcPath s)))
    shadowed target (StyleName ns n) =
      any (\s -> elem (srcPath s) paths && locallyDefined s ns n) (allSources ws)
      where
        paths = map (locPath . psLocation) target
    shadowed _ _ = False
    edit new s = case psQuote s of
      _ | T.null new || T.any isControl new -> Left (InvalidProjectName new)
      Nothing | validSource new (psKey s) -> Right (psLocation s, new)
      Nothing -> Left (InvalidProjectName new)
      Just Basic -> Right (psLocation s, inPlace s (escaped new))
      Just Literal | not (T.any (== '\'') new) -> Right (psLocation s, new)
      Just Literal -> Left (InvalidProjectName new)
      Just Bare | psSymbol s && isBareSymbolName new -> Right (psLocation s, new)
      Just Bare | not (psSymbol s) && T.all bare new -> Right (psLocation s, new)
      Just Bare -> Right (psLocation s, inPlace s ("\"" <> escaped new <> "\""))
    -- in the string literal of a caption= every " and \ is escaped once more (root ADR 0787)
    inPlace s written = if psInCaption s then escaped written else written
    validSource new (ManifestName _) = case T.uncons new of
      Just (first, rest) -> exprNameStart first && T.all (\c -> exprNameStart c || isDigit c) rest
      Nothing -> False
    validSource new _ = T.all bare new
    exprNameStart c = isAsciiLower c || isAsciiUpper c || c == '_'
    bare c = isAsciiLower c || isAsciiUpper c || isDigit c || c == '_' || c == '-'
    escaped = T.concatMap (\case '"' -> "\\\""; '\\' -> "\\\\"; c -> T.singleton c)

-- ------------------------------------------------------------------ definition

definition :: Workspace -> FilePath -> Int -> [Location]
definition ws path off
  | Just site <- projectSiteAt ws path off = projectDefinitions ws (psKey site)
  | otherwise = ordinaryDefinition ws path off

ordinaryDefinition :: Workspace -> FilePath -> Int -> [Location]
ordinaryDefinition ws path off = case sourceOf ws path of
  -- a name in a .emet is resolved via definitionIO (root ADR 0733)
  Nothing -> []
  Just src | Just e <- occurrenceAt src off >>= occurrenceExport ws src . snd -> [exportLocation e]
  Just src | Just l <- constructorDefinition ws src off -> [l]
  -- A syntax error in any chapter can skip evaluation while leaving the
  -- import graph and the declarations of its variable files available.
  Just src
    | srcInProject src,
      Nothing <- srcResult src,
      Just (sp, occ) <- occurrenceAt src off,
      Just (target, name) <- variableAt ws Nothing src sp occ,
      Just declaration <- sourceOf ws target,
      [nameSite] <- [site | (n, site) <- setSites (srcAst declaration), n == name] ->
        [loc declaration nameSite]
  Just src -> case snd <$> occurrenceAt src off of
    Just (OccImport p) -> [Location (T.unpack p) 0 0 | T.unpack p `elem` wsSourceFiles ws || any ((== T.unpack p) . srcPath) (allSources ws)]
    Just (OccVar Nothing v) -> case [loc src sp | Just r <- [srcResult src], (d, sp) <- usageDefined (erUsage r), d == v] of
      [] -> listedVar src (\a _ -> a == v)
      own -> own
    -- a variable in the list of an @import (root ADR 0451), by its original name or its alias (root ADR 0458)
    Just (OccListed _ v) -> listedVar src (\_ n -> n == v)
    Just (OccAlias _ n _) -> listedVar src (\_ o -> o == n)
    Just (OccVar (Just ns) v) ->
      [ loc t sp
      | Just r <- [srcResult src],
        (ns', target, _) <- usageImports (erUsage r),
        ns' == ns,
        Just t <- [sourceOf ws target],
        Just tr <- [srcResult t],
        (d, sp) <- usageDefined (erUsage tr),
        d == v
      ]
    Just (OccLabelRef l) -> labelDefs ws l
    Just (OccLabelDef l) -> labelDefs ws l
    -- a style defined (or overridden) in the file; style.toml keeps no positions (docs/adr ADR 0014)
    Just (OccStyleRef k n) -> styleDefs src k n
    Just (OccSymbolRef ns n) -> maybe [] (\k -> styleDefs src k n) (symbolStyleKind ns)
    Just (OccStyleDef k n) -> styleDefs src k n
    _ -> []
  where
    -- the @set of the original name of an item an @import of the source lists, the item chosen by its alias and its original name (root ADR 0451, root ADR 0458)
    listedVar src which =
      nub
        [ loc t sp
        | Just r <- [srcResult src],
          (a, n, target, _) <- usageListed (erUsage r),
          which a n,
          Just t <- [sourceOf ws target],
          Just tr <- [srcResult t],
          (d, sp) <- usageDefined (erUsage tr),
          d == n
        ]

definitionIO :: Workspace -> FilePath -> Int -> IO [Location]
definitionIO ws path off
  | isEmet path = case emetText ws path of
      Nothing -> pure []
      Just text -> case emetByteToPos text off of
        Nothing -> pure []
        Just (line, col) -> do
          let files = emetProjectFiles ws
          res <- ideDefinition files path line col
          pure $ case res of
            Right (Just (EmbedIdeLocation f r)) -> maybe [] pure (emetRangeToLocation files f r)
            _ -> []
  | otherwise = pure (definition ws path off)

{- | The declarations of a name's types in .emet or at its manuscript call
(root ADR 0554). A call's argument text is not part of its name.
-}
typeDefinition :: Workspace -> FilePath -> Int -> [Location]
typeDefinition ws path off = fromMaybe [] $ do
  prog <- programOf ws
  pure (nub (locations prog))
  where
    locations prog = case sourceOf ws path of
      Nothing -> []
      Just src ->
        concat
          [ embedTypeLocations prog (exPath e) (exReturnType e)
          | (sp, occ) <- occurrencesOf src,
            spanStart sp <= off,
            Just end <- [callNameEnd sp occ],
            off < end,
            Just e <- [occurrenceExport ws src occ]
          ]
    callNameEnd sp (OccFunction q) = Just (spanStart sp + BS.length (TE.encodeUtf8 q))
    callNameEnd sp (OccCommand _ _) = Just (spanEnd sp)
    callNameEnd _ _ = Nothing

embedTypeLocations :: EmbedProgram -> FilePath -> EmbedTypeStruct -> [Location]
embedTypeLocations prog path = go
  where
    go = \case
      TyUnit -> []
      TyCon name args -> lookupInScope name <> concatMap go args
      TyQualCon _ name args -> lookupInScope name <> concatMap go args
      TyList a -> go a
      TyTuple as -> concatMap go as
      TyData _ name args -> lookupInScope name <> concatMap go args
      TyArrow a b -> go a <> go b
      TyVar _ -> []
      TyOther _ -> []
    lookupInScope name =
      case lookupType path name of
        [] -> concatMap (`lookupType` name) (importedPaths path)
        xs -> xs
    importedPaths p = case Map.lookup p (epSources prog) of
      Nothing -> []
      Just text ->
        [ resolved
        | line <- T.lines text,
          Just rest <- [T.stripPrefix "import \"" (T.stripStart line)],
          let (rel, after) = T.breakOn "\"" rest,
          not (T.null after),
          let dir = takeDirectory p
              joined = if dir == "." then T.unpack rel else dir </> T.unpack rel,
          Right resolved <- [normalizeRelative joined]
        ]
    lookupType p name = case Map.lookup p (epSources prog) of
      Nothing -> []
      Just text ->
        let needle = "type " <> name
            (pre, rest) = T.breakOn needle text
         in if T.null rest
              then []
              else
                let start = BS.length (TE.encodeUtf8 pre) + 5
                 in [Location p start (start + BS.length (TE.encodeUtf8 name))]

typeDefinitionIO :: Workspace -> FilePath -> Int -> IO [Location]
typeDefinitionIO ws path off
  | isEmet path = case emetText ws path of
      Nothing -> pure []
      Just text -> case emetByteToPos text off of
        Nothing -> pure []
        Just (line, col) -> do
          let files = emetProjectFiles ws
          res <- ideTypeDefinition files path line col
          pure $ case res of
            Right locs -> nub (mapMaybe (\(EmbedIdeLocation f r) -> emetRangeToLocation files f r) locs)
            _ -> []
  | otherwise = case sourceOf ws path of
      Nothing -> pure []
      Just src ->
        let files = emetProjectFiles ws
            callNameEnd sp (OccFunction q) = Just (spanStart sp + BS.length (TE.encodeUtf8 q))
            callNameEnd sp (OccCommand _ _) = Just (spanEnd sp)
            callNameEnd _ _ = Nothing
            targets =
              [ exLocation e
              | (sp, occ) <- occurrencesOf src,
                spanStart sp <= off,
                Just end <- [callNameEnd sp occ],
                off < end,
                Just e <- [occurrenceExport ws src occ]
              ]
         in case targets of
              (Location targetPath s _ : _)
                | Just targetText <- Map.lookup targetPath files,
                  Just (line, col) <- emetByteToPos targetText s -> do
                    res <- ideTypeDefinition files targetPath line col
                    pure $ case res of
                      Right locs -> nub (mapMaybe (\(EmbedIdeLocation f r) -> emetRangeToLocation files f r) locs)
                      _ -> []
              _ -> pure (typeDefinition ws path off)

styleDefs :: Source -> StyleKind -> Text -> [Location]
styleDefs src k n = take 1 [loc src sp | (sp, OccStyleDef k' n') <- occurrencesOf src, k' == k, n' == n]

styleKindOf :: Text -> Maybe StyleKind
styleKindOf = \case
  "character" -> Just CharacterKind
  "paragraph" -> Just ParagraphKind
  _ -> Nothing

labelDefs :: Workspace -> Text -> [Location]
labelDefs ws l = [loc s sp | s <- allSources ws, (sp, OccLabelDef l') <- occurrencesOf s, l' == l]

labelRefs :: Workspace -> Text -> [Location]
labelRefs ws l = [loc s sp | s <- allSources ws, (sp, OccLabelRef l') <- occurrencesOf s, l' == l]

-- ------------------------------------------------------------------ references

{- | References, the definition included. Labels are searched across files;
a variable in its file and through namespaces in the files importing it.
-}
references :: Workspace -> FilePath -> Int -> [Location]
references ws path off
  | Just site <- projectSiteAt ws path off,
    let key = psKey site,
    not (null (projectDefinitions ws key)) =
      nub [psLocation occurrence | occurrence <- projectSites ws, psKey occurrence == key]
references ws path off = case sourceOf ws path of
  -- references in a .emet are resolved via referencesIO (root ADR 0733)
  Nothing -> []
  -- an alias: the alias, the references by it in the file and the definition of the original name (root ADR 0458)
  Just src | Just al <- aliasAt ws src off -> nub (aliasPlaces ws src al <> originalDefinition ws src al)
  Just src | Just e <- occurrenceAt src off >>= occurrenceExport ws src . snd -> callsOf ws e
  -- a variable of @set: the places its rename writes (root ADR 0454)
  Just _ | Right var <- variableAtOffset ws path off -> variableOccurrences ws Nothing var
  Just src -> case snd <$> occurrenceAt src off of
    Just (OccLabelRef l) -> nub (labelDefs ws l <> labelRefs ws l)
    Just (OccLabelDef l) -> nub (labelDefs ws l <> labelRefs ws l)
    Just (OccVar Nothing v) -> varRefs src v
    Just (OccVar (Just ns) v) ->
      case [target | Just r <- [srcResult src], (ns', target, _) <- usageImports (erUsage r), ns' == ns] of
        (target : _) | Just t <- sourceOf ws target -> varRefs t v
        _ -> []
    _ -> []
  where
    varRefs t v =
      nub $
        [loc t sp | (sp, OccVar Nothing v') <- occurrencesOf t, v' == v]
          <> [ loc s sp
             | s <- allSources ws,
               Just r <- [srcResult s],
               (ns, target, _) <- usageImports (erUsage r),
               target == srcPath t,
               (sp, OccVar (Just ns') v') <- occurrencesOf s,
               ns' == ns,
               v' == v
             ]

-- | References in IO, handling .emet via tett23/emet and cross-file .gm calls.
referencesIO :: Workspace -> FilePath -> Int -> IO [Location]
referencesIO ws path off
  | isEmet path = case emetText ws path of
      Nothing -> pure []
      Just text -> case emetByteToPos text off of
        Nothing -> pure []
        Just (line, col) -> do
          let files = emetProjectFiles ws
          res <- ideReferences files path line col True
          let emetRefs = case res of
                Right locs -> mapMaybe (\(EmbedIdeLocation f r) -> emetRangeToLocation files f r) locs
                _ -> []
          exports <- maybe (pure []) (exportsAt files path line col) (programOf ws)
          pure (nub (emetRefs <> concatMap (callsOf ws) exports))
  | otherwise = pure (references ws path off)

-- | The exports that the name at a position of a .emet declares or uses: those of the file that declares it.
exportsAt :: Map.Map FilePath Text -> FilePath -> Int -> Int -> EmbedProgram -> IO [Export]
exportsAt files path line col prog =
  ideDefinition files path line col >>= \case
    Right (Just (EmbedIdeLocation f r))
      | Just (Location _ s _) <- emetRangeToLocation files f r,
        Just text <- Map.lookup f files ->
          let (before, rest) = BS.splitAt s (TE.encodeUtf8 text)
              lead = BS.takeWhileEnd (/= 10) before
              -- a local name of the same spelling is not at the head of a line
              declares e = lead `elem` ["", "pub "] && startsWithName (TE.encodeUtf8 (exFunction e)) rest
           in pure (filter declares (Map.findWithDefault [] f (programExports prog)))
    _ -> pure []
  where
    startsWithName name rest = case BS.stripPrefix name rest of
      Just after -> not (maybe False (isEmetNameByte . fst) (BS.uncons after))
      Nothing -> False
    isEmetNameByte b = b == 95 || b == 39 || (b >= 48 && b <= 57) || (b >= 65 && b <= 90) || (b >= 97 && b <= 122)

-- ------------------------------------------------------------------ rename

data EmetRenameError
  = RenameNotAName
  | RenameFailed !Text
  | -- | the new name gives the project an error of .emet that it did not have
    RenameTaken !Text
  | -- | a function that .gm calls by its name, and the new name is no name of a command of .gm
    RenameNotCommand !Text
  deriving stock (Eq, Show)

data RenameTargetIO = RenameTargetIO
  { renameLocationIO :: !Location,
    renamePlaceholderIO :: !Text,
    runRenameIO :: Text -> IO (Either RenameError [(Location, Text)])
  }

toRenameTargetIO :: RenameTarget -> RenameTargetIO
toRenameTargetIO (RenameTarget targetLoc ph f) = RenameTargetIO targetLoc ph (pure . f)

data RenameError
  = NotALabel
  | LabelExists Text
  | InvalidName Text
  | NotAProjectName
  | ProjectNameTaken Text
  | ProjectNameUnclear FilePath
  | InvalidProjectName Text
  | NotALayoutValue
  | LayoutValueExists Text
  | InvalidLayoutValue Text
  | EmetRename EmetRenameError
  | -- | the position is no name of the expressions or of the list of an @import (root ADR 0454)
    NotAVariable
  | -- | a name that points at no variable of @set
    NotASetVariable Text
  | ReservedVariable Text
  | InvalidVariable Text
  | VariableSyntax FilePath
  | VariableTaken FilePath Text
  | ListedTaken FilePath Text
  | BuiltinTaken Text
  | -- | a file that lists the variable with an error for its name: the file, the name, the code
    ListedUnclear FilePath Text Text
  | -- | a variable in the format of a running head of style.toml: the format, its line and column
    RunningHeadVariable Text Int Int
  | -- | a variable in title-format (root ADR 0463): the file that writes it (style.toml or a source) and the slot
    TitleFormatVariable FilePath Text
  | NewNameReferenced FilePath Text
  | -- | the position is no alias of a list of an @import nor a reference by one (root ADR 0458)
    NotAnAlias
  | -- | a new alias that breaks the rules of the names of a space of use of the original name
    InvalidAlias Text
  | -- | a new alias that is a command of the language or of a plugin, or a name the file lists
    AliasTaken Text
  | NotANamespace
  | InvalidNamespace Text
  | NamespaceTaken FilePath Text
  | UnresolvedNamespace FilePath Text
  | UnclearNamespaceFormat FilePath Text
  deriving stock (Eq, Show)

-- | The message of an error of renaming, as the editor shows it.
renameMessage :: RenameError -> Text
renameMessage = \case
  NotALabel -> "ラベルの上で名前を変更してください"
  LabelExists l -> "すでにあるラベルの名前です: " <> l
  InvalidName l -> "ラベルに使えない名前です: " <> l
  NotAProjectName -> "プロジェクトが定義する名前の上で名前を変更してください"
  ProjectNameTaken n -> "同じ名前空間で使われている名前です: " <> n
  ProjectNameUnclear p -> T.pack p <> " の編集中の名前を検証できないため、名前を変えられません"
  InvalidProjectName n -> "この位置に書けない名前です: " <> n
  NotALayoutValue -> "組版用の値の名前の上で名前を変更してください"
  LayoutValueExists l -> "すでにある組版用の値の名前です: " <> l
  InvalidLayoutValue l -> "組版用の値に使えない名前です: " <> l
  EmetRename e -> case e of
    RenameNotAName -> "関数、型、コンストラクタ、局所の名前の上で名前を変更してください"
    RenameFailed msg -> msg
    RenameTaken n -> "同じ有効範囲の名前と重なります: " <> n
    RenameNotCommand n -> ".gm のコマンドの名前は、英小文字で始まり、英小文字と数字だけで書きます: " <> n
  NotAVariable -> "変数の上で名前を変更してください"
  NotASetVariable n -> "@set の変数ではないので、名前を変えられません: " <> n
  ReservedVariable n -> "予約語は @set の変数の名前に使えません: " <> n
  InvalidVariable n -> "@set の変数の名前に使えない名前です: " <> n
  VariableSyntax p -> "書き換えるファイルに構文の誤りがあるため、名前を変えられません: " <> T.pack p
  VariableTaken p n -> T.pack p <> " で @set した変数と名前が重なります: " <> n
  ListedTaken p n -> T.pack p <> " の @import が並べた名前と重なります: " <> n
  BuiltinTaken n -> "組み込みの式の名前と重なります: " <> n
  ListedUnclear p n c -> T.pack p <> " は " <> n <> " について " <> c <> " のエラーがあり、どの変数を指すか決められないため、名前を変えられません"
  RunningHeadVariable f l c -> "style.toml の柱の書式 " <> f <> "（" <> T.pack (show l) <> " 行 " <> T.pack (show c) <> " 列）がどのファイルの変数を指すかはページで決まるため、名前を変えられません"
  TitleFormatVariable f w -> T.pack f <> " の title-format の " <> w <> " がどのファイルの変数を指すかは見出しとキャプションのファイルで決まるため、名前を変えられません"
  NewNameReferenced p n -> T.pack p <> " に、改名すると変数を指す名前 " <> n <> " がすでにあります"
  NotAnAlias -> "別名の上で名前を変更してください"
  InvalidAlias n -> "別名の形が不正です: " <> n
  AliasTaken n -> "組み込みのコマンド、プラグインのコマンド、そのファイルが取り込んだ名前と重なります: " <> n
  NotANamespace -> "@import の名前空間の上で名前を変更してください"
  InvalidNamespace n -> "名前空間の形が不正です: " <> n
  NamespaceTaken p n -> T.pack p <> " に同じ名前の名前空間があります: " <> n
  UnresolvedNamespace p n -> T.pack p <> " で名前空間の参照先を確定できません: " <> n
  UnclearNamespaceFormat p n -> T.pack p <> " の書式で名前空間の参照先か位置を確定できません: " <> n

-- | The exact written name and the edits for its resolved symbol.
data RenameTarget = RenameTarget
  { renameLocation :: !Location,
    renamePlaceholder :: !Text,
    runRename :: Text -> Either RenameError [(Location, Text)]
  }

-- | Locate a single rename target for both LSP requests (root ADR 0553).
resolveRename :: Workspace -> Maybe Text -> Maybe Text -> FilePath -> Int -> Either RenameError RenameTarget
resolveRename ws manifest style path off
  | isEmet path = do
      target <- resolveEmetTarget ws manifest path off
      inside (EmetRename RenameNotAName) target
  | Left NotAProjectName <- projectTarget = legacy
  | otherwise = projectTarget
  where
    projectTarget = resolveProjectTarget active path off
    active = ws {wsOverlay = foldr addSetting (wsOverlay ws) [("manifest.toml", manifest), ("style.toml", style)]}
    addSetting (p, text) overlay = maybe overlay (\raw -> Map.insert p raw overlay) text
    legacy =
      case style of
        Just t -> case resolveLayoutTarget ws t path off >>= inside NotALayoutValue of
          Left NotALayoutValue | path /= "style.toml" -> manuscript
          result -> result
        Nothing -> manuscript
    inside err target
      | locStart name <= off && off < locEnd name = Right target
      | otherwise = Left err
      where
        name = renameLocation target
    manuscript = do
      src <- maybe (Left NotALabel) Right (sourceOf ws path)
      case namespaceAt src off of
        Right (site, old, sp) -> pure (RenameTarget (loc src sp) old (renameNamespaceSite ws style src site old))
        Left NotANamespace -> case resolveAliasTarget ws style src off >>= inside NotAnAlias of
          Left NotAnAlias -> case variableTarget ws path off of
            Left NotAVariable -> resolveLabelTarget ws path off >>= inside NotALabel
            Left err -> Left err
            Right (var, name, written) -> inside NotAVariable (RenameTarget name written (renameSetVariable ws style var))
          result -> result
        Left err -> Left err

-- | Renames a label in its definition and every reference.
resolveLabelTarget :: Workspace -> FilePath -> Int -> Either RenameError RenameTarget
resolveLabelTarget ws path off = do
  src <- maybe (Left NotALabel) Right (sourceOf ws path)
  (sp, occ) <- maybe (Left NotALabel) Right (occurrenceAt src off)
  name <- case occ of
    OccLabelDef l -> Right l
    OccLabelRef l | not (null (labelDefs ws l)) -> Right l
    _ -> Left NotALabel
  pure (RenameTarget (loc src sp) name (rename name))
  where
    rename l new
      | T.null new || T.any (\c -> c == ' ' || c == ']' || c == '[' || c == '\n') new = Left (InvalidName new)
      | new /= l && not (null (labelDefs ws new)) = Left (LabelExists new)
      | otherwise = Right [(x, new) | x <- nub (labelDefs ws l <> labelRefs ws l)]

-- | Rename one typed layout value in style.toml and loaded source files.
resolveLayoutTarget :: Workspace -> Text -> FilePath -> Int -> Either RenameError RenameTarget
resolveLayoutTarget ws styleText path off = case [(kind, name, l) | (kind, name, l, _) <- sites, path == locPath l, locStart l <= off, off <= locEnd l] of
  (kind, name, l) : _
    | length [() | (_, n, _, True) <- sites, n == name] == 1 ->
        Right (RenameTarget l name (rename kind name))
  _ -> Left NotALayoutValue
  where
    sites = layoutSites ws styleText
    rename kind old new
      | not (valid new) = Left (InvalidLayoutValue new)
      | old /= new, new `elem` [name | (_, name, _, True) <- sites] = Left (LayoutValueExists new)
      | otherwise = Right [(l, new) | (kind', name, l, _) <- sites, kind' == kind, name == old]
    valid name = case T.uncons name of
      Just (first, rest) -> name `notElem` ["pt", "in", "mm", "Q", "H", "zw", "ベタ", "全角", "二分", "三分", "四分", "五分", "六分", "八分", "二分四分"] && isAsciiLower first && T.all (\c -> isAsciiLower c || isDigit c || c == '-') rest
      Nothing -> False

layoutSites :: Workspace -> Text -> [(Text, Text, Location, Bool)]
layoutSites ws styleText = styleSites <> concatMap sourceSites [src | src <- allSources ws, srcInProject src]
  where
    style = fromRight defaultStyle (parseStyle (FileId 0) styleText)
    styleSites = [(kind, name, Location "style.toml" start end, def) | (kind, name, start, end, def) <- layoutValueSites styleText]
    sourceSites src = case srcAst src of
      File _ blocks -> concatMap (blockSites src) blocks
    blockSites src (Located _ block) = case block of
      Attributed commands next -> concatMap (blockSites src) commands <> maybe [] (blockSites src) next
      BlockCommand (Located _ "style-def") (Located _ (Positional (Word kind)) : _ : args) _ _
        | Just styleKind <- styleKindOf kind ->
            [ (kindOf styleKind key, name, loc', False)
            | Located argSpan (Keyword (Located _ key) value) <- args,
              Just valueText <- [case value of Word n -> Just n; StringLit n -> Just n; _ -> Nothing],
              (name, loc') <- argumentSites src argSpan,
              name `elem` layoutValueNames style styleKind key,
              kindOf styleKind key == "count" || name == valueText
            ]
      _ -> []
    kindOf :: StyleKind -> Text -> Text
    kindOf styleKind key = case layoutValueNames style styleKind key of
      names | any (\n -> ("length", n) `elem` declared) names -> "length"
      names | any (\n -> ("aki", n) `elem` declared) names -> "aki"
      _ -> "count"
    declared = [(kind, name) | (kind, name, _, True) <- styleSites]
    argumentSites src span' =
      let bytes = TE.encodeUtf8 (srcText src)
          fragment = TE.decodeUtf8Lenient (BS.take (spanEnd span' - spanStart span') (BS.drop (spanStart span') bytes))
          (_, afterEq) = T.breakOn "=" fragment
          prefix = T.take (T.length fragment - T.length afterEq) fragment <> "="
          parts = T.splitOn "+" (T.drop 1 afterEq)
          prefixes = scanl (\before part -> before <> part <> "+") "" parts
       in [ (name, Location (srcPath src) start (start + BS.length (TE.encodeUtf8 name)))
          | not (T.null afterEq),
            (beforePart, part) <- zip prefixes parts,
            let name = T.dropAround (\c -> c == '"' || c == ' ' || c == '\t') part,
            not (T.null name),
            let (beforeName, found) = T.breakOn name part,
            not (T.null found),
            let start = spanStart span' + BS.length (TE.encodeUtf8 (prefix <> beforePart <> beforeName))
          ]

{- | Renames a name of a .emet (docs/adr/0170): in the .emet of the
program, and for a function .gm calls by its name, the calls of .gm and
the filters of [[filters]] in the text of manifest.toml given. The
program is the one last checked; the texts are the editor's.
-}
resolveRenameIO :: Workspace -> Maybe Text -> Maybe Text -> FilePath -> Int -> IO (Either RenameError RenameTargetIO)
resolveRenameIO ws manifest style path off
  | isEmet path = resolveEmetTargetIO ws manifest path off
  | otherwise = pure (fmap toRenameTargetIO (resolveRename ws manifest style path off))

resolveEmetTarget :: Workspace -> Maybe Text -> FilePath -> Int -> Either RenameError RenameTarget
resolveEmetTarget _ _ _ _ = Left (EmetRename RenameNotAName)

resolveEmetTargetIO :: Workspace -> Maybe Text -> FilePath -> Int -> IO (Either RenameError RenameTargetIO)
resolveEmetTargetIO ws manifest path off = case emetText ws path of
  Nothing -> pure (Left (EmetRename RenameNotAName))
  Just text -> case emetByteToPos text off of
    Nothing -> pure (Left (EmetRename RenameNotAName))
    Just (line, col) -> do
      let files = emetProjectFiles ws
          (name, start, end) = identifierAtByte text off
      res <- ideHover files path line col
      case res of
        Right (Just _)
          | not (T.null name) ->
              pure $
                Right
                  ( RenameTargetIO
                      (Location path start end)
                      name
                      ( \new -> do
                          exports <- maybe (pure []) (exportsAt files path line col) (lastProgramOf ws)
                          if any (unwritable name new) exports
                            then pure (Left (EmetRename (RenameNotCommand new)))
                            else
                              ideRename files path line col new >>= \case
                                Left err -> pure (Left (EmetRename (RenameFailed (failureText err))))
                                Right editsMap -> do
                                  let emetEdits =
                                        [ (l, eiteNewText ed)
                                        | (fp, eds) <- Map.toList editsMap,
                                          ed <- eds,
                                          Just l <- [emetRangeToLocation files fp (eiteRange ed)]
                                        ]
                                  taken <- if new == name then pure False else addsErrors files emetEdits
                                  pure $
                                    if taken || any (sameCommand new) exports
                                      then Left (EmetRename (RenameTaken new))
                                      else Right (emetEdits <> [(l, new) | new /= name, l <- concatMap (gmNames name) exports])
                      )
                  )
        _ -> pure (Left (EmetRename RenameNotAName))
  where
    -- a function whose name .gm writes: not one with a name of its own in a string
    named name e = exFunction e == name && exName e == name
    unwritable name new e = named name e && exKind e /= KindFn && isCommandName name && not (isCommandName new)
    isCommandName t = case T.uncons t of
      Just (c, rest) -> isAsciiLower c && T.all (\x -> isAsciiLower x || isDigit x || x == '-') rest
      Nothing -> False
    -- two functions of a kind and a name are an error of the declarations, not of emet (E06106)
    sameCommand new e =
      exFunction e == exName e
        && new /= exName e
        && or [exKind o == exKind e && exName o == new | Just prog <- [lastProgramOf ws], o <- Map.findWithDefault [] (exPath e) (programExports prog)]
    failureText = \case
      EmbedCallFailed _ ds@(_ : _) -> T.intercalate "\n" (map edMessage ds)
      EmbedCallFailed msg [] -> msg
      err -> T.pack (show err)
    gmNames name e
      | not (named name e) = []
      | otherwise = case exKind e of
          KindFilter -> filterNames "[[filters]]" manifest (exPath e) name
          KindBook -> filterNames "[[book-filters]]" manifest (exPath e) name
          _ -> [l | Just prog <- [lastProgramOf ws], Just l <- map (nameIn name) (filter (`notElem` byAlias) (callsIn prog ws e))]
    identifierAtByte text bOff =
      let bytes = TE.encodeUtf8 text
          isIdByte b = b == 95 || b == 45 || (b >= 48 && b <= 57) || (b >= 65 && b <= 90) || (b >= 97 && b <= 122)
          pre = BS.take bOff bytes
          post = BS.drop bOff bytes
          leftLen = BS.length (BS.takeWhileEnd isIdByte pre)
          rightLen = BS.length (BS.takeWhile isIdByte post)
          start = bOff - leftLen
          end = bOff + rightLen
          ident = TE.decodeUtf8Lenient (BS.take (end - start) (BS.drop start bytes))
       in (ident, start, end)
    byAlias = [loc s sp | s <- allSources ws, (sp, occ) <- occurrencesOf s, byAliasIn s occ]
    nameIn old (Location p s e) = do
      src <- sourceOf ws p
      let piece = BS.take (e - s) (BS.drop s (TE.encodeUtf8 (srcText src)))
          needle = TE.encodeUtf8 ("." <> old)
          (pre, rest) = BS.breakSubstring needle piece
          after = BS.drop (BS.length needle) rest
          isNameByte b = b == 95 || b == 45 || (b >= 48 && b <= 57) || (b >= 65 && b <= 90) || (b >= 97 && b <= 122)
          plain = TE.encodeUtf8 old
          unqualified = plain `BS.isPrefixOf` piece && not (maybe False (\(b, _) -> isNameByte b || b == 46) (BS.uncons (BS.drop (BS.length plain) piece)))
          found
            | unqualified = Just (Location p s (s + BS.length plain))
            | BS.null rest || maybe False (isNameByte . fst) (BS.uncons after) = Nothing
            | otherwise = Just (Location p (s + BS.length pre + 1) (s + BS.length pre + BS.length needle))
      found

{- | Whether edits give the .emet of a project errors that they did not have:
the names that a file imports may meet the new name even if the file does not
write it (E02108 of docs/adr/0160).
-}
addsErrors :: Map.Map FilePath Text -> [(Location, Text)] -> IO Bool
addsErrors files edits = do
  before <- errorCounts files
  after <- errorCounts (Map.mapWithKey edited files)
  pure (not (Map.null (Map.differenceWith (\a b -> if a > b then Just a else Nothing) after before)))
  where
    errorCounts texts = either (const Map.empty) counts <$> ideLint texts
    counts ds = Map.fromListWith (+) [(edCode d, 1 :: Int) | d <- ds, edSeverity d == "Error"]
    edited path text = TE.decodeUtf8Lenient (foldl' replace (TE.encodeUtf8 text) (sortOn (Down . locStart . fst) [x | x <- edits, locPath (fst x) == path]))
    replace bytes (Location _ s e, new) = BS.take s bytes <> TE.encodeUtf8 new <> BS.drop e bytes

-- | The program of the last evaluation that checked the functions (docs/adr/0170).
lastProgramOf :: Workspace -> Maybe EmbedProgram
lastProgramOf ws = programOf ws <|> wsLastFunctions ws

-- | Unused pattern variables in a .emet file with quickfix rename edits (root ADR 0733).
emetUnusedPatternEditsIO :: Map.Map FilePath Text -> FilePath -> Int -> Int -> IO [(Location, Text)]
emetUnusedPatternEditsIO files path start end = case Map.lookup path files of
  Nothing -> pure []
  Just text -> do
    lintRes <- ideLint files
    case lintRes of
      Left _ -> pure []
      Right diags -> do
        edits <- forM diags $ \d ->
          if edFile d /= T.pack path
            then pure Nothing
            else case emetPosToLocation files path (edLine d) (edColumn d) of
              Nothing -> pure Nothing
              Just targetLoc@(Location _ s e)
                | start < e && (if start == end then s <= start else s < end) -> do
                    let name = TE.decodeUtf8Lenient (BS.take (e - s) (BS.drop s (TE.encodeUtf8 text)))
                        new = "_" <> name
                    if T.null name || "_" `T.isPrefixOf` name
                      then pure Nothing
                      else do
                        rn <- ideRename files path (max 0 (edLine d - 1)) (max 0 (edColumn d - 1)) new
                        pure $ case rn of
                          Right editsMap
                            | Just [EmbedIdeTextEdit r t] <- Map.lookup path editsMap,
                              Just l <- emetRangeToLocation files path r,
                              l == targetLoc ->
                                Just (l, t)
                          _ -> Nothing
                | otherwise -> pure Nothing
        pure (catMaybes edits)

-- | The text of a .emet: the editor's, or the one the last check read.
emetTextOf :: Workspace -> FilePath -> Maybe Text
emetTextOf ws p = emetText ws p <|> (lastProgramOf ws >>= Map.lookup p . epSources)

{- | The values of filter of the tables of [[filters]], or of
[[book-filters]] (root ADR 0610), of manifest.toml whose function is a
path and whose filter is a name: the ranges of the names in their strings.
-}
filterNames :: Text -> Maybe Text -> FilePath -> Text -> [Location]
filterNames header manifest path old = maybe [] scan manifest
  where
    scan txt =
      let ls = T.splitOn "\n" txt
          offsets = scanl (\o l -> o + BS.length (TE.encodeUtf8 l) + 1) 0 ls
       in tables False [] (zip offsets ls)
    -- each table of the header: its keys and their strings with their ranges
    tables inFilters acc = \case
      [] -> close inFilters acc
      (o, l) : rest
        | "[" `T.isPrefixOf` T.strip l -> close inFilters acc <> tables (T.strip l == header) [] rest
        | inFilters, Just kv <- keyValue o l -> tables inFilters (kv : acc) rest
        | otherwise -> tables inFilters acc rest
    close inFilters acc =
      [ Location "manifest.toml" s e
      | inFilters,
        Just (f, _, _) <- [lookup "function" [(k, v) | (k, v) <- acc]],
        either (const False) (== path) (normalizeRelative (T.unpack f)),
        Just (n, s, e) <- [lookup "filter" acc],
        n == old
      ]
    keyValue o l = do
      let (k, rest) = T.breakOn "=" l
      v0 <- T.stripPrefix "=" rest
      let lead = T.takeWhile (== ' ') v0
          v = T.drop (T.length lead) v0
      (q, body) <- T.uncons v
      if q /= '"' && q /= '\''
        then Nothing
        else do
          let content = T.takeWhile (/= q) body
              start = o + BS.length (TE.encodeUtf8 (k <> "=" <> lead)) + 1
          pure (T.strip k, (content, start, start + BS.length (TE.encodeUtf8 content)))

-- | Wrap a contiguous stretch of paragraph text, preserving escaped characters.
rubyEdit :: ParserOptions -> Source -> Text -> Int -> Int -> Maybe Text
rubyEdit opts src text start end = do
  guard (start < end && callsBuiltin (sourceOverrides src) InlineSpace "ruby" start)
  let bytes = TE.encodeUtf8 text
      slice a b = TE.decodeUtf8' (BS.take (b - a) (BS.drop a bytes))
      (File _ blocks, _, _) = parseAstWith opts (srcFile src) text
      touched = listToMaybe [pieces | inlines <- concatMap paragraphs blocks, Just pieces <- [plainSelection slice inlines]]
  plain <- T.concat <$> touched
  guard (not (T.null (T.strip plain)))
  pure ("[ruby よみ: " <> T.concatMap escape plain <> "]")
  where
    escape c
      | c `elem` ("[]|\\%# \t" :: String) || (c == '$' && DollarInline `Set.member` poMathDelimiters opts) = T.pack ['\\', c]
      | otherwise = T.singleton c
    paragraphs (Located _ b) = case b of
      Paragraph xs -> [xs]
      BulletList items -> concatMap (concatMap paragraphs) items
      OrderedList items -> concatMap (concatMap paragraphs) items
      DefList groups -> [p | DefGroup _ items <- groups, bs <- items, b' <- bs, p <- paragraphs b']
      BlockCommand _ _ _ body -> concatMap paragraphs body
      Fenced _ body -> concatMap paragraphs body
      Quoted body -> concatMap paragraphs body
      ProseFence body -> concatMap paragraphs body
      Attributed _ body -> maybe [] paragraphs body
      _ -> []

    plainSelection slice = go start . dropWhile ((<= start) . spanEnd . locSpan)
      where
        go a _ | a == end = Just []
        go a (Located sp inline : rest)
          | spanStart sp <= a,
            a < spanEnd sp = do
              let b = min (spanEnd sp) end
              part <- case inline of
                Text _ -> either (const Nothing) Just (slice a b)
                Escaped c | a == spanStart sp && b == spanEnd sp -> Just (T.singleton c)
                _ -> Nothing
              guard (not (T.any (== '\n') part))
              (part :) <$> go b rest
        go _ _ = Nothing

-- ------------------------------------------------------------------ completion

data CompletionKind = CkCommand | CkConstant | CkLabel | CkPath | CkSwatch | CkCharStyle | CkParaStyle | CkSettingKey | CkSettingValue | CkStyleKind | CkTable
  deriving stock (Eq, Show)

data Completion
  = Completion !Text !CompletionKind
  | Described !Text !CompletionKind !Text
  | Detailed !Text !CompletionKind !Text
  | WithSnippet !Text !CompletionKind !Text
  deriving stock (Eq, Show)

cmpLabel :: Completion -> Text
cmpLabel (Completion n _) = n
cmpLabel (Described n _ _) = n
cmpLabel (Detailed n _ _) = n
cmpLabel (WithSnippet n _ _) = n

cmpKind :: Completion -> CompletionKind
cmpKind (Completion _ k) = k
cmpKind (Described _ k _) = k
cmpKind (Detailed _ k _) = k
cmpKind (WithSnippet _ k _) = k

cmpDocumentation :: Completion -> Maybe Text
cmpDocumentation (Described _ _ doc) = Just doc
cmpDocumentation _ = Nothing

cmpDetail :: Completion -> Maybe Text
cmpDetail (Detailed _ _ detail) = Just detail
cmpDetail _ = Nothing

cmpSnippet :: Completion -> Maybe Text
cmpSnippet (WithSnippet _ _ snippet) = Just snippet
cmpSnippet _ = Nothing

{- | Text since the innermost command opener on this line. Nested array
brackets in an expression keep the expression as their context.
-}
activeBracket :: Text -> Maybe Text
activeBracket line = go 0 [] False (T.unpack line)
  where
    go _ ((start, _) : _) False [] = Just (T.drop start line)
    go _ _ _ [] = Nothing
    go pos frames quoted ('\\' : _ : rest) = go (pos + 2) frames quoted rest
    go pos frames@((_, True) : _) quoted ('"' : rest) = go (pos + 1) frames (not quoted) rest
    go pos frames False ('[' : rest) =
      let frame = case frames of
            f@(_, True) : _ -> f
            _ -> (pos + 1, take 1 rest == "=")
       in go (pos + 1) (frame : frames) False rest
    go pos (_ : frames) False (']' : rest) = go (pos + 1) frames False rest
    go pos frames quoted (_ : rest) = go (pos + 1) frames quoted rest

-- | A code block keeps its body as raw text, even when it contains command openers.
codeBlockAt :: Int -> File -> Bool
codeBlockAt off (File _ blocks) = any inside blocks
  where
    inside (Located sp block) = case block of
      CodeBlock {} -> spanStart sp <= off && off < spanEnd sp
      BlockCommand _ _ _ body -> any inside body
      Attributed commands body -> any inside commands || maybe False inside body
      Fenced _ fbs -> any inside fbs
      Quoted fbs -> any inside fbs
      ProseFence fbs -> any inside fbs
      BulletList items -> any (any inside) items
      OrderedList items -> any (any inside) items
      DefList groups -> any (any (any inside) . dgDefs) groups
      _ -> False

{- | Whether the cursor is in the TeX of a formula, [math: …], which takes no
command of Golem (root ADR 0784): after the colon and before the closing
bracket, or anywhere after the colon of one that does not close; or between
two $ (root ADR 0785).
-}
formulaAt :: Int -> C.Node -> Bool
formulaAt off = go 0
  where
    go start n
      | off < start || start + C.nodeWidth n < off = False
      | C.nodeKind n == C.NMath, opening : _ <- [s | (s, C.ElemToken (C.Token C.KDollar _)) <- children] = opening < off && off < start + C.nodeWidth n
      | C.nodeKind n == C.NMath, colon : _ <- [s | (s, C.ElemToken (C.Token C.KColon _)) <- children] = colon < off && (off < start + C.nodeWidth n || C.KRBracket `notElem` kinds)
      | otherwise = or [go s m | (s, C.ElemNode m) <- children]
      where
        children = zip (scanl (+) start (map C.elementWidth (C.nodeChildren n))) (C.nodeChildren n)
        kinds = [C.tokKind t | (_, C.ElemToken t) <- children]

-- | Completion from the text before the cursor on its line.
completions :: Workspace -> FilePath -> Int -> [Completion]
completions ws path off = case sourceOf ws path of
  _ | path == "style.toml" -> maybe [] (\t -> tomlFileCompletions path t off) (settingsText ws path)
  _ | isSettingsFile path -> maybe [] (\t -> tomlFileCompletions path t off) (Map.lookup path (wsOverlay ws))
  -- a .emet is completed via completionsIO (root ADR 0733)
  Nothing -> []
  Just src
    | codeBlockAt off (srcAst src) || formulaAt off (srcCst src) -> []
    | Just names <- typedStyleCompletions ws src off -> names
    | Just names <- expectedConstructors ws src off -> names
    | Just names <- namespaceCompletions ws src off -> names
    | Just names <- importListCompletions ws src off -> names
  Just src ->
    let before = TE.decodeUtf8Lenient (BS.take off (TE.encodeUtf8 (srcText src)))
        lineBefore = T.takeWhileEnd (/= '\n') before
        -- @style names a style of the kind of its next block (root ADR 0542).
        remainingLines = T.lines (T.drop 1 (T.dropWhile (/= '\n') (T.drop (T.length before) (srcText src))))
        firstWord = listToMaybe . T.words
        targetLines = dropWhile (\line -> firstWord line `elem` map Just ["@style", "@caption", "@column-widths", "@label", "@number", "@nonumber", "@notoc", "@toc-title", "@math", "@unconverted"]) remainingLines
        nextLine = maybe "" T.stripStart (listToMaybe targetLines)
        pathNext = firstWord nextLine == Just "@path"
        tableNext = "|" `T.isPrefixOf` nextLine || (firstWord nextLine == Just "@table" && builtinHere BlockSpace "table")
        open = activeBracket lineBefore
        lastOpen = fromMaybe "" open
        ws' = T.words lastOpen
        style =
          fromMaybe (maybe defaultStyle evStyle (wsEvaluated ws)) $ do
            edited <- Map.lookup "style.toml" (wsOverlay ws)
            either (const Nothing) Just (parseStyle (FileId 0) edited)
        {- the styles of the file (docs/adr ADR 0014): of its evaluation, and
        of its @style-def lines while it does not evaluate -}
        local = maybe noLocalStyles erStyles (srcResult src)
        defined k = [n | (_, OccStyleDef k' n) <- occurrencesOf src, k' == k]
        -- code is the style of code blocks, not of @style, based-on or regex styles (golem-driver ADR 0017)
        paraNames = filter (/= "code") (nub (Map.keys (stParaStyles style) <> Map.keys (lsParaStyles local) <> defined ParagraphKind))
        charNames = nub (Map.keys (stCharStyles style) <> Map.keys (lsCharStyles local) <> defined CharacterKind)
        blockStylePrefix = T.stripPrefix "@style " (T.stripStart lineBefore)
        blockStyleNames
          | pathNext && builtinHere BlockSpace "path" = (CkSettingValue, Map.keys (stLineStyles style))
          | tableNext = (CkSettingValue, nub ("default" : Map.keys (stTableStyles style)))
          | otherwise = (CkParaStyle, paraNames)
        separatorNames = nub ("default" : Map.keys (stSeparators style))
        labels = nub [l | s <- allSources ws, (_, OccLabelDef l) <- occurrencesOf s]
        -- the dotted name before the cursor in an expression
        metaPath = case T.stripPrefix "=" (T.stripStart lastOpen) of
          Just _ -> Just (T.splitOn "." (T.takeWhileEnd (\c -> c == '.' || c == '_' || c `elem` ['a' .. 'z'] || c `elem` ['A' .. 'Z'] || c `elem` ['0' .. '9']) lastOpen))
          Nothing -> Nothing
        meta = maybe Map.empty (metadataValues . manifestMetadata . projectManifest . evProject) (wsEvaluated ws)
        projectVars = projectVarsOf ws
        -- the names the file lists by @import, without a namespace (root ADR 0451)
        listedOf k = [Completion n CkCommand | n <- listedNamesOf ws src k]
        -- a listed name over a built-in command is one candidate (root ADR 0453)
        commandsAnd builtins k = [candidate n | n <- nub (builtins <> listedNamesOf ws src k)]
          where
            candidate "ruby"
              | k == KindInline && builtinHere InlineSpace "ruby" =
                  WithSnippet "ruby" CkCommand ("ruby ${1:よみ}: ${2:親文字}" <> close)
            candidate n
              | k == KindInline, builtinHere InlineSpace n, Just doc <- fontCommandDetail n = Described n CkCommand doc
            candidate n = Completion n CkCommand
            close = if "]" `T.isPrefixOf` T.drop (T.length before) (srcText src) then "" else "]"
        -- whether a command of a name at the cursor calls the built-in one (root ADR 0471)
        builtinHere space n = callsBuiltin (sourceOverrides src) space n off
     in if maybe False (T.all nameChar) (T.stripPrefix "@" (T.stripStart lineBefore))
          then commandsAnd builtinBlockCommands KindBlock
          else
            if "@import " `T.isPrefixOf` T.stripStart lineBefore
              then [Completion (T.pack p) CkPath | p <- wsSourceFiles ws, p /= path]
              else case (T.stripPrefix "@manifest " (T.stripStart lineBefore), T.stripPrefix "@style-def " (T.stripStart lineBefore)) of
                (Just rest, _) -> manifestCompletions rest
                (_, Just rest) -> styleDefCompletions style paraNames charNames rest
                _ ->
                  -- the kinds of a page break (docs/adr ADR 0017)
                  if "@page-break " `T.isPrefixOf` T.stripStart lineBefore && length (T.words lineBefore) <= 2 && not ("[" `T.isInfixOf` lineBefore)
                    then [Completion k CkSettingValue | k <- ["recto", "verso"]]
                    else -- the signed counts of @page-lines (docs/adr ADR 0030)
                      if "@page-lines " `T.isPrefixOf` T.stripStart lineBefore && length (T.words lineBefore) <= 2 && not ("[" `T.isInfixOf` lineBefore)
                        then [Completion k CkSettingValue | k <- ["+1", "-1"]]
                        else
                          -- paragraph styles after the built-in @style at the start of a line (docs/adr ADR 0005, root ADR 0471)
                          if isJust blockStylePrefix
                            && builtinHere BlockSpace "style"
                            && (isJust (blockStylePrefix >>= symbolPrefix . T.stripStart) || (length (T.words lineBefore) <= 2 && not ("[" `T.isInfixOf` lineBefore)))
                            then let (kind, names) = blockStyleNames in settingNameCompletions kind (fromMaybe "" blockStylePrefix) names
                            else
                              if "@separator " `T.isPrefixOf` T.stripStart lineBefore && length (T.words lineBefore) <= 2 && not ("[" `T.isInfixOf` lineBefore)
                                then [Completion n CkSettingValue | n <- separatorNames]
                                else
                                  -- the names of the text frames after @frame (root ADR 0438)
                                  if "@frame " `T.isPrefixOf` T.stripStart lineBefore && length (T.words lineBefore) <= 2 && not ("[" `T.isInfixOf` lineBefore)
                                    then [Completion n CkSettingValue | n <- Map.keys (stFrames style)]
                                    else
                                      -- the names of the master pages after @master (root ADR 0530)
                                      if "@master " `T.isPrefixOf` T.stripStart lineBefore && length (T.words lineBefore) <= 2 && not ("[" `T.isInfixOf` lineBefore)
                                        then [Completion n CkSettingValue | n <- Map.keys (stMasters style)]
                                        else
                                          if isNothing open
                                            then []
                                            else case metaPath of
                                              -- the keys of meta and of meta.roles (docs/adr ADR 0033)
                                              Just ["meta", _] -> [Completion k CkSettingKey | k <- Map.keys meta]
                                              Just ["meta", "roles", _] | Just (VHash rs) <- Map.lookup "roles" meta -> [Completion k CkSettingKey | k <- Map.keys rs]
                                              -- the keys of [vars] and of its tables (docs/adr/0185)
                                              Just ("vars" : keyPath@(_ : _)) | Just keys <- varKeys projectVars (init keyPath) -> [Completion k CkSettingKey | k <- keys]
                                              Just [_] | inOperand lastOpen -> expressionNames <> listedOf KindFn <> listedConstructorCompletions ws src <> [Completion n CkSettingKey | n <- visibleSetNames src off]
                                              Just [ns, _] -> [Completion n CkSettingKey | n <- namespacedSetNames ws src off ns]
                                              Just _ -> []
                                              _ -> case ws' of
                                                [] -> commandsAnd commandNames KindInline
                                                [_] | not (T.isSuffixOf " " lastOpen) -> commandsAnd commandNames KindInline
                                                (cmd : _)
                                                  | cmd `elem` labelCommands -> [Completion l CkLabel | l <- labels]
                                                  -- label= after the command of a note (root ADR 0422)
                                                  | cmd `elem` noteCommands, not ("label=" `T.isInfixOf` lastOpen) -> [Completion "label=" CkSettingKey]
                                                  | Just _ <- fontCommandDetail cmd,
                                                    builtinHere InlineSpace cmd ->
                                                      fontControlCompletions style cmd lastOpen
                                                  | cmd == "color", builtinHere InlineSpace cmd -> settingNameCompletions CkSwatch (T.drop (T.length cmd) lastOpen) (Map.keys (stSwatches style))
                                                  | cmd == "style", builtinHere InlineSpace "style" -> settingNameCompletions CkCharStyle (T.drop (T.length cmd) lastOpen) charNames
                                                _ -> []
  where
    nameChar c = isAsciiLower c || isAsciiUpper c || isDigit c || c == '_' || c == '-'
    inOperand expression =
      let prefix = T.stripEnd (T.dropWhileEnd (\c -> isAsciiLower c || isAsciiUpper c || isDigit c || c == '_') expression)
       in maybe False (\(_, c) -> c `elem` ("=([+-*/%,<>&|!" :: String)) (T.unsnoc prefix)
    expressionNames =
      [ case n of
          "len" -> Described n CkCommand "文字列の文字数、または配列の要素数を返します。"
          "pi" -> Completion n CkConstant
          "e" -> Completion n CkConstant
          _ -> Completion n CkCommand
      | n <- builtinExpressionNames
      ]
    -- the built-in commands, then those of the plugins (docs/adr ADR 0031)
    commandNames = builtinInlineCommands <> maybe [] evPluginCommands (wsEvaluated ws)

typedStyleCompletions :: Workspace -> Source -> Int -> Maybe [Completion]
typedStyleCompletions ws src off =
  let line = T.stripStart (T.takeWhileEnd (/= '\n') (TE.decodeUtf8Lenient (BS.take off (TE.encodeUtf8 (srcText src)))))
      inCommand = T.isPrefixOf "@" line || isJust (activeBracket line)
      style = fromMaybe (maybe defaultStyle evStyle (wsEvaluated ws)) $ do
        edited <- settingsText ws "style.toml"
        either (const Nothing) Just (parseStyle (FileId 0) edited)
      completeSymbols prefix names = do
        spelling <- symbolPrefix (T.stripStart prefix)
        pure [Completion value CkSettingValue | name <- names, Just value <- [symbolCandidate spelling name]]
      settings =
        [ ("@frame ", Map.keys (stFrames style)),
          ("@master ", Map.keys (stMasters style)),
          ("@separator ", builtinNames Separators <> Map.keys (stSeparators style))
        ]
      gradientNames = nub ([n | (_, OccGradientDef n) <- occurrencesOf src] <> Map.keys (stGradients style))
      gradient = case T.breakOnEnd "PathFill.Gradient(" line of
        (written, prefix) | inCommand, not (T.null written) -> completeSymbols prefix gradientNames
        _ -> Nothing
      choice =
        let typed = T.takeWhileEnd (\c -> isAsciiLower c || isAsciiUpper c || c == '.') line
            (before, suffix) = T.breakOn "." typed
            names = if before == "PathFill" then ["Gradient"] else nullaryChoiceNames before
         in case T.stripPrefix "." suffix of
              Just prefix
                | inCommand,
                  not (null names) ->
                    Just [Completion value CkSettingValue | value <- names, prefix `T.isPrefixOf` value]
              _ -> Nothing
   in gradient
        <|> listToMaybe [names | (command, values) <- settings, Just prefix <- [T.stripPrefix command line], Just names <- [completeSymbols prefix values]]
        <|> choice

fontArgumentKey :: Argument -> [Maybe Text]
fontArgumentKey = \case
  Positional _ -> [Just ""]
  Keyword (Located _ key) _ -> [Just key]
  _ -> []

roleNames :: ArgValue -> [(Text, Bool)]
roleNames = \case
  StringLit n -> [(n, True)]
  Word n -> [(n, False)]
  _ -> []

fontCommandDetail :: Text -> Maybe Text
fontCommandDetail = \case
  "ivs" -> Just "`[ivs \"U+E0100\": 葛]` — 基底文字に Unicode の異体字セレクタを付けます。"
  "cid" -> Just "`[cid 1234 font=\"body\" collection=\"Adobe-Japan1\": 葛]` — 指定した役割と文字集合の CID を描きます。"
  "ot-features" -> Just "`[ot-features \"smcp,-liga\": office]` — スロットに OpenType の機能を適用します。"
  "font-axes" -> Just "`[font-axes instance=\"Semibold\" axes=\"wght=650\": Example]` — 可変フォントのインスタンスや軸を指定します。"
  _ -> Nothing

fontArgumentDetail :: Text -> Maybe Text -> Maybe Text
fontArgumentDetail command key = case (command, key) of
  ("ivs", Just "") -> Just "`U+FE00`〜`U+FE0F` または `U+E0100`〜`U+E01EF` の符号位置。"
  ("cid", Just "") -> Just "CID を 1 から 65535 の十進整数で指定します。"
  ("cid", Just "font") -> Just "`style.toml` のフォントの役割名。"
  ("cid", Just "collection") -> Just "CFF の文字集合を `Registry-Ordering` の形式で指定します。"
  ("ot-features", Just "") -> Just "4 文字の `tag`、`+tag`、`-tag`、`tag=番号` をコンマで区切ります。番号は 0〜65535。"
  ("font-axes", Just "instance") -> Just "フォントに収録された英語のインスタンス名。"
  ("font-axes", Just "axes") -> Just "`wght=650,opsz=12` のように、軸のタグと有限な十進数を指定します。"
  _ -> fontCommandDetail command

-- | The font controls' argument completions, before their prose delimiter.
fontControlCompletions :: Style -> Text -> Text -> [Completion]
fontControlCompletions style command text
  | not (isFontCommandHeader text) = []
  | otherwise = case command of
      "ivs" -> [Completion (if inQuotes then selector else "\"" <> selector <> "\"") CkSettingValue | selector <- ["U+FE0E", "U+FE0F", "U+E0100"]]
      "cid"
        | (before, value) <- T.breakOnEnd " font=" text,
          not (T.null before),
          Just prefix <- symbolPrefix value ->
            [Detailed candidate CkSettingValue (fromMaybe name (frDisplayName font)) | (name, font) <- Map.toList (stFonts style), Just candidate <- [symbolCandidate prefix name]]
        | Just role <- argumentPrefix "font" text ->
            [ Detailed
                (fontCompletionValue (T.isPrefixOf "\"" role) name)
                CkSettingValue
                (fromMaybe name (frDisplayName font))
            | (name, font) <- Map.toList (stFonts style),
              T.dropWhile (== '"') role `T.isPrefixOf` name
            ]
        | otherwise -> keys ["font", "collection"]
      "ot-features" ->
        [ Completion (if inQuotes then feature else "\"" <> feature <> "\"") CkSettingValue
        | feature <- ["liga", "-liga", "dlig", "smcp", "c2sc", "salt=2", "cv01=2", "ss01", "swsh=2", "cswh", "calt", "titl"]
        ]
      "font-axes" -> keys ["instance", "axes"]
      _ -> []
  where
    quoteParts = T.splitOn "\"" text
    inQuotes = even (length quoteParts)
    keys names =
      [ Described (name <> "=") CkSettingKey (fromMaybe "" (fontArgumentDetail command (Just name)))
      | name <- names,
        not (any (T.isInfixOf (name <> "=")) (outsideQuotes text))
      ]

isFontCommandHeader :: Text -> Bool
isFontCommandHeader = not . any (T.isInfixOf ":" . T.replace "=:" "=") . outsideQuotes

outsideQuotes :: Text -> [Text]
outsideQuotes text = [part | (idx, part) <- zip [0 :: Int ..] (T.splitOn "\"" text), even idx]

symbolNameStart :: Char -> Bool
symbolNameStart c = isAsciiLower c || isAsciiUpper c || c == '_'

symbolNameChar :: Char -> Bool
symbolNameChar c = symbolNameStart c || isDigit c || c == '-'

isBareSymbolName :: Text -> Bool
isBareSymbolName name = case T.uncons name of
  Just (c, rest) -> symbolNameStart c && T.all symbolNameChar rest
  Nothing -> False

-- The opening colon belongs to the manuscript. Return the part of the
-- spelling that completion can replace, even inside an unfinished quote.
symbolPrefix :: Text -> Maybe (Bool, Text)
symbolPrefix text = do
  rest <- T.stripPrefix ":" text
  case T.stripPrefix "\"" rest of
    Just quoted | openQuote (T.unpack quoted) -> Just (True, quoted)
    _ | T.all symbolNameChar rest -> Just (False, rest)
    _ -> Nothing
  where
    openQuote ('\\' : _ : xs) = openQuote xs
    openQuote ('"' : _) = False
    openQuote (_ : xs) = openQuote xs
    openQuote [] = True

symbolCandidate :: (Bool, Text) -> Text -> Maybe Text
symbolCandidate (quoted, prefix) name
  | quoted, prefix `T.isPrefixOf` escaped = Just escaped
  | not quoted, prefix `T.isPrefixOf` name = Just (if isBareSymbolName name then name else fontCompletionValue False name)
  | otherwise = Nothing
  where
    escaped = fontCompletionValue True name

settingNameCompletions :: CompletionKind -> Text -> [Text] -> [Completion]
settingNameCompletions kind argument names = case symbolPrefix (T.stripStart argument) of
  Just prefix -> [Completion candidate kind | name <- names, Just candidate <- [symbolCandidate prefix name]]
  Nothing -> [Completion name kind | name <- names]

fontCompletionValue :: Bool -> Text -> Text
fontCompletionValue quoted value =
  let escaped = T.concatMap (\case '"' -> "\\\""; '\\' -> "\\\\"; c -> T.singleton c) value
   in if quoted then escaped else "\"" <> escaped <> "\""

argumentPrefix :: Text -> Text -> Maybe Text
argumentPrefix key text = case T.breakOnEnd (" " <> key <> "=") text of
  (after, value) | not (T.null after), let quoted = T.isPrefixOf "\"" value, if quoted then T.count "\"" value == 1 else not (T.any (== ' ') value) -> Just value
  _ -> Nothing

-- | Candidate instance names and axis defaults of one resolved font face.
data FontMetadata = FontMetadata ![Text] ![(Text, Double)]

type FontMetadataReader = BS.ByteString -> IO (Maybe FontMetadata)

-- | Query a project-local face only when the role and the file are known.
fontMetadataCompletions :: FontMetadataReader -> Workspace -> FilePath -> Int -> IO [Completion]
fontMetadataCompletions readMetadata ws path off = case context of
  Nothing -> pure []
  Just (key, prefix, file) -> do
    let root = wsRoot ws
        query = do
          resolved <- resolveInRoot root file
          case resolved of
            Left _ -> pure []
            Right rel -> do
              bytes <- BS.readFile (root </> rel)
              maybe [] (candidates key prefix) <$> readMetadata bytes
    checked <- try @IOException query
    pure (fromRight [] checked)
  where
    context = do
      src <- sourceOf ws path
      guard (not (codeBlockAt off (srcAst src)))
      guard (callsBuiltin (sourceOverrides src) InlineSpace "font-axes" off)
      let before = TE.decodeUtf8Lenient (BS.take off (TE.encodeUtf8 (srcText src)))
          line = T.takeWhileEnd (/= '\n') before
      command <- activeBracket line
      guard ("font-axes " `T.isPrefixOf` command && isFontCommandHeader command)
      let style0 = fromMaybe (maybe defaultStyle evStyle (wsEvaluated ws)) $ do
            edited <- Map.lookup "style.toml" (wsOverlay ws)
            either (const Nothing) Just (parseStyle (FileId 0) edited)
          style = withLocalStyles style0 (maybe noLocalStyles erStyles (srcResult src))
          (outer, _) = T.breakOnEnd "[font-axes " line
          bodyRole = if Map.member "body" (stFonts style) then Just "body" else fst <$> Map.lookupMin (stFonts style)
      role <- case enclosingStyle outer of
        Just name -> (charStyle style name >>= csFont) <|> bodyRole
        Nothing -> bodyRole
      (key, prefix) <- listToMaybe [(key, p) | key <- ["instance", "axes"], Just p <- [argumentPrefix key command]]
      font <- Map.lookup role (stFonts style)
      guard (null (frUnicodeFonts font))
      case nub (catMaybes [frJa font, frLatin font, frIpa font]) of
        [file] -> Just (key, prefix, file)
        _ -> Nothing

    enclosingStyle outer = case T.breakOnEnd "[style " outer of
      (prefix, scoped)
        | not (T.null prefix),
          not ("]" `T.isInfixOf` scoped) ->
            let (name, rest) = T.breakOn ":" scoped
             in if T.null rest then Nothing else Just (T.dropAround (== '"') (T.strip name))
      _ -> Nothing

    candidates key prefix (FontMetadata instances axes) =
      let quoted = T.isPrefixOf "\"" prefix
          part = T.stripStart (T.takeWhileEnd (/= ',') (T.dropWhile (== '"') prefix))
          label = fontCompletionValue quoted
       in case key of
            "instance" ->
              [Completion (label name) CkSettingValue | name <- instances, T.toCaseFold part `T.isPrefixOf` T.toCaseFold name]
            _ ->
              [Completion (label (tag <> "=" <> T.pack (showFFloat Nothing value ""))) CkSettingValue | (tag, value) <- axes, part `T.isPrefixOf` tag]

-- | The names a source lists by @import of a .emet that are functions of a kind, by their aliases (root ADR 0451, root ADR 0458).
listedNamesOf :: Workspace -> Source -> Kind -> [Text]
listedNamesOf ws src kind =
  [ n
  | Just p <- [lastProgramOf ws],
    (n, (path, o)) <- Map.toList (emetListed src),
    any (\e -> exKind e == kind && exName e == o) (Map.findWithDefault [] path (programExports p))
  ]

-- | A constructor listed in an @import is completed by its local alias.
listedConstructorCompletions :: Workspace -> Source -> [Completion]
listedConstructorCompletions ws src =
  [ Completion alias CkSettingValue
  | Just prog <- [lastProgramOf ws],
    (alias, (path, name)) <- Map.toList (emetListed src),
    name `elem` constructorNamesAt prog path Nothing
  ]

constructorCompletions :: EmbedProgram -> FilePath -> [Completion]
constructorCompletions prog path =
  [Completion name CkSettingValue | name <- constructorNamesAt prog path Nothing]

constructorNamesAt :: EmbedProgram -> FilePath -> Maybe ArgType -> [Text]
constructorNamesAt prog path expected =
  [ name
  | (name, _, ArgAdt key params) <- constructorsOf prog path,
    case expected of
      Nothing -> null params
      Just (ArgAdt target _) -> target == key
      _ -> False
  ]

-- | An imported command's argument gives its constructors a nominal type.
expectedConstructors :: Workspace -> Source -> Int -> Maybe [Completion]
expectedConstructors ws src off = do
  program <- programOf ws
  let source = TE.encodeUtf8 (srcText src)
      bytes = BS.take off source
      line = T.takeWhileEnd (/= '\n') (TE.decodeUtf8Lenient bytes)
      open = snd (T.breakOnEnd "[=" line)
      typed = T.takeWhileEnd nameChar open
      (qualified, prefix) = T.breakOnEnd "." typed
      namespaces = embedFunctionNamespaces noHandlers program
      -- the first of the arguments at the cursor whose type is a data type
      expectedOf (site, command, selection) = do
        (modulePath, commandName) <- emetTarget src command
        functions <- Map.lookup modulePath namespaces
        params <- case site of
          InlineSite -> ifParams <$> Map.lookup commandName (fnInline functions)
          BlockSite -> bfParams <$> Map.lookup commandName (fnBlock functions)
          CallSite -> efParams <$> Map.lookup commandName (fnExpr functions)
        expected <- case selection of
          Left index -> case drop index (prPositional params) of
            first : _ -> Just first
            [] -> prVarargs params
          Right key -> kpType <$> listToMaybe [p | p <- prKeywords params, kpName p == key]
        case expected of
          ArgAdt {} -> Just expected
          _ -> Nothing
  expected <- asum [argument >>= expectedOf | argument <- argumentAt source off (srcAst src) : recoverArguments line]
  let atPath path = constructorNamesAt program path (Just expected)
      offered = case T.stripSuffix "." qualified of
        Just alias -> [name | Just path <- [Map.lookup alias (emetImports src)], name <- atPath path]
        Nothing ->
          [alias | (alias, (path, name)) <- Map.toList (emetListed src), name `elem` atPath path]
            <> [alias <> "." <> name | (alias, path) <- Map.toList (emetImports src), name <- atPath path]
  pure [Completion name CkSettingValue | name <- nub offered, prefix `T.isPrefixOf` name]
  where
    nameChar c = isAsciiLower c || isAsciiUpper c || isDigit c || c `elem` ("._-" :: String)
    recoverArguments line =
      [ argumentAt (TE.encodeUtf8 manuscript) (BS.length (TE.encodeUtf8 line)) ast
      | "[=" `T.isInfixOf` line,
        -- Close an unfinished expression and, in a paragraph, its outer
        -- command; or a call of a pub fn too (root ADR 0613).
        let ending = if "@" `T.isPrefixOf` T.stripStart line then "]" else "]]",
        closing <- [ending, ")" <> ending],
        let manuscript = line <> "Completion" <> closing <> "\n"
            (ast, _, _) = parseAstWith (sourceSyntax ws) (FileId 0) manuscript
      ]

-- | Where an argument whose value is completed belongs.
data ArgumentSite = InlineSite | BlockSite | CallSite

{- | The command or the pub fn (root ADR 0613) an argument at an offset is
passed to, with its index or its key, when the offset is at the head of its
value.
-}
argumentAt :: BS.ByteString -> Int -> File -> Maybe (ArgumentSite, Text, Either Int Text)
argumentAt source off (File _ blocks) = listToMaybe (concatMap blockArgs blocks)
  where
    blockArgs (Located sp _) | off < spanStart sp || spanEnd sp < off = []
    blockArgs (Located _ block) = case block of
      BlockCommand (Located _ name) args prose body -> commandArgs BlockSite name args <> maybe [] (concatMap inlineArgs . locValue) prose <> concatMap blockArgs body
      Paragraph nodes -> concatMap inlineArgs nodes
      Heading _ nodes -> concatMap inlineArgs nodes
      BulletList items -> concatMap (concatMap blockArgs) items
      OrderedList items -> concatMap (concatMap blockArgs) items
      DefList groups -> concat [concatMap (concatMap inlineArgs) (dgTerms g) <> concatMap (concatMap blockArgs) (dgDefs g) | g <- groups]
      Table _ headers rows -> concatMap (concatMap inlineArgs) (headers <> concat rows)
      Attributed attrs target -> concatMap blockArgs attrs <> maybe [] blockArgs target
      Fenced _ body -> concatMap blockArgs body
      _ -> []
    inlineArgs (Located sp _) | off < spanStart sp || spanEnd sp < off = []
    inlineArgs (Located _ node) = case node of
      Command (Located _ name) args slots -> commandArgs InlineSite name args <> concatMap (concatMap inlineArgs) slots
      Expr e -> exprArgs e
      _ -> []
    commandArgs site name args =
      [ (site, name, Left index)
      | (index, ExprArg e) <- zip [0 ..] [v | Located _ (Positional v) <- args],
        atHead e
      ]
        <> [(site, name, Right key) | Located _ (Keyword (Located _ key) (ExprArg e)) <- args, atHead e]
        <> concat [valueArgs v | Located _ argument <- args, v <- argValues argument]
    argValues = \case
      Positional v -> [v]
      Keyword _ v -> [v]
      _ -> []
    valueArgs = \case
      ExprArg e -> exprArgs e
      CommandArg i -> inlineArgs i
      CaptionArg is -> concatMap inlineArgs is
      ProseArg _ is _ -> concatMap inlineArgs is
      _ -> []
    -- the keyword arguments of the calls of an expression, the inner first
    exprArgs (Located sp _) | off < spanStart sp || spanEnd sp < off = []
    exprArgs (Located _ expression) = case expression of
      ECall name xs kws ->
        concatMap exprArgs (xs <> map (snd . locValue) kws)
          <> [(CallSite, name, Right key) | Located _ (key, v) <- kws, atHead v]
      EArray xs -> concatMap exprArgs xs
      EHash kvs -> concatMap (exprArgs . snd) kvs
      EUnary _ x -> exprArgs x
      EBinary _ a b -> exprArgs a <> exprArgs b
      ERange a b -> exprArgs a <> exprArgs b
      _ -> []
    atHead (Located sp expression) =
      spanStart sp <= off
        && case expression of
          EVar _ -> off <= spanEnd sp
          ECall name _ _ -> let exact = callNameSpan source sp name in spanStart exact <= off && off <= spanEnd exact
          _ -> False

{- | Completion in the list of names of an @import (root ADR 0451): the
names a .emet gives .gm, or the variables a .gm sets. Nothing when the
cursor is not in the braces of an @import.
-}
importListCompletions :: Workspace -> Source -> Int -> Maybe [Completion]
importListCompletions ws src off = do
  let before = TE.decodeUtf8Lenient (BS.take off (TE.encodeUtf8 (srcText src)))
      lineBefore = T.takeWhileEnd (/= '\n') before
  rest <- T.stripPrefix "@import " (T.stripStart lineBefore)
  let (written, braces) = T.breakOn "{" rest
      path = T.dropAround (== '"') (T.strip written)
      -- the item before the cursor; only its first piece, the original name, is completed (root ADR 0458)
      item = T.takeWhileEnd (\c -> c /= '{' && c /= ',') braces
      firstPiece = case T.words item of
        [] -> True
        [_] -> not (" " `T.isSuffixOf` item)
        _ -> False
  if T.null braces || "}" `T.isInfixOf` braces
    then Nothing
    else
      Just $
        if not firstPiece
          then []
          else
            if ".emet" `T.isSuffixOf` path
              then
                nub $
                  concat
                    [ [ Described (exName e) CkCommand (exSignature e)
                      | e <- Map.findWithDefault [] file (programExports p),
                        exKind e `elem` [KindInline, KindBlock, KindFn]
                      ]
                        <> constructorCompletions p file
                    | Just p <- [lastProgramOf ws],
                      Right file <- [emetPath path]
                    ]
              else
                [ Completion v CkSettingKey
                | Right file <- [normalizeRelative (T.unpack path)],
                  Just t <- [sourceOf ws file],
                  Just r <- [srcResult t],
                  v <- nub (map fst (usageDefined (erUsage r)))
                ]

-- | The namespace vars of the project (docs/adr/0185); empty without a project.
projectVarsOf :: Workspace -> Map.Map Text Value
projectVarsOf ws = case settingsText ws "manifest.toml" of
  Just text -> either (const Map.empty) (projectVarValues . manifestVars) (parseManifest (FileId 0) text)
  Nothing -> maybe Map.empty (projectVarValues . manifestVars . projectManifest . evProject) (wsEvaluated ws)

-- | The keys of the table of [vars] at a path; Nothing where there is no table.
varKeys :: Map.Map Text Value -> [Text] -> Maybe [Text]
varKeys vars = \case
  [] -> Just (Map.keys vars)
  k : rest -> case Map.lookup k vars of
    Just (VHash t) -> varKeys t rest
    _ -> Nothing

-- | What a name completed in a .emet is, as a completion of the server.
emetKind :: Int -> CompletionKind
emetKind = \case
  3 -> CkCommand -- Function
  2 -> CkCommand -- Method
  4 -> CkSettingValue -- Constructor
  7 -> CkStyleKind -- Class/Type
  22 -> CkStyleKind -- Struct
  23 -> CkStyleKind -- Event
  25 -> CkStyleKind -- TypeParameter
  9 -> CkTable -- Module
  6 -> CkSettingKey -- Variable
  5 -> CkSettingKey -- Field
  10 -> CkSettingKey -- Property
  14 -> CkStyleKind -- Keyword
  _ -> CkSettingKey

completionsIO :: Workspace -> FilePath -> Int -> IO [Completion]
completionsIO ws path off
  | isEmet path = case emetText ws path of
      Nothing -> pure []
      Just text | inRequirements text off -> pure (map (`Completion` CkStyleKind) golemAllowedEffects)
      Just text -> case emetByteToPos text off of
        Nothing -> pure []
        Just (line, col) -> do
          res <- ideCompletions (emetProjectFiles ws) path line col
          pure $ case res of
            Right items ->
              [ maybe (Completion (eicLabel it) (emetKind (eicKind it))) (Described (eicLabel it) (emetKind (eicKind it)) . nameTypeVariables) (eicDetail it)
              | it <- items
              ]
            _ -> []
  | otherwise = pure (completions ws path off)

{- | Whether a position of a .emet is in a row of requirements that its line
opens after ::, as in @f :: Nat -> <@ (docs/adr/0162).
-}
inRequirements :: Text -> Int -> Bool
inRequirements text off = "::" `T.isInfixOf` line && "<" `T.isInfixOf` signature && not (">" `T.isInfixOf` row)
  where
    line = T.takeWhileEnd (/= '\n') (TE.decodeUtf8Lenient (BS.take off (TE.encodeUtf8 text)))
    signature = T.replace "->" "" (snd (T.breakOnEnd "::" line))
    row = snd (T.breakOnEnd "<" signature)

{- | The functions of a namespace of a .emet after its name and a dot
(docs/adr/0162): the block commands after @ at the start of a line, the
pub fn in an expression, the inline commands after [. Nothing when the
text before the cursor is no such name.
-}
namespaceCompletions :: Workspace -> Source -> Int -> Maybe [Completion]
namespaceCompletions ws src off = do
  p <- programOf ws
  let before = TE.decodeUtf8Lenient (BS.take off (TE.encodeUtf8 (srcText src)))
      lineBefore = T.takeWhileEnd (/= '\n') before
      typed = T.takeWhileEnd (\c -> c == '.' || c == '-' || c == '_' || isAsciiAlphaNum c) lineBefore
      (q, _) = T.breakOnEnd "." typed
  ns <- T.stripSuffix "." q
  path <- Map.lookup ns (emetImports src)
  let exports = Map.findWithDefault [] path (programExports p)
      rest = T.dropEnd (T.length typed) lineBefore
      names kind = [Described (exName e) CkCommand (exSignature e) | e <- exports, exKind e == kind]
  case () of
    _
      | T.strip rest == "@" -> Just (names KindBlock)
      | Just expr <- activeBracket lineBefore, "=" `T.isPrefixOf` expr -> Just (names KindFn <> constructorCompletions p path)
      | Just inner <- activeBracket lineBefore, inner == typed -> Just (names KindInline)
      | otherwise -> Nothing
  where
    isAsciiAlphaNum c = isAsciiLower c || isAsciiUpper c || isDigit c

{- | Completion after @manifest (docs/adr ADR 0014): the keys of [source]
(docs/adr ADR 0013), then the values of a key.
-}
manifestCompletions :: Text -> [Completion]
manifestCompletions rest = case T.words rest of
  ws'
    | T.null rest || T.isSuffixOf " " rest || null ws' -> keys
    | (key, value) <- T.breakOn "=" (last ws'), not (T.null value) -> [Completion v CkSettingValue | v <- valuesOf key]
    | otherwise -> keys
  where
    keys = [Completion (k <> "=") CkSettingKey | (k, _) <- sourceKeys]
    valuesOf = \case
      "paragraph-separator" -> map fst paragraphSeparators
      _ -> []

{- | Completion after @style-def (docs/adr ADR 0014): the kinds, then the
keys of the kind, then the values of a key. After regex come the
paragraph styles, then pattern= and style= (docs/adr ADR 0015).
-}
styleDefCompletions :: Style -> [Text] -> [Text] -> Text -> [Completion]
styleDefCompletions style paraNames charNames rest =
  let ws' = T.words rest
      trailing = T.null rest || T.isSuffixOf " " rest
      kinds = [Completion k CkStyleKind | k <- ["character", "paragraph", "regex"]]
   in case ws' of
        [] -> kinds
        [_] | not trailing -> kinds
        ["regex"] -> paragraphs
        ["regex", _] | not trailing -> paragraphs
        (kind : _ : _)
          | trailing -> [Completion (k <> "=") CkSettingKey | k <- keysOf kind]
          | (key, value) <- T.breakOn "=" (last ws'),
            not (T.null value),
            length ws' >= 3 ->
              valuesOf kind key
        _ -> []
  where
    paragraphs = [Completion n CkParaStyle | n <- paraNames]
    keysOf = \case
      "character" -> charStyleKeys
      "paragraph" -> paraStyleKeys
      "regex" -> regexStyleKeys
      _ -> []
    valuesOf kind = \case
      "based-on" -> case kind of
        "character" -> [Completion n CkCharStyle | n <- charNames]
        "paragraph" -> [Completion n CkParaStyle | n <- paraNames]
        _ -> []
      "font" -> [Completion r CkSettingValue | r <- Map.keys (stFonts style :: Map.Map Text FontRole)]
      "color" -> [Completion n CkSwatch | n <- Map.keys (stSwatches style)]
      "style" | kind == "regex" -> [Completion n CkCharStyle | n <- charNames]
      "line-breaks" | kind == "paragraph" -> [Completion v CkSettingValue | v <- lineBreaksValues]
      -- docs/adr/0189
      "align" | kind == "paragraph" -> [Completion v CkSettingValue | v <- alignValues]
      key -> [Completion n CkSettingValue | Just k <- [styleKindOf kind], n <- layoutValueNames style k key]

{- | The schema of a file of settings the language server completes
(docs/adr ADR 0169): style.toml and preflight.toml at the root of the
project, and no other file.
-}
settingsSchemaOf :: FilePath -> Maybe Node
settingsSchemaOf = \case
  "style.toml" -> Just styleSchema
  "preflight.toml" -> Just rulesSchema
  _ -> Nothing

-- | A root configuration file with completion support.
isSettingsFile :: FilePath -> Bool
isSettingsFile path = path == "manifest.toml" || isJust (settingsSchemaOf path)

-- | Completion from the live text of a root configuration file.
tomlFileCompletions :: FilePath -> Text -> Int -> [Completion]
tomlFileCompletions "manifest.toml" text off = case contextAt text off of
  AtValue path element quote _ ->
    [Completion (if quote == Bare then "\"" <> v <> "\"" else v) CkSettingValue | v <- manifestChoiceValues path element]
  _ -> []
tomlFileCompletions path text off = maybe [] (\schema -> tomlCompletions schema text off) (settingsSchemaOf path)

{- | Completion in a TOML file of a schema (docs/adr ADR 0169): the steps
of a header, the keys of a table not written in it yet, the values of an
enumeration, true and false, and the names a value refers to.
-}
tomlCompletions :: Node -> Text -> Int -> [Completion]
tomlCompletions schema text off = case contextAt text off of
  AtHeader segs _ -> case nodeAt schema segs >>= tableOf of
    Just (NTable kvs) -> [Completion k CkTable | (k, n) <- kvs, tableLike n]
    Just (NNamed ns _) -> namesUnder ns segs
    _ -> []
  AtKey path keys _ -> case nodeAt schema path >>= tableOf of
    Just (NTable kvs) ->
      [ Completion k CkSettingKey
      | (k, n) <- kvs,
        n /= NRejected,
        k `notElem` keys,
        -- the tables of an array are each their own; the file tells only of the others
        crossesArray schema path || (path <> [k]) `notElem` defined
      ]
    Just (NNamed ns _) -> namesUnder ns path
    _ -> []
  AtValue path element q _ -> nub (maybe [] (values element) (nodeAt schema path) <> layoutNames path q)
    where
      values inArr = \case
        NValue l | not inArr -> leaf l
        NArray n | inArr -> values False n
        NEither ns -> concatMap (values inArr) ns
        _ -> []
      leaf = \case
        LEnum vs -> [Completion (quoted v) CkSettingValue | v <- vs]
        LBoolean | q == Bare -> [Completion b CkSettingValue | b <- ["true", "false"]]
        LFalse | q == Bare -> [Completion "false" CkSettingValue]
        LRef FontRoles ->
          [Detailed (quoted role) (nameKind FontRoles) (Map.findWithDefault role role fontDisplayNames) | role <- refNames FontRoles path]
        LRef ns -> [Completion (quoted n) (nameKind ns) | n <- refNames ns path]
        _ -> []
      quoted v = if q == Bare then "\"" <> v <> "\"" else v
  Nowhere -> []
  where
    defined = definedPaths text
    fontDisplayNames =
      Map.fromList [(role, name) | (["fonts", role, "display-name"], name) <- definedStrings text, validFontDisplayName name]
    layoutNames path q
      | schema /= styleSchema = []
      | otherwise =
          [ Completion (if q == Bare then "\"" <> name <> "\"" else name) CkSettingValue
          | ["values", declaredKind, name] <- defined,
            declaredKind `elem` layoutKinds path,
            path /= ["values", declaredKind, name]
          ]
    layoutKinds path = case path of
      ["values", kind, _] | kind `elem` ["length", "aki", "count"] -> [kind]
      _ | "aki-sets" `elem` path, last path `elem` ["optimum", "minimum", "maximum"] -> ["aki"]
      _ -> maybe [] kinds (nodeAt styleSchema path)
      where
        kinds = \case
          NValue LDimension -> ["length"]
          NValue LInteger | last path `elem` ["lines", "keep-first-lines", "keep-last-lines", "keep-with-next", "space-before", "space-after", "space-between"] -> ["count"]
          NEither ns -> concatMap kinds ns
          _ -> []
    -- the names a namespace has: the built-in ones, then those of the file in its order
    names ns = nub (builtinNames ns <> [n | (ns', n) <- concatMap (namesOn schema) defined, ns' == ns, validName ns n])
    validName KinsokuSets n = n /= "none" && validStyleName n
    validName _ _ = True
    namesUnder ns path = case ns of
      Just x -> [Completion n (nameKind x) | n <- names x]
      Nothing -> [Completion n CkSettingValue | n <- nub [last p | p <- defined, length p == length path + 1, take (length path) p == path]]
    {- a style is not based on itself, nor on code, the style of code blocks
    (golem-project ADR 0008, golem-driver ADR 0017) -}
    refNames ns path =
      [ n
      | n <- names ns,
        (ns, n) `notElem` namesOn schema path,
        not (ns == ParaStyles && n == "code")
      ]

-- | The node of a table: a table, or the table among several shapes.
tableOf :: Node -> Maybe Node
tableOf = \case
  n@(NTable _) -> Just n
  n@(NNamed _ _) -> Just n
  NEither ns -> listToMaybe (mapMaybe tableOf ns)
  _ -> Nothing

-- | A node a header can name: a table, or an array of tables.
tableLike :: Node -> Bool
tableLike = \case
  NTable _ -> True
  NNamed _ _ -> True
  NArray n -> tableLike n
  NEither ns -> any tableLike ns
  _ -> False

-- | Whether a path goes through an array of the schema.
crossesArray :: Node -> [Text] -> Bool
crossesArray node = \case
  [] -> False
  path@(k : rest) -> case node of
    NTable kvs -> maybe False (`crossesArray` rest) (lookup k kvs)
    NNamed _ n -> crossesArray n rest
    NArray _ -> True
    NEither ns -> any (\n -> isJust (nodeAt n path) && crossesArray n path) ns
    _ -> False

-- | The names a path defines: each step that is a key of a named table of a namespace.
namesOn :: Node -> [Text] -> [(Namespace, Text)]
namesOn node = \case
  [] -> []
  path@(k : rest) -> case node of
    NTable kvs -> maybe [] (`namesOn` rest) (lookup k kvs)
    NNamed ns n -> [(x, k) | Just x <- [ns]] <> namesOn n rest
    NArray n -> namesOn n path
    NEither ns -> case [n | n <- ns, isJust (nodeAt n path)] of
      (n : _) -> namesOn n path
      [] -> []
    _ -> []

-- | The built-in names of a namespace (docs/adr ADR 0169).
builtinNames :: Namespace -> [Text]
builtinNames = \case
  CharStyles -> Map.keys builtinCharStyles
  ParaStyles -> Map.keys builtinParaStyles
  AkiSets -> builtinAkiSetNames
  -- the built-in table style (root ADR 0526)
  TableStyles -> ["default"]
  Separators -> ["default"]
  _ -> []

nameKind :: Namespace -> CompletionKind
nameKind = \case
  CharStyles -> CkCharStyle
  ParaStyles -> CkParaStyle
  Swatches -> CkSwatch
  _ -> CkSettingValue

-- ------------------------------------------------------------------ hover

{- | The value of the @[= ...]@ under the cursor. Values decided by S1 use
the S1 result; page numbers are decided by layout (S2).
-}
hover :: Workspace -> FilePath -> Int -> Maybe Text
hover ws path off
  | Just site <- projectSiteAt ws path off = projectNameHover ws (psKey site)
  -- hover in a .emet is handled via hoverIO (root ADR 0733)
  | isEmet path = Nothing
  | otherwise = do
      src <- sourceOf ws path
      -- the signature of the function of a .emet that a name calls (docs/adr/0162)
      case [e | (sp, occ) <- occurrencesOf src, onName sp occ, Just e <- [occurrenceExport ws src occ]] of
        e : _ -> Just (exSignature e)
        [] -> gmHover ws src off
  where
    onName sp = \case
      OccCommand _ _ -> spanStart sp <= off && off <= spanEnd sp
      OccFunction q -> spanStart sp <= off && off <= spanStart sp + BS.length (TE.encodeUtf8 q)
      _ -> False

-- | The hover of a .gm.
gmHover :: Workspace -> Source -> Int -> Maybe Text
gmHover ws src off =
  listToMaybe
    [ name <> " :: " <> case kind of CharacterKind -> "文字スタイル"; ParagraphKind -> "段落スタイル"
    | (sp, OccSymbolRef ns name) <- occurrencesOf src,
      spanStart sp <= off,
      off < spanEnd sp,
      Just kind <- [symbolStyleKind ns],
      not (null (styleDefs src kind name))
    ]
    <|> listToMaybe [doc | (sp, OccFontControl name key) <- occurrencesOf src, spanStart sp <= off, off < spanEnd sp, Just doc <- [fontArgumentDetail name key]]
    <|> setHover ws src off
    <|> expressionHover ws src off

expressionHover :: Workspace -> Source -> Int -> Maybe Text
expressionHover ws src off = do
  (_, occ) <- listToMaybe (sortOn (negate . spanLength . fst) [o | o@(sp, OccExpr _) <- occurrencesOf src, spanStart sp <= off, off <= spanEnd sp]) `orElse` occurrenceAt src off
  case occ of
    OccExpr e -> Just (evaluate src e)
    OccPageRef _ -> Just "ページ番号はレイアウト（S2）で決まるため、ここでは表示できません"
    _ -> Nothing
  where
    orElse (Just x) _ = Just x
    orElse Nothing y = y
    evaluate s0 e =
      let r = srcResult s0
          vars = maybe Map.empty erExports r
          imports =
            Map.fromList
              [ (ns, maybe Map.empty erExports (sourceOf ws target >>= srcResult))
              | Just res <- [r],
                (ns, target, _) <- usageImports (erUsage res)
              ]
          chapterCount = maybe 0 (length . projectChapters . evProject) (wsEvaluated ws)
          docNs = Map.fromList [("chapters", VHash (Map.fromList [("count", VNat (fromIntegral chapterCount))]))]
          s1 = isJust (wsEvaluated ws >>= evBook)
          -- the namespace vars of [vars] (docs/adr/0185), which the hover needs
          -- for the new value (docs/adr/0211)
          env = plainEnv vars (Map.insert "vars" (projectVarsOf ws) (Map.insert "doc" docNs imports))
       in case evalExpr env e of
            Left d -> "評価できません: " <> diagMessage d
            Right v ->
              let shown = fromRight (typeName v) (embedValue (locSpan e) v)
               in if usesDoc (locValue e) && not s1 then shown <> "（文書構造 S1 が未確定）" else shown
    usesDoc = \case
      EVar ("doc" : _) -> True
      EBinary _ a b -> usesDoc (locValue a) || usesDoc (locValue b)
      ERange a b -> usesDoc (locValue a) || usesDoc (locValue b)
      EUnary _ a -> usesDoc (locValue a)
      ECall _ es kws -> any (usesDoc . locValue) (es <> map (snd . locValue) kws)
      _ -> False

hoverIO :: Workspace -> FilePath -> Int -> IO (Maybe Text)
hoverIO ws path off
  | isEmet path = case emetText ws path of
      Nothing -> pure Nothing
      Just text -> case emetByteToPos text off of
        Nothing -> pure Nothing
        Just (line, col) -> do
          res <- ideHover (emetProjectFiles ws) path line col
          pure $ case res of
            Right (Just h) -> Just (nameTypeVariables (eihContents h))
            _ -> Nothing
  | otherwise = pure (hover ws path off)

{- | A text of a type of emet with the names a, b and so on for the variables
that emet names inside (@__g0@, @?t0@), in the order of the text and without a
name that the text has (docs/adr/0170).
-}
nameTypeVariables :: Text -> Text
nameTypeVariables shown = T.concat (map (\w -> Map.findWithDefault w w names) ws)
  where
    ws = T.groupBy (\x y -> isWordChar x && isWordChar y) shown
    names = Map.fromList (zip (nub (filter internal ws)) (filter (`notElem` ws) letters))
    letters = map T.singleton ['a' .. 'z'] <> [T.pack ('t' : show n) | n <- [1 :: Int ..]]
    isWordChar c = isAsciiLower c || isAsciiUpper c || isDigit c || c `elem` ['_', '?', '\'']
    internal w =
      let (name, digits) = T.span (not . isDigit) w
       in not (T.null digits) && T.all isDigit digits && name `elem` ["__g", "__re", "?t", "?e"]

-- ------------------------------------------------------------------ formatting

{- | The formatted text of the whole file, or Nothing when it has syntax
errors or is already formatted.
-}
formatting :: Workspace -> FilePath -> Maybe Text
formatting ws path
  | isEmet path = Nothing
  | otherwise = do
      src <- sourceOf ws path
      -- the old notations are left to golem migrate, as in golem fmt (root ADR 0657)
      -- without the syntax of the project, formatting could change a formula (root ADR 0785)
      opts <- wsDeclaredSyntax ws
      case format opts (srcText src) of
        Formatted t | t /= srcText src -> Just t
        _ -> Nothing

formattingIO :: Workspace -> FilePath -> IO (Maybe Text)
formattingIO ws path
  | isEmet path = case emetText ws path of
      Nothing -> pure Nothing
      Just text -> do
        res <- formatEmbedSource path text
        pure $ case res of
          Right t | t /= text -> Just t
          _ -> Nothing
  | otherwise = pure (formatting ws path)

-- ------------------------------------------------------------------ outline

data Outline = Outline {olTitle :: !Text, olLevel :: !Int, olStart :: !Int, olEnd :: !Int, olChildren :: ![Outline]}
  deriving stock (Eq, Show)

-- | Headings as a hierarchy.
outline :: Workspace -> FilePath -> [Outline]
outline ws path = case sourceOf ws path of
  Nothing -> []
  Just src -> nest [Outline (title src is) l (spanStart sp) (spanEnd sp) [] | (sp, l, is) <- headings (srcAst src)]
  where
    headings (File _ bs) = concatMap h bs
    h (Located sp b) = case b of
      Heading l is -> [(sp, l, is)]
      Attributed _ (Just t) -> h t
      Fenced _ fbs -> concatMap h fbs
      Quoted fbs -> concatMap h fbs
      ProseFence fbs -> concatMap h fbs
      _ -> []
    title src is = T.strip (T.concat (map (piece src) is))
    piece src (Located sp i) = case i of
      Text t -> t
      -- the character, not the source with its backslash (golem-parser ADR 0010)
      Escaped c -> T.singleton c
      SoftBreak -> ""
      _ -> TE.decodeUtf8Lenient (BS.take (spanLength sp) (BS.drop (spanStart sp) (TE.encodeUtf8 (srcText src))))
    nest [] = []
    nest (o : rest) =
      let (kids, others) = span ((> olLevel o) . olLevel) rest
       in o {olChildren = nest kids} : nest others

-- ------------------------------------------------------------------ folding ranges

{- | The folding ranges of a source (root ADR 0459): for each body between
::: lines, the line that opens and the line that closes, or the last line
of the body when it is not closed; zero-based, in the order of the lines
that open.
-}
foldingRanges :: C.Node -> [(Int, Int)]
foldingRanges root = sortOn fst (walk 0 root)
  where
    bytes = TE.encodeUtf8 (C.render root)
    lineAt off = BS.count 10 (BS.take off bytes)
    walk start n =
      let placed = zip (scanl (+) start (map C.elementWidth (C.nodeChildren n))) (C.nodeChildren n)
          here = case C.nodeKind n of
            C.NDiv ->
              case [off | (off, C.ElemToken t) <- placed, C.tokKind t == C.KDivMark] of
                [open] -> [(lineAt open, lineAt (max open (start + C.nodeWidth n - 1)))]
                (open : close : _) -> [(lineAt open, lineAt close)]
                [] -> []
            _ -> []
       in here <> concat [walk off m | (off, C.ElemNode m) <- placed]

-- ------------------------------------------------------------------ semantic tokens

{- | The semantic tokens of a .gm text (golem-lsp ADR 0006): its CST
classified by the kind of each token and of its parent, in document order,
in the negotiated unit, and split at newlines.
-}
semanticTokens :: Encoding -> ParserOptions -> Text -> [SemanticTokenAbsolute]
semanticTokens enc opts text = semanticTokensOf enc text (fst (parseWith opts (FileId 0) text))

-- | The same, from a CST of the text already parsed.
semanticTokensOf :: Encoding -> Text -> C.Node -> [SemanticTokenAbsolute]
semanticTokensOf enc text root = placeTokens enc text (classify 0 root)

-- | The nodes of commands and their arguments (golem-lsp ADR 0008).
commandNodes :: [C.SyntaxKind]
commandNodes = [C.NInlineCommand, C.NMath, C.NDisplayMath, C.NBlockCommand, C.NArgument, C.NKeywordArgument, C.NSplatArgument]

-- | The nodes of expressions (golem-lsp ADR 0008).
expressionNodes :: [C.SyntaxKind]
expressionNodes = [C.NExpr, C.NBinaryExpr, C.NUnaryExpr, C.NCallExpr, C.NCallKeywordArgument, C.NLiteral, C.NVarExpr, C.NArrayExpr, C.NHashExpr, C.NHashEntry, C.NParenExpr, C.NRangeExpr]

{- | The semantic tokens of a .emet text (docs/adr/0170): queried from
tett23/emet (root ADR 0733) and converted to absolute tokens.
-}
emetSemanticTokens :: Encoding -> Text -> IO [SemanticTokenAbsolute]
emetSemanticTokens enc text = do
  res <- ideSemanticTokens (Map.singleton "main.emet" text) "main.emet"
  pure $ case res of
    Left _ -> []
    Right raw -> filter ((< fromIntegral (writtenLines text)) . tokenLine) (decodeDeltas raw 0 0)
  where
    tokenLine (SemanticTokenAbsolute l _ _ _ _) = l
    li = mkLineIndex text
    decodeDeltas (dl : dc : len : tyIdx : mods : rest) prevL prevC =
      let line = prevL + dl
          char = if dl == 0 then prevC + dc else dc
          col = case enc of
            Utf16 -> char
            Utf8 -> case fromLineCol Utf16 li (LineCol line char) of
              Just off -> let LineCol _ c8 = toLineCol Utf8 li off in c8
              Nothing -> char
          tokLen = case enc of
            Utf16 -> len
            Utf8 -> case (fromLineCol Utf16 li (LineCol line char), fromLineCol Utf16 li (LineCol line (char + len))) of
              (Just s, Just e) -> e - s
              _ -> len
          tok = do
            t <- emetTokenType tyIdx
            pure (SemanticTokenAbsolute (fromIntegral line) (fromIntegral col) (fromIntegral tokLen) t [SemanticTokenModifiers_Declaration | odd mods])
       in maybe id (:) tok (decodeDeltas rest line char)
    decodeDeltas _ _ _ = []

{- | Whether a declaration is one of the text itself, and not of the imports of
the Golem library that are added after its end (root ADR 0733 I2).
-}
writtenIn :: Text -> EmbedIdeDocSymbol -> Bool
writtenIn text o = eipLine (eirStart (eidsRange o)) < writtenLines text

writtenLines :: Text -> Int
writtenLines = length . T.lines

emetTokenType :: Int -> Maybe SemanticTokenTypes
emetTokenType = \case
  0 -> Just SemanticTokenTypes_Comment
  1 -> Just SemanticTokenTypes_Keyword
  2 -> Just SemanticTokenTypes_Function
  3 -> Just SemanticTokenTypes_Parameter
  4 -> Just SemanticTokenTypes_Variable
  5 -> Just SemanticTokenTypes_Type
  6 -> Just SemanticTokenTypes_TypeParameter
  7 -> Just SemanticTokenTypes_EnumMember
  8 -> Just SemanticTokenTypes_Namespace
  9 -> Just SemanticTokenTypes_Property
  10 -> Just SemanticTokenTypes_String
  11 -> Just SemanticTokenTypes_Number
  12 -> Just SemanticTokenTypes_Operator
  13 -> Just SemanticTokenTypes_Macro
  _ -> Nothing

-- | Tokens at byte ranges, in the negotiated unit and split at newlines.
placeTokens :: Encoding -> Text -> [(Int, Int, SemanticTokenTypes, [SemanticTokenModifiers])] -> [SemanticTokenAbsolute]
placeTokens enc text = concatMap place
  where
    li = mkLineIndex text
    bytes = TE.encodeUtf8 text
    place (s, e, ty, mods) =
      [ SemanticTokenAbsolute (fromIntegral l) (fromIntegral c) (fromIntegral (c' - c)) ty mods
      | (a, b) <- lineParts s e,
        let LineCol l c = toLineCol enc li a
            LineCol _ c' = toLineCol enc li b,
        c' > c
      ]
    -- the parts of [s, e) between its newlines, without them
    lineParts s e = case BS.elemIndex 10 (BS.take (e - s) (BS.drop s bytes)) of
      Just i -> (s, s + i) : lineParts (s + i + 1) e
      Nothing -> [(s, e)]

{- | (start, end, type, modifiers) of each highlighted token under a node at
the offset. A node inside an expression (NExpr, a splat argument, or an
expression node) gives its punctuation the operator type (golem-lsp ADR 0007,
golem-lsp ADR 0008); a prose slot or a command inside it does not.
-}
classify :: Int -> C.Node -> [(Int, Int, SemanticTokenTypes, [SemanticTokenModifiers])]
classify = classifyIn False

classifyIn :: Bool -> Int -> C.Node -> [(Int, Int, SemanticTokenTypes, [SemanticTokenModifiers])]
classifyIn outer start n = go start True [] False (C.nodeChildren n)
  where
    parent = C.nodeKind n
    inExpr = (outer || parent `elem` (C.NSplatArgument : expressionNodes)) && parent `notElem` [C.NProseSlot, C.NInlineCommand, C.NMath]
    go _ _ _ _ [] = []
    go off first idents word (e : es) =
      let w = C.elementWidth e
       in case e of
            C.ElemNode m -> classifyIn inExpr off m <> go (off + w) False idents word es
            C.ElemToken (C.Token k t) ->
              maybe [] (\(ty, ms) -> [(off, off + w, ty, ms)]) (tokenType (Place parent inExpr first idents word) k)
                <> go (off + w) False (if k == C.KIdent then idents <> [t] else idents) (word || k == C.KWord) es

{- | Where a token is: its parent's kind, whether it is inside an expression,
whether it is the first child, the identifiers before it, and whether a word
came before it under the same parent.
-}
data Place = Place C.SyntaxKind Bool Bool [Text] Bool

-- | The type of a token from its kind and its place.
tokenType :: Place -> C.SyntaxKind -> Maybe (SemanticTokenTypes, [SemanticTokenModifiers])
tokenType (Place parent inExpr first idents word) = \case
  C.KComment -> plain SemanticTokenTypes_Comment
  C.KProofComment -> Just (SemanticTokenTypes_Comment, [SemanticTokenModifiers_Modification])
  C.KAt | parent == C.NBlockCommand -> plain SemanticTokenTypes_Decorator
  C.KIdent
    | parent == C.NBlockCommand, null idents -> plain SemanticTokenTypes_Decorator
    -- the name of @set (golem-lsp ADR 0008)
    | parent == C.NBlockCommand, idents == ["set"] -> Just (SemanticTokenTypes_Variable, [SemanticTokenModifiers_Declaration])
    | parent `elem` [C.NInlineCommand, C.NMath], null idents -> plain SemanticTokenTypes_Function
    -- both names of ns.f (golem-lsp ADR 0007)
    | parent == C.NCallExpr -> plain SemanticTokenTypes_Function
    -- the name of a keyword argument of a call (root ADR 0613)
    | parent == C.NCallKeywordArgument -> plain SemanticTokenTypes_Parameter
    | parent == C.NVarExpr -> plain SemanticTokenTypes_Variable
    -- the key of a hash (golem-lsp ADR 0008)
    | parent == C.NHashEntry -> plain SemanticTokenTypes_Property
  C.KWord
    | parent == C.NKeywordArgument -> plain (if word then SemanticTokenTypes_String else SemanticTokenTypes_Parameter)
    | parent == C.NArgument -> plain SemanticTokenTypes_String
    | parent == C.NCodeBlock -> plain SemanticTokenTypes_Type
  C.KString -> plain SemanticTokenTypes_String
  C.KSymbol -> plain SemanticTokenTypes_String
  -- the TeX of a formula (root ADR 0784)
  C.KMathText -> plain SemanticTokenTypes_String
  C.KExprOpen -> plain SemanticTokenTypes_Keyword
  C.KNumber -> plain SemanticTokenTypes_Number
  C.KKeyword -> plain SemanticTokenTypes_Keyword
  C.KOperator -> plain SemanticTokenTypes_Operator
  C.KEscape -> plain SemanticTokenTypes_Macro
  C.KHash | parent == C.NHeading -> plain SemanticTokenTypes_Keyword
  C.KText | parent == C.NHeading -> plain SemanticTokenTypes_Namespace
  C.KDash | parent == C.NListItem -> plain SemanticTokenTypes_Keyword
  C.KPlus | parent == C.NListItem -> plain SemanticTokenTypes_Keyword
  C.KEquals
    | parent == C.NDefTerm -> plain SemanticTokenTypes_Keyword
    -- the equals signs of keyword arguments and of @set (golem-lsp ADR 0008), and
    -- of keyword arguments of calls (root ADR 0613)
    | parent `elem` [C.NKeywordArgument, C.NCallKeywordArgument, C.NBlockCommand] -> plain SemanticTokenTypes_Operator
  -- the mark of a new definition (golem-lsp ADR 0008)
  C.KNewDefMark -> plain SemanticTokenTypes_Keyword
  C.KPipe -> plain SemanticTokenTypes_Operator
  C.KDelim -> plain SemanticTokenTypes_Operator
  C.KFence -> plain SemanticTokenTypes_Keyword
  -- the > of a quote line (root ADR 0696)
  C.KQuoteMark -> plain SemanticTokenTypes_Keyword
  -- the ::: of the lines around a body (root ADR 0459)
  C.KDivMark -> plain SemanticTokenTypes_Keyword
  -- \*[ and **[ and their closing bracket (golem-lsp ADR 0008)
  k | parent == C.NSplatArgument, k `elem` [C.KStar, C.KRBracket] -> plain SemanticTokenTypes_Operator
  -- the spaces of commands and expressions, without the indentation of a
  -- block command (golem-lsp ADR 0008)
  C.KWhitespace
    | parent `elem` commandNodes || parent `elem` expressionNodes,
      not (first && parent == C.NBlockCommand) ->
        plain SemanticTokenTypes_Operator
  -- the $ and $$ around a formula, but not one that does not close (root ADR 0785)
  C.KDollar | parent `elem` [C.NMath, C.NDisplayMath] -> plain SemanticTokenTypes_Operator
  -- the brackets and the colon of an inline command (golem-lsp ADR 0007)
  k | parent `elem` [C.NInlineCommand, C.NMath], k `elem` [C.KLBracket, C.KColon, C.KRBracket] -> plain SemanticTokenTypes_Operator
  -- the punctuation of an expression (golem-lsp ADR 0007)
  k | inExpr, k `elem` exprPunctuation -> plain SemanticTokenTypes_Operator
  _ -> Nothing
  where
    plain t = Just (t, [])
    exprPunctuation = [C.KDot, C.KLParen, C.KRParen, C.KComma, C.KLBracket, C.KRBracket, C.KLBrace, C.KRBrace, C.KColon]

-- ------------------------------------------------------------------ variables of @set

-- | A variable of @set: the file that sets it and its name (root ADR 0454).
type SetVariable = (FilePath, Text)

-- | The names a file sets with @set, wherever they are, with the spans of the names.
setSites :: File -> [(Text, SrcSpan)]
setSites (File _ bs) = concatMap go bs
  where
    go (Located _ b) = case b of
      SetVar (Located vsp v) _ -> [(v, vsp)]
      BulletList items -> concatMap (concatMap go) items
      OrderedList items -> concatMap (concatMap go) items
      DefList gs -> concatMap (concatMap (concatMap go) . dgDefs) gs
      BlockCommand (Located _ name) args _prose body ->
        [(n, asp) | name == "set", Just (Located asp n) <- [contentVariableName args]] <> concatMap go body
      Attributed cs t -> concatMap go cs <> maybe [] go t
      Fenced _ fbs -> concatMap go fbs
      Quoted fbs -> concatMap go fbs
      ProseFence fbs -> concatMap go fbs
      _ -> []

setNamesOf :: Source -> [Text]
setNamesOf = map fst . setSites . srcAst

-- | Names visible at an operand, including earlier successful declarations.
visibleSetNames :: Source -> Int -> [Text]
visibleSetNames src off =
  nub
    ( [n | (n, sp) <- setSites (srcAst src), spanEnd sp < off, hasSetValue src n]
        <> [ lnAlias listed
           | site <- importSitesOf src,
             spanEnd (isSpan site) <= off,
             not (isEmetImport site),
             listed <- importNames site
           ]
    )

namespacedSetNames :: Workspace -> Source -> Int -> Text -> [Text]
namespacedSetNames ws src off ns =
  [ n
  | site <- take 1 (reverse [i | i <- importSitesOf src, spanEnd (isSpan i) <= off, importNamespace i == Just ns]),
    Just source <- [importTarget ws src site >>= sourceOf ws],
    n <- setNamesOf source,
    hasSetValue source n
  ]

hasSetValue :: Source -> Text -> Bool
hasSetValue src n = maybe False (Map.member n . erExports) (srcResult src)

setHover :: Workspace -> Source -> Int -> Maybe Text
setHover ws src off = do
  (sp, occ) <- occurrenceAt src off
  let writtenSpan = nameSpan sp occ
  guard (spanStart writtenSpan <= off && off < spanEnd writtenSpan)
  (file, name) <- variableAt ws Nothing src sp occ
  def <- sourceOf ws file
  guard (file /= srcPath src || any (\(n, at') -> n == name && spanStart at' <= spanStart sp) (setSites (srcAst src)))
  value <- srcResult def >>= Map.lookup name . erExports
  written <- occurrenceName occ
  pure (written <> " :: " <> typeName value)

-- | The @import lines of a source.
importSitesOf :: Source -> [ImportSite]
importSitesOf = rights . importsOf . srcAst

{- | A qualified occurrence with the span of the prefix, the member after it,
and the space in which the evaluator looks up the import.
-}
namespaceUse :: SrcSpan -> Occurrence -> Maybe (Text, Text, Maybe Kind, SrcSpan)
namespaceUse sp occ = do
  (ns, member, kind) <- case occ of
    OccVar (Just ns) member -> Just (ns, member, Nothing)
    OccFunction q -> command KindFn q
    OccCommand inline q -> command (if inline then KindInline else KindBlock) q
    _ -> Nothing
  let end = spanStart sp + BS.length (TE.encodeUtf8 ns)
  pure (ns, member, kind, mkSpan (spanFile sp) (spanStart sp) end)
  where
    command kind q =
      let (ns, rest) = T.breakOn "." q
       in (ns,,Just kind) <$> T.stripPrefix "." rest

isEmetImport :: ImportSite -> Bool
isEmetImport = T.isSuffixOf ".emet" . isPath

namespaceDeclaration :: ImportSite -> Maybe (Text, SrcSpan)
namespaceDeclaration site = case isForm site of
  ImportAll n sp -> Just (n, sp)
  ImportNames _ -> Nothing

{- | Variable and function namespaces have separate bindings in the
evaluator. In each space the most recent import before a use wins.
-}
namespaceBinding :: Source -> Text -> Maybe Kind -> SrcSpan -> Maybe ImportSite
namespaceBinding src name kind sp =
  listToMaybe . reverse $
    [ site
    | site <- importSitesOf src,
      spanEnd (isSpan site) <= spanStart sp,
      importNamespace site == Just name,
      isEmetImport site == isJust kind
    ]

namespaceAt :: Source -> Int -> Either RenameError (ImportSite, Text, SrcSpan)
namespaceAt src off = case declaring <> referring of
  [] -> Left NotANamespace
  [(Just site, old, sp)] -> Right (site, old, sp)
  _ -> Left (UnresolvedNamespace (srcPath src) "")
  where
    inside sp = spanStart sp <= off && off < spanEnd sp
    declaring = [(Just site, name, sp) | site <- importSitesOf src, Just (name, sp) <- [namespaceDeclaration site], inside sp]
    referring = [(namespaceBinding src n k sp, n, sp) | (p, occ) <- occurrencesOf src, Just (n, _, k, sp) <- [namespaceUse p occ], inside sp]

-- | Rename only the prefix of each use of the same import (root ADR 0552).
renameNamespaceSite :: Workspace -> Maybe Text -> Source -> ImportSite -> Text -> Text -> Either RenameError [(Location, Text)]
renameNamespaceSite ws style src site old new = do
  (_, decl) <- maybe (Left NotANamespace) Right (namespaceDeclaration site)
  let path = srcPath src
  let uses = mapMaybe (uncurry namespaceUse) (occurrencesOf src)
      selected = [(member, k, sp) | (n, member, k, sp) <- uses, namespaceBinding src n k sp == Just site]
      edits = [loc src sp | (_, _, sp) <- selected]
      kinds = map (fromMaybe KindFn . (\(_, k, _) -> k)) selected
      clash = new /= old
      unresolved = Left (UnresolvedNamespace path old)
  when (hasErrors (snd (parseWith (sourceSyntax ws) (FileId 0) (srcText src))) || any isInvalid (importsOf (srcAst src))) (Left (VariableSyntax path))
  unless (new `notElem` reservedVariableNames && all (fitsKind new) (if null kinds then [KindFn] else kinds)) (Left (InvalidNamespace new))
  unless loaded unresolved
  forM_ selected $ \(member, k, sp) -> unless (memberExists member k && exactPrefix old sp) unresolved
  when clash $ do
    when (any ((== Just new) . importNamespace) (importSitesOf src)) (Left (NamespaceTaken path new))
    when (any (\(n, _, k, sp) -> n == new && isEmetImport site == isJust k && spanEnd (isSpan site) <= spanStart sp) uses) (Left (NewNameReferenced path new))
  formatEdits <- namespaceFormatEdits ws style src site old new
  pure [(l, new) | l <- nub (loc src decl : edits <> formatEdits)]
  where
    isInvalid = either (const True) (const False)
    loaded
      | isEmetImport site = isJust emetModule
      | otherwise = isJust (importTarget ws src site >>= sourceOf ws >>= srcResult)
    emetModule = do
      p <- either (const Nothing) Just (emetPath (isPath site))
      prog <- programOf ws
      guard (Map.member p (epEntries prog))
      pure (p, prog)
    memberExists member = \case
      Just kind -> maybe False (\(p, prog) -> any (\e -> exKind e == kind && exName e == member) (Map.findWithDefault [] p (programExports prog))) emetModule
      Nothing -> isJust (importTarget ws src site >>= sourceOf ws >>= srcResult >>= Map.lookup member . erExports)
    exactPrefix n sp = BS.take (spanEnd sp - spanStart sp + 1) (BS.drop (spanStart sp) (TE.encodeUtf8 (srcText src))) == TE.encodeUtf8 (n <> ".")

{- | A format looks up a variable in the file being composed. A shared
format can be edited only if the lookup has no other binding in any
chapter. Compare parser slots with the literal ranges before writing:
escaped strings can have a slot without a directly editable spelling.
-}
namespaceFormatEdits :: Workspace -> Maybe Text -> Source -> ImportSite -> Text -> Text -> Either RenameError [Location]
namespaceFormatEdits ws style src site old new
  | old == new || isEmetImport site = Right []
  | otherwise = do
      own <- fmap concat . traverse local $ styleDefTitleFormats (srcAst src)
      shared <- maybe (Right []) global style
      pure (own <> shared)
  where
    path = srcPath src
    local (sp, _, t) =
      let raw = TE.decodeUtf8Lenient (BS.take (spanEnd sp - spanStart sp) (BS.drop (spanStart sp) (TE.encodeUtf8 (srcText src))))
          refs = either (const []) (\parts -> [(r, q) | FormatRef r q <- parts]) (parseTitleFormat t)
       in edits False path (spanStart sp) raw refs
    global t = do
      let locations = [(sp, refs) | (_, sp, refs) <- runningFormatSites (FileId 0) t] <> titleFormatSites (FileId 0) t
      when (isNothing (readTomlTable t) && any (\n -> ("{set." <> n <> ".") `T.isInfixOf` t) [old, new]) (Left (UnclearNamespaceFormat "style.toml" old))
      fmap concat . forM locations $ \(sp, refs) ->
        if null (relevant refs)
          then pure []
          else do
            let start = spanStart sp
                tailText = TE.decodeUtf8Lenient (BS.drop start (TE.encodeUtf8 t))
            raw <- case TL.scanToken TL.ValueContext (TP.Located TP.startPos tailText) of
              Right (_, TP.Located _ rest) -> pure (T.take (T.length tailText - T.length rest) tailText)
              Left _ -> Left (UnclearNamespaceFormat "style.toml" old)
            edits True "style.toml" start raw refs
    relevant refs = [((n, member), optional) | (RefVar [n, member], optional) <- refs, n == old || n == new]
    edits shared p start raw refs = fmap concat . forM (nub (relevant refs)) $ \ref@((n, member), optional) -> do
      let lookupIn sf = [i | i <- importSitesOf sf, importNamespace i == Just n, defines sf i member]
          paths = if shared then nub (maybe [] (mapMaybe chapterPath . projectChapters . evProject) (wsEvaluated ws)) else [path]
          chapterPath (fid, _) = srcPath <$> listToMaybe [s | s <- allSources ws, srcFile s == fid]
          bound = [(f, i) | f <- paths, Just sf <- [sourceOf ws f], i <- take 1 (lookupIn sf)]
          target = (path, site) `elem` bound
          token = "set." <> n <> "." <> member <> (if optional then "?" else "")
          positions = map (+ 4) (formatSlotOffsets token raw)
          err = UnclearNamespaceFormat p n
      when (n == new && path `elem` paths && defines src site member) (Left err)
      if not target
        then pure []
        else do
          unless (all (== (path, site)) bound && length positions == length (filter (== ref) (relevant refs))) (Left err)
          pure [Location p (start + e) (start + e + BS.length (TE.encodeUtf8 n)) | e <- positions]
    defines sf i member = isJust (importTarget ws sf i >>= sourceOf ws >>= srcResult >>= Map.lookup member . erExports)

-- | Byte offsets of the text inside matching, non-escaped format slots.
formatSlotOffsets :: Text -> Text -> [Int]
formatSlotOffsets token = go 0
  where
    go off t = case T.breakOn "{" t of
      (_, "") -> []
      (pre, rest) ->
        let at = off + BS.length (TE.encodeUtf8 pre)
         in case T.stripPrefix "{{" rest of
              Just after -> go (at + 2) after
              Nothing -> [at + 1 | ("{" <> token <> "}") `T.isPrefixOf` rest] <> go (at + 1) (T.drop 1 rest)

{- | The file an @import line of a variable file points at: through the
import graph of the project (root ADR 0455), by the path as the line
writes it. Nothing for a .emet, or outside the project.
-}
importTarget :: Workspace -> Source -> ImportSite -> Maybe FilePath
importTarget ws s site
  | ".emet" `T.isSuffixOf` isPath site = Nothing
  | otherwise =
      listToMaybe
        [ sfPath sf
        | srcInProject s,
          Just e <- [wsEvaluated ws],
          let ImportGraph g = projectImports (evProject e),
          (tfid, site') <- Map.findWithDefault [] (srcFile s) g,
          isPath site' == isPath site,
          Just sf <- [Map.lookup tfid (projectSources (evProject e))]
        ]

-- | Whether an occurrence is a name of the expressions or of the list of an @import.
isVariableOccurrence :: Occurrence -> Bool
isVariableOccurrence = \case
  OccVar _ _ -> True
  OccListed _ _ -> True
  OccAlias {} -> True
  _ -> False

-- | The name an occurrence of a variable writes.
occurrenceName :: Occurrence -> Maybe Text
occurrenceName = \case
  OccVar _ v -> Just v
  OccListed _ n -> Just n
  OccAlias _ _ a -> Just a
  _ -> Nothing

{- | The variable of @set an occurrence at a span of a source points at
(root ADR 0454), with @extra@ a variable taken as set besides those the
files set. A name without a namespace is the variable the file sets, or
the one an @import before it lists; a name with a namespace is of the
file the last @import before it with that namespace points at; a name in
a list is of the file the line points at. A name without a namespace an
@import lists under an alias is the variable of its original name, and so
is the alias in the list (root ADR 0458). Nothing for a name that points
at no variable of @set, or at more than one.
-}
variableAt :: Workspace -> Maybe SetVariable -> Source -> SrcSpan -> Occurrence -> Maybe SetVariable
variableAt ws extra s sp = \case
  OccVar Nothing v
    | v `elem` setNamesOf s || extra == Just (srcPath s, v) -> Just (srcPath s, v)
    | otherwise -> case nub [(f, lnName l) | site <- before, l <- importNames site, lnAlias l == v, Just f <- [importTarget ws s site]] of
        [(f, n)] | sets f n -> Just (f, n)
        _ -> Nothing
  OccVar (Just ns) v -> case [site | site <- before, importNamespace site == Just ns] of
    [] -> Nothing
    sites -> listToMaybe (reverse sites) >>= importTarget ws s >>= \f -> if sets f v then Just (f, v) else Nothing
  OccListed _ n -> inList n
  OccAlias _ n _ -> inList n
  _ -> Nothing
  where
    inList n = case [site | site <- importSitesOf s, spanStart (isSpan site) <= spanStart sp, spanStart sp <= spanEnd (isSpan site)] of
      (site : _) -> importTarget ws s site >>= \f -> if sets f n then Just (f, n) else Nothing
      [] -> Nothing
    before = [site | site <- importSitesOf s, spanEnd (isSpan site) <= spanStart sp]
    sets f v = extra == Just (f, v) || maybe False ((v `elem`) . setNamesOf) (sourceOf ws f)

{- | Every occurrence of a variable of @set (root ADR 0454), with the span
of its name: its @set and its references in the file that sets it, the
name after the namespace in the files that import it with a namespace,
and the name in the list and the references in the files that list it,
the aliases of the lists and the references by them included (root ADR
0458).
-}
variableOccurrences :: Workspace -> Maybe SetVariable -> SetVariable -> [Location]
variableOccurrences ws extra var = map fst (variableOccurrencesNamed ws extra var)

-- | The same, with the name each writes.
variableOccurrencesNamed :: Workspace -> Maybe SetVariable -> SetVariable -> [(Location, Text)]
variableOccurrencesNamed ws extra var@(f, _) =
  -- the file that sets it first
  sortOn ((/= f) . locPath . fst) . nub $
    [ (Location (srcPath s) (spanStart nsp) (spanEnd nsp), written)
    | s <- allSources ws,
      (sp, occ) <- occurrencesOf s,
      isVariableOccurrence occ,
      variableAt ws extra s sp occ == Just var,
      let nsp = nameSpan sp occ,
      Just written <- [occurrenceName occ]
    ]

-- | The name after the namespace in @ns.name@, or the entire span.
nameSpan :: SrcSpan -> Occurrence -> SrcSpan
nameSpan sp = \case
  OccVar (Just ns) v -> let start = spanStart sp + BS.length (TE.encodeUtf8 ns) + 1 in SrcSpan (spanFile sp) start (start + BS.length (TE.encodeUtf8 v))
  _ -> sp

-- | The variable of @set at an offset of a file; Left when there is none.
variableAtOffset :: Workspace -> FilePath -> Int -> Either RenameError SetVariable
variableAtOffset ws path off = do
  (var, _, _) <- variableTarget ws path off
  pure var

variableTarget :: Workspace -> FilePath -> Int -> Either RenameError (SetVariable, Location, Text)
variableTarget ws path off = case sourceOf ws path >>= \s -> (s,) <$> occurrenceAt s off of
  Just (s, (sp, occ))
    | Just written <- occurrenceName occ -> do
        var <- maybe (Left (NotASetVariable written)) Right (variableAt ws Nothing s sp occ)
        pure (var, loc s (nameSpan sp occ), written)
  _ -> Left NotAVariable

-- | The reserved names, which no variable of @set takes (G02275).
reservedVariableNames :: [Text]
reservedVariableNames = ["doc", "meta", "vars", "true", "false", "nil"]

-- | Whether a name can be written as the name of a @set and as a name of an expression.
validVariableName :: Text -> Bool
validVariableName n =
  not (T.null n)
    && not (T.any (`elem` ['.', ',', '{', '}']) n)
    && let sample = "@set " <> n <> " = 1\n\n[= " <> n <> "]\n"
           (file, _, ds) = parseAst (FileId 0) sample
        in not (hasErrors ds) && map fst (setSites file) == [n] && [v | (_, OccVar Nothing v) <- occurrencesWith noOverrides (TE.encodeUtf8 sample) file] == [n, n]

{- | The places of style.toml that write a variable in the format of a
running head: @{set.name}@ and @{set.ns.name}@, with the name and its line
and column from 1.
-}
runningHeadVariables :: Text -> [(Text, Text, Int, Int)]
runningHeadVariables style =
  [ (whole, name, l, c + 1)
  | (l, line) <- zip [1 ..] (T.lines style),
    (c, whole) <- finds line,
    let name = T.takeWhileEnd (/= '.') (T.dropEnd 1 whole)
  ]
  where
    finds = go 0
      where
        go off t = case T.breakOn "{set." t of
          (_, "") -> []
          (pre, rest) ->
            let (body, after) = T.breakOn "}" rest
                c = off + T.length pre
             in if T.null after then [] else (c, body <> "}") : go (c + T.length body + 1) (T.drop 1 after)

{- | The variables of @{set.<name>}@ and @{set.<namespace>.<name>}@ in the
title formats (root ADR 0463), of style.toml and of @style-def of each
file: the file, the slot as written and the name.
-}
titleFormatVariables :: Workspace -> Maybe Text -> [(FilePath, Text, Text)]
titleFormatVariables ws style =
  [("style.toml", slot n q, last n) | Just t <- [style], (_, refs) <- titleFormatSites (FileId 0) t, (RefVar n@(_ : _), q) <- refs]
    <> [ (srcPath s, slot n q, last n)
       | s <- allSources ws,
         (_, _, f) <- styleDefTitleFormats (srcAst s),
         Right parts <- [parseTitleFormat f],
         FormatRef (RefVar n@(_ : _)) q <- parts
       ]
  where
    slot n q = "{set." <> T.intercalate "." n <> (if q then "?" else "") <> "}"

{- | Renames a variable of @set (root ADR 0454): its @set, its references
in the file that sets it, the name after the namespace in the files that
import it with a namespace, and the name in the list and the references in
the files that list it. NotAVariable when the position is no name of the
expressions or of a list, for the rename of a label.
-}
renameSetVariable :: Workspace -> Maybe Text -> SetVariable -> Text -> Either RenameError [(Location, Text)]
renameSetVariable ws style var@(f, old) new = do
  -- the aliases and the references by them stay (root ADR 0458)
  let edits = [l | (l, written) <- variableOccurrencesNamed ws Nothing var, written == old]
      files = nub (f : map locPath edits)
      sourcesOf = mapMaybe (sourceOf ws)
      -- the files that list the variable without an alias, with their lines that list it so; an item with an alias refers not to the original name (root ADR 0458)
      listers = [(s, ls) | s <- sourcesOf files, srcPath s /= f, let ls = [site | site <- importSitesOf s, any (unaliased old) (importNames site), importTarget ws s site == Just f], not (null ls)]
      fSource = sourceOf ws f
      clash = new /= old
  when (new `elem` reservedVariableNames) (Left (ReservedVariable new))
  unless (validVariableName new) (Left (InvalidVariable new))
  forM_ (sourcesOf files) $ \s -> when (hasErrors (snd (parseWith (sourceSyntax ws) (FileId 0) (srcText s)))) (Left (VariableSyntax (srcPath s)))
  forM_ fSource $ \s -> do
    when (clash && new `elem` setNamesOf s) (Left (VariableTaken f new))
    when (clash && new `elem` [lnAlias l | site <- importSitesOf s, l <- importNames site]) (Left (ListedTaken f new))
  when (clash && new `elem` builtinExpressionNames) (Left (BuiltinTaken new))
  forM_ listers $ \(h, ls) -> do
    let hp = srcPath h
        listedOld = [site | site <- importSitesOf h, old `elem` map lnAlias (importNames site)]
    when (length listedOld > 1) (Left (ListedUnclear hp old "G02272"))
    when (old `elem` setNamesOf h) (Left (ListedUnclear hp old "G02274"))
    when (old `elem` builtinExpressionNames) (Left (ListedUnclear hp old "G02277"))
    when (clash && new `elem` setNamesOf h) (Left (VariableTaken hp new))
    when (clash && new `elem` [lnAlias l | site <- importSitesOf h, l <- importNames site, site `notElem` ls || not (unaliased old l)]) (Left (ListedTaken hp new))
    -- a reference to the new name after the list, which would point at the variable
    when (clash && not (null [() | (sp, OccVar Nothing v) <- occurrencesOf h, v == new, any (\site -> spanEnd (isSpan site) <= spanStart sp) ls])) (Left (NewNameReferenced hp new))
  forM_ (titleFormatVariables ws style) $ \(writer, whole, name) ->
    when (name `elem` [old, new]) (Left (TitleFormatVariable writer whole))
  forM_ (maybe [] runningHeadVariables style) $ \(whole, name, l, c) ->
    when (name `elem` [old, new]) (Left (RunningHeadVariable whole l c))
  -- a name written already that would point at the variable after the rename
  when clash $
    forM_ (variableOccurrences ws (Just (f, new)) (f, new)) $
      \l -> Left (NewNameReferenced (locPath l) new)
  pure [(l, new) | l <- edits]

-- ------------------------------------------------------------------ aliases of the lists

-- | Whether an item of a list is a name without an alias, or with the name as its alias.
unaliased :: Text -> ListedName -> Bool
unaliased n l = lnName l == n && lnAlias l == n

{- | An alias a position stands on (root ADR 0458): the path of the @import,
the original name, the alias, the items of the file that give the alias, and
the kinds of the definition of the original name (KindFn for a variable).
-}
data AliasSite = AliasSite
  { alPath :: !Text,
    alName :: !Text,
    alAlias :: !Text,
    alItems :: ![(ImportSite, ListedName)],
    alKinds :: ![Kind]
  }

-- | The items of the lists of a source with an alias apart from the original name.
aliasItems :: Source -> [(ImportSite, ListedName)]
aliasItems src = [(site, l) | site <- importSitesOf src, l <- importNames site, lnAlias l /= lnName l]

-- | The kinds of the definition an item of a list names: those the .emet gives it, or KindFn for a variable.
itemKinds :: Workspace -> ImportSite -> ListedName -> [Kind]
itemKinds ws site l
  | ".emet" `T.isSuffixOf` isPath site =
      nub
        [ exKind e
        | Just p <- [lastProgramOf ws],
          Right file <- [emetPath (isPath site)],
          e <- Map.findWithDefault [] file (programExports p),
          exName e == lnName l,
          exKind e `elem` [KindInline, KindBlock, KindFn]
        ]
  | otherwise = [KindFn]

{- | Whether an occurrence after an @import line refers to an item by its
alias: a call of a kind the item gives, or a variable of a variable file.
-}
refersBy :: Workspace -> Source -> Text -> (ImportSite, ListedName) -> (SrcSpan, Occurrence) -> Bool
refersBy ws src a (site, l) (sp, occ) =
  spanEnd (isSpan site) <= spanStart sp && case occ of
    OccVar Nothing v -> v == a && not (".emet" `T.isSuffixOf` isPath site) && v `notElem` setNamesOf src
    OccCommand True q -> q == a && KindInline `elem` itemKinds ws site l
    OccCommand False q -> q == a && KindBlock `elem` itemKinds ws site l
    OccFunction q -> q == a && KindFn `elem` itemKinds ws site l
    _ -> False

-- | The alias at an offset of a source: an alias in a list, or a reference by one.
aliasAt :: Workspace -> Source -> Int -> Maybe AliasSite
aliasAt ws src off = do
  o@(sp, occ) <- occurrenceAt src off
  a <- occurrenceAlias occ
  let items = [it | it@(_, l) <- aliasItems src, lnAlias l == a, case occ of OccAlias {} -> lnAliasSpan l == sp; _ -> refersBy ws src a it o]
  (site, l) <- listToMaybe items
  let all' = [it | it@(_, l') <- aliasItems src, lnAlias l' == a]
  pure (AliasSite (isPath site) (lnName l) a all' (nub (concatMap (uncurry (itemKinds ws)) all')))
  where
    occurrenceAlias = \case
      OccAlias _ _ a -> Just a
      OccVar Nothing v -> Just v
      OccCommand _ q -> Just q
      OccFunction q -> Just q
      _ -> Nothing

-- | The span of a name in an occurrence: the first place of the name in the text of the span.
nameLoc :: Source -> SrcSpan -> Text -> Location
nameLoc src sp n =
  let piece = BS.take (spanEnd sp - spanStart sp) (BS.drop (spanStart sp) (TE.encodeUtf8 (srcText src)))
      start = spanStart sp + BS.length (fst (BS.breakSubstring (TE.encodeUtf8 n) piece))
   in Location (srcPath src) start (start + BS.length (TE.encodeUtf8 n))

-- | The aliases of the items of an alias in its file, and the references by it there.
aliasPlaces :: Workspace -> Source -> AliasSite -> [Location]
aliasPlaces ws src al =
  nub $
    [loc src (lnAliasSpan l) | (_, l) <- alItems al]
      <> [nameLoc src sp (alAlias al) | o@(sp, _) <- occurrencesOf src, any (\it -> refersBy ws src (alAlias al) it o) (alItems al)]

-- | The definition of the original name of an alias: the declaration in the .emet, or the @set in the variable file.
originalDefinition :: Workspace -> Source -> AliasSite -> [Location]
originalDefinition ws src al
  | ".emet" `T.isSuffixOf` alPath al = [exportLocation e | Just p <- [lastProgramOf ws], Just e <- [listedExport p (alPath al) (alName al)]]
  | otherwise =
      nub
        [ loc t nsp
        | (site, _) <- alItems al,
          f <- maybe (either (const []) pure (normalizeRelative (T.unpack (isPath site)))) pure (importTarget ws src site),
          Just t <- [sourceOf ws f],
          (d, nsp) <- setSites (srcAst t),
          d == alName al
        ]

-- | Whether an occurrence of a source is an alias of a list of a .emet, or a call by one.
byAliasIn :: Source -> Occurrence -> Bool
byAliasIn s = \case
  OccAlias {} -> True
  OccCommand _ q -> aliased q
  OccFunction q -> aliased q
  _ -> False
  where
    aliased q = maybe False ((/= q) . snd) (Map.lookup q (emetListed s))

{- | Whether a name keeps the rules of the names of a kind (G02278): those
of the commands of .gm for the inline and the block commands, those of the
expressions for the functions of the expressions and the variables.
-}
fitsKind :: Text -> Kind -> Bool
fitsKind n kind = case (kind, T.uncons n) of
  (KindFn, Just (c, rest)) -> (letter c || c == '_') && T.all (\x -> letter x || isDigit x || x == '_') rest
  (_, Just (c, rest)) -> isAsciiLower c && T.all (\x -> isAsciiLower x || isDigit x || x == '-') rest
  (_, Nothing) -> False
  where
    letter x = isAsciiLower x || isAsciiUpper x

{- | Renames an alias of a list of an @import (root ADR 0458), from the
alias in the list or from a reference by it: the aliases of the items
that give it and the references by it, in that file alone. The checks of
the rename of a variable of @set (root ADR 0454) fall on the new alias:
its form, a reserved word, the clashes in the file (with the commands of
the language, which the alias would override or not reach, and of the
plugins), the running heads (on the old alias too) and a syntax error.
NotAnAlias when the position is neither, for the other renames.
-}
resolveAliasTarget :: Workspace -> Maybe Text -> Source -> Int -> Either RenameError RenameTarget
resolveAliasTarget ws style src off = do
  (sp, _) <- maybe (Left NotAnAlias) Right (occurrenceAt src off)
  al <- maybe (Left NotAnAlias) Right (aliasAt ws src off)
  let name = alAlias al
  pure (RenameTarget (nameLoc src sp name) name (renameAliasSite ws style src al))

renameAliasSite :: Workspace -> Maybe Text -> Source -> AliasSite -> Text -> Either RenameError [(Location, Text)]
renameAliasSite ws style src al new = do
  let path = srcPath src
  let old = alAlias al
      kinds = alKinds al
      clash = new /= old
      plugins = maybe [] evPluginCommands (wsEvaluated ws)
      afterImports sp = any (\(site, _) -> spanEnd (isSpan site) <= spanStart sp) (alItems al)
  when (hasErrors (snd (parseWith (sourceSyntax ws) (FileId 0) (srcText src)))) (Left (VariableSyntax path))
  when (new `elem` reservedVariableNames) (Left (ReservedVariable new))
  unless (all (fitsKind new) (if null kinds then [KindFn] else kinds)) (Left (InvalidAlias new))
  when clash $ do
    when (new `elem` [lnAlias l | site <- importSitesOf src, l <- importNames site]) (Left (ListedTaken path new))
    when (KindFn `elem` kinds && new `elem` setNamesOf src) (Left (VariableTaken path new))
    when (KindFn `elem` kinds && new `elem` builtinExpressionNames) (Left (BuiltinTaken new))
    when (KindInline `elem` kinds && new `elem` (builtinInlineCommands <> plugins)) (Left (AliasTaken new))
    when (KindBlock `elem` kinds && new `elem` (builtinBlockCommands <> plugins)) (Left (AliasTaken new))
    -- a name written already after the lists, which the new alias would reach
    forM_ (occurrencesOf src) $ \(sp, occ) -> case occ of
      OccVar Nothing v | v == new, afterImports sp -> Left (NewNameReferenced path new)
      OccCommand _ q | q == new, afterImports sp -> Left (NewNameReferenced path new)
      OccFunction q | q == new, afterImports sp -> Left (NewNameReferenced path new)
      _ -> pure ()
  forM_ (titleFormatVariables ws style) $ \(writer, whole, name) ->
    when (name `elem` [old, new]) (Left (TitleFormatVariable writer whole))
  forM_ (maybe [] runningHeadVariables style) $ \(whole, name, l, c) ->
    when (name `elem` [old, new]) (Left (RunningHeadVariable whole l c))
  pure [(l, new) | l <- aliasPlaces ws src al]
