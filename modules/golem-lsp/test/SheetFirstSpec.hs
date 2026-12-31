{-# LANGUAGE DataKinds #-}
{-# LANGUAGE GADTs #-}
{-# LANGUAGE TypeApplications #-}

{- | golem/sheetPdf before the whole book is evaluated (root ADR 0872), with
a function in place of the one that sets a sheet, which tells what it was
given and whose end the test decides. What the PDF holds is tested in
golem-driver and golem-cli.
-}
module SheetFirstSpec (sheetFirstTests) where

import Control.Concurrent.MVar
import Control.Monad (forM_, replicateM, unless, void)
import Control.Monad.IO.Class (liftIO)
import Data.Aeson ((.=))
import Data.Aeson qualified as J
import Data.List (sort)
import Data.Map.Strict (Map)
import Data.Map.Strict qualified as Map
import Data.Maybe (mapMaybe)
import Data.Proxy (Proxy (..))
import Data.Set qualified as Set
import Data.Text (Text)
import Data.Text qualified as T
import Data.Text.IO qualified as TIO
import Golem.Assemble (Book (..), HeadingInfo (..))
import Golem.Eval.File.Context (EvalResult)
import Golem.Evaluate (Evaluated (..))
import Golem.Lsp.SheetPdf (SheetAnswer (..), SheetAsk (..), SheetSetter (..), SheetTypesetter)
import Golem.Project (Project (..), SourceFile (..))
import Golem.Syntax (FileId, hasErrors)
import Golem.TestSupport.Manifest (TestManifest (..), manifestToml, testManifest)
import Language.LSP.Protocol.Message qualified as M
import Language.LSP.Protocol.Types qualified as L
import Language.LSP.Test qualified as LT
import PublicationSpec (labelOf)
import SheetPdfSpec (Answer, SheetId, answerTo, answered, sessionWith, sheet)
import System.Directory (canonicalizePath, createDirectoryIfMissing)
import System.FilePath ((</>))
import System.IO.Temp (withSystemTempDirectory)
import Test.Tasty
import Test.Tasty.HUnit

sheetFirstTests :: TestTree
sheetFirstTests =
  testGroup
    "golem/sheetPdf before the whole book (root ADR 0872)"
    [ testCase "root ADR 0872 I1, I5: the one sheet of a book is set before the book, the client is told when that is evaluated, and the next one is of it" $
        inBook [("a.gm", "# 一\n")] $ \dir -> first dir told $ do
          r <- ask dir "a.gm"
          -- a part that has every sheet decides its numbers itself
          liftIO (gave r @?= ("none", ["a.gm"], [Just "1"]))
          refreshed dir
          again <- ask dir "a.gm"
          liftIO (gave again @?= ("current", ["a.gm"], [Just "1"]))
          noneBefore dir,
      testCase "root ADR 0872 I1, I5: after the evaluation of the whole book the numbers are current, and no notification follows" $
        inBook several $ \dir -> first dir told $ do
          _ <- LT.openDoc "b.gm" "golem"
          _ <- LT.waitForDiagnostics
          _ <- ask dir "b.gm"
          -- what the first request may owe
          settled dir
          r <- ask dir "b.gm"
          liftIO (gave r @?= ("current", all', [Just "1", Just "2"]))
          noneBefore dir,
      testCase "root ADR 0872 I1, I8: a client that declares nothing waits for the whole book, and gets no notification" $
        inBook several $ \dir -> sessionWith LT.fullLatestClientCaps dir (Just told) $ do
          r <- ask dir "b.gm"
          liftIO (gave r @?= ("current", all', [Just "1", Just "2"]))
          noneBefore dir,
      testCase "root ADR 0872 I2: a sheet that imports another is set with the two evaluated alone" $
        inBook several $ \dir -> first dir told $ do
          r <- ask dir "c.gm"
          liftIO (gave r @?= ("none", ["c.gm", "v.gm"], [])),
      testCase "root ADR 0872 I2: the sheets laid out together are evaluated, by the pages recorded" $
        inBook several $ \dir -> first dir (toldWith (\_ at -> Set.fromList [at - 1, at])) $ do
          -- they begin with the book, and so have its numbers
          r <- ask dir "b.gm"
          liftIO (gave r @?= ("none", ["a.gm", "b.gm"], [Just "1", Just "2"])),
      testCase "root ADR 0872 I1: a sheet with a list of the book waits for the whole book" $
        inBook (several <> [("toc.gm", "@toc\n"), ("bib.gm", "@index\n")]) $ \dir -> forM_ ["toc.gm", "bib.gm"] $ \path -> first dir told $ do
          r <- ask dir path
          liftIO (fst3 (gave r) @?= "current"),
      testCase "root ADR 0872 I1: a sheet that imports another file than when the evaluation started waits for it" $
        inBook several $ \dir -> first dir told $ do
          doc <- LT.openDoc "b.gm" "golem"
          change doc "@import v.gm * as v\n\n# 二\n"
          (numbers, sheets, _) <- gave <$> ask dir "b.gm"
          -- on a slow machine the evaluation of the change can have started, and it has the import
          liftIO (assertBool (show (numbers, sheets)) (numbers == "current" || sheets == ["b.gm", "v.gm"])),
      testCase "root ADR 0872 I1, I5: when the whole book ends while a sheet is set, the client is told right after the answer" $
        inBook several $ \dir -> do
          started <- newEmptyMVar
          release <- newEmptyMVar
          first dir (held started release) $ do
            lid <- sheet dir "b.gm"
            liftIO (takeMVar started)
            -- an answer that waits for the whole book
            _ <- LT.getDocumentSymbols (L.TextDocumentIdentifier (L.filePathToUri (dir </> "a.gm")))
            liftIO (putMVar release ())
            r <- answerTo lid
            liftIO (gave r @?= ("none", ["b.gm"], []))
            refreshed dir
            liftIO (putMVar release ())
            again <- ask dir "b.gm"
            liftIO (fst3 (gave again) @?= "current")
            liftIO (putMVar release ())
            noneBefore dir,
      testCase "root ADR 0872 I4, I5: of two requests before the whole book the first is cancelled, and at most one notification follows" $
        inBook several $ \dir -> do
          started <- newEmptyMVar
          release <- newEmptyMVar
          first dir (held started release) $ do
            one <- sheet dir "b.gm"
            liftIO (takeMVar started)
            two <- sheet dir "c.gm"
            -- the second starts when the first has stopped
            liftIO (takeMVar started >> putMVar release ())
            rs <- Map.fromList <$> replicateM 2 answered
            liftIO $ do
              Map.lookup one rs @?= Just (Left (L.InL L.LSPErrorCodes_RequestCancelled))
              assertBool (show rs) (maybe False ((`elem` ["none", "current"]) . fst3 . gave) (Map.lookup two rs))
            unless (maybe False ((== "current") . fst3 . gave) (Map.lookup two rs)) (refreshed dir)
            liftIO (putMVar release ())
            _ <- ask dir "b.gm"
            liftIO (putMVar release ())
            noneBefore dir,
      testCase "root ADR 0872 I1, I2, I5: right after a heading is edited the sheet is set with the numbers of the evaluation before" $
        inBook several $ \dir -> first dir told $ do
          doc <- LT.openDoc "b.gm" "golem"
          _ <- ask dir "b.gm"
          settled dir
          change doc "# 新しい題\n"
          r <- ask dir "b.gm"
          -- the chapter before is of the record
          liftIO (gave r @?= ("provisional", ["b.gm"], [Just "1", Just "2"]))
          refreshed dir
          again <- ask dir "b.gm"
          liftIO (gave again @?= ("current", all', [Just "1", Just "2"])),
      testCase "root ADR 0872 I4: the book and its diagnostics are the same with requests before it and without" $
        inBook (several <> [("d.gm", "[ref-page nowhere]\n")]) $ \dir -> do
          let final = do
                _ <- LT.openDoc "d.gm" "golem"
                r <- ask dir "a.gm"
                if fst3 (gave r) == "current" then pure (field "book" r) else final
          without <- sessionWith LT.fullLatestClientCaps dir (Just told) final
          with <- first dir told (mapM_ (ask dir) ["b.gm", "c.gm", "a.gm"] >> final)
          with @?= without,
      testCase "root ADR 0872 I4, I5: an error in another sheet does not stop the first sheet, and the client is told although the book has it" $
        inBook (several <> [("d.gm", "[nothing-of-this-name]\n")]) $ \dir -> first dir told $ do
          r <- ask dir "b.gm"
          liftIO ((fst3 (gave r), field "errors" r) @?= ("none", Just (J.Bool False)))
          refreshed dir
          again <- ask dir "b.gm"
          liftIO ((fst3 (gave again), field "errors" again) @?= ("current", Just (J.Bool True))),
      testCase "root ADR 0872 I4: a document that is closed and opened again before the whole book ends stays open" $
        inBook several $ \dir -> first dir told $ do
          doc <- LT.openDoc "b.gm" "golem"
          LT.closeDoc doc
          again <- LT.openDoc "b.gm" "golem"
          change again "# 変えた題\n\n# 三つ目\n"
          _ <- ask dir "b.gm"
          settled dir
          r <- ask dir "b.gm"
          liftIO (gave r @?= ("current", all', [Just "1", Just "2", Just "3"])),
      testCase "root ADR 0872 I1, I5; root ADR 0848: right after an edition is chosen its sheet is set before the whole of it, with neither the evaluation nor the numbers of the book, and the same for null" $
        inEditions $ \dir -> first dir told $ do
          _ <- LT.openDoc "b.gm" "golem"
          settled dir
          select dir (Just bunko)
          r <- ask dir "b.gm"
          liftIO ((publicationOf r, gave r) @?= (Just bunko, ("none", ["b.gm"], [])))
          refreshed dir
          again <- ask dir "b.gm"
          liftIO ((publicationOf again, gave again) @?= (Just bunko, ("current", ["a.gm", "b.gm", "c.gm", "e.gm", "v.gm"], map Just ["1", "2", "3"])))
          select dir Nothing
          book <- ask dir "b.gm"
          -- the book has its own record still
          liftIO ((publicationOf book, gave book) @?= (Nothing, ("provisional", ["b.gm"], map Just ["1", "2"])))
          refreshed dir
          select dir (Just bunko)
          back <- ask dir "b.gm"
          liftIO ((publicationOf back, gave back) @?= (Just bunko, ("provisional", ["b.gm"], map Just ["1", "2", "3"]))),
      testCase "root ADR 0872 I1; root ADR 0848: an edition chosen while the book is evaluated first is the one of the next sheet" $
        inEditions $ \dir -> first dir told $ do
          select dir (Just bunko)
          r <- ask dir "e.gm"
          liftIO ((publicationOf r, gave r) @?= (Just bunko, ("none", ["e.gm"], [Just "1"]))),
      testCase "root ADR 0872 I1; root ADR 0848: what is sent after golem/setPublication is answered by the edition, and what is sent before it is not" $
        inEditions $ \dir -> first dir told $ do
          a <- LT.openDoc "a.gm" "golem"
          settled dir
          let completion = LT.sendRequest M.SMethod_TextDocumentCompletion (L.CompletionParams a (L.Position 2 11) Nothing Nothing Nothing)
              labels lid = LT.satisfyMaybe (Just . completed lid) >>= maybe (labels lid) (pure . filter (== "essay"))
          before <- completion
          select dir (Just bunko)
          later <- completion
          given <- (,) <$> labels before <*> labels later
          liftIO (given @?= ([], ["essay"])),
      testCase "root ADR 0872 I1; root ADR 0848: when the manifest of the edition changes after its evaluation started, the sheet waits for the whole book" $
        inEditions $ \dir -> do
          -- the first PDF is set while the edition is evaluated, and the file is written then
          let writing _ = pure . SheetSetter (const Set.singleton) (const Nothing) $ \given -> do
                TIO.appendFile (dir </> "editions/bunko-manifest.toml") "\n"
                pure (Right (SheetAnswer True (telling given)))
          first dir writing $ do
            select dir (Just bunko)
            r <- ask dir "b.gm"
            again <- ask dir "b.gm"
            liftIO ((fst3 (gave r), fst3 (gave again)) @?= ("none", "current"))
    ]
  where
    all' = ["a.gm", "b.gm", "c.gm", "v.gm"]
    fst3 (a, _, _) = a
    bunko = "editions/bunko.toml"
    -- the book, and an edition that has one more chapter before those of the book
    inEditions act = inBook several $ \dir -> do
      createDirectoryIfMissing True (dir </> "editions")
      TIO.writeFile (dir </> "a.gm") "# 一\n\n[ref-title two]\n"
      TIO.writeFile (dir </> "b.gm") "@label two\n# 二\n"
      TIO.writeFile (dir </> "e.gm") "@label essay\n# 別\n"
      TIO.writeFile (dir </> "editions/bunko-manifest.toml") (manifestToml testManifest {tmChapters = "e.gm" : map (T.pack . fst) several})
      TIO.writeFile (dir </> bunko) "version = 1\n[selection]\nbook = \"bunko\"\n[profiles.bunko]\nkind = \"book\"\nmanifest = \"editions/bunko-manifest.toml\"\noutput = \"bunko\"\n"
      act dir
    several =
      [ ("a.gm", "# 一\n"),
        ("b.gm", "# 二\n"),
        ("c.gm", "@import v.gm * as v\n\n[= v.name]\n")
      ]

-- | What the function was given: where the numbers are from, the sheets evaluated and the numbers of the headings.
gave :: Answer -> (Text, [Text], [Maybe Text])
gave r = case (field "numbers" r, field "sheets" r, field "headings" r) of
  (Just (J.String n), Just s, Just h) | J.Success sheets <- J.fromJSON s, J.Success headings <- J.fromJSON h -> (n, sheets, headings)
  _ -> (T.pack (show r), [], [])

field :: Text -> Answer -> Maybe J.Value
field name = \case
  Right v | J.Success o <- J.fromJSON v -> Map.lookup name (o :: Map Text J.Value)
  _ -> Nothing

-- | The publication that a sheet was set by.
publicationOf :: Answer -> Maybe FilePath
publicationOf r = case J.fromJSON <$> field "publication" r of
  Just (J.Success p) -> p
  _ -> Just (show r)

-- | Chooses a publication, and does not wait until the project is evaluated by it.
select :: FilePath -> Maybe FilePath -> LT.Session ()
select dir publication =
  void . LT.sendRequest (M.SMethod_CustomMethod (Proxy @"golem/setPublication")) $
    J.object ["root" .= L.filePathToUri dir, "publication" .= publication]

-- | The labels of the completions that answer a request.
completed :: M.LspId 'M.Method_TextDocumentCompletion -> M.FromServerMessage -> Maybe [Text]
completed lid = \case
  M.FromServerRsp M.SMethod_TextDocumentCompletion (M.TResponseMessage _ (Just n) (Right r)) | n == lid -> Just $ case r of
    L.InL items -> map labelOf items
    L.InR (L.InL (L.CompletionList _ _ items)) -> map labelOf items
    L.InR (L.InR L.Null) -> []
  _ -> Nothing

told :: SheetTypesetter
told = toldWith (const Set.singleton)

toldWith :: ([Text] -> Int -> Set.Set Int) -> SheetTypesetter
toldWith together _ = pure (SheetSetter together (const Nothing) (pure . Right . SheetAnswer True . telling))

-- | The same, which tells that it starts and waits to be let go.
held :: MVar () -> MVar () -> SheetTypesetter
held started release _ =
  pure . SheetSetter (const Set.singleton) (const Nothing) $ \given -> do
    _ <- tryPutMVar started ()
    takeMVar release
    pure (Right (SheetAnswer True (telling given)))

telling :: SheetAsk -> J.Value
telling given =
  J.object
    [ "publication" .= saPublication given,
      "numbers" .= T.toLower (T.drop (T.length "Numbers") (T.pack (show (saNumbers given)))),
      "sheets" .= sort (mapMaybe pathOf (Map.keys results)),
      -- a number with what is not decided in it is not told
      "headings" .= [n | h <- foldMap (Map.elems . bookHeadings) (evBook e), Just n <- [hiNumberText h], T.all (/= '\xFFFF') n],
      "errors" .= hasErrors (evDiagnostics e),
      "book" .= (show (bookDocs <$> evBook e), show (evDiagnostics e))
    ]
  where
    e = saEvaluated given
    results = evResults e :: Map FileId EvalResult
    pathOf fid = T.pack . sfPath <$> Map.lookup fid (projectSources (evProject e))

ask :: FilePath -> FilePath -> LT.Session Answer
ask dir path = sheet dir path >>= answerTo

change :: L.TextDocumentIdentifier -> Text -> LT.Session ()
change doc text = LT.changeDoc doc [L.TextDocumentContentChangeEvent (L.InR (L.TextDocumentContentChangeWholeDocument text))]

-- | The next notification that a sheet can be asked for again, of the project.
refreshed :: FilePath -> LT.Session ()
refreshed dir = do
  got <- LT.satisfyMaybe (Just . refreshOf)
  case got of
    Nothing -> refreshed dir
    Just params -> liftIO (params @?= J.object ["rootUri" .= L.filePathToUri dir])

refreshOf :: M.FromServerMessage -> Maybe J.Value
refreshOf = \case
  M.FromServerMess (M.SMethod_CustomMethod p) (M.NotMess (M.TNotificationMessage _ _ params)) | M.SomeMethod (M.SMethod_CustomMethod p) == M.SomeMethod (M.SMethod_CustomMethod (Proxy @"golem/sheetPdfRefresh")) -> Just params
  _ -> Nothing

-- | No notification among what the server sent, up to the answer of a request sent now.
noneBefore :: FilePath -> LT.Session ()
noneBefore dir = do
  lid <- sheet dir "nowhere.gm"
  let next = LT.satisfyMaybe (\m -> Just (refreshOf m, answerId m)) >>= \(refresh, other) -> liftIO (refresh @?= Nothing) >> unless (other == Just lid) next
  next

answerId :: M.FromServerMessage -> Maybe SheetId
answerId = \case
  M.FromServerRsp (M.SMethod_CustomMethod _) (M.TResponseMessage _ (Just (M.IdInt n)) _) -> Just (M.IdInt n)
  M.FromServerRsp (M.SMethod_CustomMethod _) (M.TResponseMessage _ (Just (M.IdString n)) _) -> Just (M.IdString n)
  _ -> Nothing

-- | Asks until the numbers are of the whole book, past the notifications.
settled :: FilePath -> LT.Session ()
settled dir = do
  r <- ask dir "a.gm"
  unless (field "numbers" r == Just "current") (refreshed dir >> settled dir)

-- | A session of a client that takes a sheet before the whole book is evaluated.
first :: FilePath -> SheetTypesetter -> LT.Session a -> IO a
first dir typesetter = sessionWith caps dir (Just typesetter)
  where
    L.ClientCapabilities workspace text notebook window general _ = LT.fullLatestClientCaps
    caps = L.ClientCapabilities workspace text notebook window general (Just (J.object ["golem" .= J.object ["provisionalNumbers" .= True]]))

-- | A book of the sheets given, with the number of each chapter, and a file that sheets import.
inBook :: [(FilePath, Text)] -> (FilePath -> IO a) -> IO a
inBook sheets act = withSystemTempDirectory "golem-lsp-first" $ \given -> do
  dir <- canonicalizePath given
  TIO.writeFile (dir </> "manifest.toml") (manifestToml testManifest {tmChapters = map (T.pack . fst) sheets})
  TIO.writeFile (dir </> "style.toml") "[headings.1]\nnumber = \"{n}\"\n"
  TIO.writeFile (dir </> "v.gm") "@set name = \"名\"\n"
  forM_ sheets $ \(path, text) -> TIO.writeFile (dir </> path) text
  -- long to read, so that a request sent with the start comes before the end of the evaluation
  TIO.appendFile (dir </> fst (last sheets)) (T.replicate 2000 "%% 注釈 %%\n")
  act dir
