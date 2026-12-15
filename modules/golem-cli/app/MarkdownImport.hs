{-# LANGUAGE CPP #-}

-- | The command @golem import markdown@ of root ADR 0607.
module MarkdownImport (run) where

import Control.Exception (bracket, finally)
import Data.ByteString qualified as BS
import Data.Map.Strict qualified as Map
import Data.Text.Encoding qualified as TE
import Golem.Markdown.Import (importMarkdown)
import Golem.Syntax.Diagnostic (Diagnostic, hasErrors)
import Golem.Syntax.Position (mkLineIndex)
import Golem.Syntax.Render (SourceInfo (..))
import Golem.Syntax.Span (FileId (..))
#if defined(mingw32_HOST_OS)
import Control.Monad (when)
import System.Directory (doesPathExist, removeFile, renameFile)
import System.Exit (ExitCode (..))
import System.FilePath (takeDirectory)
import System.IO (hClose, hPrint, openBinaryTempFile, stderr)
import System.IO.Error (alreadyExistsErrorType, mkIOError, tryIOError)
#else
import System.Directory (removeFile)
import System.Exit (ExitCode (..))
import System.FilePath (takeDirectory)
import System.IO (hClose, hPrint, openBinaryTempFile, stderr)
import System.IO.Error (tryIOError)
import System.Posix.Files (createLink)
#endif

{- | Converts the Markdown of the input into a Golem source at the output,
@-@ being the standard input or output. The diagnostics go to the standard
error in the human format before the output is written; an error writes
nothing and exits with 1, as does an output that already exists.
-}
run :: (Map.Map FileId SourceInfo -> [Diagnostic] -> IO ()) -> FilePath -> FilePath -> IO ExitCode
run putHuman input output = do
  result <- tryIOError $ do
    bytes <- if input == "-" then BS.getContents else BS.readFile input
    let fid = FileId 0
        (source, ds) = importMarkdown fid bytes
        sources = Map.singleton fid (SourceInfo input (mkLineIndex (TE.decodeUtf8Lenient bytes)))
    putHuman sources ds
    case source of
      Just out | not (hasErrors ds) -> write (TE.encodeUtf8 out) >> pure ExitSuccess
      _ -> pure (ExitFailure 1)
  case result of
    Left problem -> hPrint stderr problem >> pure (ExitFailure 1)
    Right code -> pure code
  where
    write bytes
      | output == "-" = BS.putStr bytes
      | otherwise = writeNew output bytes

{- | Link only the fully written file into place. An occupied path makes
createLink fail, so an existing file is never overwritten.
-}
writeNew :: FilePath -> BS.ByteString -> IO ()
#if defined(mingw32_HOST_OS)
writeNew output bytes = do
  exists <- doesPathExist output
  when exists $
    ioError (mkIOError alreadyExistsErrorType "writeNew" Nothing (Just output))
  bracket
    (openBinaryTempFile (takeDirectory output) ".golem-markdown")
    (\(temp, handle) -> hClose handle `finally` tryIOError (removeFile temp))
    (\(temp, handle) -> BS.hPut handle bytes >> hClose handle >> renameFile temp output)
#else
writeNew output bytes =
  bracket
    (openBinaryTempFile (takeDirectory output) ".golem-markdown")
    (\(temp, handle) -> hClose handle `finally` removeFile temp)
    (\(temp, handle) -> BS.hPut handle bytes >> hClose handle >> createLink temp output)
#endif
