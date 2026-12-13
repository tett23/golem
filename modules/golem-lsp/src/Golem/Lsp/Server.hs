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
  ( runGolemLsp,
    runGolemLspWithHandles,
    rewriteInitializeResponse,
    lspSeverity,
    safeRenamePair,
  )
where

import Colog.Core (LogAction, WithSeverity (..))
import Colog.Core qualified as L
import Control.Applicative ((<|>))
import Control.Concurrent (forkIO, threadDelay)
import Control.Concurrent.MVar (MVar, newMVar, withMVar)
import Control.Concurrent.STM
import Control.Exception (IOException, evaluate, try)
import Control.Monad (foldM, forM, forM_, guard, join, unless, void, when)
import Control.Monad.IO.Class (liftIO)
import Data.Aeson qualified as J
import Data.Aeson.KeyMap qualified as KM
import Data.ByteString qualified as BS
import Data.ByteString.Builder.Extra (defaultChunkSize)
import Data.ByteString.Lazy qualified as BSL
import Data.Char (toLower)
import Data.Either (fromRight)
import Data.Foldable (foldlM)
import Data.IORef (atomicModifyIORef', newIORef)
import Data.Map.Strict qualified as Map
import Data.Maybe (fromMaybe, isJust, isNothing)
import Data.Proxy (Proxy (..))
import Data.Set qualified as Set
import Data.Text (Text)
import Data.Text qualified as T
import Data.Text.Encoding qualified as TE
import Golem.Emet (SourceProblem (..), loadProgram)
import Golem.Emet.Outline (emetOutline)
import Golem.Emet.Outline qualified as O
import Golem.Evaluate.Explain (codeDescriptionUrl)
import Golem.Lsp.Features qualified as F
import Golem.Lsp.FileMove qualified as Move
import Golem.Lsp.FileRename qualified as R
import Golem.Lsp.Workspace
import Golem.Project.Paths (PathError (..), findProjectRoot, normalizeRelative, resolveInRoot)
import Golem.Syntax qualified as S
import Language.LSP.Logging (defaultClientLogger)
import Language.LSP.Protocol.Message
import Language.LSP.Protocol.Types
import Language.LSP.Server
import Language.LSP.VFS (VirtualFile (_lsp_version), virtualFileText)
import Prettyprinter (pretty, viaShow)
import System.Directory (canonicalizePath, doesFileExist, doesPathExist, makeAbsolute)
import System.FilePath (makeRelative, takeDirectory, takeExtension, (</>))
import System.IO (BufferMode (..), Handle, hFlush, hSetBuffering, hSetEncoding, stdin, stdout, utf8)

newtype State = State {stRoot :: FilePath}

-- | The nearest directory upwards that has manifest.toml, or the directory itself when none has (root ADR 0417).
findRoot :: FilePath -> IO FilePath
findRoot dir0 = do
  dir <- makeAbsolute dir0
  fromMaybe dir <$> findProjectRoot dir

-- | Waits this long after the last change before evaluating (golem-lsp ADR 0005).
debounceMicros :: Int
debounceMicros = 100000

runGolemLsp :: F.FontMetadataReader -> IO Int
runGolemLsp readMetadata = runGolemLspWithHandles readMetadata stdin stdout

{- | The server over the given input and output. Messages pass through
'rewriteInitializeResponse' until the initialize response has been
rewritten; the header is added afterwards, since the length may change.
-}
runGolemLspWithHandles :: F.FontMetadataReader -> Handle -> Handle -> IO Int
runGolemLspWithHandles readMetadata hin hout = do
  hSetBuffering hin NoBuffering
  hSetEncoding hin utf8
  hSetBuffering hout NoBuffering
  hSetEncoding hout utf8
  encVar <- newTVarIO F.Utf16
  initIdVar <- newTVarIO Nothing
  rewritten <- newTVarIO False
  moveWorkspace <- newTVarIO Nothing
  def <- serverDefinition readMetadata encVar initIdVar moveWorkspace
  let rewrite out = do
        done <- readTVarIO rewritten
        if done
          then pure out
          else do
            mid <- readTVarIO initIdVar
            enc <- readTVarIO encVar
            registration <- readTVarIO moveWorkspace
            let version = maybe Move.MoveV1 fst registration
            let rewriteResponse = case version of
                  Move.MoveV1 -> rewriteInitializeResponse
                  Move.MoveV2 -> rewriteInitializeResponseForMove Move.MoveV2
            case mid >>= \i -> rewriteResponse i enc out of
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
the given id to the negotiated encoding. Anything else is 'Nothing'.
-}
rewriteInitializeResponse :: LspId Method_Initialize -> F.Encoding -> BSL.ByteString -> Maybe BSL.ByteString
rewriteInitializeResponse = rewriteInitializeResponseForMove Move.MoveV1

