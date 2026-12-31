{- | The context, the state and the diagnostics of the evaluation of a
file (golem-eval ADR 0002, root ADR 0497): the types and the helpers the
other modules of the evaluation share.
-}
module Golem.Eval.File.Context
  ( EvalContext (..),
    StyleTargetKind (..),
    VarImports (..),
    ImportExports (..),
    Asset (..),
    TableAsset (..),
    PluginHook (..),
    PluginCommand (..),
    PluginBlockCommand (..),
    noPlugins,
    Usage (..),
    EvalResult (..),
    builtinInlineCommands,
    Space (..),
    Overrides (..),
    noOverrides,
    callsBuiltin,
    kentenShapes,
    importedVars,
    St (..),
    BodyScope (..),
    withBodyScope,
    bodyValues,
    withBodyValues,
    M,
    report,
    err,
    loadFailure,
    unloadedCall,
    unknownName,
    attributeCommands,
    reservedNames,
    withFileStyles,
    env,
    block,
  )
where

import Control.DeepSeq (NFData)
import Control.Monad (unless, when)
import Control.Monad.State.Strict
import Data.ByteString (ByteString)
import Data.Int (Int64)
import Data.Map.Strict (Map)
import Data.Map.Strict qualified as Map
import Data.Maybe (isNothing, listToMaybe)
import Data.Set (Set)
import Data.Set qualified as Set
import Data.Text (Text)
import GHC.Generics (Generic)
import Golem.Doc.Drawing (ResolvedDrawing)
import Golem.Doc.IR
import Golem.Eval.Builtin
import Golem.Eval.Expr
import Golem.Eval.Functions
import Golem.Eval.RegexStyle (RegexCandidate)
import Golem.Eval.Value
import Golem.Math.Syntax qualified as MS
import Golem.Parser.AST qualified as A
import Golem.Parser.SourceSettings
import Golem.Project.Imports (ImportSite (..))
import Golem.Project.Paths (PathError (..))
import Golem.Project.Style.Local (LocalStyles (..), noLocalStyles, withLocalStyles)
import Golem.Project.Style.Read (kentenShapeNames)
import Golem.Project.Style.Resolve (paraLineBreaks)
import Golem.Project.Style.Types
  ( LineBreaks (..),
    PathDef,
    Style,
  )
import Golem.Syntax

-- | The call of one plugin command.
newtype PluginCommand = PluginCommand
  { -- | the output and the plugin's own diagnostics, or errors
    pcCall :: [PluginArg] -> [[Inline]] -> SrcSpan -> Either [Diagnostic] ([Inline], [Diagnostic])
  }

{- | The call of one block command of a plugin (docs/adr/0122): the
arguments, the body evaluated, and where it is called.
-}
newtype PluginBlockCommand = PluginBlockCommand
  { -- | the blocks and the plugin's own diagnostics, or errors
    pbCall :: [PluginArg] -> [Block] -> SrcSpan -> Either [Diagnostic] ([Block], Map Text ByteString, [Diagnostic])
  }

{- | Plugin commands and filters, provided by golem-plugin. The keys tell an
override of a built-in command from a command of its own (docs/adr ADR 0027).
-}
data PluginHook = PluginHook
  { phOverrides :: !(Map BuiltinInline PluginCommand),
    phCommands :: !(Map PluginCommandName PluginCommand),
    -- | the block commands of the plugins, by name (docs/adr/0122)
    phBlocks :: !(Map Text PluginBlockCommand),
    -- | the overrides of built-in block commands that block-overrides declares (root ADR 0453)
    phBlockOverrides :: !(Map OverridableBlock PluginBlockCommand),
    -- | the channels the plugins declare (golem-doc ADR 0007)
    phChannels :: !(Map Text ChannelDecl),
    {- | the filters of [[filters]] over the document of a file, given the
    handler of @Inline.call@ (root ADR 0608): the document, the
    diagnostics and the handler after the calls of the filters
    -} phApplyFilters :: CommandHandler -> FilePath -> Document -> Either [Diagnostic] (Document, [Diagnostic], CommandHandler),
    -- | the names of the context of the book the plugins ask for, in order (docs/adr/0121)
    phContextNames :: ![Text],
    -- | the plugins failed to load or to pass the checks: a name one might have given is G02282 (root ADR 0461)
    phFailed :: !Bool
  }

noPlugins :: PluginHook
noPlugins = PluginHook Map.empty Map.empty Map.empty Map.empty Map.empty (\h _ d -> Right (d, [], h)) [] False

