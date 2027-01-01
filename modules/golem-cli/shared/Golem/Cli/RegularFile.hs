{-# LANGUAGE CPP #-}

-- | Files that can be read to their end (root ADR 0835).
module Golem.Cli.RegularFile
  ( isRegular,
  )
where

import System.Directory (doesFileExist)
#if !defined(mingw32_HOST_OS)
import System.Posix.Files (getFileStatus, isRegularFile)
#endif

-- | Whether a path is a file that can be read to its end, through a link too.
isRegular :: FilePath -> IO Bool
#if defined(mingw32_HOST_OS)
isRegular = doesFileExist
#else
isRegular path = do
  exists <- doesFileExist path
  if exists then isRegularFile <$> getFileStatus path else pure False
#endif