rewriteInitializeResponseForMove :: Move.MoveVersion -> LspId Method_Initialize -> F.Encoding -> BSL.ByteString -> Maybe BSL.ByteString
rewriteInitializeResponseForMove version lid enc bytes = do
  J.Object msg <- J.decode bytes
  i <- KM.lookup "id" msg
  guard (i == J.toJSON lid)
  J.Object result <- KM.lookup "result" msg
  J.Object caps <- KM.lookup "capabilities" result
  let caps' =
        KM.insert "experimental" (J.object ["golem" J..= J.object ["planFileMove" J..= Move.moveVersionNumber version, "planMovedReferences" J..= (1 :: Int)]]) $
          KM.insert "positionEncoding" (J.toJSON (F.encodingKind enc)) caps
      result' = KM.insert "capabilities" (J.Object caps') result
  pure (J.encode (J.Object (KM.insert "result" (J.Object result') msg)))

serverDefinition :: F.FontMetadataReader -> TVar F.Encoding -> TVar (Maybe (LspId Method_Initialize)) -> TVar (Maybe (Move.MoveVersion, FilePath)) -> IO (ServerDefinition ())
serverDefinition readMetadata encVar initIdVar moveWorkspace = do
  wsVar <- newTVarIO Nothing
  gen <- newTVarIO 0
  rootVar <- newTVarIO "."
  plotVar <- newTVarIO Nothing
  wikiVar <- newTVarIO Nothing
  watchVar <- newTVarIO Nothing
  lock <- newMVar ()
  dirtyVar <- newTVarIO Set.empty
  pubVar <- newTVarIO Map.empty
  pure $
    ServerDefinition
      { parseConfig = const (const (Right ())),
        onConfigChange = const (pure ()),
        defaultConfig = (),
        configSection = "golem",
        -- called before the lsp package sends the initialize response
        doInitialize = \env (TRequestMessage _ lid _ params) -> do
          root <- findRoot (fromMaybe "." (resRootPath env))
          atomically $ do
            writeTVar rootVar root
            writeTVar plotVar (alephPlot root params)
            writeTVar wikiVar (alephWiki root params)
            writeTVar moveWorkspace (Move.fileMoveRegistration (J.toJSON params))
            writeTVar encVar (F.chooseEncoding (offeredEncodings params))
            writeTVar initIdVar (Just lid)
          pure (Right env),
        staticHandlers = \caps -> handlers readMetadata (supportsPrepareRename caps) encVar rootVar plotVar wikiVar moveWorkspace wsVar gen watchVar lock dirtyVar pubVar,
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

-- | Aleph identifies its plot explicitly; other clients' CSV files stay text.
alephPlot :: FilePath -> InitializeParams -> Maybe FilePath
alephPlot root params = do
  J.Object fields <- pure (J.toJSON params)
  J.Object options <- KM.lookup "initializationOptions" fields
  J.Object aleph <- KM.lookup "aleph" options
  J.String plotUri <- KM.lookup "plotCsv" aleph
  path <- uriToFilePath (Uri plotUri)
  guard (makeRelative root path == "plot.csv")
  pure "plot.csv"

{- | Aleph supplies the complete set of visible sheets for one workspace.
Absence of any field leaves Wiki links disabled for this client.
-}
alephWiki :: FilePath -> InitializeParams -> Maybe (FilePath, [(FilePath, Maybe Text)])
alephWiki root params = do
  J.Object fields <- pure (J.toJSON params)
  J.Object options <- KM.lookup "initializationOptions" fields
  J.Object aleph <- KM.lookup "aleph" options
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

-- | The registration of the watched table files (golem-eval ADR 0004).
type WatchToken = RegistrationToken Method_WorkspaceDidChangeWatchedFiles

handlers :: F.FontMetadataReader -> Bool -> TVar F.Encoding -> TVar FilePath -> TVar (Maybe FilePath) -> TVar (Maybe (FilePath, [(FilePath, Maybe Text)])) -> TVar (Maybe (Move.MoveVersion, FilePath)) -> TVar (Maybe Workspace) -> TVar Int -> TVar (Maybe WatchToken) -> MVar () -> TVar (Set.Set FilePath) -> TVar (Map.Map FilePath [Diagnostic]) -> Handlers (LspM ())
handlers readMetadata prepareSupported encVar rootVar plotVar wikiVar moveWorkspace wsVar gen watchVar lock dirtyVar pubVar =
  mconcat
    [ notificationHandler SMethod_Initialized $ \_ -> do
        root <- liftIO (readTVarIO rootVar)
        serially $ do
          ws <- liftIO (openWorkspace root)
          commit Set.empty ws,
      notificationHandler SMethod_TextDocumentDidOpen $ \(TNotificationMessage _ _ (DidOpenTextDocumentParams (TextDocumentItem uri _ _ _))) ->
        changed uri,
      notificationHandler SMethod_TextDocumentDidChange $ \(TNotificationMessage _ _ (DidChangeTextDocumentParams (VersionedTextDocumentIdentifier uri _) _)) ->
        changed uri,
      notificationHandler SMethod_TextDocumentDidSave $ \_ -> pure (),
      notificationHandler SMethod_WorkspaceDidChangeConfiguration $ \_ -> pure (),
      -- the lsp package does not cancel; nothing to log (golem-lsp ADR 0006)
      notificationHandler SMethod_CancelRequest $ \_ -> pure (),
      {- the editor's text now, parsed on a thread of its own (golem-lsp ADR
      0006); the workspace's CST when it has the same text -}
      requestHandler SMethod_TextDocumentSemanticTokensFull $ \(TRequestMessage _ _ _ (SemanticTokensParams _ _ (TextDocumentIdentifier docUri))) respond -> do
        st <- state
        enc <- encoding
        mws <- liftIO (readTVarIO wsVar)
        mvf <- getVirtualFile (toNormalizedUri docUri)
        env <- getLspEnv
        let empty = SemanticTokens Nothing []
            {- every number computed here: a thunk in the response would be
            computed by the thread that sends the responses, and hold up
            the responses after it -}
            answer toks = do
              let r = fromRight empty (makeSemanticTokens defaultSemanticTokensLegend toks)
                  SemanticTokens _ ds = r
              _ <- evaluate (foldl' (+) 0 ds)
              runLspT env (respond (Right (InL r)))
        case (relPath st docUri, virtualFileText <$> mvf) of
          (Just p, Just text)
            | takeExtension p == ".gm" ->
                void . liftIO . forkIO $ do
                  let cached = do
                        src <- mws >>= (`sourceOf` p)
                        guard (srcText src == text)
                        pure (srcCst src)
                      toks = maybe (F.semanticTokens enc text) (F.semanticTokensOf enc text) cached
                  answer toks
            -- a .emet, from its lossless syntax tree (docs/adr/0170)
            | isEmet p -> void . liftIO . forkIO $ answer (F.emetSemanticTokens enc text)
          _ -> respond (Right (InL empty)),
      notificationHandler SMethod_TextDocumentDidClose $ \(TNotificationMessage _ _ (DidCloseTextDocumentParams (TextDocumentIdentifier uri))) -> do
        st <- state
        forM_ (relPath st uri) $ \p -> serially $ withWs $ \ws -> do
          ws' <- liftIO (closeFile ws p)
          commit Set.empty ws',
      requestHandler (SMethod_CustomMethod (Proxy @"golem/planFileMove")) $ \(TRequestMessage _ _ _ params) respond -> do
        enc <- encoding
        registration <- liftIO (readTVarIO moveWorkspace)
        result <- liftIO $ case registration of
          Just (Move.MoveV2, root) -> Move.planFileMoveVersion Move.MoveV2 enc (Just root) params
          _ -> Move.planFileMove enc (snd <$> registration) params
        respond (either (Left . TResponseError (InR ErrorCodes_InvalidRequest) "Cannot plan file move" . Just) Right result),
      requestHandler (SMethod_CustomMethod (Proxy @"golem/planMovedReferences")) $ \(TRequestMessage _ _ _ params) respond -> do
        enc <- encoding
        registration <- liftIO (readTVarIO moveWorkspace)
        let legacy = do
              (Move.MoveV1, root) <- registration
              pure root
        result <- liftIO (Move.planMovedReferences enc legacy params)
        respond (either (Left . TResponseError (InR ErrorCodes_InvalidRequest) "Cannot plan moved references" . Just) Right result),
      requestHandler SMethod_WorkspaceWillRenameFiles $ \(TRequestMessage _ _ _ (RenameFilesParams renames)) respond -> do
        st <- state
        enc <- encoding
        mws <- liftIO (readTVarIO wsVar)
        let pairsResult = traverse (renamePair st) renames >>= R.validateRenames
        safeRenames <- case pairsResult of
          Left _ -> pure True
          Right pairs -> liftIO (and <$> traverse (safeRenamePair (stRoot st)) pairs)
        case (mws, pairsResult, safeRenames) of
          (_, Left err, _) -> respond (Left (TResponseError (InR ErrorCodes_InvalidRequest) (T.pack err) Nothing))
          (Nothing, _, _) -> respond (Right (InR Null))
          (_, Right _, False) -> respond (Right (InR Null))
          (Just ws, Right pairs, True) -> do
            plot <- liftIO (readTVarIO plotVar)
            wiki <- liftIO (readTVarIO wikiVar)
            let projectFiles = [(stRoot st </> p, Nothing) | p <- ["manifest.toml", "style.toml"] <> wsSourceFiles ws <> emetSourceFiles ws <> maybe [] pure plot]
                wikiFiles = maybe [] (\(root, sheets) -> [(root </> p, Just p) | (p, _) <- sheets, map toLower (takeExtension p) == ".md"]) wiki
                wikiPairs = maybe [] (\(root, _) -> [(makeRelative root (stRoot st </> from), makeRelative root (stRoot st </> to)) | (from, to) <- pairs]) wiki
            planned <- forM (projectFiles <> wikiFiles) $ \(path, wikiSource) -> do
              let p = makeRelative (stRoot st) path
                  (safeRoot, safePath) = case (wikiSource, wiki) of
                    (Just wikiPath, Just (root, _)) -> (root, wikiPath)
                    _ -> (stRoot st, p)
              safe <- liftIO (resolveInRoot safeRoot safePath)
              exists <- liftIO (doesFileExist path)
              if (isNothing wikiSource && p `notElem` ["manifest.toml", "style.toml"] && takeExtension p `notElem` [".gm", ".emet"] && Just p /= plot) || either (const True) (const False) safe || not exists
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
                                            _ -> (if p == "manifest.toml" then R.planManifest else if p == "style.toml" then R.planStyle else if Just p == plot then R.planPlotCsv else if takeExtension p == ".emet" then R.planEmetImports else R.planImports) pairs source
                                        ) of
                      Left err -> pure (Left err)
                      Right edits -> do
                        let li = S.mkLineIndex source
                            textEdits = [InL (TextEdit (rangeWith enc li start end) replacement) | (start, end, replacement) <- edits]
                            doc = TextDocumentEdit (OptionalVersionedTextDocumentIdentifier uri version) textEdits
                        pure (Right (if null edits then Nothing else Just doc))
            case sequence planned of
              Left err -> respond (Left (TResponseError (InR ErrorCodes_InvalidRequest) (T.pack err) Nothing))
              Right docs -> case [InL doc | Just doc <- docs] of
                [] -> respond (Right (InR Null))
                edits -> respond (Right (InL (WorkspaceEdit Nothing (Just edits) Nothing))),
      notificationHandler SMethod_WorkspaceDidRenameFiles $ \(TNotificationMessage _ _ (RenameFilesParams renames)) -> do
        st <- state
        forM_ (traverse (renamePair st) renames >>= R.validateRenames) $ \pairs ->
          serially $ withWs $ \ws -> do
            ws' <- liftIO (renameWorkspace ws pairs)
            commit Set.empty ws',
      requestHandler SMethod_TextDocumentDefinition $ \(TRequestMessage _ _ _ (DefinitionParams doc pos _ _)) respond -> do
        enc <- encoding
        r <- atPosition doc pos $ \ws p off ->
          pure (map (toLocation ws) (F.definition ws p off))
        respond (Right (InR (InL (maybe [] (map (toLink enc)) r)))),
      requestHandler SMethod_TextDocumentTypeDefinition $ \(TRequestMessage _ _ _ (TypeDefinitionParams (TextDocumentIdentifier uri) pos _ _)) respond -> do
        st <- state
        enc <- encoding
        mws <- liftIO (readTVarIO wsVar)
        locations <- case (mws, relPath st uri) of
          (Just ws, Just p) -> do
            -- The editor can be ahead of the debounced evaluator, including
            -- in a type's declaring file. Do not use the old ranges then.
            current <- and <$> mapM (matchesWorkspaceText st ws) (Set.toList (Set.fromList (p : emetSourceFiles ws)))
            pure $ fromMaybe [] $ do
              guard current
              text <- navigationText ws p
              off <- F.fromLineCol enc (S.mkLineIndex text) (fromPosition pos)
              pure
                [ Location (fileUri ws target) (rangeWith enc (S.mkLineIndex targetText) start end)
                | F.Location target start end <- F.typeDefinition ws p off,
                  Just targetText <- [navigationText ws target]
                ]
          _ -> pure []
        respond (Right (InL (Definition (InR locations)))),
      requestHandler SMethod_TextDocumentReferences $ \(TRequestMessage _ _ _ (ReferenceParams doc pos _ _ _)) respond -> do
        enc <- encoding
        r <- atPosition doc pos $ \ws p off -> pure (map (toLspLocation enc . toLocation ws) (F.references ws p off))
        respond (Right (InL (fromMaybe [] r))),
      if prepareSupported then prepareRenameHandler else mempty,
      requestHandler SMethod_TextDocumentRename $ \(TRequestMessage _ _ _ (RenameParams _ doc pos newName)) respond -> do
        r <- withRenameTarget doc pos $ \enc wsAt target ->
          fmap (toEditWith enc wsAt) (target >>= \t -> F.runRename t newName)
        case r of
          Just (Right edit) -> respond (Right (InL edit))
          Just (Left e) -> respond (Left (TResponseError (InR ErrorCodes_InvalidRequest) (F.renameMessage e) Nothing))
          Nothing -> respond (Right (InR Null)),
      requestHandler SMethod_TextDocumentCompletion $ \(TRequestMessage _ _ _ (CompletionParams doc pos _ _ _)) respond -> do
        st <- state
        let TextDocumentIdentifier docUri = doc
        r <- case relPath st docUri of
          {- style.toml and preflight.toml (docs/adr ADR 0169): the text the
          editor has now, which the workspace gets only after the pause -}
          Just p | F.isSettingsFile p -> do
            enc <- encoding
            mvf <- getVirtualFile (toNormalizedUri docUri)
            pure $ do
              text <- virtualFileText <$> mvf
              off <- F.fromLineCol enc (S.mkLineIndex text) (fromPosition pos)
              pure (F.tomlFileCompletions p text off)
          _ -> atPosition doc pos $ \ws p off -> do
            fontCandidates <- liftIO (F.fontMetadataCompletions readMetadata ws p off)
            pure (F.completions ws p off <> fontCandidates)
        caps <- getClientCapabilities
        respond (Right (InL (maybe [] (map (completionItem (supportsSnippets caps))) r))),
      requestHandler SMethod_TextDocumentCodeAction $ \(TRequestMessage _ _ _ (CodeActionParams _ _ (TextDocumentIdentifier uri) selection@(Range a b) (CodeActionContext diagnostics only _))) respond -> do
        st <- state
        enc <- encoding
        mvf <- getVirtualFile (toNormalizedUri uri)
        mws <- liftIO (readTVarIO wsVar)
        let kind = CodeActionKind_RefactorRewrite
            action = do
              guard (maybe True (any (`elem` [CodeActionKind_Empty, CodeActionKind_Refactor, kind])) only)
              guard (S.lcLine (fromPosition a) == S.lcLine (fromPosition b))
              ws <- mws
              path <- relPath st uri
              src <- sourceOf ws path
              let text = maybe (srcText src) virtualFileText mvf
                  li = S.mkLineIndex text
              start <- exactOffset enc li a
              end <- exactOffset enc li b
              replacement <- F.rubyEdit src text start end
              let edit = WorkspaceEdit (Just (Map.singleton uri [TextEdit selection replacement])) Nothing Nothing
              pure (InR (CodeAction "仮の読みでルビを付ける" (Just kind) Nothing Nothing Nothing (Just edit) Nothing Nothing))
        case (relPath st uri >>= either (const Nothing) Just . normalizeRelative, mvf) of
          (Just path, Just vf)
            | isEmet path,
              maybe True (any (`elem` [CodeActionKind_Empty, CodeActionKind_QuickFix])) only -> do
                env <- getLspEnv
                void . liftIO . forkIO . runLspT env $ do
                  actions <- emetActions st enc uri path vf selection diagnostics
                  respond (Right (InL (map InR actions)))
          _ -> respond (Right (InL (maybe [] pure action))),
      requestHandler SMethod_TextDocumentHover $ \(TRequestMessage _ _ _ (HoverParams doc pos _)) respond -> do
        r <- atPosition doc pos $ \ws p off -> pure (F.hover ws p off)
        respond (Right (maybe (InR Null) (\t -> InL (Hover (InL (MarkupContent MarkupKind_PlainText t)) Nothing)) (join r))),
      requestHandler SMethod_TextDocumentFormatting $ \(TRequestMessage _ _ _ (DocumentFormattingParams _ (TextDocumentIdentifier docUri) _)) respond -> do
        st <- state
        enc <- encoding
        mws <- liftIO (readTVarIO wsVar)
        let edits = fromMaybe [] $ do
              ws <- mws
              p <- relPath st docUri
              text <- (srcText <$> sourceOf ws p) <|> emetText ws p
              new <- F.formatting ws p
              let end = F.toLineCol enc (lineIndexOf ws p) (byteLength text)
              pure [TextEdit (Range (Position 0 0) (toPosition end)) new]
        respond (Right (InL edits)),
      requestHandler SMethod_TextDocumentDocumentSymbol $ \(TRequestMessage _ _ _ (DocumentSymbolParams _ _ (TextDocumentIdentifier docUri))) respond -> do
        st <- state
        enc <- encoding
        mws <- liftIO (readTVarIO wsVar)
        mvf <- getVirtualFile (toNormalizedUri docUri)
        let syms = fromMaybe [] $ do
              p <- relPath st docUri
              if isEmet p
                then do
                  -- the declarations of a .emet, from the editor's text (docs/adr/0170)
                  text <- (virtualFileText <$> mvf) <|> (mws >>= (`emetText` p))
                  pure (map (emetSymbol enc (S.mkLineIndex text)) (emetOutline text))
                else do
                  ws <- mws
                  _ <- sourceOf ws p
                  pure (map (symbol enc (lineIndexOf ws p)) (F.outline ws p))
        respond (Right (InR (InL syms))),
      -- the bodies between ::: lines (root ADR 0459)
      requestHandler SMethod_TextDocumentFoldingRange $ \(TRequestMessage _ _ _ (FoldingRangeParams _ _ (TextDocumentIdentifier docUri))) respond -> do
        st <- state
        mws <- liftIO (readTVarIO wsVar)
        let ranges = fromMaybe [] $ do
              p <- relPath st docUri
              ws <- mws
              src <- sourceOf ws p
              pure [FoldingRange (fromIntegral a) Nothing (fromIntegral b) Nothing (Just FoldingRangeKind_Region) Nothing | (a, b) <- F.foldingRanges (srcText src)]
        respond (Right (InL ranges))
    ]
  where
    state = do
      root <- liftIO (readTVarIO rootVar)
      pure (State root)
    encoding = liftIO (readTVarIO encVar)
    withWs k = liftIO (readTVarIO wsVar) >>= maybe (pure ()) k
    -- Check the .emet and its imports against the editor, not the delayed
    -- project evaluation (root ADR 0555).
    emetActions st enc uri path vf (Range a b) ds = do
      let li = S.mkLineIndex (virtualFileText vf)
      case (exactOffset enc li a, exactOffset enc li b) of
        (Just start, Just end) | start <= end -> do
          ids <- liftIO (newIORef 0)
          let source p = do
                bytes <-
                  if p == path
                    then pure (Right (TE.encodeUtf8 (virtualFileText vf)))
                    else do
                      other <- getVirtualFile (toNormalizedUri (filePathToUri (stRoot st </> p)))
                      case other of
                        Just v -> pure (Right (TE.encodeUtf8 (virtualFileText v)))
                        Nothing -> liftIO $ do
                          resolved <- try $ do
                            safe <- resolveInRoot (stRoot st) p
                            traverse (BS.readFile . (stRoot st </>)) safe
                          pure $ case resolved :: Either IOException (Either PathError BS.ByteString) of
                            Left _ -> Left MissingFile
                            Right (Left Missing) -> Left MissingFile
                            Right (Left _) -> Left OutsideRoot
                            Right (Right bts) -> Right bts
                fid <- liftIO (atomicModifyIORef' ids (\n -> (n + 1, S.FileId n)))
                pure ((fid,) <$> bytes)
          (_, prog) <- loadProgram source [path]
          caps <- getClientCapabilities
          let actions =
                [ unusedPatternAction enc li uri (_lsp_version vf) (supportsVersionedEdits caps) ds l replacement
                | Just checked <- [prog],
                  (l, replacement) <- F.emetUnusedPatternEdits checked path start end
                ]
          _ <- liftIO (evaluate (length actions))
          current <- getVirtualFile (toNormalizedUri uri)
          pure [action | fmap (\v -> (_lsp_version v, virtualFileText v)) current == Just (_lsp_version vf, virtualFileText vf), action <- actions]
        _ -> pure []
    -- full-text sync: the VFS holds the text; evaluate after a pause
    changed uri = do
      st <- state
      forM_ (relPath st uri) $ \p -> do
        g <- liftIO (atomically (modifyTVar' dirtyVar (Set.insert p) >> modifyTVar' gen (+ 1) >> readTVar gen))
        env <- getLspEnv
        void . liftIO . forkIO $ do
          threadDelay debounceMicros
          current <- readTVarIO gen
          when (current == g) $ runLspT env $ serially (flushChanges st)
    flushChanges st = withWs $ \ws0 -> do
      dirty <- liftIO (atomically (readTVar dirtyVar <* writeTVar dirtyVar Set.empty))
      let step ws q = do
            mvf <- getVirtualFile (toNormalizedUri (filePathToUri (stRoot st </> q)))
            maybe (pure ws) (liftIO . updateFile ws q . virtualFileText) mvf
      unless (Set.null dirty) (foldlM step ws0 (Set.toList dirty) >>= commit dirty)
    {- one evaluation at a time (golem-lsp ADR 0005): a later evaluation
    starts from the result of an earlier one, and every changed file not
    yet evaluated is evaluated, whichever change ended the wait -}
    serially act = do
      env <- getLspEnv
      liftIO (withMVar lock (\_ -> runLspT env act))
    {- the workspace after a change: the watched table files follow the
    evaluation, then the diagnostics are published (golem-eval ADR 0004) -}
    commit edited ws = do
      ws' <- syncWatches ws
      liftIO (atomically (writeTVar wsVar (Just ws')))
      publishAll edited ws'
    {- asks the client to watch the table files the evaluation read, when
    they changed; a client without dynamic registration watches nothing -}
    syncWatches ws
      | tablesToWatch ws == wsWatchedTables ws = pure ws
      | otherwise = do
          old <- liftIO (readTVarIO watchVar)
          forM_ old unregisterCapability
          let want = tablesToWatch ws
              watchers = [FileSystemWatcher (GlobPattern (InR (RelativePattern (baseUri ws) (Pattern (watchGlob p))))) Nothing | p <- Set.toList want]
          tok <-
            if Set.null want
              then pure Nothing
              else registerCapability mempty SMethod_WorkspaceDidChangeWatchedFiles (DidChangeWatchedFilesRegistrationOptions watchers) watchedChanged
          liftIO (atomically (writeTVar watchVar tok))
          pure ws {wsWatchedTables = if isJust tok then want else Set.empty}
    baseUri ws = InR (filePathToUri (wsRoot ws))
    -- a watched table file changed on disk: the project is evaluated again
    watchedChanged (TNotificationMessage _ _ (DidChangeWatchedFilesParams events)) = do
      st <- state
      withWs $ \ws ->
        when (tableFilesChanged ws [p | FileEvent u _ <- events, Just p <- [relPath st u]]) $ do
          serially $ withWs $ \ws1 -> do
            ws' <- liftIO (reloadWorkspace ws1)
            commit Set.empty ws'
    prepareRenameHandler =
      requestHandler SMethod_TextDocumentPrepareRename $ \(TRequestMessage _ _ _ (PrepareRenameParams doc pos _)) respond -> do
        prepared <- withRenameTarget doc pos $ \enc (_, lineIndex) resolved -> do
          target <- resolved
          let name = F.renamePlaceholder target
              F.Location p start end = F.renameLocation target
          _ <- F.runRename target name
          pure (PrepareRenameResult (InR (InL (PrepareRenamePlaceholder (rangeWith enc (lineIndex p) start end) name))))
        respond (Right (maybe (InR Null) InL (prepared >>= either (const Nothing) Just)))
    -- A change can arrive between the prepare and rename requests, inside
    -- the diagnostics debounce interval. Both requests use the latest VFS.
    withRenameTarget doc pos answer = serially $ do
      st <- state
      flushChanges st
      enc <- encoding
      mws <- liftIO (readTVarIO wsVar)
      let TextDocumentIdentifier uri = doc
      case (mws, relPath st uri) of
        (Just ws, Just p) | isJust (sourceOf ws p) || isJust (emetText ws p) || settingsFile p -> do
          manifest <- editorText (stRoot st </> "manifest.toml")
          styleText <- editorText (stRoot st </> "style.toml")
          let wsAt@(current, lineIndex) = renameLines ws manifest styleText
          pure $ do
            off <- F.fromLineCol enc (lineIndex p) (fromPosition pos)
            pure (answer enc wsAt (F.resolveRename current manifest styleText p off))
        _ -> pure Nothing
    editorText path = do
      mvf <- getVirtualFile (toNormalizedUri (filePathToUri path))
      case virtualFileText <$> mvf of
        Just t -> pure (Just t)
        Nothing -> liftIO (either (const Nothing) Just . TE.decodeUtf8' <$> BS.readFile path) `orIfMissing` path
    atPosition doc pos k = do
      st <- state
      enc <- encoding
      mws <- liftIO (readTVarIO wsVar)
      let TextDocumentIdentifier docUri = doc
      case (mws, relPath st docUri) of
        -- a .gm, or a .emet the project uses (docs/adr/0162)
        (Just ws, Just p) | isJust (sourceOf ws p) || isJust (emetText ws p) || settingsFile p -> do
          current <- foldM (currentSetting st) ws ["style.toml", "manifest.toml"]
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
      vf <- getVirtualFile (toNormalizedUri (filePathToUri (stRoot st </> p)))
      pure (maybe ws (\file -> ws {wsOverlay = Map.insert p (virtualFileText file) (wsOverlay ws)}) vf)
    relPath st uri = makeRelative (stRoot st) <$> uriToFilePath uri
    renamePair st (FileRename old new) = do
      from <- maybe (Left "old URI is not a file") Right (uriToFilePath (Uri old))
      to <- maybe (Left "new URI is not a file") Right (uriToFilePath (Uri new))
      a <- either (Left . show) Right (normalizeRelative (makeRelative (stRoot st) from))
      b <- either (Left . show) Right (normalizeRelative (makeRelative (stRoot st) to))
      pure (a, b)
    toLocation ws (F.Location p s e) = (ws, p, s, e)
    toLspLocation enc (ws, p, s, e) = Location (fileUri ws p) (rangeIn enc ws p s e)
    toLink enc (ws, p, s, e) = DefinitionLink (LocationLink Nothing (fileUri ws p) (rangeIn enc ws p s e) (rangeIn enc ws p s e))
    fileUri ws p = filePathToUri (wsRoot ws </> p)
    toEditWith enc (ws, li) pairs =
      WorkspaceEdit
        (Just (Map.fromListWith (<>) [(fileUri ws p, [TextEdit (rangeWith enc (li p) s e) t]) | (F.Location p s e, t) <- pairs]))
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
    last published to them (golem-lsp ADR 0005) -}
    publishAll edited ws = do
      enc <- encoding
      old <- liftIO (readTVarIO pubVar)
      let now = Map.mapWithKey (map . toDiagnostic enc . lineIndexOf ws) (diagnosticsFor ws)
          cleared = Map.map (const []) (Map.difference old now)
          new = Map.union now cleared
      forM_ (Map.toList new) $ \(p, ds) ->
        when (Set.member p edited || Map.findWithDefault [] p old /= ds) $
          sendNotification SMethod_TextDocumentPublishDiagnostics (PublishDiagnosticsParams (fileUri ws p) Nothing ds)
      liftIO (atomically (writeTVar pubVar (Map.filter (not . null) new)))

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

toDiagnostic :: F.Encoding -> S.LineIndex -> S.Diagnostic -> Diagnostic
toDiagnostic enc li d =
  let sp = S.diagSpan d
      S.DiagnosticCode code = S.diagCode d
   in Diagnostic
        (Range (toPosition (F.toLineCol enc li (S.spanStart sp))) (toPosition (F.toLineCol enc li (S.spanEnd sp))))
        (Just (lspSeverity (S.diagSeverity d)))
        (Just (InR code))
        -- the section of docs/diagnostics.md on main (golem-cli ADR 0005)
        (CodeDescription . Uri <$> codeDescriptionUrl (S.diagCode d))
        (Just "golem")
        (S.diagMessage d)
        Nothing
        Nothing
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

-- | A declaration of a .emet (docs/adr/0170).
emetSymbol :: F.Encoding -> S.LineIndex -> O.Symbol -> DocumentSymbol
emetSymbol enc li o =
  let range a b = Range (toPosition (F.toLineCol enc li a)) (toPosition (F.toLineCol enc li b))
      kind = case O.symKind o of
        O.SymFunction -> SymbolKind_Function
        O.SymVariable -> SymbolKind_Variable
        O.SymEnum -> SymbolKind_Enum
        O.SymStruct -> SymbolKind_Struct
        O.SymEnumMember -> SymbolKind_EnumMember
        O.SymField -> SymbolKind_Field
        O.SymTypeParameter -> SymbolKind_TypeParameter
        O.SymModule -> SymbolKind_Module
   in DocumentSymbol (O.symName o) (O.symDetail o) kind Nothing Nothing (range (O.symStart o) (O.symEnd o)) (range (O.symNameStart o) (O.symNameEnd o)) (Just (map (emetSymbol enc li) (O.symChildren o)))

symbol :: F.Encoding -> S.LineIndex -> F.Outline -> DocumentSymbol
symbol enc li o =
  let r = Range (toPosition (F.toLineCol enc li (F.olStart o))) (toPosition (F.toLineCol enc li (F.olEnd o)))
   in DocumentSymbol (if T.null (F.olTitle o) then "（無題）" else F.olTitle o) Nothing SymbolKind_String Nothing Nothing r r (Just (map (symbol enc li) (F.olChildren o)))
