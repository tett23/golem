{-# LANGUAGE CPP #-}

-- | The commands @golem import markdown@, @latex@, and @tikz@ (root ADR 0607, 0666).
module MarkdownImport (run) where

import Control.Exception (bracket, finally)
import Control.Monad (when)
import Data.Aeson qualified as J
import Data.ByteString (ByteString)
import Data.ByteString qualified as BS
import Data.List (isPrefixOf)
import Data.Map.Strict qualified as Map
import Data.Maybe (isJust)
import Data.Text (Text)
import Data.Text qualified as T
import Data.Text.Encoding qualified as TE
import Data.Text.IO qualified as TIO
import Golem.Markdown.Convert (Dialect (..), LatexFile (..), LatexImport (..), MarkdownDialect (..), conversionSummary, importLatex, importManuscript, largestFile)
import Golem.Syntax.Diagnostic (Diagnostic, Severity (..), diagnostic, hasErrors)
import Golem.Syntax.Position (mkLineIndex)
import Golem.Syntax.Render (SourceInfo (..))
import Golem.Syntax.Span (FileId (..), mkSpan)
#if defined(mingw32_HOST_OS)
import System.Directory (canonicalizePath, doesFileExist, doesPathExist, removeFile, renameFile)
import System.Exit (ExitCode (..))
import System.FilePath (isAbsolute, splitDirectories, takeDirectory, takeFileName, (</>))
import System.IO (IOMode (ReadMode), hClose, hPrint, openBinaryTempFile, stderr, withBinaryFile)
import System.IO.Error (alreadyExistsErrorType, mkIOError, tryIOError)
#else
import System.Directory (canonicalizePath, doesFileExist, removeFile)
import System.Exit (ExitCode (..))
import System.FilePath (isAbsolute, splitDirectories, takeDirectory, takeFileName, (</>))
import System.IO (IOMode (ReadMode), hClose, hPrint, openBinaryTempFile, stderr, withBinaryFile)
import System.IO.Error (tryIOError)
import System.Posix.Files (createLink, getFileStatus, isRegularFile)
#endif

{- | Converts the manuscript of the input into a Golem source at the output,
@-@ being the standard input or output. The diagnostics go to the standard
error in the human format before the output is written; an error writes
nothing and exits with 1, as does an output that already exists.
-}
run ::
  (Map.Map FileId SourceInfo -> [Diagnostic] -> IO ()) ->
  Dialect ->
  FilePath ->
  FilePath ->
  Maybe FilePath ->
  IO ExitCode
run putHuman dialect input output mFigureAlt = do
  result <- tryIOError $ do
    altsResult <- traverse readFigureAlts mFigureAlt
    case altsResult of
      Just (Left (altFile, altBytes, altMsg)) -> do
        let fid = FileId 0
            sources = Map.singleton fid (SourceInfo altFile (mkLineIndex (TE.decodeUtf8Lenient altBytes)))
        putHuman sources [diagnostic "G10001" Error (mkSpan fid 0 0) altMsg]
        pure (ExitFailure 1)
      _ -> do
        let figureAlts = case altsResult of
              Just (Right xs) -> xs
              _ -> []
        bytes <- if input == "-" then BS.getContents else BS.readFile input
        let fid = FileId 0
            info path content = SourceInfo path (mkLineIndex (TE.decodeUtf8Lenient content))
        (source, warnings, ds, others) <- case dialect of
          Latex -> do
            result <- importLatex reader figureAlts shownInput fid bytes
            pure (liSource result, liWarnings result, liDiagnostics result, drop 1 (liFiles result))
          _ -> let (source, warnings, ds) = importManuscript dialect figureAlts shownInput fid bytes in pure (source, warnings, ds, [])
        let sources = Map.fromList ((fid, info input bytes) : [(FileId n, info (T.unpack path) content) | (n, (path, content)) <- zip [1 ..] others])
        putHuman sources ds
        -- the last line of a conversion counts what is left to do (root ADR 0834); GFM leaves nothing unconverted
        when (isJust source && dialect /= Markdown Gfm) (TIO.hPutStrLn stderr (conversionSummary warnings))
        case source of
          Just out | not (hasErrors ds) -> write out >> pure ExitSuccess
          _ -> pure (ExitFailure 1)
  case result of
    Left problem -> hPrint stderr problem >> pure (ExitFailure 1)
    Right code -> pure code
  where
    -- the marks say where they were by the path given, without the folders of this computer
    shownInput = T.pack (if isAbsolute input then takeFileName input else input)
    -- the standard input has no folder
    reader path
      | input == "-" = pure LatexFileMissing
      | otherwise = readBeside (takeDirectory input) path
    write bytes
      | output == "-" = BS.putStr bytes
      | otherwise = writeNew output bytes

{- | A file under the folder of the input (root ADR 0835 I3). A link that leads
out of the folder is seen before anything is read, and what is no regular
file is not opened.
-}
readBeside :: FilePath -> FilePath -> IO LatexFile
readBeside folder path = do
  exists <- isFile (folder </> path)
  if not exists
    then pure LatexFileMissing
    else do
      root <- canonicalizePath folder
      file <- canonicalizePath (folder </> path)
      if not (splitDirectories root `isPrefixOf` splitDirectories file)
        then pure LatexFileOutside
        else do
          bytes <- withBinaryFile file ReadMode (`BS.hGet` (largestFile + 1))
          pure (if BS.length bytes > largestFile then LatexFileTooLarge else LatexFile bytes)
  where
#if defined(mingw32_HOST_OS)
    isFile = doesFileExist
#else
    isFile file = do
      exists <- doesFileExist file
      if exists then isRegularFile <$> getFileStatus file else pure False
#endif

readFigureAlts :: FilePath -> IO (Either (FilePath, ByteString, Text) [Text])
readFigureAlts path = do
  bytes <- BS.readFile path
  case TE.decodeUtf8' bytes of
    Left _ -> pure (Left (path, bytes, "図の代替文ファイルを UTF-8 として読めません"))
    Right _ -> case J.eitherDecodeStrict' bytes of
      Left _ -> pure (Left (path, bytes, "図の代替文ファイルを JSON の文字列配列として読めません"))
      Right xs -> pure (Right xs)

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
