-- | golem-import-native FILE OUT: what the wasm trial writes, by the native library (root ADR 0883).
module Main (main) where

import Data.ByteString qualified as BS
import Data.Maybe (fromMaybe)
import Data.Text qualified as T
import Data.Text.Encoding qualified as TE
import Golem.Markdown.Convert
import Golem.Syntax.Span (FileId (..))
import System.Directory (doesFileExist)
import System.Environment (getArgs)
import System.FilePath (takeDirectory, (</>))

main :: IO ()
main =
  getArgs >>= \case
    [file, out] -> do
      bytes <- BS.readFile file
      r <- importLatex (beside (takeDirectory file)) [] "main.tex" (FileId 0) bytes
      BS.writeFile out (fromMaybe "" (liSource r) <> TE.encodeUtf8 (T.pack ("\n==\n" <> show (liWarnings r) <> "\n==\n" <> show (liDiagnostics r) <> "\n")))
    _ -> error "usage: golem-import-native FILE OUT"

beside :: FilePath -> FilePath -> IO LatexFile
beside folder path = do
  there <- doesFileExist (folder </> path)
  if there then (\b -> if BS.length b > 4 * 1024 * 1024 then LatexFileTooLarge else LatexFile b) <$> BS.readFile (folder </> path) else pure LatexFileMissing
