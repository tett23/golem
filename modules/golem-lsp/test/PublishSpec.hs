{-# LANGUAGE GADTs #-}

{- | What the server publishes after an edit, and that every edit is
evaluated (golem-lsp ADR 0005).
-}
module PublishSpec (publishTests) where

import Control.Concurrent (forkIO, threadDelay)
import Control.Monad (forM_, void)
import Control.Monad.IO.Class (liftIO)
import Data.List (nub, sort)
import Data.Maybe (mapMaybe)
import Data.Text (Text)
import Data.Text qualified as T
import Data.Text.IO qualified as TIO
import Golem.Lsp.Server (runGolemLspWithHandles)
import Language.LSP.Protocol.Message qualified as M
import Language.LSP.Protocol.Types qualified as L
import Language.LSP.Test qualified as LT
import Support (noTypesetters)
import System.Directory (canonicalizePath, copyFile, createDirectoryIfMissing)
import System.FilePath (makeRelative, takeDirectory, (</>))
import System.IO (hClose)
import System.IO.Temp (withSystemTempDirectory)
import System.Process (createPipe)
import Test.Tasty
import Test.Tasty.HUnit

fixture :: FilePath
fixture = "test/fixtures/proj"

-- | A copy of the fixture project.
withFixture :: (FilePath -> IO a) -> IO a
withFixture act = withSystemTempDirectory "golem-lsp-publish" $ \tmp0 -> do
  tmp <- canonicalizePath tmp0
  forM_ ["manifest.toml", "style.toml", "a.gm", "b.gm", "common/values.gm"] $ \f ->
    createDirectoryIfMissing True (takeDirectory (tmp </> f)) >> copyFile (fixture </> f) (tmp </> f)
  act tmp

-- | b.gm of the fixture.
bOriginal :: Text
bOriginal = "@label second\n# 次の章\n\n[ref-title intro]と[ref-page intro]を見る。\n"

session :: FilePath -> LT.Session a -> IO a
session dir s = do
  (serverIn, clientOut) <- createPipe
  (clientIn, serverOut) <- createPipe
  void (forkIO (void (runGolemLspWithHandles (const (pure Nothing)) noTypesetters serverIn serverOut)))
  r <- LT.runSessionWithHandles clientOut clientIn LT.defaultConfig LT.fullLatestClientCaps dir s
  hClose clientOut
  pure r

{- | Waits until the evaluations of the edits so far have finished, and
returns the diagnostics published meanwhile, as (file, codes), in order.
The pause is longer than the wait before evaluating; the response to a
request sent after it comes after everything published before it.
-}
settle :: FilePath -> L.TextDocumentIdentifier -> LT.Session [(FilePath, [Text])]
settle dir doc = do
  liftIO (threadDelay 1000000)
  lid <- LT.sendRequest M.SMethod_TextDocumentDocumentSymbol (L.DocumentSymbolParams Nothing Nothing doc)
  let go :: [(FilePath, [Text])] -> LT.Session [(FilePath, [Text])]
      go acc = do
        msg <- LT.anyMessage
        case msg of
          M.FromServerMess M.SMethod_TextDocumentPublishDiagnostics (M.TNotificationMessage _ _ (L.PublishDiagnosticsParams u _ ds)) ->
            go ((maybe "?" (makeRelative dir) (L.uriToFilePath u), mapMaybe codeOf ds) : acc)
          M.FromServerRsp M.SMethod_TextDocumentDocumentSymbol (M.TResponseMessage _ (Just i) _) | i == lid -> pure (reverse acc)
          _ -> go acc
  go []
  where
    codeOf (L.Diagnostic _ _ c _ _ _ _ _ _) = case c of
      Just (L.InR t) -> Just t
      _ -> Nothing

change :: L.TextDocumentIdentifier -> Text -> LT.Session ()
change doc t = LT.changeDoc doc [L.TextDocumentContentChangeEvent (L.InR (L.TextDocumentContentChangeWholeDocument t))]

publishedFor :: L.TextDocumentIdentifier -> LT.Session [L.Diagnostic]
publishedFor doc@(L.TextDocumentIdentifier expected) =
  LT.anyMessage >>= \case
    M.FromServerMess M.SMethod_TextDocumentPublishDiagnostics (M.TNotificationMessage _ _ (L.PublishDiagnosticsParams uri _ ds))
      | uri == expected -> pure ds
    _ -> publishedFor doc

-- | The codes last published for a file.
lastFor :: FilePath -> [(FilePath, [Text])] -> Maybe [Text]
lastFor p xs = case [cs | (q, cs) <- reverse xs, q == p] of
  (cs : _) -> Just cs
  [] -> Nothing

publishTests :: TestTree
publishTests =
  testGroup
    "publishing and evaluation order (golem-lsp ADR 0005)"
    [ testCase "root ADR 0565 A1: LSP publishes the two missing positions in declaration order" $ withFixture $ \dir -> do
        TIO.writeFile (dir </> "arity.emet") "@inline\npub combine :: Nat -> Nat -> Inlines\ncombine a b = inline::text (String.fromNat (a + b))\n"
        diagnostics <- session dir $ do
          doc <- LT.openDoc "b.gm" "golem"
          _ <- settle dir doc
          change doc "@import arity.emet * as arity\n\n[arity.combine]\n"
          publishedFor doc
        let missing = [message | L.Diagnostic _ _ (Just (L.InR "G02120")) _ _ message _ _ _ <- diagnostics]
        length missing @?= 2
        zipWith T.isSuffixOf ["1 番目の位置引数がありません", "2 番目の位置引数がありません"] missing @?= [True, True],
      testCase "root ADR 0567 I1, I2: LSP publishes the dedicated diagnostic and distinct source and spread ranges" $ withFixture $ \dir -> do
        let spread = "**[{wrong: 2, extra: 3}]"
            line = "[kenten wrong=1 " <> spread <> ": x]\n"
            prefix = "@manifest title=x\n\n"
        diagnostics <- session dir $ do
          doc <- LT.openDoc "b.gm" "golem"
          _ <- settle dir doc
          change doc (prefix <> bOriginal <> "\n" <> line)
          publishedFor doc
        let lineNumber = fromIntegral (length (T.lines (prefix <> bOriginal)) + 1)
            range a b = L.Range (L.Position lineNumber a) (L.Position lineNumber b)
            spreadRange = range 16 (16 + fromIntegral (T.length spread))
            unknowns = [location | L.Diagnostic location _ (Just (L.InR "G02339")) _ _ _ _ _ _ <- diagnostics]
        sort unknowns @?= [range 8 13, spreadRange, spreadRange]
        let setting = [location | L.Diagnostic location _ (Just (L.InR "G02164")) _ _ _ _ _ _ <- diagnostics]
        setting @?= [L.Range (L.Position 0 10) (L.Position 0 17)]
        let codes = [code | L.Diagnostic _ _ (Just (L.InR code)) _ _ _ _ _ _ <- diagnostics]
        assertBool "G02077 is limited to known keys" ("G02077" `notElem` codes),
      testCase "an edit that changes no other file's diagnostics is published for that file alone" $ withFixture $ \dir -> do
        published <- session dir $ do
          a <- LT.openDoc "a.gm" "golem"
          b <- LT.openDoc "b.gm" "golem"
          _ <- settle dir a
          change b (bOriginal <> "\n本文を足す。\n")
          settle dir b
        nub (map fst published) @?= ["b.gm"],
      testCase "an edit of another file within the wait does not drop the first edit" $ withFixture $ \dir -> do
        published <- session dir $ do
          a <- LT.openDoc "a.gm" "golem"
          b <- LT.openDoc "b.gm" "golem"
          _ <- settle dir a
          aText <- LT.documentContents a
          change b (bOriginal <> "\n[ref-page no-such-label]を見る。\n")
          change a (aText <> "\n本文を足す。\n")
          settle dir a
        fmap (elem "G04003") (lastFor "b.gm" published) @?= Just True
        sort (nub (map fst published)) @?= ["a.gm", "b.gm"],
      testCase "a fixed error clears the file's diagnostics" $ withFixture $ \dir -> do
        published <- session dir $ do
          b <- LT.openDoc "b.gm" "golem"
          _ <- settle dir b
          change b (bOriginal <> "\n[ref-page no-such-label]を見る。\n")
          broken <- settle dir b
          change b bOriginal
          fixed <- settle dir b
          pure (broken, fixed)
        fmap (elem "G04003") (lastFor "b.gm" (fst published)) @?= Just True
        lastFor "b.gm" (snd published) @?= Just []
    ]
