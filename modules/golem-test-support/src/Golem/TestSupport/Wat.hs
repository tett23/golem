{- | Test plugins written in the text format of WebAssembly (wat), made
into the binary format by @wat2wasm@ of WABT, an external tool (root ADR
0495). The host has no converter of its own: golem-plugin loads only the
binary format.

The tests that convert wat are under 'needsWat2wasm'. Where wat2wasm is
not on the PATH, they are a SKIP and counted at the end of the suite; with
@GOLEM_REQUIRE_EXTERNAL_TOOLS=1@, which CI sets, they fail
("Golem.TestSupport.ExternalTool"). CI installs the version of WABT that
@.github/workflows/ci.yml@ pins.

The test suites of golem-plugin, golem-driver and golem-lsp use it.
-}
module Golem.TestSupport.Wat
  ( needsWat2wasm,
    watToWasm,
  )
where

import Control.Exception (bracket)
import Data.ByteString (ByteString)
import Data.ByteString qualified as BS
import Data.Text (Text)
import Data.Text qualified as T
import Data.Text.Encoding qualified as TE
import Golem.TestSupport.ExternalTool (needsTool)
import System.Directory (findExecutable, getTemporaryDirectory, removeFile)
import System.Exit (ExitCode (..))
import System.IO (hClose, openBinaryTempFile)
import System.Process (readProcessWithExitCode)
import Test.Tasty.Runners (TestTree)

-- | wat2wasm on the PATH.
locateWat2wasm :: IO (Maybe FilePath)
locateWat2wasm = findExecutable "wat2wasm"

{- | Every test of the tree runs where wat2wasm is on the PATH, and is a
SKIP (a failure where tools are required) where it is not.
-}
needsWat2wasm :: TestTree -> TestTree
needsWat2wasm t = needsTool "wat2wasm" locateWat2wasm (const t)

{- | The binary format of a module in the text format, by wat2wasm; the
message of wat2wasm where it rejects the text.
-}
watToWasm :: Text -> IO (Either Text ByteString)
watToWasm wat =
  locateWat2wasm >>= \case
    Nothing -> pure (Left "wat2wasm is not installed")
    Just tool -> do
      dir <- getTemporaryDirectory
      withTempFile dir "plugin.wat" $ \input ->
        withTempFile dir "plugin.wasm" $ \output -> do
          BS.writeFile input (TE.encodeUtf8 wat)
          (code, out, err) <- readProcessWithExitCode tool [input, "-o", output] ""
          case code of
            ExitSuccess -> Right <$> BS.readFile output
            ExitFailure n -> pure (Left (T.pack ("wat2wasm exited with " <> show n <> ": " <> out <> err)))
  where
    withTempFile dir name = bracket (openBinaryTempFile dir name >>= \(p, h) -> p <$ hClose h) removeFile