data EvalContext = EvalContext
  { ctxFile :: !FileId,
    ctxPath :: !FilePath,
    ctxProfile :: !Profile,
    ctxMeta :: !(Map Text Value),
    -- | the namespace vars, the values of [vars] of manifest.toml (docs/adr/0185)
    ctxVars :: !(Map Text Value),
    -- | the variables the @import lines of variable files give (root ADR 0455)
    ctxImports :: !VarImports,
    ctxSwatches :: !(Set Text),
    -- | the character styles, built-in ones included (docs/adr ADR 0005)
    ctxCharStyles :: !(Set Text),
    -- | the paragraph styles and whether they keep their lines (docs/adr ADR 0005)
    ctxParaStyles :: !(Map Text LineBreaks),
    ctxDefaultKenten :: !Text,
    ctxCiteKeys :: !(Set Text),
    -- | the files @figure, @table and @listing refer to; a path not in it is missing
    ctxAssets :: !(Map FilePath Asset),
    ctxPlugins :: !PluginHook,
    -- | how the file is read (docs/adr ADR 0013)
    ctxSource :: !SourceSettings,
    -- | style.toml as read, which the @style-def of a file is laid over (docs/adr ADR 0014)
    ctxStyle :: !Style,
    -- | the styles of the @style-def of the file, for the keys of @style (root ADR 0467)
    ctxLocalStyles :: !LocalStyles,
    -- | the functions of the .emet of the project (docs/adr/0162)
    ctxFunctions :: !FunctionTable,
    {- | whether built-in math and tikz syntax are enabled (root ADR 0703)
    | Bundled command entry points (root ADR 0570).
    -} ctxBuiltinImport :: !(Maybe (SrcSpan -> M ImportExports -> (ImportExports -> M ()) -> M ())),
    ctxBuiltinTable :: !(Maybe (SrcSpan -> M TableAsset -> M [Block])),
    ctxBuiltinSet :: !(Maybe (SrcSpan -> M () -> M ())),
    ctxBuiltinBody :: !(Maybe (SrcSpan -> Maybe Text -> (Maybe Text -> M [Block]) -> M [Block])),
    ctxBuiltinFrameValue :: !(Maybe (SrcSpan -> Text -> M (Maybe [Block]) -> M [Block])),
    ctxBuiltinPrintings :: !(Maybe (SrcSpan -> [[Inline]] -> Maybe [[Inline]] -> M [Block])),
    ctxBuiltinNote :: !(Maybe (SrcSpan -> M () -> M ())),
    ctxBuiltinNoteRef :: !(Maybe (SrcSpan -> M [Inline] -> M [Inline])),
    ctxBuiltinStyle :: !(Maybe (SrcSpan -> StyleTargetKind -> (StyleTargetKind -> M [Block]) -> M [Block]))
  }

-- | The dispatch kind of a built-in @\@style@ body (root ADR 0739).
data StyleTargetKind
  = StyleEmptyLine
  | StyleEmptyBody
  | StyleTableTarget
  | StylePathTarget
  | StyleMixedTarget
  | StyleCommandTarget
  | StyleParagraphTarget
  deriving stock (Eq, Show)

{- | The variables the @import lines of variable files give (root ADR
0455). The evaluation of a project resolves each line through the import
graph and gives the variables the file it points at exports, by the path
as the line writes it; the evaluation of a file outside a project does not
resolve them, and an @import of a variable file is then as one of a .emet
that could not be loaded.
-}
data VarImports = ResolvedImports !(Map Text (Map Text Value)) | UnresolvedImports

-- | The effective exports of an import, including the state needed for recovery.
data ImportExports
  = FromEmet !FunctionNamespace
  | FromVars !(Map Text Value)
  | Unchecked !Unloaded
  | UnresolvedVars

-- | The variables an @import of a path gives; Nothing when the evaluation does not resolve the imports.
importedVars :: EvalContext -> Text -> Maybe (Map Text Value)
importedVars ctx path = case ctxImports ctx of
  ResolvedImports m -> Just (Map.findWithDefault Map.empty path m)
  UnresolvedImports -> Nothing

-- | A file referenced by @figure, @table or @listing (golem-eval ADR 0003).
data Asset
  = -- | read as text, for a table or a listing, with the file it was read from (golem-eval ADR 0004)
    AssetText !FileId !Text
  | {- | a table file that failed the reading stage, whose diagnostics were
    reported when it was read: no table is made of it, and a listing reads
    the text as before (golem-eval ADR 0004)
    -}
    AssetTableUnreadable !FileId !Text
  | {- | a table file larger than 'tableMaxBytes', by its size in bytes, not
    read for the table (G02088, docs/adr ADR 0043); the text when a listing
    also reads it
    -}
    AssetTableTooLarge !Integer !(Maybe Text)
  | -- | present, and not read
    AssetPresent
  | -- | a path that cannot be used: absolute, a URL, outside the root, or missing
    AssetInvalid !PathError
  deriving stock (Eq, Show, Generic)
  deriving anyclass (NFData)

