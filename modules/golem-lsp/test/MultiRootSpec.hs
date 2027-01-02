{-# LANGUAGE DataKinds #-}
{-# LANGUAGE DuplicateRecordFields #-}
{-# LANGUAGE GADTs #-}

{- | One language server connection that serves several projects (root ADR
0595): the routing of a document to its project, the folders added and
removed, and the client that registers no folders.
-}
module MultiRootSpec (multiRootTests) where

import Control.Concurrent (forkIO)
import Control.Monad (forM_, void)
import Data.Aeson (Value (..))
import Data.Aeson qualified as J
import Data.Aeson.Key qualified as K
import Data.Aeson.KeyMap qualified as KM
import Data.Map.Strict qualified as Map
import Data.Maybe (fromMaybe)
import Data.Set qualified as Set
import Data.Text (Text)
import Data.Text qualified as T
import Golem.Lsp.Projects
import Golem.Lsp.Server (runGolemLspWithHandles)
import Language.LSP.Protocol.Message qualified as M
import Language.LSP.Protocol.Types qualified as L
import Language.LSP.Test qualified as LT
import Support (noTypesetters)
import System.Directory (canonicalizePath, createDirectoryIfMissing, createDirectoryLink)
import System.FilePath ((</>))
import System.IO (hClose)
import System.IO.Temp (withSystemTempDirectory)
import System.Process (createPipe)
import Test.Tasty
import Test.Tasty.HUnit

multiRootTests :: TestTree
multiRootTests =
  testGroup
    "root ADR 0595: projects of one connection"
    [ testCase "root ADR 0595 I1: the deepest project that contains a document owns it" $ do
        let facts = Facts (Set.fromList ["/w/parent", "/w/parent/child"]) Set.empty
            folders = Set.fromList ["/w/parent"]
        ownerOf facts folders "/w/parent/a.gm" @?= Just (Project "/w/parent")
        ownerOf facts folders "/w/parent/child/chapters/01.gm" @?= Just (Project "/w/parent/child")
        -- a directory whose name begins with the root's is not below it
        ownerOf facts folders "/w/parent-other/a.gm" @?= Nothing,
      testCase "root ADR 0595 I1: two projects in one folder are owned apart, nothing is evaluated before a document opens" $ do
        let facts = Facts (Set.fromList ["/w/a", "/w/b"]) Set.empty
            reg0 = emptyRegistry {rgFolders = Set.fromList ["/w"]}
            (reg1, change1) = reconcile facts reg0
            (reg2, change2) = reconcile facts (openDocument "/w/b/chapters/01.gm" (openDocument "/w/a/chapters/01.gm" reg1))
        chStarted change1 @?= []
        Map.keys (rgLive reg2) @?= [Project "/w/a", Project "/w/b"]
        chMoved change2 @?= [("/w/a/chapters/01.gm", Nothing, Just (Project "/w/a")), ("/w/b/chapters/01.gm", Nothing, Just (Project "/w/b"))],
      testCase "root ADR 0595 I1: a folder inside a project registers the project, and two folders reach one root" $ do
        let facts = Facts (Set.fromList ["/w/a"]) Set.empty
            reg0 = emptyRegistry {rgFolders = Set.fromList ["/w/a", "/w/a/chapters"]}
            (reg1, change) = reconcile facts reg0
        scopesOf facts (rgFolders reg0) @?= Set.fromList ["/w/a"]
        chStarted change @?= [Project "/w/a"]
        ownerOf facts (rgFolders reg1) "/w/a/style.toml" @?= Just (Project "/w/a"),
      testCase "root ADR 0595 I1: a .gm no project contains stands alone; another file and a path outside have no owner" $ do
        let facts = Facts Set.empty Set.empty
            folders = Set.fromList ["/w/notes"]
        ownerOf facts folders "/w/notes/memo.gm" @?= Just (Standalone "/w/notes/memo.gm")
        ownerOf facts folders "/w/notes/lib.emet" @?= Just (Standalone "/w/notes/lib.emet")
        ownerOf facts folders "/w/notes/style.toml" @?= Nothing
        ownerOf facts folders "/elsewhere/a.gm" @?= Nothing
        ownerOf facts Set.empty "/w/notes/memo.gm" @?= Nothing,
      testCase "root ADR 0595 I1: a document whose real path leaves the folders has no owner" $ do
        let facts = Facts (Set.fromList ["/w/a"]) (Set.fromList ["/w/a/link.gm"])
        ownerOf facts (Set.fromList ["/w/a"]) "/w/a/link.gm" @?= Nothing,
      testCase "root ADR 0595 I1: the same folder twice is one folder; an unknown removal changes nothing" $ do
        changeFolders [] ["/w/a", "/w/a"] Set.empty @?= Set.fromList ["/w/a"]
        changeFolders ["/w/x"] [] (Set.fromList ["/w/a"]) @?= Set.fromList ["/w/a"]
        -- removals first, then additions
        changeFolders ["/w/a"] ["/w/a"] (Set.fromList ["/w/a"]) @?= Set.fromList ["/w/a"],
      testCase "root ADR 0595 I3: removing a folder drops its project and keeps one another folder still reaches" $ do
        let facts = Facts (Set.fromList ["/w/a", "/w/b"]) Set.empty
            reg0 = emptyRegistry {rgFolders = Set.fromList ["/w/a", "/w/b", "/w/b/chapters"]}
            (reg1, _) = reconcile facts (openDocument "/w/a/x.gm" (openDocument "/w/b/x.gm" reg0))
            (reg2, change) = reconcile facts reg1 {rgFolders = changeFolders ["/w/a", "/w/b"] [] (rgFolders reg1)}
        chDropped change @?= [Project "/w/a"]
        chStarted change @?= []
        chMoved change @?= [("/w/a/x.gm", Just (Project "/w/a"), Nothing)]
        liveEpoch reg2 (Project "/w/b") @?= liveEpoch reg1 (Project "/w/b"),
      testCase "root ADR 0595 I3: closing a document alone drops it" $ do
        let facts = Facts Set.empty Set.empty
            reg0 = emptyRegistry {rgFolders = Set.fromList ["/w"]}
            (reg1, _) = reconcile facts (openDocument "/w/memo.gm" reg0)
            (_, change) = reconcile facts (closeDocument "/w/memo.gm" reg1)
        chDropped change @?= [Standalone "/w/memo.gm"],
      testCase "root ADR 0595 I4: an evaluation stamped before its owner changed is not current" $ do
        let facts = Facts (Set.fromList ["/w/a"]) Set.empty
            reg0 = emptyRegistry {rgFolders = Set.fromList ["/w/a"]}
            (reg1, _) = reconcile facts (openDocument "/w/a/x.gm" reg0)
            before = stampOf reg1 "/w/a/x.gm"
            -- the folder goes and comes back while the evaluation runs
            (reg2, _) = reconcile facts reg1 {rgFolders = Set.empty}
            (reg3, _) = reconcile facts reg2 {rgFolders = Set.fromList ["/w/a"]}
            -- a manifest appears below: the document changes owner
            (reg4, change4) = reconcile facts {fcManifests = Set.insert "/w/a/sub" (fcManifests facts)} (openDocument "/w/a/sub/y.gm" reg3)
        fmap (\(Stamp o _) -> o) before @?= Just (Project "/w/a")
        stampOf reg2 "/w/a/x.gm" @?= Nothing
        assertBool "a new generation after the folder came back" (stampOf reg3 "/w/a/x.gm" /= before)
        assertBool "the same owner keeps its generation" (stampOf reg4 "/w/a/x.gm" == stampOf reg3 "/w/a/x.gm")
        chMoved change4 @?= [("/w/a/sub/y.gm", Nothing, Just (Project "/w/a/sub"))],
      testCase "root ADR 0595 A1, I2: two projects with the same relative paths answer apart in one process" $
        withProjects $ \dir -> do
          r <- multiSession dir [dir </> "A", dir </> "B"] $ do
            caps <- capabilitiesOf <$> LT.initializeResponse
            a <- LT.openDoc ("A" </> chapter) "golem"
            b <- LT.openDoc ("B" </> chapter) "golem"
            [aCodes0, bCodes0] <- awaitAll [dir </> "A" </> chapter, dir </> "B" </> chapter]
            -- an unsaved edit to A: a reference that does not resolve, and a colour to complete
            LT.changeDoc a [whole "@label alpha\n# A\n\n[ref-title alpha]\n[ref-title nowhere]\n[color \n"]
            (aCodes1, beforeA) <- collectUntil (dir </> "A" </> chapter)
            LT.changeDoc b [whole "@label beta\n# B\n\n[ref-title beta]\n[ref-title nowhere]\n[color \n"]
            _ <- codesFor (dir </> "B" </> chapter)
            let bCodes1 = [cs | (p, cs) <- beforeA, p == Just (dir </> "B" </> chapter)]
            aColours <- completionLabels <$> LT.getCompletions a (L.Position 5 7)
            bColours <- completionLabels <$> LT.getCompletions b (L.Position 5 7)
            aDef <- definitionUris <$> LT.getDefinitions a (L.Position 3 13)
            bDef <- definitionUris <$> LT.getDefinitions b (L.Position 3 13)
            pure (caps, (aCodes0, bCodes0, aCodes1, bCodes1), (aColours, bColours), (aDef, bDef))
          let (caps, (aCodes0, bCodes0, aCodes1, bCodes1), (aColours, bColours), (aDef, bDef)) = r
          look ["workspace", "workspaceFolders", "supported"] caps @?= Bool True
          look ["workspace", "workspaceFolders", "changeNotifications"] caps @?= Bool True
          look ["experimental", "golem", "multiRoot"] caps @?= Number 1
          look ["experimental", "golem", "planFileMove"] caps @?= Number 1
          (aCodes0, null bCodes0) @?= ([], False)
          assertBool "A's unsaved reference is reported in A" (not (null aCodes1))
          -- A's edit does not change B's diagnostics: any publication for B in the meantime repeats B's own
          filter (/= bCodes0) bCodes1 @?= []
          (filter (`elem` ["alpha-ink", "beta-ink"]) aColours, filter (`elem` ["alpha-ink", "beta-ink"]) bColours) @?= (["alpha-ink"], ["beta-ink"])
          (aDef, bDef) @?= ([Just (dir </> "A" </> chapter)], [Just (dir </> "B" </> chapter)]),
      testCase "root ADR 0595 A2, I3, I4: after A's folder goes, B answers in the same process and A's diagnostics are withdrawn" $
        withProjects $ \dir -> do
          r <- multiSession dir [dir </> "A", dir </> "B"] $ do
            a <- LT.openDoc ("A" </> chapter) "golem"
            b <- LT.openDoc ("B" </> chapter) "golem"
            _ <- awaitAll [dir </> "A" </> chapter, dir </> "B" </> chapter]
            LT.changeDoc a [whole "@label alpha\n# A\n\n[ref-title nowhere]\n"]
            aBefore <- untilCodes (dir </> "A" </> chapter) (not . null)
            LT.sendNotification M.SMethod_WorkspaceDidChangeWorkspaceFolders (L.DidChangeWorkspaceFoldersParams (L.WorkspaceFoldersChangeEvent [] [folder (dir </> "A")]))
            aCleared <- untilCodes (dir </> "A" </> chapter) null
            LT.changeDoc b [whole "@label beta\n# B\n\n[ref-title beta]\n"]
            -- every publication up to B's for its new version: none for A
            (bCodes, others) <- collectUntil (dir </> "B" </> chapter)
            LT.changeDoc b [whole "@label beta\n# B\n\n[ref-title beta]\n[color \n"]
            _ <- codesFor (dir </> "B" </> chapter)
            bColours <- completionLabels <$> LT.getCompletions b (L.Position 4 7)
            bDef <- definitionUris <$> LT.getDefinitions b (L.Position 3 13)
            aColours <- completionLabels <$> LT.getCompletions a (L.Position 3 3)
            LT.sendNotification M.SMethod_WorkspaceDidChangeWorkspaceFolders (L.DidChangeWorkspaceFoldersParams (L.WorkspaceFoldersChangeEvent [folder (dir </> "A")] []))
            aAgain <- untilCodes (dir </> "A" </> chapter) (not . null)
            LT.changeDoc b [whole "@label beta\n# B\n\n[ref-title missing-too]\n"]
            bAgain <- untilCodes (dir </> "B" </> chapter) (not . null)
            pure (aBefore, aCleared, bCodes, others, bColours, bDef, aColours, aAgain, bAgain)
          let (aBefore, aCleared, bCodes, others, bColours, bDef, aColours, aAgain, bAgain) = r
          assertBool "A had an error before" (not (null aBefore))
          aCleared @?= []
          bCodes @?= []
          [p | (p, cs) <- others, p == Just (dir </> "A" </> chapter), not (null cs)] @?= []
          filter (`elem` ["alpha-ink", "beta-ink"]) bColours @?= ["beta-ink"]
          bDef @?= [Just (dir </> "B" </> chapter)]
          aColours @?= []
          (null aAgain, null bAgain) @?= (False, False),
      testCase "root ADR 0595 I1, I2: a child project's documents are not the parent's, and a folder inside a project registers it" $
        withProjects $ \dir -> do
          createDirectoryIfMissing True (dir </> "A" </> "child" </> "chapters")
          writeFile (dir </> "A" </> "child" </> "manifest.toml") (manifest [chapter])
          writeFile (dir </> "A" </> "child" </> "style.toml") (style "child-ink")
          writeFile (dir </> "A" </> "child" </> chapter) "@label kid\n# 子\n\n[ref-title kid]\n"
          r <- multiSession dir [dir </> "A" </> "chapters", dir </> "A" </> "child"] $ do
            parent <- LT.openDoc ("A" </> chapter) "golem"
            kid <- LT.openDoc ("A" </> "child" </> chapter) "golem"
            _ <- awaitAll [dir </> "A" </> chapter, dir </> "A" </> "child" </> chapter]
            LT.changeDoc kid [whole "@label kid\n# 子\n\n[ref-title kid]\n[color \n"]
            _ <- codesFor (dir </> "A" </> "child" </> chapter)
            kidColours <- completionLabels <$> LT.getCompletions kid (L.Position 4 7)
            LT.changeDoc parent [whole "@label alpha\n# A\n\n[ref-title kid]\n"]
            (parentCodes, others) <- untilCodesWith (dir </> "A" </> chapter) (not . null)
            pure (kidColours, parentCodes, others)
          let (kidColours, parentCodes, others) = r
          filter (`elem` ["alpha-ink", "child-ink"]) kidColours @?= ["child-ink"]
          -- the child's label is not the parent's, and the parent's edit publishes nothing for the child
          assertBool "the parent does not see the child's label" (not (null parentCodes))
          [p | (p, _) <- others, p == Just (dir </> "A" </> "child" </> chapter)] @?= [],
      testCase "root ADR 0595 A3, I5: a client that registers no folders keeps the single root" $
        withProjects $ \dir -> do
          let caps = withoutFolders LT.fullLatestClientCaps
          (serverIn, clientOut) <- createPipe
          (clientIn, serverOut) <- createPipe
          void (forkIO (void (runGolemLspWithHandles (const (pure Nothing)) noTypesetters serverIn serverOut)))
          r <- LT.runSessionWithHandles clientOut clientIn LT.defaultConfig {LT.messageTimeout = 20} caps (dir </> "A") $ do
            a <- LT.openDoc chapter "golem"
            codes0 <- codesFor (dir </> "A" </> chapter)
            LT.changeDoc a [whole "@label alpha\n# A\n\n[ref-title alpha]\n[ref-title nowhere]\n[color \n"]
            codes1 <- codesFor (dir </> "A" </> chapter)
            colours <- completionLabels <$> LT.getCompletions a (L.Position 5 7)
            def <- definitionUris <$> LT.getDefinitions a (L.Position 3 13)
            pure (codes0, codes1, colours, def)
          hClose clientOut
          let (codes0, codes1, colours, def) = r
          codes0 @?= []
          assertBool "the unresolved reference is reported" (not (null codes1))
          filter (`elem` ["alpha-ink", "beta-ink"]) colours @?= ["alpha-ink"]
          def @?= [Just (dir </> "A" </> chapter)],
      testCase "root ADR 0595 I1: a symbolic link out of the folders gets empty answers" $
        withProjects $ \dir -> do
          createDirectoryLink (dir </> "B" </> "chapters") (dir </> "A" </> "linked")
          r <- multiSession dir [dir </> "A"] $ do
            linked <- LT.openDoc ("A" </> "linked" </> "01.gm") "golem"
            _ <- LT.openDoc ("A" </> chapter) "golem"
            _ <- codesFor (dir </> "A" </> chapter)
            LT.getDefinitions linked (L.Position 3 13)
          definitionUris r @?= []
    ]

chapter :: FilePath
chapter = "chapters" </> "01.gm"

manifest :: [FilePath] -> String
manifest chapters =
  unlines
    [ "chapters = [" <> T.unpack (T.intercalate ", " [T.pack (show c) | c <- chapters]) <> "]",
      "",
      "[metadata]",
      "id = \"urn:uuid:11111111-2222-4333-8444-555555555555\"",
      "title = \"LSP\"",
      "language = \"ja\"",
      "date = 2026-10-11",
      "",
      "[targets.html]",
      "",
      "[source]",
      "paragraph-separator = \"blank-line\""
    ]

style :: String -> String
style swatch = "[color.swatches]\n" <> swatch <> " = { cmyk = [0, 80, 100, 0] }\n"

{- | Projects A and B under one directory, with the same relative paths:
A defines the colour alpha-ink and the label alpha, B beta-ink and beta,
and B refers to a label that does not exist.
-}
withProjects :: (FilePath -> IO a) -> IO a
withProjects act = withSystemTempDirectory "golem-lsp-multi" $ \tmp0 -> do
  tmp <- canonicalizePath tmp0
  forM_ [("A", "alpha", "@label alpha\n# A\n\n[ref-title alpha]\n"), ("B", "beta", "@label beta\n# B\n\n[ref-title beta]\n[ref-title nowhere]\n")] $ \(p, name, text) -> do
    createDirectoryIfMissing True (tmp </> p </> "chapters")
    writeFile (tmp </> p </> "manifest.toml") (manifest [chapter])
    writeFile (tmp </> p </> "style.toml") (style (name <> "-ink"))
    writeFile (tmp </> p </> chapter) text
  act tmp

folder :: FilePath -> L.WorkspaceFolder
folder p = L.WorkspaceFolder (L.filePathToUri p) (T.pack p)

-- | A session whose client registers the given folders; a message that does not come within 20 seconds fails the test.
multiSession :: FilePath -> [FilePath] -> LT.Session a -> IO a
multiSession dir folders act = do
  (serverIn, clientOut) <- createPipe
  (clientIn, serverOut) <- createPipe
  void (forkIO (void (runGolemLspWithHandles (const (pure Nothing)) noTypesetters serverIn serverOut)))
  r <- LT.runSessionWithHandles clientOut clientIn LT.defaultConfig {LT.messageTimeout = 20, LT.initialWorkspaceFolders = Just (map folder folders)} LT.fullLatestClientCaps dir act
  hClose clientOut
  pure r

withoutFolders :: L.ClientCapabilities -> L.ClientCapabilities
withoutFolders caps = case caps of
  L.ClientCapabilities (Just w) t n win gen ex -> L.ClientCapabilities (Just (noFolders w)) t n win gen ex
  _ -> caps

-- | The workspace capabilities without workspaceFolders.
noFolders :: L.WorkspaceClientCapabilities -> L.WorkspaceClientCapabilities
noFolders (L.WorkspaceClientCapabilities a b c d e f _ cfg g h i j k l) = L.WorkspaceClientCapabilities a b c d e f Nothing cfg g h i j k l

whole :: Text -> L.TextDocumentContentChangeEvent
whole t = L.TextDocumentContentChangeEvent (L.InR (L.TextDocumentContentChangeWholeDocument t))

-- | The codes of the first publication for each file, in the order of the files.
awaitAll :: [FilePath] -> LT.Session [[Text]]
awaitAll paths = go Map.empty
  where
    go seen
      | all (`Map.member` seen) paths = pure [seen Map.! p | p <- paths]
      | otherwise = do
          msg <- LT.anyMessage
          case msg of
            M.FromServerMess M.SMethod_TextDocumentPublishDiagnostics (M.TNotificationMessage _ _ (L.PublishDiagnosticsParams u _ ds))
              | Just p <- L.uriToFilePath u,
                p `elem` paths,
                not (p `Map.member` seen) ->
                  go (Map.insert p [c | L.Diagnostic _ _ (Just (L.InR c)) _ _ _ _ _ _ <- ds] seen)
            _ -> go seen

-- | The codes of the next publication for a file.
codesFor :: FilePath -> LT.Session [Text]
codesFor path = untilCodes path (const True)

-- | The codes of the next publication for a file that satisfies a condition.
untilCodes :: FilePath -> ([Text] -> Bool) -> LT.Session [Text]
untilCodes path ok = do
  (codes, _) <- collectWhere path ok
  pure codes

untilCodesWith :: FilePath -> ([Text] -> Bool) -> LT.Session ([Text], [(Maybe FilePath, [Text])])
untilCodesWith = collectWhere

-- | The codes of the next publication for a file, and the publications for other files before it.
collectUntil :: FilePath -> LT.Session ([Text], [(Maybe FilePath, [Text])])
collectUntil path = collectWhere path (const True)

collectWhere :: FilePath -> ([Text] -> Bool) -> LT.Session ([Text], [(Maybe FilePath, [Text])])
collectWhere path ok = go []
  where
    go :: [(Maybe FilePath, [Text])] -> LT.Session ([Text], [(Maybe FilePath, [Text])])
    go seen = do
      msg <- LT.anyMessage
      case msg of
        M.FromServerMess M.SMethod_TextDocumentPublishDiagnostics (M.TNotificationMessage _ _ (L.PublishDiagnosticsParams u _ ds)) -> do
          let codes = [c | L.Diagnostic _ _ (Just (L.InR c)) _ _ _ _ _ _ <- ds]
              p = L.uriToFilePath u
          if p == Just path && ok codes then pure (codes, reverse seen) else go ((p, codes) : seen)
        _ -> go seen

completionLabels :: [L.CompletionItem] -> [Text]
completionLabels = map (\(L.CompletionItem l _ _ _ _ _ _ _ _ _ _ _ _ _ _ _ _ _ _) -> l)

definitionUris :: (L.|?) L.Definition ([L.DefinitionLink] L.|? L.Null) -> [Maybe FilePath]
definitionUris = \case
  L.InL (L.Definition (L.InL (L.Location u _))) -> [L.uriToFilePath u]
  L.InL (L.Definition (L.InR ls)) -> [L.uriToFilePath u | L.Location u _ <- ls]
  L.InR (L.InL links) -> [L.uriToFilePath u | L.DefinitionLink (L.LocationLink _ u _ _) <- links]
  L.InR (L.InR _) -> []

capabilitiesOf :: M.TResponseMessage 'M.Method_Initialize -> Value
capabilitiesOf (M.TResponseMessage _ _ result) = either (const Null) (\(L.InitializeResult c _) -> J.toJSON c) result

look :: [Text] -> Value -> Value
look [] v = v
look (k : ks) (Object o) = look ks (fromMaybe Null (KM.lookup (K.fromText k) o))
look _ _ = Null
