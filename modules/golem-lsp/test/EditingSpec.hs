{-# LANGUAGE GADTs #-}

{- | Tests of renaming, formatting, closing a document and references
across imports (golem-lsp ADR 0001): the features over the fixture
project, and the requests over a client session.
-}
module EditingSpec (editingTests) where

import Control.Concurrent (forkIO)
import Control.Monad (void)
import Control.Monad.IO.Class (liftIO)
import Data.Bifunctor (first)
import Data.ByteString qualified as BS
import Data.List (sortOn)
import Data.Map.Strict qualified as Map
import Data.Maybe (fromMaybe)
import Data.Text (Text)
import Data.Text qualified as T
import Data.Text.Encoding qualified as TE
import Golem.Lsp.Features
import Golem.Lsp.Server (runGolemLspWithHandles)
import Golem.Lsp.Workspace
import Golem.Syntax (Diagnostic (..), DiagnosticCode (..), Severity (..))
import Language.LSP.Protocol.Message qualified as M
import Language.LSP.Protocol.Types qualified as L
import Language.LSP.Test qualified as LT
import Support (noTypesetters, renameAt)
import System.Directory (canonicalizePath, copyFile, createDirectoryIfMissing, doesDirectoryExist, listDirectory)
import System.FilePath ((</>))
import System.IO (hClose)
import System.IO.Temp (withSystemTempDirectory)
import System.Process (createPipe)
import Test.Tasty
import Test.Tasty.HUnit

root :: FilePath
root = "test/fixtures/proj"

textOf :: Workspace -> FilePath -> Text
textOf ws p = maybe "" srcText (sourceOf ws p)

-- | The byte offset of the k-th byte of the first occurrence of a needle in a file.
at :: Workspace -> FilePath -> Text -> Int -> Int
at ws p needle k = BS.length (TE.encodeUtf8 (fst (T.breakOn needle (textOf ws p)))) + k

-- | A location as its file and the text it spans.
slice :: Workspace -> Location -> (FilePath, Text)
slice ws (Location p s e) = (p, TE.decodeUtf8 (BS.take (e - s) (BS.drop s (TE.encodeUtf8 (textOf ws p)))))

errorsIn :: Workspace -> FilePath -> [Text]
errorsIn ws p = [c | d <- fromMaybe [] (Map.lookup p (diagnosticsFor ws)), diagSeverity d == Error, let DiagnosticCode c = diagCode d]

-- | A copy of a directory and everything under it.
copyDir :: FilePath -> FilePath -> IO ()
copyDir from to = do
  createDirectoryIfMissing True to
  entries <- listDirectory from
  mapM_ (\e -> doesDirectoryExist (from </> e) >>= \d -> if d then copyDir (from </> e) (to </> e) else copyFile (from </> e) (to </> e)) entries

renameProjectName :: Workspace -> FilePath -> Int -> Text -> Either RenameError [(Location, Text)]
renameProjectName ws p off new = resolveProjectTarget ws p off >>= (`runRename` new)

featureTests :: [TestTree]
featureTests =
  [ testCase "root ADR 0516 I1, I4: PDF-only sidenote diagnostics follow targets and unsaved edits" $
      withSystemTempDirectory "golem-lsp-pdf-static" $ \tmp -> do
        copyDir root tmp
        ws0 <- openWorkspace tmp
        let manifest = fromMaybe "" (settingsText ws0 "manifest.toml")
            source = "文[sidenote: 注]。\n"
            pdfCodes ws = filter (`elem` ["G07032", "G07034"]) (errorsIn ws "b.gm")
        ws1 <- updateFile ws0 "b.gm" source
        pdfCodes ws1 @?= []
        BS.writeFile (tmp </> "manifest.toml") (TE.encodeUtf8 (manifest <> "\n[targets.pdf]\n"))
        ws2 <- reloadWorkspace ws1
        pdfCodes ws2 @?= ["G07034"]
        BS.writeFile (tmp </> "style.toml") "[page]\nsize = \"A5\"\nbinding = \"right\"\nwriting-mode = \"vertical\"\n"
        ws3 <- reloadWorkspace ws2
        pdfCodes ws3 @?= ["G07032"]
        ws4 <- updateFile ws3 "b.gm" "文。\n"
        pdfCodes ws4 @?= [],
    testCase "root ADR 0556 I2, I4, A2: a local set name has a type and is completed after its declaration" $ do
      ws0 <- openWorkspace root
      ws <- updateFile ws0 "b.gm" "[= pri]\n\n@set price = 7\n\n[= price]\n"
      let names pos = map cmpLabel (completions ws "b.gm" pos)
      assertBool "before the declaration" ("price" `notElem` names (at ws "b.gm" "pri]" 3))
      assertBool "after the declaration" ("price" `elem` names (at ws "b.gm" "price]" 3))
      hover ws "b.gm" (at ws "b.gm" "price =" 2) @?= Just "price :: 自然数"
      hover ws "b.gm" (at ws "b.gm" "price]" 2) @?= Just "price :: 自然数",
    testCase "root ADR 0556 I1, I2, I3, A1: style roles resolve through quoted keys and unsaved values" $ do
      ws0 <- openWorkspace root
      let style = "[fonts.'body-copy']\nja = \"test.otf\"\ndisplay-name = \"本文\"\n[character-styles.sample]\nfont = \"body-copy\"\n"
      ws <- updateFile ws0 "style.toml" style
      let use = BS.length (TE.encodeUtf8 style) - 7
      definition ws "style.toml" use @?= [Location "style.toml" 8 17]
      hover ws "style.toml" use @?= Just "body-copy :: フォント役割（本文）",
    testCase "root ADR 0556 I1, I3, A1: nested manifest key renames its declaration and manuscript use" $ do
      ws0 <- openWorkspace root
      let original = fromMaybe "" (settingsText ws0 "manifest.toml")
          manifest = original <> "\n[vars.book]\nprice = 7\nother = 9\n"
      ws1 <- updateFile ws0 "manifest.toml" manifest
      ws <- updateFile ws1 "b.gm" "[= vars %% comment %% . book . price]\n"
      let reference = at ws "b.gm" "price]" 0
          declaration = BS.length (TE.encodeUtf8 (original <> "\n[vars.book]\n"))
      definition ws "b.gm" reference @?= [Location "manifest.toml" declaration (declaration + 5)]
      hover ws "b.gm" reference @?= Just "book.price :: 自然数"
      fmap (sortOn fst) (renameProjectName ws "b.gm" reference "amount")
        @?= Right [(Location "b.gm" reference (reference + 5), "amount"), (Location "manifest.toml" declaration (declaration + 5), "amount")]
      renameProjectName ws "b.gm" reference "other" @?= Left (ProjectNameTaken "other")
      renameProjectName ws "b.gm" reference "1amount" @?= Left (InvalidProjectName "1amount"),
    testCase "root ADR 0556 I1, I3, A1: manifest rename rewrites the heading and running-head slots" $ do
      ws0 <- openWorkspace root
      let manifest = fromMaybe "" (settingsText ws0 "manifest.toml") <> "\n[vars.book]\nprice = 7\n"
          chapter = "@style-def paragraph quote title-format=\"{title}・{vars.book.price}\"\n\n[= vars.book.price]\n"
          style = "[headings.1]\ntitle-format = '{vars.book.price?}'\nunused = '{vars.book.price}'\n[masters.body.running-head]\ncontent = ['{vars.book.price}']\n"
      ws1 <- updateFile ws0 "manifest.toml" manifest
      ws2 <- updateFile ws1 "style.toml" style
      ws <- updateFile ws2 "b.gm" chapter
      let off = at ws "b.gm" "price]" 1
          literal p = fromMaybe (textOf ws p) (settingsText ws p)
          siteName (Location p a b, _) =
            (p, TE.decodeUtf8 (BS.take (b - a) (BS.drop a (TE.encodeUtf8 (literal p)))))
      fmap (sortOn id . map siteName) (renameProjectName ws "b.gm" off "cost")
        @?= Right [("b.gm", "price"), ("b.gm", "price"), ("manifest.toml", "price"), ("style.toml", "price"), ("style.toml", "price")],
    testCase "root ADR 0556 I1, I3, A1: manuscript paragraph and line styles keep separate names" $ do
      ws0 <- openWorkspace root
      let style = "[paragraph-styles.sample]\n[line-styles.sample]\n"
          chapter = "@style sample\n本文\n\n@style sample\n@path d=\"M 0 0 L 1 1\"\n"
      ws1 <- updateFile ws0 "style.toml" style
      ws <- updateFile ws1 "b.gm" chapter
      let para = at ws "b.gm" "sample" 1
          line = at ws "b.gm" "sample\n@path" 1
          offset needle = BS.length (TE.encodeUtf8 (fst (T.breakOn needle style)))
          start = offset "sample]"
          lineStart = offset "line-styles.sample]" + BS.length "line-styles."
          candidates = map cmpLabel (completions ws "b.gm" (para + 2))
      assertBool "unsaved paragraph style" ("sample" `elem` candidates)
      definition ws "b.gm" para @?= [Location "style.toml" start (start + 6)]
      definition ws "b.gm" line @?= [Location "style.toml" lineStart (lineStart + 6)]
      fmap (map (locStart . fst)) (renameProjectName ws "b.gm" line "rule") @?= Right [lineStart, line - 1],
    testCase "root ADR 0514 I1, I6: a syntax error in one file leaves static diagnostics in the other" $ do
      ws0 <- openWorkspace root
      ws1 <- updateFile ws0 "a.gm" "[cite key: [unknown]]\n"
      ws2 <- updateFile ws1 "b.gm" "[strong: 閉じない\n"
      filter (== "G02022") (errorsIn ws1 "a.gm") @?= ["G02022"]
      filter (== "G02022") (errorsIn ws2 "a.gm") @?= ["G02022"]
      ws3 <- updateFile ws2 "a.gm" "[unknown]\n\n[strong: 閉じない\n"
      filter (== "G02022") (errorsIn ws3 "a.gm") @?= [],
    testCase "references of an imported variable from its definition include the namespaced uses" $ do
      ws <- openWorkspace root
      map (slice ws) (references ws "common/values.gm" (at ws "common/values.gm" "version" 0))
        -- the name after the namespace, as the rename writes it (root ADR 0454 I1)
        @?= [("common/values.gm", "version"), ("a.gm", "version")],
    testCase "references of a namespaced variable find its definition in the imported file" $ do
      ws <- openWorkspace root
      map (slice ws) (references ws "a.gm" (at ws "a.gm" "values.version" 8))
        -- the name after the namespace, as the rename writes it (root ADR 0454 I1)
        @?= [("common/values.gm", "version"), ("a.gm", "version")],
    testCase "ADR 0391 I1: definition of a variable of the file is its @set" $ do
      ws0 <- openWorkspace root
      ws <- updateFile ws0 "b.gm" "@set count = 3\n\n@label second\n# 次の章\n\n[= count]\n"
      definition ws "b.gm" (at ws "b.gm" "count]" 1) @?= [Location "b.gm" 5 10],
    testCase "references of a variable of the file are its @set and its uses" $ do
      ws0 <- openWorkspace root
      ws <- updateFile ws0 "b.gm" "@set count = 3\n\n@label second\n# 次の章\n\n[= count]と[= count + 1]\n"
      map (slice ws) (references ws "b.gm" (at ws "b.gm" "count]" 1)) @?= [("b.gm", "count"), ("b.gm", "count"), ("b.gm", "count")],
    testCase "rename refuses a name with a space" $ do
      ws <- openWorkspace root
      renameAt ws Nothing Nothing "a.gm" (at ws "a.gm" "intro" 0) "two words" @?= Left (InvalidName "two words"),
    testCase "rename refuses an empty name" $ do
      ws <- openWorkspace root
      renameAt ws Nothing Nothing "a.gm" (at ws "a.gm" "intro" 0) "" @?= Left (InvalidName ""),
    testCase "rename from a reference rewrites the definition too" $ do
      ws <- openWorkspace root
      fmap (map (first (slice ws))) (renameAt ws Nothing Nothing "b.gm" (at ws "b.gm" "intro]" 0) "opening")
        @?= Right [(("a.gm", "intro"), "opening"), (("b.gm", "intro"), "opening"), (("b.gm", "intro"), "opening")],
    testCase "formatting a formatted file is no edit" $ do
      ws <- openWorkspace root
      formatting ws "b.gm" @?= Nothing,
    testCase "root ADR 0657 I3: formatting keeps the old notation of a ruby, as golem fmt does" $ do
      ws0 <- openWorkspace root
      ws <- updateFile ws0 "b.gm" "@label second\n# 次の章\n\n\n\n[ruby: 東/京|とう/きょう]\n"
      formatting ws "b.gm" @?= Just "@label second\n# 次の章\n\n[ruby: 東/京 | とう/きょう]\n",
    -- the same project and chapter as golem-cli's test of golem fmt with a plugin that overrides ruby
    testCase "root ADR 0657 I3: formatting keeps the old notation of a ruby a plugin overrides, as golem fmt does" $
      withSystemTempDirectory "golem-lsp-fmt" $ \tmp -> do
        copyDir root tmp
        BS.appendFile (tmp </> "manifest.toml") "\n[plugins.rubyish]\npath = \"rubyish.wasm\"\noverrides = [\"ruby\"]\n"
        copyFile "../../extensions/lookup.wasm" (tmp </> "rubyish.wasm")
        ws0 <- openWorkspace tmp
        ws <- updateFile ws0 "b.gm" "@label second\n# 次の章\n\n\n\n[ruby: 東/京|とう/きょう]\n"
        formatting ws "b.gm" @?= Just "@label second\n# 次の章\n\n[ruby: 東/京 | とう/きょう]\n",
    testCase "closing a file drops its unsaved text and its diagnostics" $ do
      ws0 <- openWorkspace root
      edited <- updateFile ws0 "b.gm" "@label second\n# 次の章\n\n[strong: 閉じない\n"
      closed <- closeFile edited "b.gm"
      (errorsIn edited "b.gm" /= [], errorsIn closed "b.gm", textOf closed "b.gm")
        @?= (True, [], "@label second\n# 次の章\n\n[ref-title intro]と[ref-page intro]を見る。\n")
  ]

-- ------------------------------------------------------------------ sessions

withUtf16 :: L.ClientCapabilities -> L.ClientCapabilities
withUtf16 (L.ClientCapabilities w t n win gen ex) =
  let L.GeneralClientCapabilities st re md _ = fromMaybe (L.GeneralClientCapabilities Nothing Nothing Nothing Nothing) gen
   in L.ClientCapabilities w t n win (Just (L.GeneralClientCapabilities st re md (Just [L.PositionEncodingKind_UTF16]))) ex

{- | A UTF-16 client session against the server on the fixture project; a
message that does not come within 10 seconds fails the test.
-}
inSession :: (FilePath -> LT.Session a) -> IO a
inSession = inSessionWith (withUtf16 LT.fullLatestClientCaps)

inSessionWith :: L.ClientCapabilities -> (FilePath -> LT.Session a) -> IO a
inSessionWith caps act = do
  absRoot <- canonicalizePath root
  (serverIn, clientOut) <- createPipe
  (clientIn, serverOut) <- createPipe
  void (forkIO (void (runGolemLspWithHandles (const (pure Nothing)) noTypesetters serverIn serverOut)))
  r <- LT.runSessionWithHandles clientOut clientIn LT.defaultConfig {LT.messageTimeout = 10} caps absRoot (act absRoot)
  hClose clientOut
  pure r

docOf :: FilePath -> FilePath -> L.TextDocumentIdentifier
docOf absRoot p = L.TextDocumentIdentifier (L.filePathToUri (absRoot </> p))

-- | The diagnostic codes of the next publication for a file that satisfies a condition.
publishedFor :: FilePath -> ([Text] -> Bool) -> LT.Session [Text]
publishedFor path ok = do
  msg <- LT.anyMessage
  case msg of
    M.FromServerMess M.SMethod_TextDocumentPublishDiagnostics (M.TNotificationMessage _ _ (L.PublishDiagnosticsParams u _ ds))
      | L.uriToFilePath u == Just path,
        let codes = [c | L.Diagnostic _ _ (Just (L.InR c)) _ _ _ _ _ _ <- ds],
        ok codes ->
          pure codes
    _ -> publishedFor path ok

{- | The edits of a workspace edit as file, range and new text, in the
order of the document: the edits of a file apply together, so their order
in the list carries no meaning.
-}
editsOf :: FilePath -> L.WorkspaceEdit -> [(Maybe FilePath, L.Range, Text)]
editsOf absRoot (L.WorkspaceEdit changes _ _) =
  sortOn
    (\(p, L.Range (L.Position l c) _, _) -> (p, l, c))
    [ (drop (length absRoot + 1) <$> L.uriToFilePath u, r, t)
    | (u, es) <- Map.toList (fromMaybe Map.empty changes),
      L.TextEdit r t <- es
    ]

range :: Int -> Int -> Int -> Int -> L.Range
range l1 c1 l2 c2 = L.Range (L.Position (fromIntegral l1) (fromIntegral c1)) (L.Position (fromIntegral l2) (fromIntegral c2))

sessionTests :: [TestTree]
sessionTests =
  [ testCase "root ADR 0556 I1, I3, A1: prepare and rename use current project settings over LSP" $ do
      (prepared, fromRef, fromDeclaration, wanted) <- inSession $ \absRoot -> do
        manifestText <- TE.decodeUtf8 <$> liftIO (BS.readFile (absRoot </> "manifest.toml"))
        settings <- LT.openDoc "manifest.toml" "toml"
        chapter <- LT.openDoc "b.gm" "golem"
        let nextManifest = manifestText <> "\n[vars.book]\nprice = 7\n"
            line = length (T.lines nextManifest) - 1
            requestPos = L.Position 0 17
            change doc txt = LT.changeDoc doc [L.TextDocumentContentChangeEvent (L.InR (L.TextDocumentContentChangeWholeDocument txt))]
        change settings nextManifest
        change chapter "[= vars.book.price]\n"
        M.TResponseMessage _ _ pre <- LT.request M.SMethod_TextDocumentPrepareRename (L.PrepareRenameParams chapter requestPos Nothing)
        let manifestPos = L.Position (fromIntegral line) 1
        M.TResponseMessage _ _ preManifest <- LT.request M.SMethod_TextDocumentPrepareRename (L.PrepareRenameParams settings manifestPos Nothing)
        M.TResponseMessage _ _ fromRef <- LT.request M.SMethod_TextDocumentRename (L.RenameParams Nothing chapter requestPos "cost")
        M.TResponseMessage _ _ fromDeclaration <- LT.request M.SMethod_TextDocumentRename (L.RenameParams Nothing settings manifestPos "cost")
        let expected r = L.PrepareRenameResult (L.InR (L.InL (L.PrepareRenamePlaceholder r "price")))
            preparedAt r = either (const False) (== L.InL (expected r))
            edits = either (Left . show) (\case L.InL e -> Right (editsOf absRoot e); L.InR _ -> Right [])
        pure
          ( preparedAt (range 0 13 0 18) pre && preparedAt (range line 0 line 5) preManifest,
            edits fromRef,
            edits fromDeclaration,
            [(Just "b.gm", range 0 13 0 18, "cost"), (Just "manifest.toml", range line 0 line 5, "cost")]
          )
      prepared @?= True
      fromRef @?= Right wanted
      fromDeclaration @?= Right wanted,
    testCase "rename answers one workspace edit over both files" $ do
      r <- inSession $ \absRoot -> do
        M.TResponseMessage _ _ res <- LT.request M.SMethod_TextDocumentRename (L.RenameParams Nothing (docOf absRoot "a.gm") (L.Position 2 8) "opening")
        pure (either (const []) (\case L.InL e -> editsOf absRoot e; L.InR _ -> []) res)
      -- a.gm line 2 is "@label intro"; b.gm line 3 is "[ref-title intro]と[ref-page intro]を見る。"
      r
        @?= [ (Just "a.gm", range 2 7 2 12, "opening"),
              (Just "b.gm", range 3 11 3 16, "opening"),
              (Just "b.gm", range 3 28 3 33, "opening")
            ],
    testCase "rename to an existing label is refused with an error response" $ do
      r <- inSession $ \absRoot -> do
        M.TResponseMessage _ _ res <- LT.request M.SMethod_TextDocumentRename (L.RenameParams Nothing (docOf absRoot "a.gm") (L.Position 2 8) "second")
        pure (either (\(M.TResponseError code _ _) -> Just code) (const Nothing) res)
      r @?= Just (L.InR L.ErrorCodes_InvalidRequest),
    testCase "formatting answers one edit that replaces the whole document" $ do
      r <- inSession $ \absRoot -> do
        doc <- LT.openDoc "b.gm" "golem"
        LT.changeDoc doc [L.TextDocumentContentChangeEvent (L.InR (L.TextDocumentContentChangeWholeDocument "@label second\n# 改めた章\n\n\n\n[ref-title   nosuch]\n"))]
        -- the G04003 of the edited text: the workspace has it (a new heading re-evaluates the project)
        _ <- publishedFor (absRoot </> "b.gm") (elem "G04003")
        M.TResponseMessage _ _ res <- LT.request M.SMethod_TextDocumentFormatting (L.DocumentFormattingParams Nothing doc (L.FormattingOptions 2 True Nothing Nothing Nothing))
        pure (either (const []) (\case L.InL es -> [(rg, t) | L.TextEdit rg t <- es]; L.InR _ -> []) res)
      r @?= [(range 0 0 6 0, "@label second\n# 改めた章\n\n[ref-title nosuch]\n")],
    testCase "closing an edited document publishes the diagnostics of the file on disk" $ do
      r <- inSession $ \absRoot -> do
        doc <- LT.openDoc "b.gm" "golem"
        LT.changeDoc doc [L.TextDocumentContentChangeEvent (L.InR (L.TextDocumentContentChangeWholeDocument "@label second\n# 改めた章\n\n[ref-title nosuch]\n"))]
        _ <- publishedFor (absRoot </> "b.gm") (elem "G04003")
        LT.closeDoc doc
        publishedFor (absRoot </> "b.gm") (const True)
      r @?= []
  ]

roadmapTests :: [TestTree]
roadmapTests =
  [ testCase "root ADR 0347 I2: expression operands and exclusions" $ do
      ws <- openWorkspace root
      let names suffix = do
            edited <- updateFile ws "b.gm" suffix
            pure (map cmpLabel (completions edited "b.gm" (BS.length (TE.encodeUtf8 suffix))))
      mapM_ (\suffix -> names suffix >>= assertBool (T.unpack suffix) . elem "len") ["[= ", "[= le", "[= 1 + ", "[= len([1]) + "]
      mapM_ (\suffix -> names suffix >>= (@?= [])) ["[= \"le", "[= unknown.", "[= len(1)]", "[= 1 ", "\\[", "[= \"meta.", "本文"],
    testCase "root ADR 0347 I2: code block suppresses command and expression candidates through its closing fence" $ do
      ws0 <- openWorkspace root
      let source = "```text\n@\n[= \n```\n@\n"
          names prefix ws = map cmpLabel (completions ws "b.gm" (BS.length (TE.encodeUtf8 prefix)))
      ws <- updateFile ws0 "b.gm" source
      names "```text\n@" ws @?= []
      names "```text\n@\n[= " ws @?= []
      assertBool "block commands return after the closing fence" ("page-break" `elem` names "```text\n@\n[= \n```\n@" ws),
    testCase "root ADR 0347 I1: manifest source enumeration inside quotes" $ do
      items <- inSession $ \_ -> do
        doc <- LT.openDoc "manifest.toml" "toml"
        LT.getCompletions doc (L.Position 11 23)
      map label items @?= ["blank-line", "line"],
    testCase "root ADR 0347 I1: manifest unsaved PDF settings and free metadata" $ do
      (pdfa, pdfua, lang) <- inSession $ \_ -> do
        doc <- LT.openDoc "manifest.toml" "toml"
        let text = "[targets.pdf]\npdfa = \npdfua = '1'\n[metadata]\nlanguage = \n"
        LT.changeDoc doc [L.TextDocumentContentChangeEvent (L.InR (L.TextDocumentContentChangeWholeDocument text))]
        (,,)
          <$> LT.getCompletions doc (L.Position 1 7)
          <*> LT.getCompletions doc (L.Position 2 9)
          <*> LT.getCompletions doc (L.Position 4 11)
      (map label pdfa, map label pdfua, map label lang) @?= (["\"2a\""], ["1"], []),
    testCase "root ADR 0543 I1, I2, I3: wrapping uses exact UTF-8 and UTF-16 positions and keeps selected characters" $ do
      let src = "前😀a|b後[ruby よみ: 字]。\n次の行\n"
          testIn caps good splitScalar acrossCommand = do
            (wrapped, bad) <- inSessionWith caps $ \absRoot -> do
              doc <- LT.openDoc "b.gm" "golem"
              LT.changeDoc doc [L.TextDocumentContentChangeEvent (L.InR (L.TextDocumentContentChangeWholeDocument src))]
              let edits selection = do
                    M.TResponseMessage _ _ response <- LT.request M.SMethod_TextDocumentCodeAction (L.CodeActionParams Nothing Nothing doc selection (L.CodeActionContext [] Nothing Nothing))
                    pure $ case response of
                      Right (L.InL actions) -> [edit | L.InR (L.CodeAction _ _ _ _ _ (Just e) _ _) <- actions, edit <- editsOf absRoot e]
                      _ -> []
              (,) <$> edits good <*> mapM edits [splitScalar, acrossCommand, range 0 0 0 0, range 0 0 1 1]
            wrapped @?= [(Just "b.gm", good, "[ruby よみ: 😀a\\|b]")]
            bad @?= replicate 4 []
          utf8 = L.ClientCapabilities Nothing Nothing Nothing Nothing (Just (L.GeneralClientCapabilities Nothing Nothing Nothing (Just [L.PositionEncodingKind_UTF8]))) Nothing
      testIn (withUtf16 LT.fullLatestClientCaps) (range 0 1 0 6) (range 0 2 0 3) (range 0 6 0 19)
      testIn utf8 (range 0 3 0 10) (range 0 4 0 7) (range 0 10 0 29),
    testCase "root ADR 0543 I3: only snippet clients receive ruby tab stops" $ do
      let minimal = withUtf16 (L.ClientCapabilities Nothing Nothing Nothing Nothing Nothing Nothing)
          items caps = inSessionWith caps $ \r -> LT.getCompletions (docOf r "a.gm") (L.Position 5 (fromIntegral (T.length ("版は[= values.version]、合計は[= 1 + 2]。全[= doc.chapters.count]章。" :: Text) + 3)))
          rubyOptions cs = [(insert, form) | L.CompletionItem "ruby" _ _ _ _ _ _ _ _ _ insert form _ _ _ _ _ _ _ <- cs]
      plain <- items minimal
      snippets <- items (withUtf16 LT.fullLatestClientCaps)
      rubyOptions plain @?= [(Nothing, Nothing)]
      rubyOptions snippets @?= [(Just "ruby ${1:よみ}: ${2:親文字}]", Just L.InsertTextFormat_Snippet)],
    testCase "root ADR 0550 I1, I3, A1: unsaved style.toml completions insert the roles and carry the display names" $ do
      let source name target value =
            T.unlines
              [ "[fonts.body]",
                "ja = 'fonts/body.otf'",
                "[fonts.caption]",
                "display-name = '本文 明朝'",
                "[fonts.heading]",
                "display-name = " <> name,
                target,
                "font = " <> value
              ]
          names items = [(fromMaybe role insert, detail) | L.CompletionItem role _ _ _ detail _ _ _ _ _ insert _ _ _ _ _ _ _ _ <- items]
      (before, afterChange, inHeading) <- inSession $ \_ -> do
        doc <- LT.openDoc "style.toml" "toml"
        let complete name target value column = do
              LT.changeDoc doc [L.TextDocumentContentChangeEvent (L.InR (L.TextDocumentContentChangeWholeDocument (source name target value)))]
              names <$> LT.getCompletions doc (L.Position 7 column)
        (,,)
          <$> complete "'本文 明朝'" "[paragraph-styles.body]" "" 7
          <*> complete "\"  見出し\\u660e朝  \"" "[character-styles.strong]" "\"he" 10
          <*> complete "'''見出し明朝'''" "[headings.1]" "'he" 10
      before @?= [("\"body\"", Just "body"), ("\"caption\"", Just "本文 明朝"), ("\"heading\"", Just "本文 明朝")]
      afterChange @?= [("body", Just "body"), ("caption", Just "本文 明朝"), ("heading", Just "  見出し明朝  ")]
      inHeading @?= [("body", Just "body"), ("caption", Just "本文 明朝"), ("heading", Just "見出し明朝")],
    testCase "root ADR 0347 I2: block command at the beginning of a line" $ do
      items <- inSession $ \r -> LT.getCompletions (docOf r "a.gm") (L.Position 2 1)
      assertBool "page-break among block commands" ("page-break" `elem` map label items)
      assertBool "strong only occurs inline" ("strong" `notElem` map label items),
    testCase "root ADR 0347 I2, I3: expression function with its explanation over UTF-16" $ do
      items <- inSession $ \r -> LT.getCompletions (docOf r "a.gm") (L.Position 5 5)
      [doc | L.CompletionItem "len" _ _ _ _ doc _ _ _ _ _ _ _ _ _ _ _ _ _ <- items]
        @?= [Just (L.InL "文字列の文字数、または配列の要素数を返します。")]
      assertBool "constant pi" ("pi" `elem` map label items)
      assertBool "strong only occurs inline" ("strong" `notElem` map label items),
    testCase "root ADR 0347 I2, I3: inline command after an emoji and prose outside a command" $ do
      (inside, outside) <- inSession $ \r -> do
        let doc = docOf r "a.gm"
            prefix = "版は[= values.version]、合計は[= 1 + 2]。全[= doc.chapters.count]章。"
        (,)
          <$> LT.getCompletions doc (L.Position 5 (fromIntegral (T.length prefix + 3)))
          <*> LT.getCompletions doc (L.Position 5 1)
      assertBool "strong among inline commands" ("strong" `elem` map label inside)
      assertBool "expression function absent" ("len" `notElem` map label inside)
      outside @?= []
  ]
  where
    label (L.CompletionItem n _ _ _ _ _ _ _ _ _ _ _ _ _ _ _ _ _ _) = n

editingTests :: TestTree
editingTests =
  testGroup
    "renaming, formatting, closing and imports (ADR 0001)"
    [ testGroup "features" featureTests,
      testGroup "protocol" sessionTests,
      testGroup "roadmap-completion" roadmapTests
    ]
