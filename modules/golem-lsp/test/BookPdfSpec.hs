{-# LANGUAGE DataKinds #-}
{-# LANGUAGE GADTs #-}

-- | The request golem/bookPdf (root ADR 0897), and how long the states of the books are kept (root ADR 0896).
module BookPdfSpec (bookPdfTests) where

import Control.Concurrent
import Control.Exception (AsyncException (ThreadKilled), ErrorCall (..), finally, throwIO, try)
import Control.Monad (forM_, join, replicateM, void, when, (<=<))
import Control.Monad.IO.Class (liftIO)
import Data.Aeson ((.=))
import Data.Aeson qualified as J
import Data.Aeson.KeyMap qualified as KM
import Data.IORef
import Data.Map.Strict qualified as Map
import Data.Maybe (fromMaybe)
import Data.Proxy (Proxy (..))
import Data.Text (Text)
import Data.Text qualified as T
import Data.Text.Encoding qualified as TE
import Golem.Evaluate (evaluateProject)
import Golem.Lsp.BookPdf
import Golem.Lsp.Server (Typesetters (..), runGolemLspWithHandles)
import Golem.Project.Files (diskFiles)
import Golem.Syntax (Profile (..))
import Golem.Syntax.Reuse (Reuse (..), stateAfter)
import Language.LSP.Protocol.Message qualified as M
import Language.LSP.Protocol.Types qualified as L
import Language.LSP.Test qualified as LT
import Support (noTypesetters)
import System.Directory (canonicalizePath, copyFile, createDirectoryIfMissing)
import System.FilePath (takeDirectory, (</>))
import System.IO (hClose)
import System.IO.Temp (withSystemTempDirectory)
import System.Process (createPipe)
import Test.Tasty (TestTree, testGroup)
import Test.Tasty.HUnit

bookPdfTests :: TestTree
bookPdfTests =
  testGroup
    "golem/bookPdf (root ADR 0897)"
    [ testCase "root ADR 0897 I2: the first answer, one to a name that the server does not know, and the first of another server are of all pages" $ inFixture $ \dir -> do
        names <- newIORef []
        setter <- pagesSetter
        forM_ [1 :: Int, 2] $ \_ -> session dir (Just setter) $ do
          (first, name) <- built =<< book dir Nothing
          older <- liftIO (readIORef names)
          others <- mapM (fmap fst . built <=< book dir . Just) ("nothing-such" : older)
          liftIO $ do
            first : others @?= replicate (length others + 1) (J.toJSON ("all" :: Text))
            modifyIORef' names (name :)
        readIORef names >>= \ns -> assertBool (show ns) (length ns == 2 && and (zipWith (/=) ns (drop 1 ns))),
      testCase "root ADR 0897 I1, I3: the pages changed since the build named, none when nothing did, and no number over the count" $ inFixture $ \dir -> do
        setter <- pagesSetter
        session dir (Just setter) $ do
          doc <- LT.openDoc "b.gm" "golem"
          let to text = LT.changeDoc doc [L.TextDocumentContentChangeEvent (L.InR (L.TextDocumentContentChangeWholeDocument text))]
              next name text = to text >> book dir (Just name) >>= built
          to "一\n\n二\n\n三\n"
          (_, r1) <- built =<< book dir Nothing
          (same, r2) <- next r1 "一\n\n二\n\n三\n"
          (one, r3) <- next r2 "一\n\n弐\n\n三\n"
          (more, r4) <- next r3 "一\n\n弐\n\n三\n\n四\n"
          (fewer, r5) <- next r4 "一\n\n弐\n"
          (gone, _) <- next r3 "一\n\n弐\n"
          liftIO ([same, one, more, fewer, gone] @?= [J.toJSON ([] :: [Int]), J.toJSON [2 :: Int], J.toJSON [4 :: Int], J.toJSON ([] :: [Int]), J.toJSON ("all" :: Text)])
          liftIO (assertBool "each build has its name" (r4 /= r5)),
      testCase "root ADR 0897 I1, I4: a request stopped, one that failed and one for the fonts leave the build before as it was" $ inFixture $ \dir -> do
        started <- newEmptyMVar
        plans <- newIORef [Goes, Waits, Fails, Asks, Goes]
        states <- newIORef []
        pages <- pagesOf <$> newIORef 0
        let set reuse ask = do
              plan <- atomicModifyIORef' plans (\ps -> (drop 1 ps, head' ps))
              modifyIORef' states (stateOf reuse :)
              case plan of
                Goes -> pages reuse ask
                Waits -> putMVar started () >> threadDelay 60000000 >> pages reuse ask
                Fails -> pure (Left ["G99999: 組めません", "二つめ"])
                Asks -> pure (Right (BookFontApproval [J.toJSON ("font" :: Text)], Just 99))
        session dir (Just (BookSetter set maxBound)) $ do
          (_, name) <- built =<< book dir Nothing
          stopped <- book dir (Just name)
          liftIO (takeMVar started)
          LT.sendNotification M.SMethod_CancelRequest (L.CancelParams (case stopped of M.IdInt n -> L.InL n; M.IdString s -> L.InR s))
          answerTo stopped >>= liftIO . (@?= Left (L.InL L.LSPErrorCodes_RequestCancelled, "取り消しました"))
          failed <- book dir (Just name) >>= answerTo
          liftIO (failed @?= Left (L.InL L.LSPErrorCodes_RequestFailed, "G99999: 組めません\n二つめ"))
          asked <- book dir (Just name) >>= answerTo
          liftIO (asked @?= Right (J.object ["kind" .= ("font-approval" :: Text), "publication" .= J.Null, "fonts" .= ["font" :: Text]]))
          (changed, _) <- built =<< book dir (Just name)
          liftIO (changed @?= J.toJSON ([] :: [Int]))
        -- the state of the first is given to all that come after it
        readIORef states >>= (@?= [Just Nothing] <> replicate 4 (Just (Just 1))) . reverse,
      testCase "root ADR 0896 I4: an exception that is not of the files or of a stop throws the state away" $ inFixture $ \dir -> do
        plans <- newIORef [pure (), throwIO (userError "disk"), pure (), throwIO (ErrorCall "internal"), pure (), pure ()]
        states <- newIORef []
        pages <- pagesOf <$> newIORef 0
        let set reuse ask = do
              modifyIORef' states (stateOf reuse :)
              join (atomicModifyIORef' plans (\ps -> (drop 1 ps, head' ps)))
              pages reuse ask
        session dir (Just (BookSetter set maxBound)) $ do
          rs <- replicateM 6 (book dir Nothing >>= answerTo)
          liftIO ([either (Just . fst) (const Nothing) r | r <- rs] @?= [Nothing, Just (L.InR L.ErrorCodes_InternalError), Nothing, Just (L.InR L.ErrorCodes_InternalError), Nothing, Nothing])
        readIORef states >>= (@?= [Just Nothing, Just (Just 1), Just (Just 1), Just (Just 2), Just Nothing, Just (Just 3)]) . reverse,
      testCase "root ADR 0897 I4, I6: the book before is stopped and has ended when the next one starts, and only the last is answered with files" $ inFixture $ \dir -> do
        running <- newIORef (0 :: Int, 0 :: Int)
        entered <- newEmptyMVar
        calls <- newIORef (0 :: Int)
        pages <- pagesOf <$> newIORef 0
        let count n = atomicModifyIORef' running (\(now, most) -> ((now + n, max most (now + n)), ()))
            set reuse ask = do
              n <- atomicModifyIORef' calls (\k -> (k + 1, k))
              count 1
              -- the first takes a while to end after it is stopped
              (if n == 0 then putMVar entered () >> threadDelay 60000000 >> pages reuse ask else pages reuse ask) `finally` (when (n == 0) (threadDelay 100000) >> count (-1))
        session dir (Just (BookSetter set maxBound)) $ do
          first <- book dir Nothing
          liftIO (takeMVar entered)
          second <- book dir Nothing
          answers <- Map.fromList <$> replicateM 2 answered
          liftIO (fmap (either (Left . fst) (const (Right ()))) answers @?= Map.fromList [(first, Left (L.InL L.LSPErrorCodes_RequestCancelled)), (second, Right ())])
        readIORef running >>= (@?= 1) . snd,
      testCase "root ADR 0897 I7: completion and the diagnostics of an edit arrive while the book is being set" $ inFixture $ \dir -> do
        started <- newEmptyMVar
        release <- newEmptyMVar
        pages <- pagesOf <$> newIORef 0
        session dir (Just (BookSetter (\reuse ask -> putMVar started () >> takeMVar release >> pages reuse ask) maxBound)) $ do
          doc <- LT.openDoc "b.gm" "golem"
          _ <- LT.waitForDiagnostics
          lid <- book dir Nothing
          liftIO (takeMVar started)
          _ <- LT.getCompletions doc (L.Position 0 0)
          LT.changeDoc doc [L.TextDocumentContentChangeEvent (L.InR (L.TextDocumentContentChangeWholeDocument "[ref-page nowhere]\n"))]
          ds <- LT.waitForDiagnostics
          liftIO (assertBool "diagnostics of the edit" (not (null ds)))
          liftIO (putMVar release ())
          void (built lid),
      testCase "root ADR 0897: a server without the function, a folder that is not absolute and one that is no project are refused" $ inFixture $ \dir -> do
        setter <- pagesSetter
        session dir Nothing $ do
          r <- book dir Nothing >>= answerTo
          liftIO (either (Just . fst) (const Nothing) r @?= Just (L.InR L.ErrorCodes_MethodNotFound))
        session dir (Just setter) $ do
          relative <- LT.sendRequest method (J.object ["root" .= L.filePathToUri dir, "outputDir" .= ("out" :: Text), "approvedFonts" .= ([] :: [J.Value])]) >>= answerTo
          liftIO (either (Just . fst) (const Nothing) relative @?= Just (L.InR L.ErrorCodes_InvalidParams))
          other <- book (dir </> "common") Nothing >>= answerTo
          liftIO (either (Just . fst) (const Nothing) other @?= Just (L.InR L.ErrorCodes_InvalidRequest)),
      testCase "root ADR 0896 I7: what goes is the state used least lately of several, and the only one for good" $ do
        let (one, two) = (("/a", 1), ("/b", 1))
        [decideKeep 100 live held | (live, held) <- [(100, [(one, 1), (two, 2)]), (101, [(one, 2), (two, 1)]), (101, [(one, 1), (two, 2)]), (101, [(one, 1)]), (101, []), (0, [])]]
          @?= [KeepAll, Drop two, Drop one, DropAndMark one, KeepAll, KeepAll],
      testCase "root ADR 0896 I7, root ADR 0897 I1, I2: a book over the limit is set from scratch until it is opened again, and still answers with the pages changed" $ inFixture $ \dir -> do
        states <- newIORef []
        collected <- newIORef (Collected 1 Nothing)
        pages <- pagesOf <$> newIORef 0
        books <- newBooks (Just <$> readIORef collected) (BookSetter (\reuse ask -> modifyIORef' states (stateOf reuse :) >> pages reuse ask) 100)
        e <- either (const (assertFailure "the project is not read")) pure =<< evaluateProject Dev dir
        let key = (dir, 1)
            ask text = BookAsk {baRoot = dir, baPublication = Nothing, baFiles = diskFiles dir, baTexts = Map.singleton "b.gm" text, baEvaluated = e, baOutputDir = dir, baApprovedFonts = []}
            next since text = setBook books key since (ask text) >>= either (assertFailure . show) id
            nameOf r = case r of
              J.Object o | Just (J.String name) <- KM.lookup "revision" o -> name
              _ -> ""
        r1 <- next Nothing "一\n\n二\n"
        -- a collection of the young values alone tells nothing, and one of everything no more than the limit keeps the state
        writeIORef collected (Collected 1 Nothing)
        r2 <- next (Just (nameOf r1)) "一\n\n二\n"
        writeIORef collected (Collected 2 (Just 100))
        r3 <- next (Just (nameOf r2)) "一\n\n弐\n"
        writeIORef collected (Collected 3 (Just 101))
        r4 <- next (Just (nameOf r3)) "壱\n\n弐\n"
        r5 <- next (Just (nameOf r4)) "壱\n\n二\n"
        map field' [r1, r2, r3, r4, r5] @?= [J.toJSON ("all" :: Text), J.toJSON ([] :: [Int]), J.toJSON [2 :: Int], J.toJSON [1 :: Int], J.toJSON [2 :: Int]]
        allowState books key
        writeIORef collected (Collected 3 (Just 101))
        _ <- next (Just (nameOf r5)) "壱\n\n二\n"
        _ <- next Nothing "壱\n\n二\n"
        readIORef states >>= (@?= [Just Nothing, Just (Just 1), Just (Just 2), Nothing, Nothing, Just Nothing, Just (Just 6)]) . reverse
        -- a project that is closed leaves no build to compare with
        r7 <- next Nothing "壱\n"
        forgetBook books key
        r8 <- next (Just (nameOf r7)) "壱\n"
        field' r8 @?= J.toJSON ("all" :: Text),
      testCase "root ADR 0896 I4: a stop of the set itself leaves the state" $ inFixture $ \dir -> do
        states <- newIORef []
        pages <- pagesOf <$> newIORef 0
        stop <- newIORef False
        books <- newBooks (pure Nothing) (BookSetter (\reuse ask -> modifyIORef' states (stateOf reuse :) >> readIORef stop >>= (\s -> if s then throwIO ThreadKilled else pages reuse ask)) 100)
        e <- either (const (assertFailure "the project is not read")) pure =<< evaluateProject Dev dir
        let next = setBook books (dir, 1) Nothing BookAsk {baRoot = dir, baPublication = Nothing, baFiles = diskFiles dir, baTexts = Map.empty, baEvaluated = e, baOutputDir = dir, baApprovedFonts = []}
        _ <- next >>= either (assertFailure . show) id
        writeIORef stop True
        r <- try next
        either (@?= ThreadKilled) (const (assertFailure "it was not stopped")) r
        writeIORef stop False
        _ <- next >>= either (assertFailure . show) id
        readIORef states >>= (@?= [Just Nothing, Just (Just 1), Just (Just 1)]) . reverse
    ]
  where
    head' = foldr const (error "no plan is left")

-- | What the function that sets the book does in turn.
data Plan = Goes | Waits | Fails | Asks

-- | Nothing from scratch, else the state given.
stateOf :: Reuse Int -> Maybe (Maybe Int)
stateOf = \case
  FromScratch -> Nothing
  Resident before -> Just before

{- | A function that sets a page for each paragraph of b.gm as the editor has
it, and leaves the number of its builds.
-}
pagesOf :: IORef Int -> Reuse Int -> BookAsk -> IO (Either [Text] (BookAnswer, Maybe Int))
pagesOf builds reuse ask = do
  n <- atomicModifyIORef' builds (\k -> (k + 1, k + 1))
  let text = Map.findWithDefault "" "b.gm" (baTexts ask)
      file = (baOutputDir ask </>)
  pure (Right (BookBuilt (BookFiles (file "book.pdf") (file "layout-map.json") (file "pages.json") (file "page-values.json")) "" (map TE.encodeUtf8 (T.splitOn "\n\n" (T.strip text))) [], stateAfter reuse n))

pagesSetter :: IO BookSetter
pagesSetter = (\builds -> BookSetter (pagesOf builds) maxBound) <$> newIORef 0

type Answer = Either (L.LSPErrorCodes L.|? L.ErrorCodes, Text) J.Value

type BookId = M.LspId (M.Method_CustomMethod "golem/bookPdf" :: M.Method M.ClientToServer M.Request)

-- | The next answer to a request for a book, past whatever else the server sends.
answered :: LT.Session (BookId, Answer)
answered = LT.satisfyMaybe (Just . answer) >>= maybe answered pure
  where
    answer :: M.FromServerMessage -> Maybe (BookId, Answer)
    answer = \case
      M.FromServerRsp (M.SMethod_CustomMethod _) (M.TResponseMessage _ (Just (M.IdInt n)) r) -> Just (M.IdInt n, codeOf r)
      M.FromServerRsp (M.SMethod_CustomMethod _) (M.TResponseMessage _ (Just (M.IdString n)) r) -> Just (M.IdString n, codeOf r)
      _ -> Nothing
    codeOf :: Either (M.TResponseError m) J.Value -> Answer
    codeOf = either (\(M.TResponseError code message _) -> Left (code, message)) Right

answerTo :: BookId -> LT.Session Answer
answerTo lid = answered >>= \(other, r) -> if other == lid then pure r else answerTo lid

-- | The pages changed and the name of the build of an answer with files.
built :: BookId -> LT.Session (J.Value, Text)
built lid =
  answerTo lid >>= \case
    Right r@(J.Object o) | KM.lookup "kind" o == Just "built", Just (J.String name) <- KM.lookup "revision" o -> pure (field' r, name)
    other -> liftIO (assertFailure (show other))

field' :: J.Value -> J.Value
field' = \case
  J.Object o -> fromMaybe J.Null (KM.lookup "changed" o)
  _ -> J.Null

method :: M.SMethod (M.Method_CustomMethod "golem/bookPdf" :: M.Method M.ClientToServer M.Request)
method = M.SMethod_CustomMethod (Proxy @"golem/bookPdf")

book :: FilePath -> Maybe Text -> LT.Session BookId
book dir since =
  LT.sendRequest method . J.object $
    [ "root" .= L.filePathToUri dir,
      "outputDir" .= T.pack (dir </> "out"),
      "approvedFonts" .= [J.object ["sha256" .= ("00" :: Text), "face" .= (0 :: Int)]]
    ]
      <> ["since" .= name | Just name <- [since]]

-- | A copy of the fixture project.
inFixture :: (FilePath -> IO a) -> IO a
inFixture act = withSystemTempDirectory "golem-lsp-book" $ \given -> do
  dir <- canonicalizePath given
  mapM_ (\f -> createDirectoryIfMissing True (takeDirectory (dir </> f)) >> copyFile ("test/fixtures/proj" </> f) (dir </> f)) ["manifest.toml", "style.toml", "a.gm", "b.gm", "common/values.gm"]
  act dir

session :: FilePath -> Maybe BookSetter -> LT.Session a -> IO a
session dir typesetter s = do
  (serverIn, clientOut) <- createPipe
  (clientIn, serverOut) <- createPipe
  void (forkIO (void (runGolemLspWithHandles (const (pure Nothing)) noTypesetters {tsBook = typesetter} serverIn serverOut)))
  r <- LT.runSessionWithHandles clientOut clientIn LT.defaultConfig LT.fullLatestClientCaps dir s
  hClose clientOut
  pure r
