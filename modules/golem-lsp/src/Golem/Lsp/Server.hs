{-# LANGUAGE DataKinds #-}
{-# LANGUAGE DuplicateRecordFields #-}

{- | The language server over standard input and output (golem-lsp ADR
0001). The position encoding is negotiated (ADR 0002): UTF-8 when the
client offers it, UTF-16 otherwise. The lsp package (2.8) always answers
UTF-16 in the initialize response, so the response is rewritten on its
way out; with full-text sync the package never interprets positions
itself.
-}
module Golem.Lsp.Server
  ( Typesetters (..),
    runGolemLsp,
    runGolemLspWithHandles,
    rewriteInitializeResponse,
    lspSeverity,
    toDiagnostic,
    safeRenamePair,
  )
where

import Colog.Core (LogAction, WithSeverity (..))
import Colog.Core qualified as L
import Control.Applicative ((<|>))
import Control.Concurrent (forkIO, forkIOWithUnmask, threadDelay)
import Control.Concurrent.MVar (MVar, newMVar, putMVar, takeMVar, withMVar)
import Control.Concurrent.STM
import Control.Exception (AsyncException (ThreadKilled), IOException, SomeException, displayException, evaluate, finally, fromException, mask_, try)
import Control.Monad (filterM, foldM, forM, forM_, forever, guard, join, unless, void, when, (<=<))
import Control.Monad.IO.Class (liftIO)
import Data.Aeson qualified as J
import Data.Aeson.KeyMap qualified as KM
import Data.ByteString qualified as BS
import Data.ByteString.Builder.Extra (defaultChunkSize)
import Data.ByteString.Lazy qualified as BSL
import Data.Char (toLower)
import Data.Either (fromRight)
import Data.Foldable (foldlM)
import Data.List (nub, nubBy)
import Data.Map.Strict qualified as Map
import Data.Maybe (catMaybes, fromMaybe, isJust, isNothing)
import Data.Proxy (Proxy (..))
import Data.Set qualified as Set
import Data.Text (Text)
import Data.Text qualified as T
import Data.Text.Encoding qualified as TE
import Golem.Assemble.Numbering (Numbering)
import Golem.Emet.Embed
  ( EmbedIdeDocSymbol (..),
    EmbedIdeInlayHint (..),
    EmbedIdePosition (..),
    EmbedIdeRange (..),
    ideDocumentSymbols,
    ideInlayHints,
  )
import Golem.Evaluate.Explain (codeDescriptionUrl)
import Golem.Lsp.BookPdf
import Golem.Lsp.Features qualified as F
import Golem.Lsp.FileMove qualified as Move
import Golem.Lsp.FileRename qualified as R
import Golem.Lsp.Projects qualified as P
import Golem.Lsp.Schedule (Asked, newAsked, noneAsked, whileAsked)
import Golem.Lsp.SheetFirst
import Golem.Lsp.SheetPdf
import Golem.Lsp.Workspace
import Golem.Parser (noDelimiters)
import Golem.Project.Paths (findProjectRoot, normalizeRelative, pathErrorMessage, resolveInRoot)
import Golem.Syntax qualified as S
import Language.LSP.Logging (defaultClientLogger)
import Language.LSP.Protocol.Message
import Language.LSP.Protocol.Types
import Language.LSP.Server
import Language.LSP.VFS (VFS (..), VirtualFile (_lsp_version), virtualFileText)
import Prettyprinter (pretty, viaShow)
import System.Directory (canonicalizePath, doesFileExist, doesPathExist, makeAbsolute)
import System.FilePath (dropTrailingPathSeparator, makeRelative, normalise, takeDirectory, takeExtension, takeFileName, (</>))
import System.IO (BufferMode (..), Handle, hFlush, hPutStrLn, hSetBuffering, hSetEncoding, stderr, stdin, stdout, utf8)

newtype State = State {stRoot :: FilePath}

-- | The nearest directory upwards that has manifest.toml, or the directory itself when none has (root ADR 0417).
findRoot :: FilePath -> IO FilePath
findRoot dir0 = do
  dir <- makeAbsolute dir0
  fromMaybe dir <$> findProjectRoot dir

-- | Waits this long after the last change before evaluating (golem-lsp ADR 0005).
debounceMicros :: Int
debounceMicros = 100000

-- | The functions that set PDFs, which the caller of the server gives.
data Typesetters = Typesetters
  { -- | one sheet, for golem/sheetPdf (root ADR 0830)
    tsSheet :: !(Maybe SheetTypesetter),
    -- | the whole book, for golem/bookPdf (root ADR 0897)
    tsBook :: !(Maybe BookSetter)
  }

runGolemLsp :: F.FontMetadataReader -> Typesetters -> IO Int
runGolemLsp readMetadata typesetters = runGolemLspWithHandles readMetadata typesetters stdin stdout

{- | The server over the given input and output. Messages pass through
'rewriteInitializeResponse' until the initialize response has been
rewritten; the header is added afterwards, since the length may change.
Without a function that sets a sheet, golem/sheetPdf is refused (root ADR 0830),
and without one that sets the book, golem/bookPdf is (root ADR 0897).
-}
runGolemLspWithHandles :: F.FontMetadataReader -> Typesetters -> Handle -> Handle -> IO Int
runGolemLspWithHandles readMetadata typesetters hin hout = do
  hSetBuffering hin NoBuffering
  hSetEncoding hin utf8
  hSetBuffering hout NoBuffering
  hSetEncoding hout utf8
  encVar <- newTVarIO F.Utf16
  initIdVar <- newTVarIO Nothing
  rewritten <- newTVarIO False
  moveWorkspace <- newTVarIO Nothing
  books <- traverse (newBooks lastMajorCollection) (tsBook typesetters)
  def <- serverDefinition readMetadata (tsSheet typesetters) books encVar initIdVar moveWorkspace
  let rewrite out = do
        done <- readTVarIO rewritten
        if done
          then pure out
          else do
            mid <- readTVarIO initIdVar
            enc <- readTVarIO encVar
            registration <- readTVarIO moveWorkspace
            let version = maybe Move.MoveV1 fst registration
            case mid >>= \i -> rewriteInitializeResponse version typesetters i enc out of
              Just out' -> atomically (writeTVar rewritten True) >> pure out'
              Nothing -> pure out
  runServerWithConfig
    ServerConfig
      { ioLogger = ioLog,
        lspLogger = L.cmap (fmap (T.pack . show . pretty)) defaultClientLogger <> L.hoistLogAction liftIO ioLog,
        inwards = BS.hGetSome hin defaultChunkSize,
        outwards = \out -> do
          out' <- rewrite out
          BSL.hPut hout (prependHeader out')
          hFlush hout,
        prepareOutwards = id,
        parseInwards = parseHeaders
      }
    def
  where
    -- the same as the lsp package's runServer: every log line to stderr
    ioLog :: LogAction IO (WithSeverity LspServerLog)
    ioLog = L.cmap (\l -> show ("[" <> viaShow (L.getSeverity l) <> "] " <> pretty (L.getMsg l))) L.logStringStderr

{- | Sets @capabilities.positionEncoding@ of the initialize response with
the given id to the negotiated encoding, and announces Golem's
experimental capabilities, the routing of each document to its project
among them (root ADR 0595), and the PDFs of a sheet and of the book when the
server can set them (root ADR 0830, root ADR 0897). Anything else is 'Nothing'.
-}
rewriteInitializeResponse :: Move.MoveVersion -> Typesetters -> LspId Method_Initialize -> F.Encoding -> BSL.ByteString -> Maybe BSL.ByteString
rewriteInitializeResponse version typesetters lid enc bytes = do
  J.Object msg <- J.decode bytes
  i <- KM.lookup "id" msg
  guard (i == J.toJSON lid)
  J.Object result <- KM.lookup "result" msg
  J.Object caps <- KM.lookup "capabilities" result
  let caps' =
        KM.insert "experimental" (J.object ["golem" J..= J.object (["planFileMove" J..= Move.moveVersionNumber version, "planMovedReferences" J..= (1 :: Int), "multiRoot" J..= (1 :: Int)] <> ["sheetPdf" J..= (1 :: Int) | isJust (tsSheet typesetters)] <> ["bookPdf" J..= (1 :: Int) | isJust (tsBook typesetters)])]) $
          KM.insert "positionEncoding" (J.toJSON (F.encodingKind enc)) caps
      result' = KM.insert "capabilities" (J.Object caps') result
  pure (J.encode (J.Object (KM.insert "result" (J.Object result') msg)))

-- | The registration of the watched files (golem-eval ADR 0004).
type WatchToken = RegistrationToken Method_WorkspaceDidChangeWatchedFiles

{- | One project of the connection and everything kept for it (root ADR
0595): its workspace, the generation of its changes, the changes not yet
evaluated, the diagnostics last published and the table files it wants
watched. A client that registers no folders has one, without an owner.
-}
data Proj = Proj
  { pjOwner :: !(Maybe P.Owner),
    pjEpoch :: !Int,
    pjRoot :: !FilePath,
    pjWs :: !(TVar (Maybe Workspace)),
    pjGen :: !(TVar Int),
    pjDirty :: !(TVar (Set.Set FilePath)),
    pjPub :: !(TVar (Map.Map FilePath [Diagnostic])),
    pjWant :: !(TVar (Set.Set FilePath)),
    pjLock :: !(MVar ()),
    pjPlot :: !(TVar (Maybe FilePath)),
    pjWiki :: !(TVar (Maybe (FilePath, [(FilePath, Maybe Text)]))),
    -- | the PDF of a sheet that is being made, by its request (root ADR 0830)
    pjSheets :: !(Jobs J.Value),
    -- | the PDF of the book that is being made, by its request: one of a sheet does not stop it, nor it one of a sheet (root ADR 0897)
    pjBooks :: !(Jobs J.Value),
    -- | the requests that evaluate their sheets before the whole book (root ADR 0872)
    pjAsked :: !Asked,
    -- | the evaluation of the whole book that goes on, once S0 of it can start
    pjRun :: !(TVar (Maybe Run)),
    -- | whether a PDF whose numbers are not of the whole book was given since the evaluation that goes on started
    pjOwed :: !(TVar Bool),
    -- | the publication that the client chose last, also before the project is evaluated by it (root ADR 0848)
    pjChosen :: !(TVar (Maybe FilePath)),
    -- | the numbers of the last evaluation of the whole book that made one, by the publications
    pjRecord :: !(TVar (Map.Map (Maybe FilePath) (Numbering T.Text)))
  }

newProj :: Maybe P.Owner -> Int -> FilePath -> Maybe J.Value -> IO Proj
newProj owner epoch root options =
  Proj owner epoch root
    <$> newTVarIO Nothing
    <*> newTVarIO 0
    <*> newTVarIO Set.empty
    <*> newTVarIO Map.empty
    <*> newTVarIO Set.empty
    <*> newMVar ()
    <*> newTVarIO (options >>= alephPlot root)
    <*> newTVarIO (options >>= alephWiki root)
    <*> newJobs
    <*> newJobs
    <*> newAsked
    <*> newTVarIO Nothing
    <*> newTVarIO False
    <*> newTVarIO Nothing
    <*> newTVarIO Map.empty

{- | The connection: whether the client registers workspace folders, the
single project otherwise, the registry and the projects by owner, and the
one registration of watched files that every project shares (the lsp
package keeps one handler per dynamically registered method).
-}
data Conn = Conn
  { cnMulti :: !(TVar Bool),
    cnSingle :: !(TVar (Maybe Proj)),
    cnRegistry :: !(TVar P.Registry),
    cnProjects :: !(TVar (Map.Map P.Owner Proj)),
    cnOptions :: !(TVar (Maybe J.Value)),
    cnLock :: !(MVar ()),
    cnWatch :: !(TVar (Maybe WatchToken, [FileSystemWatcher])),
    cnWatchLock :: !(MVar ()),
    -- | whether the client takes the PDF of a sheet before the whole book is evaluated (root ADR 0872)
    cnFirst :: !(TVar Bool),
    -- | the messages of such a client that wait for the whole book, in their order
    cnWork :: !(TQueue (IO ()))
  }

serverDefinition :: F.FontMetadataReader -> Maybe SheetTypesetter -> Maybe Books -> TVar F.Encoding -> TVar (Maybe (LspId Method_Initialize)) -> TVar (Maybe (Move.MoveVersion, FilePath)) -> IO (ServerDefinition ())
serverDefinition readMetadata typesetter books encVar initIdVar moveWorkspace = do
  conn <- Conn <$> newTVarIO False <*> newTVarIO Nothing <*> newTVarIO P.emptyRegistry <*> newTVarIO Map.empty <*> newTVarIO Nothing <*> newMVar () <*> newTVarIO (Nothing, []) <*> newMVar () <*> newTVarIO False <*> newTQueueIO
  pure $
    ServerDefinition
      { parseConfig = const (const (Right ())),
        onConfigChange = const (pure ()),
        defaultConfig = (),
        configSection = "golem",
        -- called before the lsp package sends the initialize response
        doInitialize = \env (TRequestMessage _ lid _ params) -> do
          let options = initializationOptions params
              multi = registersFolders params
              first = takesProvisionalNumbers params
          when first (void (forkIO (runWork (cnWork conn))))
          atomically $ do
            writeTVar (cnFirst conn) first
            writeTVar moveWorkspace (Move.fileMoveRegistration (J.toJSON params))
            writeTVar encVar (F.chooseEncoding (offeredEncodings params))
            writeTVar initIdVar (Just lid)
            writeTVar (cnOptions conn) options
            writeTVar (cnMulti conn) multi
          if multi
            then do
              folders <- initialFolders params (resRootPath env)
              atomically (modifyTVar' (cnRegistry conn) (\r -> r {P.rgFolders = Set.fromList folders}))
            else do
              root <- findRoot (fromMaybe "." (resRootPath env))
              proj <- newProj Nothing 0 root options
              atomically (writeTVar (cnSingle conn) (Just proj))
          pure (Right env),
        staticHandlers = \caps -> handlers readMetadata typesetter books (supportsPrepareRename caps) encVar conn moveWorkspace,
        interpretHandler = \env -> Iso (runLspT env) liftIO,
        options =
          defaultOptions
            { optTextDocumentSync = Just (TextDocumentSyncOptions (Just True) (Just TextDocumentSyncKind_Full) Nothing Nothing Nothing),
              optCompletionTriggerCharacters = Just ['[', ' '],
              optCodeActionKinds = Just [CodeActionKind_RefactorRewrite, CodeActionKind_QuickFix],
              optWorkspaceWillRenameFileOperationRegistrationOptions = Just renameFilter,
              optWorkspaceDidRenameFileOperationRegistrationOptions = Just renameFilter
            }
      }

renameFilter :: FileOperationRegistrationOptions
renameFilter = FileOperationRegistrationOptions [FileOperationFilter (Just "file") (FileOperationPattern "**/*" Nothing Nothing)]

initializationOptions :: InitializeParams -> Maybe J.Value
initializationOptions InitializeParams {_initializationOptions = o} = o

{- | Whether the client declares
@capabilities.experimental.golem.provisionalNumbers@ (root ADR 0872).
-}
takesProvisionalNumbers :: InitializeParams -> Bool
takesProvisionalNumbers InitializeParams {_capabilities = ClientCapabilities {_experimental = given}} = declared == Just (J.Bool True)
  where
    declared = do
      J.Object experimental <- given
      J.Object golem <- KM.lookup "golem" experimental
      KM.lookup "provisionalNumbers" golem

-- | Handles the messages that wait for the whole book, one after another.
runWork :: TQueue (IO ()) -> IO ()
runWork queue = forever $ do
  act <- atomically (readTQueue queue)
  ended <- try act :: IO (Either SomeException ())
  either (hPutStrLn stderr . displayException) pure ended

-- | The root and the publication file of golem/setPublication; null is Nothing (root ADR 0848).
publicationParams :: J.Value -> Maybe (FilePath, Maybe FilePath)
publicationParams params = do
  J.Object fields <- pure params
  J.String root <- KM.lookup "root" fields
  path <- uriToFilePath (Uri root)
  publication <-
    KM.lookup "publication" fields >>= \case
      J.Null -> Just Nothing
      J.String p -> Just (Just (T.unpack p))
      _ -> Nothing
  pure (path, publication)

-- | Whether the client declares @capabilities.workspace.workspaceFolders@ (root ADR 0595).
registersFolders :: InitializeParams -> Bool
registersFolders InitializeParams {_capabilities = ClientCapabilities {_workspace = Just WorkspaceClientCapabilities {_workspaceFolders = Just True}}} = True
registersFolders _ = False

{- | The folders of @initialize@: its @workspaceFolders@; without the
array, the root the client gives as one folder, or none (root ADR 0595).
-}
initialFolders :: InitializeParams -> Maybe FilePath -> IO [FilePath]
initialFolders InitializeParams {_workspaceFolders = folders} root = case folders of
  Just (InL fs) -> catMaybes <$> mapM (\(WorkspaceFolder u _) -> traverse normalPath (uriToFilePath u)) fs
  _ -> maybe (pure []) (fmap pure . normalPath) root

-- | An absolute path without @.@ components and without a trailing separator.
normalPath :: FilePath -> IO FilePath
normalPath p = dropTrailingPathSeparator . normalise <$> makeAbsolute p

-- | Aleph identifies its plot explicitly; other clients' CSV files stay text.
alephPlot :: FilePath -> J.Value -> Maybe FilePath
alephPlot root options = do
  J.Object fields <- pure options
  J.Object aleph <- KM.lookup "aleph" fields
  J.String plotUri <- KM.lookup "plotCsv" aleph
  path <- uriToFilePath (Uri plotUri)
  guard (makeRelative root path == "plot.csv")
  pure "plot.csv"

{- | Aleph supplies the complete set of visible sheets for one workspace.
Absence of any field leaves Wiki links disabled for this client.
-}
alephWiki :: FilePath -> J.Value -> Maybe (FilePath, [(FilePath, Maybe Text)])
alephWiki root options = do
  J.Object fields <- pure options
  J.Object aleph <- KM.lookup "aleph" fields
  J.String workspaceUri <- KM.lookup "workspaceUri" aleph
  workspace <- uriToFilePath (Uri workspaceUri)
  guard (within workspace root)
  raw <- KM.lookup "wikiSheets" aleph
  J.Success entries <- pure (J.fromJSON raw :: J.Result [J.Value])
  sheets <- traverse (sheet workspace) entries
  pure (workspace, sheets)
  where
    within base path = either (const False) (const True) (normalizeRelative (makeRelative base path)) || base == path
    sheet workspace (J.Object fields) = do
      J.String uri <- KM.lookup "uri" fields
      path <- uriToFilePath (Uri uri)
      guard (within workspace path)
      title <- case KM.lookup "title" fields of
        Just (J.String value) -> Just (Just value)
        Just J.Null -> Just Nothing
        _ -> Nothing
      pure (makeRelative workspace path, title)
    sheet _ _ = Nothing

{- | A rename source and its destination parent must resolve inside the
project. This also rejects a symlink that leads out of the project.
-}
safeRenamePair :: FilePath -> (FilePath, FilePath) -> IO Bool
safeRenamePair root (from, to) = do
  result <- try $ do
    oldExists <- doesPathExist (root </> from)
    parentExists <- doesPathExist (root </> takeDirectory to)
    if not oldExists || not parentExists
      then pure False
      else do
        canonicalRoot <- canonicalizePath root
        canonicalOld <- canonicalizePath (root </> from)
        canonicalParent <- canonicalizePath (root </> takeDirectory to)
        let inside path =
              path == canonicalRoot
                || case normalizeRelative (makeRelative canonicalRoot path) of
                  Right relative -> relative /= ""
                  Left _ -> False
        pure (inside canonicalOld && inside canonicalParent)
  pure (fromRight False (result :: Either IOException Bool))

-- | @capabilities.general.positionEncodings@ of the initialize request.
offeredEncodings :: InitializeParams -> Maybe [PositionEncodingKind]
offeredEncodings (InitializeParams _ _ _ _ _ _ (ClientCapabilities _ _ _ _ general _) _ _ _) =
  general >>= \(GeneralClientCapabilities _ _ _ encs) -> encs

supportsPrepareRename :: ClientCapabilities -> Bool
supportsPrepareRename (ClientCapabilities _ (Just TextDocumentClientCapabilities {_rename = Just RenameClientCapabilities {_prepareSupport = Just True}}) _ _ _ _) = True
supportsPrepareRename _ = False

supportsConfiguration :: ClientCapabilities -> Bool
supportsConfiguration (ClientCapabilities (Just WorkspaceClientCapabilities {_configuration = Just True}) _ _ _ _ _) = True
supportsConfiguration _ = False

{- | What the server reads from the disk for the registry (root ADR 0595):
the directories with manifest.toml above the folders, the documents and
the live projects, and the documents whose real path leaves the folder
that contains them.
-}
gatherFacts :: P.Registry -> [FilePath] -> IO P.Facts
gatherFacts reg docs = do
  let roots = [P.ownerRoot o | o <- Map.keys (P.rgLive reg)]
      dirs = Set.fromList (concatMap P.ancestors (Set.toList (P.rgFolders reg) <> map takeDirectory docs <> roots))
  manifests <- Set.fromList <$> filterM (\d -> doesFileExist (d </> "manifest.toml")) (Set.toList dirs)
  let scopes = Set.toList (P.scopesOf (P.Facts manifests Set.empty) (P.rgFolders reg))
  escaped <- filterM (escapes scopes) docs
  pure (P.Facts manifests (Set.fromList escaped))
  where
    escapes scopes doc = case [s | s <- scopes, P.within s doc] of
      [] -> pure False
      containing -> do
        r <- try $ do
          real <- canonicalizePath doc
          bases <- mapM canonicalizePath containing
          pure (not (any (`P.within` real) bases))
        pure (fromRight True (r :: Either IOException Bool))

handlers :: F.FontMetadataReader -> Maybe SheetTypesetter -> Maybe Books -> Bool -> TVar F.Encoding -> Conn -> TVar (Maybe (Move.MoveVersion, FilePath)) -> Handlers (LspM ())
handlers readMetadata typesetter books prepareSupported encVar conn moveWorkspace =
  mconcat
    [ notificationHandler SMethod_Initialized $ \_ -> do
        multi <- liftIO (readTVarIO (cnMulti conn))
        if multi
          then reconcileNow >> void refreshWatch
          else withSingle opening,
      -- removals, then additions; the owners are decided again (root ADR 0595)
      notificationHandler SMethod_WorkspaceDidChangeWorkspaceFolders $ \(TNotificationMessage _ _ (DidChangeWorkspaceFoldersParams (WorkspaceFoldersChangeEvent added removed))) -> do
        multi <- liftIO (readTVarIO (cnMulti conn))
        when multi $ do
          let paths fs = liftIO (catMaybes <$> mapM (\(WorkspaceFolder u _) -> traverse normalPath (uriToFilePath u)) fs)
          gone <- paths removed
          new <- paths added
          liftIO (atomically (modifyTVar' (cnRegistry conn) (\r -> r {P.rgFolders = P.changeFolders gone new (P.rgFolders r)})))
          reconcileNow,
      notificationHandler SMethod_TextDocumentDidOpen $ \(TNotificationMessage _ _ (DidOpenTextDocumentParams (TextDocumentItem uri _ _ _))) -> do
        multi <- liftIO (readTVarIO (cnMulti conn))
        if multi
          then forM_ (uriToFilePath uri) $ \raw -> do
            d <- liftIO (normalPath raw)
            liftIO (atomically (modifyTVar' (cnRegistry conn) (P.openDocument d)))
            reconcileNow
          else changed uri,
      notificationHandler SMethod_TextDocumentDidChange $ \(TNotificationMessage _ _ (DidChangeTextDocumentParams (VersionedTextDocumentIdentifier uri _) _)) ->
        changed uri,
      notificationHandler SMethod_TextDocumentDidSave $ \_ -> pure (),
      notificationHandler SMethod_WorkspaceDidChangeConfiguration $ \_ -> pure (),
      -- the lsp package does not cancel; nothing to log (golem-lsp ADR 0006)
      -- only the PDFs take long enough to be stopped (root ADR 0830, root ADR 0897)
      notificationHandler SMethod_CancelRequest $ \(TNotificationMessage _ _ (CancelParams asked)) -> liftIO $ do
        projects <- currentProjects =<< readTVarIO (cnMulti conn)
        forM_ projects $ \proj -> forM_ [pjSheets proj, pjBooks proj] $ \jobs -> stopJobs jobs (== J.toJSON asked),
      requestHandler (SMethod_CustomMethod (Proxy @"golem/sheetPdf")) $ \(TRequestMessage _ lid _ params) respond -> do
        env <- getLspEnv
        let refuse code message = respond (Left (TResponseError code message Nothing))
        case (typesetter, sheetParams params) of
          (Nothing, _) -> refuse (InR ErrorCodes_MethodNotFound) "golem/sheetPdf には対応していません"
          (_, Left why) -> refuse (InR ErrorCodes_InvalidParams) (T.pack why)
          (Just setSheet, Right ask) ->
            route (Uri (spUri ask)) >>= \case
              Nothing -> refuse (InR ErrorCodes_InvalidRequest) "プロジェクトのファイルではありません"
              Just (proj, sheet) -> liftIO $ replaceJob (pjSheets proj) (J.toJSON lid) (sheetJob env setSheet proj sheet ask) $ \ended ->
                runLspT env $ case ended of
                  Right (Right (answer, early)) -> do
                    respond (Right (anResult answer))
                    when (anWritten answer) (forM_ early (oweRefresh proj))
                  Right (Left reasons) -> respond (Left (TResponseError (InL LSPErrorCodes_RequestFailed) (T.intercalate "\n" reasons) (Just (J.toJSON reasons))))
                  Left failure -> case fromException failure of
                    Just ThreadKilled -> refuse (InL LSPErrorCodes_RequestCancelled) "取り消しました"
                    _ -> refuse (InR ErrorCodes_InternalError) (T.pack (displayException failure)),
      requestHandler (SMethod_CustomMethod (Proxy @"golem/bookPdf")) $ \(TRequestMessage _ lid _ params) respond -> do
        env <- getLspEnv
        let refuse code message = respond (Left (TResponseError code message Nothing))
        case (books, bookParams params) of
          (Nothing, _) -> refuse (InR ErrorCodes_MethodNotFound) "golem/bookPdf には対応していません"
          (_, Left why) -> refuse (InR ErrorCodes_InvalidParams) (T.pack why)
          (Just shelf, Right ask) -> do
            found <- maybe (pure Nothing) (projectAt <=< liftIO . normalPath) (uriToFilePath (Uri (bpRoot ask)))
            case found of
              Nothing -> refuse (InR ErrorCodes_InvalidRequest) "プロジェクトのフォルダではありません"
              -- the state is replaced with the response, where the job is not stopped any more: a client that is told it was has the build before
              Just proj -> liftIO $ replaceJob (pjBooks proj) (J.toJSON lid) (bookJob env shelf proj ask) $ \ended -> do
                answer <- either (pure . Left) (fmap Right . sequence) ended
                runLspT env $ case answer of
                  Right (Right result) -> respond (Right result)
                  Right (Left reasons) -> respond (Left (TResponseError (InL LSPErrorCodes_RequestFailed) (T.intercalate "\n" reasons) (Just (J.toJSON reasons))))
                  Left failure -> case fromException failure of
                    Just ThreadKilled -> refuse (InL LSPErrorCodes_RequestCancelled) "取り消しました"
                    _ -> refuse (InR ErrorCodes_InternalError) (T.pack (displayException failure)),
      {- the publication that a project is read by, until the next one or null
      (root ADR 0848). From the request on, a sheet is not set before the
      whole book from an evaluation by another; the evaluation itself is in
      turn (root ADR 0872) -}
      requestHandler (SMethod_CustomMethod (Proxy @"golem/setPublication")) $ \(TRequestMessage _ _ _ params) respond -> do
        let invalid why = respond (Left (TResponseError (InR ErrorCodes_InvalidParams) why Nothing))
        case publicationParams params of
          Nothing -> invalid "golem/setPublication takes {root: URI, publication: path | null}"
          Just (rootPath, given) -> do
            root <- liftIO (normalPath rootPath)
            found <- projectAt root
            case (found, traverse (normalizeRelative . makeRelative root) given) of
              (Nothing, _) -> invalid "root is not a project of this connection"
              (_, Left e) -> invalid ("publication: " <> T.pack (pathErrorMessage e))
              (Just proj, Right publication) -> do
                liftIO (atomically (writeTVar (pjChosen proj) publication))
                liftIO (forM_ books (`allowState` bookKey proj))
                inTurn $ do
                  serially proj $ do
                    flushChanges proj
                    withWs proj $ \ws -> do
                      ws' <- liftIO (selectPublication publication ws)
                      commit proj Set.empty ws'
                  respond (Right J.Null)
    ]
    -- what a client that takes a sheet before the whole book sends else waits for it on a thread of its own, in order (root ADR 0872)
    <> mapHandlers
      (\handle message respond -> inTurn (handle message respond))
      (\handle message -> inTurn (handle message))
      ( mconcat
          [ {- the editor's text now, parsed on a thread of its own (golem-lsp ADR
            0006); the workspace's CST when it has the same text -}
            requestHandler SMethod_TextDocumentSemanticTokensFull $ \(TRequestMessage _ _ _ (SemanticTokensParams _ _ (TextDocumentIdentifier docUri))) respond -> do
              enc <- encoding
              routed <- route docUri
              mvf <- getVirtualFile (toNormalizedUri docUri)
              env <- getLspEnv
              let version = _lsp_version <$> mvf
                  empty = SemanticTokens Nothing []
                  {- every number computed here: a thunk in the response would be
                  computed by the thread that sends the responses, and hold up
                  the responses after it -}
                  answer proj toks = do
                    let r = fromRight empty (makeSemanticTokens defaultSemanticTokensLegend toks)
                        SemanticTokens _ ds = r
                    _ <- evaluate (foldl' (+) 0 ds)
                    -- no answer from a project that is no longer the document's (root ADR 0595 I4)
                    ok <- runLspT env $ do
                      owned <- documentCurrent proj docUri
                      -- with folders, also the version the tokens were computed for
                      now <- fmap _lsp_version <$> getVirtualFile (toNormalizedUri docUri)
                      pure (owned && (isNothing (pjOwner proj) || now == version))
                    runLspT env (respond (Right (InL (if ok then r else empty))))
              case (routed, virtualFileText <$> mvf) of
                (Just (proj, p), Just text)
                  | takeExtension p == ".gm" -> do
                      mws <- liftIO (readTVarIO (pjWs proj))
                      void . liftIO . forkIO $ do
                        let cached = do
                              src <- mws >>= (`sourceOf` p)
                              guard (srcText src == text)
                              pure (srcCst src)
                            toks = maybe (F.semanticTokens enc (maybe noDelimiters sourceSyntax mws) text) (F.semanticTokensOf enc text) cached
                        answer proj toks
                  -- a .emet, from tett23/emet (docs/adr/0170, root ADR 0733)
                  | isEmet p -> void . liftIO . forkIO $ do
                      toks <- F.emetSemanticTokens enc text
                      answer proj toks
                _ -> respond (Right (InL empty)),
            notificationHandler SMethod_TextDocumentDidClose $ \(TNotificationMessage _ _ (DidCloseTextDocumentParams (TextDocumentIdentifier uri))) -> unlessReopened uri $ do
              routed <- routeFile uri
              -- it can be opened again while this waits for the lock, and what was typed since is evaluated then
              forM_ routed $ \(proj, p) -> serially proj $ unlessReopened uri $ withWs proj $ \ws -> do
                ws' <- liftIO (closeFile ws (chosenPath ws p))
                commit proj Set.empty ws'
              multi <- liftIO (readTVarIO (cnMulti conn))
              when multi $ forM_ (uriToFilePath uri) $ \raw -> do
                d <- liftIO (normalPath raw)
                liftIO (atomically (modifyTVar' (cnRegistry conn) (P.closeDocument d)))
                reconcileNow,
            requestHandler (SMethod_CustomMethod (Proxy @"golem/planFileMove")) $ \(TRequestMessage _ _ _ params) respond -> do
              enc <- encoding
              registration <- liftIO (readTVarIO moveWorkspace)
              chosen <- chosenSettings
              result <- liftIO $ case registration of
                Just (Move.MoveV2, root) -> Move.planFileMoveVersion Move.MoveV2 enc chosen (Just root) params
                _ -> Move.planFileMove enc chosen (snd <$> registration) params
              respond (either (Left . TResponseError (InR ErrorCodes_InvalidRequest) "Cannot plan file move" . Just) Right result),
            requestHandler (SMethod_CustomMethod (Proxy @"golem/planMovedReferences")) $ \(TRequestMessage _ _ _ params) respond -> do
              enc <- encoding
              registration <- liftIO (readTVarIO moveWorkspace)
              let legacy = do
                    (Move.MoveV1, root) <- registration
                    pure root
              chosen <- chosenSettings
              result <- liftIO (Move.planMovedReferences enc chosen legacy params)
              respond (either (Left . TResponseError (InR ErrorCodes_InvalidRequest) "Cannot plan moved references" . Just) Right result),
            requestHandler SMethod_WorkspaceWillRenameFiles $ \(TRequestMessage _ _ _ (RenameFilesParams renames)) respond -> do
              enc <- encoding
              grouped <- renameGroups renames
              case grouped of
                Left err -> respond (Left (TResponseError (InR ErrorCodes_InvalidRequest) (T.pack err) Nothing))
                Right groups -> do
                  safeRenames <- liftIO (and <$> sequence [safeRenamePair (pjRoot proj) pair | (proj, pairs) <- groups, pair <- pairs])
                  planned <- forM groups $ \(proj, pairs) -> do
                    mws <- liftIO (readTVarIO (pjWs proj))
                    case mws of
                      Nothing -> pure Nothing
                      Just ws -> Just <$> planRenames enc proj ws pairs
                  case (sequence planned, safeRenames) of
                    (Nothing, _) -> respond (Right (InR Null))
                    (_, False) -> respond (Right (InR Null))
                    (Just results, True) -> case sequence results of
                      Left err -> respond (Left (TResponseError (InR ErrorCodes_InvalidRequest) (T.pack err) Nothing))
                      Right docs -> case [InL doc | Just doc <- concat docs] of
                        [] -> respond (Right (InR Null))
                        edits -> respond (Right (InL (WorkspaceEdit Nothing (Just edits) Nothing))),
            notificationHandler SMethod_WorkspaceDidRenameFiles $ \(TNotificationMessage _ _ (RenameFilesParams renames)) -> do
              grouped <- renameGroups renames
              forM_ (fromRight [] grouped) $ \(proj, pairs) ->
                serially proj $ withWs proj $ \ws -> do
                  ws' <- liftIO (renameWorkspace ws pairs)
                  commit proj Set.empty ws',
            requestHandler SMethod_TextDocumentDefinition $ \(TRequestMessage _ _ _ (DefinitionParams doc pos _ _)) respond -> do
              enc <- encoding
              r <- atPosition doc pos $ \ws p off ->
                map (toLocation ws) <$> liftIO (F.definitionIO ws p off)
              respond (Right (InR (InL (maybe [] (map (toLink enc)) r)))),
            requestHandler SMethod_TextDocumentTypeDefinition $ \(TRequestMessage _ _ _ (TypeDefinitionParams (TextDocumentIdentifier uri) pos _ _)) respond -> do
              enc <- encoding
              routed <- route uri
              locations <- case routed of
                Just (proj, p) -> do
                  mws <- liftIO (readTVarIO (pjWs proj))
                  case mws of
                    Nothing -> pure []
                    Just ws -> do
                      let st = State (pjRoot proj)
                      -- The editor can be ahead of the debounced evaluator, including
                      -- in a type's declaring file. Do not use the old ranges then.
                      current <- and <$> mapM (matchesWorkspaceText st ws) (Set.toList (Set.fromList (p : emetSourceFiles ws)))
                      if not current
                        then pure []
                        else case navigationText ws p >>= \text -> F.fromLineCol enc (S.mkLineIndex text) (fromPosition pos) of
                          Nothing -> pure []
                          Just off -> do
                            locs <- liftIO (F.typeDefinitionIO ws p off)
                            pure
                              [ Location (fileUri ws target) (rangeWith enc (S.mkLineIndex targetText) start end)
                              | F.Location target start end <- locs,
                                Just targetText <- [navigationText ws target]
                              ]
                _ -> pure []
              respond (Right (InL (Definition (InR locations)))),
            requestHandler SMethod_TextDocumentReferences $ \(TRequestMessage _ _ _ (ReferenceParams doc pos _ _ _)) respond -> do
              enc <- encoding
              r <- atPosition doc pos $ \ws p off -> map (toLspLocation enc . toLocation ws) <$> liftIO (F.referencesIO ws p off)
              respond (Right (InL (fromMaybe [] r))),
            if prepareSupported then prepareRenameHandler else mempty,
            requestHandler SMethod_TextDocumentRename $ \(TRequestMessage _ _ _ (RenameParams _ doc pos newName)) respond -> do
              r <- withRenameTarget doc pos $ \enc wsAt target -> do
                renamed <- liftIO $ case target of
                  Left err -> pure (Left err)
                  Right t -> F.runRenameIO t newName
                case renamed of
                  Left err -> pure (Left err)
                  Right edits -> fmap (toEditWith . (renameEdits enc wsAt edits <>)) <$> renameInRoot enc (fst wsAt) newName edits
              case r of
                Just (Right edit) -> respond (Right (InL edit))
                Just (Left e) -> respond (Left (TResponseError (InR ErrorCodes_InvalidRequest) (F.renameMessage e) Nothing))
                Nothing -> respond (Right (InR Null)),
            requestHandler SMethod_TextDocumentCompletion $ \(TRequestMessage _ _ _ (CompletionParams doc pos _ _ _)) respond -> do
              let TextDocumentIdentifier docUri = doc
              routed <- route docUri
              r <- case routed of
                {- style.toml and preflight.toml (docs/adr ADR 0169): the text the
                editor has now, which the workspace gets only after the pause -}
                Just (_, p) | F.isSettingsFile p -> do
                  enc <- encoding
                  mvf <- getVirtualFile (toNormalizedUri docUri)
                  pure $ do
                    text <- virtualFileText <$> mvf
                    off <- F.fromLineCol enc (S.mkLineIndex text) (fromPosition pos)
                    pure (F.tomlFileCompletions p text off)
                _ -> atPosition doc pos $ \ws p off -> do
                  cs <- liftIO (F.completionsIO ws p off)
                  fontCandidates <- liftIO (F.fontMetadataCompletions readMetadata ws p off)
                  pure (cs <> fontCandidates)
              caps <- getClientCapabilities
              respond (Right (InL (maybe [] (map (completionItem (supportsSnippets caps))) r))),
            requestHandler SMethod_TextDocumentCodeAction $ \(TRequestMessage _ _ _ (CodeActionParams _ _ (TextDocumentIdentifier uri) selection@(Range a b) (CodeActionContext diagnostics only _))) respond -> do
              enc <- encoding
              mvf <- getVirtualFile (toNormalizedUri uri)
              routed <- route uri
              mws <- maybe (pure Nothing) (liftIO . readTVarIO . pjWs . fst) routed
              let kind = CodeActionKind_RefactorRewrite
                  action = do
                    guard (maybe True (any (`elem` [CodeActionKind_Empty, CodeActionKind_Refactor, kind])) only)
                    guard (S.lcLine (fromPosition a) == S.lcLine (fromPosition b))
                    ws <- mws
                    (_, path) <- routed
                    src <- sourceOf ws path
                    let text = maybe (srcText src) virtualFileText mvf
                        li = S.mkLineIndex text
                    start <- exactOffset enc li a
                    end <- exactOffset enc li b
                    replacement <- F.rubyEdit (sourceSyntax ws) src text start end
                    let edit = WorkspaceEdit (Just (Map.singleton uri [TextEdit selection replacement])) Nothing Nothing
                    pure (InR (CodeAction "仮の読みでルビを付ける" (Just kind) Nothing Nothing Nothing (Just edit) Nothing Nothing))
              case (routed >>= \(proj, p) -> (proj,) <$> either (const Nothing) Just (normalizeRelative p), mvf) of
                (Just (proj, path), Just vf)
                  | isEmet path,
                    maybe True (any (`elem` [CodeActionKind_Empty, CodeActionKind_QuickFix])) only -> do
                      env <- getLspEnv
                      void . liftIO . forkIO . runLspT env $ do
                        actions <- emetActions mws enc uri path vf selection diagnostics
                        ok <- documentCurrent proj uri
                        respond (Right (InL (if ok then map InR actions else [])))
                _ -> respond (Right (InL (maybe [] pure action))),
            requestHandler SMethod_TextDocumentHover $ \(TRequestMessage _ _ _ (HoverParams doc pos _)) respond -> do
              r <- atPosition doc pos $ \ws p off -> liftIO (F.hoverIO ws p off)
              respond (Right (maybe (InR Null) (\t -> InL (Hover (InL (MarkupContent MarkupKind_PlainText t)) Nothing)) (join r))),
            requestHandler SMethod_TextDocumentFormatting $ \(TRequestMessage _ _ _ (DocumentFormattingParams _ (TextDocumentIdentifier docUri) _)) respond -> do
              enc <- encoding
              routed <- route docUri
              mws <- maybe (pure Nothing) (liftIO . readTVarIO . pjWs . fst) routed
              edits <- case (mws, routed) of
                (Just ws, Just (_, p)) -> do
                  mNew <- liftIO (F.formattingIO ws p)
                  pure $ fromMaybe [] $ do
                    text <- (srcText <$> sourceOf ws p) <|> emetText ws p
                    new <- mNew
                    let end = F.toLineCol enc (lineIndexOf ws p) (byteLength text)
                    pure [TextEdit (Range (Position 0 0) (toPosition end)) new]
                _ -> pure []
              respond (Right (InL edits)),
            requestHandler SMethod_TextDocumentDocumentSymbol $ \(TRequestMessage _ _ _ (DocumentSymbolParams _ _ (TextDocumentIdentifier docUri))) respond -> do
              enc <- encoding
              routed <- route docUri
              mws <- maybe (pure Nothing) (liftIO . readTVarIO . pjWs . fst) routed
              mvf <- getVirtualFile (toNormalizedUri docUri)
              syms <- case routed of
                Just (_, p)
                  | isEmet p -> do
                      let mText = (virtualFileText <$> mvf) <|> (mws >>= (`emetText` p))
                      case mText of
                        Nothing -> pure []
                        Just text -> do
                          res <- liftIO (ideDocumentSymbols (Map.singleton p text) p)
                          pure $ case res of
                            Right ds -> map (emetSymbol enc (S.mkLineIndex text)) (filter (F.writtenIn text) ds)
                            Left _ -> []
                  | otherwise -> pure $ fromMaybe [] $ do
                      ws <- mws
                      _ <- sourceOf ws p
                      pure (map (symbol enc (lineIndexOf ws p)) (F.outline ws p))
                _ -> pure []
              respond (Right (InR (InL syms))),
            requestHandler SMethod_TextDocumentInlayHint $ \(TRequestMessage _ _ _ (InlayHintParams _ (TextDocumentIdentifier docUri) (Range startPos endPos))) respond -> do
              enc <- encoding
              routed <- route docUri
              hints <- case routed of
                Just (proj, p)
                  | isEmet p -> do
                      mws <- liftIO (readTVarIO (pjWs proj))
                      mvf <- getVirtualFile (toNormalizedUri docUri)
                      let baseFiles = maybe Map.empty F.emetProjectFiles mws
                          mText = (virtualFileText <$> mvf) <|> Map.lookup p baseFiles
                      case mText of
                        Nothing -> pure []
                        Just text -> do
                          let files = Map.insert p text baseFiles
                              li = S.mkLineIndex text
                              (sl, sc) = emetPosFromLsp enc li startPos
                              (el, ec) = emetPosFromLsp enc li endPos
                          res <- liftIO (ideInlayHints files p sl sc el ec)
                          pure $ case res of
                            Right hs -> map (emetInlayHint enc li) hs
                            Left _ -> []
                _ -> pure []
              respond (Right (InL hints)),
            -- the bodies between ::: lines (root ADR 0459)
            requestHandler SMethod_TextDocumentFoldingRange $ \(TRequestMessage _ _ _ (FoldingRangeParams _ _ (TextDocumentIdentifier docUri))) respond -> do
              routed <- route docUri
              mws <- maybe (pure Nothing) (liftIO . readTVarIO . pjWs . fst) routed
              let ranges = fromMaybe [] $ do
                    (_, p) <- routed
                    ws <- mws
                    src <- sourceOf ws p
                    pure [FoldingRange (fromIntegral a) Nothing (fromIntegral b) Nothing (Just FoldingRangeKind_Region) Nothing | (a, b) <- F.foldingRanges (srcCst src)]
              respond (Right (InL ranges))
          ]
      )
  where
    encoding = liftIO (readTVarIO encVar)
    withSingle k = liftIO (readTVarIO (cnSingle conn)) >>= maybe (pure ()) k
    -- at once, or for a client that takes a sheet before the whole book when what came before is done (root ADR 0872)
    inTurn act = do
      first <- liftIO (readTVarIO (cnFirst conn))
      env <- getLspEnv
      if first then liftIO (atomically (writeTQueue (cnWork conn) (runLspT env act))) else act
    -- a document that was opened again while its closing waited stays open
    unlessReopened uri act = do
      again <- isJust <$> getVirtualFile (toNormalizedUri uri)
      unless again act
    {- the first evaluation of a project: of a client that takes a sheet
    before the whole book on a thread of its own, which has the lock of the
    project from now on (root ADR 0872) -}
    opening proj = do
      first <- liftIO (readTVarIO (cnFirst conn))
      env <- getLspEnv
      let open runner = do
            ws <- liftIO (maybe openWorkspace openWorkspaceWith runner (pjRoot proj))
            commit proj Set.empty ws
          publish = atomically . writeTVar (pjRun proj) . Just
      if first
        then liftIO . mask_ $ do
          takeMVar (pjLock proj)
          void (forkIOWithUnmask (\unmask -> unmask (runLspT env (open (Just (startRun (mayGoOn proj) publish (openSheets env proj))))) `finally` putMVar (pjLock proj) ()))
        else serially proj (open Nothing)
    -- S0 of the whole book lets the requests go first, but for those that wait for the evaluation by another publication
    mayGoOn proj publication = noneAsked (pjAsked proj) `orElse` (readTVar (pjChosen proj) >>= check . (/= publication))
    -- the paths of the documents open in the editor, relative to the root of a project
    openSheets env proj = do
      VFS files <- runLspT env getVirtualFiles
      pure (Set.fromList [makeRelative (pjRoot proj) p | Just p <- map (uriToFilePath . fromNormalizedUri) (Map.keys files)])
    withWs proj k = liftIO (readTVarIO (pjWs proj)) >>= maybe (pure ()) k

    {- the project that answers for a URI and the path in its workspace,
    where the settings of a publication are manifest.toml and style.toml
    (root ADR 0848) -}
    route uri =
      routeFile uri >>= traverse (\(proj, p) -> (\mws -> (proj, maybe p (`chosenPath` p) mws)) <$> liftIO (readTVarIO (pjWs proj)))

    -- the files that the publications in use read as the settings of their projects (root ADR 0848)
    chosenSettings = liftIO $ do
      workspaces <- mapM (readTVarIO . pjWs) =<< currentProjects =<< readTVarIO (cnMulti conn)
      pure [(name, wsRoot ws </> chosenPath ws name) | Just ws <- workspaces, name <- ["manifest.toml", "style.toml"], chosenPath ws name /= name]

    -- the live project with this root, or the one that a document of its root would start
    projectAt root = do
      multi <- liftIO (readTVarIO (cnMulti conn))
      if not multi
        then do
          single <- liftIO (readTVarIO (cnSingle conn))
          own <- liftIO (traverse (normalPath . pjRoot) single)
          pure (guard (own == Just root) *> single)
        else do
          reg <- liftIO (readTVarIO (cnRegistry conn))
          let manifest = root </> "manifest.toml"
          facts <- liftIO (gatherFacts reg [manifest])
          if P.ownerOf facts (P.rgFolders reg) manifest == Just (P.Project root) then projectFor (P.Project root) else pure Nothing

    {- the project that answers for a URI and the path relative to its
    root: the single root of a client without folders, as before; with
    folders, the deepest project in the registered range, decided again
    when the disk says otherwise (root ADR 0595) -}
    routeFile uri = do
      multi <- liftIO (readTVarIO (cnMulti conn))
      if not multi
        then do
          single <- liftIO (readTVarIO (cnSingle conn))
          pure $ do
            proj <- single
            path <- uriToFilePath uri
            pure (proj, makeRelative (pjRoot proj) path)
        else case uriToFilePath uri of
          Nothing -> pure Nothing
          Just raw -> do
            d <- liftIO (normalPath raw)
            reg <- liftIO (readTVarIO (cnRegistry conn))
            facts <- liftIO (gatherFacts reg [d])
            let owner = P.ownerOf facts (P.rgFolders reg) d
            when (Map.member d (P.rgDocs reg) && Map.lookup d (P.rgDocs reg) /= Just owner) reconcileNow
            case owner of
              Nothing -> pure Nothing
              Just o -> do
                proj <- projectFor o
                pure ((\pr -> (pr, makeRelative (pjRoot pr) d)) <$> proj)

    -- the live project of an owner; an owner no document has opened yet starts now
    projectFor o = do
      existing <- Map.lookup o <$> liftIO (readTVarIO (cnProjects conn))
      case existing of
        Just proj -> pure (Just proj)
        Nothing -> withConnLock $ do
          again <- Map.lookup o <$> liftIO (readTVarIO (cnProjects conn))
          case again of
            Just proj -> pure (Just proj)
            Nothing -> do
              epoch <- liftIO $ atomically $ do
                reg <- readTVar (cnRegistry conn)
                writeTVar (cnRegistry conn) reg {P.rgLive = Map.insert o (P.rgNext reg) (P.rgLive reg), P.rgNext = P.rgNext reg + 1}
                pure (P.rgNext reg)
              Just <$> startProject o epoch

    withConnLock act = do
      env <- getLspEnv
      liftIO (withMVar (cnLock conn) (\_ -> runLspT env act))

    {- the registry again after the folders, the open documents or the disk
    changed, and the change carried out: the dropped projects withdraw
    their diagnostics and their watches, a document that changes owner
    leaves the old project and is evaluated in the new one (root ADR 0595) -}
    reconcileNow = withConnLock $ do
      reg <- liftIO (readTVarIO (cnRegistry conn))
      facts <- liftIO (gatherFacts reg (Map.keys (P.rgDocs reg)))
      let (reg', change) = P.reconcile facts reg
      liftIO (atomically (writeTVar (cnRegistry conn) reg'))
      forM_ (P.chDropped change) $ \o -> do
        mproj <- liftIO $ atomically $ do
          ps <- readTVar (cnProjects conn)
          writeTVar (cnProjects conn) (Map.delete o ps)
          pure (Map.lookup o ps)
        forM_ mproj dropProject
      forM_ (P.chStarted change) $ \o ->
        forM_ (P.liveEpoch reg' o) (startProject o)
      projects <- liftIO (readTVarIO (cnProjects conn))
      forM_ (P.chMoved change) $ \(d, old, new) -> do
        forM_ (old >>= (`Map.lookup` projects)) $ \proj -> leave proj (makeRelative (pjRoot proj) d)
        forM_ (new >>= (`Map.lookup` projects)) $ \proj -> changedIn proj (makeRelative (pjRoot proj) d)

    startProject o epoch = do
      options <- liftIO (readTVarIO (cnOptions conn))
      proj <- liftIO (newProj (Just o) epoch (P.ownerRoot o) options)
      liftIO (atomically (modifyTVar' (cnProjects conn) (Map.insert o proj)))
      caps <- getClientCapabilities
      -- the settings of a project root, when the client answers them (root ADR 0595)
      case o of
        P.Project root
          | supportsConfiguration caps ->
              void $ sendRequest SMethod_WorkspaceConfiguration (ConfigurationParams [ConfigurationItem (Just (filePathToUri root)) (Just "golem")]) $ \case
                Right [value] -> liftIO $ atomically $ do
                  forM_ (alephPlot root value) (writeTVar (pjPlot proj) . Just)
                  forM_ (alephWiki root value) (writeTVar (pjWiki proj) . Just)
                _ -> pure ()
        _ -> pure ()
      opening proj
      pure proj

    {- the changes not yet evaluated are evaluated first, in a thread of
    their own, since stopping the job must not lose them; then the sheet is
    set from the result as it is, without the lock (root ADR 0830). When the
    whole book is evaluated meanwhile, a client that takes it gets the sheet
    before that ends, with the run it did not wait for (root ADR 0872) -}
    sheetJob env setSheet proj sheet ask = do
      first <- readTVarIO (cnFirst conn)
      evaluated <- newTVarIO False
      let flush = runLspT env (serially proj (flushChanges proj)) `finally` atomically (writeTVar evaluated True)
          waitWhole = readTVar evaluated >>= check
          textInEditor p = fmap virtualFileText <$> runLspT env (getVirtualFile (toNormalizedUri (filePathToUri (pjRoot proj </> p))))
          -- the evaluation that goes on, by the publication chosen last (root ADR 0848)
          runOfChosen = do
            chosen <- readTVar (pjChosen proj)
            readTVar (pjRun proj) >>= maybe retry (\run -> run <$ check (runPublication run == chosen))
          asked ws = SheetAsk (pjRoot proj) (wsPublication ws) (wsFiles ws)
      _ <- if first then Nothing <$ atomically (writeTQueue (cnWork conn) flush) else Just <$> forkIO flush
      setter <- setSheet (spPageValues ask)
      early <-
        if not first
          then pure Nothing
          else whileAsked (pjAsked proj) $ do
            run <- atomically ((Nothing <$ waitWhole) `orElse` (Just <$> runOfChosen))
            fmap join . forM run $ \it -> do
              remembered <- Map.lookup (runPublication it) <$> readTVarIO (pjRecord proj)
              fmap (it,) <$> evaluateEarly textInEditor setter (remembered <|> ssNumbering setter (runPublication it)) it sheet
      case early of
        Just (run, e) -> fmap (,Just run) <$> ssSet setter (asked (eaWorkspace e) (eaTexts e) (eaEvaluated e) sheet (spOutputDir ask) (spApprovedFonts ask) (eaNumbers e))
        Nothing -> do
          atomically waitWhole
          workspace <- readTVarIO (pjWs proj)
          case workspace of
            Just ws | Just e <- wsEvaluated ws -> fmap (,Nothing) <$> ssSet setter (asked ws (sheetTexts ws) e sheet (spOutputDir ask) (spApprovedFonts ask) NumbersCurrent)
            _ -> pure (Left (map S.diagMessage (foldMap wsProjectErrors workspace)))

    {- the changes not yet evaluated are evaluated first, as for a sheet, and
    the book is set once the whole of it is: never with provisional numbers
    (root ADR 0897) -}
    bookJob env shelf proj ask = do
      first <- readTVarIO (cnFirst conn)
      evaluated <- newTVarIO False
      let flush = runLspT env (serially proj (flushChanges proj)) `finally` atomically (writeTVar evaluated True)
      _ <- if first then Nothing <$ atomically (writeTQueue (cnWork conn) flush) else Just <$> forkIO flush
      atomically (readTVar evaluated >>= check)
      workspace <- readTVarIO (pjWs proj)
      case workspace of
        Just ws
          | Just e <- wsEvaluated ws ->
              setBook shelf (bookKey proj) (bpSince ask) $
                BookAsk
                  { baRoot = pjRoot proj,
                    baPublication = wsPublication ws,
                    baFiles = wsFiles ws,
                    baTexts = sheetTexts ws,
                    baEvaluated = e,
                    baOutputDir = bpOutputDir ask,
                    baApprovedFonts = bpApprovedFonts ask
                  }
        _ -> pure (Left (map S.diagMessage (foldMap wsProjectErrors workspace)))

    bookKey proj = (pjRoot proj, pjEpoch proj)

    {- after a PDF whose numbers are not of the whole book: the client is told
    when the evaluation that it was set before ends, or now when it has ended
    (root ADR 0872) -}
    oweRefresh proj run = do
      ended <- liftIO . atomically $ do
        now <- readTVar (pjRun proj)
        if maybe False (sameRun run) now then False <$ writeTVar (pjOwed proj) True else pure True
      when ended (refreshSheet proj)

    refreshSheet proj = do
      live <- isCurrent proj
      when live $ sendNotification (SMethod_CustomMethod (Proxy @"golem/sheetPdfRefresh")) (J.object ["rootUri" J..= filePathToUri (pjRoot proj)])

    dropProject proj = do
      liftIO $ do
        stopJobs (pjSheets proj) (const True)
        -- what the book left goes once the job that may still put it there has ended
        replaceJob (pjBooks proj) J.Null (pure ()) (const (forM_ books (`forgetBook` bookKey proj)))
      serially proj $ do
        old <- liftIO $ atomically $ do
          writeTVar (pjWs proj) Nothing
          writeTVar (pjRun proj) Nothing
          writeTVar (pjDirty proj) Set.empty
          writeTVar (pjWant proj) Set.empty
          readTVar (pjPub proj) <* writeTVar (pjPub proj) Map.empty
        forM_ (Map.keys old) $ \p ->
          sendNotification SMethod_TextDocumentPublishDiagnostics (PublishDiagnosticsParams (filePathToUri (pjRoot proj </> p)) Nothing [])
        void refreshWatch

    -- a document another project now answers for: its text and its diagnostics leave this one
    leave proj p = serially proj $ do
      had <- liftIO $ atomically $ do
        modifyTVar' (pjDirty proj) (Set.delete p)
        pub <- readTVar (pjPub proj)
        writeTVar (pjPub proj) (Map.delete p pub)
        pure (Map.member p pub)
      when had $ sendNotification SMethod_TextDocumentPublishDiagnostics (PublishDiagnosticsParams (filePathToUri (pjRoot proj </> p)) Nothing [])
      withWs proj $ \ws -> when (Map.member (chosenPath ws p) (wsOverlay ws)) $ do
        ws' <- liftIO (closeFile ws (chosenPath ws p))
        commit proj Set.empty ws'

    -- whether a project is still the live one of its owner (root ADR 0595 I4)
    isCurrent proj = case pjOwner proj of
      Nothing -> pure True
      Just o -> (== Just (pjEpoch proj)) . (`P.liveEpoch` o) <$> liftIO (readTVarIO (cnRegistry conn))

    {- whether the project still answers for the document, in the same
    generation: an open document's owner and generation in the registry
    (root ADR 0595 I4) -}
    documentCurrent proj uri = case pjOwner proj of
      Nothing -> pure True
      Just o -> case uriToFilePath uri of
        Nothing -> pure False
        Just raw -> do
          d <- liftIO (normalPath raw)
          reg <- liftIO (readTVarIO (cnRegistry conn))
          pure (P.stampOf reg d == Just (P.Stamp o (pjEpoch proj)))

    {- the renames of a request by project: each old path and its new path
    relative to the project of the old one; a rename out of that project
    is refused, as a path out of the single root was (root ADR 0595) -}
    renameGroups renames = do
      multi <- liftIO (readTVarIO (cnMulti conn))
      results <- forM renames $ \(FileRename old new) -> do
        routed <- routeFile (Uri old)
        pure $ case routed of
          -- a path no project answers for gets no edits (root ADR 0595)
          Nothing | multi -> Right Nothing
          _ -> do
            (proj, a0) <- maybe (Left "old URI is not a file") Right routed
            to <- maybe (Left "new URI is not a file") Right (uriToFilePath (Uri new))
            a <- either (Left . show) Right (normalizeRelative a0)
            b <- either (Left . show) Right (normalizeRelative (makeRelative (pjRoot proj) to))
            pure (Just (proj, (a, b)))
      pure $ do
        pairs <- catMaybes <$> sequence results
        let groups = Map.elems (Map.fromListWith (\(_, later) (proj, earlier) -> (proj, earlier <> later)) [((pjOwner proj, pjRoot proj), (proj, [pair])) | (proj, pair) <- pairs])
        forM groups $ \(proj, ps) -> (proj,) <$> R.validateRenames ps

    planRenames enc proj ws pairs = do
      let st = State (pjRoot proj)
      plot <- liftIO (readTVarIO (pjPlot proj))
      wiki <- liftIO (readTVarIO (pjWiki proj))
      let manifests = nub ["manifest.toml", chosenPath ws "manifest.toml"]
          styles = nub ["style.toml", chosenPath ws "style.toml"]
          projectFiles = [(stRoot st </> p, Nothing) | p <- nub (manifests <> styles <> wsSourceFiles ws <> emetSourceFiles ws <> maybe [] pure plot)]
          wikiFiles = maybe [] (\(root, sheets) -> [(root </> p, Just p) | (p, _) <- sheets, map toLower (takeExtension p) == ".md"]) wiki
          wikiPairs = maybe [] (\(root, _) -> [(makeRelative root (stRoot st </> from), makeRelative root (stRoot st </> to)) | (from, to) <- pairs]) wiki
      planned <- forM (projectFiles <> wikiFiles) $ \(path, wikiSource) -> do
        let p = makeRelative (stRoot st) path
            (safeRoot, safePath) = case (wikiSource, wiki) of
              (Just wikiPath, Just (root, _)) -> (root, wikiPath)
              _ -> (stRoot st, p)
        safe <- liftIO (resolveInRoot safeRoot safePath)
        exists <- liftIO (doesFileExist path)
        if (isNothing wikiSource && p `notElem` manifests <> styles && takeExtension p `notElem` [".gm", ".emet"] && Just p /= plot) || either (const True) (const False) safe || not exists
          then pure (Right Nothing)
          else do
            let uri = filePathToUri path
            vf <- getVirtualFile (toNormalizedUri uri)
            disk <- case vf of
              Just _ -> pure Nothing
              Nothing -> liftIO $ do
                bytes <- BS.readFile path
                pure (either (const Nothing) Just (TE.decodeUtf8' bytes))
            let content = maybe disk (Just . virtualFileText) vf
                version = maybe (InR Null) (InL . _lsp_version) vf
            case content of
              Nothing -> pure (Right Nothing)
              Just source -> case ( case (wikiSource, wiki) of
                                      (Just wikiPath, Just (_, sheets)) -> R.planWiki wikiPairs wikiPath sheets source
                                      _ -> (if p `elem` manifests then R.planManifest else if p `elem` styles then R.planStyle else if Just p == plot then R.planPlotCsv else if takeExtension p == ".emet" then (`R.planEmetImports` p) else R.planImports (sourceSyntax ws)) pairs source
                                  ) of
                Left err -> pure (Left err)
                Right edits -> do
                  let li = S.mkLineIndex source
                      textEdits = [InL (TextEdit (rangeWith enc li start end) replacement) | (start, end, replacement) <- edits]
                      doc = TextDocumentEdit (OptionalVersionedTextDocumentIdentifier uri version) textEdits
                  pure (Right (if null edits then Nothing else Just doc))
      pure (sequence planned)

    -- Check the .emet and its imports against the editor, not the delayed
    -- project evaluation (root ADR 0555).
    emetActions mws enc uri path vf (Range a b) ds = do
      let text = virtualFileText vf
          li = S.mkLineIndex text
      case (exactOffset enc li a, exactOffset enc li b) of
        (Just start, Just end) | start <= end -> do
          let baseFiles = maybe Map.empty F.emetProjectFiles mws
              files = Map.insert path text baseFiles
          caps <- getClientCapabilities
          pairs <- liftIO (F.emetUnusedPatternEditsIO files path start end)
          let actions =
                [ unusedPatternAction enc li uri (_lsp_version vf) (supportsVersionedEdits caps) ds l replacement
                | (l, replacement) <- pairs
                ]
          _ <- liftIO (evaluate (length actions))
          current <- getVirtualFile (toNormalizedUri uri)
          pure [action | fmap (\v -> (_lsp_version v, virtualFileText v)) current == Just (_lsp_version vf, virtualFileText vf), action <- actions]
        _ -> pure []
    -- full-text sync: the VFS holds the text; evaluate after a pause
    changed uri = do
      routed <- routeFile uri
      forM_ routed (uncurry changedIn)
    changedIn proj p = do
      g <- liftIO (atomically (modifyTVar' (pjDirty proj) (Set.insert p) >> modifyTVar' (pjGen proj) (+ 1) >> readTVar (pjGen proj)))
      env <- getLspEnv
      void . liftIO . forkIO $ do
        threadDelay debounceMicros
        current <- readTVarIO (pjGen proj)
        when (current == g) $ runLspT env $ serially proj (flushChanges proj)
    flushChanges proj = withWs proj $ \ws0 -> do
      dirty <- liftIO (atomically (readTVar (pjDirty proj) <* writeTVar (pjDirty proj) Set.empty))
      let step ws q = do
            mvf <- getVirtualFile (toNormalizedUri (filePathToUri (pjRoot proj </> q)))
            maybe (pure ws) (liftIO . updateFile ws (chosenPath ws q) . virtualFileText) mvf
      unless (Set.null dirty) (foldlM step ws0 (Set.toList dirty) >>= commit proj dirty)
    {- one evaluation at a time in a project (golem-lsp ADR 0005): a later
    evaluation starts from the result of an earlier one, and every changed
    file not yet evaluated is evaluated, whichever change ended the wait -}
    serially proj act = do
      env <- getLspEnv
      liftIO (withMVar (pjLock proj) (\_ -> runLspT env act))
    {- the workspace after a change: the watched table files follow the
    evaluation, then the diagnostics are published (golem-eval ADR 0004);
    nothing of a project that is no longer live (root ADR 0595 I4) -}
    commit proj edited ws = do
      live <- isCurrent proj
      when live $ do
        ws' <- syncWatches proj ws
        owed <- liftIO . atomically $ do
          writeTVar (pjWs proj) (Just ws')
          writeTVar (pjRun proj) Nothing
          forM_ (wsEvaluated ws' >>= recordOf) (modifyTVar' (pjRecord proj) . Map.insert (wsPublication ws'))
          swapTVar (pjOwed proj) False
        publishAll proj edited ws'
        when owed (refreshSheet proj)
    {- asks the client to watch the table files the evaluation read, when
    they changed; a client without dynamic registration watches nothing -}
    syncWatches proj ws
      | tablesToWatch ws == wsWatchedTables ws = pure ws
      | otherwise = do
          let want = tablesToWatch ws
          liftIO (atomically (writeTVar (pjWant proj) want))
          registered <- refreshWatch
          pure ws {wsWatchedTables = if registered && not (Set.null want) then want else Set.empty}
    {- the one registration of watched files: the table files of every
    project, and manifest.toml when the client registers folders, since a
    manifest that appears or goes changes the owners (root ADR 0595) -}
    refreshWatch = do
      env <- getLspEnv
      liftIO $ withMVar (cnWatchLock conn) $ \_ -> runLspT env $ do
        multi <- liftIO (readTVarIO (cnMulti conn))
        projects <- liftIO (currentProjects multi)
        wants <- liftIO (mapM (\proj -> (proj,) <$> readTVarIO (pjWant proj)) projects)
        let watchers =
              [FileSystemWatcher (GlobPattern (InR (RelativePattern (InR (filePathToUri (pjRoot proj))) (Pattern (watchGlob p))))) Nothing | (proj, want) <- wants, p <- Set.toList want]
                <> [FileSystemWatcher (GlobPattern (InL (Pattern "**/manifest.toml"))) Nothing | multi]
        (old, oldWatchers) <- liftIO (readTVarIO (cnWatch conn))
        if watchers == oldWatchers
          then pure (isJust old)
          else do
            forM_ old unregisterCapability
            tok <-
              if null watchers
                then pure Nothing
                else registerCapability mempty SMethod_WorkspaceDidChangeWatchedFiles (DidChangeWatchedFilesRegistrationOptions watchers) watchedChanged
            liftIO (atomically (writeTVar (cnWatch conn) (tok, if isJust tok then watchers else [])))
            pure (isJust tok)
    currentProjects multi =
      if multi
        then Map.elems <$> readTVarIO (cnProjects conn)
        else maybe [] pure <$> readTVarIO (cnSingle conn)
    -- a watched file changed on disk: the projects that read it are evaluated again
    watchedChanged (TNotificationMessage _ _ (DidChangeWatchedFilesParams events)) = inTurn $ do
      multi <- liftIO (readTVarIO (cnMulti conn))
      paths <- liftIO (mapM normalPath [p | FileEvent u _ <- events, Just p <- [uriToFilePath u]])
      when (multi && any ((== "manifest.toml") . takeFileName) paths) reconcileNow
      projects <- liftIO (currentProjects multi)
      forM_ projects $ \proj -> withWs proj $ \ws -> do
        let relative = [makeRelative (pjRoot proj) p | p <- paths, not multi || P.within (pjRoot proj) p]
        when (tableFilesChanged ws relative) $
          serially proj $
            withWs proj $ \ws1 -> do
              ws' <- liftIO (reloadWorkspace ws1)
              commit proj Set.empty ws'
    prepareRenameHandler =
      requestHandler SMethod_TextDocumentPrepareRename $ \(TRequestMessage _ _ _ (PrepareRenameParams doc pos _)) respond -> do
        prepared <- withRenameTarget doc pos $ \enc (_, lineIndex) resolved -> liftIO $
          case resolved of
            Left err -> pure (Left err)
            Right target -> do
              let name = F.renamePlaceholderIO target
                  F.Location p start end = F.renameLocationIO target
              rnCheck <- F.runRenameIO target name
              pure $ case rnCheck of
                Left err -> Left err
                Right _ -> Right (PrepareRenameResult (InR (InL (PrepareRenamePlaceholder (rangeWith enc (lineIndex p) start end) name))))
        respond (Right (maybe (InR Null) InL (prepared >>= either (const Nothing) Just)))
    -- A change can arrive between the prepare and rename requests, inside
    -- the diagnostics debounce interval. Both requests use the latest VFS.
    withRenameTarget doc pos answer = do
      let TextDocumentIdentifier uri = doc
      routed <- route uri
      case routed of
        Nothing -> pure Nothing
        Just (proj, p) -> serially proj $ do
          let st = State (pjRoot proj)
          flushChanges proj
          enc <- encoding
          mws <- liftIO (readTVarIO (pjWs proj))
          case mws of
            Just ws | isJust (sourceOf ws p) || isJust (emetText ws p) || settingsFile p -> do
              manifest <- editorText (stRoot st </> chosenPath ws "manifest.toml")
              styleText <- editorText (stRoot st </> chosenPath ws "style.toml")
              let wsAt@(current, lineIndex) = renameLines ws manifest styleText
              case F.fromLineCol enc (lineIndex p) (fromPosition pos) of
                Nothing -> pure Nothing
                Just off -> do
                  resolved <- liftIO (F.resolveRenameIO current manifest styleText p off)
                  Just <$> answer enc wsAt resolved
            _ -> pure Nothing
    {- the edits of a new name in the book of manifest.toml, when a
    publication reads another: the name is found again at a place that both
    books have (root ADR 0848) -}
    renameInRoot enc ws newName edits =
      liftIO (rootWorkspace ws) >>= \case
        Nothing -> pure (Right [])
        Just own -> do
          manifest <- editorText (wsRoot own </> "manifest.toml")
          styleText <- editorText (wsRoot own </> "style.toml")
          let ownAt@(current, _) = renameLines own manifest styleText
              shared p = isJust (sourceOf own p) || isJust (emetText own p) || (settingsFile p && chosenPath ws p == p)
              from [] = pure (Right [])
              from ((p, start) : rest) =
                F.resolveRenameIO current manifest styleText p start >>= \case
                  Left _ -> from rest
                  Right target -> F.runRenameIO target newName
          fmap (renameEdits enc ownAt) <$> liftIO (from [(p, start) | (F.Location p start _, _) <- edits, shared p])
    editorText path = do
      mvf <- getVirtualFile (toNormalizedUri (filePathToUri path))
      case virtualFileText <$> mvf of
        Just t -> pure (Just t)
        Nothing -> liftIO (either (const Nothing) Just . TE.decodeUtf8' <$> BS.readFile path) `orIfMissing` path
    atPosition doc pos k = do
      enc <- encoding
      let TextDocumentIdentifier docUri = doc
      routed <- route docUri
      case routed of
        Nothing -> pure Nothing
        Just (proj, p) -> do
          mws <- liftIO (readTVarIO (pjWs proj))
          case mws of
            -- a .gm, or a .emet the project uses (docs/adr/0162)
            Just ws | isJust (sourceOf ws p) || isJust (emetText ws p) || settingsFile p -> do
              current <- foldM (currentSetting (State (pjRoot proj))) ws ["style.toml", "manifest.toml"]
              case F.fromLineCol enc (lineIndexOf current p) (fromPosition pos) of
                Just off -> Just <$> k current p off
                Nothing -> pure Nothing
            _ -> pure Nothing
    navigationText ws p = emetText ws p <|> (srcText <$> sourceOf ws p)
    matchesWorkspaceText st ws p = do
      mvf <- getVirtualFile (toNormalizedUri (filePathToUri (stRoot st </> p)))
      pure (maybe True (\vf -> navigationText ws p == Just (virtualFileText vf)) mvf)
    settingsFile p = p == "style.toml" || p == "manifest.toml"
    currentSetting st ws p = do
      vf <- getVirtualFile (toNormalizedUri (filePathToUri (stRoot st </> chosenPath ws p)))
      pure (maybe ws (\file -> ws {wsOverlay = Map.insert p (virtualFileText file) (wsOverlay ws)}) vf)
    toLocation ws (F.Location p s e) = (ws, p, s, e)
    toLspLocation enc (ws, p, s, e) = Location (fileUri ws p) (rangeIn enc ws p s e)
    toLink enc (ws, p, s, e) = DefinitionLink (LocationLink Nothing (fileUri ws p) (rangeIn enc ws p s e) (rangeIn enc ws p s e))
    fileUri ws p = filePathToUri (wsRoot ws </> chosenPath ws p)
    renameEdits enc (ws, li) pairs = [(fileUri ws p, TextEdit (rangeWith enc (li p) s e) t) | (F.Location p s e, t) <- pairs]
    -- a place that two books have is edited once
    toEditWith pairs =
      WorkspaceEdit
        (Just (Map.fromListWith (<>) [(uri, [e]) | (uri, e) <- nubBy (\(u, TextEdit a _) (v, TextEdit b _) -> u == v && a == b) pairs]))
        Nothing
        Nothing
    renameLines ws manifest styleText = (current, lineIndex)
      where
        current = ws {wsOverlay = foldr overlay (wsOverlay ws) [("manifest.toml", manifest), ("style.toml", styleText)]}
        overlay (p, mt) = maybe (Map.delete p) (Map.insert p) mt
        lineIndex "manifest.toml" = S.mkLineIndex (fromMaybe "" manifest)
        lineIndex "style.toml" = S.mkLineIndex (fromMaybe "" styleText)
        lineIndex p = maybe (lineIndexOf ws p) S.mkLineIndex (F.emetTextOf ws p)

    orIfMissing act path = do
      exists <- liftIO (doesFileExist path)
      if exists then act else pure Nothing
    {- the edited files, and the files whose diagnostics differ from those
    last published to them (golem-lsp ADR 0005); with folders, only the
    files the project answers for (root ADR 0595 I2) -}
    publishAll proj edited ws = do
      enc <- encoding
      old <- liftIO (readTVarIO (pjPub proj))
      let found = diagnosticsFor ws
      ours <- answersFor proj (map (chosenPath ws) (Map.keys found))
      let -- a related position in its file (root ADR 0609)
          locate sp =
            let p = fromMaybe "manifest.toml" (diagnosticPath ws (S.spanFile sp))
                li = maybe (lineIndexOf ws p) S.mkLineIndex (F.emetTextOf ws p)
             in Location (fileUri ws p) (rangeWith enc li (S.spanStart sp) (S.spanEnd sp))
          -- by the files, as they were published
          now = Map.filterWithKey (\p _ -> Set.member p ours) (Map.mapKeys (chosenPath ws) (Map.mapWithKey (\p -> map (toDiagnostic enc (lineIndexOf ws p) locate)) found))
          cleared = Map.map (const []) (Map.difference old now)
          new = Map.union now cleared
      forM_ (Map.toList new) $ \(p, ds) ->
        when (Set.member p edited || Map.findWithDefault [] p old /= ds) $
          sendNotification SMethod_TextDocumentPublishDiagnostics (PublishDiagnosticsParams (filePathToUri (wsRoot ws </> p)) Nothing ds)
      liftIO (atomically (writeTVar (pjPub proj) (Map.filter (not . null) new)))
    {- the paths a project answers for: every path for the single root; the
    document itself for a document alone; for a project, the paths below
    its root that no deeper project contains -}
    answersFor proj paths = case pjOwner proj of
      Nothing -> pure (Set.fromList paths)
      Just (P.Standalone d) -> pure (Set.fromList [p | p <- paths, p == makeRelative (pjRoot proj) d])
      Just (P.Project root) -> liftIO $ do
        let below = [p | p <- paths, either (const False) (const True) (normalizeRelative p)]
            between p = takeWhile (/= root) (P.ancestors (takeDirectory (root </> p)))
            dirs = Set.fromList (concatMap between below)
        nested <- Set.fromList <$> filterM (\d -> doesFileExist (d </> "manifest.toml")) (Set.toList dirs)
        pure (Set.fromList [p | p <- below, not (any (`Set.member` nested) (between p))])

rangeIn :: F.Encoding -> Workspace -> FilePath -> Int -> Int -> Range
rangeIn enc ws p = rangeWith enc (lineIndexOf ws p)

rangeWith :: F.Encoding -> S.LineIndex -> Int -> Int -> Range
rangeWith enc li s e = Range (toPosition (F.toLineCol enc li s)) (toPosition (F.toLineCol enc li e))

toPosition :: S.LineCol -> Position
toPosition (S.LineCol l c) = Position (fromIntegral l) (fromIntegral c)

fromPosition :: Position -> S.LineCol
fromPosition (Position l c) = S.LineCol (fromIntegral l) (fromIntegral c)

byteLength :: Text -> Int
byteLength = BS.length . TE.encodeUtf8

-- | Edits must not silently clamp a position past the end of a line.
exactOffset :: F.Encoding -> S.LineIndex -> Position -> Maybe Int
exactOffset enc li pos = do
  let lc = fromPosition pos
  off <- F.fromLineCol enc li lc
  guard (F.toLineCol enc li off == lc)
  pure off

unusedPatternAction :: F.Encoding -> S.LineIndex -> Uri -> Int32 -> Bool -> [Diagnostic] -> F.Location -> Text -> CodeAction
unusedPatternAction enc li uri version versioned ds (F.Location _ s e) replacement =
  let range = rangeWith enc li s e
      edit = TextEdit range replacement
      document = TextDocumentEdit (OptionalVersionedTextDocumentIdentifier uri (InL version)) [InL edit]
      edits =
        if versioned
          then WorkspaceEdit Nothing (Just [InL document]) Nothing
          else WorkspaceEdit (Just (Map.singleton uri [edit])) Nothing Nothing
      matching = [d | d@(Diagnostic r _ (Just (InR "E07102")) _ _ _ _ _ _) <- ds, r == range]
      linked = if null matching then Nothing else Just matching
   in CodeAction
        ("使っていない変数の名前を " <> replacement <> " に変える")
        (Just CodeActionKind_QuickFix)
        linked
        Nothing
        Nothing
        (Just edits)
        Nothing
        Nothing

{- | A notice is Information, not Hint: editors list Information among the
problems, and a notice is meant to be read (golem-syntax ADR 0002). An info
is Hint: the LSP has no --verbose, and editors show a Hint quietly, out of
the list of problems (docs/adr 0104).
-}
lspSeverity :: S.Severity -> DiagnosticSeverity
lspSeverity = \case
  S.Error -> DiagnosticSeverity_Error
  S.Warning -> DiagnosticSeverity_Warning
  S.Notice -> DiagnosticSeverity_Information
  S.Info -> DiagnosticSeverity_Hint

{- | A diagnostic of golem in the LSP, given the encoding, the line index
of its file and where a span of the related positions is: each related
position is one of relatedInformation, in order (root ADR 0609).
-}
toDiagnostic :: F.Encoding -> S.LineIndex -> (S.SrcSpan -> Location) -> S.Diagnostic -> Diagnostic
toDiagnostic enc li locate d =
  let sp = S.diagSpan d
      S.DiagnosticCode code = S.diagCode d
   in Diagnostic
        (Range (toPosition (F.toLineCol enc li (S.spanStart sp))) (toPosition (F.toLineCol enc li (S.spanEnd sp))))
        (Just (lspSeverity (S.diagSeverity d)))
        (Just (InR code))
        -- the section of docs/diagnostics/ on main (golem-cli ADR 0005)
        (CodeDescription . Uri <$> codeDescriptionUrl (S.diagCode d))
        (Just "golem")
        (S.diagMessage d)
        Nothing
        (if null (S.diagRelated d) then Nothing else Just [DiagnosticRelatedInformation (locate rsp) m | (rsp, m) <- S.diagRelated d])
        Nothing

supportsSnippets :: ClientCapabilities -> Bool
supportsSnippets (ClientCapabilities _ (Just TextDocumentClientCapabilities {_completion = Just CompletionClientCapabilities {_completionItem = Just ClientCompletionItemOptions {_snippetSupport = Just True}}}) _ _ _ _) = True
supportsSnippets _ = False

supportsVersionedEdits :: ClientCapabilities -> Bool
supportsVersionedEdits (ClientCapabilities (Just WorkspaceClientCapabilities {_workspaceEdit = Just WorkspaceEditClientCapabilities {_documentChanges = Just True}}) _ _ _ _ _) = True
supportsVersionedEdits _ = False

completionItem :: Bool -> F.Completion -> CompletionItem
completionItem snippets item =
  CompletionItem (F.cmpLabel item) Nothing (Just k) Nothing (F.cmpDetail item) (InL <$> F.cmpDocumentation item) Nothing Nothing Nothing Nothing snippet (InsertTextFormat_Snippet <$ snippet) Nothing Nothing Nothing Nothing Nothing Nothing Nothing
  where
    snippet = if snippets then F.cmpSnippet item else Nothing
    k = case F.cmpKind item of
      F.CkConstant -> CompletionItemKind_Constant
      F.CkCommand -> CompletionItemKind_Function
      F.CkLabel -> CompletionItemKind_Reference
      F.CkPath -> CompletionItemKind_File
      F.CkSwatch -> CompletionItemKind_Color
      F.CkCharStyle -> CompletionItemKind_Value
      F.CkParaStyle -> CompletionItemKind_Value
      F.CkSettingKey -> CompletionItemKind_Property
      F.CkSettingValue -> CompletionItemKind_EnumMember
      F.CkStyleKind -> CompletionItemKind_Keyword
      F.CkTable -> CompletionItemKind_Module

-- | Convert an LSP position in the negotiated encoding to emet's 0-based UTF-16 position.
emetPosFromLsp :: F.Encoding -> S.LineIndex -> Position -> (Int, Int)
emetPosFromLsp enc li (Position l c) = case enc of
  F.Utf16 -> (fromIntegral l, fromIntegral c)
  F.Utf8 ->
    case F.fromLineCol F.Utf8 li (S.LineCol (fromIntegral l) (fromIntegral c)) of
      Just off ->
        let S.LineCol l16 c16 = F.toLineCol F.Utf16 li off
         in (l16, c16)
      Nothing -> (fromIntegral l, fromIntegral c)

-- | Convert emet's 0-based UTF-16 position to an LSP position in the negotiated encoding.
lspPosFromEmet :: F.Encoding -> S.LineIndex -> Int -> Int -> Position
lspPosFromEmet enc li l c = case enc of
  F.Utf16 -> Position (fromIntegral l) (fromIntegral c)
  F.Utf8 ->
    case F.fromLineCol F.Utf16 li (S.LineCol l c) of
      Just off -> toPosition (F.toLineCol F.Utf8 li off)
      Nothing -> Position (fromIntegral l) (fromIntegral c)

-- | An inlay type hint from @tett23/emet@ (root ADR 0753).
emetInlayHint :: F.Encoding -> S.LineIndex -> EmbedIdeInlayHint -> InlayHint
emetInlayHint enc li h =
  InlayHint
    (lspPosFromEmet enc li (eiihLine h) (eiihCharacter h))
    (InL (eiihLabel h))
    (Just InlayHintKind_Type)
    Nothing
    (InL <$> eiihTooltip h)
    Nothing
    Nothing
    Nothing

-- | A declaration of a .emet (docs/adr/0170).
emetSymbol :: F.Encoding -> S.LineIndex -> EmbedIdeDocSymbol -> DocumentSymbol
emetSymbol enc li o =
  let pos (EmbedIdePosition l c) = lspPosFromEmet enc li l c
      range (EmbedIdeRange s e) = Range (pos s) (pos e)
      kind = case eidsKind o of
        12 -> SymbolKind_Function
        13 -> SymbolKind_Variable
        10 -> SymbolKind_Enum
        23 -> SymbolKind_Struct
        22 -> SymbolKind_EnumMember
        8 -> SymbolKind_Field
        -- an alias of a type; emet gives an instance the same kind
        5 | not ("instance " `T.isPrefixOf` eidsName o) -> SymbolKind_TypeParameter
        2 -> SymbolKind_Module
        _ -> SymbolKind_Variable
   in DocumentSymbol (eidsName o) (eidsDetail o) kind Nothing Nothing (range (eidsRange o)) (range (eidsSelectionRange o)) (Just (map (emetSymbol enc li) (eidsChildren o)))

symbol :: F.Encoding -> S.LineIndex -> F.Outline -> DocumentSymbol
symbol enc li o =
  let r = Range (toPosition (F.toLineCol enc li (F.olStart o))) (toPosition (F.toLineCol enc li (F.olEnd o)))
   in DocumentSymbol (if T.null (F.olTitle o) then "（無題）" else F.olTitle o) Nothing SymbolKind_String Nothing Nothing r r (Just (map (symbol enc li) (F.olChildren o)))
