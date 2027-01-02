{-# LANGUAGE DataKinds #-}
{-# LANGUAGE DisambiguateRecordFields #-}
{-# LANGUAGE GADTs #-}
{-# LANGUAGE TypeApplications #-}

{- | golem/sheetPdf (root ADR 0830) with a function in place of the one that
sets a sheet, whose end the test decides. What the PDF holds is tested in
golem-cli, with the function of the product.
-}
module SheetPdfSpec (sheetPdfTests, Answer, SheetId, answered, answerTo, sheet, inFixture, sessionWith, setter) where

import Control.Concurrent (forkIO, threadDelay)
import Control.Concurrent.MVar
import Control.Exception (finally)
import Control.Monad (replicateM, void)
import Control.Monad.IO.Class (liftIO)
import Data.Aeson ((.=))
import Data.Aeson qualified as J
import Data.IORef (atomicModifyIORef', newIORef, readIORef)
import Data.Map.Strict qualified as Map
import Data.Proxy (Proxy (..))
import Data.Set qualified as Set
import Data.Text (Text)
import Data.Text qualified as T
import Golem.Lsp.Server (Typesetters (..), runGolemLspWithHandles)
import Golem.Lsp.SheetPdf (SheetAnswer (..), SheetAsk (..), SheetSetter (..), SheetTypesetter)
import Language.LSP.Protocol.Message qualified as M
import Language.LSP.Protocol.Types qualified as L
import Language.LSP.Test qualified as LT
import Support (noTypesetters)
import System.Directory (canonicalizePath, copyFile, createDirectoryIfMissing)
import System.FilePath (takeDirectory, (</>))
import System.IO (hClose)
import System.IO.Temp (withSystemTempDirectory)
import System.Process (createPipe)
import Test.Tasty
import Test.Tasty.HUnit

sheetPdfTests :: TestTree
sheetPdfTests =
  testGroup
    "golem/sheetPdf (root ADR 0830)"
    [ testCase "root ADR 0830 I6: completion and the diagnostics of an edit arrive while a sheet is being set" $ inFixture $ \dir -> do
        started <- newEmptyMVar
        release <- newEmptyMVar
        session dir (Just (setter (\_ -> putMVar started () >> takeMVar release >> pure (Right "done")))) $ do
          doc <- LT.openDoc "b.gm" "golem"
          _ <- LT.waitForDiagnostics
          lid <- sheet dir "b.gm"
          liftIO (takeMVar started)
          _ <- LT.getCompletions doc (L.Position 0 0)
          LT.changeDoc doc [L.TextDocumentContentChangeEvent (L.InR (L.TextDocumentContentChangeWholeDocument "[ref-page nowhere]\n"))]
          ds <- LT.waitForDiagnostics
          liftIO (assertBool "diagnostics of the edit" (not (null ds)))
          liftIO (putMVar release ())
          r <- answerTo lid
          liftIO (r @?= Right "done"),
      testCase "root ADR 0830 I4: the sheet before is stopped and has ended when the next one starts, however many are asked for" $ inFixture $ \dir -> do
        running <- newIORef (0 :: Int, 0 :: Int)
        entered <- newEmptyMVar
        release <- newEmptyMVar
        let count n = atomicModifyIORef' running (\(now, most) -> ((now + n, max most (now + n)), ()))
            typesetter ask
              -- a job that takes a while to end after it is stopped
              | saSheet ask == "a.gm" = (count 1 >> tryPutMVar entered () >> takeMVar release >> pure (Right "a")) `finally` (threadDelay 100000 >> count (-1))
              | otherwise = count 1 >> count (-1) >> pure (Right "b")
        session dir (Just (setter typesetter)) $ do
          first <- sheet dir "a.gm"
          liftIO (takeMVar entered)
          second <- sheet dir "a.gm"
          third <- sheet dir "a.gm"
          final <- sheet dir "b.gm"
          -- the order of the answers is that of the ends of the jobs
          rs <- Map.fromList <$> replicateM 4 answered
          liftIO (rs @?= Map.fromList ((final, Right "b") : [(lid, Left (L.InL L.LSPErrorCodes_RequestCancelled)) | lid <- [first, second, third]]))
        readIORef running >>= (@?= 1) . snd,
      testCase "root ADR 0830: a client can cancel the request, and the job ends" $ inFixture $ \dir -> do
        started <- newEmptyMVar
        never <- newEmptyMVar
        ended <- newEmptyMVar
        session dir (Just (setter (\_ -> (putMVar started () >> takeMVar never) `finally` putMVar ended ()))) $ do
          lid <- sheet dir "b.gm"
          liftIO (takeMVar started)
          LT.sendNotification M.SMethod_CancelRequest (L.CancelParams (case lid of M.IdInt n -> L.InL n; M.IdString s -> L.InR s))
          r <- answerTo lid
          liftIO (r @?= Left (L.InL L.LSPErrorCodes_RequestCancelled))
          -- while the server still runs
          liftIO (takeMVar ended),
      testCase "root ADR 0830: the changes of the editor still waiting are evaluated first and handed over" $ inFixture $ \dir -> do
        let typesetter given = setter (\ask -> pure (Right (J.toJSON (Map.lookup "b.gm" (saTexts ask), saSheet ask, given, saApprovedFonts ask)))) given
        session dir (Just typesetter) $ do
          doc <- LT.openDoc "b.gm" "golem"
          LT.changeDoc doc [L.TextDocumentContentChangeEvent (L.InR (L.TextDocumentContentChangeWholeDocument "変えた本文\n"))]
          r <- sheet dir "b.gm" >>= answerTo
          liftIO (r @?= Right (J.toJSON (Just ("変えた本文\n" :: Text), "b.gm" :: Text, Nothing :: Maybe Text, [("00" :: Text, 0 :: Int)]))),
      testCase "root ADR 0830: a server without the function, and a folder that is not absolute, are refused" $ inFixture $ \dir -> do
        session dir Nothing $ do
          r <- sheet dir "b.gm" >>= answerTo
          liftIO (r @?= Left (L.InR L.ErrorCodes_MethodNotFound))
        session dir (Just (setter (\_ -> pure (Right "done")))) $ do
          lid <- LT.sendRequest method (J.object ["textDocument" .= J.object ["uri" .= L.filePathToUri (dir </> "b.gm")], "outputDir" .= ("out" :: Text), "approvedFonts" .= ([] :: [J.Value])])
          r <- answerTo lid
          liftIO (r @?= Left (L.InR L.ErrorCodes_InvalidParams)),
      testCase "root ADR 0877 A2, I1: with one of two sheets set, a filter of the other is no error, and a file that is not there is one at its element of manifest.toml" $ inFixture $ \dir -> do
        manifest <- readFile (dir </> "manifest.toml")
        length manifest `seq` writeFile (dir </> "manifest.toml") (manifest <> "\n[[filters]]\nfunction = \"f.emet\"\nfilter = \"same\"\nfiles = [\"a.gm\", \"none.gm\"]\n")
        writeFile (dir </> "f.emet") "@filter(\"same\")\npub same :: Blocks -> Blocks\nsame bs = bs\n"
        let line = fromIntegral (length (lines manifest) + 4)
            column = fromIntegral (length ("files = [\"a.gm\", " :: String))
        session dir (Just (setter (const (pure (Right "done"))))) $ do
          _ <- LT.openDoc "b.gm" "golem"
          _ <- sheet dir "b.gm" >>= answerTo
          ds <- LT.getCurrentDiagnostics (L.TextDocumentIdentifier (L.filePathToUri (dir </> "manifest.toml")))
          liftIO ([(code, message, start) | L.Diagnostic {L._severity = Just L.DiagnosticSeverity_Error, L._code = code, L._message = message, L._range = L.Range start _} <- ds] @?= [(Just (L.InR "G03002"), "ファイルがありません: none.gm", L.Position line column)])
    ]

type Answer = Either (L.LSPErrorCodes L.|? L.ErrorCodes) J.Value

type SheetId = M.LspId (M.Method_CustomMethod "golem/sheetPdf" :: M.Method M.ClientToServer M.Request)

-- | The next answer to a request for a sheet, past whatever else the server sends.
answered :: LT.Session (SheetId, Answer)
answered = LT.satisfyMaybe (Just . answer) >>= maybe answered pure
  where
    answer :: M.FromServerMessage -> Maybe (SheetId, Answer)
    answer = \case
      M.FromServerRsp (M.SMethod_CustomMethod _) (M.TResponseMessage _ (Just (M.IdInt n)) r) -> Just (M.IdInt n, codeOf r)
      M.FromServerRsp (M.SMethod_CustomMethod _) (M.TResponseMessage _ (Just (M.IdString n)) r) -> Just (M.IdString n, codeOf r)
      _ -> Nothing
    codeOf :: Either (M.TResponseError m) J.Value -> Answer
    codeOf = either (\(M.TResponseError code _ _) -> Left code) Right

answerTo :: SheetId -> LT.Session Answer
answerTo lid = answered >>= \(other, r) -> if other == lid then pure r else answerTo lid

method :: M.SMethod (M.Method_CustomMethod "golem/sheetPdf" :: M.Method M.ClientToServer M.Request)
method = M.SMethod_CustomMethod (Proxy @"golem/sheetPdf")

sheet :: FilePath -> FilePath -> LT.Session SheetId
sheet dir path =
  LT.sendRequest method $
    J.object
      [ "textDocument" .= J.object ["uri" .= L.filePathToUri (dir </> path)],
        "outputDir" .= T.pack (dir </> "out"),
        "approvedFonts" .= [J.object ["sha256" .= ("00" :: Text), "face" .= (0 :: Int)]]
      ]

-- | A copy of the fixture project.
inFixture :: (FilePath -> IO a) -> IO a
inFixture act = withSystemTempDirectory "golem-lsp-sheet" $ \given -> do
  dir <- canonicalizePath given
  mapM_ (\f -> createDirectoryIfMissing True (takeDirectory (dir </> f)) >> copyFile ("test/fixtures/proj" </> f) (dir </> f)) ["manifest.toml", "style.toml", "a.gm", "b.gm", "common/values.gm"]
  act dir

-- | A function that sets a sheet, which takes no other sheet with it and has no numbers recorded.
setter :: (SheetAsk -> IO (Either [Text] J.Value)) -> SheetTypesetter
setter set _ = pure (SheetSetter (const Set.singleton) (const Nothing) (fmap (fmap (SheetAnswer True)) . set))

session :: FilePath -> Maybe SheetTypesetter -> LT.Session a -> IO a
session = sessionWith LT.fullLatestClientCaps

sessionWith :: L.ClientCapabilities -> FilePath -> Maybe SheetTypesetter -> LT.Session a -> IO a
sessionWith caps dir typesetter s = do
  (serverIn, clientOut) <- createPipe
  (clientIn, serverOut) <- createPipe
  void (forkIO (void (runGolemLspWithHandles (const (pure Nothing)) noTypesetters {tsSheet = typesetter} serverIn serverOut)))
  r <- LT.runSessionWithHandles clientOut clientIn LT.defaultConfig caps dir s
  hClose clientOut
  pure r
