{-# LANGUAGE DataKinds #-}
{-# LANGUAGE GADTs #-}

-- | Relay of tett23/emet inlay type hints in golem-lsp (root ADR 0753).
module InlayHintSpec (inlayHintTests) where

import Control.Concurrent (forkIO)
import Control.Monad (forM_, void)
import Control.Monad.IO.Class (liftIO)
import Data.Aeson qualified as J
import Data.Aeson.KeyMap qualified as KM
import Data.Maybe (fromMaybe)
import Data.Text (Text)
import Data.Text qualified as T
import Data.Text.IO qualified as TIO
import Golem.Lsp.Server (runGolemLspWithHandles)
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

fixture :: FilePath
fixture = "test/fixtures/proj"

withProject :: (FilePath -> IO a) -> IO a
withProject act = withSystemTempDirectory "golem-lsp-inlay" $ \tmp0 -> do
  tmp <- canonicalizePath tmp0
  forM_ ["manifest.toml", "style.toml", "a.gm", "b.gm", "common/values.gm"] $ \f ->
    createDirectoryIfMissing True (takeDirectory (tmp </> f)) >> copyFile (fixture </> f) (tmp </> f)
  TIO.writeFile
    (tmp </> "helper.emet")
    ( T.unlines
        [ "pub greet :: String -> String",
          "greet s = y",
          "  where {",
          "    y = s",
          "  }"
        ]
    )
  act tmp

withEncodings :: [L.PositionEncodingKind] -> L.ClientCapabilities -> L.ClientCapabilities
withEncodings encs (L.ClientCapabilities w t n win gen ex) =
  let L.GeneralClientCapabilities st re md _ = fromMaybe (L.GeneralClientCapabilities Nothing Nothing Nothing Nothing) gen
   in L.ClientCapabilities w t n win (Just (L.GeneralClientCapabilities st re md (Just encs))) ex

sessionWith :: [L.PositionEncodingKind] -> FilePath -> LT.Session a -> IO a
sessionWith encs dir s = do
  (serverIn, clientOut) <- createPipe
  (clientIn, serverOut) <- createPipe
  void (forkIO (void (runGolemLspWithHandles (const (pure Nothing)) noTypesetters serverIn serverOut)))
  r <- LT.runSessionWithHandles clientOut clientIn LT.defaultConfig (withEncodings encs LT.fullLatestClientCaps) dir s
  hClose clientOut
  pure r

requestInlayHints :: L.TextDocumentIdentifier -> L.Range -> LT.Session [L.InlayHint]
requestInlayHints doc rng = do
  rsp <- LT.request M.SMethod_TextDocumentInlayHint (L.InlayHintParams Nothing doc rng)
  case rsp of
    M.TResponseMessage _ _ (Right (L.InL hints)) -> pure hints
    other -> liftIO (assertFailure ("unexpected inlayHint response: " <> show other)) >> pure []

hintLabel :: L.InlayHint -> Text
hintLabel (L.InlayHint _ (L.InL lbl) _ _ _ _ _ _) = lbl
hintLabel _ = ""

hintPos :: L.InlayHint -> (L.UInt, L.UInt)
hintPos (L.InlayHint (L.Position l c) _ _ _ _ _ _ _) = (l, c)

hintKind :: L.InlayHint -> Maybe L.InlayHintKind
hintKind (L.InlayHint _ _ k _ _ _ _ _) = k

hintExtras :: L.InlayHint -> (Maybe [L.TextEdit], Maybe Bool, Maybe Bool)
hintExtras (L.InlayHint _ _ _ te _ pl pr _) = (te, pl, pr)

hasInlayHintProvider :: M.TResponseMessage M.Method_Initialize -> Bool
hasInlayHintProvider (M.TResponseMessage _ _ (Right (L.InitializeResult caps _))) =
  case J.toJSON caps of
    J.Object obj -> case KM.lookup "inlayHintProvider" obj of
      Just (J.Bool True) -> True
      Just (J.Object _) -> True
      _ -> False
    _ -> False
hasInlayHintProvider _ = False

inlayHintTests :: TestTree
inlayHintTests =
  testGroup
    "inlay hints (root ADR 0753)"
    [ testCase "root_adr0753_i1_i2_i3_lsp_inlay_hint_relay" $
        withProject $ \dir ->
          sessionWith [L.PositionEncodingKind_UTF16] dir $ do
            initResp <- LT.initializeResponse
            liftIO $ assertBool "initialize capabilities must announce inlayHintProvider" (hasInlayHintProvider initResp)

            emetDoc <- LT.openDoc "helper.emet" "emet"
            let fullRng = L.Range (L.Position 0 0) (L.Position 999 0)
            hints <- requestInlayHints emetDoc fullRng
            liftIO $ do
              assertBool ("expected inlay hint for .emet, got: " <> show hints) (not (null hints))
              assertBool
                ("expected type hint for `y` at (3, 5), got: " <> show hints)
                (any (\h -> hintPos h == (3, 5) && "String" `T.isInfixOf` hintLabel h && hintKind h == Just L.InlayHintKind_Type) hints)
              assertBool
                ("expected no extra textEdits/paddingLeft/paddingRight, got: " <> show hints)
                (all (\h -> hintExtras h == (Nothing, Nothing, Nothing)) hints)
              assertBool
                ("expected no prelude hints beyond line 4, got: " <> show hints)
                (all (\h -> fst (hintPos h) <= 4) hints)

            -- Restricting the requested range to line 0 excludes hints on line 3.
            line0Hints <- requestInlayHints emetDoc (L.Range (L.Position 0 0) (L.Position 0 29))
            liftIO $
              assertBool
                ("expected no hints on line >= 1, got: " <> show line0Hints)
                (all (\h -> fst (hintPos h) == 0) line0Hints)

            -- Unsaved change in VFS is reflected immediately.
            let changedSrc =
                  T.unlines
                    [ "pub greet :: Int -> Int",
                      "greet n = z",
                      "  where {",
                      "    z = n",
                      "  }"
                    ]
            LT.changeDoc emetDoc [L.TextDocumentContentChangeEvent (L.InR (L.TextDocumentContentChangeWholeDocument changedSrc))]
            changedHints <- requestInlayHints emetDoc fullRng
            liftIO $
              assertBool
                ("expected updated hint for `z` with Int at (3, 5), got: " <> show changedHints)
                (any (\h -> hintPos h == (3, 5) && "Int" `T.isInfixOf` hintLabel h) changedHints)

            -- Empty .emet file returns [].
            LT.changeDoc emetDoc [L.TextDocumentContentChangeEvent (L.InR (L.TextDocumentContentChangeWholeDocument ""))]
            emptyHints <- requestInlayHints emetDoc fullRng
            liftIO $ emptyHints @?= []

            -- Syntax error returns [] and server stays responsive.
            LT.changeDoc emetDoc [L.TextDocumentContentChangeEvent (L.InR (L.TextDocumentContentChangeWholeDocument "pub broken :: Int ->\nbroken = ("))]
            errHints <- requestInlayHints emetDoc fullRng
            liftIO $ errHints @?= []

            -- Restore valid content to prove server survived error input (I4).
            LT.changeDoc emetDoc [L.TextDocumentContentChangeEvent (L.InR (L.TextDocumentContentChangeWholeDocument changedSrc))]
            recoveredHints <- requestInlayHints emetDoc fullRng
            liftIO $ assertBool "expected hints after recovering from syntax error" (not (null recoveredHints))

            -- Non-.emet files and unregistered URI return [] (I3).
            gmDoc <- LT.openDoc "a.gm" "golem"
            styleDoc <- LT.openDoc "style.toml" "toml"
            manifestDoc <- LT.openDoc "manifest.toml" "toml"
            let missingDoc = L.TextDocumentIdentifier (L.filePathToUri (dir </> "unregistered.emet"))
            gmHints <- requestInlayHints gmDoc fullRng
            styleHints <- requestInlayHints styleDoc fullRng
            manifestHints <- requestInlayHints manifestDoc fullRng
            missingHints <- requestInlayHints missingDoc fullRng
            liftIO $ do
              gmHints @?= []
              styleHints @?= []
              manifestHints @?= []
              missingHints @?= [],
      testCase "root_adr0753_i5_lsp_inlay_hint_encoding" $
        withProject $ \dir -> do
          let src =
                T.unlines
                  [ "pub pick :: String -> String",
                    "pick s = case (\"日本語\", s) of { (\"日本語\", x) -> x }"
                  ]
              -- Line 1: `pick s = case ("日本語", s) of { ("日本語", x) -> x }`
              -- UTF-16 column right after `x`: 39
              -- UTF-8 column right after `x`: 51 (each Japanese char adds 2 bytes over UTF-16)
              fullRng = L.Range (L.Position 0 0) (L.Position 10 0)
          utf16Hints <- sessionWith [L.PositionEncodingKind_UTF16] dir $ do
            _ <- LT.initializeResponse
            doc <- LT.openDoc "helper.emet" "emet"
            LT.changeDoc doc [L.TextDocumentContentChangeEvent (L.InR (L.TextDocumentContentChangeWholeDocument src))]
            requestInlayHints doc fullRng
          assertBool
            ("expected UTF-16 hint at (1, 39), got: " <> show utf16Hints)
            (any (\h -> hintPos h == (1, 39) && "String" `T.isInfixOf` hintLabel h) utf16Hints)

          utf8Hints <- sessionWith [L.PositionEncodingKind_UTF8, L.PositionEncodingKind_UTF16] dir $ do
            _ <- LT.initializeResponse
            doc <- LT.openDoc "helper.emet" "emet"
            LT.changeDoc doc [L.TextDocumentContentChangeEvent (L.InR (L.TextDocumentContentChangeWholeDocument src))]
            requestInlayHints doc fullRng
          assertBool
            ("expected UTF-8 hint at (1, 51), got: " <> show utf8Hints)
            (any (\h -> hintPos h == (1, 51) && "String" `T.isInfixOf` hintLabel h) utf8Hints)

          -- Range query in UTF-8 ending right at column 51 includes the hint; ending at 50 excludes it.
          (inRng, outRng) <- sessionWith [L.PositionEncodingKind_UTF8, L.PositionEncodingKind_UTF16] dir $ do
            _ <- LT.initializeResponse
            doc <- LT.openDoc "helper.emet" "emet"
            LT.changeDoc doc [L.TextDocumentContentChangeEvent (L.InR (L.TextDocumentContentChangeWholeDocument src))]
            inside <- requestInlayHints doc (L.Range (L.Position 1 0) (L.Position 1 51))
            outside <- requestInlayHints doc (L.Range (L.Position 1 0) (L.Position 1 50))
            pure (inside, outside)
          assertBool ("expected UTF-8 range (1,0)-(1,51) to include hint, got: " <> show inRng) (any (\h -> hintPos h == (1, 51)) inRng)
          assertBool ("expected UTF-8 range (1,0)-(1,50) to exclude hint, got: " <> show outRng) (null outRng)
    ]
