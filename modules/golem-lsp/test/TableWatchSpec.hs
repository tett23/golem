{-# LANGUAGE GADTs #-}

-- | Diagnostics on table files, and watching them (golem-eval ADR 0004).
module TableWatchSpec (tableWatchTests) where

import Control.Concurrent (forkIO)
import Control.Monad (forM_, void)
import Control.Monad.IO.Class (liftIO)
import Data.ByteString qualified as BS
import Data.List (sort)
import Data.Map.Strict qualified as Map
import Data.Maybe (fromMaybe)
import Data.Set qualified as Set
import Data.Text (Text)
import Data.Text qualified as T
import Data.Text.Encoding qualified as TE
import Golem.Evaluate (Evaluated (..))
import Golem.Lsp.Features (hover)
import Golem.Lsp.Server (runGolemLspWithHandles)
import Golem.Lsp.Workspace
import Golem.Syntax
import Golem.TestSupport.Manifest (manifestToml, testManifest)
import Language.LSP.Protocol.Message qualified as M
import Language.LSP.Protocol.Types qualified as L
import Language.LSP.Test qualified as LT
import Support (codesOf)
import System.Directory (canonicalizePath, createDirectoryIfMissing)
import System.FilePath (takeDirectory, (</>))
import System.IO (hClose)
import System.IO.Temp (withSystemTempDirectory)
import System.Process (createPipe)
import Test.Tasty
import Test.Tasty.HUnit

manifest :: BS.ByteString
manifest = TE.encodeUtf8 (manifestToml testManifest)

-- | A project whose a.gm refers to a ragged TSV and a ragged CSV.
withTableProject :: (FilePath -> IO a) -> IO a
withTableProject =
  withProject
    [ ("a.gm", "@table data/x.tsv\n\n@table data/x.csv\n"),
      ("data/x.tsv", "a\tb\nc\n"),
      ("data/x.csv", "a,b\nc\n"),
      ("data/y.tsv", "a\tb\n1\t2\n")
    ]

-- | A project of the manifest and the files given, in a temporary directory.
withProject :: [(FilePath, BS.ByteString)] -> (FilePath -> IO a) -> IO a
withProject files act = withSystemTempDirectory "golem-lsp-tables" $ \tmp0 -> do
  tmp <- canonicalizePath tmp0
  forM_ (("manifest.toml", manifest) : files) $
    \(p, bytes) -> createDirectoryIfMissing True (takeDirectory (tmp </> p)) >> BS.writeFile (tmp </> p) bytes
  act tmp

tableWatchTests :: TestTree
tableWatchTests =
  testGroup
    "table files (golem-eval ADR 0004)"
    [ -- ADR 0042: the metacharacters of a path are bracket expressions of one character
      testCase "the glob of a table file escapes the metacharacters of its path" $ do
        watchGlob "a*b?.tsv" @?= "a[*]b[?].tsv"
        watchGlob "data/[x]{y}.csv" @?= "data/[[]x[]][{]y[}].csv"
        watchGlob "data/x.tsv" @?= "data/x.tsv",
      testCase "Golem ADR 0328 I1: G02154 is published on the table file" $ withTableProject $ \dir -> do
        ws <- openWorkspace dir
        codesOf ws "data/x.tsv" @?= ["G02154"]
        codesOf ws "data/x.csv" @?= ["G02154"],
      testCase "the editor's text of an open table file comes before the disk" $ withTableProject $ \dir -> do
        ws0 <- openWorkspace dir
        ws <- updateFile ws0 "data/x.tsv" "a\tb\nc\td\n"
        codesOf ws "data/x.tsv" @?= []
        codesOf ws "data/x.csv" @?= ["G02154"],
      testCase "the table files to watch, and which notifications re-evaluate" $ withTableProject $ \dir -> do
        ws <- openWorkspace dir
        tablesToWatch ws @?= Set.fromList ["data/x.csv", "data/x.tsv", "manifest.toml", "plugins.lock", "style.toml"]
        tableFilesChanged ws {wsWatchedTables = tablesToWatch ws} ["data/x.tsv"] @?= True
        tableFilesChanged ws {wsWatchedTables = tablesToWatch ws} ["data/y.tsv", "a.gm"] @?= False
        open <- updateFile ws "data/x.tsv" "a\tb\nc\n"
        tableFilesChanged open {wsWatchedTables = tablesToWatch ws} ["data/x.tsv"] @?= False
        styleOpen <- updateFile ws "style.toml" ""
        tableFilesChanged styleOpen {wsWatchedTables = tablesToWatch ws} ["style.toml"] @?= True,
      testCase "ADR 0343: only a positional table path is watched" $
        withProject [("a.gm", "@table data/p.tsv\n\n@table src=data/s.tsv\n"), ("data/p.tsv", "a\tb\n1\t2\n"), ("data/s.tsv", "a\tb\n1\t2\n")] $ \dir -> do
          ws <- openWorkspace dir
          tablesToWatch ws @?= Set.fromList ["data/p.tsv", "manifest.toml", "plugins.lock", "style.toml"]
          tableFilesChanged ws {wsWatchedTables = tablesToWatch ws} ["data/s.tsv"] @?= False
          tableFilesChanged ws {wsWatchedTables = tablesToWatch ws} ["data/p.tsv"] @?= True,
      testCase "a client with dynamic registration watches the table files; a fixed file clears G02154" $ withTableProject $ \dir -> do
        (regs, cleared, afterSwitch, unchanged) <- lspSession True dir $ do
          _ <- waitDiagnostics dir "data/x.tsv" (not . null)
          regs <- watched
          liftIO (BS.writeFile (dir </> "data/x.tsv") "a\tb\nc\td\n")
          LT.sendNotification M.SMethod_WorkspaceDidChangeWatchedFiles (L.DidChangeWatchedFilesParams [L.FileEvent (L.filePathToUri (dir </> "data/x.tsv")) L.FileChangeType_Changed])
          cleared <- waitDiagnostics dir "data/x.tsv" null
          doc <- LT.openDoc "a.gm" "golem"
          LT.changeDoc doc [L.TextDocumentContentChangeEvent (L.InR (L.TextDocumentContentChangeWholeDocument "@table data/y.tsv\n"))]
          afterSwitch <- waitRegistration
          LT.changeDoc doc [L.TextDocumentContentChangeEvent (L.InR (L.TextDocumentContentChangeWholeDocument "本文。\n\n@table data/y.tsv\n"))]
          unchanged <- registrationsUntilDiagnostics dir "a.gm"
          pure (regs, cleared, afterSwitch, unchanged)
        regs @?= ["data/x.csv", "data/x.tsv", "manifest.toml", "plugins.lock", "style.toml"]
        cleared @?= []
        afterSwitch @?= ["data/y.tsv", "manifest.toml", "plugins.lock", "style.toml"]
        unchanged @?= 0,
      -- security audit 2026-10-18, C14: the name of a table file is not a glob
      testCase "a table file named with * and ? is watched as that file, not as a glob" $
        withProject [("a.gm", "@table data/x*y?.tsv\n"), ("data/x*y?.tsv", "a\tb\nc\n"), ("data/xZyQ.tsv", "a\tb\nc\td\n")] $ \dir -> do
          regs <- lspSession True dir $ do
            _ <- waitDiagnostics dir "data/x*y?.tsv" (not . null)
            watched
          -- the pattern itself: a watcher that registers nothing fails too (docs/adr/0066)
          regs @?= ["data/x[*]y[?].tsv", "manifest.toml", "plugins.lock", "style.toml"],
      -- docs/adr/0161
      testCase "the files of [functions.requires] are watched, and creating a missing one publishes the diagnostics again" $
        withProject [("a.gm", "一。\n"), ("manifest.toml", manifest <> "\n[functions.requires]\nfile = [\"data/words.tsv\"]\n")] $ \dir -> do
          ws <- openWorkspace dir
          -- with the notice of no style.toml
          codesOf ws "manifest.toml" @?= ["G03102", "G03023"]
          tablesToWatch ws @?= Set.fromList ["data/words.tsv", "manifest.toml", "plugins.lock", "style.toml"]
          cleared <- lspSession True dir $ do
            _ <- waitDiagnostics dir "manifest.toml" (elem "G03102")
            liftIO (createDirectoryIfMissing True (dir </> "data") >> BS.writeFile (dir </> "data/words.tsv") "a\tb\n")
            LT.sendNotification M.SMethod_WorkspaceDidChangeWatchedFiles (L.DidChangeWatchedFilesParams [L.FileEvent (L.filePathToUri (dir </> "data/words.tsv")) L.FileChangeType_Created])
            waitDiagnostics dir "manifest.toml" (notElem "G03102")
          cleared @?= ["G03023"],
      testCase "root ADR 0873: the files of [code.grammars] are watched, and creating or correcting one publishes the diagnostics again" $
        withProject [("a.gm", "一。\n"), ("style.toml", "[code.grammars]\nnim = \"g/nim.hpeg\"\n")] $ \dir -> do
          ws <- openWorkspace dir
          codesOf ws "style.toml" @?= ["G03448"]
          assertBool "one that is not there" (Set.member "g/nim.hpeg" (tablesToWatch ws))
          (broken, fixed, again) <- lspSession True dir $ do
            _ <- waitDiagnostics dir "style.toml" (elem "G03448")
            let write kind bytes = do
                  liftIO (createDirectoryIfMissing True (dir </> "g") >> BS.writeFile (dir </> "g/nim.hpeg") bytes)
                  LT.sendNotification M.SMethod_WorkspaceDidChangeWatchedFiles (L.DidChangeWatchedFilesParams [L.FileEvent (L.filePathToUri (dir </> "g/nim.hpeg")) kind])
            write L.FileChangeType_Created "%module Nim\nToks <- Nowhere\n"
            broken <- waitDiagnostics dir "g/nim.hpeg" (not . null)
            write L.FileChangeType_Changed "%module Nim\nToks <- .*\n"
            fixed <- waitDiagnostics dir "g/nim.hpeg" null
            write L.FileChangeType_Changed "%module Nim\nToks <- .*\n%{ }%\n"
            again <- waitDiagnostics dir "g/nim.hpeg" (not . null)
            pure (broken, fixed, again)
          (broken, fixed, again) @?= (["G03447"], [], ["G03447"]),
      -- docs/adr/0185
      testCase "manifest.toml is watched; a change of [vars] on the disk evaluates again" $
        withProject [("a.gm", "[= vars.product]\n")] $ \dir -> do
          ws <- openWorkspace dir
          codesOf ws "a.gm" @?= ["G02002"]
          assertBool "manifest.toml is watched" (Set.member "manifest.toml" (tablesToWatch ws))
          tableFilesChanged ws {wsWatchedTables = tablesToWatch ws} ["manifest.toml"] @?= True
          BS.writeFile (dir </> "manifest.toml") (manifest <> "\n[vars]\nproduct = \"Golem\"\n")
          ws' <- reloadWorkspace ws
          codesOf ws' "a.gm" @?= []
          hover ws' "a.gm" 3 @?= Just "Golem"
          BS.writeFile (dir </> "manifest.toml") manifest
          cleared <- lspSession True dir $ do
            _ <- waitDiagnostics dir "a.gm" (elem "G02002")
            liftIO (BS.writeFile (dir </> "manifest.toml") (manifest <> "\n[vars]\nproduct = \"Golem\"\n"))
            LT.sendNotification M.SMethod_WorkspaceDidChangeWatchedFiles (L.DidChangeWatchedFilesParams [L.FileEvent (L.filePathToUri (dir </> "manifest.toml")) L.FileChangeType_Changed])
            waitDiagnostics dir "a.gm" null
          cleared @?= [],
      testCase "root ADR 0614 I7: a change of style.toml evaluates a function that reads setting again, and publishes its diagnostics again" $
        withProject [("a.gm", "@import functions/mark.emet * as m\n\n@m.mark\n"), ("functions/mark.emet", settingEmet), ("style.toml", "")] $ \dir -> do
          ws <- openWorkspace dir
          codesOf ws "a.gm" @?= []
          assertBool "style.toml is watched" (Set.member "style.toml" (evTableFilesOf ws))
          BS.writeFile (dir </> "style.toml") verticalStyle
          ws' <- reloadWorkspace ws
          codesOf ws' "a.gm" @?= ["G02047"]
          (horizontal, vertical) <- lspSession True dir $ do
            _ <- waitDiagnostics dir "a.gm" (elem "G02047")
            let change bytes = do
                  liftIO (BS.writeFile (dir </> "style.toml") bytes)
                  LT.sendNotification M.SMethod_WorkspaceDidChangeWatchedFiles (L.DidChangeWatchedFilesParams [L.FileEvent (L.filePathToUri (dir </> "style.toml")) L.FileChangeType_Changed])
            change ""
            horizontal <- waitDiagnostics dir "a.gm" null
            change verticalStyle
            vertical <- waitDiagnostics dir "a.gm" (elem "G02047")
            pure (horizontal, vertical)
          (horizontal, vertical) @?= ([], ["G02047"]),
      -- docs/adr/0162
      testCase "the .emet that the project reads are watched, also those that a .emet imports, and a change of one that is not open evaluates again" $
        withProject [("a.gm", "@import functions/mark.emet * as m\n\n@m.mark\n"), ("functions/mark.emet", importingEmet), ("functions/style.emet", unknownStyle)] $ \dir -> do
          ws <- openWorkspace dir
          codesOf ws "a.gm" @?= ["G02047"]
          let emets = ["functions/mark.emet", "functions/style.emet"]
          filter (`Set.member` tablesToWatch ws) emets @?= emets
          (regs, cleared, broken, fixed) <- lspSession True dir $ do
            _ <- waitDiagnostics dir "a.gm" (elem "G02047")
            regs <- watched
            let change file bytes = do
                  liftIO (BS.writeFile (dir </> file) bytes)
                  LT.sendNotification M.SMethod_WorkspaceDidChangeWatchedFiles (L.DidChangeWatchedFilesParams [L.FileEvent (L.filePathToUri (dir </> file)) L.FileChangeType_Changed])
            change "functions/style.emet" plainStyle
            cleared <- waitDiagnostics dir "a.gm" null
            -- one that does not check is still watched
            change "functions/mark.emet" "pub mark :: \n"
            broken <- waitDiagnostics dir "functions/mark.emet" (not . null)
            change "functions/mark.emet" importingEmet
            fixed <- waitDiagnostics dir "functions/mark.emet" null
            pure (regs, cleared, broken, fixed)
          filter (`elem` regs) emets @?= emets
          (cleared, null broken, fixed) @?= ([], False, []),
      testCase "a client without dynamic registration is not asked to watch" $ withTableProject $ \dir -> do
        regs <- lspSession False dir $ do
          _ <- waitDiagnostics dir "data/x.tsv" (not . null)
          watched
        regs @?= [],
      testCase "a large table is G02088 at its @table (docs/adr ADR 0043)" $ withTableProject $ \dir -> do
        BS.writeFile (dir </> "data/big.tsv") (BS.concat (replicate 10001 "a\tb\n"))
        ws0 <- openWorkspace dir
        ws <- updateFile ws0 "a.gm" "本文。\n\n@table data/big.tsv\n"
        [(c, spanStart (diagSpan d), spanEnd (diagSpan d)) | d <- fromMaybe [] (Map.lookup "a.gm" (diagnosticsFor ws)), let DiagnosticCode c = diagCode d]
          @?= [("G02088", 11, 31)]
    ]

{- | A block command that reads the writing mode (root ADR 0614): in
vertical writing a paragraph of a style no style.toml defines (G02047).
-}

-- | A function of a paragraph of the style that functions/style.emet names.
importingEmet :: BS.ByteString
importingEmet =
  TE.encodeUtf8 $
    T.unlines
      [ "import golem_host",
        "import \"./style.emet\"",
        "@block",
        "pub mark :: Blocks",
        "mark = shown"
      ]

unknownStyle, plainStyle :: BS.ByteString
unknownStyle = shownAs "block::styled :nonexistent (inline::text \"v\")"
plainStyle = shownAs "block::paragraph (inline::text \"h\")"

shownAs :: Text -> BS.ByteString
shownAs body = TE.encodeUtf8 (T.unlines ["import golem_host", "pub shown :: Blocks", "shown = " <> body])

settingEmet :: BS.ByteString
settingEmet =
  TE.encodeUtf8 $
    T.unlines
      [ "import golem_host",
        "@block",
        "pub mark :: <GolemSetting> Blocks",
        "mark = case setting::writingMode () of {",
        "  Vertical -> block::styled :nonexistent (inline::text \"v\")",
        "  Horizontal -> block::paragraph (inline::text \"h\")",
        "}"
      ]

-- | A style of vertical writing.
verticalStyle :: BS.ByteString
verticalStyle = "[page]\nsize = \"B6\"\nbinding = \"right\"\nwriting-mode = \"vertical\"\n\n[page.grid]\nfont-size = \"13Q\"\ncharacters = 42\nlines = 16\nline-pitch = \"22H\"\ncolumns = 1\nposition = { top = \"18mm\", gutter = \"20mm\" }\n"

-- | The files the evaluation of the workspace reads besides the sources.
evTableFilesOf :: Workspace -> Set.Set FilePath
evTableFilesOf = maybe Set.empty evTableFiles . wsEvaluated

-- | A session against the server, with or without dynamic registration of watched files.
lspSession :: Bool -> FilePath -> LT.Session a -> IO a
lspSession dynamic dir s = do
  (serverIn, clientOut) <- createPipe
  (clientIn, serverOut) <- createPipe
  void (forkIO (void (runGolemLspWithHandles (const (pure Nothing)) Nothing serverIn serverOut)))
  let caps = if dynamic then LT.fullLatestClientCaps else noWatching LT.fullLatestClientCaps
  r <- LT.runSessionWithHandles clientOut clientIn LT.defaultConfig {LT.ignoreRegistrationRequests = False} caps dir s
  hClose clientOut
  pure r
  where
    noWatching (L.ClientCapabilities w t n win gen ex) =
      L.ClientCapabilities (fmap (\ws -> ws {L._didChangeWatchedFiles = Nothing}) w) t n win gen ex

-- | The patterns of the registered watchers.
watched :: LT.Session [FilePath]
watched = sort . concatMap patterns <$> LT.getRegisteredCapabilities
  where
    patterns :: M.SomeRegistration -> [FilePath]
    patterns (M.SomeRegistration (M.TRegistration _ M.SMethod_WorkspaceDidChangeWatchedFiles (Just (L.DidChangeWatchedFilesRegistrationOptions ws)))) =
      [T.unpack p | L.FileSystemWatcher (L.GlobPattern (L.InR (L.RelativePattern _ (L.Pattern p)))) _ <- ws]
    patterns _ = []

-- | The diagnostics published for a file once they satisfy @ok@, by code.
waitDiagnostics :: FilePath -> FilePath -> ([Text] -> Bool) -> LT.Session [Text]
waitDiagnostics dir p ok = do
  msg <- LT.anyMessage
  case msg of
    M.FromServerMess M.SMethod_TextDocumentPublishDiagnostics (M.TNotificationMessage _ _ (L.PublishDiagnosticsParams u _ ds))
      | L.uriToFilePath u == Just (dir </> p),
        let cs = [c | L.Diagnostic _ _ (Just (L.InR c)) _ _ _ _ _ _ <- ds],
        ok cs ->
          pure cs
    _ -> waitDiagnostics dir p ok

-- | The patterns after the next registration.
waitRegistration :: LT.Session [FilePath]
waitRegistration = do
  msg <- LT.anyMessage
  case msg of
    M.FromServerMess M.SMethod_ClientRegisterCapability _ -> watched
    _ -> waitRegistration

-- | How many registrations come before the next diagnostics of a file.
registrationsUntilDiagnostics :: FilePath -> FilePath -> LT.Session Int
registrationsUntilDiagnostics dir p = go 0
  where
    go :: Int -> LT.Session Int
    go n = do
      msg <- LT.anyMessage
      case msg of
        M.FromServerMess M.SMethod_ClientRegisterCapability _ -> go (n + 1)
        M.FromServerMess M.SMethod_ClientUnregisterCapability _ -> go (n + 1)
        M.FromServerMess M.SMethod_TextDocumentPublishDiagnostics (M.TNotificationMessage _ _ (L.PublishDiagnosticsParams u _ _))
          | L.uriToFilePath u == Just (dir </> p) -> pure n
        _ -> go n
