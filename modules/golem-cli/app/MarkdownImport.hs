{-# LANGUAGE CPP #-}

-- | The commands @golem import markdown@, @latex@, and @tikz@ (root ADR 0607, 0666, 0855).
module MarkdownImport (Editor (..), run, runForEditor) where

import Control.Exception (bracket, finally)
import Control.Monad (forM_)
import Data.Aeson qualified as J
import Data.Aeson.Encoding qualified as J (encodingToLazyByteString, list, pair)
import Data.Bifunctor (first)
import Data.ByteString (ByteString)
import Data.ByteString qualified as BS
import Data.ByteString.Lazy qualified as BL
import Data.List (isPrefixOf)
import Data.Map.Strict qualified as Map
import Data.Maybe (fromMaybe, isJust)
import Data.Set qualified as Set
import Data.Text (Text)
import Data.Text qualified as T
import Data.Text.Encoding qualified as TE
import Data.Text.IO qualified as TIO
import Golem.Cli.Snapshot (Snapshot (..), SnapshotProblem (..), readSnapshot)
import Golem.Cli.TheoremStyle (bookAbove, isRegular, planIn, planWithout, saveStyle)
import Golem.Markdown.Convert (Dialect (..), LatexFile (..), LatexImport (..), LatexTheorem (..), MarkdownDialect (..), conversionSummary, importLatex, importManuscript, largestFile)
import Golem.Project.Style.Theorems (AddedTheorem (..), DeclaredTheorem (..), TheoremPlan (..))
import Golem.Syntax.Diagnostic (Diagnostic, Severity (..), diagnostic, hasErrors)
import Golem.Syntax.Position (mkLineIndex)
import Golem.Syntax.Render (SourceInfo (..))
import Golem.Syntax.Span (FileId (..), mkSpan)
#if defined(mingw32_HOST_OS)
import Control.Monad (when)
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
import System.Posix.Files (createLink)
#endif

type PutHuman = Map.Map FileId SourceInfo -> [Diagnostic] -> IO ()

-- | What a manuscript became: the source, unless there is none, and what to say of it.
data Imported = Imported
  { imSource :: !(Maybe ByteString),
    imDiagnostics :: ![Diagnostic],
    imSources :: !(Map.Map FileId SourceInfo),
    imTheorems :: ![LatexTheorem],
    -- | the last line of a conversion counts what is left to do (root ADR 0834); GFM leaves nothing unconverted
    imSummary :: !(Maybe Text)
  }

{- | Converts the manuscript of the input into a Golem source at the output,
@-@ being the standard input or output. The diagnostics go to the standard
error in the human format; an error writes nothing and exits with 1, as does
an output that already exists. After the source, the settings of the
theorems of LaTeX that style.toml of the book of the output does not have
are put after its text, or shown (root ADR 0855).
-}
run :: PutHuman -> Dialect -> FilePath -> FilePath -> Maybe FilePath -> IO ExitCode
run putHuman dialect input output mFigureAlt = reported $ do
  altsResult <- traverse readFigureAlts mFigureAlt
  case altsResult of
    Just (Left refused) -> uncurry putHuman refused >> pure (ExitFailure 1)
    _ -> do
      bytes <- if input == "-" then BS.getContents else BS.readFile input
      imported <- convert reader dialect input (alts altsResult) bytes
      case imSource imported of
        Just out | not (hasErrors (imDiagnostics imported)) -> do
          putHuman (imSources imported) (imDiagnostics imported)
          -- looked for before the output is there, which may be manifest.toml itself
          book <- if output == "-" || not (any ltUsed (imTheorems imported)) then pure Nothing else bookAbove output
          written <- tryIOError (if output == "-" then BS.putStr out else writeNew output out)
          code <- case written of
            Left problem -> hPrint stderr problem >> pure (ExitFailure 1)
            Right () -> do
              (plan, refused) <- styled (imTheorems imported) book
              putHuman (imSources imported) (theoremDiagnostics (Just (isJust refused)) (imTheorems imported) plan)
              forM_ refused $ \why -> TIO.hPutStr stderr (why <> "。次の設定を style.toml に足してください。\n\n" <> tpToml plan <> "\n")
              pure ExitSuccess
          summary imported
          pure code
        _ -> putHuman (imSources imported) (imDiagnostics imported) >> summary imported >> pure (ExitFailure 1)
  where
    -- the standard input has no folder
    reader path
      | input == "-" = pure LatexFileMissing
      | otherwise = readBeside (const Nothing) (takeDirectory input) path

    -- the plan, and why style.toml does not have it now
    styled theorems = \case
      Just book -> do
        (plan, bytes) <- planIn Nothing (map declared theorems) book
        (plan,) <$> saveStyle book plan bytes
      Nothing ->
        let plan = planWithout (if output == "-" then "OUTPUT が標準出力なので、本のフォルダが分かりません" else "OUTPUT の上に、manifest.toml のあるフォルダがありません") (map declared theorems)
         in pure (plan, either Just (const Nothing) (tpAppend plan))

-- | An import for an editor (root ADR 0855): the input, the folder of the book, and the file of the alternative texts.
data Editor = Editor
  { edInput :: !FilePath,
    edProject :: !(Maybe FilePath),
    edFigureAlt :: !(Maybe FilePath)
  }

{- | Converts a LaTeX manuscript with the unsaved files of the standard input
over those of the disk, and writes the source and the settings to add to
style.toml as one line of JSON to the standard output (root ADR 0855). No
file is changed.
-}
runForEditor :: PutHuman -> Editor -> IO ExitCode
runForEditor putHuman (Editor input project mFigureAlt) =
  BS.getContents >>= \bytes -> case readSnapshot bytes of
    Left (OutsidePath why) -> refuse 2 why
    Left (Malformed why) -> refuse 1 why
    Right snapshot -> reported $ do
      altsResult <- traverse readFigureAlts mFigureAlt
      files <- Map.fromList <$> traverse (\(path, text) -> (,TE.encodeUtf8 text) <$> canonicalizePath (base </> T.unpack path)) (Map.toList (snapFiles snapshot))
      let unsaved path = (`Map.lookup` files) <$> canonicalizePath path
      case altsResult of
        Just (Left refused) -> uncurry putHuman refused >> pure (ExitFailure 1)
        _ -> do
          manuscript <- unsaved input >>= maybe (BS.readFile input) pure
          imported <- convert (readBeside (`Map.lookup` files) (takeDirectory input)) Latex input (alts altsResult) manuscript
          let theorems = map declared (imTheorems imported)
          plan <- case project of
            Nothing -> pure (planWithout "本のフォルダ（--project）が指定されていません" theorems)
            Just book -> do
              manifest <- unsaved (book </> "manifest.toml")
              there <- maybe (doesFileExist (book </> "manifest.toml")) (const (pure True)) manifest
              if there
                then unsaved (book </> "style.toml") >>= \style -> fst <$> planIn style theorems book
                else pure (planWithout "--project のフォルダに manifest.toml がありません" theorems)
          let ok = isJust (imSource imported) && not (hasErrors (imDiagnostics imported))
          putHuman (imSources imported) (imDiagnostics imported <> if ok then theoremDiagnostics Nothing (imTheorems imported) plan else [])
          summary imported
          case imSource imported of
            Just out | ok -> BL.putStr (answer out plan) >> pure ExitSuccess
            _ -> pure (ExitFailure 1)
  where
    -- the paths of the standard input are from here
    base = fromMaybe (takeDirectory input) project
    refuse code why = TIO.hPutStrLn stderr ("golem import latex: " <> why) >> pure (ExitFailure code)

-- | The answer to an editor, one line of JSON (root ADR 0855).
answer :: ByteString -> TheoremPlan -> BL.ByteString
answer source plan = J.encodingToLazyByteString (J.pairs ("schema" J..= (1 :: Int) <> "gm" J..= TE.decodeUtf8Lenient source <> J.pair "style" (J.pairs style))) <> "\n"
  where
    style = case tpAppend plan of
      _ | T.null (tpToml plan) -> status "none"
      Right added -> status "append" <> "toml" J..= added <> theorems
      Left why -> status "blocked" <> "reason" J..= why <> "toml" J..= tpToml plan <> theorems
    status name = "status" J..= (name :: Text)
    theorems = J.pair "added" (J.list theorem (tpAdded plan))
    theorem a = J.pairs ("environment" J..= atEnvironment a <> "style" J..= atStyle a <> "example" J..= atExample a <> "numbered" J..= atNumbered a <> "shares" J..= atShares a)

declared :: LatexTheorem -> DeclaredTheorem
declared t =
  DeclaredTheorem
    { dtEnvironment = ltEnvironment t,
      dtStyle = ltStyle t,
      dtName = ltName t,
      dtNumbered = ltNumbered t,
      dtGroup = ltGroup t,
      dtUsed = ltUsed t
    }

{- | The warnings of the theorems, at their declarations: each style that was
added, or is to be added when the first argument says that style.toml was not
changed, but neither for an editor, which has them in its answer; what the
new settings do not say as the manuscript does; and the styles that have no
head.
-}
theoremDiagnostics :: Maybe Bool -> [LatexTheorem] -> TheoremPlan -> [Diagnostic]
theoremDiagnostics unchanged theorems plan = concatMap said (filter ltUsed theorems)
  where
    added = Map.fromList [(atStyle a, a) | a <- tpAdded plan]
    headless = Set.fromList (tpHeadless plan)
    said t = case Map.lookup (ltStyle t) added of
      Just a -> [at t "G10107" remark | atNewHead a, remark <- ltRemarks t] <> [at t "G10109" ("段落スタイル " <> atStyle a <> "（" <> atName a <> "）を style.toml に足" <> (if missing then "してください" else "しました")) | Just missing <- [unchanged]]
      Nothing -> [at t "G10109" ("段落スタイル " <> ltStyle t <> " は style.toml にありますが、[theorems." <> ltStyle t <> "] がないので、頭書き（" <> ltName t <> "）が付きません") | ltStyle t `Set.member` headless]
    at t code text = let (file, from) = ltAt t in diagnostic code Warning (mkSpan (FileId file) from (ltEnd t)) text

summary :: Imported -> IO ()
summary = mapM_ (TIO.hPutStrLn stderr) . imSummary

-- | The code of an action, 1 for a problem of the files.
reported :: IO ExitCode -> IO ExitCode
reported action = tryIOError action >>= either (\problem -> hPrint stderr problem >> pure (ExitFailure 1)) pure

convert :: (FilePath -> IO LatexFile) -> Dialect -> FilePath -> [Text] -> ByteString -> IO Imported
convert reader dialect input figureAlts bytes = do
  (source, warnings, ds, others, theorems) <- case dialect of
    Latex -> do
      result <- importLatex reader figureAlts shownInput fid bytes
      pure (liSource result, liWarnings result, liDiagnostics result, drop 1 (liFiles result), liTheorems result)
    _ -> let (source, warnings, ds) = importManuscript dialect figureAlts shownInput fid bytes in pure (source, warnings, ds, [], [])
  pure
    Imported
      { imSource = source,
        imDiagnostics = ds,
        imSources = Map.fromList ((fid, info input bytes) : [(FileId n, info (T.unpack path) content) | (n, (path, content)) <- zip [1 ..] others]),
        imTheorems = theorems,
        imSummary = if isJust source && dialect /= Markdown Gfm then Just (conversionSummary warnings) else Nothing
      }
  where
    fid = FileId 0
    info path content = SourceInfo path (mkLineIndex (TE.decodeUtf8Lenient content))
    -- the marks say where they were by the path given, without the folders of this computer
    shownInput = T.pack (if isAbsolute input then takeFileName input else input)

{- | A file under the folder of the input (root ADR 0835 I3), as the first
argument has it for its path without links, or as it is on the disk. A link
that leads out of the folder is seen before anything is read, and what is no
regular file is not opened.
-}
readBeside :: (FilePath -> Maybe ByteString) -> FilePath -> FilePath -> IO LatexFile
readBeside unsaved folder path = do
  file <- canonicalizePath (folder </> path)
  exists <- if isJust (unsaved file) then pure True else isRegular (folder </> path)
  if not exists
    then pure LatexFileMissing
    else do
      root <- canonicalizePath folder
      if not (splitDirectories root `isPrefixOf` splitDirectories file)
        then pure LatexFileOutside
        else do
          bytes <- maybe (withBinaryFile file ReadMode (`BS.hGet` (largestFile + 1))) pure (unsaved file)
          pure (if BS.length bytes > largestFile then LatexFileTooLarge else LatexFile bytes)

-- | The alternative texts of the figures, or the diagnostics of their file.
readFigureAlts :: FilePath -> IO (Either (Map.Map FileId SourceInfo, [Diagnostic]) [Text])
readFigureAlts path = do
  bytes <- BS.readFile path
  let refused why = (Map.singleton (FileId 0) (SourceInfo path (mkLineIndex (TE.decodeUtf8Lenient bytes))), [diagnostic "G10001" Error (mkSpan (FileId 0) 0 0) why])
  pure . first refused $ do
    _ <- first (const "図の代替文ファイルを UTF-8 として読めません") (TE.decodeUtf8' bytes)
    first (const "図の代替文ファイルを JSON の文字列配列として読めません") (J.eitherDecodeStrict' bytes)

alts :: Maybe (Either a [Text]) -> [Text]
alts = \case
  Just (Right texts) -> texts
  _ -> []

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
