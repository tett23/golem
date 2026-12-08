{- | Functions written in .emet (docs/adr/0160): loading a program of
modules, calling its functions with the handlers of their requirements
(docs/adr/0161), and formatting a file.
-}
module Golem.Emet
  ( Program (prGlobals, prFiles),
    SourceProblem (..),
    evaluateExpression,
    sessionPath,
    loadProgram,
    callFunction,
    callFunctionCountedWithLimit,
    callFunctionWarned,
    callFunctionFiltered,
    Calls (..),
    programOthers,
    programModules,
    programModInfos,
    programBuiltins,
    localTypes,
    localTypeKeys,
    ModInfo (..),
    FunInfo (..),
    TypeDef (..),
    ConInfo (..),
    showScheme,
    Handlers (..),
    BookSettings (..),
    defaultBookSettings,
    runBundled,
    BundledSources (..),
    productBundledSources,
    BundledProgram,
    checkBundledSources,
    bundledProgram,
    bundledEntryFor,
    runBundledWithLimit,
    runBundledInlinesWithLimit,
    runBundledBodyWithLimit,
    noHandlers,
    fileHandlers,
    Req (..),
    showReq,
    programRequirements,
    Result (..),
    stepLimit,
    depthLimit,
    parseModule,
    readEmet,
    formatEmet,
    programExports,
    Export (..),
    ExportArg (..),
    Kind (..),
    kindWord,
    tInlines,
    tBlocks,
    showTy,
  )
where

import Control.Monad (foldM, when)
import Data.ByteString (ByteString)
import Data.ByteString qualified as BS
import Data.Int (Int64)
import Data.List (intercalate)
import Data.Map.Strict (Map)
import Data.Map.Strict qualified as Map
import Data.Set (Set)
import Data.Set qualified as Set
import Data.Text (Text)
import Data.Text qualified as T
import Golem.Doc.IR (Block (..), BlockBody (..), Document (..), Inline)
import Golem.Doc.Validate (validateDocument, validateInlines)
import Golem.Emet.Builtins (builtinSources, bundledCommandsSource, bundledHostSource, divInfo, hiddenConstructors)
import Golem.Emet.Check
import Golem.Emet.Eval
import Golem.Emet.Fmt (formatEmet)
import Golem.Emet.Host
import Golem.Emet.IR qualified as IR
import Golem.Emet.Parse (parseModule, readEmet)
import Golem.Emet.Path (normalizePath)
import Golem.Emet.Syntax
import Golem.Emet.Types (Req (..), Row (..), Scheme (..), Ty (..), showReq, showScheme, showTy)
import Golem.Eval.Value (Value (VString, VSymbol))
import Golem.Syntax

-- | Why a file could not be read: it is missing, or it resolves outside the root.
data SourceProblem = MissingFile | OutsideRoot
  deriving stock (Eq, Show)

-- | The checked modules of a project, ready to call.
data Program = Program
  { prGlobals :: !Globals,
    prFiles :: !(Map FilePath FileId),
    -- | the functions .gm uses, by the paths of their modules (docs/adr/0162)
    prExports :: !(Map FilePath [Export]),
    -- | the functions the expression context cannot call, by the paths of their modules, with why
    prOthers :: !(Map FilePath (Map Name Text)),
    -- | the modules of the files: their ids, texts and syntax, for lint and the LSP (docs/adr/0162)
    prModules :: !(Map FilePath (FileId, Text, Module)),
    -- | what each module of a file defines, and the built-in modules by their names
    prModInfos :: !(Map FilePath ModInfo),
    prBuiltinMods :: !(Map Name ModInfo),
    -- | the requirements the signatures write, each at its place (docs/adr/0161)
    prRequirements :: ![(Req, SrcSpan)]
  }

{- | The requirements the signatures of the program write, top-level and
of where, each where it is written, in the order of the files and of the
text: @file@, what manifest.toml must allow (E05104, docs/adr/0161), and
@setting@, for which the LSP watches style.toml (root ADR 0614).
-}
programRequirements :: Program -> [(Req, SrcSpan)]
programRequirements = prRequirements

-- | The functions .gm uses, by the paths of the modules (docs/adr/0162).
programExports :: Program -> Map FilePath [Export]
programExports = prExports

-- | The modules of the files of the program: their ids, texts and syntax.
programModules :: Program -> Map FilePath (FileId, Text, Module)
programModules = prModules