-- | A table read by a bundled command (root ADR 0570).
data TableAsset = TableParsed !Table | TableAbsent | TableRejectedAsset
  deriving stock (Eq, Show)

data Usage = Usage
  { usageDefined :: ![(Text, SrcSpan)],
    usageReferenced :: !(Set Text),
    usageNamespaceRefs :: !(Map Text (Set Text)),
    usageImports :: ![(Text, FilePath, SrcSpan)],
    -- | each item an @import lists: its alias, its original name, its path and the span of its alias (root ADR 0451, root ADR 0458)
    usageListed :: ![(Text, Text, FilePath, SrcSpan)],
    -- | the listed names the file uses without a namespace (root ADR 0451)
    usageListedRefs :: !(Set Text),
    -- | where the file overrides the built-in commands, for the tools (root ADR 0471)
    usageOverrides :: !Overrides
  }
  deriving stock (Eq, Show, Generic)
  deriving anyclass (NFData)

data EvalResult = EvalResult
  { erDocument :: !Document,
    erExports :: !(Map Text Value),
    erUsage :: !Usage,
    erDiagnostics :: ![Diagnostic],
    -- | the settings that applied to the file (docs/adr ADR 0013)
    erSource :: !SourceSettings,
    -- | the styles the file defines (docs/adr ADR 0014)
    erStyles :: !LocalStyles,
    -- | the line of each @number by the span of the block it numbers (G04007, golem-syntax ADR 0002)
    erNumberSites :: !(Map SrcSpan SrcSpan),
    -- | the images plugins made for the figures of the file, by their source (docs/adr/0123)
    erImages :: !(Map Text ByteString),
    erDrawings :: !(Map Text ResolvedDrawing),
    {- | the table of the shapes of the manuscript of the file (root ADR
    0525): each path of @path, of a plugin and of Emet by its number, its
    coordinates in sp, its x-from and the name of its line style; the
    PDF reads it, the semantic IR keeps the number alone
    -} erPaths :: !(Map Int PathDef),
    -- | the matches of the regex styles of each paragraph matched, in the order of the document (root ADR 0661)
    erRegexMatches :: ![[RegexCandidate]]
  }
  deriving stock (Generic)
  deriving anyclass (NFData)

{- | Where a file overrides the built-in commands (root ADR 0471), for the
stages before the evaluation and the tools: the names the plugins
override, in every file of the book, and the names the @import lines of
names list, each from the end of its line on, in the spaces of use the
source gives the name in.
-}
data Overrides = Overrides
  { ovPlugins :: !(Set (Space, Text)),
    ovListed :: ![(Space, Text, Int)]
  }
  deriving stock (Eq, Show, Generic)
  deriving anyclass (NFData)

noOverrides :: Overrides
noOverrides = Overrides Set.empty []

{- | Whether a command of a name at a position (an offset of the file)
calls the built-in command (root ADR 0471).
-}
callsBuiltin :: Overrides -> Space -> Text -> Int -> Bool
callsBuiltin _ InlineSpace n _ | n `elem` map builtinName fixedInlineCommands = True
callsBuiltin (Overrides plugins listed) s n pos = not (Set.member (s, n) plugins || or [True | (s', n', from) <- listed, s' == s, n' == n, from <= pos])

