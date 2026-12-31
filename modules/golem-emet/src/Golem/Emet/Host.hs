{-# LANGUAGE GADTs #-}

{- | The two driver entry points and the operations bundled Emet commands
can ask for (root ADR 0570). The state and the source sites belong to the
driver. A command only sees opaque references to the data for its call.
-}
module Golem.Emet.Host
  ( BundledAction (..),
    BundledPhase (..),
    BundledHandler (..),
    BundledResult,
    StyleBranch (..),
    HostRequest (..),
    HostEffect (..),
    effectName,
    ImportLookup (..),
    TableRead (..),
    TableMaterial (..),
    SourceProblem (..),
    EmbedValue (..),
    Req (..),
    showReq,
    BookSettings (..),
    defaultBookSettings,
    settingConstructor,
    Handlers (..),
    noHandlers,
    fileHandlers,
    stepLimit,
    runBundled,
    runBundledWithLimit,
    runBundledInlinesWithLimit,
    runBundledBodyWithLimit,
  )
where

import Data.Int (Int64)
import Data.Map.Strict (Map)
import Data.Map.Strict qualified as Map
import Data.Text (Text)
import Data.Text qualified as T
import Golem.Doc.IR (Block (..), BlockBody (..), ChannelBlock (..), Inline, Table)
import Golem.Syntax (Diagnostic, Severity (..), SrcSpan, diagnostic)

data BundledAction
  = CollectImport
  | BindImport
  | BuildTable
  | BuildContents
  | SetVariable
  | BuildBody
  | BuildFrameValue
  | BuildPrintings
  | DefineNote
  | ReferenceNote
  | ApplyStyle
  deriving stock (Eq, Show)

-- | The dispatch branch of the built-in @\@style@ command (root ADR 0739).
data StyleBranch
  = StyleEmptyLineBranch
  | StyleEmptyBodyBranch
  | StyleTableBranch
  | StylePathBranch
  | StyleMixedBranch
  | StyleCommandBranch
  | StyleParagraphBranch
  deriving stock (Eq, Show)

data BundledPhase = CollectDependencies | EvaluateManuscript
  deriving stock (Eq, Show)

data ImportLookup = ImportFound | ImportMissing | ImportUnreadable
  deriving stock (Eq, Show)

data TableRead = TableReady ![Table] | TableNotFound | TableRejected

-- | The index of a driver table in this invocation's carried IR.
newtype TableMaterial = TableMaterial Int

data HostRequest a where
  DeclareImport :: HostRequest ()
  LookupImportExports :: HostRequest ImportLookup
  BindImportExports :: !ImportLookup -> HostRequest ()
  ReadTable :: HostRequest TableRead
  ReportDiagnostic :: !Diagnostic -> HostRequest ()
  BindVariableValue :: !Int64 -> HostRequest Int64
  EvaluateBodyContents :: !Int64 -> !(Maybe Text) -> HostRequest ([Block], Int64)
  LookupFrameValue :: HostRequest (Maybe (Text, [Block]))
  ReadPrintingContext :: HostRequest [[Inline]]
  LookupPrintingStyle :: HostRequest (Maybe [[Inline]])
  RegisterNamedNote :: !Int64 -> HostRequest Int64
  ReferenceNamedNote :: HostRequest [Inline]
  ClassifyStyleTarget :: HostRequest StyleBranch
  ApplyStyleBranch :: !StyleBranch -> HostRequest [Block]

newtype BundledHandler state = BundledHandler
  { runHostRequest :: forall a. HostRequest a -> state -> (Either Diagnostic a, state, [Diagnostic])
  }

{- | The requests of a bundled signature. Individual commands bring in
the operations they use as their driver adapters are migrated.
-}
data HostEffect
  = ImportDeclarationEffect
  | ImportBindingEffect
  | BindingsEffect
  | BodyEffect
  | ContextEffect
  | AssetEffect
  | NotesEffect
  | DiagnosticsEffect
  deriving stock (Eq, Ord, Show, Enum, Bounded)

effectName :: HostEffect -> Text
effectName = \case
  ImportDeclarationEffect -> "importDeclaration"
  ImportBindingEffect -> "importBinding"
  BindingsEffect -> "bindings"
  BodyEffect -> "body"
  ContextEffect -> "context"
  AssetEffect -> "asset"
  NotesEffect -> "notes"
  DiagnosticsEffect -> "diagnostics"

-- | Why a source file could not be read: missing or outside the project root.
data SourceProblem = MissingFile | OutsideRoot
  deriving stock (Eq, Show)

-- | Decoded value exchanged with @tett23/emet@ over CBOR.
data EmbedValue
  = ValUnit
  | ValBool !Bool
  | ValInt !Integer
  | ValRat !Rational
  | ValChar !Char
  | ValString !Text
  | ValSymbol !Text
  | ValTuple ![EmbedValue]
  | ValList ![EmbedValue]
  | ValCon !Text ![EmbedValue]
  | -- | a value of a data type of the user (root ADR 0583): its module, its type, its constructor and its fields
    ValData !Text !Text !Text ![EmbedValue]
  | ValInlines ![Inline]
  | ValBlocks ![Block]
  | -- | a function, which only a session shows (root ADR 0348)
    ValFunction
  deriving stock (Eq, Show)

-- | A requirement of a function signature.
data Req = ReqFile !Text | ReqCommand | ReqSetting !Text | ReqHost !HostEffect
  deriving stock (Eq, Ord, Show)

-- | Human-readable representation of a 'Req'.
showReq :: Req -> Text
showReq = \case
  ReqFile p -> "file \"" <> p <> "\""
  ReqCommand -> "command"
  ReqSetting s -> "setting \"" <> s <> "\""
  ReqHost h -> effectName h

-- | Book settings exposed to @Golem.Setting@ (root ADR 0614).
data BookSettings = BookSettings
  { bookWritingMode :: !Text,
    bookVerticalNumbers :: !Text
  }
  deriving stock (Eq, Show)

-- | Default book settings: horizontal writing and kanji (root ADR 0614).
defaultBookSettings :: BookSettings
defaultBookSettings = BookSettings "horizontal" "kanji"

-- | Convert a kebab-case setting value to its @Golem.Setting@ constructor name.
settingConstructor :: Text -> Text
settingConstructor = T.concat . map (\w -> T.toUpper (T.take 1 w) <> T.drop 1 w) . T.splitOn "-"

-- | Host handlers provided to Emet evaluation.
data Handlers = Handlers
  { handleFile :: Text -> Maybe Text,
    handleCaller :: Maybe SrcSpan,
    handleSettings :: !BookSettings,
    -- | runs a command at an @InlineSpan@, only while a filter is applied (root ADR 0608); a Left stops the evaluation
    handleCommand :: !(Maybe (EmbedValue -> Text -> IO (Either Diagnostic (Integer, [Diagnostic]))))
  }

-- | Default handlers with no files, no commands and default book settings.
noHandlers :: Handlers
noHandlers = Handlers (const Nothing) Nothing defaultBookSettings Nothing

-- | Handlers backed by an in-memory map of required file contents.
fileHandlers :: Map Text Text -> Handlers
fileHandlers m = noHandlers {handleFile = (`Map.lookup` m)}

-- | Default evaluation step limit.
stepLimit :: Int64
stepLimit = 100000000

-- | Result of running a bundled Emet command.
type BundledResult state a = (Either Diagnostic a, state, [Diagnostic], Int64)

-- | Run a bundled block command with the default 'stepLimit'.
runBundled :: BundledAction -> BundledPhase -> BundledHandler state -> SrcSpan -> state -> (Either Diagnostic [Block], state, [Diagnostic])
runBundled action phase handler at initial =
  let (res, st, ds, _) = runBundledWithLimit stepLimit action phase handler at initial
   in (res, st, ds)

-- | Run a bundled block command with an explicit step limit.
runBundledWithLimit :: Int64 -> BundledAction -> BundledPhase -> BundledHandler state -> SrcSpan -> state -> BundledResult state [Block]
runBundledWithLimit limit action phase handler at initial = case action of
  CollectImport
    | phase == CollectDependencies ->
        case runHostRequest handler DeclareImport initial of
          (Left d, _, ds) -> (Left d, initial, ds, 0)
          (Right (), st1, ds) -> (Right [], st1, ds, 0)
    | otherwise -> (Left (wrongPhaseError at), initial, [], 0)
  BindImport
    | phase == EvaluateManuscript ->
        case runHostRequest handler LookupImportExports initial of
          (Left d, _, ds) -> (Left d, initial, ds, 0)
          (Right found, st1, ds1) ->
            case runHostRequest handler (BindImportExports found) st1 of
              (Left d, _, ds2) -> (Left d, initial, ds1 <> ds2, 0)
              (Right (), st2, ds2) -> (Right [], st2, ds1 <> ds2, 0)
    | otherwise -> (Left (wrongPhaseError at), initial, [], 0)
  BuildTable
    | phase == EvaluateManuscript ->
        case runHostRequest handler ReadTable initial of
          (Left d, _, ds) -> (Left d, initial, ds, 0)
          (Right (TableReady ts), st1, ds) ->
            (Right [Block at Nothing Nothing (TableBlock t) | t <- ts], st1, ds, 0)
          (Right TableNotFound, st1, ds) -> (Right [], st1, ds, 0)
          (Right TableRejected, st1, ds) -> (Right [], st1, ds, 0)
    | otherwise -> (Left (wrongPhaseError at), initial, [], 0)
  BuildContents
    | phase == EvaluateManuscript ->
        (Right [Block at Nothing Nothing (ChannelOutput (TocOutput 2))], initial, [], 0)
    | otherwise -> (Left (wrongPhaseError at), initial, [], 0)
  SetVariable
    | phase == EvaluateManuscript ->
        case runHostRequest handler (BindVariableValue limit) initial of
          (Left d, _, ds) -> (Left d, initial, ds, 0)
          (Right spent, st1, ds)
            | spent < 0 -> (Left (negativeCostError at), initial, ds, 0)
            | otherwise -> (Right [], st1, ds, spent)
    | otherwise -> (Left (wrongPhaseError at), initial, [], 0)
  BuildBody -> runBundledBodyWithLimit limit handler at Nothing initial
  BuildFrameValue
    | phase == EvaluateManuscript ->
        case runHostRequest handler LookupFrameValue initial of
          (Left d, _, ds) -> (Left d, initial, ds, 0)
          (Right (Just (name, bs)), st1, ds) -> (Right [Block at Nothing Nothing (FrameBlock name bs)], st1, ds, 0)
          (Right Nothing, st1, ds) -> (Right [], st1, ds, 0)
    | otherwise -> (Left (wrongPhaseError at), initial, [], 0)
  BuildPrintings
    | phase == EvaluateManuscript ->
        case runHostRequest handler LookupPrintingStyle initial of
          (Left d, _, ds) -> (Left d, initial, ds, 0)
          (Right (Just rows), st1, ds) ->
            (Right [Block at Nothing Nothing (Paragraph Nothing r) | r <- rows], st1, ds, 0)
          (Right Nothing, st1, ds1) ->
            case runHostRequest handler ReadPrintingContext st1 of
              (Left d, _, ds2) -> (Left d, initial, ds1 <> ds2, 0)
              (Right rows, st2, ds2) ->
                (Right [Block at Nothing Nothing (Paragraph Nothing r) | r <- rows], st2, ds1 <> ds2, 0)
    | otherwise -> (Left (wrongPhaseError at), initial, [], 0)
  DefineNote
    | phase == EvaluateManuscript ->
        case runHostRequest handler (RegisterNamedNote limit) initial of
          (Left d, _, ds) -> (Left d, initial, ds, 0)
          (Right spent, st1, ds)
            | spent < 0 -> (Left (negativeCostError at), initial, ds, 0)
            | otherwise -> (Right [], st1, ds, spent)
    | otherwise -> (Left (wrongPhaseError at), initial, [], 0)
  ReferenceNote -> (Left (wrongKindError at), initial, [], 0)
  ApplyStyle
    | phase == EvaluateManuscript ->
        case runHostRequest handler ClassifyStyleTarget initial of
          (Left d, _, ds) -> (Left d, initial, ds, 0)
          (Right branch, st1, ds1) ->
            let reportAndRun d runNext =
                  case runHostRequest handler (ReportDiagnostic d) st1 of
                    (Left e, _, ds2) -> (Left e, initial, ds1 <> ds2, 0)
                    (Right (), st2, ds2) -> runNext st2 (ds1 <> ds2)
             in case branch of
                  StyleEmptyLineBranch ->
                    reportAndRun (diagnostic "G02010" Error at "@style の後にブロックがありません") $ \st2 ds ->
                      (Right [], st2, ds, 0)
                  StyleEmptyBodyBranch ->
                    reportAndRun (diagnostic "G02046" Error at "@style の本体に段落がありません") $ \st2 ds ->
                      (Right [], st2, ds, 0)
                  StyleMixedBranch ->
                    reportAndRun (diagnostic "G02013" Error at "@style の本体では表やパスをほかのブロックと混ぜられません") $ \st2 ds ->
                      case runHostRequest handler (ApplyStyleBranch branch) st2 of
                        (Left e, _, ds3) -> (Left e, initial, ds <> ds3, 0)
                        (Right bs, st3, ds3) -> (Right bs, st3, ds <> ds3, 0)
                  _ ->
                    case runHostRequest handler (ApplyStyleBranch branch) st1 of
                      (Left e, _, ds2) -> (Left e, initial, ds1 <> ds2, 0)
                      (Right bs, st2, ds2) -> (Right bs, st2, ds1 <> ds2, 0)
    | otherwise -> (Left (wrongPhaseError at), initial, [], 0)

-- | Run the bundled @body@ command with an explicit step limit.
runBundledBodyWithLimit :: Int64 -> BundledHandler state -> SrcSpan -> Maybe Text -> state -> BundledResult state [Block]
runBundledBodyWithLimit limit handler at language initial =
  case runHostRequest handler (EvaluateBodyContents limit language) initial of
    (Left d, _, ds) -> (Left d, initial, ds, 0)
    (Right (bs, spent), st1, ds)
      | spent < 0 -> (Left (negativeCostError at), initial, ds, 0)
      | otherwise -> (Right bs, st1, ds, spent)

-- | Run a bundled inline command with an explicit step limit.
runBundledInlinesWithLimit :: Int64 -> BundledAction -> BundledPhase -> BundledHandler state -> SrcSpan -> state -> BundledResult state [Inline]
runBundledInlinesWithLimit _ action phase handler at initial = case action of
  ReferenceNote
    | phase == EvaluateManuscript ->
        case runHostRequest handler ReferenceNamedNote initial of
          (Left d, _, ds) -> (Left d, initial, ds, 0)
          (Right inls, st1, ds) -> (Right inls, st1, ds, 0)
    | otherwise -> (Left (wrongPhaseError at), initial, [], 0)
  _ -> (Left (wrongKindError at), initial, [], 0)

wrongPhaseError :: SrcSpan -> Diagnostic
wrongPhaseError at = diagnostic "E05109" Error at "この段階では使えない組み込み命令の要求です"

wrongKindError :: SrcSpan -> Diagnostic
wrongKindError at = diagnostic "E06134" Error at "同梱の .emet の種類が呼び出しと合いません"

negativeCostError :: SrcSpan -> Diagnostic
negativeCostError at = diagnostic "E06133" Error at "組み込み命令の消費ステップ数が負です"
