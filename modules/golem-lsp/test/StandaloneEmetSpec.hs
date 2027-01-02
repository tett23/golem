{-# LANGUAGE GADTs #-}

{- | Diagnostics and completion for standalone @.emet@ files without a
@manifest.toml@ (root ADR 0754).
-}
module StandaloneEmetSpec (standaloneEmetTests) where

import Control.Concurrent (forkIO, threadDelay)
import Control.Monad (void)
import Control.Monad.IO.Class (liftIO)
import Data.Bifunctor (second)
import Data.Map.Strict qualified as Map
import Data.Maybe (isJust, mapMaybe)
import Data.Text (Text)
import Data.Text qualified as T
import Data.Text.IO qualified as TIO
import Golem.Lsp.Server (runGolemLspWithHandles)
import Golem.Lsp.Workspace
import Golem.Syntax (Diagnostic (..), DiagnosticCode (..))
import Golem.TestSupport.Manifest (TestManifest (..), manifestToml, testManifest)
import Language.LSP.Protocol.Message qualified as M
import Language.LSP.Protocol.Types qualified as L
import Language.LSP.Test qualified as LT
import Support (noTypesetters)
import System.Directory (canonicalizePath)
import System.FilePath (makeRelative, (</>))
import System.IO (hClose)
import System.IO.Temp (withSystemTempDirectory)
import System.Process (createPipe)
import Test.Tasty
import Test.Tasty.HUnit

withEmptyDir :: (FilePath -> IO a) -> IO a
withEmptyDir act = withSystemTempDirectory "golem-lsp-standalone-emet" $ \tmp0 -> do
  canonicalizePath tmp0 >>= act

codesFor :: Workspace -> FilePath -> [Text]
codesFor ws p = [c | d <- Map.findWithDefault [] p (diagnosticsFor ws), let DiagnosticCode c = diagCode d]

session :: FilePath -> LT.Session a -> IO a
session dir s = do
  (serverIn, clientOut) <- createPipe
  (clientIn, serverOut) <- createPipe
  void (forkIO (void (runGolemLspWithHandles (const (pure Nothing)) noTypesetters serverIn serverOut)))
  r <- LT.runSessionWithHandles clientOut clientIn LT.defaultConfig LT.fullLatestClientCaps dir s
  hClose clientOut
  pure r

change :: L.TextDocumentIdentifier -> Text -> LT.Session ()
change doc t = LT.changeDoc doc [L.TextDocumentContentChangeEvent (L.InR (L.TextDocumentContentChangeWholeDocument t))]

settleFull :: FilePath -> L.TextDocumentIdentifier -> LT.Session [(FilePath, [L.Diagnostic])]
settleFull dir doc = do
  liftIO (threadDelay 1000000)
  lid <- LT.sendRequest M.SMethod_TextDocumentDocumentSymbol (L.DocumentSymbolParams Nothing Nothing doc)
  let go :: [(FilePath, [L.Diagnostic])] -> LT.Session [(FilePath, [L.Diagnostic])]
      go acc = do
        msg <- LT.anyMessage
        case msg of
          M.FromServerMess M.SMethod_TextDocumentPublishDiagnostics (M.TNotificationMessage _ _ (L.PublishDiagnosticsParams u _ ds)) ->
            go ((maybe "?" (makeRelative dir) (L.uriToFilePath u), ds) : acc)
          M.FromServerRsp M.SMethod_TextDocumentDocumentSymbol (M.TResponseMessage _ (Just i) _) | i == lid -> pure (reverse acc)
          _ -> go acc
  go []

settle :: FilePath -> L.TextDocumentIdentifier -> LT.Session [(FilePath, [Text])]
settle dir doc = map (second (mapMaybe codeOf)) <$> settleFull dir doc
  where
    codeOf (L.Diagnostic _ _ c _ _ _ _ _ _) = case c of
      Just (L.InR t) -> Just t
      _ -> Nothing

lastFor :: FilePath -> [(FilePath, [Text])] -> Maybe [Text]
lastFor p xs = case [cs | (q, cs) <- reverse xs, q == p] of
  (cs : _) -> Just cs
  [] -> Nothing

brokenEmet :: Text
brokenEmet = "pub broken :: Nat\nbroken = \"not a nat\"\n"

validEmet :: Text
validEmet = "pub ok :: Nat\nok = 42\n"

standaloneEmetTests :: TestTree
standaloneEmetTests =
  testGroup
    "standalone .emet diagnostics (root ADR 0754)"
    [ testCase "root_adr0754_i1_i2_i4_standalone_emet_diagnostics" $ withEmptyDir $ \dir -> do
        ws0 <- openWorkspace dir
        assertBool "initial workspace reports G03016" ("G03016" `elem` codesFor ws0 "manifest.toml")
        ws1 <- updateFile ws0 "session.emet" brokenEmet
        assertBool "broken standalone .emet reports diagnostics" (not (null (codesFor ws1 "session.emet")))
        assertBool "standalone .emet suppresses G03016 on manifest.toml" (Map.notMember "manifest.toml" (diagnosticsFor ws1))
        ws2 <- updateFile ws1 "other.emet" validEmet
        assertBool "broken file keeps diagnostics" (not (null (codesFor ws2 "session.emet")))
        codesFor ws2 "other.emet" @?= []
        ws3 <- updateFile ws2 "session.emet" validEmet
        codesFor ws3 "session.emet" @?= []
        assertBool "G03016 stays suppressed with valid .emet" (Map.notMember "manifest.toml" (diagnosticsFor ws3))
        ws4 <- updateFile ws3 "session.emet" ""
        codesFor ws4 "session.emet" @?= []
        assertBool "empty standalone .emet keeps G03016 suppressed" (Map.notMember "manifest.toml" (diagnosticsFor ws4))
        ws5 <- closeFile ws4 "session.emet"
        assertBool "closed standalone .emet is removed from diagnosticsFor" (Map.notMember "session.emet" (diagnosticsFor ws5))
        assertBool "remaining valid .emet keeps G03016 suppressed" (Map.notMember "manifest.toml" (diagnosticsFor ws5))
        ws6 <- closeFile ws5 "other.emet"
        assertBool "all .emet closed restores G03016" ("G03016" `elem` codesFor ws6 "manifest.toml"),
      testCase "root_adr0754_i3_i6_manifest_and_project_emet_boundaries" $ withEmptyDir $ \dir -> do
        ws0 <- openWorkspace dir
        ws1 <- updateFile ws0 "session.emet" validEmet
        ws2 <- updateFile ws1 "loose.gm" "# 見出し\n"
        assertBool "mixing .gm and .emet keeps G03016" ("G03016" `elem` codesFor ws2 "manifest.toml")
        TIO.writeFile (dir </> "manifest.toml") "not valid toml = [\n"
        wsBad <- openWorkspace dir
        wsBad1 <- updateFile wsBad "session.emet" validEmet
        assertBool "broken manifest.toml diagnostics are not suppressed" (not (null (codesFor wsBad1 "manifest.toml")))
        assertBool "G03016 is not the only code for broken manifest.toml" (any (/= "G03016") (codesFor wsBad1 "manifest.toml"))
        withSystemTempDirectory "golem-lsp-proj-emet" $ \proj0 -> do
          proj <- canonicalizePath proj0
          TIO.writeFile (proj </> "manifest.toml") (manifestToml testManifest {tmChapters = ["a.gm"]})
          TIO.writeFile (proj </> "a.gm") "@import book.emet * as book\n\n[book.greet]\n"
          TIO.writeFile (proj </> "book.emet") "@inline\npub greet :: Inlines\ngreet = inline::text \"hi\"\n"
          wsP0 <- openWorkspace proj
          wsP1 <- updateFile wsP0 "book.emet" "@inline\npub greet :: Inlines\ngreet = inline::text \"hello\"\n"
          let evals1 = wsFullEvaluations wsP1
          wsP2 <- updateFile wsP1 "scratch.emet" brokenEmet
          wsP3 <- updateFile wsP2 "scratch.emet" validEmet
          wsFullEvaluations wsP2 @?= evals1
          wsFullEvaluations wsP3 @?= evals1
          assertBool "project .emet is excluded from loose emet diags" (Map.notMember "book.emet" (wsLooseEmetDiags wsP2))
          assertBool "standalone .emet is included in loose emet diags" (Map.member "scratch.emet" (wsLooseEmetDiags wsP2))
          assertBool "manifest.toml is excluded from loose emet diags" (Map.notMember "manifest.toml" (wsLooseEmetDiags wsP2)),
      testCase "root_adr0754_i5_standalone_emet_does_not_pollute_last_functions" $ withSystemTempDirectory "golem-lsp-i5" $ \proj0 -> do
        proj <- canonicalizePath proj0
        TIO.writeFile (proj </> "manifest.toml") (manifestToml testManifest {tmChapters = ["a.gm"]})
        TIO.writeFile (proj </> "a.gm") "@import book.emet * as book\n\n[book.greet]\n"
        TIO.writeFile (proj </> "book.emet") "@inline\npub greet :: Inlines\ngreet = inline::text \"hi\"\n"
        ws0 <- openWorkspace proj
        let hadFns = isJust (wsLastFunctions ws0)
        assertBool "project has wsLastFunctions" hadFns
        let evals0 = wsFullEvaluations ws0
        ws1 <- updateFile ws0 "scratch.emet" ""
        ws2 <- updateFile ws1 "scratch.emet" "pub bad :: = ((\n"
        ws3 <- updateFile ws2 "scratch.emet" brokenEmet
        ws4 <- updateFile ws3 "scratch.emet" validEmet
        wsFullEvaluations ws4 @?= evals0
        isJust (wsLastFunctions ws4) @?= hadFns
        codesFor ws4 "scratch.emet" @?= [],
      testCase "root_adr0754_a1_lsp_publish_diagnostics_standalone_emet" $ withEmptyDir $ \dir -> do
        TIO.writeFile (dir </> "session.emet") brokenEmet
        (opened, fixed, closed) <- session dir $ do
          doc <- LT.openDoc "session.emet" "emet"
          o <- settle dir doc
          change doc validEmet
          f <- settle dir doc
          change doc brokenEmet
          _ <- settle dir doc
          LT.closeDoc doc
          c <- settle dir doc
          pure (o, f, c)
        case lastFor "session.emet" opened of
          Just ds -> assertBool ("expected diagnostics on open, got " <> show ds) (not (null ds))
          Nothing -> assertFailure ("expected publishDiagnostics for session.emet on open, got " <> show opened)
        assertBool ("expected manifest.toml G03016 cleared or absent, got " <> show opened) (lastFor "manifest.toml" opened /= Just ["G03016"])
        lastFor "session.emet" fixed @?= Just []
        assertBool ("manifest.toml should not have G03016 after fix, got " <> show fixed) (lastFor "manifest.toml" fixed /= Just ["G03016"])
        lastFor "session.emet" closed @?= Just [],
      testCase "root_adr0754_a3_did_change_no_stale_repl_probe" $ withEmptyDir $ \dir -> do
        TIO.writeFile (dir </> "session.emet") "_repl_probe = ma\n"
        (pubOpen, pubChanged, comps) <- session dir $ do
          doc <- LT.openDoc "session.emet" "emet"
          o <- settleFull dir doc
          change doc "doub"
          c <- settleFull dir doc
          items <- LT.getCompletions doc (L.Position 0 4)
          pure (o, c, items)
        let labels = [lbl | L.CompletionItem lbl _ _ _ _ _ _ _ _ _ _ _ _ _ _ _ _ _ _ <- comps]
            lastDiags p xs = case [ds | (q, ds) <- reverse xs, q == p] of
              (ds : _) -> Just ds
              [] -> Nothing
            diagMsgs = fmap (map (\(L.Diagnostic _ _ _ _ _ m _ _ _) -> m)) (lastDiags "session.emet" pubChanged)
        assertBool ("expected no _repl_probe in completions after didChange, got " <> show labels) ("_repl_probe" `notElem` labels)
        assertBool ("expected no _repl_probe in diagnostics after didChange, got " <> show diagMsgs) (maybe False (not . any (T.isInfixOf "_repl_probe")) diagMsgs)
        assertBool ("expected publishDiagnostics after open, got " <> show (map fst pubOpen)) (isJust (lastDiags "session.emet" pubOpen))
        assertBool ("expected publishDiagnostics after didChange, got " <> show (map fst pubChanged)) (isJust diagMsgs)
    ]