data St = St
  { stVars :: !(Map Text Value),
    stNamespaces :: !(Map Text (Map Text Value)),
    -- | the namespaces of the .emet the file imports (docs/adr/0162)
    stFunctions :: !(Map Text FunctionRef),
    stDefined :: ![(Text, SrcSpan)],
    stRefs :: !(Set Text),
    stNsRefs :: !(Map Text (Set Text)),
    stImports :: ![(Text, FilePath, SrcSpan)],
    stNote :: !Int,
    stSidenote :: !Int,
    -- | the number of the last endnote of the file (root ADR 0412)
    stEndnote :: !Int,
    stDiags :: ![Diagnostic],
    -- | the line of each @number by the span of its block (G04007)
    stNumberSites :: !(Map SrcSpan SrcSpan),
    -- | the images of the figures of plugins that passed the checks (docs/adr/0123)
    stImages :: !(Map Text ByteString),
    -- | each [note name] in order: its span and its name (docs/adr/0263)
    stNoteRefs :: ![(SrcSpan, Text)],
    -- | each @note in order: its name, its span and its body, Nothing for one of a name already defined (docs/adr/0263)
    stNoteDefs :: ![(Text, SrcSpan, [Block])],
    -- | each [endnote name] and each @endnote, as those of the notes (root ADR 0412)
    stEndnoteRefs :: ![(SrcSpan, Text)],
    stEndnoteDefs :: ![(Text, SrcSpan, [Block])],
    -- | the argument span and exact count of each @blank-line (Golem ADR 0345)
    stBlankCounts :: !(Map SrcSpan (SrcSpan, Integer)),
    -- | the @import lines of the file and the names it @set, for the clashes of listed names (root ADR 0451)
    stFileImports :: ![ImportSite],
    stSetNames :: !(Set Text),
    -- | the functions listed by @import, by their space of use and name; Unloaded with why for one the evaluation cannot call (root ADR 0461)
    stListedFns :: !(Map (Space, Text) FunctionRef),
    -- | the variables listed by @import
    stListedVars :: !(Map Text Value),
    stListedSites :: ![(Text, Text, FilePath, SrcSpan)],
    stListedRefs :: !(Set Text),
    -- | the names listed by, and the namespaces of, the @import lines of variable files the evaluation does not resolve (root ADR 0455)
    stUnresolvedVars :: !(Set Text),
    stUnresolvedNamespaces :: !(Set Text),
    stBodyScopes :: ![BodyScope],
    -- | the table of the shapes of the file so far: each path by its number, from 1 (root ADR 0525)
    stPaths :: !(Map Int PathDef),
    -- | Positional-count diagnostics already made by the static pass, by call.
    stStaticArityErrors :: !(Map SrcSpan [Diagnostic]),
    -- | The budget of the bundled call currently evaluating an Emet body.
    stBuiltinFuel :: !(Maybe Int64),
    stDrawings :: !(Map Text ResolvedDrawing),
    -- | the language of the innermost [lang] or @lang around the inline being evaluated; Nothing is the book's (root ADR 0631)
    stSpanLanguage :: !(Maybe Text),
    -- | the number of [q] around the inline being evaluated (root ADR 0631)
    stQuoteDepth :: !Int,
    -- | the span of the command at the top of a table cell being evaluated, where [br], [join-left] and [join-up] are written (root ADR 0636)
    stCellCommand :: !(Maybe SrcSpan),
    -- | the macros of [math.macros], read once for the file (root ADR 0703)
    stBookMathMacros :: !(Map Text MS.Macro),
    -- | the formulas of the file so far, the last first, each at its place (root ADR 0884)
    stFormulas :: ![(SrcSpan, Text)],
    -- | the @style of the source that made a theorem paragraph, by the span of the paragraph (root ADR 0783)
    stStyleOwners :: !(Map SrcSpan SrcSpan)
  }

-- | A body accepted by one command, before its callback is entered (root ADR 0473).
data BodyScope = BodyScope
  { scopeCommand :: !SrcSpan,
    scopeFence :: !(Maybe SrcSpan),
    scopeInput :: ![A.Located A.Block],
    scopeResult :: !(Maybe (Maybe [Block]))
  }

withBodyScope :: SrcSpan -> Maybe SrcSpan -> Bool -> [A.Located A.Block] -> M [Block] -> M [Block]
withBodyScope site fence canOmit input action = do
  errors <- gets (length . filter ((== Error) . diagSeverity) . stDiags)
  modify' (\st -> st {stBodyScopes = BodyScope site fence input Nothing : stBodyScopes st})
  out <- action
  current <- gets (listToMaybe . stBodyScopes)
  ds <- gets stDiags
  case (fence, current) of
    (Just fsp, Just scope)
      | canOmit,
        length input == 1,
        Just (Just [_]) <- scopeResult scope,
        length (filter ((== Error) . diagSeverity) ds) == errors -> do
          let opening = mkSpan (spanFile fsp) (spanStart fsp) (spanStart fsp + 3)
          unless (any (\d -> diagCode d == DiagnosticCode "G01031" && diagSpan d == opening) ds) $
            report (diagnostic "G01031" Info opening "::: で囲まなくても、直後の一つのブロックは本体になります")
    _ -> pure ()
  modify' (\st -> st {stBodyScopes = drop 1 (stBodyScopes st)})
  pure out

-- | Evaluate a bound body once, check its cardinality, then call its consumer.
bodyValues :: [A.Located A.Block] -> M [Block] -> ([Block] -> M [Block]) -> M [Block]
bodyValues = withBodyValues []

