-- | The native CLI entry point of root ADR 0541.
module AozoraImport (Encoding (..), run) where

import Control.Exception (bracket, finally)
import Control.Monad (zipWithM)
import Data.ByteString qualified as BS
import Data.Text (Text)
import Data.Text qualified as T
import Data.Text.Encoding qualified as TE
import Data.Word (Word8)
import GHC.Foreign qualified as Foreign
import Golem.Fixtures.Aozora (AozoraError (..), AozoraMode, importAozora)
import System.Directory (removeFile)
import System.Exit (ExitCode (..))
import System.FilePath (takeDirectory)
import System.IO (TextEncoding, hClose, hPutStrLn, mkTextEncoding, openBinaryTempFile, stderr)
import System.IO.Error (tryIOError)
import System.Posix.Files (createLink)

data Encoding = Utf8 | ShiftJis

run :: Encoding -> AozoraMode -> FilePath -> FilePath -> IO ExitCode
run encoding mode input output = do
  result <- tryIOError $ do
    bytes <- BS.readFile input
    decoded <- decode encoding bytes
    case decoded >>= importAozora mode of
      Left (AozoraError row column reason) -> do
        hPutStrLn stderr (input <> ":" <> show row <> ":" <> show column <> ": " <> T.unpack reason)
        pure (ExitFailure 1)
      Right out -> do
        writeNew output (TE.encodeUtf8 out)
        pure ExitSuccess
  case result of
    Left problem -> hPutStrLn stderr (show problem) >> pure (ExitFailure 1)
    Right code -> pure code

{- | Link only the fully written file into place. An occupied path makes
createLink fail, including if a second importer finished during this one.
-}
writeNew :: FilePath -> BS.ByteString -> IO ()
writeNew output bytes =
  bracket
    (openBinaryTempFile (takeDirectory output) ".golem-aozora")
    (\(temp, handle) -> hClose handle `finally` removeFile temp)
    (\(temp, handle) -> BS.hPut handle bytes >> hClose handle >> createLink temp output)

decode :: Encoding -> BS.ByteString -> IO (Either AozoraError Text)
decode encoding bytes = do
  decodeLine <- case encoding of
    Utf8 -> pure (pure . either (const Nothing) Just . TE.decodeUtf8')
    ShiftJis -> decodeShiftJis <$> mkTextEncoding "SHIFT_JIS"
  let rawLines = BS.split 10 bytes
      decodeAt row raw = do
        result <- decodeLine raw
        case result of
          Just t -> pure (Right t)
          Nothing -> do
            column <- badByte decodeLine 1 raw
            pure (Left (AozoraError row column "指定した文字コードでは読めません"))
      badByte readScalar column raw = case BS.uncons raw of
        Nothing -> pure column
        Just (first, _) -> do
          let (scalar, rest) = BS.splitAt (scalarWidth encoding first) raw
          found <- readScalar scalar
          case found of
            Nothing -> pure column
            Just _ -> badByte readScalar (column + BS.length scalar) rest
  fmap (T.dropWhile (== '\xfeff') . T.intercalate "\n" <$>) (sequence <$> zipWithM decodeAt [1 ..] rawLines)

decodeShiftJis :: TextEncoding -> BS.ByteString -> IO (Maybe Text)
decodeShiftJis encoding bytes = do
  result <- tryIOError (BS.useAsCStringLen bytes (Foreign.peekCStringLen encoding))
  pure (either (const Nothing) (Just . T.pack) result)

scalarWidth :: Encoding -> Word8 -> Int
scalarWidth Utf8 first
  | first >= 0xf0 = 4
  | first >= 0xe0 = 3
  | first >= 0xc2 = 2
  | otherwise = 1
scalarWidth ShiftJis first
  | (0x81 <= first && first <= 0x9f) || (0xe0 <= first && first <= 0xef) = 2
  | otherwise = 1
