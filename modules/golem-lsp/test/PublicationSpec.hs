{-# LANGUAGE DataKinds #-}
{-# LANGUAGE DuplicateRecordFields #-}

{- | golem/setPublication (root ADR 0848): a project read by the manifest and
the style of an edition, and a new name in the book of manifest.toml too.
-}
module PublicationSpec (publicationTests) where

import Control.Concurrent (forkIO)
import Control.Monad (forM_, void)
import Data.Aeson (Value (..), object, (.=))
import Data.Map.Strict qualified as Map
import Data.Maybe (fromMaybe)
import Data.Proxy (Proxy (..))
import Data.Text (Text)
import Data.Text qualified as T
import Golem.Lsp.Server (runGolemLspWithHandles)
import Golem.Lsp.Workspace
import Golem.Syntax qualified as S
import Language.LSP.Protocol.Message qualified as M
import Language.LSP.Protocol.Types qualified as L
import Language.LSP.Test qualified as LT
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
session dir act = do
  (serverIn, clientOut) <- createPipe
  (clientIn, serverOut) <- createPipe
  void (forkIO (void (runGolemLspWithHandles (const (pure Nothing)) serverIn serverOut)))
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
      [ ("manifest.toml", manifest "note.gm"),
        ("style.toml", ""),
        ("editions/bunko-manifest.toml", manifest "essay.gm"),
        ("editions/bunko-style.toml", ""),
        ("editions/bunko.toml", "version = 1\n[selection]\nbook = \"bunko\"\n[profiles.bunko]\nkind = \"book\"\nmanifest = \"editions/bunko-manifest.toml\"\nstyle = \"editions/bunko-style.toml\"\noutput = \"bunko\"\n"),
        ("one.gm", "@label one\n# One\n\nBody.\n\n[ref-title one]\n"),
        ("note.gm", "@label note\n# Note\n\n[ref-title one]\n"),
        ("essay.gm", "@label essay\n# Essay\n\n[ref-title one]\n")
      ]
    manifest own = "chapters = [\"one.gm\", \"" <> own <> "\"]\n\n[metadata]\nid = \"urn:uuid:11111111-2222-4333-8444-555555555555\"\ntitle = \"T\"\nlanguage = \"en\"\ndate = 2026-10-11\n\n[source]\nparagraph-separator = \"blank-line\"\n"