-- | Read a body once, then interpret it if it meets the delimiter rules.
withBodyValues :: a -> [A.Located A.Block] -> M [Block] -> ([Block] -> M a) -> M a
withBodyValues rejected input evaluate consume =
  gets (listToMaybe . stBodyScopes) >>= \case
    Just scope | scopeInput scope == input -> do
      result <- case scopeResult scope of
        Just cached -> pure cached
        Nothing -> do
          bs <- evaluate
          let tooMany = isNothing (scopeFence scope) && (length input > 1 || length bs > 1)
              site = case input of
                [] -> scopeCommand scope
                first : rest -> foldl (\a b -> mkSpan (spanFile a) (min (spanStart a) (spanStart b)) (max (spanEnd a) (spanEnd b))) (A.locSpan first) (map A.locSpan rest)
          when tooMany $ err "G02290" site "複数のブロックを本体にするには ::: で囲みます"
          let cached = if tooMany then Nothing else Just bs
          modify' (\st -> st {stBodyScopes = case stBodyScopes st of current : rest -> current {scopeResult = Just cached} : rest; [] -> []})
          pure cached
      maybe (pure rejected) consume result
    _ -> evaluate >>= consume

-- | Where .gm uses a name: an inline command, a block command, or an expression (root ADR 0451).
data Space = InlineSpace | BlockSpace | ExprSpace
  deriving stock (Eq, Ord, Show, Generic)
  deriving anyclass (NFData)

type M = State St

-- | A diagnostic of the file.
report :: Diagnostic -> M ()
report d = modify' (\s -> s {stDiags = stDiags s <> [d]})

err :: Text -> SrcSpan -> Text -> M ()
err code sp msg = report (diagnostic code Error sp msg)

{- | Why the evaluation cannot call a name of a .emet it has not loaded
(root ADR 0461): the evaluation of a file without manifest resolves no
@import; otherwise the .emet could not be loaded or checked.
-}
loadFailure :: EvalContext -> Unloaded
loadFailure ctx = case ctxImports ctx of
  UnresolvedImports -> NoManifest
  ResolvedImports _ -> EmetErrors

{- | A call of a name the evaluation cannot call, by the name it is written
with: G02279, G02280 or G02281 (root ADR 0461); it puts out nothing.
-}
unloadedCall :: Unloaded -> SrcSpan -> Text -> M [a]
unloadedCall why sp shown = report (unloadedDiagnostic why sp shown) >> pure []

{- | A name no command has where a plugin might have given one: G02282 at
its span after the plugins failed to load or to pass the checks, the
diagnostic otherwise (root ADR 0461).
-}
unknownName :: EvalContext -> Text -> Diagnostic -> M ()
unknownName ctx shown d
  | phFailed (ctxPlugins ctx) = err "G02282" (diagSpan d) ("プラグインの誤りのため、この名前のコマンドがあるかを決められません: " <> shown)
  | otherwise = report d

builtinInlineCommands :: [Text]
builtinInlineCommands = map builtinName allBuiltins

attributeCommands :: [Text]
attributeCommands = ["label", "toc-title", "number", "nonumber", "notoc", "style", "caption", "lang", "column-widths", "math", "unconverted"]

-- | The shapes of kenten (golem-driver ADR 0019); an unknown one is G02039.
kentenShapes :: [Text]
kentenShapes = kentenShapeNames

reservedNames :: [Text]
reservedNames = ["doc", "meta", "vars", "true", "false", "nil"]

{- | The context with the styles of the file over those of style.toml
(docs/adr ADR 0014): its character styles added, and whether each
paragraph style keeps its lines resolved again, as an override may change
the styles based on it.
-}
withFileStyles :: LocalStyles -> EvalContext -> EvalContext
withFileStyles local ctx
  | local == noLocalStyles = ctx {ctxLocalStyles = local}
  | otherwise =
      ctx
        { ctxLocalStyles = local,
          ctxCharStyles = Set.union (Map.keysSet (lsCharStyles local)) (ctxCharStyles ctx),
          ctxParaStyles = Map.union (paraLineBreaks (withLocalStyles (ctxStyle ctx) local)) (ctxParaStyles ctx)
        }

env :: M Env
env = gets (\s -> Env (Map.union (stVars s) (stListedVars s)) (stNamespaces s) (stFunctions s) (Map.fromList [(n, r) | ((ExprSpace, n), r) <- Map.toList (stListedFns s)]) (stUnresolvedVars s) (stUnresolvedNamespaces s))

block :: SrcSpan -> BlockBody -> Block
block sp = Block sp Nothing Nothing
