{-# LANGUAGE CPP #-}

module Golem.Cli.NewFile (writeNew) where

import Control.Exception (bracket, finally)
import Data.ByteString qualified as BS
import System.Directory (removeFile)
import System.FilePath (takeDirectory)
import System.IO (hClose, openBinaryTempFile)
#if defined(mingw32_HOST_OS)
-- CreateHardLinkW, which also fails when the destination exists (root ADR 0668)
import System.Win32.HardLink (createHardLink)
#else
import System.Posix.Files (createLink)
#endif

{- | Publish only a complete file. Linking fails if the destination is
occupied, including when another importer finishes during this one.
-}
writeNew :: FilePath -> BS.ByteString -> IO ()
writeNew output bytes =
  bracket
    (openBinaryTempFile (takeDirectory output) ".golem-import")
    (\(temp, handle) -> hClose handle `finally` removeFile temp)
    (\(temp, handle) -> BS.hPut handle bytes >> hClose handle >> link temp output)

link :: FilePath -> FilePath -> IO ()
#if defined(mingw32_HOST_OS)
link = createHardLink
#else
link = createLink
#endif
