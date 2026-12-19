{-# LANGUAGE GADTs #-}

-- | The driver handlers of the Emet commands shipped with Golem (root ADR 0570).
module Golem.Evaluate.Bundled
  ( declareBundledImport,
    withBundledCommands,
  )
where

import Control.Monad (void)
import Control.Monad.State.Strict (runState, state)
import Data.Int (Int64)
import Data.Maybe (fromMaybe)
import Data.Text (Text)
import Golem.Doc.IR (Block, Inline)
import Golem.Emet.Host
import Golem.Eval.File.Context (EvalContext (..), ImportExports (..), M, St (..), StyleTargetKind (..), TableAsset (..))
import Golem.Project.Imports (ImportSite (..))
import Golem.Syntax

withBundledCommands :: EvalContext -> EvalContext
withBundledCommands ctx =
  ctx
    { ctxBuiltinImport = Just evaluateBundledImport,
      ctxBuiltinTable = Just evaluateBundledTable,
      ctxBuiltinSet = Just (evaluateBundledUpdate SetVariable),
      ctxBuiltinBody = Just evaluateBundledBody,
      ctxBuiltinFrameValue = Just evaluateBundledFrame,
      ctxBuiltinPrintings = Just evaluateBundledPrintings,
      ctxBuiltinNote = Just (evaluateBundledUpdate DefineNote),
      ctxBuiltinNoteRef = Just evaluateBundledNoteRef,
      ctxBuiltinStyle = Just evaluateBundledStyle
    }

declareBundledImport :: ImportSite -> Either Diagnostic ImportSite
declareBundledImport site =
  case runBundled CollectImport CollectDependencies handler sp Nothing of
    (Left d, _, _) -> Left d
    (Right _, Just collected, _) -> Right collected
    (Right _, Nothing, _) -> Left (unavailable sp "importDeclaration")
  where
    sp = isSpan site
    handler :: BundledHandler (Maybe ImportSite)
    handler = BundledHandler $ \request collected -> case request of
      DeclareImport -> (Right (), Just site, [])
      _ -> (Left (unavailable sp "importDeclaration"), collected, [])

evaluateBundledImport :: SrcSpan -> M ImportExports -> (ImportExports -> M ()) -> M ()
evaluateBundledImport sp lookupExports bind = state $ \initial ->
  let (result, (next, _), ds, spent) = runBundledWithLimit (availableFuel initial) BindImport EvaluateManuscript handler sp (initial, Nothing)
      (_, committed) = finishBundled initial next ds result spent
   in ((), committed)
  where
    handler :: BundledHandler (St, Maybe ImportExports)
    handler = BundledHandler $ \request (current, available) -> case request of
      LookupImportExports ->
        let (exports, next, ds) = runOperation lookupExports current
         in (Right (importLookup exports), (next, Just exports), ds)
      BindImportExports given
        | Just exports <- available,
          importLookup exports == given ->
            let ((), next, ds) = runOperation (bind exports) current
             in (Right (), (next, Nothing), ds)
      _ -> (Left (unavailable sp "importBinding"), (current, available), [])

importLookup :: ImportExports -> ImportLookup
importLookup (FromEmet _) = ImportFound
importLookup (FromVars _) = ImportFound
importLookup (Unchecked _) = ImportUnreadable
importLookup UnresolvedVars = ImportMissing

evaluateBundledTable :: SrcSpan -> M TableAsset -> M [Block]
evaluateBundledTable sp table = runBlocks BuildTable sp handler
  where
    handler = BundledHandler $ \request current -> case request of
      ReadTable ->
        let (input, next, ds) = runOperation table current
            result = case input of
              TableParsed found -> TableReady [found]
              TableAbsent -> TableNotFound
              TableRejectedAsset -> TableRejected
         in (Right result, next, ds)
      ReportDiagnostic d -> (Right (), current, [d])
      _ -> (Left (unavailable sp "asset"), current, [])

evaluateBundledUpdate :: BundledAction -> SrcSpan -> M () -> M ()
evaluateBundledUpdate action sp update = void (runBlocks action sp handler)
  where
    handler = BundledHandler $ \request current -> case request of
      BindVariableValue remaining ->
        let ((), next, ds, spent) = runMeteredOperation remaining update current
         in (Right spent, next, ds)
      RegisterNamedNote remaining ->
        let ((), next, ds, spent) = runMeteredOperation remaining update current
         in (Right spent, next, ds)
      _ -> (Left (unavailable sp "bindings、notes"), current, [])

evaluateBundledBody :: SrcSpan -> Maybe Text -> (Maybe Text -> M [Block]) -> M [Block]
evaluateBundledBody sp lang body = state $ \initial ->
  let (result, (next, _), ds, spent) = runBundledBodyWithLimit (availableFuel initial) handler sp lang (initial, False)
   in finishBundled initial next ds result spent
  where
    handler :: BundledHandler (St, Bool)
    handler = BundledHandler $ \request (current, evaluated) -> case request of
      EvaluateBodyContents remaining selected
        | not evaluated ->
            let (blocks, next, ds, spent) = runMeteredOperation remaining (body selected) current
             in (Right (blocks, spent), (next, True), ds)
      _ -> (Left (unavailable sp "body"), (current, evaluated), [])

evaluateBundledFrame :: SrcSpan -> Text -> M (Maybe [Block]) -> M [Block]
evaluateBundledFrame sp name content = runBlocks BuildFrameValue sp handler
  where
    handler = BundledHandler $ \request current -> case request of
      LookupFrameValue ->
        let (blocks, next, ds) = runOperation content current
         in (Right (fmap (name,) blocks), next, ds)
      _ -> (Left (unavailable sp "bindings"), current, [])

evaluateBundledPrintings :: SrcSpan -> [[Inline]] -> Maybe [[Inline]] -> M [Block]
evaluateBundledPrintings sp defaults custom = runBlocks BuildPrintings sp handler
  where
    handler = BundledHandler $ \request current -> case request of
      ReadPrintingContext -> (Right defaults, current, [])
      LookupPrintingStyle -> (Right custom, current, [])
      _ -> (Left (unavailable sp "context"), current, [])

evaluateBundledNoteRef :: SrcSpan -> M [Inline] -> M [Inline]
evaluateBundledNoteRef sp note = state $ \initial ->
  let (result, next, ds, spent) = runBundledInlinesWithLimit (availableFuel initial) ReferenceNote EvaluateManuscript handler sp initial
   in finishBundled initial next ds result spent
  where
    handler = BundledHandler $ \request current -> case request of
      ReferenceNamedNote ->
        let (result, next, ds) = runOperation note current
         in (Right result, next, ds)
      _ -> (Left (unavailable sp "notes"), current, [])

evaluateBundledStyle :: SrcSpan -> StyleTargetKind -> (StyleTargetKind -> M [Block]) -> M [Block]
evaluateBundledStyle sp kind runBranch = runBlocks ApplyStyle sp handler
  where
    branch = toStyleBranch kind
    handler = BundledHandler $ \request current -> case request of
      ClassifyStyleTarget -> (Right branch, current, [])
      ApplyStyleBranch selected ->
        let (bs, next, ds) = runOperation (runBranch (fromStyleBranch selected)) current
         in (Right bs, next, ds)
      ReportDiagnostic d -> (Right (), current, [d])
      _ -> (Left (unavailable sp "style"), current, [])

toStyleBranch :: StyleTargetKind -> StyleBranch
toStyleBranch = \case
  StyleEmptyLine -> StyleEmptyLineBranch
  StyleEmptyBody -> StyleEmptyBodyBranch
  StyleTableTarget -> StyleTableBranch
  StylePathTarget -> StylePathBranch
  StyleMixedTarget -> StyleMixedBranch
  StyleCommandTarget -> StyleCommandBranch
  StyleParagraphTarget -> StyleParagraphBranch

fromStyleBranch :: StyleBranch -> StyleTargetKind
fromStyleBranch = \case
  StyleEmptyLineBranch -> StyleEmptyLine
  StyleEmptyBodyBranch -> StyleEmptyBody
  StyleTableBranch -> StyleTableTarget
  StylePathBranch -> StylePathTarget
  StyleMixedBranch -> StyleMixedTarget
  StyleCommandBranch -> StyleCommandTarget
  StyleParagraphBranch -> StyleParagraphTarget

runBlocks :: BundledAction -> SrcSpan -> BundledHandler St -> M [Block]
runBlocks action sp handler = state $ \initial ->
  let (result, next, ds, spent) = runBundledWithLimit (availableFuel initial) action EvaluateManuscript handler sp initial
   in finishBundled initial next ds result spent

availableFuel :: St -> Int64
availableFuel = fromMaybe stepLimit . stBuiltinFuel

-- | Carry a handler's diagnostics outside its tentative changes to the file.
runOperation :: M a -> St -> (a, St, [Diagnostic])
runOperation action initial =
  let (result, next) = runState action initial
      previous = stDiags initial
   in (result, next {stDiags = previous}, drop (length previous) (stDiags next))

runMeteredOperation :: Int64 -> M a -> St -> (a, St, [Diagnostic], Int64)
runMeteredOperation remaining action initial =
  let (result, next, ds) = runOperation action (initial {stBuiltinFuel = Just remaining})
      spent = remaining - fromMaybe remaining (stBuiltinFuel next)
   in (result, next {stBuiltinFuel = stBuiltinFuel initial}, ds, spent)

finishBundled :: St -> St -> [Diagnostic] -> Either Diagnostic [a] -> Int64 -> ([a], St)
finishBundled initial next ds result spent =
  let (values, committed, reports) = case result of
        Left d -> ([], initial, ds <> [d])
        Right output -> (output, next, ds)
   in (values, committed {stDiags = stDiags committed <> reports, stBuiltinFuel = fmap (max 0 . subtract spent) (stBuiltinFuel initial)})

unavailable :: SrcSpan -> Text -> Diagnostic
unavailable sp requests = diagnostic "E05109" Error sp ("この段階では使えない組み込み命令の要求です: " <> requests)
