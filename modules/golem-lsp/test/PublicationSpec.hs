{-# LANGUAGE DataKinds #-}
{-# LANGUAGE DuplicateRecordFields #-}

{- | golem/setPublication (root ADR 0848): a project read by the manifest and
the style of an edition, and a new name in the book of manifest.toml too.
-}
module PublicationSpec (publicationTests, labelOf) where

import Control.Applicative ((<|>))
import Control.Concurrent (forkIO)
import Control.Concurrent.MVar
import Control.Monad (forM_, void)
import Control.Monad.IO.Class (liftIO)
import Data.Aeson (Value (..), object, (.=))
import Data.Map.Strict qualified as Map
import Data.Maybe (fromMaybe)
import Data.Proxy (Proxy (..))
import Data.Text (Text)
import Data.Text qualified as T
import Data.Text.Encoding qualified as TE
import Golem.Lsp.Server (Typesetters (..), runGolemLspWithHandles)
import Golem.Lsp.SheetPdf (SheetAsk (..), SheetTypesetter)
import Golem.Lsp.Workspace
import Golem.Project.Files (Files (..))
import Golem.Syntax qualified as S
import Language.LSP.Protocol.Message qualified as M
import Language.LSP.Protocol.Types qualified as L
import Language.LSP.Test qualified as LT
import SheetPdfSpec (setter)
import Support (noTypesetters)
import System.Directory (canonicalizePath, createDirectoryIfMissing)
import System.FilePath (makeRelative, takeDirectory, (</>))
import System.IO (hClose)
import System.IO.Temp (withSystemTempDirectory)
import System.Process (createPipe)
import Test.Tasty (TestTree, testGroup)
import Test.Tasty.HUnit

publicationTests :: TestTree
publicationTests =
  testGroup
    "root ADR 0848: golem/setPublication"
    [ testCase "root ADR 0848: the labels of the edition alone are completed after it is chosen, and not after null" $ withBook [] $ \dir -> do
        (before, chosen, after) <- session dir $ do
          doc <- LT.openDoc "one.gm" "golem"
          let labels = map labelOf <$> LT.getCompletions doc (L.Position 5 11)
          a <- labels
          setPublication dir (String "editions/bunko.toml") >>= succeeded
          b <- labels
          setPublication dir Null >>= succeeded
          c <- labels
          pure (a, b, c)
        ("essay" `elem` before, "note" `elem` before) @?= (False, True)
        ("essay" `elem` chosen, "note" `elem` chosen) @?= (True, False)
        after @?= before,
      testCase "root ADR 0848: a label of a shared sheet renamed from the edition is renamed in the sheets of the book alone too, once at each place" $ withBook [] $ \dir -> do
        (alone, edition) <- session dir $ do
          doc <- LT.openDoc "one.gm" "golem"
          a <- renamed dir doc (L.Position 0 8) "first"
          setPublication dir (String "editions/bunko.toml") >>= succeeded
          b <- renamed dir doc (L.Position 0 8) "first"
          pure (a, b)
        Map.map length alone @?= Map.fromList [("note.gm", 1), ("one.gm", 2)]
        Map.map length edition @?= Map.fromList [("essay.gm", 1), ("note.gm", 1), ("one.gm", 2)],
      testCase "root ADR 0848: a sheet that is moved is moved in both manifests" $ withBook [] $ \dir -> do
        files <- session dir $ do
          _ <- LT.openDoc "one.gm" "golem"
          setPublication dir (String "editions/bunko.toml") >>= succeeded
          let uri p = L.getUri (L.filePathToUri (dir </> p))
          r <- LT.request M.SMethod_WorkspaceWillRenameFiles (L.RenameFilesParams [L.FileRename (uri "one.gm") (uri "first.gm")])
          case r of
            M.TResponseMessage _ _ (Right (L.InL edit)) -> pure (Map.keys (editsOf dir edit))
            other -> error (show other)
        files @?= ["editions/bunko-manifest.toml", "manifest.toml"],
      testCase "root ADR 0848: what is not a project, or a publication out of it, is refused" $ withBook [] $ \dir -> do
        r <- session dir $ do
          _ <- LT.openDoc "one.gm" "golem"
          a <- setPublication (dir </> "editions") Null
          b <- setPublication dir (String "../bunko.toml")
          c <- setPublication dir (Number 1)
          pure [refusedWith a, refusedWith b, refusedWith c]
        r @?= replicate 3 (Just (L.InR L.ErrorCodes_InvalidParams)),
      testCase "root ADR 0848 I10: an error of the chosen manifest, style or publication is on that file, and goes with null" $
        withBook [("editions/bunko-style.toml", "[no-such-table]\nx = 1\n")] $ \dir -> do
          ws <- openWorkspace dir >>= selectPublication (Just "editions/bunko.toml")
          let codes w = Map.filter (not . null) (Map.mapKeys (chosenPath w) (Map.map (filter ((== S.Error) . S.diagSeverity)) (diagnosticsFor w)))
          Map.keys (codes ws) @?= ["editions/bunko-style.toml"]
          writeText dir "editions/bunko-manifest.toml" "no-such-key = 1\nchapters = [\"one.gm\"]\n"
          reloadWorkspace ws >>= (@?= ["editions/bunko-manifest.toml"]) . filter (/= "editions/bunko-style.toml") . Map.keys . codes
          writeText dir "editions/bunko.toml" "version = 2\n"
          reloadWorkspace ws >>= (@?= ["editions/bunko.toml"]) . Map.keys . codes
          selectPublication Nothing ws >>= (@?= []) . Map.keys . codes,
      testCase "root ADR 0848: golem/sheetPdf is given the publication and the settings that it was evaluated by, and null after null" $ withBook [] $ \dir -> do
        let typesetter = setter $ \ask -> do
              manifest <- filesRead (saFiles ask) "manifest.toml"
              pure (Right (object ["publication" .= saPublication ask, "manifest" .= TE.decodeUtf8 manifest]))
            given publication own = Right (object ["publication" .= (publication :: Maybe Text), "manifest" .= manifestOf own])
        answers <- sessionWith (Just typesetter) dir $ do
          a <- sheet dir "note.gm" >>= sheetAnswer
          setPublication dir (String "editions/bunko.toml") >>= succeeded
          b <- sheet dir "essay.gm" >>= sheetAnswer
          setPublication dir Null >>= succeeded
          c <- sheet dir "note.gm" >>= sheetAnswer
          pure [a, b, c]
        answers @?= [given Nothing "note.gm", given (Just "editions/bunko.toml") "essay.gm", given Nothing "note.gm"],
      testCase "root ADR 0848: a sheet that is being set when another publication is chosen is answered with the one it was asked under" $ withBook [] $ \dir -> do
        started <- newEmptyMVar
        release <- newEmptyMVar
        let typesetter = setter $ \ask -> putMVar started () >> takeMVar release >> pure (Right (object ["publication" .= saPublication ask]))
        r <- sessionWith (Just typesetter) dir $ do
          setPublication dir (String "editions/bunko.toml") >>= succeeded
          lid <- sheet dir "one.gm"
          liftIO (takeMVar started)
          setPublication dir Null >>= succeeded
          liftIO (putMVar release ())
          sheetAnswer lid
        r @?= Right (object ["publication" .= ("editions/bunko.toml" :: Text)]),
      testCase "root ADR 0848: the publication and the files it chooses are watched, in place of manifest.toml and style.toml" $ withBook [] $ \dir -> do
        ws <- openWorkspace dir >>= selectPublication (Just "editions/bunko.toml")
        let watched = ws {wsWatchedTables = tablesToWatch ws}
        [tableFilesChanged watched [p] | p <- ["editions/bunko.toml", "editions/bunko-manifest.toml", "editions/bunko-style.toml", "manifest.toml", "style.toml"]] @?= [True, True, True, False, False]
    ]

-- | The text of a completion.
labelOf :: L.CompletionItem -> Text
labelOf (L.CompletionItem l _ _ _ _ _ _ _ _ _ _ _ _ _ _ _ _ _ _) = l

type Answer = M.TResponseMessage ('M.Method_CustomMethod "golem/setPublication" :: M.Method 'M.ClientToServer 'M.Request)

setPublication :: FilePath -> Value -> LT.Session Answer
setPublication root publication =
  LT.request (M.SMethod_CustomMethod (Proxy @"golem/setPublication")) (object ["root" .= L.getUri (L.filePathToUri root), "publication" .= publication])

type SheetMethod = 'M.Method_CustomMethod "golem/sheetPdf" :: M.Method 'M.ClientToServer 'M.Request

sheet :: FilePath -> FilePath -> LT.Session (M.LspId SheetMethod)
sheet dir path =
  LT.sendRequest (M.SMethod_CustomMethod (Proxy @"golem/sheetPdf")) $
    object ["textDocument" .= object ["uri" .= L.getUri (L.filePathToUri (dir </> path))], "outputDir" .= (dir </> "out"), "approvedFonts" .= ([] :: [Value])]

-- | The answer to a request for a sheet, past whatever else the server sends, or the message of the error.
sheetAnswer :: M.LspId SheetMethod -> LT.Session (Either Text Value)
sheetAnswer lid = (resultOf <$> LT.responseForId (M.SMethod_CustomMethod (Proxy @"golem/sheetPdf")) lid) <|> (LT.anyMessage *> sheetAnswer lid)
  where
    resultOf (M.TResponseMessage _ _ r) = either (\(M.TResponseError _ message _) -> Left message) Right r

succeeded :: Answer -> LT.Session ()
succeeded (M.TResponseMessage _ _ r) = either (error . show) (const (pure ())) r

refusedWith :: Answer -> Maybe (L.LSPErrorCodes L.|? L.ErrorCodes)
refusedWith (M.TResponseMessage _ _ r) = either (\(M.TResponseError code _ _) -> Just code) (const Nothing) r

-- | The new texts by the files that a rename writes.
renamed :: FilePath -> L.TextDocumentIdentifier -> L.Position -> Text -> LT.Session (Map.Map FilePath [Text])
renamed dir doc pos name = do
  M.TResponseMessage _ _ r <- LT.request M.SMethod_TextDocumentRename (L.RenameParams Nothing doc pos name)
  pure $ case r of
    Right (L.InL edit) -> editsOf dir edit
    other -> error (show other)

editsOf :: FilePath -> L.WorkspaceEdit -> Map.Map FilePath [Text]
editsOf dir (L.WorkspaceEdit changes documents _) =
  Map.fromListWith (<>) $
    [(path uri, [t | L.TextEdit _ t <- es]) | (uri, es) <- maybe [] Map.toList changes]
      <> [(path uri, [t | L.InL (L.TextEdit _ t) <- es]) | L.InL (L.TextDocumentEdit (L.OptionalVersionedTextDocumentIdentifier uri _) es) <- fromMaybe [] documents]
  where
    path = maybe "" (makeRelative dir) . L.uriToFilePath

session :: FilePath -> LT.Session a -> IO a
session = sessionWith Nothing

sessionWith :: Maybe SheetTypesetter -> FilePath -> LT.Session a -> IO a
sessionWith typesetter dir act = do
  (serverIn, clientOut) <- createPipe
  (clientIn, serverOut) <- createPipe
  void (forkIO (void (runGolemLspWithHandles (const (pure Nothing)) noTypesetters {tsSheet = typesetter} serverIn serverOut)))
  r <- LT.runSessionWithHandles clientOut clientIn LT.defaultConfig {LT.messageTimeout = 20, LT.initialWorkspaceFolders = Just [L.WorkspaceFolder (L.filePathToUri dir) "book"]} LT.fullLatestClientCaps dir act
  hClose clientOut
  pure r

writeText :: FilePath -> FilePath -> Text -> IO ()
writeText dir p text = createDirectoryIfMissing True (takeDirectory (dir </> p)) >> writeFile (dir </> p) (T.unpack text)

{- | A book of a shared sheet and a sheet of its own, and an edition with
another in its place; each of the two refers to the shared one.
-}
withBook :: [(FilePath, Text)] -> (FilePath -> IO a) -> IO a
withBook files act = withSystemTempDirectory "golem-lsp-publication" $ \tmp -> do
  dir <- canonicalizePath tmp
  forM_ (book <> files) (uncurry (writeText dir))
  act dir
  where
    book =
      [ ("manifest.toml", manifestOf "note.gm"),
        ("style.toml", ""),
        ("editions/bunko-manifest.toml", manifestOf "essay.gm"),
        ("editions/bunko-style.toml", ""),
        ("editions/bunko.toml", "version = 1\n[selection]\nbook = \"bunko\"\n[profiles.bunko]\nkind = \"book\"\nmanifest = \"editions/bunko-manifest.toml\"\nstyle = \"editions/bunko-style.toml\"\noutput = \"bunko\"\n"),
        ("one.gm", "@label one\n# One\n\nBody.\n\n[ref-title one]\n"),
        ("note.gm", "@label note\n# Note\n\n[ref-title one]\n"),
        ("essay.gm", "@label essay\n# Essay\n\n[ref-title one]\n")
      ]

-- | The manifest of the shared sheet and another.
manifestOf :: Text -> Text
manifestOf own = "chapters = [\"one.gm\", \"" <> own <> "\"]\n\n[metadata]\nid = \"urn:uuid:11111111-2222-4333-8444-555555555555\"\ntitle = \"T\"\nlanguage = \"en\"\ndate = 2026-10-11\n\n[source]\nparagraph-separator = \"blank-line\"\n"
