{- | Some of the inputs of the fuzzing of golem import latex, kept for the
comparison of the conversion in its wasm module with that in the process
(root ADR 0883; scripts/ci/latex-fuzz.sh, golem-latex-import-limits).
-}
module KeptInput (keepInput) where

import Control.Monad (forM_)
import Data.ByteString (ByteString)
import Data.ByteString qualified as BS
import Data.Word (Word64)
import Numeric (showHex)
import System.Directory (createDirectoryIfMissing)
import System.Environment (lookupEnv)
import System.FilePath ((</>))

{- | Writes one in ten of the inputs, with the files that it reads, into a
folder of its own under LATEX_FUZZ_KEEP: main.tex is the input. Nothing
without the variable.
-}
keepInput :: [(FilePath, ByteString)] -> ByteString -> IO ()
keepInput files bytes =
  lookupEnv "LATEX_FUZZ_KEEP" >>= \case
    Just kept | hash `mod` 10 == 0 -> do
      let folder = kept </> showHex hash ""
      createDirectoryIfMissing True folder
      forM_ (("main.tex", bytes) : files) $ \(name, content) -> BS.writeFile (folder </> name) content
    _ -> pure ()
  where
    -- of this module alone
    hash = BS.foldl' (\h b -> (h + 2 * fromIntegral b) * 0x100000001B3 + fromIntegral b) 0xCBF29CE484222325 bytes :: Word64