-- | What each module of a file defines.
programModInfos :: Program -> Map FilePath ModInfo
programModInfos = prModInfos

-- | The built-in modules by their names.
programBuiltins :: Program -> Map Name ModInfo
programBuiltins = prBuiltinMods

{- | The types of the local names of a file of the program, each with the
range of the name where it is bound or named, as @name :: type@
(docs/adr/0170). The file is checked again with the types kept, against
the modules it imports as the program has them: the check of the program
keeps none, so golem build and golem check pay nothing for them.
-}
localTypes :: Program -> FilePath -> [(Int, Int, Text)]
localTypes = moduleLocals checkModuleLocals

-- | The nominal type keys at local names after solving their types (root ADR 0554).
localTypeKeys :: Program -> FilePath -> [(Int, Int, [Text])]
localTypeKeys = moduleLocals checkModuleLocalTypeKeys

moduleLocals :: (Scope -> FileId -> FilePath -> Text -> Module -> [(Loc, a)]) -> Program -> FilePath -> [(Int, Int, a)]
moduleLocals check p path = case Map.lookup path (prModules p) of
  Nothing -> []
  Just (fid, src, m@(Module decls)) ->
    let imports = [(l, mi) | DImport _ (ImportPath raw) l <- decls, Right target <- [normalizePath (T.unpack raw)], Just mi <- [Map.lookup target (prModInfos p)]]
        scope = Scope imports (prBuiltinMods p) (Map.fromList [("div", fst divInfo)]) False (preImported path)
     in [(locStart l, locEnd l, t) | (l, t) <- check scope fid path src m]

{- | The functions of each module that the expression context of .gm
cannot call, with why: those that are not @pub fn@ (docs/adr/0162).
-}
programOthers :: Program -> Map FilePath (Map Name Text)
programOthers = prOthers

