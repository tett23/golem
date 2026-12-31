{- | golem import latex in its wasm module (root ADR 0883): golem reads the
files that the module asks for, within limits of its own, and looks at what
the module says before anything is written.
-}
module Golem.Cli.LatexImport
  ( importLatexWith,
    importLatexUsing,
    readBeside,
    importLimits,
    wasmLimits,
  )
where

import Data.ByteString (ByteString)
import Data.ByteString qualified as BS
import Data.IORef
import Data.List (isPrefixOf)
import Data.Map.Strict (Map)
import Data.Map.Strict qualified as Map
import Data.Maybe (isJust)
import Data.Text (Text)
import Data.Text qualified as T
import Data.Text.Encoding qualified as TE
import Data.Word (Word64)
import Golem.Cli.LatexImport.Module (latexImportModule)
import Golem.Cli.RegularFile (isRegular)
import Golem.Markdown.Convert (LatexFile (..), LatexImport (..), besideInput, largestFile, largestText, mostFiles)
import Golem.Markdown.LaTeX.Exchange (Request (..), acceptAnswer, encodeFile, encodeRequest)
import Golem.Plugin.Import (Limits (..), Stopped (..), importLimits, runImport, wasmLimits)
import Golem.Syntax.Diagnostic (Diagnostic (..), DiagnosticCode (..), Severity (..), diagnostic)
import Golem.Syntax.Span (FileId, mkSpan)
import System.Directory (canonicalizePath)
import System.FilePath (splitDirectories, (</>))
import System.IO (IOMode (ReadMode), withBinaryFile)

-- | What golem handed over of the files, by the bytes of the paths that were asked for.
data Files = Files
  { filesAnswers :: !(Map ByteString LatexFile),
    -- | the bytes of those paths together
    filesPaths :: !Int,
    filesCount :: !Int,
    filesSize :: !Int,
    -- | whether a file was withheld, after which the module has to stop by itself
    filesWithheld :: !Bool
  }

{- | Converts LaTeX as 'Golem.Markdown.Convert.importLatex' does, in the
module of golem.
-}
importLatexWith :: Limits -> (FilePath -> IO LatexFile) -> [Text] -> Text -> FileId -> ByteString -> IO LatexImport
importLatexWith limits reader figureAlts name fid bytes = fst <$> importLatexUsing latexImportModule limits reader figureAlts name fid bytes

{- | With the machine code of a module, and the fuel that it used. An import
that did not end, or whose answer is not one of the module of golem, has one
error and no source.
-}
importLatexUsing :: ByteString -> Limits -> (FilePath -> IO LatexFile) -> [Text] -> Text -> FileId -> ByteString -> IO (LatexImport, Word64)
importLatexUsing code limits reader figureAlts name fid bytes = do
  files <- newIORef (Files Map.empty 0 0 0 False)
  -- a manuscript that is over the limit of a file stops for its first byte over it as for all of them
  let request = Request name figureAlts (BS.take (largestFile + 1) bytes)
  (answer, fuel) <- runImport code limits (encodeRequest request) (hand files)
  after <- readIORef files
  let given = Map.fromList [(besideInput name (T.unpack (TE.decodeUtf8Lenient path)), content) | (path, LatexFile content) <- Map.toList (filesAnswers after)]
      result = case answer of
        Left OutOfFuel -> overLimit "計算の量"
        Left OutOfMemory -> overLimit "メモリー"
        Left (Broken why) -> broken why
        Right said -> case acceptAnswer fid (name, bytes) given said of
          Left why -> broken why
          Right r | filesWithheld after, not (stopsAtLimit r) -> broken "読むファイルの上限"
          Right r -> r
  pure (result, fuel)
  where
    stopped code' message = LatexImport Nothing [] [diagnostic code' Error (mkSpan fid 0 0) message] [(name, bytes)] [] []

    overLimit what
      | limits == wasmLimits = stopped "G10110" ("変換に使う" <> what <> "が、wasm の使える上限を超えたので、変換を止めました。原稿は変えていません。章ごとに分けて取り込んでください")
      | otherwise = stopped "G10110" ("変換に使う" <> what <> "の上限を超えたので、変換を止めました。原稿は変えていません。章ごとに分けて取り込むか、--no-resource-limits を付けてください")

    broken why = stopped "G10111" ("変換の結果が正しくないので、何も書きませんでした（" <> why <> "）。Golem の不具合です。原稿を添えて報告してください")

    stopsAtLimit r = [c | Diagnostic {diagCode = DiagnosticCode c} <- liDiagnostics r] == ["G10108"]

    -- the paths come from the module, which is not trusted: one more is
    -- counted before it is decoded, whether or not there is a file
    hand files path = do
      before <- readIORef files
      let paths = filesPaths before + BS.length path
      case Map.lookup path (filesAnswers before) of
        _ | filesWithheld before -> pure (Left "読むファイルの上限")
        Just known -> pure (Right (encodeFile known))
        Nothing
          | paths > largestText -> pure (Left "頼まれたパスの長さの上限")
          | otherwise -> case TE.decodeUtf8' path of
              Left _ -> pure (Left "頼まれたパスの文字コード")
              Right text -> do
                file <- reader (T.unpack text)
                let size = case file of
                      LatexFile content -> BS.length content
                      _ -> 0
                    isFile = case file of
                      LatexFile _ -> True
                      _ -> False
                    after = before {filesAnswers = Map.insert path file (filesAnswers before), filesPaths = paths, filesCount = filesCount before + fromEnum isFile, filesSize = filesSize before + size}
                if filesCount after > mostFiles || filesSize after > largestText
                  then Right (encodeFile (LatexFileWithheld size)) <$ writeIORef files before {filesWithheld = True}
                  else Right (encodeFile file) <$ writeIORef files after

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