-- | The built-in modules, checked once.
builtins :: ([Diagnostic], Map Name ModInfo, Globals)
builtins = foldl' step ([], Map.empty, Map.fromList [snd divInfo]) builtinSources
  where
    step (ds, mods, globals) (name, path, src) = case parseModule builtinFile src of
      Left es -> (ds <> es, mods, globals)
      Right m ->
        -- the built-in sources see one another without import (root ADR 0616)
        let scope = Scope [] mods (Map.fromList [("div", fst divInfo)]) False allGolem
            (es, mi, defs) = checkModule True scope builtinFile path src m
            hidden = [c | (mn, c) <- hiddenConstructors, mn == name]
            mi' = mi {miCons = Map.mapWithKey (\c ci -> if c `elem` hidden then ci {ciPub = False} else ci) (miCons mi)}
         in (ds <> es, Map.insert name mi' mods, Map.union globals (Map.fromList defs))
    builtinFile = FileId (-1)

{- | The two sources of the bundled commands: the signatures of the
driver operations (Host) and the entries (Commands).
-}
data BundledSources = BundledSources
  { bundledHost :: !Text,
    bundledCommands :: !Text
  }

-- | The sources Golem ships, constants of this build (root ADR 0611).
productBundledSources :: BundledSources
productBundledSources = BundledSources bundledHostSource bundledCommandsSource

-- | The checked bundled commands, or the errors of their check.
type BundledProgram = Either [Diagnostic] (ModInfo, Globals)

{- | The source and the globals of bundled commands are separate from a
project's Emet modules. Neither scope can resolve the other's names
or acquire its handlers by invoking a value from that scope. The sources
are an argument, and the product passes its constants (root ADR 0611):
no file of a project reaches the check.
-}
checkBundledSources :: BundledSources -> BundledProgram
checkBundledSources sources = do
  let (preludeDiags, prelude, globals) = builtins
      fid = FileId (-1)
      compile prims mods path src = do
        m <- parseModule fid src
        let scope = Scope [] mods (Map.singleton "div" (fst divInfo)) True Set.empty
            (diags, info, defs) = checkModule prims scope fid path src m
        if any isError diags then Left diags else Right (info, Map.fromList defs)
  when (any isError preludeDiags) (Left preludeDiags)
  (host, hostDefs) <- compile True prelude "<bundled>/Host.emet" (bundledHost sources)
  (commands, commandDefs) <- compile False (Map.insert "Host" host prelude) "<bundled>/Commands.emet" (bundledCommands sources)
  pure (commands, Map.unions [globals, hostDefs, commandDefs])

-- | The bundled commands of this build, checked once.
bundledProgram :: BundledProgram
bundledProgram = checkBundledSources productBundledSources

{- | The entry of an action in a checked program, for a call of a kind
(inline or block), or why it cannot be called (root ADR 0611): E06130
for sources that do not pass their check, E06131 for no function of the
entry's name, E06134 for an entry that returns the other kind.
-}
bundledEntryFor :: BundledProgram -> BundledAction -> Kind -> SrcSpan -> Either Diagnostic (ModInfo, Globals, FunInfo)
bundledEntryFor program action kind at = case program of
  Left diags -> Left (invalidSources at name diags)
  Right (info, globals) -> case Map.lookup name (miFuns info) of
    Nothing -> Left (missingEntry at name)
    Just entry
      | entryKind (fiScheme entry) /= Just kind -> Left (wrongKind at name kind)
      | otherwise -> Right (info, globals, entry)
  where
    name = fst (bundledEntry action Nothing)

-- | Whether a function returns inlines or blocks, after all its arguments.
entryKind :: Scheme -> Maybe Kind
entryKind (Scheme _ _ ty) = case result ty of
  t
    | t == tInlines -> Just KindInline
    | t == tBlocks -> Just KindBlock
    | otherwise -> Nothing
  where
    result (TF _ _ next) = result next
    result t = t

bundledEntry :: BundledAction -> Maybe Text -> (Name, [HostValue])
bundledEntry action language =
  case action of
    CollectImport -> withRef "collectImport" ImportSiteReference
    BindImport -> withRef "bindImport" ImportSiteReference
    BuildTable -> withRef "table" TableSourceReference
    BuildContents -> ("contents", [])
    SetVariable -> withRef "setVariable" VariableReference
    BuildBody -> ("body", [HostOpaque BodyReference, HostData (taggedMaybe (RPrim . VString) language)])
    BuildFrameValue -> withRef "frame" FrameReference
    BuildPrintings -> withRef "printings" PrintingReference
    DefineNote -> withRef "defineNote" NoteReference
    ReferenceNote -> withRef "referenceNote" NoteReference
  where
    withRef name ref = (name, [HostOpaque ref])

taggedMaybe :: (a -> Result) -> Maybe a -> Result
taggedMaybe encode = maybe (RCon "Nothing" []) (\value -> RCon "Just" [encode value])

entryRequirements :: Scheme -> Set Req
entryRequirements (Scheme _ (Row lead _) ty) = Set.union lead (arrows ty)
  where
    arrows (TF _ (Row reqs _) next) = Set.union reqs (arrows next)
    arrows _ = Set.empty

{- | Every entry has its own handler, so availability depends on both the
stage and the operations exposed by that entry.
-}
permits :: BundledAction -> BundledPhase -> Req -> Bool
permits _ _ ReqFile {} = False
permits _ _ ReqCommand = False
permits _ _ ReqSetting {} = False
permits action phase (ReqHost effect) =
  case action of
    CollectImport -> phase == CollectDependencies && effect == ImportDeclarationEffect
    BindImport -> duringEvaluation [ImportBindingEffect]
    BuildTable -> duringEvaluation [AssetEffect, DiagnosticsEffect]
    BuildContents -> False
    SetVariable -> duringEvaluation [BindingsEffect]
    BuildBody -> duringEvaluation [BodyEffect]
    BuildFrameValue -> duringEvaluation [BindingsEffect]
    BuildPrintings -> duringEvaluation [ContextEffect]
    DefineNote -> duringEvaluation [NotesEffect]
    ReferenceNote -> duringEvaluation [NotesEffect]
  where
    duringEvaluation effects = phase == EvaluateManuscript && effect `elem` effects

type BundledResult state a = (Either Diagnostic a, state, [Diagnostic], Int64)

runBundled :: BundledAction -> BundledPhase -> BundledHandler state -> SrcSpan -> state -> (Either Diagnostic [Block], state, [Diagnostic])
runBundled action phase handler at initial =
  withoutCost (runBundledWithLimit stepLimit action phase handler at initial)

runBundledWithLimit :: Int64 -> BundledAction -> BundledPhase -> BundledHandler state -> SrcSpan -> state -> BundledResult state [Block]
runBundledWithLimit limit action =
  runBundledEntry (checkedBlocks action) KindBlock limit action Nothing

runBundledBodyWithLimit :: Int64 -> BundledHandler state -> SrcSpan -> Maybe Text -> state -> BundledResult state [Block]
runBundledBodyWithLimit limit handler at language =
  runBundledEntry (checkedBlocks BuildBody) KindBlock limit BuildBody language EvaluateManuscript handler at

runBundledInlinesWithLimit :: Int64 -> BundledAction -> BundledPhase -> BundledHandler state -> SrcSpan -> state -> BundledResult state [Inline]
runBundledInlinesWithLimit limit action =
  runBundledEntry checked KindInline limit action Nothing
  where
    checked name at carried =
      checkedIR name at IR.decodeInlines (validateInlines (const (Just maxBound)) (IR.carriedDeferred carried)) carried

withoutCost :: BundledResult state a -> (Either Diagnostic a, state, [Diagnostic])
withoutCost (result, final, reports, _) = (result, final, reports)

{- | The caller state commits after successful IR validation. A handler
may return a recovered state with an empty IR, as an import does for
an unreadable module. A failing call keeps the reported diagnostics.
-}
runBundledEntry ::
  (Name -> SrcSpan -> IR.Carried -> Result -> Either Diagnostic a) ->
  Kind ->
  Int64 ->
  BundledAction ->
  Maybe Text ->
  BundledPhase ->
  BundledHandler state ->
  SrcSpan ->
  state ->
  BundledResult state a
runBundledEntry checked kind limit action language phase handler at initial =
  case bundledEntryFor bundledProgram action kind at of
    Left d -> (Left d, initial, [], 0)
    Right (info, globals, entry)
      | missing@(_ : _) <- Set.toList (Set.filter (not . permits action phase) (entryRequirements (fiScheme entry))) ->
          (Left (diagnostic "E05109" Error at ("この段階では使えない組み込み命令の要求です: " <> T.intercalate "、" (map showReq missing))), initial, [], 0)
      | otherwise ->
          let (value, (world, carried, reports), used) =
                evalCallBundled limit globals at (miPath info, name) args (withCostChecked (dispatchBundled handler)) (initial, IR.emptyBundledCarried, [])
              result = value >>= checked name at carried
           in (result, either (const initial) (const world) result, concat (reverse reports), used)
  where
    (name, args) = bundledEntry action language
    -- a handler that returns a negative number of steps is Golem's error (E06133)
    withCostChecked dispatch remaining op hostArgs st = case dispatch remaining op hostArgs st of
      Just (_, cost, st') | cost < 0 -> Just (Left (negativeCost at name op), 0, st')
      outcome -> outcome

-- | The closing words of the codes of Golem's errors (docs/diagnostics.md).
golemError :: Text
golemError = "Golem の誤りです。この入力を添えて報告してください"

-- | E06130: the bundled sources do not pass their check (root ADR 0611).
invalidSources :: SrcSpan -> Name -> [Diagnostic] -> Diagnostic
invalidSources at name diags =
  diagnostic "E06130" Error at ("同梱の .emet が検査を通りません（" <> name <> "）: " <> T.intercalate "、" (map diagMessage diags) <> "。" <> golemError)

-- | E06131: the bundled sources have no function of an entry's name.
missingEntry :: SrcSpan -> Name -> Diagnostic
missingEntry at name = diagnostic "E06131" Error at ("同梱の .emet に入口がありません（" <> name <> "）。" <> golemError)

-- | E06134: an entry called as a command of the other kind.
wrongKind :: SrcSpan -> Name -> Kind -> Diagnostic
wrongKind at name kind =
  diagnostic "E06134" Error at ("同梱の入口を違う種類の命令として呼びました（" <> name <> "）: " <> kindName <> "の命令として呼びました。" <> golemError)
  where
    kindName = if kind == KindInline then "インライン" else "ブロック"

-- | E06133: a handler of a bundled command returned a negative number of steps.
negativeCost :: SrcSpan -> Name -> Text -> Diagnostic
negativeCost at name operation =
  diagnostic "E06133" Error at ("同梱の命令のハンドラが負の評価の手数を返しました（" <> name <> " の " <> operation <> "）。" <> golemError)

-- | E06132: the output of a bundled command is against the rules of the semantic IR.
invalidBundled :: Name -> SrcSpan -> Text -> Diagnostic
invalidBundled name at detail =
  diagnostic "E06132" Error at ("同梱の命令の出力が意味論 IR の規則に反しています（" <> name <> "）: " <> detail <> "。" <> golemError)

checkedNodes :: Name -> SrcSpan -> [Text] -> a -> Either Diagnostic a
checkedNodes _ _ [] nodes = Right nodes
checkedNodes name at errors _ = Left (invalidBundled name at (T.intercalate "、" errors))

checkedIR :: Name -> SrcSpan -> (IR.Carried -> SrcSpan -> Result -> Either Text a) -> (a -> [Text]) -> IR.Carried -> Result -> Either Diagnostic a
checkedIR name at decode errors carried value = do
  nodes <- decoded carried
  toValidate <- maybe (Right nodes) decoded (IR.validationCarried carried)
  checkedNodes name at (errors toValidate) nodes
  where
    decoded contents = either (Left . invalidBundled name at) Right (decode contents at value)

checkedBlocks :: BundledAction -> Name -> SrcSpan -> IR.Carried -> Result -> Either Diagnostic [Block]
checkedBlocks action name at carried = checkedIR name at IR.decodeBlocks errors carried
  where
    errors blocks =
      map snd (validateDocument (const (Just maxBound)) (IR.carriedDeferred carried) (Document (spanFile at) blocks))
        <> ["命令の署名で許されないブロックです" | not (all permitted blocks)]
    permitted b = case (action, blockBody b) of
      (BuildTable, TableBlock _) -> True
      (BuildContents, ChannelOutput _) -> True
      (BuildFrameValue, FrameBlock _ _) -> True
      (BuildPrintings, Paragraph _ _) -> True
      (BuildBody, _) -> True
      _ -> False

dispatchBundled ::
  forall state.
  BundledHandler state ->
  Int64 ->
  Text ->
  [HostValue] ->
  (state, IR.Carried, [[Diagnostic]]) ->
  Maybe (Either Diagnostic HostValue, Int64, (state, IR.Carried, [[Diagnostic]]))
dispatchBundled handler remaining name args (world, carried, diags) = case (name, args) of
  ("Host.declareImport", [HostOpaque ImportSiteReference]) ->
    perform DeclareImport noValue
  ("Host.lookupImportExports", [HostOpaque ImportSiteReference]) ->
    perform LookupImportExports (pure . lookupValue)
  ("Host.bindImport", [HostOpaque (ImportExportsReference found)]) ->
    perform (BindImportExports found) noValue
  ("Host.readTable", [HostOpaque TableSourceReference]) ->
    let (response, world', reported) = runHostRequest handler ReadTable world
     in case response of
          Left d -> Just (Left d, 0, (world', carried, reported : diags))
          Right tables ->
            let reports = HostList (map (HostOpaque . DiagnosticReference) reported)
                (value, carried') = IR.runEncWith carried (tableValue tables reports)
             in Just (Right value, 0, (world', carried', diags))
  ("Host.tableBlock", [HostOpaque (TableMaterialReference material)]) ->
    Just (Right (HostData (RList [RCon "TableBlock" [IR.tableMaterialValue material]])), 0, (world, carried, diags))
  ("Host.reportDiagnostic", [HostOpaque (DiagnosticReference d)]) ->
    perform (ReportDiagnostic d) noValue
  ("Host.bindVariable", [HostOpaque VariableReference]) ->
    performCounted (BindVariableValue remaining) countedNoValue
  ("Host.evaluateBody", [HostOpaque BodyReference, HostData setting])
    | Just language <- decodeLanguage setting ->
        performCounted (EvaluateBodyContents remaining language) (\(blocks, cost) -> (cost, HostData <$> IR.encodeBlocks blocks))
  ("Host.lookupFrameValue", [HostOpaque FrameReference]) ->
    perform LookupFrameValue (fmap HostData . encodeMaybe frameValue)
  ("Host.readPrintingContext", [HostOpaque PrintingReference]) ->
    perform ReadPrintingContext (fmap HostData . printingRows)
  ("Host.lookupPrintingStyle", [HostOpaque PrintingReference]) ->
    perform LookupPrintingStyle (fmap HostData . encodeMaybe printingRows)
  ("Host.registerNamedNote", [HostOpaque NoteReference]) ->
    performCounted (RegisterNamedNote remaining) countedNoValue
  ("Host.referenceNamedNote", [HostOpaque NoteReference]) ->
    perform ReferenceNamedNote (fmap HostData . IR.encodeInlines)
  _ -> Nothing
  where
    noValue () = pure (HostData (RList []))
    countedNoValue cost = (cost, noValue ())
    lookupValue found =
      let constructor = case found of
            ImportFound -> "Found"
            ImportMissing -> "Missing"
            ImportUnreadable -> "Unreadable"
       in HostConstructor constructor [HostOpaque (ImportExportsReference found)]
    tableValue readResult reports = case readResult of
      TableReady tables -> do
        materials <- traverse IR.carryTable tables
        pure (HostConstructor "TableReady" [HostList (map (HostOpaque . TableMaterialReference) materials), reports])
      TableNotFound -> pure (HostConstructor "TableNotFound" [reports])
      TableRejected -> pure (HostConstructor "TableRejected" [reports])
    decodeLanguage (RCon "Nothing" []) = Just Nothing
    decodeLanguage (RCon "Just" [RPrim (VString t)]) = Just (Just t)
    decodeLanguage _ = Nothing
    encodeMaybe encode =
      maybe (pure (RCon "Nothing" [])) (fmap (\r -> RCon "Just" [r]) . encode)
    frameValue (frameName, blocks) = (\encoded -> RTuple [RPrim (VSymbol frameName), encoded]) <$> IR.encodeBlocks blocks
    printingRows rows = RList <$> traverse IR.encodeInlines rows
    perform :: HostRequest a -> (a -> IR.Enc HostValue) -> Maybe (Either Diagnostic HostValue, Int64, (state, IR.Carried, [[Diagnostic]]))
    perform request encode = performCounted request (\value -> (0, encode value))
    performCounted ::
      HostRequest a ->
      (a -> (Int64, IR.Enc HostValue)) ->
      Maybe (Either Diagnostic HostValue, Int64, (state, IR.Carried, [[Diagnostic]]))
    performCounted request encode =
      let (response, world', reported) = runHostRequest handler request world
       in case response of
            Left d -> Just (Left d, 0, (world', carried, reported : diags))
            Right responseValue ->
              let (cost, encoded) = encode responseValue
                  (value, carried') = IR.runEncWith carried encoded
               in Just (Right value, cost, (world', carried', reported : diags))

sessionPath :: FilePath
sessionPath = "<repl>"

-- | The qualifiers of every module of the Golem library.
allGolem :: Set Name
allGolem = Set.fromList golemQualifiers

{- | The modules of the Golem library a file sees without an import line:
all of them in the REPL, none in a file (root ADR 0616).
-}
preImported :: FilePath -> Set Name
preImported path = if path == sessionPath then allGolem else Set.empty

-- | Evaluate an expression against the last successfully checked session.
evaluateExpression :: Maybe Program -> Int64 -> ByteString -> Either [Diagnostic] Result
evaluateExpression session limit bytes = do
  src <- readEmet fid bytes
  let wrapped = prefix <> src
  let adjust d = d {diagSpan = mkSpan fid (offset (spanStart (diagSpan d))) (offset (spanEnd (diagSpan d)))}
      offset n = min (BS.length bytes) (max 0 (n - T.length prefix))
      withInputPositions = either (Left . map adjust) Right
  m <- withInputPositions (parseModule fid wrapped)
  case m of
    Module [DEq Equation {eqName = "entry", eqPats = [], eqRhs = Plain expr, eqWheres = []}] -> do
      let (ds, mods, globals) = builtins
          imports = [(l, mi) | Just p <- [session], Just (_, _, Module decls) <- [Map.lookup path (prModules p)], DImport _ (ImportPath raw) l <- decls, Right target <- [normalizePath (T.unpack raw)], Just mi <- [Map.lookup target (prModInfos p)]]
          own = session >>= Map.lookup path . prModInfos
          scope = Scope imports mods (Map.singleton "div" (fst divInfo)) False (preImported path)
      case ds of
        [] -> pure ()
        _ -> Left ds
      body <- withInputPositions (checkExpression own scope fid path wrapped expr)
      let key = (path, "<expression>")
          at = mkSpan fid (T.length prefix) (T.length prefix + BS.length bytes)
          files = Map.fromList ((path, fid) : [(p, FileId (-1)) | (_, p, _) <- builtinSources])
          result = evalExpressionLimited limit (maybe globals prGlobals session) files at key body
          -- A fault inside a built-in module points to this submission.
          locate d
            | spanFile (diagSpan d) == fid = adjust d
            | otherwise = d {diagSpan = mkSpan fid 0 (BS.length bytes)}
      either (Left . pure . locate) Right result
    _ -> Left [diagnostic "E01100" Error (mkSpan fid 0 0) "REPL には Emet の式を一つ入力してください"]
  where
    prefix = "entry = "
    path = sessionPath
    fid = FileId 0

data Loaded = Loaded
  { ldFiles :: !(Map FilePath (FileId, Text, Module)),
    -- | the order to check: imports before their importers
    ldOrder :: ![FilePath],
    ldDiags :: ![Diagnostic],
    ldFailed :: ![FilePath]
  }

{- | Loads the modules of these files (paths from the root of the
project) and those they import, and checks them. @source@ reads a file;
the paths it gets are normalised and inside the root. The program comes
only when there are no errors; notices (E02109) do not keep it.
-}
loadProgram :: (Monad m) => (FilePath -> m (Either SourceProblem (FileId, ByteString))) -> [FilePath] -> m ([Diagnostic], Maybe Program)
loadProgram source roots = do
  loaded <- foldM (flip (visit [] Nothing)) (Loaded Map.empty [] [] []) roots
  let (preludeDiags, builtinMods, preludeGlobals) = builtins
      check (mods, ds, done, failed) path = case Map.lookup path (ldFiles loaded) of
        Nothing -> (mods, ds, done, failed)
        Just (fid, src, m@(Module decls)) ->
          let imports = [(l, target) | DImport _ (ImportPath p) l <- decls, Right target <- [normalizePath (T.unpack p)]]
              broken = [p | (_, p) <- imports, p `elem` failed || not (Map.member p mods)]
           in if not (null broken)
                then (mods, ds, done, path : failed)
                else
                  let scope = Scope [(l, imported) | (l, p) <- imports, Just imported <- [Map.lookup p mods]] builtinMods (Map.fromList [("div", fst divInfo)]) False (preImported path)
                      (es, mi, fdefs) = checkModule False scope fid path src m
                   in (Map.insert path mi mods, ds <> es, done <> fdefs, if any isError es then path : failed else failed)
      (checkedMods, checkDiags, defs, _) = foldl' check (Map.empty, [], [], ldFailed loaded) (ldOrder loaded)
      diags = preludeDiags <> ldDiags loaded <> checkDiags
      reqs =
        [ (r, mkSpan fid (locStart l) (locEnd l))
        | path <- ldOrder loaded,
          Just (fid, _, Module decls) <- [Map.lookup path (ldFiles loaded)],
          sig <- concatMap signatures decls,
          RowE _ qs _ <- rowsOfSig sig,
          ReqE l kind [raw] <- qs,
          r <- case kind of
            "file" -> [ReqFile (T.pack p) | Right p <- [normalizePath (T.unpack raw)]]
            "setting" -> [ReqSetting raw | raw `elem` settingNames]
            _ -> []
        ]
      exports = Map.map miExports checkedMods
      others = Map.map othersOf checkedMods
      othersOf mi =
        let kinds = Map.fromList [(exFunction e, exKind e) | e <- miExports mi]
         in Map.fromList
              [ (n, why)
              | (n, fi) <- Map.toList (miFuns mi),
                Map.lookup n kinds /= Just KindFn,
                let why = case Map.lookup n kinds of
                      Just k -> "pub " <> kindWord k <> " の関数です"
                      Nothing
                        | fiPub fi -> "種類の語のない pub の関数は .gm から見えません"
                        | otherwise -> "pub のない関数です"
              ]
      program = Program (Map.union preludeGlobals (Map.fromList defs)) (Map.map (\(f, _, _) -> f) (ldFiles loaded)) exports others (ldFiles loaded) checkedMods builtinMods reqs
  pure (sortDiagnostics diags, if any isError diags then Nothing else Just program)
  where
    visit stack via path ld
      | Map.member path (ldFiles ld) = pure ld
      | path `elem` ldFailed ld = pure ld
      | otherwise =
          source path >>= \case
            Left problem -> pure ld {ldDiags = ldDiags ld <> [problemDiag via path problem], ldFailed = path : ldFailed ld}
            Right (fid, bytes) -> case readEmet fid bytes >>= \t -> (t,) <$> parseModule fid t of
              Left ds -> pure ld {ldDiags = ldDiags ld <> ds, ldFailed = path : ldFailed ld}
              Right (src, m@(Module decls)) -> do
                let here = Map.insert path (fid, src, m) (ldFiles ld)
                    stack' = path : stack
                ld' <-
                  foldM
                    ( \acc (l, p) -> case normalizePath (T.unpack p) of
                        Left why -> pure acc {ldDiags = ldDiags acc <> [diagnostic "G03003" Error (mkSpan fid (locStart l) (locEnd l)) (why <> ": " <> p)]}
                        Right target
                          | target `elem` stack' ->
                              let cycle' = reverse (takeWhile (/= target) stack') <> [target]
                               in pure acc {ldDiags = ldDiags acc <> [diagnostic "E02103" Error (mkSpan fid (locStart l) (locEnd l)) ("import が循環しています: " <> T.pack (intercalate " → " (target : cycle')))]}
                          | otherwise -> visit stack' (Just (fid, l)) target acc
                    )
                    ld {ldFiles = here}
                    [(l, p) | DImport _ (ImportPath p) l <- decls]
                pure ld' {ldOrder = ldOrder ld' <> [path]}
    problemDiag via path problem =
      let sp = maybe (mkSpan (FileId 0) 0 0) (\(f, Loc s e) -> mkSpan f s e) via
       in case problem of
            MissingFile -> diagnostic "G03002" Error sp ("ファイルがありません: " <> T.pack path)
            OutsideRoot -> diagnostic "G03003" Error sp ("プロジェクトルートの外を指しています: " <> T.pack path)

-- | The signatures of a declaration: the top-level one, or those of the where of an equation.
signatures :: Decl -> [Signature]
signatures = \case
  DSig s -> [s]
  DEq q -> [s | Where _ bs <- eqWheres q <> guardWheres (eqRhs q), BSig s <- bs]
  _ -> []
  where
    guardWheres = \case
      Guarded gs -> concatMap snd gs
      Plain _ -> []

-- | The rows of a signature, the one after @::@ first.
rowsOfSig :: Signature -> [RowE]
rowsOfSig sig = maybe id (:) (sigRow sig) (go (sigType sig))
  where
    go = \case
      TFun a r b -> go a <> maybe [] pure r <> go b
      TCon _ _ as -> concatMap go as
      TTuple _ ts -> concatMap go ts
      TNamed _ _ t _ -> go t
      TVar {} -> []

{- | The handlers of the requirements over the texts of the files by their
paths from the root (docs/adr/0161), which the driver reads when the
project is loaded.
-}
fileHandlers :: Map Text Text -> Handlers
fileHandlers files = noHandlers {handleFile = (`Map.lookup` files)}

{- | Calls a function of a module of the program with the handlers of the
requirements. @at@ is the span of the call in .gm, where the limits of
steps and depth are reported.
-}
callFunction :: Handlers -> Program -> SrcSpan -> FilePath -> Name -> [Result] -> Either Diagnostic Result
callFunction hs p at path name = evalCall hs (prGlobals p) (prFiles p) at (path, name)

{- | A nested Emet function uses the caller's remaining budget and gives
back its step count (root ADR 0570).
-}
callFunctionCountedWithLimit :: Int64 -> Handlers -> Program -> SrcSpan -> FilePath -> Name -> [Result] -> (Either Diagnostic Result, Int64)
callFunctionCountedWithLimit limit hs p at path name = evalCallLimited limit hs (prGlobals p) (prFiles p) at (path, name)

{- | 'callFunctionCountedWithLimit' with the warnings the call gave (root
ADR 0602), at the call.
-}
callFunctionWarned :: Int64 -> Handlers -> Program -> SrcSpan -> FilePath -> Name -> [Result] -> (Either Diagnostic Result, Int64, [Diagnostic])
callFunctionWarned limit hs p at path name = evalCallWarned limit hs (prGlobals p) (prFiles p) at (path, name)

-- | 'callFunctionWarned' for a filter, with the handler of the requirement @command@ (root ADR 0608).
callFunctionFiltered :: Int64 -> Handlers -> Program -> SrcSpan -> FilePath -> Name -> [Result] -> Calls st -> (Either Diagnostic Result, Int64, [Diagnostic], st)
callFunctionFiltered limit hs p at path name = evalCallFiltered limit hs (prGlobals p) (prFiles p) at (path, name)
